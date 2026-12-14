namespace loon;

import std;
import os;
import src.core.frame;
import src.core.layout;
import src.core.style;

struct TerminalSize { width: i32, height: i32 }
enum ViewportMode { Fullscreen, Fixed, Inline }
// What a terminal can show: attributes only, the 16 themed system colours, the 256-colour palette, or
// 24-bit colour. A session's is `session.options.profile`, detected when it opens; pass it to painters
// that adapt, and check colours with `color_for_profile` and `colors_for_profile`.
enum ColorProfile { Monochrome, Ansi16, Ansi256, TrueColor }
enum Input { Data, Timeout, Resized, Closed, Error }
enum MouseMode { Off, Buttons, Drag, Motion }

// How a session treats interruptions. Ctrl+C is the same interruption on every system: in raw mode it
// arrives as a key, and a session turns it into `Interruption.Interrupt` instead of delivering the key.
// POSIX adds SIGINT, SIGTERM and SIGHUP (kill, closing the window, a service manager), held pending
// by blocking them, which is also why they are polled for. Windows delivers no event for Ctrl+Break,
// console close, logoff or shutdown to a program that cannot register a callback, so those still end
// the process at once with the console modes left as they were. Off leaves every default action, and
// Ctrl+C an ordinary key. Quit makes `run_loop` and `run_effects` stop cleanly. Report also delivers
// `Event.Interrupt` to the application, which decides. Quit and Report trap from `open` until `close`,
// so a session restores the terminal before the process ends. A second interruption before the first
// is cleared takes the default action (POSIX signals) or reaches the application as a key (Ctrl+C).
enum InterruptMode { Off, Quit, Report }

struct InputModes {
    mouse:         MouseMode = MouseMode.Off,
    focus:         bool      = false,
    paste:         bool      = false,
    extended_keys: bool      = false,
    // Kitty flags 1|2|8|16: every key, including plain text, arrives as CSI u with press, repeat,
    // and release events and the produced text. Implies extended_keys.
    all_keys: bool = false,
    // win32-input-mode (DECSET 9001): Windows Terminal reports every key with its Windows key code, so Ctrl+Enter,
    // Ctrl+punctuation and key releases arrive as themselves. `loon_terminal::probe_capabilities` turns it on for a
    // session that asked for extended_keys when the terminal recognises the mode and has no kitty keyboard protocol.
    win32_keys: bool = false,
}

struct Viewport {
    mode: ViewportMode = ViewportMode.Fullscreen,
    area: Rect         = Rect { .. },
}

struct TerminalOptions {
    viewport: Viewport     = Viewport { .. },
    size:     TerminalSize = TerminalSize { 80, 24 },
    profile:  ColorProfile = ColorProfile.TrueColor,
    input:    InputModes   = InputModes { .. },
    // Quit by default: see `InterruptMode`.
    interrupts: InterruptMode = InterruptMode.Quit,
}

struct Presentation {
    area:    Rect         = Rect { .. },
    known:   bool         = false,
    profile: ColorProfile = ColorProfile.TrueColor,
    mode:    ViewportMode = ViewportMode.Fullscreen,
}

fn fixed_viewport(area: Rect) -> Viewport { Viewport { ViewportMode.Fixed, area } }
fn inline_viewport(height: i32) -> Viewport { Viewport { ViewportMode.Inline, Rect { height: height, .. } } }

fn valid_terminal_size(size: TerminalSize) -> bool {
    size.width > 0 && size.height > 0 && size.width <= MAX_FRAME_DIMENSION && size.height <= MAX_FRAME_DIMENSION
        && (size.width as i64) * size.height <= MAX_FRAME_CELLS
}

fn viewport_area(viewport: Viewport, size: TerminalSize) -> Rect {
    if !valid_terminal_size(size) { return Rect { .. }; }
    let display = Rect { 0, 0, size.width, size.height };
    if viewport.mode == ViewportMode.Fixed {
        let area = intersect(display, viewport.area);
        if area.width == 0 || area.height == 0 { return Rect { .. }; }
        return area;
    }
    if viewport.mode == ViewportMode.Inline {
        return Rect { 0, 0, size.width, clamp(viewport.area.height, 1, size.height) };
    }
    return display;
}

fn detail_number(out: u8[>..]&, value: i64) {
    format_uint(out, value as u64, 10, 0, '0');
}

fn detail_motion(out: u8[>..]&, count: i32, command: u8) {
    if count > 0 {
        out.append("\x1b[");
        detail_number(out, count);
        out.push(command);
    }
}

fn detail_position(out: u8[>..]&, mode: ViewportMode, x: i32, y: i32) {
    if mode == ViewportMode.Inline {
        out.append("\x1b8");
        detail_motion(out, y, 'B');
        detail_motion(out, x, 'C');
    } else {
        out.append("\x1b[");
        detail_number(out, (y as i64) + 1);
        out.push(';');
        detail_number(out, (x as i64) + 1);
        out.push('H');
    }
}

fn detail_reserve_inline(out: u8[>..]&, height: i32) {
    out.push('\r');
    for row in height - 1 { out.append("\r\n"); }
    detail_motion(out, height - 1, 'A');
    out.append("\x1b7");
}

fn ansi_begin(view: Viewport, size: TerminalSize, out: u8[>..]&) -> bool {
    out.clear();
    let area = viewport_area(view, size);
    if area.width == 0 || area.height == 0 { return false; }
    if view.mode == ViewportMode.Fullscreen { out.append("\x1b[?1049h"); }
    out.append("\x1b[0m\x1b[?25l");
    if view.mode == ViewportMode.Inline { detail_reserve_inline(out, area.height); }
    return true;
}

fn ansi_end(view: Viewport, size: TerminalSize, out: u8[>..]&) {
    out.clear();
    if view.mode == ViewportMode.Fullscreen { out.append("\x1b[?1049l"); }
    if view.mode == ViewportMode.Inline {
        detail_position(out, view.mode, 0, viewport_area(view, size).height - 1);
        out.append("\r\n");
    }
    out.append("\x1b[0m\x1b[?25h");
}

fn detail_input_mode(out: u8[>..]&, number: i32, enable: bool) {
    out.append("\x1b[?");
    detail_number(out, number);
    out.push(if enable { 'h' } else { 'l' });
}

fn ansi_input_modes(modes: InputModes, enable: bool, out: u8[>..]&) {
    if modes.mouse != MouseMode.Off {
        detail_input_mode(out, 1006, enable);
        detail_input_mode(out, match modes.mouse { Drag => 1002, Motion => 1003, _ => 1000 }, enable);
    }
    if modes.focus { detail_input_mode(out, 1004, enable); }
    if modes.paste { detail_input_mode(out, 2004, enable); }
    if modes.extended_keys || modes.all_keys {
        out.append(if !enable { "\x1b[<u" } else if modes.all_keys { "\x1b[>27u" } else { "\x1b[>3u" });
    }
    if modes.win32_keys { detail_input_mode(out, 9001, enable); }
}

// sRGB channel value to linear light, scaled to 0..65535.
const LINEAR: u16[256] = [
    0, 20, 40, 60, 80, 99, 119, 139, 159, 179, 199, 219, 241, 264, 288, 313,
    340, 367, 396, 427, 458, 491, 526, 562, 599, 637, 677, 718, 761, 805, 851, 898,
    947, 997, 1048, 1101, 1156, 1212, 1270, 1330, 1391, 1453, 1517, 1583, 1651, 1720, 1790, 1863,
    1937, 2013, 2090, 2170, 2250, 2333, 2418, 2504, 2592, 2681, 2773, 2866, 2961, 3058, 3157, 3258,
    3360, 3464, 3570, 3678, 3788, 3900, 4014, 4129, 4247, 4366, 4488, 4611, 4736, 4864, 4993, 5124,
    5257, 5392, 5530, 5669, 5810, 5953, 6099, 6246, 6395, 6547, 6700, 6856, 7014, 7174, 7335, 7500,
    7666, 7834, 8004, 8177, 8352, 8528, 8708, 8889, 9072, 9258, 9445, 9635, 9828, 10022, 10219, 10417,
    10619, 10822, 11028, 11235, 11446, 11658, 11873, 12090, 12309, 12530, 12754, 12980, 13209, 13440, 13673, 13909,
    14146, 14387, 14629, 14874, 15122, 15371, 15623, 15878, 16135, 16394, 16656, 16920, 17187, 17456, 17727, 18001,
    18277, 18556, 18837, 19121, 19407, 19696, 19987, 20281, 20577, 20876, 21177, 21481, 21787, 22096, 22407, 22721,
    23038, 23357, 23678, 24002, 24329, 24658, 24990, 25325, 25662, 26001, 26344, 26688, 27036, 27386, 27739, 28094,
    28452, 28813, 29176, 29542, 29911, 30282, 30656, 31033, 31412, 31794, 32179, 32567, 32957, 33350, 33745, 34143,
    34544, 34948, 35355, 35764, 36176, 36591, 37008, 37429, 37852, 38278, 38706, 39138, 39572, 40009, 40449, 40891,
    41337, 41785, 42236, 42690, 43147, 43606, 44069, 44534, 45002, 45473, 45947, 46423, 46903, 47385, 47871, 48359,
    48850, 49344, 49841, 50341, 50844, 51349, 51858, 52369, 52884, 53401, 53921, 54445, 54971, 55500, 56032, 56567,
    57105, 57646, 58190, 58737, 59287, 59840, 60396, 60955, 61517, 62082, 62650, 63221, 63795, 64372, 64952, 65535,
];

// Linear luminance of an RGB colour, 0..65535.
fn detail_luminance(r: i32, g: i32, b: i32) -> i32 {
    return ((2126 * (LINEAR[r] as i64) + 7152 * (LINEAR[g] as i64) + 722 * (LINEAR[b] as i64)) / 10000) as i32;
}

// Integer cube root of 0..1e9.
fn detail_cube_root(value: i64) -> i64 {
    var low:  i64 = 0;
    var high: i64 = 1000;
    while low < high {
        let middle = (low + high + 1) / 2;
        if middle * middle * middle <= value { low = middle; } else { high = middle - 1; }
    }
    return low;
}

// CIE lightness L* of an RGB colour, in tenths (0 to 1000).
fn detail_lightness(r: i32, g: i32, b: i32) -> i32 {
    let y = detail_luminance(r, g, b) as i64;
    if y <= 580 { return (9033 * y / 65535) as i32; }
    return (1160 * detail_cube_root(y * 1000000000 / 65535) / 1000 - 160) as i32;
}

// `detail_lightness` of the 256-colour palette's entries 16 to 255.
const PALETTE_LIGHTNESS: i16[240] = [
    0, 74, 140, 203, 264, 322, 343, 359, 377, 400, 428, 461, 486, 496, 507, 522, 541, 566, 621, 628,
    635, 647, 661, 678, 751, 756, 762, 770, 780, 794, 877, 880, 885, 892, 900, 910, 175, 210, 242, 280,
    324, 371, 388, 402, 417, 437, 462, 491, 515, 524, 534, 548, 567, 589, 641, 648, 655, 665, 679, 696,
    766, 771, 777, 784, 794, 808, 888, 892, 896, 902, 910, 921, 271, 292, 315, 344, 379, 417, 431, 444,
    457, 474, 497, 524, 545, 553, 562, 575, 592, 613, 663, 669, 676, 686, 699, 714, 783, 787, 792, 800,
    810, 822, 901, 904, 909, 915, 923, 933, 362, 377, 393, 415, 442, 473, 486, 495, 507, 522, 541, 565,
    583, 591, 599, 611, 627, 646, 692, 698, 705, 714, 726, 741, 805, 809, 814, 822, 831, 843, 918, 922,
    926, 932, 940, 950, 447, 459, 472, 488, 510, 536, 546, 554, 563, 577, 594, 614, 631, 638, 645, 655,
    669, 686, 728, 734, 740, 749, 759, 773, 834, 838, 843, 850, 859, 871, 942, 945, 950, 955, 962, 972,
    531, 540, 549, 563, 581, 602, 611, 618, 626, 636, 652, 669, 684, 690, 696, 705, 718, 733, 771, 776,
    781, 790, 800, 813, 868, 872, 877, 884, 892, 902, 971, 974, 977, 983, 990, 1000, 21, 54, 102, 150,
    198, 243, 287, 330, 373, 415, 455, 495, 534, 574, 612, 650, 687, 725, 762, 798, 834, 870, 904, 940,
];

// Weighted colour difference: the "redmean" approximation of perceived difference, which weighs green most and
// shifts weight between red and blue with the colours' redness, plus a lightness term so a conversion keeps the
// colour's lightness first (a gradient that brightens stays in order). `lightness` and `other` are the two
// colours' `detail_lightness`.
fn detail_color_distance(r1: i32, g1: i32, b1: i32, r2: i32, g2: i32, b2: i32, lightness: i32, other: i32) -> i32 {
    let mean = (r1 + r2) / 2;
    let r = r1 - r2;
    let g = g1 - g2;
    let b = b1 - b2;
    let l = lightness - other;
    return (((512 + mean) * r * r) >> 8) + 4 * g * g + (((767 - mean) * b * b) >> 8) + l * l / 5;
}

fn detail_palette_distance(r: i32, g: i32, b: i32, lightness: i32, index: i32) -> i32 {
    let rgb = detail_ansi_rgb(index);
    return detail_color_distance(r, g, b, ((rgb >> 16) & 255) as i32, ((rgb >> 8) & 255) as i32, (rgb & 255) as i32,
                                 lightness, PALETTE_LIGHTNESS[index - 16]);
}

fn detail_cube_level(value: i32) -> i32 {
    if value < 48 { return 0; }
    if value < 115 { return 1; }
    return (value - 35) / 40;
}

// The cube level on the other side of `value` from the nearest one (the nearest itself on an exact level).
fn detail_cube_other(value: i32, level: i32) -> i32 {
    if CUBE_LEVELS[level] < value && level < 5 { return level + 1; }
    if CUBE_LEVELS[level] > value && level > 0 { return level - 1; }
    return level;
}

// The nearest entry of the 256-colour palette's colour cube (16 to 231) or grey ramp (232 to 255) by weighted
// distance. The 16 system colours (0 to 15) are left out: terminals theme them, so their RGB is not known.
// Only the cube levels that bracket each channel (eight cube entries) and the five grey steps around the
// colour's average are compared; the tests check that this finds the nearest of all 240 entries.
fn detail_ansi256(rgb: u32) -> i32 {
    let r = ((rgb >> 16) & 255) as i32;
    let g = ((rgb >> 8) & 255) as i32;
    let b = (rgb & 255) as i32;
    let r0 = detail_cube_level(r);
    let g0 = detail_cube_level(g);
    let b0 = detail_cube_level(b);
    if CUBE_LEVELS[r0] == r && CUBE_LEVELS[g0] == g && CUBE_LEVELS[b0] == b { return 16 + 36 * r0 + 6 * g0 + b0; }
    let r1 = detail_cube_other(r, r0);
    let g1 = detail_cube_other(g, g0);
    let b1 = detail_cube_other(b, b0);
    let lightness = detail_lightness(r, g, b);
    var best:     i32 = 0;
    var distance: i32 = 2147483647;
    var ri = r0;
    loop {
        var gi = g0;
        loop {
            var bi = b0;
            loop {
                let index = 36 * ri + 6 * gi + bi;
                let d = detail_color_distance(r, g, b, CUBE_LEVELS[ri], CUBE_LEVELS[gi], CUBE_LEVELS[bi],
                                              lightness, PALETTE_LIGHTNESS[index]);
                if d < distance { distance = d; best = 16 + index; }
                if bi == b1 { break; }
                bi = b1;
            }
            if gi == g1 { break; }
            gi = g1;
        }
        if ri == r1 { break; }
        ri = r1;
    }
    let step = clamp(((r + g + b) / 3 - 3) / 10, 0, 23);
    for near in max(0, step - 2)..min(23, step + 2) + 1 {
        let level = 8 + 10 * near;
        let d = detail_color_distance(r, g, b, level, level, level, lightness, PALETTE_LIGHTNESS[216 + near]);
        if d < distance { distance = d; best = 232 + near; }
    }
    return best;
}

// OKLab of an RGB colour, in thousandths: lightness 0 to 1000, and the a (green to red) and b (blue to yellow)
// axes, about -320 to 320. Integer arithmetic, so every platform converts alike.
fn detail_oklab(rgb: u32) -> i32, i32, i32 {
    let r = LINEAR[((rgb >> 16) & 255) as i32] as i64;
    let g = LINEAR[((rgb >> 8) & 255) as i32] as i64;
    let b = LINEAR[(rgb & 255) as i32] as i64;
    // LMS cone response (0..65535), then its cube root (0..1000).
    let l = (4122214708 * r + 5363325363 * g + 514459929 * b) / 10000000000;
    let m = (2119034982 * r + 6806995451 * g + 1073969566 * b) / 10000000000;
    let s = (883024619 * r + 2817188376 * g + 6299787005 * b) / 10000000000;
    let l3 = detail_cube_root(clamp(l, 0, 65535) * 1000000000 / 65535);
    let m3 = detail_cube_root(clamp(m, 0, 65535) * 1000000000 / 65535);
    let s3 = detail_cube_root(clamp(s, 0, 65535) * 1000000000 / 65535);
    let lightness = (2104542553 * l3 + 7936177850 * m3 - 40720468 * s3) / 10000000000;
    let a = (19779984951 * l3 - 24285922050 * m3 + 4505937099 * s3) / 10000000000;
    let bb = (259040371 * l3 + 7827717662 * m3 - 8086757660 * s3) / 10000000000;
    return lightness as i32, a as i32, bb as i32;
}

// The integer square root of 0 or more.
fn detail_square_root(value: i64) -> i64 {
    if value <= 0 { return 0; }
    var x = value;
    var y = (x + 1) / 2;
    while y < x {
        x = y;
        y = (x + value / x) / 2;
    }
    return x;
}

const RAMP_CANDIDATES = 8;
// Costs in the ramp's search: each tenth of lightness (L*) a step goes against the gradient, and the weight of the
// squared OKLab distance between a colour and an entry.
const RAMP_REVERSAL:        i64 = 4000;
const RAMP_DISTANCE_WEIGHT: i64 = 4;
// Costs of a candidate entry (see `detail_ramp_penalty`): the square of chroma lost below RAMP_FULL_CHROMA per cent
// (or gained by an entry for a grey), and the hue miss, weighed by chroma.
const RAMP_CHROMA_WEIGHT: i64 = 40;
const RAMP_HUE_WEIGHT:    i64 = 260;
// The gradient's lightness and hue are followed over this many colours; where its hue holds still, a step that
// turns hue costs RAMP_STILL_TURN a degree (a step against its turn costs 500 a degree).
const RAMP_HUE_WINDOW = 8;
const RAMP_STILL_TURN: i64 = 50;

// What can go wrong when a gradient is converted to palette entries `shown` (one per colour): steps between
// entries whose lightness moves against the gradient's (`reversals`), colours with a hue shown as greys (`greyed`;
// a near-black colour may be a grey), and steps whose hue turns more than 5 degrees against the gradient's over the
// last eight colours (`turns`). `bands` counts the runs of one entry, and `hued` those runs whose entry shows a hue
// where the gradient has one. Hue and chroma are measured in OKLab, as `palette_ramp` measures them.
struct RampFaults { reversals: i64 = 0, greyed: i64 = 0, turns: i64 = 0, bands: i64 = 0, hued: i64 = 0 }

// The `RampFaults` of converting `colors` to the palette entries `shown`, one per colour.
fn ramp_faults(colors: const u32[:], shown: const i32[:]) -> RampFaults {
    var faults = RampFaults { .. };
    for t in colors.len {
        let source = detail_ramp_lab(colors[t]);
        let entry = detail_ramp_lab(detail_ansi_rgb(shown[t]));
        let hued = source.chroma >= RAMP_GREY_CHROMA;
        let shows_hue = entry.chroma >= RAMP_GREY_CHROMA;
        if hued && !shows_hue && source.lightness >= RAMP_DARK { faults.greyed++; }
        if t > 0 && shown[t] == shown[t - 1] { continue; }
        faults.bands++;
        if hued && shows_hue { faults.hued++; }
        if t == 0 { continue; }
        let c = colors[t];
        let p = colors[t - 1];
        let rise = detail_lightness(((c >> 16) & 255) as i32, ((c >> 8) & 255) as i32, (c & 255) as i32)
                   - detail_lightness(((p >> 16) & 255) as i32, ((p >> 8) & 255) as i32, (p & 255) as i32);
        let step = PALETTE_LIGHTNESS[shown[t] - 16] - PALETTE_LIGHTNESS[shown[t - 1] - 16];
        if (step > 0 && rise < 0) || (step < 0 && rise > 0) { faults.reversals++; }
        let wanted = detail_lab_turn(detail_ramp_lab(colors[max(0, t - RAMP_HUE_WINDOW)]), source);
        let turn = detail_lab_turn(detail_ramp_lab(detail_ansi_rgb(shown[t - 1])), entry);
        if turn * wanted < 0 && abs(turn) > 5 { faults.turns++; }
    }
    return faults;
}

// A colour in OKLab (thousandths) with its chroma, for the ramp's chroma and hue rules.
struct detail_ramp_colour { lightness: i32 = 0, a: i32 = 0, b: i32 = 0, chroma: i32 = 0 }

fn detail_ramp_lab(rgb: u32) -> detail_ramp_colour {
    let l, a, b = detail_oklab(rgb);
    return detail_ramp_colour { l, a, b, detail_square_root((a as i64) * a + (b as i64) * b) as i32 };
}

// How far apart two OKLab hues are: 1000 times one minus the cosine of the angle between them (0 for the same hue,
// 94 at 25 degrees, 2000 for opposite hues). 0 when either has no chroma.
fn detail_hue_miss(x: detail_ramp_colour, y: detail_ramp_colour) -> i64 {
    if x.chroma == 0 || y.chroma == 0 { return 0; }
    let dot = (x.a as i64) * y.a + (x.b as i64) * y.b;
    return 1000 - 1000 * dot / ((x.chroma as i64) * y.chroma);
}

// The signed turn in degrees from hue `x` to hue `y` (positive counterclockwise in the a-b plane), 0 when either is
// grey.
fn detail_lab_turn(x: detail_ramp_colour, y: detail_ramp_colour) -> i64 {
    if x.chroma < RAMP_GREY_CHROMA || y.chroma < RAMP_GREY_CHROMA { return 0; }
    let degrees = detail_square_root(6567 * detail_hue_miss(x, y) / 1000);
    let cross = (x.a as i64) * y.b - (x.b as i64) * y.a;
    return if cross < 0 { -degrees } else { degrees };
}

// Below this OKLab chroma a colour reads as grey; below this lightness as near-black.
const RAMP_GREY_CHROMA = 30;
const RAMP_DARK = 250;
// An entry shown for a colour with a hue keeps at least RAMP_KEEP_CHROMA per cent of its chroma and comes within
// RAMP_HUE_MISS (25 degrees, see `detail_hue_miss`) of its hue, or it costs RAMP_OUT_OF_RANGE: it is taken only
// where no entry near enough meets both. Below RAMP_FULL_CHROMA per cent the chroma it loses costs too.
const RAMP_KEEP_CHROMA = 85;
const RAMP_FULL_CHROMA = 90;
const RAMP_HUE_MISS = 94;
const RAMP_OUT_OF_RANGE: i64 = 1000000;

// What a palette entry costs as the conversion of a colour, on top of their distance: lost chroma, hue error, and
// colour where the colour is grey. A near-black colour may become a grey, or a dark entry of its own hue.
fn detail_ramp_penalty(source: detail_ramp_colour, entry: detail_ramp_colour) -> i64 {
    if source.chroma < RAMP_GREY_CHROMA {
        let excess = (entry.chroma - source.chroma - RAMP_GREY_CHROMA) as i64;
        return if excess > 0 { RAMP_CHROMA_WEIGHT * excess * excess } else { 0 };
    }
    var penalty: i64 = 0;
    let dark = source.lightness < RAMP_DARK;
    if entry.chroma < RAMP_GREY_CHROMA && dark { return 0; }
    if 100 * entry.chroma < RAMP_KEEP_CHROMA * source.chroma { penalty += RAMP_OUT_OF_RANGE; }
    let full = RAMP_FULL_CHROMA * source.chroma / 100;
    if entry.chroma < full && !dark {
        let lost = (full - entry.chroma) as i64;
        penalty += RAMP_CHROMA_WEIGHT * lost * lost;
    }
    let miss = detail_hue_miss(source, entry);
    if miss > RAMP_HUE_MISS { penalty += RAMP_OUT_OF_RANGE; }
    penalty += RAMP_HUE_WEIGHT * miss * min(source.chroma, 200) / 200;
    return penalty;
}

// How many of `colors` the entries `shown` fade (less than RAMP_KEEP_CHROMA per cent of a colour's chroma, a grey
// for a near-black colour excepted) and how many they show off hue (more than RAMP_HUE_MISS away).
fn detail_ramp_misses(colors: const u32[:], shown: const i32[:], palette: const detail_ramp_colour[:]) -> i64, i64 {
    var faded: i64 = 0;
    var off:   i64 = 0;
    for t in colors.len {
        let source = detail_ramp_lab(colors[t]);
        let entry = palette[shown[t] - 16];
        if source.chroma < RAMP_GREY_CHROMA { continue; }
        let grey = entry.chroma < RAMP_GREY_CHROMA;
        if grey && source.lightness < RAMP_DARK { continue; }
        if 100 * entry.chroma < RAMP_KEEP_CHROMA * source.chroma { faded++; }
        if !grey && detail_hue_miss(source, entry) > RAMP_HUE_MISS { off++; }
    }
    return faded, off;
}

// Converts the colours of a gradient, in order, for `profile` as a whole rather than one by one. Each colour's
// nearest 256-colour entry alone can step back in lightness, swing hue to and fro where the gradient passes between
// the palette's cube points (an orange-to-violet ramp gets 215, 214, 208 with hues 30, 41, 31), or fade a saturated
// colour to a dusty one. Here each colour may take any of its eight nearest entries in OKLab, and the entries chosen
// together are the nearest whose lightness and hue move only the way the gradient's do. An entry keeps at least
// 85 per cent of its colour's chroma and comes within 25 degrees of its hue unless no entry near it does; a
// near-black colour becomes a grey or a dark entry of its own hue; a grey colour stays grey. A colour may repeat
// rather than step to a wrong one. Where that is worse than converting each colour on its own in lightness order,
// greys, hue turns (`ramp_faults`), faded colours or hues off by more than 25 degrees, or no better in any of them
// and with fewer than two thirds of its bands, each colour is converted on its own instead. TrueColor keeps the
// colours, Ansi16 converts each (its six hues leave no choice to make), and Monochrome gives Color.Default. Paint a
// gradient at 256 colours from these, sampled once per cell or band.
fn palette_ramp(colors: const u32[:], profile: ColorProfile, out: Color[>..]&) {
    out.clear();
    if profile != ColorProfile.Ansi256 {
        for c in colors {
            out.push(match profile {
                TrueColor => rgb(c),
                Ansi16 => Color.Indexed { detail_ansi16(c) as u8 },
                _ => Color.Default,
            });
        }
        return;
    }
    let n = colors.len;
    if n == 0 { return; }
    var palette: detail_ramp_colour[>..] = [];
    for i in 16..256 { palette.push(detail_ramp_lab(detail_ansi_rgb(i as i32))); }
    var candidates: i32[>..] = [];
    var cost:       i64[>..] = [];
    var from:       i32[>..] = [];
    for t in n {
        let c = colors[t];
        let source = detail_ramp_lab(c);
        let r = ((c >> 16) & 255) as i32;
        let g = ((c >> 8) & 255) as i32;
        let b = (c & 255) as i32;
        let lightness = detail_lightness(r, g, b);
        // The nearest entries, kept sorted by their cost: OKLab distance plus `detail_ramp_penalty`.
        var best:  i32[RAMP_CANDIDATES] = [0; RAMP_CANDIDATES];
        var score: i64[RAMP_CANDIDATES] = [9223372036854775807; RAMP_CANDIDATES];
        for i in 16..256 {
            let entry = palette[i - 16];
            let dl = (source.lightness - entry.lightness) as i64;
            let da = (source.a - entry.a) as i64;
            let db = (source.b - entry.b) as i64;
            let d = RAMP_DISTANCE_WEIGHT * (dl * dl + da * da + db * db) + detail_ramp_penalty(source, entry);
            if d >= score[RAMP_CANDIDATES - 1] { continue; }
            var at = RAMP_CANDIDATES - 1;
            while at > 0 && score[at - 1] > d {
                score[at] = score[at - 1];
                best[at] = best[at - 1];
                at--;
            }
            score[at] = d;
            best[at] = i as i32;
        }
        for k in RAMP_CANDIDATES {
            candidates.push(best[k]);
            if t == 0 { cost.push(score[k]); from.push(-1); continue; }
            // The cheapest way here from the previous colour's choices: a step to another entry costs extra
            // for each tenth of lightness against the gradient's direction, and for each degree of hue
            // against its turn (or any turn where its hue holds still).
            let previous = colors[t - 1];
            // The way the gradient's lightness goes, over the last RAMP_HUE_WINDOW colours (a dip of a step or two
            // is not a turn).
            let earlier_colour = colors[max(0, t - RAMP_HUE_WINDOW)];
            let rise = lightness - detail_lightness(((earlier_colour >> 16) & 255) as i32, ((earlier_colour >> 8) & 255) as i32,
                                                    (earlier_colour & 255) as i32);
            // The way the gradient's hue turns, over the last RAMP_HUE_WINDOW colours (one step can be too small
            // to show it).
            let back = detail_ramp_lab(colors[max(0, t - RAMP_HUE_WINDOW)]);
            let hues_known = source.chroma >= RAMP_GREY_CHROMA && back.chroma >= RAMP_GREY_CHROMA;
            let wanted_hue = if hues_known { detail_lab_turn(back, source) } else { 0 };
            var cheapest: i64 = 9223372036854775807;
            var via:      i32 = 0;
            for p in RAMP_CANDIDATES {
                let before = (t - 1) * RAMP_CANDIDATES + p;
                var total = cost[before];
                let entry = candidates[before];
                if entry != best[k] {
                    let step = (PALETTE_LIGHTNESS[best[k] - 16] - PALETTE_LIGHTNESS[entry - 16]) as i64;
                    if (step > 0 && rise < 0) || (step < 0 && rise > 0) { total += RAMP_REVERSAL * abs(step); }
                    let shown = palette[best[k] - 16];
                    let earlier = palette[entry - 16];
                    if hues_known && shown.chroma >= RAMP_GREY_CHROMA && earlier.chroma >= RAMP_GREY_CHROMA {
                        let turn = detail_lab_turn(earlier, shown);
                        if turn * wanted_hue < 0 { total += 500 * abs(turn); }
                        else if abs(wanted_hue) < 2 && turn != 0 { total += RAMP_STILL_TURN * abs(turn); }
                    }
                }
                if total < cheapest { cheapest = total; via = p as i32; }
            }
            cost.push(cheapest + score[k]);
            from.push(via);
        }
    }
    // Walk back from the cheapest last choice.
    var choice: i64 = 0;
    for k in RAMP_CANDIDATES {
        if cost[(n - 1) * RAMP_CANDIDATES + k] < cost[(n - 1) * RAMP_CANDIDATES + choice] { choice = k; }
    }
    var ramped: i32[>..] = [];
    for t in n { ramped.push(0); }
    var t = n - 1;
    loop {
        ramped[t] = candidates[t * RAMP_CANDIDATES + choice];
        if t == 0 { break; }
        choice = from[t * RAMP_CANDIDATES + choice];
        t--;
    }
    // Keep the ramp only where it is no worse than converting each colour on its own in any respect.
    var single: i32[>..] = [];
    for c in colors { single.push(detail_ansi256(c)); }
    let mine = ramp_faults(colors, ramped[..]);
    let theirs = ramp_faults(colors, single[..]);
    let mine_faded, mine_off = detail_ramp_misses(colors, ramped[..], palette[..]);
    let their_faded, their_off = detail_ramp_misses(colors, single[..], palette[..]);
    // A ramp no better in any respect must also not be much coarser: at least two thirds of the bands.
    let worse = mine.reversals > theirs.reversals || mine.greyed > theirs.greyed || mine.turns > theirs.turns
                || mine_faded > their_faded || mine_off > their_off;
    let better = mine.reversals < theirs.reversals || mine.greyed < theirs.greyed || mine.turns < theirs.turns
                 || mine_faded < their_faded || mine_off < their_off;
    let keep = !worse && (better || 3 * mine.bands >= 2 * theirs.bands);
    for index in if keep { ramped[..] } else { single[..] } { out.push(Color.Indexed { index as u8 }); }
}

// Luminance thresholds (0..65535) at the lightness midpoints between black, dark grey (8), light grey (7)
// and white (15), and the lightness from which a tinted colour reads as its hue.
const LUMINANCE_DARK_GREY = 3292;   // lightness 26.8
const LUMINANCE_LIGHT_GREY = 22813; // lightness 65.6
const LUMINANCE_WHITE = 48463;      // lightness 88.9
const LUMINANCE_HUE = 5571;         // lightness 35
// A colour this saturated keeps its hue however dark it is (the normal hues are 128 levels of one channel).
const CHROMA_DARK_HUE = 96;

// One of the 16 system colours, the same for a foreground and a background. These have no fixed RGB (every
// terminal theme sets its own), so a colour is placed by what is portable about them: a colour light or
// saturated enough to read as a hue takes one of the six hues (red, yellow, green, cyan, blue, magenta),
// bright when its strongest channel is high; any other colour, including dark tinted panels, becomes black,
// dark grey, light grey or white by lightness.
fn detail_ansi16(rgb: u32) -> i32 {
    let r = ((rgb >> 16) & 255) as i32;
    let g = ((rgb >> 8) & 255) as i32;
    let b = (rgb & 255) as i32;
    let high = max(r, max(g, b));
    let low = min(r, min(g, b));
    let chroma = high - low;
    let luminance = detail_luminance(r, g, b);
    if chroma >= 24 && chroma * 10 >= high * 3 && (luminance >= LUMINANCE_HUE || chroma >= CHROMA_DARK_HUE) {
        let hue = if high == r { (60 * (g - b) / chroma + 360) % 360 }
                  else if high == g { 120 + 60 * (b - r) / chroma }
                  else { 240 + 60 * (r - g) / chroma };
        let hues: i32[6] = [1, 3, 2, 6, 4, 5];
        let base = hues[((hue + 30) / 60) % 6];
        return if high >= 192 { base + 8 } else { base };
    }
    if luminance < LUMINANCE_DARK_GREY { return 0; }
    if luminance < LUMINANCE_LIGHT_GREY { return 8; }
    if luminance < LUMINANCE_WHITE { return 7; }
    return 15;
}

// The RGB a colour stands for, and whether conversion to `profile` may change it: true colour, and in 16
// colours palette entries above 15. Palette entries are otherwise written as they are.
fn detail_convertible_rgb(color: Color, profile: ColorProfile) -> u32, bool {
    match color {
        Rgb c => { return ((c.red as u32) << 16) | ((c.green as u32) << 8) | c.blue, true; },
        Indexed i => { return detail_ansi_rgb(i.index), profile == ColorProfile.Ansi16 && i.index >= 16; },
        Default => { return 0, false; },
    }
}

// The nearest cube or grey entry to `rgb` that is lighter (or, with `lighter` false, darker) than entry
// `than`, or -1.
fn detail_ansi256_beside(rgb: u32, than: i32, lighter: bool) -> i32 {
    let r = ((rgb >> 16) & 255) as i32;
    let g = ((rgb >> 8) & 255) as i32;
    let b = (rgb & 255) as i32;
    let lightness = detail_lightness(r, g, b);
    let limit = PALETTE_LIGHTNESS[than - 16];
    var best:     i32 = -1;
    var distance: i32 = 0;
    for i in 16..256 {
        let shown = PALETTE_LIGHTNESS[i - 16];
        if (lighter && shown <= limit) || (!lighter && shown >= limit) { continue; }
        let d = detail_palette_distance(r, g, b, lightness, i as i32);
        if best < 0 || d < distance { best = i as i32; distance = d; }
    }
    return best;
}

// One step of lightness in the 16 system colours: black, dark grey, light grey, white, and each normal hue
// between black and its bright form, which sits below white. -1 when there is none.
fn detail_ansi16_step(index: i32, lighter: bool) -> i32 {
    if lighter {
        if index == 0 { return 8; }
        if index == 8 { return 7; }
        if index >= 1 && index <= 6 { return index + 8; }
        if index == 7 || (index >= 9 && index <= 14) { return 15; }
        return -1;
    }
    if index == 15 { return 7; }
    if index == 7 { return 8; }
    if index == 8 || (index >= 1 && index <= 6) { return 0; }
    if index >= 9 && index <= 14 { return index - 8; }
    return -1;
}

// The entry beside `index` in the given direction, for the 16- or 256-colour palette.
fn detail_palette_step(index: i32, rgb: u32, lighter: bool, profile: ColorProfile) -> i32 {
    if profile == ColorProfile.Ansi16 { return detail_ansi16_step(index, lighter); }
    if index < 16 { return -1; }
    return detail_ansi256_beside(rgb, index, lighter);
}

// A foreground and background that convert to the same palette entry but differ clearly (a contrast ratio
// of at least 1.5) are pulled apart: the foreground moves to the nearest entry on its side in lightness
// when it was converted, otherwise the background moves to its side. In 16 colours a move is one step of
// lightness. Closer colours stay equal, so a near-uniform texture stays one colour. `fg` and `bg` are the
// converted entries; returns them adjusted. True colour and monochrome need no step.
fn detail_palette_pair(foreground: Color, background: Color, fg: i32, bg: i32, profile: ColorProfile) -> i32, i32 {
    if fg < 0 || fg != bg || fg >= SGR_RGB { return fg, bg; }
    let front, front_converts = detail_convertible_rgb(foreground, profile);
    let back, back_converts = detail_convertible_rgb(background, profile);
    if !front_converts && !back_converts { return fg, bg; }
    let y1 = detail_luminance(((front >> 16) & 255) as i32, ((front >> 8) & 255) as i32, (front & 255) as i32) as i64;
    let y2 = detail_luminance(((back >> 16) & 255) as i32, ((back >> 8) & 255) as i32, (back & 255) as i32) as i64;
    let lighter = y1 > y2;
    if 2 * (max(y1, y2) + 3277) < 3 * (min(y1, y2) + 3277) { return fg, bg; }
    if front_converts {
        let moved = detail_palette_step(fg, front, lighter, profile);
        if moved >= 0 { return moved, bg; }
    }
    if back_converts {
        let moved = detail_palette_step(bg, back, !lighter, profile);
        if moved >= 0 { return fg, moved; }
    }
    return fg, bg;
}

// The graphic rendition a style shows under one profile: the attributes as bits (bit n - 1 for SGR n, so
// bold is 1 and crossed out 256) and each colour as -1 for the default, 0 to 255 for a palette entry or
// `SGR_RGB` plus 0xRRGGBB for true colour. Two styles that look the same under the profile are equal.
struct detail_sgr {
    attrs: i32 = 0,
    fg:    i32 = -1,
    bg:    i32 = -1,
    ul:    i32 = -1,
}

const SGR_RGB = 0x1000000;
const SGR_BOLD_DIM = 3;
const SGR_BLINKS = 48;

fn detail_sgr_color(color: Color, param: i32, profile: ColorProfile) -> i32 {
    if profile == ColorProfile.Monochrome || (param == 58 && profile == ColorProfile.Ansi16) { return -1; }
    match color {
        Default => { return -1; },
        Indexed index => {
            if profile == ColorProfile.Ansi16 && index.index >= 16 {
                return detail_ansi16(detail_ansi_rgb(index.index));
            }
            return index.index;
        },
        Rgb color => {
            let rgb = ((color.red as u32) << 16) | ((color.green as u32) << 8) | color.blue;
            if profile == ColorProfile.TrueColor { return SGR_RGB | (rgb as i32); }
            if profile == ColorProfile.Ansi256 { return detail_ansi256(rgb); }
            return detail_ansi16(rgb);
        },
    }
}

fn detail_sgr_value_color(value: i32) -> Color {
    if value < 0 { return Color.Default; }
    if value >= SGR_RGB { return Color.Rgb { ((value >> 16) & 255) as u8, ((value >> 8) & 255) as u8, (value & 255) as u8 }; }
    return Color.Indexed { value as u8 };
}

// The colour a terminal with `profile` is sent for `color` on its own: unchanged in true colour, the nearest
// palette entry in 256 or 16 colours (the same for a foreground and a background), and `Default` in
// monochrome. Lets a painter check what its colours become without a session.
fn color_for_profile(color: Color, profile: ColorProfile) -> Color {
    return detail_sgr_value_color(detail_sgr_color(color, 38, profile));
}

// The foreground and background a terminal with `profile` is sent for a cell with `fg` on `bg`: each as
// `color_for_profile`, except that two colours that land on one palette entry but differ clearly are
// pulled apart, as the encoder does (see the styling guide). Byte for byte what a frame writes.
fn colors_for_profile(fg: Color, bg: Color, profile: ColorProfile) -> Color, Color {
    let style = Style { fg: fg, bg: bg, .. };
    let sgr = detail_sgr_of(style, profile);
    return detail_sgr_value_color(sgr.fg), detail_sgr_value_color(sgr.bg);
}

fn detail_sgr_of(style: const Style&, profile: ColorProfile) -> detail_sgr {
    var sgr = detail_sgr_of_attrs(style);
    sgr.fg = detail_sgr_color(style.fg, 38, profile);
    sgr.bg = detail_sgr_color(style.bg, 48, profile);
    sgr.ul = detail_sgr_color(style.underline_color, 58, profile);
    if profile == ColorProfile.Ansi16 || profile == ColorProfile.Ansi256 {
        sgr.fg, sgr.bg = detail_palette_pair(style.fg, style.bg, sgr.fg, sgr.bg, profile);
    }
    return sgr;
}

fn detail_sgr_of_attrs(style: const Style&) -> detail_sgr {
    var attrs: i32 = 0;
    if style.bold { attrs |= 1; }
    if style.dim { attrs |= 2; }
    if style.italic { attrs |= 4; }
    if style.underline { attrs |= 8; }
    if style.slow_blink { attrs |= 16; }
    if style.rapid_blink { attrs |= 32; }
    if style.reverse { attrs |= 64; }
    if style.hidden { attrs |= 128; }
    if style.crossed_out { attrs |= 256; }
    return detail_sgr { attrs: attrs, .. };
}

// The last colours converted in a run of cells, so an unchanged colour is not converted again (palette
// conversion is the costly part, and the pair step needs both colours).
struct detail_sgr_memo {
    fg:       Color = Color.Default,
    fg_index: i32   = -1,
    bg:       Color = Color.Default,
    bg_index: i32   = -1,
}

// `detail_sgr_of(style, profile)` when `previous` showed as `shown`: colours that did not change are not
// converted again.
fn detail_sgr_next(style: const Style&, previous: const Style&, shown: detail_sgr, profile: ColorProfile,
                   memo: detail_sgr_memo&) -> detail_sgr {
    var next = detail_sgr_of_attrs(style);
    next.ul = if style.underline_color == previous.underline_color { shown.ul } else { detail_sgr_color(style.underline_color, 58, profile) };
    if profile == ColorProfile.Ansi16 || profile == ColorProfile.Ansi256 {
        if style.fg == previous.fg && style.bg == previous.bg {
            next.fg = shown.fg;
            next.bg = shown.bg;
            return next;
        }
        if style.fg != memo.fg {
            memo.fg = style.fg;
            memo.fg_index = detail_sgr_color(style.fg, 38, profile);
        }
        if style.bg != memo.bg {
            memo.bg = style.bg;
            memo.bg_index = detail_sgr_color(style.bg, 48, profile);
        }
        next.fg, next.bg = detail_palette_pair(style.fg, style.bg, memo.fg_index, memo.bg_index, profile);
        return next;
    }
    next.fg = if style.fg == previous.fg { shown.fg } else { detail_sgr_color(style.fg, 38, profile) };
    next.bg = if style.bg == previous.bg { shown.bg } else { detail_sgr_color(style.bg, 48, profile) };
    return next;
}

// SGR output. Parameters are written with a `;` before each, and the first `;` becomes the `[` of the
// sequence. No sequence carries more than `SGR_MAX_PARAMS` parameters, because the Linux console keeps only
// 16: a longer rendition (at most 25: a reset, nine attributes and three true colours) is split into two
// sequences, never inside one colour, at a cost of two bytes.
const SGR_MAX_PARAMS = 16;

fn detail_sgr_param(out: u8[>..]&, param: i64) {
    out.push(';');
    detail_number(out, param);
}

fn detail_sgr_color_params(out: u8[>..]&, value: i32, param: i32) {
    if value >= SGR_RGB {
        detail_sgr_param(out, param);
        detail_sgr_param(out, 2);
        detail_sgr_param(out, (value >> 16) & 255);
        detail_sgr_param(out, (value >> 8) & 255);
        detail_sgr_param(out, value & 255);
    } else if value >= 0 {
        if value < 16 && param != 58 {
            let base = if param == 48 { 40 } else { 30 };
            detail_sgr_param(out, base + value + (if value >= 8 { 52 } else { 0 }));
        } else {
            detail_sgr_param(out, param);
            detail_sgr_param(out, 5);
            detail_sgr_param(out, value);
        }
    }
}

fn detail_sgr_attr_params(out: u8[>..]&, attrs: i32) {
    for bit in 9 {
        if (attrs & (1 << bit)) != 0 { detail_sgr_param(out, bit + 1); }
    }
}

// Parameters and their length with the `;` before each, for one colour and for attribute bits.
fn detail_digits(value: i32) -> i32 { return if value < 10 { 2 } else if value < 100 { 3 } else { 4 }; }

fn detail_sgr_color_size(value: i32, param: i32) -> i32, i32 {
    if value >= SGR_RGB {
        return 5, 5 + detail_digits((value >> 16) & 255) + detail_digits((value >> 8) & 255) + detail_digits(value & 255);
    }
    if value < 0 { return 0, 0; }
    if value < 16 && param != 58 { return 1, 3; }
    return 3, 5 + detail_digits(value);
}

// A colour change: the colour, or 39 or 49 back to the default.
fn detail_sgr_set_size(value: i32, param: i32) -> i32, i32 {
    if value < 0 { return 1, 3; }
    return detail_sgr_color_size(value, param);
}

fn detail_sgr_attrs_size(attrs: i32) -> i32, i32 {
    var bits = attrs - ((attrs >> 1) & 0x5555);
    bits = (bits & 0x3333) + ((bits >> 2) & 0x3333);
    bits = (bits + (bits >> 4)) & 0x0f0f;
    let count = (bits + (bits >> 8)) & 0x1f;
    return count, 2 * count;
}

// The whole rendition after a reset, as parameters, and their count and length.
fn detail_sgr_full_params(out: u8[>..]&, sgr: detail_sgr) {
    detail_sgr_param(out, 0);
    detail_sgr_attr_params(out, sgr.attrs);
    detail_sgr_color_params(out, sgr.fg, 38);
    detail_sgr_color_params(out, sgr.bg, 48);
    detail_sgr_color_params(out, sgr.ul, 58);
}

fn detail_sgr_full_size(sgr: detail_sgr) -> i32, i32 {
    let ac, al = detail_sgr_attrs_size(sgr.attrs);
    let fc, fl = detail_sgr_color_size(sgr.fg, 38);
    let bc, bl = detail_sgr_color_size(sgr.bg, 48);
    let uc, ul = detail_sgr_color_size(sgr.ul, 58);
    return 1 + ac + fc + bc + uc, 2 + al + fl + bl + ul;
}

// Parameters that change the terminal from `from` to `to`, or false when a change has no portable off
// code. 22 turns off both bold and dim and 25 both blinks, so a remaining one is turned on again. Underline
// colour has no off code that every terminal knows, so turning it off resets instead.
fn detail_sgr_portable(from: detail_sgr, to: detail_sgr) -> bool { return to.ul == from.ul || to.ul >= 0; }

fn detail_sgr_turned_on(from: detail_sgr, to: detail_sgr) -> i32 {
    let off = from.attrs & ~to.attrs;
    var on = to.attrs & ~from.attrs;
    if (off & SGR_BOLD_DIM) != 0 { on |= to.attrs & SGR_BOLD_DIM; }
    if (off & SGR_BLINKS) != 0 { on |= to.attrs & SGR_BLINKS; }
    return on;
}

// The off codes for `off`, as a bit set over 22, 23, 24, 25, 27, 28 and 29.
fn detail_sgr_off_codes(off: i32) -> i32 {
    var codes: i32 = 0;
    if (off & SGR_BOLD_DIM) != 0 { codes |= 1; }
    if (off & 4) != 0 { codes |= 2; }
    if (off & 8) != 0 { codes |= 4; }
    if (off & SGR_BLINKS) != 0 { codes |= 8; }
    if (off & 64) != 0 { codes |= 16; }
    if (off & 128) != 0 { codes |= 32; }
    if (off & 256) != 0 { codes |= 64; }
    return codes;
}

fn detail_sgr_change(out: u8[>..]&, from: detail_sgr, to: detail_sgr) {
    let off = from.attrs & ~to.attrs;
    if off != 0 {
        if (off & SGR_BOLD_DIM) != 0 { detail_sgr_param(out, 22); }
        if (off & 4) != 0 { detail_sgr_param(out, 23); }
        if (off & 8) != 0 { detail_sgr_param(out, 24); }
        if (off & SGR_BLINKS) != 0 { detail_sgr_param(out, 25); }
        if (off & 64) != 0 { detail_sgr_param(out, 27); }
        if (off & 128) != 0 { detail_sgr_param(out, 28); }
        if (off & 256) != 0 { detail_sgr_param(out, 29); }
    }
    detail_sgr_attr_params(out, detail_sgr_turned_on(from, to));
    if to.fg != from.fg {
        if to.fg < 0 { detail_sgr_param(out, 39); } else { detail_sgr_color_params(out, to.fg, 38); }
    }
    if to.bg != from.bg {
        if to.bg < 0 { detail_sgr_param(out, 49); } else { detail_sgr_color_params(out, to.bg, 48); }
    }
    if to.ul != from.ul { detail_sgr_color_params(out, to.ul, 58); }
}

fn detail_sgr_change_size(from: detail_sgr, to: detail_sgr) -> i32, i32 {
    let codes, _ = detail_sgr_attrs_size(detail_sgr_off_codes(from.attrs & ~to.attrs));
    let on, on_length = detail_sgr_attrs_size(detail_sgr_turned_on(from, to));
    var count = codes + on;
    var length = 3 * codes + on_length;
    if to.fg != from.fg {
        let c, l = detail_sgr_set_size(to.fg, 38);
        count += c;
        length += l;
    }
    if to.bg != from.bg {
        let c, l = detail_sgr_set_size(to.bg, 48);
        count += c;
        length += l;
    }
    if to.ul != from.ul {
        let c, l = detail_sgr_color_size(to.ul, 58);
        count += c;
        length += l;
    }
    return count, length;
}

// Close the sequence begun at `start` with an escape byte and parameters each written after a `;`: the
// first `;` becomes the `[`, and a list longer than `SGR_MAX_PARAMS` (`count`) is split.
fn detail_sgr_finish(out: u8[>..]&, start: i64, count: i32) {
    out[start + 1] = '[';
    if count > SGR_MAX_PARAMS { detail_sgr_split(out, start); }
    out.push('m');
}

// Split the parameters of the sequence at `start` (`ESC [` then parameters) after the last whole group that
// fits: an attribute or off code is one group, and `38`, `48` or `58` start a group of three or five.
fn detail_sgr_split(out: u8[>..]&, start: i64) {
    var i = start + 2;
    var count: i32 = 0;
    var cut:   i64 = -1;
    while i < out.len {
        // One parameter: its value, and how many parameters its group has.
        var value: i32 = 0;
        var j = i;
        while j < out.len && out[j] != ';' { value = value * 10 + (out[j] - '0'); j += 1; }
        var size: i32 = 1;
        var end = j;
        if value == 38 || value == 48 || value == 58 {
            // The next parameter says 5 (one more) or 2 (three more).
            var k = j + 1;
            var mode: i32 = 0;
            while k < out.len && out[k] != ';' { mode = mode * 10 + (out[k] - '0'); k += 1; }
            size = if mode == 5 { 3 } else { 5 };
            end = j;
            for n in size - 1 {
                end += 1;
                while end < out.len && out[end] != ';' { end += 1; }
            }
        }
        if count + size > SGR_MAX_PARAMS { cut = i - 1; break; }
        count += size;
        i = end + 1;
    }
    if cut < 0 { return; }
    // Replace the `;` before the group that does not fit with `m ESC [`.
    out[cut] = 'm';
    out.insert_at(cut + 1, 27);
    out.insert_at(cut + 2, '[');
}

// Parameters in one colour, and an upper bound on the parameters of a change: only a rendition with many
// attributes and true colours can pass `SGR_MAX_PARAMS`, so most sequences skip the split check.
fn detail_sgr_color_count(value: i32) -> i32 { return if value >= SGR_RGB { 5 } else if value >= 0 { 3 } else { 1 }; }

fn detail_sgr_full(out: u8[>..]&, sgr: detail_sgr) {
    let start = out.len;
    out.push(27);
    detail_sgr_full_params(out, sgr);
    let most = 10 + detail_sgr_color_count(sgr.fg) + detail_sgr_color_count(sgr.bg) + detail_sgr_color_count(sgr.ul);
    var count: i32 = 0;
    if most > SGR_MAX_PARAMS {
        let params, _length = detail_sgr_full_size(sgr);
        count = params;
    }
    detail_sgr_finish(out, start, count);
}

fn detail_sgr_delta(out: u8[>..]&, from: detail_sgr, to: detail_sgr) {
    let start = out.len;
    out.push(27);
    detail_sgr_change(out, from, to);
    var count: i32 = 0;
    if out.len - start > 1 + 2 * SGR_MAX_PARAMS {
        let params, _length = detail_sgr_change_size(from, to);
        count = params;
    }
    detail_sgr_finish(out, start, count);
}

// Write the change from `from`, which the terminal shows now, to `to`: only what differs, or a reset and the
// whole of `to` when that is shorter or a change cannot be undone portably. Lengths are worked out before
// anything is written; a split adds two bytes to either form.
fn detail_sgr_transition(out: u8[>..]&, from: detail_sgr, to: detail_sgr) {
    if from == to { return; }
    // Nothing to turn off and no colour back to its default: the change is part of the whole rendition, so it
    // is always shorter. This is every change between cells of a gradient.
    if (from.attrs & ~to.attrs) == 0 && (to.fg >= 0 || to.fg == from.fg) && (to.bg >= 0 || to.bg == from.bg)
        && (to.ul >= 0 || to.ul == from.ul) {
        detail_sgr_delta(out, from, to);
        return;
    }
    // Back to the default rendition: a plain reset is the shortest way.
    let plain = detail_sgr { .. };
    if to == plain {
        out.append("\x1b[0m");
        return;
    }
    if !detail_sgr_portable(from, to) { detail_sgr_full(out, to); return; }
    let dc, dl = detail_sgr_change_size(from, to);
    let fc, fl = detail_sgr_full_size(to);
    let delta = dl + (if dc > SGR_MAX_PARAMS { 2 } else { 0 });
    let whole = fl + (if fc > SGR_MAX_PARAMS { 2 } else { 0 });
    if delta < whole { detail_sgr_delta(out, from, to); } else { detail_sgr_full(out, to); }
}

fn detail_ansi_style(out: u8[>..]&, style: Style, profile: ColorProfile) {
    detail_sgr_full(out, detail_sgr_of(style, profile));
}

// The environment variables Loon reads to recognise the terminal it runs in and the colours it shows. One
// value feeds both `color_profile_from` and `loon_terminal::capabilities_for`, so the two never disagree.
// Each text field keeps its first 64 bytes.
struct TerminalEnvironment {
    term:                 u8[..64] = [],
    colorterm:            u8[..64] = [],
    term_program:         u8[..64] = [],
    term_program_version: u8[..64] = [],
    windows_session:      u8[..64] = [],  // WT_SESSION: Windows Terminal (passed into WSL through WSLENV)
    vte_version:          u8[..64] = [],  // VTE_VERSION: GNOME Terminal, Tilix and other VTE terminals
    kitty_window:         u8[..64] = [],  // KITTY_WINDOW_ID
    tmux:                 u8[..64] = [],  // TMUX
    screen:               u8[..64] = [],  // STY: GNU screen, whatever TERM it sets
    no_color:             bool     = false,  // NO_COLOR is set and not empty
    // The program writes to a Windows console through the console API (Loon's native Windows session) rather than
    // to a byte stream. Such a console shows 24-bit colour whatever TERM says.
    console: bool = false,
}

fn detail_environment_put(target: u8[..64]&, text: const u8[:]) {
    target.clear();
    target.append(text[..min(text.len, 64)]);
}

// Reads TERM, COLORTERM, TERM_PROGRAM, TERM_PROGRAM_VERSION, WT_SESSION, VTE_VERSION, KITTY_WINDOW_ID, TMUX,
// STY and NO_COLOR.
fn terminal_environment(console: bool = false) -> TerminalEnvironment {
    var out = TerminalEnvironment { console: console, .. };
    var value: u8[>..] = [];
    value.clear(); env("TERM", value); detail_environment_put(out.term, value);
    value.clear(); env("COLORTERM", value); detail_environment_put(out.colorterm, value);
    value.clear(); env("TERM_PROGRAM", value); detail_environment_put(out.term_program, value);
    value.clear(); env("TERM_PROGRAM_VERSION", value); detail_environment_put(out.term_program_version, value);
    value.clear(); env("WT_SESSION", value); detail_environment_put(out.windows_session, value);
    value.clear(); env("VTE_VERSION", value); detail_environment_put(out.vte_version, value);
    value.clear(); env("KITTY_WINDOW_ID", value); detail_environment_put(out.kitty_window, value);
    value.clear(); env("TMUX", value); detail_environment_put(out.tmux, value);
    value.clear(); env("STY", value); detail_environment_put(out.screen, value);
    value.clear(); env("NO_COLOR", value); out.no_color = value.len > 0;
    return out;
}

fn detail_environment_lower(text: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    for byte in text { out.push(if byte >= 'A' && byte <= 'Z' { byte - 'A' + 'a' } else { byte }); }
    return out;
}

fn detail_environment_number(text: const u8[:]) -> i64 {
    var value: i64 = 0;
    for byte in text {
        if byte < '0' || byte > '9' || value > 100000000 { return -1; }
        value = value * 10 + (byte - '0');
    }
    return if text.len == 0 { -1 } else { value };
}

// What TERM alone says about a terminal. TERM is set by the terminal (or multiplexer) the program runs in, while
// WT_SESSION, VTE_VERSION, KITTY_WINDOW_ID and TERM_PROGRAM are inherited by everything started from a terminal,
// including other terminals (urxvt or xterm started from GNOME Terminal, Emacs' term, a VT console reached with
// `su`). So the inherited variables only refine a TERM that names no terminal of its own (xterm-256color and the
// like). COLORTERM is different: it is an explicit statement, and keeps the answers it gave in v0.6.0 (see
// `color_profile_from`).
enum TermKind {
    Empty,       // TERM unset or empty
    Limited,     // linux, vt*, ansi, cons*, eterm*, rxvt*: never raised by the inherited variables and never asked
    // the runtime check, which they may show on screen
    Multiplexer, // tmux*, screen*
    Own,         // names a terminal with 24-bit colour: xterm-kitty, alacritty, foot*, wezterm, contour, xterm-ghostty
    Generic,     // anything else: xterm-256color, a 256color TERM of another program, xterm, xterm-color, ...
}

// How the environment's TERM is classed (see `TermKind`), ignoring case.
fn term_kind(environment: const TerminalEnvironment&) -> TermKind {
    let kind = detail_environment_lower(environment.term);
    let term = kind[..];
    if term.len == 0 { return TermKind.Empty; }
    if find(term, "tmux") == 0 || find(term, "screen") == 0 { return TermKind.Multiplexer; }
    if find(term, "kitty") >= 0 || find(term, "alacritty") == 0 || find(term, "foot") == 0 || find(term, "wezterm") >= 0
        || find(term, "contour") == 0 || find(term, "ghostty") >= 0 { return TermKind.Own; }
    if find(term, "linux") == 0 || term == "ansi" || term == "dumb" || find(term, "vt") == 0 || find(term, "cons") == 0
        || find(term, "eterm") == 0 || find(term, "rxvt") == 0 {
        return TermKind.Limited;
    }
    return TermKind.Generic;
}

// Puts in `name` the terminal the environment names, lowercase, and returns whether it is a multiplexer that
// stands between the program and the real terminal. Names: tmux, screen (TMUX or STY set, or a TERM naming
// them; a multiplexer wins over everything else), then from TERM itself kitty, alacritty, foot, wezterm,
// contour, ghostty, linux (the Linux console), xterm (for xterm and xterm-16color too), rxvt, emacs; then, only
// for a TERM that names no terminal of its own, from the inherited variables kitty, windows-terminal, wezterm,
// ghostty, iterm2, vscode, apple-terminal, vte, or xterm. Empty when unknown.
fn terminal_name(environment: const TerminalEnvironment&, name: u8[>..]&) -> bool {
    name.clear();
    let program = detail_environment_lower(environment.term_program);
    let lower = detail_environment_lower(environment.term);
    let term = lower[..];
    let kind = term_kind(environment);
    if environment.tmux.len > 0 || find(term, "tmux") == 0 { name.append("tmux"); return true; }
    if environment.screen.len > 0 || find(term, "screen") == 0 { name.append("screen"); return true; }
    if kind == TermKind.Own {
        for known in ["kitty", "alacritty", "foot", "wezterm", "contour", "ghostty"] {
            if find(term, known) >= 0 { name.append(known); return false; }
        }
    }
    if kind == TermKind.Limited || term == "xterm" || term == "xterm-16color" {
        if find(term, "linux") == 0 { name.append("linux"); }
        else if find(term, "xterm") == 0 { name.append("xterm"); }
        else if find(term, "rxvt") == 0 { name.append("rxvt"); }
        else if find(term, "eterm") == 0 { name.append("emacs"); }
        return false;
    }
    if environment.kitty_window.len > 0 || program[..] == "kitty" { name.append("kitty"); return false; }
    if environment.windows_session.len > 0 { name.append("windows-terminal"); return false; }
    if program[..] == "wezterm" { name.append("wezterm"); return false; }
    if program[..] == "ghostty" { name.append("ghostty"); return false; }
    if program[..] == "iterm.app" { name.append("iterm2"); return false; }
    if program[..] == "vscode" { name.append("vscode"); return false; }
    if program[..] == "apple_terminal" { name.append("apple-terminal"); return false; }
    if environment.vte_version.len > 0 { name.append("vte"); return false; }
    if find(term, "xterm") == 0 { name.append("xterm"); return false; }
    name.append(program);
    return false;
}

fn detail_true_colour_signal(environment: const TerminalEnvironment&) -> bool {
    let colorterm = detail_environment_lower(environment.colorterm);
    let term = detail_environment_lower(environment.term);
    return colorterm[..] == "truecolor" || colorterm[..] == "24bit" || find(term, "-direct") >= 0;
}

// The colour profile the environment shows:
// 1. NO_COLOR (set and not empty) or TERM=dumb: Monochrome.
// 2. A Windows console written through the console API (`console`): TrueColor.
// 3. The Linux console (TERM linux*): Ansi256 when TERM says 256color, else Ansi16, whatever else is set. It cannot
//    show 24-bit colour (it maps it to its 16 colours), so COLORTERM is not believed there; the one answer that
//    differs from v0.6.0 for a set COLORTERM.
// 4. COLORTERM=truecolor or 24bit (any case), or a -direct TERM: TrueColor, for every other TERM, as in v0.6.0:
//    xterm, rxvt*, vt*, eterm*, an empty TERM and multiplexers included. Inside GNU screen 4, which shows only 256
//    colours, an inherited COLORTERM is still believed: a known limit, as in v0.6.0.
// 5. A multiplexer (TMUX or STY set, or TERM tmux* or screen*): only its own TERM counts, because the outer
//    terminal's variables leak in. 256color in TERM: Ansi256; else Ansi16.
// 6. Another limited TERM (vt*, ansi, cons*, eterm*, rxvt*): Ansi256 when it says 256color, else Ansi16.
// 7. A TERM naming a 24-bit terminal (xterm-kitty, alacritty, foot, wezterm, contour, xterm-ghostty): TrueColor.
// 8. A TERM with 256color that names no terminal of its own (xterm-256color and the like), refined by the inherited
//    variables: TrueColor for WT_SESSION, KITTY_WINDOW_ID, VTE_VERSION 3600 or more, or TERM_PROGRAM vscode,
//    iTerm.app, WezTerm or ghostty; otherwise Ansi256. Apple's Terminal is not on the list: only some macOS 26
//    builds show 24-bit colour; the runtime check confirms it.
// 9. Otherwise Ansi16 (xterm, xterm-color and an empty TERM included).
// Everything below TrueColor that `color_check_wanted` allows (plain xterm included) is left to the runtime check
// in `loon_terminal::probe_capabilities`, the only thing that raises it.
fn color_profile_from(environment: const TerminalEnvironment&) -> ColorProfile {
    let lower = detail_environment_lower(environment.term);
    let term = lower[..];
    if environment.no_color || term == "dumb" { return ColorProfile.Monochrome; }
    if environment.console { return ColorProfile.TrueColor; }
    let indexed = if find(term, "256color") >= 0 { ColorProfile.Ansi256 } else { ColorProfile.Ansi16 };
    if find(term, "linux") == 0 { return indexed; }
    if detail_true_colour_signal(environment) { return ColorProfile.TrueColor; }
    let kind = term_kind(environment);
    if environment.tmux.len > 0 || environment.screen.len > 0 || kind == TermKind.Multiplexer { return indexed; }
    if kind == TermKind.Limited { return indexed; }
    if kind == TermKind.Own { return ColorProfile.TrueColor; }
    if kind != TermKind.Generic || indexed != ColorProfile.Ansi256 { return ColorProfile.Ansi16; }
    let program = detail_environment_lower(environment.term_program);
    if environment.windows_session.len > 0 || environment.kitty_window.len > 0
        || detail_environment_number(environment.vte_version) >= 3600
        || program[..] == "vscode" || program[..] == "iterm.app" || program[..] == "wezterm" || program[..] == "ghostty" {
        return ColorProfile.TrueColor;
    }
    return ColorProfile.Ansi256;
}

// Whether it is safe and useful to ask the terminal about 24-bit colour: the environment's profile is Ansi256 or
// Ansi16 and TERM is generic (plain xterm included) or a multiplexer (which answers for itself). Limited TERMs are
// not asked: the Linux console, Emacs' term, rxvt and VT emulators may show the query strings, and the profile
// they set is the answer.
fn color_check_wanted(environment: const TerminalEnvironment&) -> bool {
    let profile = color_profile_from(environment);
    if profile != ColorProfile.Ansi256 && profile != ColorProfile.Ansi16 { return false; }
    let kind = term_kind(environment);
    return kind == TermKind.Generic || kind == TermKind.Multiplexer;
}

// `color_profile_from` for TERM, COLORTERM and NO_COLOR alone.
fn color_profile_for(term: const u8[:], colorterm: const u8[:], no_color: bool = false) -> ColorProfile {
    var environment = TerminalEnvironment { no_color: no_color, .. };
    detail_environment_put(environment.term, term);
    detail_environment_put(environment.colorterm, colorterm);
    return color_profile_from(environment);
}

// The colour profile of this process's environment (`color_profile_from` over `terminal_environment`), or
// `fallback` when none of the variables it reads is set. `console` is for a session that writes to a Windows console
// through the console API.
fn detect_color_profile(fallback: ColorProfile = ColorProfile.Ansi16, console: bool = false) -> ColorProfile {
    let environment = terminal_environment(console);
    if !console && environment.term.len == 0 && environment.colorterm.len == 0 && !environment.no_color
        && environment.term_program.len == 0 && environment.windows_session.len == 0 && environment.vte_version.len == 0
        && environment.kitty_window.len == 0 && environment.tmux.len == 0 { return fallback; }
    return color_profile_from(environment);
}

// Appends plain text with controls escaped to terminal-safe replacement glyphs.
fn detail_safe_ansi_text(out: u8[>..]&, value: const u8[:]) {
    var at = 0;
    while at < value.len {
        let rune = detail_decode(value, at);
        if rune.value == 10 { out.push('\n'); }
        else if !rune.valid || rune.value < 32 || (rune.value >= 127 && rune.value <= 159) { out.append("�"); }
        else { out.append(value[at..rune.end]); }
        at = rune.end;
    }
}

fn ansi_text(out: u8[>..]&, value: const u8[:], style: Style, profile: ColorProfile = ColorProfile.TrueColor) {
    detail_ansi_style(out, style, profile);
    detail_safe_ansi_text(out, value);
    out.append("\x1b[0m");
}

fn ansi_hyperlink(out: u8[>..]&, url: const u8[:], label: const u8[:], style: Style = Style { .. },
                  profile: ColorProfile = ColorProfile.TrueColor) -> bool {
    if url.len == 0 { return false; }
    // OSC arguments may not contain control characters or malformed UTF-8.
    var at = 0;
    while at < url.len {
        let rune = detail_decode(url, at);
        if !rune.valid || rune.value <= 32 || (rune.value >= 127 && rune.value <= 159) { return false; }
        at = rune.end;
    }
    out.append("\x1b]8;;");
    out.append(url);
    out.append("\x1b\\");
    ansi_text(out, label, style, profile);
    out.append("\x1b]8;;\x1b\\");
    return true;
}

// The most text one clipboard write carries. Terminals limit the length of the sequence they accept (about
// 100 000 bytes in several); this much text encodes to 99 992 base64 characters.
const MAX_CLIPBOARD_BYTES = 74994;

const BASE64_DIGITS: const u8[:] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

fn detail_base64(out: u8[>..]&, data: const u8[:]) {
    var at = 0;
    while at + 3 <= data.len {
        let value = ((data[at] as u32) << 16) | ((data[at + 1] as u32) << 8) | data[at + 2];
        out.push(BASE64_DIGITS[(value >> 18) & 63]);
        out.push(BASE64_DIGITS[(value >> 12) & 63]);
        out.push(BASE64_DIGITS[(value >> 6) & 63]);
        out.push(BASE64_DIGITS[value & 63]);
        at += 3;
    }
    let left = data.len - at;
    if left == 0 { return; }
    let value = ((data[at] as u32) << 16) | (if left == 2 { (data[at + 1] as u32) << 8 } else { 0 });
    out.push(BASE64_DIGITS[(value >> 18) & 63]);
    out.push(BASE64_DIGITS[(value >> 12) & 63]);
    out.push(if left == 2 { BASE64_DIGITS[(value >> 6) & 63] } else { '=' });
    out.push('=');
}

// Write the OSC 52 sequence that puts `text` on the system clipboard, replacing `out`. False, with `out`
// empty, when the text is longer than `limit` bytes. Whether a terminal accepts it is reported by
// `TerminalCapabilities.clipboard`; `loon_terminal::copy_to_clipboard` checks that and writes it.
fn ansi_clipboard(out: u8[>..]&, text: const u8[:], limit: i64 = MAX_CLIPBOARD_BYTES) -> bool {
    out.clear();
    if text.len > limit { return false; }
    out.append("\x1b]52;c;");
    detail_base64(out, text);
    out.append("\x1b\\");
    return true;
}

// One row of styled text. The terminal must show the default rendition when it starts (every caller writes a
// reset first), and does again when it ends.
fn detail_render_row(frame: const Frame&, row: i32, profile: ColorProfile, out: u8[>..]&) {
    var style = Style { .. };
    var shown = detail_sgr { .. };
    var memo = detail_sgr_memo { .. };
    for col in frame.area.width {
        let cell .= frame.cells[detail_index(frame.area, col, row)];
        if cell.width == 0 { continue; }
        if style != cell.style {
            let next = detail_sgr_next(cell.style, style, shown, profile, memo);
            style = cell.style;
            detail_sgr_transition(out, shown, next);
            shown = next;
        }
        out.append(detail_cell_glyph(frame, cell));
    }
    let plain = detail_sgr { .. };
    if shown != plain { out.append("\x1b[0m"); }
}

fn ansi_snapshot(frame: const Frame&, out: u8[>..]&, profile: ColorProfile = ColorProfile.TrueColor) {
    out.clear();
    out.append("\x1b[0m");
    for row in frame.area.height {
        detail_render_row(frame, row, profile, out);
        out.push('\n');
    }
}

// A frame is staged independently of the write. Commit the memory display
// only once the caller has successfully sent the entire output buffer.
fn encode_frame(before: const Frame&, after: const Frame&, area: Rect, mode: ViewportMode,
                out: u8[>..]&, force: bool = false, profile: ColorProfile = ColorProfile.TrueColor) -> bool {
    out.clear();
    if area.x < 0 || area.y < 0 || area.width != after.area.width || area.height != after.area.height
        || detail_right(area) > MAX_FRAME_DIMENSION || detail_bottom(area) > MAX_FRAME_DIMENSION { return false; }
    let full = force || before.area != after.area;
    if full && mode == ViewportMode.Fullscreen { out.append("\x1b[0m\x1b[2J"); }
    // What the terminal shows is unknown until this frame writes a whole rendition after a reset: anything may
    // have written to it since the last frame. After that each change of style writes only what differs.
    var active = Style { .. };
    var shown = detail_sgr { .. };
    var has_style = false;
    var painted = false;
    var memo = detail_sgr_memo { .. };
    for row in area.height {
        var next = -1;
        for col in area.width {
            let index = detail_index(after.area, col, row);
            let cell .= after.cells[index];
            if cell.width == 0 || (!full && detail_same_cell(before, after, index)) { continue; }
            if !painted {
                out.append("\x1b[?25l");
                painted = true;
            }
            if col != next {
                detail_position(out, mode, area.x + col, area.y + row);
                // Restoring the saved cursor (inline viewports) also restores the rendition saved with it.
                if mode == ViewportMode.Inline { has_style = false; }
            }
            if !has_style {
                shown = detail_sgr_of(cell.style, profile);
                detail_sgr_full(out, shown);
                active = cell.style;
                has_style = true;
            } else if cell.style != active {
                let next = detail_sgr_next(cell.style, active, shown, profile, memo);
                detail_sgr_transition(out, shown, next);
                shown = next;
                active = cell.style;
            }
            out.append(detail_cell_glyph(after, cell));
            next = col + cell.width;
        }
    }
    if painted { out.append("\x1b[0m"); }
    if after.cursor.visible && (painted || full || before.cursor != after.cursor) {
        detail_position(out, mode, area.x + after.cursor.x, area.y + after.cursor.y);
        if mode == ViewportMode.Inline { out.append("\x1b[0m"); }
        out.append("\x1b[?25h");
    } else if !painted && !after.cursor.visible && (force || before.cursor.visible) {
        out.append("\x1b[?25l");
    }
    return true;
}

fn stage_frame(presentation: const Presentation&, display: const Frame&, frame: const Frame&,
               options: TerminalOptions, out: u8[>..]&) -> bool {
    let area = viewport_area(options.viewport, options.size);
    return encode_frame(display, frame, area, options.viewport.mode, out,
                        !presentation.known || presentation.area != area || presentation.profile != options.profile || presentation.mode != options.viewport.mode, options.profile);
}

fn commit_frame(presentation: Presentation&, display: Frame&, frame: const Frame&, options: TerminalOptions) {
    detail_copy_frame(display, frame);
    presentation.area = viewport_area(options.viewport, options.size);
    presentation.known = true;
    presentation.profile = options.profile;
    presentation.mode = options.viewport.mode;
}

fn ansi_insert_before(options: TerminalOptions, log: const Frame&, display: const Frame&, out: u8[>..]&) -> bool {
    out.clear();
    let area = viewport_area(options.viewport, options.size);
    if options.viewport.mode != ViewportMode.Inline || log.area.width != area.width || log.area.height <= 0 { return false; }
    var repaint: u8[>..] = [];
    if !encode_frame(display, display, area, ViewportMode.Inline, repaint, true, options.profile) { return false; }
    out.append("\x1b8\x1b[0m\x1b[?25l");
    for row in log.area.height {
        out.append("\r\x1b[2K");
        detail_render_row(log, row, options.profile, out);
        out.append("\r\n");
    }
    detail_reserve_inline(out, area.height);
    out.append(repaint);
    return true;
}

fn ansi_scroll_region(options: TerminalOptions, start: i32, end: i32, rows: i32, out: u8[>..]&) -> bool {
    out.clear();
    if options.viewport.mode != ViewportMode.Fullscreen || !valid_terminal_size(options.size)
        || start < 0 || end <= start || end > options.size.height { return false; }
    if rows == 0 { return true; }
    out.append("\x1b7\x1b[0m");
    if end - start == 1 {
        detail_position(out, ViewportMode.Fullscreen, 0, start);
        out.append("\x1b[2K");
    } else {
        out.append("\x1b[");
        detail_number(out, (start as i64) + 1);
        out.push(';');
        detail_number(out, end);
        out.push('r');
        let count = min(if rows > 0 { rows as i64 } else { -(rows as i64) }, end - start) as i32;
        detail_motion(out, count, if rows > 0 { 'S' } else { 'T' });
        out.append("\x1b[r");
    }
    out.append("\x1b8");
    return true;
}

struct SizeReport {
    size:  TerminalSize = TerminalSize { 0, 0 },
    start: i64          = 0,
    end:   i64          = 0,
}

const PASTE_BEGIN = "\x1b[200~";
const PASTE_END = "\x1b[201~";

fn detail_read_number(data: const u8[:], at: i64&) -> i32 {
    let start = at;
    var value: i32 = 0;
    while at < data.len && data[at] >= '0' && data[at] <= '9' {
        if value > MAX_FRAME_DIMENSION { return 0; }
        value = value * 10 + (data[at] - '0');
        at += 1;
    }
    if at == start { return 0; }
    return value;
}

// XTerm's text-area-size response is CSI 8 ; rows ; columns t.
fn size_report(data: const u8[:]) -> SizeReport {
    var pasting = false;
    for start in data.len {
        if data[start] != 27 { continue; }
        if start + PASTE_BEGIN.len <= data.len {
            let marker = data[start..start + PASTE_BEGIN.len];
            if marker == PASTE_BEGIN { pasting = true; continue; }
            if marker == PASTE_END { pasting = false; continue; }
        }
        if pasting { continue; }
        if start + 4 >= data.len || data[start..start + 4] != "\x1b[8;" { continue; }
        var at = start + 4;
        let height = detail_read_number(data, at);
        if height <= 0 || at >= data.len || data[at] != ';' { continue; }
        at += 1;
        let width = detail_read_number(data, at);
        if width <= 0 || at >= data.len || data[at] != 't' { continue; }
        let size = TerminalSize { width, height };
        if valid_terminal_size(size) { return SizeReport { size, start, at + 1 }; }
    }
    return SizeReport { .. };
}
