import platform.loon;
import loon from "nicodes/loon@v0.3.0";
import loon.terminal;

struct Seen { ticks: i32 = 0, reported: loon_terminal::Interruption = loon_terminal::Interruption.None }

fn update(seen: Seen&, _context: loon_terminal::EventLoop&, event: loon_terminal::Event,
          _payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Interrupt interrupt => {
            // Report mode: the application decides. Clean up here, then stop.
            seen.reported = interrupt.kind;
            return loon_terminal::LoopAction.Quit;
        },
        Tick _ => {
            seen.ticks++;
            // A worker or your own code can raise an interruption as if the system had.
            if seen.ticks == 3 { loon_terminal::interrupt_request(loon_terminal::Interruption.Terminate); }
            return loon_terminal::LoopAction.Wait;
        },
        _ => { return loon_terminal::LoopAction.Wait; },
    }
}

fn paint(_seen: const Seen&, frame: loon::Frame&) { loon::text(frame, frame.area, 0, 0, "running"); }

fn main() {
    var seen = Seen { .. };
    var context = loon_terminal::EventLoop { .. };
    loon_terminal::set_timer(context, 1, 5, true);
    let options = loon::TerminalOptions {
        size:       loon::TerminalSize { 10, 2 },
        interrupts: loon::InterruptMode.Report,
        .. };
    assert(loon_terminal::run<loon_test::Session>(options) { session =>
        loon_terminal::run_loop(session, seen, context, update, paint)
    });
    print("ticks=", seen.ticks, " reported=", seen.reported);
    // The first interruption stays readable after the session closed, until you clear it.
    print("interrupted=", loon_terminal::interrupted(), " kind=", loon_terminal::interruption());
    loon_terminal::interrupt_clear();
    print("after clear: interrupted=", loon_terminal::interrupted());
}
