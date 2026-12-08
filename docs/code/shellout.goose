import platform.loon;
import loon from "nicodes/loon@v0.3.0";
import loon.terminal;
import std;

struct Model { status: i32 = -2 }

fn paint(model: const Model&, frame: loon::Frame&) {
    let area = loon::panel(frame, frame.area, " Shell out ");
    loon::text(frame, area, 0, 0, "s: run a shell command   q: quit");
    if model.status != -2 { loon::text(frame, area, 0, 2, str("The program exited with status ", model.status)); }
}

fn main() {
    var model = Model { .. };
    var decoder = loon_terminal::EventDecoder { .. };
    var display = loon::Frame { .. };
    var frame = loon::Frame { .. };
    var payload: u8[>..] = [];
    assert(loon_terminal::run() { session =>
        // This loop reads events itself so it can call run_process between frames.
        loop {
            assert(loon_terminal::draw(session, display, frame) { view => paint(model, view); });
            let event = loon_terminal::read_event(session, decoder, payload, 100);
            match event {
                Key pressed => {
                    let key = pressed.key;
                    if key.action == loon_terminal::KeyAction.Release { continue; }
                    if key.scalar == 'q' { break; }
                    if key.scalar == 's' {
                        // The terminal goes back to the child, then returns with a full repaint.
                        model.status = loon_terminal::run_process(session, "sh",
                            ["-c", "echo hello from the child; sleep 1"]);
                    }
                },
                Closed => { break; },
                Error => { break; },
                _ => {},
            }
        }
        true
    });
}
