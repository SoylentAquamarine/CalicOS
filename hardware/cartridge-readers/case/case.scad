// Box for the CalicOS cartridge readers.  EXPERIMENTAL: never printed.
// One base fits all four.  Each reader has its own lid.
//
//   openscad -D 'part="lid"' -D 'reader="atari2600"' -o lid.stl case.scad
//   part:   base, lid, spacer, door_post, all
//   reader: atari2600, c64, vic20, atari8bit
part = "all";
reader = "atari2600";

// ---- measure these on your own parts
door_post_height = 21;     // Atari 2600 only: how far the posts stand above the lid
door_post_width = 5;
door_post_thick = 2.4;
gap = 0.4;                 // extra room around everything that passes through a hole

// ---- the circuit board (same numbers as tools/readers.py and make_boards.py)
W = 100; H = 76; T = 1.6;
holes = [[4, 4], [96, 4], [4, 72], [96, 72]];
slot_y = 14;  usb_y = 57;  led = [76, 64];  button = [88, 64];

// ---- sockets: length, depth, height, spacer height, contacts in a row, contact spacing
function sock(r) = r == "atari2600" ? [37.08, 8.89, 15.24, 8.5, 12, 2.54]
                 : r == "c64"       ? [62.48, 8.89, 15.24, 8.5, 22, 2.54]
                 : r == "vic20"     ? [95.05, 8.71, 12.01, 3.0, 22, 3.9624]
                 :                    [44.70, 8.89, 15.24, 8.5, 15, 2.54];
function name(r) = r == "atari2600" ? "ATARI 2600" : r == "c64" ? "COMMODORE 64 / 128"
                 : r == "vic20" ? "COMMODORE VIC-20" : "ATARI 400 800 XL XE";
S = sock(reader);

wall = 2.4; room = 0.5; floor_t = 2; below = 12.5;   // room under the board for the parts
back = 28.5;                                         // the lid is low behind this line, so shells can come down
lo_gap = 1.6; lo_t = 1.6; hi_gap = 4; hi_t = 2;
lo_top = T + lo_gap + lo_t; hi_top = T + hi_gap + hi_t;
$fn = 48;

module outline(z0, z1, off, r = 3) translate([0, 0, z0]) linear_extrude(z1 - z0) offset(r) offset(off - r) square([W, H]);

module base() difference() {
  union() {
    difference() { outline(-below - floor_t, T, room + wall); outline(-below, T + 1, room, 1); }
    for (h = holes) translate([h[0], h[1], -below - 1]) cylinder(d = 7.4, h = below + 1);
  }
  for (h = holes) translate([h[0], h[1], -11]) cylinder(d = 2.6, h = 20);              // M3 screws cut their own thread
  translate([-10, usb_y - 6.5, -9.2]) cube([12, 13, 8.6]);                             // USB plug
}

module lid() difference() {
  union() {
    difference() {
      union() {
        outline(T, lo_top, room + wall);
        intersection() { outline(T, hi_top, room + wall); translate([-20, back - 2, 0]) cube([W + 40, H + 40, 40]); }
      }
      intersection() { outline(T - 1, T + lo_gap, room, 1); translate([-20, -20, -5]) cube([W + 40, back + 20, 40]); }
      intersection() { outline(T - 1, T + hi_gap, room, 1); translate([-20, back, -5]) cube([W + 40, H + 40, 40]); }
    }
    for (h = holes) translate([h[0], h[1], T]) cylinder(d = 7.4, h = (h[1] < back ? lo_top : hi_top) - T - .5);
  }
  for (h = holes) translate([h[0], h[1], 0]) { t = h[1] < back ? lo_top : hi_top;
    cylinder(d = 3.4, h = 30); translate([0, 0, t - 1.7]) cylinder(d1 = 3.4, d2 = 6.8, h = 1.71); }
  translate([W / 2 - S[0] / 2 - gap, slot_y - S[1] / 2 - gap, -1]) cube([S[0] + 2 * gap, S[1] + 2 * gap, 30]);
  translate([led[0], led[1], 0]) cylinder(d = 3.5, h = 30);
  translate([button[0], button[1], 0]) cylinder(d = 4.4, h = 30);
  if (reader == "atari2600") for (s = [-1, 1]) translate([W / 2 + s * 29.5 - 8, slot_y - door_post_thick / 2 - gap / 2, 0]) cube([16, door_post_thick + gap, 30]);
  translate([W / 2, 23.6, lo_top - .5]) linear_extrude(2) mirror([0, 1]) text("LABEL FACES THIS WAY", size = 3.6, halign = "center", valign = "center", font = "Liberation Sans:style=Bold", spacing = 1.1);
  translate([W / 2, 42, hi_top - .6]) linear_extrude(2) mirror([0, 1]) text(name(reader), size = 6, halign = "center", valign = "center", font = "Liberation Sans:style=Bold");
  translate([W / 2 - 15, 64, hi_top - .6]) linear_extrude(2) mirror([0, 1]) text("CARTRIDGE READER", size = 4, halign = "center", valign = "center", font = "Liberation Sans:style=Bold");
}

// goes between the board and the socket, to lift the socket up into the cartridge
module spacer() translate([W / 2, slot_y, T]) difference() {
  translate([-S[0] / 2, -S[1] / 2, 0]) cube([S[0], S[1], S[3]]);
  for (s = [-1, 1]) translate([-(S[4] - 1) * S[5] / 2 - .9, s * 2.54 - .75, -1]) cube([(S[4] - 1) * S[5] + 1.8, 1.5, S[3] + 2]);
}

module door_post() {      // foot is trapped under the lid; slide it to fit, then glue
  translate([-4, -3, 0]) cube([8, 6, 1.4]);
  translate([-door_post_width / 2, -door_post_thick / 2, 0]) cube([door_post_width, door_post_thick, lo_gap + lo_t + door_post_height]);
}

// rough shapes of the real parts, for checking the fit
module parts() {
  color("seagreen") cube([W, H, T]);
  color("darkgreen") translate([W / 2 - S[0] / 2, slot_y - S[1] / 2, T + S[3]]) cube([S[0], S[1], S[2]]);
  color("silver") translate([-1.3, usb_y - 4, -6.2]) cube([6, 8, 2.7]);
  color("green") translate([0, usb_y - 10.5, -3.54]) cube([51, 21, 1]);
  color("dimgray") for (x = [[12.4, 10], [36, 10], [59.6, 10], [84, 12.7]]) translate([x[0] - x[1], 31, -9]) cube([2 * x[1], 10, 9]);
  color("navy") translate([52, 62, -11.5]) cube([20, 10, 11.5]);
  color("dimgray") translate([button[0] - 3, button[1] - 3, T]) cube([6, 6, 3.5]);
  color("black") translate([button[0], button[1], T]) cylinder(d = 3.5, h = 9.5);
  color("red") translate([led[0], led[1], T]) cylinder(d = 3, h = 5.3);
}
// preview is drawn with the front toward you (y runs from back to front on the board)
module view() mirror([0, 1, 0]) children();

if (part == "base") view() base();
if (part == "lid") view() lid();
if (part == "spacer") spacer();
if (part == "door_post") door_post();
if (part == "clash") view() intersection() { union() { base(); lid(); spacer(); } parts(); }
if (part == "all") view() { color("beige") base(); color("beige") lid(); color("orange") spacer(); parts();
  if (reader == "atari2600") color("orange") for (s = [-1, 1]) translate([W / 2 + s * 29.5, slot_y, T]) door_post(); }
