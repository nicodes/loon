import platform;
import loon from "nicodes/loon@v0.1.0";
import os;

fn main() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 44, 5));
    let tracks: loon::Constraint[2] = [
        loon::Constraint.Length { 17 },
        loon::Constraint.Fill { 1 },
    ];
    var panes: loon::Rect[>..] = [];
    loon::arrange(frame.area, loon::Axis.Horizontal, tracks, panes,
                  loon::Layout { spacing: 1, .. });

    let status = loon::panel(frame, panes[0], " Service ");
    loon::text(frame, status, status.x + 1, status.y + 1, "Healthy",
               loon::Style { fg: loon::rgb(0x88e0b0), bold: true, .. });

    let queue = loon::panel(frame, panes[1], " Queue ");
    loon::line_gauge(frame, queue, 0.6, loon::LineGauge { label: "60%", .. });

    var output: u8[>..] = [];
    loon::snapshot(frame, output);
    write_stdout(output);
}
