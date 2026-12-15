// Dual Raspberry Pi 4 enclosure, 12 V input + one LM2596 5 V converter per Pi (no UPS)
// One DC input, two Ethernet ports out the back, 2 x 40 mm fans cross-flow.
// Units: mm. X = front(0) -> rear, Y = left(0) -> right, Z = up.
//
// Render a part with:  openscad -D 'part="base"' -o base.stl dual-pi-case.scad
// part = "base" | "lid" | "assembly" (preview with dummy boards)

part = "assembly";

/* ---------- Print / fit settings ---------- */
wall      = 2.4;    // side wall thickness
floor_t   = 2.4;    // base floor thickness
lid_t     = 2.4;    // lid plate thickness
fit       = 0.3;    // clearance for lid lip and cutouts
$fn       = 40;

/* ---------- Raspberry Pi 4 (official mechanical drawing) ---------- */
pi_l      = 85;     // board length (X)
pi_w      = 56;     // board width (Y)
pi_t      = 1.6;    // PCB thickness
pi_holes  = [[3.5,3.5],[61.5,3.5],[3.5,52.5],[61.5,52.5]]; // M2.5
pi_rj45_y = 45.75;  // RJ45 centre from the USB-C long edge
pi_rj45_w = 16.0;   // RJ45 body width
pi_rj45_h = 13.5;   // RJ45 body height above PCB
pi_overhang = 2.5;  // RJ45/USB overhang past board edge
standoff_h  = 6;    // board underside height above floor
insert_m25_d = 3.6; // hole for M2.5 heat-set insert (check your insert)

/* ---------- Layout ---------- */
usbc_gap  = 18;     // free strip on each Pi's USB-C side (use right-angle USB-C leads)
left_gap  = 28;     // wider strip left of Pi A: also holds the DC jack
side_gap  = 22;     // gap right of Pi B: room for a 20 mm thick fan
pi_area_x = pi_l + pi_overhang + 3;  // depth used by a Pi incl. a little front gap

/* ---------- Power bay (front of case) ---------- */
// Two LM2596 buck modules (common blue board, ~43 x 21 x 14 mm), one per Pi,
// each in a cradle in front of its Pi. Two Wago 221-415 connectors split
// 12 V between them and the fans (zip-tie bars between the cradles).
// MEASURE YOUR BOARDS and adjust lm_l / lm_w before printing.
bay_x      = 34;    // bay depth (X)
lm_l       = 43.5;  // board length (along Y)
lm_w       = 21.5;  // board width (along X)
lm_ledge   = 3;     // board rests this high so solder joints stay clear
lm_y0      = [22, 22 + 56 + 18];  // cradle start per board (lines up with each Pi)
insert_m3_d = 4.2;
ziptie_bars = true;

/* ---------- Interior / exterior ---------- */
int_x = bay_x + 2 + pi_area_x;
int_y = left_gap + pi_w + usbc_gap + pi_w + side_gap;
int_z = 44;         // inner height: fits a 40 mm fan on the side walls
ext_x = int_x + 2*wall;
ext_y = int_y + 2*wall;
ext_z = int_z + floor_t;

/* ---------- Rear panel ---------- */
dc_jack_d  = 12.2;  // panel-mount 5.5x2.1 jack, 12 mm hole / M11 nut
dc_jack_y  = 18;    // in the strip left of Pi A, clear of the corner boss
dc_jack_z  = 16;    // height of jack centre above floor top

/* ---------- Fans: Noctua NF-A4x20 FLX 12 V (40 x 40 x 20 mm, 32 mm hole spacing) ---------- */
// Cross-flow over both Pis: intake on the left wall, exhaust on the right wall.
fan_size    = 40;
fan_thick   = 20;
fan_hole_sp = 32;   // mounting hole spacing
fan_screw_d = 3.4;  // M3 clearance (M3 x 25 + nut), or Noctua's long fan screws
fan_grill_d = 38;
fans        = true;

/* ---------- Derived positions ---------- */
pi_x0  = int_x - pi_l - pi_overhang;          // board front edge (inner coords)
pi_y   = [left_gap, left_gap + pi_w + usbc_gap];
pcb_z  = standoff_h;                          // PCB underside above floor
fan_cx = wall + bay_x + 2 + pi_area_x/2;      // fans centred on the Pi area
fan_cz = floor_t + int_z/2;
corner_boss_d = 8;

/* ================= modules ================= */

module rounded_box(size, r=3) {
    hull() for (x=[r, size[0]-r], y=[r, size[1]-r])
        translate([x, y, 0]) cylinder(r=r, h=size[2]);
}

module vent_slots(len, n, pitch=6, w=2.4, h=10) {
    for (i=[0:n-1]) translate([i*pitch, 0, 0]) cube([w, len, h]);
}

module base() {
    difference() {
        rounded_box([ext_x, ext_y, ext_z]);
        // hollow
        translate([wall, wall, floor_t]) cube([int_x, int_y, int_z + 1]);

        // RJ45 openings in rear wall
        for (py = pi_y)
            translate([ext_x - wall - 1,
                       wall + py + pi_rj45_y - pi_rj45_w/2 - fit,
                       floor_t + pcb_z + pi_t - 0.5])
                cube([wall + 2, pi_rj45_w + 2*fit, pi_rj45_h + 2*fit + 0.5]);

        // DC jack in rear wall
        translate([ext_x - wall - 1, wall + dc_jack_y, floor_t + dc_jack_z])
            rotate([0, 90, 0]) cylinder(d=dc_jack_d, h=wall + 2);

        // side vents (both sides) over the power bay; the Pi area is
        // cooled by the fans
        for (side = [0, 1])
            translate([wall + 6, side ? ext_y - wall - 1 : -1, floor_t + 8])
                vent_slots(wall + 2, floor((bay_x - 10) / 6), h=int_z - 16);

        // fan openings: intake left wall, exhaust right wall
        if (fans)
            for (side = [0, 1])
                translate([fan_cx, side ? ext_y - wall - 1 : -1, fan_cz])
                    rotate([-90, 0, 0]) fan_cutout(wall + 2);

        // floor vents under each Pi
        for (py = pi_y)
            translate([wall + pi_x0 + 12, wall + py + 10, -1])
                for (i=[0:5]) translate([i*10, 0, 0]) cube([3, pi_w - 20, floor_t + 2]);

        // rubber-foot recesses (10 mm bumpers)
        for (x=[12, ext_x-12], y=[12, ext_y-12])
            translate([x, y, -0.01]) cylinder(d=10.5, h=0.8);
    }

    // Pi standoffs
    for (py = pi_y, h = pi_holes)
        translate([wall + pi_x0 + h[0], wall + py + h[1], floor_t])
            difference() {
                cylinder(d=6.5, h=standoff_h);
                translate([0,0,1]) cylinder(d=insert_m25_d, h=standoff_h);
            }

    // LM2596 cradles: a rim around each board with a ledge underneath and
    // a gap at each end for wires. Secure with a dab of hot glue.
    for (y0 = lm_y0)
        translate([wall + (bay_x - lm_w)/2 - 2, wall + y0 - 2, floor_t])
            difference() {
                cube([lm_w + 4, lm_l + 4, lm_ledge + 4]);
                translate([2, 2, lm_ledge]) cube([lm_w, lm_l, 10]);           // board
                translate([4, 4, -1]) cube([lm_w - 4, lm_l - 4, 10]);         // clear underside
                for (e = [0, lm_l + 2]) translate([5, e - 1, lm_ledge]) cube([lm_w - 6, 4, 10]); // wire exits
            }

    // zip-tie bars for the two Wago connectors, between the cradles
    if (ziptie_bars)
        for (y = [lm_y0[0] + lm_l + 6, lm_y0[1] + lm_l + 8])
            for (x = [bay_x*0.3, bay_x*0.7])
                translate([wall + x - 2, wall + y, floor_t])
                    difference() {
                        cube([4, 10, 3]);
                        translate([-1, 2, -0.01]) cube([6, 6, 2]);
                    }

    // corner bosses for lid screws (M3 heat-set inserts)
    for (p = corner_pts())
        translate([p[0], p[1], floor_t])
            difference() {
                cylinder(d=corner_boss_d, h=int_z - 0.01);
                translate([0,0,int_z - 8]) cylinder(d=insert_m3_d, h=10);
            }
}

// 40 mm fan opening with a printed finger guard and 4 screw holes.
// Built in XY then rotated into the wall by the caller.
module fan_cutout(depth) {
    difference() {
        cylinder(d=fan_grill_d, h=depth);
        // guard: one ring and a cross
        translate([0,0,-1]) difference() {
            cylinder(d=24, h=depth+2);
            cylinder(d=20, h=depth+2);
        }
        for (a=[0, 90]) rotate([0,0,a]) translate([-1, -fan_grill_d/2, -1]) cube([2, fan_grill_d, depth+2]);
    }
    for (x=[-1,1], y=[-1,1])
        translate([x*fan_hole_sp/2, y*fan_hole_sp/2, 0]) cylinder(d=fan_screw_d, h=depth);
}

function corner_pts() = [
    [wall + corner_boss_d/2,          wall + corner_boss_d/2],
    [wall + int_x - corner_boss_d/2,  wall + corner_boss_d/2],
    [wall + corner_boss_d/2,          wall + int_y - corner_boss_d/2],
    [wall + int_x - corner_boss_d/2,  wall + int_y - corner_boss_d/2]
];

module lid() {
    difference() {
        union() {
            rounded_box([ext_x, ext_y, lid_t]);
            // locating lip that drops inside the walls
            translate([wall + fit, wall + fit, -2])
                difference() {
                    cube([int_x - 2*fit, int_y - 2*fit, 2]);
                    translate([1.6, 1.6, -1]) cube([int_x - 2*fit - 3.2, int_y - 2*fit - 3.2, 4]);
                }
        }
        // screw holes + countersink
        for (p = corner_pts()) translate([p[0], p[1], -3]) {
            cylinder(d=3.4, h=10);
            translate([0,0,3 + lid_t - 1.7]) cylinder(d1=3.4, d2=6.6, h=1.71);
        }
        // notch the lip around the corner bosses
        for (p = corner_pts()) translate([p[0], p[1], -3]) cylinder(d=corner_boss_d + 1, h=3);
        // vent slots over each Pi (heat rises off the SoC)
        for (py = pi_y)
            translate([wall + pi_x0 + 15, wall + py + 8, -3])
                for (i=[0:7]) translate([i*7, 0, 0]) cube([3, pi_w - 16, lid_t + 4]);
        // vent slots over the power bay
        translate([wall + 8, wall + 30, -3])
            for (i=[0:floor((bay_x-16)/7)]) translate([i*7, 0, 0]) cube([3, int_y - 60, lid_t + 4]);
        // label recess
        translate([wall + 6, ext_y/2, lid_t - 0.6])
            linear_extrude(1) text("DNS  -  do not unplug", size=6, halign="left", valign="center");
    }
}

/* ---------- dummy parts for the assembly preview ---------- */
module dummy_pi() {
    color("green") cube([pi_l, pi_w, pi_t]);
    // RJ45
    color("silver") translate([pi_l - 21 + pi_overhang, pi_rj45_y - pi_rj45_w/2, pi_t])
        cube([21, pi_rj45_w, pi_rj45_h]);
    // USB stacks
    for (y=[9, 27]) color("silver") translate([pi_l - 17 + pi_overhang, y - 6.5, pi_t]) cube([17, 13, 16]);
    // USB-C on long edge
    color("silver") translate([11.2 - 4.5, -1.5, pi_t]) cube([9, 7.5, 3.2]);
}

module dummy_bay() {
    // two LM2596 modules
    for (y0 = lm_y0) {
        color("royalblue") translate([wall + (bay_x - lm_w)/2, wall + y0, floor_t + lm_ledge])
            cube([lm_w, lm_l, 1.6]);
        color("black") translate([wall + (bay_x - 13)/2, wall + y0 + 14, floor_t + lm_ledge + 1.6])
            cube([13, 15, 8]);     // inductor
    }
    // two Wago 221-415 (approximate)
    for (i=[0:1]) color("orange")
        translate([wall + 8, wall + lm_y0[i] + lm_l + 4 + i*2, floor_t + 3])
            cube([18.8, 14, 8.5]);
}

module dummy_fans() {
    for (side=[0,1]) color("sienna")
        translate([fan_cx - fan_size/2,
                   side ? wall + int_y - fan_thick : wall,
                   fan_cz - fan_size/2])
            cube([fan_size, fan_thick, fan_size]);
}

module assembly() {
    base();
    if (fans) dummy_fans();
    for (py = pi_y)
        translate([wall + pi_x0, wall + py, floor_t + pcb_z]) dummy_pi();
    dummy_bay();
    %translate([0, 0, ext_z + 6]) lid();
}

if (part == "base") base();
else if (part == "lid") rotate([180,0,0]) lid();   // print face-down
else assembly();

echo(str("External size (mm): ", ext_x, " x ", ext_y, " x ", ext_z + lid_t));
