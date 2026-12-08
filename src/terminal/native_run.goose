namespace loon_terminal;

import .session;

// The terminal backend for this operating system comes from the application's generated `platform.goose`
// (see the README): it defines `loon_backend::Session` and the system calls behind it.
fn options() -> loon::TerminalOptions { return loon_backend::options(); }

fn run<Use: fn(loon_backend::Session&) -> bool>(options: loon::TerminalOptions = loon_backend::options()) -> bool {
    return run<loon_backend::Session>(options, Use);
}

// Run a program with this process's terminal and wait for it, without a session (see `run_process` for
// shelling out of a running one). `executable` is looked up on the path. With `recover`, a child that
// fails and leaves the terminal's modes changed is cleaned up. Returns the exit status, 128 plus the
// signal on POSIX, or 127 if it did not start.
fn run_attached(executable: const u8[:], args: const u8[:][:] = [], recover: bool = false) -> i32 {
    var path:   u8[>..] = [];
    var packed: u8[>..] = [];
    if !detail_pack(executable, args, path, packed) { return 127; }
    var recovery: u8[>..] = [];
    if recover { detail_recovery(recovery); }
    return loon_backend::process(path, packed, recovery);
}
