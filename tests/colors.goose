import loon from "..";
import std;

// Colour conversion for terminals without true colour.

fn red_of(rgb: u32) -> i32 { return ((rgb >> 16) & 255) as i32; }
fn green_of(rgb: u32) -> i32 { return ((rgb >> 8) & 255) as i32; }
fn blue_of(rgb: u32) -> i32 { return (rgb & 255) as i32; }

fn distance(a: u32, index: i32) -> i32 {
    let lightness = loon::detail_lightness(red_of(a), green_of(a), blue_of(a));
    return loon::detail_palette_distance(red_of(a), green_of(a), blue_of(a), lightness, index);
}

// The direct 256-colour conversion finds an entry as near as a search of every cube and grey entry.
fn nearest_256() {
    var checked = 0;
    var r: i32 = 0;
    while r < 256 {
        var g: i32 = 0;
        while g < 256 {
            var b: i32 = 0;
            while b < 256 {
                let color = ((r as u32) << 16) | ((g as u32) << 8) | (b as u32);
                var best = distance(color, 16);
                for i in 17..256 { best = min(best, distance(color, i as i32)); }
                let index = loon::detail_ansi256(color);
                assert(index >= 16 && index <= 255);
                assert(distance(color, index) == best);
                checked++;
                b += if b == 252 { 3 } else { 9 };
            }
            g += if g == 252 { 3 } else { 9 };
        }
        r += if r == 252 { 3 } else { 9 };
    }
    // The lightness table matches the function, and every cube and grey entry maps to itself.
    for i in 16..256 {
        let rgb = loon::detail_ansi_rgb(i as i32);
        assert(loon::PALETTE_LIGHTNESS[i - 16] == loon::detail_lightness(red_of(rgb), green_of(rgb), blue_of(rgb)));
    }
    for i in 16..256 { assert(loon::detail_ansi256(loon::detail_ansi_rgb(i as i32)) == i); }
    assert(checked > 20000);
}

// Expected conversions for a representative set: primaries, greys, dark interface grounds, pastel and
// saturated accents, and a dark-to-bright heat scale. A colour converts the same as a foreground and as a
// background.
struct Expected { rgb: u32, index256: i32, index16: i32 }

const EXPECTED = [
    Expected { 0x000000, 16, 0 },
    Expected { 0xffffff, 231, 15 },
    Expected { 0xff0000, 196, 9 },
    Expected { 0x00ff00, 46, 10 },
    Expected { 0x0000ff, 21, 12 },
    Expected { 0x000080, 18, 4 },
    Expected { 0x800000, 88, 1 },
    Expected { 0x008080, 30, 6 },
    Expected { 0x808080, 244, 8 },
    Expected { 0xa8a8a8, 248, 7 },
    Expected { 0xe7e5e4, 254, 15 },
    // Dark grounds, tinted or not, are black; a lighter grey ground is dark grey.
    Expected { 0x0b0b0c, 232, 0 },
    Expected { 0x1c1917, 234, 0 },
    Expected { 0x1e1e2e, 235, 0 },
    Expected { 0x002b36, 235, 0 },
    Expected { 0x292e42, 236, 0 },
    Expected { 0x3b4252, 238, 8 },
    // Pastel and saturated accents keep their hue instead of becoming white or grey.
    Expected { 0xfde68a, 222, 11 },
    Expected { 0xf1fa8c, 228, 11 },
    Expected { 0xbd93f9, 141, 12 },
    Expected { 0xff79c6, 212, 13 },
    Expected { 0x8be9fd, 117, 14 },
    Expected { 0x50fa7b, 84, 10 },
    Expected { 0xd08770, 173, 9 },
    Expected { 0x2aa198, 36, 6 },
    Expected { 0x565f89, 60, 4 },
    // A heat scale: dark violet, purple, magenta, crimson, orange, amber, pale yellow.
    Expected { 0x1b1030, 234, 0 },
    Expected { 0x45125a, 53, 0 },
    Expected { 0x86195d, 89, 5 },
    Expected { 0xc62a4a, 161, 9 },
    Expected { 0xee5f2c, 202, 9 },
    Expected { 0xf8a21c, 214, 11 },
];

fn sgr_pair(fg: loon::Color, bg: loon::Color, profile: loon::ColorProfile) -> i32, i32 {
    let style = loon::Style { fg: fg, bg: bg, .. };
    let sgr = loon::detail_sgr_of(style, profile);
    return sgr.fg, sgr.bg;
}

fn expected_mappings() {
    for e in EXPECTED {
        assert(loon::detail_ansi256(e.rgb) == e.index256);
        assert(loon::detail_ansi16(e.rgb) == e.index16);
    }
    // Through styles: palette colours above 15 reduce like their RGB, the 16 system colours stay.
    let profile = loon::ColorProfile.Ansi16;
    let indexed = loon::Style { fg: loon::Color.Indexed { 196 }, bg: loon::Color.Indexed { 4 }, .. };
    let sgr = loon::detail_sgr_of(indexed, profile);
    assert(sgr.fg == 9 && sgr.bg == 4);
    let truecolor = loon::Style { fg: loon::rgb(0xfde68a), bg: loon::rgb(0x0b0b0c), .. };
    let reduced = loon::detail_sgr_of(truecolor, loon::ColorProfile.Ansi256);
    assert(reduced.fg == 222 && reduced.bg == 232);
}

// In isolation (the other colour the default), a colour converts to the same entry as a foreground and as a
// background, sampled every 5 levels of each channel in both palettes.
fn symmetric() {
    var checked = 0;
    var c: i64 = 0;
    for r in 52 {
        for g in 52 {
            for b in 52 {
                let color = loon::Color.Rgb { (r * 5) as u8, (g * 5) as u8, (b * 5) as u8 };
                for profile in [loon::ColorProfile.Ansi16, loon::ColorProfile.Ansi256] {
                    let fg, _ = sgr_pair(color, loon::Color.Default, profile);
                    let _, bg = sgr_pair(loon::Color.Default, color, profile);
                    assert(fg == bg);
                }
                checked++;
            }
        }
    }
    assert(checked == 140608);
}

// Contrast ratio of two colours, compared with a ratio given as a fraction: true when at least `num / den`.
fn contrast_at_least(a: u32, b: u32, num: i64, den: i64) -> bool {
    let y1 = loon::detail_luminance(red_of(a), green_of(a), blue_of(a)) as i64 + 3277;
    let y2 = loon::detail_luminance(red_of(b), green_of(b), blue_of(b)) as i64 + 3277;
    return den * max(y1, y2) >= num * min(y1, y2);
}

// v0.5.0's 16-colour conversion, for comparison: the nearest of the VGA values by plain RGB distance.
fn old_ansi16(rgb: u32) -> i32 {
    var best:     i32 = 0;
    var distance: i64 = -1;
    for i in 16 {
        let entry = loon::detail_ansi_rgb(i as i32);
        let r = (red_of(rgb) - red_of(entry)) as i64;
        let g = (green_of(rgb) - green_of(entry)) as i64;
        let b = (blue_of(rgb) - blue_of(entry)) as i64;
        let d = r * r + g * g + b * b;
        if distance < 0 || d < distance { best = i as i32; distance = d; }
    }
    return best;
}

// Text and ground colours of common themes: 448 foreground and background pairs.
// Unused places hold NONE.
const NONE: u32 = 0x1000000;

struct Theme { name: const u8[:], grounds: u32[4], texts: u32[13] }

const THEMES = [
    Theme { "dracula", [0x282a36, 0x44475a, 0x21222c, NONE], [0xf8f8f2, 0x6272a4, 0x8be9fd, 0x50fa7b, 0xffb86c, 0xff79c6, 0xbd93f9, 0xff5555, 0xf1fa8c, NONE, NONE, NONE, NONE] },
    Theme { "nord", [0x2e3440, 0x3b4252, 0x434c5e, 0x4c566a], [0xd8dee9, 0xe5e9f0, 0xeceff4, 0x8fbcbb, 0x88c0d0, 0x81a1c1, 0x5e81ac, 0xbf616a, 0xd08770, 0xebcb8b, 0xa3be8c, 0xb48ead, 0x616e88] },
    Theme { "solarized-dark", [0x002b36, 0x073642, NONE, NONE], [0x586e75, 0x657b83, 0x839496, 0x93a1a1, 0xb58900, 0xcb4b16, 0xdc322f, 0xd33682, 0x6c71c4, 0x268bd2, 0x2aa198, 0x859900, NONE] },
    Theme { "solarized-light", [0xfdf6e3, 0xeee8d5, NONE, NONE], [0x657b83, 0x586e75, 0x93a1a1, 0xb58900, 0xcb4b16, 0xdc322f, 0xd33682, 0x6c71c4, 0x268bd2, 0x2aa198, 0x859900, NONE, NONE] },
    Theme { "gruvbox-dark", [0x282828, 0x3c3836, 0x504945, 0x1d2021], [0xebdbb2, 0xa89984, 0x928374, 0xfb4934, 0xb8bb26, 0xfabd2f, 0x83a598, 0xd3869b, 0x8ec07c, 0xfe8019, NONE, NONE, NONE] },
    Theme { "gruvbox-light", [0xfbf1c7, 0xebdbb2, 0xd5c4a1, NONE], [0x3c3836, 0x7c6f64, 0x928374, 0x9d0006, 0x79740e, 0xb57614, 0x076678, 0x8f3f71, 0x427b58, 0xaf3a03, NONE, NONE, NONE] },
    Theme { "catppuccin-mocha", [0x1e1e2e, 0x181825, 0x313244, 0x45475a], [0xcdd6f4, 0xbac2de, 0x6c7086, 0xf38ba8, 0xa6e3a1, 0xf9e2af, 0x89b4fa, 0xcba6f7, 0x94e2d5, 0xfab387, NONE, NONE, NONE] },
    Theme { "catppuccin-latte", [0xeff1f5, 0xe6e9ef, 0xccd0da, NONE], [0x4c4f69, 0x6c6f85, 0x9ca0b0, 0xd20f39, 0x40a02b, 0xdf8e1d, 0x1e66f5, 0x8839ef, 0x179299, 0xfe640b, NONE, NONE, NONE] },
    Theme { "tokyonight", [0x1a1b26, 0x24283b, 0x292e42, 0x414868], [0xc0caf5, 0xa9b1d6, 0x565f89, 0x7aa2f7, 0xbb9af7, 0x9ece6a, 0xe0af68, 0xf7768e, 0x7dcfff, 0xff9e64, NONE, NONE, NONE] },
    Theme { "onedark", [0x282c34, 0x21252b, 0x2c313a, 0x3e4451], [0xabb2bf, 0x5c6370, 0xe06c75, 0x98c379, 0xe5c07b, 0x61afef, 0xc678dd, 0x56b6c2, 0xd19a66, NONE, NONE, NONE, NONE] },
    Theme { "github-light", [0xffffff, 0xf6f8fa, 0xeaeef2, NONE], [0x24292f, 0x57606a, 0x6e7781, 0x0969da, 0xcf222e, 0x1a7f37, 0x9a6700, 0x8250df, 0xbc4c00, NONE, NONE, NONE, NONE] },
    Theme { "github-dark", [0x0d1117, 0x161b22, 0x21262d, NONE], [0xc9d1d9, 0x8b949e, 0x58a6ff, 0xff7b72, 0x3fb950, 0xd29922, 0xbc8cff, 0xf0883e, NONE, NONE, NONE, NONE, NONE] },
    Theme { "monokai", [0x272822, 0x3e3d32, 0x49483e, NONE], [0xf8f8f2, 0x75715e, 0xf92672, 0xa6e22e, 0xe6db74, 0x66d9ef, 0xae81ff, 0xfd971f, NONE, NONE, NONE, NONE, NONE] },
    Theme { "loon-example", [0x111217, 0x181b24, 0x222632, 0x30374b], [0x48536d, 0xf2eee6, 0xaeb8cc, 0x70e2ed, 0x88e0b0, 0xffcd88, 0xff9297, 0xd1b7ff, NONE, NONE, NONE, NONE, NONE] },
];

struct Collapses { pairs: i32 = 0, old: i32 = 0, now: i32 = 0, old_readable: i32 = 0, now_readable: i32 = 0, now256: i32 = 0 }

fn count_pair(counts: Collapses&, text: u32, ground: u32) {
    counts.pairs++;
    let readable = contrast_at_least(text, ground, 9, 2);
    let distinct = contrast_at_least(text, ground, 3, 2);
    if old_ansi16(text) == old_ansi16(ground) {
        counts.old++;
        if readable { counts.old_readable++; }
    }
    let fg, bg = sgr_pair(loon::rgb(text), loon::rgb(ground), loon::ColorProfile.Ansi16);
    if fg == bg {
        counts.now++;
        if readable { counts.now_readable++; }
    }
    let fg256, bg256 = sgr_pair(loon::rgb(text), loon::rgb(ground), loon::ColorProfile.Ansi256);
    if fg256 == bg256 && distinct { counts.now256++; }
}

fn report(name: const u8[:], c: Collapses) {
    print(name, ": ", c.pairs, " pairs; collapsed in 16 colours, v0.5.0 ", c.old, " (", c.old_readable,
          " with contrast 4.5 or more), now ", c.now, " (", c.now_readable, "); clearly distinct pairs on one 256 entry: ", c.now256);
}

// Text and ground pairs that end up as one colour. Fewer than v0.5.0, none readable in RGB, and none in 256
// colours that differ clearly.
fn pairs() {
    var themes = Collapses { .. };
    for theme in THEMES {
        for ground in theme.grounds {
            for text in theme.texts { if ground != NONE && text != NONE { count_pair(themes, text, ground); } }
        }
    }
    report("theme pairs", themes);
    assert(themes.pairs == 448);
    // Every ordered pair of distinct Tailwind shades.
    var shades: u32[>..] = [];
    for row in loon::TAILWIND_PALETTES { for shade in row.shades { if shade != loon::MISSING_SHADE { shades.push(shade); } } }
    var tailwind = Collapses { .. };
    for a in shades.len { for b in shades.len { if a != b { count_pair(tailwind, shades[a], shades[b]); } } }
    report("Tailwind pairs", tailwind);
    for c in [themes, tailwind] {
        assert(c.now < c.old && c.now_readable == 0 && c.now256 == 0);
    }
}

// The reviewer's surfaces: dark pixels over a light one, and a near-uniform dark texture, in half blocks.
fn surfaces() {
    var surface = loon::Surface { .. };
    var frame = loon::Frame { .. };
    // One colour for 0x202020 in both cells: as the background of the first and the foreground of the second.
    assert(loon::surface_begin(surface, 1, 4));
    for y in 3 as i32 { loon::surface_set(surface, 0, y, loon::pixel(0x202020)); }
    loon::surface_set(surface, 0, 3, loon::pixel(0xffffff));
    assert(loon::begin(frame, 1, 2));
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.HalfBlock);
    let first, _ = loon::cell_at(frame, 0, 0);
    let second, _ = loon::cell_at(frame, 0, 1);
    let top = loon::detail_sgr_of(first.style, loon::ColorProfile.Ansi16);
    let bottom = loon::detail_sgr_of(second.style, loon::ColorProfile.Ansi16);
    assert(loon::glyph_at(frame, 0, 1) == "▀" && top.bg == 0 && bottom.fg == 0 && bottom.bg == 15);
    // A texture alternating two near-equal dark greys stays one colour.
    assert(loon::surface_begin(surface, 8, 8));
    for y in 8 as i32 { for x in 8 as i32 { loon::surface_set(surface, x, y, loon::pixel(if (x + y) % 2 == 0 { 0x262626 } else { 0x222222 })); } }
    assert(loon::begin(frame, 8, 4));
    loon::render_surface(frame, frame.area, surface, loon::SurfaceMode.HalfBlock);
    for y in 4 as i32 {
        for x in 8 as i32 {
            let cell, _ = loon::cell_at(frame, x, y);
            let sgr = loon::detail_sgr_of(cell.style, loon::ColorProfile.Ansi16);
            assert(sgr.fg == 0 && sgr.bg == 0);
        }
    }
    // The reported pairs that vanished are readable again.
    let cases: u32[10] = [0x2aa198, 0x002b36, 0x565f89, 0x292e42, 0x48536d, 0x30374b, 0xb48ead, 0x3b4252, 0x14b8a6, 0x042f2e];
    for i in 5 {
        let fg, bg = sgr_pair(loon::rgb(cases[2 * i]), loon::rgb(cases[2 * i + 1]), loon::ColorProfile.Ansi16);
        assert(fg != bg);
    }
}

// The brightness order of the 16 system colours that holds in every terminal theme: black, then the normal
// colours and dark grey, then the bright colours and light grey, then white.
fn tier(index: i32) -> i32 {
    if index == 0 { return 0; }
    if index == 15 { return 3; }
    if index == 7 || index >= 9 { return 2; }
    return 1;
}

fn mix(a: u32, b: u32, step: i32, steps: i32) -> u32 {
    let r = red_of(a) + (red_of(b) - red_of(a)) * step / steps;
    let g = green_of(a) + (green_of(b) - green_of(a)) * step / steps;
    let blue = blue_of(a) + (blue_of(b) - blue_of(a)) * step / steps;
    return ((r as u32) << 16) | ((g as u32) << 8) | (blue as u32);
}

// A dark-to-bright gradient stays in order of brightness after conversion, in both palettes. In 256 colours a step may go back by at most `slack` tenths of lightness: a
// gradient through several hues crosses cube levels on different channels at different points.
fn check_gradient(stops: const u32[:], slack: i32) {
    var last256 = -1;
    var last16 = -1;
    for s in stops.len - 1 {
        for step in 33 {
            let color = mix(stops[s], stops[s + 1], step as i32, 32);
            let shown = loon::PALETTE_LIGHTNESS[loon::detail_ansi256(color) - 16] as i32;
            assert(shown + slack >= last256);
            last256 = max(last256, shown);
            let t = tier(loon::detail_ansi16(color));
            assert(t >= last16);
            last16 = t;
        }
    }
}

fn gradients() {
    // From black through one hue to white, and the grey ramp: strictly in order.
    let hues: u32[] = [0xff0000, 0xffff00, 0x00ff00, 0x00ffff, 0x0000ff, 0xff00ff, 0xff8000, 0x8000ff, 0x808080];
    for hue in hues {
        let stops: u32[3] = [0x000000, hue, 0xffffff];
        check_gradient(stops[..], 0);
    }
    let greys: u32[4] = [0x0b0b0c, 0x1c1917, 0x8a8580, 0xe7e5e4];
    check_gradient(greys[..], 0);
    // A heat scale through violet, magenta, red and orange to pale yellow: within 0.8 of lightness.
    let heat: u32[7] = [0x1b1030, 0x45125a, 0x86195d, 0xc62a4a, 0xee5f2c, 0xf8a21c, 0xfde68a];
    check_gradient(heat[..], 8);
}

// `color_for_profile` gives painters the colour each profile is sent.
fn indexed(index: u8) -> loon::Color { return loon::Color.Indexed { index }; }

fn for_profile() {
    let accent = loon::rgb(0xbd93f9);
    assert(loon::color_for_profile(accent, loon::ColorProfile.TrueColor) == accent);
    assert(loon::color_for_profile(accent, loon::ColorProfile.Ansi256) == indexed(141));
    assert(loon::color_for_profile(accent, loon::ColorProfile.Ansi16) == indexed(12));
    assert(loon::color_for_profile(accent, loon::ColorProfile.Monochrome) == loon::Color.Default);
    let dark = loon::rgb(0x1c1917);
    assert(loon::color_for_profile(dark, loon::ColorProfile.Ansi16) == indexed(0));
    let palette = indexed(196);
    assert(loon::color_for_profile(palette, loon::ColorProfile.TrueColor) == palette);
    assert(loon::color_for_profile(palette, loon::ColorProfile.Ansi256) == palette);
    assert(loon::color_for_profile(palette, loon::ColorProfile.Ansi16) == indexed(9));
    assert(loon::color_for_profile(loon::Color.Default, loon::ColorProfile.Ansi256) == loon::Color.Default);

    // A pair is what the encoder writes: Solarized cyan text stays visible on its dark ground, and a
    // near-uniform pair stays one colour.
    let fg, bg = loon::colors_for_profile(loon::rgb(0x2aa198), loon::rgb(0x002b36), loon::ColorProfile.Ansi16);
    assert(fg == indexed(6) && bg == indexed(0));
    let grey, ground = loon::colors_for_profile(loon::rgb(0xb48ead), loon::rgb(0x3b4252), loon::ColorProfile.Ansi16);
    assert(grey == indexed(7) && ground == indexed(8));
    let same, other = loon::colors_for_profile(loon::rgb(0x262626), loon::rgb(0x222222), loon::ColorProfile.Ansi16);
    assert(same == indexed(0) && other == indexed(0));
    let rgb_fg, rgb_bg = loon::colors_for_profile(accent, dark, loon::ColorProfile.TrueColor);
    assert(rgb_fg == accent && rgb_bg == dark);
    // Byte for byte the encoder's choice, over pairs of random colours in every profile.
    var seed: u64 = 12;
    for profile in [loon::ColorProfile.Monochrome, loon::ColorProfile.Ansi16, loon::ColorProfile.Ansi256, loon::ColorProfile.TrueColor] {
        for n in 3000 {
            seed = seed * 6364136223846793005 + 1442695040888963407;
            let a = loon::rgb(((seed >> 16) & 0xffffff) as u32);
            let b = loon::rgb(((seed >> 40) & 0xffffff) as u32);
            let style = loon::Style { fg: a, bg: b, .. };
            let sgr = loon::detail_sgr_of(style, profile);
            let f, g = loon::colors_for_profile(a, b, profile);
            assert(f == loon::detail_sgr_value_color(sgr.fg) && g == loon::detail_sgr_value_color(sgr.bg));
            let alone = loon::Style { fg: a, .. };
            assert(loon::color_for_profile(a, profile) == loon::detail_sgr_value_color(loon::detail_sgr_of(alone, profile).fg));
        }
    }
}

// The ramp from pale yellow through amber, orange, crimson and violet to near black, in 64 steps, at each profile.
// Each line lists the entries in order with how many steps each covers, so a change in banding or hue shows in the
// output and the expected runs below.
fn ramp_colors(colors: u32[>..]&) {
    let stops = [loon::GradientStop { 0.0, 0xfde68a }, loon::GradientStop { 0.2, 0xf8a21c }, loon::GradientStop { 0.4, 0xee5f2c },
                 loon::GradientStop { 0.6, 0xc62a4a }, loon::GradientStop { 0.8, 0x5b21b6 }, loon::GradientStop { 1.0, 0x0b0b0c }];
    for i in 64 {
        match loon::gradient_color(stops[..], i / 63.0) {
            Rgb v => { colors.push(((v.red as u32) << 16) | ((v.green as u32) << 8) | v.blue); },
            _ => { assert(false); },
        }
    }
}

fn index_of(color: loon::Color) -> i32 {
    match color { Indexed i => { return i.index; }, _ => { return -1; } }
}

// The distinct entries in order, and each one's run length; an entry may not come back after another.
fn runs(indices: const i32[:], entries: i32[>..]&, lengths: i32[>..]&) {
    for index in indices {
        if entries.len > 0 && entries[entries.len - 1] == index { lengths[lengths.len - 1]++; continue; }
        for seen in entries { assert(seen != index); }
        entries.push(index);
        lengths.push(1);
    }
}

fn show(name: const u8[:], entries: const i32[:], lengths: const i32[:]) {
    var line: u8[>..] = [];
    line.append(name);
    line.append(":");
    for i in entries.len { line.append(" "); loon::detail_number(line, entries[i]); line.append("x"); loon::detail_number(line, lengths[i]); }
    print(line);
}

// Asserts that each entry `shown` for `colors` keeps at least 85 per cent of its colour's OKLab chroma and comes
// within 25 degrees of its hue (a grey for a grey colour, or for a near-black one, excepted), and, for `direction` 1
// or -1, that the entries' lightness never steps against it.
fn faithful(colors: const u32[:], shown: const i32[:], direction: i32) {
    for i in colors.len {
        let source = loon::detail_ramp_lab(colors[i]);
        let entry = loon::detail_ramp_lab(loon::detail_ansi_rgb(shown[i]));
        if i > 0 && direction != 0 {
            let step = loon::PALETTE_LIGHTNESS[shown[i] - 16] - loon::PALETTE_LIGHTNESS[shown[i - 1] - 16];
            assert(step * direction >= 0);
        }
        if source.chroma < 30 || (entry.chroma < 30 && source.lightness < 250) { continue; }
        assert(100 * entry.chroma >= 85 * source.chroma);
        // detail_hue_miss is 1000 times one minus the cosine: 94 is 25 degrees.
        assert(loon::detail_hue_miss(source, entry) <= 94);
    }
}

// Converts `stops` in `steps` colours as `color_scale` does, and lists the 256-colour entries in order, as a ramp
// and one colour at a time.
fn scale_entries(label: const u8[:], stops: const loon::GradientStop[:], steps: i64, colors: u32[>..]&, shown: i32[>..]&) {
    for i in steps {
        match loon::gradient_color(stops, (i as f64) / (steps - 1)) {
            Rgb v => { colors.push(((v.red as u32) << 16) | ((v.green as u32) << 8) | v.blue); },
            _ => { assert(false); },
        }
    }
    var scale = loon::ColorScale { .. };
    loon::color_scale(scale, stops, loon::ColorProfile.Ansi256, steps);
    for c in scale.colors { shown.push(index_of(c)); }
    var single: i32[>..] = [];
    for c in colors { single.push(loon::detail_ansi256(c)); }
    var entries: i32[>..] = [];
    var lengths: i32[>..] = [];
    var line:    u8[>..]  = [];
    line.append(label);
    runs(shown[..], entries, lengths);
    show(line[..], entries[..], lengths[..]);
    entries.clear();
    lengths.clear();
    line.append(", one by one");
    distinct_runs(single[..], entries, lengths);
    show(line[..], entries[..], lengths[..]);
}

// Like `runs`, for lists that may come back to an entry.
fn distinct_runs(indices: const i32[:], entries: i32[>..]&, lengths: i32[>..]&) {
    for index in indices {
        if entries.len > 0 && entries[entries.len - 1] == index { lengths[lengths.len - 1]++; continue; }
        entries.push(index);
        lengths.push(1);
    }
}

// Three more gradients at 256 colours, so the rule is not fitted to one: each entry keeps its colour's chroma and
// hue, lightness follows the gradient, and nothing is worse than one colour at a time.
fn ramp_gradients() {
    // Orpheo's signal scale: near-black through deep purple, crimson and orange to pale yellow, in 32 steps. One
    // colour at a time it fades to dusty pink at 167 in the crimson; v0.7.0 went 131 and 167 there and began at navy
    // 17. The near-black end is a grey.
    let signal = [loon::GradientStop { 0.0, 0x1b1030 }, loon::GradientStop { 1.0 / 6.0, 0x45125a },
                  loon::GradientStop { 2.0 / 6.0, 0x86195d }, loon::GradientStop { 3.0 / 6.0, 0xc62a4a },
                  loon::GradientStop { 4.0 / 6.0, 0xee5f2c }, loon::GradientStop { 5.0 / 6.0, 0xf8a21c },
                  loon::GradientStop { 1.0, 0xfde68a }];
    var colors: u32[>..] = [];
    var shown:  i32[>..] = [];
    scale_entries("256, signal", signal[..], 32, colors, shown);
    faithful(colors[..], shown[..], 1);
    var entries: i32[>..] = [];
    var lengths: i32[>..] = [];
    runs(shown[..], entries, lengths);
    let signal_runs: i32[] = [234, 53, 89, 125, 160, 166, 202, 208, 214, 221];
    assert(entries[..] == signal_runs[..]);

    // Deep blue to near-white: blues while it has chroma, then greys (one at a time it starts in grey, 236 to 240).
    let blue_white = [loon::GradientStop { 0.0, 0x172554 }, loon::GradientStop { 1.0, 0xeff6ff }];
    colors.clear();
    shown.clear();
    scale_entries("256, blue to white", blue_white[..], 32, colors, shown);
    faithful(colors[..], shown[..], 1);
    entries.clear();
    lengths.clear();
    runs(shown[..], entries, lengths);
    let blue_runs: i32[] = [17, 18, 25, 60, 67, 103, 110, 146, 250, 251, 252, 188, 253, 254, 255];
    assert(entries[..] == blue_runs[..]);

    // Green to red, through a dull olive midpoint whose lightness dips: one at a time it greys at 241 and steps back
    // in lightness three times; as a ramp it keeps chroma through the dip with no step back.
    let green_red = [loon::GradientStop { 0.0, 0x16a34a }, loon::GradientStop { 1.0, 0xdc2626 }];
    colors.clear();
    shown.clear();
    scale_entries("256, green to red", green_red[..], 32, colors, shown);
    faithful(colors[..], shown[..], 0);
    entries.clear();
    lengths.clear();
    runs(shown[..], entries, lengths);
    let green_runs: i32[] = [35, 64, 94, 124, 160];
    assert(entries[..] == green_runs[..]);
    var single: i32[>..] = [];
    for c in colors { single.push(loon::detail_ansi256(c)); }
    let a = loon::ramp_faults(colors[..], shown[..]);
    let b = loon::ramp_faults(colors[..], single[..]);
    assert(a.reversals == 0 && b.reversals == 3 && a.greyed == 0 && b.greyed > 0);
}

fn ramp() {
    var colors: u32[>..] = [];
    ramp_colors(colors);
    var out: loon::Color[>..] = [];
    loon::palette_ramp(colors[..], loon::ColorProfile.TrueColor, out);
    for i in 64 { assert(out[i] == loon::rgb(colors[i])); }

    // 256 colours one by one: each the nearest entry, but lightness steps back at 125 to 126, and the hue swings
    // (215 at 30 degrees, 214 at 41, 208 at 31; 55, 54, 53 drift to magenta while the ramp stays violet).
    var single: i32[>..] = [];
    for c in colors { single.push(loon::detail_ansi256(c)); }
    var entries: i32[>..] = [];
    var lengths: i32[>..] = [];
    runs(single[..], entries, lengths);
    show("256, one by one", entries[..], lengths[..]);
    let single_runs: i32[] = [222, 221, 215, 214, 208, 202, 167, 161, 125, 126, 90, 55, 54, 53, 235, 234, 233, 232];
    assert(entries[..] == single_runs[..]);

    // 256 colours as a ramp: lightness only falls, every entry keeps its colour's chroma and hue (see `faithful`),
    // and hue only turns the ramp's way but once: 55 to 54, 12 degrees back toward magenta where the violet holds
    // still (navy 17 would be 30 degrees off).
    loon::palette_ramp(colors[..], loon::ColorProfile.Ansi256, out);
    var ramped: i32[>..] = [];
    for c in out { ramped.push(index_of(c)); }
    entries.clear();
    lengths.clear();
    runs(ramped[..], entries, lengths);
    show("256, as a ramp", entries[..], lengths[..]);
    let ramp_runs: i32[] = [222, 221, 214, 208, 202, 166, 196, 160, 125, 90, 55, 54, 234, 233, 232];
    assert(entries[..] == ramp_runs[..]);
    faithful(colors[..], ramped[..], -1);
    var back = 0;
    for i in 1..entries.len {
        let shown = loon::detail_ramp_lab(loon::detail_ansi_rgb(entries[i]));
        let before = loon::detail_ramp_lab(loon::detail_ansi_rgb(entries[i - 1]));
        // The ramp's hue falls from 96 through red to 294 degrees (OKLab): a turn up is a step back.
        let turn = loon::detail_lab_turn(before, shown);
        if turn > 5 { back++; assert(entries[i] == 54 && turn <= 15); }
    }
    assert(back == 1);

    // Other gradients: the ramp is never worse than one colour at a time in lightness order, greys or hue turns,
    // and never much coarser (two thirds of the bands) unless it is better in one of them.
    let green = [loon::GradientStop { 0.0, 0x052e16 }, loon::GradientStop { 1.0, 0xdcfce7 }];
    let viridis = [loon::GradientStop { 0.0, 0x440154 }, loon::GradientStop { 0.25, 0x3b528b }, loon::GradientStop { 0.5, 0x21918c },
                   loon::GradientStop { 0.75, 0x5ec962 }, loon::GradientStop { 1.0, 0xfde725 }];
    let magma = [loon::GradientStop { 0.0, 0x000004 }, loon::GradientStop { 0.25, 0x51127c }, loon::GradientStop { 0.5, 0xb73779 },
                 loon::GradientStop { 0.75, 0xfc8961 }, loon::GradientStop { 1.0, 0xfcfdbf }];
    let blue_red = [loon::GradientStop { 0.0, 0x0000ff }, loon::GradientStop { 1.0, 0xff0000 }];
    let greys = [loon::GradientStop { 0.0, 0x000000 }, loon::GradientStop { 1.0, 0xffffff }];
    let teal_orange = [loon::GradientStop { 0.0, 0x0f766e }, loon::GradientStop { 0.5, 0xf5f5f5 }, loon::GradientStop { 1.0, 0xc2410c }];
    var index = 0;
    for stops in [green[..], viridis[..], magma[..], blue_red[..], greys[..], teal_orange[..]] {
        var sampled: u32[>..] = [];
        for i in 64 {
            match loon::gradient_color(stops, i / 63.0) {
                Rgb v => { sampled.push(((v.red as u32) << 16) | ((v.green as u32) << 8) | v.blue); },
                _ => { assert(false); },
            }
        }
        var converted: loon::Color[>..] = [];
        loon::palette_ramp(sampled[..], loon::ColorProfile.Ansi256, converted);
        var mine:   i32[>..] = [];
        var theirs: i32[>..] = [];
        for c in converted { mine.push(index_of(c)); }
        for c in sampled { theirs.push(loon::detail_ansi256(c)); }
        let a = loon::ramp_faults(sampled[..], mine[..]);
        let b = loon::ramp_faults(sampled[..], theirs[..]);
        assert(a.reversals <= b.reversals && a.greyed <= b.greyed && a.turns <= b.turns);
        let better = a.reversals < b.reversals || a.greyed < b.greyed || a.turns < b.turns;
        assert(better || 3 * a.bands >= 2 * b.bands);
        if index == 0 {
            // Dark to light green: eight greens (one at a time gives 22 bands, 15 of them greys, and 7 greens).
            assert(a.greyed == 0 && a.bands == 8 && a.hued == 8 && b.hued == 7 && b.greyed > 0);
        }
        if index == 5 {
            // Teal to orange through near-white: no hue turn and no grey for a hued colour, at 18 bands to 24.
            assert(a.turns == 0 && a.greyed == 0 && b.greyed == 3 && a.bands == 18);
        }
        index++;
    }
    let ours = loon::ramp_faults(colors[..], ramped[..]);
    let alone = loon::ramp_faults(colors[..], single[..]);
    assert(ours.reversals == 0 && alone.reversals == 1 && ours.greyed < alone.greyed);

    // 16 colours: bright yellow, bright red, red, magenta, blue, black. Six hues leave nothing to choose.
    loon::palette_ramp(colors[..], loon::ColorProfile.Ansi16, out);
    var sixteen: i32[>..] = [];
    for i in 64 {
        sixteen.push(index_of(out[i]));
        assert(sixteen[i] == loon::detail_ansi16(colors[i]));
    }
    entries.clear();
    lengths.clear();
    runs(sixteen[..], entries, lengths);
    show("16", entries[..], lengths[..]);
    let sixteen_runs: i32[] = [11, 9, 1, 5, 4, 0];
    assert(entries[..] == sixteen_runs[..]);
    loon::palette_ramp(colors[..], loon::ColorProfile.Monochrome, out);
    for c in out { assert(c == loon::Color.Default); }
}

fn main() {
    expected_mappings();
    symmetric();
    pairs();
    surfaces();
    gradients();
    ramp();
    ramp_gradients();
    for_profile();
    nearest_256();
    print("Colour conversion checks passed");
}
