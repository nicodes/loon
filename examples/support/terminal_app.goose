namespace loon_example_terminal;

import loon.terminal;
import os;

fn app<Session>(session: Session&) -> bool {
    var display = loon::Frame { .. };
    var frame = loon::Frame { .. };
    let choices = ["Deployment status", "Incident queue", "Release history"];
    var state = loon::ListState { selected: 0, .. };
    var keys: u8[>..] = [];
    var next_refresh = clock_ns();
    loop {
        if clock_ns() >= next_refresh {
            loon_terminal::refresh_size(session);
            next_refresh = clock_ns() + 500000000;
        }
        let drawn = loon_terminal::draw(session, display, frame) { view =>
            let body = loon::panel(view, view.area, " Operations ");
            loon::list(view, body, choices, state);
            if body.height > 4 {
                loon::text(view, body, body.x, body.y + body.height - 1, "j/k move · q quit", loon::Style { dim: true, .. });
            }
        };
        if !drawn { return false; }
        let status = loon_terminal::input(session, keys, 125);
        if status == loon::Input.Closed || status == loon::Input.Error { return false; }
        for key in keys {
            if key == 'q' || key == 3 { return true; }
            if key == 'j' { loon::list_move(state, choices.len, 1); }
            if key == 'k' { loon::list_move(state, choices.len, -1); }
        }
    }
}
