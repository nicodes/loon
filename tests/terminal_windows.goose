import platform.loon;
import loon from "..";
import loon.terminal;
import os;
import std;

extern "kernel32.dll" {
    fn AllocConsole() -> i32;
    fn CreateFileW(name: const u16&, access: u32, sharing: u32, security: u64,
                   disposition: u32, attributes: u32, template: u64) -> u64;
    fn CloseHandle(handle: u64) -> i32;
    fn SetStdHandle(kind: u32, handle: u64) -> i32;
    fn FlushConsoleInputBuffer(console: u64) -> i32;
    fn WriteConsoleInputW(console: u64, record: const loon_backend::ConsoleRecord&, count: u32, written: u32&) -> i32;
    fn ReadConsoleOutputCharacterW(console: u64, text: u16&, size: u32, origin: loon_backend::ConsolePoint, read: u32&) -> i32;
    fn SetConsoleWindowInfo(console: u64, absolute: i32, window: const loon_backend::ConsoleRect&) -> i32;
}

fn handle(path: const u16[:]) -> u64 { CreateFileW(path[0], 0xc0000000, 3, 0, 3, 0, 0) }

fn send_key(stdin: u64, code: u16) {
    let record = loon_backend::ConsoleRecord { kind: 1, down: 1, repeat: 1, unit: code, .. };
    send_record(stdin, record);
}

fn send_record(stdin: u64, record: loon_backend::ConsoleRecord) {
    var written: u32 = 0;
    assert(WriteConsoleInputW(stdin, record, 1, written) != 0 && written == 1);
}

fn main() {
    let conin:   u16[7] = ['C', 'O', 'N', 'I', 'N', '$', 0];
    let conout:  u16[8] = ['C', 'O', 'N', 'O', 'U', 'T', '$', 0];
    let invalid: u64    = 0xffffffffffffffff;
    var stdin = handle(conin);
    if stdin == invalid {
        assert(AllocConsole() != 0);
        stdin = handle(conin);
    }
    assert(stdin != invalid);
    defer { CloseHandle(stdin); }
    let stdout = handle(conout);
    assert(stdout != invalid);
    defer { CloseHandle(stdout); }
    var original_in:  u32 = 0;
    var original_out: u32 = 0;
    assert(loon_backend::GetConsoleMode(stdin, original_in) != 0);
    assert(loon_backend::GetConsoleMode(stdout, original_out) != 0);
    var session = loon_backend::Session { .. };
    let options = loon::TerminalOptions { viewport: loon::fixed_viewport(loon::Rect { 0, 0, 8, 2 }), .. };
    assert(loon_backend::open_handles(session, stdin, stdout, options));
    defer { loon_backend::close(session); }
    assert(loon_terminal::area(session) == loon::Rect { 0, 0, 8, 2 });
    assert(FlushConsoleInputBuffer(stdin) != 0);
    var keys: u8[>..] = [];
    assert(loon_terminal::input(session, keys, 0) == loon::Input.Timeout);
    send_key(stdin, 'q');
    assert(loon_terminal::input(session, keys, 500) == loon::Input.Data && keys == "q");
    send_key(stdin, 0xd83d);
    send_key(stdin, 0xde03);
    assert(loon_terminal::input(session, keys, 500) == loon::Input.Data && keys == "😃");
    // Without extended keys, a key that is not plain text still arrives whole: Ctrl+Enter, and Shift+Tab.
    var plain = loon_terminal::EventDecoder { .. };
    send_record(stdin, loon_backend::ConsoleRecord { kind: 1, down: 1, repeat: 1, key: 0x0d, unit: 10, controls: 8, .. });
    let plain_ctrl_enter: loon_terminal::Event = loon_terminal::Event.Key {
        loon_terminal::Key { code: loon_terminal::KeyCode.Enter, modifiers: loon_terminal::Modifiers { control: true, .. }, .. },
    };
    assert(loon_terminal::read_event(session, plain, keys, 500) == plain_ctrl_enter);
    send_record(stdin, loon_backend::ConsoleRecord { kind: 1, down: 1, repeat: 1, key: 0x09, unit: 9, controls: 16, .. });
    let back_tab: loon_terminal::Event = loon_terminal::Event.Key {
        loon_terminal::Key { code: loon_terminal::KeyCode.Tab, modifiers: loon_terminal::Modifiers { shift: true, .. }, .. },
    };
    assert(loon_terminal::read_event(session, plain, keys, 500) == back_tab);
    var frame = loon::Frame { .. };
    var display = loon::Frame { .. };
    assert(loon_terminal::draw(session, display, frame) { view =>
        loon::text(view, view.area, 0, 0, "L界");
    });
    assert(loon_terminal::show(session, display, frame));
    var info = loon_backend::ConsoleInfo { .. };
    assert(loon_backend::GetConsoleScreenBufferInfo(stdout, info) != 0);
    var rendered: u16[6] = [0; 6];
    var count:    u32    = 0;
    let at = loon_backend::ConsolePoint { info.window.left, info.window.top };
    let success = ReadConsoleOutputCharacterW(stdout, rendered[0], 6, at, count);
    let found = success != 0 && count >= 2 && rendered[0] == 'L' && rendered[1] == 0x754c;
    if !found { write_stderr(str("console output ", rendered, " cells read ", count, " position ", info.window, "\n")); }
    assert(found);
    var smaller = info.window;
    smaller.right -= 1;
    assert(SetConsoleWindowInfo(stdout, 1, smaller) != 0);
    assert(loon_terminal::refresh_size(session));
    assert(session.options.size.width == info.window.right - info.window.left);
    assert(SetConsoleWindowInfo(stdout, 1, info.window) != 0);
    assert(loon_terminal::close(session));
    var input:  u32 = 0;
    var output: u32 = 0;
    assert(loon_backend::GetConsoleMode(stdin, input) != 0 && input == original_in);
    assert(loon_backend::GetConsoleMode(stdout, output) != 0 && output == original_out);

    let standard_in:  u32 = 0xfffffff6;
    let standard_out: u32 = 0xfffffff5;
    let saved_in = loon_backend::GetStdHandle(standard_in);
    let saved_out = loon_backend::GetStdHandle(standard_out);
    assert(SetStdHandle(standard_in, stdin) != 0);
    defer { SetStdHandle(standard_in, saved_in); }
    assert(SetStdHandle(standard_out, stdout) != 0);
    defer { SetStdHandle(standard_out, saved_out); }
    assert(loon_terminal::run<loon_backend::Session>(options) { active =>
        loon_terminal::area(active) == loon::Rect { 0, 0, 8, 2 }
    });
    assert(loon_backend::GetConsoleMode(stdin, input) != 0 && input == original_in);
    assert(loon_backend::GetConsoleMode(stdout, output) != 0 && output == original_out);

    let interactive = loon::TerminalOptions { viewport: loon::inline_viewport(2),
        input: loon::InputModes { mouse: loon::MouseMode.Buttons, focus: true, extended_keys: true, .. },
        interrupts: loon::InterruptMode.Off, .. };
    assert(loon_terminal::run(interactive) { active =>
        assert(FlushConsoleInputBuffer(stdin) != 0);
        var decoder = loon_terminal::EventDecoder { .. };
        send_record(stdin, loon_backend::ConsoleRecord { kind: 1, down: 1, repeat: 1, unit: 3, controls: 8, .. });
        let expected_key: loon_terminal::Event = loon_terminal::Event.Key {
            loon_terminal::Key { code: loon_terminal::KeyCode.Character, scalar: 'c', modifiers: loon_terminal::Modifiers { control: true, .. }, .. },
        };
        assert(loon_terminal::read_event(active, decoder, keys, 500) == expected_key);
        send_record(stdin, loon_backend::ConsoleRecord { kind: 1, repeat: 1, key: 0x26, controls: 16, .. });
        let expected_release: loon_terminal::Event = loon_terminal::Event.Key {
            loon_terminal::Key { code: loon_terminal::KeyCode.Up, modifiers: loon_terminal::Modifiers { shift: true, .. },
                                 action: loon_terminal::KeyAction.Release, .. },
        };
        assert(loon_terminal::read_event(active, decoder, keys, 500) == expected_release);
        send_record(stdin, loon_backend::ConsoleRecord { kind: 1, down: 1, repeat: 1, key: 0x70, .. });
        let expected_f1: loon_terminal::Event = loon_terminal::Event.Key {
            loon_terminal::Key { code: loon_terminal::KeyCode.Function, number: 1, .. },
        };
        assert(loon_terminal::read_event(active, decoder, keys, 500) == expected_f1);
        // Ctrl+Enter types a line feed but arrives as Enter with Ctrl; Ctrl+. types nothing but arrives as Ctrl+.
        send_record(stdin, loon_backend::ConsoleRecord { kind: 1, down: 1, repeat: 1, key: 0x0d, unit: 10, controls: 8, .. });
        let ctrl_enter: loon_terminal::Event = loon_terminal::Event.Key {
            loon_terminal::Key { code: loon_terminal::KeyCode.Enter, modifiers: loon_terminal::Modifiers { control: true, .. }, .. },
        };
        assert(loon_terminal::read_event(active, decoder, keys, 500) == ctrl_enter);
        send_record(stdin, loon_backend::ConsoleRecord { kind: 1, down: 1, repeat: 1, key: 0xbe, controls: 8, .. });
        let ctrl_period: loon_terminal::Event = loon_terminal::Event.Key {
            loon_terminal::Key { code: loon_terminal::KeyCode.Character, scalar: '.', modifiers: loon_terminal::Modifiers { control: true, .. }, .. },
        };
        assert(loon_terminal::read_event(active, decoder, keys, 500) == ctrl_period);
        assert(loon_backend::GetConsoleScreenBufferInfo(stdout, info) != 0);
        let position = ((info.window.top as i32) << 16) | info.window.left;
        send_record(stdin, loon_backend::ConsoleRecord { kind: 2, down: position, repeat: 1, scan: 16, .. });
        let expected_mouse: loon_terminal::Event = loon_terminal::Event.Mouse {
            loon_terminal::Mouse { 0, 0, loon_terminal::MouseAction.Press, loon_terminal::MouseButton.Left,
                                   loon_terminal::Modifiers { shift: true, .. } },
        };
        assert(loon_terminal::read_event(active, decoder, keys, 500) == expected_mouse);
        assert(loon_terminal::draw(active, display, frame) { view => loon::text(view, view.area, 0, 0, "LIVE"); });
        assert(loon_terminal::insert_before(active, display, 1) { log => loon::text(log, log.area, 0, 0, "LOG"); });
        true
    });
    assert(loon_backend::GetConsoleMode(stdin, input) != 0 && input == original_in);
    assert(loon_backend::GetConsoleMode(stdout, output) != 0 && output == original_out);

    // Ctrl+C is a key in the raw console and the interruption other systems deliver as a signal: Report
    // delivers it once and a second one before it is cleared reaches the application as a key.
    let reporting = loon::TerminalOptions { viewport: loon::inline_viewport(2),
        input: loon::InputModes { extended_keys: true, .. }, interrupts: loon::InterruptMode.Report, .. };
    assert(loon_terminal::run(reporting) { active =>
        assert(FlushConsoleInputBuffer(stdin) != 0);
        var decoder = loon_terminal::EventDecoder { .. };
        let ctrl_c = loon_backend::ConsoleRecord { kind: 1, down: 1, repeat: 1, unit: 3, controls: 8, .. };
        send_record(stdin, ctrl_c);
        let interrupt: loon_terminal::Event = loon_terminal::Event.Interrupt { kind: loon_terminal::Interruption.Interrupt };
        assert(loon_terminal::read_event(active, decoder, keys, 500) == interrupt);
        send_record(stdin, ctrl_c);
        let second: loon_terminal::Event = loon_terminal::Event.Key {
            loon_terminal::Key { code: loon_terminal::KeyCode.Character, scalar: 'c', modifiers: loon_terminal::Modifiers { control: true, .. }, .. },
        };
        assert(loon_terminal::read_event(active, decoder, keys, 500) == second);
        true
    });
    assert(loon_terminal::interruption() == loon_terminal::Interruption.Interrupt);
    loon_terminal::interrupt_clear();

    // Programs run with this console. A failing child that changes the console modes is put right, and the
    // trap installed for the wait is released again.
    assert(loon_terminal::run_attached("powershell.exe", ["-NoProfile", "-Command", "exit", "3"]) == 3);
    assert(loon_terminal::run_attached("loon-missing-program.exe") == 127);
    assert(loon_terminal::run_attached("powershell.exe", ["-NoProfile", "-Command", "exit", "4"], true) == 4);
    assert(loon_backend::GetConsoleMode(stdin, input) != 0 && input == original_in);
    assert(loon_backend::GetConsoleMode(stdout, output) != 0 && output == original_out);
    assert(!loon_terminal::interrupted());
    assert(loon_terminal::run(interactive) { active =>
        assert(loon_terminal::run_process(active, "powershell.exe", ["-NoProfile", "-Command", "exit", "5"]) == 5);
        assert(active.active);
        assert(loon_terminal::draw(active, display, frame) { view => loon::text(view, view.area, 0, 0, "BACK"); });
        // The console control handler records a request and keeps it for the application to read.
        loon_terminal::interrupt_request(loon_terminal::Interruption.Break);
        assert(loon_terminal::interruption() == loon_terminal::Interruption.Break);
        true
    });
    loon_terminal::interrupt_clear();
    assert(loon_backend::GetConsoleMode(stdin, input) != 0 && input == original_in);
    assert(loon_backend::GetConsoleMode(stdout, output) != 0 && output == original_out);
}
