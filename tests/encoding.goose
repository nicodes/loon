import loon from "..";
import std;

// Escape output against a model terminal. `Model` applies an encoded byte stream the way a terminal does
// (cursor moves, saved cursor, erases, text with wide and combining glyphs, and every SGR code Loon writes)
// and records each cell's glyph and rendition. Randomized frames and frame sequences check that the output
// that writes only what changed between styles leaves exactly the cells and styles the frame holds, the same
// as output that resets before every style, in every colour profile and viewport mode.

struct ModelCell {
    sgr:    loon::detail_sgr = loon::detail_sgr { .. },
    width:  i32              = 1,
    offset: i64              = 0,
    length: i64              = 0,
}

root struct Model {
    width:     i32              = 0,
    height:    i32              = 0,
    cells:     ModelCell[>..]   = [],
    glyphs:    u8[>..]          = [],
    x:         i32              = 0,
    y:         i32              = 0,
    sgr:       loon::detail_sgr = loon::detail_sgr { .. },
    saved_x:   i32              = 0,
    saved_y:   i32              = 0,
    saved_sgr: loon::detail_sgr = loon::detail_sgr { .. },
    cursor:    bool             = false,
    // A line feed also returns the carriage, as on a terminal with output post-processing (printed snapshots).
    crlf: bool = false,
}

fn model_begin(model: Model&, width: i32, height: i32) {
    model.width = width;
    model.height = height;
    model.cells.clear();
    model.cells.resize((width as i64) * height, ModelCell { .. });
    model.glyphs.clear();
    model.x = 0;
    model.y = 0;
    model.sgr = loon::detail_sgr { .. };
}

fn model_blank(model: Model&, index: i64) {
    model.cells[index] = ModelCell { sgr: loon::detail_sgr { bg: model.sgr.bg, .. }, .. };
}

fn model_put(model: Model&, glyph: const u8[:], width: i32) {
    if model.y < 0 || model.y >= model.height || model.x < 0 || model.x + width > model.width {
        model.x += width;
        return;
    }
    let row = (model.y as i64) * model.width;
    let index = row + model.x;
    // Writing over either half of a wide glyph blanks its other half, as terminals do.
    for at in index..index + width {
        let old = model.cells[at];
        if old.width == 0 && at > row { model_blank(model, at - 1); }
        if old.width == 2 && at + 1 < row + model.width { model_blank(model, at + 1); }
    }
    let offset = model.glyphs.len;
    model.glyphs.append(glyph);
    model.cells[index] = ModelCell { model.sgr, width, offset, glyph.len };
    if width == 2 { model.cells[index + 1] = ModelCell { model.sgr, 0, 0, 0 }; }
    model.x += width;
}

fn model_number(params: const u8[:], at: i64&) -> i64 {
    var value: i64 = 0;
    while at < params.len && params[at] != ';' {
        assert(params[at] >= '0' && params[at] <= '9');
        value = value * 10 + (params[at] - '0');
        at++;
    }
    if at < params.len { at++; }
    return value;
}

fn model_color(params: const u8[:], at: i64&) -> i32 {
    let kind = model_number(params, at);
    if kind == 5 { return model_number(params, at) as i32; }
    assert(kind == 2);
    let r = model_number(params, at);
    let g = model_number(params, at);
    let b = model_number(params, at);
    return loon::SGR_RGB | ((r << 16) | (g << 8) | b) as i32;
}

fn model_sgr(model: Model&, params: const u8[:]) {
    if params.len == 0 { model.sgr = loon::detail_sgr { .. }; return; }
    var at: i64 = 0;
    while at < params.len {
        let code = model_number(params, at);
        if code == 0 { model.sgr = loon::detail_sgr { .. }; }
        else if code >= 1 && code <= 9 { model.sgr.attrs |= 1 << (code - 1); }
        else if code == 22 { model.sgr.attrs &= ~3; }
        else if code == 23 { model.sgr.attrs &= ~4; }
        else if code == 24 { model.sgr.attrs &= ~8; }
        else if code == 25 { model.sgr.attrs &= ~48; }
        else if code == 27 { model.sgr.attrs &= ~64; }
        else if code == 28 { model.sgr.attrs &= ~128; }
        else if code == 29 { model.sgr.attrs &= ~256; }
        else if code >= 30 && code <= 37 { model.sgr.fg = (code - 30) as i32; }
        else if code == 38 { model.sgr.fg = model_color(params, at); }
        else if code == 39 { model.sgr.fg = -1; }
        else if code >= 40 && code <= 47 { model.sgr.bg = (code - 40) as i32; }
        else if code == 48 { model.sgr.bg = model_color(params, at); }
        else if code == 49 { model.sgr.bg = -1; }
        else if code == 58 { model.sgr.ul = model_color(params, at); }
        else if code == 59 { model.sgr.ul = -1; }
        else if code >= 90 && code <= 97 { model.sgr.fg = (code - 82) as i32; }
        else if code >= 100 && code <= 107 { model.sgr.bg = (code - 92) as i32; }
        else { assert(false); }
    }
}

fn model_param(params: const u8[:], fallback: i64) -> i64 {
    if params.len == 0 { return fallback; }
    var at: i64 = 0;
    return model_number(params, at);
}

fn model_csi(model: Model&, params: const u8[:], final: u8) {
    if params.len > 0 && params[0] == '?' {
        if params == "?25" { model.cursor = final == 'h'; }
        return;
    }
    if final == 'm' { model_sgr(model, params); }
    else if final == 'H' {
        var at: i64 = 0;
        let row = if params.len == 0 { 1 } else { model_number(params, at) };
        let col = if at >= params.len { 1 } else { model_number(params, at) };
        model.y = (row - 1) as i32;
        model.x = (col - 1) as i32;
    }
    else if final == 'A' { model.y -= model_param(params, 1) as i32; }
    else if final == 'B' { model.y += model_param(params, 1) as i32; }
    else if final == 'C' { model.x += model_param(params, 1) as i32; }
    else if final == 'J' {
        assert(params == "2");
        for i in model.cells.len { model_blank(model, i); }
    } else if final == 'K' {
        assert(params == "2");
        for x in model.width { model_blank(model, (model.y as i64) * model.width + x); }
    } else { assert(false); }
}

fn model_apply(model: Model&, bytes: const u8[:]) {
    var at: i64 = 0;
    while at < bytes.len {
        let byte = bytes[at];
        if byte == 27 {
            assert(at + 1 < bytes.len);
            let kind = bytes[at + 1];
            if kind == '7' {
                model.saved_x = model.x;
                model.saved_y = model.y;
                model.saved_sgr = model.sgr;
                at += 2;
            } else if kind == '8' {
                model.x = model.saved_x;
                model.y = model.saved_y;
                model.sgr = model.saved_sgr;
                at += 2;
            } else if kind == '[' {
                var end = at + 2;
                while bytes[end] < 0x40 || bytes[end] > 0x7e { end++; }
                model_csi(model, bytes[at + 2..end], bytes[end]);
                at = end + 1;
            } else if kind == ']' {
                var end = at + 2;
                while !(bytes[end] == 27 && bytes[end + 1] == '\\') { end++; }
                at = end + 2;
            } else { assert(false); }
        } else if byte == '\r' { model.x = 0; at++; }
        else if byte == '\n' {
            model.y++;
            if model.crlf { model.x = 0; }
            at++;
        }
        else {
            var end = at;
            while end < bytes.len && bytes[end] != 27 && bytes[end] != '\r' && bytes[end] != '\n' { end++; }
            let text = bytes[at..end];
            var offset: i64 = 0;
            while offset < text.len {
                let glyph = loon::detail_grapheme(text, offset);
                model_put(model, text[offset..glyph.end], glyph.width);
                offset = glyph.end;
            }
            at = end;
        }
    }
}

// The model shows `frame` at `area` (cell by cell: glyph and rendition), with every rendition as `profile` shows it.
fn model_shows(model: const Model&, frame: const loon::Frame&, area: loon::Rect, profile: loon::ColorProfile) -> bool {
    for row in frame.area.height {
        for col in frame.area.width {
            let cell, _ = loon::cell_at(frame, col, row);
            let shown = model.cells[((area.y + row) as i64) * model.width + area.x + col];
            if shown.width != cell.width { return false; }
            if cell.width == 0 { continue; }
            let style = cell.style;
            if shown.sgr != loon::detail_sgr_of(style, profile) { return false; }
            let glyph = if shown.length == 0 { " " } else { model.glyphs[shown.offset..shown.offset + shown.length] };
            if glyph != loon::glyph_at(frame, col, row) && !(glyph == " " && loon::glyph_at(frame, col, row) == "") { return false; }
        }
    }
    return true;
}

fn same_model(a: const Model&, b: const Model&) -> bool {
    if a.width != b.width || a.height != b.height || a.cursor != b.cursor || a.x != b.x || a.y != b.y { return false; }
    for i in a.cells.len {
        let p = a.cells[i];
        let q = b.cells[i];
        if p.sgr != q.sgr || p.width != q.width { return false; }
        let left = if p.length == 0 { " " } else { a.glyphs[p.offset..p.offset + p.length] };
        let right = if q.length == 0 { " " } else { b.glyphs[q.offset..q.offset + q.length] };
        if left != right { return false; }
    }
    return true;
}

// The encoder as it was before changes were encoded: a reset and the whole rendition at every change of style.
fn reference_encode(before: const loon::Frame&, after: const loon::Frame&, area: loon::Rect, mode: loon::ViewportMode,
                    out: u8[>..]&, force: bool, profile: loon::ColorProfile) {
    out.clear();
    let full = force || before.area != after.area;
    if full && mode == loon::ViewportMode.Fullscreen { out.append("\x1b[0m\x1b[2J"); }
    var active = loon::Style { .. };
    var has_style = false;
    var painted = false;
    for row in area.height {
        var next = -1;
        for col in area.width {
            let index = loon::detail_index(after.area, col, row);
            let cell = after.cells[index];
            if cell.width == 0 || (!full && loon::detail_same_cell(before, after, index)) { continue; }
            if !painted { out.append("\x1b[?25l"); painted = true; }
            if col != next {
                loon::detail_position(out, mode, area.x + col, area.y + row);
                if mode == loon::ViewportMode.Inline { has_style = false; }
            }
            if !has_style || cell.style != active {
                loon::detail_sgr_full(out, loon::detail_sgr_of(cell.style, profile));
                active = cell.style;
                has_style = true;
            }
            out.append(loon::detail_cell_glyph(after, cell));
            next = col + cell.width;
        }
    }
    if painted { out.append("\x1b[0m"); }
    if after.cursor.visible && (painted || full || before.cursor != after.cursor) {
        loon::detail_position(out, mode, area.x + after.cursor.x, area.y + after.cursor.y);
        if mode == loon::ViewportMode.Inline { out.append("\x1b[0m"); }
        out.append("\x1b[?25h");
    } else if !painted && !after.cursor.visible && (force || before.cursor.visible) {
        out.append("\x1b[?25l");
    }
}

fn random_color(r: rng&) -> loon::Color {
    return match r.rand_int(5) {
        0 => loon::Color.Default,
        1 => loon::Color.Indexed { r.rand_int(16) as u8 },
        2 => loon::Color.Indexed { r.rand_int(256) as u8 },
        _ => loon::rgb(r.rand_int(0x1000000) as u32),
    };
}

// A small pool of styles, so neighbouring cells often share some attributes or colours, plus fully random ones.
fn random_style(r: rng&, pool: const loon::Style[:]) -> loon::Style {
    if pool.len > 0 && r.rand_int(3) != 0 { return pool[r.rand_int(pool.len)]; }
    let bits = r.rand_int(512);
    let fg = random_color(r);
    let bg = random_color(r);
    let underline_color = random_color(r);
    return loon::Style {
        fg:         fg, bg: bg,
        bold:       (bits & 1) != 0, dim: (bits & 2) != 0, italic: (bits & 4) != 0, underline: (bits & 8) != 0,
        reverse:    (bits & 64) != 0, underline_color: underline_color,
        slow_blink: (bits & 16) != 0, rapid_blink: (bits & 32) != 0,
        hidden:     (bits & 128) != 0, crossed_out: (bits & 256) != 0,
    };
}

const GLYPHS = ["a", "b", " ", "界", "é", "🙂", "x", "─", "▆"];

fn random_paint(frame: loon::Frame&, r: rng&, pool: const loon::Style[:], strokes: i64) {
    for stroke in strokes {
        let style = random_style(r, pool);
        let y = r.rand_int(frame.area.height) as i32;
        let x = (r.rand_int(frame.area.width + 2) - 1) as i32;
        if r.rand_int(6) == 0 {
            loon::fill(frame, loon::Rect { x, y, r.rand_int(8) as i32, r.rand_int(3) as i32 }, style);
            continue;
        }
        var value: u8[>..] = [];
        for i in r.rand_int(6) + 1 { value.append(GLYPHS[r.rand_int(GLYPHS.len)]); }
        loon::text(frame, frame.area, x, y, value, style);
    }
    if r.rand_int(4) == 0 { loon::set_cursor(frame, r.rand_int(frame.area.width) as i32, r.rand_int(frame.area.height) as i32); }
    else if r.rand_int(3) == 0 { loon::hide_cursor(frame); }
}

fn random_sgr(r: rng&) -> loon::detail_sgr {
    let fg = random_color(r);
    let bg = random_color(r);
    let style = loon::Style { fg: fg, bg: bg, bold: r.rand_int(2) == 0, reverse: r.rand_int(2) == 0, .. };
    return loon::detail_sgr_of(style, loon::ColorProfile.TrueColor);
}

const PROFILES = [loon::ColorProfile.TrueColor, loon::ColorProfile.Ansi256, loon::ColorProfile.Ansi16, loon::ColorProfile.Monochrome];

// Frame sequences for every profile and viewport mode: a first full paint, partial updates, resizes and full
// repaints, with something else changing the terminal's rendition between frames.
fn sequences() {
    var r = rng { 20261212 };
    var total_new: i64 = 0;
    var total_old: i64 = 0;
    for profile in PROFILES {
        for mode_index in 3 {
            for trial in 40 {
                var pool: loon::Style[>..] = [];
                for i in 6 { pool.push(random_style(r, pool[..0])); }
                var model = Model { .. };
                var reference = Model { .. };
                model_begin(model, 40, 14);
                model_begin(reference, 40, 14);
                var display = loon::Frame { .. };
                var frame = loon::Frame { .. };
                var width = (r.rand_int(30) + 3) as i32;
                var height = (r.rand_int(10) + 1) as i32;
                assert(loon::begin(frame, width, height));
                var force = true;
                for step in 12 {
                    if step > 0 && r.rand_int(6) == 0 {
                        width = (r.rand_int(30) + 3) as i32;
                        height = (r.rand_int(10) + 1) as i32;
                        assert(loon::resize(frame, width, height));
                    }
                    if step > 0 && r.rand_int(8) == 0 { force = true; }
                    if r.rand_int(3) == 0 { assert(loon::begin(frame, width, height, random_style(r, pool))); }
                    random_paint(frame, r, pool, r.rand_int(12) + 1);
                    let mode = match mode_index { 0 => loon::ViewportMode.Fullscreen, 1 => loon::ViewportMode.Fixed, _ => loon::ViewportMode.Inline };
                    let area = if mode == loon::ViewportMode.Fixed { loon::Rect { 40 - width, 14 - height, width, height } }
                               else { loon::Rect { 0, 0, width, height } };
                    var bytes: u8[>..] = [];
                    var old:   u8[>..] = [];
                    assert(loon::encode_frame(display, frame, area, mode, bytes, force, profile));
                    reference_encode(display, frame, area, mode, old, force, profile);
                    assert(bytes.len <= old.len);
                    total_new += bytes.len;
                    total_old += old.len;
                    // Another writer may have left any rendition; the saved cursor holds the viewport origin.
                    model.sgr = random_sgr(r);
                    reference.sgr = model.sgr;
                    model.saved_x = 0; model.saved_y = 0; model.saved_sgr = loon::detail_sgr { .. };
                    reference.saved_x = 0; reference.saved_y = 0; reference.saved_sgr = loon::detail_sgr { .. };
                    if force && mode != loon::ViewportMode.Fullscreen {
                        // A full repaint outside the alternate screen covers only the viewport.
                        for i in model.cells.len { model.cells[i] = ModelCell { .. }; reference.cells[i] = ModelCell { .. }; }
                    }
                    assert(most_sgr_params(bytes) <= loon::SGR_MAX_PARAMS);
                    model_apply(model, bytes);
                    model_apply(reference, old);
                    assert(model_shows(model, frame, area, profile));
                    assert(same_model(model, reference));
                    assert(model.cursor == frame.cursor.visible || (!frame.cursor.visible && bytes.len == 0));
                    loon::detail_copy_frame(display, frame);
                    force = false;
                }
            }
        }
    }
    print("frame sequences: ", total_new, " bytes against ", total_old, " with a reset at every style");
}

// The most parameters any one SGR sequence in `bytes` carries.
fn most_sgr_params(bytes: const u8[:]) -> i32 {
    var most: i32 = 0;
    var i:    i64 = 0;
    while i + 1 < bytes.len {
        if bytes[i] == 27 && bytes[i + 1] == '[' {
            var j = i + 2;
            var count: i32 = 1;
            while j < bytes.len && ((bytes[j] >= '0' && bytes[j] <= '9') || bytes[j] == ';') {
                if bytes[j] == ';' { count += 1; }
                j += 1;
            }
            if j < bytes.len && bytes[j] == 'm' { most = max(most, count); }
            i = j;
        } else {
            i += 1;
        }
    }
    return most;
}

// Every transition between two renditions, applied after the first, leaves the second.
fn transitions() {
    var r = rng { 7 };
    for profile in PROFILES {
        for trial in 4000 {
            let pool: loon::Style[0] = [];
            let first = random_style(r, pool[..]);
            let second = random_style(r, pool[..]);
            let from = loon::detail_sgr_of(first, profile);
            let to = loon::detail_sgr_of(second, profile);
            var bytes: u8[>..] = [];
            loon::detail_sgr_transition(bytes, from, to);
            var full: u8[>..] = [];
            loon::detail_sgr_full(full, to);
            assert(bytes.len <= full.len);
            assert((bytes.len == 0) == (from == to));
            assert(most_sgr_params(bytes) <= loon::SGR_MAX_PARAMS && most_sgr_params(full) <= loon::SGR_MAX_PARAMS);
            var model = Model { .. };
            model_begin(model, 1, 1);
            model.sgr = from;
            model_apply(model, bytes);
            assert(model.sgr == to);
        }
    }
}

fn edges() {
    var bytes: u8[>..] = [];
    let orange: i32 = loon::SGR_RGB | 0xee5f2c;
    let bold_dim = loon::detail_sgr { attrs: 3, fg: orange, .. };
    let dim = loon::detail_sgr { attrs: 2, fg: orange, .. };
    // 22 clears bold and dim together, so dim is set again.
    loon::detail_sgr_transition(bytes, bold_dim, dim);
    assert(bytes == "\x1b[22;2m");
    bytes.clear();
    let blinks = loon::detail_sgr { attrs: 48, fg: orange, .. };
    loon::detail_sgr_transition(bytes, blinks, loon::detail_sgr { attrs: 32, fg: orange, .. });
    assert(bytes == "\x1b[25;6m");
    bytes.clear();
    // Without a long colour to keep, the reset is shorter.
    loon::detail_sgr_transition(bytes, loon::detail_sgr { attrs: 3, .. }, loon::detail_sgr { attrs: 2, .. });
    assert(bytes == "\x1b[0;2m");
    bytes.clear();
    // Underline colour has no portable off code: reset instead.
    loon::detail_sgr_transition(bytes, loon::detail_sgr { attrs: 8, ul: 1, .. }, loon::detail_sgr { attrs: 8, .. });
    assert(bytes == "\x1b[0;4m");
    bytes.clear();
    // A reset is shorter than turning several things off.
    loon::detail_sgr_transition(bytes, loon::detail_sgr { attrs: 1, fg: 1, bg: 2, .. }, loon::detail_sgr { .. });
    assert(bytes == "\x1b[0m");
    bytes.clear();
    // A gradient cell: only the foreground changes.
    let first = loon::Style { fg: loon::rgb(0xc62a4a), bg: loon::rgb(0x0b0b0c), .. };
    let second = loon::Style { fg: loon::rgb(0xee5f2c), bg: loon::rgb(0x0b0b0c), .. };
    let a = loon::detail_sgr_of(first, loon::ColorProfile.TrueColor);
    let b = loon::detail_sgr_of(second, loon::ColorProfile.TrueColor);
    loon::detail_sgr_transition(bytes, a, b);
    assert(bytes == "\x1b[38;2;238;95;44m");
    bytes.clear();
    // Every attribute and three true colours are 25 parameters: split before the colour that would pass 16.
    let everything = loon::detail_sgr { attrs: 511, fg: loon::SGR_RGB | 0x010203, bg: loon::SGR_RGB | 0x040506, ul: loon::SGR_RGB | 0x070809 };
    loon::detail_sgr_full(bytes, everything);
    assert(bytes == "\x1b[0;1;2;3;4;5;6;7;8;9;38;2;1;2;3m\x1b[48;2;4;5;6;58;2;7;8;9m");
    var model = Model { .. };
    model_begin(model, 1, 1);
    model_apply(model, bytes);
    assert(model.sgr == everything);
}

// Snapshots and inline log rows start from the default rendition and change it cell by cell.
fn snapshots() {
    var r = rng { 99 };
    for profile in PROFILES {
        for trial in 200 {
            var pool: loon::Style[>..] = [];
            for i in 4 { pool.push(random_style(r, pool[..0])); }
            var frame = loon::Frame { .. };
            assert(loon::begin(frame, (r.rand_int(20) + 1) as i32, (r.rand_int(6) + 1) as i32, random_style(r, pool)));
            random_paint(frame, r, pool, r.rand_int(10));
            var bytes: u8[>..] = [];
            loon::ansi_snapshot(frame, bytes, profile);
            var model = Model { crlf: true, .. };
            model_begin(model, frame.area.width, frame.area.height + 1);
            model.sgr = random_sgr(r);
            model_apply(model, bytes);
            assert(model_shows(model, frame, frame.area, profile));
            assert(model.sgr == loon::detail_sgr { .. });
        }
    }
}

fn main() {
    edges();
    snapshots();
    transitions();
    sequences();
    print("Escape output matches the model terminal in every profile and viewport");
}
