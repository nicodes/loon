import loon from "..";
import std;

// Chart primitives: eighth-block bars, colour scales and the half-block heat map.

fn row(frame: const loon::Frame&, y: i32, out: u8[>..]&) {
    out.clear();
    for x in frame.area.width { out.append(loon::glyph_at(frame, x, y)); }
}

fn bars() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 4, 3));
    var line: u8[>..] = [];
    // 0.55 of 4 cells is 17.6 eighths, drawn as 18: two full cells and a quarter block.
    loon::horizontal_bar(frame, loon::Rect { 0, 0, 4, 1 }, 0.55, loon::Style { fg: loon::rgb(0xf8a21c), .. });
    row(frame, 0, line);
    assert(line == "██▎ ");
    let cell, _ = loon::cell_at(frame, 0, 0);
    assert(cell.style.fg == loon::rgb(0xf8a21c));
    loon::horizontal_bar(frame, loon::Rect { 0, 1, 4, 1 }, 2.0);
    row(frame, 1, line);
    assert(line == "████");
    loon::horizontal_bar(frame, loon::Rect { 0, 2, 4, 1 }, 0.0 / 0.0);
    row(frame, 2, line);
    assert(line == "    ");

    // Vertical: 0.4 of 3 rows is 9.6 eighths, drawn as 10: a full cell under a quarter block.
    var tall = loon::Frame { .. };
    assert(loon::begin(tall, 2, 3));
    loon::vertical_bar(tall, loon::Rect { 0, 0, 1, 3 }, 0.4);
    loon::vertical_bar(tall, loon::Rect { 1, 0, 1, 3 }, 1.0 / 24.0);
    row(tall, 0, line);
    assert(line == "  ");
    row(tall, 1, line);
    assert(line == "▂ ");
    row(tall, 2, line);
    assert(line == "█▁");
    // Clipped to the frame: nothing is drawn outside it.
    loon::vertical_bar(tall, loon::Rect { 1, -2, 4, 5 }, 1.0);
    row(tall, 0, line);
    assert(line == " █");
}

const STOPS = [loon::GradientStop { 0.0, 0x0b0b0c }, loon::GradientStop { 0.5, 0xc62a4a }, loon::GradientStop { 1.0, 0xfde68a }];

fn scales() {
    var scale = loon::ColorScale { .. };
    loon::color_scale(scale, STOPS[..], loon::ColorProfile.TrueColor, 5);
    assert(scale.colors.len == 5 && scale.colors[0] == loon::rgb(0x0b0b0c) && scale.colors[4] == loon::rgb(0xfde68a));
    assert(loon::scale_color(scale, 10.0, 0.0, 10.0) == loon::rgb(0xfde68a));
    assert(loon::scale_color(scale, 50.0, 0.0, 10.0) == loon::rgb(0xfde68a));
    assert(loon::scale_color(scale, -1.0, 0.0, 10.0) == loon::rgb(0x0b0b0c));
    assert(loon::scale_color(scale, 5.0, 0.0, 10.0) == loon::rgb(0xc62a4a));
    assert(loon::scale_color(scale, 5.0, 10.0, 0.0) == loon::rgb(0xc62a4a));
    assert(loon::scale_color(scale, 0.0 / 0.0, 0.0, 10.0) == loon::Color.Default);
    assert(loon::scale_color(scale, 1.0, 3.0, 3.0, loon::rgb(0x123456)) == loon::rgb(0x123456));

    // At 256 colours every step is a palette entry, falling in lightness from the top of the scale down.
    loon::color_scale(scale, STOPS[..], loon::ColorProfile.Ansi256, 32);
    assert(scale.colors.len == 32 && scale.profile == loon::ColorProfile.Ansi256);
    var last = 1001;
    var i = scale.colors.len - 1;
    loop {
        match scale.colors[i] {
            Indexed entry => {
                assert(entry.index >= 16);
                let lightness = loon::PALETTE_LIGHTNESS[entry.index - 16] as i32;
                assert(lightness <= last);
                last = lightness;
            },
            _ => { assert(false); },
        }
        if i == 0 { break; }
        i--;
    }
    loon::color_scale(scale, STOPS[..], loon::ColorProfile.Ansi16, 8);
    for c in scale.colors { match c { Indexed entry => { assert(entry.index < 16); }, _ => { assert(false); } } }
    let empty: loon::GradientStop[0] = [];
    loon::color_scale(scale, empty[..], loon::ColorProfile.TrueColor);
    assert(scale.colors.len == 0 && loon::scale_color(scale, 1.0, 0.0, 2.0) == loon::Color.Default);
}

fn heat() {
    var scale = loon::ColorScale { .. };
    loon::color_scale(scale, STOPS[..], loon::ColorProfile.TrueColor, 3);
    let nothing = 0.0 / 0.0;
    // Three columns and three rows: two cell rows, the second with only its upper half.
    let values: f64[9] = [0.0, 1.0, 2.0,
                          2.0, 1.0, nothing,
                          1.0, nothing, 0.0];
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 4, 2));
    loon::heatmap(frame, loon::Rect { 0, 0, 4, 2 }, values[..], 3, scale, 0.0, 2.0);
    var line: u8[>..] = [];
    row(frame, 0, line);
    assert(line == "▀ ▀ ");
    let first, _ = loon::cell_at(frame, 0, 0);
    assert(first.style.fg == loon::rgb(0x0b0b0c) && first.style.bg == loon::rgb(0xfde68a));
    let same, _ = loon::cell_at(frame, 1, 0);
    assert(same.style.bg == loon::rgb(0xc62a4a));
    let missing, _ = loon::cell_at(frame, 2, 0);
    assert(missing.style.fg == loon::rgb(0xfde68a) && missing.style.bg == loon::Color.Default);
    row(frame, 1, line);
    assert(line == "▀ ▀ ");
    let blank, _ = loon::cell_at(frame, 1, 1);
    assert(blank.style.bg == loon::Color.Default);
    // Only the lower half known: a lower half block.
    loon::heat_cell(frame, 3, 0, loon::Color.Default, loon::rgb(0xc62a4a));
    assert(loon::glyph_at(frame, 3, 0) == "▄");

    // Monochrome shades each cell by the mean of its values.
    loon::color_scale(scale, STOPS[..], loon::ColorProfile.Monochrome, 3);
    var plain = loon::Frame { .. };
    assert(loon::begin(plain, 3, 1));
    loon::heatmap(plain, plain.area, values[..6], 3, scale, 0.0, 2.0);
    row(plain, 0, line);
    assert(line == "▒▒█");
}

fn main() {
    bars();
    scales();
    heat();
    // Any column count is safe, up to the largest.
    var wide = loon::Frame { .. };
    assert(loon::begin(wide, 4, 2));
    var scale = loon::ColorScale { .. };
    loon::color_scale(scale, STOPS[..], loon::ColorProfile.TrueColor, 3);
    let few: f64[3] = [0.0, 1.0, 2.0];
    loon::heatmap(wide, wide.area, few[..], 9223372036854775807, scale, 0.0, 2.0);
    loon::heatmap(wide, wide.area, few[..], 2, scale, 0.0, 2.0);
    print("Chart primitive checks passed");
}
