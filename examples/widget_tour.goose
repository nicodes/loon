namespace widget_tour;

import loon from "..";
import .shared.theme;
import os;
import std;

const DEFAULT_NODES: loon::TreeNode[8] = [
    loon::TreeNode { 0, "Production", true },
    loon::TreeNode { 1, "API gateway", true },
    loon::TreeNode { 1, "Job workers", true },
    loon::TreeNode { 1, "Search index", true },
    loon::TreeNode { 0, "Staging", false },
    loon::TreeNode { 1, "Canary gateway", true },
    loon::TreeNode { 1, "Shadow workers", true },
    loon::TreeNode { 0, "Development", true },
];

struct Model {
    page:        i64             = 0,
    expanded:    bool[8]         = [true, true, true, true, false, true, true, true],
    selection:   loon::ListState = loon::ListState { selected: 0, .. },
    year:        i32             = 2026,
    month:       u8              = 12,
    high_detail: bool            = true,
    show_routes: bool            = true,
}

fn nodes(model: const Model&) -> loon::TreeNode[8] {
    var outline = DEFAULT_NODES;
    for i in outline.len { outline[i].expanded = model.expanded[i]; }
    return outline;
}

fn update(model: Model&, _context: loon_terminal::EventLoop&, event: loon_terminal::Event,
          _payload: const u8[:]) -> loon_terminal::LoopAction {
    var key = loon_terminal::Key { loon_terminal::KeyCode.Character, .. };
    match event {
        Key value => { key = value.key; },
        Mouse value => {
            if value.mouse.button == loon_terminal::MouseButton.WheelUp { key.code = loon_terminal::KeyCode.Up; }
            else if value.mouse.button == loon_terminal::MouseButton.WheelDown { key.code = loon_terminal::KeyCode.Down; }
        },
        _ => {},
    }
    if key.action == loon_terminal::KeyAction.Release { return loon_terminal::LoopAction.Wait; }
    if key.code == loon_terminal::KeyCode.Escape || key.scalar == 'q' || (key.modifiers.control && key.scalar == 'c') {
        return loon_terminal::LoopAction.Quit;
    }
    if key.code == loon_terminal::KeyCode.Tab {
        model.page = (model.page + (if key.modifiers.shift { 2 } else { 1 })) % 3;
        return loon_terminal::LoopAction.Draw;
    }
    let active = match model.page {
        0 => {
            var outline = nodes(model);
            let handled = loon::tree_handle(outline, model.selection, key);
            for i in outline.len { model.expanded[i] = outline[i].expanded; }
            handled
        },
        1 => {
            if key.code == loon_terminal::KeyCode.Left || key.code == loon_terminal::KeyCode.Right {
                let delta = if key.code == loon_terminal::KeyCode.Left { -1 } else { 1 };
                let period = clamp((model.year as i64) * 12 + model.month - 1 + delta, 0, 119999);
                model.year = (period / 12) as i32;
                model.month = (period % 12 + 1) as u8;
                true
            } else { false }
        },
        _ => {
            if key.code == loon_terminal::KeyCode.Enter { model.high_detail = !model.high_detail; true }
            else if key.scalar == ' ' { model.show_routes = !model.show_routes; true }
            else { false }
        },
    };
    return if active { loon_terminal::LoopAction.Draw } else { loon_terminal::LoopAction.Wait };
}

fn outline(frame: loon::Frame&, area: loon::Rect, model: const Model&) {
    var tree_area = area;
    var brief = loon::Rect { .. };
    if area.width >= 62 {
        var panes: loon::Rect[>..] = [];
        let columns: loon::Constraint[2] = [loon::Constraint.Length { 27 }, loon::Constraint.Fill { 1 }];
        loon::arrange(area, loon::Axis.Horizontal, columns, panes, loon::Layout { spacing: 1, .. });
        tree_area = panes[0];
        brief = panes[1];
    }
    let tree = example_ui::box(frame, tree_area, "Environments");
    var state = model.selection;
    let rows = nodes(model);
    loon::tree(frame, tree, rows, state, example_ui::style(), example_ui::style(example_ui::CYAN, example_ui::SELECTED, true));
    if brief.width == 0 { return; }
    var visible: i64[>..] = [];
    loon::tree_visible(rows, visible);
    let selected = visible[clamp(state.selected, 0, visible.len - 1)];
    let descriptions = ["Public production services. Expand this environment to inspect running components.",
                        "Routes client requests and records upstream errors and response latency.",
                        "Consumes queued background jobs and retries transient failures.",
                        "Builds the query index and publishes it to regional replicas.",
                        "Release candidates run here before a production rollout.",
                        "Receives a small share of staged traffic for smoke tests.",
                        "Replays staging jobs to compare results with the stable build.",
                        "Developer builds and test fixtures run independently of staging and production."];
    let notes = example_ui::box(frame, brief, rows[selected].label, example_ui::VIOLET);
    loon::paragraph(frame, notes, descriptions[selected], loon::Paragraph { style: example_ui::style(), wrap: loon::Wrap.WordTrim, .. });
}

fn paint(model: const Model&, frame: loon::Frame&) {
    loon::fill(frame, frame.area, example_ui::style(example_ui::TEXT, example_ui::BACKGROUND));
    example_ui::bar(frame, example_ui::row(frame.area, 0), "Widget tour", "", example_ui::CYAN);
    if frame.area.height < 4 { return; }
    loon::tabs(frame, example_ui::row(frame.area, 1), ["Tree", "Calendar", "Map"], model.page, loon::Tabs {
        style:     example_ui::style(example_ui::MUTED, example_ui::BACKGROUND),
        highlight: loon::StylePatch { fg: example_ui::color(example_ui::CYAN), bg: example_ui::color(example_ui::SELECTED), bold: loon::Toggle.On, .. },
        divider:   "  ", ..
    });
    let body = loon::inner(frame.area, loon::Insets { top: 2, bottom: 1, .. });
    let controls = match model.page {
        0 => "↑/↓ select  ·  ←/→ collapse or expand",
        1 => "←/→ change month",
        _ => "Enter map detail  ·  Space routes",
    };
    example_ui::bar(frame, example_ui::row(frame.area, frame.area.height - 1), "Tab switch panel  ·  q quit", controls, example_ui::MUTED);
    match model.page {
        0 => { outline(frame, body, model); },
        1 => { paint_calendar(frame, body, model.year, model.month); },
        _ => { paint_map(frame, body, model.high_detail, model.show_routes); },
    }
}

fn release_notes(frame: loon::Frame&, area: loon::Rect, scheduled: bool) {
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

fn paint_calendar(frame: loon::Frame&, area: loon::Rect, year: i32, month: u8) {
    let scheduled = year == 2026 && month == 12;
    var calendar = area;
    if area.width >= 59 {
        let columns: loon::Constraint[2] = [loon::Constraint.Length { 28 }, loon::Constraint.Fill { 1 }];
        var panes: loon::Rect[>..] = [];
        loon::arrange(area, loon::Axis.Horizontal, columns, panes, loon::Layout { spacing: 1, .. });
        calendar = panes[0];
        release_notes(frame, panes[1], scheduled);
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

fn probe_map(frame: loon::Frame&, area: loon::Rect, high_detail: bool, show_routes: bool) {
    let body = example_ui::box(frame, area, if high_detail { "Probe map · high detail" } else { "Probe map · low detail" });
    var canvas = loon::Canvas { .. };
    if !loon::canvas_begin(canvas, body.width, body.height, loon::PlotBounds { -180.0, 180.0, -70.0, 85.0 }) { return; }
    loon::canvas_map(canvas, if high_detail { loon::MapDetail.High } else { loon::MapDetail.Low }, example_ui::style(example_ui::BORDER));
    if show_routes {
        loon::canvas_layer(frame, body, canvas);
        let routes = example_ui::style(example_ui::CYAN);
        loon::canvas_line(canvas, loon::PlotPoint { -74.0, 41.0 }, loon::PlotPoint { -0.13, 51.5 }, routes);
        loon::canvas_line(canvas, loon::PlotPoint { -0.13, 51.5 }, loon::PlotPoint { 103.82, 1.35 }, routes);
    }
    loon::render_canvas(frame, body, canvas);
    let label = example_ui::style(example_ui::GREEN, example_ui::PANEL, true);
    loon::canvas_label(frame, body, canvas, loon::PlotPoint { -74.0, 41.0 }, "● NYC", label);
    loon::canvas_label(frame, body, canvas, loon::PlotPoint { -0.13, 51.5 }, "● LON", label);
    loon::canvas_label(frame, body, canvas, loon::PlotPoint { 103.82, 1.35 }, "● SIN", label);
}

fn latencies(frame: loon::Frame&, area: loon::Rect) {
    let body = example_ui::box(frame, area, "Median RTT", example_ui::VIOLET);
    let bars = [
        loon::Bar { value: 32, label: "NYC", display_value: "32 ms", style: loon::StylePatch { fg: example_ui::color(example_ui::GREEN), .. }, .. },
        loon::Bar { value: 67, label: "LON", display_value: "67 ms", style: loon::StylePatch { fg: example_ui::color(example_ui::CYAN), .. }, .. },
        loon::Bar { value: 141, label: "SIN", display_value: "141 ms", style: loon::StylePatch { fg: example_ui::color(example_ui::VIOLET), .. }, .. },
    ];
    loon::bar_chart(frame, body, bars, loon::BarChart {
        direction: loon::Axis.Horizontal, width: 1, bar_gap: 1, maximum: 150,
        style:     example_ui::style(), bar_style: example_ui::style(example_ui::CYAN), label_style: example_ui::style(), ..
    });
    example_ui::line(frame, example_ui::row(body, 6), "Loss threshold 1%", example_ui::style(example_ui::MUTED));
    example_ui::line(frame, example_ui::row(body, 7), "All probes healthy", example_ui::style(example_ui::GREEN));
}

fn paint_map(frame: loon::Frame&, area: loon::Rect, high_detail: bool, show_routes: bool) {
    if area.width >= 62 {
        let columns: loon::Constraint[2] = [loon::Constraint.Percentage { 69 }, loon::Constraint.Fill { 1 }];
        var panes: loon::Rect[>..] = [];
        loon::arrange(area, loon::Axis.Horizontal, columns, panes, loon::Layout { spacing: 1, .. });
        probe_map(frame, panes[0], high_detail, show_routes);
        latencies(frame, panes[1]);
    } else { probe_map(frame, area, high_detail, show_routes); }
}

fn run<Session>(session: Session&) -> bool {
    var model = Model { .. };
    var context = loon_terminal::EventLoop { .. };
    return loon_terminal::run_loop(session, model, context, update, paint);
}

fn ::main() {
    let values = args();
    var model = widget_tour::Model { .. };
    for value in values[1..] {
        if value == "calendar" { model.page = 1; }
        else if value == "map" { model.page = 2; }
    }
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 88, 22));
    widget_tour::paint(model, frame);
    example_ui::print_preview(frame);
}
