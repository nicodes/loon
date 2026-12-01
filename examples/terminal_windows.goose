import loon from "..";
import loon.windows;
import loon.terminal;
import .support.terminal_app;
import os;

fn main() {
    if !loon_terminal::run<loon_windows::Session>(loon::TerminalOptions { .. }, loon_example_terminal::app) {
        write_stderr("Loon could not complete its Windows console session.\n");
        exit(1);
    }
}
