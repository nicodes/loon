namespace operations_dashboard;

import loon from "..";
import .shared.theme;
import std;

struct Service { name: const u8[:], region: const u8[:], state: const u8[:], color: u32, cpu: i32, latency: i32 }
const SERVICES: Service[4] = [
    Service { "api", "us-east", "Degraded", example_ui::AMBER, 68, 174 },
    Service { "worker", "eu-west", "Healthy", example_ui::GREEN, 52, 126 },
    Service { "billing", "eu-west", "Rolling", example_ui::VIOLET, 41, 98 },
    Service { "search", "ap-south", "Healthy", example_ui::GREEN, 59, 142 },
];
const SAMPLE:         i32[16] = [14, 23, 18, 30, 32, 25, 16, 20, 33, 38, 31, 49, 37, 24, 21, 17];
const REFRESH_TIMER:  i32     = 1;
const LATENCY_TARGET: i32     = 250;

struct Model { page: i64 = 0, selected: i64 = 0, sample: i64 = 0, paused: bool = false }

fn update(model: Model&, _context: loon_terminal::EventLoop&, event: loon_terminal::Event,
          _payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Tick tick => {
            if tick.id != REFRESH_TIMER || model.paused { return loon_terminal::LoopAction.Wait; }
            model.sample = (model.sample + 1) % SAMPLE.len;
        },
        Key value => {
            let key = value.key;
            if key.action == loon_terminal::KeyAction.Release { return loon_terminal::LoopAction.Wait; }
            match key.code {
                Escape => { return loon_terminal::LoopAction.Quit; },
                Left, Right, Tab => { model.page = 1 - model.page; },
                Up => { model.selected = max(0, model.selected - 1); },
                Down => { model.selected = min(SERVICES.len - 1, model.selected + 1); },
                Character => {
                    match key.scalar {
                        'q' => { return loon_terminal::LoopAction.Quit; },
                        'c' => { if key.modifiers.control { return loon_terminal::LoopAction.Quit; } },
                        ' ' => { model.paused = !model.paused; },
                        _ => { return loon_terminal::LoopAction.Wait; },
                    }
                },
                _ => { return loon_terminal::LoopAction.Wait; },
            }
        },
        Mouse value => {
            match value.mouse.button {
                WheelUp => { model.selected = max(0, model.selected - 1); },
                WheelDown => { model.selected = min(SERVICES.len - 1, model.selected + 1); },
                _ => { return loon_terminal::LoopAction.Wait; },
            }
        },
        _ => { return loon_terminal::LoopAction.Wait; },
    }
    return loon_terminal::LoopAction.Draw;
}

fn cells(service: Service) -> loon::TableCell[3] {
    return [loon::TableCell { service.name, .. }, loon::TableCell { service.region, .. },
            loon::TableCell { text: service.state, style: loon::StylePatch { fg: example_ui::color(service.color), .. }, .. }];
}

fn deployments(frame: loon::Frame&, area: loon::Rect, selected: i64) {
    let body = example_ui::box(frame, area, "Deployments");
    let header = [loon::TableCell { "Service", .. }, loon::TableCell { "Region", .. }, loon::TableCell { "State", .. }];
    let api = cells(SERVICES[0]);
    let worker = cells(SERVICES[1]);
    let billing = cells(SERVICES[2]);
    let search = cells(SERVICES[3]);
    let rows = [loon::TableRow { api, .. }, loon::TableRow { worker, .. }, loon::TableRow { billing, .. }, loon::TableRow { search, .. }];
    let columns: loon::Constraint[3] = [loon::Constraint.Length { 8 }, loon::Constraint.Length { if body.width >= 28 { 10 } else { 0 } },
                                      loon::Constraint.Fill { 1 }];
    var table = loon::TableState { row: selected, .. };
    loon::table(frame, body, rows, table, loon::Table {
        style:         example_ui::style(),
        header:        loon::TableRow { cells: header, style: loon::StylePatch { fg: example_ui::color(example_ui::MUTED), bold: loon::Toggle.On, .. }, .. },
        columns:       columns, marker: "› ", marker_spacing: loon::MarkerSpacing.Always,
        row_highlight: loon::StylePatch { bg: example_ui::color(example_ui::SELECTED), bold: loon::Toggle.On, .. },
        ..
    });
}

fn service_details(frame: loon::Frame&, area: loon::Rect, model: const Model&) {
    let current = SERVICES[model.selected];
    let body = example_ui::box(frame, area, "Service brief", current.color);
    example_ui::line(frame, body, str(current.name, "  /  ", current.region), example_ui::style(example_ui::TEXT, example_ui::PANEL, true));
    example_ui::line(frame, example_ui::row(body, 1), current.state, example_ui::style(current.color));
    let notes = ["Elevated upstream response times. Traffic has shifted to healthy replicas.", "The worker pool is draining jobs normally.",
                 "A rolling deployment is in progress. Existing requests stay on healthy replicas.", "The search index is current across regions."];
    let note_area = loon::inner(body, loon::Insets { top: 3, .. });
    loon::paragraph(frame, note_area, notes[model.selected], loon::Paragraph { style: example_ui::style(example_ui::MUTED), wrap: loon::Wrap.WordTrim, .. });
}

fn load_at(model: const Model&, steps: i64 = 0) -> i32 {
    return SAMPLE[(model.sample + model.selected * 3 + steps) % SAMPLE.len];
}

fn request_rate(load: i32) -> i32 { return 24 + load * 3 / 2; }

fn metric(frame: loon::Frame&, area: loon::Rect, label: const u8[:], value: const u8[:], accent: u32) {
    loon::fill(frame, area, example_ui::style());
    loon::fill(frame, loon::Rect { area.x, area.y, 1, area.height }, "▌", example_ui::style(accent));
    let body = loon::inner(area, loon::Insets { left: 3, right: 1, .. });
    example_ui::line(frame, body, label, example_ui::style(example_ui::MUTED));
    example_ui::line(frame, example_ui::row(body, 1), value, example_ui::style(accent, example_ui::PANEL, true));
}

fn metrics(frame: loon::Frame&, area: loon::Rect, model: const Model&) {
    var columns: loon::Rect[>..] = [];
    let widths: loon::Constraint[3] = [loon::Constraint.Fill { 1 }, loon::Constraint.Fill { 1 }, loon::Constraint.Fill { 1 }];
    loon::arrange(area, loon::Axis.Horizontal, widths, columns, loon::Layout { spacing: 1, .. });
    let load = load_at(model);
    let latency = SERVICES[model.selected].latency + load * 2;
    let delta = request_rate(load) - request_rate(load_at(model, SAMPLE.len - 1));
    let sign = if delta >= 0 { "+" } else { "" };
    var healthy = 0;
    for service in SERVICES { if service.state == "Healthy" { healthy += 1; } }
    metric(frame, columns[0], "REQUEST RATE", str(request_rate(load), " req/s  Δ", sign, delta), example_ui::CYAN);
    metric(frame, columns[1], "P95 LATENCY", str(latency, " ms / ", LATENCY_TARGET, " ms"),
           if latency > LATENCY_TARGET { example_ui::AMBER } else { example_ui::GREEN });
    metric(frame, columns[2], "HEALTHY SERVICES", str(healthy, " of ", SERVICES.len), example_ui::VIOLET);
}

fn traffic(frame: loon::Frame&, area: loon::Rect, model: const Model&) {
    let body = example_ui::box(frame, area, str("Request rate · ", SERVICES[model.selected].name, " · req/s"));
    if body.width < 5 || body.height < 2 { return; }
    var points: loon::PlotPoint[>..] = [];
    for i in 32 {
        points.push(loon::PlotPoint { i, request_rate(load_at(model, i + 1)) });
    }
    let data = [loon::Dataset { points: points, graph: loon::GraphType.Area, style: example_ui::style(0x35636f), .. },
                loon::Dataset { points: points, graph: loon::GraphType.Line, style: example_ui::style(example_ui::CYAN), .. }];
    let x_marks = [loon::AxisTick { 0.0, "-25s" }, loon::AxisTick { 15.0, "-13s" }, loon::AxisTick { 31.0, "now" }];
    let y_marks = [loon::AxisTick { 0.0, "0" }, loon::AxisTick { 55.0, "55" }, loon::AxisTick { 110.0, "110" }];
    loon::chart(frame, body, data, loon::Chart {
        style:  example_ui::style(),
        x:      loon::ChartAxis { max: 31.0, ticks: x_marks, style: example_ui::style(example_ui::MUTED), .. },
        y:      loon::ChartAxis { max: 110.0, ticks: y_marks, style: example_ui::style(example_ui::MUTED), .. },
        axes:   body.width >= 21 && body.height >= 5,
        legend: loon::Legend.None,
        ..
    });
}

fn resource_use(frame: loon::Frame&, area: loon::Rect, model: const Model&) {
    let body = example_ui::box(frame, area, "Resource use", example_ui::VIOLET);
    let offset = model.sample + model.selected * 3;
    let cpu = min(98, SERVICES[model.selected].cpu + SAMPLE[offset % SAMPLE.len] / 3);
    let ram = 38 + SAMPLE[(offset + 2) % SAMPLE.len] / 4;
    let rail = example_ui::style(example_ui::BORDER);
    loon::line_gauge(frame, example_ui::row(body, 0), cpu / 100.0, loon::LineGauge {
        style: example_ui::style(), filled: example_ui::style(example_ui::VIOLET), unfilled: rail, label: str("CPU ", cpu, "%"), ..
    });
    loon::line_gauge(frame, example_ui::row(body, 1), ram / 100.0, loon::LineGauge {
        style: example_ui::style(), filled: example_ui::style(example_ui::GREEN), unfilled: rail, label: str("RAM ", ram, "%"), ..
    });
    var samples: u64[>..] = [];
    for i in min(body.width, 64) { samples.push((20 + SAMPLE[(i + offset) % SAMPLE.len]) as u64); }
    loon::sparkline(frame, loon::inner(body, loon::Insets { top: 3, .. }), samples,
                    loon::Sparkline { style: example_ui::style(example_ui::VIOLET), maximum: 70, .. });
}

fn paint(model: const Model&, frame: loon::Frame&) {
    loon::fill(frame, frame.area, example_ui::style(example_ui::TEXT, example_ui::BACKGROUND));
    if frame.area.height == 0 { return; }
    let badge = if model.paused { "Ⅱ PAUSED  /  SIMULATION" } else { "● LIVE  /  SIMULATION" };
    let color = if model.paused { example_ui::AMBER } else { example_ui::GREEN };
    example_ui::header(frame, "Operations dashboard", badge, example_ui::CYAN, color);
    if frame.area.height < 4 { return; }
    let gutter: i32 = if frame.area.width >= 58 { 1 } else { 0 };
    let body_area = loon::inner(frame.area, loon::Insets { left: gutter, right: gutter, top: 1, bottom: 1, .. });
    example_ui::tabs(frame, body_area, ["Overview", "Traffic"], model.page, example_ui::CYAN);
    example_ui::footer(frame, [example_ui::Hint { "←/→", "view" }, example_ui::Hint { "↑/↓", "service" },
                               example_ui::Hint { "Space", if model.paused { "resume" } else { "pause" } }, example_ui::Hint { "q", "quit" }]);
    var body = loon::inner(body_area, loon::Insets { top: 1, .. });
    if body.width >= 62 && body.height >= 17 {
        metrics(frame, loon::Rect { body.x, body.y + 1, body.width, 2 }, model);
        body = loon::inner(body, loon::Insets { top: 4, .. });
    }
    var columns: loon::Rect[>..] = [];
    var rows:    loon::Rect[>..] = [];
    if model.page == 1 {
        if body.height >= 12 {
            loon::split(body, loon::Axis.Vertical, [loon::flex(), loon::fixed(7)], rows);
            traffic(frame, rows[0], model);
            resource_use(frame, rows[1], model);
        } else { traffic(frame, body, model); }
    } else if body.width >= 72 {
        let panes: loon::Constraint[2] = [loon::Constraint.Percentage { 38 }, loon::Constraint.Fill { 1 }];
        loon::arrange(body, loon::Axis.Horizontal, panes,
                      columns, loon::Layout { spacing: 1, .. });
        if body.height >= 13 {
            loon::split(columns[0], loon::Axis.Vertical, [loon::fixed(7), loon::flex()], rows);
            deployments(frame, rows[0], model.selected);
            service_details(frame, rows[1], model);
            loon::split(columns[1], loon::Axis.Vertical, [loon::flex(), loon::fixed(6)], rows);
            traffic(frame, rows[0], model);
            resource_use(frame, rows[1], model);
        } else { deployments(frame, columns[0], model.selected); traffic(frame, columns[1], model); }
    } else if body.height >= 12 {
        loon::split(body, loon::Axis.Vertical, [loon::fixed(7), loon::flex()], rows);
        deployments(frame, rows[0], model.selected);
        traffic(frame, rows[1], model);
    } else { deployments(frame, body, model.selected); }
}

fn run<Session>(session: Session&) -> bool {
    var model = Model { .. };
    var context = loon_terminal::EventLoop { .. };
    if !loon_terminal::set_timer(context, REFRESH_TIMER, 800, true) { return false; }
    return loon_terminal::run_loop(session, model, context, update, paint);
}

fn preview() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 100, 26));
    let model = operations_dashboard::Model { .. };
    operations_dashboard::paint(model, frame);
    example_ui::print_preview(frame);
}
