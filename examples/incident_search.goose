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

struct Model { query: loon::Editor&, selected: i64 = 0, filter: i64 = 0, detail: bool = false }

fn matches(model: const Model&, results: loon::FuzzyMatch[>..]&) {
    results.clear();
    for i in INCIDENTS.len {
        let incident = INCIDENTS[i];
        let resolved = incident.status == "Resolved";
        if (model.filter == 1 && resolved) || (model.filter == 2 && !resolved) { continue; }
        var score = -1;
        for field in [incident.title, incident.id, incident.owner] { score = max(score, loon::fuzzy_score(model.query.value, field)); }
        if score >= 0 { results.push(loon::FuzzyMatch { i, score }); }
    }
    sort(results) { a, b => a.score > b.score || (a.score == b.score && a.index < b.index) };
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
            if !model.detail && key.modifiers.control && key.scalar == 'u' {
                loon::editor_set(model.query, "");
                model.selected = 0;
                return loon_terminal::LoopAction.Draw;
            }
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
                Tab => {
                    if model.detail { return loon_terminal::LoopAction.Wait; }
                    model.filter = (model.filter + (if key.modifiers.shift { 2 } else { 1 })) % 3;
                    model.selected = 0;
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
    let body = example_ui::box(frame, area, "Matching incidents", example_ui::VIOLET);
    if results.len == 0 {
        example_ui::line(frame, body, "No incidents match this filter.", example_ui::style(example_ui::MUTED));
        example_ui::line(frame, example_ui::row(body, 2), "Clear the query or switch status.", example_ui::style(example_ui::MUTED));
        return;
    }
    let item_height: i32 = if body.height >= 8 { 2 } else { 1 };
    let visible = body.height / item_height;
    if visible == 0 { return; }
    let start = max(0, selected - visible + 1);
    let scroll = results.len > visible && body.width >= 12;
    let list = loon::inner(body, loon::Insets { right: if scroll { 1 } else { 0 }, .. });
    for i in min(visible as i64, results.len - start) {
        let y = (i as i32) * item_height;
        let line = example_ui::row(list, y);
        let index = i + start;
        let entry = INCIDENTS[results[index].index];
        let focused = index == selected;
        let background = if focused { example_ui::SELECTED } else { example_ui::PANEL };
        loon::fill(frame, line, example_ui::style(example_ui::TEXT, background));
        if focused { example_ui::line(frame, line, "▌", example_ui::style(example_ui::VIOLET, background, true)); }
        let label_width: i32 = if line.width >= 24 { 6 } else { 0 };
        let title = loon::inner(line, loon::Insets { left: 2, right: label_width, .. });
        example_ui::line(frame, title, entry.title, example_ui::style(example_ui::TEXT, background, focused));
        if label_width > 0 {
            loon::text(frame, line, line.x + line.width - label_width + 1, line.y, entry.severity, example_ui::style(entry.color, background, true));
        }
        if item_height == 2 {
            let meta = example_ui::row(list, y + 1);
            loon::fill(frame, meta, example_ui::style(example_ui::TEXT, background));
            if focused { example_ui::line(frame, meta, "▌", example_ui::style(example_ui::VIOLET, background, true)); }
            example_ui::line(frame, loon::inner(meta, loon::Insets { left: 2, .. }), str(entry.id, "  ·  ", entry.status),
                             example_ui::style(example_ui::MUTED, background));
        }
    }
    if scroll {
        loon::scrollbar(frame, body, loon::ScrollbarState { results.len as u32, start as u32, visible as u32 },
                        loon::Scrollbar { thumb: "┃", style: example_ui::style(example_ui::BORDER), thumb_style: example_ui::style(example_ui::VIOLET), .. });
    }
}

fn detail(frame: loon::Frame&, area: loon::Rect, result: i64) {
    if result < 0 {
        let body = example_ui::box(frame, area, "Incident details", example_ui::MUTED);
        example_ui::line(frame, body, "No incident selected", example_ui::style(example_ui::MUTED));
        return;
    }
    let incident = INCIDENTS[result];
    let body = example_ui::box(frame, area, incident.id, incident.color);
    example_ui::line(frame, body, incident.title, example_ui::style(example_ui::TEXT, example_ui::PANEL, true));
    example_ui::line(frame, example_ui::row(body, 2), str(" ", incident.severity, " "), example_ui::style(example_ui::BACKGROUND, incident.color, true));
    let status = loon::inner(example_ui::row(body, 2), loon::Insets { left: 7, .. });
    example_ui::line(frame, status, incident.status, example_ui::style(incident.color));
    example_ui::line(frame, example_ui::row(body, 3), str("Owner  ·  ", incident.owner), example_ui::style(example_ui::MUTED));
    example_ui::line(frame, example_ui::row(body, 5), "LATEST UPDATE", example_ui::style(example_ui::MUTED, example_ui::PANEL, true));
    let notes = loon::inner(body, loon::Insets { top: 6, .. });
    loon::paragraph(frame, notes, incident.notes, loon::Paragraph { style: example_ui::style(), wrap: loon::Wrap.WordTrim, .. });
}

fn paint(model: const Model&, frame: loon::Frame&) {
    loon::hide_cursor(frame);
    loon::fill(frame, frame.area, example_ui::style(example_ui::TEXT, example_ui::BACKGROUND));
    var results: loon::FuzzyMatch[>..] = [];
    matches(model, results);
    let selected = clamp(model.selected, 0, max(0, results.len - 1));
    let incident = if results.len == 0 { -1 } else { results[selected].index };
    let count = if model.detail { str("Incident ", selected + 1, " of ", results.len) }
                else { str(results.len, if results.len == 1 { " result" } else { " results" }, " / ", INCIDENTS.len) };
    example_ui::header(frame, "Incident search", count, example_ui::VIOLET, example_ui::VIOLET);
    if frame.area.height < 4 { return; }
    let gutter: i32 = if frame.area.width >= 54 { 1 } else { 0 };
    var body = loon::inner(frame.area, loon::Insets { left: gutter, right: gutter, top: 1, bottom: 1, .. });
    if model.detail {
        example_ui::footer(frame, [example_ui::Hint { "↑/↓", "incident" }, example_ui::Hint { "Esc", "back" }]);
        detail(frame, body, incident);
        return;
    }
    example_ui::footer(frame, [example_ui::Hint { "↑/↓", "select" }, example_ui::Hint { "Tab", "status" }, example_ui::Hint { "Enter", "inspect" },
                               example_ui::Hint { "Ctrl+U", "clear" }, example_ui::Hint { "Esc", "quit" }]);
    if body.height >= 5 {
        example_ui::tabs(frame, body, ["All", "Active", "Resolved"], model.filter, example_ui::VIOLET);
        body = loon::inner(body, loon::Insets { top: 1, .. });
    }
    let filter_height: i32 = if body.height >= 6 { 3 } else { 1 };
    let filter = loon::Rect { body.x, body.y, body.width, filter_height };
    let query = if filter_height == 3 { example_ui::box(frame, filter, "Filter incidents", example_ui::VIOLET) } else { filter };
    loon::editor_draw(frame, query, model.query, loon::EditorOptions {
        placeholder:       "Search by title, incident ID, or owner",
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

fn preview() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 100, 26));
    var filter = loon::Editor { .. };
    let model = incident_search::Model { query: filter, .. };
    incident_search::paint(model, frame);
    example_ui::print_preview(frame);
}
