import loon from "..";
import .support.operations_dashboard;
import os;

fn main() {
    let args = args();
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 88, 24));
    let model = operations_dashboard::Model { .. };
    operations_dashboard::paint(model, frame);
    var output: u8[>..] = [];
    if args.len == 2 && args[1] == "--ansi" { loon::ansi_snapshot(frame, output, loon::detect_color_profile()); }
    else { loon::snapshot(frame, output); }
    write_stdout(output);
}
