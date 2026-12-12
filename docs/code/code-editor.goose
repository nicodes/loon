import loon from "nicodes/loon@v0.5.0";
import os;

// Bold every `let` and dim `#` comments: a highlighter only sees the lines on screen.
fn highlight(editor: const loon::CodeEditor&, first: i64, end: i64, spans: loon::CodeSpan[>..]&) {
    for line in first..end {
        let content = loon::code_line(editor, line);
        let at = find(content, "let ");
        if at >= 0 { spans.push(loon::CodeSpan { line, at, at + 3, loon::StylePatch { bold: loon::Toggle.On, .. } }); }
        let hash = find(content, "#");
        if hash >= 0 { spans.push(loon::CodeSpan { line, hash, content.len, loon::StylePatch { dim: loon::Toggle.On, .. } }); }
    }
}

fn main() {
    var editor = loon::CodeEditor { .. };
    let options = loon::CodeEditorOptions { comment_prefix: "#", marks: true, scrollbar: false, .. };
    assert(loon::code_load(editor, "let a = 1\r\nlet b = [a, 2]\r\n\r\nlet c = \"日本\"\r\n"));
    var decoder = loon_terminal::EventDecoder { .. };
    var payload: u8[>..] = [];
    let terminal = loon::TerminalOptions { size: loon::TerminalSize { 30, 6 }, input: loon::InputModes { paste: true, .. }, .. };
    assert(loon_terminal::run<loon_test::Session>(terminal) { session =>
        // End of line 1, type " + 1", Ctrl+Z undoes the whole run, then Ctrl+/ comments the line out,
        // Down and End go to the closing bracket, and a paste adds a line.
        assert(loon_test::send(session, "\x1b[F + 1\x1a\x1f\x1b[B\x1b[F\x1b[D\x1b[200~\n# pasted\x1b[201~"));
        loop {
            let event = loon_terminal::read_event(session, decoder, payload, 0);
            if event == loon_terminal::Event.Idle { break; }
            loon::code_handle(editor, event, payload, options);
        }
        true
    });
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 30, 6));
    let first, end = loon::code_visible_lines(editor, frame.area, options);
    var spans: loon::CodeSpan[>..] = [];
    highlight(editor, first, end, spans);
    let marks = [loon::CodeMark { line: 4, glyph: "!", .. }];
    loon::code_draw(frame, frame.area, editor, options, spans, marks);
    var out: u8[>..] = [];
    loon::snapshot(frame, out);
    write_stdout(out);

    let caret = loon::code_caret(editor);
    let block_first, block_end, found = loon::code_block(editor, caret.line);
    var text: u8[>..] = [];
    loon::code_lines_text(editor, block_first, block_end, text, true);
    print("caret ", caret.line + 1, ":", caret.column + 1, ", revision ", editor.revision, ", block ", block_first + 1, "-", block_end);
    print(text);
    print("line endings kept: ", loon::code_line_ending(editor, 0) == "\r\n");
}
