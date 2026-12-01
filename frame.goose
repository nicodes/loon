namespace loon;

import std;
import .layout;
import .text;

const MAX_FRAME_CELLS = 1048576;
const MAX_FRAME_DIMENSION = 4096;

enum Color {
    Default,
    Indexed { index: u8 },
    Rgb { red: u8, green: u8, blue: u8 },
}

struct Style {
    fg:        Color = Color.Default,
    bg:        Color = Color.Default,
    bold:      bool  = false,
    dim:       bool  = false,
    italic:    bool  = false,
    underline: bool  = false,
    reverse:   bool  = false,
}

struct Cursor {
    x:       i32  = 0,
    y:       i32  = 0,
    visible: bool = false,
}

struct Cell {
    style:  Style = Style { .. },
    width:  i32   = 1,
    offset: i64   = 0,
    length: i64   = 0,
}

root struct Frame {
    area:   Rect      = Rect { .. },
    cursor: Cursor    = Cursor { .. },
    cells:  Cell[>..] = [],
    glyphs: u8[>..]   = [],
}

struct Point { x: i32, y: i32 }

struct Damage {
    full:           bool,
    cursor_changed: bool,
}

fn begin(frame: Frame&, width: i32, height: i32, style: Style = Style { .. }) -> bool {
    let count = (width as i64) * height;
    if width < 0 || height < 0 || width > MAX_FRAME_DIMENSION || height > MAX_FRAME_DIMENSION
        || count > MAX_FRAME_CELLS { return false; }

    frame.area = Rect { 0, 0, width, height };
    frame.cursor = Cursor { .. };
    frame.glyphs.clear();
    frame.cells.clear();
    let blank = Cell { style: style, .. };
    for i in count { frame.cells.push(blank); }
    return true;
}

fn set_cursor(frame: Frame&, x: i32, y: i32) {
    frame.cursor = if contains(frame.area, x, y) { Cursor { x, y, true } } else { Cursor { .. } };
}

fn hide_cursor(frame: Frame&) { frame.cursor = Cursor { .. }; }

fn detail_index(area: Rect, x: i32, y: i32) -> i64 { (y as i64) * area.width + x }

fn cell_at(frame: const Frame&, x: i32, y: i32) -> Cell, bool {
    if !contains(frame.area, x, y) { return Cell { .. }, false; }
    return frame.cells[detail_index(frame.area, x, y)], true;
}

fn glyph_at(frame: const Frame&, x: i32, y: i32) -> const u8[:] {
    let cell, found = cell_at(frame, x, y);
    if !found || cell.width == 0 { return ""; }
    if cell.length == 0 { return " "; }
    return frame.glyphs[cell.offset..cell.offset + cell.length];
}

fn detail_erase(frame: Frame&, index: i64) {
    // Overwriting either half of a wide glyph clears its other half too.
    let cell = frame.cells[index];
    if cell.width == 0 {
        frame.cells[index - 1] = Cell { style: cell.style, .. };
    } else if cell.width == 2 {
        frame.cells[index + 1] = Cell { style: cell.style, .. };
    }
    frame.cells[index] = Cell { style: cell.style, .. };
}

fn detail_put(frame: Frame&, index: i64, glyph: const u8[:], width: i32, style: Style) {
    detail_erase(frame, index);
    if width == 2 {
        detail_erase(frame, index + 1);
        frame.cells[index + 1] = Cell { style: style, width: 0, .. };
    }
    let offset = frame.glyphs.len;
    frame.glyphs.append(glyph);
    frame.cells[index] = Cell { style, width, offset, glyph.len };
}

fn fill(frame: Frame&, area: Rect, style: Style) {
    let clip = intersect(frame.area, area);
    for row in clip.height {
        let start = detail_index(frame.area, clip.x, clip.y + row);
        for col in clip.width {
            let index = start + col;
            detail_erase(frame, index);
            frame.cells[index] = Cell { style: style, .. };
        }
    }
}

fn text(frame: Frame&, clip: Rect, x: i32, y: i32, value: const u8[:], style: Style = Style { .. }) {
    let area = intersect(frame.area, clip);
    if area.width == 0 || y < area.y || y >= detail_bottom(area) { return; }
    let right = detail_right(area);
    var column = x as i64;
    var offset = 0;
    while offset < value.len && column < right {
        let glyph = detail_grapheme(value, offset);
        if column >= area.x && column + glyph.width <= right {
            let bytes = if glyph.replace { "�" } else { value[offset..glyph.end] };
            detail_put(frame, detail_index(frame.area, column as i32, y), bytes, glyph.width, style);
        }
        column += glyph.width;
        offset = glyph.end;
    }
}

fn snapshot(frame: const Frame&, out: u8[>..]&) {
    out.clear();
    for row in frame.area.height {
        for col in frame.area.width {
            out.append(glyph_at(frame, col, row));
        }
        out.push(10);
    }
}

fn detail_same_cell(before: const Frame&, after: const Frame&, index: i64) -> bool {
    let a = before.cells[index];
    let b = after.cells[index];
    if a.style != b.style || a.width != b.width { return false; }
    // A space written as text and an untouched blank have the same appearance.
    let left = if a.length == 0 { " " } else { before.glyphs[a.offset..a.offset + a.length] };
    let right = if b.length == 0 { " " } else { after.glyphs[b.offset..b.offset + b.length] };
    return left == right;
}

fn diff(before: const Frame&, after: const Frame&, changed: Point[>..]&) -> Damage {
    changed.clear();
    let full = before.area != after.area;
    for row in after.area.height {
        for col in after.area.width {
            if full || !detail_same_cell(before, after, detail_index(after.area, col, row)) {
                changed.push(Point { col, row });
            }
        }
    }
    return Damage { full, before.cursor != after.cursor };
}

// Present to an in-memory display. Changes use the new frame's coordinates.
fn present(display: Frame&, frame: const Frame&, changed: Point[>..]&) -> Damage {
    let damage = diff(display, frame, changed);
    if damage.full || changed.len != 0 {
        display.area = frame.area;
        display.cells.clear();
        display.cells.append(frame.cells);
        display.glyphs.clear();
        display.glyphs.append(frame.glyphs);
    }
    display.cursor = frame.cursor;
    return damage;
}
