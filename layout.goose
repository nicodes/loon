namespace loon;

import std;

const MAX_COORDINATE = 2147483647;

struct Rect {
    x:      i32 = 0,
    y:      i32 = 0,
    width:  i32 = 0,
    height: i32 = 0,
}

enum Axis { Horizontal, Vertical }

struct Track {
    size:     u16,
    flexible: bool,
}

fn fixed(cells: u16) -> Track { Track { cells, false } }
fn flex(weight: u16 = 1) -> Track { Track { weight, true } }

fn detail_right(area: Rect) -> i64 { (area.x as i64) + max(area.width, 0) }
fn detail_bottom(area: Rect) -> i64 { (area.y as i64) + max(area.height, 0) }

fn contains(area: Rect, x: i32, y: i32) -> bool {
    x >= area.x && y >= area.y && x < detail_right(area) && y < detail_bottom(area)
}

fn intersect(a: Rect, b: Rect) -> Rect {
    let x = max(a.x, b.x);
    let y = max(a.y, b.y);
    let right = min(detail_right(a), detail_right(b));
    let bottom = min(detail_bottom(a), detail_bottom(b));
    return Rect { x, y, max(0, right - x) as i32, max(0, bottom - y) as i32 };
}

fn inset(area: Rect, horizontal: i32 = 1, vertical: i32 = 1) -> Rect {
    let width = max(area.width, 0);
    let height = max(area.height, 0);
    let dx = min(max(horizontal, 0), width);
    let dy = min(max(vertical, 0), height);
    let x = min(MAX_COORDINATE, (area.x as i64) + dx) as i32;
    let y = min(MAX_COORDINATE, (area.y as i64) + dy) as i32;
    return Rect { x, y, max(0, width - dx - dx), max(0, height - dy - dy) };
}

// Fixed tracks claim space in order. Flexible tracks divide the remainder,
// carrying fractional cells forward so the last track uses the last cell.
fn split(area: Rect, axis: Axis, tracks: const Track[:], out: Rect[>..]&) {
    out.clear();
    let horizontal = axis == Axis.Horizontal;
    let origin = (if horizontal { area.x } else { area.y }) as i64;
    let length = max(0, (if horizontal { area.width } else { area.height }) as i64);
    var fixed_left = min(length, (MAX_COORDINATE) - origin + 1);
    let total = fixed_left;
    var weight = 0;
    for track in tracks {
        if track.flexible { weight += track.size; }
        else { fixed_left -= min(fixed_left, track.size); }
    }
    let flexible_space = fixed_left;
    fixed_left = total - flexible_space;
    var position = origin;
    var carry = 0;
    for track in tracks {
        var cells = 0;
        if !track.flexible {
            cells = min(track.size as i64, fixed_left);
            fixed_left -= cells;
        } else if weight > 0 {
            let share = flexible_space * track.size + carry;
            cells = share / weight;
            carry = share % weight;
        }
        let at = min(position, MAX_COORDINATE) as i32;
        let size = cells as i32;
        if horizontal { out.push(Rect { at, area.y, size, max(area.height, 0) }); }
        else { out.push(Rect { area.x, at, max(area.width, 0), size }); }
        position += cells;
    }
}
