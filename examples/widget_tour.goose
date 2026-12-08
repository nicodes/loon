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

struct Change { day: u8, title: const u8[:], owner: const u8[:], notes: const u8[:] }
const CHANGES: Change[3] = [
    Change { 8, "Database maintenance", "Storage", "Rotate the primary database after the backup completes. Verify replica lag and reconnect the write pool." },
    Change { 15, "Release 4.12", "Platform", "Start with a canary in Europe. Promote after the payment replay and cache warm-up complete. Roll back if the elevated error rate persists for five minutes." },
    Change { 22, "Index maintenance", "Search", "Rebuild the product index in staging, then swap the alias after the document counts match." },
];

struct Probe { code: const u8[:], city: const u8[:], location: loon::PlotPoint, latency: u64 }
const PROBES: Probe[3] = [
    Probe { "NYC", "New York", loon::PlotPoint { -74.0, 41.0 }, 32 },
    Probe { "LON", "London", loon::PlotPoint { -0.13, 51.5 }, 67 },
    Probe { "SIN", "Singapore", loon::PlotPoint { 103.82, 1.35 }, 141 },
];

struct Model {
    page:        i64             = 0,
    expanded:    bool[8]         = [true, true, true, true, false, true, true, true],
    selection:   loon::ListState = loon::ListState { selected: 0, .. },
    year:        i32             = 2026,
    month:       u8              = 12,
    change:      i64             = 1,
    probe:       i64             = 0,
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
            } else if model.year == 2026 && model.month == 12 && (key.code == loon_terminal::KeyCode.Up || key.code == loon_terminal::KeyCode.Down) {
                let delta = if key.code == loon_terminal::KeyCode.Up { -1 } else { 1 };
                model.change = clamp(model.change + delta, 0, CHANGES.len - 1);
                true
            } else { false }
        },
        _ => {
            if key.code == loon_terminal::KeyCode.Enter { model.high_detail = !model.high_detail; true }
            else if key.scalar == ' ' { model.show_routes = !model.show_routes; true }
            else if key.code == loon_terminal::KeyCode.Left || key.code == loon_terminal::KeyCode.Right {
                let delta = if key.code == loon_terminal::KeyCode.Left { -1 } else { 1 };
                model.probe = (model.probe + PROBES.len + delta) % PROBES.len;
                true
            }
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
    let tree = example_ui::box(frame, tree_area, "Environments", example_ui::AMBER);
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
    let notes = example_ui::box(frame, brief, "Environment details", example_ui::AMBER);
    example_ui::line(frame, notes, rows[selected].label, example_ui::style(example_ui::TEXT, example_ui::PANEL, true));
    let tags = ["3 services", "Edge routing", "Background jobs", "Search indexing", "2 services", "Smoke testing", "Job replays", "Local builds"];
    example_ui::line(frame, example_ui::row(notes, 1), tags[selected], example_ui::style(example_ui::AMBER));
    let description = loon::inner(notes, loon::Insets { top: 3, .. });
    loon::paragraph(frame, description, descriptions[selected], loon::Paragraph { style: example_ui::style(), wrap: loon::Wrap.WordTrim, .. });
}

fn paint(model: const Model&, frame: loon::Frame&) {
    loon::fill(frame, frame.area, example_ui::style(example_ui::TEXT, example_ui::BACKGROUND));
    let status = if model.page != 2 { "" } else if model.show_routes { "Routes visible" } else { "Routes hidden" };
    example_ui::header(frame, "Widget tour", status, example_ui::AMBER);
    if frame.area.height < 4 { return; }
    let gutter: i32 = if frame.area.width >= 54 { 1 } else { 0 };
    let panes = loon::inner(frame.area, loon::Insets { left: gutter, right: gutter, top: 1, bottom: 1, .. });
    example_ui::tabs(frame, panes, ["Tree", "Calendar", "Map"], model.page, example_ui::AMBER);
    let body = loon::inner(panes, loon::Insets { top: if panes.height >= 14 { 2 } else { 1 }, .. });
    let tabs = example_ui::Hint { "Tab", "view" };
    let quit = example_ui::Hint { "q", "quit" };
    match model.page {
        0 => {
            example_ui::footer(frame, [tabs, example_ui::Hint { "↑/↓", "select" }, example_ui::Hint { "←/→", "collapse / expand" }, quit]);
            outline(frame, body, model);
        },
        1 => {
            example_ui::footer(frame, [tabs, example_ui::Hint { "←/→", "month" }, example_ui::Hint { "↑/↓", "change" }, quit]);
            paint_calendar(frame, body, model);
        },
        _ => {
            example_ui::footer(frame, [tabs, example_ui::Hint { "←/→", "probe" }, example_ui::Hint { "Enter", "detail" },
                                       example_ui::Hint { "Space", "routes" }, quit]);
            paint_map(frame, body, model);
        },
    };
}

fn release_notes(frame: loon::Frame&, area: loon::Rect, scheduled: bool, selected: i64) {
    let body = example_ui::box(frame, area, "Change details", example_ui::AMBER);
    if !scheduled {
        example_ui::line(frame, body, "No changes are scheduled for this month.", example_ui::style(example_ui::MUTED));
        return;
    }
    let change = CHANGES[selected];
    let title = [loon::Span { text: change.title, style: loon::StylePatch { fg: example_ui::color(example_ui::AMBER), bold: loon::Toggle.On, .. } }];
    let schedule = str(change.day, " December 2026  ·  ", change.owner);
    let date = [loon::Span { schedule, .. }];
    let empty = [loon::Span { "", .. }];
    let details = [loon::Span { change.notes, .. }];
    let lines = [loon::Line { title, .. }, loon::Line { date, .. }, loon::Line { empty, .. }, loon::Line { details, .. }];
    let show_checks = selected == 1 && body.height >= 6;
    let text_area = loon::inner(body, loon::Insets { bottom: if show_checks { 1 } else { 0 }, .. });
    loon::paragraph(frame, text_area, lines, loon::Paragraph { style: example_ui::style(), wrap: loon::Wrap.WordTrim, .. });
    if show_checks {
        loon::line_gauge(frame, example_ui::row(body, body.height - 1), 0.75, loon::LineGauge {
            style: example_ui::style(), filled: example_ui::style(example_ui::GREEN), unfilled: example_ui::style(example_ui::BORDER), label: "Checks 3/4", ..
        });
    }
}

fn paint_calendar(frame: loon::Frame&, area: loon::Rect, model: const Model&) {
    let scheduled = model.year == 2026 && model.month == 12;
    var calendar = area;
    if area.width >= 59 {
        let columns: loon::Constraint[2] = [loon::Constraint.Length { 32 }, loon::Constraint.Fill { 1 }];
        var panes: loon::Rect[>..] = [];
        loon::arrange(area, loon::Axis.Horizontal, columns, panes, loon::Layout { spacing: 1, .. });
        calendar = panes[0];
        release_notes(frame, panes[1], scheduled, model.change);
    } else if area.height >= 18 {
        var panes: loon::Rect[>..] = [];
        loon::split(area, loon::Axis.Vertical, [loon::fixed(13), loon::flex()], panes);
        calendar = panes[0];
        release_notes(frame, panes[1], scheduled, model.change);
    }
    let body = example_ui::box(frame, calendar, "Change calendar", example_ui::AMBER);
    let maintenance = loon::StylePatch { fg: example_ui::color(example_ui::AMBER), underline: loon::Toggle.On, .. };
    let selected = loon::StylePatch { fg: example_ui::color(example_ui::BACKGROUND), bg: example_ui::color(example_ui::AMBER), bold: loon::Toggle.On, .. };
    var events: loon::CalendarEvent[>..] = [];
    for i in CHANGES.len { events.push(loon::CalendarEvent { loon::Date { 2026, 12, CHANGES[i].day }, if i == model.change { selected } else { maintenance } }); }
    loon::calendar(frame, body, model.year, model.month, events, loon::Calendar {
        style:         example_ui::style(), month_style: example_ui::style(example_ui::AMBER, example_ui::PANEL, true),
        weekday_style: example_ui::style(example_ui::MUTED), surrounding_style: example_ui::style(example_ui::BORDER),
        first_weekday: loon::Weekday.Monday, surrounding: true, ..
    });
    if !scheduled { return; }
    for i in CHANGES.len {
        let change = CHANGES[i];
        let active = i == model.change;
        let line = example_ui::row(body, 8 + i as i32);
        if active { loon::fill(frame, line, example_ui::style(example_ui::TEXT, example_ui::SELECTED)); }
        example_ui::line(frame, line, str(if active { "› " } else { "  " }, change.day, "  ", change.title),
                         if active { example_ui::style(example_ui::AMBER, example_ui::SELECTED, true) } else { example_ui::style(example_ui::MUTED) });
    }
}

fn probe_map(frame: loon::Frame&, area: loon::Rect, model: const Model&) {
    let detail = if model.high_detail { "high detail" } else { "low detail" };
    let body = example_ui::box(frame, area, str("Probe map · ", detail), example_ui::AMBER);
    let plot = loon::inner(body, loon::Insets { bottom: if body.height >= 8 { 1 } else { 0 }, .. });
    var canvas = loon::Canvas { .. };
    if !loon::canvas_begin(canvas, plot.width, plot.height, loon::PlotBounds { -180.0, 180.0, -70.0, 85.0 }) { return; }
    loon::canvas_map(canvas, if model.high_detail { loon::MapDetail.High } else { loon::MapDetail.Low }, example_ui::style(0x67778d));
    if model.show_routes {
        loon::canvas_layer(frame, plot, canvas);
        for i in PROBES.len - 1 {
            let active = i == model.probe || i + 1 == model.probe;
            let routes = example_ui::style(if active { example_ui::CYAN } else { 0x578890 });
            loon::canvas_line(canvas, PROBES[i].location, PROBES[i + 1].location, routes);
        }
    }
    loon::render_canvas(frame, plot, canvas);
    for i in PROBES.len {
        if i != model.probe {
            loon::canvas_label(frame, plot, canvas, PROBES[i].location, str("· ", PROBES[i].code), example_ui::style(example_ui::TEXT));
        }
    }
    let chosen = PROBES[model.probe];
    loon::canvas_label(frame, plot, canvas, chosen.location, str("◆ ", chosen.code), example_ui::style(example_ui::BACKGROUND, example_ui::AMBER, true));
    if body.height > plot.height {
        example_ui::line(frame, example_ui::row(body, body.height - 1), str(chosen.city, "  ·  ", chosen.latency, " ms"), example_ui::style(example_ui::AMBER));
    }
}

fn latencies(frame: loon::Frame&, area: loon::Rect, selected: i64) {
    let body = example_ui::box(frame, area, "Median RTT (ms)", example_ui::AMBER);
    var bars: loon::Bar[>..] = [];
    for i in PROBES.len {
        let probe = PROBES[i];
        let accent = if i == selected { example_ui::AMBER } else { example_ui::CYAN };
        bars.push(loon::Bar { value: probe.latency, label: probe.code,
                             style: loon::StylePatch { fg: example_ui::color(accent), .. }, .. });
    }
    let chart = loon::inner(body, loon::Insets { top: 2, .. });
    example_ui::line(frame, body, PROBES[selected].city, example_ui::style(example_ui::TEXT, example_ui::PANEL, true));
    loon::bar_chart(frame, chart, bars, loon::BarChart {
        direction: loon::Axis.Horizontal, width: 1, bar_gap: 1, maximum: 150,
        style:     example_ui::style(), bar_style: example_ui::style(example_ui::CYAN), label_style: example_ui::style(), ..
    });
}

fn paint_map(frame: loon::Frame&, area: loon::Rect, model: const Model&) {
    if area.width >= 62 {
        let columns: loon::Constraint[2] = [loon::Constraint.Percentage { 69 }, loon::Constraint.Fill { 1 }];
        var panes: loon::Rect[>..] = [];
        loon::arrange(area, loon::Axis.Horizontal, columns, panes, loon::Layout { spacing: 1, .. });
        probe_map(frame, panes[0], model);
        latencies(frame, panes[1], model.probe);
    } else { probe_map(frame, area, model); }
}

fn run<Session>(session: Session&) -> bool {
    var model = Model { .. };
    var context = loon_terminal::EventLoop { .. };
    return loon_terminal::run_loop(session, model, context, update, paint);
}

fn preview() {
    let values = args();
    var model = widget_tour::Model { .. };
    for value in values[1..] {
        if value == "calendar" { model.page = 1; }
        else if value == "map" { model.page = 2; }
    }
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 100, 26));
    widget_tour::paint(model, frame);
    example_ui::print_preview(frame);
}
