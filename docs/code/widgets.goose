import platform;
import loon from "nicodes/loon@v0.1.0";
import os;

fn main() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 44, 14));

    // Tabs, then a table with a header, flexible columns and a selected row.
    let labels: const u8[:][3] = ["Services", "Queue", "Logs"];
    loon::tabs(frame, loon::Rect { 0, 0, 44, 1 }, labels, 0);

    let header = [loon::TableCell { "Service", .. }, loon::TableCell { "State", .. }, loon::TableCell { "CPU", .. }];
    let api = [loon::TableCell { "api", .. }, loon::TableCell { "up", .. }, loon::TableCell { "41%", .. }];
    let db = [loon::TableCell { "db", .. }, loon::TableCell { "up", .. }, loon::TableCell { "77%", .. }];
    let rows = [loon::TableRow { api, .. }, loon::TableRow { db, .. }];
    let widths: loon::Constraint[3] = [loon::Constraint.Fill { 2 }, loon::Constraint.Length { 6 }, loon::Constraint.Length { 5 }];
    var table_state = loon::TableState { row: 1, .. };
    let table_area = loon::panel(frame, loon::Rect { 0, 1, 44, 6 }, " Services ");
    loon::table(frame, table_area, rows, table_state,
        loon::Table { header: loon::TableRow { header, .. }, columns: widths, marker: "> ", .. });

    // A gauge and a sparkline.
    loon::line_gauge(frame, loon::Rect { 0, 7, 44, 1 }, 0.62, loon::LineGauge { label: "memory ", .. });
    let samples: u64[8] = [3, 5, 2, 8, 6, 9, 4, 7];
    loon::sparkline(frame, loon::Rect { 0, 8, 44, 1 }, samples[..]);

    // A list with a selection that scrolls with the state.
    let items: const u8[:][4] = ["alpha", "beta", "gamma", "delta"];
    var list_state = loon::ListState { selected: 2, .. };
    let list_area = loon::panel(frame, loon::Rect { 0, 9, 44, 5 }, " Releases ");
    loon::list(frame, list_area, items[..], list_state);

    var output: u8[>..] = [];
    loon::snapshot(frame, output);
    write_stdout(output);
}
