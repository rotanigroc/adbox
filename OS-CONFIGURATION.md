# OS configuration

How to set up both Pis as a self-updating AdGuard Home pair on Ubuntu Core 26. Do all of this on your bench and burn the boxes in for a week before they go to the client.

## Placeholders

| Placeholder | Meaning |
|---|---|
| `<host-a>`, `<host-b>`, `<host-spare>` | Hostname (and Tailscale machine name) of the red box, the yellow box and the spare card |
| `<tailnet-name>` | Your tailnet's name, as in `<tailnet-name>.ts.net` |
| `<lan-ip-a>`, `<lan-ip-b>` | Fixed LAN address of the red and the yellow box |
| `<box-ip>` | Any address that reaches the box you are working on |
| `<ts-ip-a>`, `<monitoring-ts-ip>` | Tailscale IP of the red box and of the monitoring host |
| `<monitoring-host>` | Tailscale machine name of the host running Prometheus, Loki, Grafana and the webhook relay |
| `<ssh-user>` | Your Ubuntu One username |
| `<admin-user>` | AdGuard Home admin username |
| `<timezone>` | The boxes' time zone, such as `Europe/Paris` |

The scripts take the same values from `adbox.env` (see `adbox.env.example`). "Admin" is whoever looks after the boxes.

| Sled colour | Hostname | Tailscale FQDN | Role | Board | Fixed LAN IP |
|---|---|---|---|---|---|
| Red (box A) | `<host-a>` | `<host-a>.<tailnet-name>.ts.net` | DNS1, primary. Holds the master AdGuard config. | Pi 4 3GB | lower of the pair (slot 0) |
| Yellow (box B) | `<host-b>` | `<host-b>.<tailnet-name>.ts.net` | DNS2, secondary. Gets a copy from `<host-a>` via adguardhome-sync. | Pi 4 2GB | higher of the pair (slot 1) |

The hostname, Tailscale name and sled colour always match, so on a phone call 'the red one' is `<host-a>`.

Reach the boxes by their Tailscale FQDN (`ssh <ssh-user>@<host-a>.<tailnet-name>.ts.net`, `http://<host-a>.<tailnet-name>.ts.net/`), never by LAN IP: the LAN changes from site to site. On each LAN the boxes give themselves a fixed address pair next to DHCP (see **8. Fixed LAN address**), called `<lan-ip-a>` and `<lan-ip-b>` below.

[V] = checked against a source or on the boxes. [I] = inferred or from memory, check it while you do it. Steps 2-7 have been done on both boxes; see **Deployed state** below.

Never write passwords, auth keys or PINs into this repo. Keep them in a secret store.

## Deployed state

- AdGuard Home **v1.0.2** (snap) on both boxes. Admin UI on port 80, DNS on port 53, all interfaces.
- Admin login: user `<admin-user>`, same password on both boxes, kept in the secret store.
- adguardhome-sync runs in Docker on `<host-b>` (container `adguardhome-sync`, `--network host`, `--restart unless-stopped`). It pulls from `<host-a>`'s Tailscale IP (`ORIGIN_URL=http://<ts-ip-a>`) and writes to `REPLICA1_URL=http://127.0.0.1`, so it keeps working when the LAN changes. The boxes don't use MagicDNS (`--accept-dns=false`), so ts.net names don't resolve on them; `adbox-reconcile` keeps the IP current instead (see **9. Everything that adjusts itself**). Its credentials are in `/var/snap/docker/common/adguardhome-sync/sync.env` (root, 0600). Docker reads the env file when the container is created, not on restart, so a changed file needs the container recreated (reconcile and `provision.sh` do that).
- Each box runs **node-exporter** (Canonical snap v1.13.1, port 9100 on all interfaces: the snap can't bind one address) with `hardware-observe`, `mount-observe`, `network-observe` and `system-observe` connected, for Prometheus on the monitoring host. Thermal: `node_thermal_zone_temp{type="cpu-thermal"}`. The SD card's data partition shows as `mountpoint="/etc/writable"` (`/writable` reports 0 free through the snap). No systemd unit metrics (the snap has no D-Bus access). `provision.sh` installs it.
- Login banner: an interactive ssh login shows a short status (role, fixed/DHCP/Tailscale addresses, AdGuard state and version, the last sync on yellow, temperature, load, memory, free space, uptime, the update window and key commands) from `/root/adbox/adbox-motd.sh`, run by a line in `~/.profile` (login shells only, so `ssh host cmd`, scp and provision.sh stay silent). An empty `/etc/motd.d/50-default` hides Ubuntu Core's generic welcome text (it overrides `/usr/lib/motd.d/50-default`). Remove both to undo.
- Updates: snaps refresh by themselves, `<host-a>` 03:00-04:00 and `<host-b>` 04:00-05:00 (local time), so the two never update at once. The adguardhome-sync image is not updated by anything (see section 7).
- Each box has the AdGuard admin login in `/root/adbox/agh.env` (root, 0600) for `adbox-reconcile`. `provision.sh` writes it from the secret store. `/root/adbox/adbox.conf` holds the host names, tailnet and monitoring host for the scripts.
- Each box has a fixed LAN address next to its DHCP one, set by `adbox-static-ip` (see **8. Fixed LAN address**).
- The resolved stub listener is off (`/etc/systemd/resolved.conf.d/adguardhome.conf`), so each box resolves its own lookups through its own AdGuard Home. If AdGuard is stopped, the box itself has no DNS until it starts again.

## 1. Before you start

- An Ubuntu One account with your SSH public key added (Ubuntu Core's first-boot setup pulls the key from it, and there is no password login). [I]
- The SSH user (`<ssh-user>`) is your Ubuntu One username, not `ubuntu` or `pi`.
- A micro-HDMI cable, screen and USB keyboard for the first boot only. [I]
- A Tailscale account and the tailnet you already use.
- Fixed addresses for both boxes. Easiest is a DHCP reservation for each Pi's MAC address, in your own router during burn-in and in the client's router on site. [I]

## 2. Flash the cards

1. In Raspberry Pi Imager pick **Raspberry Pi 4**, then the **Ubuntu Core 26** image for Raspberry Pi (under **Other specific-purpose OS > Ubuntu**). [I for the exact menu path] Both boxes run Ubuntu Core 26 (kernel 7.0.0-1024-raspi). Ubuntu Core 24 also works if 26 isn't offered.
2. Write it to both 32 GB cards, and later to the spare.
3. Don't use Imager's OS customisation settings. Ubuntu Core ignores them. [I]

## 3. First boot (each box)

1. Insert the card, connect Ethernet, screen and keyboard, then power on.
2. The first boot takes a few minutes and ends at the setup screen (console-conf). [I]
3. Choose the wired network (DHCP is fine), then enter your Ubuntu One email.
4. It shows the SSH command to use, for example `ssh <ssh-user>@<box-ip>`. Unplug the screen and keyboard from here on.
5. Log in over SSH and set the hostname straight away. console-conf leaves it as `localhost`, which makes both boxes look the same in the router and on the tailnet:

   ```sh
   sudo snap set system system.hostname=<host-a>   # <host-b> on the yellow sled
   ```

## 4. System settings (each box)

```sh
# Refresh updates overnight only (local time), staggered so the boxes never
# update at the same time: <host-a> 03:00-04:00, <host-b> 04:00-05:00
sudo snap set system refresh.timer=03:00-04:00   # 04:00-05:00 on <host-b>

# Hardware watchdog: reboot if the kernel hangs [I]
sudo snap set system watchdog.runtime-timeout=60s
sudo snap set system watchdog.shutdown-timeout=60s

# Timezone, so logs and schedules read in local time
sudo timedatectl set-timezone <timezone>
```

Check with `snap get system refresh.timer` and `snap refresh --time`. A refresh that was already scheduled before the timezone change keeps its old time, even after restarting snapd. The window applies from the next refresh on. [V]

Ubuntu Core's root filesystem is read-only, and a failed core or kernel update rolls back to the last good boot on its own. [V] There is nothing else to set for OS updates.

## 5. Install the snaps (each box)

```sh
sudo snap install adguard-home
sudo snap install tailscale
```

The `adguard-home` snap is published by AdGuard. The `tailscale` snap is Canonical's and can lag upstream by a few releases. [V]

### Tailscale

```sh
sudo tailscale up --accept-dns=false --hostname=<host-a>   # <host-b> on the yellow sled
```

- `--accept-dns=false` stops the box resolving through the tailnet. [V]
- Open the login link, approve the device, then in the Tailscale admin console **turn off key expiry** for both boxes so they never drop off the tailnet.
- Check with `tailscale status` and `tailscale ip -4`. Note each box's Tailscale IP.

## 6. Set up AdGuard Home (`<host-a>` first)

1. Check nothing else holds port 53: `sudo ss -lntup | grep ':53 '`. On Ubuntu Core 26 `systemd-resolved` holds `127.0.0.53:53` and `127.0.0.54:53`, and AdGuard then fails with `listen tcp 0.0.0.0:53: bind: address already in use`. [V] Turn the stub listener off (`/etc/systemd` is writable on Core):

   ```sh
   sudo mkdir -p /etc/systemd/resolved.conf.d
   printf '[Resolve]\nDNSStubListener=no\n' | sudo tee /etc/systemd/resolved.conf.d/adguardhome.conf
   sudo systemctl restart systemd-resolved
   ```

   `/etc` itself is read-only, so `/etc/resolv.conf` can't be pointed elsewhere. It keeps pointing at `127.0.0.53`, which AdGuard Home (bound to all addresses) now answers. The box resolves through its own AdGuard. [V]
2. Open `http://<box-ip>:3000` and run the wizard:
   - Admin web interface: all interfaces, port 80.
   - DNS server: all interfaces, port 53.
   - Create an admin user. Store the password in your secret store.

   Headless alternative (what `provision.sh` uses): `POST http://<IP>:3000/control/install/configure` with JSON `{"web":{"ip":"0.0.0.0","port":80},"dns":{"ip":"0.0.0.0","port":53},"username":"<admin-user>","password":"..."}`. Send the body from a file or stdin, not argv. `POST /control/install/check_config` first reports port conflicts. Everything below can also be set through the API on port 80 (basic auth). [V]
3. Log in at `http://<box-ip>/` and set the following.

### Settings > DNS settings

- **Upstream DNS servers** (DoH):
  ```
  https://dns.cloudflare.com/dns-query
  https://dns.quad9.net/dns-query
  ```
- **Mode:** Load-balancing. [V]
- **Fallback DNS servers:** `https://dns.google/dns-query`. [V]
- **Bootstrap DNS servers:** `1.1.1.1`, `9.9.9.9` (plain IPs). [V]
- **Rate limit:** set to `0`. Behind a router that proxies DNS (Google Nest Wifi does) every query comes from one address, so the default limit can throttle the whole site. [I]

### Settings > General settings

- **Query log retention:** 7 days, to limit SD card writes.
- **Statistics retention:** 7 days.

### Filters > Blocked services

Turn on these 22 services. Set them on `<host-a>`; adguardhome-sync copies them to `<host-b>`. [V]

- **Games:** Roblox
- **Social and chat:** 4chan, 9gag, Kik, KakaoTalk, Olvid, WhatsApp, WeChat, Weibo, Zhihu, Xiaohongshu, Mail.ru, OK, Max
- **Gambling:** Betano, Betfair, Betway, Blaze, FDJ United
- **Shopping:** Shein, Lazada
- **AI:** Meta AI

### Filters > DNS blocklists

- Keep **AdGuard DNS filter**.
- Add from the built-in list: **HaGeZi's Encrypted DNS/VPN/TOR/Proxy Bypass** (registry filter 52, `https://adguardteam.github.io/HostlistsRegistry/assets/filter_52.txt`). [V]

### Filters > Custom filtering rules

Paste the whole of [`filters/custom-rules.txt`](filters/custom-rules.txt). It holds the Fox News rules, the iCloud Private Relay rules, other US right-wing outlets, and news sites rated unreliable. Edit that file in the repo first, then paste it again, so the repo stays the record of what's blocked.

Don't block the Akamai or Fastly CDNs Fox uses, or unrelated sites break. [V] After a test visit, check the query log for Fox domains that got through.

### Filters > DNS rewrites

- `unblock.home` → both boxes' fixed LAN IPs, one entry per box (the unblock page, section 14). `adbox-reconcile.sh` keeps them current.

### Test from your laptop

```sh
dig @<host-a>.<tailnet-name>.ts.net example.com          # resolves
dig @<host-a>.<tailnet-name>.ts.net foxnews.com          # 0.0.0.0
dig @<host-a>.<tailnet-name>.ts.net roblox.com           # 0.0.0.0
dig @<host-a>.<tailnet-name>.ts.net healthcheck.adguardhome.test   # NOERROR with no records, from AdGuard itself (an upstream would say NXDOMAIN) [V]
```

## 7. `<host-b>` and sync

1. On `<host-b>`, run the same wizard with its own admin user (same password is fine), and nothing else. Sync fills in the rest.
2. Install Docker and run adguardhome-sync on `<host-b>`, pulling from `<host-a>` over Tailscale. The credentials go in an env file, never `-e` on the command line. It must live under `/var/snap/docker/common/` (the Docker snap can't see `/tmp`) and stay there, because the container is recreated from it whenever it changes. [V]

   ```sh
   sudo snap install docker
   # Write the env file from your computer with the password piped in from the secret store, for example:
   #   printf 'ORIGIN_URL=http://<ts-ip-a>\nORIGIN_USERNAME=<admin-user>\nORIGIN_PASSWORD=%s\n...' "$PW" \
   #     | ssh <ssh-user>@<host-b>.<tailnet-name>.ts.net 'sudo sh -c "umask 077; mkdir -p /var/snap/docker/common/adguardhome-sync; cat > /var/snap/docker/common/adguardhome-sync/sync.env"'
   # Keys: ORIGIN_URL, ORIGIN_USERNAME, ORIGIN_PASSWORD, REPLICA1_URL=http://127.0.0.1, REPLICA1_USERNAME,
   #       REPLICA1_PASSWORD, CRON=*/10 * * * *, RUN_ON_START=true
   sudo docker run -d --name adguardhome-sync --restart unless-stopped --network host \
     --env-file /var/snap/docker/common/adguardhome-sync/sync.env \
     ghcr.io/bakito/adguardhome-sync:latest run
   ```

3. Check the first sync with `sudo docker logs adguardhome-sync` (look for `Sync done`; don't paste the logs anywhere without checking them for secrets). Then check `<host-b>`'s filters and rules match `<host-a>`, and run the same `dig` tests against `<host-b>`.

   One expected difference: sync turns **Use private reverse DNS resolvers** off on `<host-b>`, because `<host-a>` has no **Private reverse DNS servers** entered (it uses the DHCP-provided defaults). That only affects local client names in the query log. To keep it on, enter the router's IP under Private reverse DNS servers on `<host-a>`. [V]

Make every config change on `<host-a>` only. Changes made on `<host-b>` get overwritten.

## 8. Fixed LAN address

DNS servers need fixed addresses, and the boxes move between networks, so they pick their own. `scripts/adbox-static-ip.sh` runs from `adbox-static-ip.timer` 2 minutes after boot and every hour:

1. It reads the DHCP address, prefix and gateway on `end0`.
2. It finds the other box: `tailscale ping` gives a direct path, `tailscale status --json` then shows the peer's LAN address (`CurAddr`), and its MAC (from `ip neigh`) marks any other address the peer holds.
3. It scans pairs from `.3` upward, below its own DHCP address, skipping the gateway. An address is taken if something answers ping or ARP (Ubuntu Core has no `arping`, so it pings once and then reads `ip neigh`). Addresses held by this box or the peer count as free, but only in their own slot.
4. `<host-a>` takes the lower address of the first free pair, `<host-b>` the higher. It writes `/etc/netplan/60-adbox-static.yaml` (just `addresses:` for `end0`) and runs `netplan apply`. DHCP stays on, so the box keeps its DHCP address too.
5. On later runs it keeps the address while it is still in the current subnet. If the subnet changed, or someone else now answers on it, it deletes the file and scans again. When anything is unclear it changes nothing and exits non-zero.

Files on each box: `/root/adbox/adbox-static-ip.sh` (`/var/lib` is read-only on Ubuntu Core), `/etc/systemd/system/adbox-static-ip.{service,timer}`. Logs: `sudo journalctl -u adbox-static-ip`. Run it now: `sudo systemctl start adbox-static-ip`.

`scripts/provision.sh` installs and updates all of this (see **12. Replacing a box**). By hand, first write `adbox.conf` (`provision.sh` makes the same file):

```sh
HOST_RED='<host-a>'
HOST_YELLOW='<host-b>'
TAILNET_DOMAIN='<tailnet-name>.ts.net'
MONITORING_HOST='<monitoring-host>'   # or empty
ADMIN_NAME='Admin'
```

Then:

```sh
scp scripts/adbox-static-ip.* scripts/adbox-reconcile.sh adbox.conf <ssh-user>@<host-a>.<tailnet-name>.ts.net:/tmp/
ssh <ssh-user>@<host-a>.<tailnet-name>.ts.net 'sudo install -d -m 700 /root/adbox &&
  sudo install -m 755 /tmp/adbox-static-ip.sh /tmp/adbox-reconcile.sh /root/adbox/ &&
  sudo install -m 644 /tmp/adbox.conf /root/adbox/ &&
  sudo install -m 644 /tmp/adbox-static-ip.service /tmp/adbox-static-ip.timer /etc/systemd/system/ &&
  sudo systemctl daemon-reload && sudo systemctl enable --now adbox-static-ip.timer'
```

Do `<host-a>` first, then `<host-b>`.

Revert: `sudo rm /etc/netplan/60-adbox-static.yaml && sudo netplan apply`, and `sudo systemctl disable --now adbox-static-ip.timer` so it doesn't come back.

Risk: the router doesn't know about these addresses. If its DHCP pool includes them, it could later hand one to another device. The hourly run would then see the clash and move the box, but DNS on that address breaks until the router's DNS setting is updated. Wherever the router allows it, start the DHCP pool above the pair or reserve the pair.

Tested on a /24 where another device answered on .3 and .4: `<host-a>` took .5 and `<host-b>` .6.

## 9. Everything that adjusts itself

The same timer (`adbox-static-ip.service`, 2 minutes after boot and hourly) runs `adbox-static-ip.sh`, then `/root/adbox/adbox-reconcile.sh`. Reconcile logs under the tag `adbox-reconcile` (`sudo journalctl -t adbox-reconcile`).

| Value | Where | Follows | Done by |
|---|---|---|---|
| Fixed LAN address of each box | `/etc/netplan/60-adbox-static.yaml` | The current subnet (first free pair from .3) | `adbox-static-ip.sh` |
| `unblock.home` rewrites | AdGuard on `<host-a>` (copied to yellow by sync) | each box's fixed LAN address (one entry each) | `adbox-reconcile.sh` on each box, through red's AdGuard API (red: 127.0.0.1:3080; yellow: red's Tailscale IP) |
| unblock app settings | `/var/snap/docker/common/unblock/env` | red's and the peer's admin API, the n8n webhook via the monitoring host's Tailscale IP | `adbox-reconcile.sh`, recreates `adbox-unblock` when they change |
| adguardhome-sync `ORIGIN_URL` | `sync.env` on `<host-b>` | `<host-a>`'s current Tailscale IP (`tailscale ip -4 <host-a>`), so a replaced red is picked up | `adbox-reconcile.sh` on yellow, which recreates the container when it changes |
| adguardhome-sync `REPLICA1_URL` | `sync.env` on `<host-b>` | Always `http://127.0.0.1` | `adbox-reconcile.sh` on yellow |
| Private reverse DNS servers | AdGuard | DHCP-provided defaults (nothing entered) | AdGuard itself |
| Upstream, bootstrap and fallback DNS | AdGuard | Public resolvers by name or anycast IP, the same on any network | not needed |

To add another rewrite that should point at `<host-a>`, add its name to `MANAGED_REWRITES` in `scripts/adbox-reconcile.sh` and rerun `provision.sh` for red.

Safety: while `<host-a>`'s AdGuard has no custom rules and no blocked services (a fresh replacement), reconcile on yellow stops adguardhome-sync, so an empty red can never wipe yellow. It starts sync again once red has its settings.

## 10. Monitoring and backup

**Built: Prometheus over Tailscale.** Each box runs the `node-exporter` snap on :9100 (installed by `provision.sh`). The monitoring host (`<monitoring-host>`, set up separately, not part of this repo) scrapes both boxes every 60 s by their Tailscale IPs, which a timer on that host reads from `tailscale ip -4 <host-a>` and `<host-b>` every 2 minutes. A replacement box under the same name is picked up automatically. It also asks each box for `example.com` on :53 every minute.

- Grafana dashboard **Adbox** (not in this repo). At the top are the count of firing Adbox alerts and the count of pending ones. Below that are up/down, DNS answering, CPU temperature, uptime, SD card free space, CPU, load, memory, network and reboots.
- Alerts:
  - AdboxDown: no metrics for 10 min.
  - AdboxDNSDown: the box is up but its DNS isn't answering, for 10 min.
  - AdboxHot: above 75 °C for 15 min.
  - AdboxDiskLow: `/etc/writable` below 15 % free.
  - AdboxRebootLoop: 3 or more boots in an hour.
- Thermal is `node_thermal_zone_temp{type="cpu-thermal"}`. Disk is `mountpoint="/etc/writable"`, because `/writable` shows 0 free inside the snap.

**Built: logs in Loki.** Each box runs Grafana Alloy v1.22.0 in Docker (container `adbox-alloy`, host network, `--restart unless-stopped`). Its config is `scripts/adbox-alloy.alloy`; `provision.sh` installs it at `/var/snap/docker/common/alloy/config.alloy`. `adbox-reconcile.sh` keeps the container running and points it at `http://<monitoring-ts-ip>:3100` (Loki push, over Tailscale), rechecked every hour. Both boxes now have the docker snap.

- Streams:
  - `job="adbox-journal"`: the systemd journal. Labels `box`, `host`, `unit`, `level`. Debug lines are dropped, and so are kernel audit records except AppArmor decisions. ssh sessions and docker scopes are folded into one `unit` value each.
  - `job="adguard-querylog"`: one AdGuard JSON line per DNS query, without the base64 answer. Labels `box`, `host`, `blocked=true|false`. Names and clients aren't labels; use `| json`.
- AdGuard's `querylog.size_memory` is set to 1 in `AdGuardHome.yaml` (by `provision.sh`, with a ~3 s AdGuard restart), so each query is written to `querylog.json` at once. With the default of 1000, a query could reach Loki hours late.
- Loki here keeps logs 14 days. It is not an audit log.
- Grafana: the Adbox dashboard has a "Logs (Loki)" row with queries per minute (blocked/allowed), top blocked names, recent blocked queries and journal errors.
- Rollback: `sudo docker rm -f adbox-alloy` and remove `/var/snap/docker/common/alloy`. The next reconcile run then logs "log shipping off". Put `size_memory: 1000` back with AdGuard stopped.

Still planned:

- **Outbound heartbeat** from each box (a healthchecks.io ping every few minutes that also sends the CPU temperature), so you hear about it even when the site's internet is down.
- **Nightly config pull** of `AdGuardHome.yaml` from `<host-a>` over Tailscale to a machine you keep backed up.

The snap keeps AdGuard's config under `/var/snap/adguard-home/`. [I] Confirm the exact path with `sudo find /var/snap/adguard-home -name AdGuardHome.yaml`.

## 11. Burn-in checks (one week on your bench)

Point a test device, or your own router's DNS, at the two boxes, then confirm each item:

- [ ] Port 53 binds after a reboot and AdGuard answers on both boxes.
- [ ] At least one snap refresh happened by itself (`snap changes`).
- [ ] Pulling the power on each box brings AdGuard and Tailscale back without help.
- [ ] With `<host-a>` unplugged, devices keep resolving through `<host-b>`.
- [ ] Fox News and Roblox are blocked from a phone, a laptop and a TV.
- [ ] `sudo dmesg | grep -i voltage` shows no undervoltage on either Pi. Ubuntu Core has no `vcgencmd`, so `get_throttled` isn't available; dmesg is the check.
- [ ] Thermal: one hour of stress with the lid on (`sudo snap install stress-ng` [I], then `stress-ng --cpu 4 --timeout 1h`), peak `cat /sys/class/thermal/thermal_zone0/temp` under about 70000. Otherwise fit the fan lid (see `ASSEMBLY-GUIDE.md`).

## 12. Replacing a box (plug and play)

`scripts/provision.sh` (runs on your computer) brings a box up to its role and is safe to rerun: against a healthy box it changes nothing. Copy `adbox.env.example` to `adbox.env` (git-ignored) and fill it in first.

```sh
scripts/provision.sh <ssh-host> red|yellow|spare [--dry-run] [--yes]
scripts/provision.sh backup            # <host-a>'s AdGuard settings -> backups/ (git-ignored)
```

It reads the secrets (AdGuard admin login, Tailscale auth key, Tailscale API token, unblock PIN, webhook secret) from your secret store, through the command and references in `adbox.env`, and sends them to the box over ssh stdin only. Steps: hostname; the step-4 system settings; snaps (`docker` on yellow); the resolved stub drop-in; Tailscale up with the auth key, `--accept-dns=false`; through the Tailscale API, key expiry off, the machine name, and removal of an offline device that still holds the name (it asks first); AdGuard's first-run setup; `agh.env`, `adbox.conf`, the static-IP and reconcile scripts and the timer; then per role:

- **red**: if its AdGuard is empty, it pauses sync on yellow and copies yellow's settings to red with a one-shot adguardhome-sync, then lets reconcile restart the sync towards the new red. Without yellow it restores the newest `backups/<host-a>-*.json`, or failing that the baseline in section 6 (which lacks later changes such as the 22 blocked services, so keep a backup).
- **yellow**: `sync.env` and the sync container. Sync then fills its AdGuard from red.
- **spare**: stops after Tailscale and the AdGuard snap. AdGuard stays unconfigured.

SSH: a host it has never seen is trusted on first use (`StrictHostKeyChecking=accept-new`). A host whose key changed, which is normal after a card swap, stops the run: it shows the new key's fingerprint and asks before it removes the old keys for that address, the role's hostname, `<host-spare>` and their FQDNs (`--yes` accepts only for those names, never for a bare IP). The preflight says whether the host key, the ssh login or sudo failed.

It ends with `dig` checks (example.com, foxnews.com, unblock.home), the timer state and, on yellow, the last sync result.

Not tested yet: the Tailscale API calls and the red seeding (the one-shot sync itself was tested). Run with `--dry-run` first.

### Prepare the spare card (before shipping)

1. Flash Ubuntu Core 26 onto the spare card (section 2) and boot it in any Pi 4 with Ethernet, screen and keyboard. Do console-conf with your Ubuntu One email (section 3, steps 1-4). This is the only step that needs a screen.
2. From your computer: `scripts/provision.sh <ip-shown-by-console-conf> spare`. It joins the tailnet as `<host-spare>`.
3. `scripts/provision.sh backup`, so there is a current copy of red's settings.
4. Power it off, label it "adbox spare (either sled)" and ship it with the boxes.

### Swap at the client site

1. The client powers off the dead box, swaps in the spare card, and powers it on again. Nothing else.
2. You run, from your computer:

   ```sh
   scripts/provision.sh <host-spare>.<tailnet-name>.ts.net red --dry-run   # or yellow, for the sled that died
   scripts/provision.sh <host-spare>.<tailnet-name>.ts.net red
   ```

   It offers to remove the dead `<host-a>` from the tailnet, renames the spare to `<host-a>` (FQDN `<host-a>.<tailnet-name>.ts.net` again), restores the settings, and the box picks its fixed address in the same slot. The site's DNS settings stay valid because the fixed address is the same.
3. Prepare a new spare when you can.

## 13. At the client site

1. Plug both boxes into the existing switch and power them on.
2. Wait a few minutes, then read each box's fixed address from `sudo journalctl -u adbox-static-ip` (over Tailscale). If the router's DHCP pool covers them, reserve them in the router (Google Nest Wifi: Google Home app, under Wi-Fi > Network settings > Advanced networking > DHCP IP reservations). [I]
3. Set **custom DNS**: primary = `<host-a>`'s fixed IP, secondary = `<host-b>`'s, and no public resolver. (Nest Wifi: Google Home app > Wi-Fi > Settings > Advanced networking > DNS > Custom.) [I]
4. Check IPv6: if devices get an IPv6 DNS server that skips AdGuard, turn IPv6 off on the router. [I, test on site]
5. Rerun the `dig` tests from a phone or laptop on the client's Wi-Fi.
6. Check that the TVs use the router's DNS and not their own.

If the router proxies DNS (Nest Wifi does), AdGuard sees it as the only client, so all rules apply to the whole site. [V] If both boxes are down, the whole site loses internet, which is why there are two.

## 14. The unblock page (http://unblock.home)

For the people at the client site: `UNBLOCK-HOWTO.md` (printable).

- **Layout on each box** (all three containers have host networking):
  - `adbox-caddy` (caddy:2.10.2-alpine) owns ports 80 and 8082. On port 80:
    - Host `unblock.home` goes to the app.
    - `/unblock/approve|deny/*` goes to the app, but only from Tailscale addresses (100.64.0.0/10). Anything else gets 403.
    - Every other Host goes to AdGuard's admin UI, which now listens on **127.0.0.1:3080** only. Not 8080: that's adguardhome-sync's API port on yellow. The first try took yellow's AdGuard down for about 2 minutes, and `provision.sh` now rolls back if AdGuard won't start.
    - So `http://<host-a>.<tailnet-name>.ts.net/`, `http://<lan-ip-a>/` and sync all still reach the admin UI.
  - Port 8082 is the unblock page under any name, for devices that don't use the boxes as DNS: `http://<host-a>.<tailnet-name>.ts.net:8082/`, `http://<host-b>.<tailnet-name>.ts.net:8082/` or `http://<lan-ip-a>:8082/`. Approve and deny links still work only from Tailscale addresses (the app checks).
  - `adbox-unblock` (python:3.13-alpine running `scripts/unblock/app.py`, standard library only) on 127.0.0.1:8081, so port 8081 can't be opened from another device. Use 8082.
  - Files live in `/var/snap/docker/common/unblock/`:
    - `app.py`, `Caddyfile`, `env`
    - `conf/` (root 0600): `agh.env`, `pin.hash` (salt and SHA-256 only), `app.secret` (CSRF key, made on the box), `webhook.secret`
    - `state/`: `requests.json`, `unblock.log`
- **Pause (PIN, 15 min):**
  - Switches off only the enabled ad/tracker lists, on red and on the other box. Today that's the AdGuard DNS filter.
  - Custom rules (Fox, outlets), blocked services (Roblox and the 22) and the HaGeZi DNS-bypass list stay on.
  - The pause is a comment line `! adbox-pause until=<epoch> lists=<urls>` in red's custom rules. The app's 30-second timer ends it, and `adbox-reconcile.sh` (hourly) is the safety net.
  - Wrong PINs: 5 per device per 15 min, 20 per hour in total.
  - PIN: in the secret store (`ADBOX_REF_PIN`).
- **Ask to allow a site:**
  - The page lists names blocked for that device in the last 30 min, by ad lists only, from both boxes' query logs. There's also a text box.
  - Refused on the page: names blocked by a custom rule, a blocked service or the bypass list, plus names that aren't blocked at all.
  - Otherwise the request goes to an n8n workflow (not in this repo). It travels over Tailscale to a relay on the monitoring host (`http://<monitoring-ts-ip>:3100/webhook/adbox-unblock`), then to n8n, with header `X-Adbox-Secret` (`ADBOX_REF_WEBHOOK`). n8n validates it, allows at most 6 per box per hour, and posts it with a short code (`#K7`) to a Signal group with a bot and Admin in it.
  - The message has one-time approve and deny links on the box's Tailscale name, valid 7 days.
  - Admin can also decide in Signal: react 👍 ✅ ❤️ to allow, 👎 ❌ to deny, or reply to the message (or name `#K7`) with yes/approve/allow/ok or no/deny/block. n8n keeps the decision. The box asks for it: while it has open requests, the app POSTs `{box, done}` to `/webhook/adbox-decisions` (same relay and secret; URL derived from `NOTIFY_URL`, or `DECISIONS_URL`) every 30 s, applies what comes back and reports what it applied (by Signal or by link), and n8n answers in the group with "✅ allowed <name>" or "🚫 denied <name>". Nothing reaches the box from outside.
  - Approve adds `! <date> <name> approved via unblock page|Signal (...)` and `@@||<name>^$important` to the custom rules on both boxes.
- **Logs:** every action is a JSON line in Loki, `job="adbox-unblock"`.
- **Rollback, per box:**
  1. `sudo docker rm -f adbox-caddy adbox-unblock`
  2. Stop AdGuard, set `http: address: 0.0.0.0:80` in `/var/snap/adguard-home/current/AdGuardHome.yaml`, start it.
  3. Delete `/var/snap/docker/common/unblock` (reconcile then logs "no unblock app installed").
  4. Remove the box's `unblock.home` rewrite if you want.
