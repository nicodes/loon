namespace incident_search;

import loon from "..";
import .shared.theme;
import std;

struct Incident {
    id:       const u8[:],
    title:    const u8[:],
    severity: const u8[:],
    color:    u32,
    owner:    const u8[:],
    status:   const u8[:],
    notes:    const u8[:],
}

const INCIDENTS: Incident[6] = [
    Incident { "INC-1042", "API latency in Frankfurt", "HIGH", example_ui::RED, "Edge platform", "Investigating",
               "European API p95 latency rose above 700 ms. Traffic has moved to healthy replicas while the team checks upstream connections." },
    Incident { "INC-1041", "Backup delay in Dublin", "MED", example_ui::AMBER, "Storage", "Mitigating",
               "The overnight snapshots are still running. Ingest is healthy and the delayed backup jobs are draining." },
    Incident { "INC-1039", "DNS failures in London", "HIGH", example_ui::RED, "Networking", "Investigating",
               "Some clients receive intermittent lookup failures. The on-call team is comparing resolver responses across edge zones." },
    Incident { "INC-1038", "Upload retries in Toronto", "MED", example_ui::AMBER, "Media", "Monitoring",
               "Upload retries have dropped since the transport settings were reverted. Error budgets are recovering." },
    Incident { "INC-1036", "Queue backlog in Singapore", "LOW", example_ui::CYAN, "Job platform", "Resolved",
               "Workers drained the backlog after the concurrency limit increased. Queue age is back below the alert threshold." },
    Incident { "INC-1034", "Elevated errors in Sydney", "MED", example_ui::AMBER, "API platform", "Resolved",
               "The rollback restored the previous API build. Error rates are back to baseline in the Sydney region." },
];

struct Model { query: loon::Editor&, selected: i64 = 0, detail: bool = false }

fn matches(model: const Model&, results: loon::FuzzyMatch[>..]&) {
    let titles = [INCIDENTS[0].title, INCIDENTS[1].title, INCIDENTS[2].title,
                  INCIDENTS[3].title, INCIDENTS[4].title, INCIDENTS[5].title];
    loon::fuzzy_filter(model.query.value, titles, results);
}

fn move(model: Model&, delta: i64) {
    var results: loon::FuzzyMatch[>..] = [];
    matches(model, results);
    model.selected = clamp(model.selected + delta, 0, max(0, results.len - 1));
}

fn update(model: Model&, _context: loon_terminal::EventLoop&, event: loon_terminal::Event,
          payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Key value => {
            let key = value.key;
            if key.action == loon_terminal::KeyAction.Release { return loon_terminal::LoopAction.Wait; }
            if key.modifiers.control && key.scalar == 'c' { return loon_terminal::LoopAction.Quit; }
            match key.code {
                Escape => {
                    if !model.detail { return loon_terminal::LoopAction.Quit; }
                    model.detail = false;
                    return loon_terminal::LoopAction.Draw;
                },
                Enter => {
                    var results: loon::FuzzyMatch[>..] = [];
                    matches(model, results);
                    if results.len == 0 { return loon_terminal::LoopAction.Wait; }
                    model.detail = !model.detail;
                    return loon_terminal::LoopAction.Draw;
                },
                Up, Down, PageUp, PageDown => {
                    let delta = match key.code { Up => -1, Down => 1, PageUp => -5, _ => 5 };
                    move(model, delta);
                    return loon_terminal::LoopAction.Draw;
                },
                _ => {},
            }
        },
        Mouse value => {
            match value.mouse.button {
                WheelUp => { move(model, -1); },
                WheelDown => { move(model, 1); },
                _ => { return loon_terminal::LoopAction.Wait; },
            }
            return loon_terminal::LoopAction.Draw;
        },
        _ => {},
    }
    let length = model.query.value.len;
    if !model.detail && loon::editor_handle(model.query, event, payload, loon::EditorOptions { max_bytes: 4096, .. }) {
        if model.query.value.len != length { model.selected = 0; }
        return loon_terminal::LoopAction.Draw;
    }
    return loon_terminal::LoopAction.Wait;
}

fn result_list(frame: loon::Frame&, area: loon::Rect, results: const loon::FuzzyMatch[:], selected: i64) {
    let body = example_ui::box(frame, area, "Matching incidents");
    if results.len == 0 {
        example_ui::line(frame, body, "No incidents match this filter.", example_ui::style(example_ui::MUTED));
        return;
    }
    let start = max(0, selected - body.height + 1);
    for i in min(body.height as i64, results.len - start) {
        let line = example_ui::row(body, i as i32);
        let index = i + start;
        let entry = INCIDENTS[results[index].index];
        let focused = index == selected;
        let background = if focused { example_ui::SELECTED } else { example_ui::PANEL };
        loon::fill(frame, line, example_ui::style(example_ui::TEXT, background));
        example_ui::line(frame, line, if focused { "›" } else { " " }, example_ui::style(example_ui::CYAN, background, true));
        let severity = loon::inner(line, loon::Insets { left: 2, .. });
        let title = loon::inner(line, loon::Insets { left: if line.width >= 18 { 8 } else { 2 }, .. });
        if line.width >= 18 { example_ui::line(frame, severity, entry.severity, example_ui::style(entry.color, background, true)); }
        example_ui::line(frame, title, entry.title, example_ui::style(example_ui::TEXT, background, focused));
    }
}

fn detail(frame: loon::Frame&, area: loon::Rect, result: i64) {
    if result < 0 {
        let body = example_ui::box(frame, area, "Incident details", example_ui::MUTED);
        example_ui::line(frame, body, "Select an incident to inspect it.", example_ui::style(example_ui::MUTED));
        return;
    }
    let incident = INCIDENTS[result];
    let body = example_ui::box(frame, area, incident.id, incident.color);
    example_ui::line(frame, body, incident.title, example_ui::style(example_ui::TEXT, example_ui::PANEL, true));
    example_ui::line(frame, example_ui::row(body, 2), str(incident.severity, "  /  ", incident.status), example_ui::style(incident.color));
    example_ui::line(frame, example_ui::row(body, 3), str("Owner  ", incident.owner), example_ui::style(example_ui::MUTED));
    let notes = loon::inner(body, loon::Insets { top: 5, .. });
    loon::paragraph(frame, notes, incident.notes, loon::Paragraph { style: example_ui::style(), wrap: loon::Wrap.WordTrim, .. });
}

fn paint(model: const Model&, frame: loon::Frame&) {
    loon::hide_cursor(frame);
    loon::fill(frame, frame.area, example_ui::style(example_ui::TEXT, example_ui::BACKGROUND));
    let header = example_ui::row(frame.area, 0);
    if frame.area.height < 4 { example_ui::bar(frame, header, "Incident search", "", example_ui::CYAN); return; }
    var results: loon::FuzzyMatch[>..] = [];
    matches(model, results);
    let selected = clamp(model.selected, 0, max(0, results.len - 1));
    let incident = if results.len == 0 { -1 } else { results[selected].index };
    let count = str(results.len, if results.len == 1 { " result" } else { " results" });
    example_ui::bar(frame, header, "Incident search", count, example_ui::CYAN);
    let hints = if model.detail { "↑/↓ select  ·  Esc back" } else { "Type to filter  ·  ↑/↓ select  ·  Enter details  ·  Esc quit" };
    let compact = if model.detail { "Esc back" } else { "↑/↓  Enter  Esc" };
    let controls = if loon::text_width(hints) + 2 <= frame.area.width { hints } else { compact };
    example_ui::bar(frame, example_ui::row(frame.area, frame.area.height - 1), controls, "", example_ui::MUTED);
    let body = loon::inner(frame.area, loon::Insets { top: 1, bottom: 1, .. });
    if model.detail { detail(frame, body, incident); return; }
    let filter_height: i32 = if body.height >= 6 { 3 } else { 1 };
    let filter = loon::Rect { body.x, body.y, body.width, filter_height };
    let query = if filter_height == 3 { example_ui::box(frame, filter, "Filter incidents") } else { filter };
    loon::editor_draw(frame, query, model.query, loon::EditorOptions {
        placeholder:       "Search by service, symptom or city",
        style:             example_ui::style(example_ui::TEXT, example_ui::BAR),
        placeholder_style: example_ui::style(example_ui::MUTED, example_ui::BAR),
        ..
    });
    let content = loon::inner(body, loon::Insets { top: filter_height, .. });
    if content.width >= 75 && content.height >= 9 {
        var columns: loon::Rect[>..] = [];
        let panes: loon::Constraint[2] = [loon::Constraint.Percentage { 49 }, loon::Constraint.Fill { 1 }];
        loon::arrange(content, loon::Axis.Horizontal, panes,
                      columns, loon::Layout { spacing: 1, .. });
        result_list(frame, columns[0], results, selected);
        detail(frame, columns[1], incident);
    } else { result_list(frame, content, results, selected); }
}

fn run<Session>(session: Session&) -> bool {
    var query = loon::Editor { .. };
    var model = Model { query: query, .. };
    var context = loon_terminal::EventLoop { .. };
    return loon_terminal::run_loop(session, model, context, update, paint);
}

fn ::main() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 88, 22));
    var filter = loon::Editor { .. };
    loon::editor_set(filter, "London");
    let model = incident_search::Model { query: filter, .. };
    incident_search::paint(model, frame);
    example_ui::print_preview(frame);
}
