# adbox

A self-maintaining AdGuard Home DNS filter for a client site that's hard to visit. Two Raspberry Pi 4 boxes on Ubuntu Core 26, `<host-a>` (red sled, DNS1) and `<host-b>` (yellow sled, DNS2), run the AdGuard Home and Tailscale snaps, and stay in sync with adguardhome-sync. Remote access is through Tailscale only: `<host-a>.<tailnet-name>.ts.net` and `<host-b>.<tailnet-name>.ts.net`. On each LAN the boxes give themselves a fixed address pair next to DHCP (`scripts/adbox-static-ip.sh`). Config that holds an address adjusts itself (`scripts/adbox-reconcile.sh`), and `scripts/provision.sh` sets up a box or a replacement card from your computer.

Names like `<host-a>` and `<tailnet-name>` in the docs are placeholders, listed at the top of `OS-CONFIGURATION.md`. The scripts read the real values from `adbox.env`: copy `adbox.env.example` and fill it in.

## What's here

- `ASSEMBLY-GUIDE.md`: parts, printing, wiring and burn-in for the case.
- `OS-CONFIGURATION.md`: Ubuntu Core, AdGuard Home, Tailscale and sync setup for both Pis.
- `UNBLOCK-HOWTO.md`: one page for the people at the client site, about the unblock page.
- `adbox.env.example`: settings for `scripts/provision.sh`.
- `filters/custom-rules.txt`: AdGuard Home custom blocking rules (Fox, other right-wing outlets, unreliable news sites, Private Relay).
- `case/vertical/`: **current** 3D-printed case. Two Pis stand on sleds, with one 12 V input and two LM2596 converters. Passive cooling, with an optional exhaust fan in the lid. Untested.
- `case/flat-version/`: earlier flat case with two side fans.
- `case/ups-version/`: first design, with a Waveshare UPS Module 3S.
- `case/build.sh`: re-renders every STL and preview from the `.scad` sources (needs OpenSCAD).

Each case folder has its own README with parts, wiring and print settings.

## License

Copyright 2026 Rotanigroc

Licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE).
