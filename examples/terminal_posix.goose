import loon from "..";
import loon.posix;
import os;
import std;

fn app(session: loon_posix::Session&) -> bool {
    var display = loon::Frame { .. };
    var frame = loon::Frame { .. };
    let choices = ["Fullscreen and fixed viewports", "Styled cells and incremental output", "Resize reports on supporting terminals"];
    var state = loon::ListState { selected: 0, .. };
    var keys: u8[>..] = [];
    var next_probe = clock_ns();
    loop {
        if clock_ns() >= next_probe {
            loon_posix::probe_size(session);
            next_probe = clock_ns() + 500000000;
        }
        let drawn = loon_posix::draw(session, display, frame) { view =>
            let body = loon::panel(view, view.area, " Loon terminal ");
            loon::list(view, body, choices, state);
            if body.height > 4 {
                loon::text(view, body, body.x, body.y + body.height - 1, "j/k move · q quit", loon::Style { dim: true, .. });
            }
        };
        if !drawn { return false; }
        let status = loon_posix::input(session, keys, 125);
        if status == loon::Input.Closed || status == loon::Input.Error { return false; }
        for key in keys {
            if key == 'q' || key == 3 { return true; }
            if key == 'j' { loon::list_move(state, choices.len, 1); }
            if key == 'k' { loon::list_move(state, choices.len, -1); }
        }
    }
}

fn main() {
    var options = loon::TerminalOptions { .. };
    if arg_count() == 3 {
        let values = args();
        let width, w = parse_int(values[1]);
        let height, h = parse_int(values[2]);
        if !w || !h || width < 1 || height < 1 || width > 4096 || height > 4096 {
            write_stderr("Expected a terminal width and height in cells.\n");
            exit(1);
        }
        options.size = loon::TerminalSize { width as i32, height as i32 };
    }
    if !loon_posix::run(options, app) {
        write_stderr("Loon could not complete its POSIX terminal session.\n");
        exit(1);
    }
}
