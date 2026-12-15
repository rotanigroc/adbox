// Dual Raspberry Pi 4 enclosure, VERTICAL layout, SPLIT version.
// Same box as ../one-piece/dual-pi-vertical.scad, cut into flat pieces that slide together:
// a low tray, front and rear walls, a cross wall, and two long side panels that
// go in LAST, so all the wiring is done with both long sides open. Uses lid.stl or
// lid-with-fan.stl and sled.stl from ../one-piece/, and ../side-plate/side-plate-cover.stl.
// The walls are cut out of base(), so vents, ports, ribs, grooves and screw
// holes are the one-piece case's own.
//
// Sides are named with the Ethernet / power ports at the BACK:
//   left  = y max = yellow sled  (the DC jack is on the other side; QR goes here)
//   right = y 0   = red sled     (the DC jack lane is next to it)
//
// Parts (already in print orientation):
//   openscad -D 'part="split-tray"' -o split-tray.stl dual-pi-vertical-split.scad
//   part = "split-tray" | "split-wall-front" | "split-wall-rear" | "split-cross-wall"
//        | "split-wall-right" | "split-wall-left"
//        | "split-wall-left-qr" | "split-wall-left-qr-body" | "split-wall-left-qr-face"
//        | "split-assembly" | "split-open" | "split-exploded" | "split-qr-panel"

include <../one-piece/dual-pi-vertical.scad>
include <../side-plate/side-plate.scad>

part = "split-assembly";
show_qr = true;       // previews: QR panel (true) or plain left panel

/* ---------- Slide fit (PETG) ---------- */
clr     = 0.2;        // gap per side, across the thickness of every sliding joint
end_clr = 0.3;        // gap at each end of a side panel
/* ---------- Tray ---------- */
plinth  = 1.6;        // tray thickness below the old floor line (walls stand on it)
rim_h   = 4.2;        // rim outside the walls; stops under the low vents (z 4.4)
rim_x   = 2;          // rim thickness at the front and rear
/* ---------- Corner joint: ridge on the side panel, hooked lip on the end wall ---------- */
ridge_h = 1.2;        // ridge height on the outside of the panel
ridge_s = 5;          // ridge reaches this far from the end face, then 45 deg down
lip_t   = 1.6;
lip_s   = 7.8;        // lip reach; a 7 mm lid-screw washer still fits beside it
proud   = ridge_h + clr + lip_t;    // lip stands 3 mm out from the side panels
/* ---------- Cross wall tongue in the side panels ---------- */
tongue  = 0.8;
tg_deep = tongue + clr;
/* ---------- Tray screws: M2.5 x 6 through each end wall into a tray block ---------- */
blk_w = 9;  blk_d = 3.8;  blk_h = 9.5;  blk_z = 5;
blk_front_y = 26.9;   // inner coordinates
blk_rear_y  = 43;     // clear of the DC jack and the sled guides

cw_x   = wall + front_zone - bulk_t;           // cross wall front face
in_top = floor_t + int_z;

module flip_y(on) { if (on) translate([0, ext_y, 0]) mirror([0, 1, 0]) children(); else children(); }
module flip_x(on) { if (on) translate([ext_x, 0, 0]) mirror([1, 0, 0]) children(); else children(); }

/* ================= tray ================= */
module split_tray() {
    ox = clr + rim_x;
    difference() {
        union() {
            translate([-ox, -proud, -plinth])
                difference() {
                    rounded_box([ext_x + 2*ox, ext_y + 2*proud, plinth + rim_h], 3);
                    translate([rim_x, proud - clr, plinth])
                        cube([ext_x + 2*clr, ext_y + 2*clr, rim_h + 1]);
                }
            // old floor with its sled ribs and zip-tie bars, inset so the walls fit around it
            intersection() {
                base();
                union() {
                    translate([wall + clr, wall + clr, -1]) cube([int_x - 2*clr, int_y - 2*clr, floor_t + 1]);
                    // floor ribs; the last 3 mm of each belongs to the rear wall
                    translate([wall + clr, wall + clr, 0]) cube([int_x - 3 - 2*clr, int_y - 2*clr, floor_t + 4]);
                }
            }
            // stops in front of the cross wall, between the converter floor vents
            for (y = [0.4, 26, 42]) translate([cw_x - clr - 2.2, wall + y, floor_t - 0.01]) cube([2.2, 3, 4]);
            // screw blocks
            translate([wall + clr, wall + blk_front_y - blk_w/2, floor_t - 0.01]) cube([blk_d, blk_w, blk_h]);
            translate([ext_x - wall - clr - blk_d, wall + blk_rear_y - blk_w/2, floor_t - 0.01]) cube([blk_d, blk_w, blk_h]);
        }
        // cross wall slot
        translate([cw_x - clr, wall - 1, 0]) cube([bulk_t + 2*clr, int_y + 2, 20]);
        // carry the old floor vents through the plinth
        translate([0, 0, -plinth - 1]) linear_extrude(plinth + 1.02) floor_vents_2d();
        // M2.5 insert holes
        translate([wall, wall + blk_front_y, floor_t + blk_z]) rotate([0, 90, 0]) cylinder(d=insert_m25_d, h=blk_d + 1);
        translate([ext_x - wall - blk_d - 1, wall + blk_rear_y, floor_t + blk_z]) rotate([0, 90, 0]) cylinder(d=insert_m25_d, h=blk_d + 1);
    }
}
// the holes in base()'s floor, taken from base() itself
module floor_vents_2d() {
    difference() {
        translate([wall + 1, wall + 1]) square([int_x - 2, int_y - 2]);
        projection(cut=true) translate([0, 0, -floor_t/2]) base();
    }
}

/* ================= end walls ================= */
// corner of an end wall at x = 0, y = 0: lip that hooks over the side panel's ridge
module corner_lip() {
    c = clr * sqrt(2);
    translate([0, 0, rim_h + clr]) linear_extrude(ext_z - rim_h - clr)
        polygon([[0, 3.2], [0, -proud + 1.2], [1.2, -proud], [lip_s, -proud], [lip_s, -clr],
                 [ridge_s + ridge_h - clr + c, -clr], [ridge_s - clr + c, -ridge_h - clr],
                 [wall, -ridge_h - clr], [wall, 3.2]]);
    cube([wall, 3.2, rim_h + 1]);     // square the old rounded corner inside the tray
}
module end_wall(rear, screw_y) {
    difference() {
        union() {
            intersection() {
                base();
                flip_x(rear) union() {
                    cube([wall, ext_y, ext_z]);
                    // converter ribs (front), sled guides (rear)
                    translate([wall - 0.01, wall + clr, floor_t + clr])
                        cube([rear ? 3.01 : lm_standoff + 0.01, int_y - 2*clr, int_z]);
                }
            }
            for (s = [false, true]) flip_x(rear) flip_y(s) corner_lip();
            // inner stops: keep the side panels from being pushed in
            flip_x(rear) {
                translate([wall - 0.01, wall + clr, floor_t + clr]) cube([3.01, 0.8, int_z - 3]);
                translate([wall - 0.01, wall + int_y - clr - 1.2, floor_t + clr]) cube([3.01, 1.2, int_z - 3]);
            }
        }
        flip_x(rear) translate([-1, wall + screw_y, floor_t + blk_z]) rotate([0, 90, 0]) cylinder(d=2.9, h=wall + 2);
    }
}
module split_front() { end_wall(false, blk_front_y); }
module split_rear()  { end_wall(true,  blk_rear_y); }

/* ================= cross wall ================= */
module split_cross() {
    intersection() {
        base();
        translate([cw_x, wall, 0]) cube([bulk_t, int_y, floor_t + board_top]);
    }
    for (s = [false, true]) flip_y(s)
        translate([cw_x, wall - tongue, 0]) cube([bulk_t, tongue + 0.01, floor_t + board_top]);
}

/* ================= side panels ================= */
module split_side(left) {
    difference() {
        union() {
            intersection() {
                base();
                flip_y(left) translate([wall + end_clr, 0, 0]) cube([int_x - 2*end_clr, wall, ext_z]);
            }
            // ridges for the corner lips, with a lead-in at the bottom
            for (r = [false, true]) flip_x(r) flip_y(left) hull() {
                ridge(rim_h + 2*clr + ridge_h, ridge_h);
                ridge(rim_h + 2*clr, 0.01);
            }
        }
        // groove for the cross wall: also holds it down
        flip_y(left) translate([cw_x - clr, wall - tg_deep, -1])
            cube([bulk_t + 2*clr, tg_deep + 1, floor_t + board_top + 0.3 + 1]);
    }
}
module ridge(z0, h) {
    s0 = wall + end_clr;
    translate([0, 0, z0]) linear_extrude(ext_z - z0)
        polygon([[s0, 0.5], [s0, -h], [ridge_s + ridge_h - h, -h], [ridge_s + ridge_h, 0], [ridge_s + ridge_h, 0.5]]);
}

/* ---------- QR plate built into the left panel ----------
   The plate from side-plate.scad sinks into the wall. Its back stays tg_deep
   outside the inner face, so the cross wall groove clears the cover's insert.
   Nothing goes inward. */
module on_left_panel() {
    translate([(ext_x + pw)/2, ext_y - wall + tg_deep, 50 - ph/2]) rotate([90, 0, 180]) children();
}
module split_left_qr_body() {
    difference() {
        union() { split_side(true); on_left_panel() plate_body(); }
        // the panel fills the bottom of the insert hole: open it again
        on_left_panel() translate([piv_x, piv_y, pt - ins_depth]) cylinder(d=ins_d, h=ins_depth + 1);
    }
}
module split_left_qr_face() { on_left_panel() face_art(); }

/* ================= print orientation ================= */
module print_tray()  { translate([0, 0, plinth]) split_tray(); }
module print_front() { rotate([0, -90, 0]) split_front(); }                              // outside down
module print_rear()  { translate([0, 0, ext_x]) rotate([0, 90, 0]) split_rear(); }       // outside down
module print_cross() { translate([0, 0, -cw_x]) rotate([0, -90, 0]) split_cross(); }     // grooves up
module print_right() { translate([0, 0, wall]) rotate([-90, 0, 0]) split_side(false); }  // inside down
module lay_left()    { translate([0, 0, wall - ext_y]) rotate([90, 0, 0]) children(); }  // inside down
module print_left()    { lay_left() split_side(true); }
module print_qr_body() { lay_left() split_left_qr_body(); }
module print_qr_face() { lay_left() split_left_qr_face(); }

/* ================= previews ================= */
module innards() {
    for (i = [0, 1]) inner() {
        translate([sled_x0, sled_y[i] + sled_clr, 0]) multmatrix(swapYZ) color(i ? "gold" : "firebrick") sled();
        translate([board_x0, board_y[i], board_top]) multmatrix(pi_xf) dummy_pi();
    }
    for (y0 = lm_y0) inner() color("royalblue") translate([lm_standoff, y0, lm_z0]) cube([1.6, lm_w, lm_l]);
}
module left_panel() {
    if (show_qr) {
        color("khaki") split_left_qr_body();
        color("black") split_left_qr_face();
        on_left_panel() color("firebrick") translate([0, 0, pt]) cover();
    } else color("khaki") split_side(true);
}
// e = how far apart the pieces are drawn, up = how far the side panels are slid up
module split_view(e=0, up=0, with_lid=true) {
    color("slategray") translate([0, 0, -e]) split_tray();
    color("cadetblue") { translate([-e, 0, 0]) split_front(); translate([e, 0, 0]) split_rear(); }
    color("sandybrown") split_cross();
    innards();
    color("khaki") translate([0, -1.5*e, up]) split_side(false);
    translate([0, 1.5*e, up]) left_panel();
    if (with_lid) color("whitesmoke") translate([0, 0, ext_z + e + up]) lid();
}

if (part == "split-tray") print_tray();
else if (part == "split-wall-front") print_front();
else if (part == "split-wall-rear") print_rear();
else if (part == "split-cross-wall") print_cross();
else if (part == "split-wall-right") print_right();
else if (part == "split-wall-left") print_left();
else if (part == "split-wall-left-qr") { print_qr_body(); print_qr_face(); }
else if (part == "split-wall-left-qr-body") print_qr_body();
else if (part == "split-wall-left-qr-face") print_qr_face();
else if (part == "split-assembly") split_view();
else if (part == "split-open") split_view(up=60, with_lid=false);
else if (part == "split-exploded") split_view(e=32);
else if (part == "split-qr-panel") lay_left() left_panel();
