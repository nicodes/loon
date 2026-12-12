import loon from "..";
import std;

fn viewport_cases() {
    let size = loon::TerminalSize { 10, 4 };
    assert(loon::viewport_area(loon::Viewport { .. }, size) == loon::Rect { 0, 0, 10, 4 });
    let view = loon::fixed_viewport(loon::Rect { -2, 1, 6, 8 });
    assert(loon::viewport_area(view, size) == loon::Rect { 0, 1, 4, 3 });
    assert(loon::viewport_area(loon::inline_viewport(8), size) == loon::Rect { 0, 0, 10, 4 });
    assert(loon::viewport_area(view, loon::TerminalSize { 0, 4 }) == loon::Rect { .. });
    var bytes: u8[>..] = [];
    assert(loon::ansi_begin(loon::inline_viewport(3), size, bytes));
    assert(bytes == "\x1b[0m\x1b[?25l\r\r\n\r\n\x1b[2A\x1b7");
    loon::ansi_end(loon::inline_viewport(3), size, bytes);
    assert(bytes == "\x1b8\x1b[2B\r\n\x1b[0m\x1b[?25h");
    assert(loon::ansi_begin(loon::Viewport { .. }, size, bytes));
    assert(bytes == "\x1b[?1049h\x1b[0m\x1b[?25l");
}

fn output_cases() {
    var prior = loon::Frame { .. };
    var next = loon::Frame { .. };
    var state = loon::Presentation { .. };
    var bytes: u8[>..] = [];
    let size = loon::TerminalSize { 8, 4 };
    let fixed = loon::fixed_viewport(loon::Rect { 3, 1, 3, 1 });
    var options = loon::TerminalOptions { viewport: fixed, size: size, .. };
    assert(loon::begin(next, 3, 1));
    let red = loon::Style { fg: loon::rgb(0xff0000), bold: true, .. };
    loon::text(next, next.area, 0, 0, "界x", red);
    assert(loon::stage_frame(state, prior, next, options, bytes));
    assert(bytes == "\x1b[?25l\x1b[2;4H\x1b[0;1;38;2;255;0;0m界x\x1b[0m");
    assert(prior.area.width == 0 && !state.known);
    loon::commit_frame(state, prior, next, options);
    assert(loon::stage_frame(state, prior, next, options, bytes) && bytes.len == 0);
    options.profile = loon::ColorProfile.Ansi16;
    assert(loon::stage_frame(state, prior, next, options, bytes));
    assert(bytes == "\x1b[?25l\x1b[2;4H\x1b[0;1;91m界x\x1b[0m");
    loon::commit_frame(state, prior, next, options);
    loon::text(next, next.area, 0, 0, "b", red);
    loon::set_cursor(next, 2, 0);
    assert(loon::stage_frame(state, prior, next, options, bytes));
    assert(bytes == "\x1b[?25l\x1b[2;4H\x1b[0;1;91mb \x1b[0m\x1b[2;6H\x1b[?25h");
    loon::commit_frame(state, prior, next, options);
    loon::hide_cursor(next);
    assert(loon::stage_frame(state, prior, next, options, bytes) && bytes == "\x1b[?25l");
    options.viewport = loon::Viewport { .. };
    assert(!loon::stage_frame(state, prior, next, options, bytes) && bytes.len == 0);
}

fn reports() {
    let data = "j\x1b[A\x1b[8;27;103tk";
    let result = loon::size_report(data);
    assert(result.size == loon::TerminalSize { 103, 27 });
    assert(data[..result.start] == "j\x1b[A" && data[result.end..] == "k");
    assert(loon::size_report("\x1b[8;2;").end == 0);
    assert(loon::size_report("\x1b[8;0;42t").end == 0);
    assert(loon::size_report("\x1b[8;4096;4096t").end == 0);
    assert(loon::size_report("\x1b[8;99999999999999;42t\x1b[8;2;3t").size == loon::TerminalSize { 3, 2 });
}

fn inline_and_scroll() {
    var log = loon::Frame { .. };
    var display = loon::Frame { .. };
    var bytes: u8[>..] = [];
    assert(loon::begin(log, 8, 1) && loon::begin(display, 8, 2));
    loon::text(log, log.area, 0, 0, "log界", loon::Style { bold: true, .. });
    loon::text(display, display.area, 0, 0, "live");
    loon::set_cursor(display, 1, 0);
    let inline = loon::TerminalOptions { viewport: loon::inline_viewport(2), size: loon::TerminalSize { 8, 4 }, .. };
    assert(loon::ansi_insert_before(inline, log, display, bytes));
    // Log rows start from the default rendition, so they write only what changes and end with a reset only
    // when the row ends styled.
    assert(find(bytes, "\x1b[2K\x1b[1mlog界\x1b[0m   \r\n") >= 0);
    assert(find(bytes, "\x1b[1A\x1b7\x1b[?25l\x1b8\x1b[0mlive") >= 0);
    assert(find(bytes, "\x1b8\x1b[1C\x1b[0m\x1b[?25h") >= 0);
    assert(!loon::ansi_scroll_region(inline, 0, 2, 1, bytes) && bytes.len == 0);
    let fullscreen = loon::TerminalOptions { size: inline.size, .. };
    assert(loon::ansi_scroll_region(fullscreen, 1, 4, 2, bytes));
    assert(bytes == "\x1b7\x1b[0m\x1b[2;4r\x1b[2S\x1b[r\x1b8");
    assert(loon::ansi_scroll_region(fullscreen, 0, 2, -2147483648, bytes));
    assert(bytes == "\x1b7\x1b[0m\x1b[1;2r\x1b[2T\x1b[r\x1b8");
    assert(!loon::ansi_scroll_region(fullscreen, 0, 5, 1, bytes) && bytes.len == 0);
}

fn main() {
    viewport_cases();
    output_cases();
    reports();
    inline_and_scroll();
    styled_output();
    print("ANSI output, viewport, and size report checks passed");
}

fn styled_output() {
    var bytes: u8[>..] = [];
    let red = loon::Style { fg: loon::rgb(0xff0000), .. };
    assert(loon::color_profile_for("xterm-256color", "") == loon::ColorProfile.Ansi256);
    assert(loon::color_profile_for("xterm", "truecolor", true) == loon::ColorProfile.Monochrome);
    assert(!loon::ansi_hyperlink(bytes, "https://example.test/\x1b", "unsafe") && bytes.len == 0);
    assert(loon::ansi_hyperlink(bytes, "https://example.test/", "status\x1b", red));
    assert(bytes == "\x1b]8;;https://example.test/\x1b\\\x1b[0;38;2;255;0;0mstatus�\x1b[0m\x1b]8;;\x1b\\");
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 2, 1));
    loon::text(frame, frame.area, 0, 0, "界", red);
    loon::ansi_snapshot(frame, bytes, loon::ColorProfile.Ansi16);
    assert(bytes == "\x1b[0m\x1b[91m界\x1b[0m\n");
}
