namespace loon_windows;

import std;
import os;
import .ansi;
import src.core.frame;
import src.core.layout;

struct ConsolePoint { x: i16, y: i16 }
struct ConsoleRect { left: i16, top: i16, right: i16, bottom: i16 }
struct ConsoleInfo {
    buffer:     ConsolePoint,
    cursor:     ConsolePoint,
    attributes: u16,
    window:     ConsoleRect,
    maximum:    ConsolePoint,
}

// INPUT_RECORD's largest union member is the aligned 16-byte KEY_EVENT_RECORD.
struct ConsoleRecord {
    kind: u16,
    pad 2,
    down:     i32,
    repeat:   u16,
    key:      u16,
    scan:     u16,
    unit:     u16,
    controls: u32,
}

extern "kernel32.dll" {
    fn GetStdHandle(kind: u32) -> u64;
    fn GetConsoleMode(console: u64, mode: u32&) -> i32;
    fn SetConsoleMode(console: u64, mode: u32) -> i32;
    fn GetConsoleScreenBufferInfo(console: u64, info: ConsoleInfo&) -> i32;
    fn WaitForSingleObject(handle: u64, timeout: u32) -> u32;
    fn ReadConsoleInputW(console: u64, record: ConsoleRecord&, length: u32, count: u32&) -> i32;
    fn WriteConsoleW(console: u64, buffer: const u16&, length: u32, count: u32&, reserved: u64) -> i32;
}

struct Session {
    active:       bool                  = false,
    stdin:        u64                   = 0,
    stdout:       u64                   = 0,
    stdin_mode:   u32                   = 0,
    stdout_mode:  u32                   = 0,
    options:      loon::TerminalOptions = loon::TerminalOptions { .. },
    presentation: loon::Presentation    = loon::Presentation { .. },
    surrogate:    u16                   = 0,
}

fn detail_console_size(console: u64) -> loon::TerminalSize, bool {
    var info = ConsoleInfo { .. };
    if GetConsoleScreenBufferInfo(console, info) == 0 { return loon::TerminalSize { 0, 0 }, false; }
    let size = loon::TerminalSize { (info.window.right as i32) - info.window.left + 1,
                                    (info.window.bottom as i32) - info.window.top + 1 };
    return size, loon::valid_terminal_size(size);
}

fn detail_write(console: u64, bytes: const u8[:]) -> bool {
    var text: u16[>..] = [];
    each_utf8(bytes) { code =>
        if code <= 0xffff { text.push(code as u16); }
        else {
            let bits = code - 0x10000;
            text.push((0xd800 + (bits >> 10)) as u16);
            text.push((0xdc00 + (bits & 1023)) as u16);
        }
    };
    var at = 0;
    while at < text.len {
        var size = min(8192, text.len - at);
        if at + size < text.len && text[at + size - 1] >= 0xd800 && text[at + size - 1] <= 0xdbff {
            size -= 1;
        }
        var written: u32 = 0;
        if WriteConsoleW(console, text[at], size as u32, written, 0) == 0 || written == 0 { return false; }
        at += written;
    }
    return true;
}

fn open_handles(session: Session&, stdin: u64, stdout: u64,
                 options: loon::TerminalOptions = loon::TerminalOptions { .. }) -> bool {
    if session.active { return false; }
    var input_mode:  u32 = 0;
    var output_mode: u32 = 0;
    if GetConsoleMode(stdin, input_mode) == 0 || GetConsoleMode(stdout, output_mode) == 0 { return false; }
    let size, valid = detail_console_size(stdout);
    if !valid { return false; }
    var bytes: u8[>..] = [];
    if !loon::ansi_begin(options.viewport, size, bytes) { return false; }
    if SetConsoleMode(stdin, (input_mode & ~(0x247 as u32)) | 0x88) == 0 { return false; }
    if SetConsoleMode(stdout, output_mode | 0x5) == 0 {
        SetConsoleMode(stdin, input_mode);
        return false;
    }
    flush_stdout();
    session.active = true;
    session.stdin = stdin;
    session.stdout = stdout;
    session.stdin_mode = input_mode;
    session.stdout_mode = output_mode;
    session.options = options;
    session.options.size = size;
    if options.viewport.mode == loon::ViewportMode.Inline {
        session.options.viewport.area.height = loon::viewport_area(options.viewport, size).height;
    }
    session.presentation = loon::Presentation { .. };
    session.surrogate = 0;
    if !detail_write(stdout, bytes) {
        close(session);
        return false;
    }
    return true;
}

fn open(session: Session&, options: loon::TerminalOptions = loon::TerminalOptions { .. }) -> bool {
    return open_handles(session, GetStdHandle(0xfffffff6), GetStdHandle(0xfffffff5), options);
}

fn close(session: Session&) -> bool {
    if !session.active { return true; }
    var bytes: u8[>..] = [];
    loon::ansi_end(session.options.viewport, session.options.size, bytes);
    let sent = detail_write(session.stdout, bytes);
    let input = SetConsoleMode(session.stdin, session.stdin_mode) != 0;
    let output = SetConsoleMode(session.stdout, session.stdout_mode) != 0;
    if input && output {
        session.active = false;
        session.presentation.known = false;
        session.surrogate = 0;
    }
    return sent && input && output;
}

fn area(session: const Session&) -> loon::Rect {
    return loon::viewport_area(session.options.viewport, session.options.size);
}

fn refresh_size(session: Session&) -> bool {
    if !session.active { return false; }
    let size, valid = detail_console_size(session.stdout);
    if !valid || size == session.options.size { return false; }
    session.options.size = size;
    session.presentation.known = false;
    return true;
}

fn detail_key(session: Session&, record: ConsoleRecord, out: u8[>..]&) {
    if record.down == 0 { return; }
    let unit = record.unit;
    if unit >= 0xd800 && unit <= 0xdbff {
        if session.surrogate != 0 { push_utf8(out, 0xfffd); }
        session.surrogate = unit;
        return;
    }
    var code = unit as i64;
    if session.surrogate != 0 {
        if unit >= 0xdc00 && unit <= 0xdfff {
            code = 0x10000 + (session.surrogate as i64 - 0xd800) * 1024 + (code - 0xdc00);
        } else { push_utf8(out, 0xfffd); }
        session.surrogate = 0;
    } else if unit >= 0xdc00 && unit <= 0xdfff { code = 0xfffd; }
    let repeat = clamp(record.repeat, 1, 256);
    if code != 0 {
        for i in repeat { push_utf8(out, code); }
        return;
    }
    let escape = match record.key {
        0x21 => "\x1b[5~", 0x22 => "\x1b[6~", 0x23 => "\x1b[F", 0x24 => "\x1b[H",
        0x25 => "\x1b[D", 0x26 => "\x1b[A", 0x27 => "\x1b[C", 0x28 => "\x1b[B",
        0x2d => "\x1b[2~", 0x2e => "\x1b[3~", _ => "",
    };
    if escape != "" { for i in repeat { out.append(escape); } }
}

fn input(session: Session&, out: u8[>..]&, timeout_ms: i32 = 100) -> loon::Input {
    out.clear();
    if !session.active { return loon::Input.Closed; }
    let limit = clock_ns() + (max(timeout_ms, 0) as i64) * 1000000;
    for i in 256 {
        let remain = max(0, limit - clock_ns());
        let wait = ((remain + 999999) / 1000000) as u32;
        let status = WaitForSingleObject(session.stdin, wait);
        if status == 258 { return loon::Input.Timeout; }
        if status != 0 { return loon::Input.Error; }
        var record = ConsoleRecord { .. };
        var read: u32 = 0;
        if ReadConsoleInputW(session.stdin, record, 1, read) == 0 { return loon::Input.Error; }
        if read == 0 { return loon::Input.Closed; }
        if record.kind == 4 && refresh_size(session) { return loon::Input.Resized; }
        if record.kind == 1 { detail_key(session, record, out); }
        if out.len > 0 { return loon::Input.Data; }
    }
    return loon::Input.Timeout;
}

fn show(session: Session&, display: loon::Frame&, frame: const loon::Frame&) -> bool {
    if !session.active { return false; }
    var bytes: u8[>..] = [];
    if !loon::stage_frame(session.presentation, display, frame, session.options, bytes) { return false; }
    if bytes.len == 0 { return true; }
    if !detail_write(session.stdout, bytes) {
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
