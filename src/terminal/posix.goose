namespace loon_posix;

import std;
import os;
import .ansi;
import src.core.frame;
import src.core.layout;

// Storage for the opaque termios values passed back to the same system libc.
// This covers the 64-bit Linux and Darwin structs without assuming their fields.
struct TerminalAttributes { words: u64[16] }
struct DescriptorSet { words: u64[16] }
struct Timeval { seconds: i64, microseconds: u32, high: u32 = 0 }

extern "loon_posix" {
    fn isatty(fd: i32) -> i32;
    fn tcgetattr(fd: i32, attributes: TerminalAttributes&) -> i32;
    fn tcsetattr(fd: i32, actions: i32, attributes: const TerminalAttributes&) -> i32;
    fn cfmakeraw(attributes: TerminalAttributes&);
    fn select(count: i32, read_set: DescriptorSet&, write_set: u64, error_set: u64, timeout: Timeval&) -> i32;
    fn read(fd: i32, buffer: u8&, count: u64) -> i64;
    fn write(fd: i32, buffer: const u8&, count: u64) -> i64;
}

root struct Session {
    active:       bool                  = false,
    saved:        TerminalAttributes    = TerminalAttributes { [0; 16] },
    options:      loon::TerminalOptions = loon::TerminalOptions { .. },
    presentation: loon::Presentation    = loon::Presentation { .. },
    pending:      u8[>..]               = [],
}

fn detail_write(bytes: const u8[:]) -> bool {
    var at = 0;
    while at < bytes.len {
        let count = write(1, bytes[at], (bytes.len - at) as u64);
        if count <= 0 { return false; }
        at += count;
    }
    return true;
}

fn detail_read(out: u8[>..]&, timeout_ms: i32) -> loon::Input {
    let delay = max(0, timeout_ms) as i64;
    var descriptors = DescriptorSet { [0; 16] };
    descriptors.words[0] = 1;
    var timeout = Timeval { delay / 1000, ((delay % 1000) * 1000) as u32, .. };
    let ready = select(1, descriptors, 0, 0, timeout);
    if ready < 0 { return loon::Input.Error; }
    if ready == 0 { return loon::Input.Timeout; }
    var bytes: u8[256];
    let count = read(0, bytes[0], 256);
    if count < 0 { return loon::Input.Error; }
    if count == 0 { return loon::Input.Closed; }
    out.append(bytes[..count]);
    return loon::Input.Data;
}

fn open(session: Session&, options: loon::TerminalOptions = loon::TerminalOptions { .. }) -> bool {
    if session.active || isatty(0) != 1 || isatty(1) != 1 { return false; }
    var bytes: u8[>..] = [];
    if !loon::ansi_begin(options.viewport, options.size, bytes) { return false; }
    if tcgetattr(0, session.saved) != 0 { return false; }
    var raw = session.saved;
    cfmakeraw(raw);
    // TCSANOW is zero on Linux and Darwin.
    if tcsetattr(0, 0, raw) != 0 { return false; }
    flush_stdout();
    session.active = true;
    session.options = options;
    if options.viewport.mode == loon::ViewportMode.Inline {
        session.options.viewport.area.height = loon::viewport_area(options.viewport, options.size).height;
    }
    session.presentation = loon::Presentation { .. };
    session.pending.clear();
    if !detail_write(bytes) {
        close(session);
        return false;
    }
    return true;
}

fn close(session: Session&) -> bool {
    if !session.active { return true; }
    var bytes: u8[>..] = [];
    loon::ansi_end(session.options.viewport, session.options.size, bytes);
    let sent = detail_write(bytes);
    let restored = tcsetattr(0, 0, session.saved) == 0;
    if restored {
        session.active = false;
        session.presentation.known = false;
        session.pending.clear();
    }
    return sent && restored;
}

fn area(session: const Session&) -> loon::Rect {
    return loon::viewport_area(session.options.viewport, session.options.size);
}

fn set_size(session: Session&, size: loon::TerminalSize) -> bool {
    if !session.active || !loon::valid_terminal_size(size) { return false; }
    if session.options.size == size { return true; }
    session.options.size = size;
    session.presentation.known = false;
    return true;
}

fn probe_size(session: Session&, timeout_ms: i32 = 75) -> bool {
    if !session.active || timeout_ms <= 0 || session.pending.len >= 4096 || !detail_write("\x1b[18t") { return false; }
    let limit = clock_ns() + min(timeout_ms, 1000) * 1000000;
    var received: u8[>..] = [];
    while received.len < 4096 {
        let left = limit - clock_ns();
        if left <= 0 { break; }
        let wait = ((left + 999999) / 1000000) as i32;
        if detail_read(received, wait) != loon::Input.Data { break; }
        let report = loon::size_report(received);
        if report.end > 0 {
            session.pending.append(received[..report.start]);
            session.pending.append(received[report.end..]);
            return set_size(session, report.size);
        }
    }
    session.pending.append(received);
    return false;
}

fn input(session: Session&, out: u8[>..]&, timeout_ms: i32 = 100) -> loon::Input {
    out.clear();
    if !session.active { return loon::Input.Closed; }
    if session.pending.len > 0 {
        out.append(session.pending);
        session.pending.clear();
        return loon::Input.Data;
    }
    return detail_read(out, timeout_ms);
}

fn show(session: Session&, display: loon::Frame&, frame: const loon::Frame&) -> bool {
    if !session.active { return false; }
    var bytes: u8[>..] = [];
    if !loon::stage_frame(session.presentation, display, frame, session.options, bytes) { return false; }
    if bytes.len == 0 { return true; }
    if !detail_write(bytes) {
        session.presentation.known = false;
        return false;
    }
    loon::commit_frame(session.presentation, display, frame, session.options);
    return true;
}

fn run<Use: fn(Session&) -> bool>(options: loon::TerminalOptions = loon::TerminalOptions { .. }) -> bool {
    var session = Session { .. };
    if !open(session, options) { return false; }
    defer { if session.active { close(session); } }
    let completed = Use(session);
    let restored = close(session);
    return completed && restored;
}

fn draw<Paint: fn(loon::Frame&)>(session: Session&, display: loon::Frame&, frame: loon::Frame&) -> bool {
    if !session.active { return false; }
    let view = area(session);
    if !loon::begin(frame, view.width, view.height) { return false; }
    Paint(frame);
    return show(session, display, frame);
}
