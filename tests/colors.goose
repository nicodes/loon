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
// saturated accents, and a dark-to-bright heat scale.
struct Expected { rgb: u32, index256: i32, foreground16: i32, background16: i32 }

const EXPECTED = [
    Expected { 0x000000, 16, 0, 0 },
    Expected { 0xffffff, 231, 15, 15 },
    Expected { 0xff0000, 196, 9, 9 },
    Expected { 0x00ff00, 46, 10, 10 },
    Expected { 0x0000ff, 21, 12, 12 },
    Expected { 0x000080, 18, 4, 4 },
    Expected { 0x008080, 30, 6, 6 },
    Expected { 0x808080, 244, 8, 8 },
    Expected { 0xa8a8a8, 248, 7, 7 },
    Expected { 0xe7e5e4, 254, 15, 15 },
    // Near-black grounds stay black; a dark track or rule stays visible as a foreground.
    Expected { 0x0b0b0c, 232, 0, 0 },
    Expected { 0x121212, 233, 0, 0 },
    Expected { 0x1c1917, 234, 8, 0 },
    Expected { 0x1e1e2e, 235, 8, 0 },
    Expected { 0x3b4252, 238, 8, 8 },
    // Pastel and saturated accents keep their hue instead of becoming white or grey.
    Expected { 0xfde68a, 222, 11, 11 },
    Expected { 0xf1fa8c, 228, 11, 11 },
    Expected { 0xbd93f9, 141, 12, 12 },
    Expected { 0xff79c6, 212, 13, 13 },
    Expected { 0x8be9fd, 117, 14, 14 },
    Expected { 0x50fa7b, 84, 10, 10 },
    Expected { 0xd08770, 173, 9, 9 },
    Expected { 0x400000, 52, 1, 0 },
    // A heat scale: dark violet, purple, magenta, crimson, orange, amber, pale yellow.
    Expected { 0x1b1030, 234, 4, 0 },
    Expected { 0x45125a, 53, 5, 5 },
    Expected { 0x86195d, 89, 5, 5 },
    Expected { 0xc62a4a, 161, 9, 9 },
    Expected { 0xee5f2c, 202, 9, 9 },
    Expected { 0xf8a21c, 214, 11, 11 },
];

fn expected_mappings() {
    for e in EXPECTED {
        assert(loon::detail_ansi256(e.rgb) == e.index256);
        assert(loon::detail_ansi16(e.rgb, false) == e.foreground16);
        assert(loon::detail_ansi16(e.rgb, true) == e.background16);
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

// A dark-to-bright gradient stays in order of brightness after conversion, in both palettes and for both
// foregrounds and backgrounds. In 256 colours a step may go back by at most `slack` tenths of lightness: a
// gradient through several hues crosses cube levels on different channels at different points.
fn check_gradient(stops: const u32[:], slack: i32) {
    var last256 = -1;
    var last16 = [-1, -1];
    for s in stops.len - 1 {
        for step in 33 {
            let color = mix(stops[s], stops[s + 1], step as i32, 32);
            let shown = loon::PALETTE_LIGHTNESS[loon::detail_ansi256(color) - 16] as i32;
            assert(shown + slack >= last256);
            last256 = max(last256, shown);
            for side in 2 {
                let t = tier(loon::detail_ansi16(color, side == 1));
                assert(t >= last16[side]);
                last16[side] = t;
            }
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

fn main() {
    expected_mappings();
    gradients();
    nearest_256();
    print("Colour conversion checks passed");
}
