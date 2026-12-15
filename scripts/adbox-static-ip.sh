#!/bin/sh
# adbox-static-ip: give this box a fixed IPv4 address on top of its DHCP one.
#
# The boxes take a DHCP address first, then pick a fixed pair low in the same
# subnet: the first two consecutive free addresses from .3 upward. The red box
# takes the lower one (slot 0), the yellow box the higher (slot 1). Their host
# names come from /root/adbox/adbox.conf, written by provision.sh.
#
# The fixed address goes in /etc/netplan/60-adbox-static.yaml as an extra
# address on end0. DHCP stays on. Revert: delete that file, `netplan apply`.
#
# Installed at /root/adbox/adbox-static-ip.sh, run by adbox-static-ip.timer.
# Exits non-zero and changes nothing when anything is unclear.
set -u
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin

IFACE=${ADBOX_IFACE:-end0}
FILE=/etc/netplan/60-adbox-static.yaml
CONF=/root/adbox/adbox.conf
START=${ADBOX_SCAN_START:-3}
TAG=adbox-static-ip

log() {
	echo "$*"
	# Under systemd stdout already reaches the journal.
	if [ -z "${INVOCATION_ID:-}" ] && command -v logger >/dev/null 2>&1; then
		logger -t "$TAG" -- "$*"
	fi
}
die() { log "ERROR: $*; no change made"; exit 1; }

[ "$(id -u)" = 0 ] || die "must run as root"

[ -r "$CONF" ] || die "$CONF missing (run provision.sh)"
. "$CONF"
case "$(hostname)" in
"$HOST_RED") SLOT=0 PEER=$HOST_YELLOW ;;
"$HOST_YELLOW") SLOT=1 PEER=$HOST_RED ;;
*) die "hostname $(hostname) is neither $HOST_RED nor $HOST_YELLOW" ;;
esac

ip2int() {
	IFS=. read -r a b c d <<EOF
$1
EOF
	echo $(((a << 24) | (b << 16) | (c << 8) | d))
}
int2ip() {
	echo "$((($1 >> 24) & 255)).$((($1 >> 16) & 255)).$((($1 >> 8) & 255)).$(($1 & 255))"
}

netplan_apply() {
	netplan apply || die "netplan apply failed"
}

# --- What DHCP gave us -------------------------------------------------------
dyn=$(ip -4 -o addr show dev "$IFACE" | sed -n 's/.* inet \([0-9.]*\)\/\([0-9]*\) .*dynamic.*/\1 \2/p')
[ -n "$dyn" ] || die "no DHCP IPv4 address on $IFACE yet"
[ "$(echo "$dyn" | wc -l)" -eq 1 ] || die "more than one DHCP address on $IFACE: $(echo $dyn)"
set -- $dyn
DHCP_IP=$1 PREFIX=$2
GW=$(ip -4 route show default dev "$IFACE" | sed -n 's/^default via \([0-9.]*\).*/\1/p' | head -n 1)
[ -n "$GW" ] || die "no default gateway on $IFACE"
[ "$PREFIX" -ge 16 ] && [ "$PREFIX" -le 29 ] || die "prefix /$PREFIX is outside /16../29"

MASK=$(((0xffffffff << (32 - PREFIX)) & 0xffffffff))
DHCP_N=$(ip2int "$DHCP_IP")
NET=$((DHCP_N & MASK))
BCAST=$((NET | (~MASK & 0xffffffff)))
GW_N=$(ip2int "$GW")
[ $((GW_N & MASK)) -eq "$NET" ] || die "gateway $GW is outside $(int2ip $NET)/$PREFIX"
in_subnet() { [ $(($1 & MASK)) -eq "$NET" ] && [ "$1" -ne "$NET" ] && [ "$1" -ne "$BCAST" ]; }

log "$IFACE: DHCP $DHCP_IP/$PREFIX, gateway $GW, net $(int2ip $NET)/$PREFIX, role $(hostname) slot $SLOT"

# Does someone else answer on this address? ARP catches hosts that drop ping.
WHO=""
answers() {
	WHO=""
	ip neigh flush to "$1" dev "$IFACE" 2>/dev/null
	ping -c 1 -W 1 -I "$IFACE" "$1" >/dev/null 2>&1
	st=$(ip neigh show to "$1" dev "$IFACE")
	case "$st" in
	*FAILED* | *INCOMPLETE* | "") return 1 ;;
	*lladdr*) WHO=$(echo "$st" | sed -n 's/.*lladdr \([0-9a-f:]*\).*/\1/p'); return 0 ;;
	esac
	return 1
}

# --- Addresses that are ours or the peer's: they count as free ---------------
OURS=$(ip -4 -o addr show | sed -n 's/.* inet \([0-9.]*\)\/.*/\1/p')
# Tailscale only shows the peer's LAN address (CurAddr) once the two have a
# direct path, so ping it first. That gives the peer's DHCP address; its MAC
# then identifies any other address the peer holds (its fixed one).
tailscale ping -c 2 --timeout 3s "$PEER" >/dev/null 2>&1
PEER_IPS=$(tailscale status --json 2>/dev/null |
	sed -n "/\"HostName\": *\"$PEER\"/,/\"CurAddr\"/p" |
	grep -o '"[0-9][0-9.]*:[0-9]*"' | sed 's/"//g; s/:.*//' | sort -u)
peer_lan="" PEER_MAC=""
for p in $PEER_IPS; do in_subnet "$(ip2int "$p")" && peer_lan="$peer_lan $p"; done
for p in $peer_lan; do
	if answers "$p"; then PEER_MAC=$WHO; break; fi
done
if [ -n "$PEER_MAC" ]; then
	log "peer $PEER is on$peer_lan (MAC $PEER_MAC)"
else
	log "peer $PEER not seen on this LAN (tailscale:${peer_lan:- none}); only this box's slot is safe"
fi
in_list() {
	x=$1; shift
	for o in "$@"; do [ "$o" = "$x" ] && return 0; done
	return 1
}

# --- Keep the address we already have, if it still fits ---------------------
if [ -f "$FILE" ]; then
	cur=$(sed -n 's/.*- *"*\([0-9.]*\)\/\([0-9]*\).*/\1 \2/p' "$FILE" | head -n 1)
	keep=no
	if [ -n "$cur" ]; then
		set -- $cur
		c_n=$(ip2int "$1")
		if [ "$2" = "$PREFIX" ] && in_subnet "$c_n" && [ "$c_n" -lt "$DHCP_N" ]; then
			if ip -4 -o addr show dev "$IFACE" | grep -q " inet $1/"; then
				keep=yes
			elif answers "$1"; then
				log "existing $1 is now answered by $WHO, rescanning"
			else
				keep=yes
			fi
		else
			log "existing $1/$2 no longer fits $(int2ip $NET)/$PREFIX, rescanning"
		fi
	fi
	if [ "$keep" = yes ]; then
		if ! ip -4 -o addr show dev "$IFACE" | grep -q " inet $1/"; then
			log "re-applying existing $1/$PREFIX"
			netplan_apply
		fi
		log "keeping $1/$PREFIX"
		exit 0
	fi
	rm -f "$FILE"
	netplan_apply
	OURS=$(ip -4 -o addr show | sed -n 's/.* inet \([0-9.]*\)\/.*/\1/p')
fi

# --- Scan for the first free pair --------------------------------------------
LIMIT=$DHCP_N
n=$((NET + START))
pick=""
while [ $((n + 1)) -lt "$LIMIT" ] && [ $((n + 1)) -lt "$BCAST" ]; do
	a=$(int2ip $n) b=$(int2ip $((n + 1)))
	if [ "$n" -eq "$GW_N" ]; then log "skip $a: gateway"; n=$((n + 1)); continue; fi
	if [ $((n + 1)) -eq "$GW_N" ]; then log "skip $a+$b: $b is the gateway"; n=$((n + 2)); continue; fi
	used="" i=0
	for x in $a $b; do
		# This box or the peer may hold an address of the pair, but only
		# in its own slot: otherwise both would end up wanting it.
		if in_list "$x" $OURS; then
			if [ "$i" -eq "$SLOT" ]; then
				log "  $x is this box (slot $SLOT): counts as free"
			else
				used=$x WHO="this box, wrong slot"; break
			fi
		elif in_list "$x" $peer_lan || { answers "$x" && [ -n "$PEER_MAC" ] && [ "$WHO" = "$PEER_MAC" ]; }; then
			if [ "$i" -ne "$SLOT" ]; then
				log "  $x is $PEER (slot $((1 - SLOT))): counts as free"
			else
				used=$x WHO="$PEER, wrong slot"; break
			fi
		elif [ -n "$WHO" ]; then
			used=$x
			break
		fi
		i=$((i + 1))
	done
	if [ -z "$used" ]; then
		pick=$n
		log "pair $a+$b is free"
		break
	fi
	log "pair $a+$b rejected: $used is taken ($WHO)"
	# A pair starting at $used can only work if this box or the peer holds it.
	case "$WHO" in
	*"wrong slot") n=$((n + 1)) ;;
	*) if [ "$used" = "$a" ]; then n=$((n + 1)); else n=$((n + 2)); fi ;;
	esac
done
[ -n "$pick" ] || die "no free pair between $(int2ip $((NET + START))) and $DHCP_IP"

MINE=$(int2ip $((pick + SLOT)))
log "taking $MINE/$PREFIX (slot $SLOT)"

tmp="$FILE.tmp.$$"
(
	umask 077
	cat >"$tmp" <<EOF
# Written by adbox-static-ip ($(date -u +%Y-%m-%dT%H:%M:%SZ)). Extra fixed
# address next to DHCP. Delete this file and run 'netplan apply' to revert.
network:
  version: 2
  ethernets:
    $IFACE:
      addresses:
        - $MINE/$PREFIX
EOF
) || die "cannot write $tmp"
mv "$tmp" "$FILE"
if ! netplan apply; then
	rm -f "$FILE"
	netplan apply
	die "netplan apply failed with $MINE, file removed"
fi
sleep 2
if ip -4 -o addr show dev "$IFACE" | grep -q " inet $MINE/"; then
	log "done: $IFACE has $MINE/$PREFIX and DHCP $DHCP_IP"
else
	rm -f "$FILE"
	netplan apply
	die "$MINE did not appear on $IFACE after netplan apply, file removed"
fi
