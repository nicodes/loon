namespace loon_terminal;

import .events;

extern fn backend_init(argc: i32, argv: u64) = "loon_backend_init";
extern fn backend_trap() -> i32 = "loon_interrupt_trap";
extern fn backend_release() = "loon_interrupt_release";
extern fn backend_pending() -> i32 = "loon_interrupt_pending";
extern fn backend_take() -> i32 = "loon_interrupt_take";
extern fn backend_clear() = "loon_interrupt_clear";
extern fn backend_request(kind: i32) = "loon_interrupt_request";

var backend_ready = false;

// The state lives in the native backend, which must be started before it is called.
fn detail_ready() {
    if !backend_ready {
        backend_init(0, 0);
        backend_ready = true;
    }
}

fn native_trap() -> i32 { detail_ready(); return backend_trap(); }
fn native_release() { detail_ready(); backend_release(); }
fn native_pending() -> i32 { detail_ready(); return backend_pending(); }
fn native_take() -> i32 { detail_ready(); return backend_take(); }
fn native_clear() { detail_ready(); backend_clear(); }
fn native_request(kind: i32) { detail_ready(); backend_request(kind); }

fn kind_of(value: i32) -> Interruption {
    return match value { 1 => Interruption.Interrupt, 2 => Interruption.Terminate, 3 => Interruption.Hangup,
                         4 => Interruption.Break, _ => Interruption.None };
}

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

// Used by sessions: whether this session should trap, and the matching release.
fn detail_enter(mode: loon::InterruptMode) -> bool { return mode != loon::InterruptMode.Off && native_trap() == 1; }
fn detail_leave(trapped: bool) { if trapped { native_release(); } }
