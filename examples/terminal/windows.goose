import loon from "../..";
import loon.terminal.windows;
import loon.examples.support.demos;

fn main() {
    terminal_demos::run<loon_windows::Session>(loon::ColorProfile.TrueColor);
}
