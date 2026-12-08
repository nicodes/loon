import platform;
import loon from "..";

fn layout_cases() {
    var parts: loon::Rect[>..] = [];
    var gaps:  loon::Rect[>..] = [];
    let area = loon::Rect { 0, 0, 20, 4 };
    let sizes: loon::Constraint[4] = [loon::Constraint.Length { 2 }, loon::Constraint.Percentage { 25 },
        loon::Constraint.Ratio { 1, 4 }, loon::Constraint.Fill { 2 }];
    loon::arrange(area, loon::Axis.Horizontal, sizes, parts);
    assert(parts == [loon::Rect { 0, 0, 2, 4 }, loon::Rect { 2, 0, 5, 4 },
        loon::Rect { 7, 0, 5, 4 }, loon::Rect { 12, 0, 8, 4 }]);
    let flexible: loon::Constraint[3] = [loon::Constraint.Min { 2 }, loon::Constraint.Max { 4 },
        loon::Constraint.Fill { 2 }];
    loon::arrange(area, loon::Axis.Horizontal, flexible, parts, loon::Layout { spacing: 1, .. });
    assert(parts == [loon::Rect { 0, 0, 6, 4 }, loon::Rect { 7, 0, 4, 4 }, loon::Rect { 12, 0, 8, 4 }]);
    loon::layout_spacers(area, loon::Axis.Horizontal, parts, gaps);
    assert(gaps == [loon::Rect { 0, 0, 0, 4 }, loon::Rect { 6, 0, 1, 4 },
        loon::Rect { 11, 0, 1, 4 }, loon::Rect { 20, 0, 0, 4 }]);
    let boxes: loon::Constraint[2] = [loon::Constraint.Length { 4 }, loon::Constraint.Length { 4 }];
    loon::arrange(area, loon::Axis.Horizontal, boxes, parts, loon::Layout { justify: loon::Justify.Center, .. });
    assert(parts == [loon::Rect { 6, 0, 4, 4 }, loon::Rect { 10, 0, 4, 4 }]);
    loon::arrange(area, loon::Axis.Horizontal, boxes, parts, loon::Layout { justify: loon::Justify.SpaceBetween, .. });
    assert(parts[0].x == 0 && parts[1].x == 16);
    loon::arrange(area, loon::Axis.Horizontal, boxes, parts, loon::Layout { justify: loon::Justify.SpaceAround, .. });
    assert(parts[0].x == 3 && parts[1].x == 13);
    loon::arrange(area, loon::Axis.Horizontal, boxes, parts, loon::Layout { justify: loon::Justify.SpaceEvenly, .. });
    assert(parts[0].x == 4 && parts[1].x == 12);
    loon::arrange(area, loon::Axis.Horizontal, boxes, parts, loon::Layout { justify: loon::Justify.End, .. });
    assert(parts[0].x == 12 && parts[1].x == 16);
    loon::arrange(area, loon::Axis.Horizontal, boxes, parts, loon::Layout { justify: loon::Justify.Legacy, .. });
    assert(parts[1].width == 16);
    loon::arrange(loon::Rect { 0, 0, 7, 2 }, loon::Axis.Horizontal, boxes, parts, loon::Layout { spacing: -1, .. });
    assert(parts[0].width == 4 && parts[1] == loon::Rect { 3, 0, 4, 2 });
    let narrow: loon::Constraint[2] = [loon::Constraint.Length { 5 }, loon::Constraint.Min { 1 }];
    loon::arrange(area, loon::Axis.Vertical, narrow, parts,
        loon::Layout { margin: loon::Insets { left: 2, top: 1, .. }, .. });
    assert(parts == [loon::Rect { 2, 1, 18, 2 }, loon::Rect { 2, 3, 18, 1 }]);
    assert(loon::union(loon::Rect { 2, 3, 4, 2 }, loon::Rect { 1, 1, 3, 3 }) == loon::Rect { 1, 1, 5, 4 });
}

fn text_cases() {
    let red, valid = loon::parse_color("#ff0000");
    assert(valid && red == loon::rgb(0xff0000));
    let cyan, named = loon::parse_color(" LightCyan ");
    let expected: loon::Color = loon::Color.Indexed { 14 };
    assert(named && cyan == expected);
    let _, invalid = loon::parse_color("#-10000");
    assert(!invalid);
    let blue, found_blue = loon::palette_color(loon::Palette.Material, "blue");
    assert(found_blue && blue == loon::rgb(0x2196f3));
    let rose, found_rose = loon::palette_color(loon::Palette.Tailwind, "rose", 950);
    assert(found_rose && rose == loon::rgb(0x4c0519));
    let _, no_accent = loon::palette_color(loon::Palette.Material, "gray", 100, true);
    assert(!no_accent);
    let bold_red = loon::Style { fg: red, bold: true, .. };
    let spans = [loon::Span { "é", .. }, loon::Span { text: "界", style: loon::StylePatch { bold: loon::Toggle.Off,
        underline: loon::Toggle.On, underline_color: loon::ColorChange.Set { cyan }, .. } }];
    let line = loon::Line { spans: spans, align: loon::Align.Right, .. };
    assert(loon::line_width(line) == 3);
    var frame = loon::Frame { .. };
    var screen: u8[>..] = [];
    assert(loon::begin(frame, 7, 3));
    loon::paragraph(frame, frame.area, [line], loon::Paragraph { style: bold_red, .. });
    assert(loon::glyph_at(frame, 4, 0) == "é" && loon::glyph_at(frame, 5, 0) == "界");
    let cell, found = loon::cell_at(frame, 5, 0);
    assert(found && cell.style.fg == red && !cell.style.bold && cell.style.underline && cell.style.underline_color == cyan);
    loon::paragraph(frame, frame.area, "alpha beta\n   \nend", loon::Paragraph { wrap: loon::Wrap.WordTrim, scroll_y: 1, .. });
    loon::snapshot(frame, screen);
    assert(screen == "beta   \n       \nend    \n");
    loon::paragraph(frame, frame.area, "a界b\nc", loon::Paragraph { scroll_x: 2, .. });
    assert(loon::glyph_at(frame, 0, 0) == " " && loon::glyph_at(frame, 1, 0) == "b");
    loon::masked_text(frame, loon::Rect { 0, 2, 7, 1 }, "a👩‍💻界");
    assert(loon::glyph_at(frame, 0, 2) == "•" && loon::glyph_at(frame, 2, 2) == "•" && loon::glyph_at(frame, 3, 2) == " ");
}

fn memory_cases() {
    var display = loon::Frame { .. };
    var frame = loon::Frame { .. };
    var damage: loon::Point[>..] = [];
    let first, success = loon::draw(display, frame, 4, 3, damage) { f =>
        loon::text(f, f.area, 0, 0, "界!");
        loon::text(f, f.area, 0, 1, "two");
        loon::text(f, f.area, 0, 2, "three");
        loon::set_cursor(f, 2, 2);
    };
    assert(success && first.full && damage.len == 12 && display.cursor.visible);
    loon::style_area(display, loon::Rect { 1, 0, 1, 1 }, loon::StylePatch { bold: loon::Toggle.On, .. });
    let head, _ = loon::cell_at(display, 0, 0);
    let tail, _ = loon::cell_at(display, 1, 0);
    assert(head.style.bold && tail.style.bold);
    var history = loon::Scrollback { .. };
    loon::scroll_up(display, 1, history);
    var output: u8[>..] = [];
    loon::snapshot_scrollback(history, output);
    assert(output == "界! \n");
    let recorded, ok = loon::history_cell(history, 0, 0);
    assert(ok && recorded.style.bold);
    loon::snapshot(display, output);
    assert(output == "two \nthre\n    \n");
    assert(loon::resize(display, 2, 2));
    assert(!display.cursor.visible);
    loon::snapshot(display, loon::Rect { 1, 0, 1, 2 }, output);
    assert(output == "w\nh\n");
    loon::clear_scrollback(history);
    loon::snapshot_scrollback(history, output);
    assert(output == "");
    loon::clear(display, display.area);
    assert(loon::glyph_at(display, 0, 0) == " ");
    assert(loon::resize(display, 5, 1));
    assert(loon::fill(display, loon::Rect { -1, 0, 6, 1 }, "界"));
    assert(!loon::fill(display, display.area, "ab"));
    loon::snapshot(display, output);
    assert(output == " 界界\n");
}

fn main() {
    layout_cases();
    text_cases();
    memory_cases();
    print("Layout, styled text, and memory display checks passed");
}
