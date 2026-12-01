import loon from "..";
import loon.terminal.posix;
import .support.incident_search;

fn main() {
    let options = loon::TerminalOptions { profile: loon::detect_color_profile(),
        input: loon::InputModes { mouse: loon::MouseMode.Buttons, paste: true, .. }, .. };
    assert(loon_terminal::run<loon_posix::Session>(options, incident_search::app));
}
