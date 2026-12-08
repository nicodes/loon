import platform;
import loon from "..";

fn borders() {
    var frame = loon::Frame { .. };
    var snapshot: u8[>..] = [];
    assert(loon::begin(frame, 12, 6));
    let body = loon::draw_block(frame, loon::Rect { 0, 0, 12, 5 }, loon::Block {
        border:  loon::Border { kind: loon::BorderKind.Rounded, .. },
        padding: loon::Insets { left: 1, top: 1, .. }, ..
    }, [loon::Title { text: "X", align: loon::Align.Right, .. },
        loon::Title { text: "Z", align: loon::Align.Center, bottom: true, .. }]);
    assert(body == loon::Rect { 2, 2, 9, 2 });
    assert(loon::glyph_at(frame, 0, 0) == "╭" && loon::glyph_at(frame, 10, 0) == "X");
    assert(loon::glyph_at(frame, 5, 4) == "Z" && loon::glyph_at(frame, 11, 4) == "╯");
    loon::shadow(frame, loon::Rect { 0, 0, 11, 5 });
    let shaded, _ = loon::cell_at(frame, 11, 3);
    let untouched, _ = loon::cell_at(frame, 10, 3);
    assert(shaded.style.dim && !untouched.style.dim);
    assert(loon::begin(frame, 9, 3));
    let join = loon::Border { join: loon::BorderJoin.Merge, .. };
    loon::draw_block(frame, loon::Rect { 0, 0, 5, 3 }, loon::Block { border: join, .. });
    loon::draw_block(frame, loon::Rect { 4, 0, 5, 3 }, loon::Block { border: join, .. });
    loon::snapshot(frame, snapshot);
    assert(snapshot == "┌───┬───┐\n│   │   │\n└───┴───┘\n");
    loon::clear(frame, frame.area);
    loon::draw_border(frame, frame.area, loon::Border { edges: loon::Edges { left: false, right: false, .. }, .. },
        loon::BorderGlyphs { "=", ":", "+", "+", "+", "+" });
    assert(loon::glyph_at(frame, 0, 0) == "=" && loon::glyph_at(frame, 0, 1) == " ");
}

fn lists_tables_and_tabs() {
    var frame = loon::Frame { .. };
    var list_state = loon::ListState { selected: 1, .. };
    let items = [loon::ListItem { "Live", .. }, loon::ListItem { "Queued\nJob 2", .. }];
    assert(loon::begin(frame, 9, 4));
    loon::list(frame, frame.area, items, list_state, loon::ListOptions {
        marker: ">", repeat_marker: true, direction: loon::ListDirection.Up, ..
    });
    assert(loon::glyph_at(frame, 0, 1) == ">" && loon::glyph_at(frame, 1, 1) == "Q");
    assert(loon::glyph_at(frame, 0, 2) == ">" && loon::glyph_at(frame, 1, 2) == "J");
    assert(loon::glyph_at(frame, 1, 3) == "L");

    let columns: loon::Constraint[2] = [loon::Constraint.Length { 4 }, loon::Constraint.Fill { 1 }];
    let head = [loon::TableCell { "Site", .. }, loon::TableCell { "Jobs", .. }];
    let row1 = [loon::TableCell { "EU", .. }, loon::TableCell { "20", .. }];
    let row2 = [loon::TableCell { "APAC\nAU", .. }, loon::TableCell { text: "17", align: loon::Align.Right, .. }];
    let row3 = [loon::TableCell { "US", .. }, loon::TableCell { "6", .. }];
    let foot = [loon::TableCell { "All", .. }, loon::TableCell { "43", .. }];
    let rows = [loon::TableRow { cells: row1, .. }, loon::TableRow { cells: row2, height: 2, .. },
                loon::TableRow { cells: row3, .. }];
    var state = loon::TableState { row: 2, column: 1, .. };
    assert(loon::begin(frame, 11, 5));
    loon::table(frame, frame.area, rows, state, loon::Table { header: loon::TableRow { cells: head, .. },
        footer: loon::TableRow { cells: foot, .. }, columns: columns, marker: ">", .. });
    assert(state.offset == 1 && loon::glyph_at(frame, 1, 0) == "S");
    assert(loon::glyph_at(frame, 1, 2) == "A" && loon::glyph_at(frame, 10, 1) == "7");
    assert(loon::glyph_at(frame, 0, 3) == ">" && loon::glyph_at(frame, 6, 3) == "6");
    let active_cell, _ = loon::cell_at(frame, 6, 3);
    assert(active_cell.style.reverse && active_cell.style.underline);
    assert(loon::glyph_at(frame, 1, 4) == "A");

    let first = [loon::Span { "Job", .. }];
    let second = [loon::Span { text: "Log", style: loon::StylePatch { bold: loon::Toggle.On, .. } }];
    loon::tabs(frame, loon::Rect { 0, 0, 11, 1 }, [loon::Line { first, .. }, loon::Line { second, .. }], 1);
    let tab, _ = loon::cell_at(frame, 7, 0);
    assert(loon::glyph_at(frame, 5, 0) == "│" && loon::glyph_at(frame, 7, 0) == "L" && tab.style.reverse && tab.style.bold);
}

fn metrics() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 10, 6));
    loon::gauge(frame, loon::Rect { 0, 0, 10, 2 }, 0.25);
    assert(loon::glyph_at(frame, 1, 0) == "█" && loon::glyph_at(frame, 2, 0) == "▌");
    assert(loon::glyph_at(frame, 3, 1) == "2" && loon::glyph_at(frame, 5, 1) == "%");
    loon::line_gauge(frame, loon::Rect { 0, 2, 10, 1 }, 0.5, loon::LineGauge { label: "CPU", .. });
    assert(loon::glyph_at(frame, 4, 2) == "━" && loon::glyph_at(frame, 7, 2) == "─");
    loon::scrollbar(frame, frame.area, loon::ScrollbarState { 8, 6, 2 }, loon::Scrollbar { start: "^", end: "v", .. });
    assert(loon::glyph_at(frame, 9, 0) == "^" && loon::glyph_at(frame, 9, 4) == "█" && loon::glyph_at(frame, 9, 5) == "v");
    loon::scrollbar(frame, frame.area, loon::ScrollbarState { 40, 0, 10 }, loon::Scrollbar { side: loon::ScrollbarSide.Bottom, .. });
    assert(loon::glyph_at(frame, 0, 5) == "█" && loon::glyph_at(frame, 2, 5) == "─");
    let readings: u64[3] = [0, 4, 8];
    loon::sparkline(frame, loon::Rect { 0, 3, 3, 1 }, readings);
    assert(loon::glyph_at(frame, 0, 3) == " " && loon::glyph_at(frame, 1, 3) == "▄" && loon::glyph_at(frame, 2, 3) == "█");
    let samples = [loon::SparkBar { 8, .. }, loon::SparkBar { value: 0, available: false, .. }];
    loon::sparkline(frame, loon::Rect { 0, 4, 2, 1 }, samples, loon::Sparkline { reverse: true, missing: "?", .. });
    assert(loon::glyph_at(frame, 1, 4) == "█" && loon::glyph_at(frame, 0, 4) == "?");
    assert(loon::begin(frame, 12, 6));
    let day = [loon::Bar { value: 8, label: "AM", .. }, loon::Bar { value: 4, label: "PM", .. }];
    let groups = [loon::BarGroup { bars: day, label: "Tue" }];
    loon::bar_chart(frame, frame.area, groups, loon::BarChart { width: 3, show_values: false, .. });
    assert(loon::glyph_at(frame, 0, 0) == "█" && loon::glyph_at(frame, 4, 0) == " ");
    assert(loon::glyph_at(frame, 4, 2) == "█" && loon::glyph_at(frame, 0, 4) == "A");
    assert(loon::glyph_at(frame, 2, 5) == "T");
    loon::bar_chart(frame, frame.area, day, loon::BarChart { direction: loon::Axis.Horizontal, width: 1, show_values: false, .. });
    assert(loon::glyph_at(frame, 0, 0) == "A" && loon::glyph_at(frame, 11, 0) == "█");
    assert(loon::glyph_at(frame, 0, 2) == "P" && loon::glyph_at(frame, 10, 2) == " ");
}

fn calendar_cases() {
    assert(loon::days_in_month(2024, 2) == 29 && loon::days_in_month(1900, 2) == 28);
    assert(loon::days_in_month(2000, 2) == 29 && loon::days_in_month(2024, 0) == 0);
    let day, valid = loon::weekday(loon::Date { 2024, 2, 1 });
    assert(valid && day == loon::Weekday.Thursday);
    let early, known = loon::weekday(loon::Date { 0, 1, 1 });
    assert(known && early == loon::Weekday.Saturday);
    let _, bad_date = loon::weekday(loon::Date { 2023, 2, 29 });
    assert(!bad_date);
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 21, 8));
    let events = [loon::CalendarEvent { loon::Date { 2024, 2, 1 }, loon::StylePatch { reverse: loon::Toggle.On, .. } }];
    loon::calendar(frame, frame.area, 2024, 2, events, loon::Calendar { surrounding: true, .. });
    let saved, _ = loon::cell_at(frame, 13, 2);
    assert(loon::glyph_at(frame, 13, 2) == "1" && saved.style.reverse);
    assert(loon::glyph_at(frame, 0, 2) == "2" && loon::glyph_at(frame, 1, 2) == "8");
    assert(loon::glyph_at(frame, 4, 0) == "F");
    loon::calendar(frame, frame.area, 2024, 2, events, loon::Calendar { first_weekday: loon::Weekday.Monday, .. });
    assert(loon::glyph_at(frame, 0, 1) == "M" && loon::glyph_at(frame, 10, 2) == "1");
}

fn tiny_viewports() {
    var frame = loon::Frame { .. };
    var table_state = loon::TableState { row: 0, .. };
    var list_state = loon::ListState { selected: 0, .. };
    let cells = [loon::TableCell { "界", .. }];
    let rows = [loon::TableRow { cells, .. }];
    let items = [loon::ListItem { "界\nsmall", .. }];
    let bars = [loon::Bar { value: 1, label: "界", .. }];
    for width in 4 {
        for height in 4 {
            assert(loon::begin(frame, width as i32, height as i32));
            let view = loon::Rect { -1, -1, (width + 1) as i32, (height + 1) as i32 };
            loon::panel(frame, view, "界");
            loon::paragraph(frame, view, "界\naa", loon::Paragraph { wrap: loon::Wrap.WordTrim, .. });
            loon::table(frame, view, rows, table_state);
            loon::list(frame, view, items, list_state);
            loon::calendar(frame, view, 2024, 2);
            loon::gauge(frame, view, 0.9);
            loon::line_gauge(frame, view, 0.9);
            loon::scrollbar(frame, view, loon::ScrollbarState { 10, 0, 3 });
            loon::bar_chart(frame, view, bars);
            loon::tabs(frame, view, ["界"], 0);
            assert(frame.cells.len == width * height);
        }
    }
}

fn main() {
    borders();
    lists_tables_and_tabs();
    metrics();
    calendar_cases();
    tiny_viewports();
    print("Block, list, table, tab, indicator, and calendar checks passed");
}
