namespace pixels;

import loon from "..";
import .shared.theme;
import math;
import os;
import std;

const FISH_ART = """
    ....BBB.........
    ..BBBBBBB....BB.
    .BBBWKBBBBB.BBB.
    BBBBBBBBBBBBBB..
    .BBBBBBBBBBBBBB.
    ..BBBBBBBBB.BBB.
    ....BBB.......BB
    """;

const TICK_TIMER = 1;
const MODES = [loon::SurfaceMode.FullBlock, loon::SurfaceMode.HalfBlock, loon::SurfaceMode.Quadrant, loon::SurfaceMode.Sextant,
               loon::SurfaceMode.Octant, loon::SurfaceMode.Braille];
const MODE_NAMES = ["full blocks (1x1)", "half blocks (1x2)", "quadrants (2x2)", "sextants (2x3)", "octants (2x4)", "braille (2x4)"];
const MODE_ARGS = ["full", "half", "quadrant", "sextant", "octant", "braille"];

struct Model {
    surface: loon::Surface&,
    keys:    loon_terminal::KeyTracker&,
    image:   loon::Image&,
    colors:  loon::Pixel[>..]&,
    cols:    i32  = 80,
    rows:    i32  = 24,
    mode:    i64  = 3,
    x:       f64  = 8.0,
    y:       f64  = 6.0,
    facing:  bool = false,
    last_ns: i64  = 0,
    time:    f64  = 0.0,
}

fn make_palette(colors: loon::Pixel[>..]&) {
    colors.clear();
    for i in 256 {
        let t = (i as f64) / 255.0 * 6.2831853;
        colors.push(loon::Pixel { (127.5 + 127.5 * sin(t)) as! u8, (127.5 + 127.5 * sin(t + 2.1)) as! u8,
                                  (127.5 + 127.5 * sin(t + 4.2)) as! u8, 255 });
    }
}

fn plasma(surface: loon::Surface&, colors: const loon::Pixel[:], time: f64) {
    var across: f64[>..] = [];
    for x in surface.width { across.push(sin(x * 0.07 + time)); }
    for y in surface.height {
        let down = sin(y * 0.09 + time * 1.3);
        let start = (y as i64) * surface.width;
        for x in surface.width {
            let level = clamp(((across[x] + down + 2.0) * 63.75) as! i64, 0, 255);
            surface.pixels[start + x] = colors[level];
        }
    }
}

fn held(keys: const loon_terminal::KeyTracker&, code: loon_terminal::KeyCode, letter: i64) -> bool {
    return loon_terminal::key_down(keys, loon_terminal::key_id(code)) || loon_terminal::key_down(keys, loon_terminal::char_id(letter));
}

fn body_area(model: const Model&) -> loon::Rect {
    return loon::Rect { 0, 1, model.cols, max(0, model.rows - 3) };
}

// Advance to `now` nanoseconds: infer key releases, move while arrows are held, redraw the picture.
fn step(model: Model&, now: i64) {
    let dt = if model.last_ns == 0 { 0.0 } else { clamp((now - model.last_ns) / 1.0e9, 0.0, 0.1) };
    model.last_ns = now;
    model.time += dt;
    loon_terminal::tracker_tick(model.keys, now);
    var dx = 0.0;
    var dy = 0.0;
    let keys = model.keys;
    if held(keys, loon_terminal::KeyCode.Left, 'a') { dx -= 1.0; }
    if held(keys, loon_terminal::KeyCode.Right, 'd') { dx += 1.0; }
    if held(keys, loon_terminal::KeyCode.Up, 'w') { dy -= 1.0; }
    if held(keys, loon_terminal::KeyCode.Down, 's') { dy += 1.0; }
    if dx != 0.0 { model.facing = dx > 0.0; }
    let mode = MODES[model.mode];
    loon::surface_fit(model.surface, body_area(model), mode);
    let limit_x = max(0, model.surface.width - model.image.width) as f64;
    let limit_y = max(0, model.surface.height - model.image.height) as f64;
    model.x = clamp(model.x + dx * 30.0 * dt, 0.0, limit_x);
    model.y = clamp(model.y + dy * 15.0 * dt, 0.0, limit_y);
    plasma(model.surface, model.colors, model.time);
    let ix = (model.x + 0.5) as! i32;
    let iy = (model.y + 0.5) as! i32;
    loon::surface_fill_rect(model.surface, loon::Rect { ix + 1, iy + 1, model.image.width, model.image.height },
                            loon::pixel_rgba(0x000000, 110));
    loon::draw_image(model.surface, model.image, ix, iy, model.facing, false);
    loon::surface_line(model.surface, 0, model.surface.height - 1, model.surface.width - 1, 0, loon::pixel_rgba(0xffffff, 90));
}

fn key_name(id: loon_terminal::KeyId, out: u8[>..]&) {
    match id.code {
        Character => { push_utf8(out, id.scalar); },
        Up => { out.append("Up"); },
        Down => { out.append("Down"); },
        Left => { out.append("Left"); },
        Right => { out.append("Right"); },
        Tab => { out.append("Tab"); },
        Enter => { out.append("Enter"); },
        Escape => { out.append("Esc"); },
        Function => { out.append(str("F", id.number)); },
        _ => { out.append("key"); },
    }
}

fn update(model: Model&, _context: loon_terminal::EventLoop&, event: loon_terminal::Event,
          payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Tick tick => {
            if tick.id != TICK_TIMER { return loon_terminal::LoopAction.Wait; }
            step(model, clock_ns());
            loon_terminal::tracker_end_frame(model.keys);
            return loon_terminal::LoopAction.Draw;
        },
        Resize change => {
            model.cols = change.size.width;
            model.rows = change.size.height;
            return loon_terminal::LoopAction.Draw;
        },
        Key value => {
            let key = value.key;
            if key.action != loon_terminal::KeyAction.Release
                && (key.code == loon_terminal::KeyCode.Escape || key.scalar == 'q' || (key.modifiers.control && key.scalar == 'c')) {
                return loon_terminal::LoopAction.Quit;
            }
            loon_terminal::tracker_event(model.keys, event);
            if loon_terminal::key_pressed(model.keys, loon_terminal::key_id(loon_terminal::KeyCode.Tab)) {
                model.mode = (model.mode + 1) % MODES.len;
            }
            return loon_terminal::LoopAction.Wait;
        },
        Focus _ => { loon_terminal::tracker_event(model.keys, event); },
        _ => {},
    }
    return loon_terminal::LoopAction.Wait;
}

fn paint(model: const Model&, frame: loon::Frame&) {
    loon::hide_cursor(frame);
    loon::fill(frame, frame.area, example_ui::style(example_ui::TEXT, example_ui::BACKGROUND));
    example_ui::header(frame, "Pixel surface", str("Mode: ", MODE_NAMES[model.mode]), example_ui::CYAN, example_ui::CYAN);
    if frame.area.height < 4 { return; }
    loon::render_surface(frame, loon::Rect { 0, 1, frame.area.width, frame.area.height - 3 }, model.surface, MODES[model.mode]);
    var held: u8[>..] = [];
    for key in model.keys.held {
        if held.len > 0 { held.append(" "); }
        key_name(key.id, held);
    }
    let reports = loon_terminal::tracker_real_releases(model.keys);
    let line = str(" Held: ", if held.len == 0 { "none" } else { held }, "  |  ",
                   if reports { "terminal reports key releases" } else { "releases inferred from key repeat timing" });
    let status = loon::Rect { 0, frame.area.height - 2, frame.area.width, 1 };
    loon::fill(frame, status, example_ui::style(example_ui::MUTED, example_ui::PANEL));
    loon::text(frame, status, 0, status.y, line, example_ui::style(example_ui::MUTED, example_ui::PANEL));
    example_ui::footer(frame, [example_ui::Hint { "Arrows/WASD", "move while held" }, example_ui::Hint { "Tab", "next mode" },
                               example_ui::Hint { "q", "quit" }]);
}

fn make_model(surface: loon::Surface&, keys: loon_terminal::KeyTracker&, image: loon::Image&,
              colors: loon::Pixel[>..]&) -> Model {
    make_palette(colors);
    let palette = [loon::pixel(0x70e2ed), loon::pixel(0xf2eee6), loon::pixel(0x111217)];
    assert(loon::image_parse(image, FISH_ART, "BWK", palette));
    return Model { surface: surface, keys: keys, image: image, colors: colors, .. };
}

fn run<Session>(session: Session&) -> bool {
    var surface = loon::Surface { .. };
    var keys = loon_terminal::KeyTracker { .. };
    var image = loon::Image { .. };
    var colors: loon::Pixel[>..] = [];
    var model = make_model(surface, keys, image, colors);
    model.cols = session.options.size.width;
    model.rows = session.options.size.height;
    var context = loon_terminal::EventLoop { .. };
    if !loon_terminal::set_timer(context, TICK_TIMER, 16, true) { return false; }
    return loon_terminal::run_loop(session, model, context, update, paint);
}

fn preview() {
    var surface = loon::Surface { .. };
    var keys = loon_terminal::KeyTracker { .. };
    var image = loon::Image { .. };
    var colors: loon::Pixel[>..] = [];
    var model = pixels::make_model(surface, keys, image, colors);
    for value in args()[1..] {
        for i in pixels::MODE_ARGS.len { if value == pixels::MODE_ARGS[i] { model.mode = i; } }
    }
    model.time = 1.5;
    pixels::step(model, 1);
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, model.cols, model.rows));
    pixels::paint(model, frame);
    example_ui::print_preview(frame);
}
