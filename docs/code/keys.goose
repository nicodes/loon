import platform;
import loon from "nicodes/loon@v0.1.0";
import os;

fn main() {
    // A test session feeds bytes as if a terminal that reports key releases had sent them.
    var decoder = loon_terminal::EventDecoder { .. };
    var tracker = loon_terminal::KeyTracker { .. };
    var payload: u8[>..] = [];
    let options = loon::TerminalOptions {
        size:  loon::TerminalSize { 20, 3 },
        input: loon::InputModes { all_keys: true, .. },
        .. };

    assert(loon_terminal::run<loon_test::Session>(options) { session =>
        // The terminal answered the kitty query with flags 27, so releases are real from the first key.
        var caps = loon_terminal::TerminalCapabilities { probed: true, keyboard: loon_terminal::KeyboardProtocol.Kitty, .. };
        loon_terminal::tracker_configure(tracker, caps, options.input);

        let w = loon_terminal::char_id('w');
        // CSI u: key 119 is "w", ";1:1" is a press, ";1:2" a repeat, ";1:3" a release.
        assert(loon_test::send(session, "\x1b[119;1:1u"));
        loon_terminal::tracker_event(tracker, loon_terminal::read_event(session, decoder, payload, 0));
        print("after press:   down=", loon_terminal::key_down(tracker, w), " pressed=", loon_terminal::key_pressed(tracker, w));
        loon_terminal::tracker_end_frame(tracker);

        assert(loon_test::send(session, "\x1b[119;1:2u"));
        loon_terminal::tracker_event(tracker, loon_terminal::read_event(session, decoder, payload, 0));
        print("after repeat:  down=", loon_terminal::key_down(tracker, w), " events=", loon_terminal::key_events(tracker, w));
        loon_terminal::tracker_end_frame(tracker);

        assert(loon_test::send(session, "\x1b[119;1:3u"));
        loon_terminal::tracker_event(tracker, loon_terminal::read_event(session, decoder, payload, 0));
        print("after release: down=", loon_terminal::key_down(tracker, w), " released=", loon_terminal::key_released(tracker, w));
        print("real releases: ", loon_terminal::tracker_real_releases(tracker));
        true
    });
}
