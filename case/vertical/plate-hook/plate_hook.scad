// adbox side plate, HOOK version: same QR + spare microSD plate as
// ../side-plate/side-plate.scad, but held by 4 printed clips in the vent slots of the
// YELLOW-sled side wall instead of VHB tape.
//
// Parts: openscad -D 'part="plate"' -o plate_hook.stl plate_hook.scad
//        part = "plate" | "body" | "face" | "cover" | "clip" | "clips" | "preview"
// Fit: glue each clip into its tab notch (head on the face side, tip pointing
// down). Hang the top clips first (tilt the plate, tips in at the top of the
// high slots, let it drop), then swing the bottom in. The bottom clips sit just
// under the top of the low slots, so the plate can't lift off.

include <../side-plate/side-plate.scad>
hooks = true;
