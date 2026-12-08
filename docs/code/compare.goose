import platform;
import loon from "nicodes/loon@v0.1.0";
import os;

fn main() {
    // Two frames that differ in one cell, compared the way a live session decides what to send.
    var before = loon::Frame { .. };
    var after = loon::Frame { .. };
    assert(loon::begin(before, 14, 2));
    assert(loon::begin(after, 14, 2));
    loon::text(before, before.area, 0, 0, "build: ok");
    loon::text(after, after.area, 0, 0, "build: ok");
    loon::text(after, after.area, 7, 0, "failed", loon::Style { fg: loon::Color.Indexed { 1 }, .. });

    var changed: loon::Point[>..] = [];
    let damage = loon::diff(before, after, changed);
    print("changed cells: ", changed.len, " full=", damage.full);

    // present updates an in-memory display and reports the same damage.
    var display = loon::Frame { .. };
    loon::present(display, before, changed);
    loon::present(display, after, changed);
    print("presented: ", changed.len, " cells");
    loon::present(display, after, changed);
    print("presented again: ", changed.len, " cells");

    // Stack two frames and print them; ansi_snapshot keeps the colors.
    var both = loon::Frame { .. };
    assert(loon::join_frames(both, before, after, loon::Axis.Vertical));
    var text: u8[>..] = [];
    loon::snapshot(both, text);
    write_stdout(text);
    loon_test::assert_frame_lines(after, ["build: failed ", "              "]);
}
