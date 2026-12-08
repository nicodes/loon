import platform;
import loon from "nicodes/loon@v0.1.0";
import os;

fn main() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 60, 16));

    // A line chart: datasets hold points; axes give the visible range and labelled ticks.
    let points = [loon::PlotPoint { 0.0, 2.0 }, loon::PlotPoint { 1.0, 5.0 }, loon::PlotPoint { 2.0, 3.0 },
                  loon::PlotPoint { 3.0, 8.0 }, loon::PlotPoint { 4.0, 6.0 }];
    let datasets = [loon::Dataset { points: points, label: "requests", graph: loon::GraphType.Line, .. }];
    let x_ticks = [loon::AxisTick { 0.0, "0" }, loon::AxisTick { 4.0, "4" }];
    let y_ticks = [loon::AxisTick { 0.0, "0" }, loon::AxisTick { 8.0, "8" }];
    let area = loon::panel(frame, loon::Rect { 0, 0, 36, 10 }, " Requests ");
    loon::chart(frame, area, datasets, loon::Chart {
        x:      loon::ChartAxis { min: 0.0, max: 4.0, ticks: x_ticks, .. },
        y:      loon::ChartAxis { min: 0.0, max: 8.0, ticks: y_ticks, .. },
        legend: loon::Legend.None,
        .. });

    // A bar chart from labelled bars.
    let bars = [loon::Bar { 4, "api", "4", .. }, loon::Bar { 7, "db", "7", .. }, loon::Bar { 2, "web", "2", .. }];
    let bar_area = loon::panel(frame, loon::Rect { 36, 0, 24, 10 }, " Errors ");
    loon::bar_chart(frame, bar_area, bars, loon::BarChart { width: 4, .. });

    // A canvas maps data coordinates onto braille dots; render it, then draw layers on top.
    var canvas = loon::Canvas { .. };
    assert(loon::canvas_begin(canvas, 20, 5, loon::PlotBounds { -10.0, 10.0, -10.0, 10.0 }));
    loon::canvas_circle(canvas, loon::PlotPoint { 0.0, 0.0 }, 8.0);
    loon::canvas_line(canvas, loon::PlotPoint { -10.0, -10.0 }, loon::PlotPoint { 10.0, 10.0 });
    loon::render_canvas(frame, loon::Rect { 0, 10, 20, 5 }, canvas);

    var output: u8[>..] = [];
    loon::snapshot(frame, output);
    write_stdout(output);
}
