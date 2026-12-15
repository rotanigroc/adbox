# Dual Pi 4 DNS box: vertical layout (current design)

Both Pis stand on edge on printed sleds that slide into channels. One 12 V plug goes into the rear, low down under the red sled (`<host-a>`), and two Ethernet cables come out the rear. Cooling is passive by default, with an optional exhaust fan in the lid.

- **Size:** 118 x 59 x 104 mm, plus stick-on rubber bumpers, about 0.7 L. The flat design was 131 x 185 x 51 mm, about 1.2 L. It fits any printer bed.
- **Files:** one folder per style, see below. Older designs are in `../flat-version/` and `../ups-version/`.
- **Status:** **revision 2 (2026-12-06), untested.** Revision 1 was test-printed: its free-standing sled guides were flimsy, the DC jack blocked one sled, and the printed feet needed supports. Revision 2 fixes all three. 2026-12-07: `sled.stl` was exported as a mirror image in revisions 1 and 2 (Ethernet ended up about 16 mm too far back); it is now exported the right way round. Reprint sleds made before that; the base is unaffected.

## Folders

Each folder holds its `.scad` source, the STLs and 3MF to print, and its preview PNGs. `../build.sh` rebuilds all of them.

| Folder | Style | Also needs |
|---|---|---|
| `one-piece/` | The case with a one-piece base: `dual-pi-vertical.scad`, `base.stl`, `lid.stl` (passive), `lid-with-fan.stl`, `sled.stl` (**print two**) | |
| `split/` | The same case in flat slide-together pieces, with an optional built-in QR panel: `dual-pi-vertical-split.scad`, `split-*` | Lid and sleds from `one-piece/`; for the QR panel, the cover from `side-plate/` |
| `side-plate/` | Optional QR + spare microSD plate, stuck on with tape: `side-plate.scad`, `side-plate*` (includes `side-plate-cover.stl`) | |
| `plate-hook/` | The same plate held by clips in the vent slots: `plate_hook.scad`, `plate_hook*` | The cover from `side-plate/` |

Keep the folders side by side: the split and plate-hook models include the sources in `one-piece/` and `side-plate/`.

[I] = inferred or from memory, not measured.

## Layout

- **Sleds:** each Pi screws to a 2 mm sled with four M2.5 standoffs. The sled slides down into a groove in the cross wall at the front, floor ribs, and short rear ribs. The boards sit 22 mm above the floor. The USB-C edge faces up, so the right-angle power leads come out the top. The microSD card isn't reachable once the box is assembled: to swap one, take the lid off, unplug the Ethernet and the USB-C, and lift the sled out.
- **Cross wall:** a 4 mm wall between the converters and the Pis, joined to both side walls, with a chamfered groove for each sled, air slots, and a wire pass-through at the floor for the converter IN leads, which run back to the Wagos under the red sled.
- **Rear wall:** two RJ45 openings, and the 12 mm DC jack hole low down under the red sled, so nothing that slides in passes it.
- **Front wall:** the two LM2596 converters stand on ribs, 4 mm off the wall, each held by one zip tie through the rib tunnels, with `IN+`/`IN−` at the bottom (toward the cross-wall notch) and `OUT` at the top (toward the Pi's USB-C). The trimpot then faces the cross wall, so set it to 5.15 V and lock it before mounting. **Measure your boards** and set `lm_l` and `lm_w` (default 43.5 x 21.5 mm).
- **Lid:** four bosses hang 12 mm down from the lid into the corners (two in the converter bay, two at the rear). 4 x M3 x 8 socket-head screws go in sideways through the side walls into heat-set inserts in the bosses. Nothing sticks out of the base walls, so the sleds drop in freely (2026-12-07: the old wall pads blocked the red sled). Chimney slots sit over each board, and the label reads "DNS - do not unplug".

## Cooling: passive by default

- **Airflow:** the boards stand vertically, so warm air rises along both faces and out the lid slots. Cool air comes in through the floor vents, which the rubber bumpers lift off the shelf, and the low side slots. There are also high side slots.
- **Expected temperatures:** each Pi idles at about 3 W with almost no load from AdGuard. With heatsinks in a vented vertical case, expect about 50-60 °C in a 25 °C room, and maybe 65-70 °C if the room reaches 35 °C. The Pi 4 starts throttling at 80 °C. All of these are estimates, not measurements. [I]
- **Burn-in test:** run both Pis in the closed case on the bench for a day under light load, plus an hour of stress (`stress-ng` or similar). Check `cat /sys/class/thermal/thermal_zone0/temp` (millidegrees). If the peak stays under about 70 °C, go passive.
- **If it runs hot:** print `lid-with-fan.stl` and mount one NF-A4x20 FLX as an exhaust, blowing up. The fan sits between the USB-C plugs and the DC jack and is wired to the Red converter's `IN+`/`IN−` pads, not to the Wagos.
- **Remote watch:** have each box report its temperature with its health-check ping, so you hear about a hot summer before it matters.

## Wiring

Same as before, but the jack is now low on the rear wall. Its M11 nut has only about 1 mm of clearance to the rear guide ribs, so fit and tighten it before the sleds go in: hold the nut with needle-nose pliers and turn the jack from outside. Lay the two Wagos on their sides on the floor under the red sled, between the cross wall and the DC jack. Close the levers before laying them in. Measure a 221-413 first: it has to be under about 21 mm tall on its side. Run the converter IN leads back through the notch at the bottom of the cross wall.

```
12 V brick ─► rear panel jack
   12 V + ── Wago 221-413 ──┬─► LM2596 Red IN+
                            └─► LM2596 Yellow IN+
   12 V − ── Wago 221-413 ──┬─► LM2596 Red IN−
                            └─► LM2596 Yellow IN−
   LM2596 Red OUT    ──► right-angle USB-C pigtail ──► <host-a>, red sled (top edge)
   LM2596 Yellow OUT ──► right-angle USB-C pigtail ──► <host-b>, yellow sled (top edge)
```

- Before connecting a Pi, set each LM2596 to about 5.15 V with a multimeter, then lock the adjust screw with nail polish.
- Use **right-angle** USB-C plugs. There's about 20 mm above the boards [I]; the 0.3 m pigtail (16 mm body) fits. Flip the plug so the lead runs toward the front converters.

## Other parts

- **Heat-set inserts:** 8 x M2.5 (2.5 mm long, sleds; 1 more for the side plate) and 4 x M3 (the **5 mm** long ones, in the lid bosses, pressed in from the side). Holes are 3.2 mm and 4.0 mm, sized for the 300 pc brass kit.
- **Screws:** 8 x M2.5 x 6 socket head (Pi to sled; standoff holes go through, so they can't bottom out; 1 more for the side plate cover), 4 x M3 x 8 socket head (lid). For the optional lid fan use the screws that come with the Noctua, since M3 x 16 is too short through a 20 mm fan.
- **Wire:** 16 AWG speaker wire is fine for every run (12 V and 5 V). Keep the striped conductor as +.
- **Lever nuts:** 2 x 221-413 (3-way), one for 12 V +, one for 12 V −. The 5-way 221-415 is 30 x 18.8 x 8.6 mm and doesn't fit in the case. 221-2401 inline splices can join a pigtail lead to the converter if needed.
- **Fans:** none needed unless the burn-in says so. An optional fan wires to the Red converter's `IN+`/`IN−` pads.

## Side plate (QR + spare microSD)

Folder: `side-plate/`. `side-plate.scad` is a 100 x 60 x 4.4 mm plate that sticks to the outside of the red-sled side wall (y = 0). It has a QR code for `http://unblock.home` (checked by decoding the model's artwork) and a covered pocket for the spare microSD card. Printed once; the thicker small text has not been printed yet. Preview: `side-plate-preview.png`.

- **Print:** PETG, plate back-down, cover flat, no supports. White base, black for the QR and text, which are raised 0.8 mm. The code needs dark modules on a light plate to scan.
- **Text:** the smallest text is 3 mm bold with strokes about 0.6 mm, for a 0.4 mm nozzle. (The first test print used 3.2 mm regular text, which came out unreadable.) Confirmed on the first print: the QR code scans with a phone.
- **Colours:** Multi-colour printers (AMS/MMU): import `side-plate-body.stl` and `side-plate-face.stl` together and choose "load as a single object with multiple parts" (Bambu/Orca/Prusa), assign white to body and black to face. Or open `side-plate-multicolor.3mf`, which holds both parts already coloured; if the slicer asks, load it as a single object with multiple parts. Single-filament printers: use `side-plate.stl` and swap filament at z 4.4 mm.
- **Hardware:** 1 x M2.5 heat-set insert (2.5 mm long), pressed flush into the pivot hole, and 1 x M2.5 x 6 screw through the cover.
- **Cover:** tighten the screw until the cover sits flat and doesn't swing on its own. The raised text above and below the cover then stops it from turning more than a few degrees, so a fall can't swing it open. To open it, loosen the screw about two turns, lift the cover over the "Spare SD" text (0.8 mm) and swing it down past the bottom edge.
- **Mounting:** VHB foam tape, centred horizontally and vertically between the low and high vent rows. That leaves about 3.5 mm clear of each row.

### Hook version (plate_hook)

Folder: `plate-hook/`. `plate_hook.scad` is the same plate and cover, held by four printed clips in the vent slots instead of tape. It includes `side-plate.scad` with `hooks = true`. Untested: not printed yet. Preview: `plate_hook-preview.png`.

- **Where:** the **yellow-sled** side wall only. On the red side the sled sits 1.2 mm behind the wall, and the clip tips reach 1.5 mm inside it. It uses the same band between the vent rows; the tabs line up with the slots by themselves, and the plate's centre sits at the wall's centre.
- **Files:** `plate_hook.stl` (single filament, swap at z 4.4 mm), or `plate_hook-body.stl` + `plate_hook-face.stl`, or `plate_hook-multicolor.3mf`, used the same way as the side-plate files. `plate_hook-clips.stl` holds 5 clips (4 + 1 spare). The cover is `side-plate-cover.stl` from `side-plate/`.
- **Clips:** print them in PETG, lying flat as exported. Each one goes into a notch in a plate tab, head on the face side, tip pointing down. Glue them with a dab of CA. The bottom two need it, because their notches open downward.
- **Fitting:** tilt the top of the plate toward the case and put the two top tips into the top of their high slots. Let the plate drop about 3 mm so the clips sit on the bottom edge of the slots, then swing the bottom in so the bottom clips enter their low slots. To remove it, swing the bottom out first, then lift.
- **What holds it:** the top tips hook behind the wall. The bottom clips sit just under the top edge of the low slots, so the plate can't lift off the top ones, but they don't latch: only the plate's weight keeps the bottom against the wall, and a pull on the bottom edge swings it out.
- **Airflow:** 18 of the 22 vent slots on that wall stay clear. The tabs cover about three quarters of two high slots and 40 % of two low slots.
- **Check the fit first:** print one clip and see that it slides into a vent slot (1.8 mm clip, 2.4 mm slot) before printing the plate.

## Split version (slide-together pieces)

Folder: `split/`. `dual-pi-vertical-split.scad` is the same box cut into flat pieces, so nothing prints tall and all the wiring is done with both long sides open. The two long side panels go in last. **Untested: not printed yet.** Previews: `split-assembly-preview.png`, `split-open-preview.png` (side panels half in), `split-exploded-preview.png`, `split-qr-panel-preview.png`.

The walls are cut out of the one-piece `base()`, so the vents, ports, DC jack hole, sled grooves, converter ribs and lid screw holes are in the same places. It uses the same `sled.stl` (two) and `lid.stl` or `lid-with-fan.stl` from `one-piece/`, and `side-plate-cover.stl` from `side-plate/`. Sides are named with the ports at the **back**: left = yellow sled, right = red sled.

| File | Piece | Printed height | Print orientation (as exported) |
|---|---|---|---|
| `split-tray.stl` | Floor, rim, sled ribs, zip-tie bars, two screw blocks | 13.5 mm | Floor down |
| `split-wall-front.stl` | Front wall with the converter ribs | 7.8 mm | Outside face down |
| `split-wall-rear.stl` | Rear wall: Ethernet openings, DC jack hole, sled guides | 7.8 mm | Outside face down |
| `split-cross-wall.stl` | Cross wall with the sled grooves | 4 mm | Grooves up |
| `split-wall-right.stl` | Right side panel (red sled) | 3.6 mm | Inside face down |
| `split-wall-left.stl` | Left side panel (yellow sled), plain | 3.6 mm | Inside face down |
| `split-wall-left-qr.stl` | Left side panel with the QR plate built in, **instead of** the plain one | 6.2 mm | Inside face down, swap filament at z 5.4 mm |
| `split-wall-left-qr-body.stl` + `-face.stl`, or `split-wall-left-qr-multicolor.3mf` | The same QR panel for multi-colour printers | 6.2 mm | Load as one object with two parts, as for the side plate |

- **Supports:** none. The longest bridges are 6 mm (zip-tie tunnels) and 4.4 mm (cross wall groove in the side panels).
- **Size:** 122.7 x 64.6 x 105.4 mm, against 118.3 x 58.6 x 103.8 mm in one piece. The tray rim and the corner lips stand out past the lid by 2 to 3 mm.
- **Joints:** each side panel has a 1.2 mm ridge down both ends that slides behind a hooked lip on the front and rear walls, so the end walls can't pull away. The cross wall stands in a slot in the tray, and its edges run 0.8 mm into grooves in the side panels. The four lid screws go through the side panels as before.
- **Clearances:** 0.2 mm per side across every sliding joint (`clr`) and 0.3 mm at each end of a side panel (`end_clr`). Expect a light sliding fit in PETG. [I] If it binds, clean the first-layer squish off the edges first, then raise `clr` to 0.25.
- **Extra hardware:** 2 x M2.5 heat-set inserts and 2 x M2.5 x 6 screws, which hold the front and rear walls to the tray. Nothing else locks the tray on, so don't skip them.
- **Print first:** the tray, the rear wall and the plain right panel. Those three show whether the tray, the corner lip and the screw block fit.

**QR panel:** it goes on the left, the long side away from the DC jack, where no sled sits behind the wall. The jack is 15 mm from the inside of the right wall and 39 mm from the left one. The plate is the one from `side-plate.scad`, with the same QR, text, pocket and cover, centred between the vent rows and sunk into the wall so it stands 3 mm proud instead of 4.4. The inside face has nothing sticking inward. Modelled gap to the tallest Pi part (USB stack, 16 mm) is 3 mm. The cover takes 1 x M2.5 insert and 1 x M2.5 x 6 screw.

**Assembly order:** tray, cross wall, front and rear walls (one M2.5 screw each), jack, converters and wiring, sleds, side panels, lid. Steps are in `ASSEMBLY-GUIDE.md`, section 12.

## Print settings

- **Material:** PETG or ASA.
- **Orientation:** base upright, sleds flat with standoffs up, lid as exported (face-down).
- **Feet:** none printed. Stick a 10 mm rubber bumper near each corner, which also lifts the floor vents off the shelf.
- **Settings:** 0.2 mm layers, 4 walls, 20 % infill. The rear guide tops are 45°, the lid bosses point up when the lid prints face-down, and every opening is a short bridge, so no supports are needed. [I]
