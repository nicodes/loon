namespace release_planner_demo;

import .theme;
import std;

fn notes(frame: loon::Frame&, area: loon::Rect, scheduled: bool) {
    let body = example_ui::box(frame, area, "Release notes", example_ui::VIOLET);
    if !scheduled {
        example_ui::line(frame, body, "No changes are scheduled for this month.", example_ui::style(example_ui::MUTED));
        return;
    }
    let title = [loon::Span { text: "Release 4.12", style: loon::StylePatch { fg: example_ui::color(example_ui::CYAN), bold: loon::Toggle.On, .. } },
                 loon::Span { " · Tuesday 15 December", .. }];
    let empty = [loon::Span { "", .. }];
    let owner = [loon::Span { "Owner  ", .. }, loon::Span { text: "Platform", style: loon::StylePatch { underline: loon::Toggle.On, .. } }];
    let details = [loon::Span { "Start with a canary in Europe. Promote after the payment replay and cache warm-up complete. Roll back if the elevated error rate persists for five minutes.", .. }];
    let lines = [loon::Line { title, .. }, loon::Line { empty, .. }, loon::Line { owner, .. }, loon::Line { details, .. }];
    let text_area = loon::inner(body, loon::Insets { bottom: 1, .. });
    loon::paragraph(frame, text_area, lines, loon::Paragraph { style: example_ui::style(), wrap: loon::Wrap.WordTrim, .. });
    loon::line_gauge(frame, example_ui::row(body, body.height - 1), 0.75, loon::LineGauge {
        style: example_ui::style(), filled: example_ui::style(example_ui::GREEN), unfilled: example_ui::style(example_ui::BORDER), label: "Checks 3/4", ..
    });
}

fn paint(frame: loon::Frame&, area: loon::Rect, year: i32, month: u8) {
    let scheduled = year == 2026 && month == 12;
    var calendar = area;
    if area.width >= 59 {
        let columns: loon::Constraint[2] = [loon::Constraint.Length { 28 }, loon::Constraint.Fill { 1 }];
        var panes: loon::Rect[>..] = [];
        loon::arrange(area, loon::Axis.Horizontal, columns, panes, loon::Layout { spacing: 1, .. });
        calendar = panes[0];
        notes(frame, panes[1], scheduled);
    }
    let body = example_ui::box(frame, calendar, "Change calendar");
    let maintenance = loon::StylePatch { fg: example_ui::color(example_ui::AMBER), underline: loon::Toggle.On, .. };
    let release = loon::StylePatch { fg: example_ui::color(example_ui::BACKGROUND), bg: example_ui::color(example_ui::GREEN), bold: loon::Toggle.On, .. };
    let events = [loon::CalendarEvent { loon::Date { 2026, 12, 8 }, maintenance },
                  loon::CalendarEvent { loon::Date { 2026, 12, 15 }, release },
                  loon::CalendarEvent { loon::Date { 2026, 12, 22 }, maintenance }];
    loon::calendar(frame, body, year, month, events, loon::Calendar {
        style:         example_ui::style(), month_style: example_ui::style(example_ui::CYAN, example_ui::PANEL, true),
        weekday_style: example_ui::style(example_ui::MUTED), surrounding_style: example_ui::style(example_ui::BORDER),
        first_weekday: loon::Weekday.Monday, surrounding: true, ..
    });
    if scheduled {
        let reminders = loon::inner(body, loon::Insets { top: 9, .. });
        loon::paragraph(frame, reminders, "08  Database maintenance\n15  Release 4.12\n22  Index maintenance",
                        loon::Paragraph { style: example_ui::style(example_ui::MUTED), .. });
    }
}
