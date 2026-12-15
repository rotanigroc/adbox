// adbox side plate: QR code for http://unblock.home plus a covered
// pocket for the spare microSD card. Sticks onto the case side wall
// between the low and high vent rows with VHB foam tape.
// Units mm. Plate XY = face, Z = thickness (back on the bed).
//
// Parts: openscad -D 'part="plate"' -o side-plate.stl side-plate.scad
//        part = "plate" | "cover" | "preview"
//        Multi-colour: part = "body" + part = "face" share one origin; import both
//        into the slicer as one object with two parts and give "face" its own filament.

part = "preview";
$fn = 48;
hooks = false;          // true in plate_hook.scad: tabs + clips into the vent slots

/* ---------- plate ---------- */
pw = 100;  ph = 60;  pt = 4.4;  pr = 3;
raise = 0.8;            // QR + text height (swap filament at z = pt)
small_sz = 3.0;  small_grow = 0.1;   // min printable text: bold 3 mm, strokes ~0.6 mm

/* ---------- QR (decoded: http://unblock.home, 25 x 25) ---------- */
qr = [
  "1111111000010100101111111",
  "1000001001000011101000001",
  "1011101010100010101011101",
  "1011101011110110001011101",
  "1011101011111000101011101",
  "1000001010110011001000001",
  "1111111010101010101111111",
  "0000000010110011000000000",
  "1011111000010000001111100",
  "1011110000100100100100010",
  "0100001001010111001011011",
  "1011010100001100100110001",
  "1011111001011010011010111",
  "1001000111100000000101010",
  "1010111001011001110101011",
  "1000000001110010001101001",
  "1010101000110000111110100",
  "0000000011001111100011100",
  "1111111000000110101011111",
  "1000001010101100100011010",
  "1011101010001011111111101",
  "1011101011000000111110111",
  "1011101011111001000100101",
  "1000001000110011110111001",
  "1111111011110000010111111"
];

mod = 1.8;              // module size -> 45 mm code
qr_x = 5.5;  qr_y = (ph - 25*mod)/2;

/* ---------- microSD pocket + swing cover ---------- */
sd_w = 11.6;  sd_h = 15.6;  sd_d = 1.4;   // card 11 x 15 x 1.0
sd_x = 61;    sd_y = 9;
notch_r = 4.5; notch_d = 2.4;             // finger scoop at the bottom end
piv_x = 86;   piv_y = 17;                 // M2.5 heat-set insert (2.5 mm long)
ins_d = 3.2;  ins_depth = 3.8;
cov_t = 2.4;  cov_hole = 2.9;  cov_m = 2.5; // cover overlaps the pocket by 2.5


/* ---------- vent-slot hooks (plate_hook.scad sets hooks = true) ----------
   For the YELLOW-sled side wall (the red side has a sled 1.2 mm behind the
   wall). Plate local u = 109.15 - case X; plate y = case Z - 20.
   High vent slots: case Z 83.4..89.4 -> y 63.4..69.4, centres u = 63.55 - 6i.
   Low vent slots:  case Z 4.4..16.4  -> y -15.6..-3.6, centres u = 79.55 - 6i.
   Slots are 2.4 wide, wall 2.4 thick. */
top_u  = [15.55, 57.55];   // high slots i = 8, 1
bot_u  = [19.55, 55.55];   // low slots i = 10, 4 (clear of the cover's swing)
cl_w   = 1.8;              // clip width (fits the 2.4 slot)
cl_h   = 2.4;              // clip bar height
cl_tip = 2.8;              // tip that drops behind the wall
cl_tt  = 1.2;              // tip thickness
cl_head = 1.2;             // head thickness on the face side
case_wall = 2.4;
cl_len = pt + case_wall + 0.3 + cl_tt;   // bar: tab face -> through the wall, tip 0.3 behind it
tab_w  = 7;  nfit = 0.15;
top_bar_y = 63.4;                // bar rests on the bottom edge of the high slot
bot_bar_y = 16.4 - 0.3 - 20 - cl_h;  // bar top 0.3 under the top edge of the low slot

module hook_tabs() {
    for (u = top_u) translate([u - tab_w/2, ph - 1, 0]) cube([tab_w, top_bar_y + cl_h + 2.2 - ph + 1, pt]);
    for (u = bot_u) translate([u - tab_w/2, bot_bar_y - 2.2, 0]) cube([tab_w, -bot_bar_y + 2.2 + 1, pt]);
}
module hook_notches() {
    // top: open upward, the bar seats on the notch bottom
    for (u = top_u) translate([u - cl_w/2 - nfit, top_bar_y - nfit, -1]) cube([cl_w + 2*nfit, 20, pt + 2]);
    // bottom: open downward, the notch top stops the plate lifting
    for (u = bot_u) translate([u - cl_w/2 - nfit, bot_bar_y - 20, -1]) cube([cl_w + 2*nfit, 20 + cl_h + nfit, pt + 2]);
}
// clip profile in the (along-bar, up) plane, extruded cl_w: print it lying flat
module clip_2d() {
    // head (face side), bar, tip (behind the wall, pointing down)
    translate([0, -2]) square([cl_head, cl_h + 4]);
    square([cl_head + cl_len, cl_h]);
    translate([cl_head + cl_len - cl_tt, -cl_tip]) square([cl_tt, cl_tip + cl_h]);
}
module clip() { linear_extrude(cl_w) clip_2d(); }
// clip placed in plate coordinates (bar along -z from the face into the wall)
module clip_placed(u, ybar) {
    translate([u - cl_w/2, ybar, pt + cl_head]) rotate([0, 90, 0]) linear_extrude(cl_w) clip_2d();
}

module rbox(w, h, t, r) {
    hull() for (x = [r, w-r], y = [r, h-r]) translate([x, y, 0]) cylinder(r=r, h=t);
}

module cover_shape() {
    hull() {
        translate([piv_x, piv_y]) circle(r=6);
        translate([sd_x - cov_m, sd_y - cov_m - 1])
            square([sd_w + 2*cov_m, sd_h + 2*cov_m + 1]);
    }
}

module plate_body() {
    difference() {
        union() { rbox(pw, ph, pt, pr); if (hooks) hook_tabs(); }
        if (hooks) hook_notches();
        // card pocket, open to the face
        translate([sd_x, sd_y, pt - sd_d]) cube([sd_w, sd_h, sd_d + 1]);
        // finger scoop to lift the card out
        translate([sd_x + sd_w/2, sd_y, pt - notch_d]) cylinder(r=notch_r, h=notch_d + 1);
        // pivot insert hole
        translate([piv_x, piv_y, pt - ins_depth]) cylinder(d=ins_d, h=ins_depth + 1);
    }
}

module plate() {
    plate_body();
    face_art();
}

module face_art() {
    // raised QR modules
    for (j = [0:24], i = [0:24])
        if (qr[j][i] == "1")
            translate([qr_x + i*mod, qr_y + (24-j)*mod, pt - 0.01]) cube([mod, mod, raise + 0.01]);
    // raised text
    translate([0, 0, pt - 0.01]) linear_extrude(raise + 0.01) {
        translate([55.5, 52.5]) text("Scan or go to", size=3.6, font="Liberation Sans:style=Bold");
        translate([55.5, 45.5]) text("unblock.home", size=4.1, font="Liberation Sans:style=Bold");
        // small lines: bold + 0.1 mm grow so every stroke is >= ~0.6 mm (a 0.4 nozzle
        // drops thinner strokes; the regular 3.2 mm text misprinted on the first plate)
        offset(delta=small_grow) {
            translate([55.5, 39.5]) text("to pause ad blocking", size=small_sz, font="Liberation Sans:style=Bold");
            translate([55.5, 35])   text("or ask to allow",      size=small_sz, font="Liberation Sans:style=Bold");
            translate([55.5, 30.5]) text("a site",               size=small_sz, font="Liberation Sans:style=Bold");
            translate([sd_x - 1, 1.4]) text("Spare SD", size=small_sz, font="Liberation Sans:style=Bold");
        }
    }
}

module cover() {
    difference() {
        linear_extrude(cov_t) cover_shape();
        translate([piv_x, piv_y, -1]) cylinder(d=cov_hole, h=cov_t + 2);
        // shallow grip lines on the free end
        for (k = [0:2]) translate([sd_x - cov_m + 2 + k*2.2, sd_y + 2, cov_t - 0.5])
            cube([1, sd_h - 4, 1]);
    }
}

if (part == "plate") plate();
else if (part == "body") plate_body();      // multi-colour: base colour
else if (part == "face") face_art();        // multi-colour: QR + text colour
else if (part == "cover") cover();
else if (part == "clip") clip();              // hooks: print 4 (+ a spare)
else if (part == "clips") for (k = [0:4]) translate([0, k*10, 0]) clip();
else if (part == "art") projection() face_art();
else if (part == "preview" && hooks) {
    // yellow-side wall in plate coordinates (wall behind the plate, z -2.4..0)
    color("lightgray") difference() {
        translate([-9.15, -20, -case_wall]) cube([118.3, 101.4, case_wall]);
        for (i = [0:12]) translate([79.55 - 6*i - 1.2, -15.6, -case_wall - 1]) cube([2.4, 12, case_wall + 2]);
        for (i = [0:8])  translate([63.55 - 6*i - 1.2, 63.4, -case_wall - 1]) cube([2.4, 6, case_wall + 2]);
    }
    color("white") plate();
    color("dimgray") translate([0, 0, pt]) cover();
    color("orange") { for (u = top_u) clip_placed(u, top_bar_y); for (u = bot_u) clip_placed(u, bot_bar_y); }
}
else if (part == "preview") {
    // case side wall (y = 0 face of the vertical base) with its vent rows
    ext_x = 118.3; ext_z = 101.4;
    color("lightgray") difference() {
        translate([0, 0, 0]) cube([ext_x, 2.4, ext_z]);
        for (i = [0:12]) translate([2.4 + 26 + i*6, -1, 4.4]) cube([2.4, 5, 12]);
        for (i = [0:8])  translate([2.4 + 42 + i*6, -1, 83.4]) cube([2.4, 5, 6]);
    }
    // plate on the wall face, centred in the free band z 16.4 .. 83.4
    translate([ext_x/2 - pw/2, 0, 50 - ph/2]) rotate([90, 0, 0]) {
        color("white") plate();
        color("dimgray") translate([0, 0, pt]) cover();
    }
}
