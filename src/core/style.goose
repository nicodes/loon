namespace loon;

import std;

// Standard RGB of palette entries: the 16 system colors at their VGA values (terminals theme them), the
// 6x6x6 color cube and the grey ramp at the xterm values.
const ANSI16: u32[16] = [0x000000, 0x800000, 0x008000, 0x808000, 0x000080, 0x800080, 0x008080, 0xc0c0c0,
                        0x808080, 0xff0000, 0x00ff00, 0xffff00, 0x0000ff, 0xff00ff, 0x00ffff, 0xffffff];

fn detail_ansi_rgb(index: i32) -> u32 {
    if index < 16 { return ANSI16[index]; }
    if index >= 232 {
        let level = (8 + 10 * (index - 232)) as u32;
        return (level << 16) | (level << 8) | level;
    }
    let i = index - 16;
    return ((CUBE_LEVELS[i / 36] as u32) << 16) | ((CUBE_LEVELS[(i / 6) % 6] as u32) << 8) | (CUBE_LEVELS[i % 6] as u32);
}

// The channel levels of the 6x6x6 colour cube (palette entries 16 to 231).
const CUBE_LEVELS: i32[6] = [0, 95, 135, 175, 215, 255];

enum Color {
    Default,
    Indexed { index: u8 },
    Rgb { red: u8, green: u8, blue: u8 },
}

struct Style {
    fg:              Color = Color.Default,
    bg:              Color = Color.Default,
    bold:            bool  = false,
    dim:             bool  = false,
    italic:          bool  = false,
    underline:       bool  = false,
    reverse:         bool  = false,
    underline_color: Color = Color.Default,
    slow_blink:      bool  = false,
    rapid_blink:     bool  = false,
    hidden:          bool  = false,
    crossed_out:     bool  = false,
}

enum ColorChange { Keep, Set { color: Color } }
enum Toggle { Keep, On, Off }

struct StylePatch {
    fg:              ColorChange = ColorChange.Keep,
    bg:              ColorChange = ColorChange.Keep,
    underline_color: ColorChange = ColorChange.Keep,
    bold:            Toggle      = Toggle.Keep,
    dim:             Toggle      = Toggle.Keep,
    italic:          Toggle      = Toggle.Keep,
    underline:       Toggle      = Toggle.Keep,
    reverse:         Toggle      = Toggle.Keep,
    slow_blink:      Toggle      = Toggle.Keep,
    rapid_blink:     Toggle      = Toggle.Keep,
    hidden:          Toggle      = Toggle.Keep,
    crossed_out:     Toggle      = Toggle.Keep,
}

fn detail_color(before: Color, change: ColorChange) -> Color {
    match change { Keep => before, Set change => change.color }
}

fn detail_toggle(before: bool, toggle: Toggle) -> bool {
    toggle == Toggle.On || (before && toggle == Toggle.Keep)
}

fn patch_style(style: Style, patch: StylePatch) -> Style {
    return Style {
        fg:              detail_color(style.fg, patch.fg),
        bg:              detail_color(style.bg, patch.bg),
        underline_color: detail_color(style.underline_color, patch.underline_color),
        bold:            detail_toggle(style.bold, patch.bold),
        dim:             detail_toggle(style.dim, patch.dim),
        italic:          detail_toggle(style.italic, patch.italic),
        underline:       detail_toggle(style.underline, patch.underline),
        reverse:         detail_toggle(style.reverse, patch.reverse),
        slow_blink:      detail_toggle(style.slow_blink, patch.slow_blink),
        rapid_blink:     detail_toggle(style.rapid_blink, patch.rapid_blink),
        hidden:          detail_toggle(style.hidden, patch.hidden),
        crossed_out:     detail_toggle(style.crossed_out, patch.crossed_out),
    };
}

fn rgb(hex: u32) -> Color {
    return Color.Rgb { ((hex >> 16) & 255) as u8, ((hex >> 8) & 255) as u8, (hex & 255) as u8 };
}

fn parse_color(name: const u8[:]) -> Color, bool {
    if name.len == 7 && name[0] == '#' {
        for byte in name[1..] {
            if !((byte >= '0' && byte <= '9') || (byte >= 'a' && byte <= 'f')
                 || (byte >= 'A' && byte <= 'F')) { return Color.Default, false; }
        }
        let value, valid = parse_int(name[1..], 16);
        return rgb(value as u32), valid;
    }
    var normalized: u8[>..] = [];
    normalized.append(trim(name));
    to_lower(normalized);
    if normalized == "default" || normalized == "reset" { return Color.Default, true; }
    let names = ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "gray",
                 "darkgray", "lightred", "lightgreen", "lightyellow", "lightblue", "lightmagenta", "lightcyan", "white"];
    for index in names.len {
        if normalized == names[index] { return Color.Indexed { index as u8 }, true; }
    }
    let value, valid = parse_int(normalized);
    if valid && value >= 0 && value <= 255 { return Color.Indexed { value as u8 }, true; }
    return Color.Default, false;
}
