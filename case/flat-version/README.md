# Dual Pi 4 DNS box (12 V input, LM2596 per Pi, no UPS)

One printed case holds both AdGuard Home Pis, one LM2596 12 V to 5 V converter per Pi, and your two Noctua NF-A4x20 FLX fans.
One power plug goes in and two Ethernet cables come out the back.

- External size: **131 x 185 x 51 mm** (base 49 mm + 2.4 mm lid). The 185 mm width needs a bed of about 190 mm or more (Ender 3, Prusa MK4, Bambu X1/P1 or A1). It won't fit an A1 mini.
- Files: `dual-pi-case.scad` (parametric source), `base.stl`, `lid.stl`, previews. The earlier UPS design is kept in `ups-version/`.
- Status: **untested design.** It has not been printed or test-fitted. Print the base first and check the fit.

[V] = checked against a maker's page earlier in this project, [I] = inferred or from memory.

## Layout

- **Front bay:** two cradles for the LM2596 boards, one in front of each Pi. Each has a 3 mm ledge to keep the solder joints clear and wire exits at both ends. Zip-tie bars hold the two Wago connectors. There are passive vents on both sides and in the lid. **Measure your boards** and adjust `lm_l` and `lm_w` (default 43.5 x 21.5 mm) before printing.
- **Rear area:** both Pi 4s on M2.5 standoffs, Ethernet ports flush with the rear wall.
- **Rear wall:** two RJ45 openings and a 12 mm hole for a panel-mount 5.5 x 2.1 mm DC jack.
- **Cooling:** cross-flow over both Pis, with an intake fan on the left wall and an exhaust fan on the right wall. Both are 20 mm thick and mount inside the walls behind printed finger guards.

## Parts

| Part | Notes | Approx. cost |
|---|---|---|
| Mean Well GST25A12-P1J (12 V 2.08 A, 25 W, 5.5 x 2.1 plug) | Single power input (ordered) | |
| 2 x LM2596 buck modules | One per Pi, already owned. About 2 A each in practice, so one per Pi is comfortable [I] | |
| 2 x Noctua NF-A4x20 FLX (12 V) | Already owned. Run straight off 12 V | |
| Panel-mount 5.5 x 2.1 DC jack | 12 mm hole, M11 nut [V] | ~$3 [I] |
| Wago 221-415 lever connectors | 2 (5-way), one for 12 V + and one for 12 V − | ~$5 [I] |
| 2 x USB-C power pigtails, 18-20 AWG, right-angle | Each LM2596 output straight to its Pi | ~$8 [I] |
| Heat-set inserts | 8 x M2.5 (Pi standoffs), 4 x M3 (lid) | |
| Screws | 8 x M2.5 x 6, 4 x M3 x 8 countersunk, 8 x M3 x 25 + nuts (or Noctua's long fan screws) | |
| 4 x 10 mm rubber bumpers, Pi 4 heatsinks | | |

## Wiring

```
12 V brick ─► rear panel jack
   12 V + ── Wago 5-way ──┬─► LM2596 #1 IN+
                          ├─► LM2596 #2 IN+
                          ├─► fan 1 red
                          └─► fan 2 red
   12 V − ── Wago 5-way ──┬─► LM2596 #1 IN−
                          ├─► LM2596 #2 IN−
                          ├─► fan 1 black
                          └─► fan 2 black
   LM2596 #1 OUT+ / OUT− ──► USB-C pigtail ──► Pi A
   LM2596 #2 OUT+ / OUT− ──► USB-C pigtail ──► Pi B
```

- **Set each LM2596 before connecting a Pi.** With 12 V applied and no Pi attached, turn the adjust screw until the output reads about 5.15 V on a multimeter. Then lock the screw with a dab of nail polish or thread locker.
- **Redundancy:** one converter per Pi means a converter failure takes down only one box, and the other keeps DNS running.
- **Risk:** cheap LM2596 boards often use cloned chips. A rare failure can pass 12 V straight through and kill that Pi. [I]
- The fans' yellow tach wire isn't used, so tape it off. To keep the fans' own leads intact, cut a 3-pin fan extension instead.
- **Load:** the Pis draw about 7 W normally and 12 W at peak. With converter losses and the fans, that's about 16 W at worst, inside the brick's 25 W. [I]

## Print settings

- **Material:** PETG or ASA. PLA slowly sags if the box sits somewhere warm, and nobody on site can notice. [I]
- **Orientation:** print the base upright. The lid STL is already flipped to print face-down.
- **Settings:** 0.2 mm layers, 4 walls, 20 % infill, no supports. [I]
- **Fit:** change `fit` in the .scad file if the lid is loose or tight, then re-export with `openscad -D 'part="base"' -o base.stl dual-pi-case.scad`.

## Notes

- **Without a UPS, a power blip reboots both Pis.** Ubuntu Core's read-only root makes that safe, and a Pi 4 boots by itself when power returns. [I]
- **Voltage:** after setup, run `sudo dmesg | grep -i voltage` on each Pi. No "Undervoltage detected" lines means power is fine.
- **Fans:** at about 7 W of heat, the Pis would also cope passively, so a dead fan is not an emergency. [I]
