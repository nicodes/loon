namespace example_chooser;

import .incident_search;
import .operations_dashboard;
import .theme;
import .widget_tour;
import os;
import std;

enum Example { Menu, Dashboard, Search, Widgets, Invalid }

const EXAMPLES: Example[3] = [Example.Dashboard, Example.Search, Example.Widgets];
const USAGE = "Usage: mise run example [dashboard|search|widgets] [width height]\n";

struct Model {
    example:   Example                     = Example.Menu,
    choice:    loon::ListState             = loon::ListState { selected: 0, .. },
    dashboard: operations_dashboard::Model = operations_dashboard::Model { .. },
    search:    incident_search::Model,
    widgets:   widget_tour::Model = widget_tour::Model { .. },
}

fn choose(name: const u8[:]) -> Example {
    if name == "" { return Example.Menu; }
    if name == "dashboard" { return Example.Dashboard; }
    if name == "search" { return Example.Search; }
    if name == "widgets" || name == "list" { return Example.Widgets; }
    return Example.Invalid;
}

fn menu_update(model: Model&, event: loon_terminal::Event) -> loon_terminal::LoopAction {
    match event {
        Key value => {
            let key = value.key;
            if key.action == loon_terminal::KeyAction.Release { return loon_terminal::LoopAction.Wait; }
            if key.code == loon_terminal::KeyCode.Escape || key.scalar == 'q' || (key.modifiers.control && key.scalar == 'c') {
                return loon_terminal::LoopAction.Quit;
            }
            match key.code {
                Up => { loon::list_move(model.choice, EXAMPLES.len, -1); },
                Down => { loon::list_move(model.choice, EXAMPLES.len, 1); },
                Enter => { model.example = EXAMPLES[model.choice.selected]; },
                _ => { return loon_terminal::LoopAction.Wait; },
            }
        },
        Mouse value => {
            match value.mouse.button {
                WheelUp => { loon::list_move(model.choice, EXAMPLES.len, -1); },
                WheelDown => { loon::list_move(model.choice, EXAMPLES.len, 1); },
                _ => { return loon_terminal::LoopAction.Wait; },
            }
        },
        _ => { return loon_terminal::LoopAction.Wait; },
    }
    return loon_terminal::LoopAction.Draw;
}

fn update(model: Model&, context: loon_terminal::EventLoop&, event: loon_terminal::Event,
          payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Key value => {
            let key = value.key;
            if model.example != Example.Menu && key.code == loon_terminal::KeyCode.Function && key.number == 1
                && key.action != loon_terminal::KeyAction.Release {
                model.example = Example.Menu;
                return loon_terminal::LoopAction.Draw;
            }
        },
        _ => {},
    }
    match model.example {
        Menu => { return menu_update(model, event); },
        Dashboard => { return operations_dashboard::update(model.dashboard, context, event, payload); },
        Search => { return incident_search::update(model.search, context, event, payload); },
        Widgets => { return widget_tour::update(model.widgets, context, event, payload); },
        Invalid => { return loon_terminal::LoopAction.Fail; },
    }
}

fn menu_paint(model: const Model&, frame: loon::Frame&) {
    loon::fill(frame, frame.area, example_ui::style(example_ui::TEXT, example_ui::BACKGROUND));
    example_ui::bar(frame, example_ui::row(frame.area, 0), "Loon examples", "Goose TUI toolkit", example_ui::CYAN);
    if frame.area.height < 4 { return; }
    example_ui::bar(frame, example_ui::row(frame.area, frame.area.height - 1), "↑/↓ select  ·  Enter open  ·  Esc quit", "", example_ui::MUTED);
    let body = loon::inner(frame.area, loon::Insets { top: 1, bottom: 1, .. });
    var list_area = body;
    var info_area = loon::Rect { .. };
    if body.width >= 64 {
        let columns: loon::Constraint[2] = [loon::Constraint.Length { 31 }, loon::Constraint.Fill { 1 }];
        var panes: loon::Rect[>..] = [];
        loon::arrange(body, loon::Axis.Horizontal, columns, panes, loon::Layout { spacing: 1, .. });
        list_area = panes[0];
        info_area = panes[1];
    }
    let list = example_ui::box(frame, list_area, "Choose an example");
    let choices = [loon::ListItem { "Operations dashboard\nService health and traffic", .. },
                   loon::ListItem { "Incident search\nFilter and review alerts", .. },
                   loon::ListItem { "Widget tour\nTree, calendar, and canvas", .. }];
    var state = model.choice;
    loon::list(frame, list, choices, state, loon::ListOptions {
        style:     example_ui::style(),
        highlight: loon::StylePatch { fg: example_ui::color(example_ui::CYAN), bg: example_ui::color(example_ui::SELECTED), bold: loon::Toggle.On, .. },
        marker:    "› ", ..
    });
    if info_area.width == 0 { return; }
    let titles = ["Operations dashboard", "Incident search", "Widget tour"];
    let descriptions = ["Switch services to compare their request rates and resource use. Metrics tick every 800 ms. Pause them to inspect a point in the chart.",
                        "Type or paste a query to narrow the incident queue. Use the arrow keys to select a result and Enter to inspect its owner and status.",
                        "Expand a service tree, page through a release calendar, or toggle layers and detail on a world map. Tab switches between the three panels."];
    let selected = state.selected;
    let description = example_ui::box(frame, info_area, titles[selected], example_ui::VIOLET);
    loon::paragraph(frame, description, descriptions[selected], loon::Paragraph { style: example_ui::style(), wrap: loon::Wrap.WordTrim, .. });
}

fn paint(model: const Model&, frame: loon::Frame&) {
    match model.example {
        Menu => { menu_paint(model, frame); },
        Dashboard => { operations_dashboard::paint(model.dashboard, frame); },
        Search => { incident_search::paint(model.search, frame); },
        Widgets => { widget_tour::paint(model.widgets, frame); },
        Invalid => {},
    }
}

fn app<Session>(session: Session&, example: Example) -> bool {
    loon_terminal::refresh_size(session);
    var context = loon_terminal::EventLoop { .. };
    if !loon_terminal::set_timer(context, operations_dashboard::REFRESH_TIMER, 800, true) { return false; }
    var query = loon::Editor { .. };
    var model = Model { example: example, search: incident_search::Model { query: query, .. }, .. };
    return loon_terminal::run_loop(session, model, context, update, paint);
}

fn run<Session>(profile: loon::ColorProfile) {
    let values = args();
    if values.len == 2 && (values[1] == "--help" || values[1] == "-h") {
        write_stdout(USAGE);
        return;
    }
    let name = if values.len == 1 { "" } else { values[1] };
    let example = choose(name);
    if example == Example.Invalid || (values.len != 1 && values.len != 2 && values.len != 4) {
        write_stderr(USAGE);
        exit(2);
    }
    var options = loon::TerminalOptions { profile: profile,
        input: loon::InputModes { mouse: loon::MouseMode.Buttons, paste: true, extended_keys: true, .. }, .. };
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
    let completed = loon_terminal::run<Session>(options) { session => app(session, example) };
    if !completed {
        write_stderr("Loon could not complete its terminal session.\n");
        exit(1);
    }
}
