namespace native_examples;

import loon.examples.incident_search;
import loon.examples.operations_dashboard;
import loon.examples.pixels;
import loon.examples.widget_tour;
import os;
import std;

fn preview() {
    let values = args();
    let name = if values.len > 1 { values[1] } else { "" };
    if name == "dashboard" { operations_dashboard::preview(); }
    else if name == "search" { incident_search::preview(); }
    else if name == "widgets" { widget_tour::preview(); }
    else if name == "pixels" { pixels::preview(); }
    else {
        write_stderr("Preview one of: dashboard, search, widgets or pixels, then an optional panel or mode and --ansi.\n");
        exit(2);
    }
}

fn run() {
    let values = args();
    let name = if values.len > 1 { values[1] } else { "" };
    if name != "dashboard" && name != "search" && name != "widgets" && name != "pixels" {
        write_stderr("Run one of: mise run example:dashboard, mise run example:search, mise run example:widgets, or mise run example:pixels.\n");
        exit(2);
    }
    let usage = str("Usage: mise run example:", name, " [width height]\n");
    if values.len == 3 && (values[2] == "--help" || values[2] == "-h") {
        write_stdout(usage);
        return;
    }
    if values.len != 2 && values.len != 4 {
        write_stderr(usage);
        exit(2);
    }
    let dashboard = name == "dashboard";
    let search = name == "search";
    let pixel_demo = name == "pixels";
    var options = loon_terminal::options();
    options.input = loon::InputModes { mouse: loon::MouseMode.Buttons, paste: search, extended_keys: true,
                                   all_keys: pixel_demo, .. };
    if values.len == 4 {
        let width, have_width = parse_int(values[2]);
        let height, have_height = parse_int(values[3]);
        if !have_width || !have_height || width < 1 || height < 1 || width > loon::MAX_FRAME_DIMENSION
            || height > loon::MAX_FRAME_DIMENSION || width * height > loon::MAX_FRAME_CELLS {
            write_stderr("Expected a supported terminal width and height in cells.\n");
            exit(2);
        }
        options.size = loon::TerminalSize { width as i32, height as i32 };
    }
    let completed = loon_terminal::run(options) { session =>
        if dashboard { operations_dashboard::run(session) }
        else if search { incident_search::run(session) }
        else if pixel_demo { pixels::run(session) }
        else { widget_tour::run(session) }
    };
    if !completed {
        write_stderr("Loon could not complete its terminal session.\n");
        exit(1);
    }
}
