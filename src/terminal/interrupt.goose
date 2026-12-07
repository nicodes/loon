namespace loon_terminal;

import .events;

extern fn native_trap() -> i32 = "loon_interrupt_trap";
extern fn native_release() = "loon_interrupt_release";
extern fn native_pending() -> i32 = "loon_interrupt_pending";
extern fn native_take() -> i32 = "loon_interrupt_take";
extern fn native_clear() = "loon_interrupt_clear";
extern fn native_request(kind: i32) = "loon_interrupt_request";
extern fn native_depth() -> i32 = "loon_interrupt_depth";

fn kind_of(value: i32) -> Interruption {
    return match value { 1 => Interruption.Interrupt, 2 => Interruption.Terminate, 3 => Interruption.Hangup,
                         4 => Interruption.Break, _ => Interruption.None };
}

// Start trapping interruptions for the whole process. Calls nest, so an application can trap before it
// creates its own resources (an audio mixer, a log file, worker threads) and release after the session
// and those resources are gone; sessions trap again on their own and release their share on close.
// Only the first call installs the handlers. False means the system refused them.
fn interrupt_trap() -> bool { return native_trap() == 1; }

// Undo one `interrupt_trap`. The last release restores the previous handlers. On Windows a console
// close event is held until the last release (or about four seconds), so cleanup finishes first.
fn interrupt_release() { native_release(); }

// The first interruption since trapping began, or None. It stays set until `interrupt_clear` or the
// next first trap, and remains readable after the last release.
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
