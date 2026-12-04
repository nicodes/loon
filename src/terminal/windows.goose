namespace loon_windows;

import std;
import os;
import .ansi;
import .session;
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
    active:        bool                  = false,
    stdin:         u64                   = 0,
    stdout:        u64                   = 0,
    stdin_mode:    u32                   = 0,
    stdout_mode:   u32                   = 0,
    options:       loon::TerminalOptions = loon::TerminalOptions { .. },
    presentation:  loon::Presentation    = loon::Presentation { .. },
    surrogate:     u16                   = 0,
    mouse_buttons: u32                   = 0,
}

fn detail_console_size(console: u64) -> loon::TerminalSize, bool {
    var info = ConsoleInfo { .. };
    if GetConsoleScreenBufferInfo(console, info) == 0 { return loon::TerminalSize { 0, 0 }, false; }
    let size = loon::TerminalSize { (info.window.right as i32) - info.window.left + 1,
                                    (info.window.bottom as i32) - info.window.top + 1 };
    return size, loon::valid_terminal_size(size);
}

fn detail_write(session: const Session&, bytes: const u8[:]) -> bool {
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
        if WriteConsoleW(session.stdout, text[at], size as u32, written, 0) == 0 || written == 0 { return false; }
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
    var mode = (input_mode & ~(0x257 as u32)) | 0x88;
    if options.input.mouse != loon::MouseMode.Off { mode |= 0x10; }
    if SetConsoleMode(stdin, mode) == 0 { return false; }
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
    session.mouse_buttons = 0;
    if !detail_write(session, bytes) {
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
    let sent = detail_write(session, bytes);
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
    return loon_terminal::area(session);
}

fn refresh_size(session: Session&) -> bool {
    if !session.active { return false; }
    let size, valid = detail_console_size(session.stdout);
    if !valid || size == session.options.size { return false; }
    session.options.size = size;
    session.presentation.known = false;
    return true;
}

fn detail_modifiers(controls: u32) -> i32 {
    return (if (controls & 16) != 0 { 1 } else { 0 }) | (if (controls & 3) != 0 { 2 } else { 0 })
           | (if (controls & 12) != 0 { 4 } else { 0 });
}

fn detail_extended_key(record: ConsoleRecord, parameter: i64, final: u8, out: u8[>..]&) {
    let repeat = clamp(record.repeat, 1, 256);
    for i in repeat {
        out.append("\x1b[");
        loon::detail_number(out, parameter);
        out.push(';');
        loon::detail_number(out, detail_modifiers(record.controls) + 1);
        if record.down == 0 { out.append(":3"); }
        else if i > 0 { out.append(":2"); }
        out.push(final);
    }
}

fn detail_extended_navigation(record: ConsoleRecord, out: u8[>..]&) {
    let direct: u8 = match record.key {
        0x23 => 'F', 0x24 => 'H', 0x25 => 'D', 0x26 => 'A', 0x27 => 'C', 0x28 => 'B',
        0x70 => 'P', 0x71 => 'Q', 0x72 => 'R', 0x73 => 'S', _ => 0,
    };
    if direct != 0 { detail_extended_key(record, 1, direct, out); return; }
    let parameter = match record.key {
        0x21 => 5, 0x22 => 6, 0x2d => 2, 0x2e => 3,
        0x74 => 15, 0x75 => 17, 0x76 => 18, 0x77 => 19,
        0x78 => 20, 0x79 => 21, 0x7a => 23, 0x7b => 24, _ => 0,
    };
    if parameter != 0 { detail_extended_key(record, parameter, '~', out); }
}

fn detail_key(session: Session&, record: ConsoleRecord, out: u8[>..]&) {
    // Console key-up records always exist, so all_keys means the same as extended_keys here.
    let extended = session.options.input.extended_keys || session.options.input.all_keys;
    if record.down == 0 && !extended { return; }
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
        if extended {
            let modifiers = detail_modifiers(record.controls);
            if (modifiers & 4) != 0 && code >= 1 && code <= 26 && code != 8 && code != 9 && code != 13 {
                code += 'a' - 1;
            }
            detail_extended_key(record, code, 'u', out);
            return;
        }
        for i in repeat { push_utf8(out, code); }
        return;
    }
    if extended { detail_extended_navigation(record, out); return; }
    let escape = match record.key {
        0x21 => "\x1b[5~", 0x22 => "\x1b[6~", 0x23 => "\x1b[F", 0x24 => "\x1b[H",
        0x25 => "\x1b[D", 0x26 => "\x1b[A", 0x27 => "\x1b[C", 0x28 => "\x1b[B",
        0x2d => "\x1b[2~", 0x2e => "\x1b[3~", _ => "",
    };
    if escape != "" { for i in repeat { out.append(escape); } }
}

fn detail_mouse_report(out: u8[>..]&, flags: i32, x: i32, y: i32, released: bool = false) {
    out.append("\x1b[<");
    loon::detail_number(out, flags);
    out.push(';');
    loon::detail_number(out, x);
    out.push(';');
    loon::detail_number(out, y);
    out.push(if released { 'm' } else { 'M' });
}

fn detail_mouse(session: Session&, record: ConsoleRecord, out: u8[>..]&) {
    let mode = session.options.input.mouse;
    if mode == loon::MouseMode.Off { return; }
    // The mouse record shares the INPUT_RECORD union with the key record.
    let buttons = (record.repeat as u32) & 7;
    let previous = session.mouse_buttons;
    session.mouse_buttons = buttons;
    var info = ConsoleInfo { .. };
    if GetConsoleScreenBufferInfo(session.stdout, info) == 0 { return; }
    let x = (record.down & 0x7fff) - info.window.left + 1;
    let y = (record.down >> 16) - info.window.top + 1;
    if x < 1 || y < 1 { return; }
    let modifiers = detail_modifiers(record.scan) << 2;
    let masks: u32[3] = [1, 4, 2];
    if record.controls == 4 || record.controls == 8 {
        let negative = (record.key & 0x8000) != 0;
        let wheel: i32 = if record.controls == 4 { if negative { 65 } else { 64 } }
                    else { if negative { 66 } else { 67 } };
        detail_mouse_report(out, wheel | modifiers, x, y);
    } else if record.controls == 1 {
        if mode == loon::MouseMode.Motion || (mode == loon::MouseMode.Drag && buttons != 0) {
            var button = 3;
            for i in masks.len { if (buttons & masks[i]) != 0 { button = i; break; } }
            detail_mouse_report(out, (button as i32) | 32 | modifiers, x, y);
        }
    } else {
        for i in masks.len {
            let mask = masks[i];
            if ((previous ^ buttons) & mask) != 0 {
                detail_mouse_report(out, (i as i32) | modifiers, x, y, (buttons & mask) == 0);
            }
        }
    }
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
        if record.kind == 2 { detail_mouse(session, record, out); }
        if record.kind == 16 && session.options.input.focus { out.append(if record.down != 0 { "\x1b[I" } else { "\x1b[O" }); }
        if out.len > 0 { return loon::Input.Data; }
    }
    return loon::Input.Timeout;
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
