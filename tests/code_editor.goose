import loon from "..";
import os;
import std;

fn key(code: loon_terminal::KeyCode, scalar: i64 = 0, shift: bool = false, control: bool = false,
       alt: bool = false) -> loon_terminal::Event {
    let modifiers = loon_terminal::Modifiers { shift: shift, control: control, alt: alt, .. };
    return loon_terminal::Event.Key { loon_terminal::Key { code: code, scalar: scalar, modifiers: modifiers, .. } };
}

fn typed(scalar: i64) -> loon_terminal::Event { return key(loon_terminal::KeyCode.Character, scalar); }

fn ctrl(scalar: i64, shift: bool = false) -> loon_terminal::Event {
    return key(loon_terminal::KeyCode.Character, scalar, shift, true);
}

fn mouse(x: i32, y: i32, action: loon_terminal::MouseAction,
         button: loon_terminal::MouseButton = loon_terminal::MouseButton.Left, shift: bool = false) -> loon_terminal::Event {
    return loon_terminal::Event.Mouse { loon_terminal::Mouse { x, y, action, button, loon_terminal::Modifiers { shift: shift, .. } } };
}

fn type_text(editor: loon::CodeEditor&, text: const u8[:], options: loon::CodeEditorOptions = loon::CodeEditorOptions { .. }) {
    each_utf8(text) { assert(loon::code_handle(editor, typed(it), "", options) == loon::CodeAction.Edited); };
}

// Like loon_test::assert_frame_lines, printing the frame when it differs.
fn frame_lines(frame: const loon::Frame&, expected: const u8[:][:]) {
    var out: u8[>..] = [];
    loon::snapshot(frame, out);
    var wanted: u8[>..] = [];
    for line in expected { wanted.append(line); wanted.push('\n'); }
    if out != wanted { print("frame:\n", out, "expected:\n", wanted); }
    assert(out == wanted);
}

fn at(line: i64, column: i64) -> loon::CodePosition { return loon::CodePosition { line, column }; }

fn text_of(editor: const loon::CodeEditor&) -> u8[>..] {
    var out: u8[>..] = [];
    loon::code_text(editor, out);
    return out;
}

const SAMPLES: (const u8[:])[12] = ["", "one", "one\n", "a\nb\nc", "a\r\nb\r\n", "mixed\r\nlf\nend", "\n\n", "\r\n", "tab\there\n",
                                      "bad \xff\xfe bytes\n", "lone\rcr\n", "界\xcc\x81e\xcc\x81\n"];

fn round_trips() {
    var editor = loon::CodeEditor { .. };
    assert(loon::code_line_count(editor) == 1 && loon::code_line(editor, 0) == "");
    for sample in SAMPLES {
        assert(loon::code_load(editor, sample));
        assert(text_of(editor) == sample);
    }
    assert(loon::code_load(editor, "mixed\r\nlf\nend"));
    assert(loon::code_line_count(editor) == 3);
    assert(loon::code_line(editor, 0) == "mixed" && loon::code_line_ending(editor, 0) == "\r\n");
    assert(loon::code_line(editor, 1) == "lf" && loon::code_line_ending(editor, 1) == "\n");
    assert(loon::code_line(editor, 2) == "end" && loon::code_line_ending(editor, 2) == "");
    assert(editor.crlf);
    // New breaks follow the first line's ending; the edited text keeps every other ending.
    loon::code_set_caret(editor, at(1, 2));
    assert(loon::code_insert(editor, "\nX"));
    assert(text_of(editor) == "mixed\r\nlf\r\nX\nend");
    assert(loon::code_undo(editor));
    assert(text_of(editor) == "mixed\r\nlf\nend");
    // Pasted CRLF, LF and CR all become the document's break.
    assert(loon::code_load(editor, "x\n"));
    loon::code_set_caret(editor, at(0, 1));
    assert(loon::code_handle(editor, loon_terminal::Event.Paste, "1\r\n2\r3\n4") == loon::CodeAction.Edited);
    assert(text_of(editor) == "x1\n2\n3\n4\n");
    // Control characters other than tab are dropped from typed and pasted text.
    assert(loon::code_insert(editor, "\x1b[31m\t\x07ok\xc2\x85"));
    assert(loon::code_line(editor, 3) == "4[31m\tok");
    // The size limit refuses a load or an insert that does not fit.
    let small = loon::CodeEditorOptions { max_bytes: 8, .. };
    assert(!loon::code_load(editor, "123456789", small));
    assert(loon::code_load(editor, "1234567", small));
    assert(loon::code_insert(editor, "8", small));
    assert(!loon::code_insert(editor, "9", small));
    assert(text_of(editor) == "81234567");
}

fn graphemes() {
    var editor = loon::CodeEditor { .. };
    // A letter and a combining mark are one cluster: one Left, one Backspace.
    type_text(editor, "ae\xcc\x81");
    assert(loon::code_line(editor, 0) == "ae\xcc\x81" && editor.caret.column == 4);
    assert(loon::code_handle(editor, key(loon_terminal::KeyCode.Left)) == loon::CodeAction.Handled);
    assert(editor.caret.column == 1);
    assert(loon::code_handle(editor, key(loon_terminal::KeyCode.Right)) == loon::CodeAction.Handled);
    assert(loon::code_handle(editor, key(loon_terminal::KeyCode.Backspace)) == loon::CodeAction.Edited);
    assert(loon::code_line(editor, 0) == "a");
    // Emoji sequences, flags and wide CJK glyphs.
    let family = "👨‍👩‍👧";
    let flag = "🇳🇱";
    assert(loon::code_load(editor, str("x", family, flag, "界y")));
    loon::code_move(editor, loon::CodeMotion.LineEnd);
    let ends = [str("x", family, flag, "界").len, str("x", family, flag).len, str("x", family).len, 1, 0];
    for end in ends {
        loon::code_move(editor, loon::CodeMotion.Left);
        assert(editor.caret.column == end);
    }
    assert(loon::code_display_column(editor, at(0, str("x", family, flag, "界").len)) == 7);
    // Tabs expand to the next stop.
    assert(loon::code_load(editor, "\tx\n12\tz"));
    assert(loon::code_display_column(editor, at(0, 1)) == 4);
    assert(loon::code_display_column(editor, at(1, 3), 4) == 4);
    assert(loon::code_display_column(editor, at(1, 3), 8) == 8);
    // Clamping lands on a cluster boundary.
    assert(loon::code_load(editor, "e\xcc\x81x"));
    assert(loon::code_clamp(editor, at(0, 2)) == at(0, 0));
    assert(loon::code_clamp(editor, at(0, 3)) == at(0, 3));
    assert(loon::code_clamp(editor, at(9, 99)) == at(0, 4));
}

fn motion() {
    var editor = loon::CodeEditor { .. };
    assert(loon::code_load(editor, "    let value = call(arg);\nnext_line\n界界ab\n\tz"));
    // Smart Home goes to the first non-blank, then to the line start, and back.
    loon::code_move(editor, loon::CodeMotion.LineEnd);
    loon::code_move(editor, loon::CodeMotion.LineStart);
    assert(editor.caret == at(0, 4));
    loon::code_move(editor, loon::CodeMotion.LineStart);
    assert(editor.caret == at(0, 0));
    loon::code_move(editor, loon::CodeMotion.LineStart);
    assert(editor.caret == at(0, 4));
    // Words: identifiers, punctuation runs and spaces.
    var stops: i64[>..] = [];
    for i in 6 { loon::code_move(editor, loon::CodeMotion.WordRight); stops.push(editor.caret.column); }
    assert(stops == [7, 13, 15, 20, 21, 24]);
    loon::code_move(editor, loon::CodeMotion.WordRight);
    loon::code_move(editor, loon::CodeMotion.WordRight);
    assert(editor.caret == at(1, 0));
    loon::code_move(editor, loon::CodeMotion.WordLeft);
    assert(editor.caret == at(0, 26));
    loon::code_move(editor, loon::CodeMotion.WordLeft);
    assert(editor.caret == at(0, 24));
    // Ctrl+Left and Ctrl+Right through the key handler, with Shift to select.
    assert(loon::code_handle(editor, key(loon_terminal::KeyCode.Left, 0, true, true)) == loon::CodeAction.Handled);
    assert(editor.caret == at(0, 21) && editor.anchor == at(0, 24));
    var selected: u8[>..] = [];
    assert(loon::code_selected_text(editor, selected) && selected == "arg");
    // Left without Shift collapses the selection to its start.
    loon::code_move(editor, loon::CodeMotion.Left);
    assert(editor.caret == at(0, 21) && !loon::code_has_selection(editor));
    // Up and Down keep the display column across wide glyphs and tabs.
    loon::code_set_caret(editor, at(1, 4));
    loon::code_move(editor, loon::CodeMotion.Down);
    assert(editor.caret == at(2, 6));
    loon::code_move(editor, loon::CodeMotion.Down);
    assert(editor.caret == at(3, 1));
    loon::code_move(editor, loon::CodeMotion.Up);
    assert(editor.caret == at(2, 6));
    loon::code_move(editor, loon::CodeMotion.Up);
    assert(editor.caret == at(1, 4));
    loon::code_move(editor, loon::CodeMotion.Up, true);
    assert(editor.caret == at(0, 4) && editor.anchor == at(1, 4));
    loon::code_move(editor, loon::CodeMotion.Up);
    assert(editor.caret == at(0, 0));
    loon::code_move(editor, loon::CodeMotion.DocumentEnd, true);
    assert(editor.caret == at(3, 2) && editor.anchor == at(0, 0));
    assert(loon::code_handle(editor, key(loon_terminal::KeyCode.Home, 0, false, true)) == loon::CodeAction.Handled);
    assert(editor.caret == at(0, 0) && !loon::code_has_selection(editor));
    // Right and Left cross line breaks.
    loon::code_set_caret(editor, at(1, 9));
    loon::code_move(editor, loon::CodeMotion.Right);
    assert(editor.caret == at(2, 0));
    loon::code_move(editor, loon::CodeMotion.Left);
    assert(editor.caret == at(1, 9));
    // Page motions move by the view height less one and scroll with the caret.
    var lines: u8[>..] = [];
    for i in 100 { format(lines, "line ", i, "\n"); }
    assert(loon::code_load(editor, lines));
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 20, 10));
    loon::code_draw(frame, frame.area, editor);
    assert(loon::code_handle(editor, key(loon_terminal::KeyCode.PageDown)) == loon::CodeAction.Handled);
    assert(editor.caret.line == 9 && editor.scroll_line == 9);
    loon::code_move(editor, loon::CodeMotion.PageDown, true);
    assert(editor.caret.line == 18 && editor.anchor.line == 9);
    loon::code_move(editor, loon::CodeMotion.PageUp);
    assert(editor.caret.line == 9);
}

fn clipboard() {
    var editor = loon::CodeEditor { .. };
    assert(loon::code_load(editor, "alpha beta\ngamma\n"));
    // With nothing selected, copy and cut take the whole line.
    assert(loon::code_handle(editor, ctrl('c')) == loon::CodeAction.Copied);
    assert(loon::code_clipboard(editor) == "alpha beta\n");
    loon::code_set_caret(editor, at(1, 2));
    assert(loon::code_handle(editor, ctrl('x')) == loon::CodeAction.Copied);
    assert(loon::code_clipboard(editor) == "gamma\n" && text_of(editor) == "alpha beta\n");
    assert(editor.caret == at(1, 0));
    // Paste the internal clipboard.
    assert(loon::code_handle(editor, ctrl('v')) == loon::CodeAction.Edited);
    assert(text_of(editor) == "alpha beta\ngamma\n");
    // Copy and cut a selection; paste replaces a selection.
    loon::code_select(editor, at(0, 6), at(0, 10));
    assert(loon::code_copy(editor) && loon::code_clipboard(editor) == "beta");
    assert(loon::code_cut(editor));
    assert(text_of(editor) == "alpha \ngamma\n" && editor.caret == at(0, 6));
    loon::code_select(editor, at(0, 0), at(1, 5));
    assert(loon::code_paste(editor, "one\ntwo"));
    assert(text_of(editor) == "one\ntwo\n" && editor.caret == at(1, 3));
    // One undo restores the replaced selection.
    assert(loon::code_undo(editor));
    assert(text_of(editor) == "alpha \ngamma\n");
    assert(editor.anchor == at(0, 0) && editor.caret == at(1, 5));
    // Text out with LF only.
    assert(loon::code_load(editor, "a\r\nb\r\nc"));
    loon::code_select_all(editor);
    var out: u8[>..] = [];
    assert(loon::code_selected_text(editor, out) && out == "a\r\nb\r\nc");
    assert(loon::code_selected_text(editor, out, true) && out == "a\nb\nc");
    loon::code_lines_text(editor, 1, 3, out, true);
    assert(out == "b\nc");
}

fn history() {
    var editor = loon::CodeEditor { .. };
    assert(loon::code_load(editor, ""));
    assert(!loon::code_modified(editor));
    let revision = editor.revision;
    type_text(editor, "hello");
    assert(editor.revision > revision && loon::code_modified(editor));
    assert(loon::code_handle(editor, key(loon_terminal::KeyCode.Enter)) == loon::CodeAction.Edited);
    type_text(editor, "world");
    assert(text_of(editor) == "hello\nworld");
    // Typing runs undo as one step each, and the line break is its own step.
    assert(loon::code_handle(editor, ctrl('z')) == loon::CodeAction.Edited);
    assert(text_of(editor) == "hello\n" && editor.caret == at(1, 0));
    assert(loon::code_undo(editor) && text_of(editor) == "hello");
    assert(loon::code_undo(editor) && text_of(editor) == "");
    assert(!loon::code_undo(editor) && !loon::code_modified(editor));
    assert(loon::code_handle(editor, ctrl('y')) == loon::CodeAction.Edited && text_of(editor) == "hello");
    assert(loon::code_handle(editor, ctrl('z', true)) == loon::CodeAction.Edited);
    assert(loon::code_redo(editor));
    assert(text_of(editor) == "hello\nworld" && !loon::code_redo(editor));
    // Moving the caret ends a typing run.
    loon::code_move(editor, loon::CodeMotion.LineStart);
    type_text(editor, "> ");
    loon::code_move(editor, loon::CodeMotion.LineEnd);
    type_text(editor, "!");
    assert(text_of(editor) == "hello\n> world!");
    assert(loon::code_undo(editor) && text_of(editor) == "hello\n> world");
    assert(loon::code_undo(editor) && text_of(editor) == "hello\nworld");
    // A run of Backspace and a run of Delete each undo as one step.
    loon::code_move(editor, loon::CodeMotion.LineEnd);
    for i in 3 { assert(loon::code_handle(editor, key(loon_terminal::KeyCode.Backspace)) == loon::CodeAction.Edited); }
    assert(text_of(editor) == "hello\nwo");
    loon::code_set_caret(editor, at(0, 0));
    for i in 2 { assert(loon::code_handle(editor, key(loon_terminal::KeyCode.Delete)) == loon::CodeAction.Edited); }
    assert(text_of(editor) == "llo\nwo");
    assert(loon::code_undo(editor) && text_of(editor) == "hello\nwo");
    assert(loon::code_undo(editor) && text_of(editor) == "hello\nworld" && editor.caret == at(1, 5));
    // A new edit drops the redo tail.
    type_text(editor, "?");
    assert(!loon::code_redo(editor));
    // Saving, then undoing back to the saved text, reads as unmodified.
    loon::code_mark_saved(editor);
    type_text(editor, "x");
    assert(loon::code_modified(editor));
    assert(loon::code_undo(editor) && !loon::code_modified(editor));
    assert(loon::code_redo(editor) && loon::code_modified(editor));
    // The history is bounded: older steps drop first.
    let bounded = loon::CodeEditorOptions { undo_steps: 4, .. };
    assert(loon::code_load(editor, ""));
    for i in 10 {
        assert(loon::code_insert(editor, str(i), bounded));
        loon::code_move(editor, loon::CodeMotion.Left);
        loon::code_move(editor, loon::CodeMotion.Right);
    }
    var undone = 0;
    while loon::code_undo(editor) { undone += 1; }
    assert(undone >= 3 && undone <= 4);
    assert(text_of(editor) == "0123456789"[..10 - undone]);
    while loon::code_redo(editor) {}
    assert(text_of(editor) == "0123456789");
    // The byte bound drops old steps too, but never the newest one.
    let tight = loon::CodeEditorOptions { undo_bytes: 16, .. };
    assert(loon::code_load(editor, ""));
    assert(loon::code_insert(editor, "0123456789abcdef0123", tight));
    assert(loon::code_insert(editor, "x", tight));
    assert(loon::code_undo(editor) && !loon::code_undo(editor));
    // Replacing everything is one step.
    assert(loon::code_load(editor, "old\ntext"));
    loon::code_set_caret(editor, at(1, 2));
    assert(loon::code_replace_all(editor, "brand\r\nnew"));
    assert(text_of(editor) == "brand\r\nnew" && editor.caret == at(1, 2));
    assert(loon::code_undo(editor) && text_of(editor) == "old\ntext");
}

fn read_only() {
    var editor = loon::CodeEditor { .. };
    assert(loon::code_load(editor, "fixed\ntext"));
    editor.read_only = true;
    let revision = editor.revision;
    assert(loon::code_handle(editor, typed('x')) == loon::CodeAction.Ignored);
    assert(loon::code_handle(editor, key(loon_terminal::KeyCode.Backspace)) == loon::CodeAction.Ignored);
    assert(loon::code_handle(editor, loon_terminal::Event.Paste, "x") == loon::CodeAction.Ignored);
    assert(loon::code_handle(editor, ctrl('x')) == loon::CodeAction.Ignored);
    assert(!loon::code_insert(editor, "x") && !loon::code_indent(editor) && !loon::code_toggle_comment(editor, "#"));
    assert(editor.revision == revision);
    // Motion, selection and copy still work.
    assert(loon::code_handle(editor, key(loon_terminal::KeyCode.End, 0, true)) == loon::CodeAction.Handled);
    assert(loon::code_handle(editor, ctrl('c')) == loon::CodeAction.Copied && loon::code_clipboard(editor) == "fixed");
}

// Views of the editor's own text stay usable across editor calls: its arrays never shrink.
fn own_views() {
    var editor = loon::CodeEditor { .. };
    assert(loon::code_load(editor, "find me\nthen find me again\nlast"));
    let query = loon::code_line(editor, 0);
    loon::code_set_caret(editor, loon::CodePosition { 0, 1 });
    assert(loon::code_find(editor, query));
    assert(loon::code_caret(editor) == loon::CodePosition { 1, 12 });
    // Load, replace and paste from the editor's own storage.
    assert(loon::code_load(editor, loon::code_line(editor, 1)));
    assert(text_of(editor) == "then find me again");
    assert(loon::code_replace_all(editor, loon::code_line(editor, 0)[5..]));
    assert(text_of(editor) == "find me again");
    loon::code_select(editor, loon::CodePosition { 0, 0 }, loon::CodePosition { 0, 4 });
    assert(loon::code_copy(editor));
    loon::code_set_caret(editor, loon::CodePosition { 0, 13 });
    assert(loon::code_paste(editor, loon::code_clipboard(editor)));
    assert(text_of(editor) == "find me againfind");
    assert(loon::code_insert(editor, loon::code_line(editor, 0)[..4]));
    assert(text_of(editor) == "find me againfindfind");
}

fn queries() {
    var editor = loon::CodeEditor { .. };
    assert(loon::code_load(editor, "a\nb\n  \nc\nd\ne\n\nf"));
    let first, end, found = loon::code_block(editor, 1);
    assert(found && first == 0 && end == 2);
    let first2, end2, found2 = loon::code_block(editor, 4);
    assert(found2 && first2 == 3 && end2 == 6);
    let _a, _b, blank = loon::code_block(editor, 2);
    assert(!blank);
    let first3, end3, found3 = loon::code_block(editor, 7);
    assert(found3 && first3 == 7 && end3 == 8);
    var out: u8[>..] = [];
    loon::code_lines_text(editor, first2, end2, out);
    assert(out == "c\nd\ne");
    loon::code_range_text(editor, at(4, 0), at(0, 1), out);
    assert(out == "\nb\n  \nc\n");
    assert(loon::code_caret(editor) == at(0, 0));
}

fn nice_to_have() {
    var editor = loon::CodeEditor { .. };
    let options = loon::CodeEditorOptions { tab_width: 2, .. };
    // Auto-indent copies the indent; Tab inserts spaces to the next stop.
    assert(loon::code_load(editor, "  if x"));
    loon::code_move(editor, loon::CodeMotion.LineEnd);
    assert(loon::code_handle(editor, key(loon_terminal::KeyCode.Enter), "", options) == loon::CodeAction.Edited);
    assert(loon::code_handle(editor, key(loon_terminal::KeyCode.Tab), "", options) == loon::CodeAction.Edited);
    type_text(editor, "y", options);
    assert(text_of(editor) == "  if x\n    y");
    // Backspace in the indent removes back to the previous stop.
    loon::code_move(editor, loon::CodeMotion.LineStart);
    assert(loon::code_handle(editor, key(loon_terminal::KeyCode.Backspace), "", options) == loon::CodeAction.Edited);
    assert(text_of(editor) == "  if x\n  y");
    // Indent and dedent a selection; blank lines stay empty.
    assert(loon::code_load(editor, "a\n\nb\nc"));
    loon::code_select(editor, at(0, 1), at(2, 1));
    assert(loon::code_handle(editor, key(loon_terminal::KeyCode.Tab), "", options) == loon::CodeAction.Edited);
    assert(text_of(editor) == "  a\n\n  b\nc");
    assert(editor.anchor == at(0, 3) && editor.caret == at(2, 3));
    assert(loon::code_handle(editor, key(loon_terminal::KeyCode.Tab, 0, true), "", options) == loon::CodeAction.Edited);
    assert(text_of(editor) == "a\n\nb\nc");
    assert(!loon::code_dedent(editor, options));
    assert(loon::code_undo(editor) && text_of(editor) == "  a\n\n  b\nc");
    assert(editor.anchor == at(0, 3) && editor.caret == at(2, 3));
    assert(loon::code_undo(editor) && text_of(editor) == "a\n\nb\nc");
    assert(editor.anchor == at(0, 1) && editor.caret == at(2, 1));
    assert(loon::code_redo(editor) && editor.anchor == at(0, 3) && editor.caret == at(2, 3));
    // Toggle a line comment with a caller-supplied prefix.
    assert(loon::code_load(editor, "  one\n    two\n\nthree"));
    loon::code_select(editor, at(0, 0), at(1, 2));
    assert(loon::code_toggle_comment(editor, "//"));
    assert(text_of(editor) == "  // one\n  //   two\n\nthree");
    assert(loon::code_toggle_comment(editor, "//"));
    assert(text_of(editor) == "  one\n    two\n\nthree");
    let commenting = loon::CodeEditorOptions { comment_prefix: "#", .. };
    loon::code_set_caret(editor, at(3, 2));
    assert(loon::code_handle(editor, ctrl('/'), "", commenting) == loon::CodeAction.Edited);
    assert(loon::code_line(editor, 3) == "# three" && editor.caret == at(3, 4));
    // Find, find again, backwards, incremental and without case.
    assert(loon::code_load(editor, "Foo foo\nbar FOO foo"));
    assert(loon::code_find(editor, "foo"));
    assert(editor.anchor == at(0, 4) && editor.caret == at(0, 7));
    assert(loon::code_find(editor, "foo"));
    assert(editor.anchor == at(1, 8));
    assert(loon::code_find(editor, "foo"));
    assert(editor.anchor == at(0, 4));
    assert(loon::code_find(editor, "foo", false));
    assert(editor.anchor == at(1, 8));
    assert(loon::code_find(editor, "FOO", true, false, false));
    assert(editor.anchor == at(0, 0));
    assert(loon::code_find(editor, "Fo", true, true));
    assert(editor.anchor == at(0, 0) && editor.caret == at(0, 2));
    assert(!loon::code_find(editor, "zzz") && editor.anchor == at(0, 0));
    // Matching brackets across lines, nested.
    assert(loon::code_load(editor, "f(a[1], {\n  b(c)\n})"));
    loon::code_set_caret(editor, at(0, 1));
    let bracket, partner, matched = loon::code_matching_bracket(editor);
    assert(matched && bracket == at(0, 1) && partner == at(2, 1));
    loon::code_set_caret(editor, at(1, 6));
    let bracket2, partner2, matched2 = loon::code_matching_bracket(editor);
    assert(matched2 && bracket2 == at(1, 5) && partner2 == at(1, 3));
    loon::code_set_caret(editor, at(1, 0));
    let _x, _y, none = loon::code_matching_bracket(editor);
    assert(!none);
}

fn style_at(frame: const loon::Frame&, x: i32, y: i32) -> loon::Style {
    let cell, found = loon::cell_at(frame, x, y);
    assert(found);
    return cell.style;
}

fn drawing() {
    var editor = loon::CodeEditor { .. };
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 16, 4));
    assert(loon::code_load(editor, "fn main() {\n\tx = 界;\n}\n"));
    let plain = loon::CodeEditorOptions { scrollbar: false, .. };
    loon::code_draw(frame, frame.area, editor, plain);
    frame_lines(frame, ["  1 fn main() { ", "  2     x = 界; ", "  3 }           ", "  4             "]);
    loon_test::assert_cursor(frame, loon::Cursor { 4, 0, true });
    assert(style_at(frame, 0, 0).bold && !style_at(frame, 0, 1).bold);
    // Spans style byte ranges of a line; the selection draws over them.
    let magenta: loon::Color = loon::Color.Indexed { 5 };
    let keyword = loon::StylePatch { fg: loon::ColorChange.Set { loon::Color.Indexed { 5 } }, .. };
    let spans = [loon::CodeSpan { 0, 0, 2, keyword }, loon::CodeSpan { 1, 5, 99, keyword }];
    loon::code_select(editor, at(0, 1), at(0, 4));
    loon::code_draw(frame, frame.area, editor, plain, spans);
    assert(style_at(frame, 4, 0).fg == magenta && !style_at(frame, 4, 0).reverse);
    assert(style_at(frame, 5, 0).fg == magenta && style_at(frame, 5, 0).reverse);
    assert(style_at(frame, 7, 0).reverse && !style_at(frame, 8, 0).reverse);
    assert(style_at(frame, 12, 1).fg == magenta && style_at(frame, 13, 1).fg == magenta);
    assert(style_at(frame, 8, 1).fg == loon::Color.Default);
    loon_test::assert_cursor(frame, loon::Cursor { 8, 0, true });
    // Gutter marks, current-line highlight and the selected line break.
    let marked = loon::CodeEditorOptions { scrollbar: false, marks: true, line_numbers: false,
                                           current_line: loon::StylePatch { underline: loon::Toggle.On, .. }, .. };
    let marks = [loon::CodeMark { line: 2, glyph: "●", row: loon::StylePatch { italic: loon::Toggle.On, .. }, .. }];
    loon::code_select(editor, at(1, 3), at(2, 0));
    loon::code_draw(frame, frame.area, editor, marked, loon::NO_CODE_SPANS[..], marks);
    frame_lines(frame, [" fn main() {    ", "     x = 界;    ", "●}              ", "                "]);
    assert(style_at(frame, 15, 2).underline && !style_at(frame, 15, 1).underline);
    assert(style_at(frame, 3, 2).italic);
    assert(style_at(frame, 12, 1).reverse && !style_at(frame, 13, 1).reverse);
    // Decorations follow edits and expire.
    loon::code_set_caret(editor, at(0, 0));
    loon::code_decorate(editor, at(1, 1), at(1, 2), loon::StylePatch { crossed_out: loon::Toggle.On, .. }, 7, 100, 0);
    loon::code_decorate(editor, at(0, 3), at(0, 7), loon::StylePatch { hidden: loon::Toggle.On, .. }, 8);
    assert(loon::code_insert(editor, "// \n"));
    assert(loon::code_decorations(editor).len == 2 && loon::code_decorations(editor)[0].from == at(2, 1) && loon::code_decorations(editor)[1].from == at(1, 3));
    assert(loon::code_expire_decorations(editor, 50) == 100000000);
    loon::code_draw(frame, frame.area, editor, plain, loon::NO_CODE_SPANS[..], loon::NO_CODE_MARKS[..], 50);
    assert(style_at(frame, 8, 2).crossed_out && style_at(frame, 7, 1).hidden);
    loon::code_draw(frame, frame.area, editor, plain, loon::NO_CODE_SPANS[..], loon::NO_CODE_MARKS[..], 100000000);
    assert(loon::code_decorations(editor).len == 1 && !style_at(frame, 8, 2).crossed_out);
    loon::code_clear_decorations(editor, 8);
    assert(loon::code_decorations(editor).len == 0);
    // Search matches and the bracket at the caret.
    let searching = loon::CodeEditorOptions { scrollbar: false, search: "ma", .. };
    loon::code_set_caret(editor, at(1, 7));
    loon::code_draw(frame, frame.area, editor, searching);
    assert(style_at(frame, 7, 1).underline && style_at(frame, 8, 1).underline && !style_at(frame, 9, 1).underline);
    assert(style_at(frame, 11, 1).bold && style_at(frame, 12, 1).bold);
    // An unfocused editor hides the cursor and the bracket highlight.
    loon::code_draw(frame, frame.area, editor, loon::CodeEditorOptions { focused: false, .. });
    assert(!frame.cursor.visible);
}

fn scrolling() {
    var editor = loon::CodeEditor { .. };
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 12, 3));
    var lines: u8[>..] = [];
    for i in 20 { format(lines, "row", i, " 0123456789\n"); }
    assert(loon::code_load(editor, lines));
    let options = loon::CodeEditorOptions { line_numbers: false, .. };
    // The view follows the caret down and back.
    loon::code_set_caret(editor, at(10, 0));
    let first, end = loon::code_visible_lines(editor, frame.area, options);
    assert(first == 8 && end == 11);
    loon::code_draw(frame, frame.area, editor, options);
    frame_lines(frame, ["row8 012345█", "row9 012345│", "row10 01234│"]);
    loon_test::assert_cursor(frame, loon::Cursor { 0, 2, true });
    // Horizontal scrolling follows the caret along a long line.
    loon::code_move(editor, loon::CodeMotion.LineEnd);
    loon::code_draw(frame, frame.area, editor, options);
    assert(editor.scroll_x > 0);
    loon_test::assert_cursor(frame, loon::Cursor { (16 - editor.scroll_x) as i32, 2, true });
    loon::code_move(editor, loon::CodeMotion.LineStart);
    loon::code_move(editor, loon::CodeMotion.LineStart);
    loon::code_draw(frame, frame.area, editor, options);
    assert(editor.scroll_x == 0);
    // The wheel scrolls without moving the caret; the caret stays where it was.
    assert(loon::code_handle(editor, mouse(2, 1, loon_terminal::MouseAction.Scroll, loon_terminal::MouseButton.WheelDown), "", options)
           == loon::CodeAction.Handled);
    loon::code_draw(frame, frame.area, editor, options);
    assert(editor.scroll_line == 11 && editor.caret == at(10, 0));
    assert(!frame.cursor.visible);
    for i in 20 { loon::code_handle(editor, mouse(2, 1, loon_terminal::MouseAction.Scroll, loon_terminal::MouseButton.WheelDown), "", options); }
    assert(editor.scroll_line == 18);
    // The scrollbar: a click jumps, a drag follows.
    assert(loon::code_handle(editor, mouse(11, 2, loon_terminal::MouseAction.Press), "", options) == loon::CodeAction.Handled);
    assert(editor.scroll_line == 18);
    assert(loon::code_handle(editor, mouse(11, 1, loon_terminal::MouseAction.Move), "", options) == loon::CodeAction.Handled);
    assert(editor.scroll_line == 9);
    assert(loon::code_handle(editor, mouse(11, 1, loon_terminal::MouseAction.Release), "", options) == loon::CodeAction.Handled);
    assert(editor.caret == at(10, 0));
    loon::code_scroll_to(editor, 0);
    loon::code_draw(frame, frame.area, editor, options);
    assert(editor.scroll_line == 0);
    // Ctrl+Down scrolls one row.
    assert(loon::code_handle(editor, key(loon_terminal::KeyCode.Down, 0, false, true), "", options) == loon::CodeAction.Handled);
    assert(editor.scroll_line == 1);
    // Soft wrap breaks after spaces and moves by screen rows.
    let wrapping = loon::CodeEditorOptions { line_numbers: false, scrollbar: false, wrap: true, .. };
    assert(loon::begin(frame, 8, 4));
    assert(loon::code_load(editor, "one two three\n界界界界界\nz"));
    loon::code_draw(frame, frame.area, editor, wrapping);
    frame_lines(frame, ["one two ", "three   ", "界界界界", "界      "]);
    loon::code_set_caret(editor, at(0, 1));
    loon::code_move(editor, loon::CodeMotion.Down, false, wrapping);
    assert(editor.caret == at(0, 9));
    loon::code_move(editor, loon::CodeMotion.Down, false, wrapping);
    assert(editor.caret == at(1, 0));
    loon::code_move(editor, loon::CodeMotion.Down, false, wrapping);
    loon::code_move(editor, loon::CodeMotion.Down, false, wrapping);
    assert(editor.caret == at(2, 1));
    loon::code_draw(frame, frame.area, editor, wrapping);
    frame_lines(frame, ["three   ", "界界界界", "界      ", "z       "]);
    loon_test::assert_cursor(frame, loon::Cursor { 1, 3, true });
    loon::code_set_caret(editor, at(0, 0));
    loon::code_draw(frame, frame.area, editor, wrapping);
    assert(editor.scroll_line == 0 && editor.scroll_row == 0);
}

fn mouse_input() {
    var editor = loon::CodeEditor { .. };
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 20, 4));
    assert(loon::code_load(editor, "alpha beta_gamma\n界x\nlast"));
    loon::code_draw(frame, frame.area, editor);
    // The gutter is four cells wide: click into the text, drag a selection, extend with Shift.
    assert(loon::code_handle(editor, mouse(10, 0, loon_terminal::MouseAction.Press), "", loon::CodeEditorOptions { .. }, 0) == loon::CodeAction.Handled);
    assert(editor.caret == at(0, 6) && !loon::code_has_selection(editor));
    assert(loon::code_handle(editor, mouse(6, 1, loon_terminal::MouseAction.Move), "", loon::CodeEditorOptions { .. }, 10) == loon::CodeAction.Handled);
    assert(editor.anchor == at(0, 6) && editor.caret == at(1, 3));
    assert(loon::code_handle(editor, mouse(6, 1, loon_terminal::MouseAction.Release), "", loon::CodeEditorOptions { .. }, 20) == loon::CodeAction.Handled);
    assert(loon::code_handle(editor, mouse(6, 1, loon_terminal::MouseAction.Move), "", loon::CodeEditorOptions { .. }, 30) == loon::CodeAction.Ignored);
    assert(loon::code_handle(editor, mouse(30, 2, loon_terminal::MouseAction.Press, loon_terminal::MouseButton.Left, true), "",
                             loon::CodeEditorOptions { .. }, 1000000000) == loon::CodeAction.Ignored);
    assert(loon::code_handle(editor, mouse(18, 2, loon_terminal::MouseAction.Press, loon_terminal::MouseButton.Left, true), "",
                             loon::CodeEditorOptions { .. }, 1000000000) == loon::CodeAction.Handled);
    assert(editor.anchor == at(0, 6) && editor.caret == at(2, 4));
    // Double click selects a word, triple click the line.
    let t = 2000000000;
    loon::code_handle(editor, mouse(12, 0, loon_terminal::MouseAction.Press), "", loon::CodeEditorOptions { .. }, t);
    loon::code_handle(editor, mouse(12, 0, loon_terminal::MouseAction.Release), "", loon::CodeEditorOptions { .. }, t);
    loon::code_handle(editor, mouse(12, 0, loon_terminal::MouseAction.Press), "", loon::CodeEditorOptions { .. }, t + 100000000);
    assert(editor.anchor == at(0, 6) && editor.caret == at(0, 16));
    loon::code_handle(editor, mouse(12, 0, loon_terminal::MouseAction.Press), "", loon::CodeEditorOptions { .. }, t + 200000000);
    assert(editor.anchor == at(0, 0) && editor.caret == at(1, 0));
    // Too slow for a double click.
    loon::code_handle(editor, mouse(12, 0, loon_terminal::MouseAction.Press), "", loon::CodeEditorOptions { .. }, t + 2000000000);
    assert(!loon::code_has_selection(editor) && editor.caret == at(0, 8));
    // A click past the end of a line or below the text.
    loon::code_handle(editor, mouse(15, 1, loon_terminal::MouseAction.Press), "", loon::CodeEditorOptions { .. }, t * 3);
    assert(editor.caret == at(1, 4));
    loon::code_handle(editor, mouse(5, 3, loon_terminal::MouseAction.Press), "", loon::CodeEditorOptions { .. }, t * 4);
    assert(editor.caret == at(2, 4));
    // A click on the right half of a wide glyph lands after it.
    loon::code_handle(editor, mouse(5, 1, loon_terminal::MouseAction.Press), "", loon::CodeEditorOptions { .. }, t * 5);
    assert(editor.caret == at(1, 3));
    loon::code_handle(editor, mouse(4, 1, loon_terminal::MouseAction.Press), "", loon::CodeEditorOptions { .. }, t * 6);
    assert(editor.caret == at(1, 0));
}

fn long_lines() {
    var editor = loon::CodeEditor { .. };
    var line: u8[>..] = [];
    for i in 20000 { line.append("ab界 "); }
    assert(loon::code_load(editor, line));
    loon::code_move(editor, loon::CodeMotion.LineEnd);
    assert(editor.caret.column == line.len);
    loon::code_move(editor, loon::CodeMotion.Left);
    loon::code_move(editor, loon::CodeMotion.Left);
    assert(editor.caret.column == line.len - 4);
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 20, 3));
    let options = loon::CodeEditorOptions { line_numbers: false, scrollbar: false, .. };
    loon::code_draw(frame, frame.area, editor, options);
    assert(frame.cursor.visible && editor.scroll_x > 99000);
    type_text(editor, "Z");
    assert(loon::code_line(editor, 0).len == line.len + 1);
    let wrapping = loon::CodeEditorOptions { line_numbers: false, scrollbar: false, wrap: true, .. };
    loon::code_draw(frame, frame.area, editor, wrapping);
    assert(frame.cursor.visible && frame.cursor.y == 2);
    loon::code_set_caret(editor, at(0, 0));
    loon::code_draw(frame, frame.area, editor, wrapping);
    frame_lines(frame, ["ab界 ab界 ab界 ab界 ", "ab界 ab界 ab界 ab界 ", "ab界 ab界 ab界 ab界 "]);
}

fn large_buffer() {
    var source: u8[>..] = [];
    for i in 100000 { format(source, "let value_", i, " = compute(", i, ", \"some text\");\n"); }
    var editor = loon::CodeEditor { .. };
    let started = clock_ns();
    assert(loon::code_load(editor, source));
    assert(loon::code_line_count(editor) == 100001);
    // Edits in the middle cost about a line.
    loon::code_set_caret(editor, at(50000, 4));
    let edits = clock_ns();
    for i in 200 { assert(loon::code_type(editor, "x")); }
    assert(loon::code_newline(editor));
    for i in 200 {
        loon::code_set_caret(editor, at(50000 + (i * 37) % 1000, 0));
        assert(loon::code_insert(editor, "y\n"));
        assert(loon::code_delete(editor, loon::CodeMotion.Left));
    }
    let edit_ns = clock_ns() - edits;
    assert(loon::code_line_count(editor) == 100002);
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 120, 40));
    loon::code_draw(frame, frame.area, editor);
    var undone = 0;
    while loon::code_undo(editor) { undone += 1; }
    var restored: u8[>..] = [];
    loon::code_text(editor, restored);
    assert(restored == source);
    // Generous bounds that still catch whole-file work per edit, even in a debug run.
    assert(edit_ns < 2000000000);
    assert(clock_ns() - started < 20000000000);
    // Deleting a large selection and undoing it.
    loon::code_select(editor, at(10, 0), at(90000, 3));
    assert(loon::code_delete(editor, loon::CodeMotion.Left));
    assert(loon::code_line_count(editor) == 10011);
    assert(loon::code_undo(editor));
    loon::code_text(editor, restored);
    assert(restored == source);
}

fn clipboard_output() {
    var out: u8[>..] = [];
    assert(loon::ansi_clipboard(out, "hi!\n"));
    assert(out == "\x1b]52;c;aGkhCg==\x1b\\");
    assert(loon::ansi_clipboard(out, "ab"));
    assert(out == "\x1b]52;c;YWI=\x1b\\");
    assert(!loon::ansi_clipboard(out, "too long", 4) && out.len == 0);
    // The terminal layer only writes when the capabilities allow it.
    var session = loon_test::Session { .. };
    assert(loon_terminal::open(session));
    var caps = loon_terminal::TerminalCapabilities { .. };
    assert(!loon_terminal::copy_to_clipboard(session, caps, "x"));
    assert(session.writes.len == 0);
    caps.clipboard = true;
    assert(loon_terminal::copy_to_clipboard(session, caps, "x"));
    assert(session.writes == "\x1b]52;c;eA==\x1b\\");
    var large: u8[>..] = [];
    large.resize(loon::MAX_CLIPBOARD_BYTES + 1, 'a');
    assert(!loon_terminal::copy_to_clipboard(session, caps, large));
    // Detection: known terminals from the environment, and the clipboard attribute (52) in a device report.
    assert(loon_terminal::capabilities_for("WezTerm", "xterm-256color", "", "", "").clipboard);
    assert(loon_terminal::capabilities_for("", "xterm-kitty", "", "", "1").clipboard);
    assert(loon_terminal::capabilities_for("", "xterm-256color", "1", "", "").clipboard);
    assert(!loon_terminal::capabilities_for("", "xterm-256color", "", "", "").clipboard);
    assert(!loon_terminal::capabilities_for("", "screen", "", "", "", "/tmp/tmux").clipboard);
    var probing = loon_test::Session { .. };
    assert(loon_terminal::open(probing));
    assert(loon_test::send(probing, "\x1b[?65;1;9;52c"));
    var decoder = loon_terminal::EventDecoder { .. };
    let probed = loon_terminal::probe_capabilities(probing, decoder, 50, loon_terminal::capabilities_for("", "xterm", "", "", ""));
    assert(probed.probed && probed.clipboard);
}

// The caret never stays inside a grapheme cluster, and undo restores exactly what an edit removed, when an
// edit joins a character with a following combining mark, ZWJ, variation selector or skin-tone modifier.
fn cluster_edits() {
    var editor = loon::CodeEditor { .. };
    // Backspace a tab before a combining mark: "e" and the mark join, and the caret goes after them.
    assert(loon::code_load(editor, "e\t\xcc\x81z"));
    loon::code_set_caret(editor, at(0, 2));
    assert(loon::code_delete(editor, loon::CodeMotion.Left));
    assert(text_of(editor) == "e\xcc\x81z" && loon::code_caret(editor) == at(0, 3));
    assert(loon::code_delete(editor, loon::CodeMotion.Right));
    assert(text_of(editor) == "e\xcc\x81");
    while loon::code_undo(editor) {}
    assert(text_of(editor) == "e\t\xcc\x81z");
    while loon::code_redo(editor) {}
    assert(text_of(editor) == "e\xcc\x81");
    // Inserting before a standalone mark puts the caret after the cluster it forms.
    assert(loon::code_load(editor, "\xcc\x81!"));
    assert(loon::code_insert(editor, "\xf0\x9f\x87\xb3\xf0\x9f\x87\xb1"));
    assert(loon::code_caret(editor) == at(0, 10));
    assert(loon::code_delete(editor, loon::CodeMotion.WordLeft));
    assert(text_of(editor) == "!");
    assert(loon::code_undo(editor) && text_of(editor) == "\xf0\x9f\x87\xb3\xf0\x9f\x87\xb1\xcc\x81!");
    assert(loon::code_undo(editor) && text_of(editor) == "\xcc\x81!");
    // Joining a line whose next line starts with a mark, ZWJ, FE0F or a skin-tone modifier attaches it to
    // the last character of the line above; the caret goes after the joined cluster.
    for next in ["\xcc\x81x", "\xe2\x80\x8dx", "\xef\xb8\x8fx", "\xf0\x9f\x8f\xbdx"] {
        var source: u8[>..] = [];
        source.append("ab\n");
        source.append(next);
        assert(loon::code_load(editor, source));
        loon::code_set_caret(editor, at(0, 2));
        assert(loon::code_delete(editor, loon::CodeMotion.Right));
        let caret = loon::code_caret(editor);
        assert(caret == loon::code_clamp(editor, caret) && caret.column == 2 + next.len - 1);
        type_text(editor, "y");
        assert(loon::code_undo(editor) && loon::code_undo(editor) && text_of(editor) == source);
    }
}

// A lone CR is a character of its line: it is never merged with a following break into CRLF, and undo
// restores the exact line structure.
fn lone_cr() {
    var editor = loon::CodeEditor { .. };
    assert(loon::code_load(editor, "x\na\r"));
    assert(loon::code_line_count(editor) == 2 && loon::code_line(editor, 1) == "a\r");
    loon::code_set_caret(editor, at(1, 2));
    assert(loon::code_newline(editor));
    assert(loon::code_line(editor, 1) == "a\r" && loon::code_line_ending(editor, 1) == "\n");
    loon::code_select(editor, at(1, 0), at(2, 0));
    assert(loon::code_delete(editor, loon::CodeMotion.Left));
    assert(loon::code_undo(editor) && loon::code_line(editor, 1) == "a\r" && loon::code_line_ending(editor, 1) == "\n");
    assert(loon::code_undo(editor) && text_of(editor) == "x\na\r" && loon::code_line_count(editor) == 2);
    // CR-only and CR CR LF files keep every byte through edits and undo.
    for source in ["a\rb\rc", "a\r\r\nb\r\r\n", "\r\r\r\n\r"] {
        assert(loon::code_load(editor, source));
        loon::code_select_all(editor);
        assert(loon::code_cut(editor));
        assert(loon::code_paste(editor, "q"));
        assert(loon::code_undo(editor) && loon::code_undo(editor) && text_of(editor) == source);
        assert(loon::code_redo(editor) && loon::code_redo(editor) && text_of(editor) == "q");
        assert(loon::code_replace_all(editor, source) && text_of(editor) == source);
    }
    // A lone CR draws as one replacement glyph.
    assert(loon::code_load(editor, "a\rb"));
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 8, 1));
    loon::code_draw(frame, frame.area, editor, loon::CodeEditorOptions { line_numbers: false, scrollbar: false, .. });
    frame_lines(frame, ["a\xef\xbf\xbdb     "]);
}

// Compaction of a file of short lines fits in the arena it reuses.
fn compaction() {
    var source: u8[>..] = [];
    for i in 1000000 { source.append("ab\n"); }
    var editor = loon::CodeEditor { .. };
    assert(loon::code_load(editor, source));
    loon::code_select(editor, at(0, 0), at(600000, 0));
    assert(loon::code_delete(editor, loon::CodeMotion.Left));
    assert(loon::code_line_count(editor) == 400001 && editor.size == 1200000);
    // Undoing the delete re-inserts its lines without slack for typing: the arena stays near the text size.
    let before = editor.bytes.len;
    assert(loon::code_undo(editor));
    assert(text_of(editor) == source);
    assert(editor.bytes.len - before <= 2 * 1800000);
}

// Input that arrives after the text changed but before the next draw uses rows of the current text.
fn stale_rows() {
    var editor = loon::CodeEditor { .. };
    var frame = loon::Frame { .. };
    let wrap = loon::CodeEditorOptions { wrap: true, .. };
    var long: u8[>..] = [];
    for i in 40 { long.append("word "); }
    assert(loon::code_load(editor, long));
    assert(loon::begin(frame, 40, 8));
    loon::code_draw(frame, frame.area, editor, wrap);
    assert(editor.row_count > 3);
    assert(loon::code_replace_all(editor, "short"));
    loon::code_handle(editor, mouse(10, 3, loon_terminal::MouseAction.Press), "", wrap, 1);
    assert(loon::code_caret(editor) == at(0, 5));
    // Without wrap, a click on a row the shorter text no longer has lands at its end.
    assert(loon::code_load(editor, "1\n2\n3\n4\n5\n6\n7"));
    loon::code_draw(frame, frame.area, editor);
    assert(loon::code_replace_all(editor, "x"));
    loon::code_handle(editor, mouse(6, 4, loon_terminal::MouseAction.Press), "", loon::CodeEditorOptions { .. }, 2);
    assert(loon::code_caret(editor) == at(0, 1));
    type_text(editor, "y");
    assert(text_of(editor) == "xy");
    // A view that started deep inside a wrapped line starts inside the text again once the line shrinks.
    assert(loon::code_load(editor, long));
    let narrow = loon::Rect { 0, 0, 12, 4 };
    loon::code_set_caret(editor, at(0, long.len));
    loon::code_draw(frame, narrow, editor, wrap);
    assert(editor.scroll_row > 2);
    assert(loon::code_replace_all(editor, "abc\nd"));
    let first, end = loon::code_visible_lines(editor, narrow, wrap);
    loon::code_draw(frame, narrow, editor, wrap);
    assert(first == 0 && end == 2 && editor.rows[0].line == 0);
    // Scrolling by the wheel and then clicking before a draw hits the scrolled rows.
    assert(loon::code_load(editor, "0\n1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11"));
    loon::code_draw(frame, frame.area, editor);
    loon::code_handle(editor, mouse(6, 2, loon_terminal::MouseAction.Scroll, loon_terminal::MouseButton.WheelDown), "",
                      loon::CodeEditorOptions { .. }, 3);
    loon::code_handle(editor, mouse(6, 0, loon_terminal::MouseAction.Press), "", loon::CodeEditorOptions { .. }, 4);
    assert(loon::code_caret(editor).line == 3);
}

// The size limit counts exactly what an edit removes and adds.
fn exact_limits() {
    var editor = loon::CodeEditor { .. };
    let limit = loon::CodeEditorOptions { max_bytes: 20, .. };
    assert(loon::code_load(editor, "aaaaaaaaa\nbbbbbbbbb", limit));
    loon::code_select(editor, at(0, 9), at(1, 0));
    assert(!loon::code_insert(editor, "0123456789012345678", limit));
    assert(!loon::code_insert(editor, "012", limit));
    assert(loon::code_insert(editor, "01", limit) && editor.size == 20 && text_of(editor) == "aaaaaaaaa01bbbbbbbbb");
    // An indent that fits is allowed; one that does not is refused.
    let twelve = loon::CodeEditorOptions { max_bytes: 12, tab_width: 2, .. };
    assert(loon::code_load(editor, "ab\ncd", twelve));
    loon::code_select_all(editor);
    assert(loon::code_indent(editor, twelve) && text_of(editor) == "  ab\n  cd");
    assert(!loon::code_indent(editor, twelve) && text_of(editor) == "  ab\n  cd");
    assert(loon::code_toggle_comment(editor, "#", twelve) == false);
}

// A key that leaves nothing to insert does not delete the selection.
fn empty_inserts() {
    var editor = loon::CodeEditor { .. };
    assert(loon::code_load(editor, "keep"));
    loon::code_select_all(editor);
    assert(loon::code_handle(editor, typed(127)) == loon::CodeAction.Ignored);
    assert(loon::code_handle(editor, typed(0x85)) == loon::CodeAction.Ignored);
    assert(!loon::code_insert(editor, "\x07\x1b"));
    assert(text_of(editor) == "keep" && loon::code_has_selection(editor));
}

// The probe keeps a clipboard capability the caller asserted, and `code_clipboard` holds only the last copy.
fn clipboard_rules() {
    var session = loon_test::Session { .. };
    assert(loon_terminal::open(session));
    assert(loon_test::send(session, "\x1b[?65;1;9c"));
    var decoder = loon_terminal::EventDecoder { .. };
    var fallback = loon_terminal::capabilities_for("", "screen", "", "", "", "/tmp/tmux");
    fallback.clipboard = true;
    let probed = loon_terminal::probe_capabilities(session, decoder, 50, fallback);
    assert(probed.probed && probed.clipboard);
    var editor = loon::CodeEditor { .. };
    assert(loon::code_load(editor, "long first line\nb"));
    assert(loon::code_copy(editor));
    loon::code_set_caret(editor, at(1, 0));
    assert(loon::code_copy(editor));
    assert(loon::code_clipboard(editor) == "b\n");
    var written = loon_test::Session { .. };
    assert(loon_terminal::open(written));
    assert(loon_terminal::copy_to_clipboard(written, probed, loon::code_clipboard(editor)));
    assert(written.writes == "\x1b]52;c;Ygo=\x1b\\");
}

// ---------------------------------------------------------------------------------------------------------
// Differential fuzz: random edits checked against a plain byte model of the document after every step, with
// undo-all and redo-all checks. Inputs include lone CRs, standalone combining marks, ZWJ sequences, control
// characters and tiny history limits. `goose run tests/code_editor.goose -- fuzz SEEDS OPS` runs it larger.

const FUZZ_PIECES: (const u8[:])[30] = ["a", "b", "x", "_", " ", "  ", "\t", "(", ")", "{", "}", "//", "#", "\xc3\xa9", "e\xcc\x81", "\xcc\x81",
                                         "\xf0\x9f\x91\xa8\xe2\x80\x8d\xf0\x9f\x91\xa9\xe2\x80\x8d\xf0\x9f\x91\xa7", "\xe2\x80\x8d", "\xef\xb8\x8f",
                                         "\xf0\x9f\x8f\xbd", "\xf0\x9f\x87\xb3\xf0\x9f\x87\xb1", "\xe7\x95\x8c", "\n", "\r\n", "\r", "\x07", "\xc2\x85",
                                         "\xff", "\x7f", "    "];

fn fuzz_text(random: rng&, pieces: i64, out: u8[>..]&) {
    out.clear();
    for i in pieces { out.append(FUZZ_PIECES[rand_int(random, FUZZ_PIECES.len)]); }
}

// What an insertion adds to the document: breaks (LF, CRLF or a lone CR) in the document's style, tabs,
// and no other control characters.
fn fuzz_clean(text: const u8[:], crlf: bool, out: u8[>..]&) {
    out.clear();
    var at = 0;
    while at < text.len {
        let byte = text[at];
        if byte == '\r' || byte == '\n' {
            out.append(if crlf { "\r\n" } else { "\n" });
            at += if byte == '\r' && at + 1 < text.len && text[at + 1] == '\n' { 2 } else { 1 };
        } else if byte == 0xC2 && at + 1 < text.len && text[at + 1] >= 0x80 && text[at + 1] < 0xA0 {
            at += 2;
        } else {
            if byte == '\t' || (byte >= 32 && byte != 127) { out.push(byte); }
            at += 1;
        }
    }
}

// The byte offset of a position in the document's text.
fn fuzz_offset(editor: const loon::CodeEditor&, position: loon::CodePosition) -> i64 {
    var before: u8[>..] = [];
    loon::code_range_text(editor, at(0, 0), position, before);
    return before.len;
}

fn fuzz_position(editor: const loon::CodeEditor&, random: rng&) -> loon::CodePosition {
    let line = rand_int(random, loon::code_line_count(editor) + 1) - 1;
    return at(line, rand_int(random, loon::code_line(editor, line).len + 3) - 1);
}

// Every invariant that holds between steps.
fn fuzz_check(editor: const loon::CodeEditor&, model: const u8[:]) {
    let text = text_of(editor);
    if text != model { print("text:  ", text.len, "\nmodel: ", model.len); }
    assert(text == model && editor.size == model.len);
    for position in [loon::code_caret(editor), editor.anchor] {
        // On a grapheme boundary inside the document.
        assert(position == loon::code_clamp(editor, position));
    }
}

struct FuzzCounts { steps: i64 = 0, undos: i64 = 0, redos: i64 = 0, refused: i64 = 0 }

fn fuzz_recorded(states: const u8[:], ends: const i64[:], text: const u8[:]) -> bool {
    for end, index in ends {
        let start = if index == 0 { 0 } else { ends[index - 1] };
        if states[start..end] == text { return true; }
    }
    return false;
}

fn fuzz_run(seed: i64, ops: i64, counts: FuzzCounts&) {
    var random = rng { (seed as u64) * 7919 + 17 };
    var editor = loon::CodeEditor { .. };
    var source: u8[>..] = [];
    fuzz_text(random, rand_int(random, 60), source);
    assert(loon::code_load(editor, source));
    var model: u8[>..] = [];
    model.append(source);
    var options = loon::CodeEditorOptions { .. };
    // Tiny history limits in some runs, so that trimming happens all the time.
    if rand_int(random, 3) == 0 { options.undo_steps = 1 + rand_int(random, 4); options.undo_bytes = rand_int(random, 64); }
    if rand_int(random, 4) == 0 { options.max_bytes = 64 + rand_int(random, 200); }
    // Every text the history may return to, oldest first.
    var states: u8[>..]  = [];
    var ends:   i64[>..] = [];
    states.append(model);
    ends.push(states.len);
    var piece:    u8[>..] = [];
    var expected: u8[>..] = [];
    var frame = loon::Frame { .. };
    for step in ops {
        options.wrap = rand_int(random, 2) == 0;
        options.soft_tabs = rand_int(random, 3) != 0;
        options.tab_width = (1 + rand_int(random, 8)) as i32;
        let revision = editor.revision;
        let choice = rand_int(random, 100);
        let a, b = loon::code_selection(editor);
        if choice < 25 {
            // Insert, type or paste, checked byte for byte.
            fuzz_text(random, 1 + rand_int(random, 4), piece);
            fuzz_clean(piece, editor.crlf, expected);
            let from = fuzz_offset(editor, a);
            let to = fuzz_offset(editor, b);
            let done = match rand_int(random, 3) {
                0 => loon::code_insert(editor, piece, options),
                1 => loon::code_type(editor, piece, options),
                _ => loon::code_handle(editor, loon_terminal::Event.Paste, piece, options) == loon::CodeAction.Edited,
            };
            if done {
                var next: u8[>..] = [];
                next.append(model[..from]);
                next.append(expected);
                next.append(model[to..]);
                model.clear();
                model.append(next);
                assert(model.len <= options.max_bytes);
            } else {
                counts.refused += 1;
                assert(expected.len == 0 || model.len - (to - from) + expected.len > options.max_bytes);
            }
        } else if choice < 30 && a != b {
            // Delete the selection, checked byte for byte.
            let from = fuzz_offset(editor, a);
            let to = fuzz_offset(editor, b);
            assert(loon::code_delete(editor, loon::CodeMotion.Left, options));
            var next: u8[>..] = [];
            next.append(model[..from]);
            next.append(model[to..]);
            model.clear();
            model.append(next);
        } else if choice < 40 {
            let motions = [loon::CodeMotion.Left, loon::CodeMotion.Right, loon::CodeMotion.WordLeft, loon::CodeMotion.WordRight,
                           loon::CodeMotion.Up, loon::CodeMotion.Down, loon::CodeMotion.LineStart, loon::CodeMotion.LineEnd];
            loon::code_delete(editor, motions[rand_int(random, motions.len)], options);
        } else if choice < 50 {
            if rand_int(random, 2) == 0 { loon::code_set_caret(editor, fuzz_position(editor, random), rand_int(random, 3) == 0); }
            else { loon::code_select(editor, fuzz_position(editor, random), fuzz_position(editor, random)); }
        } else if choice < 58 {
            let motions = [loon::CodeMotion.Left, loon::CodeMotion.Right, loon::CodeMotion.WordLeft, loon::CodeMotion.WordRight,
                           loon::CodeMotion.Up, loon::CodeMotion.Down, loon::CodeMotion.LineStart, loon::CodeMotion.LineEnd,
                           loon::CodeMotion.PageUp, loon::CodeMotion.PageDown, loon::CodeMotion.DocumentStart, loon::CodeMotion.DocumentEnd];
            loon::code_move(editor, motions[rand_int(random, motions.len)], rand_int(random, 2) == 0, options);
        } else if choice < 62 { loon::code_newline(editor, options); }
        else if choice < 66 { loon::code_indent(editor, options); }
        else if choice < 69 { loon::code_dedent(editor, options); }
        else if choice < 72 { loon::code_toggle_comment(editor, if rand_int(random, 2) == 0 { "//" } else { "#" }, options); }
        else if choice < 75 { loon::code_cut(editor, options); }
        else if choice < 78 {
            loon::code_copy(editor);
            loon::code_paste(editor, loon::code_clipboard(editor), options);
        } else if choice < 80 {
            fuzz_text(random, rand_int(random, 30), piece);
            if loon::code_replace_all(editor, piece, options) {
                model.clear();
                model.append(piece);
            }
        } else if choice < 88 {
            if loon::code_undo(editor) { counts.undos += 1; }
        } else if choice < 93 {
            if loon::code_redo(editor) { counts.redos += 1; }
        } else if choice < 97 {
            // Draw, then send input that may arrive before the next draw.
            assert(loon::begin(frame, (1 + rand_int(random, 30)) as i32, (1 + rand_int(random, 8)) as i32));
            loon::code_draw(frame, frame.area, editor, options);
            if rand_int(random, 2) == 0 { loon::code_delete(editor, loon::CodeMotion.Left, options); }
            let x = (rand_int(random, 34) - 2) as i32;
            let y = (rand_int(random, 11) - 2) as i32;
            loon::code_handle(editor, mouse(x, y, loon_terminal::MouseAction.Press), "", options, step * 1000000000);
            loon::code_handle(editor, mouse(x + 1, y + 1, loon_terminal::MouseAction.Move), "", options, step * 1000000000);
        } else {
            let keys = [typed(127), typed(0x85), typed('z'), key(loon_terminal::KeyCode.Tab),
                        key(loon_terminal::KeyCode.Backspace), key(loon_terminal::KeyCode.Enter)];
            loon::code_handle(editor, keys[rand_int(random, keys.len)], "", options);
        }
        // Operations without a byte model take the editor's text: undo and redo must land on a recorded text,
        // the others are covered by the invariants and by undo-all and redo-all at the end.
        let checked = choice < 25 || (choice < 30 && a != b) || (choice >= 78 && choice < 80);
        if !checked {
            model.clear();
            model.append(text_of(editor));
        }
        if choice >= 80 && choice < 93 { assert(fuzz_recorded(states, ends, model)); }
        fuzz_check(editor, model);
        if editor.revision != revision && (choice < 80 || choice >= 93) {
            states.append(model);
            ends.push(states.len);
        }
        counts.steps += 1;
    }
    // Redo what the last undos left, which must be a recorded text, then undo everything: each step lands on
    // an earlier text, and the last one on the oldest the history kept.
    while loon::code_redo(editor) {}
    model.clear();
    model.append(text_of(editor));
    assert(fuzz_recorded(states, ends, model));
    var latest = ends.len;
    while loon::code_undo(editor) {
        let text = text_of(editor);
        var found = -1;
        var index = latest - 1;
        while index >= 0 {
            let start = if index == 0 { 0 } else { ends[index - 1] };
            if states[start..ends[index]] == text { found = index; break; }
            index -= 1;
        }
        assert(found >= 0);
        latest = found + 1;
        fuzz_check(editor, text);
    }
    // With the default limits nothing was trimmed: back to the loaded text.
    if options.undo_steps == 1000 && ops < 1000 { assert(text_of(editor) == source); }
    while loon::code_redo(editor) {}
    assert(text_of(editor) == model);
}

fn fuzz(seeds: i64, ops: i64) {
    var counts = FuzzCounts { .. };
    for seed in seeds { fuzz_run(seed, ops, counts); }
    if seeds * ops > 100000 {
        print("fuzz: ", seeds, " seeds, ", counts.steps, " steps, ", counts.undos, " undos, ", counts.redos, " redos, ",
              counts.refused, " refused inserts");
    }
}

fn main() {
    let values = args();
    if values.len == 4 && values[1] == "fuzz" {
        fuzz(parse_int(values[2]), parse_int(values[3]));
        return;
    }
    round_trips();
    graphemes();
    motion();
    clipboard();
    history();
    read_only();
    queries();
    own_views();
    nice_to_have();
    drawing();
    scrolling();
    mouse_input();
    long_lines();
    large_buffer();
    clipboard_output();
    cluster_edits();
    lone_cr();
    compaction();
    stale_rows();
    exact_limits();
    empty_inserts();
    clipboard_rules();
    fuzz(40, 1000);
    print("code editor tests passed");
}
