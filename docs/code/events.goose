import platform;
import loon from "nicodes/loon@v0.1.0";

fn main() {
    var decoder = loon_terminal::EventDecoder { .. };
    var payload: u8[>..] = [];
    let options = loon::TerminalOptions {
        size:  loon::TerminalSize { 20, 3 },
        input: loon::InputModes { mouse: loon::MouseMode.Drag, paste: true, focus: true, .. },
        .. };

    assert(loon_terminal::run<loon_test::Session>(options) { session =>
        // Plain keys, an arrow with Ctrl held, an SGR mouse press, a scroll, focus loss and a paste.
        assert(loon_test::send(session, "q\x1b[1;5C\x1b[<0;12;4M\x1b[<64;12;4M\x1b[O\x1b[200~hi there\x1b[201~"));
        loop {
            let event = loon_terminal::read_event(session, decoder, payload, 0);
            match event {
                Idle => { break; },
                Key key => { print("key    ", key.key.code, " scalar=", key.key.scalar, " ctrl=", key.key.modifiers.control); },
                Mouse mouse => { print("mouse  ", mouse.mouse.action, " ", mouse.mouse.button, " at ", mouse.mouse.x, ",", mouse.mouse.y); },
                Focus focus => { print("focus  ", focus.focused); },
                Paste => { print("paste  \"", payload[..], "\""); },
                _ => { print("other  ", event); },
            }
        }
        true
    });
}
