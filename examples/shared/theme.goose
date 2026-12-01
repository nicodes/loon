namespace example_ui;

import std;
import os;

const BACKGROUND: u32 = 0x0b1220;
const PANEL:      u32 = 0x111d2e;
const BAR:        u32 = 0x182940;
const SELECTED:   u32 = 0x253d5d;
const BORDER:     u32 = 0x3c5370;
const TEXT:       u32 = 0xe7efff;
const MUTED:      u32 = 0xa2b4cd;
const CYAN:       u32 = 0x57d9fa;
const GREEN:      u32 = 0x63e9ab;
const AMBER:      u32 = 0xffc971;
const RED:        u32 = 0xff8a91;
const VIOLET:     u32 = 0xbea6ff;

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

fn bar(frame: loon::Frame&, area: loon::Rect, left: const u8[:], right: const u8[:] = "",
       left_color: u32 = TEXT, right_color: u32 = MUTED) {
    if area.height <= 0 { return; }
    loon::fill(frame, area, style(TEXT, BAR));
    let content = loon::inner(area, loon::Insets { left: 1, right: 1, .. });
    let tail = loon::text_width(right);
    let title = loon::text_width(left);
    line(frame, content, left, style(left_color, BAR, true));
    if tail > 0 && title + tail + 2 <= content.width {
        loon::text(frame, content, content.x + content.width - tail as i32, content.y, right, style(right_color, BAR, true));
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
