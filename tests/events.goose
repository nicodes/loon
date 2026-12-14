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

fn key(code: loon_terminal::KeyCode, scalar: i64 = 0, modifiers: loon_terminal::Modifiers = loon_terminal::Modifiers { .. },
       action: loon_terminal::KeyAction = loon_terminal::KeyAction.Press, number: i32 = 0) -> loon_terminal::Event {
    return loon_terminal::Event.Key { loon_terminal::Key { code: code, scalar: scalar, number: number, modifiers: modifiers, action: action } };
}

// Windows console key records and win32-input-mode reports, and the legacy line feed.
fn console_keys() {
    let ctrl = loon_terminal::Modifiers { control: true, .. };
    let ctrl_shift = loon_terminal::Modifiers { control: true, shift: true, .. };
    let alt = loon_terminal::Modifiers { alt: true, .. };
    let shift = loon_terminal::Modifiers { shift: true, .. };
    let character = loon_terminal::KeyCode.Character;
    // Ctrl+Enter types a line feed and Ctrl+Shift+Enter too, but the key code says Enter.
    expect(loon_terminal::console_key_event(0x0d, 10, true, 0x08), key(loon_terminal::KeyCode.Enter, 0, ctrl));
    expect(loon_terminal::console_key_event(0x0d, 10, true, 0x18), key(loon_terminal::KeyCode.Enter, 0, ctrl_shift));
    expect(loon_terminal::console_key_event(0x4a, 10, true, 0x08), key(character, 'j', ctrl));
    // Keys that type nothing with Ctrl: the key's own character.
    expect(loon_terminal::console_key_event(0xbe, 0, true, 0x08), key(character, '.', ctrl));
    expect(loon_terminal::console_key_event(0xbf, 0, true, 0x04), key(character, '/', ctrl));
    expect(loon_terminal::console_key_event(0x20, 0, true, 0x08), key(character, ' ', ctrl));
    expect(loon_terminal::console_key_event(0xdb, 27, true, 0x08), key(character, '[', ctrl));
    expect(loon_terminal::console_key_event(0x4b, 11, true, 0x08), key(character, 'k', ctrl));
    expect(loon_terminal::console_key_event(0, 3, true, 0x08), key(character, 'c', ctrl));
    expect(loon_terminal::console_key_event(0x4d, 'm', true, 0x02), key(character, 'm', alt));
    expect(loon_terminal::console_key_event(0x31, '1', true, 0x01), key(character, '1', alt));
    // AltGr (Right Alt with Left Ctrl) typing @ is just @.
    expect(loon_terminal::console_key_event(0x51, '@', true, 0x09), key(character, '@'));
    expect(loon_terminal::console_key_event(0x09, 9, true, 0x10), key(loon_terminal::KeyCode.Tab, 0, shift));
    expect(loon_terminal::console_key_event(0x70, 0, true, 0), key(loon_terminal::KeyCode.Function, 0, loon_terminal::Modifiers { .. },
                                                                    loon_terminal::KeyAction.Press, 1));
    expect(loon_terminal::console_key_event(0x7b, 0, false, 0), key(loon_terminal::KeyCode.Function, 0, loon_terminal::Modifiers { .. },
                                                                     loon_terminal::KeyAction.Release, 12));
    expect(loon_terminal::console_key_event(0x26, 0, true, 0x10, 2), key(loon_terminal::KeyCode.Up, 0, shift, loon_terminal::KeyAction.Repeat));
    assert(loon_terminal::console_key_event(0x11, 0, true, 0x08) == loon_terminal::Event.Idle);

    // The same through the decoder, as win32-input-mode reports: a modifier alone is skipped, a surrogate pair joined.
    var parser = loon_terminal::EventDecoder { .. };
    var text: u8[>..] = [];
    assert(loon_terminal::feed_events(parser, "\x1b[17;29;0;1;8;1_\x1b[13;28;10;1;8;1_\x1b[190;52;0;1;8;1_"));
    expect(loon_terminal::next_event(parser, text), key(loon_terminal::KeyCode.Enter, 0, ctrl));
    expect(loon_terminal::next_event(parser, text), key(character, '.', ctrl));
    assert(loon_terminal::feed_events(parser, "\x1b[0;0;55357;1;0;1_\x1b[0;0;56835;1;0;1_\x1b[65;30;97;0;0;1_\x1b[;;;;;_"));
    expect(loon_terminal::next_event(parser, text), key(character, 0x1f603));
    expect(loon_terminal::next_event(parser, text), key(character, 'a', loon_terminal::Modifiers { .. }, loon_terminal::KeyAction.Release));
    assert(loon_terminal::next_event(parser, text) == loon_terminal::Event.Idle);
    // A line feed is Ctrl+J (and Ctrl+Enter in terminals without an extended protocol); a carriage return is Enter.
    assert(loon_terminal::feed_events(parser, "\n\r\x1b\n"));
    expect(loon_terminal::next_event(parser, text), key(character, 'j', ctrl));
    expect(loon_terminal::next_event(parser, text), key(loon_terminal::KeyCode.Enter));
    expect(loon_terminal::next_event(parser, text), key(character, 'j', loon_terminal::Modifiers { control: true, alt: true, .. }));
    print("Console key and win32-input-mode checks passed");
}

// Everything the decoder makes of `bytes` fed in pieces of `step` bytes (all at once for 0), then flushed: "k"
// and the character for each key, "U" for each Unknown, "P" for each paste.
fn decode_all(bytes: const u8[:], step: i64, out: u8[>..]&, decoder: loon_terminal::EventDecoder&) {
    var text: u8[>..] = [];
    var at = 0;
    fn drain(decoder: loon_terminal::EventDecoder&, text: u8[>..]&, out: u8[>..]&, flush: bool) {
        loop {
            let event = loon_terminal::next_event(decoder, text, flush);
            match event {
                Key k => {
                    out.push('k');
                    if k.key.modifiers.alt { out.push('A'); }
                    if k.key.modifiers.control { out.push('C'); }
                    if k.key.code == loon_terminal::KeyCode.Character { push_utf8(out, k.key.scalar); } else { out.push('#'); }
                },
                Unknown => { out.push('U'); },
                Paste => { out.push('P'); out.append(text); out.push('|'); },
                Idle => { return; },
                _ => { out.push('?'); },
            }
        }
    }
    while at < bytes.len {
        let end = if step == 0 { bytes.len } else { min(bytes.len, at + step) };
        assert(loon_terminal::feed_events(decoder, bytes[at..end]));
        drain(decoder, text, out, false);
        at = end;
    }
    drain(decoder, text, out, true);
    drain(decoder, text, out, true);
}

fn decoded(bytes: const u8[:], step: i64 = 0, replies: loon_terminal::ReplyStrings = loon_terminal::ReplyStrings.Expected) -> u8[>..] {
    var decoder = loon_terminal::EventDecoder { replies: replies, .. };
    var out: u8[>..] = [];
    decode_all(bytes, step, out, decoder);
    return out;
}

// Terminal replies are not keys while they are expected: whole, split at every byte, oversized, unterminated,
// cancelled, between typing.
fn replies_not_keys() {
    let off = loon_terminal::ReplyStrings.Off;
    let always = loon_terminal::ReplyStrings.Always;
    let replies = ["\x1bP1$r0;38:2::1:2:3m\x1b\\", "\x1bP0$r\x1b\\", "\x1bP1+r524742=382F382F38\x1b\\", "\x1bP0+r524742\x1b\\",
                   "\x1bP>|WezTerm 20240203\x1b\\", "\x1bP>|xterm(390)\x07", "\x1bP!|00000000\x1b\\", "\x1b]11;rgb:1111/2222/3333\x07",
                   "\x1b]10;rgb:ffff/ffff/ffff\x1b\\", "\x1b]52;c;aGk=\x07", "\x1b_Gi=1;OK\x1b\\", "\x90\x31$r0m\x9c",
                   "\x9d\x311;rgb:0/0/0\x07", "\x9fGi=2;OK\x9c"];
    for reply in replies {
        for step in 0..reply.len + 1 {
            assert(decoded(reply, step) == "U");
            assert(decoded(reply, step, always) == "U");
            var typed: u8[>..] = [];
            typed.append("x");
            typed.append(reply);
            typed.append("y");
            assert(decoded(typed, step) == "kxUky");
        }
    }
    // Not expected (the default): the introducers are the Alt keys, as in v0.6.0, and a reply is keys.
    assert(decoded("\x1bP1$r0m\x1b\\", 0, off) == "kAPk1k$krk0kmkA\\");
    assert(decoded("\x1b]11;x\x07", 3, off) == "kA]k1k1k;kxkCg");
    // SOS and PM never start a string, and an introducer whose next byte is not reply-shaped is the Alt key.
    assert(decoded("\x1bXsos\x1b\\") == "kAXkskokskA\\");
    assert(decoded("\x1b^p") == "kA^kp");
    assert(decoded("\x1bPx\x1b]a\x1b_x\x1bP\x1bQ") == "kAPkxkA]kakA_kxkAPkAQ");
    // Alt with P, ] or _ alone is still the Alt key once the wait is over.
    assert(decoded("\x1bP") == "kAP");
    assert(decoded("\x1b]", 0, off) == "kA]");
    // An oversized reply: one Unknown with its first MAX_STRING bytes, the rest discarded, typing after it kept.
    var big: u8[>..] = [];
    big.append("\x1bP1$r");
    for i in 9000 { big.push('0' + (i % 10) as u8); }
    big.append("m\x1b\\ab");
    assert(decoded(big) == "Ukakb");
    assert(decoded(big, 7) == "Ukakb");
    // Unterminated: at the caller's wait limit (flush) what arrived is one Unknown and the string is over; typing
    // after that is keys.
    var decoder = loon_terminal::EventDecoder { replies: loon_terminal::ReplyStrings.Expected, .. };
    var out: u8[>..] = [];
    decode_all("\x1bP1$r38;2;1", 0, out, decoder);
    assert(out == "U" && decoder.discarding == loon_terminal::Discard.None && !decoder.string_open);
    out.clear();
    decode_all("ab", 0, out, decoder);
    assert(out == "kakb");
    // CAN and SUB cancel a string; an ESC other than ST abandons it, and what it begins is decoded.
    assert(decoded("\x1b]11;rgb\x18ab") == "Ukakb");
    assert(decoded("\x1bP1$r0\x1ab") == "Ukb");
    assert(decoded("\x1bP1$r0;38\x1b[Aq") == "Uk#kq");
    assert(decoded("\x1bP1$r0;38\x1bPx") == "UkAPkx");
    for step in 1..6 { assert(decoded("\x1b]1;\x1b[B", step) == "Uk#"); }
    // Past MAX_STRING the rest is discarded up to its terminator, or MAX_DISCARD bytes when none comes (a caller
    // that never flushes is not stuck); then decoding resumes.
    var text: u8[>..] = [];
    var endless = loon_terminal::EventDecoder { replies: loon_terminal::ReplyStrings.Expected, .. };
    var chunk: u8[>..] = [];
    chunk.append("\x1bP1$r");
    for i in 4096 { chunk.push('0'); }
    assert(loon_terminal::feed_events(endless, chunk));
    assert(loon_terminal::next_event(endless, text) == loon_terminal::Event.Unknown && text.len == 4096);
    assert(endless.discarding == loon_terminal::Discard.String);
    chunk.clear();
    for i in 1024 { chunk.push('0'); }
    for i in 64 {
        assert(loon_terminal::feed_events(endless, chunk));
        assert(loon_terminal::next_event(endless, text) == loon_terminal::Event.Idle);
    }
    assert(endless.discarding == loon_terminal::Discard.None);
    assert(loon_terminal::feed_events(endless, "q"));
    let q: loon_terminal::Event = loon_terminal::Event.Key { loon_terminal::Key { code: loon_terminal::KeyCode.Character, scalar: 'q', .. } };
    assert(loon_terminal::next_event(endless, text) == q);
    // The tail of an oversized string is swallowed up to its terminator, which may come split.
    var cut = loon_terminal::EventDecoder { replies: loon_terminal::ReplyStrings.Expected, discarding: loon_terminal::Discard.String, .. };
    assert(loon_terminal::feed_events(cut, "erm 2024\x1b"));
    assert(loon_terminal::next_event(cut, text) == loon_terminal::Event.Idle);
    assert(loon_terminal::feed_events(cut, "\\q"));
    assert(loon_terminal::next_event(cut, text) == q);
    // The device attributes reply ends Expected: Alt+P with a digit after it is keys again. Always stays.
    var sentinel = loon_terminal::EventDecoder { .. };
    loon_terminal::expect_replies(sentinel);
    out.clear();
    decode_all("\x1bP1$r0m\x1b\\\x1b[?62;22c\x1bP1", 0, out, sentinel);
    assert(out == "UUkAPk1" && sentinel.replies == loon_terminal::ReplyStrings.Off);
    var reading = loon_terminal::EventDecoder { replies: always, .. };
    out.clear();
    decode_all("\x1b[?62c\x1b]52;c;YQ==\x07", 0, out, reading);
    assert(out == "UU" && reading.replies == always);
    loon_terminal::stop_expecting_replies(reading);
    assert(reading.replies == always);
    // A string already open runs to its end when replies stop being expected meanwhile.
    var open = loon_terminal::EventDecoder { .. };
    loon_terminal::expect_replies(open);
    assert(loon_terminal::feed_events(open, "\x1bP>|kit"));
    assert(loon_terminal::next_event(open, text) == loon_terminal::Event.Idle && open.string_open);
    loon_terminal::stop_expecting_replies(open);
    assert(loon_terminal::feed_events(open, "ty\x1b\\z"));
    assert(loon_terminal::next_event(open, text) == loon_terminal::Event.Unknown && text == "\x1bP>|kitty\x1b\\");
    // A control sequence longer than MAX_SEQUENCE (a win32-input-mode report among them) is one Unknown.
    var long: u8[>..] = [];
    long.append("\x1b[");
    for i in 100 { long.append("1;"); }
    long.append("1_z");
    assert(decoded(long, 0, off) == "Ukz");
    assert(decoded(long, 5, off) == "Ukz");
    // Line feed as Enter, for callers that ask for it.
    var lines = loon_terminal::EventDecoder { line_feed_enter: true, .. };
    out.clear();
    decode_all("a\nb", 0, out, lines);
    assert(out == "kak#kb");
    assert(decoded("a\nb", 0, off) == "kakCjkb");
    // A paste whose text came as win32-input-mode key reports gives the characters.
    assert(decoded("\x1b[200~\x1b[65;30;72;1;16;1_\x1b[65;30;72;0;16;1_\x1b[73;23;105;1;0;1_\x1b[13;28;13;1;0;1_\x1b[201~", 0, off)
           == "PHi\r|");
    // A lone high surrogate does not join a low one after another key.
    assert(decoded("\x1b[0;0;55357;1;0;1_\x1b[65;30;97;1;0;1_\x1b[0;0;56835;1;0;1_", 0, off) == "ka");
    print("Reply, overlong sequence and paste decoding checks passed");
}

// What `read_event` makes of `chunks`, each sent `at` milliseconds after the start, with real waits: "k" and the
// character for each key (as `decode_all`), "U" for each Unknown. `first` is when the first event came, in ms.
fn timed(at: const i64[:], chunks: const u8[:][:], replies: loon_terminal::ReplyStrings, first: i64&,
         replies_ms: i64 = 0) -> u8[>..] {
    var session = loon_test::Session { .. };
    assert(loon_terminal::open(session));
    var decoder = loon_terminal::EventDecoder { replies: replies, .. };
    let start = clock_ns();
    if replies_ms > 0 { decoder.replies_until = start + replies_ms * 1000000; }
    var out:  u8[>..] = [];
    var text: u8[>..] = [];
    var next = 0;
    first = -1;
    loop {
        let now = (clock_ns() - start) / 1000000;
        if next < chunks.len && now >= at[next] {
            assert(loon_test::send(session, chunks[next]));
            next++;
        }
        let event = loon_terminal::read_event(session, decoder, text, 0);
        if event != loon_terminal::Event.Idle && first < 0 { first = (clock_ns() - start) / 1000000; }
        match event {
            Key k => {
                out.push('k');
                if k.key.modifiers.alt { out.push('A'); }
                if k.key.modifiers.control { out.push('C'); }
                if k.key.code == loon_terminal::KeyCode.Character { push_utf8(out, k.key.scalar); } else { out.push('#'); }
            },
            Unknown => { out.push('U'); },
            Idle => {
                if next == chunks.len && decoder.consumed == decoder.bytes.len && decoder.discarding == loon_terminal::Discard.None
                    && !decoder.string_open { break; }
            },
            _ => { out.push('?'); },
        }
        assert(now < at[at.len - 1] + 5000);
        sleep_ms(2);
    }
    assert(loon_terminal::close(session));
    return out;
}

// Honest typing is never lost and keeps its order, with replies expected or not; what an expected reply split by
// a slow link or a late one does.
fn typing_timed() {
    let modes = [loon_terminal::ReplyStrings.Off, loon_terminal::ReplyStrings.Expected];
    var first: i64 = 0;
    for mode in modes {
        // Alt+P then x 20 ms later, then y and z 100 ms apart.
        assert(timed([0, 20, 120, 220], ["\x1bP", "x", "y", "z"], mode, first) == "kAPkxkykz");
        // Alt+P then Alt+Q, then z.
        assert(timed([0, 30, 330], ["\x1bP", "\x1bQ", "z"], mode, first) == "kAPkAQkz");
        // Alt+] then six letters 150 ms apart.
        assert(timed([0, 20, 170, 320, 470, 620, 770], ["\x1b]", "a", "b", "c", "d", "e", "f"], mode, first) == "kA]kakbkckdkekf");
        // Escape, then P 10 ms later (Alt+P to every terminal parser), then q and "hello" in a modal editor.
        assert(timed([0, 10, 40, 80], ["\x1b", "P", "q", "hello"], mode, first) == "kAPkqkhkeklklko");
        // A held Alt+P repeating every 30 ms.
        assert(timed([0, 30, 60, 90, 120, 150], ["\x1bP", "\x1bP", "\x1bP", "\x1bP", "\x1bP", "\x1bP"], mode, first)
               == "kAPkAPkAPkAPkAPkAP");
        // Alt+_ then Alt+x quickly, and a paste without bracketing with ESC ] inside.
        assert(timed([0, 5], ["\x1b_", "\x1bx"], mode, first) == "kA_kAx");
        assert(timed([0], ["a\x1b]b c"], mode, first) == "kakA]kbk kc");
    }
    let expected = loon_terminal::ReplyStrings.Expected;
    // Expected, a reply split after its introducer by a slow link (100 and 400 ms) is still one reply.
    assert(timed([0, 100, 700], ["\x1bP", "1$r0m\x1b\\", "k"], expected, first) == "Ukk");
    assert(timed([0, 400, 1000], ["\x1b]", "11;rgb:0/0/0\x07", "k"], expected, first) == "Ukk");
    // Expected, Alt+P alone arrives after the quiet wait (500 ms) instead of the 50 ms escape wait.
    assert(timed([0], ["\x1bP"], expected, first) == "kAP" && first >= 450);
    assert(timed([0, 10], ["\x1b", "P"], loon_terminal::ReplyStrings.Off, first) == "kAP" && first < 400);
    // Expected, an unterminated reply: bytes within the quiet wait join it (a and b), it ends 500 ms after the last
    // one, and c is a key.
    assert(timed([0, 100, 300, 900], ["\x1bP1$r38", "a", "b", "c"], expected, first) == "Ukc");
    // Typing cannot keep a string open: it ends STRING_LIMIT_NS (2 s) after it began; what follows is keys.
    let kept = timed([0, 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000, 1100, 1200, 1300, 1400, 1500, 1600, 1700, 1800, 1900, 2000, 2100, 2200, 2300, 2400, 2500, 2600, 2700, 2800],
                     ["\x1bP1$r", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a"], expected, first);
    // 28 a's from 100 ms to 2.8 s: those up to about 2 s join the string, the 7 or so after it are keys.
    assert(kept.len % 2 == 1 && kept[0] == 'U' && kept.len - 1 >= 2 * 5 && kept.len - 1 <= 2 * 10);
    for i in (kept.len - 1) / 2 { assert(kept[1 + 2 * i..3 + 2 * i] == "ka"); }
    // Known leaks, documented: a reply that arrives after `replies_until` passed is keys, as in v0.6.0 ...
    assert(timed([300], ["\x1bP1$r0m\x1b\\"], expected, first, 200) == "kAPk1k$krk0kmkA\\");
    // ... and so is one that trickles in a byte every 600 ms, slower than the quiet wait.
    assert(timed([0, 600, 1200], ["\x1bP", "1", "$"], expected, first) == "kAPk1k$");
    print("Timed typing and reply checks passed");
}

fn main() {
    keys();
    console_keys();
    replies_not_keys();
    typing_timed();
    reports();
    simulation();
    fragmented_session_input();
    runtime();
    runtime_fairness();
    runtime_effects();
    runtime_view_handoff();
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

struct Fairness { messages: i32 = 0, keys: i32 = 0 }

fn fairness_update(model: Fairness&, context: loon_terminal::EventLoop&, event: loon_terminal::Event,
    _payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Message message => {
            model.messages++;
            assert(model.messages <= 2 && message.id == 1);
            loon_terminal::post(context, 1);
            return loon_terminal::LoopAction.Wait;
        },
        Key key => {
            model.keys++;
            assert(model.messages == model.keys);
            if key.key.scalar == 'q' { return loon_terminal::LoopAction.Quit; }
            assert(key.key.scalar == 'a');
            return loon_terminal::LoopAction.Wait;
        },
        _ => { return loon_terminal::LoopAction.Fail; },
    }
}

fn fairness_paint(_model: const Fairness&, frame: loon::Frame&) {
    loon::text(frame, frame.area, 0, 0, "Busy");
}

fn runtime_fairness() {
    var context = loon_terminal::EventLoop { .. };
    var model = Fairness { .. };
    loon_terminal::post(context, 1);
    let options = loon::TerminalOptions { size: loon::TerminalSize { 12, 4 }, .. };
    assert(loon_terminal::run<loon_test::Session>(options) { session =>
        assert(loon_test::send(session, "aq"));
        loon_terminal::run_loop(session, model, context, fairness_update, fairness_paint)
    });
    assert(model.messages == 2 && model.keys == 2);
}

struct EffectValue { count: i32 }
struct EffectModel { keys: i32 = 0, count: i32 = 0 }
var effect_polls = 0;

fn test_poll() -> loon_terminal::EffectCompletion<EffectValue> {
    effect_polls++;
    if effect_polls == 2 {
        return loon_terminal::EffectCompletion<EffectValue>.Ready { EffectValue { 23 } };
    }
    return loon_terminal::EffectCompletion<EffectValue>.Pending;
}

fn effect_update(model: EffectModel&, _context: loon_terminal::EventLoop&, event: loon_terminal::AppEvent<EffectValue>,
    _payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Effect completion => {
            assert(model.keys == 1 && model.count == 0);
            model.count = completion.value.count;
            return loon_terminal::LoopAction.Draw;
        },
        Terminal source => {
            match source.event {
                Key pressed => {
                    model.keys++;
                    if pressed.key.scalar == 'q' { return loon_terminal::LoopAction.Quit; }
                    return loon_terminal::LoopAction.Wait;
                },
                _ => { return loon_terminal::LoopAction.Fail; },
            }
        },
    }
}

fn effect_paint(_model: const EffectModel&, frame: loon::Frame&) {
    loon::text(frame, frame.area, 0, 0, "Effects");
}

fn runtime_effects() {
    var model = EffectModel { .. };
    var context = loon_terminal::EventLoop { .. };
    assert(loon_terminal::run<loon_test::Session>() { session =>
        assert(loon_test::send(session, "aq"));
        loon_terminal::run_effects<EffectValue>(session, model, context, test_poll, effect_update, effect_paint)
    });
    assert(model.keys == 2 && model.count == 23);
}

fn view_update(view: i32&, _context: loon_terminal::EventLoop&, event: loon_terminal::Event,
    _payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Key pressed => {
            if view == 0 {
                assert(pressed.key.code == loon_terminal::KeyCode.Enter);
                view = 1;
                return loon_terminal::LoopAction.Quit;
            }
            if view == 1 {
                assert(pressed.key.code == loon_terminal::KeyCode.Right);
                view = 2;
                return loon_terminal::LoopAction.Draw;
            }
            assert(view == 2 && pressed.key.code == loon_terminal::KeyCode.Left);
            view = 3;
            return loon_terminal::LoopAction.Quit;
        },
        _ => { return loon_terminal::LoopAction.Fail; },
    }
}

fn view_effect(model: i32&, context: loon_terminal::EventLoop&, event: loon_terminal::AppEvent<bool>,
    payload: const u8[:]) -> loon_terminal::LoopAction {
    return match event {
        Terminal input => view_update(model, context, input.event, payload),
        Effect _ => loon_terminal::LoopAction.Fail,
    };
}

fn view_poll() -> loon_terminal::EffectCompletion<bool> { return loon_terminal::EffectCompletion<bool>.Pending; }

fn view_paint(view: const i32&, frame: loon::Frame&) {
    loon::text(frame, frame.area, 0, 0, if view == 0 { "First view" } else { "Second view" });
}

fn runtime_view_handoff() {
    var decoder = loon_terminal::EventDecoder { .. };
    var display = loon::Frame { .. };
    var first = loon_terminal::EventLoop { .. };
    var second = loon_terminal::EventLoop { .. };
    var view: i32 = 0;
    assert(loon_terminal::run<loon_test::Session>() { session =>
        assert(loon_test::send(session, "\r\x1b[C\x1b["));
        assert(loon_terminal::run_loop(session, view, first, decoder, display, view_update, view_paint));
        assert(view == 1 && loon::glyph_at(display, 0, 0) == "F");
        assert(loon_test::send(session, "D"));
        assert(loon_terminal::set_timer(second, 1, 1000));
        assert(loon_terminal::run_effects<bool>(session, view, second, decoder, display, view_poll, view_effect, view_paint));
        view == 3 && loon::glyph_at(display, 0, 0) == "S"
    });
}
