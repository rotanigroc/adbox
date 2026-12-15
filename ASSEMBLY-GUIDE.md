# Assembly guide

How to build one adbox: two Raspberry Pi 4s in the vertical printed case (`case/vertical/`), fed from one 12 V brick. The design is **untested**, so print the base and one sled first and check the fit before printing the rest.

[I] marks a value that is inferred or from memory, not measured. Check it on the bench.

## 1. Parts

| Part | Qty | Notes |
|---|---|---|
| Raspberry Pi 4B | 2 | One 3GB (red sled, `<host-a>`) and one 2GB (yellow sled, `<host-b>`) |
| SanDisk Extreme PLUS 32 GB microSD | 2 + 1 spare | Spare is pre-imaged and shipped with the box |
| RAS-HS50-KIT heatsinks | 2 sets | Per Pi: 14x14 on the SoC, 10x10 on the RAM, 9x9 on the USB chip |
| Mean Well GST25A12-P1J brick | 1 | 12 V, 2.08 A, 5.5 x 2.1 mm plug |
| Panel-mount DC jack, female 5.5 x 2.1 mm | 1 | 12 mm hole, M11 nut |
| LM2596 buck module | 2 | One per Pi. Default size 43.5 x 21.5 mm; measure yours |
| Wago 221-413 (3-way) | 2 | One for 12 V +, one for 12 V −. The 5-way 221-415 is 30 x 18.8 x 8.6 mm and doesn't fit in the case. |
| Right-angle USB-C to bare wire pigtail, 0.3 m | 2 | |
| 16 AWG two-conductor wire | about 1 m | Speaker wire is fine. Striped conductor = + |
| Heat-set inserts | 8 x M2.5 (2.5 mm long), 4 x M3 (5 mm long) | Holes are 3.2 mm and 4.0 mm |
| Screws | 8 x M2.5 x 6, 4 x M3 x 8 socket head | |
| Zip ties, small | 2 | One per converter |
| Heat-shrink | a few pieces | For the jack and converter joints |
| Rubber bumpers, about 10 mm | 4 | Feet; the case has no printed feet |
| VHB foam tape | a few strips | For the side plate. It also takes 1 more M2.5 insert and 1 more M2.5 x 6 screw. The hook version (step 10) needs CA glue instead of tape |
| Optional: Noctua NF-A4x20 FLX | 1 | Only if the burn-in runs hot (step 9) |

Tools: soldering iron with a heat-set insert tip, multimeter, flush cutters, small screwdriver for the LM2596 trimpot, nail polish or thread locker.

## 2. Print

Print in PETG or ASA (not PLA: the box may sit in a warm room and PLA softens around 55-60 °C).

| File | Qty | Orientation |
|---|---|---|
| `case/vertical/one-piece/base.stl` | 1 | Upright, as exported, no supports |
| `case/vertical/split/split-*.stl` | see section 12 | Split version of the base: flat pieces that slide together, instead of `base.stl` |
| `case/vertical/one-piece/sled.stl` | 2 | Flat, standoffs up |
| `case/vertical/one-piece/lid.stl` | 1 | As exported (face-down) |
| `case/vertical/one-piece/lid-with-fan.stl` | 0 for now | Only if step 9 says so |
| `case/vertical/side-plate/side-plate.stl` | 1 | Back-down; swap white to black filament at z = 4.4 mm. Multi-colour printers: use `side-plate-body.stl` + `side-plate-face.stl` instead (step 10) |
| `case/vertical/side-plate/side-plate-cover.stl` | 1 | Flat |
| `case/vertical/plate-hook/plate_hook.stl` + `plate_hook-clips.stl` | 1 each, instead of `side-plate.stl` | Hook version, no tape (step 10). Plate back-down with the same filament swap, clips lying flat |

Settings: 0.2 mm layers, 4 walls, 20 % infill. No slicer supports are needed: the lid prints face-down with its four bosses pointing up. [I]

If your LM2596 boards aren't 43.5 x 21.5 mm, set `lm_l` and `lm_w` in `case/vertical/one-piece/dual-pi-vertical.scad` and run `case/build.sh` before printing.

## 3. Install the heat-set inserts

1. Set the iron to the insert maker's temperature for PETG (about 230-245 °C) or ASA. [I]
2. Press one M2.5 insert into each of the 4 standoffs on both sleds (8 total). Keep them square and flush with the top of the standoff. The holes go through, so push gently and don't let the insert drop out the back.
3. Press one 5 mm M3 insert sideways into each of the 4 bosses on the lid, from the outer face (the face that meets the side wall). Keep it square and flush.
4. Let everything cool before you screw into it.

## 4. Set up the converters (before any Pi is connected)

1. Solder or screw a short 16 AWG lead to each LM2596 `IN+` and `IN−`.
2. Solder the USB-C pigtail to `OUT+` (red) and `OUT−` (black). Heat-shrink the joints.
3. Feed one converter 12 V from the brick (temporary leads or the Wago), with **no Pi attached**.
4. Measure the output at the USB-C plug end and turn the trimpot until it reads **5.15 V**.
5. Lock the trimpot with a dab of nail polish or thread locker. Do this now: once the converter is mounted, the trimpot faces the cross wall and you can't reach it.
6. Repeat for the second converter.
7. Label them Red and Yellow. Red powers the red-sled Pi (`<host-a>`), Yellow the yellow-sled Pi (`<host-b>`).

## 5. Wire the power

```
12 V brick ─► rear panel jack
   12 V + ── Wago 221-413 ──┬─► LM2596 Red IN+
                            └─► LM2596 Yellow IN+
   12 V − ── Wago 221-413 ──┬─► LM2596 Red IN−
                            └─► LM2596 Yellow IN−
   LM2596 Red OUT    ──► USB-C pigtail ──► <host-a> (red sled)
   LM2596 Yellow OUT ──► USB-C pigtail ──► <host-b> (yellow sled)
```

The two Wagos lie on their sides on the floor under the red sled, between the cross wall and the DC jack. The converter IN leads run back to them through the notch at the bottom of the cross wall.

1. Solder 16 AWG leads to the panel jack: centre pin = +, sleeve = −. The GST25A12-P1J is centre positive. [I] Confirm with the multimeter on the brick's plug before you go further.
2. Mount the jack in the 12 mm hole low on the rear wall (behind the red sled's slot) before the sleds go in. The M11 nut has only about 1 mm of clearance to the rear guide ribs: hold the nut with needle-nose pliers and turn the jack from outside to tighten it.
3. Strip about 11 mm on each lead and push them into the Wagos: jack + and both converter IN+ in one, jack − and both IN− in the other. Run the converter IN leads back through the notch at the bottom of the cross wall. Tug each wire to check it's held.
4. Stand each converter on its pair of ribs on the front wall, components facing into the case, with `IN+`/`IN−` at the bottom (toward the notch) and `OUT` at the top (toward the Pi's USB-C). Hold it with one zip tie through the rib tunnels. The trimpot now faces the cross wall, so it must already be set to 5.15 V and locked (step 4).
5. Lay the two Wagos on their sides on the floor under the red sled, between the cross wall and the DC jack. Close the levers before laying them in. Measure a 221-413 first: it has to be under about 21 mm tall on its side.

## 6. Mount the Pis on the sleds

1. Stick the heatsinks on each Pi: the large one on the SoC, the medium one on the RAM, the small one on the USB controller near the USB ports. Clean each chip with isopropyl alcohol first.
2. Flash the microSD cards (see `OS-CONFIGURATION.md`) and insert them. The card isn't reachable once the box is assembled. To swap a card, take the lid off, unplug the Ethernet and the USB-C, and lift the sled out.
3. Screw each Pi to its sled with 4 x M2.5 x 6 into the inserts. Snug, not tight.
4. Put the Pi 4 3GB on the red sled and the 2GB on the yellow sled. Label each sled with its hostname (`<host-a>`, `<host-b>`) and match it to its converter lead. Red (box A, DNS1) is the sled nearer the jack.
5. Check the hand before inserts go in: with the Pi's Ethernet port pointing at the rear wall and the USB-C edge up, the extra 2 mm of plate should stick out past the microSD end, toward the cross wall. If the plate sticks out past the Ethernet end, it's a pre-2026-12-07 (mirrored) sled; reprint it.

## 7. Fit the sleds

1. Slide each sled down with its front edge in the cross-wall groove, Ethernet ports toward the rear wall so they line up with the two RJ45 openings. The red sled's board stops above the DC jack.
2. Plug the right-angle USB-C leads into the top edge of each Pi. Turn the plug so the cable runs toward the converters at the front.
3. Check there is clearance between the plugs and the lid (about 20 mm is designed in [I]). If a plug hits the lid, note how much and adjust `int_z` in the .scad.
4. Tuck the leads so they don't lie across the boards or block the floor and lid vents.

## 8. First power-on

1. Leave the lid off. Plug in Ethernet and then the brick.
2. Both Pis should show a steady red light and then green activity.
3. Recheck each converter's output under load at a spare point on the Pi (GPIO pin 2 or 4 to pin 6). It should be 5.0-5.2 V.
4. Once the OS is up, run `sudo dmesg | grep -i voltage` on each Pi. No `Undervoltage detected` lines means power is good.

## 9. Burn-in and the fan decision

1. Stick the four rubber bumpers under the corners, then drop the lid on and fit 4 x M3 x 8 socket-head screws sideways through the holes near the top of each side wall into the lid bosses.
2. Run both Pis closed up for a day under normal DNS load, plus an hour of CPU stress (see `OS-CONFIGURATION.md` for how on Ubuntu Core).
3. Read the temperature: `cat /sys/class/thermal/thermal_zone0/temp` (millidegrees, so 62000 = 62 °C).
4. If the peak stays under about 70 °C, keep it passive.
5. If it runs hotter, print `case/vertical/one-piece/lid-with-fan.stl` and mount one NF-A4x20 FLX blowing **up and out**, using the screws that came with the Noctua (M3 x 16 is too short through a 20 mm fan). Wire the fan's red and black to the Red converter's `IN+` and `IN−` pads, not to the Wagos.

Expected temperatures are estimates: about 50-60 °C in a 25 °C room, about 70 °C at 35 °C. The Pi 4 throttles at 80 °C.

## 10. Side plate (QR + spare microSD)

1. Print the plate back-down and the cover flat, both without supports. The plate is white, the QR code and text (raised 0.8 mm) are black.
   - Multi-colour printers (AMS/MMU): import `case/vertical/side-plate/side-plate-body.stl` and `case/vertical/side-plate/side-plate-face.stl` together and choose "load as a single object with multiple parts" (Bambu/Orca/Prusa), assign white to body and black to face. Or open `case/vertical/side-plate/side-plate-multicolor.3mf`, which holds both parts already coloured; if the slicer asks, load it as a single object with multiple parts.
   - Single-filament printers: use `case/vertical/side-plate/side-plate.stl` and swap filament at z 4.4 mm.
   - Text: the smallest text is 3 mm bold with strokes about 0.6 mm, for a 0.4 mm nozzle. (The first test print used 3.2 mm regular text, which came out unreadable.) Confirmed on the first print: the QR code scans with a phone.
2. Press one 2.5 mm long M2.5 insert flush into the pivot hole.
3. Scan the code with a phone before you stick the plate on. It should read `http://unblock.home`.
4. Put the spare card in the pocket and fit the cover with one M2.5 x 6 screw. Tighten it until the cover sits flat and doesn't swing on its own. The raised text above and below then blocks the cover, so a fall can't swing it open.
5. Stick the plate to the red-sled side wall (y = 0) with VHB foam tape, centred horizontally and vertically between the low and high vent rows. It is 100 x 60 mm and should clear each vent row by about 3.5 mm.

To get the card out, loosen the screw about two turns, lift the cover over the "Spare SD" text and swing it down past the bottom edge. Lift the card out at the finger notch.

### Hook version (plate_hook)

The same plate, held by clips in the vent slots instead of tape. It goes on the **yellow-sled** side wall, not the red one (the red sled is too close behind the wall). Untested: not printed yet.

1. Print one clip from `case/vertical/plate-hook/plate_hook-clips.stl` first (PETG, lying flat) and check that it slides into a vent slot. The file holds 5 clips: 4 plus a spare.
2. Print `case/vertical/plate-hook/plate_hook.stl` with the filament swap at z 4.4 mm. For multi-colour printers use `plate_hook-body.stl` + `plate_hook-face.stl`, or `plate_hook-multicolor.3mf`, as in step 1 above. The cover is the same `case/vertical/side-plate/side-plate-cover.stl`.
3. Do steps 2 to 4 above (insert, scan test, card and cover).
4. Put a clip into the notch in each of the four tabs: head on the face side, tip pointing down. Fix each with a dab of CA glue and let it set. The bottom two fall out without glue.
5. Tilt the top of the plate toward the case and put the two top tips into the top of their high vent slots. The tabs line up with the slots by themselves.
6. Let the plate drop about 3 mm so the top clips sit on the bottom edge of the slots, then swing the bottom in so the bottom clips enter the low slots.

The plate now can't lift off or come away at the top. The bottom isn't latched, so it swings out if you pull it. To remove the plate, swing the bottom out first, then lift it and take the top tips out.

## 11. Before it ships

- Label the box: "DNS - do not unplug" (embossed on the lid), and mark which sled is which: Red = `<host-a>` (DNS1), Yellow = `<host-b>` (DNS2).
- Label the spare SD card "Spare for `<host-a>` (red sled, DNS1)".
- Photograph the inside so you can talk someone through it on the phone.
- Pack the brick with the box. Nothing else at the client site is needed apart from two Ethernet ports on the switch.

## 12. Split case (slide-together pieces)

The same case in flat pieces, instead of `base.stl`. **Untested: not printed yet.** Files, print orientations and clearances are in the "Split version" section of `case/vertical/README.md`. Sides are named with the ports at the **back**: left = yellow sled, right = red sled (next to the DC jack).

Print from `case/vertical/split/`: `split-tray.stl`, `split-wall-front.stl`, `split-wall-rear.stl`, `split-cross-wall.stl`, `split-wall-right.stl`, and **one** left panel: `split-wall-left.stl` (plain) or `split-wall-left-qr.stl` (QR plate built in; swap filament at z 5.4 mm, or use the `-body`/`-face` STLs or `split-wall-left-qr-multicolor.3mf`). Also the usual two sleds and the lid from `case/vertical/one-piece/`, and `case/vertical/side-plate/side-plate-cover.stl` for the QR panel. All print as exported, without supports.

Extra hardware: 2 x M2.5 inserts and 2 x M2.5 x 6 screws for the tray, plus one of each for the cover on the QR panel.

1. Dry-fit the side panels first: slide each one down between the front and rear walls in the tray and back out. Clean off any first-layer squish that binds.
2. Press an M2.5 insert into the outer face of each of the two screw blocks on the tray (the face toward the end wall). With the QR panel, press one into the cover's pivot hole too.
3. Stand the cross wall in its slot in the tray, sled grooves toward the rear and the wire notch at the bottom, on the red side.
4. Drop the front and rear walls into the tray and fit one M2.5 x 6 screw through the bottom of each.
5. With both long sides open, do section 5 (jack, converters, Wagos) and section 7 (sleds and USB-C leads).
6. Slide the side panels down from the top: the ridge at each end goes behind the corner lip, and the cross wall's edge goes into the groove inside the panel. They should stop level with the top of the end walls. Keep the wires clear of the groove.
7. Fit the lid with the 4 x M3 x 8 screws, as in section 9. They hold the side panels, and the panels hold the end walls.

To get back in, take off the lid and slide a side panel up.
