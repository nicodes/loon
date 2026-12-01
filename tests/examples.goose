import loon from "..";
import loon.examples.support.chooser;
import loon.examples.support.incident_search;
import loon.examples.support.operations_dashboard;
import loon.examples.support.theme;
import std;

fn key(code: loon_terminal::KeyCode, scalar: i64 = 0) -> loon_terminal::Event {
    return loon_terminal::Event.Key { loon_terminal::Key { code: code, scalar: scalar, .. } };
}

fn dashboard_updates() {
    var model = operations_dashboard::Model { .. };
    var context = loon_terminal::EventLoop { .. };
    var frame = loon::Frame { .. };
    var before: u8[>..] = [];
    var after:  u8[>..] = [];
    let tick: loon_terminal::Event = loon_terminal::Event.Tick { operations_dashboard::REFRESH_TIMER };
    assert(loon::begin(frame, 88, 24));
    operations_dashboard::paint(model, frame);
    loon::snapshot(frame, before);
    let title, found = loon::cell_at(frame, 1, 0);
    assert(found && title.style.fg == loon::rgb(example_ui::CYAN) && title.style.bold);
    assert(operations_dashboard::update(model, context, tick, "") == loon_terminal::LoopAction.Draw);
    operations_dashboard::paint(model, frame);
    loon::snapshot(frame, after);
    assert(before != after && model.sample == 1);

    assert(operations_dashboard::update(model, context, key(loon_terminal::KeyCode.Down), "") == loon_terminal::LoopAction.Draw);
    operations_dashboard::paint(model, frame);
    loon::snapshot(frame, after);
    assert(find(after, "worker  /  eu-west") >= 0);
    assert(operations_dashboard::update(model, context, key(loon_terminal::KeyCode.Character, ' '), "") == loon_terminal::LoopAction.Draw);
    assert(operations_dashboard::update(model, context, tick, "") == loon_terminal::LoopAction.Wait && model.sample == 1);
    assert(operations_dashboard::update(model, context, key(loon_terminal::KeyCode.Right), "") == loon_terminal::LoopAction.Draw);
    operations_dashboard::paint(model, frame);
    loon::snapshot(frame, after);
    assert(find(after, "PAUSED") >= 0 && find(after, "Deployments") < 0 && find(after, "Request rate") >= 0);

    assert(loon::begin(frame, 24, 7));
    operations_dashboard::paint(model, frame);
    assert(loon::begin(frame, 1, 1));
    operations_dashboard::paint(model, frame);
}

fn search_updates() {
    var query = loon::Editor { .. };
    var model = incident_search::Model { query: query, .. };
    var context = loon_terminal::EventLoop { .. };
    var frame = loon::Frame { .. };
    var snapshot: u8[>..] = [];
    assert(loon::begin(frame, 88, 22));
    assert(incident_search::update(model, context, key(loon_terminal::KeyCode.Down), "") == loon_terminal::LoopAction.Draw);
    incident_search::paint(model, frame);
    loon::snapshot(frame, snapshot);
    assert(find(snapshot, "INC-1041") >= 0 && frame.cursor.visible);
    assert(incident_search::update(model, context, loon_terminal::Event.Paste, "London") == loon_terminal::LoopAction.Draw);
    incident_search::paint(model, frame);
    loon::snapshot(frame, snapshot);
    assert(model.selected == 0 && query.value == "London");
    assert(find(snapshot, "1 result") >= 0 && find(snapshot, "INC-1039") >= 0 && find(snapshot, "Backup delay") < 0);
    assert(incident_search::update(model, context, key(loon_terminal::KeyCode.Enter), "") == loon_terminal::LoopAction.Draw);
    assert(loon::begin(frame, 38, 12));
    incident_search::paint(model, frame);
    loon::snapshot(frame, snapshot);
    assert(model.detail && !frame.cursor.visible && find(snapshot, "Networking") >= 0 && find(snapshot, "Filter incidents") < 0);
    assert(incident_search::update(model, context, key(loon_terminal::KeyCode.Escape), "") == loon_terminal::LoopAction.Draw);
    assert(!model.detail && incident_search::update(model, context, key(loon_terminal::KeyCode.Escape), "") == loon_terminal::LoopAction.Quit);
}

fn chooser_and_widget_tour() {
    var query = loon::Editor { .. };
    var model = example_chooser::Model { search: incident_search::Model { query: query, .. }, .. };
    var context = loon_terminal::EventLoop { .. };
    var frame = loon::Frame { .. };
    var snapshot: u8[>..] = [];
    assert(loon::begin(frame, 88, 22));
    example_chooser::paint(model, frame);
    loon::snapshot(frame, snapshot);
    assert(find(snapshot, "Choose an example") >= 0 && find(snapshot, "Widget tour") >= 0);

    let down = key(loon_terminal::KeyCode.Down);
    assert(example_chooser::update(model, context, down, "") == loon_terminal::LoopAction.Draw);
    assert(example_chooser::update(model, context, down, "") == loon_terminal::LoopAction.Draw);
    assert(example_chooser::update(model, context, key(loon_terminal::KeyCode.Enter), "") == loon_terminal::LoopAction.Draw);
    assert(model.example == example_chooser::Example.Widgets);
    assert(example_chooser::update(model, context, key(loon_terminal::KeyCode.Left), "") == loon_terminal::LoopAction.Draw);
    example_chooser::paint(model, frame);
    loon::snapshot(frame, snapshot);
    assert(find(snapshot, "Environments") >= 0 && find(snapshot, "API gateway") < 0);

    let tab = key(loon_terminal::KeyCode.Tab);
    assert(example_chooser::update(model, context, tab, "") == loon_terminal::LoopAction.Draw);
    assert(example_chooser::update(model, context, key(loon_terminal::KeyCode.Right), "") == loon_terminal::LoopAction.Draw);
    example_chooser::paint(model, frame);
    loon::snapshot(frame, snapshot);
    assert(find(snapshot, "January 2027") >= 0 && find(snapshot, "No changes are scheduled") >= 0);

    assert(example_chooser::update(model, context, tab, "") == loon_terminal::LoopAction.Draw);
    assert(example_chooser::update(model, context, key(loon_terminal::KeyCode.Enter), "") == loon_terminal::LoopAction.Draw);
    assert(example_chooser::update(model, context, key(loon_terminal::KeyCode.Character, ' '), "") == loon_terminal::LoopAction.Draw);
    example_chooser::paint(model, frame);
    loon::snapshot(frame, snapshot);
    assert(!model.widgets.show_routes && find(snapshot, "Probe map · low detail") >= 0);

    let back: loon_terminal::Event = loon_terminal::Event.Key {
        loon_terminal::Key { code: loon_terminal::KeyCode.Function, number: 1, .. },
    };
    assert(example_chooser::update(model, context, back, "") == loon_terminal::LoopAction.Draw);
    assert(model.example == example_chooser::Example.Menu && model.choice.selected == 2);
}

fn main() {
    dashboard_updates();
    search_updates();
    chooser_and_widget_tour();
    print("Reactive terminal example checks passed");
}
