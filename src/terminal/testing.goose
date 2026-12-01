namespace loon_test;

import .session;
import src.core.frame;
import src.core.memory;
import std;

struct WindowSize {
    cells:        loon::TerminalSize,
    pixel_width:  i32 = 0,
    pixel_height: i32 = 0,
}

root struct Session {
    active:       bool                  = false,
    options:      loon::TerminalOptions = loon::TerminalOptions { .. },
    presentation: loon::Presentation    = loon::Presentation { .. },
    pixel_width:  i32                   = 0,
    pixel_height: i32                   = 0,
    resized:      bool                  = false,
    pending:      u8[>..]               = [],
}

fn open(session: Session&, options: loon::TerminalOptions) -> bool {
    let view = loon::viewport_area(options.viewport, options.size);
    if session.active || view.width == 0 || view.height == 0 { return false; }
    session.options = options;
    session.presentation = loon::Presentation { .. };
    session.pixel_width = 0;
    session.pixel_height = 0;
    session.resized = false;
    session.pending.clear();
    session.active = true;
    return true;
}

fn close(session: Session&) -> bool {
    session.active = false;
    session.pending.clear();
    return true;
}

fn detail_write(session: const Session&, _bytes: const u8[:]) -> bool { return session.active; }

fn window_size(session: const Session&) -> WindowSize {
    return WindowSize { session.options.size, session.pixel_width, session.pixel_height };
}

fn resize(session: Session&, size: WindowSize) -> bool {
    if !session.active || !loon::valid_terminal_size(size.cells) || size.pixel_width < 0 || size.pixel_height < 0 { return false; }
    if window_size(session) != size {
        session.options.size = size.cells;
        session.pixel_width = size.pixel_width;
        session.pixel_height = size.pixel_height;
        session.presentation.known = false;
        session.resized = true;
    }
    return true;
}

fn refresh_size(session: Session&) -> bool {
    let resized = session.active && session.resized;
    session.resized = false;
    return resized;
}

fn send(session: Session&, data: const u8[:]) -> bool {
    if !session.active { return false; }
    session.pending.append(data);
    return true;
}

fn input(session: Session&, out: u8[>..]&, _timeout_ms: i32) -> loon::Input {
    out.clear();
    if !session.active { return loon::Input.Closed; }
    if refresh_size(session) { return loon::Input.Resized; }
    if session.pending.len == 0 { return loon::Input.Timeout; }
    out.append(session.pending);
    session.pending.clear();
    return loon::Input.Data;
}

fn detail_match_lines(snapshot: const u8[:], expected: const u8[:][:]) -> bool {
    var at = 0;
    for line in expected {
        if line.len >= snapshot.len - at || snapshot[at + line.len] != '\n'
            || snapshot[at..at + line.len] != line { return false; }
        at += line.len + 1;
    }
    return at == snapshot.len;
}

fn assert_frame_lines(frame: const loon::Frame&, expected: const u8[:][:]) {
    var actual: u8[>..] = [];
    loon::snapshot(frame, actual);
    assert(detail_match_lines(actual, expected));
}

fn assert_frame(frame: const loon::Frame&, expected: const loon::Frame&) {
    var changed: loon::Point[>..] = [];
    let damage = loon::diff(expected, frame, changed);
    assert(!damage.full && !damage.cursor_changed && changed.len == 0);
}

fn assert_scrollback_lines(history: const loon::Scrollback&, expected: const u8[:][:]) {
    var actual: u8[>..] = [];
    loon::snapshot_scrollback(history, actual);
    assert(detail_match_lines(actual, expected));
}

fn assert_cursor(frame: const loon::Frame&, expected: loon::Cursor) {
    assert(frame.cursor == expected);
}
