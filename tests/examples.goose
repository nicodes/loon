import platform;
import loon from "..";
import loon.examples.incident_search;
import loon.examples.operations_dashboard;
import loon.examples.shared.theme;
import loon.examples.widget_tour;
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
    assert(found && title.style.bg == loon::rgb(example_ui::CYAN) && title.style.bold);
    assert(find(before, "P95 LATENCY") >= 0 && find(before, "202 ms / 250 ms") >= 0);
    assert(operations_dashboard::update(model, context, tick, "") == loon_terminal::LoopAction.Draw);
    operations_dashboard::paint(model, frame);
    loon::snapshot(frame, after);
    assert(before != after && model.sample == 1 && find(after, "220 ms / 250 ms") >= 0);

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
    assert(!model.detail && query.value == "London");
    assert(loon::begin(frame, 88, 22));
    let tab = key(loon_terminal::KeyCode.Tab);
    assert(incident_search::update(model, context, tab, "") == loon_terminal::LoopAction.Draw && model.filter == 1);
    assert(incident_search::update(model, context, tab, "") == loon_terminal::LoopAction.Draw && model.filter == 2);
    incident_search::paint(model, frame);
    loon::snapshot(frame, snapshot);
    assert(find(snapshot, "No incidents match this filter.") >= 0);
    let clear = loon_terminal::Event.Key { loon_terminal::Key {
        code: loon_terminal::KeyCode.Character, scalar: 'u', modifiers: loon_terminal::Modifiers { control: true, .. }, ..
    } };
    assert(incident_search::update(model, context, clear, "") == loon_terminal::LoopAction.Draw && query.value == "");
    assert(incident_search::update(model, context, loon_terminal::Event.Paste, "INC-1034") == loon_terminal::LoopAction.Draw);
    incident_search::paint(model, frame);
    loon::snapshot(frame, snapshot);
    assert(find(snapshot, "1 result") >= 0 && find(snapshot, "Elevated errors in Sydney") >= 0);
    assert(!model.detail && incident_search::update(model, context, key(loon_terminal::KeyCode.Escape), "") == loon_terminal::LoopAction.Quit);
}

fn widget_tour_updates() {
    var model = widget_tour::Model { .. };
    var context = loon_terminal::EventLoop { .. };
    var frame = loon::Frame { .. };
    var snapshot: u8[>..] = [];
    assert(loon::begin(frame, 88, 22));
    assert(widget_tour::update(model, context, key(loon_terminal::KeyCode.Left), "") == loon_terminal::LoopAction.Draw);
    widget_tour::paint(model, frame);
    loon::snapshot(frame, snapshot);
    assert(find(snapshot, "Environments") >= 0 && find(snapshot, "API gateway") < 0);

    let tab = key(loon_terminal::KeyCode.Tab);
    assert(widget_tour::update(model, context, tab, "") == loon_terminal::LoopAction.Draw);
    assert(widget_tour::update(model, context, key(loon_terminal::KeyCode.Up), "") == loon_terminal::LoopAction.Draw);
    widget_tour::paint(model, frame);
    loon::snapshot(frame, snapshot);
    assert(find(snapshot, "Rotate the primary database") >= 0);
    assert(widget_tour::update(model, context, key(loon_terminal::KeyCode.Right), "") == loon_terminal::LoopAction.Draw);
    widget_tour::paint(model, frame);
    loon::snapshot(frame, snapshot);
    assert(find(snapshot, "January 2027") >= 0 && find(snapshot, "No changes are scheduled") >= 0);

    assert(widget_tour::update(model, context, tab, "") == loon_terminal::LoopAction.Draw);
    assert(widget_tour::update(model, context, key(loon_terminal::KeyCode.Right), "") == loon_terminal::LoopAction.Draw);
    assert(widget_tour::update(model, context, key(loon_terminal::KeyCode.Enter), "") == loon_terminal::LoopAction.Draw);
    assert(widget_tour::update(model, context, key(loon_terminal::KeyCode.Character, ' '), "") == loon_terminal::LoopAction.Draw);
    widget_tour::paint(model, frame);
    loon::snapshot(frame, snapshot);
    assert(!model.show_routes && find(snapshot, "Probe map · low detail") >= 0);
    assert(find(snapshot, "Routes hidden") >= 0 && find(snapshot, "London  ·  67 ms") >= 0);

    assert(widget_tour::update(model, context, key(loon_terminal::KeyCode.Character, 'q'), "") == loon_terminal::LoopAction.Quit);
}

fn main() {
    dashboard_updates();
    search_updates();
    widget_tour_updates();
    print("Reactive terminal example checks passed");
}
