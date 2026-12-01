import loon from "..";
import .support.incident_search;
import os;

fn main() {
    let args = args();
    var filter = loon::Editor { .. };
    loon::editor_set(filter, "London");
    let model = incident_search::Model { query: filter, .. };
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 88, 22));
    incident_search::paint(model, frame);
    var output: u8[>..] = [];
    if args.len == 2 && args[1] == "--ansi" { loon::ansi_snapshot(frame, output, loon::detect_color_profile()); }
    else { loon::snapshot(frame, output); }
    write_stdout(output);
}
