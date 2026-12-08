// Another library can own the process's signals: with `external_signals` Loon never changes the signal mask, never
// consumes a pending signal, reports an interruption only when the application requests it, and starts children with
// the mask the owner names. Without it, Loon traps, polls and restores the mask it found.
import platform.loon;
import loon from "..";
import loon.terminal;
import os;
import std;

extern "loon_posix" {
    fn sigprocmask_set(how: i32, set: u8[128]&, previous: u8[128]&) -> i32 = "sigprocmask";
    fn sigprocmask_get(how: i32, set: u64, previous: u8[128]&) -> i32 = "sigprocmask";
    fn sigpending(set: u8[128]&) -> i32;
    fn sigwait(set: u8[128]&, signal: i32&) -> i32;
    fn getpid() -> i32;
    fn kill(id: i32, signal: i32) -> i32;
}

// The signal mask as the first 8 bytes of a sigset_t, for the signals below 33 (bit signo - 1).
fn mask_now() -> u64 {
    var bytes: u8[128] = [0; 128];
    assert(sigprocmask_get(0, 0, bytes) == 0);
    return bytes_to_word(bytes);
}

fn bytes_to_word(bytes: u8[128]&) -> u64 {
    var word: u64 = 0;
    for i in 4 { word = word | ((bytes[i] as u64) << ((i * 8) as u64)); }
    return word;
}

fn pending_now() -> u64 {
    var bytes: u8[128] = [0; 128];
    assert(sigpending(bytes) == 0);
    return bytes_to_word(bytes);
}

let SIGINT_BIT: u64 = 2;

fn main() {
    // The application's own signals: SIGINT blocked from the start.
    var blocked: u8[128] = [0; 128];
    blocked[0] = 2;
    var previous: u8[128] = [0; 128];
    assert(sigprocmask_set(loon_backend::detail_how(2), blocked, previous) == 0);
    assert(mask_now() == SIGINT_BIT);

    // Another library owns the signals, and the mask the process had before it was empty.
    let original: u8[128] = [0; 128];
    loon_terminal::external_signals(original[..]);
    assert(loon_terminal::interrupt_trap());
    assert(mask_now() == SIGINT_BIT);
    assert(kill(getpid(), 2) == 0);
    // Loon neither sees nor consumes the pending signal; only an application request is an interruption.
    assert(!loon_terminal::interrupted());
    assert(!loon_terminal::interrupted());
    assert(pending_now() == SIGINT_BIT);
    loon_terminal::interrupt_request(loon_terminal::Interruption.Terminate);
    assert(loon_terminal::interruption() == loon_terminal::Interruption.Terminate);
    loon_terminal::interrupt_clear();
    assert(!loon_terminal::interrupted());
    assert(mask_now() == SIGINT_BIT);
    assert(pending_now() == SIGINT_BIT);
    // A child starts with the owner's original mask: SIGINT is unblocked there, so the child's own SIGINT ends it.
    assert(loon_terminal::run_attached("/bin/sh", ["-c", "kill -INT $$; exit 3"]) == 130);
    assert(mask_now() == SIGINT_BIT);
    loon_terminal::interrupt_release();
    assert(mask_now() == SIGINT_BIT);

    // Consume the signal that is still pending, so Loon's own polling does not find it.
    var one: u8[128] = [0; 128];
    one[0] = 2;
    var signal: i32 = 0;
    assert(sigwait(one, signal) == 0);
    assert(signal == 2);

    // Loon owns the signals again: it traps, and children start with the mask Loon found (SIGINT blocked).
    loon_terminal::own_signals();
    assert(loon_terminal::interrupt_trap());
    // Loon blocks SIGHUP (1), SIGINT (2) and SIGTERM (15) while it traps.
    assert(mask_now() == (1 | 2 | 16384));
    loon_terminal::interrupt_release();
    assert(mask_now() == SIGINT_BIT);
    assert(loon_terminal::run_attached("/bin/sh", ["-c", "kill -INT $$; exit 3"]) == 3);

    print("external signal ownership ok");
}
