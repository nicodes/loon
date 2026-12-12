import loon from "..";
import std;

const RED = loon::pixel(0xff0000);
const BLUE = loon::pixel(0x0000ff);
const GREEN = loon::pixel(0x00ff00);
const MS = 1000000;

fn surface_basics() {
    var surface = loon::Surface { .. };
    assert(loon::surface_begin(surface, 4, 3));
    assert(surface.pixels.len == 12);
    assert(!loon::surface_begin(surface, -1, 3) && !loon::surface_begin(surface, 3, -1));
    assert(!loon::surface_begin(surface, loon::MAX_SURFACE_DIMENSION + 1, 1));
    assert(!loon::surface_begin(surface, 16384, 16384));
    assert(surface.width == 4 && surface.height == 3 && surface.pixels.len == 12);

    loon::surface_set(surface, 1, 1, RED);
    loon::surface_set(surface, -1, 0, RED);
    loon::surface_set(surface, 4, 0, RED);
    loon::surface_set(surface, 0, 3, RED);
    let p, found = loon::surface_get(surface, 1, 1);
    assert(found && p == RED);
    let _, outside = loon::surface_get(surface, 4, 0);
    assert(!outside);
    assert(loon::surface_resize(surface, 6, 2));
    let kept, _ = loon::surface_get(surface, 1, 1);
    assert(kept == RED && surface.pixels.len == 12);
    assert(!loon::surface_resize(surface, 70000, 2) && surface.width == 6 && surface.height == 2);
    assert(loon::surface_resize(surface, 2, 1));
    let cut, _ = loon::surface_get(surface, 1, 0);
    assert(cut == loon::Pixel { .. } && surface.pixels.len == 2);

    let w, h = loon::surface_size_for(loon::Rect { 3, 3, 10, 5 }, loon::SurfaceMode.Sextant);
    assert(w == 20 && h == 15);
    let w2, h2 = loon::surface_size_for(loon::Rect { 0, 0, 10, 5 }, loon::SurfaceMode.HalfBlock);
    assert(w2 == 10 && h2 == 10);
    assert(loon::surface_fit(surface, loon::Rect { 0, 0, 3, 2 }, loon::SurfaceMode.Braille));
    assert(surface.width == 6 && surface.height == 8);

    let area = loon::Rect { 0, 0, 7, 3 };
    let fw, fh = loon::surface_size_for(area, loon::SurfaceMode.FullBlock);
    assert(fw == 7 && fh == 3);
    let ow, oh = loon::surface_size_for(area, loon::SurfaceMode.Octant);
    assert(ow == 14 && oh == 12);
    let nw, nh = loon::surface_size_for(loon::Rect { 0, 0, -4, 3 }, loon::SurfaceMode.Octant);
    assert(nw == 0 && nh == 12);
    assert(loon::surface_fit(surface, loon::Rect { 0, 0, 3, 2 }, loon::SurfaceMode.Octant));
    assert(surface.width == 6 && surface.height == 8);
    assert(loon::surface_fit(surface, loon::Rect { 0, 0, 3, 2 }, loon::SurfaceMode.FullBlock));
    assert(surface.width == 3 && surface.height == 2);
}

fn drawing() {
    var surface = loon::Surface { .. };
    assert(loon::surface_begin(surface, 8, 4));
    loon::surface_fill_rect(surface, loon::Rect { -2, -2, 4, 4 }, RED);
    let a, _ = loon::surface_get(surface, 1, 1);
    let b, _ = loon::surface_get(surface, 2, 2);
    assert(a == RED && b == loon::Pixel { .. });
    loon::surface_clear(surface);
    loon::surface_line(surface, 0, 0, 7, 0, BLUE);
    loon::surface_line(surface, -100000, 3, 100000, 3, GREEN);
    loon::surface_line(surface, 7, 0, 7, 3, RED);
    loon::surface_line(surface, 0, -1000000000, 0, 1000000000, RED);
    for x in 8 as i32 {
        let top, _ = loon::surface_get(surface, x, 0);
        let row, _ = loon::surface_get(surface, x, 3);
        assert(top == (if x == 7 { RED } else if x == 0 { RED } else { BLUE }));
        assert(row == GREEN || (x == 7 && row == RED) || (x == 0 && row == RED));
    }
    loon::surface_clear(surface);
    loon::surface_line(surface, 0, 0, 3, 3, RED);
    for i in 4 as i32 { let d, _ = loon::surface_get(surface, i, i); assert(d == RED); }
    loon::surface_line(surface, 20, 20, 30, 30, BLUE);
    let corner, _ = loon::surface_get(surface, 7, 3);
    assert(corner == loon::Pixel { .. });

    // Transparent writes skip, translucent writes blend, opaque writes replace.
    loon::surface_clear(surface);
    loon::surface_draw(surface, 0, 0, RED);
    loon::surface_draw(surface, 0, 0, loon::Pixel { .. });
    let kept, _ = loon::surface_get(surface, 0, 0);
    assert(kept == RED);
    loon::surface_draw(surface, 0, 0, loon::pixel_rgba(0x0000ff, 128));
    let mixed, _ = loon::surface_get(surface, 0, 0);
    assert(mixed.alpha == 255 && mixed.blue >= 127 && mixed.blue <= 129 && mixed.red >= 126 && mixed.red <= 128);
    loon::surface_draw(surface, 1, 0, loon::pixel_rgba(0x00ff00, 100));
    let fresh, _ = loon::surface_get(surface, 1, 0);
    assert(fresh == loon::pixel_rgba(0x00ff00, 100));
    assert(loon::pixel_of(loon::rgb(0x123456)) == loon::pixel(0x123456));
    // Palette entries draw at their standard RGB; the default color has none and stays transparent.
    assert(loon::pixel_of(loon::Color.Indexed { 196 }) == loon::pixel(0xff0000));
    assert(loon::pixel_of(loon::Color.Indexed { 30 }) == loon::pixel(0x008787));
    assert(loon::pixel_of(loon::Color.Indexed { 244 }) == loon::pixel(0x808080));
    assert(loon::pixel_of(loon::Color.Indexed { 5 }) == loon::pixel(0x800080));
    assert(loon::pixel_of(loon::Color.Default) == loon::Pixel { .. });
    assert(loon::pixel_color(loon::pixel(0x123456)) == loon::rgb(0x123456));
}

fn colors(frame: const loon::Frame&, x: i32, y: i32) -> loon::Color, loon::Color {
    let cell, _ = loon::cell_at(frame, x, y);
    return cell.style.fg, cell.style.bg;
}

// `blocks` draws one-color cells as full blocks with both colors set; other cells are unchanged.
fn surface_blocks() {
    var frame = loon::Frame { .. };
    var surface = loon::Surface { .. };
    let paper = loon::rgb(0x202020);
    let red = loon::rgb(0xff0000);
    // Full block.
    assert(loon::begin(frame, 3, 1, loon::Style { bg: paper, .. }));
    assert(loon::surface_begin(surface, 2, 1));
    loon::surface_set(surface, 0, 0, RED);
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.FullBlock);
    var fg, bg = colors(frame, 0, 0);
    assert(loon::glyph_at(frame, 0, 0) == " " && fg == red && bg == red);
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.FullBlock, true);
    fg, bg = colors(frame, 0, 0);
    assert(loon::glyph_at(frame, 0, 0) == "█" && fg == red && bg == red);
    // A transparent cell keeps the frame either way.
    fg, bg = colors(frame, 1, 0);
    assert(loon::glyph_at(frame, 1, 0) == " " && bg == paper);

    // Half block: equal halves become a block, two colors and transparent halves do not change.
    assert(loon::begin(frame, 3, 1, loon::Style { bg: paper, .. }));
    assert(loon::surface_begin(surface, 3, 2));
    loon::surface_set(surface, 0, 0, RED);
    loon::surface_set(surface, 0, 1, RED);
    loon::surface_set(surface, 1, 0, RED);
    loon::surface_set(surface, 1, 1, BLUE);
    loon::surface_set(surface, 2, 0, RED);
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.HalfBlock, true);
    fg, bg = colors(frame, 0, 0);
    assert(loon::glyph_at(frame, 0, 0) == "█" && fg == red && bg == red);
    fg, bg = colors(frame, 1, 0);
    assert(loon::glyph_at(frame, 1, 0) == "▀" && fg == red && bg == loon::rgb(0x0000ff));
    fg, bg = colors(frame, 2, 0);
    assert(loon::glyph_at(frame, 2, 0) == "▀" && fg == red && bg == paper);

    // Quadrant, sextant and octant cells of one color.
    for mode in [loon::SurfaceMode.Quadrant, loon::SurfaceMode.Sextant, loon::SurfaceMode.Octant] {
        let width, height = loon::surface_size_for(frame.area, mode);
        assert(loon::surface_begin(surface, width, height));
        loon::surface_clear(surface, RED);
        loon::render_surface(frame, frame.area, surface, mode, true);
        fg, bg = colors(frame, 0, 0);
        assert(loon::glyph_at(frame, 0, 0) == "█" && fg == red && bg == red);
        loon::render_surface(frame, frame.area, surface, mode);
        assert(loon::glyph_at(frame, 0, 0) == " ");
    }

    // In monochrome the block still shows; the space with a background does not.
    var bytes: u8[>..] = [];
    assert(loon::begin(frame, 2, 1));
    assert(loon::surface_begin(surface, 1, 1));
    loon::surface_set(surface, 0, 0, RED);
    loon::render_surface(frame, loon::Rect { 0, 0, 1, 1 }, surface, loon::SurfaceMode.FullBlock);
    loon::render_surface(frame, loon::Rect { 1, 0, 1, 1 }, surface, loon::SurfaceMode.FullBlock, true);
    loon::ansi_snapshot(frame, bytes, loon::ColorProfile.Monochrome);
    assert(bytes[..] == "\x1b[0m █\n");
}

fn render_modes() {
    var frame = loon::Frame { .. };
    var surface = loon::Surface { .. };
    assert(loon::begin(frame, 6, 3, loon::Style { bg: loon::rgb(0x202020), .. }));

    // Half block: exact colors, equal halves, transparent halves.
    assert(loon::surface_begin(surface, 4, 2));
    loon::surface_set(surface, 0, 0, RED);
    loon::surface_set(surface, 0, 1, BLUE);
    loon::surface_set(surface, 1, 0, GREEN);
    loon::surface_set(surface, 1, 1, GREEN);
    loon::surface_set(surface, 2, 0, RED);
    loon::surface_set(surface, 3, 1, BLUE);
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.HalfBlock);
    var fg, bg = colors(frame, 0, 0);
    assert(loon::glyph_at(frame, 0, 0) == "▀" && fg == loon::rgb(0xff0000) && bg == loon::rgb(0x0000ff));
    fg, bg = colors(frame, 1, 0);
    assert(loon::glyph_at(frame, 1, 0) == " " && bg == loon::rgb(0x00ff00));
    fg, bg = colors(frame, 2, 0);
    assert(loon::glyph_at(frame, 2, 0) == "▀" && fg == loon::rgb(0xff0000) && bg == loon::rgb(0x202020));
    fg, bg = colors(frame, 3, 0);
    assert(loon::glyph_at(frame, 3, 0) == "▄" && fg == loon::rgb(0x0000ff) && bg == loon::rgb(0x202020));
    // Cells outside the surface are untouched.
    assert(loon::glyph_at(frame, 4, 0) == " " && loon::glyph_at(frame, 0, 1) == " ");
    fg, bg = colors(frame, 4, 0);
    assert(bg == loon::rgb(0x202020));

    // Quadrants.
    assert(loon::begin(frame, 6, 3, loon::Style { bg: loon::rgb(0x202020), .. }));
    assert(loon::surface_begin(surface, 4, 2));
    for y in 2 as i32 { for x in 2 as i32 { loon::surface_set(surface, x, y, if x == 1 && y == 0 { RED } else { BLUE }); } }
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Quadrant);
    fg, bg = colors(frame, 0, 0);
    assert(loon::glyph_at(frame, 0, 0) == "▙" && fg == loon::rgb(0x0000ff) && bg == loon::rgb(0xff0000));
    // One transparent quadrant: opaque ones draw over the frame background.
    loon::surface_set(surface, 2, 0, RED);
    loon::surface_set(surface, 3, 0, RED);
    loon::surface_set(surface, 2, 1, RED);
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Quadrant);
    fg, bg = colors(frame, 1, 0);
    assert(loon::glyph_at(frame, 1, 0) == "▛" && fg == loon::rgb(0xff0000) && bg == loon::rgb(0x202020));
    // Uniform opaque cells collapse to a background-only cell.
    loon::surface_clear(surface, GREEN);
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Quadrant);
    fg, bg = colors(frame, 0, 0);
    assert(loon::glyph_at(frame, 0, 0) == " " && bg == loon::rgb(0x00ff00));
    // Three colors pick the two most distant and snap the third.
    loon::surface_clear(surface, loon::pixel(0xff0000));
    loon::surface_set(surface, 0, 1, loon::pixel(0x0000ff));
    loon::surface_set(surface, 1, 1, loon::pixel(0x1010ee));
    loon::surface_set(surface, 1, 0, loon::pixel(0xee1010));
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Quadrant);
    fg, bg = colors(frame, 0, 0);
    assert(loon::glyph_at(frame, 0, 0) == "▀" && fg == loon::rgb(0xf70808) && bg == loon::rgb(0x0808f7));

    // Sextants: 2x3 masks, including the block characters that replace gaps in the range.
    assert(loon::surface_begin(surface, 2, 3));
    let masks: i32[8] = [1, 2, 21, 42, 61, 62, 22, 43];
    let glyphs = ["🬀", "🬁", "▌", "▐", "🬺", "🬻", "🬔", "🬨"];
    for n in 8 {
        let mask = masks[n];
        loon::surface_clear(surface);
        for i in 6 as i32 { if (mask & (1 << i)) != 0 { loon::surface_set(surface, i % 2, i / 2, RED); } }
        loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Sextant);
        assert(loon::glyph_at(frame, 0, 0) == glyphs[n]);
    }
    loon::surface_clear(surface, BLUE);
    loon::surface_set(surface, 0, 0, RED);
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Sextant);
    fg, bg = colors(frame, 0, 0);
    assert(loon::glyph_at(frame, 0, 0) == "🬀" && fg == loon::rgb(0xff0000) && bg == loon::rgb(0x0000ff));

    // Braille: monochrome mask, foreground averaged over lit pixels, background kept.
    assert(loon::begin(frame, 2, 1, loon::Style { bg: loon::rgb(0x202020), .. }));
    assert(loon::surface_begin(surface, 4, 4));
    loon::surface_set(surface, 0, 0, loon::pixel(0xff0000));
    loon::surface_set(surface, 1, 3, loon::pixel(0x0000ff));
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Braille);
    fg, bg = colors(frame, 0, 0);
    assert(loon::glyph_at(frame, 0, 0) == "⢁" && fg == loon::rgb(0x800080) && bg == loon::rgb(0x202020));
    assert(loon::glyph_at(frame, 1, 0) == " ");
    loon::surface_clear(surface, RED);
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Braille);
    assert(loon::glyph_at(frame, 1, 0) == "⣿");
}

struct Glyph { bytes: u8[4] = [0; 4], length: i64 = 0 }

fn octant_glyph(code: u32) -> u8[>..] {
    var out: u8[>..] = [];
    push_utf8(out, code);
    return out;
}

fn octant_mask_pixels(surface: loon::Surface&, mask: i32, pixel: loon::Pixel) {
    loon::surface_clear(surface);
    for i in 8 as i32 { if (mask & (1 << i)) != 0 { loon::surface_set(surface, i % 2, i / 2, pixel); } }
}

fn full_block_and_octant() {
    var frame = loon::Frame { .. };
    var surface = loon::Surface { .. };
    assert(loon::begin(frame, 4, 2, loon::Style { bg: loon::rgb(0x202020), .. }));

    // Full block: one pixel per cell, exact color as the background of a space.
    assert(loon::surface_begin(surface, 3, 2));
    loon::surface_set(surface, 0, 0, loon::pixel(0x123456));
    loon::surface_set(surface, 1, 0, RED);
    loon::surface_set(surface, 1, 1, loon::pixel_rgba(0x00ff00, 40));
    loon::surface_set(surface, 2, 1, BLUE);
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.FullBlock);
    var fg, bg = colors(frame, 0, 0);
    assert(loon::glyph_at(frame, 0, 0) == " " && bg == loon::rgb(0x123456));
    fg, bg = colors(frame, 1, 0);
    assert(loon::glyph_at(frame, 1, 0) == " " && bg == loon::rgb(0xff0000));
    // Transparent pixels leave the cell untouched, including a glyph already there.
    fg, bg = colors(frame, 2, 0);
    assert(loon::glyph_at(frame, 2, 0) == " " && bg == loon::rgb(0x202020));
    fg, bg = colors(frame, 1, 1);
    assert(bg == loon::rgb(0x202020));
    fg, bg = colors(frame, 2, 1);
    assert(bg == loon::rgb(0x0000ff));
    loon::text(frame, loon::Rect { 0, 0, 4, 2 }, 3, 0, "x", loon::Style { fg: loon::rgb(0xffffff), bg: loon::rgb(0x303030), .. });
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.FullBlock);
    fg, bg = colors(frame, 3, 0);
    assert(loon::glyph_at(frame, 3, 0) == "x" && bg == loon::rgb(0x303030));

    // Octant table: 256 distinct single-width glyphs, with existing characters where Unicode has them.
    var seen: Glyph[>..] = [];
    for mask in 256 {
        let glyph = octant_glyph(loon::OCTANT_CODES[mask]);
        assert(loon::text_width(glyph) == 1 && glyph.len <= 4);
        var entry = Glyph { .. };
        entry.length = glyph.len;
        for i in glyph.len { entry.bytes[i] = glyph[i]; }
        for other in seen { assert(other != entry); }
        seen.push(entry);
    }
    assert(seen.len == 256);
    let codes = loon::OCTANT_CODES;
    assert(codes[0] == 0x20 && codes[255] == 0x2588);
    assert(codes[15] == 0x2580 && codes[240] == 0x2584 && codes[85] == 0x258c && codes[170] == 0x2590);
    assert(codes[5] == 0x2598 && codes[10] == 0x259d && codes[80] == 0x2596 && codes[160] == 0x2597);
    assert(codes[90] == 0x259e && codes[165] == 0x259a && codes[95] == 0x259b && codes[175] == 0x259c);
    assert(codes[245] == 0x2599 && codes[250] == 0x259f);
    assert(codes[3] == 0x1fb82 && codes[192] == 0x2582 && codes[63] == 0x1fb85 && codes[252] == 0x2586);
    assert(codes[20] == 0x1fbe6 && codes[40] == 0x1fbe7);
    assert(codes[1] == 0x1cea8 && codes[2] == 0x1ceab && codes[64] == 0x1cea3 && codes[128] == 0x1cea0);
    for mask in 256 {
        let code = codes[mask];
        assert(code == 0x20 || (code >= 0x2580 && code <= 0x259f) || (code >= 0x1cd00 && code <= 0x1cde5)
               || code == 0x1fb82 || code == 0x1fb85 || code == 0x1fbe6 || code == 0x1fbe7
               || code == 0x1cea0 || code == 0x1cea3 || code == 0x1cea8 || code == 0x1ceab);
    }

    // Rendered glyphs: single octants and shapes drawn over the frame background.
    assert(loon::begin(frame, 2, 1, loon::Style { bg: loon::rgb(0x202020), .. }));
    assert(loon::surface_begin(surface, 2, 4));
    for i in 8 {
        octant_mask_pixels(surface, 1 << i, RED);
        loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Octant);
        assert(loon::glyph_at(frame, 0, 0) == octant_glyph(loon::OCTANT_CODES[1 << i]));
        fg, bg = colors(frame, 0, 0);
        assert(fg == loon::rgb(0xff0000) && bg == loon::rgb(0x202020));
    }
    for mask in [15, 85, 255 - 15, 5, 10, 80, 160, 90, 165, 95, 175, 245, 250, 204, 51, 105, 150] {
        octant_mask_pixels(surface, mask as i32, RED);
        loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Octant);
        assert(loon::glyph_at(frame, 0, 0) == octant_glyph(loon::OCTANT_CODES[mask]));
    }
    octant_mask_pixels(surface, 15, RED);
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Octant);
    assert(loon::glyph_at(frame, 0, 0) == "▀");
    octant_mask_pixels(surface, 85, RED);
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Octant);
    assert(loon::glyph_at(frame, 0, 0) == "▌");
    octant_mask_pixels(surface, 5, RED);
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Octant);
    assert(loon::glyph_at(frame, 0, 0) == "▘");
    octant_mask_pixels(surface, 0x59, RED);
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Octant);
    assert(loon::glyph_at(frame, 0, 0) == octant_glyph(loon::OCTANT_CODES[0x59]));
    // Checkerboard 10100101 / 01011010.
    octant_mask_pixels(surface, 0x69, RED);
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Octant);
    assert(loon::glyph_at(frame, 0, 0) == octant_glyph(loon::OCTANT_CODES[0x69]));
    assert(loon::OCTANT_CODES[0x69] >= 0x1cd00 && loon::OCTANT_CODES[0x69] <= 0x1cde5);
    // Fully transparent: the cell keeps the frame.
    loon::surface_clear(surface);
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Octant);
    assert(loon::glyph_at(frame, 0, 0) == octant_glyph(loon::OCTANT_CODES[0x69]));

    // Opaque cells use two colors; uniform ones collapse to a background.
    assert(loon::begin(frame, 2, 1, loon::Style { bg: loon::rgb(0x202020), .. }));
    loon::surface_clear(surface, RED);
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Octant);
    fg, bg = colors(frame, 0, 0);
    assert(loon::glyph_at(frame, 0, 0) == " " && bg == loon::rgb(0xff0000));
    // Left column blue, right column red apart from one near-red pixel: three colors, two groups.
    for y in 4 as i32 {
        loon::surface_set(surface, 0, y, BLUE);
        loon::surface_set(surface, 1, y, RED);
    }
    loon::surface_set(surface, 0, 0, loon::pixel(0x1010ee));
    loon::surface_set(surface, 1, 2, loon::pixel(0xee1010));
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Octant);
    fg, bg = colors(frame, 0, 0);
    assert(loon::glyph_at(frame, 0, 0) == "▌" && fg == loon::rgb(0x0404fb) && bg == loon::rgb(0xfb0404));
    // A three-colour cell where the split follows a diagonal band.
    loon::surface_clear(surface, RED);
    loon::surface_set(surface, 0, 3, BLUE);
    loon::surface_set(surface, 1, 3, loon::pixel(0x1010ee));
    loon::surface_set(surface, 1, 2, loon::pixel(0xee1010));
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.Octant);
    fg, bg = colors(frame, 0, 0);
    assert(loon::glyph_at(frame, 0, 0) == "🮅" && fg == loon::rgb(0xfc0303) && bg == loon::rgb(0x0808f7));
}

fn clipping_and_diff() {
    var frame = loon::Frame { .. };
    var surface = loon::Surface { .. };
    assert(loon::begin(frame, 4, 2));
    assert(loon::surface_begin(surface, 40, 40));
    loon::surface_clear(surface, RED);
    loon::render_surface(frame, loon::Rect { 1, 0, 2, 1 }, surface, loon::SurfaceMode.HalfBlock);
    let outside, _ = loon::cell_at(frame, 0, 0);
    let inside, _ = loon::cell_at(frame, 1, 0);
    let below, _ = loon::cell_at(frame, 1, 1);
    assert(outside.style.bg == loon::Color.Default && inside.style.bg == loon::rgb(0xff0000));
    assert(below.style.bg == loon::Color.Default);
    loon::render_surface(frame, loon::Rect { -50, -50, 60, 60 }, surface, loon::SurfaceMode.HalfBlock);
    loon::render_surface(frame, loon::Rect { 10, 10, 2, 2 }, surface, loon::SurfaceMode.HalfBlock);

    // Redrawing the same pixels leaves nothing to emit; a single pixel change emits one cell.
    var display = loon::Frame { .. };
    var changed: loon::Point[>..] = [];
    var next = loon::Frame { .. };
    assert(loon::surface_begin(surface, 4, 4));
    loon::surface_clear(surface, BLUE);
    for pass in 3 {
        assert(loon::begin(next, 4, 2));
        if pass == 2 { loon::surface_set(surface, 2, 3, RED); }
        loon::render_surface(next, next.area, surface, loon::SurfaceMode.HalfBlock);
        loon::present(display, next, changed);
        if pass == 1 { assert(changed.len == 0); }
        if pass == 2 { assert(changed.len == 1 && changed[0] == loon::Point { 2, 1 }); }
    }

    // Colors degrade through the normal profile path.
    var ansi: u8[>..] = [];
    loon::ansi_snapshot(frame, ansi, loon::ColorProfile.TrueColor);
    assert(find(ansi, "48;2;255;0;0") >= 0);
    loon::ansi_snapshot(frame, ansi, loon::ColorProfile.Ansi256);
    assert(find(ansi, "48;5;196") >= 0 && find(ansi, "48;2;") < 0);
    loon::ansi_snapshot(frame, ansi, loon::ColorProfile.Monochrome);
    assert(find(ansi, "48;") < 0);
}

fn images() {
    var image = loon::Image { .. };
    let palette = [RED, BLUE];
    assert(loon::image_parse(image, "\nR.B\nRBB\n", "RB", palette));
    assert(image.width == 3 && image.height == 2);
    assert(loon::image_pixel(image, 0, 0) == RED && loon::image_pixel(image, 1, 0).alpha == 0);
    assert(loon::image_pixel(image, 2, 1) == BLUE && loon::image_pixel(image, 3, 0).alpha == 0);
    // Rejections preserve the previous image.
    assert(!loon::image_parse(image, "RB\nR", "RB", palette));
    assert(!loon::image_parse(image, "RX", "RB", palette));
    assert(!loon::image_parse(image, "RB", "R.", palette));
    assert(!loon::image_parse(image, "RB", "RR", palette));
    assert(!loon::image_parse(image, "RB", "RB", [RED]));
    assert(!loon::image_parse(image, "", "RB", palette));
    assert(!loon::image_parse(image, "R\n\nB", "RB", palette));
    assert(image.width == 3 && image.height == 2 && image.palette.len == 2);

    var surface = loon::Surface { .. };
    assert(loon::surface_begin(surface, 5, 4));
    loon::draw_image(surface, image, 1, 1);
    var got, _ = loon::surface_get(surface, 1, 1);
    assert(got == RED);
    got, _ = loon::surface_get(surface, 2, 1);
    assert(got.alpha == 0);
    got, _ = loon::surface_get(surface, 3, 2);
    assert(got == BLUE);
    loon::surface_clear(surface);
    loon::draw_image(surface, image, 1, 1, true, false);
    got, _ = loon::surface_get(surface, 3, 1);
    assert(got == RED);
    got, _ = loon::surface_get(surface, 1, 1);
    assert(got == BLUE);
    got, _ = loon::surface_get(surface, 2, 1);
    assert(got.alpha == 0);
    loon::surface_clear(surface);
    loon::draw_image(surface, image, 1, 1, false, true);
    got, _ = loon::surface_get(surface, 1, 1);
    assert(got == RED);
    got, _ = loon::surface_get(surface, 2, 1);
    assert(got == BLUE);
    got, _ = loon::surface_get(surface, 3, 2);
    assert(got == BLUE);
    // Transparent image pixels keep what is underneath, and clipping at every edge is safe.
    loon::surface_clear(surface, GREEN);
    loon::draw_image(surface, image, 0, 0);
    got, _ = loon::surface_get(surface, 1, 0);
    assert(got == GREEN);
    loon::draw_image(surface, image, -2, -1, true, true);
    loon::draw_image(surface, image, 4, 3);
    loon::draw_image(surface, image, 100, 100);
    loon::draw_image(surface, image, -100, -100);
}

fn key(code: loon_terminal::KeyCode, scalar: i64 = 0, action: loon_terminal::KeyAction = loon_terminal::KeyAction.Press,
       shift: bool = false) -> loon_terminal::Event {
    return loon_terminal::Event.Key { loon_terminal::Key { code: code, scalar: scalar, action: action,
        modifiers: loon_terminal::Modifiers { shift: shift, .. }, .. } };
}

fn real_releases() {
    var tracker = loon_terminal::KeyTracker { .. };
    let left = loon_terminal::key_id(loon_terminal::KeyCode.Left);
    assert(!loon_terminal::tracker_real_releases(tracker));
    loon_terminal::tracker_event(tracker, key(loon_terminal::KeyCode.Left), 0);
    assert(loon_terminal::key_down(tracker, left) && loon_terminal::key_pressed(tracker, left));
    loon_terminal::tracker_end_frame(tracker);
    assert(loon_terminal::key_down(tracker, left) && !loon_terminal::key_pressed(tracker, left));
    loon_terminal::tracker_event(tracker, key(loon_terminal::KeyCode.Left, 0, loon_terminal::KeyAction.Repeat), 100 * MS);
    assert(!loon_terminal::key_pressed(tracker, left));
    // A real release exists, so held state is exact however long it lasts.
    loon_terminal::tracker_event(tracker, key(loon_terminal::KeyCode.Left, 0, loon_terminal::KeyAction.Release), 5000 * MS);
    assert(loon_terminal::tracker_real_releases(tracker));
    assert(!loon_terminal::key_down(tracker, left) && loon_terminal::key_released(tracker, left));
    loon_terminal::tracker_end_frame(tracker);
    assert(!loon_terminal::key_released(tracker, left));
    loon_terminal::tracker_event(tracker, key(loon_terminal::KeyCode.Left), 6000 * MS);
    loon_terminal::tracker_tick(tracker, 60000 * MS);
    assert(loon_terminal::key_down(tracker, left));
    // Focus loss releases everything.
    loon_terminal::tracker_event(tracker, loon_terminal::Event.Focus { false }, 60001 * MS);
    assert(!loon_terminal::key_down(tracker, left) && loon_terminal::key_released(tracker, left));
    // Text keys that never report releases still fall back to inference.
    let a = loon_terminal::char_id('a');
    loon_terminal::tracker_event(tracker, key(loon_terminal::KeyCode.Character, 'a'), 70000 * MS);
    loon_terminal::tracker_tick(tracker, 71000 * MS);
    assert(!loon_terminal::key_down(tracker, a));
}

fn inferred_releases() {
    var tracker = loon_terminal::KeyTracker { .. };
    let a = loon_terminal::char_id('a');
    let right = loon_terminal::key_id(loon_terminal::KeyCode.Right);
    loon_terminal::tracker_event(tracker, key(loon_terminal::KeyCode.Character, 'a'), 0);
    loon_terminal::tracker_event(tracker, key(loon_terminal::KeyCode.Right), 0);
    assert(loon_terminal::key_pressed(tracker, a) && loon_terminal::key_pressed(tracker, right));
    // Shift and case do not change the identity.
    loon_terminal::tracker_event(tracker, key(loon_terminal::KeyCode.Character, 'A', loon_terminal::KeyAction.Press, true), 10 * MS);
    assert(loon_terminal::key_down(tracker, a) && tracker.held.len == 2 && tracker.pressed.len == 2);
    loon_terminal::tracker_release_all(tracker);
    loon_terminal::tracker_end_frame(tracker);
    loon_terminal::tracker_event(tracker, key(loon_terminal::KeyCode.Character, 'a'), 1000 * MS);
    loon_terminal::tracker_event(tracker, key(loon_terminal::KeyCode.Right), 1000 * MS);
    loon_terminal::tracker_end_frame(tracker);
    // The first interval waits for the typical repeat delay.
    loon_terminal::tracker_tick(tracker, 1500 * MS);
    assert(loon_terminal::key_down(tracker, a) && loon_terminal::key_down(tracker, right));
    // Repeats start for the letter only; its interval shrinks, the arrow expires at the first timeout.
    loon_terminal::tracker_event(tracker, key(loon_terminal::KeyCode.Character, 'a'), 1550 * MS);
    loon_terminal::tracker_event(tracker, key(loon_terminal::KeyCode.Character, 'a'), 1580 * MS);
    loon_terminal::tracker_tick(tracker, 1700 * MS);
    assert(loon_terminal::key_down(tracker, a) && !loon_terminal::key_down(tracker, right));
    assert(loon_terminal::key_released(tracker, right) && !loon_terminal::key_released(tracker, a));
    loon_terminal::tracker_tick(tracker, 1779 * MS);
    assert(loon_terminal::key_down(tracker, a));
    loon_terminal::tracker_tick(tracker, 1780 * MS);
    assert(!loon_terminal::key_down(tracker, a) && loon_terminal::key_released(tracker, a));
    assert(!loon_terminal::tracker_real_releases(tracker));
    // Press and release inside one frame still reports both edges.
    loon_terminal::tracker_end_frame(tracker);
    tracker.timeouts = loon_terminal::HeldTimeouts { 50 * MS, 20 * MS };
    loon_terminal::tracker_event(tracker, key(loon_terminal::KeyCode.Escape), 3000 * MS);
    loon_terminal::tracker_tick(tracker, 3060 * MS);
    let escape = loon_terminal::key_id(loon_terminal::KeyCode.Escape);
    assert(loon_terminal::key_pressed(tracker, escape) && loon_terminal::key_released(tracker, escape));
    assert(!loon_terminal::key_down(tracker, escape));
    // Events that are not keys are ignored.
    loon_terminal::tracker_event(tracker, loon_terminal::Event.Idle, 3100 * MS);
    assert(tracker.held.len == 0);
}

fn decode_key(decoder: loon_terminal::EventDecoder&, bytes: const u8[:]) -> loon_terminal::Key {
    var text: u8[>..] = [];
    assert(loon_terminal::feed_events(decoder, bytes));
    let event = loon_terminal::next_event(decoder, text);
    match event {
        Key value => { return value.key; },
        _ => { assert(false); },
    }
    return loon_terminal::Key { code: loon_terminal::KeyCode.Escape, .. };
}

fn all_keys_sequences() {
    var decoder = loon_terminal::EventDecoder { .. };
    var tracker = loon_terminal::KeyTracker { .. };
    var out: u8[>..] = [];
    loon::ansi_input_modes(loon::InputModes { all_keys: true, .. }, true, out);
    assert(out == "\x1b[>27u");
    loon::ansi_input_modes(loon::InputModes { all_keys: true, .. }, false, out);
    assert(out == "\x1b[>27u\x1b[<u");
    out.clear();
    loon::ansi_input_modes(loon::InputModes { extended_keys: true, .. }, true, out);
    assert(out == "\x1b[>3u");

    // Plain letter with associated text, then its release.
    var key = decode_key(decoder, "\x1b[97;1;97u");
    assert(key.code == loon_terminal::KeyCode.Character && key.scalar == 'a' && key.action == loon_terminal::KeyAction.Press);
    loon_terminal::tracker_event(tracker, loon_terminal::Event.Key { key }, 0);
    assert(loon_terminal::key_down(tracker, loon_terminal::char_id('a')));
    key = decode_key(decoder, "\x1b[97;1:3u");
    assert(key.scalar == 'a' && key.action == loon_terminal::KeyAction.Release);
    loon_terminal::tracker_event(tracker, loon_terminal::Event.Key { key }, 10 * MS);
    assert(!loon_terminal::key_down(tracker, loon_terminal::char_id('a')) && loon_terminal::tracker_real_releases(tracker));
    // Shift produces the capital through the text field, or the shifted code without text.
    key = decode_key(decoder, "\x1b[97:65;2;65u");
    assert(key.scalar == 'A' && key.modifiers.shift);
    key = decode_key(decoder, "\x1b[97:65:97;2u");
    assert(key.scalar == 'A' && key.modifiers.shift);
    key = decode_key(decoder, "\x1b[49:33;2;33u");
    assert(key.scalar == '!');
    // Space press, repeat, release keep a held key exact for any duration.
    key = decode_key(decoder, "\x1b[32;1;32u");
    assert(key.scalar == ' ' && key.action == loon_terminal::KeyAction.Press);
    loon_terminal::tracker_event(tracker, loon_terminal::Event.Key { key }, 100 * MS);
    key = decode_key(decoder, "\x1b[32;1:2;32u");
    assert(key.action == loon_terminal::KeyAction.Repeat);
    loon_terminal::tracker_event(tracker, loon_terminal::Event.Key { key }, 200 * MS);
    loon_terminal::tracker_tick(tracker, 90000 * MS);
    assert(loon_terminal::key_down(tracker, loon_terminal::char_id(' ')));
    key = decode_key(decoder, "\x1b[32;1:3u");
    assert(key.action == loon_terminal::KeyAction.Release);
    loon_terminal::tracker_event(tracker, loon_terminal::Event.Key { key }, 90001 * MS);
    assert(!loon_terminal::key_down(tracker, loon_terminal::char_id(' ')));
    // Digits, Enter, Tab, and Backspace.
    key = decode_key(decoder, "\x1b[53;1;53u");
    assert(key.code == loon_terminal::KeyCode.Character && key.scalar == '5');
    assert(decode_key(decoder, "\x1b[13;1u").code == loon_terminal::KeyCode.Enter);
    assert(decode_key(decoder, "\x1b[9;1:3u").code == loon_terminal::KeyCode.Tab);
    key = decode_key(decoder, "\x1b[127;1:3u");
    assert(key.code == loon_terminal::KeyCode.Backspace && key.action == loon_terminal::KeyAction.Release);
    // Malformed sequences are not keys.
    var text: u8[>..] = [];
    assert(loon_terminal::feed_events(decoder, "\x1b[0;1u\x1b[97;1;1;1u"));
    assert(loon_terminal::next_event(decoder, text) == loon_terminal::Event.Unknown);
    assert(loon_terminal::next_event(decoder, text) == loon_terminal::Event.Unknown);

    // Text input keeps working when plain text arrives as CSI u.
    var editor = loon::Editor { .. };
    let sequences = ["\x1b[104;1;104u", "\x1b[104;1:3u", "\x1b[105;1;105u", "\x1b[32;1;32u", "\x1b[119:87;2;87u",
                     "\x1b[119;1:3u", "\x1b[127;1u", "\x1b[127;1:3u"];
    for n in sequences.len {
        assert(loon_terminal::feed_events(decoder, sequences[n]));
        loon::editor_handle(editor, loon_terminal::next_event(decoder, text), text);
    }
    assert(editor.value == "hi ");
    var matches: loon::FuzzyMatch[>..] = [];
    loon::fuzzy_filter(editor.value, ["hi there", "nope"], matches);
    assert(matches.len == 1 && matches[0].index == 0);
    // Modifier and lock keys are not text; keypad keys type their associated text.
    let functional = ["\x1b[57441;2u", "\x1b[57441;2:3u", "\x1b[57358;1u", "\x1b[57358;1:3u", "\x1b[57404;1;53u"];
    for n in functional.len {
        assert(loon_terminal::feed_events(decoder, functional[n]));
        let event = loon_terminal::next_event(decoder, text);
        if n == 4 {
            match event {
                Key value => { assert(value.key.code == loon_terminal::KeyCode.Character && value.key.scalar == '5'); },
                _ => { assert(false); },
            }
        } else { assert(event == loon_terminal::Event.Unknown); }
        loon::editor_handle(editor, event, text);
    }
    assert(editor.value == "hi 5");
}

fn main() {
    surface_basics();
    drawing();
    render_modes();
    surface_blocks();
    full_block_and_octant();
    clipping_and_diff();
    images();
    real_releases();
    inferred_releases();
    all_keys_sequences();
    print("Pixel surface, image, and held key checks passed");
}
