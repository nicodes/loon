import platform;
import loon from "nicodes/loon@v0.1.0";

fn main() {
    let size = loon::TerminalSize { 80, 24 };
    let full = loon::viewport_area(loon::Viewport { .. }, size);
    let inline = loon::viewport_area(loon::inline_viewport(6), size);
    let fixed = loon::viewport_area(loon::fixed_viewport(loon::Rect { 10, 4, 40, 10 }), size);
    print("fullscreen ", full);
    print("inline     ", inline);
    print("fixed      ", fixed);

    // An inline session draws into the rows the application reserved and leaves the output above it.
    var display = loon::Frame { .. };
    var frame = loon::Frame { .. };
    let options = loon::TerminalOptions { viewport: loon::inline_viewport(2), size: loon::TerminalSize { 16, 8 }, .. };
    assert(loon_terminal::run<loon_test::Session>(options) { session =>
        let area = loon_terminal::area(session);
        print("session area ", area);
        assert(loon_terminal::draw(session, display, frame) { view => loon::text(view, view.area, 0, 0, "inline UI"); });
        loon_test::assert_frame_lines(display, ["inline UI       ", "                "]);
        true
    });
}
