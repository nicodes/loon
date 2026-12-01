import loon from "..";
import loon.terminal.windows;
import .support.operations_dashboard;

fn main() {
    let options = loon::TerminalOptions { input: loon::InputModes { mouse: loon::MouseMode.Buttons, .. }, .. };
    assert(loon_terminal::run<loon_windows::Session>(options, operations_dashboard::app));
}
