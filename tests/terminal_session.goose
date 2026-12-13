import platform.loon;
import loon from "..";
import loon.terminal;
import os;
import std;

struct Seen { kind: loon_terminal::Interruption = loon_terminal::Interruption.None, events: i32 = 0, ticks: i32 = 0 }

fn report_update(model: Seen&, _context: loon_terminal::EventLoop&, event: loon_terminal::Event,
    _payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Interrupt interrupt => {
            model.kind = interrupt.kind;
            model.events++;
            return loon_terminal::LoopAction.Quit;
        },
        Tick tick => {
            model.ticks++;
            // Request an interruption from application code on the third tick.
            if model.ticks == 3 { loon_terminal::interrupt_request(loon_terminal::Interruption.Terminate); }
            return loon_terminal::LoopAction.Wait;
        },
        _ => { return loon_terminal::LoopAction.Wait; },
    }
}

fn quiet_update(model: Seen&, _context: loon_terminal::EventLoop&, event: loon_terminal::Event,
    _payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Interrupt _ => { model.events++; return loon_terminal::LoopAction.Wait; },
        Tick tick => {
            model.ticks++;
            if model.ticks == 2 { loon_terminal::interrupt_request(loon_terminal::Interruption.Hangup); }
            return loon_terminal::LoopAction.Wait;
        },
        _ => { return loon_terminal::LoopAction.Wait; },
    }
}

fn paint(_model: const Seen&, frame: loon::Frame&) { loon::text(frame, frame.area, 0, 0, "x"); }

fn interrupts() {
    assert(!loon_terminal::interrupted());
    // Report mode hands the application the interruption once and the application decides.
    var seen = Seen { .. };
    var context = loon_terminal::EventLoop { .. };
    loon_terminal::set_timer(context, 1, 5, true);
    var options = loon::TerminalOptions { size: loon::TerminalSize { 8, 2 }, interrupts: loon::InterruptMode.Report, .. };
    assert(loon_terminal::run<loon_test::Session>(options) { session =>
        loon_terminal::run_loop(session, seen, context, report_update, paint)
    });
    assert(seen.events == 1 && seen.kind == loon_terminal::Interruption.Terminate);
    // The flag stays readable after the session is closed and the last trap released.
    assert(loon_terminal::interrupted() && loon_terminal::interruption() == loon_terminal::Interruption.Terminate);
    loon_terminal::interrupt_clear();
    assert(!loon_terminal::interrupted());

    // Quit mode ends the loop without involving the application's update.
    seen = Seen { .. };
    var second = loon_terminal::EventLoop { .. };
    loon_terminal::set_timer(second, 1, 5, true);
    options.interrupts = loon::InterruptMode.Quit;
    assert(loon_terminal::run<loon_test::Session>(options) { session =>
        loon_terminal::run_loop(session, seen, second, quiet_update, paint)
    });
    assert(seen.events == 0 && seen.ticks == 2);
    assert(loon_terminal::interruption() == loon_terminal::Interruption.Hangup);

    // With interruptions off the loop ignores a pending one and the session never traps.
    seen = Seen { .. };
    var third = loon_terminal::EventLoop { .. };
    loon_terminal::set_timer(third, 1, 5, true);
    options.interrupts = loon::InterruptMode.Off;
    fn stop_after(model: Seen&, _context: loon_terminal::EventLoop&, event: loon_terminal::Event,
        _payload: const u8[:]) -> loon_terminal::LoopAction {
        match event {
            Tick _ => {
                model.ticks++;
                return if model.ticks >= 4 { loon_terminal::LoopAction.Quit } else { loon_terminal::LoopAction.Wait };
            },
            _ => { return loon_terminal::LoopAction.Wait; },
        }
    }
    assert(loon_terminal::run<loon_test::Session>(options) { session =>
        loon_terminal::run_loop(session, seen, third, stop_after, paint)
    });
    assert(seen.ticks == 4);
    loon_terminal::interrupt_clear();
}

// An application that traps first keeps its own interest across a session, however the session ends.
fn nested_trap() {
    assert(loon_terminal::interrupt_trap());
    let options = loon::TerminalOptions { size: loon::TerminalSize { 8, 2 }, .. };
    assert(loon_terminal::run<loon_test::Session>(options) { _session => true });
    assert(!loon_terminal::interrupted());
    loon_terminal::interrupt_request(loon_terminal::Interruption.Break);
    assert(loon_terminal::interruption() == loon_terminal::Interruption.Break);
    // A first request stays; a later one does not replace it.
    loon_terminal::interrupt_request(loon_terminal::Interruption.Hangup);
    assert(loon_terminal::interruption() == loon_terminal::Interruption.Break);
    loon_terminal::interrupt_release();
    assert(loon_terminal::interruption() == loon_terminal::Interruption.Break);
    // The next first trap starts clean.
    assert(loon_terminal::interrupt_trap());
    assert(!loon_terminal::interrupted());
    loon_terminal::interrupt_release();
}

// Ctrl+C is the same interruption on every system: Quit stops the loop, Report delivers it once, Off leaves
// it an ordinary key, and a second Ctrl+C before the first is cleared reaches the application as a key.
struct Typed { keys: i32 = 0, reports: i32 = 0, stay: bool = false }

fn typed_update(model: Typed&, _context: loon_terminal::EventLoop&, event: loon_terminal::Event,
    _payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Key _ => { model.keys++; return loon_terminal::LoopAction.Quit; },
        Interrupt interrupt => {
            model.reports++;
            assert(interrupt.kind == loon_terminal::Interruption.Interrupt);
            return if model.stay { loon_terminal::LoopAction.Wait } else { loon_terminal::LoopAction.Quit };
        },
        _ => { return loon_terminal::LoopAction.Wait; },
    }
}

fn typed_paint(_model: const Typed&, frame: loon::Frame&) { loon::text(frame, frame.area, 0, 0, "x"); }

fn typed(mode: loon::InterruptMode, input: const u8[:], stay: bool) -> Typed {
    var model = Typed { stay: stay, .. };
    var context = loon_terminal::EventLoop { .. };
    let options = loon::TerminalOptions { size: loon::TerminalSize { 8, 2 }, interrupts: mode, .. };
    assert(loon_terminal::run<loon_test::Session>(options) { session =>
        assert(loon_test::send(session, input));
        loon_terminal::run_loop(session, model, context, typed_update, typed_paint)
    });
    return model;
}

fn keyboard_interrupt() {
    // Quit stops the loop without involving the application.
    var model = typed(loon::InterruptMode.Quit, "\x03", false);
    assert(model.keys == 0 && model.reports == 0);
    assert(loon_terminal::interruption() == loon_terminal::Interruption.Interrupt);
    loon_terminal::interrupt_clear();
    // Report delivers it once, in the plain and in the kitty keyboard form.
    for input in ["\x03", "\x1b[99;5u"] {
        model = typed(loon::InterruptMode.Report, input, false);
        assert(model.keys == 0 && model.reports == 1);
        assert(loon_terminal::interruption() == loon_terminal::Interruption.Interrupt);
        loon_terminal::interrupt_clear();
    }
    // A second Ctrl+C before the first is cleared reaches the application as a key.
    model = typed(loon::InterruptMode.Report, "\x03\x03", true);
    assert(model.keys == 1 && model.reports == 1);
    loon_terminal::interrupt_clear();
    // Off leaves Ctrl+C an ordinary key and records nothing.
    model = typed(loon::InterruptMode.Off, "\x03", false);
    assert(model.keys == 1 && model.reports == 0 && !loon_terminal::interrupted());
}

fn replies() {
    var rest: u8[>..] = [];
    var found = loon_terminal::Replies { .. };
    loon_terminal::parse_replies("a\x1b[?31u\x1bP>|kitty(0.35.2)\x1b\\b\x1b[?62;4;22cc", found, rest);
    assert(rest == "abc");
    assert(found.kitty && found.kitty_flags == 31 && found.attributes);
    assert(found.numbers[..] == [62, 4, 22] && found.has_version && found.version[..] == "kitty(0.35.2)");

    // Keystrokes in kitty's own CSI u form are not replies, and an unfinished reply is left alone.
    rest.clear();
    found = loon_terminal::Replies { .. };
    loon_terminal::parse_replies("\x1b[97;1:3u\x1b[?6", found, rest);
    assert(rest == "\x1b[97;1:3u\x1b[?6" && !found.kitty && !found.attributes);

    // The terminating BEL form of the version report.
    rest.clear();
    found = loon_terminal::Replies { .. };
    loon_terminal::parse_replies("\x1bP>|WezTerm 20240203\x07", found, rest);
    assert(rest.len == 0 && found.version[..] == "WezTerm 20240203");
}

fn capabilities() {
    let kitty = loon_terminal::capabilities_for("", "xterm-kitty", "", "", "1");
    assert(kitty.name[..] == "kitty" && kitty.keyboard == loon_terminal::KeyboardProtocol.Kitty && !kitty.probed);
    let wezterm = loon_terminal::capabilities_for("WezTerm", "xterm-256color", "", "", "");
    assert(wezterm.name[..] == "wezterm" && wezterm.keyboard == loon_terminal::KeyboardProtocol.Kitty);
    let vte = loon_terminal::capabilities_for("", "xterm-256color", "", "7600", "");
    assert(vte.name[..] == "vte" && vte.version[..] == "7600" && vte.keyboard == loon_terminal::KeyboardProtocol.Legacy);
    let tmux = loon_terminal::capabilities_for("WezTerm", "tmux-256color", "", "", "", "/tmp/tmux-1/default,1,0");
    assert(tmux.name[..] == "tmux" && tmux.multiplexer && tmux.keyboard == loon_terminal::KeyboardProtocol.Legacy);
    let windows = loon_terminal::capabilities_for("", "", "guid", "", "");
    assert(windows.name[..] == "windows-terminal");
    let console = loon_terminal::capabilities_for("", "linux", "", "", "");
    assert(console.name[..] == "linux" && !console.multiplexer && console.color == loon::ColorProfile.Ansi16);
    let plain = loon_terminal::capabilities_for("", "vt220", "", "", "");
    assert(plain.name.len == 0 && !plain.multiplexer);
}

fn options() -> loon::TerminalOptions {
    return loon::TerminalOptions { size: loon::TerminalSize { 8, 2 }, .. };
}

fn probe() {
    let fallback = loon_terminal::capabilities_for("", "xterm-256color", "", "", "");
    // A terminal that answers all three queries, with typed input around the replies.
    assert(loon_terminal::run<loon_test::Session>(options()) { session =>
        var decoder = loon_terminal::EventDecoder { .. };
        assert(loon_test::send(session, "x\x1b[?27u\x1bP>|ghostty 1.0.1\x1b\\\x1b[?62;22cy"));
        let caps = loon_terminal::probe_capabilities(session, decoder, 500, fallback);
        assert(session.writes == "\x1b[?u\x1b[?9001$p\x1b[>0q\x1b[38;2;1;2;3m\x1bP$qm\x1b\\\x1b[0m\x1bP+q524742\x1b\\\x1b[c");
        assert(caps.probed && caps.keyboard == loon_terminal::KeyboardProtocol.Kitty && caps.kitty_flags == 27);
        assert(caps.name[..] == "ghostty" && caps.version[..] == "1.0.1" && !caps.multiplexer);
        assert(caps.attributes[..] == [62, 22]);
        var text: u8[>..] = [];
        let first = loon_terminal::next_event(decoder, text);
        let second = loon_terminal::next_event(decoder, text);
        let typed: loon_terminal::Event = loon_terminal::Event.Key { loon_terminal::Key { code: loon_terminal::KeyCode.Character, scalar: 'x', .. } };
        assert(first == typed);
        let later: loon_terminal::Event = loon_terminal::Event.Key { loon_terminal::Key { code: loon_terminal::KeyCode.Character, scalar: 'y', .. } };
        assert(second == later);
        true
    });

    // A terminal without the kitty protocol still answers the last query, so the wait ends at once and
    // the environment's guess of kitty support is overruled.
    let guessed = loon_terminal::capabilities_for("", "xterm-kitty", "", "", "1");
    assert(loon_terminal::run<loon_test::Session>(options()) { session =>
        var decoder = loon_terminal::EventDecoder { .. };
        assert(loon_test::send(session, "\x1b[?1;2c"));
        let started = clock_ns();
        let caps = loon_terminal::probe_capabilities(session, decoder, 2000, guessed);
        assert(clock_ns() - started < 1000000000);
        assert(caps.probed && caps.keyboard == loon_terminal::KeyboardProtocol.Legacy && caps.kitty_flags == 0);
        assert(caps.name[..] == "kitty");
        true
    });

    // No reply at all: the timeout elapses and the environment's answer is used.
    assert(loon_terminal::run<loon_test::Session>(options()) { session =>
        var decoder = loon_terminal::EventDecoder { .. };
        let started = clock_ns();
        let caps = loon_terminal::probe_capabilities(session, decoder, 120, guessed);
        let elapsed = clock_ns() - started;
        assert(!caps.probed && caps.keyboard == loon_terminal::KeyboardProtocol.Kitty && caps.name[..] == "kitty");
        assert(elapsed >= 100000000 && elapsed < 2000000000);
        true
    });
}

fn input_modes() {
    assert(loon_terminal::run<loon_test::Session>(options()) { session =>
        let modes = loon::InputModes { mouse: loon::MouseMode.Motion, extended_keys: true, all_keys: true, .. };
        assert(loon_terminal::set_input(session, modes));
        assert(session.options.input == modes);
        true
    });
    var closed = loon_test::Session { .. };
    assert(!loon_terminal::set_input(closed, loon::InputModes { .. }));
}

fn processes() {
    assert(loon_terminal::run<loon_test::Session>(options()) { session =>
        var display = loon::Frame { .. };
        var frame = loon::Frame { .. };
        assert(loon_terminal::draw(session, display, frame) { view => loon::text(view, view.area, 0, 0, "A"); });
        assert(session.presentation.known);
        session.process_status = 7;
        assert(loon_terminal::run_process(session, "editor", ["--wait", "file"]) == 7);
        // The session is back, and the next frame is a full repaint rather than a diff.
        assert(session.active && session.process_calls == 1 && !session.presentation.known);
        session.writes.clear();
        assert(loon_terminal::draw(session, display, frame) { view => loon::text(view, view.area, 0, 0, "A"); });
        assert(find(session.writes[..], "A") >= 0);
        // Arguments with a NUL byte never reach a program.
        assert(loon_terminal::run_process(session, "editor", ["a\0b"]) == 127);
        assert(loon_terminal::run_process(session, "") == 127);
        assert(session.process_calls == 1);
        // Suspend and resume by hand, as a caller that spawns through another API would.
        let suspended = loon_terminal::suspend(session);
        assert(suspended.ok && !session.active);
        assert(loon_terminal::resume(session, suspended) && session.active);
        true
    });
}

fn tracker() {
    var tracker = loon_terminal::KeyTracker { .. };
    tracker.timeouts = loon_terminal::HeldTimeouts { initial_ns: 100, repeat_ns: 50 };
    let key = loon_terminal::Key { code: loon_terminal::KeyCode.Left, .. };
    let id = loon_terminal::key_id(loon_terminal::KeyCode.Left);
    let press = loon_terminal::Event.Key { key };
    // Without releases: a tap latches for initial_ns, auto-repeats extend it by repeat_ns each.
    loon_terminal::tracker_event(tracker, press, 1000);
    assert(loon_terminal::key_down(tracker, id) && loon_terminal::key_pressed(tracker, id));
    assert(loon_terminal::key_events(tracker, id) == 1);
    loon_terminal::tracker_tick(tracker, 1099);
    assert(loon_terminal::key_down(tracker, id));
    loon_terminal::tracker_end_frame(tracker);
    assert(loon_terminal::key_events(tracker, id) == 0 && !loon_terminal::key_pressed(tracker, id));
    loon_terminal::tracker_tick(tracker, 1100);
    assert(!loon_terminal::key_down(tracker, id) && loon_terminal::key_released(tracker, id));
    loon_terminal::tracker_end_frame(tracker);
    // A hold: the delay before repeats is bridged by initial_ns only when it is long enough.
    loon_terminal::tracker_event(tracker, press, 2000);
    loon_terminal::tracker_event(tracker, press, 2090);
    assert(loon_terminal::key_events(tracker, id) == 2);
    loon_terminal::tracker_tick(tracker, 2130);
    assert(loon_terminal::key_down(tracker, id));
    loon_terminal::tracker_tick(tracker, 2140);
    assert(!loon_terminal::key_down(tracker, id));
    assert(!loon_terminal::tracker_real_releases(tracker));

    // Probed capabilities make held state exact from the first key.
    var exact = loon_terminal::KeyTracker { .. };
    var caps = loon_terminal::TerminalCapabilities { .. };
    caps.keyboard = loon_terminal::KeyboardProtocol.Kitty;
    loon_terminal::tracker_configure(exact, caps, loon::InputModes { extended_keys: true, .. });
    assert(exact.release_keys && !exact.release_text && loon_terminal::tracker_real_releases(exact));
    loon_terminal::tracker_event(exact, press, 0);
    loon_terminal::tracker_tick(exact, 10000000000);
    assert(loon_terminal::key_down(exact, id));
    loon_terminal::tracker_configure(exact, caps, loon::InputModes { all_keys: true, .. });
    assert(exact.release_text);
    var legacy = loon_terminal::KeyTracker { .. };
    loon_terminal::tracker_configure(legacy, loon_terminal::TerminalCapabilities { .. }, loon::InputModes { all_keys: true, .. });
    assert(!legacy.release_keys && !legacy.release_text);
    caps.keyboard = loon_terminal::KeyboardProtocol.Console;
    loon_terminal::tracker_configure(legacy, caps, loon::InputModes { .. });
    assert(legacy.release_keys && legacy.release_text);
}

// A painter learns the colour profile from its session, the same in a test session as in a live one, and
// checks its colours with `color_for_profile`.
fn painted_profile() {
    let accent = loon::rgb(0xbd93f9);
    let shown: loon::Color[4] = [loon::Color.Default, loon::Color.Indexed { 12 }, loon::Color.Indexed { 141 }, accent];
    var n = 0;
    for profile in [loon::ColorProfile.Monochrome, loon::ColorProfile.Ansi16, loon::ColorProfile.Ansi256, loon::ColorProfile.TrueColor] {
        let opened = loon::TerminalOptions { size: loon::TerminalSize { 8, 2 }, profile: profile, .. };
        assert(loon_terminal::run<loon_test::Session>(opened) { session =>
            var display = loon::Frame { .. };
            var frame = loon::Frame { .. };
            let seen = session.options.profile;
            assert(loon_terminal::draw(session, display, frame) { view =>
                let color = loon::color_for_profile(accent, seen);
                loon::text(view, view.area, 0, 0, if color == loon::Color.Default { "*" } else { "o" }, loon::Style { fg: accent, .. });
            });
            assert(loon::color_for_profile(accent, seen) == shown[n]);
            assert(loon::glyph_at(display, 0, 0) == (if n == 0 { "*" } else { "o" }));
            true
        });
        n += 1;
    }
}

// Which environment gives which colour profile (see `loon::color_profile_from`).
fn color_profiles() {
    var cases:    loon::TerminalEnvironment[>..] = [];
    var expected: loon::ColorProfile[>..]        = [];
    var checked:  bool[>..]                      = [];
    // term, colorterm, TERM_PROGRAM, WT_SESSION, VTE_VERSION, KITTY_WINDOW_ID, TMUX, STY, NO_COLOR, console:
    // the expected profile, and whether the runtime check is asked.
    fn case(term: const u8[:], colorterm: const u8[:], program: const u8[:], session: const u8[:], vte: const u8[:],
            kitty: const u8[:], tmux: const u8[:], sty: const u8[:], no_color: bool, console: bool, profile: loon::ColorProfile,
            check: bool) {
        var environment = loon::TerminalEnvironment { no_color: no_color, console: console, .. };
        environment.term.append(term);
        environment.colorterm.append(colorterm);
        environment.term_program.append(program);
        environment.windows_session.append(session);
        environment.vte_version.append(vte);
        environment.kitty_window.append(kitty);
        environment.tmux.append(tmux);
        environment.screen.append(sty);
        cases.push(environment);
        expected.push(profile);
        checked.push(check);
    }
    let t = loon::ColorProfile.TrueColor;
    let a256 = loon::ColorProfile.Ansi256;
    let a16 = loon::ColorProfile.Ansi16;
    let mono = loon::ColorProfile.Monochrome;
    let tm = "/tmp/tmux-1/default,1,0";
    // Windows Terminal under WSL: TERM=xterm-256color, no COLORTERM, WT_SESSION through WSLENV.
    case("xterm-256color", "", "", "8f2b", "", "", "", "", false, false, t, false);
    case("xterm-256color", "", "", "", "", "", "", "", false, false, a256, true);
    case("xterm-256color", "truecolor", "", "", "", "", "", "", false, false, t, false);
    case("xterm-color", "24bit", "", "", "", "", "", "", false, false, t, false);
    case("xterm-direct", "", "", "", "", "", "", "", false, false, t, false);
    case("xterm-kitty", "", "", "", "", "", "", "", false, false, t, false);
    case("xterm-256color", "", "", "", "", "3", "", "", false, false, t, false);
    case("alacritty", "", "", "", "", "", "", "", false, false, t, false);
    case("foot-extra", "", "", "", "", "", "", "", false, false, t, false);
    case("contour", "", "", "", "", "", "", "", false, false, t, false);
    case("xterm-ghostty", "", "", "", "", "", "", "", false, false, t, false);
    case("xterm-256color", "", "WezTerm", "", "", "", "", "", false, false, t, false);
    case("xterm-256color", "", "vscode", "", "", "", "", "", false, false, t, false);
    case("xterm-256color", "", "iTerm.app", "", "", "", "", "", false, false, t, false);
    case("xterm-256color", "", "Apple_Terminal", "", "", "", "", "", false, false, a256, true);
    case("xterm-256color", "", "", "", "7600", "", "", "", false, false, t, false);
    case("xterm-256color", "", "", "", "3405", "", "", "", false, false, a256, true);
    case("xterm-256color", "", "", "", "garbage", "", "", "", false, false, a256, true);
    case("xterm-256color", "", "SomethingNew", "", "", "", "", "", false, false, a256, true);
    // Multiplexers count only their own signals: the outer terminal's variables leak in.
    case("tmux-256color", "", "", "8f2b", "", "", tm, "", false, false, a256, true);
    case("tmux-256color", "", "", "", "7600", "", "", "", false, false, a256, true);
    case("xterm-256color", "", "", "8f2b", "", "", tm, "", false, false, a256, true);
    case("screen-256color", "", "", "", "", "1", "", "", false, false, a256, true);
    case("screen.xterm-256color", "", "", "8f2b", "", "", "", "", false, false, a256, true);
    case("xterm-256color", "", "", "8f2b", "", "", "", "1234.pts-0.host", false, false, a256, true);
    case("xterm-256color", "", "", "", "7600", "", "", "1234.pts-0.host", false, false, a256, true);
    case("screen", "", "", "", "", "", "", "", false, false, a16, true);
    case("tmux-256color", "truecolor", "", "", "", "", tm, "", false, false, t, false);
    // Known-limited TERMs are settled before any inherited variable: terminals started from a capable one.
    case("rxvt-unicode-256color", "", "", "", "7600", "", "", "", false, false, a256, false);
    case("rxvt-unicode", "", "", "8f2b", "", "", "", "", false, false, a16, false);
    case("xterm", "", "", "", "", "3", "", "", false, false, a16, false);
    case("xterm-16color", "truecolor", "", "", "", "", "", "", false, false, a16, false);
    case("linux", "", "", "8f2b", "", "", "", "", false, false, a16, false);
    case("linux", "", "", "", "", "3", "", "", false, false, a16, false);
    case("linux", "truecolor", "", "", "", "", "", "", false, false, a16, false);
    case("eterm-color", "", "", "", "7600", "", "", "", false, false, a16, false);
    case("eterm-color", "", "", "8f2b", "", "", "", "", false, false, a16, false);
    case("vt100", "", "", "8f2b", "", "", "", "", false, false, a16, false);
    case("vt220", "", "vscode", "", "", "", "", "", false, false, a16, false);
    case("ansi", "", "", "", "", "", "", "", false, false, a16, false);
    // An empty TERM (a CI job inside Windows Terminal): nothing to refine, nothing to ask.
    case("", "", "", "8f2b", "", "", "", "", false, false, a16, false);
    // NO_COLOR and TERM=dumb win over everything; a Windows console written through the console API shows 24-bit
    // colour whatever TERM says.
    case("xterm-kitty", "truecolor", "", "8f2b", "", "", "", "", true, false, mono, false);
    case("dumb", "truecolor", "iTerm.app", "8f2b", "", "", "", "", false, true, mono, false);
    case("xterm", "", "", "", "", "", "", "", false, true, t, false);
    case("cygwin", "", "", "", "", "", "", "", true, true, mono, false);
    for index in cases.len {
        assert(loon::color_profile_from(cases[index]) == expected[index]);
        assert(loon::color_check_wanted(cases[index]) == checked[index]);
    }
    assert(loon::color_profile_for("xterm-256color", "") == a256);
    assert(loon_terminal::capabilities_for("", "xterm-256color", "8f2b", "", "").color == t);
    let inside = loon_terminal::capabilities_for("", "linux", "", "", "1");
    assert(inside.name[..] == "linux" && inside.color == a16 && !inside.color_check);
    var sty = loon::TerminalEnvironment { .. };
    sty.term.append("xterm-256color");
    sty.screen.append("1234.pts-0.host");
    var name: u8[>..] = [];
    assert(loon::terminal_name(sty, name) && name == "screen");
    print("Colour profile environment checks passed");
}

// The replies to the colour, win32-input-mode and kitty queries, and what the probe makes of them.
fn probe_replies() {
    var rest: u8[>..] = [];
    var found = loon_terminal::Replies { .. };
    loon_terminal::parse_replies("\x1b[?9001;2$y\x1bP1$r0;38:2::1:2:3m\x1b\\k", found, rest);
    assert(found.win32_mode == 2 && found.true_color && rest == "k");
    found = loon_terminal::Replies { .. };
    rest.clear();
    loon_terminal::parse_replies("\x1bP1$r38;5;16m\x1b\\\x1bP0+r\x1b\\\x1b[?9001;0$y", found, rest);
    assert(found.win32_mode == 0 && !found.true_color && rest.len == 0);
    found = loon_terminal::Replies { .. };
    loon_terminal::parse_replies("\x1bP1+r524742=382F382F38\x1b\\", found, rest);
    assert(found.true_color);

    // A terminal without the kitty protocol that recognises win32-input-mode and keeps 24-bit colour: a session
    // that asked for extended keys gets win32-input-mode, and its profile can be raised.
    let fallback = loon_terminal::capabilities_for("", "xterm-256color", "", "", "");
    assert(fallback.color == loon::ColorProfile.Ansi256 && !fallback.ctrl_enter);
    var opening = options();
    opening.profile = loon::ColorProfile.Ansi256;
    opening.input = loon::InputModes { extended_keys: true, .. };
    assert(loon_terminal::run<loon_test::Session>(opening) { session =>
        var decoder = loon_terminal::EventDecoder { .. };
        assert(loon_test::send(session, "\x1b[?9001;2$y\x1bP1$r0;38:2::1:2:3m\x1b\\\x1b[?62;22c"));
        session.writes.clear();
        let caps = loon_terminal::probe_capabilities(session, decoder, 500, fallback);
        assert(caps.keyboard == loon_terminal::KeyboardProtocol.Win32 && caps.win32_input && caps.keys_established);
        assert(caps.ctrl_enter && caps.ctrl_punctuation);
        assert(caps.true_color_reply && caps.color == loon::ColorProfile.TrueColor);
        assert(session.options.input.win32_keys && session.options.input.extended_keys);
        assert(loon_terminal::upgrade_color(session, caps) && session.options.profile == loon::ColorProfile.TrueColor);
        assert(!loon_terminal::upgrade_color(session, caps));
        true
    });
    // An application's own profile is never raised, even with a reply; nor is anything without one.
    assert(loon_terminal::run<loon_test::Session>(opening) { session =>
        var decoder = loon_terminal::EventDecoder { .. };
        assert(loon_test::send(session, "\x1bP1$r0;38:2::1:2:3m\x1b\\\x1b[?62;22c"));
        let caps = loon_terminal::probe_capabilities(session, decoder, 500, fallback);
        session.options.profile = loon::ColorProfile.Ansi16;
        assert(caps.true_color_reply && !loon_terminal::upgrade_color(session, caps));
        session.options.profile = loon::ColorProfile.Ansi256;
        var guessed = caps;
        guessed.true_color_reply = false;
        assert(!loon_terminal::upgrade_color(session, guessed));
        true
    });
    // DECRQM: 3 (permanently set) is on without asking for it; 4, 0 and unknown states are not available.
    for state in ["3", "4", "0", "7"] {
        assert(loon_terminal::run<loon_test::Session>(opening) { session =>
            var decoder = loon_terminal::EventDecoder { .. };
            var reply: u8[>..] = [];
            reply.append("\x1b[?9001;");
            reply.append(state);
            reply.append("$y\x1b[?62;22c");
            assert(loon_test::send(session, reply));
            let caps = loon_terminal::probe_capabilities(session, decoder, 500, fallback);
            let on = state == "3";
            assert(caps.win32_input == on && (caps.keyboard == loon_terminal::KeyboardProtocol.Win32) == on);
            assert(!session.options.input.win32_keys);
            true
        });
    }
    // A terminal that answers only the device attributes: Legacy keys, settled by the reply.
    assert(loon_terminal::run<loon_test::Session>(options()) { session =>
        var decoder = loon_terminal::EventDecoder { .. };
        assert(loon_test::send(session, "\x1b[?1;2c"));
        let caps = loon_terminal::probe_capabilities(session, decoder, 500, fallback);
        assert(caps.keyboard == loon_terminal::KeyboardProtocol.Legacy && caps.keys_established && !caps.ctrl_enter);
        assert(!caps.true_color_reply && caps.color == loon::ColorProfile.Ansi256 && !session.options.input.win32_keys);
        true
    });
    // The colour check is not asked where the environment already promises 24-bit colour.
    assert(loon_terminal::run<loon_test::Session>(options()) { session =>
        var decoder = loon_terminal::EventDecoder { .. };
        assert(loon_test::send(session, "\x1b[?1;2c"));
        let caps = loon_terminal::probe_capabilities(session, decoder, 500, loon_terminal::capabilities_for("", "xterm-kitty", "", "", "1"));
        assert(find(session.writes, "\x1bP$qm") < 0 && caps.color == loon::ColorProfile.TrueColor);
        true
    });
    var bytes: u8[>..] = [];
    loon::ansi_input_modes(loon::InputModes { extended_keys: true, win32_keys: true, .. }, true, bytes);
    assert(bytes == "\x1b[>3u\x1b[?9001h");
    bytes.clear();
    loon::ansi_input_modes(loon::InputModes { extended_keys: true, win32_keys: true, .. }, false, bytes);
    assert(bytes == "\x1b[<u\x1b[?9001l");
    print("Probe reply checks passed");
}

fn main() {
    color_profiles();
    probe_replies();
    interrupts();
    nested_trap();
    keyboard_interrupt();
    replies();
    capabilities();
    probe();
    input_modes();
    processes();
    tracker();
    painted_profile();
    print("Terminal session checks passed");
}
