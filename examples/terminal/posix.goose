import loon from "../..";
import loon.terminal.posix;
import loon.examples.support.demos;

fn main() {
    terminal_demos::run<loon_posix::Session>(loon::detect_color_profile());
}
