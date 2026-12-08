import platform.loon;
import loon from "..";
import loon.terminal;
import os;
import std;

fn child() {
    var session = loon_backend::Session { .. };
    let initial = loon::TerminalOptions { size: loon::TerminalSize { 65, 12 }, input: loon::InputModes { paste: true, .. }, .. };
    assert(loon_terminal::open(session, initial));
    defer { loon_terminal::close(session); }
    assert(!loon_backend::open(session, initial));
    var keys: u8[>..] = [];
    assert(loon_terminal::area(session) == loon::Rect { 0, 0, 40, 6 });
    var display = loon::Frame { .. };
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 40, 6));
    loon::text(frame, frame.area, 0, 0, "READY界");
    assert(loon_terminal::show(session, display, frame));
    assert(loon_backend::show(session, display, frame));
    assert(loon_terminal::input(session, keys, 500) == loon::Input.Data);
    assert(keys == "j\x1b[200~\x1b[8;10;20t\x1b[201~");
    assert(loon_backend::probe_size(session, 1000));
    assert(loon_backend::area(session) == loon::Rect { 0, 0, 44, 8 });
    assert(loon::begin(frame, 44, 8));
    loon::text(frame, frame.area, 0, 0, "RESIZED");
    assert(loon_terminal::show(session, display, frame));
    assert(loon_terminal::input(session, keys, 500) == loon::Input.Data && keys[0] == 3);
    assert(loon_terminal::close(session));
    assert(loon_backend::close(session));
    assert(loon_terminal::input(session, keys, 0) == loon::Input.Closed);
    assert(!loon_terminal::refresh_size(session));
    let inline = loon::TerminalOptions { viewport: loon::inline_viewport(2), size: loon::TerminalSize { 10, 4 }, .. };
    let completed = loon_terminal::run(inline) { active =>
        assert(loon_terminal::draw(active, display, frame) { view =>
            loon::text(view, view.area, 0, 0, "INLINE");
        });
        assert(loon_terminal::insert_before(active, display, 1) { log =>
            loon::text(log, log.area, 0, 0, "LOG界");
        });
        false
    };
    assert(!completed);
}

extern "loon_posix" {
    fn posix_openpt(flags: i32) -> i32;
    fn grantpt(fd: i32) -> i32;
    fn unlockpt(fd: i32) -> i32;
    fn ptsname_r(fd: i32, path: u8&, length: u64) -> i32;
    fn fopen(path: const u8&, mode: const u8&) -> u64;
    fn fileno(file: u64) -> i32;
    fn fclose(file: u64) -> i32;
    fn fork() -> i32;
    fn dup2(old: i32, fd: i32) -> i32;
    fn close(fd: i32) -> i32;
    fn uname(name: u8&) -> i32;
    fn waitpid(pid: i32, result: i32&, options: i32) -> i32;
    fn kill(pid: i32, signal: i32) -> i32;
}

fn await_text(master: i32, captured: u8[>..]&, marker: const u8[:], from: i64 = 0) -> bool {
    let deadline = clock_ns() + 2000000000;
    while find(captured[from..], marker) < 0 && clock_ns() < deadline {
        var fds = loon_backend::DescriptorSet { [0; 16] };
        fds.words[master / 64] = (1 as u64) << (master % 64);
        var timeout = loon_backend::Timeval { 0, 100000, .. };
        let ready = loon_backend::select(master + 1, fds, 0, 0, timeout);
        if ready < 0 { return false; }
        if ready == 0 { continue; }
        var bytes: u8[4096];
        let count = loon_backend::read(master, bytes[0], 4096);
        if count <= 0 { return false; }
        captured.append(bytes[..count]);
    }
    return find(captured[from..], marker) >= 0;
}

fn send(master: i32, bytes: const u8[:]) {
    assert(loon_backend::write(master, bytes[0], bytes.len as u64) == bytes.len);
}

fn basic() {
    let master = posix_openpt(2);
    assert(master >= 0 && master < 1024);
    defer { close(master); }
    assert(grantpt(master) == 0 && unlockpt(master) == 0);
    var path: u8[256];
    assert(ptsname_r(master, path[0], 256) == 0);
    let mode = "r+\0";
    let terminal = fopen(path[0], mode[0]);
    assert(terminal != 0);
    defer { fclose(terminal); }
    let slave = fileno(terminal);
    assert(slave >= 0);
    var before = loon_backend::TerminalAttributes { [0; 16] };
    assert(loon_backend::tcgetattr(slave, before) == 0);

    let pid = fork();
    assert(pid >= 0);
    if pid == 0 {
        close(master);
        assert(dup2(slave, 0) == 0 && dup2(slave, 1) == 1);
        fclose(terminal);
        child();
        exit(0);
    }
    var complete = false;
    defer {
        if !complete {
            kill(pid, 9);
            var ignored: i32 = 0;
            waitpid(pid, ignored, 0);
        }
    }
    var captured: u8[>..] = [];
    assert(await_text(master, captured, "\x1b[18t"));
    var raw = loon_backend::TerminalAttributes { [0; 16] };
    assert(loon_backend::tcgetattr(slave, raw) == 0 && raw != before);
    assert(find(captured, "\x1b[?1049h") >= 0);
    send(master, "j\x1b[200~\x1b[8;10;20t\x1b[201~\x1b[8;6;");
    sleep_ms(15);
    send(master, "40t");
    assert(await_text(master, captured, "READY界"));
    let first_frame = find(captured, "READY界") + "READY界".len;
    assert(await_text(master, captured, "\x1b[18t", first_frame));
    send(master, "\x1b[8;8;44t\x03");
    assert(await_text(master, captured, "RESIZED"));
    assert(await_text(master, captured, "\x1b[?1049l"));
    let fullscreen_end = find(captured, "\x1b[?1049l") + "\x1b[?1049l".len;
    assert(await_text(master, captured, "\x1b7", fullscreen_end));
    assert(await_text(master, captured, "INLINE", fullscreen_end));
    let inline_end = fullscreen_end + find(captured[fullscreen_end..], "INLINE") + "INLINE".len;
    assert(await_text(master, captured, "LOG界", inline_end));
    let log_end = inline_end + find(captured[inline_end..], "LOG界") + "LOG界".len;
    assert(await_text(master, captured, "INLINE", log_end));
    assert(await_text(master, captured, "\x1b8\x1b[1B\r\n\x1b[0m\x1b[?25h", log_end));
    var result: i32 = 0;
    assert(waitpid(pid, result, 0) == pid);
    complete = true;
    assert(result == 0);
    var after = loon_backend::TerminalAttributes { [0; 16] };
    assert(loon_backend::tcgetattr(slave, after) == 0);
    var system: u8[1536] = [0; 1536];
    assert(uname(system[0]) == 0);
    // Darwin marks pending terminal input in c_lflag. This is kernel state,
    // not a saved mode, and can change when restoring canonical input.
    if system[..6] == "Darwin" {
        after.words[3] &= ~(0x20000000 as u64);
        before.words[3] &= ~(0x20000000 as u64);
    }
    assert(after == before);
}

// A pseudo-terminal whose slave side becomes the standard input and output of a forked child.
struct Pty { master: i32 = -1, slave: i32 = -1, terminal: u64 = 0 }

fn open_pty(pty: Pty&) {
    pty.master = posix_openpt(2);
    assert(pty.master >= 0 && pty.master < 1024);
    assert(grantpt(pty.master) == 0 && unlockpt(pty.master) == 0);
    var path: u8[256];
    assert(ptsname_r(pty.master, path[0], 256) == 0);
    let mode = "r+\0";
    pty.terminal = fopen(path[0], mode[0]);
    assert(pty.terminal != 0);
    pty.slave = fileno(pty.terminal);
    assert(pty.slave >= 0);
}

fn close_pty(pty: Pty&) {
    fclose(pty.terminal);
    close(pty.master);
}

fn launch<Child: fn()>(pty: Pty&) -> i32 {
    let pid = fork();
    assert(pid >= 0);
    if pid == 0 {
        close(pty.master);
        assert(dup2(pty.slave, 0) == 0 && dup2(pty.slave, 1) == 1);
        fclose(pty.terminal);
        Child();
        exit(0);
    }
    return pid;
}

fn finish(pid: i32) -> i32 {
    var result: i32 = 0;
    assert(waitpid(pid, result, 0) == pid);
    return result;
}

fn same_modes(slave: i32, before: loon_backend::TerminalAttributes) -> bool {
    var after = loon_backend::TerminalAttributes { [0; 16] };
    assert(loon_backend::tcgetattr(slave, after) == 0);
    var system: u8[1536] = [0; 1536];
    assert(uname(system[0]) == 0);
    var expected = before;
    // Darwin marks pending terminal input in c_lflag; that is kernel state, not a saved mode.
    if system[..6] == "Darwin" {
        after.words[3] &= ~(0x20000000 as u64);
        expected.words[3] &= ~(0x20000000 as u64);
    }
    return after == expected;
}

struct Seen { ticks: i32 = 0 }

fn signal_update(model: Seen&, _context: loon_terminal::EventLoop&, event: loon_terminal::Event,
    _payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Interrupt interrupt => {
            write_stdout(str("REPORT:", match interrupt.kind {
                Interrupt => "interrupt", Terminate => "terminate", Hangup => "hangup", Break => "break", None => "none",
            }, "\n"));
            return loon_terminal::LoopAction.Quit;
        },
        Tick _ => { model.ticks++; return loon_terminal::LoopAction.Wait; },
        _ => { return loon_terminal::LoopAction.Wait; },
    }
}

fn signal_paint(_model: const Seen&, frame: loon::Frame&) { loon::text(frame, frame.area, 0, 0, "WAITING"); }

fn signalled(mode: loon::InterruptMode) {
    var seen = Seen { .. };
    var context = loon_terminal::EventLoop { .. };
    loon_terminal::set_timer(context, 1, 20, true);
    let options = loon::TerminalOptions { size: loon::TerminalSize { 40, 6 }, interrupts: mode, .. };
    let completed = loon_terminal::run<loon_backend::Session>(options) { session =>
        loon_terminal::run_loop(session, seen, context, signal_update, signal_paint)
    };
    assert(completed);
    let kind = loon_backend::interrupt_pending();
    assert(kind != 0);
    write_stdout(str("DONE:", match kind {
        1 => "interrupt", 2 => "terminate", 3 => "hangup", 4 => "break", _ => "none",
    }, "\n"));
}

fn signalled_public(mode: loon::InterruptMode) {
    var seen = Seen { .. };
    var context = loon_terminal::EventLoop { .. };
    loon_terminal::set_timer(context, 1, 20, true);
    let options = loon::TerminalOptions { size: loon::TerminalSize { 40, 6 }, interrupts: mode, .. };
    let completed = loon_terminal::run(options) { session =>
        loon_terminal::run_loop(session, seen, context, signal_update, signal_paint)
    };
    assert(completed);
    assert(loon_terminal::interrupted());
    write_stdout(str("DONE:", match loon_terminal::interruption() {
        Interrupt => "interrupt", Terminate => "terminate", Hangup => "hangup", Break => "break", None => "none",
    }, "\n"));
}

fn signalled_quit() { signalled(loon::InterruptMode.Quit); }
fn signalled_report() { signalled(loon::InterruptMode.Report); }
fn public_quit() { signalled_public(loon::InterruptMode.Quit); }
fn public_report() { signalled_public(loon::InterruptMode.Report); }

// Reports the first interruption and keeps running, so only a second one can end it.
fn stubborn_update(model: Seen&, _context: loon_terminal::EventLoop&, event: loon_terminal::Event,
    _payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Interrupt _ => { write_stdout("FIRST\n"); return loon_terminal::LoopAction.Wait; },
        _ => { return loon_terminal::LoopAction.Wait; },
    }
}

fn stubborn() {
    var seen = Seen { .. };
    var context = loon_terminal::EventLoop { .. };
    let options = loon::TerminalOptions { size: loon::TerminalSize { 40, 6 }, interrupts: loon::InterruptMode.Report, .. };
    loon_terminal::run(options) { session =>
        loon_terminal::run_loop(session, seen, context, stubborn_update, signal_paint)
    };
}

// Terminals restore exactly, whatever ends the process, and the application learns what happened.
// Each case runs through the backend session API and through the public `loon_terminal` interruption API, and the
// keyboard's Ctrl+C is the interruption every system reports.
fn interrupts() {
    // The last case is the Ctrl+C key, sent as a byte to the raw terminal.
    var cases: i32[4] = [15, 2, 1, 0];
    let names: const u8[:][4] = ["terminate", "interrupt", "hangup", "interrupt"];
    for public in 2 {
        for report in 2 {
            for index in cases.len {
                var pty = Pty { .. };
                open_pty(pty);
                var before = loon_backend::TerminalAttributes { [0; 16] };
                assert(loon_backend::tcgetattr(pty.slave, before) == 0);
                var pid: i32 = 0;
                if public == 1 {
                    pid = if report == 1 { launch(pty) { public_report(); } } else { launch(pty) { public_quit(); } };
                } else {
                    pid = if report == 1 { launch(pty) { signalled_report(); } } else { launch(pty) { signalled_quit(); } };
                }
                var captured: u8[>..] = [];
                assert(await_text(pty.master, captured, "WAITING"));
                if cases[index] == 0 { send(pty.master, "\x03"); } else { assert(kill(pid, cases[index]) == 0); }
                assert(await_text(pty.master, captured, "\x1b[?1049l"));
                assert(await_text(pty.master, captured, str("DONE:", names[index])));
                if report == 1 { assert(await_text(pty.master, captured, str("REPORT:", names[index]))); }
                else { assert(find(captured, "REPORT:") < 0); }
                assert(finish(pid) == 0);
                assert(same_modes(pty.slave, before));
                close_pty(pty);
            }
        }
    }
    // A second interruption before the first was handled takes the default action.
    var pty = Pty { .. };
    open_pty(pty);
    let pid = launch(pty) { stubborn(); };
    var captured: u8[>..] = [];
    assert(await_text(pty.master, captured, "WAITING"));
    assert(kill(pid, 15) == 0);
    assert(await_text(pty.master, captured, "FIRST"));
    assert(kill(pid, 15) == 0);
    assert((finish(pid) & 127) == 15);
    close_pty(pty);
}

fn editing() {
    let options = loon::TerminalOptions { size: loon::TerminalSize { 40, 6 }, .. };
    var display = loon::Frame { .. };
    var frame = loon::Frame { .. };
    var saved = loon_backend::TerminalAttributes { [0; 16] };
    assert(loon_backend::tcgetattr(0, saved) == 0);
    let completed = loon_terminal::run<loon_backend::Session>(options) { session =>
        assert(loon_terminal::draw(session, display, frame) { view => loon::text(view, view.area, 0, 0, "BEFORE"); });
        let status = loon_terminal::run_process(session, "/bin/sh",
            ["-c", "if stty -a | grep -q ' icanon'; then echo COOKED; fi; exit 7"]);
        assert(status == 7 && session.active);
        assert(loon_terminal::draw(session, display, frame) { view => loon::text(view, view.area, 0, 0, "BEFORE"); });
        // A child that crashes with the terminal in raw mode and mouse reporting on leaves it clean.
        var inner = loon_backend::TerminalAttributes { [0; 16] };
        let crashed = loon_terminal::run_process(session, "/bin/sh",
            ["-c", "stty raw -echo; printf '\\033[?1000h\\033[?1049h'; exit 3"]);
        assert(crashed == 3 && session.active);
        assert(loon_terminal::draw(session, display, frame) { view => loon::text(view, view.area, 0, 0, "AFTER"); });
        assert(loon_terminal::run_process(session, "/nonexistent/loon-program") == 127 && session.active);
        assert(loon_terminal::run_process(session, "/bin/sh", ["-c", "kill -TERM $$; echo ALIVE; exit 0"]) == 143);
        write_stdout("SLEEPING\n");
        flush_stdout();
        // Interrupting this process ends the child and still returns to the session.
        let terminated = loon_terminal::run_process(session, "/bin/sh", ["-c", "echo SLEEPING; exec sleep 30"]);
        assert(terminated == 143 && session.active && loon_backend::interrupt_pending() != 0);
        true
    };
    assert(completed);
}

fn attached() {
    var saved = loon_backend::TerminalAttributes { [0; 16] };
    assert(loon_backend::tcgetattr(0, saved) == 0);
    let status = loon_terminal::run_attached("/bin/sh", ["-c", "stty raw -echo; printf '\\033[?1004h'; exit 4"], true);
    assert(status == 4);
    assert(same_modes(0, saved));
    assert(loon_terminal::run_attached("/nonexistent/loon-program") == 127);
    // A child does not inherit the blocked interruptions, so a SIGTERM it sends itself still ends it.
    assert(loon_terminal::run_attached("/bin/sh", ["-c", "kill -TERM $$; echo ALIVE; exit 0"]) == 143);
    // Without recovery a failing child's modes stay as it left them.
    assert(loon_terminal::run_attached("/bin/sh", ["-c", "exit 5"]) == 5);
    write_stdout("ATTACHED\n");
}

fn shelling_out() {
    var pty = Pty { .. };
    open_pty(pty);
    var before = loon_backend::TerminalAttributes { [0; 16] };
    assert(loon_backend::tcgetattr(pty.slave, before) == 0);
    let pid = launch(pty) { editing(); };
    var captured: u8[>..] = [];
    assert(await_text(pty.master, captured, "\x1b[?1049h"));
    // The terminal is given back before the child runs and taken again after it.
    assert(await_text(pty.master, captured, "COOKED"));
    let leave = find(captured, "\x1b[?1049l");
    let cooked = find(captured, "COOKED");
    assert(leave >= 0 && leave < cooked);
    assert(await_text(pty.master, captured, "\x1b[?1049h", cooked));
    // The frame is painted again in full after the child.
    assert(await_text(pty.master, captured, "BEFORE", cooked));
    // The crashed child's modes were switched off before the session came back.
    assert(await_text(pty.master, captured, "\x1b[?1000l"));
    assert(await_text(pty.master, captured, "AFTER"));
    assert(await_text(pty.master, captured, "SLEEPING"));
    let first_sleep = find(captured, "SLEEPING") + 8;
    assert(await_text(pty.master, captured, "SLEEPING", first_sleep));
    sleep_ms(100);
    assert(kill(pid, 15) == 0);
    assert(finish(pid) == 0);
    assert(same_modes(pty.slave, before));
    close_pty(pty);

    open_pty(pty);
    assert(loon_backend::tcgetattr(pty.slave, before) == 0);
    let second = launch(pty) { attached(); };
    var output: u8[>..] = [];
    assert(await_text(pty.master, output, "\x1b[?1004l"));
    assert(await_text(pty.master, output, "ATTACHED"));
    assert(finish(second) == 0);
    close_pty(pty);
}

fn main() {
    basic();
    interrupts();
    shelling_out();
    print("POSIX pseudo-terminal checks passed");
}
