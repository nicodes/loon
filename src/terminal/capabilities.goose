namespace loon_terminal;

import .events;
import .session;
import os;
import std;

// How keys reach the program: as legacy bytes (Legacy), through the kitty keyboard protocol, through the Windows
// console API (Loon's native Windows session), or through Windows Terminal's win32-input-mode (Win32). All but
// Legacy report releases and tell Ctrl+Enter, Ctrl+J and Ctrl+punctuation apart.
enum KeyboardProtocol { Legacy, Kitty, Console, Win32 }

struct TerminalCapabilities {
    // True when the terminal answered the queries, so the fields come from it. False means they are
    // guesses from the environment.
    probed:   bool             = false,
    keyboard: KeyboardProtocol = KeyboardProtocol.Legacy,
    // The kitty keyboard flags the terminal had active when asked (zero when it did not answer).
    kitty_flags: i32 = 0,
    // Lowercase terminal name such as kitty, wezterm, ghostty, foot, iterm2, alacritty, vte, xterm,
    // windows-terminal or tmux, from the terminal's version report or the environment. Empty if unknown.
    name:    u8[..64] = [],
    version: u8[..64] = [],
    // The numbers from the primary device attributes reply.
    attributes: i64[..32] = [],
    // tmux, screen, or another multiplexer sits between the application and the real terminal.
    multiplexer: bool = false,
    // The terminal accepts clipboard writes (OSC 52): a terminal known to, or one whose device attributes
    // report it (52). Multiplexers pass them on only when configured to, so they count as false. To decide
    // yourself, set it on the value `detect_capabilities` or `probe_capabilities` returns; a true in the
    // `fallback` given to `probe_capabilities` is kept.
    clipboard: bool = false,
    // The colour profile: from the environment (`loon::color_profile_from`), raised to TrueColor when
    // `probe_capabilities` saw the terminal keep a 24-bit colour. Apply it with `upgrade_color`.
    color: loon::ColorProfile = loon::ColorProfile.Ansi16,
    // The profile the environment alone gives (`loon::color_profile_from`), which is what `loon_terminal::options()`
    // chose. `upgrade_color` treats a session profile that differs from it as the application's own choice.
    environment_color: loon::ColorProfile = loon::ColorProfile.Ansi16,
    // Whether `probe_capabilities` asks about 24-bit colour (`loon::color_check_wanted`).
    color_check: bool = false,
    // The terminal confirmed 24-bit colour: it reported back a 24-bit colour it was given (DECRQSS) or said it has
    // the RGB or Tc capability (XTGETTCAP).
    true_color_reply: bool = false,
    // The terminal recognises win32-input-mode (its DECRQM reply for mode 9001).
    win32_input: bool = false,
    // Whether Ctrl+Enter arrives apart from Enter and Ctrl+J, and Ctrl with punctuation (Ctrl+., Ctrl+/, Ctrl+,)
    // arrives at all, once the session asks for extended_keys. True for every protocol but Legacy. Without them,
    // Ctrl+Enter arrives as Ctrl+J and Ctrl+punctuation as nothing or a control character, so show another key.
    // `keys_established` says whether the terminal's reply settled it rather than a guess from the environment.
    ctrl_enter:       bool = false,
    ctrl_punctuation: bool = false,
    keys_established: bool = false,
}

fn detail_key_delivery(caps: TerminalCapabilities&) {
    caps.ctrl_enter = caps.keyboard != KeyboardProtocol.Legacy;
    caps.ctrl_punctuation = caps.ctrl_enter;
}

fn detail_lower(text: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    for byte in text { out.push(if byte >= 'A' && byte <= 'Z' { byte - 'A' + 'a' } else { byte }); }
    return out;
}

// Store text in a fixed-capacity field, dropping what does not fit.
fn detail_put(target: u8[..64]&, text: const u8[:]) {
    target.clear();
    target.append(text[..min(text.len, 64)]);
}

fn detail_has(text: const u8[:], part: const u8[:]) -> bool { return find(text, part) >= 0; }

// Terminals known to implement the kitty keyboard protocol.
fn detail_kitty_keyboard(name: const u8[:]) -> bool {
    for known in ["kitty", "wezterm", "ghostty", "foot", "alacritty", "iterm2", "rio"] {
        if name == known { return true; }
    }
    return false;
}

fn detail_multiplexer(name: const u8[:]) -> bool { return name == "tmux" || name == "screen"; }

// Terminals that accept OSC 52 clipboard writes in their default configuration.
fn detail_clipboard_terminal(name: const u8[:]) -> bool {
    for known in ["kitty", "wezterm", "ghostty", "foot", "alacritty", "iterm2", "rio", "windows-terminal", "contour"] {
        if name == known { return true; }
    }
    return false;
}

fn detail_clipboard(caps: const TerminalCapabilities&) -> bool {
    if caps.multiplexer { return false; }
    for attribute in caps.attributes { if attribute == 52 { return true; } }
    return detail_clipboard_terminal(caps.name);
}

// Guess from the environment (see `loon::TerminalEnvironment`). This is what `probe_capabilities` falls back to
// when the terminal does not answer in time.
fn capabilities_from(environment: const loon::TerminalEnvironment&) -> TerminalCapabilities {
    var caps = TerminalCapabilities { .. };
    var name: u8[>..] = [];
    caps.multiplexer = loon::terminal_name(environment, name);
    detail_put(caps.name, name);
    if name[..] == "vte" { detail_put(caps.version, environment.vte_version); }
    caps.keyboard = if environment.console { KeyboardProtocol.Console }
                    else if detail_kitty_keyboard(caps.name) { KeyboardProtocol.Kitty } else { KeyboardProtocol.Legacy };
    caps.clipboard = detail_clipboard(caps);
    caps.color = loon::color_profile_from(environment);
    caps.environment_color = caps.color;
    caps.color_check = loon::color_check_wanted(environment);
    detail_key_delivery(caps);
    caps.keys_established = environment.console;
    return caps;
}

// `capabilities_from` for the variables given (TERM_PROGRAM, TERM, WT_SESSION, VTE_VERSION, KITTY_WINDOW_ID, TMUX).
fn capabilities_for(term_program: const u8[:], term: const u8[:], windows_session: const u8[:],
    vte_version: const u8[:], kitty_window: const u8[:], tmux: const u8[:] = "") -> TerminalCapabilities {
    var environment = loon::TerminalEnvironment { .. };
    detail_put(environment.term_program, term_program);
    detail_put(environment.term, term);
    detail_put(environment.windows_session, windows_session);
    detail_put(environment.vte_version, vte_version);
    detail_put(environment.kitty_window, kitty_window);
    detail_put(environment.tmux, tmux);
    return capabilities_from(environment);
}

fn detect_capabilities() -> TerminalCapabilities {
    let environment = loon::terminal_environment();
    return capabilities_from(environment);
}

// Number parsing for replies: digits only, bounded.
fn detail_digits(bytes: const u8[:], at: i64, value: i64&) -> i64 {
    var end = at;
    var number: i64 = 0;
    while end < bytes.len && bytes[end] >= '0' && bytes[end] <= '9' && end - at < 9 {
        number = number * 10 + (bytes[end] - '0');
        end++;
    }
    value = number;
    return end;
}

// What `parse_replies` found in a stretch of terminal input.
struct Replies {
    kitty:       bool      = false,
    kitty_flags: i32       = 0,
    attributes:  bool      = false,
    numbers:     i64[..32] = [],
    version:     u8[..64]  = [],
    has_version: bool      = false,
    // The DECRQM state of win32-input-mode (9001): -1 without a reply, 0 not recognised, 1 or 2 set or reset, 3 or 4
    // permanently.
    win32_mode: i32 = -1,
    // A 24-bit colour came back unchanged (DECRQSS) or the terminal has RGB or Tc (XTGETTCAP).
    true_color: bool = false,
}

// The text of a DECRQSS reply for SGR shows the 24-bit colour 1, 2, 3 that was set before the request.
fn detail_kept_rgb(text: const u8[:]) -> bool {
    for form in ["38;2;1;2;3", "38:2:1:2:3", "38:2::1:2:3", "38:2:0:1:2:3"] {
        if find(text, form) >= 0 { return true; }
    }
    return false;
}

// `bytes` begins with another reply: a private CSI report (`CSI ?`, as the kitty flags, DECRQM and device
// attributes replies are) or a reply string.
fn detail_reply_follows(bytes: const u8[:]) -> bool {
    if bytes.len >= 3 && bytes[0] == 27 && bytes[1] == '[' && bytes[2] == '?' { return true; }
    return detail_string_start(bytes, true, ReplyStrings.Always) > 0;
}

// Take the answers to `probe_capabilities`' queries out of `bytes`, appending everything else (typed
// input) to `rest`. An unfinished reply at the end stays in `rest`.
fn parse_replies(bytes: const u8[:], replies: Replies&, rest: u8[>..]&) {
    var at = 0;
    while at < bytes.len {
        if bytes[at] != 27 || at + 1 >= bytes.len { rest.push(bytes[at]); at++; continue; }
        // CSI ? digits u (kitty flags) and CSI ? digits ; ... c (device attributes).
        if bytes[at + 1] == '[' && at + 2 < bytes.len && bytes[at + 2] == '?' {
            var numbers: i64[>..] = [];
            var cursor = at + 3;
            var value: i64 = 0;
            var done = false;
            var final: u8 = 0;
            while cursor < bytes.len && !done {
                let next = detail_digits(bytes, cursor, value);
                if next == cursor && bytes[cursor] != ';' && bytes[cursor] != 'u' && bytes[cursor] != 'c' && bytes[cursor] != '$' { break; }
                if next > cursor { numbers.push(value); }
                cursor = next;
                if cursor >= bytes.len { break; }
                if bytes[cursor] == ';' { cursor++; continue; }
                if bytes[cursor] == 'u' || bytes[cursor] == 'c' { final = bytes[cursor]; cursor++; done = true; }
                else if bytes[cursor] == '$' && cursor + 1 < bytes.len && bytes[cursor + 1] == 'y' { final = 'y'; cursor += 2; done = true; }
                else { break; }
            }
            if done && final == 'u' && numbers.len <= 1 {
                replies.kitty = true;
                replies.kitty_flags = if numbers.len == 1 { numbers[0] as i32 } else { 0 };
                at = cursor;
                continue;
            }
            if done && final == 'y' && numbers.len == 2 {
                if numbers[0] == 9001 { replies.win32_mode = numbers[1] as i32; }
                at = cursor;
                continue;
            }
            if done && final == 'c' {
                replies.attributes = true;
                for number in numbers { if replies.numbers.len < 32 { replies.numbers.push(number); } }
                at = cursor;
                continue;
            }
        }
        // DCS 1 $ r SGR ST and DCS 0 $ r ST (DECRQSS), DCS 1 + r name ST and DCS 0 + r ST (XTGETTCAP).
        if bytes[at + 1] == 'P' && at + 4 < bytes.len && (bytes[at + 2] == '0' || bytes[at + 2] == '1')
            && (bytes[at + 3] == '$' || bytes[at + 3] == '+') && bytes[at + 4] == 'r' {
            var cursor = at + 5;
            while cursor < bytes.len && bytes[cursor] != 7 && bytes[cursor] != 27 {
                cursor++;
            }
            // Ended by BEL or ST; any other ESC means the reply was cut short (see below).
            if cursor < bytes.len && cursor - at < MAX_STRING
                && (bytes[cursor] == 7 || (cursor + 1 < bytes.len && bytes[cursor + 1] == '\\')) {
                if bytes[at + 2] == '1' {
                    let text = bytes[at + 5..cursor];
                    if bytes[at + 3] == '$' && detail_kept_rgb(text) { replies.true_color = true; }
                    if bytes[at + 3] == '+' && (find(text, "524742") == 0 || find(text, "5463") == 0) { replies.true_color = true; }
                }
                at = if bytes[cursor] == 7 { cursor + 1 } else { cursor + 2 };
                continue;
            }
        }
        // DCS > | text ST (terminal name and version).
        if bytes[at + 1] == 'P' && at + 3 < bytes.len && bytes[at + 2] == '>' && bytes[at + 3] == '|' {
            var cursor = at + 4;
            while cursor < bytes.len && bytes[cursor] != 7 && bytes[cursor] != 27 {
                cursor++;
            }
            // Ended by BEL or ST; any other ESC means the reply was cut short (see below).
            if cursor < bytes.len && cursor - at < MAX_STRING
                && (bytes[cursor] == 7 || (cursor + 1 < bytes.len && bytes[cursor + 1] == '\\')) {
                replies.has_version = true;
                detail_put(replies.version, bytes[at + 4..cursor]);
                at = if bytes[cursor] == 7 { cursor + 1 } else { cursor + 2 };
                continue;
            }
        }
        // Any other whole reply string (`detail_string_start`): an answer in a form not read above.
        if detail_string_start(bytes[at..], true, ReplyStrings.Always) == 2 {
            let end, terminated = detail_string_end(bytes[at..], 2, false);
            if terminated && end <= MAX_STRING { at += end; continue; }
            // A reply cut short (bytes lost on the way) where the next reply begins: drop the fragment, so it does
            // not reach the decoder as keys after an in-time device attributes reply.
            if !terminated && end > 2 && end <= MAX_STRING && bytes[at + end] == 27 && detail_reply_follows(bytes[at + end..]) {
                at += end;
                continue;
            }
        }
        rest.push(bytes[at]);
        at++;
    }
}

// "kitty(0.35.2)", "WezTerm 20240203", "foot(1.16)" and similar become a lowercase name and a version.
fn detail_name_version(text: const u8[:], caps: TerminalCapabilities&) {
    var end = 0;
    while end < text.len && text[end] != '(' && text[end] != ' ' { end++; }
    if end == 0 { return; }
    detail_put(caps.name, detail_lower(text[..end]));
    var from = end;
    while from < text.len && (text[from] == '(' || text[from] == ' ') { from++; }
    var to = text.len;
    while to > from && (text[to - 1] == ')' || text[to - 1] == ' ') { to--; }
    detail_put(caps.version, text[from..to]);
    caps.multiplexer = detail_multiplexer(caps.name);
}

// Ask the terminal what it is and what it supports, then fall back to `fallback` for anything it does not
// answer within `timeout_ms`. The query asks for the kitty keyboard flags (`CSI ? u`), the terminal's name
// and version (XTVERSION) and the primary device attributes, last. Every terminal answers the last query,
// so a reply to it means the earlier ones were answered or are not supported, and the wait ends at once.
// Without a terminal that answers, the full timeout elapses, and `decoder` then expects the late replies (see
// `loon_terminal::ReplyStrings`) until the device attributes reply arrives or 10 seconds pass, so they do not
// become keys. Input typed meanwhile is fed to `decoder` in order. Call it right after the session opens, before the first frame. On a console that reports key
// releases itself (Windows) nothing is asked and `keyboard` is Console.
fn probe_capabilities<Session>(session: Session&, decoder: EventDecoder&, timeout_ms: i32 = 200,
    fallback: TerminalCapabilities = detect_capabilities()) -> TerminalCapabilities {
    var caps = fallback;
    if !session.active { return caps; }
    if !session.detail_queries() {
        caps.keyboard = KeyboardProtocol.Console;
        return caps;
    }
    // The colour check only where the environment leaves 24-bit colour in doubt and TERM is one that parses the
    // query strings (`fallback.color_check`, from `loon::color_check_wanted`).
    var queries: u8[>..] = [];
    queries.append("\x1b[?u\x1b[?9001$p\x1b[>0q");
    if fallback.color_check { queries.append("\x1b[38;2;1;2;3m\x1bP$qm\x1b\\\x1b[0m\x1bP+q524742\x1b\\"); }
    queries.append("\x1b[c");
    if !session.detail_write(queries) { return caps; }
    let limit = clock_ns() + (clamp(timeout_ms, 1, 5000) as i64) * 1000000;
    var received: u8[>..] = [];
    var replies = Replies { .. };
    var rest: u8[>..] = [];
    while received.len < 8192 {
        let left = limit - clock_ns();
        if left <= 0 { break; }
        var bytes: u8[>..] = [];
        let result = session.input(bytes, ((left + 999999) / 1000000) as i32);
        if result == loon::Input.Data { received.append(bytes); }
        else if result != loon::Input.Timeout && result != loon::Input.Resized { break; }
        replies = Replies { .. };
        rest.clear();
        parse_replies(received, replies, rest);
        if replies.attributes { break; }
    }
    replies = Replies { .. };
    rest.clear();
    parse_replies(received, replies, rest);
    if rest.len > 0 { feed_events(decoder, rest); }
    // Unanswered device attributes: earlier replies may still be on their way (a slow link) or never come. Read
    // reply strings as replies until that answer arrives or REPLY_WAIT_NS passes (see `ReplyStrings`).
    if !replies.attributes { expect_replies(decoder, clock_ns() + REPLY_WAIT_NS); }
    if !replies.kitty && !replies.attributes && !replies.has_version { return caps; }
    caps.probed = true;
    caps.keys_established = true;
    if replies.has_version { detail_name_version(replies.version, caps); }
    if replies.attributes { caps.attributes = replies.numbers; }
    // DECRQM: 1 set and 2 reset mean the mode can be turned on; 3 permanently set means it is on already; 0 (not
    // recognised), 4 (permanently reset) and anything else mean it is not available.
    caps.win32_input = replies.win32_mode >= 1 && replies.win32_mode <= 3;
    if replies.kitty { caps.keyboard = KeyboardProtocol.Kitty; caps.kitty_flags = replies.kitty_flags; }
    else if caps.win32_input && !caps.multiplexer { caps.keyboard = KeyboardProtocol.Win32; }
    else if replies.attributes { caps.keyboard = KeyboardProtocol.Legacy; }
    caps.clipboard = fallback.clipboard || detail_clipboard(caps);
    if replies.true_color && caps.color != loon::ColorProfile.Monochrome {
        caps.true_color_reply = true;
        caps.color = loon::ColorProfile.TrueColor;
    }
    detail_key_delivery(caps);
    // A session that asked for extended keys gets them through win32-input-mode when that is the terminal's way.
    let modes = session.options.input;
    if caps.keyboard == KeyboardProtocol.Win32 && replies.win32_mode != 3 && (modes.extended_keys || modes.all_keys)
        && !modes.win32_keys {
        var wanted = modes;
        wanted.win32_keys = true;
        set_input(session, wanted);
    }
    return caps;
}

// Raise the session's colour profile to true colour when the terminal confirmed it (`true_color_reply`: it kept a
// 24-bit colour or reported the RGB capability). True when it changed; the next frame repaints in the new profile.
// It never lowers a profile, never touches Monochrome, and never raises a profile the application chose itself:
// one that differs from what the environment gave (`environment_color`). To keep a profile whatever the terminal
// says, do not call it.
fn upgrade_color<Session>(session: Session&, capabilities: TerminalCapabilities) -> bool {
    let current = session.options.profile;
    if !capabilities.true_color_reply || current == loon::ColorProfile.Monochrome || current == loon::ColorProfile.TrueColor
        || current != capabilities.environment_color { return false; }
    session.options.profile = loon::ColorProfile.TrueColor;
    return true;
}

// Put `text` on the system clipboard through the terminal (OSC 52), when `capabilities.clipboard` says
// the terminal accepts it and the text fits in `MAX_CLIPBOARD_BYTES`. False otherwise, and when the write
// fails; the application can then keep the text itself (for example `loon::code_clipboard`). Terminals
// may still ask the user or ignore the request, and nothing reports that back.
fn copy_to_clipboard<Session>(session: Session&, capabilities: TerminalCapabilities, text: const u8[:]) -> bool {
    if !session.active || !capabilities.clipboard { return false; }
    var bytes: u8[>..] = [];
    if !loon::ansi_clipboard(bytes, text) { return false; }
    return session.detail_write(bytes);
}
