import loon from "nicodes/loon@main";
import loon.terminal.windows;
import std;

fn paint(count: const i32&, frame: loon::Frame&) {
    let area = loon::panel(frame, frame.area, " Counter ");
    loon::text(frame, area, area.x, area.y, str("Count: ", count));
    loon::text(frame, area, area.x, area.y + 1, "Space increment   Q quit");
}

fn update(count: i32&, _context: loon_terminal::EventLoop&,
          event: loon_terminal::Event, _payload: const u8[:]) -> loon_terminal::LoopAction {
    let key = match event { Key pressed => pressed.key, _ => { return loon_terminal::LoopAction.Wait; } };
    if key.action == loon_terminal::KeyAction.Release { return loon_terminal::LoopAction.Wait; }
    if key.code == loon_terminal::KeyCode.Escape || key.scalar == 'q' { return loon_terminal::LoopAction.Quit; }
    if key.scalar == ' ' {
        count += 1;
        return loon_terminal::LoopAction.Draw;
    }
    return loon_terminal::LoopAction.Wait;
}

fn main() {
    var count: i32 = 0;
    var context = loon_terminal::EventLoop { .. };
    let options = loon::TerminalOptions { profile: loon::detect_color_profile(), .. };
    assert(loon_terminal::run<loon_windows::Session>(options) { session =>
        loon_terminal::refresh_size(session);
        loon_terminal::run_loop(session, count, context, update, paint)
    });
}
