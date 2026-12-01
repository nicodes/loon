import loon from "..";
import loon.terminal;
import os;
import std;

fn key(code: loon_terminal::KeyCode, scalar: i64 = 0) -> loon_terminal::Event {
    return loon_terminal::Event.Key { loon_terminal::Key { code: code, scalar: scalar, .. } };
}

fn editors() {
    var editor = loon::Editor { .. };
    assert(loon::editor_handle(editor, key(loon_terminal::KeyCode.Character, 'A')));
    assert(loon::editor_handle(editor, key(loon_terminal::KeyCode.Character, 0x301)));
    assert(editor.value == "Á" && editor.caret == 3);
    assert(loon::editor_handle(editor, loon_terminal::Event.Paste, "界\r\nZ"));
    assert(editor.value == "Á界Z");
    assert(loon::editor_handle(editor, key(loon_terminal::KeyCode.Left)));
    assert(loon::editor_handle(editor, key(loon_terminal::KeyCode.Backspace)));
    assert(editor.value == "ÁZ");
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 4, 2));
    loon::editor_draw(frame, frame.area, editor, loon::EditorOptions { masked: true, .. });
    loon_test::assert_frame_lines(frame, ["••  ", "    "]);
    loon_test::assert_cursor(frame, loon::Cursor { 1, 0, true });
    let multiline = loon::EditorOptions { multiline: true, .. };
    loon::editor_set(editor, "界x\r\n123456", multiline);
    assert(editor.value == "界x\n123456");
    assert(loon::editor_handle(editor, key(loon_terminal::KeyCode.Up), "", multiline));
    assert(editor.caret == "界x".len);
    assert(loon::editor_handle(editor, key(loon_terminal::KeyCode.Right), "", multiline));
    assert(loon::editor_handle(editor, key(loon_terminal::KeyCode.End), "", multiline));
    loon::editor_draw(frame, frame.area, editor, multiline);
    loon_test::assert_frame_lines(frame, ["1234", "56  "]);
    loon_test::assert_cursor(frame, loon::Cursor { 2, 1, true });
    let limited = loon::EditorOptions { max_bytes: 2, .. };
    loon::editor_set(editor, "x界", limited);
    assert(editor.value == "x");
}

fn navigation() {
    var results: loon::FuzzyMatch[>..] = [];
    loon::fuzzy_filter("DN城", ["Dark night 城", "DN城", "DNS"], results);
    assert(results.len == 2 && results[0].index == 1 && results[1].index == 0);
    var tree = [loon::TreeNode { 0, "Production", false }, loon::TreeNode { 1, "Database", true }, loon::TreeNode { 0, "Development", true }];
    var state = loon::ListState { selected: 0, .. };
    var visible: i64[>..] = [];
    loon::tree_visible(tree, visible);
    assert(visible == [0, 2]);
    let right = loon_terminal::Key { loon_terminal::KeyCode.Right, .. };
    assert(loon::tree_handle(tree, state, right) && tree[0].expanded);
    assert(loon::tree_handle(tree, state, right) && state.selected == 1);
    var output = loon::Frame { .. };
    var canvas = loon::Frame { .. };
    assert(loon::begin(canvas, 6, 3) && loon::begin(output, 3, 2));
    loon::text(canvas, canvas.area, 0, 1, "ABCDEF");
    var scroll = loon::ScrollView { .. };
    loon::view_scroll(scroll, output.area, canvas.area, 2, 1);
    loon::scroll_view(output, output.area, canvas, scroll);
    loon_test::assert_frame_lines(output, ["CDE", "   "]);
}

fn controls() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 8, 3));
    var pager = loon::Paginator { page_size: 5, .. };
    loon::page_move(pager, 11, 99);
    let first, end = loon::page_bounds(pager, 11);
    assert(first == 10 && end == 11);
    loon::paginator(frame, loon::Rect { 0, 0, 8, 1 }, pager, 11, true);
    loon::spinner(frame, loon::Rect { 0, 1, 8, 1 }, 80);
    var clock = loon::Stopwatch { .. };
    loon::stopwatch_start(clock, 1000);
    loon::stopwatch_stop(clock, 2234);
    assert(loon::countdown(clock, 5000, 9999) == 3766);
    loon::clock_display(frame, loon::Rect { 0, 2, 8, 1 }, loon::stopwatch_elapsed(clock, 9999));
    loon_test::assert_frame_lines(frame, ["○○●     ", "⠙       ", "00:01   "]);
    let accepted = [loon_terminal::Key { loon_terminal::KeyCode.Home, .. }];
    let binding = loon::Binding { keys: accepted, label: "Home", description: "start", .. };
    assert(loon::key_matches(binding, accepted[0]));
    let colors = [loon::GradientStop { 1.0, 0x0000ff }, loon::GradientStop { 0.0, 0xff0000 }];
    assert(loon::gradient_color(colors, 0.5) == loon::rgb(0x800080));
    loon::gauge(frame, frame.area, 1.0, loon::Gauge { gradient: colors, .. });
    let left, found_left = loon::cell_at(frame, 0, 0);
    let right, found_right = loon::cell_at(frame, 7, 0);
    assert(found_left && found_right && left.style.fg == loon::rgb(0xff0000) && right.style.fg == loon::rgb(0x0000ff));
}

fn files() {
    let root = resource_dir();
    var picker = loon::FilePicker { .. };
    assert(loon::picker_open(picker, root, ".goose"));
    var target = -1;
    for i in picker.entries.len {
        let entry = picker.entries[i];
        if picker.names[entry.start..entry.end] == "interaction.goose" { target = i; }
    }
    assert(target >= 0);
    picker.state.selected = target;
    var selected: u8[>..] = [];
    let enter = loon_terminal::Key { loon_terminal::KeyCode.Enter, .. };
    assert(loon::picker_handle(picker, enter, selected, ".goose") == loon::PickerResult.SelectedFile);
    assert(file_exists(selected));
}

fn main() {
    editors();
    navigation();
    controls();
    files();
    composition();
    print("Interactive widget checks passed");
}

fn composition() {
    var left = loon::Frame { .. };
    var right = loon::Frame { .. };
    var joined = loon::Frame { .. };
    var expected = loon::Frame { .. };
    assert(loon::begin(left, 2, 1) && loon::begin(right, 1, 2));
    let styled = loon::Style { bold: true, .. };
    loon::text(left, left.area, 0, 0, "界", styled);
    loon::text(right, right.area, 0, 0, "A");
    loon::text(right, right.area, 0, 1, "B");
    assert(loon::join_frames(joined, left, right, loon::Axis.Horizontal, 1, loon::Align.Right));
    assert(loon::begin(expected, 4, 2));
    loon::text(expected, expected.area, 3, 0, "A");
    loon::text(expected, expected.area, 0, 1, "界", styled);
    loon::text(expected, expected.area, 3, 1, "B");
    loon_test::assert_frame(joined, expected);
    assert(loon::scroll_region(joined, 0, 2, 1));
    loon_test::assert_frame_lines(joined, ["界 B", "    "]);
    assert(loon::scroll_region(joined, 0, 2, -1));
    loon_test::assert_frame_lines(joined, ["    ", "界 B"]);
}
