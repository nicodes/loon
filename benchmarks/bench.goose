// Loon benchmark harness. Pairs with benchmarks/reference/ratatui (the development-only Ratatui 0.30 reference):
// both programs build the same deterministic scenes and print one line per scenario,
//   name,median_ns_per_op,min_ns_per_op,max_ns_per_op,bytes
// goose build benchmarks/bench.goose -o loon-bench && loon-bench [filter]
import loon from "..";
import std;
import os;

let ALPHABET = "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau upsilon phi chi psi omega ";
let CJK = "日本語の文章を折り返す試験です。漢字とかなが混ざった長い行を幅で分けます。";
let COMBINING = "éàô üñ ž ";

var filter:       u8[>..] = [];
var label_buffer: u8[>..] = [];

fn label(a: const u8[:], b: const u8[:] = "", c: const u8[:] = "") -> const u8[:] {
    label_buffer.clear();
    label_buffer.append(a);
    label_buffer.append(b);
    label_buffer.append(c);
    return label_buffer[..];
}

fn selected(name: const u8[:]) -> bool {
    return filter.len == 0 || find(name, filter) >= 0;
}

// Median, min and max nanoseconds per operation over reps batches of iters operations.
fn report<Run: fn()>(name: const u8[:], iters: i64, bytes: i64) {
    if !selected(name) { return; }
    let reps = 9;
    for warm in max(1, iters / 4) { Run(); }
    var times: i64[>..] = [];
    for rep in reps {
        let start = clock_ns();
        for i in iters { Run(); }
        times.push((clock_ns() - start) / iters);
    }
    var sorted = times[..];
    for i in sorted.len { for j in 0..sorted.len - 1 - i { if sorted[j] > sorted[j + 1] { let t = sorted[j]; sorted[j] = sorted[j + 1]; sorted[j + 1] = t; } } }
    print(name, ",", sorted[reps / 2], ",", sorted[0], ",", sorted[reps - 1], ",", bytes);
}

fn style_for(row: i32, part: i32) -> loon::Style {
    let k = (row + part) % 4;
    if k == 0 { return loon::Style { fg: loon::rgb(0xc86432), bold: true, .. }; }
    if k == 1 { return loon::Style { fg: loon::Color.Indexed { 2 }, .. }; }
    if k == 2 { return loon::Style { fg: loon::rgb(0x3264c8), bg: loon::rgb(0x101820), .. }; }
    return loon::Style { .. };
}

// Slices of the repeated alphabet, ASCII or CJK, one per (row, part).
root struct Pool { data: u8[>..] = [], ends: i64[>..] = [] }

fn pool_add(pool: Pool&, value: const u8[:]) { pool.data.append(value); pool.ends.push(pool.data.len); }
fn pool_get(pool: const Pool&, index: i64) -> const u8[:] {
    let start = if index == 0 { 0 } else { pool.ends[index - 1] };
    return pool.data[start..pool.ends[index]];
}

fn make_segments(out: Pool&, count: i64, length: i64, source: const u8[:]) {
    for i in count {
        var s: u8[>..] = [];
        var at = (i * 13) % 50;
        var n = 0;
        // Copy whole characters from the repeated source until the byte budget is met.
        while n < length {
            let ch = at % source.len;
            if source[ch] >= 128 && source[ch] < 192 { at += 1; continue; }
            var end = ch + 1;
            while end < source.len && source[end] >= 128 && source[end] < 192 { end += 1; }
            s.append(source[ch..end]);
            n += 1;
            at += end - ch;
        }
        pool_add(out, s);
    }
}

fn paint_grid(frame: loon::Frame&, segs: const Pool&, cjk: bool) {
    let w = frame.area.width;
    let part = w / 3;
    let chars = if cjk { (part - 2) / 2 } else { part - 2 };
    for y in frame.area.height {
        for k in 3 {
            loon::text(frame, frame.area, (k * part) as i32, y, pool_get(segs, y * 3 + k), style_for(y, k as i32));
        }
    }
}

fn bench_grid(width: i32, height: i32, cjk: bool, tag: const u8[:]) {
    let part = width / 3;
    let chars = if cjk { (part - 2) / 2 } else { part - 2 };
    let source = if cjk { CJK } else { ALPHABET };
    var segs = Pool { .. };
    make_segments(segs, height * 3, chars, source);
    var frame = loon::Frame { .. };
    report(label(tag, ".begin"), 200000 / (width * height) + 1, 0) { assert(loon::begin(frame, width, height)); }
    report(label(tag, ".render"), 200000 / (width * height) + 1, 0) {
        assert(loon::begin(frame, width, height));
        paint_grid(frame, segs, cjk);
    }
    // Two frames: B differs from A in `pct` percent of the rows.
    var other = Pool { .. };
    make_segments(other, height * 3, chars, source[17..]);
    var a = loon::Frame { .. };
    var b = loon::Frame { .. };
    assert(loon::begin(a, width, height));
    paint_grid(a, segs, cjk);
    let area = loon::Rect { 0, 0, width, height };
    for pct in [0, 1, 10, 100] {
        assert(loon::begin(b, width, height));
        var mixed = Pool { .. };
        for y in height {
            let changed_row = (y * 100) / height < pct || (pct == 1 && y == 0);
            for k in 3 {
                if changed_row { pool_add(mixed, pool_get(other, y * 3 + k)); } else { pool_add(mixed, pool_get(segs, y * 3 + k)); }
            }
        }
        paint_grid(b, mixed, cjk);
        var out: u8[>..] = [];
        assert(loon::encode_frame(a, b, area, loon::ViewportMode.Fullscreen, out));
        let bytes = out.len;
        var changed: loon::Point[>..] = [];
        var pname:   u8[>..]          = [];
        pname.append(tag);
        pname.append(".pct");
        format_int(pname, pct, 10, 0, '0');
        report(label(pname, ".diff"), 100000 / (width * height) + 1, changed.len) { loon::diff(a, b, changed); }
        // The session path: stage against the display, then commit (copy) the frame, alternating A and B.
        var display = loon::Frame { .. };
        var state = loon::Presentation { .. };
        let options = loon::TerminalOptions { size: loon::TerminalSize { width, height }, .. };
        assert(loon::stage_frame(state, display, a, options, out));
        loon::commit_frame(state, display, a, options);
        var flip = false;
        report(label(pname, ".present"), 100000 / (width * height) + 1, bytes) {
            if flip { assert(loon::stage_frame(state, display, a, options, out)); loon::commit_frame(state, display, a, options); }
            else { assert(loon::stage_frame(state, display, b, options, out)); loon::commit_frame(state, display, b, options); }
            flip = !flip;
        }
        report(label(pname, ".encode"), 100000 / (width * height) + 1, bytes) {
            assert(loon::encode_frame(a, b, area, loon::ViewportMode.Fullscreen, out));
        }
    }
    // Full repaint bytes (first frame).
    var out: u8[>..] = [];
    assert(loon::encode_frame(a, a, area, loon::ViewportMode.Fullscreen, out, true));
    report(label(tag, ".full_encode"), 100000 / (width * height) + 1, out.len) {
        assert(loon::encode_frame(a, a, area, loon::ViewportMode.Fullscreen, out, true));
    }
}

fn long_text(source: const u8[:], bytes: i64) -> u8[>..] {
    var s: u8[>..] = [];
    while s.len < bytes { s.append(source); }
    return s;
}

fn bench_paragraph() {
    let area = loon::Rect { 0, 0, 100, 500 };
    var frame = loon::Frame { .. };
    for case in 0..3 {
        let source = if case == 0 { ALPHABET } else if case == 1 { CJK } else { "éàô üñ ž alpha beta gamma " };
        let tag = if case == 0 { "ascii" } else if case == 1 { "cjk" } else { "combining" };
        let value = long_text(source, 12000);
        report(label("paragraph.", tag, ".word"), 40, 0) {
            assert(loon::begin(frame, 100, 500));
            loon::paragraph(frame, area, value, loon::Paragraph { wrap: loon::Wrap.WordTrim, .. });
        }
        report(label("paragraph.", tag, ".wordkeep"), 40, 0) {
            assert(loon::begin(frame, 100, 500));
            loon::paragraph(frame, area, value, loon::Paragraph { wrap: loon::Wrap.Word, .. });
        }
        report(label("paragraph.", tag, ".char"), 40, 0) {
            assert(loon::begin(frame, 100, 500));
            loon::paragraph(frame, area, value, loon::Paragraph { wrap: loon::Wrap.Character, .. });
        }
        var total = 0;
        report(label("textwidth.", tag), 400, 0) { total += loon::text_width(value); }
    }
}

fn bench_widgets(width: i32, height: i32, tag: const u8[:]) {
    var frame = loon::Frame { .. };
    let area = loon::Rect { 0, 0, width, height };
    // Table: 200 rows by 6 columns, header, selected row in the middle.
    var cells_text = Pool { .. };
    for i in 1200 {
        var s: u8[>..] = [];
        s.append("r");
        format_int(s, i, 10, 0, '0');
        s.append(" ");
        s.append(ALPHABET[(i * 7) % 40..(i * 7) % 40 + 6 + i % 9]);
        pool_add(cells_text, s);
    }
    var rows:       loon::TableRow[>..]  = [];
    var cell_store: loon::TableCell[>..] = [];
    for r in 200 { for c in 6 { cell_store.push(loon::TableCell { text: pool_get(cells_text, r * 6 + c), .. }); } }
    for r in 200 { rows.push(loon::TableRow { cells: cell_store[r * 6..r * 6 + 6], .. }); }
    var header_cells: loon::TableCell[>..] = [];
    for c in 6 { header_cells.push(loon::TableCell { text: "column", style: loon::StylePatch { bold: loon::Toggle.On, .. }, .. }); }
    var state = loon::TableState { row: 100, column: 2, offset: 90 };
    report(label("table.", tag), 400, 0) {
        assert(loon::begin(frame, width, height));
        loon::table(frame, area, rows, state, loon::Table { header: loon::TableRow { cells: header_cells[..], .. }, marker: ">", .. });
    }
    // List: 1000 items.
    var list_items: loon::ListItem[>..] = [];
    for i in 1000 { list_items.push(loon::ListItem { text: pool_get(cells_text, i % 1200), .. }); }
    var list_state = loon::ListState { selected: 500, offset: 490 };
    report(label("list.", tag), 800, 0) {
        assert(loon::begin(frame, width, height));
        loon::list(frame, area, list_items[..], list_state, loon::ListOptions { marker: "> ", .. });
    }
    // Chart: three datasets of 400 points, line graph, Braille.
    var sets: loon::PlotPoint[>..] = [];
    for s in 3 {
        for i in 400 { sets.push(loon::PlotPoint { i, 50.0 + 40.0 * sin_approx((i + s * 60) / 25.0) }); }
    }
    var datasets: loon::Dataset[>..] = [];
    for s in 3 {
        datasets.push(loon::Dataset { points: sets[s * 400..s * 400 + 400], label: "series", graph: loon::GraphType.Line,
            style: loon::Style { fg: loon::Color.Indexed { (s + 1) as u8 }, .. }, .. });
    }
    var xt: loon::AxisTick[>..] = [];
    var yt: loon::AxisTick[>..] = [];
    for i in 5 { xt.push(loon::AxisTick { i * 100, "x" }); yt.push(loon::AxisTick { i * 25, "y" }); }
    let opts = loon::Chart { x: loon::ChartAxis { min: 0.0, max: 400.0, ticks: xt[..], .. },
                             y: loon::ChartAxis { min: 0.0, max: 100.0, ticks: yt[..], .. }, .. };
    report(label("chart.", tag), 100, 0) {
        assert(loon::begin(frame, width, height));
        loon::chart(frame, area, datasets[..], opts);
    }
}

fn sin_approx(x: f64) -> f64 {
    // Bhaskara-free polynomial: deterministic across languages (same formula in the Rust reference).
    var t = x - 6.283185307179586 * ((x / 6.283185307179586) as i64);
    if t > 3.141592653589793 { t -= 6.283185307179586; }
    let b = 4.0 / 3.141592653589793;
    let c = -4.0 / (3.141592653589793 * 3.141592653589793);
    let y = b * t + c * t * (if t < 0.0 { -t } else { t });
    return y;
}

fn bench_surface() {
    var surface = loon::Surface { .. };
    assert(loon::surface_begin(surface, 300, 200));
    for y in 200 { for x in 300 {
        loon::surface_set(surface, x as i32, y as i32, loon::Pixel { (x % 256) as u8, (y % 256) as u8, ((x * y) % 256) as u8, 255 });
    } }
    var frame = loon::Frame { .. };
    for mode in [loon::SurfaceMode.HalfBlock, loon::SurfaceMode.Quadrant, loon::SurfaceMode.Sextant, loon::SurfaceMode.Braille] {
        let name = match mode { HalfBlock => "half", Quadrant => "quadrant", Sextant => "sextant", _ => "braille" };
        let cw, ch = loon::surface_cell_size(mode);
        report(label("surface.300x200.", name), 20, 0) {
            assert(loon::begin(frame, 300 / cw, 200 / ch));
            loon::render_surface(frame, frame.area, surface, mode);
        }
    }
    report("surface.fill_rect", 400, 0) { loon::surface_fill_rect(surface, loon::Rect { 0, 0, 300, 200 }, loon::Pixel { 10, 20, 30, 255 }); }
}

// One cell at a time, as a painter that places glyphs itself does: every cell of a 120 by 40 frame,
// written with `put_cell` and with one-cell `text` calls. Loon only.
fn bench_cells() {
    let glyphs = ["#", "▆", "界", "·"];
    var frame = loon::Frame { .. };
    let style = loon::Style { fg: loon::rgb(0x88c0d0), .. };
    report("cells.put_cell.120x40", 200, 0) {
        assert(loon::begin(frame, 120, 40));
        for y in 40 as i32 { for x in 120 as i32 { loon::put_cell(frame, x, y, glyphs[(x + y) % 4], style); } }
    }
    report("cells.text.120x40", 200, 0) {
        assert(loon::begin(frame, 120, 40));
        for y in 40 as i32 { for x in 120 as i32 { loon::text(frame, frame.area, x, y, glyphs[(x + y) % 4], style); } }
    }
}

// Code editor: a 100k-line, 6.7 MB source file. Loon-only rows: Ratatui has no editor widget to compare with.
fn code_source(lines: i64) -> u8[>..] {
    var s: u8[>..] = [];
    for i in lines {
        s.append(if i % 10 == 9 { "" } else { "    let value_" });
        if i % 10 != 9 {
            format_int(s, i, 10, 0, '0');
            s.append(" = compute(alpha, beta) + 42; // trailing comment text");
        }
        s.append("\n");
    }
    return s;
}

fn bench_code_editor() {
    let source = code_source(100000);
    var editor = loon::CodeEditor { .. };
    report("editor.load.100k", 5, source.len) { assert(loon::code_load(editor, source)); }
    assert(loon::code_load(editor, source));
    // Type one character in the middle, then delete it: two edits with undo records.
    let options = loon::CodeEditorOptions { .. };
    loon::code_set_caret(editor, loon::CodePosition { 50000, 20 });
    report("editor.type_delete.middle", 2000, 0) {
        loon::code_type(editor, "x", options);
        loon::code_delete(editor, loon::CodeMotion.Left, options);
    }
    // A line break in the middle moves the line records once, then the gap stays put.
    report("editor.newline_join.middle", 2000, 0) {
        loon::code_newline(editor, options);
        loon::code_delete(editor, loon::CodeMotion.Left, options);
    }
    var frame = loon::Frame { .. };
    let area = loon::Rect { 0, 0, 120, 40 };
    var spans: loon::CodeSpan[>..] = [];
    let keyword = loon::StylePatch { bold: loon::Toggle.On, .. };
    let comment = loon::StylePatch { dim: loon::Toggle.On, .. };
    for wrap in [false, true] {
        let view = loon::CodeEditorOptions { wrap: wrap, .. };
        loon::code_scroll_to(editor, 50000);
        report(if wrap { "editor.paint.120x40.wrap" } else { "editor.paint.120x40" }, 400, 0) {
            assert(loon::begin(frame, 120, 40));
            // Spans for the visible lines only, as a highlighter would build them.
            spans.clear();
            let first, end = loon::code_visible_lines(editor, area, view);
            for line in first..end {
                let content = loon::code_line(editor, line);
                if content.len > 8 { spans.push(loon::CodeSpan { line, 4, 7, keyword }); }
                let at = find(content, "//");
                if at >= 0 { spans.push(loon::CodeSpan { line, at, content.len, comment }); }
            }
            loon::code_draw(frame, area, editor, view, spans, loon::NO_CODE_MARKS[..], 0);
        }
    }
    // Scroll a page at a time through the file and paint each view.
    var top = 0;
    report("editor.scroll_paint.120x40", 400, 0) {
        top = (top + 40) % 99960;
        loon::code_scroll_to(editor, top);
        assert(loon::begin(frame, 120, 40));
        loon::code_draw(frame, area, editor, options, loon::NO_CODE_SPANS[..], loon::NO_CODE_MARKS[..], 0);
    }
    var text: u8[>..] = [];
    report("editor.text.100k", 5, source.len) {
        text.clear();
        loon::code_text(editor, text);
    }
}

// Gradient-heavy frames, as charts with colour scales draw them: every cell a block glyph whose foreground comes
// from a seven-stop heat scale over a fixed ground. Consecutive frames shift the scale, so every cell changes.
let HEAT: u32[7] = [0x1b1030, 0x45125a, 0x86195d, 0xc62a4a, 0xee5f2c, 0xf8a21c, 0xfde68a];
let EIGHTHS = ["▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"];

fn heat_channel(a: u32, b: u32, shift: i32, f: i64) -> i64 {
    let from = ((a >> shift) & 255) as i64;
    let to = ((b >> shift) & 255) as i64;
    return from + (to - from) * f / 256;
}

fn heat(t: i64) -> loon::Color {
    let i = min(t / 256, 5);
    let f = t - i * 256;
    let r = heat_channel(HEAT[i], HEAT[i + 1], 16, f);
    let g = heat_channel(HEAT[i], HEAT[i + 1], 8, f);
    let b = heat_channel(HEAT[i], HEAT[i + 1], 0, f);
    return loon::Color.Rgb { r as u8, g as u8, b as u8 };
}

fn paint_gradient(frame: loon::Frame&, phase: i64) {
    let ground = loon::rgb(0x0b0b0c);
    for y in frame.area.height {
        for x in frame.area.width {
            let t = (x * 9 + y * 5 + phase * 37) % 1536;
            loon::text(frame, frame.area, x, y, EIGHTHS[(x + y + phase) % 8], loon::Style { fg: heat(t), bg: ground, .. });
        }
    }
}

// The encoder's worst case: every cell turns attributes off and changes both colours, so each change
// weighs a delta against a reset. Loon only.
fn bench_churn() {
    let width:  i32 = 240;
    let height: i32 = 70;
    var a = loon::Frame { .. };
    var b = loon::Frame { .. };
    assert(loon::begin(a, width, height) && loon::begin(b, width, height));
    for y in height as i32 {
        for x in width as i32 {
            let n = x + y;
            let fg = loon::rgb(((n * 37) % 256 * 65536 + (n * 11) % 256 * 256 + 80) as u32);
            let bg = loon::rgb((((n * 53) % 256) * 256 + 20) as u32);
            let style = if n % 2 == 0 { loon::Style { fg: fg, bg: bg, bold: true, italic: true, underline: true, .. } }
                        else { loon::Style { fg: bg, bg: fg, reverse: true, dim: true, .. } };
            loon::text(b, b.area, x, y, "x", style);
        }
    }
    let area = loon::Rect { 0, 0, width, height };
    var out: u8[>..] = [];
    assert(loon::encode_frame(a, b, area, loon::ViewportMode.Fullscreen, out));
    report("churn240x70.encode", 200, out.len) {
        assert(loon::encode_frame(a, b, area, loon::ViewportMode.Fullscreen, out));
    }
}

fn bench_gradient(width: i32, height: i32, tag: const u8[:]) {
    var a = loon::Frame { .. };
    var b = loon::Frame { .. };
    assert(loon::begin(a, width, height) && loon::begin(b, width, height));
    paint_gradient(a, 0);
    paint_gradient(b, 1);
    let area = loon::Rect { 0, 0, width, height };
    var out: u8[>..] = [];
    report(label(tag, ".render"), 200000 / (width * height) + 1, 0) {
        assert(loon::begin(b, width, height));
        paint_gradient(b, 1);
    }
    assert(loon::encode_frame(a, b, area, loon::ViewportMode.Fullscreen, out));
    let bytes = out.len;
    var display = loon::Frame { .. };
    var state = loon::Presentation { .. };
    let options = loon::TerminalOptions { size: loon::TerminalSize { width, height }, .. };
    assert(loon::stage_frame(state, display, a, options, out));
    loon::commit_frame(state, display, a, options);
    var flip = false;
    report(label(tag, ".present"), 100000 / (width * height) + 1, bytes) {
        if flip { assert(loon::stage_frame(state, display, a, options, out)); loon::commit_frame(state, display, a, options); }
        else { assert(loon::stage_frame(state, display, b, options, out)); loon::commit_frame(state, display, b, options); }
        flip = !flip;
    }
    // The encoder alone in each colour profile, every cell changed.
    let profiles = [loon::ColorProfile.TrueColor, loon::ColorProfile.Ansi256, loon::ColorProfile.Ansi16];
    let names = [".encode.truecolor", ".encode.ansi256", ".encode.ansi16"];
    for i in 3 {
        let profile = profiles[i];
        assert(loon::encode_frame(a, b, area, loon::ViewportMode.Fullscreen, out, false, profile));
        report(label(tag, names[i]), 100000 / (width * height) + 1, out.len) {
            assert(loon::encode_frame(a, b, area, loon::ViewportMode.Fullscreen, out, false, profile));
        }
    }
    assert(loon::encode_frame(a, a, area, loon::ViewportMode.Fullscreen, out, true));
    report(label(tag, ".full_encode"), 100000 / (width * height) + 1, out.len) {
        assert(loon::encode_frame(a, a, area, loon::ViewportMode.Fullscreen, out, true));
    }
}

fn main() {
    let argv = args();
    if argv.len > 1 { filter.append(argv[1]); }
    bench_grid(80, 24, false, "grid80x24");
    bench_grid(300, 100, false, "grid300x100");
    bench_grid(300, 100, true, "gridcjk300x100");
    bench_paragraph();
    bench_widgets(120, 40, "120x40");
    bench_widgets(300, 100, "300x100");
    bench_surface();
    bench_cells();
    bench_code_editor();
    bench_gradient(80, 24, "gradient80x24");
    bench_gradient(160, 45, "gradient160x45");
    bench_churn();
}
