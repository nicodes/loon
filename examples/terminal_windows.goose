import loon from "..";
import loon.windows;
import os;

fn app(session: loon_windows::Session&) -> bool {
    var display = loon::Frame { .. };
    var frame = loon::Frame { .. };
    let choices = ["Windows console geometry", "Unicode and incremental output", "Fullscreen, inline and fixed viewports"];
    var state = loon::ListState { selected: 0, .. };
    var keys: u8[>..] = [];
    loop {
        loon_windows::refresh_size(session);
        let drawn = loon_windows::draw(session, display, frame) { view =>
            let body = loon::panel(view, view.area, " Loon terminal ");
            loon::list(view, body, choices, state);
            if body.height > 4 {
                loon::text(view, body, body.x, body.y + body.height - 1, "j/k move · q quit", loon::Style { dim: true, .. });
            }
        };
        if !drawn { return false; }
        let status = loon_windows::input(session, keys, 125);
        if status == loon::Input.Error || status == loon::Input.Closed { return false; }
        for key in keys {
            if key == 'q' || key == 3 { return true; }
            if key == 'j' { loon::list_move(state, choices.len, 1); }
            if key == 'k' { loon::list_move(state, choices.len, -1); }
        }
    }
}

fn main() {
    if !loon_windows::run(loon::TerminalOptions { .. }, app) {
        write_stderr("Loon could not complete its Windows console session.\n");
        exit(1);
    }
}
