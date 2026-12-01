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

fn main() {
    viewport_cases();
    output_cases();
    reports();
    print("ANSI output, viewport, and size report checks passed");
}
