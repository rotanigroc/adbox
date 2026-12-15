# Dual Pi 4 DNS box with built-in UPS

One printed case holds both AdGuard Home Pis, a battery UPS, and two 40 mm fans.
One power plug goes in and two Ethernet cables come out the back.

- External size: **167 x 175 x 51 mm** (base 49 mm + 2.4 mm lid). Fits a 180 mm or larger bed.
- Files: `dual-pi-ups-case.scad` (parametric source), `base.stl`, `lid.stl`, preview PNGs.
- Status: **untested design.** It has not been printed or test-fitted. Print the base first and check the Pi, UPS and fan fit before printing a final version.

[V] = checked against a maker's page, [I] = inferred.

## Layout

- **Front bay:** UPS board with 3 x 18650 cells, behind a near-full-height divider. The divider has slots so some fan air sweeps the bay, plus two cable notches.
- **Rear area:** both Pi 4s side by side on M2.5 standoffs, Ethernet ports flush with the rear wall.
- **Rear wall:** two RJ45 openings and one 12 mm hole for a panel-mount 5.5 x 2.1 mm DC jack.
- **Cooling:** cross-flow over both Pis. A 40 mm intake fan sits on the left wall and a 40 mm exhaust fan on the right wall. There are passive vents over the battery bay on both sides, and lid slots over both Pis and the bay.
- **Lid:** 4 x M3 countersunk screws into heat-set inserts. The label "DNS - do not unplug" is recessed in the top.

## Parts

| Part | Notes | Approx. cost |
|---|---|---|
| Waveshare UPS Module 3S (SKU 25603) | True UPS, 5 V 5 A output, I2C monitoring, 93 x 60 mm board [V] | $22 [V] |
| 12.6 V 2 A charger, 5.5 x 2.1 plug | **Required input for this board.** Other supplies can damage it [V] | ~$10 [I] |
| 3 x 18650 cells, name brand | Samsung 30Q/35E, Molicel or Panasonic, under 67 mm long, unprotected [V for length] | ~$15-20 [I] |
| 2 x Noctua NF-A4x10 **5V** FLX | 40 x 40 x 10 mm, 32 mm hole spacing | ~$30 for two [I] |
| Panel-mount 5.5 x 2.1 DC jack | 12 mm hole, M11 nut [V] | ~$3 [I] |
| Short 5.5 x 2.1 male pigtail | Panel jack to UPS input | ~$3 [I] |
| 2 x USB-C power pigtails, 18 AWG, right-angle | UPS 5 V header to each Pi | ~$8 [I] |
| Heat-set inserts | 8 x M2.5 (Pi standoffs), 4 x M3 (lid) | |
| Screws | 8 x M2.5 x 6, 4 x M3 x 8 countersunk, 8 x M3 x 16 + nuts for fans | |
| 4 x 10 mm rubber bumpers | Recesses on the bottom | |
| Pi 4 heatsinks | Cheap insurance if a fan dies | |

## Wiring

```
12.6 V 2 A charger ─► panel jack (rear) ─► pigtail ─► UPS board DC input
UPS 5 V header ─┬─► USB-C pigtail ─► Pi A
                ├─► USB-C pigtail ─► Pi B
                └─► 2 x Noctua 5 V fans (red/black)
```

The board's 5 V 5 A output covers both Pis (about 1.4 A typical, 2.4 A peak) plus the fans (about 0.1 A each). [I]

## Print settings

- **Material:** PETG minimum, ASA preferred. **Not PLA**: it softens at around 55-60 °C, and this box holds lithium cells. [I]
- **Orientation:** print the base upright. The lid STL is already flipped to print face-down.
- **Settings:** 0.2 mm layers, 4 walls, 20 % infill. The fan grills and RJ45 openings bridge cleanly, so no supports are needed. [I]
- **Fit check:** if the lid is loose or tight, change `fit` in the .scad file. Re-export with `openscad -D 'part="base"' -o base.stl dual-pi-ups-case.scad`.

## Measure before the final print

- UPS board mounting holes are not published. The bay uses corner cradles with a 4 mm ledge by default. Once you have the board, enter its holes in `bay_holes` if you prefer screws.
- Check that your heat-set inserts match `insert_m25_d` and `insert_m3_d`.
- Check the RJ45 height on your Pis against the rear openings.

## Honest notes

- **The UPS only covers the Pis.** In a real outage, the modem and router go down too, so DNS isn't needed anyway. What the UPS buys is riding through blips and brownouts without SD-card damage. A small UPS under the whole network corner would add real outage coverage. [I]
- **Runtime:** about 32 Wh of cells. At about 7 W that's roughly 3.5-4 hours. [I]
- **Shutdown:** no graceful-shutdown script is planned. Ubuntu Core's read-only root tolerates sudden power loss, and a Pi 4 boots by itself when power returns. [I]
- **Fans:** at about 7 W of total heat, the Pis would also cope passively. With the fans, a dead fan is no emergency. The Noctuas are quiet, but they're one more part that can wear out in a few years. [I]
- **Battery safety:** keep the box off radiators, out of the sun and out of the attic. Li-ion should only charge between 0 and 45 °C. [I]
