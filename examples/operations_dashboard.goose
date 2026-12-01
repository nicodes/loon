import loon from "..";
import os;

fn deployment_queue(frame: loon::Frame&, area: loon::Rect) {
    let body = loon::panel(frame, area, " Deployment queue ");
    let header = [loon::TableCell { "Service", .. }, loon::TableCell { "Region", .. }, loon::TableCell { "State", .. }];
    let worker = [loon::TableCell { "worker", .. }, loon::TableCell { "eu-1", .. }, loon::TableCell { "Ready", .. }];
    let api = [loon::TableCell { "api", .. }, loon::TableCell { "us-2", .. }, loon::TableCell { "Rolling", .. }];
    let billing = [loon::TableCell { "billing", .. }, loon::TableCell { "eu-1", .. }, loon::TableCell { "Queued", .. }];
    let index = [loon::TableCell { "search", .. }, loon::TableCell { "ap-1", .. }, loon::TableCell { "Ready", .. }];
    let rows = [loon::TableRow { worker, .. }, loon::TableRow { api, .. },
                loon::TableRow { billing, .. }, loon::TableRow { index, .. }];
    let columns: loon::Constraint[3] = [loon::Constraint.Length { 10 }, loon::Constraint.Length { 7 }, loon::Constraint.Fill { 1 }];
    var state = loon::TableState { row: 1, column: 2, .. };
    loon::table(frame, body, rows, state, loon::Table {
        header:  loon::TableRow { cells: header, style: loon::StylePatch { bold: loon::Toggle.On, .. }, .. },
        columns: columns, marker: "› ", ..
    });
}

fn incident_list(frame: loon::Frame&, area: loon::Rect) {
    let body = loon::panel(frame, area, " Incident inbox ");
    let items = [loon::ListItem { "EU queue recovered\nClosed · 15:43 UTC", .. },
                 loon::ListItem { "US API latency\nInvestigating · 16:05 UTC", .. },
                 loon::ListItem { "Search index backfill\nScheduled · 16:30 UTC", .. }];
    var state = loon::ListState { selected: 1, .. };
    loon::list(frame, body, items, state, loon::ListOptions { marker: "› ", .. });
}

fn request_chart(frame: loon::Frame&, area: loon::Rect) {
    let body = loon::panel(frame, area, " Requests by hour ");
    let requests = [loon::PlotPoint { 12.0, 29.0 }, loon::PlotPoint { 13.0, 46.0 },
                    loon::PlotPoint { 14.0, 39.0 }, loon::PlotPoint { 15.0, 79.0 },
                    loon::PlotPoint { 16.0, 64.0 }, loon::PlotPoint { 17.0, 55.0 }];
    let tick_x = [loon::AxisTick { 12.0, "12:00" }, loon::AxisTick { 15.0, "15:00" }, loon::AxisTick { 17.0, "17:00" }];
    let tick_y = [loon::AxisTick { 0.0, "0" }, loon::AxisTick { 50.0, "50" }, loon::AxisTick { 100.0, "100" }];
    let data = [loon::Dataset { points: requests, label: "API", graph: loon::GraphType.Line,
                              style: loon::Style { fg: loon::rgb(0x38bdf8), .. }, .. }];
    loon::chart(frame, body, data, loon::Chart {
        x: loon::ChartAxis { min: 12.0, max: 17.0, ticks: tick_x, .. },
        y: loon::ChartAxis { max: 100.0, ticks: tick_y, .. }, ..
    });
}

fn resource_use(frame: loon::Frame&, area: loon::Rect) {
    let body = loon::panel(frame, area, " Worker pool ");
    let rows: loon::Constraint[3] = [loon::Constraint.Length { 1 }, loon::Constraint.Length { 1 }, loon::Constraint.Fill { 1 }];
    var parts: loon::Rect[>..] = [];
    loon::arrange(body, loon::Axis.Vertical, rows, parts);
    loon::line_gauge(frame, parts[0], 0.64, loon::LineGauge { label: "CPU 64%", .. });
    loon::line_gauge(frame, parts[1], 0.38, loon::LineGauge { label: "RAM 38%", .. });
    let samples: u64[22] = [30, 36, 34, 39, 43, 42, 48, 47, 42, 50, 56, 61, 58, 60, 63, 61, 66, 82, 77, 62, 64, 59];
    loon::sparkline(frame, parts[2], samples, loon::Sparkline { maximum: 100, .. });
}

fn dashboard(frame: loon::Frame&) {
    let rows:       loon::Constraint[3] = [loon::Constraint.Length { 1 }, loon::Constraint.Fill { 1 }, loon::Constraint.Length { 1 }];
    let halves:     loon::Constraint[2] = [loon::Constraint.Percentage { 46 }, loon::Constraint.Fill { 1 }];
    let left_rows:  loon::Constraint[2] = [loon::Constraint.Length { 9 }, loon::Constraint.Fill { 1 }];
    let right_rows: loon::Constraint[2] = [loon::Constraint.Length { 8 }, loon::Constraint.Fill { 1 }];
    var parts:    loon::Rect[>..] = [];
    var columns:  loon::Rect[>..] = [];
    var sections: loon::Rect[>..] = [];
    loon::arrange(frame.area, loon::Axis.Vertical, rows, parts);
    loon::tabs(frame, parts[0], ["Overview", "Traffic", "Incidents"], 0);
    loon::arrange(parts[1], loon::Axis.Horizontal, halves, columns, loon::Layout { spacing: 1, .. });
    loon::arrange(columns[0], loon::Axis.Vertical, left_rows, sections);
    deployment_queue(frame, sections[0]);
    incident_list(frame, sections[1]);
    loon::arrange(columns[1], loon::Axis.Vertical, right_rows, sections);
    resource_use(frame, sections[0]);
    request_chart(frame, sections[1]);
    loon::text(frame, parts[2], parts[2].x, parts[2].y, "16:12 UTC  •  4 services  •  1 open incident", loon::Style { dim: true, .. });
}

fn main() {
    var frame = loon::Frame { .. };
    var display = loon::Frame { .. };
    var changed: loon::Point[>..] = [];
    let _, ok = loon::draw(display, frame, 78, 23, changed, dashboard);
    assert(ok);
    var output: u8[>..] = [];
    loon::snapshot(display, output);
    write_stdout(output);
}
