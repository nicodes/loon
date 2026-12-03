namespace loon_posix;

import std;
import os;
import .ansi;
import .session;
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
    fn popen(command: const u8&, mode: const u8&) -> u64;
    fn pclose(stream: u64) -> i32;
    fn fgets(buffer: u8&, limit: i32, stream: u64) -> u64;
}

root struct Session {
    active:       bool                  = false,
    saved:        TerminalAttributes    = TerminalAttributes { [0; 16] },
    options:      loon::TerminalOptions = loon::TerminalOptions { .. },
    presentation: loon::Presentation    = loon::Presentation { .. },
    pending:      u8[>..]               = [],
    report_retry: i64                   = 0,
}

fn detail_write(_session: const Session&, bytes: const u8[:]) -> bool {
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
    loon::ansi_input_modes(options.input, true, bytes);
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
    session.report_retry = 0;
    if !detail_write(session, bytes) {
        close(session);
        return false;
    }
    return true;
}

fn close(session: Session&) -> bool {
    if !session.active { return true; }
    var bytes: u8[>..] = [];
    loon::ansi_end(session.options.viewport, session.options.size, bytes);
    loon::ansi_input_modes(session.options.input, false, bytes);
    let sent = detail_write(session, bytes);
    let restored = tcsetattr(0, 0, session.saved) == 0;
    if restored {
        session.active = false;
        session.presentation.known = false;
        session.pending.clear();
    }
    return sent && restored;
}

fn area(session: const Session&) -> loon::Rect {
    return loon_terminal::area(session);
}

fn set_size(session: Session&, size: loon::TerminalSize) -> bool {
    if !session.active || !loon::valid_terminal_size(size) { return false; }
    if session.options.size == size { return true; }
    session.options.size = size;
    session.presentation.known = false;
    return true;
}

fn probe_size(session: Session&, timeout_ms: i32 = 75) -> bool {
    if !session.active || timeout_ms <= 0 || session.pending.len != 0 || !detail_write(session, "\x1b[18t") { return false; }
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

// stty reads the kernel's current tty size on Linux and macOS, including PTYs
// owned by multiplexers. The command and its arguments are fixed.
fn detail_system_size() -> loon::TerminalSize {
    let command = if file_exists("/bin/stty") { "/bin/stty size 2>/dev/null\0" }
                  else { "/usr/bin/stty size 2>/dev/null\0" };
    let mode = "r\0";
    let stream = popen(command[0], mode[0]);
    var size = loon::TerminalSize { 0, 0 };
    if stream == 0 { return size; }
    var bytes: u8[64] = [0; 64];
    let filled = fgets(bytes[0], 64, stream) != 0;
    if pclose(stream) != 0 || !filled { return size; }
    let end = find(bytes[..], "\n");
    let gap = find(bytes[..], " ");
    if gap < 1 || end <= gap + 1 { return size; }
    let height, height_ok = parse_int(bytes[..gap]);
    let width, width_ok = parse_int(bytes[gap + 1..end]);
    if height_ok && width_ok && width > 0 && width <= loon::MAX_FRAME_DIMENSION
        && height > 0 && height <= loon::MAX_FRAME_DIMENSION {
        size = loon::TerminalSize { width as! i32, height as! i32 };
    }
    return size;
}

fn refresh_size(session: Session&) -> bool {
    if !session.active { return false; }
    let previous = session.options.size;
    if set_size(session, detail_system_size()) { return session.options.size != previous; }
    let now = clock_ns();
    if session.pending.len != 0 || now < session.report_retry { return false; }
    if probe_size(session) { return session.options.size != previous; }
    session.report_retry = now + 5000000000;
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
    return loon_terminal::show(session, display, frame);
}

fn run<Use: fn(Session&) -> bool>(options: loon::TerminalOptions = loon::TerminalOptions { .. }) -> bool {
    return loon_terminal::run<Session>(options, Use);
}

fn draw<Paint: fn(loon::Frame&)>(session: Session&, display: loon::Frame&, frame: loon::Frame&) -> bool {
    return loon_terminal::draw(session, display, frame, Paint);
}
