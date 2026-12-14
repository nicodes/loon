namespace loon_terminal;

import .ansi;
import .events;
import .interrupt;
import os;
import std;
import src.core.frame;
import src.core.layout;

fn open<Session>(session: Session&, options: loon::TerminalOptions = loon::TerminalOptions { .. }) -> bool {
    return session.open(options);
}

fn close<Session>(session: Session&) -> bool {
    return session.close();
}

fn area<Session>(session: const Session&) -> loon::Rect {
    return loon::viewport_area(session.options.viewport, session.options.size);
}

// Change which mouse, focus, paste and keyboard modes are on while the session runs.
fn set_input<Session>(session: Session&, modes: loon::InputModes) -> bool {
    return session.set_input(modes);
}

fn refresh_size<Session>(session: Session&) -> bool {
    return session.refresh_size();
}

fn input<Session>(session: Session&, out: u8[>..]&, timeout_ms: i32 = 100) -> loon::Input {
    return session.input(out, timeout_ms);
}

// When `read_event` stops waiting for more of what the decoder holds and decodes it as it is (`flush`):
// - an open reply string: once the input has been quiet for STRING_QUIET_NS, or STRING_LIMIT_NS after it began;
// - an overlong sequence being discarded: once the input has been quiet for STRING_QUIET_NS;
// - a lone reply introducer while replies are expected: after STRING_QUIET_NS, so a reply split after it on a slow
//   link is still read as one;
// - any other ESC, or a partial character: after 50 ms (the escape timeout).
// 0 when nothing is waiting.
fn detail_escape_deadline(decoder: EventDecoder&, now: i64) -> i64 {
    let bytes = decoder.bytes[decoder.consumed..];
    let start = if decoder.pasting || bytes.len == 0 { 0 } else { detail_string_start(bytes, false, detail_reply_mode(decoder)) };
    if decoder.discarding == Discard.String || start > 0 {
        if decoder.string_until == 0 { decoder.string_until = now + STRING_LIMIT_NS; }
        if decoder.escape_deadline == 0 { decoder.escape_deadline = min(now + STRING_QUIET_NS, decoder.string_until); }
    } else if decoder.discarding == Discard.Sequence || start < 0 {
        if decoder.escape_deadline == 0 { decoder.escape_deadline = now + STRING_QUIET_NS; }
    } else if decoder.pasting || bytes.len == 0 || bytes[0] != 27 {
        decoder.escape_deadline = 0;
    } else if decoder.escape_deadline == 0 {
        decoder.escape_deadline = now + 50000000;
    }
    return decoder.escape_deadline;
}

// Ctrl+C is an ordinary key while a terminal is in raw mode, on every system. Unless interrupts are Off
// it is the interruption other systems deliver as a signal: the key is consumed and recorded, so
// `run_loop` stops (Quit) or `read_event` reports it once (Report). A second Ctrl+C before the first has
// been cleared reaches the application as a key, so it can still end a program that ignores the first.
fn detail_keyboard_interrupt<Session>(session: Session&, event: Event) -> Event {
    if session.options.interrupts == loon::InterruptMode.Off { return event; }
    match event {
        Key key => {
            let modifiers = key.key.modifiers;
            if key.key.code != KeyCode.Character || !modifiers.control || modifiers.alt || key.key.scalar != 'c' { return event; }
            if key.key.action == KeyAction.Release { return Event.Idle; }
            if session.detail_pending() != 0 { return event; }
            session.detail_request(1);
            return Event.Idle;
        },
        _ => { return event; },
    }
}

fn read_event<Session>(session: Session&, decoder: EventDecoder&, text: u8[>..]&, timeout_ms: i32 = 100) -> Event {
    let deadline = clock_ns() + max(timeout_ms as i64, 0) * 1000000;
    var bytes: u8[>..] = [];
    var read_once = false;
    loop {
        if session.options.interrupts == loon::InterruptMode.Report {
            let kind = kind_of(session.detail_take());
            if kind != Interruption.None { return Event.Interrupt { kind }; }
        }
        if decoder.replies == ReplyStrings.Expected && decoder.replies_until > 0 && clock_ns() >= decoder.replies_until {
            stop_expecting_replies(decoder);
        }
        let decoded = next_event(decoder, text);
        let event = detail_keyboard_interrupt(session, decoded);
        if event != decoded {
            if session.options.interrupts == loon::InterruptMode.Report { continue; }
            return Event.Idle;
        }
        if event != Event.Idle { return event; }
        let now = clock_ns();
        let escape_at = detail_escape_deadline(decoder, now);
        if read_once && now >= deadline { return Event.Idle; }
        let wake = if escape_at > 0 { min(deadline, escape_at) } else { deadline };
        let wait = (max(0, wake - now) + 999999) / 1000000;
        match session.input(bytes, min(wait, 2147483647) as i32) {
            Timeout => {
                if escape_at > 0 && clock_ns() >= escape_at { return next_event(decoder, text, true); }
                return Event.Idle;
            },
            Closed => {
                let remaining = next_event(decoder, text, true);
                return if remaining == Event.Idle { Event.Closed } else { remaining };
            },
            Error => { return Event.Error; },
            Resized => { return Event.Resize { session.options.size }; },
            Data => {
                if !feed_events(decoder, bytes) {
                    decoder.bytes.clear();
                    decoder.consumed = 0;
                    decoder.pasting = false;
                    decoder.paste_scan = 0;
                    decoder.escape_deadline = 0;
                    decoder.discarding = Discard.None;
                    decoder.string_open = false;
                    decoder.string_until = 0;
                    return Event.Error;
                }
                // Each byte of an open reply string restarts its quiet wait.
                if decoder.discarding != Discard.None || decoder.string_until != 0 { decoder.escape_deadline = 0; }
                read_once = true;
            },
        }
    }
}

fn show<Session>(session: Session&, display: loon::Frame&, frame: const loon::Frame&) -> bool {
    if !session.active { return false; }
    var bytes: u8[>..] = [];
    if !loon::stage_frame(session.presentation, display, frame, session.options, bytes) { return false; }
    if bytes.len == 0 { return true; }
    if !session.detail_write(bytes) {
        session.presentation.known = false;
        return false;
    }
    loon::commit_frame(session.presentation, display, frame, session.options);
    return true;
}

fn run<Session, Use: fn(Session&) -> bool>(options: loon::TerminalOptions = loon::TerminalOptions { .. }) -> bool {
    var session = Session { .. };
    if !session.open(options) { return false; }
    defer { if session.active { session.close(); } }
    let completed = Use(session);
    let restored = session.close();
    return completed && restored;
}

fn draw<Session, Paint: fn(loon::Frame&)>(session: Session&, display: loon::Frame&, frame: loon::Frame&) -> bool {
    return try_draw(session, display, frame) { view =>
        Paint(view);
        true
    };
}

fn try_draw<Session, Paint: fn(loon::Frame&) -> bool>(session: Session&, display: loon::Frame&, frame: loon::Frame&) -> bool {
    if !session.active { return false; }
    let view = area(session);
    if !loon::begin(frame, view.width, view.height) { return false; }
    return Paint(frame) && show(session, display, frame);
}

// Repaint the last displayed frame below the inserted rows.
fn insert_before<Session, Paint: fn(loon::Frame&)>(session: Session&, display: const loon::Frame&, height: i32) -> bool {
    if !session.active || session.options.viewport.mode != loon::ViewportMode.Inline || height <= 0 { return false; }
    let view = area(session);
    if display.area != view { return false; }
    var log = loon::Frame { .. };
    if !loon::begin(log, view.width, height) { return false; }
    Paint(log);
    var bytes: u8[>..] = [];
    if !loon::ansi_insert_before(session.options, log, display, bytes) { return false; }
    let written = session.detail_write(bytes);
    if !written { session.presentation.known = false; }
    return written;
}

// End is exclusive. A positive row count scrolls up and a negative one scrolls down.
fn scroll_region<Session>(session: Session&, start: i32, end: i32, rows: i32) -> bool {
    if !session.active { return false; }
    var bytes: u8[>..] = [];
    if !loon::ansi_scroll_region(session.options, start, end, rows, bytes) { return false; }
    if bytes.len == 0 { return true; }
    session.presentation.known = false;
    return session.detail_write(bytes);
}
