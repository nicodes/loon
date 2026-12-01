import loon from "..";
import loon.posix;
import loon.terminal;
import .support.terminal_app;
import os;
import std;

fn main() {
    var options = loon::TerminalOptions { .. };
    if arg_count() == 3 {
        let values = args();
        let width, w = parse_int(values[1]);
        let height, h = parse_int(values[2]);
        if !w || !h || width < 1 || height < 1 || width > 4096 || height > 4096 {
            write_stderr("Expected a terminal width and height in cells.\n");
            exit(1);
        }
        options.size = loon::TerminalSize { width as i32, height as i32 };
    }
    if !loon_terminal::run<loon_posix::Session>(options, loon_example_terminal::app) {
        write_stderr("Loon could not complete its POSIX terminal session.\n");
        exit(1);
    }
}
