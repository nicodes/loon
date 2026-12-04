namespace loon;

import std;
import math;
import src.core.frame;
import src.core.layout;
import src.core.style;

const MAX_SURFACE_DIMENSION = 16384;
const MAX_SURFACE_PIXELS = 8388608;

// Straight (non-premultiplied) RGBA. Alpha 0 is transparent.
struct Pixel { red: u8 = 0, green: u8 = 0, blue: u8 = 0, alpha: u8 = 0 }

// How many pixels one terminal cell shows: HalfBlock 1x2, Quadrant 2x2, Sextant 2x3, Braille 2x4.
enum SurfaceMode { HalfBlock, Quadrant, Sextant, Braille }

root struct Surface {
    width:  i32        = 0,
    height: i32        = 0,
    pixels: Pixel[>..] = [],
}

// An opaque pixel from 0xRRGGBB.
fn pixel(hex: u32) -> Pixel {
    return Pixel { ((hex >> 16) & 255) as u8, ((hex >> 8) & 255) as u8, (hex & 255) as u8, 255 };
}

fn pixel_rgba(hex: u32, alpha: u8) -> Pixel {
    return Pixel { ((hex >> 16) & 255) as u8, ((hex >> 8) & 255) as u8, (hex & 255) as u8, alpha };
}

// Opaque pixel for a truecolor value. Default and palette-indexed colors have no known RGB and are transparent.
fn pixel_of(color: Color) -> Pixel {
    return match color {
        Rgb value => Pixel { value.red, value.green, value.blue, 255 },
        _ => Pixel { .. },
    };
}

fn pixel_color(pixel: Pixel) -> Color { return Color.Rgb { pixel.red, pixel.green, pixel.blue }; }

// Pixels per cell as width, height.
fn surface_cell_size(mode: SurfaceMode) -> i32, i32 {
    match mode {
        HalfBlock => { return 1, 2; },
        Quadrant => { return 2, 2; },
        Sextant => { return 2, 3; },
        Braille => { return 2, 4; },
    }
}

// Pixel size that exactly covers a cell area.
fn surface_size_for(area: Rect, mode: SurfaceMode) -> i32, i32 {
    let cw, ch = surface_cell_size(mode);
    return max(0, area.width) * cw, max(0, area.height) * ch;
}

fn detail_surface_valid(width: i32, height: i32) -> bool {
    return width >= 0 && height >= 0 && width <= MAX_SURFACE_DIMENSION && height <= MAX_SURFACE_DIMENSION
        && (width as i64) * height <= MAX_SURFACE_PIXELS;
}

// Start a cleared surface. Invalid sizes leave the surface unchanged.
fn surface_begin(surface: Surface&, width: i32, height: i32) -> bool {
    if !detail_surface_valid(width, height) { return false; }
    surface.width = width;
    surface.height = height;
    surface.pixels.clear();
    for i in (width as i64) * height { surface.pixels.push(Pixel { .. }); }
    return true;
}

// Change the size, keeping pixels that remain in range. Invalid sizes leave the surface unchanged.
fn surface_resize(surface: Surface&, width: i32, height: i32) -> bool {
    if width == surface.width && height == surface.height { return true; }
    var next = Surface { .. };
    if !surface_begin(next, width, height) { return false; }
    for y in min(height, surface.height) {
        for x in min(width, surface.width) {
            next.pixels[(y as i64) * width + x] = surface.pixels[(y as i64) * surface.width + x];
        }
    }
    surface.width = width;
    surface.height = height;
    surface.pixels.clear();
    surface.pixels.append(next.pixels);
    return true;
}

// Resize to exactly cover an area, keeping existing pixels.
fn surface_fit(surface: Surface&, area: Rect, mode: SurfaceMode) -> bool {
    let width, height = surface_size_for(area, mode);
    return surface_resize(surface, width, height);
}

fn surface_clear(surface: Surface&, pixel: Pixel = Pixel { .. }) {
    for i in surface.pixels.len { surface.pixels[i] = pixel; }
}

fn surface_get(surface: const Surface&, x: i32, y: i32) -> Pixel, bool {
    if x < 0 || y < 0 || x >= surface.width || y >= surface.height { return Pixel { .. }, false; }
    return surface.pixels[(y as i64) * surface.width + x], true;
}

// Replace a pixel, including with transparency. Out of range coordinates are ignored.
fn surface_set(surface: Surface&, x: i32, y: i32, pixel: Pixel) {
    if x < 0 || y < 0 || x >= surface.width || y >= surface.height { return; }
    surface.pixels[(y as i64) * surface.width + x] = pixel;
}

fn detail_blend(below: Pixel, above: Pixel) -> Pixel {
    if above.alpha == 255 || below.alpha == 0 { return above; }
    if above.alpha == 0 { return below; }
    let sa:    i32 = above.alpha;
    let da:    i32 = below.alpha * (255 - sa) / 255;
    let alpha: i32 = sa + da;
    let red:   i32 = (above.red * sa + below.red * da) / alpha;
    let green: i32 = (above.green * sa + below.green * da) / alpha;
    let blue:  i32 = (above.blue * sa + below.blue * da) / alpha;
    return Pixel { red as u8, green as u8, blue as u8, alpha as u8 };
}

// Draw a pixel over the existing one: transparent skips, opaque replaces, translucent blends.
fn surface_draw(surface: Surface&, x: i32, y: i32, pixel: Pixel) {
    if pixel.alpha == 0 || x < 0 || y < 0 || x >= surface.width || y >= surface.height { return; }
    let index = (y as i64) * surface.width + x;
    surface.pixels[index] = detail_blend(surface.pixels[index], pixel);
}

// Draw a clipped rectangle with the same blending as surface_draw.
fn surface_fill_rect(surface: Surface&, area: Rect, pixel: Pixel) {
    if pixel.alpha == 0 { return; }
    let clip = intersect(Rect { 0, 0, surface.width, surface.height }, area);
    for row in clip.height {
        let start = ((clip.y + row) as i64) * surface.width + clip.x;
        for col in clip.width { surface.pixels[start + col] = detail_blend(surface.pixels[start + col], pixel); }
    }
}

// Draw a clipped line with both end pixels included. Cost depends on the visible length only.
fn surface_line(surface: Surface&, x0: i32, y0: i32, x1: i32, y1: i32, pixel: Pixel) {
    if pixel.alpha == 0 || surface.width == 0 || surface.height == 0 { return; }
    let dx = (x1 as i64) - x0;
    let dy = (y1 as i64) - y0;
    let steps = max(abs(dx), abs(dy));
    if steps == 0 { surface_draw(surface, x0, y0, pixel); return; }
    // Liang-Barsky against the pixel centers' bounds gives the visible parameter range.
    var enter = 0.0;
    var leave = 1.0;
    let ps = [-(dx as f64), dx, -(dy as f64), dy];
    let qs = [(x0 as f64) + 0.5, surface.width - 0.5 - x0, y0 + 0.5, surface.height - 0.5 - y0];
    for i in 4 {
        if ps[i] == 0.0 {
            if qs[i] < 0.0 { return; }
        } else {
            let t = qs[i] / ps[i];
            if ps[i] < 0.0 { enter = max(enter, t); } else { leave = min(leave, t); }
        }
    }
    if enter > leave { return; }
    let first = max(0, ((enter * steps) - 1.0) as! i64);
    let last = min(steps, ((leave * steps) + 1.0) as! i64);
    for k in first..last + 1 {
        let x = x0 + (if dx >= 0 { (dx * k + steps / 2) / steps } else { -((-dx * k + steps / 2) / steps) });
        let y = y0 + (if dy >= 0 { (dy * k + steps / 2) / steps } else { -((-dy * k + steps / 2) / steps) });
        if x >= 0 && y >= 0 && x < surface.width && y < surface.height { surface_draw(surface, x as i32, y as i32, pixel); }
    }
}

const QUADRANT_GLYPHS = [" ", "▘", "▝", "▀", "▖", "▌", "▞", "▛", "▗", "▚", "▐", "▜", "▄", "▙", "▟", "█"];
const BRAILLE_BITS: u8[8] = [1, 8, 2, 16, 4, 32, 64, 128];

fn detail_distance(a: Pixel, b: Pixel) -> i32 {
    let r:  i32 = (a.red as i32) - b.red;
    let g:  i32 = (a.green as i32) - b.green;
    let bl: i32 = (a.blue as i32) - b.blue;
    return r * r + g * g + bl * bl;
}

// Average of the pixels whose bit is set in `mask`.
fn detail_average(cells: const Pixel[:], count: i32, mask: u32) -> Color {
    var r: i32 = 0;
    var g: i32 = 0;
    var b: i32 = 0;
    var n: i32 = 0;
    for i in count {
        if (mask & (1 << i)) != 0 {
            r += cells[i].red;
            g += cells[i].green;
            b += cells[i].blue;
            n += 1;
        }
    }
    if n == 0 { return Color.Default; }
    return Color.Rgb { ((r + n / 2) / n) as u8, ((g + n / 2) / n) as u8, ((b + n / 2) / n) as u8 };
}

fn detail_farthest(cells: const Pixel[:], count: i32, mask: u32, from: Pixel) -> i32 {
    var best: i32 = -1;
    var best_distance = -1;
    for i in count {
        if (mask & (1 << i)) == 0 { continue; }
        let distance = detail_distance(cells[i], from);
        if distance > best_distance { best = i; best_distance = distance; }
    }
    return best;
}

// Split opaque pixels into two color groups (two seeds from the most distant pair, then one
// reassignment around the group averages). Returns the mask of one group, or 0 for a single color.
fn detail_split(cells: const Pixel[:], count: i32, mask: u32) -> u32 {
    var first = 0;
    while (mask & (1 << first)) == 0 { first += 1; }
    let far = detail_farthest(cells, count, mask, cells[first]);
    if detail_distance(cells[far], cells[first]) == 0 { return 0; }
    let a = detail_farthest(cells, count, mask, cells[far]);
    var seed_a = cells[a];
    var seed_b = cells[far];
    var ink: u32 = 0;
    for round in 2 {
        ink = 0;
        for i in count {
            if (mask & (1 << i)) != 0 && detail_distance(cells[i], seed_b) < detail_distance(cells[i], seed_a) {
                ink |= 1 << i;
            }
        }
        if round == 1 || ink == 0 || ink == mask { break; }
        seed_a = pixel_of(detail_average(cells, count, mask & ~ink));
        seed_b = pixel_of(detail_average(cells, count, ink));
    }
    if ink == 0 || ink == mask { return 0; }
    // Name the group holding the first pixel as the ink so the glyph is stable for a given pattern.
    return if (ink & 1) == 0 && (mask & 1) != 0 { mask & ~ink } else { ink };
}

fn detail_surface_cell(frame: Frame&, x: i32, y: i32, surface: const Surface&, px: i32, py: i32,
                       mode: SurfaceMode, encoded: u8[>..]&) {
    let pw, ph = surface_cell_size(mode);
    let count = pw * ph;
    var cells:  Pixel[8] = [Pixel { .. }; 8];
    var opaque: u32      = 0;
    for j in ph {
        for i in pw {
            let sx = px + i;
            let sy = py + j;
            if sx < surface.width && sy < surface.height {
                let p = surface.pixels[(sy as i64) * surface.width + sx];
                cells[j * pw + i] = p;
                if p.alpha >= 128 { opaque |= 1 << (j * pw + i); }
            }
        }
    }
    if opaque == 0 { return; }
    let full: u32 = (1 << count) - 1;
    let index = detail_index(frame.area, x, y);
    let below = frame.cells[index].style.bg;
    var ink: u32 = opaque;
    var fg = detail_average(cells, count, opaque);
    var bg = below;
    // Transparent pixels stay background; only fully opaque cells need a second color.
    if opaque == full && mode != SurfaceMode.Braille {
        ink = detail_split(cells, count, full);
        if ink == 0 {
            bg = fg;
        } else {
            fg = detail_average(cells, count, ink);
            bg = detail_average(cells, count, full & ~ink);
        }
    }
    let style = Style { fg: fg, bg: bg, .. };
    match mode {
        HalfBlock => { detail_put(frame, index, [" ", "▀", "▄", "█"][ink], 1, style); },
        Quadrant => { detail_put(frame, index, QUADRANT_GLYPHS[ink], 1, style); },
        Sextant => {
            encoded.clear();
            var code: i64 = 0x20;
            if ink == 0 { code = 0x20; }
            else if ink == 21 { code = 0x258c; }
            else if ink == 42 { code = 0x2590; }
            else if ink == 63 { code = 0x2588; }
            else { code = 0x1fb00 + (ink as i64) - 1 - (if ink > 21 { 1 } else { 0 }) - (if ink > 42 { 1 } else { 0 }); }
            push_utf8(encoded, code);
            detail_put(frame, index, encoded, 1, style);
        },
        Braille => {
            var mask: u32 = 0;
            for i in count { if (ink & (1 << i)) != 0 { mask |= BRAILLE_BITS[i]; } }
            encoded.clear();
            push_utf8(encoded, 0x2800 + (mask as i64));
            detail_put(frame, index, encoded, 1, style);
        },
    }
}

// Draw the surface with its top-left pixel at the area's top-left cell. Pixels beyond the area or
// the frame are clipped, cells with no opaque pixel keep what the frame already shows, and cells
// that are partly transparent keep the frame's background behind the opaque pixels.
fn render_surface(frame: Frame&, area: Rect, surface: const Surface&, mode: SurfaceMode) {
    let pw, ph = surface_cell_size(mode);
    let cells_wide = (surface.width + pw - 1) / pw;
    let cells_high = (surface.height + ph - 1) / ph;
    let clip = intersect(frame.area, intersect(area, Rect { area.x, area.y, cells_wide, cells_high }));
    if clip.width == 0 || clip.height == 0 { return; }
    var encoded: u8[>..] = [];
    for row in clip.height {
        let y = clip.y + row;
        for col in clip.width {
            let x = clip.x + col;
            detail_surface_cell(frame, x, y, surface, ((x as i64) - area.x) as i32 * pw,
                                ((y as i64) - area.y) as i32 * ph, mode, encoded);
        }
    }
}
