import loon from "..";
import os;

fn main() {
    var frame = loon::Frame { .. };
    var display = loon::Frame { .. };
    var changed: loon::Point[>..] = [];
    var state = loon::ListState { .. };
    let items = ["Eurasian loon", "Pacific loon", "Yellow-billed loon"];

    assert(loon::begin(frame, 24, 7));
    let body = loon::panel(frame, frame.area, " Loons ");
    var rows: loon::Rect[>..] = [];
    loon::split(body, loon::Axis.Vertical, [loon::flex(), loon::fixed(1)], rows);
    loon::list_move(state, items.len, 2);
    loon::list(frame, rows[0], items, state);
    loon::text(frame, rows[1], rows[1].x, rows[1].y, "2 of 3 selected", loon::Style { dim: true, .. });
    loon::present(display, frame, changed);

    var output: u8[>..] = [];
    loon::snapshot(display, output);
    write_stdout(output);
}
