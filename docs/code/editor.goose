import platform;
import loon from "nicodes/loon@v0.1.0";
import os;

fn main() {
    var editor = loon::Editor { .. };
    var decoder = loon_terminal::EventDecoder { .. };
    var payload: u8[>..] = [];
    let options = loon::TerminalOptions {
        size:  loon::TerminalSize { 24, 3 },
        input: loon::InputModes { paste: true, .. },
        .. };
    let editing = loon::EditorOptions { multiline: true, placeholder: "type here", .. };

    assert(loon_terminal::run<loon_test::Session>(options) { session =>
        // Type "héllo", move Left twice, insert X, paste "\nnew line", then press Backspace (0x7f).
        assert(loon_test::send(session, "héllo\x1b[D\x1b[DX\x1b[200~\nnew line\x1b[201~\x7f"));
        loop {
            let event = loon_terminal::read_event(session, decoder, payload, 0);
            if event == loon_terminal::Event.Idle { break; }
            // Paste text arrives in payload; editor_handle inserts it.
            loon::editor_handle(editor, event, payload[..], editing);
        }

        var frame = loon::Frame { .. };
        assert(loon::begin(frame, 24, 3));
        loon::editor_draw(frame, frame.area, editor, editing);
        var text: u8[>..] = [];
        loon::snapshot(frame, text);
        write_stdout(text);
        print("value: ", editor.value[..]);
        true
    });
}
