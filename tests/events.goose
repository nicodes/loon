import loon from "..";
import os;

fn expect(actual: loon_terminal::Event, expected: loon_terminal::Event) { assert(actual == expected); }

fn keys() {
    var parser = loon_terminal::EventDecoder { .. };
    var text: u8[>..] = [];
    assert(loon_terminal::feed_events(parser, "\x1b[1;"));
    assert(loon_terminal::next_event(parser, text) == loon_terminal::Event.Idle);
    assert(loon_terminal::feed_events(parser, "6A\x03\xF0\x9F"));
    let up = loon_terminal::Key { code: loon_terminal::KeyCode.Up, modifiers: loon_terminal::Modifiers { shift: true, control: true, .. }, .. };
    expect(loon_terminal::next_event(parser, text), loon_terminal::Event.Key { up });
    let control = loon_terminal::Key { code: loon_terminal::KeyCode.Character, scalar: 'c', modifiers: loon_terminal::Modifiers { control: true, .. }, .. };
    expect(loon_terminal::next_event(parser, text), loon_terminal::Event.Key { control });
    assert(loon_terminal::next_event(parser, text) == loon_terminal::Event.Idle);
    assert(loon_terminal::feed_events(parser, "\x98\x83\x1b"));
    let emoji = loon_terminal::Key { code: loon_terminal::KeyCode.Character, scalar: 0x1f603, .. };
    expect(loon_terminal::next_event(parser, text), loon_terminal::Event.Key { emoji });
    assert(loon_terminal::next_event(parser, text) == loon_terminal::Event.Idle);
    let escape = loon_terminal::Key { loon_terminal::KeyCode.Escape, .. };
    expect(loon_terminal::next_event(parser, text, true), loon_terminal::Event.Key { escape });
    let released = loon_terminal::Key { code: loon_terminal::KeyCode.Character, scalar: 'b', action: loon_terminal::KeyAction.Release, .. };
    assert(loon_terminal::feed_events(parser, "\x1b[98;1:3u"));
    expect(loon_terminal::next_event(parser, text), loon_terminal::Event.Key { released });
    assert(loon_terminal::feed_events(parser, "\x1b[1;5:2D\x1b[27;5;97~"));
    let repeated = loon_terminal::Key { code: loon_terminal::KeyCode.Left, modifiers: control.modifiers, action: loon_terminal::KeyAction.Repeat, .. };
    expect(loon_terminal::next_event(parser, text), loon_terminal::Event.Key { repeated });
    let modified = loon_terminal::Key { code: loon_terminal::KeyCode.Character, scalar: 'a', modifiers: control.modifiers, .. };
    expect(loon_terminal::next_event(parser, text), loon_terminal::Event.Key { modified });
}

fn reports() {
    var parser = loon_terminal::EventDecoder { .. };
    var text: u8[>..] = [];
    assert(loon_terminal::feed_events(parser, "\x1b[I\x1b[<68;3;2M\x1b[200~a\x1b[A\x1b[20"));
    expect(loon_terminal::next_event(parser, text), loon_terminal::Event.Focus { true });
    let mouse = loon_terminal::Mouse { 2, 1, loon_terminal::MouseAction.Scroll, loon_terminal::MouseButton.WheelUp,
                                      loon_terminal::Modifiers { shift: true, .. } };
    expect(loon_terminal::next_event(parser, text), loon_terminal::Event.Mouse { mouse });
    assert(loon_terminal::next_event(parser, text, true) == loon_terminal::Event.Idle);
    assert(loon_terminal::feed_events(parser, "1~\x1b[8;24;80t\x1b[?99z"));
    assert(loon_terminal::next_event(parser, text) == loon_terminal::Event.Paste && text == "a\x1b[A");
    expect(loon_terminal::next_event(parser, text), loon_terminal::Event.Resize { loon::TerminalSize { 80, 24 } });
    assert(loon_terminal::next_event(parser, text) == loon_terminal::Event.Unknown && text == "\x1b[?99z");
    assert(loon_terminal::next_event(parser, text) == loon_terminal::Event.Idle && text.len == 0);
}

fn simulation() {
    var display = loon::Frame { .. };
    var frame = loon::Frame { .. };
    var parser = loon_terminal::EventDecoder { .. };
    var text: u8[>..] = [];
    let options = loon::TerminalOptions { size: loon::TerminalSize { 6, 2 }, .. };
    assert(loon_terminal::run<loon_test::Session>(options) { session =>
        assert(loon_test::resize(session, loon_test::WindowSize { loon::TerminalSize { 4, 2 }, 32, 24 }));
        assert(loon_test::window_size(session).pixel_width == 32);
        assert(loon_test::send(session, "\x1b[B"));
        expect(loon_terminal::read_event(session, parser, text, 0), loon_terminal::Event.Resize { loon::TerminalSize { 4, 2 } });
        expect(loon_terminal::read_event(session, parser, text, 0), loon_terminal::Event.Key { loon_terminal::Key { loon_terminal::KeyCode.Down, .. } });
        assert(loon_terminal::draw(session, display, frame) { view =>
            loon::text(view, view.area, 0, 0, "AB界");
            loon::set_cursor(view, 1, 0);
        });
        loon_test::assert_frame_lines(display, ["AB界", "    "]);
        loon_test::assert_cursor(display, loon::Cursor { 1, 0, true });
        assert(!loon_terminal::try_draw(session, display, frame) { view =>
            loon::text(view, view.area, 0, 0, "Skip");
            false
        });
        loon_test::assert_frame_lines(display, ["AB界", "    "]);
        var history = loon::Scrollback { .. };
        loon::scroll_up(display, 1, history);
        loon_test::assert_scrollback_lines(history, ["AB界"]);
        true
    });
}

fn fragmented_session_input() {
    var session = loon_test::Session { .. };
    var parser = loon_terminal::EventDecoder { .. };
    var text: u8[>..] = [];
    assert(loon_terminal::open(session));
    assert(loon_test::send(session, "\xC3"));
    assert(loon_terminal::read_event(session, parser, text, 0) == loon_terminal::Event.Idle);
    assert(loon_terminal::read_event(session, parser, text, 0) == loon_terminal::Event.Idle);
    assert(loon_test::send(session, "\xA9"));
    let accent = loon_terminal::Key { code: loon_terminal::KeyCode.Character, scalar: 0xe9, .. };
    expect(loon_terminal::read_event(session, parser, text, 0), loon_terminal::Event.Key { accent });
    assert(loon_test::send(session, "\x1b"));
    assert(loon_terminal::read_event(session, parser, text, 0) == loon_terminal::Event.Idle);
    assert(loon_test::send(session, "[B"));
    let down = loon_terminal::Key { loon_terminal::KeyCode.Down, .. };
    expect(loon_terminal::read_event(session, parser, text, 0), loon_terminal::Event.Key { down });
    assert(loon_test::send(session, "\x1b"));
    assert(loon_terminal::read_event(session, parser, text, 0) == loon_terminal::Event.Idle);
    parser.escape_deadline = clock_ns();
    let escape = loon_terminal::Key { loon_terminal::KeyCode.Escape, .. };
    expect(loon_terminal::read_event(session, parser, text, 0), loon_terminal::Event.Key { escape });
    assert(loon_terminal::close(session));
}

fn main() {
    keys();
    reports();
    simulation();
    fragmented_session_input();
    runtime();
    print("Terminal event and headless session checks passed");
}

fn runtime_update(model: i32&, context: loon_terminal::EventLoop&, event: loon_terminal::Event, payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Message message => {
            assert(message.id == 1 && payload == "queued");
            model += 1;
            loon_terminal::set_timer(context, 4, 0, false, 0);
            return loon_terminal::LoopAction.Draw;
        },
        Tick tick => {
            assert(tick.id == 4 && model == 1);
            return loon_terminal::LoopAction.Quit;
        },
        _ => { return loon_terminal::LoopAction.Fail; },
    }
}

fn runtime_paint(model: const i32&, frame: loon::Frame&) {
    assert(model == 0 || model == 1);
    loon::text(frame, frame.area, 0, 0, "Queued work");
}

fn runtime() {
    var context = loon_terminal::EventLoop { .. };
    var count: i32 = 0;
    loon_terminal::post(context, 1, "queued");
    let options = loon::TerminalOptions { size: loon::TerminalSize { 12, 4 }, .. };
    assert(loon_terminal::run<loon_test::Session>(options) { session =>
        loon_terminal::run_loop(session, count, context, runtime_update, runtime_paint)
    });
    assert(count == 1);
}
