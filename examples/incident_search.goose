import loon from "..";
import .support.incident_search;
import os;

fn main() {
    var filter = loon::Editor { .. };
    loon::editor_set(filter, "dns");
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 42, 8));
    incident_search::paint(filter, frame);
    var output: u8[>..] = [];
    loon::snapshot(frame, output);
    write_stdout(output);
}
