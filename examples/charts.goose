namespace charts;

import loon from "..";
import .shared.theme;
import math;
import os;
import std;

// Chart primitives at each colour profile, and what the terminal reports: eighth-block bars, a gradient converted
// one colour at a time and as a ramp, a half-block heat map and a braille line. `p` shows the next profile as the
// terminal would be sent it, so a true-colour terminal can preview 256 and 16 colours.

const PROFILES = [loon::ColorProfile.TrueColor, loon::ColorProfile.Ansi256, loon::ColorProfile.Ansi16, loon::ColorProfile.Monochrome];
const PROFILE_NAMES = ["true colour", "256 colours", "16 colours", "monochrome"];
const PROFILE_ARGS = ["truecolor", "256", "16", "mono"];
const RAMP = [loon::GradientStop { 0.0, 0xfde68a }, loon::GradientStop { 0.2, 0xf8a21c }, loon::GradientStop { 0.4, 0xee5f2c },
              loon::GradientStop { 0.6, 0xc62a4a }, loon::GradientStop { 0.8, 0x5b21b6 }, loon::GradientStop { 1.0, 0x0b0b0c }];
const HEAT = [loon::GradientStop { 0.0, 0x0b0b0c }, loon::GradientStop { 0.25, 0x5b21b6 }, loon::GradientStop { 0.5, 0xc62a4a },
              loon::GradientStop { 0.75, 0xf8a21c }, loon::GradientStop { 1.0, 0xfde68a }];
const VALUES = [0.92, 0.61, 0.37, 0.18, 0.05];
const NAMES = ["cpu", "memory", "disk", "network", "gpu"];

struct Model {
    ramp:    loon::ColorScale&,
    heat:    loon::ColorScale&,
    canvas:  loon::Canvas&,
    profile: i64                                 = 0,
    caps:    loon_terminal::TerminalCapabilities = loon_terminal::TerminalCapabilities { .. },
    key:     u8[..96]                            = [],
    time:    f64                                 = 0.0,
}

fn profile_index(profile: loon::ColorProfile) -> i64 {
    for i in PROFILES.len { if PROFILES[i] == profile { return i; } }
    return 0;
}

fn rebuild(model: Model&) {
    loon::color_scale(model.ramp, RAMP[..], PROFILES[model.profile], 64);
    loon::color_scale(model.heat, HEAT[..], PROFILES[model.profile], 64);
}

fn color(model: const Model&, hex: u32) -> loon::Color { return loon::color_for_profile(loon::rgb(hex), PROFILES[model.profile]); }

fn describe_key(key: loon_terminal::Key, out: u8[>..]&) {
    out.clear();
    if key.modifiers.control { out.append("Ctrl+"); }
    if key.modifiers.alt { out.append("Alt+"); }
    if key.modifiers.shift { out.append("Shift+"); }
    match key.code {
        Character => { if key.scalar == ' ' { out.append("Space"); } else { push_utf8(out, key.scalar); } },
        Enter => { out.append("Enter"); },
        Tab => { out.append("Tab"); },
        Backspace => { out.append("Backspace"); },
        Escape => { out.append("Esc"); },
        Function => { out.append(str("F", key.number)); },
        Up => { out.append("Up"); },
        Down => { out.append("Down"); },
        Left => { out.append("Left"); },
        Right => { out.append("Right"); },
        _ => { out.append("other key"); },
    }
    if key.action == loon_terminal::KeyAction.Release { out.append(" (release)"); }
}

fn update(model: Model&, _context: loon_terminal::EventLoop&, event: loon_terminal::Event,
          _payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Tick _ => {
            model.time += 0.05;
            return loon_terminal::LoopAction.Draw;
        },
        Resize _ => { return loon_terminal::LoopAction.Draw; },
        Key value => {
            let key = value.key;
            if key.action == loon_terminal::KeyAction.Release { return loon_terminal::LoopAction.Wait; }
            let plain = !key.modifiers.control && !key.modifiers.alt;
            if plain && (key.scalar == 'q' || key.code == loon_terminal::KeyCode.Escape) { return loon_terminal::LoopAction.Quit; }
            if key.modifiers.control && !key.modifiers.alt && key.scalar == 'c' { return loon_terminal::LoopAction.Quit; }
            if plain && key.scalar == 'p' {
                model.profile = (model.profile + 1) % PROFILES.len;
                rebuild(model);
            }
            var name: u8[>..] = [];
            describe_key(key, name);
            model.key.clear();
            model.key.append(name[..min(name.len, 96)]);
            return loon_terminal::LoopAction.Draw;
        },
        _ => {},
    }
    return loon_terminal::LoopAction.Wait;
}

fn protocol_name(protocol: loon_terminal::KeyboardProtocol) -> const u8[:] {
    return match protocol {
        Kitty => "kitty keyboard protocol",
        Console => "Windows console",
        Win32 => "win32-input-mode",
        _ => "legacy keys",
    };
}

fn bars(model: const Model&, frame: loon::Frame&, area: loon::Rect) {
    let inner = example_ui::box(frame, area, "Eighth-block bars");
    let label = example_ui::style(example_ui::MUTED);
    for i in VALUES.len {
        if (i as i32) >= inner.height { break; }
        let y = inner.y + (i as i32);
        loon::text(frame, inner, inner.x, y, NAMES[i], label);
        let wave = VALUES[i] + 0.04 * sin(model.time + i);
        let bar = loon::Rect { inner.x + 8, y, max(0, inner.width - 8), 1 };
        let fill = loon::scale_color(model.ramp, 1.0 - wave, 0.0, 1.0, color(model, example_ui::CYAN));
        loon::horizontal_bar(frame, bar, wave, loon::Style { fg: fill, bg: color(model, example_ui::PANEL), .. });
    }
    let columns = loon::Rect { inner.x, inner.y + (VALUES.len as i32) + 1, inner.width, max(0, inner.height - (VALUES.len as i32) - 1) };
    for i in columns.width {
        let x = columns.x + i;
        let value = 0.5 + 0.45 * sin(model.time + i * 0.35);
        let style = loon::Style { fg: loon::scale_color(model.ramp, 1.0 - value, 0.0, 1.0, color(model, example_ui::GREEN)),
                                  bg: color(model, example_ui::PANEL), .. };
        loon::vertical_bar(frame, loon::Rect { x, columns.y, 1, columns.height }, value, style);
    }
}

fn gradient(model: const Model&, frame: loon::Frame&, area: loon::Rect) {
    let inner = example_ui::box(frame, area, "Gradient");
    let label = example_ui::style(example_ui::MUTED);
    if inner.height < 4 { return; }
    let band = max(0, inner.width - 12);
    loon::text(frame, inner, inner.x, inner.y, "one by one", label);
    loon::text(frame, inner, inner.x, inner.y + 2, "as a ramp", label);
    for i in band {
        let fraction = if band > 1 { i / (band - 1) } else { 0.0 };
        let single = loon::color_for_profile(loon::gradient_color(RAMP[..], fraction), PROFILES[model.profile]);
        let ramped = loon::scale_color(model.ramp, fraction, 0.0, 1.0);
        let x = inner.x + 12 + i;
        for row in 2 as i32 {
            loon::put_cell(frame, x, inner.y + row, " ", loon::Style { bg: single, .. });
            loon::put_cell(frame, x, inner.y + 2 + row, " ", loon::Style { bg: ramped, .. });
        }
    }
}

fn heat(model: const Model&, frame: loon::Frame&, area: loon::Rect) {
    let inner = example_ui::box(frame, area, "Heat map (two rows a cell)");
    let columns = inner.width as i64;
    let rows = 2 * (inner.height as i64);
    var values: f64[>..] = [];
    for r in rows {
        for c in columns {
            let x = (c as f64) / max(1, columns) * 6.0;
            let y = (r as f64) / max(1, rows) * 4.0;
            values.push(sin(x + model.time) * cos(y - model.time * 0.5) + 0.3 * sin(x * y * 0.3));
        }
    }
    loon::heatmap(frame, inner, values[..], columns, model.heat, -1.3, 1.3);
}

fn line(model: Model&, frame: loon::Frame&, area: loon::Rect) {
    let inner = example_ui::box(frame, area, "Braille line");
    let bounds = loon::PlotBounds { x_min: 0.0, x_max: 12.0, y_min: -1.2, y_max: 1.2 };
    loon::canvas_begin(model.canvas, inner.width, inner.height, bounds);
    var previous = loon::PlotPoint { 0.0, sin(model.time) };
    for i in 1..121 {
        let x = i / 10.0;
        let next = loon::PlotPoint { x, sin(x + model.time) * cos(x * 0.3) };
        loon::canvas_line(model.canvas, previous, next, loon::Style { fg: color(model, example_ui::AMBER), .. });
        previous = next;
    }
    loon::render_canvas(frame, inner, model.canvas);
}

fn paint(model: Model&, frame: loon::Frame&) {
    loon::hide_cursor(frame);
    loon::fill(frame, frame.area, example_ui::style(example_ui::TEXT, example_ui::BACKGROUND));
    example_ui::header(frame, "Charts", str("Showing ", PROFILE_NAMES[model.profile]), example_ui::AMBER, example_ui::AMBER);
    if frame.area.height < 8 || frame.area.width < 30 { return; }
    let body = loon::Rect { 0, 1, frame.area.width, frame.area.height - 4 };
    let half = body.width / 2;
    let top = loon::Rect { 0, body.y, body.width, min(body.height / 2, 14) };
    let bottom = loon::Rect { 0, top.y + top.height, body.width, body.height - top.height };
    bars(model, frame, loon::Rect { 0, top.y, half, top.height });
    gradient(model, frame, loon::Rect { half, top.y, body.width - half, min(top.height, 6) });
    line(model, frame, loon::Rect { half, top.y + min(top.height, 6), body.width - half, max(0, top.height - 6) });
    heat(model, frame, bottom);

    let caps = model.caps;
    let reply = if caps.keys_established { "from the terminal's replies" } else { "guessed from the environment" };
    let status = str(" ", if caps.name.len > 0 { caps.name[..] } else { "unknown terminal" }, ", ",
                     if caps.true_color_reply { "24-bit colour confirmed by the terminal" } else { "colour profile from the environment" },
                     ", ", protocol_name(caps.keyboard), " (", reply, ")");
    let key = str(" Ctrl+Enter ", if caps.ctrl_enter { "distinct" } else { "arrives as Ctrl+J" }, ", Ctrl+punctuation ",
                  if caps.ctrl_punctuation { "arrives" } else { "may not arrive" }, ".  Last key: ",
                  if model.key.len > 0 { model.key[..] } else { "press any key" });
    let first = loon::Rect { 0, frame.area.height - 3, frame.area.width, 1 };
    let second = loon::Rect { 0, frame.area.height - 2, frame.area.width, 1 };
    loon::fill(frame, first, example_ui::style(example_ui::MUTED, example_ui::PANEL));
    loon::fill(frame, second, example_ui::style(example_ui::MUTED, example_ui::PANEL));
    loon::text(frame, first, 0, first.y, status, example_ui::style(example_ui::MUTED, example_ui::PANEL));
    loon::text(frame, second, 0, second.y, key, example_ui::style(example_ui::TEXT, example_ui::PANEL));
    example_ui::footer(frame, [example_ui::Hint { "p", "next colour profile" }, example_ui::Hint { "q", "quit" }]);
}

fn make_model(ramp: loon::ColorScale&, heat: loon::ColorScale&, canvas: loon::Canvas&, profile: loon::ColorProfile) -> Model {
    var model = Model { ramp: ramp, heat: heat, canvas: canvas, profile: profile_index(profile), .. };
    rebuild(model);
    return model;
}

fn run<Session>(session: Session&) -> bool {
    var decoder = loon_terminal::EventDecoder { .. };
    let caps = loon_terminal::probe_capabilities(session, decoder);
    loon_terminal::upgrade_color(session, caps);
    var ramp = loon::ColorScale { .. };
    var heat = loon::ColorScale { .. };
    var canvas = loon::Canvas { .. };
    var model = make_model(ramp, heat, canvas, session.options.profile);
    model.caps = caps;
    var context = loon_terminal::EventLoop { .. };
    if !loon_terminal::set_timer(context, 1, 50, true) { return false; }
    var display = loon::Frame { .. };
    return loon_terminal::run_loop(session, model, context, decoder, display, 500, update, paint);
}

fn preview() {
    var ramp = loon::ColorScale { .. };
    var heat = loon::ColorScale { .. };
    var canvas = loon::Canvas { .. };
    var model = make_model(ramp, heat, canvas, loon::ColorProfile.TrueColor);
    var chosen: i64 = 0;
    for value in args()[1..] {
        for i in PROFILE_ARGS.len { if value == PROFILE_ARGS[i] { chosen = i; } }
    }
    model.profile = chosen;
    rebuild(model);
    model.time = 1.0;
    model.caps = loon_terminal::capabilities_for("", "xterm-256color", "8f2b", "", "");
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 96, 30));
    paint(model, frame);
    example_ui::print_preview(frame);
}
