import loon from "..";
import .support.incident_search;
import .support.theme;

fn main() {
    var filter = loon::Editor { .. };
    loon::editor_set(filter, "London");
    let model = incident_search::Model { query: filter, .. };
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 88, 22));
    incident_search::paint(model, frame);
    example_ui::print_preview(frame);
}
