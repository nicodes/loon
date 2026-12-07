namespace loon_native;

import .ansi;
import .interrupt;
import .process;

struct Session {
    active:       bool                  = false,
    options:      loon::TerminalOptions = loon::TerminalOptions { .. },
    presentation: loon::Presentation    = loon::Presentation { .. },
}

struct ReadResult {
    input: loon::Input        = loon::Input.Timeout,
    size:  loon::TerminalSize = loon::TerminalSize { 0, 0 },
    count: i64                = 0,
}

extern fn backend_init(argc: i32, argv: u64) = "loon_backend_init";
extern fn backend_color(profile: loon::ColorProfile&) = "loon_backend_color";
extern fn backend_open(options: loon::TerminalOptions&) -> bool = "loon_backend_open";
extern fn backend_close(active: bool&) -> bool = "loon_backend_close";
extern fn backend_write(bytes: const u8[:]) -> bool = "loon_backend_write";
extern fn backend_input(bytes: u8[:], timeout_ms: i32, result: ReadResult&) = "loon_backend_input";
extern fn backend_resize(size: loon::TerminalSize&) -> bool = "loon_backend_resize";
extern fn backend_set_input(modes: loon::InputModes&) -> bool = "loon_backend_set_input";
extern fn backend_process(executable: const u8[:], packed: const u8[:], recovery: const u8[:]) -> i32 = "loon_backend_process";
extern fn backend_queries() -> bool = "loon_backend_queries";

var backend_initialized = false;

fn detail_init() {
    if !backend_initialized {
        backend_init(0, 0);
        backend_initialized = true;
    }
}

fn options() -> loon::TerminalOptions {
    detail_init();
    var options = loon::TerminalOptions { .. };
    backend_color(options.profile);
    return options;
}

fn open(session: Session&, options: loon::TerminalOptions) -> bool {
    if session.active { return false; }
    detail_init();
    session.options = options;
    if !backend_open(session.options) { return false; }
    session.presentation = loon::Presentation { .. };
    session.active = true;
    return true;
}

fn detail_trap(_session: const Session&) -> bool { return loon_terminal::interrupt_trap(); }
fn detail_untrap(_session: const Session&) { loon_terminal::interrupt_release(); }
fn detail_pending(_session: const Session&) -> i32 { return loon_terminal::native_pending(); }
fn detail_take(_session: const Session&) -> i32 { return loon_terminal::native_take(); }
fn detail_request(_session: const Session&, kind: i32) { loon_terminal::native_request(kind); }

fn close(session: Session&) -> bool {
    if !session.active { return true; }
    session.presentation.known = false;
    return backend_close(session.active);
}

fn detail_write(session: const Session&, bytes: const u8[:]) -> bool {
    return session.active && backend_write(bytes);
}

fn refresh_size(session: Session&) -> bool {
    if !session.active || !backend_resize(session.options.size) { return false; }
    session.presentation.known = false;
    return true;
}

fn input(session: Session&, out: u8[>..]&, timeout_ms: i32) -> loon::Input {
    out.clear();
    if !session.active { return loon::Input.Closed; }
    // A POSIX resize probe can leave up to 4096 bytes plus one read pending.
    var bytes: u8[8192];
    var result = ReadResult { .. };
    backend_input(bytes[..], timeout_ms, result);
    if result.input == loon::Input.Data { out.append(bytes[..result.count]); }
    if result.input == loon::Input.Resized {
        session.options.size = result.size;
        session.presentation.known = false;
    }
    return result.input;
}

fn set_input(session: Session&, modes: loon::InputModes) -> bool {
    if !session.active || !backend_set_input(modes) { return false; }
    session.options.input = modes;
    return true;
}

fn detail_process(_session: const Session&, executable: const u8[:], packed: const u8[:], recovery: const u8[:]) -> i32 {
    detail_init();
    return backend_process(executable, packed, recovery);
}

fn detail_queries(_session: const Session&) -> bool {
    detail_init();
    return backend_queries();
}

// Run a program with this process's terminal and wait for it, without a session (see `run_process` for
// shelling out of a running one). `executable` is looked up on the path. With `recover`, a child that
// fails and leaves the terminal's modes changed is cleaned up. Returns the exit status, 128 plus the
// signal on POSIX, or 127 if it did not start.
fn run_attached(executable: const u8[:], args: const u8[:][:] = [], recover: bool = false) -> i32 {
    var path:   u8[>..] = [];
    var packed: u8[>..] = [];
    if !loon_terminal::detail_pack(executable, args, path, packed) { return 127; }
    var recovery: u8[>..] = [];
    if recover { loon_terminal::detail_recovery(recovery); }
    detail_init();
    return backend_process(path, packed, recovery);
}
