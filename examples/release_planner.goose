import loon from "..";
import os;

fn summary(frame: loon::Frame&, body: loon::Rect) {
    let title = [loon::Span { text: "Release 4.12", style: loon::StylePatch { bold: loon::Toggle.On, .. } },
                 loon::Span { " · Tuesday 15 December", .. }];
    let empty = [loon::Span { "", .. }];
    let owner = [loon::Span { "Owner  ", .. }, loon::Span { text: "Platform", style: loon::StylePatch { underline: loon::Toggle.On, .. } }];
    let details = [loon::Span { "Canary in EU. Promote after the payment replay and cache warm-up complete. Roll back if the elevated error rate persists for five minutes.", .. }];
    let lines = [loon::Line { title, .. }, loon::Line { empty, .. }, loon::Line { owner, .. }, loon::Line { details, .. }];
    loon::paragraph(frame, body, lines, loon::Paragraph { wrap: loon::Wrap.WordTrim, .. });
}

fn main() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 70, 13));
    let columns: loon::Constraint[2] = [loon::Constraint.Length { 26 }, loon::Constraint.Fill { 1 }];
    var areas: loon::Rect[>..] = [];
    loon::arrange(frame.area, loon::Axis.Horizontal, columns, areas, loon::Layout { spacing: 1, .. });
    let month = loon::panel(frame, areas[0], " Change calendar ");
    let details = loon::panel(frame, areas[1], " Release notes ");
    let maintenance = loon::StylePatch { underline: loon::Toggle.On, .. };
    let release = loon::StylePatch { reverse: loon::Toggle.On, bold: loon::Toggle.On, .. };
    let events = [loon::CalendarEvent { loon::Date { 2026, 12, 8 }, maintenance },
                  loon::CalendarEvent { loon::Date { 2026, 12, 15 }, release },
                  loon::CalendarEvent { loon::Date { 2026, 12, 22 }, maintenance }];
    loon::calendar(frame, month, 2026, 12, events, loon::Calendar { first_weekday: loon::Weekday.Monday, surrounding: true, .. });
    let reminders = loon::Rect { month.x, month.y + 8, month.width, 3 };
    loon::paragraph(frame, reminders, "08  Database maintenance\n15  Release 4.12\n22  Index maintenance");
    summary(frame, details);
    let progress = loon::Rect { details.x, details.y + 8, details.width, 1 };
    loon::line_gauge(frame, progress, 3.0 / 4.0, loon::LineGauge { label: "Checks 3/4", .. });
    var output: u8[>..] = [];
    loon::snapshot(frame, output);
    write_stdout(output);
}
