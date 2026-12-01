namespace example_ui;

import std;
import os;

const BACKGROUND: u32 = 0x111217;
const PANEL:      u32 = 0x181b24;
const BAR:        u32 = 0x222632;
const SELECTED:   u32 = 0x30374b;
const BORDER:     u32 = 0x48536d;
const TEXT:       u32 = 0xf2eee6;
const MUTED:      u32 = 0xaeb8cc;
const CYAN:       u32 = 0x70e2ed;
const GREEN:      u32 = 0x88e0b0;
const AMBER:      u32 = 0xffcd88;
const RED:        u32 = 0xff9297;
const VIOLET:     u32 = 0xd1b7ff;

fn style(foreground: u32 = TEXT, background: u32 = PANEL, bold: bool = false) -> loon::Style {
    return loon::Style { fg: loon::rgb(foreground), bg: loon::rgb(background), bold: bold, .. };
}

fn color(foreground: u32) -> loon::ColorChange { return loon::ColorChange.Set { loon::rgb(foreground) }; }

fn box(frame: loon::Frame&, area: loon::Rect, title: const u8[:], accent: u32 = CYAN) -> loon::Rect {
    let caption = str(" ", title, " ");
    return loon::draw_block(frame, area, loon::Block {
        style:   style(), border: loon::Border { style: style(BORDER), kind: loon::BorderKind.Rounded, .. },
        padding: loon::Insets { left: 1, right: 1, .. },
    }, [loon::Title { text: caption, style: style(accent, PANEL, true), .. }]);
}

fn row(area: loon::Rect, offset: i32) -> loon::Rect {
    if offset < 0 || offset >= area.height { return loon::Rect { .. }; }
    return loon::Rect { area.x, area.y + offset, area.width, 1 };
}

fn line(frame: loon::Frame&, area: loon::Rect, value: const u8[:], paint: const loon::Style = loon::Style { .. }) {
    if area.height > 0 { loon::text(frame, row(area, 0), area.x, area.y, value, paint); }
}

fn header(frame: loon::Frame&, title: const u8[:], status: const u8[:], accent: u32, status_color: u32 = MUTED) {
    let area = row(frame.area, 0);
    if area.height <= 0 { return; }
    loon::fill(frame, area, style(TEXT, BAR));
    let offset: i32 = if area.width >= loon::text_width(title) + 10 { 8 } else { 1 };
    if offset == 8 { line(frame, area, " LOON ", style(BACKGROUND, accent, true)); }
    let body = loon::inner(area, loon::Insets { left: offset, right: 1, .. });
    line(frame, body, title, style(TEXT, BAR, true));
    let tail = loon::text_width(status) as i32;
    if tail > 0 && loon::text_width(title) + tail + 2 <= body.width {
        loon::text(frame, body, body.x + body.width - tail, body.y, status, style(status_color, BAR, true));
    }
}

fn tabs(frame: loon::Frame&, area: loon::Rect, labels: const u8[:][:], selected: i64, accent: u32) {
    loon::tabs(frame, row(area, 0), labels, selected, loon::Tabs {
        style:     style(MUTED, PANEL),
        highlight: loon::StylePatch { fg: color(BACKGROUND), bg: color(accent), bold: loon::Toggle.On, .. },
        left:      " ", right: " ", divider: " ", ..
    });
}

struct Hint { key: const u8[:], label: const u8[:] }

fn footer(frame: loon::Frame&, bindings: const Hint[:]) {
    let area = row(frame.area, frame.area.height - 1);
    loon::fill(frame, area, style(TEXT, BAR));
    var required = 1;
    var keys_width = 1;
    for hint in bindings {
        let width = loon::text_width(hint.key);
        required += width + loon::text_width(hint.label) + 4;
        keys_width += width + 3;
    }
    let compact = required > area.width;
    var x = area.x + 1;
    for hint in bindings {
        let key: u8[>..] = if keys_width <= area.width { str(" ", hint.key, " ") } else { hint.key };
        loon::text(frame, area, x, area.y, key, style(TEXT, SELECTED, true));
        x += loon::text_width(key) as i32 + 1;
        if !compact {
            loon::text(frame, area, x, area.y, hint.label, style(MUTED, BAR));
            x += loon::text_width(hint.label) as i32 + 1;
        }
    }
}

fn print_preview(frame: const loon::Frame&) {
    let values = args();
    var ansi = false;
    for value in values[1..] { if value == "--ansi" { ansi = true; break; } }
    var output: u8[>..] = [];
    if ansi { loon::ansi_snapshot(frame, output, loon::detect_color_profile()); }
    else { loon::snapshot(frame, output); }
    write_stdout(output);
}
