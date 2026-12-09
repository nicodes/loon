import platform.loon;
import loon from "nicodes/loon@v0.3.1";
import loon.terminal;
import std;

const TICK_TIMER = 1;

struct Game { keys: loon_terminal::KeyTracker&, x: i32 = 4, y: i32 = 2, exact: bool = false }

fn paint(game: const Game&, frame: loon::Frame&) {
    let area = loon::panel(frame, frame.area, " Held keys ");
    loon::text(frame, area, game.x, game.y, "@", loon::Style { bold: true, .. });
    let how = if game.exact { "real key releases" } else { "releases inferred from repeats" };
    loon::text(frame, area, 0, area.height - 1, str("WASD or arrows move, q quits. ", how));
}

fn update(game: Game&, context: loon_terminal::EventLoop&, event: loon_terminal::Event,
          _payload: const u8[:]) -> loon_terminal::LoopAction {
    loon_terminal::tracker_event(game.keys, event);
    match event {
        Tick _ => {
            loon_terminal::tracker_tick(game.keys);
            // Move once per tick while a key is held, however the terminal reports it.
            if loon_terminal::key_down(game.keys, loon_terminal::char_id('a'))
               || loon_terminal::key_down(game.keys, loon_terminal::key_id(loon_terminal::KeyCode.Left)) { game.x--; }
            if loon_terminal::key_down(game.keys, loon_terminal::char_id('d'))
               || loon_terminal::key_down(game.keys, loon_terminal::key_id(loon_terminal::KeyCode.Right)) { game.x++; }
            if loon_terminal::key_down(game.keys, loon_terminal::char_id('w'))
               || loon_terminal::key_down(game.keys, loon_terminal::key_id(loon_terminal::KeyCode.Up)) { game.y--; }
            if loon_terminal::key_down(game.keys, loon_terminal::char_id('s'))
               || loon_terminal::key_down(game.keys, loon_terminal::key_id(loon_terminal::KeyCode.Down)) { game.y++; }
            game.x = clamp(game.x, 0, 30);
            game.y = clamp(game.y, 0, 5);
            game.exact = loon_terminal::tracker_real_releases(game.keys);
            let quit = loon_terminal::key_pressed(game.keys, loon_terminal::char_id('q'));
            loon_terminal::tracker_end_frame(game.keys);
            return if quit { loon_terminal::LoopAction.Quit } else { loon_terminal::LoopAction.Draw };
        },
        _ => { return loon_terminal::LoopAction.Wait; },
    }
}

fn main() {
    var keys = loon_terminal::KeyTracker { .. };
    var game = Game { keys, .. };
    var context = loon_terminal::EventLoop { .. };
    loon_terminal::set_timer(context, TICK_TIMER, 50, true);

    var options = loon_terminal::options();
    options.input = loon::InputModes { all_keys: true, .. };
    assert(loon_terminal::run(options) { session =>
        // Ask the terminal what it reports so held keys are exact from the first press.
        var decoder = loon_terminal::EventDecoder { .. };
        let caps = loon_terminal::probe_capabilities(session, decoder);
        loon_terminal::tracker_configure(keys, caps, options.input);
        var display = loon::Frame { .. };
        loon_terminal::run_loop(session, game, context, decoder, display, update, paint)
    });
}
