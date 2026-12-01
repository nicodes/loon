namespace loon_terminal;

import .ansi;
import src.core.frame;
import src.core.layout;

fn open<Session>(session: Session&, options: loon::TerminalOptions = loon::TerminalOptions { .. }) -> bool {
    return session.open(options);
}

fn close<Session>(session: Session&) -> bool {
    return session.close();
}

fn area<Session>(session: const Session&) -> loon::Rect {
    return loon::viewport_area(session.options.viewport, session.options.size);
}

fn refresh_size<Session>(session: Session&) -> bool {
    return session.refresh_size();
}

fn input<Session>(session: Session&, out: u8[>..]&, timeout_ms: i32 = 100) -> loon::Input {
    return session.input(out, timeout_ms);
}

fn show<Session>(session: Session&, display: loon::Frame&, frame: const loon::Frame&) -> bool {
    if !session.active { return false; }
    var bytes: u8[>..] = [];
    if !loon::stage_frame(session.presentation, display, frame, session.options, bytes) { return false; }
    if bytes.len == 0 { return true; }
    if !session.detail_write(bytes) {
        session.presentation.known = false;
        return false;
    }
    loon::commit_frame(session.presentation, display, frame, session.options);
    return true;
}

fn run<Session, Use: fn(Session&) -> bool>(options: loon::TerminalOptions = loon::TerminalOptions { .. }) -> bool {
    var session = Session { .. };
    if !session.open(options) { return false; }
    defer { if session.active { session.close(); } }
    let completed = Use(session);
    let restored = session.close();
    return completed && restored;
}

fn draw<Session, Paint: fn(loon::Frame&)>(session: Session&, display: loon::Frame&, frame: loon::Frame&) -> bool {
    if !session.active { return false; }
    let view = area(session);
    if !loon::begin(frame, view.width, view.height) { return false; }
    Paint(frame);
    return show(session, display, frame);
}
