import loon from "..";
import os;

fn network_map(frame: loon::Frame&, area: loon::Rect) {
    let body = loon::panel(frame, area, " Probe locations ");
    var canvas = loon::Canvas { .. };
    assert(loon::canvas_begin(canvas, body.width, body.height, loon::PlotBounds { -180.0, 180.0, -70.0, 85.0 }));
    loon::canvas_map(canvas, loon::MapDetail.High, loon::Style { fg: loon::rgb(0x64748b), .. });
    loon::canvas_layer(frame, body, canvas);
    let nyc = loon::PlotPoint { -74.0, 41.0 };
    let london = loon::PlotPoint { -0.13, 51.5 };
    let singapore = loon::PlotPoint { 103.82, 1.35 };
    let routes = loon::Style { fg: loon::rgb(0x22d3ee), .. };
    loon::canvas_line(canvas, nyc, london, routes);
    loon::canvas_line(canvas, london, singapore, routes);
    loon::render_canvas(frame, body, canvas);
    let label = loon::Style { bold: true, .. };
    loon::canvas_label(frame, body, canvas, nyc, "● NYC", label);
    loon::canvas_label(frame, body, canvas, london, "● LON", label);
    loon::canvas_label(frame, body, canvas, singapore, "● SIN", label);
}

fn latencies(frame: loon::Frame&, area: loon::Rect) {
    let body = loon::panel(frame, area, " Median RTT ");
    let north_america = [loon::Bar { value: 32, label: "NYC", display_value: "32 ms", .. }];
    let europe = [loon::Bar { value: 67, label: "LON", display_value: "67 ms", .. }];
    let asia = [loon::Bar { value: 141, label: "SIN", display_value: "141 ms", .. }];
    let groups = [loon::BarGroup { north_america, .. }, loon::BarGroup { europe, .. }, loon::BarGroup { asia, .. }];
    loon::bar_chart(frame, body, groups, loon::BarChart {
        direction: loon::Axis.Horizontal, width: 1, maximum: 150, group_gap: 1, ..
    });
    loon::text(frame, body, body.x, body.y + 7, "Loss threshold 1%");
    loon::text(frame, body, body.x, body.y + 8, "All probes healthy", loon::Style { bold: true, .. });
}

fn main() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 82, 19));
    let columns: loon::Constraint[2] = [loon::Constraint.Length { 55 }, loon::Constraint.Fill { 1 }];
    var areas: loon::Rect[>..] = [];
    loon::arrange(frame.area, loon::Axis.Horizontal, columns, areas, loon::Layout { spacing: 1, .. });
    network_map(frame, areas[0]);
    latencies(frame, areas[1]);
    var output: u8[>..] = [];
    loon::snapshot(frame, output);
    write_stdout(output);
}
