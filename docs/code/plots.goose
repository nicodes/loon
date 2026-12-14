import loon from "nicodes/loon@v0.7.0";
import os;

fn main() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 40, 9));

    // Bars to an eighth of a cell: across from the left, up from the bottom.
    let amber = loon::Style { fg: loon::rgb(0xf8a21c), .. };
    loon::horizontal_bar(frame, loon::Rect { 0, 0, 20, 1 }, 0.73, amber);
    loon::horizontal_bar(frame, loon::Rect { 0, 1, 20, 1 }, 0.31, amber);
    for i in 20 as i32 {
        let value = i / 19.0;
        loon::vertical_bar(frame, loon::Rect { 20 + i, 0, 1, 3 }, value * value, amber);
    }

    // A colour scale for the session's profile: at 256 colours its steps are palette entries in order of lightness.
    let stops = [loon::GradientStop { 0.0, 0x0b0b0c }, loon::GradientStop { 0.5, 0xc62a4a }, loon::GradientStop { 1.0, 0xfde68a }];
    var scale = loon::ColorScale { .. };
    loon::color_scale(scale, stops[..], loon::ColorProfile.Ansi256, 8);
    var entries: u8[>..] = [];
    for c in scale.colors {
        match c { Indexed i => { entries.append(str(i.index, " ")); }, _ => {} }
    }

    // A heat map with two rows of values to a cell. Monochrome shades by value; colour profiles use the scale.
    var values: f64[>..] = [];
    for row in 8 {
        for column in 40 { values.push((column / 4 + row) % 10); }
    }
    loon::color_scale(scale, stops[..], loon::ColorProfile.Monochrome);
    loon::heatmap(frame, loon::Rect { 0, 3, 40, 4 }, values[..], 40, scale, 0.0, 9.0);
    loon::text(frame, frame.area, 0, 8, str("256: ", entries));

    var output: u8[>..] = [];
    loon::snapshot(frame, output);
    write_stdout(output);
}
