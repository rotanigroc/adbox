#!/usr/bin/env bash
# Re-render every STL and preview PNG from the .scad sources.
# Needs OpenSCAD on PATH (macOS: brew install --cask openscad).
set -euo pipefail
cd "$(dirname "$0")"
OS=${OPENSCAD:-openscad}
cam() { "$OS" -q -o "$1" --imgsize=1600,1200 --viewall --autocenter --colorscheme=Tomorrow "${@:2}"; }

# QR plate in the current folder: single-colour, body + face, and coloured 3MF
qr_plate() {
  "$OS" -q -o "$1.stl" -D 'part="plate"' "$1.scad"
  "$OS" -q -o "$1-body.stl" -D 'part="body"' "$1.scad"
  "$OS" -q -o "$1-face.stl" -D 'part="face"' "$1.scad"
  multicolor "$1-multicolor.3mf" "$1.scad" plate_body face_art
}
# Both bodies as separate coloured objects; needs an OpenSCAD snapshot with lazy-union (not 2021.01).
# "use" doesn't carry $fn over, so repeat the value from side-plate.scad.
multicolor() {
  printf '%s\n' "use <$2>" '$fn = 48;' "color(\"white\") $3();" "color(\"black\") $4();" |
    "$OS" -q --enable lazy-union -o "$1" - ||
    echo "$1 not rebuilt: this OpenSCAD has no lazy-union" >&2
}

( cd vertical/one-piece
  for p in base lid sled; do "$OS" -q -o "$p.stl" -D "part=\"$p\"" dual-pi-vertical.scad; done
  "$OS" -q -o lid-with-fan.stl -D 'part="lid"' -D 'lid_fan=true' dual-pi-vertical.scad
  cam preview-front.png --camera=0,0,0,60,0,230,0 dual-pi-vertical.scad
  cam preview-rear.png  --camera=0,0,0,60,0,50,0  dual-pi-vertical.scad
  cam preview-top.png   --camera=0,0,0,0,0,0,0 --projection=o dual-pi-vertical.scad )

# flat pieces that slide together; uses the one-piece lid and sled and the side-plate cover
( cd vertical/split
  for p in split-tray split-wall-front split-wall-rear split-cross-wall split-wall-right \
           split-wall-left split-wall-left-qr split-wall-left-qr-body split-wall-left-qr-face; do
    "$OS" -q -o "$p.stl" -D "part=\"$p\"" dual-pi-vertical-split.scad
  done
  multicolor split-wall-left-qr-multicolor.3mf dual-pi-vertical-split.scad print_qr_body print_qr_face
  for v in assembly open exploded; do
    cam "split-$v-preview.png" --render --camera=0,0,0,62,0,140,0 -D "part=\"split-$v\"" dual-pi-vertical-split.scad
  done
  cam split-qr-panel-preview.png --render --camera=0,0,0,35,0,195,0 -D 'part="split-qr-panel"' dual-pi-vertical-split.scad )

# QR plate, VHB tape version
( cd vertical/side-plate
  qr_plate side-plate
  "$OS" -q -o side-plate-cover.stl -D 'part="cover"' side-plate.scad
  "$OS" -q -o side-plate-preview.png -D 'part="preview"' --imgsize=1200,900 --viewall --autocenter --camera=0,0,0,70,0,20,420 side-plate.scad )

# same plate with vent-slot clips
( cd vertical/plate-hook
  qr_plate plate_hook
  "$OS" -q -o plate_hook-clips.stl -D 'part="clips"' plate_hook.scad
  "$OS" -q -o plate_hook-preview.png -D 'part="preview"' --imgsize=1200,900 --viewall --autocenter --camera=0,0,0,60,0,25,300 plate_hook.scad )

( cd flat-version
  for p in base lid; do "$OS" -q -o "$p.stl" -D "part=\"$p\"" dual-pi-case.scad; done
  cam preview-assembly.png --camera=0,0,0,55,0,215,0 dual-pi-case.scad
  cam preview-base.png     --camera=0,0,0,55,0,35,0 -D 'part="base"' dual-pi-case.scad )

( cd ups-version
  for p in base lid; do "$OS" -q -o "$p.stl" -D "part=\"$p\"" dual-pi-ups-case.scad; done
  cam preview-assembly.png  --camera=0,0,0,55,0,215,0 dual-pi-ups-case.scad
  cam preview-base-fans.png --camera=0,0,0,55,0,215,0 -D 'part="base"' dual-pi-ups-case.scad
  cam preview-base-rear.png --camera=0,0,0,55,0,35,0  -D 'part="base"' dual-pi-ups-case.scad )
echo "done"
