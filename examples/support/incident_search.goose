namespace incident_search;

import loon.terminal;
import std;

const INCIDENTS: (const u8[:])[6] = ["API latency in Frankfurt", "Backup delay in Dublin", "DNS failures in London",
                                     "Upload retries in Toronto", "Queue backlog in Singapore", "Elevated errors in Sydney"];

fn update(filter: loon::Editor&, _context: loon_terminal::EventLoop&, event: loon_terminal::Event, payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Key value => {
            let key = value.key;
            if key.code == loon_terminal::KeyCode.Escape || (key.modifiers.control && key.scalar == 'c') {
                return loon_terminal::LoopAction.Quit;
            }
        },
        _ => {},
    }
    if loon::editor_handle(filter, event, payload) { return loon_terminal::LoopAction.Draw; }
    return loon_terminal::LoopAction.Wait;
}

fn paint(filter: const loon::Editor&, frame: loon::Frame&) {
    let body = loon::panel(frame, frame.area, " Incident search ");
    if body.width == 0 || body.height == 0 { return; }
    let query = loon::Rect { body.x, body.y, body.width, 1 };
    loon::editor_draw(frame, query, filter, loon::EditorOptions { placeholder: "Filter by service, symptom or city", .. });
    if body.height < 2 { return; }
    var matches: loon::FuzzyMatch[>..] = [];
    loon::fuzzy_filter(filter.value, INCIDENTS, matches);
    for row in min(matches.len, max(0, body.height - 2)) {
        let y = body.y + 1 + row as i32;
        loon::text(frame, body, body.x, y, INCIDENTS[matches[row].index]);
    }
    let status = str(matches.len, if matches.len == 1 { " match" } else { " matches" }, "  ·  Esc to quit");
    loon::text(frame, body, body.x, body.y + body.height - 1, status, loon::Style { dim: true, .. });
}

fn app<Session>(session: Session&) -> bool {
    var filter = loon::Editor { .. };
    var context = loon_terminal::EventLoop { .. };
    return loon_terminal::run_loop(session, filter, context, update, paint);
}
