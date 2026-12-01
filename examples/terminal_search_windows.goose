import loon from "..";
import loon.terminal;
import loon.windows;
import .support.incident_search;

fn main() {
    assert(loon_terminal::run<loon_windows::Session>(loon::TerminalOptions { .. }, incident_search::app));
}
