#!/bin/sh
# adbox-motd: short status banner for interactive ssh logins. ~/.profile of
# the login user runs it through sudo (login shells only, so `ssh host cmd`,
# scp and provision.sh stay silent and fast). /etc/motd.d/50-default (empty)
# hides Ubuntu Core's generic welcome text. Installed by provision.sh at
# /root/adbox/adbox-motd.sh. Must stay fast (~0.6 s) and never fail the login:
# every value falls back to "?".
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin
# Only commands that could hang get timeout (it costs ~130 ms per call here).
q() { v=$(eval "$1" 2>/dev/null | head -n 1); echo "${v:-?}"; }

host=$(hostname)
HOST_RED="" HOST_YELLOW=""
[ -r /root/adbox/adbox.conf ] && . /root/adbox/adbox.conf
case "$host" in
"$HOST_RED") role="DNS1, master config" sled=red ;;
"$HOST_YELLOW") role="DNS2, replica of $HOST_RED" sled=yellow ;;
*) role="not provisioned" sled="?" ;;
esac

fixed=$(q "sed -n 's/.*- *\"*\([0-9.]*\)\/.*/\1/p' /etc/netplan/60-adbox-static.yaml")
dhcp=$(q "ip -4 -o addr show dev end0 | sed -n 's/.* inet \([0-9.]*\)\/.*dynamic.*/\1/p'")
ts=$(timeout 2 tailscale status --json --peers=false 2>/dev/null)
tsip=$(printf '%s' "$ts" | grep -A1 -m1 '"TailscaleIPs"' | grep -oE '[0-9]+(\.[0-9]+){3}'); tsip=${tsip:-?}
tsname=$(printf '%s' "$ts" | sed -n 's/^ *"DNSName": "\([^"]*\)\.".*/\1/p' | head -n 1); tsname=${tsname:-?}
# snapd's REST API answers in ~10 ms; the snap CLI takes ~200 ms per call.
snapd() { printf 'GET %s HTTP/1.0\r\nHost: snapd\r\n\r\n' "$1" | nc -U -N -w 2 /run/snapd.socket 2>/dev/null; }
sysinfo=$(snapd /v2/system-info | grep -o '"refresh":{[^}]*}')
field() { v=$(printf '%s' "$sysinfo" | sed -n "s/.*\"$1\":\"\([^\"]*\)\".*/\1/p"); echo "${v:-?}"; }

agh=$(q "systemctl is-active snap.adguard-home.adguard-home.service")
aghv=$(snapd /v2/snaps/adguard-home | grep -o '"version":"[^"]*"' | head -n 1 | cut -d'"' -f4); aghv=${aghv:-?}

temp=$(q "awk '{printf \"%.1f C\", \$1/1000}' /sys/class/thermal/thermal_zone0/temp")
load=$(q "cut -d' ' -f1-3 /proc/loadavg")
mem=$(q "free -m | awk '/^Mem:/{printf \"%d/%d MiB\", \$3, \$2}'")
disk=$(q "df -h /writable | awk 'NR==2{print \$4\" free (\"\$5\" used)\"}'")
up=$(q "uptime -p | sed 's/^up //'")

win=$(field timer)
next=$(q "date -d '$(field next)' '+%a %H:%M'")
last=$(q "date -d '$(field last)' '+%a %b %d %H:%M'")

echo "$host | $role | $sled sled"
echo "  LAN       fixed $fixed   DHCP $dhcp"
echo "  Tailscale $tsip   $tsname"
echo "  AdGuard   $agh   $aghv   http://$fixed/  (or http://$tsname/)"
if [ "$host" = "$HOST_YELLOW" ]; then
	f=$(ls -t /var/snap/docker/common/var-lib-docker/containers/*/*-json.log 2>/dev/null | head -n 1)
	sync=$(q "tail -n 40 '$f' | grep -oE 'Sync done|ERROR[^\\\\]{0,80}' | tail -n 1")
	at=$(q "tail -n 40 '$f' | grep -E 'Sync done|ERROR' | tail -n 1 | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{5}'")
	echo "  Sync      $sync ($at UTC) from $HOST_RED, every 10 min"
fi
echo "  Health    temp $temp   load $load   mem $mem"
echo "            /writable $disk   up $up"
echo "  Updates   window $win (local)   next $next"
echo "            last refresh check $last"
echo "  Commands  journalctl -u adbox-static-ip | journalctl -t adbox-reconcile | snap changes | sudo snap revert <snap>"
