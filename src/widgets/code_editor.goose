namespace loon;

import os;
import std;
import src.core.frame;
import src.core.layout;
import src.core.style;
import src.core.text;
import src.terminal.events;
import src.widgets.indicators;
import src.widgets.navigation;

// A place in a CodeEditor's text: a line index from zero and a byte offset into that line's content. The
// editor keeps its own positions on grapheme boundaries.
struct CodePosition { line: i64 = 0, column: i64 = 0 }

// Where one line's content sits in the editor's byte arena, how much room it has there, and whether the
// line ends with CRLF rather than LF. The last line has no line ending.
struct CodeLine { start: i64, length: i64, capacity: i64, crlf: bool }

// How an undo record was made, which decides whether the next keystroke joins it.
enum CodeEditKind { Other, Typing, Backspace, Delete }

// One undo record: the text at `at` that the change removed and the text it inserted, both stored in the
// editor's history arena from `text`, removed first. Records with the same group undo together.
struct CodeEdit {
    group:         i64,
    state:         i64,
    kind:          CodeEditKind,
    at:            CodePosition,
    text:          i64,
    removed:       i64,
    inserted:      i64,
    anchor_before: CodePosition,
    caret_before:  CodePosition,
    anchor_after:  CodePosition,
    caret_after:   CodePosition,
}

// A transient styled range kept by the editor, such as a flash after evaluating a block or an underlined
// diagnostic. Edits move it with the text. `expires` is a `clock_ns` deadline, or zero for none.
struct CodeDecoration {
    from:    CodePosition,
    to:      CodePosition,
    style:   StylePatch,
    id:      i32 = 0,
    expires: i64 = 0,
}

// One screen row of the last drawn view: a line and the byte range of it that the row shows.
struct CodeRow { line: i64, start: i64, end: i64 }

// A code editor: a line buffer that stays fast on large files, a caret and selection, bounded undo with
// grouping, scrolling, and an internal clipboard. Construct it with `CodeEditor { .. }` and fill it with
// `code_load`. Read `caret`, `anchor`, `revision`, `read_only` and the scroll fields directly, and set
// `read_only`; change everything else through the `code_` functions. The arrays (`bytes`, `lines`,
// `rows`, `history`, `history_text`, `decorations`, `clipboard`) are internal: they never shrink, so each
// holds stale bytes past its used length. Read text with `code_line`, `code_text`, `code_clipboard` and
// `code_decorations` instead. Because nothing shrinks, a slice a caller holds, such as `code_line` or a
// search query, may stay live across any editor call (Goose spec §5.1).
root struct CodeEditor {
    bytes:        u8[>..]             = [],
    bytes_used:   i64                 = 0,
    lines:        CodeLine[>..]       = [],
    line_slots:   i64                 = 0,
    gap_start:    i64                 = 0,
    gap_end:      i64                 = 0,
    garbage:      i64                 = 0,
    size:         i64                 = 0,
    crlf:         bool                = false,
    anchor:       CodePosition        = CodePosition { .. },
    caret:        CodePosition        = CodePosition { .. },
    preferred_x:  i64                 = -1,
    read_only:    bool                = false,
    revision:     i64                 = 0,
    scroll_line:  i64                 = 0,
    scroll_row:   i64                 = 0,
    scroll_x:     i64                 = 0,
    follow:       bool                = true,
    view:         Rect                = Rect { .. },
    gutter:       Rect                = Rect { .. },
    bar:          Rect                = Rect { .. },
    wrap:         bool                = false,
    tab_width:    i32                 = 4,
    rows:         CodeRow[>..]        = [],
    row_count:    i64                 = 0,
    rows_for:     i64                 = -1,
    rows_line:    i64                 = 0,
    rows_row:     i64                 = 0,
    history:      CodeEdit[>..]       = [],
    edit_count:   i64                 = 0,
    history_text: u8[>..]             = [],
    history_size: i64                 = 0,
    history_at:   i64                 = 0,
    group:        i64                 = 0,
    merge:        bool                = false,
    state_count:  i64                 = 0,
    state:        i64                 = 0,
    base_state:   i64                 = 0,
    saved_state:  i64                 = 0,
    decorations:  CodeDecoration[>..] = [],
    decorated:    i64                 = 0,
    clipboard:    u8[>..]             = [],
    copied:       i64                 = 0,
    click_ns:     i64                 = 0,
    click_x:      i32                 = -1,
    click_y:      i32                 = -1,
    clicks:       i32                 = 0,
    dragging:     bool                = false,
    dragging_bar: bool                = false,
}

// Caller-supplied style for a byte range of one line, for syntax highlighting. `end` past the line's
// length reaches its end. Pass spans sorted by line for the fast lookup; within a line later spans win.
struct CodeSpan {
    line:  i64,
    start: i64,
    end:   i64,
    style: StylePatch,
}

// A caller-supplied gutter mark for one line, such as an error or a changed-line marker. `glyph` is one
// cell wide and shows in the mark column (`CodeEditorOptions.marks`); `row` patches the whole text row.
struct CodeMark {
    line:  i64,
    glyph: const u8[:] = "",
    style: StylePatch  = StylePatch { .. },
    row:   StylePatch  = StylePatch { .. },
}

const NO_CODE_SPANS: CodeSpan[0] = [];
const NO_CODE_MARKS: CodeMark[0] = [];

// Caret motions for `code_move` and `code_delete`.
enum CodeMotion { Left, Right, WordLeft, WordRight, Up, Down, LineStart, LineEnd, PageUp, PageDown, DocumentStart, DocumentEnd }

// What `code_handle` did with an event: nothing, moved or scrolled, changed the text, or copied text that
// `code_clipboard` now gives, for the application to place (see `loon_terminal::copy_to_clipboard`).
enum CodeAction { Ignored, Handled, Edited, Copied }

// How a code editor behaves and looks. Pass the same options to `code_handle`, `code_draw` and the editing
// functions.
struct CodeEditorOptions {
    tab_width:       i32         = 4,
    soft_tabs:       bool        = true,
    wrap:            bool        = false,
    auto_indent:     bool        = true,
    line_numbers:    bool        = true,
    marks:           bool        = false,
    scrollbar:       bool        = true,
    focused:         bool        = true,
    max_bytes:       i64         = 67108864,
    undo_steps:      i64         = 1000,
    undo_bytes:      i64         = 16777216,
    wheel_lines:     i32         = 3,
    double_click_ms: i64         = 400,
    comment_prefix:  const u8[:] = "",
    search:          const u8[:] = "",
    search_case:     bool        = true,
    brackets:        bool        = true,
    style:           Style       = Style { .. },
    gutter_style:    Style       = Style { dim: true, .. },
    gutter_current:  StylePatch  = StylePatch { dim: Toggle.Off, bold: Toggle.On, .. },
    current_line:    StylePatch  = StylePatch { .. },
    selection:       StylePatch  = StylePatch { reverse: Toggle.On, .. },
    match_style:     StylePatch  = StylePatch { underline: Toggle.On, .. },
    bracket_style:   StylePatch  = StylePatch { bold: Toggle.On, underline: Toggle.On, .. },
    scrollbar_style: Scrollbar   = Scrollbar { .. },
}

// ---------------------------------------------------------------------------------------------------------
// Line buffer

// Store `value` at index `used` of a grow-only array, pushing when the array is not that long yet.
fn detail_code_add<A, T>(array: A&, used: i64&, value: T) {
    if used < array.len { array[used] = value; } else { array.push(value); }
    used += 1;
}

// Copy `data` to index `used` of a byte array, growing it as needed. `data` may lie in the same array.
fn detail_code_add_bytes(array: u8[>..]&, used: i64&, data: const u8[:]) {
    let end = used + data.len;
    if array.len < end { array.push_n(0, end - array.len); }
    array[used..end].move_from(data);
    used = end;
}

fn detail_code_count(editor: const CodeEditor&) -> i64 { editor.line_slots - (editor.gap_end - editor.gap_start) }

fn detail_code_slot(editor: const CodeEditor&, line: i64) -> i64 {
    if line < editor.gap_start { line } else { line + editor.gap_end - editor.gap_start }
}

fn detail_code_ready(editor: CodeEditor&) {
    if detail_code_count(editor) == 0 {
        editor.line_slots = 0;
        detail_code_add(editor.lines, editor.line_slots, CodeLine { editor.bytes_used, 0, 0, false });
        editor.gap_start = 1;
        editor.gap_end = 1;
    }
}

// Number of lines; an empty document has one empty line.
fn code_line_count(editor: const CodeEditor&) -> i64 { max(1, detail_code_count(editor)) }

// The content of a line without its line ending, or "" for a line outside the document.
fn code_line(editor: const CodeEditor&, line: i64) -> const u8[:] {
    if line < 0 || line >= detail_code_count(editor) { return ""; }
    let record = editor.lines[detail_code_slot(editor, line)];
    return editor.bytes[record.start..record.start + record.length];
}

// The line ending after a line as stored: "\r\n", "\n", or "" for the last line.
fn code_line_ending(editor: const CodeEditor&, line: i64) -> const u8[:] {
    if line < 0 || line + 1 >= detail_code_count(editor) { return ""; }
    return if editor.lines[detail_code_slot(editor, line)].crlf { "\r\n" } else { "\n" };
}

fn detail_code_record(editor: CodeEditor&, line: i64) -> CodeLine& { editor.lines[detail_code_slot(editor, line)] }

// Make the gap start at line `at`.
fn detail_code_move_gap(editor: CodeEditor&, at: i64) {
    let start = editor.gap_start;
    let end = editor.gap_end;
    if at < start {
        let count = start - at;
        editor.lines[end - count..end].move_from(editor.lines[at..start]);
        editor.gap_start = at;
        editor.gap_end = end - count;
    } else if at > start {
        let count = at - start;
        editor.lines[start..start + count].move_from(editor.lines[end..end + count]);
        editor.gap_start = at;
        editor.gap_end = end + count;
    }
}

// Make room in the gap for `count` more lines.
fn detail_code_reserve(editor: CodeEditor&, count: i64) {
    if editor.gap_end - editor.gap_start >= count { return; }
    let extra = max(count, max(64, detail_code_count(editor) / 8));
    let old = editor.line_slots;
    if editor.lines.len < old + extra { editor.lines.push_n(CodeLine { 0, 0, 0, false }, old + extra - editor.lines.len); }
    if old > editor.gap_end { editor.lines[editor.gap_end + extra..old + extra].move_from(editor.lines[editor.gap_end..old]); }
    editor.gap_end += extra;
    editor.line_slots = old + extra;
}

// Room for `length` bytes at the end of the arena, with slack for typing unless `slack` is false.
fn detail_code_alloc(editor: CodeEditor&, length: i64, slack: bool = true) -> i64, i64 {
    let capacity = if slack { length + length / 2 + 16 } else { length };
    let start = editor.bytes_used;
    if editor.bytes.len < start + capacity { editor.bytes.push_n(0, start + capacity - editor.bytes.len); }
    editor.bytes_used = start + capacity;
    return start, capacity;
}

// Write `content` as the content of line `line`, in place when it fits.
fn detail_code_store(editor: CodeEditor&, line: i64, content: const u8[:], slack: bool = true) {
    let slot = detail_code_slot(editor, line);
    let record = editor.lines[slot];
    if content.len <= record.capacity {
        editor.bytes[record.start..record.start + content.len].copy_into(content);
        editor.lines[slot].length = content.len;
        return;
    }
    editor.garbage += record.capacity;
    let start, capacity = detail_code_alloc(editor, content.len, slack);
    editor.bytes[start..start + content.len].copy_into(content);
    editor.lines[slot] = CodeLine { start, content.len, capacity, record.crlf };
}

// Copy every live line into a fresh arena once more than half of it is unused.
fn detail_code_compact(editor: CodeEditor&) {
    if editor.garbage < 1048576 || editor.garbage * 2 < editor.bytes_used { return; }
    var packed: u8[>..] = [];
    let count = detail_code_count(editor);
    for line in count {
        let slot = detail_code_slot(editor, line);
        let record = editor.lines[slot];
        let start = packed.len;
        packed.append(editor.bytes[record.start..record.start + record.length]);
        // A little room to type in, never more than the line itself, so that packing never grows the arena.
        let slack = min(8, record.length);
        packed.push_n(0, slack);
        editor.lines[slot] = CodeLine { start, record.length, record.length + slack, record.crlf };
    }
    if editor.bytes.len < packed.len { editor.bytes.push_n(0, packed.len - editor.bytes.len); }
    editor.bytes[0..packed.len].copy_into(packed);
    editor.bytes_used = packed.len;
    editor.garbage = 0;
}

fn detail_code_reset(editor: CodeEditor&) {
    editor.bytes_used = 0;
    editor.line_slots = 0;
    editor.gap_start = 0;
    editor.gap_end = 0;
    editor.garbage = 0;
    editor.size = 0;
    editor.crlf = false;
    editor.anchor = CodePosition { .. };
    editor.caret = CodePosition { .. };
    editor.preferred_x = -1;
    editor.scroll_line = 0;
    editor.scroll_row = 0;
    editor.scroll_x = 0;
    editor.follow = true;
    editor.row_count = 0;
    editor.edit_count = 0;
    editor.history_size = 0;
    editor.history_at = 0;
    editor.merge = false;
    editor.dragging = false;
    editor.dragging_bar = false;
    editor.decorated = 0;
}

// Replace the whole document with `text`, keeping every byte: line endings (LF or CRLF, per line), a
// missing or present final newline, tabs, control characters and invalid UTF-8 come back unchanged from
// `code_text`. Only LF breaks lines: a CR right before it makes that line's ending CRLF, and any other CR
// (as in old Mac files) is a character of the line, drawn as a replacement glyph. New line breaks use
// CRLF when the first line ends with CRLF. Clears the selection, undo history and decorations
// and counts as saved. False, with the editor unchanged, when `text` is longer than `options.max_bytes`.
fn code_load(editor: CodeEditor&, text: const u8[:], options: CodeEditorOptions = CodeEditorOptions { .. }) -> bool {
    if text.len > options.max_bytes { return false; }
    detail_code_reset(editor);
    // The text may be a view of the editor's own storage: copy it to the arena's start, overlap and all.
    detail_code_add_bytes(editor.bytes, editor.bytes_used, text);
    let newline = byte_set("\n");
    var at = 0;
    var first = true;
    loop {
        let found = find_any(editor.bytes[at..text.len], newline);
        if found < 0 {
            detail_code_add(editor.lines, editor.line_slots, CodeLine { at, text.len - at, text.len - at, false });
            break;
        }
        let end = at + found;
        let crlf = end > at && editor.bytes[end - 1] == '\r';
        if first { editor.crlf = crlf; first = false; }
        let length = if crlf { end - 1 - at } else { end - at };
        detail_code_add(editor.lines, editor.line_slots, CodeLine { at, length, end + 1 - at, crlf });
        at = end + 1;
    }
    editor.gap_start = editor.line_slots;
    editor.gap_end = editor.line_slots;
    editor.size = text.len;
    editor.revision += 1;
    editor.state_count += 1;
    editor.state = editor.state_count;
    editor.base_state = editor.state;
    editor.saved_state = editor.state;
    return true;
}

// The whole document with its original line endings, replacing `out`.
fn code_text(editor: const CodeEditor&, out: u8[>..]&) {
    out.clear();
    let count = detail_code_count(editor);
    for line in count {
        out.append(code_line(editor, line));
        out.append(code_line_ending(editor, line));
    }
}

fn detail_code_less(a: CodePosition, b: CodePosition) -> bool { a.line < b.line || (a.line == b.line && a.column < b.column) }

fn detail_code_order(a: CodePosition, b: CodePosition) -> CodePosition, CodePosition {
    if detail_code_less(b, a) { return b, a; }
    return a, b;
}

// Clamp a position into the document, onto a grapheme boundary at or before it.
fn code_clamp(editor: const CodeEditor&, position: CodePosition) -> CodePosition {
    let line = clamp(position.line, 0, code_line_count(editor) - 1);
    let content = code_line(editor, line);
    let column = clamp(position.column, 0, content.len);
    if column == content.len || column == 0 { return CodePosition { line, column }; }
    let previous = detail_code_previous(content, column);
    if detail_code_next(content, previous) == column { return CodePosition { line, column }; }
    return CodePosition { line, previous };
}

// A position inside the document on a grapheme boundary: a column inside a cluster moves to its end. Edits
// can join a character with a combining mark, ZWJ, variation selector or skin-tone modifier that follows
// it (typing before one, deleting a tab or line break before one); the caret then goes after the whole
// cluster.
fn detail_code_snap(editor: const CodeEditor&, position: CodePosition) -> CodePosition {
    let line = clamp(position.line, 0, code_line_count(editor) - 1);
    let content = code_line(editor, line);
    let column = clamp(position.column, 0, content.len);
    if column == content.len || column == 0 { return CodePosition { line, column }; }
    let previous = detail_code_previous(content, column);
    let next = detail_code_next(content, previous);
    return CodePosition { line, if next >= column { next } else { column } };
}

// Put the caret and anchor back on grapheme boundaries after an edit.
fn detail_code_settle(editor: CodeEditor&) {
    editor.anchor = detail_code_snap(editor, editor.anchor);
    editor.caret = detail_code_snap(editor, editor.caret);
}

// Text between two positions in document order, with the stored line endings, or with "\n" for every
// break when `lf` is true. Replaces `out`.
fn code_range_text(editor: const CodeEditor&, from: CodePosition, to: CodePosition, out: u8[>..]&, lf: bool = false) {
    out.clear();
    let a, b = detail_code_order(code_clamp(editor, from), code_clamp(editor, to));
    for line in a.line..b.line + 1 {
        let content = code_line(editor, line);
        let start = if line == a.line { a.column } else { 0 };
        let end = if line == b.line { b.column } else { content.len };
        out.append(content[start..end]);
        if line < b.line { out.append(if lf { "\n" } else { code_line_ending(editor, line) }); }
    }
}

// Lines `first` up to but not including `end`, each followed by its ending except the last one requested.
fn code_lines_text(editor: const CodeEditor&, first: i64, end: i64, out: u8[>..]&, lf: bool = false) {
    let last = min(end, code_line_count(editor)) - 1;
    if last < first { out.clear(); return; }
    code_range_text(editor, CodePosition { first, 0 }, CodePosition { last, code_line(editor, last).len }, out, lf);
}

// Edits and the undo history carry text in an exact internal form: line content bytes as stored, and each
// line break as '\n' followed by one flag byte, 0 for LF and 1 for CRLF. Content never holds '\n', so the
// form reads back to the same lines and endings whatever CR bytes the content holds.
fn detail_code_push_break(out: u8[>..]&, crlf: bool) {
    out.push('\n');
    out.push(if crlf { 1 } else { 0 });
}

// The text between two positions in the internal form, exactly: the positions are not moved.
fn detail_code_raw_range(editor: const CodeEditor&, a: CodePosition, b: CodePosition, out: u8[>..]&) {
    out.clear();
    for line in a.line..b.line + 1 {
        let content = code_line(editor, line);
        let start = if line == a.line { a.column } else { 0 };
        let end = if line == b.line { b.column } else { content.len };
        out.append(content[start..end]);
        if line < b.line { detail_code_push_break(out, editor.lines[detail_code_slot(editor, line)].crlf); }
    }
}

// The bytes `code_text` gives for the ordered range `a`..`b`.
fn detail_code_range_size(editor: const CodeEditor&, a: CodePosition, b: CodePosition) -> i64 {
    var size = 0;
    for line in a.line..b.line + 1 {
        let start = if line == a.line { a.column } else { 0 };
        let end = if line == b.line { b.column } else { code_line(editor, line).len };
        size += end - start;
        if line < b.line { size += code_line_ending(editor, line).len; }
    }
    return size;
}

// The bytes `code_text` gives for text in the internal form.
fn detail_code_raw_size(raw: const u8[:]) -> i64 {
    var size = raw.len;
    var at = 0;
    while at < raw.len {
        if raw[at] == '\n' {
            if raw[at + 1] == 0 { size -= 1; }
            at += 2;
        } else { at += 1; }
    }
    return size;
}

// Real bytes in the internal form, as `code_load` reads them: LF breaks lines, CR LF is a CRLF break, and
// every other byte, a lone CR included, is content.
fn detail_code_encode(text: const u8[:], out: u8[>..]&) {
    out.clear();
    var at = 0;
    while at < text.len {
        let found = find(text[at..], "\n");
        if found < 0 {
            out.append(text[at..]);
            return;
        }
        let end = at + found;
        let crlf = end > at && text[end - 1] == '\r';
        out.append(text[at..if crlf { end - 1 } else { end }]);
        detail_code_push_break(out, crlf);
        at = end + 1;
    }
}

// Where text in the internal form ends when it is inserted at `at`.
fn detail_code_end(at: CodePosition, inserted: const u8[:]) -> CodePosition {
    var breaks = 0;
    var last = -1;
    var i = 0;
    while i < inserted.len {
        if inserted[i] == '\n' {
            breaks += 1;
            last = i + 1;
            i += 2;
        } else { i += 1; }
    }
    if breaks == 0 { return CodePosition { at.line, at.column + inserted.len }; }
    return CodePosition { at.line + breaks, inserted.len - last - 1 };
}

// Move a position kept across an edit that replaced `from`..`to` with text ending at `end`.
fn detail_code_shift(position: CodePosition, from: CodePosition, to: CodePosition, end: CodePosition) -> CodePosition {
    if detail_code_less(position, from) || position == from { return position; }
    if detail_code_less(position, to) { return end; }
    if position.line == to.line { return CodePosition { end.line, end.column + position.column - to.column }; }
    return CodePosition { position.line + end.line - to.line, position.column };
}

// The buffer operation under every edit: replace `from`..`to` (ordered, inside the document) with `raw`, in
// the internal form. Returns where the inserted text ends.
fn detail_code_replace(editor: CodeEditor&, from: CodePosition, to: CodePosition, raw: const u8[:]) -> CodePosition {
    detail_code_ready(editor);
    let tail_crlf = detail_code_record(editor, to.line).crlf;
    let removed = detail_code_range_size(editor, from, to);
    // The first new line is the kept prefix and the inserted text up to its first break; the last one is
    // the inserted text's last part and the suffix of the last replaced line.
    var prefix: u8[>..] = [];
    prefix.append(code_line(editor, from.line)[..from.column]);
    var suffix: u8[>..] = [];
    suffix.append(code_line(editor, to.line)[to.column..]);
    var breaks = 0;
    var scan = 0;
    while scan < raw.len {
        if raw[scan] == '\n' {
            breaks += 1;
            scan += 2;
        } else { scan += 1; }
    }
    // Drop the removed lines after the first one and open room for the inserted ones.
    let dropped = to.line - from.line;
    for line in from.line + 1..to.line + 1 { editor.garbage += detail_code_record(editor, line).capacity; }
    if dropped > 0 {
        detail_code_move_gap(editor, from.line + 1);
        editor.gap_end += dropped;
    }
    if breaks > 0 {
        detail_code_move_gap(editor, from.line + 1);
        detail_code_reserve(editor, breaks);
    }
    // Walk the inserted text a part at a time.
    var content: u8[>..] = [];
    var line = from.line;
    var at = 0;
    var first = true;
    loop {
        var stop = at;
        while stop < raw.len && raw[stop] != '\n' { stop += 1; }
        let last = stop == raw.len;
        let crlf = !last && raw[stop + 1] == 1;
        if !first {
            // A new line from the gap.
            editor.lines[editor.gap_start] = CodeLine { editor.bytes_used, 0, 0, false };
            editor.gap_start += 1;
            line += 1;
        }
        content.clear();
        if first { content.append(prefix); }
        content.append(raw[at..stop]);
        let column = content.len;
        if last { content.append(suffix); }
        // Lines in the middle of a large insertion get no room to grow: only the ends are typed into.
        detail_code_store(editor, line, content, first || last);
        detail_code_record(editor, line).crlf = if last { tail_crlf } else { crlf };
        if last {
            editor.size += detail_code_raw_size(raw) - removed;
            editor.revision += 1;
            let end = CodePosition { line, column };
            // Keep decorations attached to their text.
            var kept = 0;
            for i in editor.decorated {
                var decoration = editor.decorations[i];
                decoration.from = detail_code_shift(decoration.from, from, to, end);
                decoration.to = detail_code_shift(decoration.to, from, to, end);
                if decoration.from != decoration.to || decoration.expires != 0 {
                    editor.decorations[kept] = decoration;
                    kept += 1;
                }
            }
            editor.decorated = kept;
            detail_code_compact(editor);
            return end;
        }
        first = false;
        at = stop + 2;
    }
}

// ---------------------------------------------------------------------------------------------------------
// Graphemes, columns and words within a line

fn detail_code_next(content: const u8[:], at: i64) -> i64 {
    if at >= content.len { return content.len; }
    return detail_grapheme(content, at).end;
}

// A position at or before `at - 1` that starts a grapheme cluster: an ASCII byte after an ASCII byte always
// does. Far from one, the line start.
fn detail_code_restart(content: const u8[:], at: i64) -> i64 {
    var p = at - 1;
    var steps = 0;
    while p > 0 && steps < 256 {
        if content[p] < 0x80 && content[p - 1] < 0x80 { return p; }
        p -= 1;
        steps += 1;
    }
    return 0;
}

fn detail_code_previous(content: const u8[:], at: i64) -> i64 {
    if at <= 0 { return 0; }
    var position = detail_code_restart(content, at);
    loop {
        let next = detail_code_next(content, position);
        if next >= at { return position; }
        position = next;
    }
}

// The display width of the grapheme at `at` when it starts at column `x`.
fn detail_code_cell(content: const u8[:], at: i64, x: i64, tab: i64) -> i64, i64 {
    let byte = content[at];
    if byte == '\t' { return at + 1, tab - x % tab; }
    // Other control characters, such as a lone CR, take one cell and show as a replacement glyph.
    if byte < 32 || byte == 127 { return at + 1, 1; }
    if byte >= 32 && byte < 127 && (at + 1 == content.len || content[at + 1] < 128) { return at + 1, 1; }
    let grain = detail_grapheme(content, at);
    return grain.end, grain.width;
}

// Display column of byte `to` in a line, with tabs expanded.
fn detail_code_x(content: const u8[:], to: i64, tab: i64) -> i64 {
    var x = 0;
    var at = 0;
    let limit = min(to, content.len);
    while at < limit {
        let next, width = detail_code_cell(content, at, x, tab);
        x += width;
        at = next;
    }
    return x;
}

// The boundary in `start`..`end` before the glyph that covers display column `target` (counted from
// `start`), or after it when `nearest` and the target is in its right half; `end` past the last glyph.
fn detail_code_at_x(content: const u8[:], start: i64, end: i64, target: i64, tab: i64, nearest: bool = false) -> i64 {
    var x = 0;
    var at = start;
    while at < end {
        let next, width = detail_code_cell(content, at, x, tab);
        if target < x + width {
            return if nearest && width > 1 && target - x >= (width + 1) / 2 { next } else { at };
        }
        x += width;
        at = next;
    }
    return end;
}

// 0 for spaces and tabs, 1 for word characters (letters, digits, `_` and any non-ASCII), 2 for punctuation.
fn detail_code_class(content: const u8[:], at: i64) -> i32 {
    let byte = content[at];
    if byte == ' ' || byte == '\t' { return 0; }
    if byte >= 128 || byte == '_' || ascii::is_alnum(byte) { return 1; }
    return 2;
}

fn detail_code_indent_end(content: const u8[:]) -> i64 {
    var at = 0;
    while at < content.len && (content[at] == ' ' || content[at] == '\t') { at += 1; }
    return at;
}

fn detail_code_blank(content: const u8[:]) -> bool { detail_code_indent_end(content) == content.len }

fn detail_code_word_right(editor: const CodeEditor&, position: CodePosition) -> CodePosition {
    let content = code_line(editor, position.line);
    if position.column >= content.len {
        if position.line + 1 < code_line_count(editor) { return CodePosition { position.line + 1, 0 }; }
        return position;
    }
    var at = position.column;
    while at < content.len && detail_code_class(content, at) == 0 { at = detail_code_next(content, at); }
    if at < content.len {
        let kind = detail_code_class(content, at);
        while at < content.len && detail_code_class(content, at) == kind { at = detail_code_next(content, at); }
    }
    return CodePosition { position.line, at };
}

fn detail_code_word_left(editor: const CodeEditor&, position: CodePosition) -> CodePosition {
    let content = code_line(editor, position.line);
    if position.column == 0 {
        if position.line > 0 { return CodePosition { position.line - 1, code_line(editor, position.line - 1).len }; }
        return position;
    }
    var at = position.column;
    while at > 0 && detail_code_class(content, detail_code_previous(content, at)) == 0 { at = detail_code_previous(content, at); }
    if at > 0 {
        let kind = detail_code_class(content, detail_code_previous(content, at));
        while at > 0 && detail_code_class(content, detail_code_previous(content, at)) == kind {
            at = detail_code_previous(content, at);
        }
    }
    return CodePosition { position.line, at };
}

// The run of same-class characters around a position: a word, a run of punctuation or of spaces.
fn code_word_at(editor: const CodeEditor&, position: CodePosition) -> CodePosition, CodePosition {
    let at = code_clamp(editor, position);
    let content = code_line(editor, at.line);
    if content.len == 0 { return at, at; }
    let probe = if at.column < content.len { at.column } else { detail_code_previous(content, at.column) };
    let kind = detail_code_class(content, probe);
    var start = probe;
    while start > 0 && detail_code_class(content, detail_code_previous(content, start)) == kind {
        start = detail_code_previous(content, start);
    }
    var end = probe;
    while end < content.len && detail_code_class(content, end) == kind { end = detail_code_next(content, end); }
    return CodePosition { at.line, start }, CodePosition { at.line, end };
}

// ---------------------------------------------------------------------------------------------------------
// Soft wrap

// Byte offsets where each screen row of a wrapped line starts (the first is 0). Rows break after the last
// space that fits, or between graphemes when a word is wider than the row.
fn detail_code_rows(content: const u8[:], width: i64, tab: i64, starts: i64[>..]&) {
    starts.clear();
    starts.push(0);
    if width <= 0 { return; }
    var row = 0;
    var x = 0;
    var at = 0;
    var space_end = -1;
    while at < content.len {
        let next, cells = detail_code_cell(content, at, x, tab);
        if x + cells > width && x > 0 {
            if space_end > row && space_end <= at {
                row = space_end;
                x = 0;
                var walk = row;
                while walk < at {
                    let after, w = detail_code_cell(content, walk, x, tab);
                    x += w;
                    walk = after;
                }
            } else {
                row = at;
                x = 0;
            }
            starts.push(row);
            space_end = -1;
            continue;
        }
        if content[at] == ' ' || content[at] == '\t' { space_end = next; }
        x += cells;
        at = next;
    }
}

fn detail_code_row_of(starts: const i64[:], column: i64) -> i64 {
    var row = 0;
    while row + 1 < starts.len && starts[row + 1] <= column { row += 1; }
    return row;
}

fn detail_code_row_count(editor: const CodeEditor&, line: i64, width: i64, starts: i64[>..]&) -> i64 {
    if !editor.wrap { return 1; }
    detail_code_rows(code_line(editor, line), width, editor.tab_width, starts);
    return starts.len;
}

// ---------------------------------------------------------------------------------------------------------
// Caret, selection and motion

// The caret: where typing goes and the moving end of the selection.
fn code_caret(editor: const CodeEditor&) -> CodePosition { editor.caret }

// The selection in document order; both ends are the caret when nothing is selected.
fn code_selection(editor: const CodeEditor&) -> CodePosition, CodePosition { return detail_code_order(editor.anchor, editor.caret); }

// True when some text is selected.
fn code_has_selection(editor: const CodeEditor&) -> bool { editor.anchor != editor.caret }

// Display column of a position, with tabs expanded to `tab_width` and wide glyphs counting two.
fn code_display_column(editor: const CodeEditor&, position: CodePosition, tab_width: i32 = 4) -> i64 {
    let at = code_clamp(editor, position);
    return detail_code_x(code_line(editor, at.line), at.column, max(1, tab_width));
}

fn detail_code_set(editor: CodeEditor&, position: CodePosition, extend: bool) {
    editor.caret = position;
    if !extend { editor.anchor = position; }
    editor.follow = true;
    editor.merge = false;
}

// Move the caret to a position (clamped onto the text). With `extend` the selection keeps its anchor.
fn code_set_caret(editor: CodeEditor&, position: CodePosition, extend: bool = false) {
    detail_code_set(editor, code_clamp(editor, position), extend);
    editor.preferred_x = -1;
}

// Select from `from` to `to`; the caret ends at `to`.
fn code_select(editor: CodeEditor&, from: CodePosition, to: CodePosition) {
    editor.anchor = code_clamp(editor, from);
    detail_code_set(editor, code_clamp(editor, to), true);
    editor.preferred_x = -1;
}

// Select the whole document.
fn code_select_all(editor: CodeEditor&) {
    let last = code_line_count(editor) - 1;
    code_select(editor, CodePosition { .. }, CodePosition { last, code_line(editor, last).len });
}

fn detail_code_vertical(editor: CodeEditor&, from: CodePosition, delta: i64, options: CodeEditorOptions) -> CodePosition {
    let tab = max(1, options.tab_width) as i64;
    let count = code_line_count(editor);
    let content = code_line(editor, from.line);
    if !options.wrap || editor.view.width <= 0 {
        if editor.preferred_x < 0 { editor.preferred_x = detail_code_x(content, from.column, tab); }
        let line = from.line + delta;
        if line < 0 { return CodePosition { 0, 0 }; }
        if line >= count { return CodePosition { count - 1, code_line(editor, count - 1).len }; }
        let target = code_line(editor, line);
        return CodePosition { line, detail_code_at_x(target, 0, target.len, editor.preferred_x, tab) };
    }
    // Move by screen rows of wrapped lines.
    let width = editor.view.width as i64;
    var starts: i64[>..] = [];
    detail_code_rows(content, width, tab, starts);
    var row = detail_code_row_of(starts, from.column);
    if editor.preferred_x < 0 { editor.preferred_x = detail_code_x(content[starts[row]..], from.column - starts[row], tab); }
    var line = from.line;
    var steps = abs(delta);
    while steps > 0 {
        if delta > 0 {
            if row + 1 < starts.len { row += 1; }
            else if line + 1 < count {
                line += 1;
                detail_code_rows(code_line(editor, line), width, tab, starts);
                row = 0;
            } else { return CodePosition { line, code_line(editor, line).len }; }
        } else {
            if row > 0 { row -= 1; }
            else if line > 0 {
                line -= 1;
                detail_code_rows(code_line(editor, line), width, tab, starts);
                row = starts.len - 1;
            } else { return CodePosition { 0, 0 }; }
        }
        steps -= 1;
    }
    let target = code_line(editor, line);
    let start = starts[row];
    let end = if row + 1 < starts.len { starts[row + 1] } else { target.len };
    var column = start + detail_code_at_x(target[start..], 0, end - start, editor.preferred_x, tab);
    // A caret at a soft break belongs to the next row, so stay before the last glyph of a full row.
    if column == end && row + 1 < starts.len && column > start { column = detail_code_previous(target, column); }
    return CodePosition { line, column };
}

// Where a motion takes the caret from its current place.
fn detail_code_target(editor: CodeEditor&, motion: CodeMotion, options: CodeEditorOptions) -> CodePosition {
    let caret = editor.caret;
    let content = code_line(editor, caret.line);
    let count = code_line_count(editor);
    let page = max(1, (editor.view.height as i64) - 1);
    return match motion {
        Left => {
            if caret.column > 0 { CodePosition { caret.line, detail_code_previous(content, caret.column) } }
            else if caret.line > 0 { CodePosition { caret.line - 1, code_line(editor, caret.line - 1).len } }
            else { caret }
        },
        Right => {
            if caret.column < content.len { CodePosition { caret.line, detail_code_next(content, caret.column) } }
            else if caret.line + 1 < count { CodePosition { caret.line + 1, 0 } }
            else { caret }
        },
        WordLeft => detail_code_word_left(editor, caret),
        WordRight => detail_code_word_right(editor, caret),
        Up => detail_code_vertical(editor, caret, -1, options),
        Down => detail_code_vertical(editor, caret, 1, options),
        PageUp => detail_code_vertical(editor, caret, -page, options),
        PageDown => detail_code_vertical(editor, caret, page, options),
        LineStart => {
            // Smart Home: the first non-blank character, then the line start. A ZWJ or combining mark after the
            // indent joins the last space, so the indent ends before that cluster.
            let indent = code_clamp(editor, CodePosition { caret.line, detail_code_indent_end(content) }).column;
            CodePosition { caret.line, if caret.column == indent { 0 } else { indent } }
        },
        LineEnd => CodePosition { caret.line, content.len },
        DocumentStart => CodePosition { .. },
        DocumentEnd => CodePosition { count - 1, code_line(editor, count - 1).len },
    };
}

// Move the caret. With `extend` the selection grows from its anchor; without it a selection collapses
// (Left and Right collapse it to its start or end without moving further). Page motions also scroll the
// view by a page, keeping the caret's row on screen.
fn code_move(editor: CodeEditor&, motion: CodeMotion, extend: bool = false,
             options: CodeEditorOptions = CodeEditorOptions { .. }) {
    detail_code_ready(editor);
    let vertical = motion == CodeMotion.Up || motion == CodeMotion.Down || motion == CodeMotion.PageUp
                   || motion == CodeMotion.PageDown;
    if !vertical { editor.preferred_x = -1; }
    if !extend && code_has_selection(editor) && (motion == CodeMotion.Left || motion == CodeMotion.Right) {
        let start, end = code_selection(editor);
        detail_code_set(editor, if motion == CodeMotion.Left { start } else { end }, false);
        return;
    }
    let before = editor.caret.line;
    let target = code_clamp(editor, detail_code_target(editor, motion, options));
    if motion == CodeMotion.PageUp || motion == CodeMotion.PageDown {
        let top, _row = detail_code_max_top(editor, max(1, editor.view.height as i64));
        editor.scroll_line = clamp(editor.scroll_line + target.line - before, 0, top);
        editor.scroll_row = 0;
    }
    detail_code_set(editor, target, extend);
}

// ---------------------------------------------------------------------------------------------------------
// Undo history

// Remember the selection an edit left, so that redo restores it.
fn detail_code_after(editor: CodeEditor&) {
    if editor.history_at == 0 || editor.history_at != editor.edit_count { return; }
    let index = editor.history_at - 1;
    editor.history[index].anchor_after = editor.anchor;
    editor.history[index].caret_after = editor.caret;
}

// Start a new undo step: the edits until the next call undo together.
fn detail_code_begin(editor: CodeEditor&) {
    editor.group += 1;
    editor.merge = false;
}

// Drop the oldest steps while the history is over its limits.
fn detail_code_trim(editor: CodeEditor&, options: CodeEditorOptions) {
    let steps = max(1, options.undo_steps);
    let bytes = max(0, options.undo_bytes);
    let count = editor.edit_count;
    if count <= steps && editor.history_size <= bytes { return; }
    var groups = 0;
    var previous = -1;
    for i in count {
        if editor.history[i].group != previous { groups += 1; previous = editor.history[i].group; }
    }
    if groups <= steps && editor.history_size <= bytes { return; }
    // Keep three quarters of the limits so trimming is rare.
    let keep_steps = max(1, steps * 3 / 4);
    let keep_bytes = bytes * 3 / 4;
    var cut = 0;
    var remaining_groups = groups;
    var remaining_bytes = editor.history_size;
    let newest = editor.history[count - 1].group;
    while cut < count && (remaining_groups > keep_steps || remaining_bytes > keep_bytes) {
        let group = editor.history[cut].group;
        if group == newest { break; }
        while cut < count && editor.history[cut].group == group {
            remaining_bytes -= editor.history[cut].removed + editor.history[cut].inserted;
            cut += 1;
        }
        remaining_groups -= 1;
    }
    if cut == 0 { return; }
    let text_cut = editor.history[cut].text;
    editor.base_state = editor.history[cut - 1].state;
    let kept = count - cut;
    editor.history[0..kept].move_from(editor.history[cut..count]);
    editor.edit_count = kept;
    for i in kept { editor.history[i].text -= text_cut; }
    let kept_text = editor.history_size - text_cut;
    editor.history_text[0..kept_text].move_from(editor.history_text[text_cut..editor.history_size]);
    editor.history_size = kept_text;
    editor.history_at = max(0, editor.history_at - cut);
}

// Replace `from`..`to` with `raw` and record it for undo. `kind` lets a keystroke join the previous record.
fn detail_code_edit(editor: CodeEditor&, from: CodePosition, to: CodePosition, raw: const u8[:], kind: CodeEditKind,
                    options: CodeEditorOptions) -> CodePosition {
    let a, b = detail_code_order(from, to);
    // Discard the redo tail.
    if editor.history_at < editor.edit_count {
        editor.history_size = editor.history[editor.history_at].text;
        editor.edit_count = editor.history_at;
        editor.merge = false;
    }
    let count = editor.edit_count;
    var merged = false;
    if editor.merge && count > 0 && editor.history[count - 1].kind == kind && kind != CodeEditKind.Other {
        let last = editor.history[count - 1];
        // Typing joins the record only right after the text it inserted: the caret may have moved past a
        // following combining mark that the typed character joined.
        let typed_end = detail_code_end(last.at, editor.history_text[last.text + last.removed..last.text + last.removed + last.inserted]);
        if kind == CodeEditKind.Typing && a == b && a == typed_end && find(raw, "\n") < 0 {
            detail_code_add_bytes(editor.history_text, editor.history_size, raw);
            editor.history[count - 1].inserted += raw.len;
            merged = true;
        } else if kind == CodeEditKind.Backspace && b == last.at && a.line == b.line && last.inserted == 0 {
            // The removed text grows at its front.
            let n = b.column - a.column;
            let old = editor.history_size;
            detail_code_add_bytes(editor.history_text, editor.history_size, code_line(editor, a.line)[a.column..b.column]);
            editor.history_text[last.text + n..old + n].move_from(editor.history_text[last.text..old]);
            editor.history_text[last.text..last.text + n].copy_into(code_line(editor, a.line)[a.column..b.column]);
            editor.history[count - 1].removed += n;
            editor.history[count - 1].at = a;
            merged = true;
        } else if kind == CodeEditKind.Delete && a == last.at && a.line == b.line && last.inserted == 0 {
            detail_code_add_bytes(editor.history_text, editor.history_size, code_line(editor, a.line)[a.column..b.column]);
            editor.history[count - 1].removed += b.column - a.column;
            merged = true;
        }
    }
    if !merged {
        var removed: u8[>..] = [];
        detail_code_raw_range(editor, a, b, removed);
        let text = editor.history_size;
        detail_code_add_bytes(editor.history_text, editor.history_size, removed);
        detail_code_add_bytes(editor.history_text, editor.history_size, raw);
        detail_code_add(editor.history, editor.edit_count, CodeEdit {
            group:         editor.group, state: 0, kind: kind, at: a, text: text, removed: removed.len, inserted: raw.len,
            anchor_before: editor.anchor, caret_before: editor.caret, anchor_after: a, caret_after: a,
        });
    }
    let end = detail_code_replace(editor, a, b, raw);
    editor.state_count += 1;
    editor.state = editor.state_count;
    let index = editor.edit_count - 1;
    editor.history[index].state = editor.state;
    editor.history[index].caret_after = end;
    editor.history[index].anchor_after = end;
    editor.history_at = editor.edit_count;
    editor.merge = kind != CodeEditKind.Other;
    if !merged { detail_code_trim(editor, options); }
    return end;
}

// Undo the last step (a run of typing, a paste, a cut, an indent and so on). False when there is none.
fn code_undo(editor: CodeEditor&) -> bool {
    if editor.read_only || editor.history_at == 0 { return false; }
    let group = editor.history[editor.history_at - 1].group;
    var restore = editor.history[editor.history_at - 1];
    while editor.history_at > 0 && editor.history[editor.history_at - 1].group == group {
        let edit = editor.history[editor.history_at - 1];
        let inserted = editor.history_text[edit.text + edit.removed..edit.text + edit.removed + edit.inserted];
        let end = detail_code_end(edit.at, inserted);
        var removed: u8[>..] = [];
        removed.append(editor.history_text[edit.text..edit.text + edit.removed]);
        detail_code_replace(editor, edit.at, end, removed);
        restore = edit;
        editor.history_at -= 1;
    }
    editor.state = if editor.history_at > 0 { editor.history[editor.history_at - 1].state } else { editor.base_state };
    editor.anchor = restore.anchor_before;
    editor.caret = restore.caret_before;
    detail_code_settle(editor);
    editor.preferred_x = -1;
    editor.follow = true;
    editor.merge = false;
    return true;
}

// Redo the step `code_undo` last undid. False when there is none.
fn code_redo(editor: CodeEditor&) -> bool {
    if editor.read_only || editor.history_at >= editor.edit_count { return false; }
    let group = editor.history[editor.history_at].group;
    var restore = editor.history[editor.history_at];
    while editor.history_at < editor.edit_count && editor.history[editor.history_at].group == group {
        let edit = editor.history[editor.history_at];
        let end = detail_code_end(edit.at, editor.history_text[edit.text..edit.text + edit.removed]);
        var inserted: u8[>..] = [];
        inserted.append(editor.history_text[edit.text + edit.removed..edit.text + edit.removed + edit.inserted]);
        detail_code_replace(editor, edit.at, end, inserted);
        restore = edit;
        editor.history_at += 1;
    }
    editor.state = editor.history[editor.history_at - 1].state;
    editor.anchor = restore.anchor_after;
    editor.caret = restore.caret_after;
    detail_code_settle(editor);
    editor.preferred_x = -1;
    editor.follow = true;
    editor.merge = false;
    return true;
}

// True when the text differs from the last `code_load` or `code_mark_saved` (undoing back to it counts
// as unmodified).
fn code_modified(editor: const CodeEditor&) -> bool { editor.state != editor.saved_state }

// Record the current text as saved, for `code_modified`. Saving also ends a typing run, so that undo can
// return to exactly this text.
fn code_mark_saved(editor: CodeEditor&) {
    editor.saved_state = editor.state;
    editor.merge = false;
}

// ---------------------------------------------------------------------------------------------------------
// Editing

// Text typed or pasted, cleaned for insertion in the internal form: LF, CRLF and a lone CR each become one
// line break of the document's kind, tabs stay, and other control characters (C0, DEL and C1) are dropped.
fn detail_code_clean(editor: const CodeEditor&, text: const u8[:], out: u8[>..]&) {
    out.clear();
    var at = 0;
    while at < text.len {
        let byte = text[at];
        if byte == '\r' || byte == '\n' {
            detail_code_push_break(out, editor.crlf);
            at += if byte == '\r' && at + 1 < text.len && text[at + 1] == '\n' { 2 } else { 1 };
            continue;
        }
        // C1 controls (U+0080 to U+009F) are dropped too.
        if byte == 0xC2 && at + 1 < text.len && text[at + 1] >= 0x80 && text[at + 1] < 0xA0 {
            at += 2;
            continue;
        }
        if byte == '\t' || (byte >= 32 && byte != 127) { out.push(byte); }
        at += 1;
    }
}

fn detail_code_writable(editor: CodeEditor&, added: i64, removed: i64, options: CodeEditorOptions) -> bool {
    if editor.read_only { return false; }
    return editor.size - removed + added <= options.max_bytes;
}

// Whether replacing lines `first`..`last` with `text` (internal form) keeps the document within the limit.
fn detail_code_lines_fit(editor: CodeEditor&, first: i64, last: i64, text: const u8[:], options: CodeEditorOptions) -> bool {
    let removed = detail_code_range_size(editor, CodePosition { first, 0 }, CodePosition { last, code_line(editor, last).len });
    return detail_code_writable(editor, detail_code_raw_size(text), removed, options);
}

fn detail_code_selection_size(editor: const CodeEditor&) -> i64 {
    let a, b = code_selection(editor);
    return detail_code_range_size(editor, a, b);
}

fn detail_code_insert(editor: CodeEditor&, text: const u8[:], kind: CodeEditKind, options: CodeEditorOptions) -> bool {
    detail_code_ready(editor);
    var clean: u8[>..] = [];
    detail_code_clean(editor, text, clean);
    let selected = code_has_selection(editor);
    // Nothing to insert is not an edit, even with a selection (a DEL or C1 key must not delete it).
    if clean.len == 0 { return false; }
    if !detail_code_writable(editor, detail_code_raw_size(clean), detail_code_selection_size(editor), options) { return false; }
    if selected || kind == CodeEditKind.Other || !editor.merge || editor.history_at == 0
        || editor.history[editor.history_at - 1].kind != kind { detail_code_begin(editor); }
    let a, b = code_selection(editor);
    if selected { detail_code_edit(editor, a, b, "", CodeEditKind.Other, options); }
    let end = detail_code_edit(editor, a, a, clean, kind, options);
    editor.anchor = end;
    editor.caret = end;
    detail_code_settle(editor);
    editor.preferred_x = -1;
    editor.follow = true;
    editor.merge = kind == CodeEditKind.Typing;
    detail_code_after(editor);
    return true;
}

// Insert text at the caret, replacing the selection, as one undo step. Line breaks (LF, CRLF or a lone CR)
// become the document's own; control characters other than tab are dropped. False, changing nothing, in
// read-only mode, when nothing is left to insert, or when the document would grow past `options.max_bytes`.
fn code_insert(editor: CodeEditor&, text: const u8[:], options: CodeEditorOptions = CodeEditorOptions { .. }) -> bool {
    return detail_code_insert(editor, text, CodeEditKind.Other, options);
}

// Type text at the caret: like `code_insert`, but consecutive typing joins one undo step until the caret
// moves or a line break is typed.
fn code_type(editor: CodeEditor&, text: const u8[:], options: CodeEditorOptions = CodeEditorOptions { .. }) -> bool {
    return detail_code_insert(editor, text, CodeEditKind.Typing, options);
}

// Delete the selection, or the text between the caret and where `motion` would move it (Left is
// Backspace, Right is Delete, WordLeft deletes the previous word). Consecutive single deletions undo
// together.
fn code_delete(editor: CodeEditor&, motion: CodeMotion, options: CodeEditorOptions = CodeEditorOptions { .. }) -> bool {
    detail_code_ready(editor);
    if editor.read_only { return false; }
    if code_has_selection(editor) {
        let a, b = code_selection(editor);
        detail_code_begin(editor);
        detail_code_edit(editor, a, b, "", CodeEditKind.Other, options);
        detail_code_set(editor, detail_code_snap(editor, a), false);
        editor.preferred_x = -1;
        detail_code_after(editor);
        return true;
    }
    var target = code_clamp(editor, detail_code_target(editor, motion, options));
    let caret = editor.caret;
    // Backspace over spaces before the caret back to a tab stop when soft tabs are on.
    if motion == CodeMotion.Left && options.soft_tabs && caret.column > 0 {
        let content = code_line(editor, caret.line);
        let tab = max(1, options.tab_width) as i64;
        if detail_code_indent_end(content) >= caret.column && content[caret.column - 1] == ' ' {
            let x = detail_code_x(content, caret.column, tab);
            let stop = ((x - 1) / tab) * tab;
            var at = caret.column;
            while at > 0 && content[at - 1] == ' ' && detail_code_x(content, at - 1, tab) >= stop { at -= 1; }
            target = CodePosition { caret.line, at };
        }
    }
    if target == caret { return false; }
    let a, b = detail_code_order(target, caret);
    let single = a.line == b.line && (motion == CodeMotion.Left || motion == CodeMotion.Right);
    let kind = if !single { CodeEditKind.Other } else if motion == CodeMotion.Left { CodeEditKind.Backspace } else { CodeEditKind.Delete };
    if kind == CodeEditKind.Other || !editor.merge || editor.history_at == 0
        || editor.history[editor.history_at - 1].kind != kind { detail_code_begin(editor); }
    detail_code_edit(editor, a, b, "", kind, options);
    editor.anchor = a;
    editor.caret = a;
    detail_code_settle(editor);
    editor.preferred_x = -1;
    editor.follow = true;
    editor.merge = kind != CodeEditKind.Other;
    return true;
}

// Insert a line break, copying the current line's leading whitespace when `options.auto_indent` is on.
fn code_newline(editor: CodeEditor&, options: CodeEditorOptions = CodeEditorOptions { .. }) -> bool {
    detail_code_ready(editor);
    var text: u8[>..] = [];
    text.push('\n');
    if options.auto_indent {
        let start, _end = code_selection(editor);
        let content = code_line(editor, start.line);
        text.append(content[..min(detail_code_indent_end(content), start.column)]);
    }
    return detail_code_insert(editor, text, CodeEditKind.Other, options);
}

// Replace the whole text as one undo step, keeping the caret's line and column where they still exist.
fn code_replace_all(editor: CodeEditor&, text: const u8[:], options: CodeEditorOptions = CodeEditorOptions { .. }) -> bool {
    detail_code_ready(editor);
    if editor.read_only || text.len > options.max_bytes { return false; }
    let caret = editor.caret;
    let last = code_line_count(editor) - 1;
    detail_code_begin(editor);
    // Keep the given bytes and line endings as `code_load` reads them. The text may be a view of the
    // editor's storage, so it is encoded into a copy first.
    var raw: u8[>..] = [];
    detail_code_encode(text, raw);
    detail_code_edit(editor, CodePosition { .. }, CodePosition { last, code_line(editor, last).len }, raw,
                     CodeEditKind.Other, options);
    detail_code_set(editor, detail_code_snap(editor, caret), false);
    editor.preferred_x = -1;
    editor.merge = false;
    detail_code_after(editor);
    return true;
}

// Replace lines `first`..`last` (inclusive) with `text` in the internal form, as one undo step.
fn detail_code_rewrite(editor: CodeEditor&, first: i64, last: i64, text: const u8[:], options: CodeEditorOptions) {
    detail_code_begin(editor);
    detail_code_edit(editor, CodePosition { first, 0 }, CodePosition { last, code_line(editor, last).len }, text,
                     CodeEditKind.Other, options);
    editor.merge = false;
}

// The lines a line command works on: the caret's line, or every line the selection touches (a selection
// ending at the start of a line leaves that line out).
fn detail_code_line_span(editor: const CodeEditor&) -> i64, i64 {
    let a, b = code_selection(editor);
    let last = if b.line > a.line && b.column == 0 { b.line - 1 } else { b.line };
    return a.line, last;
}

fn detail_code_unit(options: CodeEditorOptions, out: u8[>..]&) {
    out.clear();
    if options.soft_tabs { for i in max(1, options.tab_width) { out.push(' '); } } else { out.push('\t'); }
}

// Indent every line the selection touches by one tab or `tab_width` spaces, as one undo step. Blank lines
// stay empty.
fn code_indent(editor: CodeEditor&, options: CodeEditorOptions = CodeEditorOptions { .. }) -> bool {
    detail_code_ready(editor);
    if editor.read_only { return false; }
    let first, last = detail_code_line_span(editor);
    var unit: u8[>..] = [];
    detail_code_unit(options, unit);
    var text: u8[>..] = [];
    for line in first..last + 1 {
        let content = code_line(editor, line);
        if content.len > 0 { text.append(unit); }
        text.append(content);
        if line < last { detail_code_push_break(text, detail_code_record(editor, line).crlf); }
    }
    if !detail_code_lines_fit(editor, first, last, text, options) { return false; }
    let anchor = editor.anchor;
    let caret = editor.caret;
    detail_code_rewrite(editor, first, last, text, options);
    let shift = unit.len;
    editor.anchor = CodePosition { anchor.line, if anchor.column > 0 || anchor.line == caret.line { anchor.column + shift } else { 0 } };
    editor.caret = CodePosition { caret.line, if caret.column > 0 || anchor.line == caret.line { caret.column + shift } else { 0 } };
    detail_code_settle(editor);
    editor.follow = true;
    detail_code_after(editor);
    return true;
}

// Remove up to one indent level (a tab, or up to `tab_width` spaces) from every line the selection
// touches, as one undo step. False when no line is indented.
fn code_dedent(editor: CodeEditor&, options: CodeEditorOptions = CodeEditorOptions { .. }) -> bool {
    detail_code_ready(editor);
    if editor.read_only { return false; }
    let first, last = detail_code_line_span(editor);
    var text: u8[>..] = [];
    var changed = false;
    var anchor = editor.anchor;
    var caret = editor.caret;
    for line in first..last + 1 {
        let content = code_line(editor, line);
        var cut = 0;
        if content.len > 0 && content[0] == '\t' { cut = 1; }
        else { while cut < content.len && cut < max(1, options.tab_width) && content[cut] == ' ' { cut += 1; } }
        if cut > 0 { changed = true; }
        if anchor.line == line { anchor.column = max(0, anchor.column - cut); }
        if caret.line == line { caret.column = max(0, caret.column - cut); }
        text.append(content[cut..]);
        if line < last { detail_code_push_break(text, detail_code_record(editor, line).crlf); }
    }
    if !changed { return false; }
    detail_code_rewrite(editor, first, last, text, options);
    editor.anchor = anchor;
    editor.caret = caret;
    detail_code_settle(editor);
    editor.follow = true;
    detail_code_after(editor);
    return true;
}

// Comment or uncomment the lines the selection touches with a caller-supplied line prefix such as "//" or
// "#", as one undo step. When every non-blank line already starts with the prefix (after its indent) it
// is removed with one following space; otherwise the prefix and a space go in at the smallest indent.
fn code_toggle_comment(editor: CodeEditor&, prefix: const u8[:], options: CodeEditorOptions = CodeEditorOptions { .. }) -> bool {
    detail_code_ready(editor);
    if editor.read_only || prefix.len == 0 { return false; }
    let first, last = detail_code_line_span(editor);
    var commented = true;
    var indent = -1;
    for line in first..last + 1 {
        let content = code_line(editor, line);
        if detail_code_blank(content) { continue; }
        let at = detail_code_indent_end(content);
        if !starts_with(content[at..], prefix) { commented = false; }
        if indent < 0 || at < indent { indent = at; }
    }
    if indent < 0 { return false; }
    var text: u8[>..] = [];
    var anchor = editor.anchor;
    var caret = editor.caret;
    for line in first..last + 1 {
        let content = code_line(editor, line);
        var shift = 0;
        var at = 0;
        if detail_code_blank(content) { text.append(content); }
        else if commented {
            at = detail_code_indent_end(content);
            var cut = prefix.len;
            if at + cut < content.len && content[at + cut] == ' ' { cut += 1; }
            text.append(content[..at]);
            text.append(content[at + cut..]);
            shift = -cut;
        } else {
            at = indent;
            text.append(content[..indent]);
            text.append(prefix);
            text.push(' ');
            text.append(content[indent..]);
            shift = prefix.len + 1;
        }
        if anchor.line == line && anchor.column >= at { anchor.column = max(at, anchor.column + shift); }
        if caret.line == line && caret.column >= at { caret.column = max(at, caret.column + shift); }
        if line < last { detail_code_push_break(text, detail_code_record(editor, line).crlf); }
    }
    if !detail_code_lines_fit(editor, first, last, text, options) { return false; }
    detail_code_rewrite(editor, first, last, text, options);
    editor.anchor = anchor;
    editor.caret = caret;
    detail_code_settle(editor);
    editor.follow = true;
    detail_code_after(editor);
    return true;
}

// ---------------------------------------------------------------------------------------------------------
// Clipboard

// The selected text with its stored line endings, replacing `out`. False when nothing is selected.
fn code_selected_text(editor: const CodeEditor&, out: u8[>..]&, lf: bool = false) -> bool {
    out.clear();
    if !code_has_selection(editor) { return false; }
    let a, b = code_selection(editor);
    code_range_text(editor, a, b, out, lf);
    return true;
}

// The text the last copy or cut took: what Ctrl+V pastes and what an application sends to the system
// clipboard.
fn code_clipboard(editor: const CodeEditor&) -> const u8[:] { editor.clipboard[..editor.copied] }

// Copy the selection, or the caret's whole line with its ending when nothing is selected, into the
// editor's clipboard (`code_clipboard`). Send it on with `loon_terminal::copy_to_clipboard`.
fn code_copy(editor: CodeEditor&) -> bool {
    detail_code_ready(editor);
    var text: u8[>..] = [];
    if code_has_selection(editor) {
        let a, b = code_selection(editor);
        code_range_text(editor, a, b, text);
    } else {
        let line = editor.caret.line;
        text.append(code_line(editor, line));
        text.append(if line + 1 < code_line_count(editor) { code_line_ending(editor, line) } else { "\n" });
    }
    editor.copied = 0;
    detail_code_add_bytes(editor.clipboard, editor.copied, text);
    return true;
}

// Copy like `code_copy`, then delete what was copied (the whole line when nothing was selected).
fn code_cut(editor: CodeEditor&, options: CodeEditorOptions = CodeEditorOptions { .. }) -> bool {
    detail_code_ready(editor);
    if editor.read_only { return false; }
    code_copy(editor);
    if !code_has_selection(editor) {
        let line = editor.caret.line;
        let count = code_line_count(editor);
        let from = if line + 1 < count || line == 0 { CodePosition { line, 0 } }
                   else { CodePosition { line - 1, code_line(editor, line - 1).len } };
        let to = if line + 1 < count { CodePosition { line + 1, 0 } } else { CodePosition { line, code_line(editor, line).len } };
        if from == to { return true; }
        detail_code_begin(editor);
        detail_code_edit(editor, from, to, "", CodeEditKind.Other, options);
        detail_code_set(editor, code_clamp(editor, CodePosition { from.line, 0 }), false);
        editor.preferred_x = -1;
        detail_code_after(editor);
        return true;
    }
    return code_delete(editor, CodeMotion.Left, options);
}

// Paste text at the caret, replacing the selection, as one undo step (the same as `code_insert`).
fn code_paste(editor: CodeEditor&, text: const u8[:], options: CodeEditorOptions = CodeEditorOptions { .. }) -> bool {
    return code_insert(editor, text, options);
}

// ---------------------------------------------------------------------------------------------------------
// Queries

// The run of consecutive non-blank lines around `line` (whitespace-only lines are blank): its first line
// and the line after its last. False when `line` itself is blank.
fn code_block(editor: const CodeEditor&, line: i64) -> i64, i64, bool {
    let count = code_line_count(editor);
    if line < 0 || line >= count || detail_code_blank(code_line(editor, line)) { return line, line, false; }
    var first = line;
    while first > 0 && !detail_code_blank(code_line(editor, first - 1)) { first -= 1; }
    var end = line + 1;
    while end < count && !detail_code_blank(code_line(editor, end)) { end += 1; }
    return first, end, true;
}

// Find `query` (within single lines) and select the match. Forward searches start at the selection's end,
// or at its start with `incremental` so that a growing query keeps its match; backward searches end before
// the selection's start. The search wraps around the document. False, leaving the selection, when there is
// no match.
fn code_find(editor: CodeEditor&, query: const u8[:], forward: bool = true, incremental: bool = false,
             case_sensitive: bool = true) -> bool {
    detail_code_ready(editor);
    if query.len == 0 { return false; }
    let a, b = code_selection(editor);
    let count = code_line_count(editor);
    if forward {
        var start = if incremental { a } else { b };
        for step in count + 1 {
            let line = (start.line + step) % count;
            let content = code_line(editor, line);
            let from = if step == 0 { start.column } else { 0 };
            if from <= content.len {
                let found = detail_code_search(content[from..], query, case_sensitive);
                if found >= 0 {
                    code_select(editor, CodePosition { line, from + found }, CodePosition { line, from + found + query.len });
                    return true;
                }
            }
        }
        return false;
    }
    for step in count + 1 {
        let line = (a.line - step + count * 2) % count;
        let content = code_line(editor, line);
        let limit = if step == 0 { a.column } else { content.len };
        var found = -1;
        var at = 0;
        while at + query.len <= limit {
            let next = detail_code_search(content[at..limit], query, case_sensitive);
            if next < 0 { break; }
            found = at + next;
            at = found + 1;
        }
        if found >= 0 {
            code_select(editor, CodePosition { line, found }, CodePosition { line, found + query.len });
            return true;
        }
    }
    return false;
}

fn detail_code_pair(byte: u8) -> u8 {
    return match byte { '(' => ')', '[' => ']', '{' => '}', ')' => '(', ']' => '[', '}' => '{', _ => 0 };
}

fn detail_code_search(text: const u8[:], query: const u8[:], case_sensitive: bool) -> i64 {
    if case_sensitive { return find(text, query); }
    var at = 0;
    while at + query.len <= text.len {
        var same = true;
        for i in query.len {
            if detail_fold_ascii(text[at + i]) != detail_fold_ascii(query[i]) { same = false; break; }
        }
        if same { return at; }
        at += 1;
    }
    return -1;
}

// The bracket matching the one at or just before the caret, for `()`, `[]` and `{}`, ignoring quotes and
// comments. Gives the bracket's position and its match's; false when there is none within 1 MiB.
fn code_matching_bracket(editor: const CodeEditor&) -> CodePosition, CodePosition, bool {
    let caret = editor.caret;
    let content = code_line(editor, caret.line);
    for offset in [0, -1] {
        let at = caret.column + offset;
        if at < 0 || at >= content.len { continue; }
        let byte = content[at];
        let pair = detail_code_pair(byte);
        if pair == 0 { continue; }
        let open = byte == '(' || byte == '[' || byte == '{';
        var depth = 0;
        var line = caret.line;
        var column = at;
        var budget = 1048576;
        loop {
            let text = code_line(editor, line);
            if open {
                while column < text.len {
                    if text[column] == byte { depth += 1; }
                    else if text[column] == pair {
                        depth -= 1;
                        if depth == 0 { return CodePosition { caret.line, at }, CodePosition { line, column }, true; }
                    }
                    column += 1;
                    budget -= 1;
                }
                line += 1;
                if line >= code_line_count(editor) || budget <= 0 { break; }
                column = 0;
            } else {
                while column >= 0 {
                    if text[column] == byte { depth += 1; }
                    else if text[column] == pair {
                        depth -= 1;
                        if depth == 0 { return CodePosition { caret.line, at }, CodePosition { line, column }, true; }
                    }
                    column -= 1;
                    budget -= 1;
                }
                line -= 1;
                if line < 0 || budget <= 0 { break; }
                column = code_line(editor, line).len - 1;
            }
        }
    }
    return caret, caret, false;
}

// ---------------------------------------------------------------------------------------------------------
// Decorations

// Style a range until it is cleared, or for `duration_ms` from `now` (a `clock_ns` time) when positive.
// Edits move decorations with their text. `id` groups decorations for `code_clear_decorations`.
fn code_decorate(editor: CodeEditor&, from: CodePosition, to: CodePosition, style: StylePatch, id: i32 = 0,
                 duration_ms: i64 = 0, now: i64 = clock_ns()) {
    let a, b = detail_code_order(code_clamp(editor, from), code_clamp(editor, to));
    let expires = if duration_ms > 0 { now + duration_ms * 1000000 } else { 0 };
    detail_code_add(editor.decorations, editor.decorated, CodeDecoration { a, b, style, id, expires });
}

// Remove decorations with this id, or every decoration with id -1.
fn code_clear_decorations(editor: CodeEditor&, id: i32 = -1) {
    var kept = 0;
    for i in editor.decorated {
        if id >= 0 && editor.decorations[i].id != id {
            editor.decorations[kept] = editor.decorations[i];
            kept += 1;
        }
    }
    editor.decorated = kept;
}

// The decorations in effect, in the order they were added.
fn code_decorations(editor: const CodeEditor&) -> const CodeDecoration[:] { editor.decorations[..editor.decorated] }

// Remove expired decorations. Returns the next deadline (`clock_ns` time) among those left, or -1, so an
// application can set a timer to redraw when a flash ends.
fn code_expire_decorations(editor: CodeEditor&, now: i64 = clock_ns()) -> i64 {
    var kept = 0;
    var next = -1;
    for i in editor.decorated {
        let decoration = editor.decorations[i];
        if decoration.expires != 0 && decoration.expires <= now { continue; }
        if decoration.expires != 0 && (next < 0 || decoration.expires < next) { next = decoration.expires; }
        editor.decorations[kept] = decoration;
        kept += 1;
    }
    editor.decorated = kept;
    return next;
}

// ---------------------------------------------------------------------------------------------------------
// Scrolling

// Where `code_draw` puts the text, the gutter and the scrollbar, and how many digits line numbers take.
struct CodeLayout { text: Rect, gutter: Rect, bar: Rect, digits: i64 }

fn detail_code_digits(count: i64) -> i64 {
    var digits = 1;
    var value = count;
    while value >= 10 { value /= 10; digits += 1; }
    return digits;
}

fn detail_code_layout(editor: const CodeEditor&, area: Rect, options: CodeEditorOptions) -> CodeLayout {
    let digits = max(3, detail_code_digits(code_line_count(editor)));
    let numbers = if options.line_numbers { digits + 1 } else { 0 };
    let marks = if options.marks { 1 } else { 0 };
    let gutter_width = min(max(0, area.width - 1) as i64, numbers + marks) as i32;
    let bar_width: i32 = if options.scrollbar && area.width - gutter_width >= 2 { 1 } else { 0 };
    let gutter = Rect { area.x, area.y, gutter_width, area.height };
    let text = Rect { area.x + gutter_width, area.y, max(0, area.width - gutter_width - bar_width), area.height };
    let bar = Rect { area.x + area.width - bar_width, area.y, bar_width, area.height };
    return CodeLayout { text, gutter, bar, digits };
}

fn detail_code_configure(editor: CodeEditor&, area: Rect, options: CodeEditorOptions) -> CodeLayout {
    let layout = detail_code_layout(editor, area, options);
    if editor.wrap != options.wrap || editor.view.width != layout.text.width || editor.tab_width != options.tab_width {
        editor.scroll_row = 0;
    }
    editor.wrap = options.wrap;
    editor.tab_width = max(1, options.tab_width);
    editor.view = layout.text;
    editor.gutter = layout.gutter;
    editor.bar = layout.bar;
    if options.wrap { editor.scroll_x = 0; }
    // Edits can shorten the top line below the row the view starts at: keep the top inside the text.
    editor.scroll_line = clamp(editor.scroll_line, 0, code_line_count(editor) - 1);
    if editor.scroll_row > 0 {
        var starts: i64[>..] = [];
        editor.scroll_row = min(editor.scroll_row, detail_code_row_count(editor, editor.scroll_line, editor.view.width, starts) - 1);
    }
    return layout;
}

// The first row of the view when the last row shows the end of the document.
fn detail_code_max_top(editor: const CodeEditor&, rows: i64) -> i64, i64 {
    let count = code_line_count(editor);
    if !editor.wrap { return max(0, count - rows), 0; }
    var starts: i64[>..] = [];
    var need = rows;
    var line = count - 1;
    loop {
        let height = detail_code_row_count(editor, line, editor.view.width, starts);
        if height >= need { return line, height - need; }
        need -= height;
        if line == 0 { return 0, 0; }
        line -= 1;
    }
}

fn detail_code_scroll_rows(editor: CodeEditor&, delta: i64) {
    let rows = max(1, editor.view.height as i64);
    let top_line, top_row = detail_code_max_top(editor, rows);
    if !editor.wrap {
        editor.scroll_line = clamp(editor.scroll_line + delta, 0, top_line);
        editor.scroll_row = 0;
        return;
    }
    var starts: i64[>..] = [];
    var steps = abs(delta);
    while steps > 0 {
        if delta > 0 {
            if editor.scroll_line > top_line || (editor.scroll_line == top_line && editor.scroll_row >= top_row) { break; }
            let height = detail_code_row_count(editor, editor.scroll_line, editor.view.width, starts);
            if editor.scroll_row + 1 < height { editor.scroll_row += 1; }
            else { editor.scroll_line += 1; editor.scroll_row = 0; }
        } else {
            if editor.scroll_row > 0 { editor.scroll_row -= 1; }
            else if editor.scroll_line > 0 {
                editor.scroll_line -= 1;
                editor.scroll_row = detail_code_row_count(editor, editor.scroll_line, editor.view.width, starts) - 1;
            } else { break; }
        }
        steps -= 1;
    }
}

// Scroll the view by whole rows without moving the caret (positive is down). Uses the size of the last draw.
fn code_scroll(editor: CodeEditor&, rows: i64) {
    detail_code_ready(editor);
    detail_code_scroll_rows(editor, rows);
    editor.follow = false;
}

// Put `line` at the top of the view without moving the caret.
fn code_scroll_to(editor: CodeEditor&, line: i64) {
    detail_code_ready(editor);
    editor.scroll_line = clamp(line, 0, code_line_count(editor) - 1);
    editor.scroll_row = 0;
    editor.follow = false;
}

// Bring the caret into view after it moved, scrolling as little as possible.
fn detail_code_follow(editor: CodeEditor&) {
    let rows = max(1, editor.view.height as i64);
    let width = editor.view.width as i64;
    let tab = editor.tab_width as i64;
    let count = code_line_count(editor);
    editor.scroll_line = clamp(editor.scroll_line, 0, count - 1);
    let caret = editor.caret;
    let content = code_line(editor, caret.line);
    if !editor.wrap {
        editor.scroll_row = 0;
        if caret.line < editor.scroll_line { editor.scroll_line = caret.line; }
        if caret.line >= editor.scroll_line + rows { editor.scroll_line = caret.line - rows + 1; }
        let x = detail_code_x(content, caret.column, tab);
        if x < editor.scroll_x { editor.scroll_x = max(0, x - width / 4); }
        if width > 0 && x >= editor.scroll_x + width { editor.scroll_x = x - width + 1 + width / 4; }
        if width > 0 && x < editor.scroll_x + width && x >= editor.scroll_x { return; }
        return;
    }
    var starts: i64[>..] = [];
    detail_code_rows(content, width, tab, starts);
    let caret_row = detail_code_row_of(starts, caret.column);
    if caret.line < editor.scroll_line || (caret.line == editor.scroll_line && caret_row < editor.scroll_row) {
        editor.scroll_line = caret.line;
        editor.scroll_row = caret_row;
        return;
    }
    // Rows from the top of the view down to the caret's row.
    var seen = 0;
    var line = editor.scroll_line;
    var row = editor.scroll_row;
    while line < caret.line && seen < rows {
        seen += detail_code_row_count(editor, line, width, starts) - row;
        row = 0;
        line += 1;
    }
    if line == caret.line { seen += caret_row - row; }
    if seen < rows && line == caret.line { return; }
    // Walk back rows - 1 screen rows from the caret.
    var need = rows - 1;
    line = caret.line;
    row = caret_row;
    while need > 0 {
        if row >= need { row -= need; need = 0; break; }
        need -= row + 1;
        if line == 0 { row = 0; break; }
        line -= 1;
        row = detail_code_row_count(editor, line, width, starts) - 1;
    }
    editor.scroll_line = line;
    editor.scroll_row = row;
}

// Lay the editor out in `area` as `code_draw` would, scroll so the caret is visible if it moved, and give
// the visible lines (first, and one past the last). Call it before building `CodeSpan`s so that only those
// lines need highlighting.
fn code_visible_lines(editor: CodeEditor&, area: Rect, options: CodeEditorOptions = CodeEditorOptions { .. }) -> i64, i64 {
    detail_code_ready(editor);
    detail_code_configure(editor, area, options);
    if editor.follow { detail_code_follow(editor); }
    let rows = max(0, editor.view.height as i64);
    let count = code_line_count(editor);
    if !editor.wrap { return editor.scroll_line, min(count, editor.scroll_line + rows); }
    var starts: i64[>..] = [];
    var seen = -editor.scroll_row;
    var line = editor.scroll_line;
    while line < count && seen < rows {
        seen += detail_code_row_count(editor, line, editor.view.width, starts);
        line += 1;
    }
    return editor.scroll_line, line;
}

// ---------------------------------------------------------------------------------------------------------
// Input

// The column of a row's glyph under display column `target` (counted from the row's left edge).
fn detail_code_row_column(editor: const CodeEditor&, line: i64, start: i64, end: i64, target: i64) -> i64 {
    let content = code_line(editor, line);
    let tab = editor.tab_width as i64;
    if !editor.wrap { return detail_code_at_x(content, 0, content.len, target + editor.scroll_x, tab, true); }
    var column = start + detail_code_at_x(content[start..], 0, end - start, target, tab, true);
    // A caret at a soft break shows on the next row, so a click past a full row stays on its last glyph.
    if column == end && end < content.len && column > start { column = detail_code_previous(content, column); }
    return column;
}

// Lay out the rows of the view again for the current text, as the next draw will show them, when the text
// or the scroll position changed since the last draw: input that arrives before a redraw must not use rows
// of the old text.
fn detail_code_refresh_rows(editor: CodeEditor&) {
    if editor.rows_for == editor.revision && editor.rows_line == editor.scroll_line && editor.rows_row == editor.scroll_row {
        return;
    }
    editor.rows_for = editor.revision;
    editor.rows_line = editor.scroll_line;
    editor.rows_row = editor.scroll_row;
    editor.row_count = 0;
    let height = editor.view.height as i64;
    if height <= 0 { return; }
    let count = code_line_count(editor);
    let width = editor.view.width as i64;
    let tab = editor.tab_width as i64;
    var starts: i64[>..] = [];
    var line = clamp(editor.scroll_line, 0, count - 1);
    var row = if line == editor.scroll_line { editor.scroll_row } else { 0 };
    while editor.row_count < height && line < count {
        let content = code_line(editor, line);
        if editor.wrap { detail_code_rows(content, width, tab, starts); } else { starts.clear(); starts.push(0); }
        row = min(row, starts.len - 1);
        while row < starts.len && editor.row_count < height {
            let end = if row + 1 < starts.len { starts[row + 1] } else { content.len };
            detail_code_add(editor.rows, editor.row_count, CodeRow { line, starts[row], end });
            row += 1;
        }
        row = 0;
        line += 1;
    }
}

// The text position under a screen cell, from the rows of the last draw. Above or below the view it is
// the row just outside it, so a drag past an edge scrolls.
fn detail_code_hit(editor: const CodeEditor&, x: i32, y: i32) -> CodePosition {
    let count = code_line_count(editor);
    if editor.row_count == 0 { return CodePosition { count - 1, code_line(editor, count - 1).len }; }
    let target = max(0, (x as i64) - editor.view.x);
    let index = (y as i64) - editor.view.y;
    var starts: i64[>..] = [];
    if index < 0 {
        let first = editor.rows[0];
        if first.start > 0 {
            detail_code_rows(code_line(editor, first.line), editor.view.width, editor.tab_width, starts);
            let row = detail_code_row_of(starts, first.start) - 1;
            return CodePosition { first.line, detail_code_row_column(editor, first.line, starts[row], starts[row + 1], target) };
        }
        if first.line == 0 { return CodePosition { .. }; }
        let line = first.line - 1;
        let content = code_line(editor, line);
        if !editor.wrap { return CodePosition { line, detail_code_row_column(editor, line, 0, content.len, target) }; }
        detail_code_rows(content, editor.view.width, editor.tab_width, starts);
        return CodePosition { line, detail_code_row_column(editor, line, starts[starts.len - 1], content.len, target) };
    }
    if index >= editor.row_count {
        // Below the text: the end of the last line. Below a full view: the row after the last one shown.
        let last = editor.rows[editor.row_count - 1];
        let content = code_line(editor, last.line);
        if editor.row_count < editor.view.height || (last.end >= content.len && last.line + 1 >= count) {
            return CodePosition { last.line, content.len };
        }
        if last.end < content.len {
            detail_code_rows(content, editor.view.width, editor.tab_width, starts);
            let row = detail_code_row_of(starts, last.end);
            let row_end = if row + 1 < starts.len { starts[row + 1] } else { content.len };
            return CodePosition { last.line, detail_code_row_column(editor, last.line, last.end, row_end, target) };
        }
        let line = last.line + 1;
        let next = code_line(editor, line);
        if !editor.wrap { return CodePosition { line, detail_code_row_column(editor, line, 0, next.len, target) }; }
        detail_code_rows(next, editor.view.width, editor.tab_width, starts);
        let end = if starts.len > 1 { starts[1] } else { next.len };
        return CodePosition { line, detail_code_row_column(editor, line, 0, end, target) };
    }
    let row = editor.rows[index];
    return CodePosition { row.line, detail_code_row_column(editor, row.line, row.start, row.end, target) };
}

// Scroll so the top of the view matches a row of the scrollbar.
fn detail_code_bar_scroll(editor: CodeEditor&, y: i32) {
    let height = max(1, editor.bar.height as i64);
    let row = clamp((y as i64) - editor.bar.y, 0, height - 1);
    let top, _row = detail_code_max_top(editor, max(1, editor.view.height as i64));
    editor.scroll_line = if height == 1 { 0 } else { (row * top + (height - 1) / 2) / (height - 1) };
    editor.scroll_row = 0;
    editor.follow = false;
}

fn detail_code_mouse(editor: CodeEditor&, mouse: loon_terminal::Mouse, options: CodeEditorOptions, now: i64) -> CodeAction {
    detail_code_refresh_rows(editor);
    let inside = (contains(editor.view, mouse.x, mouse.y) || contains(editor.gutter, mouse.x, mouse.y));
    let on_bar = contains(editor.bar, mouse.x, mouse.y);
    match mouse.action {
        Scroll => {
            if !inside { return CodeAction.Ignored; }
            let lines = max(1, options.wheel_lines) as i64;
            match mouse.button {
                WheelUp => { code_scroll(editor, -lines); },
                WheelDown => { code_scroll(editor, lines); },
                WheelLeft => { if !editor.wrap { editor.scroll_x = max(0, editor.scroll_x - lines * 2); editor.follow = false; } },
                WheelRight => { if !editor.wrap { editor.scroll_x += lines * 2; editor.follow = false; } },
                _ => { return CodeAction.Ignored; },
            }
            return CodeAction.Handled;
        },
        Press => {
            if mouse.button == loon_terminal::MouseButton.Left && on_bar {
                detail_code_bar_scroll(editor, mouse.y);
                editor.dragging_bar = true;
                return CodeAction.Handled;
            }
            if mouse.button != loon_terminal::MouseButton.Left || !inside { return CodeAction.Ignored; }
            let position = detail_code_snap(editor, detail_code_hit(editor, mouse.x, mouse.y));
            let again = editor.clicks > 0 && now - editor.click_ns <= options.double_click_ms * 1000000
                        && mouse.x == editor.click_x && mouse.y == editor.click_y;
            editor.clicks = if again { editor.clicks % 3 + 1 } else { 1 };
            editor.click_ns = now;
            editor.click_x = mouse.x;
            editor.click_y = mouse.y;
            editor.preferred_x = -1;
            if editor.clicks == 2 {
                let start, end = code_word_at(editor, position);
                editor.anchor = start;
                detail_code_set(editor, end, true);
            } else if editor.clicks == 3 {
                let next = if position.line + 1 < code_line_count(editor) { CodePosition { position.line + 1, 0 } }
                           else { CodePosition { position.line, code_line(editor, position.line).len } };
                editor.anchor = CodePosition { position.line, 0 };
                detail_code_set(editor, next, true);
            } else {
                detail_code_set(editor, position, mouse.modifiers.shift);
            }
            editor.dragging = true;
            return CodeAction.Handled;
        },
        Move => {
            if editor.dragging_bar {
                detail_code_bar_scroll(editor, mouse.y);
                return CodeAction.Handled;
            }
            if !editor.dragging || (mouse.button != loon_terminal::MouseButton.Left && mouse.button != loon_terminal::MouseButton.None) {
                return CodeAction.Ignored;
            }
            let position = detail_code_snap(editor, detail_code_hit(editor, mouse.x, mouse.y));
            if position == editor.caret { return CodeAction.Ignored; }
            editor.preferred_x = -1;
            detail_code_set(editor, position, true);
            return CodeAction.Handled;
        },
        Release => {
            if !editor.dragging && !editor.dragging_bar { return CodeAction.Ignored; }
            editor.dragging = false;
            editor.dragging_bar = false;
            return CodeAction.Handled;
        },
    }
}

fn detail_code_changed(changed: bool) -> CodeAction { if changed { CodeAction.Edited } else { CodeAction.Ignored } }

// Handle a key, paste or mouse event, as `editor_handle` does for `Editor`. Keys: arrows, Home (smart),
// End, Page Up/Down and Ctrl+Home/End move, with Shift to select and Ctrl+Left/Right by words; Ctrl+Up/Down
// scroll; typing, Enter (auto-indent), Tab and Shift+Tab (indent and dedent a selection), Backspace and
// Delete (Ctrl for words) edit; Ctrl+A selects all; Ctrl+Z undoes, Ctrl+Y and Ctrl+Shift+Z redo; Ctrl+C or
// Ctrl+Insert copy and Ctrl+X or Shift+Delete cut into `code_clipboard` (the result is `Copied`);
// Ctrl+V or Shift+Insert paste it; Ctrl+/ toggles `options.comment_prefix`; Escape clears the selection.
// Bracketed paste inserts its payload. The mouse places the caret, drags a selection, selects a word on
// double click and a line on triple click, and the wheel scrolls. `now` is a `clock_ns` time for
// double clicks.
fn code_handle(editor: CodeEditor&, event: loon_terminal::Event, payload: const u8[:] = "",
               options: CodeEditorOptions = CodeEditorOptions { .. }, now: i64 = clock_ns()) -> CodeAction {
    detail_code_ready(editor);
    if !options.focused { return CodeAction.Ignored; }
    if event == loon_terminal::Event.Paste { return detail_code_changed(code_paste(editor, payload, options)); }
    let key = match event {
        Key value => value.key,
        Mouse value => { return detail_code_mouse(editor, value.mouse, options, now); },
        _ => { return CodeAction.Ignored; },
    };
    if key.action == loon_terminal::KeyAction.Release { return CodeAction.Ignored; }
    let shift = key.modifiers.shift;
    let control = key.modifiers.control;
    let alt = key.modifiers.alt;
    match key.code {
        Left => { code_move(editor, if control || alt { CodeMotion.WordLeft } else { CodeMotion.Left }, shift, options); },
        Right => { code_move(editor, if control || alt { CodeMotion.WordRight } else { CodeMotion.Right }, shift, options); },
        Up => {
            if control { code_scroll(editor, -1); }
            else { code_move(editor, CodeMotion.Up, shift, options); }
        },
        Down => {
            if control { code_scroll(editor, 1); }
            else { code_move(editor, CodeMotion.Down, shift, options); }
        },
        Home => { code_move(editor, if control { CodeMotion.DocumentStart } else { CodeMotion.LineStart }, shift, options); },
        End => { code_move(editor, if control { CodeMotion.DocumentEnd } else { CodeMotion.LineEnd }, shift, options); },
        PageUp => { code_move(editor, CodeMotion.PageUp, shift, options); },
        PageDown => { code_move(editor, CodeMotion.PageDown, shift, options); },
        Escape => {
            if !code_has_selection(editor) { return CodeAction.Ignored; }
            detail_code_set(editor, editor.caret, false);
        },
        Backspace => {
            return detail_code_changed(code_delete(editor, if control || alt { CodeMotion.WordLeft } else { CodeMotion.Left }, options));
        },
        Delete => {
            if shift && !control { return if code_cut(editor, options) { CodeAction.Copied } else { CodeAction.Ignored }; }
            return detail_code_changed(code_delete(editor, if control || alt { CodeMotion.WordRight } else { CodeMotion.Right }, options));
        },
        Insert => {
            if control && !shift { code_copy(editor); return CodeAction.Copied; }
            if shift && !control { return detail_code_changed(editor.copied > 0 && code_paste(editor, code_clipboard(editor), options)); }
            return CodeAction.Ignored;
        },
        Enter => { return detail_code_changed(code_newline(editor, options)); },
        Tab => {
            if control || alt { return CodeAction.Ignored; }
            if shift { return detail_code_changed(code_dedent(editor, options)); }
            let a, b = code_selection(editor);
            if a.line != b.line { return detail_code_changed(code_indent(editor, options)); }
            var unit: u8[>..] = [];
            if options.soft_tabs {
                let tab = max(1, options.tab_width) as i64;
                let x = detail_code_x(code_line(editor, a.line), a.column, tab);
                for i in tab - x % tab { unit.push(' '); }
            } else { unit.push('\t'); }
            return detail_code_changed(code_type(editor, unit, options));
        },
        Character => {
            if control && !alt {
                let letter = detail_fold_ascii(key.scalar);
                if letter == 'a' { code_select_all(editor); return CodeAction.Handled; }
                if letter == 'z' {
                    let done = if shift { code_redo(editor) } else { code_undo(editor) };
                    return if done { CodeAction.Edited } else { CodeAction.Handled };
                }
                if letter == 'y' { return if code_redo(editor) { CodeAction.Edited } else { CodeAction.Handled }; }
                if letter == 'c' { code_copy(editor); return CodeAction.Copied; }
                if letter == 'x' { return if code_cut(editor, options) { CodeAction.Copied } else { CodeAction.Ignored }; }
                if letter == 'v' { return detail_code_changed(editor.copied > 0 && code_paste(editor, code_clipboard(editor), options)); }
                if (key.scalar == '/' || key.scalar == '_') && options.comment_prefix.len > 0 {
                    return detail_code_changed(code_toggle_comment(editor, options.comment_prefix, options));
                }
                return CodeAction.Ignored;
            }
            if control || alt || key.modifiers.super_key || key.scalar < 32 || key.scalar > 0x10ffff
                || (key.scalar >= 0xd800 && key.scalar <= 0xdfff) { return CodeAction.Ignored; }
            var bytes: u8[>..] = [];
            push_utf8(bytes, key.scalar);
            return detail_code_changed(code_type(editor, bytes, options));
        },
        _ => { return CodeAction.Ignored; },
    }
    return CodeAction.Handled;
}

// ---------------------------------------------------------------------------------------------------------
// Drawing

// Scratch lists for painting one line: the caller's spans, the decorations and the search matches on it.
root struct CodePaint {
    spans:       i64[>..] = [],
    decorations: i64[>..] = [],
    matches:     i64[>..] = [],
}

fn detail_code_sorted_spans(spans: const CodeSpan[:]) -> bool {
    for i in 1..max(1, spans.len) { if spans[i].line < spans[i - 1].line { return false; } }
    return true;
}

fn detail_code_line_spans(spans: const CodeSpan[:], sorted: bool, line: i64, out: i64[>..]&) {
    out.clear();
    if !sorted {
        for span, i in spans { if span.line == line { out.push(i); } }
        return;
    }
    var low = 0;
    var high = spans.len;
    while low < high {
        let middle = (low + high) / 2;
        if spans[middle].line < line { low = middle + 1; } else { high = middle; }
    }
    while low < spans.len && spans[low].line == line { out.push(low); low += 1; }
}

fn detail_code_in(line: i64, column: i64, from: CodePosition, to: CodePosition) -> bool {
    let at = CodePosition { line, column };
    return !detail_code_less(at, from) && detail_code_less(at, to);
}

// The style of the glyph at `column` of `line`.
fn detail_code_style(base: Style, line: i64, column: i64, paint: const CodePaint&, spans: const CodeSpan[:],
                     editor:       const CodeEditor&, options: CodeEditorOptions, selection_from: CodePosition,
                     selection_to: CodePosition, bracket: CodePosition, partner: CodePosition, has_bracket: bool,
                     query: i64) -> Style {
    var style = base;
    for index in paint.spans {
        let span = spans[index];
        if column >= span.start && column < span.end { style = patch_style(style, span.style); }
    }
    for index in paint.decorations {
        let decoration = editor.decorations[index];
        if detail_code_in(line, column, decoration.from, decoration.to) { style = patch_style(style, decoration.style); }
    }
    var i = 0;
    while i < paint.matches.len {
        if column >= paint.matches[i] && column < paint.matches[i] + query { style = patch_style(style, options.match_style); }
        i += 1;
    }
    if has_bracket && ((line == bracket.line && column == bracket.column) || (line == partner.line && column == partner.column)) {
        style = patch_style(style, options.bracket_style);
    }
    if detail_code_in(line, column, selection_from, selection_to) { style = patch_style(style, options.selection); }
    return style;
}

fn detail_code_put(frame: Frame&, clip: Rect, x: i64, y: i32, glyph: const u8[:], width: i64, style: Style) {
    if x < clip.x || x + width > detail_right(clip) || y < clip.y || y >= detail_bottom(clip) { return; }
    detail_put(frame, detail_index(frame.area, x as i32, y), glyph, width as i32, style);
}

// Draw the editor into `area`: an optional mark column and line-number gutter, the text with soft wrap or
// horizontal scrolling, and a scrollbar on the right. The view scrolls to the caret when it moved. Styles
// apply in this order: `options.style`, `current_line` on the caret's line, a mark's `row`, the caller's
// `spans` (syntax highlighting, sorted by line), decorations, `search` matches, the matching bracket and
// the selection. The terminal cursor goes to the caret when `options.focused`. `now` expires decorations.
fn code_draw(frame: Frame&, area: Rect, editor: CodeEditor&, options: CodeEditorOptions = CodeEditorOptions { .. },
             spans: const CodeSpan[:] = NO_CODE_SPANS[..], marks: const CodeMark[:] = NO_CODE_MARKS[..],
             now: i64 = clock_ns()) {
    detail_code_ready(editor);
    let clip = intersect(frame.area, area);
    editor.row_count = 0;
    if clip.width <= 0 || clip.height <= 0 { return; }
    let layout = detail_code_configure(editor, area, options);
    code_expire_decorations(editor, now);
    if editor.follow { detail_code_follow(editor); }
    editor.follow = false;
    fill(frame, clip, options.style);
    fill(frame, intersect(clip, layout.gutter), options.gutter_style);

    let count = code_line_count(editor);
    let tab = editor.tab_width as i64;
    let width = layout.text.width as i64;
    let sorted = detail_code_sorted_spans(spans);
    let selection_from, selection_to = code_selection(editor);
    var bracket = CodePosition { .. };
    var partner = CodePosition { .. };
    var has_bracket = false;
    if options.brackets && options.focused { bracket, partner, has_bracket = code_matching_bracket(editor); }
    var paint = CodePaint { .. };
    var starts: i64[>..] = [];
    var y = 0;
    var line = editor.scroll_line;
    var row = editor.scroll_row;
    var caret_x: i64 = -1;
    var caret_y: i64 = -1;
    while y < layout.text.height && line < count {
        let content = code_line(editor, line);
        if editor.wrap { detail_code_rows(content, width, tab, starts); }
        else { starts.clear(); starts.push(0); }
        let current = line == editor.caret.line;
        var base = options.style;
        if current { base = patch_style(base, options.current_line); }
        var mark_index = -1;
        for mark, index in marks {
            if mark.line != line { continue; }
            base = patch_style(base, mark.row);
            if mark.glyph.len > 0 { mark_index = index; }
        }
        detail_code_line_spans(spans, sorted, line, paint.spans);
        paint.decorations.clear();
        for decoration, index in code_decorations(editor) {
            if decoration.from.line <= line && decoration.to.line >= line { paint.decorations.push(index); }
        }
        paint.matches.clear();
        if options.search.len > 0 {
            var at = 0;
            while at + options.search.len <= content.len {
                let found = detail_code_search(content[at..], options.search, options.search_case);
                if found < 0 { break; }
                paint.matches.push(at + found);
                at += found + options.search.len;
            }
        }
        let selected_break = detail_code_in(line, content.len, selection_from, selection_to) && line + 1 < count;
        while row < starts.len && y < layout.text.height {
            let screen_y = layout.text.y + y as i32;
            let start = starts[row];
            let end = if row + 1 < starts.len { starts[row + 1] } else { content.len };
            detail_code_add(editor.rows, editor.row_count, CodeRow { line, start, end });
            let row_rect = Rect { layout.text.x, screen_y, layout.text.width, 1 };
            if base != options.style { fill(frame, intersect(clip, row_rect), base); }
            // Gutter.
            if row == 0 && layout.gutter.width > 0 {
                if options.marks && mark_index >= 0 {
                    let mark = marks[mark_index];
                    text(frame, intersect(clip, layout.gutter), layout.gutter.x, screen_y, mark.glyph,
                         patch_style(options.gutter_style, mark.style));
                }
                if options.line_numbers {
                    var number: u8[>..] = [];
                    format_int(number, line + 1, 10, layout.digits, ' ');
                    let number_style = if current { patch_style(options.gutter_style, options.gutter_current) } else { options.gutter_style };
                    let number_x = layout.gutter.x + (if options.marks { 1 } else { 0 });
                    text(frame, intersect(clip, layout.gutter), number_x, screen_y, number, number_style);
                }
            }
            // Text.
            let skip = if editor.wrap { 0 } else { editor.scroll_x };
            var x: i64 = 0;
            var at = if editor.wrap { start } else { 0 };
            while at < end {
                let next, cells = detail_code_cell(content, at, x, tab);
                if x >= skip + width { break; }
                let screen_x = layout.text.x + x - skip;
                if x + cells > skip {
                    let style = detail_code_style(base, line, at, paint, spans, editor, options, selection_from, selection_to,
                                                  bracket, partner, has_bracket, options.search.len);
                    let byte = content[at];
                    if x < skip || x + cells > skip + width {
                        // A glyph cut by an edge shows as blank cells.
                        for i in cells {
                            let cell_x = x + i;
                            if cell_x >= skip && cell_x < skip + width {
                                detail_code_put(frame, clip, layout.text.x + cell_x - skip, screen_y, " ", 1, style);
                            }
                        }
                    } else if byte == '\t' {
                        for i in cells { detail_code_put(frame, clip, screen_x + i, screen_y, " ", 1, style); }
                    } else if byte < 32 || byte == 127 {
                        detail_code_put(frame, clip, screen_x, screen_y, "�", 1, style);
                    } else if cells == 1 && byte >= 32 && byte < 127 {
                        detail_code_put(frame, clip, screen_x, screen_y, content[at..next], 1, style);
                    } else {
                        let grain = detail_grapheme(content, at);
                        detail_code_put(frame, clip, screen_x, screen_y, if grain.replace { "�" } else { content[at..next] }, cells, style);
                    }
                }
                x += cells;
                at = next;
            }
            let last_row = row + 1 == starts.len;
            let caret = editor.caret;
            if line == caret.line && caret.column >= start && (caret.column < end || (last_row && caret.column == end)) {
                let from = if editor.wrap { start } else { 0 };
                caret_x = detail_code_x(content[from..], caret.column - from, tab) - skip;
                caret_y = y;
            }
            if last_row && selected_break && x >= skip && x < skip + width {
                let style = patch_style(base, options.selection);
                detail_code_put(frame, clip, layout.text.x + x - skip, screen_y, " ", 1, style);
            }
            y += 1;
            row += 1;
        }
        row = 0;
        line += 1;
    }
    editor.rows_for = editor.revision;
    editor.rows_line = editor.scroll_line;
    editor.rows_row = editor.scroll_row;
    if options.scrollbar && layout.bar.width > 0 {
        let viewport = max(1, layout.text.height as i64);
        scrollbar(frame, layout.bar, ScrollbarState { min(count, 4294967295) as u32, min(editor.scroll_line, 4294967295) as u32,
                                                      min(viewport, 4294967295) as u32 }, options.scrollbar_style);
    }
    if options.focused && caret_y >= 0 && caret_x >= 0 && caret_x <= width {
        let cursor_x = min(caret_x, max(0, width - 1));
        set_cursor(frame, layout.text.x + cursor_x as i32, layout.text.y + caret_y as i32);
    } else { hide_cursor(frame); }
}
