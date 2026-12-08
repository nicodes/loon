import platform;
import loon from "nicodes/loon@v0.1.0";

fn main() {
    var display = loon::Frame { .. };
    var frame = loon::Frame { .. };
    let options = loon::TerminalOptions { size: loon::TerminalSize { 12, 2 }, .. };

    // Replace loon_test::Session with the native session (loon_terminal::run { ... }) to run real programs.
    assert(loon_terminal::run<loon_test::Session>(options) { session =>
        assert(loon_terminal::draw(session, display, frame) { view => loon::text(view, view.area, 0, 0, "menu"); });

        // The test session pretends the program exits with status 7.
        session.process_status = 7;
        let status = loon_terminal::run_process(session, "editor", ["--wait", "notes.txt"]);
        print("exit status ", status, ", session active again: ", session.active);

        // The next draw repaints everything instead of sending a diff.
        print("display known after the program: ", session.presentation.known);

        // An argument holding a NUL byte never reaches a program.
        print("bad argument: ", loon_terminal::run_process(session, "editor", ["a\0b"]));
        true
    });
}
