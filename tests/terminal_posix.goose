import loon from "..";
import loon.terminal.posix;
import os;
import std;

fn child() {
    var session = loon_posix::Session { .. };
    let initial = loon::TerminalOptions { size: loon::TerminalSize { 65, 12 }, input: loon::InputModes { paste: true, .. }, .. };
    assert(loon_terminal::open(session, initial));
    defer { loon_terminal::close(session); }
    assert(!loon_posix::open(session, initial));
    var keys: u8[>..] = [];
    assert(loon_posix::probe_size(session, 1000));
    assert(loon_terminal::area(session) == loon::Rect { 0, 0, 40, 6 });
    var display = loon::Frame { .. };
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 40, 6));
    loon::text(frame, frame.area, 0, 0, "READY界");
    assert(loon_terminal::show(session, display, frame));
    assert(loon_posix::show(session, display, frame));
    assert(loon_terminal::input(session, keys, 500) == loon::Input.Data);
    assert(keys == "j\x1b[200~\x1b[8;10;20t\x1b[201~");
    assert(loon_posix::probe_size(session, 1000));
    assert(loon_posix::area(session) == loon::Rect { 0, 0, 44, 8 });
    assert(loon::begin(frame, 44, 8));
    loon::text(frame, frame.area, 0, 0, "RESIZED");
    assert(loon_terminal::show(session, display, frame));
    assert(loon_terminal::input(session, keys, 500) == loon::Input.Data && keys[0] == 3);
    assert(loon_terminal::close(session));
    assert(loon_posix::close(session));
    assert(loon_terminal::input(session, keys, 0) == loon::Input.Closed);
    assert(!loon_terminal::refresh_size(session));
    let inline = loon::TerminalOptions { viewport: loon::inline_viewport(2), size: loon::TerminalSize { 10, 4 }, .. };
    let completed = loon_terminal::run<loon_posix::Session>(inline) { active =>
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
        var fds = loon_posix::DescriptorSet { [0; 16] };
        fds.words[master / 64] = (1 as u64) << (master % 64);
        var timeout = loon_posix::Timeval { 0, 100000, .. };
        let ready = loon_posix::select(master + 1, fds, 0, 0, timeout);
        if ready < 0 { return false; }
        if ready == 0 { continue; }
        var bytes: u8[4096];
        let count = loon_posix::read(master, bytes[0], 4096);
        if count <= 0 { return false; }
        captured.append(bytes[..count]);
    }
    return find(captured[from..], marker) >= 0;
}

fn send(master: i32, bytes: const u8[:]) {
    assert(loon_posix::write(master, bytes[0], bytes.len as u64) == bytes.len);
}

fn main() {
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
    var before = loon_posix::TerminalAttributes { [0; 16] };
    assert(loon_posix::tcgetattr(slave, before) == 0);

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
    var raw = loon_posix::TerminalAttributes { [0; 16] };
    assert(loon_posix::tcgetattr(slave, raw) == 0 && raw != before);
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
    var after = loon_posix::TerminalAttributes { [0; 16] };
    assert(loon_posix::tcgetattr(slave, after) == 0);
    var system: u8[1536] = [0; 1536];
    assert(uname(system[0]) == 0);
    // Darwin marks pending terminal input in c_lflag. This is kernel state,
    // not a saved mode, and can change when restoring canonical input.
    if system[..6] == "Darwin" {
        after.words[3] &= ~(0x20000000 as u64);
        before.words[3] &= ~(0x20000000 as u64);
    }
    assert(after == before);
    print("POSIX pseudo-terminal checks passed");
}
