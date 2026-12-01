import loon from "../..";
import loon.terminal.posix;
import loon.examples.support.chooser;

fn main() {
    example_chooser::run<loon_posix::Session>(loon::detect_color_profile());
}
