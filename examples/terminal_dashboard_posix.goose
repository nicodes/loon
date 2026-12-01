import loon from "..";
import loon.terminal.posix;
import .support.operations_dashboard;

fn main() {
    let options = loon::TerminalOptions { profile: loon::detect_color_profile(), input: loon::InputModes { mouse: loon::MouseMode.Buttons, .. }, .. };
    assert(loon_terminal::run<loon_posix::Session>(options, operations_dashboard::app));
}
