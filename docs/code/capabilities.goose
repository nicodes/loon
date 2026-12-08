import platform;
import loon from "nicodes/loon@v0.1.0";

fn show(label: const u8[:], caps: loon_terminal::TerminalCapabilities) {
    print(label, ": name=", caps.name[..], " keyboard=", caps.keyboard, " multiplexer=", caps.multiplexer, " probed=", caps.probed);
}

fn main() {
    // Environment guesses: TERM_PROGRAM, TERM, WT_SESSION, VTE_VERSION, KITTY_WINDOW_ID, TMUX.
    show("kitty   ", loon_terminal::capabilities_for("", "xterm-kitty", "", "", "1"));
    show("wezterm ", loon_terminal::capabilities_for("WezTerm", "xterm-256color", "", "", ""));
    show("windows ", loon_terminal::capabilities_for("", "", "guid", "", ""));
    show("in tmux ", loon_terminal::capabilities_for("WezTerm", "tmux-256color", "", "", "", "/tmp/tmux-1/default,1,0"));

    // Probing asks the terminal. This test session plays a terminal that answers all three queries.
    var decoder = loon_terminal::EventDecoder { .. };
    let options = loon::TerminalOptions { size: loon::TerminalSize { 10, 2 }, .. };
    assert(loon_terminal::run<loon_test::Session>(options) { session =>
        assert(loon_test::send(session, "\x1b[?27u\x1bP>|ghostty 1.0.1\x1b\\x1b[?62;22c"));
        show("probed  ", loon_terminal::probe_capabilities(session, decoder, 500));
        true
    });
}
