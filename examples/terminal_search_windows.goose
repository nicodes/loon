import loon from "..";
import loon.terminal.windows;
import .support.incident_search;

fn main() {
    let options = loon::TerminalOptions { input: loon::InputModes { mouse: loon::MouseMode.Buttons, .. }, .. };
    assert(loon_terminal::run<loon_windows::Session>(options, incident_search::app));
}
