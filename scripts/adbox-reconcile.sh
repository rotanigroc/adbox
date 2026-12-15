#!/bin/sh
# adbox-reconcile: keep every config value that holds an address in step with
# the boxes' current addresses. Runs after adbox-static-ip from the same timer.
#
# Red box:      AdGuard rewrites in MANAGED_REWRITES -> this box's fixed LAN IP.
#               (adguardhome-sync copies them to the yellow box.)
# Yellow box:   adguardhome-sync ORIGIN_URL -> the red box's current Tailscale IP,
#               REPLICA1_URL -> 127.0.0.1. Pauses the sync while the red
#               box's AdGuard looks empty (a fresh replacement), so an empty red can
#               never wipe yellow.
# Both:         unblock.home rewrite on the red box -> this box's fixed LAN IP
#               (one entry per box). Containers adbox-caddy (:80: unblock.home
#               and /unblock/* -> the unblock app, the rest -> AdGuard's admin
#               on 127.0.0.1:3080) and adbox-unblock (app, 127.0.0.1:8081), and
#               ends an expired "pause ad blocking" if the app missed it.
# Both:         log shipper container adbox-alloy -> Loki at the monitoring
#               host's current Tailscale IP (journal + AdGuard
#               query log, config from provision.sh).
#
# Needs /root/adbox/adbox.conf (HOST_RED, HOST_YELLOW, TAILNET_DOMAIN,
# MONITORING_HOST, ADMIN_NAME) and /root/adbox/agh.env (root 0600:
# AGH_USER=..., AGH_PASS=...), both written by provision.sh. Installed at /root/adbox/adbox-reconcile.sh.
set -u
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin

TAG=adbox-reconcile
NETPLAN=/etc/netplan/60-adbox-static.yaml
CONF=/root/adbox/adbox.conf
AGH_ENV=/root/adbox/agh.env
SYNC_DIR=/var/snap/docker/common/adguardhome-sync
SYNC_ENV=$SYNC_DIR/sync.env
SYNC_IMAGE=ghcr.io/bakito/adguardhome-sync:latest
MANAGED_REWRITES="unblock.home"
ALLOY_DIR=/var/snap/docker/common/alloy
ALLOY_IMAGE=grafana/alloy:v1.22.0
UNBLOCK_DIR=/var/snap/docker/common/unblock
CADDY_IMAGE=caddy:2.10.2-alpine
APP_IMAGE=python:3.13-alpine
AGH_YAML=/var/snap/adguard-home/current/AdGuardHome.yaml
REWRITE_STATE=/root/adbox/unblock-rewrite.last
# AdGuard's admin listens on 127.0.0.1:3080 once provision.sh moved it behind Caddy, on :80 before.
AGH_LOCAL=$(sed -n 's/^  address: *\(127\.0\.0\.1:[0-9]*\).*/\1/p' "$AGH_YAML" 2>/dev/null | head -n 1)
[ -n "$AGH_LOCAL" ] || AGH_LOCAL=127.0.0.1

log() {
	logger -t "$TAG" -- "$*" 2>/dev/null
	[ -t 1 ] && echo "$*"
	return 0
}
die() { log "ERROR: $*"; exit 1; }

[ "$(id -u)" = 0 ] || die "must run as root"
[ -r "$CONF" ] || die "$CONF missing (run provision.sh)"
. "$CONF"
[ -r "$AGH_ENV" ] || die "$AGH_ENV missing (run provision.sh)"
AGH_USER=$(sed -n 's/^AGH_USER=//p' "$AGH_ENV")
AGH_PASS=$(sed -n 's/^AGH_PASS=//p' "$AGH_ENV")
[ -n "$AGH_USER" ] && [ -n "$AGH_PASS" ] || die "$AGH_ENV lacks AGH_USER or AGH_PASS"

# Minimal HTTP client (Ubuntu Core has no curl). The password goes through a
# shell builtin and stdin only, never argv.
# agh HOST[:PORT] METHOD PATH [BODY] -> prints the body; returns 0 on HTTP 200.
# No nc -N: closing our sending side early makes Caddy (:80) drop the request and
# answer 200 with an empty body. HTTP/1.0, so the server closes the connection.
# A GET with an empty body counts as failed: every GET used here returns JSON.
agh() {
	_body=${4:-}
	case "$1" in *:*) _h=${1%:*} _p=${1##*:} ;; *) _h=$1 _p=80 ;; esac
	_auth=$(printf '%s:%s' "$AGH_USER" "$AGH_PASS" | base64 -w 0)
	_resp=$(printf '%s %s HTTP/1.0\r\nHost: %s\r\nAuthorization: Basic %s\r\nContent-Type: application/json\r\nContent-Length: %s\r\n\r\n%s' \
		"$2" "$3" "$_h" "$_auth" "${#_body}" "$_body" | nc -w 15 "$_h" "$_p" 2>/dev/null)
	_out=$(printf '%s' "$_resp" | sed '1,/^\r*$/d')
	printf '%s' "$_out"
	[ "$2" != GET ] || [ -n "$_out" ] || return 1
	case "$(printf '%s' "$_resp" | head -n 1)" in
	"HTTP/"*" 200"*) return 0 ;;
	*) return 1 ;;
	esac
}

# Fresh (unconfigured or empty) AdGuard: no custom rules and no blocked services.
agh_looks_empty() {
	rules=$(agh "$1" GET /control/filtering/status) || return 2
	svcs=$(agh "$1" GET /control/blocked_services/get) || return 2
	case "$rules" in *'"user_rules":[]'* | *'"user_rules":null'*) ;; *) return 1 ;; esac
	case "$svcs" in *'"ids":[]'* | *'"ids":null'*) return 0 ;; esac
	return 1
}

fixed_ip() { sed -n 's/.*- *"*\([0-9.]*\)\/[0-9]*.*/\1/p' "$NETPLAN" 2>/dev/null | head -n 1; }

# ensure_rewrite AGH DOMAIN IP STATEFILE: an entry DOMAIN -> IP exists on that AdGuard (the red box, the sync origin), and the
# entry this box set last time (IP in STATEFILE) is gone if the IP changed. Other entries for DOMAIN (the other box's) stay.
ensure_rewrite() {
	list=$(agh "$1" GET /control/rewrite/list) || { log "ERROR: cannot read rewrites from $1"; rc=1; return; }
	has() { printf '%s' "$list" | grep -q "\"domain\":\"$2\",\"answer\":\"$1\"\|\"answer\":\"$1\",\"domain\":\"$2\""; }
	old=$(cat "$4" 2>/dev/null)
	if [ -n "$old" ] && [ "$old" != "$3" ] && has "$old" "$2"; then
		if agh "$1" POST /control/rewrite/delete "{\"domain\":\"$2\",\"answer\":\"$old\",\"enabled\":true}" >/dev/null; then
			log "rewrite $2 -> $old removed (this box is now $3)"
		else log "ERROR: removing rewrite $2 -> $old failed"; rc=1; fi
	fi
	if has "$3" "$2"; then
		log "rewrite $2 -> $3 (unchanged)"
	elif agh "$1" POST /control/rewrite/add "{\"domain\":\"$2\",\"answer\":\"$3\",\"enabled\":true}" >/dev/null; then
		log "rewrite $2 -> $3 added"
	else
		log "ERROR: adding rewrite $2 -> $3 failed"; rc=1; return
	fi
	printf '%s\n' "$3" >"$4"
}

reconcile_red() {
	mine=$(fixed_ip)
	[ -n "$mine" ] || die "no fixed address in $NETPLAN yet"
	for d in $MANAGED_REWRITES; do
		ensure_rewrite "$AGH_LOCAL" "$d" "$mine" "$REWRITE_STATE"
	done
}

sync_running() { [ "$(docker inspect -f '{{.State.Running}}' adguardhome-sync 2>/dev/null)" = true ]; }

recreate_sync() {
	docker rm -f adguardhome-sync >/dev/null 2>&1
	docker run -d --name adguardhome-sync --restart unless-stopped --network host \
		--env-file "$SYNC_ENV" "$SYNC_IMAGE" run >/dev/null || die "starting adguardhome-sync failed"
}

reconcile_yellow() {
	[ -f "$SYNC_ENV" ] || die "$SYNC_ENV missing (run provision.sh)"
	red=$(tailscale ip -4 "$HOST_RED" 2>/dev/null | head -n 1)
	case "$red" in
	100.*) ;;
	*) log "$HOST_RED not on the tailnet, sync left as it is"; return ;;
	esac
	if ! agh "$red" GET /control/status >/dev/null; then
		log "$HOST_RED ($red) AdGuard not answering, sync left as it is"; return
	fi
	agh_looks_empty "$red"
	case $? in
	0)
		log "$HOST_RED ($red) AdGuard has no rules and no blocked services: pausing sync so it can't empty this box. Seed red with provision.sh."
		sync_running && docker stop adguardhome-sync >/dev/null
		return
		;;
	2) log "cannot read $HOST_RED's filters, sync left as it is"; return ;;
	esac
	changed=no
	cur_o=$(sed -n 's/^ORIGIN_URL=//p' "$SYNC_ENV")
	cur_r=$(sed -n 's/^REPLICA1_URL=//p' "$SYNC_ENV")
	if [ "$cur_o" != "http://$red" ]; then
		sed -i "s#^ORIGIN_URL=.*#ORIGIN_URL=http://$red#" "$SYNC_ENV"
		log "sync ORIGIN_URL: $cur_o -> http://$red"; changed=yes
	fi
	if [ "$cur_r" != "http://127.0.0.1" ]; then
		sed -i "s#^REPLICA1_URL=.*#REPLICA1_URL=http://127.0.0.1#" "$SYNC_ENV"
		log "sync REPLICA1_URL: $cur_r -> http://127.0.0.1"; changed=yes
	fi
	mine=$(fixed_ip)
	if [ -n "$mine" ]; then
		for d in $MANAGED_REWRITES; do ensure_rewrite "$red" "$d" "$mine" "$REWRITE_STATE"; done
	fi
	if [ "$changed" = yes ]; then
		recreate_sync; log "adguardhome-sync recreated"
	elif ! sync_running; then
		recreate_sync; log "adguardhome-sync was not running, started"
	else
		log "sync origin http://$red (unchanged)"
	fi
}

alloy_running() { [ "$(docker inspect -f '{{.State.Running}}' adbox-alloy 2>/dev/null)" = true ]; }

recreate_alloy() {
	docker rm -f adbox-alloy >/dev/null 2>&1
	# Read-only mounts of the journal and AdGuard's snap data (the query log is
	# current/data/querylog.json; mounting the snap dir keeps "current" valid
	# across AdGuard refreshes). Alloy's own state (file positions) in data/.
	docker run -d --name adbox-alloy --restart unless-stopped --network host \
		--env-file "$ALLOY_DIR/env" \
		-v "$ALLOY_DIR/config.alloy:/etc/alloy/config.alloy:ro" \
		-v "$ALLOY_DIR/data:/var/lib/alloy/data" \
		-v /run/log/journal:/run/log/journal:ro -v /etc/machine-id:/etc/machine-id:ro \
		-v /var/snap/adguard-home:/var/snap/adguard-home:ro \
		-v "$UNBLOCK_DIR/state:/var/log/adbox-unblock:ro" \
		"$ALLOY_IMAGE" run --server.http.listen-addr=127.0.0.1:12345 \
		--storage.path=/var/lib/alloy/data /etc/alloy/config.alloy >/dev/null ||
		{ log "ERROR: starting adbox-alloy failed"; rc=1; return; }
}

reconcile_logs() {
	[ -n "$MONITORING_HOST" ] || { log "no monitoring host set, log shipping off"; return; }
	[ -f "$ALLOY_DIR/config.alloy" ] || { log "no $ALLOY_DIR/config.alloy, log shipping off (run provision.sh)"; return; }
	command -v docker >/dev/null || { log "docker missing, log shipping off"; return; }
	ct=$(monitoring_ip)
	case "$ct" in
	100.*) ;;
	*) log "$MONITORING_HOST not on the tailnet, log shipper left as it is"; return ;;
	esac
	# LAYOUT: bump when recreate_alloy's mounts change, so running containers are recreated.
	want=$(printf 'LOKI_URL=http://%s:3100/loki/api/v1/push\nBOX=%s\nBOX_HOST=%s\nLAYOUT=2' "$ct" "$box" "$host")
	mkdir -p "$ALLOY_DIR/data" "$UNBLOCK_DIR/state"
	if [ "$(cat "$ALLOY_DIR/env" 2>/dev/null)" != "$want" ]; then
		printf '%s\n' "$want" >"$ALLOY_DIR/env"
		recreate_alloy && log "adbox-alloy (re)created, Loki at $ct"
	elif ! alloy_running; then
		recreate_alloy && log "adbox-alloy was not running, started"
	else
		log "log shipper to $ct (unchanged)"
	fi
}

# Empty without a monitoring host: "tailscale ip" with no name would print this box's own address.
monitoring_ip() { [ -z "$MONITORING_HOST" ] || tailscale ip -4 "$MONITORING_HOST" 2>/dev/null | head -n 1; }

running() { [ "$(docker inspect -f '{{.State.Running}}' "$1" 2>/dev/null)" = true ]; }

reconcile_unblock() {
	[ -f "$UNBLOCK_DIR/app.py" ] && [ -f "$UNBLOCK_DIR/Caddyfile" ] || { log "no unblock app installed (run provision.sh)"; return; }
	command -v docker >/dev/null || { log "docker missing, unblock page off"; return; }
	case "$AGH_LOCAL" in *:3080) ;; *) log "AdGuard admin still on :80, unblock page not started (run provision.sh)"; return ;; esac
	if [ "$box" = red ]; then
		red_agh=http://$AGH_LOCAL peer=$(tailscale ip -4 "$HOST_YELLOW" 2>/dev/null | head -n 1)
	else
		red_agh=http://$(tailscale ip -4 "$HOST_RED" 2>/dev/null | head -n 1) peer=$(tailscale ip -4 "$HOST_RED" 2>/dev/null | head -n 1)
	fi
	case "$peer" in 100.*) peer=http://$peer ;; *) peer= ;; esac
	# Requests go to n8n through a relay on the monitoring host (the boxes reach only the tailnet).
	ct=$(monitoring_ip)
	case "$ct" in 100.*) hook=http://$ct:3100/webhook/adbox-unblock ;; *) hook= ;; esac
	want=$(printf 'BOX=%s\nLOCAL_AGH=http://%s\nRED_AGH=%s\nPEER_AGH=%s\nNOTIFY_URL=%s\nBOX_HOST=%s\nTAILNET_DOMAIN=%s\nADMIN_NAME=%s\nPYTHONUNBUFFERED=1' \
		"$box" "$AGH_LOCAL" "$red_agh" "$peer" "$hook" "$host" "$TAILNET_DOMAIN" "$ADMIN_NAME")
	mkdir -p "$UNBLOCK_DIR/state"
	if [ "$(cat "$UNBLOCK_DIR/env" 2>/dev/null)" != "$want" ] || ! running adbox-unblock; then
		printf '%s\n' "$want" >"$UNBLOCK_DIR/env"
		docker rm -f adbox-unblock >/dev/null 2>&1
		docker run -d --name adbox-unblock --restart unless-stopped --network host --env-file "$UNBLOCK_DIR/env" \
			-v "$UNBLOCK_DIR/app.py:/app/app.py:ro" -v "$UNBLOCK_DIR/conf:/etc/unblock:ro" -v "$UNBLOCK_DIR/state:/state" \
			-v /etc/localtime:/etc/localtime:ro "$APP_IMAGE" python /app/app.py >/dev/null &&
			log "adbox-unblock (re)created (red $red_agh, peer ${peer:-none}, notify ${hook:-none})" ||
			{ log "ERROR: starting adbox-unblock failed"; rc=1; }
	else
		log "unblock app running (unchanged)"
	fi
	if ! running adbox-caddy; then
		docker rm -f adbox-caddy >/dev/null 2>&1
		docker run -d --name adbox-caddy --restart unless-stopped --network host \
			-v "$UNBLOCK_DIR/Caddyfile:/etc/caddy/Caddyfile:ro" "$CADDY_IMAGE" >/dev/null &&
			log "adbox-caddy started (:80)" || { log "ERROR: starting adbox-caddy failed, AdGuard admin unreachable on :80"; rc=1; }
	fi
	# Safety net: end a pause whose time is up, in case the app's own timer missed it.
	out=$(docker exec adbox-unblock python /app/app.py resume-if-expired 2>&1) || log "pause check failed: $(printf '%s' "$out" | tail -n 1 | cut -c1-120)"
	[ "$out" = resumed ] && log "ended an expired ad-blocking pause"
	return 0
}

rc=0
host=$(hostname)
case "$host" in
"$HOST_RED") box=red; reconcile_red ;;
"$HOST_YELLOW") box=yellow; reconcile_yellow ;;
*) die "hostname $host is neither $HOST_RED nor $HOST_YELLOW" ;;
esac
reconcile_unblock
reconcile_logs
exit $rc
