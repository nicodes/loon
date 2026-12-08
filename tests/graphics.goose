import platform;
import loon from "..";

fn marks() {
    var frame = loon::Frame { .. };
    var canvas = loon::Canvas { .. };
    let bounds = loon::PlotBounds { 0.0, 1.0, 0.0, 1.0 };
    assert(loon::begin(frame, 4, 4));
    assert(loon::canvas_begin(canvas, 2, 1, bounds));
    loon::canvas_points(canvas, [loon::PlotPoint { 0.0, 1.0 }, loon::PlotPoint { 1.0, 0.0 }]);
    loon::canvas_layer(frame, frame.area, canvas);
    assert(loon::glyph_at(frame, 0, 0) == "⠁" && loon::glyph_at(frame, 1, 0) == "⢀");
    assert(canvas.cells[0].mask == 0);
    let top = loon::Style { fg: loon::rgb(0xff0000), .. };
    let bottom = loon::Style { fg: loon::rgb(0x0000ff), .. };
    assert(loon::canvas_begin(canvas, 1, 1, bounds, loon::Marker.HalfBlock));
    loon::canvas_point(canvas, loon::PlotPoint { 0.0, 1.0 }, top);
    loon::canvas_point(canvas, loon::PlotPoint { 0.0, 0.0 }, bottom);
    loon::render_canvas(frame, frame.area, canvas);
    let blended, _ = loon::cell_at(frame, 0, 0);
    assert(loon::glyph_at(frame, 0, 0) == "▀" && blended.style.fg == top.fg && blended.style.bg == bottom.fg);
    assert(loon::canvas_begin(canvas, 4, 4, bounds, loon::Marker.Dot));
    loon::canvas_line(canvas, loon::PlotPoint { -5.0, 0.5 }, loon::PlotPoint { 5.0, 0.5 });
    loon::render_canvas(frame, frame.area, canvas);
    assert(loon::glyph_at(frame, 0, 2) == "•" && loon::glyph_at(frame, 3, 2) == "•");
    assert(loon::canvas_begin(canvas, 4, 4, bounds, loon::Marker.Block));
    loon::canvas_rectangle(canvas, loon::PlotPoint { 0.0, 0.0 }, loon::PlotPoint { 1.0, 1.0 });
    loon::canvas_circle(canvas, loon::PlotPoint { 0.5, 0.5 }, 0.25);
    loon::render_canvas(frame, frame.area, canvas);
    assert(loon::glyph_at(frame, 0, 0) == "█" && loon::glyph_at(frame, 3, 3) == "█");
    assert(loon::canvas_begin(canvas, 1, 1, bounds, loon::Marker.Bar));
    loon::canvas_point(canvas, loon::PlotPoint { 0.0, 0.0 });
    loon::render_canvas(frame, frame.area, canvas);
    assert(loon::glyph_at(frame, 0, 0) == "▁");
    assert(!loon::canvas_begin(canvas, 4, 4, loon::PlotBounds { 0.0, 0.0, 0.0, 1.0 }));
    assert(canvas.width == 1 && canvas.marker == loon::Marker.Bar);
}

fn map() {
    var canvas = loon::Canvas { .. };
    var frame = loon::Frame { .. };
    let bounds = loon::PlotBounds { -180.0, 180.0, -85.0, 85.0 };
    assert(loon::canvas_begin(canvas, 60, 16, bounds));
    loon::canvas_map(canvas, loon::MapDetail.Low);
    var low = 0;
    for cell in canvas.cells { if cell.mask != 0 { low += 1; } }
    loon::canvas_clear(canvas);
    loon::canvas_map(canvas, loon::MapDetail.High);
    var high = 0;
    for cell in canvas.cells { if cell.mask != 0 { high += 1; } }
    assert(low > 100 && high > 100 && high != low);
    assert(loon::begin(frame, 60, 16));
    loon::render_canvas(frame, frame.area, canvas);
    loon::canvas_label(frame, frame.area, canvas, loon::PlotPoint { -180.0, 85.0 }, "North");
    assert(loon::glyph_at(frame, 0, 0) == "N");
}

fn plots() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 5, 5));
    let pairs = [loon::PlotPoint { 0.0, 1.0 }, loon::PlotPoint { 1.0, 0.0 }];
    let points = [loon::Dataset { points: pairs, marker: loon::Marker.Dot, .. }];
    let line = [loon::Dataset { points: pairs, marker: loon::Marker.Dot, graph: loon::GraphType.Line, .. }];
    let bars = [loon::Dataset { points: pairs, marker: loon::Marker.Dot, graph: loon::GraphType.Bar, .. }];
    let area = [loon::Dataset { points: pairs, marker: loon::Marker.Dot, graph: loon::GraphType.Area, .. }];
    let minimal = loon::Chart { axes: false, legend: loon::Legend.None, .. };
    loon::chart(frame, frame.area, points, minimal);
    assert(loon::glyph_at(frame, 0, 0) == "•" && loon::glyph_at(frame, 2, 2) == " ");
    loon::chart(frame, frame.area, line, minimal);
    assert(loon::glyph_at(frame, 2, 2) == "•" && loon::glyph_at(frame, 1, 2) == " ");
    loon::chart(frame, frame.area, bars, minimal);
    assert(loon::glyph_at(frame, 0, 3) == "•" && loon::glyph_at(frame, 2, 3) == " ");
    loon::chart(frame, frame.area, area, minimal);
    assert(loon::glyph_at(frame, 2, 3) == "•" && loon::glyph_at(frame, 2, 1) == " ");
    assert(loon::begin(frame, 18, 8));
    let x_marks = [loon::AxisTick { 0.0, "00" }, loon::AxisTick { 1.0, "24" }];
    let y_marks = [loon::AxisTick { 0.0, "0" }, loon::AxisTick { 1.0, "100" }];
    let labelled = [loon::Dataset { points: pairs, label: "CPU", graph: loon::GraphType.Line, .. }];
    loon::chart(frame, frame.area, labelled, loon::Chart {
        x: loon::ChartAxis { title: "Hour", ticks: x_marks, .. },
        y: loon::ChartAxis { title: "Load", ticks: y_marks, .. }, ..
    });
    assert(loon::glyph_at(frame, 0, 0) == "L" && loon::glyph_at(frame, 3, 5) == "└");
    assert(loon::glyph_at(frame, 14, 7) == "H" && loon::glyph_at(frame, 15, 1) == "C");
    loon::chart(frame, frame.area, labelled, loon::Chart {
        x:            loon::ChartAxis { title: "Hour", ticks: x_marks, .. },
        y:            loon::ChartAxis { title: "Load", ticks: y_marks, .. },
        legend_width: loon::Constraint.Length { 4 }, ..
    });
    assert(loon::glyph_at(frame, 15, 1) != "C");
}

fn art() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 20, 7));
    loon::loon_logo(frame, loon::Rect { 0, 0, 20, 3 });
    loon::loon_mascot(frame, loon::Rect { 2, 3, 18, 4 });
    assert(loon::glyph_at(frame, 0, 0) == "╻" && loon::glyph_at(frame, 8, 3) == "◉");
    loon::sprite(frame, loon::Rect { -1, 0, 2, 1 }, "XY");
    assert(loon::glyph_at(frame, 0, 0) == "Y");
}

fn main() {
    marks();
    map();
    plots();
    art();
    print("Canvas, coastline, chart, and sprite checks passed");
}
