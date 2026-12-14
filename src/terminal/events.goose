namespace loon_terminal;

import .ansi;
import src.core.text;
import std;

enum KeyCode { Character, Escape, Enter, Tab, Backspace, Up, Down, Left, Right, Home, End, Insert, Delete, PageUp, PageDown, Function }
enum KeyAction { Press, Repeat, Release }

struct Modifiers { shift: bool = false, alt: bool = false, control: bool = false, super_key: bool = false }
struct Key {
    code:      KeyCode,
    scalar:    i64       = 0,
    number:    i32       = 0,
    modifiers: Modifiers = Modifiers { .. },
    action:    KeyAction = KeyAction.Press,
}

enum MouseAction { Press, Release, Move, Scroll }
enum MouseButton { None, Left, Middle, Right, WheelUp, WheelDown, WheelLeft, WheelRight }
struct Mouse {
    x:         i32,
    y:         i32,
    action:    MouseAction,
    button:    MouseButton,
    modifiers: Modifiers = Modifiers { .. },
}

enum Interruption { None, Interrupt, Terminate, Hangup, Break }

// `Interrupt` reports a process interruption once (see `loon::InterruptMode`).
enum Event { Idle, Closed, Error, Interrupt { kind: Interruption }, Key { key: Key }, Mouse { mouse: Mouse }, Focus { focused: bool }, Paste, Resize { size: loon::TerminalSize }, Tick { id: i32 }, Message { id: i32 }, Unknown }

root struct EventDecoder {
    bytes:           u8[>..] = [],
    consumed:        i64     = 0,
    pasting:         bool    = false,
    paste_scan:      i64     = 0,
    escape_deadline: i64     = 0,
    // The first half of a surrogate pair a win32-input-mode report carried, waiting for the second. Any other key
    // clears it.
    surrogate: i64 = 0,
    // Whether a terminal reply string can start here (see `ReplyStrings`, `expect_replies` and `next_event`).
    replies: ReplyStrings = ReplyStrings.Off,
    // With `replies` Expected: the `clock_ns` time at which `read_event` stops expecting them; 0 for no limit.
    replies_until: i64 = 0,
    // The `clock_ns` time at which the open reply string ends whatever arrives (STRING_LIMIT_NS after it began);
    // 0 while no string is open. Set by `read_event`.
    string_until: i64 = 0,
    // A reply string is open at the start of `bytes`, waiting for its end; it runs to its end even if replies stop
    // being expected meanwhile.
    string_open: bool = false,
    // The open string began with a C1 byte, so the C1 ST (0x9C) also ends it.
    string_c1: bool = false,
    // Inside a reply string longer than MAX_STRING or a sequence longer than MAX_SEQUENCE whose start was already
    // reported (see `next_event`): the rest is discarded up to its end.
    discarding: Discard = Discard.None,
    // Bytes discarded since the string passed MAX_STRING; at MAX_DISCARD decoding resumes.
    discarded: i64 = 0,
    // Read a line feed (byte 10) as Enter, as v0.6.0 did, instead of Ctrl+J. For callers that feed text with
    // `\n` line ends, or terminals that send a line feed for Enter.
    line_feed_enter: bool = false,
}

// What the decoder is discarding: nothing, the rest of a control string (DCS, SOS, PM, APC or OSC), or the rest
// of a control sequence longer than MAX_SEQUENCE.
enum Discard { None, String, Sequence }

const MAX_EVENT_BYTES = 1048576;
const MAX_SEQUENCE = 64;
// When ESC P (DCS), ESC ] (OSC) and ESC _ (APC), or their C1 bytes 0x90, 0x9D and 0x9F, can start a terminal
// reply string. Those are also what Alt+P, Alt+] and Alt+_ send, so:
// - Off (the default): never; they are the Alt keys, decoded as in v0.6.0 with no extra wait.
// - Expected: while replies to queries the program sent may still arrive. `probe_capabilities` sets it when the
//   terminal did not answer its last query in time, and decoding that answer (the device attributes reply,
//   `CSI ? ... c`) or `replies_until` ends it. Callers that send queries of their own use `expect_replies` and
//   `stop_expecting_replies`.
// - Always: for programs that read replies at any time (OSC 52 clipboard reads, queries of their own). Set the
//   field.
// Even then an introducer starts a string only when the byte after it is one a reply begins with: for DCS a digit,
// `>`, `+`, `$` or `!`; for OSC a digit; for APC `G` (kitty graphics). Otherwise it is the Alt key and that byte.
// SOS (ESC X) and PM (ESC ^) never start one: no terminal replies with them.
enum ReplyStrings { Off, Expected, Always }

// A reply string longer than this is reported as Unknown with what has arrived, and the rest is discarded as it
// comes, up to its end or MAX_DISCARD more bytes, so an endless or oversized reply never fills the buffer and
// never reaches the application as keys.
const MAX_STRING = 4096;
const MAX_DISCARD = 65536;
// An open reply string ends once the input has been quiet this long (each byte restarts it), or STRING_LIMIT_NS
// after it began, whichever comes first; what arrived is then one Unknown and bytes after it are decoded again.
// While replies are expected, a lone introducer also waits STRING_QUIET_NS (instead of the 50 ms escape wait)
// before it is the Alt key, so a reply split after its introducer on a slow link does not become keys.
const STRING_QUIET_NS: i64 = 500000000;
const STRING_LIMIT_NS: i64 = 2000000000;
// How long `probe_capabilities` expects replies after its last query went unanswered.
const REPLY_WAIT_NS: i64 = 10000000000;

// Expect terminal reply strings (`ReplyStrings.Expected`) after sending queries: until the device attributes reply
// is decoded, `stop_expecting_replies`, or the `clock_ns` time `until` (0 for no limit; `read_event` checks it).
// Leaves Always as it is.
fn expect_replies(decoder: EventDecoder&, until: i64 = 0) {
    if decoder.replies == ReplyStrings.Always { return; }
    decoder.replies = ReplyStrings.Expected;
    decoder.replies_until = until;
}

// What `detail_string_start` goes by: a string already open stays one whatever `replies` says now.
fn detail_reply_mode(decoder: const EventDecoder&) -> ReplyStrings {
    return if decoder.string_open { ReplyStrings.Always } else { decoder.replies };
}

// Stop expecting reply strings (Expected becomes Off; Always is left as it is). A string already open runs to its end.
fn stop_expecting_replies(decoder: EventDecoder&) {
    if decoder.replies == ReplyStrings.Expected { decoder.replies = ReplyStrings.Off; }
    decoder.replies_until = 0;
}

fn feed_events(decoder: EventDecoder&, bytes: const u8[:]) -> bool {
    let left = decoder.bytes.len - decoder.consumed;
    if bytes.len > MAX_EVENT_BYTES - left { return false; }
    if decoder.consumed > 0 {
        for i in left { decoder.bytes[i] = decoder.bytes[i + decoder.consumed]; }
        decoder.bytes.resize(left);
        decoder.consumed = 0;
    }
    decoder.bytes.append(bytes);
    return true;
}

fn detail_modifiers(bits: i32) -> Modifiers {
    return Modifiers { (bits & 1) != 0, (bits & 2) != 0, (bits & 4) != 0, (bits & 8) != 0 };
}

fn detail_codepoint(code: i64, modifiers: Modifiers) -> Key {
    match code {
        8, 127 => { return Key { code: KeyCode.Backspace, modifiers: modifiers, .. }; },
        9 => { return Key { code: KeyCode.Tab, modifiers: modifiers, .. }; },
        10, 13 => { return Key { code: KeyCode.Enter, modifiers: modifiers, .. }; },
        27 => { return Key { code: KeyCode.Escape, modifiers: modifiers, .. }; },
        _ => { return Key { code: KeyCode.Character, scalar: code, modifiers: modifiers, .. }; },
    }
}

fn detail_character(bytes: const u8[:], at: i64, alt: bool, flush: bool, line_feed_enter: bool = false) -> Event, i64 {
    let rune = loon::detail_decode(bytes, at);
    let lead = bytes[at];
    let size = if lead < 0xC2 || lead > 0xF4 { 1 } else if lead < 0xE0 { 2 } else if lead < 0xF0 { 3 } else { 4 };
    if !flush && !rune.valid && rune.end == bytes.len && rune.end - at < size { return Event.Idle, 0; }
    var key = detail_codepoint(rune.value, Modifiers { alt: alt, .. });
    // In raw mode Enter sends a carriage return, so a line feed is Ctrl+J, which is also what terminals without an
    // extended keyboard protocol send for Ctrl+Enter.
    if rune.value == 10 && !line_feed_enter { key = Key { code: KeyCode.Character, scalar: 'j', modifiers: Modifiers { alt: alt, control: true, .. }, .. }; }
    if key.code == KeyCode.Character && rune.value < 32 {
        key.modifiers.control = true;
        key.scalar = if rune.value == 0 { '@' } else if rune.value <= 26 { rune.value + 'a' - 1 } else { rune.value + '@' };
    }
    return Event.Key { key }, rune.end;
}

fn detail_navigation(final: u8, parameter: i32, modifiers: Modifiers, action: KeyAction) -> Event {
    let code = match final {
        'A' => KeyCode.Up, 'B' => KeyCode.Down, 'C' => KeyCode.Right, 'D' => KeyCode.Left,
        'H' => KeyCode.Home, 'F' => KeyCode.End, 'Z' => KeyCode.Tab,
        'P', 'Q', 'R', 'S' => KeyCode.Function,
        '~' => match parameter {
            1, 7 => KeyCode.Home, 4, 8 => KeyCode.End, 2 => KeyCode.Insert, 3 => KeyCode.Delete,
            5 => KeyCode.PageUp, 6 => KeyCode.PageDown,
            11, 12, 13, 14, 15, 17, 18, 19, 20, 21, 23, 24 => KeyCode.Function,
            _ => KeyCode.Character,
        },
        _ => KeyCode.Character,
    };
    if code == KeyCode.Character { return Event.Unknown; }
    var key = Key { code: code, modifiers: modifiers, action: action, .. };
    if final == 'Z' { key.modifiers.shift = true; }
    if code == KeyCode.Function {
        key.number = if final != '~' { final - 'P' + 1 } else {
            parameter - 10 - (if parameter >= 17 { 1 } else { 0 }) - (if parameter >= 23 { 1 } else { 0 })
        };
    }
    return Event.Key { key };
}

fn detail_mouse(final: u8, flags: i32, x: i32, y: i32) -> Event {
    if x < 1 || y < 1 || (final != 'M' && final != 'm') { return Event.Unknown; }
    let number = flags & 3;
    let wheel = (flags & 64) != 0;
    let button = if wheel {
        match number { 0 => MouseButton.WheelUp, 1 => MouseButton.WheelDown, 2 => MouseButton.WheelLeft, _ => MouseButton.WheelRight }
    } else {
        match number { 0 => MouseButton.Left, 1 => MouseButton.Middle, 2 => MouseButton.Right, _ => MouseButton.None }
    };
    let action = if wheel { MouseAction.Scroll } else if final == 'm' { MouseAction.Release }
                 else if (flags & 32) != 0 { MouseAction.Move } else { MouseAction.Press };
    return Event.Mouse { Mouse { x - 1, y - 1, action, button, detail_modifiers((flags >> 2) & 7) } };
}

// CSI code[:shifted[:base]] ; modifiers[:event] ; text[:text...] u
fn detail_csi_u(bytes: const u8[:]) -> Event {
    var values: i64[9] = [0; 9];
    var field = 0;
    var sub = 0;
    for byte in bytes {
        if byte == ';' {
            if field == 2 { return Event.Unknown; }
            field += 1;
            sub = 0;
        } else if byte == ':' { sub += 1; }
        else if byte >= '0' && byte <= '9' {
            if sub < 3 && values[field * 3 + sub] <= 1114111 {
                values[field * 3 + sub] = 10 * values[field * 3 + sub] + byte - '0';
            }
        } else { return Event.Unknown; }
    }
    let code = values[0];
    let text = values[6];
    if code <= 0 || code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) || text > 0x10ffff
        || (text >= 0xd800 && text <= 0xdfff) { return Event.Unknown; }
    let modifiers = detail_modifiers(max(0, (values[3] as i32) - 1));
    // Kitty functional keys (modifiers, lock keys, media, keypad) live in the Private Use Area. They
    // only become text when the terminal supplies it; otherwise they are not characters.
    let functional = code >= 57344 && code <= 63743;
    if functional && text == 0 { return Event.Unknown; }
    var key = detail_codepoint(if functional { text } else { code }, modifiers);
    key.action = match values[4] { 2 => KeyAction.Repeat, 3 => KeyAction.Release, _ => KeyAction.Press };
    // The produced character wins: associated text, otherwise the shifted code when Shift is held.
    if key.code == KeyCode.Character {
        if text > 0 { key.scalar = text; }
        else if modifiers.shift && values[1] > 0 { key.scalar = values[1]; }
    }
    return Event.Key { key };
}

// The character an unshifted key with this Windows virtual-key code types on a US layout: letters, digits, space
// and the punctuation keys (VK_OEM_*). Zero for any other key. Used when a key report carries no character, as
// with Ctrl+. or Ctrl+/, which type nothing.
fn console_key_character(virtual_key: i32) -> i64 {
    if virtual_key >= 0x41 && virtual_key <= 0x5a { return virtual_key + 32; }
    if (virtual_key >= 0x30 && virtual_key <= 0x39) || virtual_key == 0x20 { return virtual_key; }
    return match virtual_key {
        0xba => ';', 0xbb => '=', 0xbc => ',', 0xbd => '-', 0xbe => '.', 0xbf => '/', 0xc0 => '`',
        0xdb => '[', 0xdc => '\\', 0xdd => ']', 0xde => '\'', 0x6a => '*', 0x6b => '+', 0x6d => '-', 0x6e => '.',
        0x6f => '/', _ => 0,
    };
}

// The key a Windows console key record describes: its virtual-key code, the UTF-16 unit it typed (0 for none),
// whether it went down, its control-key state (the dwControlKeyState bits) and its repeat count. This is what
// Loon's Windows console session reads and what win32-input-mode (`CSI Vk;Sc;Uc;Kd;Cs;Rc _`, Windows Terminal)
// sends, so both deliver the same keys. Event.Idle for a key that is only a modifier (Shift, Ctrl, Alt, the
// Windows keys, the lock keys).
fn console_key_event(virtual_key: i32, unit: i64, down: bool, controls: i64, repeat: i64 = 1) -> Event {
    var modifiers = Modifiers { shift: (controls & 0x10) != 0, alt: (controls & 0x03) != 0, control: (controls & 0x0c) != 0, .. };
    let action = if !down { KeyAction.Release } else if repeat > 1 { KeyAction.Repeat } else { KeyAction.Press };
    match virtual_key {
        0x10, 0x11, 0x12, 0x14, 0x5b, 0x5c, 0x90, 0x91, 0xa0, 0xa1, 0xa2, 0xa3, 0xa4, 0xa5 => { return Event.Idle; },
        _ => {},
    }
    let named = match virtual_key {
        0x08 => KeyCode.Backspace, 0x09 => KeyCode.Tab, 0x0d => KeyCode.Enter, 0x1b => KeyCode.Escape,
        0x21 => KeyCode.PageUp, 0x22 => KeyCode.PageDown, 0x23 => KeyCode.End, 0x24 => KeyCode.Home,
        0x25 => KeyCode.Left, 0x26 => KeyCode.Up, 0x27 => KeyCode.Right, 0x28 => KeyCode.Down,
        0x2d => KeyCode.Insert, 0x2e => KeyCode.Delete, _ => KeyCode.Character,
    };
    if named != KeyCode.Character { return Event.Key { Key { code: named, modifiers: modifiers, action: action, .. } }; }
    if virtual_key >= 0x70 && virtual_key <= 0x87 {
        return Event.Key { Key { code: KeyCode.Function, number: virtual_key - 0x6f, modifiers: modifiers, action: action, .. } };
    }
    var scalar = unit;
    // AltGr is Right Alt with Left Ctrl: the character it typed is the key, without those modifiers.
    if scalar >= 32 && modifiers.control && modifiers.alt && (controls & 0x01) != 0 && (controls & 0x08) != 0 {
        modifiers.control = false;
        modifiers.alt = false;
    }
    if scalar < 32 || scalar == 127 {
        let typed = console_key_character(virtual_key);
        if typed != 0 { scalar = typed; }
        else if scalar == 0 { return if virtual_key == 0 { Event.Idle } else { Event.Unknown }; }
        else {
            // A control character without a key code (a test, or a remote console): read it as Ctrl+letter.
            let key = detail_codepoint(scalar, modifiers);
            if key.code != KeyCode.Character { return Event.Key { Key { code: key.code, modifiers: modifiers, action: action, .. } }; }
            modifiers.control = true;
            scalar = if scalar == 0 { '@' } else if scalar <= 26 { scalar + 'a' - 1 } else { scalar + '@' };
        }
    }
    if scalar > 0x10ffff || (scalar >= 0xd800 && scalar <= 0xdfff) { return Event.Unknown; }
    return Event.Key { Key { code: KeyCode.Character, scalar: scalar, modifiers: modifiers, action: action, .. } };
}

// CSI Vk ; Sc ; Uc ; Kd ; Cs ; Rc _ (win32-input-mode). Every field may be empty; Rc defaults to 1. A UTF-16
// surrogate pair arrives as two reports, joined through `surrogate`.
fn detail_win32_key(bytes: const u8[:], surrogate: i64&) -> Event {
    var values: i64[6]  = [0, 0, 0, 0, 0, 1];
    var seen:   bool[6] = [false; 6];
    var field = 0;
    for byte in bytes {
        if byte == ';' {
            field += 1;
            if field > 5 { return Event.Unknown; }
        } else if byte >= '0' && byte <= '9' {
            if !seen[field] { values[field] = 0; seen[field] = true; }
            if values[field] <= 0xffffffff { values[field] = 10 * values[field] + byte - '0'; }
        } else { return Event.Unknown; }
    }
    var unit = values[2];
    if unit >= 0xd800 && unit <= 0xdbff {
        if values[3] != 0 { surrogate = unit; }
        return Event.Idle;
    }
    if unit >= 0xdc00 && unit <= 0xdfff {
        if surrogate == 0 { return Event.Idle; }
        unit = 0x10000 + (surrogate - 0xd800) * 1024 + (unit - 0xdc00);
        surrogate = 0;
    }
    return console_key_event(values[0] as i32, unit, values[3] != 0, values[4], values[5]);
}

fn detail_sequence(bytes: const u8[:], final: u8) -> Event {
    if final == 'u' { return detail_csi_u(bytes); }
    if bytes.len == 0 && (final == 'I' || final == 'O') { return Event.Focus { final == 'I' }; }
    let is_mouse = bytes.len > 0 && bytes[0] == '<';
    var values: i32[4] = [0; 4];
    var count = 0;
    var modifiers_event = false;
    for byte in bytes[if is_mouse { 1 } else { 0 }..] {
        if byte == ';' || (byte == ':' && !is_mouse && count == 1) {
            if count == 3 { return Event.Unknown; }
            if byte == ':' { modifiers_event = true; }
            count += 1;
        } else if byte >= '0' && byte <= '9' && values[count] <= 1114111 {
            values[count] = 10 * values[count] + byte - '0';
        } else { return Event.Unknown; }
    }
    if is_mouse { return if count == 2 { detail_mouse(final, values[0], values[1], values[2]) } else { Event.Unknown }; }
    if final == 't' && count == 2 && values[0] == 8 {
        let size = loon::TerminalSize { values[2], values[1] };
        return if loon::valid_terminal_size(size) { Event.Resize { size } } else { Event.Unknown };
    }
    let modifiers = detail_modifiers(max(0, values[1] - 1));
    let action = if modifiers_event {
        match values[2] { 2 => KeyAction.Repeat, 3 => KeyAction.Release, _ => KeyAction.Press }
    } else { KeyAction.Press };
    if final == 'u' || (final == '~' && !modifiers_event && count == 2 && values[0] == 27) {
        let scalar = if final == 'u' { values[0] } else { values[2] };
        if scalar <= 0 || scalar > 0x10ffff || (scalar >= 0xd800 && scalar <= 0xdfff) { return Event.Unknown; }
        var key = detail_codepoint(scalar, modifiers);
        key.action = action;
        return Event.Key { key };
    }
    return detail_navigation(final, values[0], modifiers, action);
}

// Where a reply string starts in `bytes` (see `ReplyStrings`): the length of its introducer (2 for ESC P, ESC ]
// and ESC _, 1 for their C1 bytes), 0 when `bytes` does not start one, and -1 when it cannot tell yet (the
// introducer is the last byte; at `flush` that is 0 and the introducer is the Alt key).
fn detail_string_start(bytes: const u8[:], flush: bool, replies: ReplyStrings) -> i64 {
    if replies == ReplyStrings.Off || bytes.len == 0 { return 0; }
    let lead = bytes[0];
    var kind: u8 = 0;
    var at = 1;
    if lead == 0x90 { kind = 'P'; }
    else if lead == 0x9d { kind = ']'; }
    else if lead == 0x9f { kind = '_'; }
    else if lead == 27 && bytes.len >= 2 && (bytes[1] == 'P' || bytes[1] == ']' || bytes[1] == '_') { kind = bytes[1]; at = 2; }
    else { return 0; }
    if bytes.len == at { return if flush { 0 } else { -1 }; }
    let next = bytes[at];
    let digit = next >= '0' && next <= '9';
    let shaped = if kind == 'P' { digit || next == '>' || next == '+' || next == '$' || next == '!' }
                 else if kind == ']' { digit } else { next == 'G' };
    return if shaped { at } else { 0 };
}

// The end of a reply string whose payload starts at `from`, and whether it was terminated. It is terminated by
// ST (ESC \), BEL, or the C1 ST byte 0x9C when the string began with a C1 byte (`c1`), and cancelled by CAN or
// SUB (consumed with it); an ESC not followed by `\` abandons it, and the end is that ESC, which begins what comes
// next. -1 when none of these is in `bytes` yet.
fn detail_string_end(bytes: const u8[:], from: i64, c1: bool) -> i64, bool {
    for index in from..bytes.len {
        let byte = bytes[index];
        if byte == 7 || (c1 && byte == 0x9c) { return index + 1, true; }
        if byte == 0x18 || byte == 0x1a { return index + 1, false; }
        if byte == 27 {
            if index + 1 >= bytes.len { return -1, false; }
            if bytes[index + 1] == '\\' { return index + 2, true; }
            return index, false;
        }
    }
    return -1, false;
}

// How many bytes of an unterminated string can be taken now: all but a final ESC, which may begin its ST.
fn detail_string_safe(bytes: const u8[:]) -> i64 {
    return if bytes.len > 0 && bytes[bytes.len - 1] == 27 { bytes.len - 1 } else { bytes.len };
}

fn detail_escape(bytes: const u8[:], flush: bool, surrogate: i64&, line_feed_enter: bool) -> Event, i64, bool {
    let escape = Event.Key { Key { KeyCode.Escape, .. } };
    if bytes.len == 1 {
        if flush { return escape, 1, false; }
        return Event.Idle, 0, false;
    }
    if bytes[1] != '[' && bytes[1] != 'O' {
        if bytes[1] == 27 { return escape, 1, false; }
        let event, used = detail_character(bytes, 1, true, flush, line_feed_enter);
        return event, used, false;
    }
    for index in 2..min(bytes.len, MAX_SEQUENCE) {
        let byte = bytes[index];
        if byte >= 0x40 && byte <= 0x7e {
            if byte == '_' && bytes[1] == '[' { return detail_win32_key(bytes[2..index], surrogate), index + 1, false; }
            return detail_sequence(bytes[2..index], byte), index + 1, false;
        }
        if byte < 0x20 || byte > 0x3f { return Event.Unknown, index, false; }
    }
    // Too long to be a sequence Loon reads: report it once and discard the rest up to its final byte.
    if bytes.len >= MAX_SEQUENCE { return Event.Unknown, MAX_SEQUENCE, true; }
    if flush { return escape, 1, false; }
    return Event.Idle, 0, false;
}

// Pasted text, with any win32-input-mode key reports in it (Windows Terminal may encode a paste as key reports
// while the mode is on) turned back into the characters their key-downs typed. Releases and keys that type
// nothing are dropped; a surrogate pair is joined.
fn detail_paste_text(bytes: const u8[:], text: u8[>..]&) {
    var high: i64 = 0;
    var at = 0;
    while at < bytes.len {
        var report = false;
        if bytes[at] == 27 && at + 1 < bytes.len && bytes[at + 1] == '[' {
            var index = at + 2;
            while index < bytes.len && index - at < MAX_SEQUENCE && ((bytes[index] >= '0' && bytes[index] <= '9') || bytes[index] == ';') {
                index++;
            }
            if index < bytes.len && bytes[index] == '_' {
                report = true;
                var values: i64[6] = [0, 0, 0, 0, 0, 0];
                var field = 0;
                for byte in bytes[at + 2..index] {
                    if byte == ';' { field = min(field + 1, 5); }
                    else if values[field] <= 0xffffffff { values[field] = 10 * values[field] + byte - '0'; }
                }
                if values[5] == 0 { values[5] = 1; }
                let unit = values[2];
                if values[3] != 0 && unit != 0 {
                    if unit >= 0xd800 && unit <= 0xdbff { high = unit; }
                    else if unit >= 0xdc00 && unit <= 0xdfff {
                        if high != 0 { push_utf8(text, 0x10000 + (high - 0xd800) * 1024 + (unit - 0xdc00)); }
                        high = 0;
                    } else if unit <= 0x10ffff {
                        high = 0;
                        for i in clamp(values[5], 1, 256) { push_utf8(text, unit); }
                    }
                }
                at = index + 1;
            }
        }
        if !report {
            text.push(bytes[at]);
            at++;
        }
    }
}

// The next event in the decoder's bytes, or Idle when they hold no complete one. `flush` (the caller's escape
// timeout, see `read_event`) completes a lone ESC as the Escape key and a partial UTF-8 character as what it is.
//
// Terminal replies are not keys. While `decoder.replies` allows it (see `ReplyStrings`), a reply string (DCS
// `ESC P`, OSC `ESC ]` or APC `ESC _`, or their C1 bytes, with a reply-shaped first byte) up to its ST or BEL is
// one Unknown event with its bytes in `text`. CAN or SUB cancels it, and an ESC other than ST abandons it there:
// what arrived is the Unknown and the ESC is decoded next. A string that has not ended waits for more bytes;
// at `flush` (the caller's quiet or time limit, see STRING_QUIET_NS) what arrived is the Unknown and the string
// is over. One longer than MAX_STRING is reported then and the rest discarded as it arrives, up to its end or
// MAX_DISCARD bytes (`decoder.discarding`). A control sequence longer than MAX_SEQUENCE is reported once and
// discarded up to its final byte the same way. Decoding the device attributes reply ends Expected.
fn next_event(decoder: EventDecoder&, text: u8[>..]&, flush: bool = false) -> Event {
    text.clear();
    loop {
        let bytes = decoder.bytes[decoder.consumed..];
        if decoder.discarding != Discard.None {
            if bytes.len == 0 {
                if flush { decoder.discarding = Discard.None; decoder.string_until = 0; }
                return Event.Idle;
            }
            if decoder.discarding == Discard.Sequence {
                var index = 0;
                while index < bytes.len && bytes[index] >= 0x20 && bytes[index] <= 0x3f { index++; }
                if index < bytes.len {
                    if bytes[index] >= 0x40 && bytes[index] <= 0x7e { index++; }
                    decoder.discarding = Discard.None;
                }
                if index == 0 && decoder.discarding != Discard.None {
                    if !flush { return Event.Idle; }
                    decoder.discarding = Discard.None;
                }
                decoder.consumed += index;
                decoder.escape_deadline = 0;
                continue;
            }
            let end, _ = detail_string_end(bytes, 0, decoder.string_c1);
            if end >= 0 {
                decoder.consumed += end;
                decoder.discarding = Discard.None;
            } else {
                let safe = detail_string_safe(bytes);
                decoder.consumed += safe;
                decoder.discarded += safe;
                if flush || decoder.discarded >= MAX_DISCARD { decoder.discarding = Discard.None; }
                else if safe == 0 { return Event.Idle; }
            }
            if decoder.discarding == Discard.None { decoder.string_until = 0; }
            decoder.escape_deadline = 0;
            continue;
        }
        if bytes.len == 0 { return Event.Idle; }
        if decoder.pasting {
            let marker = find(bytes[decoder.paste_scan..], loon::PASTE_END);
            if marker < 0 {
                decoder.paste_scan = max(0, bytes.len - loon::PASTE_END.len + 1);
                return Event.Idle;
            }
            let end = decoder.paste_scan + marker;
            detail_paste_text(bytes[..end], text);
            decoder.consumed += end + loon::PASTE_END.len;
            decoder.pasting = false;
            decoder.paste_scan = 0;
            return Event.Paste;
        }
        if bytes.len >= loon::PASTE_BEGIN.len && bytes[..loon::PASTE_BEGIN.len] == loon::PASTE_BEGIN {
            decoder.consumed += loon::PASTE_BEGIN.len;
            decoder.pasting = true;
            decoder.escape_deadline = 0;
            continue;
        }
        let introducer = detail_string_start(bytes, flush, detail_reply_mode(decoder));
        if introducer < 0 { return Event.Idle; }
        if introducer > 0 {
            let c1 = bytes[0] != 27;
            let end, _ = detail_string_end(bytes, introducer, c1);
            var used = end;
            if used < 0 {
                if !flush && bytes.len < MAX_STRING {
                    decoder.string_open = true;
                    return Event.Idle;
                }
                used = detail_string_safe(bytes);
                if !flush {
                    decoder.discarding = Discard.String;
                    decoder.discarded = 0;
                    decoder.string_c1 = c1;
                }
            }
            text.append(bytes[..min(used, MAX_STRING)]);
            decoder.string_open = false;
            decoder.consumed += used;
            decoder.escape_deadline = 0;
            decoder.surrogate = 0;
            if decoder.discarding == Discard.None { decoder.string_until = 0; }
            return Event.Unknown;
        }
        var event = Event.Idle;
        var used = 0;
        var overlong = false;
        if bytes[0] == 27 { event, used, overlong = detail_escape(bytes, flush, decoder.surrogate, decoder.line_feed_enter); }
        else { event, used = detail_character(bytes, 0, false, flush, decoder.line_feed_enter); }
        if overlong { decoder.discarding = Discard.Sequence; }
        if event == Event.Unknown { text.append(bytes[..used]); }
        // The device attributes reply (CSI ? ... c) answers the last query: every earlier reply has arrived.
        if decoder.replies == ReplyStrings.Expected && used >= 4 && bytes[0] == 27 && bytes[1] == '[' && bytes[2] == '?'
            && bytes[used - 1] == 'c' { stop_expecting_replies(decoder); }
        decoder.consumed += used;
        if used > 0 { decoder.escape_deadline = 0; }
        // A report that is not a key of its own (a modifier, half of a surrogate pair): read on.
        if event == Event.Idle && used > 0 { continue; }
        if event != Event.Idle { decoder.surrogate = 0; }
        return event;
    }
}
