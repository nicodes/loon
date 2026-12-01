import loon from "../..";
import loon.terminal.posix;
import .native;

fn main() {
    native_examples::run<loon_posix::Session>(loon::detect_color_profile());
}
