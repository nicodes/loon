namespace loon;

import std;
import .frame;
import .layout;
import .style;

struct HistoryRow { index: i64, width: i32 }

root struct Scrollback {
    rows:   HistoryRow[>..] = [],
    cells:  Cell[>..]       = [],
    glyphs: u8[>..]         = [],
}

fn clear_scrollback(history: Scrollback&) {
    history.rows.clear();
    history.cells.clear();
    history.glyphs.clear();
}

fn detail_record_rows(history: Scrollback&, frame: const Frame&, count: i32) {
    for y in count {
        history.rows.push(HistoryRow { history.cells.len, frame.area.width });
        for x in frame.area.width {
            var cell = frame.cells[detail_index(frame.area, x, y)];
            if cell.length != 0 {
                let offset = history.glyphs.len;
                history.glyphs.append(frame.glyphs[cell.offset..cell.offset + cell.length]);
                cell.offset = offset;
            }
            history.cells.push(cell);
        }
    }
}

fn history_cell(history: const Scrollback&, x: i32, y: i64) -> Cell, bool {
    if y < 0 || y >= history.rows.len || x < 0 || x >= history.rows[y].width { return Cell { .. }, false; }
    return history.cells[history.rows[y].index + x], true;
}

fn snapshot_scrollback(history: const Scrollback&, out: u8[>..]&) {
    out.clear();
    for row in history.rows {
        for x in row.width {
            let cell = history.cells[row.index + x];
            if cell.width == 0 { continue; }
            if cell.length == 0 { out.push(' '); }
            else { out.append(history.glyphs[cell.offset..cell.offset + cell.length]); }
        }
        out.push('\n');
    }
}

fn scroll_up(frame: Frame&, count: i32, history: Scrollback&) {
    let lines = clamp(count, 0, frame.area.height);
    if lines == 0 { return; }
    detail_record_rows(history, frame, lines);
    var next = Frame { .. };
    assert(begin(next, frame.area.width, frame.area.height));
    blit(next, frame, Rect { 0, lines, frame.area.width, frame.area.height - lines }, Point { 0, 0 });
    next.cursor = frame.cursor;
    detail_copy_frame(frame, next);
}

fn snapshot(frame: const Frame&, area: Rect, out: u8[>..]&) {
    let clip = intersect(frame.area, area);
    if clip == frame.area { snapshot(frame, out); return; }
    var region = Frame { .. };
    assert(begin(region, clip.width, clip.height));
    blit(region, frame, clip, Point { 0, 0 });
    snapshot(region, out);
}

// Draw arbitrary monospaced art. Each line is clipped as a separate line of text.
fn sprite(frame: Frame&, area: Rect, art: const u8[:], style: Style = Style { .. }) {
    var at = 0;
    var y = area.y as i64;
    let clip = intersect(frame.area, area);
    while at < art.len && y < detail_bottom(clip) {
        var end = at;
        while end < art.len && art[end] != '\n' { end += 1; }
        if y >= clip.y { text(frame, clip, area.x, y as i32, art[at..end], style); }
        if end == art.len { break; }
        at = end + 1;
        y += 1;
    }
}

fn loon_logo(frame: Frame&, area: Rect, style: Style = Style { bold: true, .. }) {
    sprite(frame, area, "╻  ┏━┓┏━┓┏┓╻\n┃  ┃ ┃┃ ┃┃┗┫\n┗━╸┗━┛┗━┛╹ ╹", style);
}

fn loon_mascot(frame: Frame&, area: Rect, style: Style = Style { .. }) {
    sprite(frame, area, "      ◉══╸\n   ╭──╯\n╭──╯ ░░╮\n╰━━━━━━╯", style);
}
