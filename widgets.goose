namespace loon;

import std;
import .frame;
import .layout;

struct ListState {
    selected: i64 = -1,
    offset:   i64 = 0,
}

fn border(frame: Frame&, area: Rect, style: Style = Style { .. }) {
    let clipped = intersect(frame.area, area);
    let right = detail_right(area) - 1;
    let bottom = detail_bottom(area) - 1;
    for row in clipped.height {
        let y = clipped.y + row;
        if y == area.y || y == bottom {
            for col in clipped.width {
                let x = clipped.x + col;
                var glyph = "─";
                if x == area.x { glyph = if y == area.y { "┌" } else { "└" }; }
                else if x == right { glyph = if y == area.y { "┐" } else { "┘" }; }
                detail_put(frame, detail_index(frame.area, x, y), glyph, 1, style);
            }
        } else {
            if contains(clipped, area.x, y) {
                detail_put(frame, detail_index(frame.area, area.x, y), "│", 1, style);
            }
            if right != area.x && right >= clipped.x && right < detail_right(clipped) {
                detail_put(frame, detail_index(frame.area, right as i32, y), "│", 1, style);
            }
        }
    }
}

fn panel(frame: Frame&, area: Rect, title: const u8[:] = "", style: Style = Style { .. }) -> Rect {
    fill(frame, area, style);
    border(frame, area, style);
    if area.width > 2 && area.height > 0 && area.x < MAX_COORDINATE {
        let title_area = Rect { area.x + 1, area.y, area.width - 2, 1 };
        text(frame, title_area, title_area.x, title_area.y, title, style);
    }
    return inset(area);
}

fn list_move(state: ListState&, count: i64, delta: i64) {
    if count <= 0 {
        state.selected = -1;
        state.offset = 0;
    } else if delta != 0 {
        let from = clamp(state.selected, -1, count - 1);
        if from < 0 {
            state.selected = if delta > 0 { min(delta - 1, count - 1) } else { 0 };
        } else {
            state.selected = from + clamp(delta, -from, count - 1 - from);
        }
    }
}

fn list(frame: Frame&, area: Rect, items: const u8[:][:], state: ListState&,
        normal: Style = Style { .. }, selected: Style = Style { reverse: true, .. }) {
    let rows = max(area.height, 0) as i64;
    if items.len == 0 {
        state.selected = -1;
    } else {
        state.selected = clamp(state.selected, -1, items.len - 1);
    }
    state.offset = clamp(state.offset, 0, max(0, items.len - rows));
    if rows > 0 && state.selected >= 0 {
        if state.selected < state.offset { state.offset = state.selected; }
        if state.selected - state.offset >= rows { state.offset = state.selected - rows + 1; }
    }
    fill(frame, area, normal);
    let clipped = intersect(frame.area, area);
    if clipped.width == 0 { return; }
    for row in clipped.height {
        let y = clipped.y + row;
        let index = state.offset + ((y as i64) - area.y);
        if index >= items.len { break; }
        let style = if index == state.selected { selected } else { normal };
        let line = Rect { area.x, y, area.width, 1 };
        if index == state.selected { fill(frame, line, style); }
        text(frame, line, area.x, y, items[index], style);
    }
}
