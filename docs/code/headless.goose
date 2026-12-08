import platform;
import loon from "nicodes/loon@v0.1.0";

fn main() {
    var decoder = loon_terminal::EventDecoder { .. };
    var payload: u8[>..] = [];
    var frame = loon::Frame { .. };
    var screen = loon::Frame { .. };
    let options = loon::TerminalOptions { size: loon::TerminalSize { 9, 2 }, .. };

    assert(loon_terminal::run<loon_test::Session>(options) { session =>
        assert(loon_test::send(session, "\x1b[B"));
        let down = loon_terminal::Key { loon_terminal::KeyCode.Down, .. };
        let expected: loon_terminal::Event = loon_terminal::Event.Key { down };
        let event = loon_terminal::read_event(session, decoder, payload, 0);
        assert(event == expected);

        assert(loon_terminal::draw(session, screen, frame) { view =>
            loon::text(view, view.area, 0, 0, "↓ Worker");
            loon::set_cursor(view, 2, 0);
        });
        loon_test::assert_frame_lines(screen, ["↓ Worker ", "         "]);
        loon_test::assert_cursor(screen, loon::Cursor { 2, 0, true });
        true
    });
}
