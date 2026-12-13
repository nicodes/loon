namespace native_examples;

import loon.examples.charts;
import loon.examples.code_editor;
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
    else if name == "editor" { code_editor_example::preview(); }
    else if name == "charts" { charts::preview(); }
    else {
        write_stderr("Preview one of: dashboard, search, widgets, pixels, editor or charts, then an optional panel, mode or profile and --ansi.\n");
        exit(2);
    }
}

fn run() {
    let values = args();
    let name = if values.len > 1 { values[1] } else { "" };
    if name != "dashboard" && name != "search" && name != "widgets" && name != "pixels" && name != "editor" && name != "charts" {
        write_stderr("Run one of: mise run example:dashboard, mise run example:search, mise run example:widgets, mise run example:pixels, mise run example:editor, or mise run example:charts.\n");
        exit(2);
    }
    let editor = name == "editor";
    let usage = if editor { str("Usage: mise run example:editor [-- FILE]\n") } else { str("Usage: mise run example:", name, " [width height]\n") };
    if values.len == 3 && (values[2] == "--help" || values[2] == "-h") {
        write_stdout(usage);
        return;
    }
    // A copy: the argument list may be rebuilt while the example runs.
    var path: u8[>..] = [];
    if editor && values.len == 3 { path.append(values[2]); }
    if editor && values.len > 3 {
        write_stderr(usage);
        exit(2);
    }
    if !editor && values.len != 2 && values.len != 4 {
        write_stderr(usage);
        exit(2);
    }
    let dashboard = name == "dashboard";
    let search = name == "search";
    let pixel_demo = name == "pixels";
    let chart_demo = name == "charts";
    var options = loon_terminal::options();
    options.input = loon::InputModes { mouse: if editor { loon::MouseMode.Drag } else { loon::MouseMode.Buttons },
                                       paste: search || editor, extended_keys: true, all_keys: pixel_demo, .. };
    // The editor keeps Ctrl+C for copying: interruptions arrive as events instead of quitting.
    if editor { options.interrupts = loon::InterruptMode.Report; }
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
        else if chart_demo { charts::run(session) }
        else if editor { code_editor_example::run(session, path) }
        else { widget_tour::run(session) }
    };
    if !completed {
        write_stderr("Loon could not complete its terminal session.\n");
        exit(1);
    }
}
