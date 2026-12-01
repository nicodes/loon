namespace site_map_demo;

import .theme;
import std;

fn map(frame: loon::Frame&, area: loon::Rect, high_detail: bool, show_routes: bool) {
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

fn paint(frame: loon::Frame&, area: loon::Rect, high_detail: bool, show_routes: bool) {
    if area.width >= 62 {
        let columns: loon::Constraint[2] = [loon::Constraint.Percentage { 69 }, loon::Constraint.Fill { 1 }];
        var panes: loon::Rect[>..] = [];
        loon::arrange(area, loon::Axis.Horizontal, columns, panes, loon::Layout { spacing: 1, .. });
        map(frame, panes[0], high_detail, show_routes);
        latencies(frame, panes[1]);
    } else { map(frame, area, high_detail, show_routes); }
}
