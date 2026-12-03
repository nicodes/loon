import loon from "nicodes/loon@v0.0.1";
import os;

fn main() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 22, 3));
    let body = loon::panel(frame, frame.area, " Loon ");
    loon::text(frame, body, body.x + 1, body.y, "Hello, Goose!",
               loon::Style { bold: true, .. });

    var output: u8[>..] = [];
    loon::snapshot(frame, output);
    write_stdout(output);
}
