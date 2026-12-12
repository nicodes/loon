namespace code_editor_example;

import loon from "..";
import .shared.theme;
import os;
import std;

// A small file editor: open a file (or the built-in sample), edit it with the code editor widget, find
// text, run a block (it only flashes here) and save. Syntax colors come from a tiny highlighter below
// that only looks at the visible lines.

const SAMPLE = """
    // A tiny task queue, to show the editor.
    import queue from "./queue";

    const LIMIT = 3;   // tasks at once

    fn start(tasks, now) {
        let running = [];
        for task in tasks {
            if running.len < LIMIT && task.ready(now) {
                running.push(task);
            }
        }
        return running;
    }

    // TODO: retry failed tasks
    fn report(task) {
        print("done: " + task.name + " in " + task.ms + " ms");
    }
    """;

const KEYWORDS: (const u8[:])[16] = ["fn", "let", "var", "const", "if", "else", "for", "in", "while", "return",
                                       "import", "from", "match", "struct", "true", "false"];
const FLASH = 1;

struct Status { text: u8[..120] = [], color: u32 = example_ui::MUTED }

fn editor_options(model_find: bool, query: const u8[:]) -> loon::CodeEditorOptions {
    return loon::CodeEditorOptions {
        comment_prefix:  "//",
        marks:           true,
        search:          query,
        focused:         !model_find,
        style:           example_ui::style(example_ui::TEXT, example_ui::PANEL),
        gutter_style:    example_ui::style(example_ui::BORDER, example_ui::PANEL),
        gutter_current:  loon::StylePatch { fg: example_ui::color(example_ui::MUTED), bold: loon::Toggle.On, .. },
        current_line:    loon::StylePatch { bg: example_ui::color(example_ui::BAR), .. },
        selection:       loon::StylePatch { bg: example_ui::color(example_ui::SELECTED), .. },
        match_style:     loon::StylePatch { bg: example_ui::color(0x4a3f22), .. },
        bracket_style:   loon::StylePatch { fg: example_ui::color(example_ui::AMBER), bold: loon::Toggle.On, .. },
        scrollbar_style: loon::Scrollbar { style: example_ui::style(example_ui::BORDER), thumb_style: example_ui::style(example_ui::MUTED), .. },
        ..
    };
}

fn word_byte(byte: u8) -> bool { return byte == '_' || ascii::is_alnum(byte); }

// Colors for one line: comments, strings, numbers, keywords and calls. Real applications plug in their
// own highlighter here; the editor only needs spans for the lines it shows.
fn highlight(line: i64, content: const u8[:], spans: loon::CodeSpan[>..]&) {
    let comment = loon::StylePatch { fg: example_ui::color(example_ui::MUTED), italic: loon::Toggle.On, .. };
    let string = loon::StylePatch { fg: example_ui::color(example_ui::GREEN), .. };
    let number = loon::StylePatch { fg: example_ui::color(example_ui::AMBER), .. };
    let keyword = loon::StylePatch { fg: example_ui::color(example_ui::VIOLET), bold: loon::Toggle.On, .. };
    let call = loon::StylePatch { fg: example_ui::color(example_ui::CYAN), .. };
    var at = 0;
    while at < content.len {
        let byte = content[at];
        if byte == '/' && at + 1 < content.len && content[at + 1] == '/' {
            spans.push(loon::CodeSpan { line, at, content.len, comment });
            return;
        }
        if byte == '"' || byte == '\'' {
            var end = at + 1;
            while end < content.len && content[end] != byte { end += if content[end] == '\\' { 2 } else { 1 }; }
            end = min(end + 1, content.len);
            spans.push(loon::CodeSpan { line, at, end, string });
            at = end;
            continue;
        }
        if ascii::is_digit(byte) {
            var end = at;
            while end < content.len && word_byte(content[end]) { end += 1; }
            spans.push(loon::CodeSpan { line, at, end, number });
            at = end;
            continue;
        }
        if word_byte(byte) {
            var end = at;
            while end < content.len && word_byte(content[end]) { end += 1; }
            let word = content[at..end];
            var known = false;
            for name in KEYWORDS { if word == name { known = true; } }
            if known { spans.push(loon::CodeSpan { line, at, end, keyword }); }
            else if end < content.len && content[end] == '(' { spans.push(loon::CodeSpan { line, at, end, call }); }
            at = end;
            continue;
        }
        at += 1;
    }
}

struct Model {
    editor:    loon::CodeEditor&,
    query:     loon::Editor&,
    path:      u8[>..]&,
    finding:   bool   = false,
    status:    Status = Status { .. },
    clipboard: bool   = false,
}

fn say(model: Model&, text: const u8[:], color: u32 = example_ui::MUTED) {
    model.status.text.clear();
    model.status.text.append(text[..min(text.len, 120)]);
    model.status.color = color;
}

// Run the block around the caret: here that only flashes it and reports its size.
fn run_block(model: Model&, now: i64) -> bool {
    let first, end, found = loon::code_block(model.editor, model.editor.caret.line);
    if !found {
        say(model, "No block at the caret: it is on a blank line.");
        return false;
    }
    let last = end - 1;
    let flash = loon::StylePatch { bg: example_ui::color(0x2d4a3a), .. };
    loon::code_clear_decorations(model.editor, FLASH);
    loon::code_decorate(model.editor, loon::CodePosition { first, 0 }, loon::CodePosition { last, loon::code_line(model.editor, last).len },
                        flash, FLASH, 350, now);
    say(model, str("Ran lines ", first + 1, " to ", end, "."), example_ui::GREEN);
    return true;
}

fn save(model: Model&) {
    if model.path.len == 0 {
        say(model, "The sample has no file. Open one with: mise run example:editor -- FILE", example_ui::AMBER);
        return;
    }
    var text: u8[>..] = [];
    loon::code_text(model.editor, text);
    if write_file_atomic(model.path, text) {
        loon::code_mark_saved(model.editor);
        say(model, str("Saved ", text.len, " bytes."), example_ui::GREEN);
    } else { say(model, "Could not save the file.", example_ui::RED); }
}

// Handle one event. Returns false to quit, and sets `model.clipboard` when the editor copied text.
fn update(model: Model&, event: loon_terminal::Event, payload: const u8[:], now: i64) -> bool {
    let options = editor_options(model.finding, model.query.value);
    match event {
        Key value => {
            let key = value.key;
            if key.action == loon_terminal::KeyAction.Release { return true; }
            let control = key.modifiers.control && key.code == loon_terminal::KeyCode.Character;
            let letter = if control { key.scalar } else { 0 };
            if letter == 'q' { return false; }
            if model.finding {
                match key.code {
                    Escape => { model.finding = false; return true; },
                    Enter => {
                        if !loon::code_find(model.editor, model.query.value, !key.modifiers.shift, false, false) {
                            say(model, "No match.", example_ui::AMBER);
                        }
                        return true;
                    },
                    _ => {},
                }
                if loon::editor_handle(model.query, event, payload, loon::EditorOptions { max_bytes: 200, .. }) {
                    loon::code_find(model.editor, model.query.value, true, true, false);
                }
                return true;
            }
            if letter == 'f' {
                model.finding = true;
                say(model, "Find: type to search, Enter for the next match, Shift+Enter for the previous one.");
                return true;
            }
            if letter == 's' { save(model); return true; }
            if letter == 'e' || (key.code == loon_terminal::KeyCode.Enter && key.modifiers.alt) {
                run_block(model, now);
                return true;
            }
            if key.code == loon_terminal::KeyCode.Escape && !loon::code_has_selection(model.editor) {
                model.query.value.clear();
                model.query.caret = 0;
                return true;
            }
        },
        _ => {},
    }
    match loon::code_handle(model.editor, event, payload, options, now) {
        Copied => { model.clipboard = true; },
        _ => {},
    }
    return true;
}

fn paint(model: Model&, frame: loon::Frame&, now: i64) {
    loon::fill(frame, frame.area, example_ui::style(example_ui::TEXT, example_ui::BACKGROUND));
    let caret = model.editor.caret;
    let column = loon::code_display_column(model.editor, caret) + 1;
    let name = if model.path.len > 0 { model.path } else { "sample" };
    let changed = if loon::code_modified(model.editor) { " · modified" } else { "" };
    example_ui::header(frame, str("Editor · ", name, changed), str(caret.line + 1, ":", column, "  ", loon::code_line_count(model.editor), " lines"),
                       example_ui::CYAN);
    if frame.area.height < 4 { return; }
    let find_rows: i32 = if model.finding { 1 } else { 0 };
    let body = loon::Rect { 0, 1, frame.area.width, frame.area.height - 3 - find_rows };
    let options = editor_options(model.finding, model.query.value);
    // Highlight only what is visible, and mark lines that mention TODO.
    let first, end = loon::code_visible_lines(model.editor, body, options);
    var spans: loon::CodeSpan[>..] = [];
    var marks: loon::CodeMark[>..] = [];
    for line in first..end {
        let content = loon::code_line(model.editor, line);
        highlight(line, content, spans);
        if find(content, "TODO") >= 0 {
            marks.push(loon::CodeMark { line: line, glyph: "●", style: loon::StylePatch { fg: example_ui::color(example_ui::AMBER), .. } });
        }
    }
    loon::code_draw(frame, body, model.editor, options, spans, marks, now);
    let status = example_ui::row(frame.area, frame.area.height - 2 - find_rows);
    loon::fill(frame, status, example_ui::style(example_ui::TEXT, example_ui::BACKGROUND));
    loon::text(frame, status, 1, status.y, model.status.text, example_ui::style(model.status.color, example_ui::BACKGROUND));
    if model.finding {
        let bar = example_ui::row(frame.area, frame.area.height - 2);
        loon::fill(frame, bar, example_ui::style(example_ui::TEXT, example_ui::BAR));
        loon::text(frame, bar, 1, bar.y, "Find:", example_ui::style(example_ui::CYAN, example_ui::BAR, true));
        loon::editor_draw(frame, loon::Rect { 7, bar.y, max(0, bar.width - 8), 1 }, model.query, loon::EditorOptions {
            placeholder:       "text to find",
            style:             example_ui::style(example_ui::TEXT, example_ui::BAR),
            placeholder_style: example_ui::style(example_ui::MUTED, example_ui::BAR),
            ..
        });
    }
    example_ui::footer(frame, [example_ui::Hint { "Ctrl+E", "run" }, example_ui::Hint { "Ctrl+F", "find" },
                               example_ui::Hint { "Ctrl+Z", "undo" }, example_ui::Hint { "Ctrl+S", "save" },
                               example_ui::Hint { "Ctrl+Q", "quit" }]);
}

fn load(editor: loon::CodeEditor&, path: const u8[:]) -> bool {
    if path.len == 0 { return loon::code_load(editor, SAMPLE); }
    var text: u8[>..] = [];
    if file_exists(path) && !read_file(path, text) { return false; }
    return loon::code_load(editor, text);
}

// The editor's own loop, so that a copy can go to the terminal clipboard (OSC 52) right away.
fn run<Session>(session: Session&, path: const u8[:]) -> bool {
    var editor = loon::CodeEditor { .. };
    if !load(editor, path) { return false; }
    var query = loon::Editor { .. };
    var file: u8[>..] = [];
    file.append(path);
    var model = Model { editor: editor, query: query, path: file, .. };
    var decoder = loon_terminal::EventDecoder { .. };
    let capabilities = loon_terminal::probe_capabilities(session, decoder);
    var display = loon::Frame { .. };
    var frame = loon::Frame { .. };
    var payload: u8[>..] = [];
    var resize_at = clock_ns();
    loop {
        let now = clock_ns();
        let drawn = loon_terminal::draw(session, display, frame) { view => paint(model, view, now); };
        if !drawn { return false; }
        // Wake for the end of a flash, and poll the size now and then.
        let deadline = loon::code_expire_decorations(model.editor, now);
        let wait = if deadline < 0 { 500 } else { clamp((deadline - now) / 1000000 + 1, 1, 500) };
        var event = loon_terminal::read_event(session, decoder, payload, wait as i32);
        if clock_ns() >= resize_at {
            if loon_terminal::refresh_size(session) { event = loon_terminal::Event.Resize { session.options.size }; }
            resize_at = clock_ns() + 500000000;
        }
        match event {
            Closed, Error => { return false; },
            // Ctrl+C arrives as an interruption in Report mode: in an editor it copies.
            Interrupt signal => {
                if signal.kind != loon_terminal::Interruption.Interrupt { return true; }
                event = loon_terminal::Event.Key { loon_terminal::Key { code: loon_terminal::KeyCode.Character, scalar: 'c',
                                                                        modifiers: loon_terminal::Modifiers { control: true, .. }, .. } };
            },
            _ => {},
        }
        if event == loon_terminal::Event.Idle { continue; }
        if !update(model, event, payload, clock_ns()) { return true; }
        if model.clipboard {
            model.clipboard = false;
            if loon_terminal::copy_to_clipboard(session, capabilities, loon::code_clipboard(model.editor)) {
                say(model, str("Copied ", loon::code_clipboard(model.editor).len, " bytes to the clipboard."), example_ui::GREEN);
            } else {
                say(model, "Copied inside the editor (this terminal does not take clipboard writes).", example_ui::AMBER);
            }
        }
    }
}

fn preview() {
    var editor = loon::CodeEditor { .. };
    assert(loon::code_load(editor, SAMPLE));
    var query = loon::Editor { .. };
    var file: u8[>..] = [];
    var model = Model { editor: editor, query: query, path: file, .. };
    // Select a word, run the block around line 7 and put the caret on a bracket.
    loon::code_set_caret(editor, loon::CodePosition { 7, 12 });
    assert(run_block(model, 0));
    loon::code_select(editor, loon::CodePosition { 3, 6 }, loon::CodePosition { 3, 11 });
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 84, 24));
    paint(model, frame, 0);
    example_ui::print_preview(frame);
}
