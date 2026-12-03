namespace loon_terminal;

import .native;
import .session;

fn options() -> loon::TerminalOptions { return loon_native::options(); }

fn run<Use: fn(loon_native::Session&) -> bool>(options: loon::TerminalOptions = loon_native::options()) -> bool {
    return run<loon_native::Session>(options, Use);
}
