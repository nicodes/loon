namespace loon;

import std;
import math;
import src.core.frame;
import src.core.layout;
import src.core.style;
import src.terminal.ansi;
import src.widgets.indicators;

// Chart primitives that draw finer than a cell: bars to an eighth of a cell, a colour scale that stays smooth in
// every colour profile, and a heat map with two values to a cell. Line and scatter plots are the braille
// `Canvas`; pixel art and images are the `Surface` modes (half blocks to octants).

// A bar from the left edge of `area` across `fraction` of its width, to an eighth of a cell, on every row of the
// area. Fractions outside 0 to 1 are clamped; NaN draws nothing. The rest of the area is left as it is. The bar
// is block glyphs in the style's `fg`; the cell at its end is a partial block in `fg` on `bg`, so give `bg` the
// colour behind the bar.
fn horizontal_bar(frame: Frame&, area: Rect, fraction: f64, style: Style = Style { .. }) {
    let clip = intersect(frame.area, area);
    if clip.width == 0 || clip.height == 0 { return; }
    let eighths = (detail_ratio(fraction) * area.width * 8.0 + 0.5) as! i64;
    for column in clip.width {
        let x = clip.x + column;
        let level = clamp(eighths - ((x as i64) - area.x) * 8, 0, 8);
        if level == 0 { continue; }
        for row in clip.height { detail_cell(frame, x, clip.y + row, detail_horizontal_block(level), style); }
    }
}

// A bar from the bottom of `area` up `fraction` of its height, to an eighth of a cell, in every column of the
// area.
fn vertical_bar(frame: Frame&, area: Rect, fraction: f64, style: Style = Style { .. }) {
    let clip = intersect(frame.area, area);
    if clip.width == 0 || clip.height == 0 { return; }
    let eighths = (detail_ratio(fraction) * area.height * 8.0 + 0.5) as! i64;
    let bottom = detail_bottom(area) - 1;
    for row in clip.height {
        let y = clip.y + row;
        let level = clamp(eighths - (bottom - y) * 8, 0, 8);
        if level == 0 { continue; }
        for column in clip.width { detail_cell(frame, clip.x + column, y, detail_vertical_block(level), style); }
    }
}

// A gradient converted once for a colour profile: `steps` colours sampled evenly from the stops and converted
// together with `palette_ramp`, so at 256 colours the bands fall in order of lightness without hue swinging back
// and forth. Build one when the profile is known (and again if it changes), then look colours up by value.
root struct ColorScale {
    colors:  Color[>..]   = [],
    profile: ColorProfile = ColorProfile.TrueColor,
}

// Fills `scale` with `steps` colours (2 to 4096) of the gradient for `profile`. A gradient with no usable stop
// gives an empty scale, whose colour is always Color.Default.
fn color_scale(scale: ColorScale&, stops: const GradientStop[:], profile: ColorProfile, steps: i64 = 64) {
    let count = clamp(steps, 2, 4096);
    var sampled: u32[>..] = [];
    for i in count {
        match gradient_color(stops, (i as f64) / (count - 1)) {
            Rgb c => { sampled.push(((c.red as u32) << 16) | ((c.green as u32) << 8) | c.blue); },
            _ => { scale.colors.clear(); scale.profile = profile; return; },
        }
    }
    palette_ramp(sampled[..], profile, scale.colors);
    scale.profile = profile;
}

// The scale's colour for `value` between `low` and `high` (either order), clamped to the ends. NaN, an empty
// scale or `low` equal to `high` gives `missing`.
fn scale_color(scale: const ColorScale&, value: f64, low: f64, high: f64, missing: Color = Color.Default) -> Color {
    if scale.colors.len == 0 || !(value == value) || !(high != low) { return missing; }
    let position = detail_ratio((value - low) / (high - low));
    let index = (position * (scale.colors.len - 1) + 0.5) as! i64;
    return scale.colors[clamp(index, 0, scale.colors.len - 1)];
}

// Shading for a colourless (Monochrome) heat map: blank, light, medium, dark shade and full block.
fn detail_shade(position: f64) -> const u8[:] {
    let glyphs = [" ", "░", "▒", "▓", "█"];
    return glyphs[clamp((position * 4.0 + 0.5) as! i64, 0, 4)];
}

// One heat-map cell with two values, the upper half `top` and the lower half `bottom`: an upper half block in
// the top colour on the bottom colour, or a blank in the bottom colour when the two are the same. Default (a
// missing value) leaves that half in the terminal's own background.
fn heat_cell(frame: Frame&, x: i32, y: i32, top: Color, bottom: Color) {
    if top == bottom { detail_cell(frame, x, y, " ", Style { bg: bottom, .. }); return; }
    if top == Color.Default { detail_cell(frame, x, y, "▄", Style { fg: bottom, .. }); return; }
    detail_cell(frame, x, y, "▀", Style { fg: top, bg: bottom, .. });
}

// A heat map of `values`, row by row with `columns` values to a row, scaled from `low` to `high`. Each cell
// shows one column and two rows (`heat_cell`), so `area` needs half as many rows as the data; values that do
// not fit are cut off. NaN marks a missing value. In Monochrome, where a scale has no colours, each cell is
// shaded by the mean of its two values instead.
fn heatmap(frame: Frame&, area: Rect, values: const f64[:], columns: i64, scale: const ColorScale&, low: f64,
           high: f64) {
    let clip = intersect(frame.area, area);
    if clip.width == 0 || clip.height == 0 || columns <= 0 { return; }
    // Without overflow for any `columns`: a row index is below `rows`, so `upper * columns` stays within the data.
    let rows = values.len / columns + (if values.len % columns != 0 { 1 } else { 0 });
    for cell_row in clip.height {
        let y = clip.y + cell_row;
        let upper = 2 * ((y as i64) - area.y);
        if upper >= rows { break; }
        for cell_column in clip.width {
            let x = clip.x + cell_column;
            let column = (x as i64) - area.x;
            if column >= columns { break; }
            let first = upper * columns + column;
            let a = if first < values.len { values[first] } else { 0.0 / 0.0 };
            let b = if first < values.len && columns < values.len - first { values[first + columns] } else { 0.0 / 0.0 };
            if scale.profile == ColorProfile.Monochrome {
                let have_a = a == a;
                let have_b = b == b;
                if !have_a && !have_b { continue; }
                let mean = if have_a && have_b { (a + b) / 2.0 } else if have_a { a } else { b };
                let position = if high != low { detail_ratio((mean - low) / (high - low)) } else { 0.0 };
                detail_cell(frame, x, y, detail_shade(position), Style { .. });
                continue;
            }
            heat_cell(frame, x, y, scale_color(scale, a, low, high), scale_color(scale, b, low, high));
        }
    }
}
