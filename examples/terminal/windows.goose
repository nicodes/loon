import loon from "../..";
import loon.terminal.windows;
import loon.examples.support.chooser;

fn main() {
    example_chooser::run<loon_windows::Session>(loon::ColorProfile.TrueColor);
}
