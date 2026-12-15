#!/usr/bin/env bash
# provision.sh: bring an adbox up to its role, from the admin's computer. Idempotent:
# against a healthy box it changes nothing.
#
#   provision.sh <ssh-host> <red|yellow|spare> [--dry-run] [--yes]
#   provision.sh backup [<host>]            # the red box's settings -> backups/
#
# <ssh-host> is any name or IP that reaches a box running Ubuntu Core after
# console-conf (key from Ubuntu One).
#
# Settings (host names, tailnet, secret references, ...) come from adbox.env in
# the repo root, see adbox.env.example. ADBOX_CONFIG=<file> picks another file.
#
# No CRON in the seed env: adguardhome-sync then syncs once and exits
# (tested; API_PORT=0 avoids the running container's port 8080).
#
# Secrets come from your secret store through ADBOX_SECRET_READ and go to the
# box over ssh stdin, never argv.
#
# Also installs node-exporter (Canonical snap, listens on all interfaces, port
# 9100; the snap has no option to bind one address) for Prometheus,
# and the log shipper config (Grafana Alloy in Docker, created by
# adbox-reconcile.sh) for Loki on the monitoring host.
set -euo pipefail
set +x

REPO=$(cd "$(dirname "$0")/.." && pwd)
SCRIPTS=$REPO/scripts
BACKUPS=$REPO/backups
SYNC_DIR=/var/snap/docker/common/adguardhome-sync
SYNC_IMAGE=ghcr.io/bakito/adguardhome-sync:latest
ALLOY_DIR=/var/snap/docker/common/alloy
UNBLOCK_DIR=/var/snap/docker/common/unblock
CONFIG=${ADBOX_CONFIG:-$REPO/adbox.env}

DRY=no YES=no CHANGES=0
# act runs inside pipelines (subshells) too, so count changes in a file.
CHANGE_LOG=$(mktemp); trap 'rm -f "$CHANGE_LOG"' EXIT
say() { printf '%s\n' "$*"; }
step() { printf '\n== %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
# act "what" cmd...: run a change, or only print it with --dry-run.
act() {
	local what=$1; shift
	echo "$what" >>"$CHANGE_LOG"
	if [ "$DRY" = yes ]; then say "  WOULD: $what" >&2; return 0; fi
	say "  DO: $what" >&2
	"$@"
}
ok() { say "  ok: $*"; }

load_config() {
	if [ -f "$CONFIG" ]; then
		# shellcheck source=/dev/null
		. "$CONFIG"
	fi
	local v
	for v in ADBOX_HOST_RED ADBOX_HOST_YELLOW ADBOX_HOST_SPARE ADBOX_TAILNET ADBOX_SSH_USER ADBOX_SECRET_READ \
		ADBOX_REF_ADMIN_USER ADBOX_REF_ADMIN_PASS ADBOX_REF_TS_AUTHKEY ADBOX_REF_PIN; do
		case "${!v:-}" in "" | *"<"*) die "set $v in $CONFIG (see adbox.env.example)" ;; esac
	done
	HOST_RED=$ADBOX_HOST_RED HOST_YELLOW=$ADBOX_HOST_YELLOW HOST_SPARE=$ADBOX_HOST_SPARE
	TAILNET_DOMAIN=$ADBOX_TAILNET SSH_USER=$ADBOX_SSH_USER
	MONITORING_HOST=${ADBOX_MONITORING_HOST:-} TIMEZONE=${ADBOX_TIMEZONE:-} ADMIN_NAME=${ADBOX_ADMIN_NAME:-Admin}
	# These end up single-quoted in adbox.conf on the box.
	case "$HOST_RED$HOST_YELLOW$TAILNET_DOMAIN$MONITORING_HOST$ADMIN_NAME" in *"'"*) die "no single quotes in names, please" ;; esac
}

secret() { # <reference> <what it is>
	[ -n "$1" ] || die "no reference set for the $2 (see adbox.env.example)"
	# Unquoted on purpose: a command with arguments.
	$ADBOX_SECRET_READ "$1" 2>/dev/null || die "cannot read the $2 from the secret store"
}

# accept-new: a host never seen before (a fresh card, a new IP) is trusted on
# first use; a host whose key CHANGED is still refused (see preflight).
KNOWN_HOSTS=${ADBOX_KNOWN_HOSTS:-$HOME/.ssh/known_hosts}   # override for tests
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new -o "UserKnownHostsFile=$KNOWN_HOSTS")
rsh() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$HOST" "$@"; }
ysh() { ssh "${SSH_OPTS[@]}" "$SSH_USER@$1" "${@:2}"; }

# put_file <remote-path> <mode> <label>: content on stdin. Replaces the file
# only when content or mode differ. Returns 0 when it changed (or would), 1 when
# already equal. Content goes over ssh stdin, never argv.
write_remote() { # <local-file> <remote-path> <mode>
	rsh "sudo sh -c 'umask 077; mkdir -p \$(dirname $2); t=\$(mktemp); cat > \$t; chmod $3 \$t; mv \$t $2'" <"$1"
}
put_file() {
	local tmp rc=0
	tmp=$(mktemp); chmod 600 "$tmp"; cat >"$tmp"
	rsh "sudo sh -c 'umask 077; t=\$(mktemp); cat > \$t; if cmp -s \$t $1 && [ \"\$(stat -c %a $1)\" = $2 ]; then rm -f \$t; exit 3; fi; rm -f \$t; exit 0'" <"$tmp" || rc=$?
	case $rc in
	0) act "write $3 ($1)" write_remote "$tmp" "$1" "$2"; rm -f "$tmp"; return 0 ;;
	3) rm -f "$tmp"; ok "$3 up to date"; return 1 ;;
	*) rm -f "$tmp"; die "checking $1 on $HOST failed (ssh exit $rc)" ;;
	esac
}

# AdGuard API from this computer. Credentials go to curl on stdin (-K -).
AGH_USER="" AGH_PASS=""
load_agh() {
	[ -n "$AGH_USER" ] && return
	AGH_USER=$(secret "$ADBOX_REF_ADMIN_USER" "AdGuard admin username")
	AGH_PASS=$(secret "$ADBOX_REF_ADMIN_PASS" "AdGuard admin password")
}
agh() { # <host> <method> <path> [json-body]
	load_agh
	local cfg="user = \"$AGH_USER:$AGH_PASS\""
	if [ $# -ge 4 ]; then
		printf '%s\n' "$cfg" | curl -sf -m 30 -K - -X "$2" -H 'Content-Type: application/json' --data-binary "$4" "http://$1$3"
	else
		printf '%s\n' "$cfg" | curl -sf -m 30 -K - -X "$2" "http://$1$3"
	fi
}

# Tailscale API (read for checks; writes go through act).
TS_KEY=""
ts_api() { # <method> <path> [json-body]
	[ -n "$TS_KEY" ] || TS_KEY=$(secret "${ADBOX_REF_TS_API:-}" "Tailscale API token")
	local cfg="user = \"$TS_KEY:\""
	if [ $# -ge 3 ]; then
		printf '%s\n' "$cfg" | curl -sf -m 30 -K - -X "$1" -H 'Content-Type: application/json' --data-binary "$3" "https://api.tailscale.com/api/v2$2"
	else
		printf '%s\n' "$cfg" | curl -sf -m 30 -K - -X "$1" "https://api.tailscale.com/api/v2$2"
	fi
}

json() { python3 -c "import json,sys; d=json.load(sys.stdin); $1"; }

# ----------------------------------------------------------------------------
backup() {
	local host=${1:-$HOST_RED.$TAILNET_DOMAIN}
	mkdir -p "$BACKUPS"
	local out
	out="$BACKUPS/$(echo "$host" | cut -d. -f1)-$(date +%Y%m%d-%H%M%S).json"
	local tmp; tmp=$(mktemp -d)
	local ep
	for ep in dns_info filtering/status blocked_services/get rewrite/list querylog/config stats/config \
		clients safebrowsing/status parental/status safesearch/status access/list; do
		agh "$host" GET "/control/$ep" >"$tmp/$(echo "$ep" | tr / _).json" || die "GET /control/$ep from $host failed"
	done
	python3 - "$tmp" "$out" <<'EOF'
import json, os, sys
src, out = sys.argv[1:]
d = {f[:-5]: json.load(open(os.path.join(src, f))) for f in sorted(os.listdir(src))}
json.dump(d, open(out, "w"), indent=1)
EOF
	rm -rf "$tmp"
	say "saved $out"
}

# Baseline from OS-CONFIGURATION.md, for when no other copy exists.
baseline_json() {
	python3 - "$REPO/filters/custom-rules.txt" <<'EOF'
import json, sys
rules = open(sys.argv[1]).read().splitlines()
print(json.dumps({
 "dns_info": {"upstream_dns": ["https://dns.cloudflare.com/dns-query", "https://dns.quad9.net/dns-query"],
              "upstream_mode": "load_balance", "fallback_dns": ["https://dns.google/dns-query"],
              "bootstrap_dns": ["1.1.1.1", "9.9.9.9"], "ratelimit": 0},
 "filtering_status": {"filters": [
   {"url": "https://adguardteam.github.io/HostlistsRegistry/assets/filter_1.txt", "name": "AdGuard DNS filter", "enabled": True},
   {"url": "https://adguardteam.github.io/HostlistsRegistry/assets/filter_52.txt", "name": "HaGeZi's Encrypted DNS/VPN/TOR/Proxy Bypass", "enabled": True}],
   "user_rules": rules},
 "blocked_services_get": {"ids": ["roblox"], "schedule": {"time_zone": "Local"}},
 "querylog_config": {"enabled": True, "interval": 604800000, "anonymize_client_ip": False, "ignored": []},
 "stats_config": {"enabled": True, "interval": 604800000, "ignored": []},
}))
EOF
}

# Apply a backup-shaped JSON (backup() output or baseline_json) to <host>.
apply_settings() { # <host> <json-file>
	local host=$1 f=$2 body
	body=$(json 'x=d["dns_info"]; print(json.dumps({k:x[k] for k in ("upstream_dns","upstream_mode","fallback_dns","bootstrap_dns","ratelimit") if k in x}))' <"$f")
	act "DNS settings on $host" agh "$host" POST /control/dns_config "$body" >/dev/null
	local have; have=$(agh "$host" GET /control/filtering/status | json 'print("\n".join(x["url"] for x in (d.get("filters") or [])))')
	while IFS=$'\t' read -r url name; do
		grep -qxF "$url" <<<"$have" && continue
		act "add blocklist $name" agh "$host" POST /control/filtering/add_url "$(python3 -c 'import json,sys; print(json.dumps({"name":sys.argv[2],"url":sys.argv[1],"whitelist":False}))' "$url" "$name")" >/dev/null
	done < <(json 'print("\n".join(x["url"]+"\t"+x["name"] for x in d["filtering_status"]["filters"] if x.get("enabled")))' <"$f")
	body=$(json 'print(json.dumps({"rules": d["filtering_status"].get("user_rules") or []}))' <"$f")
	act "custom filtering rules on $host" agh "$host" POST /control/filtering/set_rules "$body" >/dev/null
	body=$(json 'x=d["blocked_services_get"]; print(json.dumps({"ids": x.get("ids") or [], "schedule": x.get("schedule") or {"time_zone":"Local"}}))' <"$f")
	act "blocked services on $host" agh "$host" PUT /control/blocked_services/update "$body" >/dev/null
	act "query log settings on $host" agh "$host" PUT /control/querylog/config/update "$(json 'print(json.dumps(d["querylog_config"]))' <"$f")" >/dev/null
	act "statistics settings on $host" agh "$host" PUT /control/stats/config/update "$(json 'print(json.dumps(d["stats_config"]))' <"$f")" >/dev/null
}

agh_empty() { # <host>: 0 if no custom rules and no blocked services
	local r s
	r=$(agh "$1" GET /control/filtering/status | json 'print(len(d.get("user_rules") or []))') || return 2
	s=$(agh "$1" GET /control/blocked_services/get | json 'print(len(d.get("ids") or []))') || return 2
	[ "$r" = 0 ] && [ "$s" = 0 ]
}

# Forget the stored host keys of a box's names (a new card has a new key).
forget_keys() { # names...
	local n
	for n in "$@"; do
		[ -n "$n" ] && ssh-keygen -R "$n" -f "$KNOWN_HOSTS" >/dev/null 2>&1 || true
	done
}

# ssh, then sudo, each with its own error. A changed host key is expected
# after a card swap: show the new fingerprint, ask, forget the old key, retry.
preflight_ssh() {
	local out tries=0
	while :; do
		if out=$(rsh true 2>&1); then break; fi
		case "$out" in
		*"IDENTIFICATION HAS CHANGED"* | *"Host key verification failed"*)
			[ $tries -eq 0 ] || die "ssh host key for $HOST still refused after removing the old one: $out"
			tries=1
			say "  The ssh host key of $HOST differs from the one stored in $KNOWN_HOSTS."
			say "  Expected after swapping in a new or reflashed card. Otherwise stop: something else may answer on $HOST."
			say "  New key: $(ssh-keyscan -t ed25519 -T 8 "$HOST" 2>/dev/null | ssh-keygen -lf - 2>/dev/null || echo '(ssh-keyscan failed)')"
			local ans=n
			if [ "$YES" = yes ]; then
				case "$HOST" in
				"$WANT" | "$WANT".* | "$HOST_SPARE" | "$HOST_SPARE".*) ans=y; say "  --yes: accepting, $HOST is $WANT or the spare" ;;
				*) say "  --yes only accepts a changed key for $WANT or $HOST_SPARE names; asking." ;;
				esac
			fi
			if [ "$ans" != y ]; then read -r -p "  Forget the old key and trust the new one? [y/N] " ans || ans=n; fi
			[ "$ans" = y ] || die "host key not accepted; nothing changed"
			forget_keys "$HOST" "$WANT" "$WANT.$TAILNET_DOMAIN" "$HOST_SPARE" "$HOST_SPARE.$TAILNET_DOMAIN"
			say "  removed the old keys; retrying"
			;;
		*"Permission denied"*) die "ssh authentication to $SSH_USER@$HOST failed (key not accepted): $out" ;;
		*) die "ssh to $SSH_USER@$HOST failed (connection): $out" ;;
		esac
	done
	rsh 'sudo -n true' >/dev/null 2>&1 || die "connected to $HOST, but passwordless sudo failed"
}

# ----------------------------------------------------------------------------
provision() {
	local want=$WANT
	step "Preflight $HOST as $want$([ "$DRY" = yes ] && echo ' (dry run)')"
	preflight_ssh
	rsh 'snap model --assertion | grep -q "^model: ubuntu-core"' || die "$HOST is not Ubuntu Core"
	ok "ssh, sudo, Ubuntu Core"

	step "Hostname"
	local cur; cur=$(rsh hostname)
	if [ "$cur" != "$want" ]; then
		act "hostname $cur -> $want" rsh "sudo snap set system system.hostname=$want"
	else ok "hostname $want"; fi

	step "System settings"
	local v
	# Staggered so the two boxes never update (and restart services) at once.
	local win=03:00-05:00
	case "$ROLE" in red) win=03:00-04:00 ;; yellow) win=04:00-05:00 ;; esac
	v=$(rsh 'snap get system refresh.timer 2>/dev/null' || true)
	[ "$v" = "$win" ] && ok "refresh.timer $win" || act "refresh.timer $v -> $win" rsh "sudo snap set system refresh.timer=$win"
	v=$(rsh 'snap get system watchdog.runtime-timeout 2>/dev/null; snap get system watchdog.shutdown-timeout 2>/dev/null' | tr '\n' ' ' || true)
	[ "$v" = "60s 60s " ] && ok "watchdog" || act "watchdog 60s/60s" rsh 'sudo snap set system watchdog.runtime-timeout=60s watchdog.shutdown-timeout=60s'
	if [ -n "$TIMEZONE" ]; then
		v=$(rsh 'timedatectl show -p Timezone --value')
		[ "$v" = "$TIMEZONE" ] && ok "timezone" || act "timezone $TIMEZONE" rsh "sudo timedatectl set-timezone $TIMEZONE"
	fi

	step "Snaps"
	# docker: adguardhome-sync on yellow, the log shipper on both.
	local snaps="adguard-home tailscale docker"
	local s
	for s in $snaps; do
		if rsh "snap list $s >/dev/null 2>&1"; then ok "snap $s"
		else act "snap install $s" rsh "sudo snap install $s"; fi
	done

	step "node-exporter (metrics for Prometheus, port 9100)"
	if rsh "snap list node-exporter >/dev/null 2>&1"; then ok "snap node-exporter"
	else act "snap install node-exporter" rsh "sudo snap install node-exporter"; fi
	local plug
	for plug in hardware-observe mount-observe network-observe system-observe; do
		if rsh "snap connections node-exporter 2>/dev/null | grep -q '^$plug .*:$plug '"; then ok "node-exporter:$plug connected"
		else act "connect node-exporter:$plug" rsh "sudo snap connect node-exporter:$plug && sudo snap restart node-exporter >/dev/null"; fi
	done

	step "systemd-resolved stub off (frees port 53 for AdGuard)"
	if printf '[Resolve]\n# Free port 53 for AdGuard Home. /etc/resolv.conf (read-only on Core) still points at 127.0.0.53, which AdGuard now answers.\nDNSStubListener=no\n' |
		put_file /etc/systemd/resolved.conf.d/adguardhome.conf 644 "resolved drop-in"; then
		act "restart systemd-resolved" rsh 'sudo systemctl restart systemd-resolved'
	fi

	step "Tailscale"
	local state
	state=$(rsh 'tailscale status --json 2>/dev/null' | json 'print(d.get("BackendState",""))' 2>/dev/null || true)
	if [ "$state" != Running ]; then
		if [ "$DRY" = yes ]; then say "  WOULD: tailscale up with the deploy key as $want"; echo x >>"$CHANGE_LOG"
		else
			say "  DO: tailscale up with the deploy key as $want"
			secret "$ADBOX_REF_TS_AUTHKEY" "Tailscale auth key" |
				rsh "sudo sh -c 'umask 077; cat > /var/snap/tailscale/common/authkey; tailscale up --auth-key=file:/var/snap/tailscale/common/authkey --accept-dns=false --hostname=$want; rc=\$?; rm -f /var/snap/tailscale/common/authkey; exit \$rc'"
			echo x >>"$CHANGE_LOG"
		fi
	else ok "tailscale running"; fi
	local self_json self_host self_dns self_id
	if [ "$DRY" = yes ] && [ "$state" != Running ]; then self_json='{}'; else self_json=$(rsh 'tailscale status --json'); fi
	self_host=$(json 'print((d.get("Self") or {}).get("HostName",""))' <<<"$self_json")
	self_dns=$(json 'print((d.get("Self") or {}).get("DNSName","").rstrip("."))' <<<"$self_json")
	self_id=$(json 'print((d.get("Self") or {}).get("ID",""))' <<<"$self_json")
	if [ -n "$self_host" ] && [ "$self_host" != "$want" ]; then
		act "tailscale hostname $self_host -> $want" rsh "sudo tailscale set --hostname=$want"
	fi
	# Tailscale API: duplicate name, key expiry, machine name.
	if [ "${ADBOX_SKIP_TS_API:-}" = 1 ]; then
		say "  skipped Tailscale API checks (ADBOX_SKIP_TS_API=1)"
	elif [ -n "$self_id" ]; then
		local devs
		if devs=$(ts_api GET "/tailnet/-/devices?fields=all"); then
			local me
			me=$(json "x=[v for v in d['devices'] if v.get('nodeId')=='$self_id']; print(json.dumps(x[0]) if x else '')" <<<"$devs")
			[ -n "$me" ] || die "this box (node $self_id) not found through the Tailscale API"
			local me_id me_name me_exp
			me_id=$(json 'print(d["id"])' <<<"$me")
			me_name=$(json 'print(d["name"].split(".")[0])' <<<"$me")
			me_exp=$(json 'print(d.get("keyExpiryDisabled"))' <<<"$me")
			if [ "$ROLE" != spare ]; then
				local dup
				dup=$(json "print('\n'.join('\t'.join([v['id'],v['name'],v.get('lastSeen',''),str(v.get('connectedToControl'))]) for v in d['devices'] if v['name'].split('.')[0]=='$want' and v.get('nodeId')!='$self_id'))" <<<"$devs")
				if [ -n "$dup" ]; then
					local did dname dseen dconn
					IFS=$'\t' read -r did dname dseen dconn <<<"$dup"
					say "  another device holds the name $want: $dname, last seen $dseen, online $dconn"
					[ "$dconn" = True ] && die "that device is online. Is the old box still running? Not touching it."
					if [ "$DRY" = yes ]; then say "  WOULD: ask, then delete $dname from the tailnet"; echo x >>"$CHANGE_LOG"
					else
						local ans=n
						if [ "$YES" = yes ]; then ans=y; else read -r -p "  Delete the old $dname from the tailnet? [y/N] " ans || ans=n; fi
						[ "$ans" = y ] || die "left the old device; this box keeps the name $me_name"
						act "delete old device $dname" ts_api DELETE "/device/$did" >/dev/null
					fi
				fi
			fi
			if [ "$me_name" != "$want" ]; then
				act "tailscale machine name $me_name -> $want" ts_api POST "/device/$me_id/name" "{\"name\":\"$want\"}" >/dev/null
				# The spare names now point at nothing; start the next spare clean.
				if [ "$DRY" = no ] && [ "$me_name" = "$HOST_SPARE" ]; then forget_keys "$HOST_SPARE" "$HOST_SPARE.$TAILNET_DOMAIN"; fi
			else ok "tailscale name $want ($self_dns)"; fi
			if [ "$me_exp" != True ]; then
				act "disable key expiry" ts_api POST "/device/$me_id/key" '{"keyExpiryDisabled":true}' >/dev/null
			else ok "key expiry disabled"; fi
		else
			say "  WARNING: Tailscale API not reachable with the stored credential: check the name and key expiry in the admin console"
		fi
	fi

	step "AdGuard Home"
	local configured=no
	if agh "$HOST" GET /control/status >/dev/null 2>&1; then configured=yes; ok "AdGuard configured"
	elif [ "$ROLE" = spare ]; then ok "spare: AdGuard left unconfigured"
	else
		load_agh
		local body
		body=$(python3 -c 'import json,sys; print(json.dumps({"web":{"ip":"0.0.0.0","port":80},"dns":{"ip":"0.0.0.0","port":53},"username":sys.argv[1],"password":sys.stdin.read().rstrip("\n")}))' "$AGH_USER" <<<"$AGH_PASS")
		if [ "$DRY" = yes ]; then say "  WOULD: AdGuard initial setup (web :80, DNS :53, admin user)"; echo x >>"$CHANGE_LOG"
		else
			say "  DO: AdGuard initial setup (web :80, DNS :53, admin user)"
			printf '%s' "$body" | curl -sf -m 30 -X POST -H 'Content-Type: application/json' --data-binary @- "http://$HOST:3000/control/install/configure" >/dev/null ||
				die "AdGuard initial setup failed (is http://$HOST:3000 up?)"
			echo x >>"$CHANGE_LOG"
			local i; for i in $(seq 1 30); do agh "$HOST" GET /control/status >/dev/null 2>&1 && break; sleep 2; done
			configured=yes
		fi
	fi
	[ "$ROLE" = spare ] && { summary; return; }

	load_agh
	printf 'AGH_USER=%s\nAGH_PASS=%s\n' "$AGH_USER" "$AGH_PASS" | put_file /root/adbox/agh.env 600 "AdGuard credentials for reconcile" || true

	step "Static IP + reconcile scripts"
	# Before the scripts: they read it.
	printf "HOST_RED='%s'\nHOST_YELLOW='%s'\nTAILNET_DOMAIN='%s'\nMONITORING_HOST='%s'\nADMIN_NAME='%s'\n" \
		"$HOST_RED" "$HOST_YELLOW" "$TAILNET_DOMAIN" "$MONITORING_HOST" "$ADMIN_NAME" |
		put_file /root/adbox/adbox.conf 644 "adbox.conf" || true
	local units=no f
	for f in adbox-static-ip.sh adbox-reconcile.sh; do
		put_file "/root/adbox/$f" 755 "$f" <"$SCRIPTS/$f" || true
	done
	for f in adbox-static-ip.service adbox-static-ip.timer; do
		put_file "/etc/systemd/system/$f" 644 "$f" <"$SCRIPTS/$f" && units=yes
	done
	[ "$units" = yes ] && act "systemctl daemon-reload" rsh 'sudo systemctl daemon-reload'
	if rsh 'systemctl is-enabled adbox-static-ip.timer >/dev/null 2>&1 && systemctl is-active adbox-static-ip.timer >/dev/null 2>&1'; then ok "timer enabled"
	else act "enable adbox-static-ip.timer" rsh 'sudo systemctl enable --now adbox-static-ip.timer'; fi

	step "Log shipping (Alloy in Docker -> Loki over Tailscale)"
	if put_file "$ALLOY_DIR/config.alloy" 644 "adbox-alloy.alloy" <"$SCRIPTS/adbox-alloy.alloy"; then
		[ "$DRY" = yes ] || act "restart adbox-alloy (new config; reconcile creates it if missing)" rsh 'sudo docker restart adbox-alloy >/dev/null 2>&1 || true'
	fi
	# AdGuard writes its query log file only when its in-memory buffer is full
	# (size_memory, default 1000 queries), so at a quiet site a query could reach
	# Loki hours late. 1 = append every query at once.
	local yml=/var/snap/adguard-home/current/AdGuardHome.yaml sm
	sm=$(rsh "sudo awk '/^querylog:/{q=1;next} q&&/^[^ ]/{q=0} q&&/size_memory:/{print \$2}' $yml")
	if [ "$sm" = 1 ]; then ok "AdGuard querylog size_memory 1"
	else act "AdGuard querylog size_memory $sm -> 1 (AdGuard restarts, ~3 s)" rsh "sudo sh -c 'snap stop adguard-home >/dev/null && sed -i \"/^querylog:/,/^[^ ]/s/^  size_memory: .*/  size_memory: 1/\" $yml && snap start adguard-home >/dev/null'"; fi

	# Admin port 3080: 8080 is adguardhome-sync's API on yellow (AdGuard fails to start there).
	step "Unblock page (http://unblock.home; Caddy on :80, AdGuard admin moved to 127.0.0.1:3080)"
	put_file "$UNBLOCK_DIR/app.py" 644 "unblock app.py" <"$SCRIPTS/unblock/app.py" && [ "$DRY" = no ] &&
		act "restart adbox-unblock (new app)" rsh 'sudo docker restart adbox-unblock >/dev/null 2>&1 || true'
	put_file "$UNBLOCK_DIR/Caddyfile" 644 "unblock Caddyfile" <"$SCRIPTS/unblock/Caddyfile" && [ "$DRY" = no ] &&
		act "restart adbox-caddy (new Caddyfile)" rsh 'sudo docker restart adbox-caddy >/dev/null 2>&1 || true'
	printf 'AGH_USER=%s\nAGH_PASS=%s\n' "$AGH_USER" "$AGH_PASS" | put_file "$UNBLOCK_DIR/conf/agh.env" 600 "AdGuard credentials for the unblock app" || true
	# PIN: read from the secret store, or generated once into it; never printed. The box keeps only salt:sha256(salt+PIN); the salt is per box.
	local pin
	if ! pin=$($ADBOX_SECRET_READ "$ADBOX_REF_PIN" 2>/dev/null) || [ -z "$pin" ]; then
		if [ "$DRY" = yes ]; then say "  WOULD: create the unblock PIN in the secret store (6 digits)"; echo x >>"$CHANGE_LOG"; pin=000000
		else
			[ -n "${ADBOX_PIN_STORE_CMD:-}" ] || die "no unblock PIN at ADBOX_REF_PIN: create it there, or set ADBOX_PIN_STORE_CMD"
			pin=$(python3 -c 'import secrets; print("%06d" % secrets.randbelow(10**6))')
			printf %s "$pin" | bash -c "$ADBOX_PIN_STORE_CMD" >/dev/null || die "cannot store the unblock PIN in the secret store"
			act "created the unblock PIN in the secret store" true
		fi
	fi
	local salt; salt=$(printf 'adbox-unblock-%s' "$ROLE" | shasum -a 256 | cut -c1-16)
	printf '%s:%s\n' "$salt" "$(printf '%s%s' "$salt" "$pin" | shasum -a 256 | cut -d' ' -f1)" | put_file "$UNBLOCK_DIR/conf/pin.hash" 600 "PIN hash" || true
	pin=""
	if rsh "sudo test -s $UNBLOCK_DIR/conf/app.secret"; then ok "app secret present"
	else act "generate the app's CSRF secret on the box" rsh "sudo sh -c 'umask 077; mkdir -p $UNBLOCK_DIR/conf; head -c 32 /dev/urandom | base64 > $UNBLOCK_DIR/conf/app.secret'"; fi
	local hook
	if [ -n "${ADBOX_REF_WEBHOOK:-}" ] && hook=$($ADBOX_SECRET_READ "$ADBOX_REF_WEBHOOK" 2>/dev/null) && [ -n "$hook" ]; then
		printf '%s\n' "$hook" | put_file "$UNBLOCK_DIR/conf/webhook.secret" 600 "n8n webhook secret" || true
	else say "  NOTE: no webhook secret (ADBOX_REF_WEBHOOK): requests are saved but $ADMIN_NAME gets no message"; fi
	hook=""
	local yml=/var/snap/adguard-home/current/AdGuardHome.yaml addr
	addr=$(rsh "sudo sed -n 's/^  address: *//p' $yml | head -n 1")
	if [ "$addr" = 127.0.0.1:3080 ]; then ok "AdGuard admin on 127.0.0.1:3080 (Caddy serves :80)"
	else
		act "AdGuard admin $addr -> 127.0.0.1:3080, then Caddy on :80 (AdGuard restarts, ~3 s)" rsh "sudo sh -c 'snap stop adguard-home >/dev/null && sed -i \"s/^  address: .*/  address: 127.0.0.1:3080/\" $yml && snap start adguard-home >/dev/null; sleep 5; if ! snap services adguard-home | grep -q \" active\"; then sed -i \"s/^  address: .*/  address: $addr/\" $yml; snap start adguard-home; echo ROLLED BACK; exit 1; fi; sh /root/adbox/adbox-reconcile.sh >/dev/null 2>&1; true'" || die "AdGuard did not start on 127.0.0.1:3080; put back on $addr"
	fi

	step "Login banner"
	put_file /root/adbox/adbox-motd.sh 755 "adbox-motd.sh" <"$SCRIPTS/adbox-motd.sh" || true
	# An empty file of the same name in /etc/motd.d overrides Ubuntu Core's
	# /usr/lib/motd.d/50-default (the generic "pre-built image" text).
	printf '' | put_file /etc/motd.d/50-default 644 "empty motd override" || true
	# stdin from /dev/null: the banner must never read the login's terminal.
	local hook='[ -n "$SSH_TTY" ] && sudo -n sh /root/adbox/adbox-motd.sh </dev/null 2>/dev/null  # adbox banner (provision.sh)'
	if rsh "grep -qxF '$hook' ~/.profile"; then ok "banner hook in ~/.profile"
	else act "set the banner hook in ~/.profile" rsh "sed -i '/# adbox banner (provision.sh)\$/d' ~/.profile && printf '%s\\n' '$hook' >> ~/.profile"; fi

	local yellow=$HOST_YELLOW.$TAILNET_DOMAIN
	if [ "$ROLE" = red ] && [ "$configured" = yes ]; then
		step "$HOST_RED settings"
		if agh_empty "$HOST"; then
			if ysh "$yellow" 'sudo -n docker ps >/dev/null' 2>/dev/null &&
				agh "$yellow" GET /control/status >/dev/null 2>&1 && ! agh_empty "$yellow"; then
				local red_ts; red_ts=$(rsh 'tailscale ip -4' | head -n 1)
				act "pause adguardhome-sync on $HOST_YELLOW" ysh "$yellow" 'sudo docker stop adguardhome-sync >/dev/null 2>&1 || true'
				if [ "$DRY" = yes ]; then say "  WOULD: seed $HOST_RED from $HOST_YELLOW with a one-shot adguardhome-sync"; echo x >>"$CHANGE_LOG"
				else
					say "  DO: seed $HOST_RED ($red_ts) from $HOST_YELLOW with a one-shot adguardhome-sync"
					printf 'ORIGIN_URL=http://127.0.0.1\nORIGIN_USERNAME=%s\nORIGIN_PASSWORD=%s\nREPLICA1_URL=http://%s\nREPLICA1_USERNAME=%s\nREPLICA1_PASSWORD=%s\nAPI_PORT=0\n' \
						"$AGH_USER" "$AGH_PASS" "$red_ts" "$AGH_USER" "$AGH_PASS" |
						ysh "$yellow" "sudo sh -c 'umask 077; cat > $SYNC_DIR/seed.env; docker run --rm --network host --env-file $SYNC_DIR/seed.env $SYNC_IMAGE run 2>&1 | grep -E \"Sync done|ERROR\"; rm -f $SYNC_DIR/seed.env'"
					echo x >>"$CHANGE_LOG"
				fi
				act "resume sync on $HOST_YELLOW (reconcile repoints it at the new red)" ysh "$yellow" 'sudo systemctl start adbox-static-ip.service'
			else
				local src; src=$(ls -t "$BACKUPS/$HOST_RED"-*.json 2>/dev/null | head -n 1 || true)
				local tmp; tmp=$(mktemp)
				if [ -n "$src" ]; then say "  $HOST_YELLOW unavailable: restoring from $src"; cp "$src" "$tmp"
				else say "  $HOST_YELLOW unavailable and no backup: applying the repo baseline"; baseline_json >"$tmp"; fi
				apply_settings "$HOST" "$tmp"
				rm -f "$tmp"
			fi
		else ok "$HOST_RED already has its settings"; fi
	fi

	if [ "$ROLE" = yellow ] && [ "$configured" = yes ]; then
		step "adguardhome-sync on $HOST_YELLOW"
		local red_ts
		red_ts=$(rsh "tailscale ip -4 $HOST_RED 2>/dev/null" | head -n 1 || true)
		case "$red_ts" in 100.*) ;; *) die "$HOST_RED not on the tailnet; provision red first" ;; esac
		local envbody
		envbody=$(printf 'ORIGIN_URL=http://%s\nORIGIN_USERNAME=%s\nORIGIN_PASSWORD=%s\nREPLICA1_URL=http://127.0.0.1\nREPLICA1_USERNAME=%s\nREPLICA1_PASSWORD=%s\nCRON=*/10 * * * *\nRUN_ON_START=true\n' \
			"$red_ts" "$AGH_USER" "$AGH_PASS" "$AGH_USER" "$AGH_PASS")
		local recreate=no
		# Compare sorted, so the key order of an older file doesn't count as a change.
		if printf '%s\n' "$envbody" | sort | rsh "sudo sh -c 'umask 077; t=\$(mktemp); cat > \$t; sort $SYNC_DIR/sync.env 2>/dev/null | cmp -s - \$t; rc=\$?; rm -f \$t; [ \$rc -ne 0 ]'"; then
			printf '%s\n' "$envbody" | put_file "$SYNC_DIR/sync.env" 600 "sync.env" || true
			recreate=yes
		else ok "sync.env up to date"; fi
		local net
		net=$(rsh "sudo docker inspect -f '{{.HostConfig.NetworkMode}} {{.State.Running}}' adguardhome-sync 2>/dev/null" || true)
		[ "$net" = "host true" ] || recreate=yes
		if [ "$recreate" = yes ]; then
			act "(re)create adguardhome-sync (host network, env file)" rsh "sudo sh -c 'docker rm -f adguardhome-sync >/dev/null 2>&1; docker run -d --name adguardhome-sync --restart unless-stopped --network host --env-file $SYNC_DIR/sync.env $SYNC_IMAGE run >/dev/null'"
		else ok "adguardhome-sync running on host network"; fi
	fi

	if [ -s "$CHANGE_LOG" ] && [ "$DRY" = no ]; then
		step "Run static IP + reconcile now"
		rsh 'sudo systemctl start adbox-static-ip.service' || say "  WARNING: adbox-static-ip.service failed, see: sudo journalctl -u adbox-static-ip -n 30"
	fi
	summary
}

summary() {
	CHANGES=$(wc -l <"$CHANGE_LOG" | tr -d " ")
	step "Checks"
	local ips; ips=$(rsh "ip -4 -o addr show dev end0 | sed -n 's/.* inet \([0-9.\/]*\) .*/\1/p' | tr '\n' ' '")
	say "  end0: $ips"
	if [ "$ROLE" != spare ]; then
		local q
		for q in example.com foxnews.com unblock.home; do
			say "  dig $q: $(dig +short +time=3 +tries=1 @"$HOST" "$q" A | head -n 1)"
		done
		say "  timer: $(rsh 'systemctl is-active adbox-static-ip.timer' || true)"
		say "  last run: $(rsh 'sudo journalctl -u adbox-static-ip -o cat -n 50 --no-pager' | grep -E 'keeping|taking|ERROR' | tail -n 1 || true)"
		say "  reconcile: $(rsh 'sudo journalctl -t adbox-reconcile -o cat -n 3 --no-pager' | tail -n 1 || true)"
	fi
	if [ "$ROLE" = yellow ]; then
		say "  sync: $(rsh 'sudo docker logs --since 30m adguardhome-sync 2>&1' | grep -oE 'Sync done|ERROR.*' | tail -n 1 | cut -c1-120 || true)"
	fi
	say ""
	if [ "$DRY" = yes ]; then say "Dry run: $CHANGES change(s) planned."; else say "Done: $CHANGES change(s) made."; fi
}

# ----------------------------------------------------------------------------
[ $# -ge 1 ] || die "usage: provision.sh <ssh-host> <red|yellow|spare> [--dry-run] [--yes] | provision.sh backup [<host>]"
if [ "$1" = backup ]; then load_config; backup "${2:-}"; exit 0; fi
[ $# -ge 2 ] || die "usage: provision.sh <ssh-host> <red|yellow|spare> [--dry-run] [--yes]"
HOST=$1 ROLE=$2; shift 2
case "$ROLE" in red | yellow | spare) ;; *) die "role must be red, yellow or spare" ;; esac
for a in "$@"; do
	case "$a" in
	--dry-run) DRY=yes ;;
	--yes) YES=yes ;;
	*) die "unknown option $a" ;;
	esac
done
load_config
case "$ROLE" in red) WANT=$HOST_RED ;; yellow) WANT=$HOST_YELLOW ;; spare) WANT=$HOST_SPARE ;; esac
provision
