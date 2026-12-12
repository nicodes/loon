import loon from "..";

fn test_layout() {
    var result: loon::Rect[>..] = [];
    let area = loon::Rect { 4, 3, 10, 5 };
    loon::split(area, loon::Axis.Horizontal, [loon::flex(), loon::fixed(3), loon::flex(2)], result);
    assert(result == [loon::Rect { 4, 3, 2, 5 }, loon::Rect { 6, 3, 3, 5 }, loon::Rect { 9, 3, 5, 5 }]);
    loon::split(area, loon::Axis.Vertical, [loon::flex(), loon::fixed(4), loon::fixed(4)], result);
    assert(result == [loon::Rect { 4, 3, 10, 0 }, loon::Rect { 4, 3, 10, 4 }, loon::Rect { 4, 7, 10, 1 }]);
    assert(loon::intersect(area, loon::Rect { 12, 0, 4, 4 }) == loon::Rect { 12, 3, 2, 1 });
    assert(loon::inset(loon::Rect { 0, 0, 1, 2 }) == loon::Rect { 1, 1, 0, 0 });
    let edge = loon::Rect { 2147483647, 0, 4, 3 };
    loon::split(edge, loon::Axis.Horizontal, [loon::fixed(2), loon::flex()], result);
    assert(result == [loon::Rect { 2147483647, 0, 1, 3 }, loon::Rect { 2147483647, 0, 0, 3 }]);
}

fn test_text() {
    var frame = loon::Frame { .. };
    var output: u8[>..] = [];
    assert(loon::begin(frame, 8, 2));
    let style = loon::Style { fg: loon::Color.Indexed { index: 4 }, bold: true, .. };
    loon::text(frame, frame.area, 0, 0, "é界👩‍💻!", style);
    assert(loon::text_width("é界👩‍💻!") == 6);
    assert(loon::text_width("❤ ❤️ 🇩🇪 1️⃣") == 10);
    assert(loon::glyph_at(frame, 0, 0) == "é");
    assert(loon::glyph_at(frame, 1, 0) == "界");
    assert(loon::glyph_at(frame, 2, 0) == "");
    assert(loon::glyph_at(frame, 3, 0) == "👩‍💻");
    let cell, found = loon::cell_at(frame, 3, 0);
    assert(found && cell.style == style && cell.width == 2);

    let clip = loon::Rect { 1, 1, 5, 1 };
    loon::text(frame, clip, 0, 1, "界x界p界", style);
    loon::snapshot(frame, output);
    assert(output == "é界👩‍💻!  \n  x界p  \n");
    loon::text(frame, frame.area, 2, 0, "z");
    assert(loon::glyph_at(frame, 1, 0) == " " && loon::glyph_at(frame, 2, 0) == "z");
    loon::fill(frame, loon::Rect { 3, 0, 1, 1 }, style);
    assert(loon::glyph_at(frame, 3, 0) == " " && loon::glyph_at(frame, 4, 0) == " ");

    assert(loon::begin(frame, 8, 1));
    loon::text(frame, frame.area, 0, 0, "\x1b\x9b\xE2\x82Z\r\n\xCC\x81");
    loon::snapshot(frame, output);
    assert(output == "���Z��  \n");
    assert(loon::fill(frame, loon::Rect { 2147483647, 0, 1, 1 }, "界", style));
    loon::snapshot(frame, output);
    assert(output == "���Z��  \n");
    assert(!loon::begin(frame, -1, 2));
    assert(!loon::begin(frame, 4096, 4096));
    assert(frame.area == loon::Rect { 0, 0, 8, 1 });

    assert(loon::begin(frame, 6, 1));
    loon::text(frame, frame.area, 0, 0, "A界BC.", style);
    loon::blit(frame, frame, loon::Rect { 0, 0, 5, 1 }, loon::Point { 1, 0 });
    loon::snapshot(frame, output);
    assert(output == "AA界BC\n");
}

fn test_damage() {
    var frame = loon::Frame { .. };
    var display = loon::Frame { .. };
    var changed: loon::Point[>..] = [];
    assert(loon::begin(frame, 4, 1));
    loon::text(frame, frame.area, 1, 0, "界");
    loon::set_cursor(frame, 3, 0);
    let first = loon::present(display, frame, changed);
    assert(first.full && first.cursor_changed && changed.len == 4);
    assert(display.cursor == loon::Cursor { 3, 0, true });
    assert(loon::glyph_at(display, 1, 0) == "界");
    let idle = loon::present(display, frame, changed);
    assert(!idle.full && !idle.cursor_changed && changed.len == 0);

    assert(loon::begin(frame, 4, 1));
    loon::text(frame, frame.area, 0, 0, " x");
    let overwrite = loon::present(display, frame, changed);
    assert(!overwrite.full && overwrite.cursor_changed);
    assert(changed == [loon::Point { 1, 0 }, loon::Point { 2, 0 }]);
    assert(loon::glyph_at(display, 2, 0) == " ");

    let style = loon::Style { fg: loon::Color.Rgb { 20, 40, 60 }, .. };
    loon::text(frame, frame.area, 1, 0, "x", style);
    loon::present(display, frame, changed);
    assert(changed == [loon::Point { 1, 0 }]);
    loon::set_cursor(frame, 0, 0);
    let cursor = loon::present(display, frame, changed);
    assert(!cursor.full && cursor.cursor_changed && changed.len == 0);
    loon::set_cursor(frame, 4, 0);
    assert(!frame.cursor.visible);

    assert(loon::begin(frame, 1, 1));
    let resized = loon::present(display, frame, changed);
    assert(resized.full && changed == [loon::Point { 0, 0 }]);
    assert(loon::begin(frame, 0, 0));
    let emptied = loon::present(display, frame, changed);
    assert(emptied.full && changed.len == 0 && display.area == loon::Rect { .. });
}

fn test_widgets() {
    var frame = loon::Frame { .. };
    var state = loon::ListState { .. };
    var output: u8[>..] = [];
    let items = ["one", "two", "three", "four"];
    assert(loon::begin(frame, 7, 4));
    let body = loon::panel(frame, frame.area, "Items");
    loon::list_move(state, items.len, 3);
    loon::list(frame, body, items, state);
    assert(state.selected == 2 && state.offset == 1);
    let selection, found = loon::cell_at(frame, 1, 2);
    assert(found && selection.style.reverse);
    let other, other_found = loon::cell_at(frame, 1, 1);
    assert(other_found && !other.style.reverse);
    loon::snapshot(frame, output);
    assert(output == "┌Items┐\n│two  │\n│three│\n└─────┘\n");
    loon::list_move(state, items.len, 9223372036854775807);
    assert(state.selected == 3);
    loon::list_move(state, items.len, -9223372036854775808);
    assert(state.selected == 0);
    loon::list_move(state, 0, 1);
    assert(state.selected == -1 && state.offset == 0);
    assert(loon::begin(frame, 1, 2));
    loon::panel(frame, frame.area, "too long");
    loon::snapshot(frame, output);
    assert(output == "┌\n└\n");
}

// One cell at a time: clipping to the frame, wide glyphs, blanks and replacement.
fn test_put_cell() {
    var frame = loon::Frame { .. };
    var output: u8[>..] = [];
    let bold = loon::Style { bold: true, .. };
    assert(loon::begin(frame, 4, 2));
    assert(loon::put_cell(frame, 0, 0, "a", bold));
    assert(loon::put_cell(frame, 1, 0, "界"));
    assert(loon::glyph_at(frame, 1, 0) == "界" && loon::glyph_at(frame, 2, 0) == "");
    // A wide glyph needs both columns.
    assert(!loon::put_cell(frame, 3, 0, "界"));
    assert(loon::glyph_at(frame, 3, 0) == " ");
    // Outside the frame nothing is written.
    assert(!loon::put_cell(frame, -1, 0, "x") && !loon::put_cell(frame, 4, 0, "x") && !loon::put_cell(frame, 0, 2, "x"));
    // Overwriting the second half of a wide glyph blanks its first half.
    assert(loon::put_cell(frame, 2, 0, "b"));
    assert(loon::glyph_at(frame, 1, 0) == " " && loon::glyph_at(frame, 2, 0) == "b");
    // Only the first cluster is used; a combining sequence stays one cell.
    assert(loon::put_cell(frame, 0, 1, "e\xcc\x81xyz"));
    assert(loon::glyph_at(frame, 0, 1) == "e\xcc\x81");
    // Invalid bytes and lone marks become U+FFFD; an empty glyph is a blank cell with the style.
    assert(loon::put_cell(frame, 1, 1, "\xff"));
    assert(loon::put_cell(frame, 2, 1, "\xcc\x81"));
    assert(loon::put_cell(frame, 3, 1, "", bold));
    loon::snapshot(frame, output);
    assert(output == "a b \ne\xcc\x81\xef\xbf\xbd\xef\xbf\xbd \n");
    let cell, _ = loon::cell_at(frame, 3, 1);
    assert(cell.style == bold && cell.length == 0);

    // The same cells as one-cell `text` calls.
    var by_text = loon::Frame { .. };
    var by_cell = loon::Frame { .. };
    assert(loon::begin(by_text, 6, 1) && loon::begin(by_cell, 6, 1));
    let glyphs = ["x", "界", "─", "🙂", "e\xcc\x81"];
    var column: i32 = 0;
    for glyph in glyphs {
        loon::text(by_text, by_text.area, column, 0, glyph, bold);
        loon::put_cell(by_cell, column, 0, glyph, bold);
        column += 1;
    }
    var changed: loon::Point[>..] = [];
    loon::diff(by_text, by_cell, changed);
    assert(changed.len == 0);
}

fn main() {
    test_layout();
    test_text();
    test_damage();
    test_widgets();
    test_put_cell();
    print("Headless renderer checks passed");
}
