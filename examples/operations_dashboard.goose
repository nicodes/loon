import loon from "..";
import .support.operations_dashboard;
import .support.theme;

fn main() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 88, 24));
    let model = operations_dashboard::Model { .. };
    operations_dashboard::paint(model, frame);
    example_ui::print_preview(frame);
}
