import loon from "../..";
import loon.terminal.windows;
import .native;

fn main() {
    native_examples::run<loon_windows::Session>(loon::ColorProfile.TrueColor);
}
