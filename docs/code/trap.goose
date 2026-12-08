import platform.loon;
import loon from "nicodes/loon@v0.2.0";
import loon.terminal;

fn main() {
    // Trap before starting threads or opening resources, release after everything is closed.
    // Trapping nests, so sessions opened in between keep your trap alive.
    assert(loon_terminal::interrupt_trap());
    let options = loon::TerminalOptions { size: loon::TerminalSize { 8, 2 }, .. };
    assert(loon_terminal::run<loon_test::Session>(options) { _session => true });
    print("after the session: interrupted=", loon_terminal::interrupted());

    // Raise one from application code, as a worker could when it hits a fatal error.
    loon_terminal::interrupt_request(loon_terminal::Interruption.Hangup);
    // Only the first interruption is recorded until it is cleared.
    loon_terminal::interrupt_request(loon_terminal::Interruption.Interrupt);
    print("recorded: ", loon_terminal::interruption());

    loon_terminal::interrupt_release();
    print("still readable after release: ", loon_terminal::interruption());
    loon_terminal::interrupt_clear();
    print("cleared: interrupted=", loon_terminal::interrupted());
}
