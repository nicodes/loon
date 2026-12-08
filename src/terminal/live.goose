namespace loon_terminal;

import .interrupt;
import .process;
import .session;

// The live terminal API. It names the backend module that the application's generated
// `platform/loon.goose` imports, so only programs that import `loon.terminal` need that file.
// Everything else in Loon (frames, widgets, `loon_test::Session`, the generic session functions) works
// without it.

// The terminal backend for this operating system comes from the application's generated
// `platform/loon.goose` (see the README): it defines `loon_backend::Session` and the system calls behind it.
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

fn native_trap() -> i32 { return loon_backend::interrupt_trap(); }
fn native_release() { loon_backend::interrupt_release(); }
fn native_pending() -> i32 { return loon_backend::interrupt_pending(); }
fn native_take() -> i32 { return loon_backend::interrupt_take(); }
fn native_clear() { loon_backend::interrupt_clear(); }
fn native_request(kind: i32) { loon_backend::interrupt_request(kind); }

// Start trapping interruptions for the whole process. Calls nest, so an application can trap before it
// creates its own resources (an audio mixer, a log file, worker threads) and release after the session
// and those resources are gone; sessions trap again on their own and release their share on close.
// Only the first call does anything. False means the system refused.
//
// On POSIX the trap blocks SIGINT, SIGTERM and SIGHUP for the calling thread and the application finds
// them by polling (`interrupted`, `interruption` and the event loop do), so no signal handler is needed.
// Call it on the main thread before starting any other thread: threads inherit the block from their
// creator, and a thread started earlier would take the default action and end the process. Keep every
// call of this API on the thread that first used Loon. The keyboard's Ctrl+C is reported as the same
// interruption while a session runs (see `loon::InterruptMode`).
fn interrupt_trap() -> bool { return native_trap() == 1; }

// Undo one `interrupt_trap`. The last release restores the signal mask the process had before.
fn interrupt_release() { native_release(); }

// The first interruption since trapping began, or None. It stays set until `interrupt_clear` or the
// next first trap, and remains readable after the last release. Once it is set, a second interruption
// before `interrupt_clear` takes the default action (POSIX) or reaches the application as a key (Ctrl+C).
fn interruption() -> Interruption { return kind_of(native_pending()); }
fn interrupted() -> bool { return native_pending() != 0; }

fn interrupt_clear() { native_clear(); }

// Record an interruption as if the system had delivered it, for example to shut down from a worker.
fn interrupt_request(kind: Interruption) {
    native_request(match kind { Interrupt => 1, Terminate => 2, Hangup => 3, Break => 4, None => 0 });
}

// Tell Loon that another library, such as the Aukio async runtime, owns the process's signals and the wait for
// input. Loon then never changes the signal mask and consumes no signal (POSIX), so the two cannot take each
// other's signals; the application reports an interruption it received with `interrupt_request`, reads input with a
// zero timeout after the other library reported the terminal readable, and calls `refresh_size` after it reported a
// resize. `original_mask` is the signal mask the process had before the other library blocked anything (128 bytes
// of the C library's `sigset_t`, such as `aukio::original_signal_mask().bytes`): `run_process` and `run_attached`
// start children with it, so a child never inherits a signal the other library blocked while it waited. Call it once,
// before the first `interrupt_trap` or session. It changes nothing on Windows.
fn external_signals(original_mask: const u8[:]) { loon_backend::external_signals(original_mask); }

// Take the signals back, as in a program with no other library for them (the default).
fn own_signals() { loon_backend::own_signals(); }
