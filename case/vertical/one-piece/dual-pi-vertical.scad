// Dual Raspberry Pi 4 enclosure, VERTICAL layout.
// Both Pis stand on edge on printed sleds that slide into channels.
// One 12 V input (rear, low, under Pi A), one LM2596 5 V converter per Pi
// (front wall), two Ethernet ports out the back. A cross wall (bulkhead)
// holds the front of the sleds. Prints upright with no supports; use
// stick-on rubber bumpers as feet. Passive chimney cooling by default;
// an optional 40 mm exhaust fan can go in the lid.
// Units: mm. X = front(0) -> rear, Y = left(0) -> right, Z = up.
//
// Parts: openscad -D 'part="base"' -o base.stl dual-pi-vertical.scad
//        part = "base" | "lid" | "sled" (print two) | "assembly"

part = "assembly";

/* ---------- Print / fit ---------- */
wall    = 2.4;
floor_t = 2.4;
lid_t   = 2.4;
fit     = 0.3;
$fn     = 40;

/* ---------- Raspberry Pi 4 ---------- */
pi_l = 85;  pi_w = 56;  pi_t = 1.6;
pi_holes    = [[3.5,3.5],[61.5,3.5],[3.5,52.5],[61.5,52.5]];  // M2.5
pi_rj45_y   = 45.75;  // RJ45 centre from the USB-C (top) edge
pi_rj45_w   = 16.0;
pi_rj45_h   = 13.5;
pi_overhang = 2.5;    // RJ45/USB stick out past the board edge
comp_h      = 17;     // tallest part above the PCB (USB stack ~16)
pi_sd_y     = 28;     // microSD slot centre from the top edge (underside)

/* ---------- Sleds ---------- */
sled_t     = 2.0;     // sled plate thickness
sled_clr   = 0.2;     // clearance each side in the channels
standoff_h = 4;       // PCB underside to sled face (clears through-hole pins)
insert_m25_d = 3.2;   // M2.5 heat-set insert hole (3.1/3.5 mm OD x 2.5 mm insert)
insert_m3_d  = 4.0;   // M3 heat-set insert hole (3.8/4.2 mm OD x 5 mm insert)
board_z0   = 22;      // Pi bottom (GPIO) edge above the floor: leaves a plenum for the DC jack + intake air
sled_y     = [1, 27]; // channel start for sled A and sled B

/* ---------- Front zone: two LM2596 converters on the front wall ---------- */
front_zone = 22;      // depth in front of the sleds
lm_l = 43.5;          // LM2596 board length (vertical)  - MEASURE YOURS
lm_w = 21.5;          // LM2596 board width (along Y)     - MEASURE YOURS
lm_y0 = [6, 30];      // board positions along the front wall
lm_z0 = 24;           // bottom of the boards (Wagos sit on the floor below)
lm_standoff = 4;      // ribs hold the board this far off the wall

/* ---------- Cooling ---------- */
lid_fan   = false;    // true = 40 mm exhaust fan cut-out in the lid
fan_hole_sp = 32;
fan_grill_d = 38;
foot_h    = 0;        // no printed feet (they forced supports); use ~10 mm stick-on bumpers
rib_t     = 2.4;      // sled guide rib thickness
bulk_t    = 4;        // cross wall between converters and Pis
groove_d  = 2;        // how far the sled front sits into the cross wall

/* ---------- Derived ---------- */
board_top = board_z0 + pi_w;                                    // 61
board_y   = [for (s = sled_y) s + sled_clr + sled_t + standoff_h];
int_x = front_zone + 4 + pi_l + pi_overhang;
int_y = board_y[1] + pi_t + comp_h + 2;
int_z = board_top + 21;  // room above the boards for right-angle USB-C plugs
ext_x = int_x + 2*wall;
ext_y = int_y + 2*wall;
ext_z = int_z + floor_t;
board_x0 = int_x - pi_l - pi_overhang;                          // board front edge
sled_x0  = front_zone - groove_d;                               // sled front end (inside the groove)
sled_len = int_x - 0.3 - sled_x0;
dc_jack_d = 12.2;     // 5.5 x 2.1 panel jack, 12 mm hole, M11 nut
dc_jack_y = (sled_y[0] + sled_t + board_y[1] - standoff_h - sled_t) / 2;  // lane between the two sled plates, under Pi A
dc_jack_z = 10;       // centre height: below Pi A's bottom edge (board_z0)
pad_x = [9, 104];     // lid bosses (front bay, rear) on both sides
boss_h = 12;          // boss drop below the lid
boss_d = 8;           // boss depth from the side wall
screw_z = 6;          // side-screw centre below the top rim
fan_cx = 68;

swapYZ  = [[1,0,0,0],[0,0,1,0],[0,1,0,0],[0,0,0,1]];   // plate Y->Z, Z->Y
pi_xf   = [[1,0,0,0],[0,0,1,0],[0,-1,0,0],[0,0,0,1]];  // board y->-Z, z->Y

/* ================= helpers ================= */
module rounded_box(size, r=3) {
    hull() for (x=[r, size[0]-r], y=[r, size[1]-r])
        translate([x, y, 0]) cylinder(r=r, h=size[2]);
}
module inner() { translate([wall, wall, floor_t]) children(); }

/* ================= base ================= */
module base() {
    difference() {
        rounded_box([ext_x, ext_y, ext_z]);
        inner() cube([int_x, int_y, int_z + 1]);

        // RJ45 openings (rear wall)
        for (by = board_y)
            translate([ext_x - wall - 1,
                       wall + by + pi_t - fit,
                       floor_t + board_top - pi_rj45_y - pi_rj45_w/2 - fit])
                cube([wall + 2, pi_rj45_h + 2*fit + 0.5, pi_rj45_w + 2*fit]);

        // DC jack (rear wall, above the boards)
        translate([ext_x - wall - 1, wall + dc_jack_y, floor_t + dc_jack_z])
            rotate([0, 90, 0]) cylinder(d=dc_jack_d, h=wall + 2);

        // floor vents under each board and under the converters
        for (by = board_y)
            for (i = [0:7])
                translate([wall + board_x0 + 6 + i*8, wall + by + 2, -1])
                    cube([3, comp_h - 2, floor_t + 2]);
        for (i = [0:5]) translate([wall + 4, wall + 6 + i*8, -1]) cube([front_zone - 8, 3, floor_t + 2]);

        // side-wall holes for the lid screws (into inserts in the lid bosses)
        for (px = pad_x, side = [0, 1])
            translate([wall + px, side ? ext_y - wall - 1 : -1, floor_t + int_z - screw_z])
                rotate([-90, 0, 0]) cylinder(d=3.4, h=wall + 2);

        // side vents: low row (intake) and high row (exhaust)
        for (side = [0, 1]) {
            yy = side ? ext_y - wall - 1 : -1;
            for (i = [0:12]) translate([wall + 26 + i*6, yy, floor_t + 2]) cube([2.4, wall + 2, 12]);
            for (i = [0:8])  translate([wall + 42 + i*6, yy, floor_t + int_z - 18]) cube([2.4, wall + 2, 6]);
        }
    }

    // no printed feet: stick a 10 mm rubber bumper near each corner

    inner() {
        // sled channels: floor ribs and rear-wall ribs (2.4 mm, chamfered tops)
        for (s = sled_y) for (ry = [s - rib_t, s + 2*sled_clr + sled_t])
            intersection() {
                cube([int_x, int_y, int_z]);
                union() {
                    translate([front_zone, ry, 0]) cube([int_x - front_zone, rib_t, 4]);
                    hull() {
                        // rear guides stop below the boards so they clear the Pi's ports
                        translate([int_x - 3, ry, 0]) cube([3, rib_t, board_z0 - 4]);
                        translate([int_x - 0.01, ry, 0]) cube([0.01, rib_t, board_z0 - 1]);
                    }
                }
            }

        // cross wall between the converters and the Pis, with a groove per sled
        difference() {
            translate([front_zone - bulk_t, 0, 0]) cube([bulk_t, int_y, board_top]);
            for (s = sled_y)
                hull() {
                    translate([sled_x0, s - 0.01, -1]) cube([groove_d + 0.01, sled_t + 2*sled_clr + 0.02, board_top - 4]);
                    translate([sled_x0, s - 1.5, board_top - 0.01]) cube([groove_d + 0.01, sled_t + 2*sled_clr + 3, 1.02]);
                }
            // wire pass-through at the floor (jack -> Wagos), in the lane under Pi A
            translate([front_zone - bulk_t - 1, dc_jack_y - 7, -1]) cube([bulk_t + 2, 14, 10]);
            // air slots
            for (i = [0:3]) translate([front_zone - bulk_t - 1, 8 + i*12, 16]) cube([bulk_t + 2, 3, board_top - 30]);
        }

        // converter ribs on the front wall, with a zip-tie tunnel in each rib
        for (y0 = lm_y0) for (ry = [y0 - 1, y0 + lm_w - 2])
            difference() {
                translate([0, ry, lm_z0]) cube([lm_standoff, 3, lm_l]);
                translate([-0.01, ry - 1, lm_z0 + lm_l/2 - 3]) cube([2.2, 5, 6]);
            }

        // zip-tie bars on the floor for the two Wago connectors
        for (y = [8, 32])
            translate([front_zone/2 - 2, y, 0])
                difference() { cube([4, 10, 3]); translate([-1, 2, -0.01]) cube([6, 6, 2]); }

    }
}

/* ================= sled (print flat, standoffs up; print two) ================= */
module sled() {
    h  = board_top;                 // plate height = board top edge
    bx = board_x0 - sled_x0;        // board front edge on the plate
    difference() {
        cube([sled_len, h, sled_t]);
        // microSD access notch at the board's front edge
        translate([-1, h - pi_sd_y - 8, -1]) cube([bx + 14, 16, sled_t + 2]);
        // airflow slots behind the board
        for (i = [0:6]) translate([bx + 18 + i*8, 12, -1]) cube([3, h - 24, sled_t + 2]);
    }
    for (hp = pi_holes)
        translate([bx + hp[0], h - hp[1], sled_t])
            difference() {
                cylinder(d=6.5, h=standoff_h);
                translate([0, 0, -sled_t - 1]) cylinder(d=insert_m25_d, h=standoff_h + sled_t + 2);  // through, so M2.5x6 can't bottom out
            }
}

/* ================= lid ================= */
module lid() {
    difference() {
        union() {
            rounded_box([ext_x, ext_y, lid_t]);
            translate([wall + fit, wall + fit, -2])
                difference() {
                    cube([int_x - 2*fit, int_y - 2*fit, 2]);
                    translate([1.6, 1.6, -1]) cube([int_x - 2*fit - 3.2, int_y - 2*fit - 3.2, 4]);
                }
            // screw bosses hanging into the corners (only there once the lid is on)
            for (px = pad_x, side = [0, 1])
                translate([wall + px - 5, side ? wall + int_y - fit - boss_d : wall + fit, -boss_h])
                    cube([10, boss_d, boss_h + 0.01]);
        }
        // horizontal heat-set insert holes, open to the side wall
        for (px = pad_x, side = [0, 1])
            translate([wall + px, side ? wall + int_y - fit - 6 : wall + fit - 1, -screw_z])
                rotate([-90, 0, 0]) cylinder(d=insert_m3_d, h=7);
        // chimney vents over each board
        for (by = board_y)
            for (i = [0:8])
                if (!lid_fan || abs(30 + i*8 - fan_cx) > 24)
                    translate([wall + 30 + i*8, wall + by + 2, -3]) cube([3, comp_h - 2, lid_t + 4]);
        // optional exhaust fan
        if (lid_fan)
            translate([wall + fan_cx, wall + int_y/2, -3]) {
                difference() {
                    cylinder(d=fan_grill_d, h=lid_t + 4);
                    for (a = [0, 90]) rotate([0, 0, a]) translate([-1, -fan_grill_d/2, -1]) cube([2, fan_grill_d, lid_t + 6]);
                }
                for (x = [-1, 1], y = [-1, 1])
                    translate([x*fan_hole_sp/2, y*fan_hole_sp/2, 0]) cylinder(d=3.4, h=lid_t + 4);
            }
        // label
        translate([wall + 6, ext_y/2, lid_t - 0.6])
            linear_extrude(1) text("DNS - do not unplug", size=4.5, halign="left", valign="center");
    }
}

/* ================= dummies for the preview ================= */
module dummy_pi() {
    color("green") cube([pi_l, pi_w, pi_t]);
    color("silver") translate([pi_l - 21 + pi_overhang, pi_rj45_y - pi_rj45_w/2, pi_t]) cube([21, pi_rj45_w, pi_rj45_h]);
    for (y = [9, 27]) color("silver") translate([pi_l - 17 + pi_overhang, y - 6.5, pi_t]) cube([17, 13, 16]);
    color("silver") translate([11.2 - 4.5, -1.5, pi_t]) cube([9, 7.5, 3.2]);
    // right-angle USB-C plug
    color("dimgray") translate([11.2 - 6, -14, pi_t - 1]) cube([12, 13, 7]);
}

module assembly() {
    base();
    for (i = [0, 1]) {
        inner() translate([sled_x0, sled_y[i] + sled_clr, 0]) multmatrix(swapYZ) color("lightgray") sled();
        inner() translate([board_x0, board_y[i], board_top]) multmatrix(pi_xf) dummy_pi();
    }
    for (y0 = lm_y0) inner() color("royalblue") translate([lm_standoff, y0, lm_z0]) cube([1.6, lm_w, lm_l]);
    for (y0 = lm_y0) inner() color("black") translate([lm_standoff + 1.6, y0 + 4, lm_z0 + 14]) cube([9, 13, 15]);
    for (y = [8, 32]) inner() color("orange") translate([3, y - 2, 3]) cube([14, 18.8, 8.5]);
    inner() color("gold") translate([int_x - 18, dc_jack_y, dc_jack_z]) rotate([0, 90, 0]) cylinder(d=11, h=18);
    %translate([0, 0, ext_z + 10]) lid();
}

if (part == "base") base();
else if (part == "lid") rotate([180, 0, 0]) lid();
// The model places the sled with swapYZ, which is a mirror, so the printable
// part is the mirror image: rotating it into place then matches the model.
else if (part == "sled") mirror([1, 0, 0]) sled();
else if (part == "assembly") assembly();

echo(str("External size (mm): ", ext_x, " x ", ext_y, " x ", ext_z + lid_t, " (plus bumpers)"));
echo(str("DC jack centre y=", dc_jack_y, " z=", dc_jack_z, "; Pi A bottom edge z=", board_z0));
