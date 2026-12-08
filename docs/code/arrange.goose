import platform;
import loon from "nicodes/loon@v0.1.0";
import os;

fn main() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 40, 9));

    // A 3-row header, a body that fills the rest, and a 1-row footer.
    var rows: loon::Rect[>..] = [];
    let bands: loon::Constraint[3] = [loon::Constraint.Length { 3 }, loon::Constraint.Fill { 1 }, loon::Constraint.Length { 1 }];
    loon::arrange(frame.area, loon::Axis.Vertical, bands, rows);
    loon::panel(frame, rows[0], " Header ");

    // The body splits 30% / 70% with one cell between the columns.
    var columns: loon::Rect[>..] = [];
    let panes: loon::Constraint[2] = [loon::Constraint.Percentage { 30 }, loon::Constraint.Percentage { 70 }];
    loon::arrange(rows[1], loon::Axis.Horizontal, panes, columns, loon::Layout { spacing: 1, .. });
    loon::panel(frame, columns[0], " Nav ");
    let main_area = loon::panel(frame, columns[1], " Main ");
    loon::text(frame, main_area, main_area.x, main_area.y, "inner area");
    loon::text(frame, rows[2], rows[2].x, rows[2].y, "footer");

    var output: u8[>..] = [];
    loon::snapshot(frame, output);
    write_stdout(output);
}
