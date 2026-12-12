//! Development-only Ratatui 0.30 reference for benchmarks/bench.goose. It builds the same deterministic
//! scenes and prints the same lines: name,median_ns_per_op,min_ns_per_op,max_ns_per_op,bytes
use std::cell::RefCell;
use std::hint::black_box;
use std::rc::Rc;
use std::time::Instant;

use ratatui::backend::CrosstermBackend;
use ratatui::buffer::Buffer;
use ratatui::layout::{Constraint, Rect};
use ratatui::style::{Color, Modifier, Style};
use ratatui::symbols::Marker;
use ratatui::text::Span;
use ratatui::widgets::{
    Axis, Cell, Chart, Dataset, GraphType, List, ListItem, ListState, Paragraph, Row, StatefulWidget, Table,
    TableState, Widget, Wrap,
};
use ratatui::{Terminal, TerminalOptions, Viewport};
use unicode_width::UnicodeWidthStr;

const ALPHABET: &str =
    "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau upsilon phi chi psi omega ";
const CJK: &str = "日本語の文章を折り返す試験です。漢字とかなが混ざった長い行を幅で分けます。";

struct Bench {
    filter: String,
}

impl Bench {
    fn report(&self, name: &str, iters: u64, bytes: usize, mut run: impl FnMut()) {
        if !self.filter.is_empty() && !name.contains(&self.filter) {
            return;
        }
        for _ in 0..(iters / 4).max(1) {
            run();
        }
        let mut times = Vec::new();
        for _ in 0..9 {
            let start = Instant::now();
            for _ in 0..iters {
                run();
            }
            times.push(start.elapsed().as_nanos() as u64 / iters);
        }
        times.sort();
        println!("{},{},{},{},{}", name, times[4], times[0], times[8], bytes);
    }
}

fn style_for(row: i32, part: i32) -> Style {
    match (row + part) % 4 {
        0 => Style::default().fg(Color::Rgb(0xc8, 0x64, 0x32)).add_modifier(Modifier::BOLD),
        1 => Style::default().fg(Color::Indexed(2)),
        2 => Style::default().fg(Color::Rgb(0x32, 0x64, 0xc8)).bg(Color::Rgb(0x10, 0x18, 0x20)),
        _ => Style::default(),
    }
}

// Same as the Goose make_segments: bytes of the repeated source starting at a per-row offset.
fn make_segments(count: usize, length: usize, source: &[u8]) -> Vec<String> {
    let mut out = Vec::new();
    for i in 0..count {
        let mut s: Vec<u8> = Vec::new();
        let mut at = (i * 13) % 50;
        let mut n = 0;
        while n < length {
            let ch = at % source.len();
            if source[ch] >= 128 && source[ch] < 192 {
                at += 1;
                continue;
            }
            let mut end = ch + 1;
            while end < source.len() && source[end] >= 128 && source[end] < 192 {
                end += 1;
            }
            s.extend_from_slice(&source[ch..end]);
            n += 1;
            at += end - ch;
        }
        out.push(String::from_utf8(s).unwrap());
    }
    out
}

fn paint_grid(buf: &mut Buffer, segs: &[String]) {
    let w = buf.area.width as i32;
    let part = w / 3;
    for y in 0..buf.area.height as i32 {
        for k in 0..3 {
            buf.set_string((k * part) as u16, y as u16, &segs[(y * 3 + k) as usize], style_for(y, k));
        }
    }
}

#[derive(Clone, Default)]
struct Sink(Rc<RefCell<Vec<u8>>>);
impl std::io::Write for Sink {
    fn write(&mut self, data: &[u8]) -> std::io::Result<usize> {
        self.0.borrow_mut().extend_from_slice(data);
        Ok(data.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

struct Copy<'a>(&'a Buffer);
impl Widget for Copy<'_> {
    fn render(self, _area: Rect, buf: &mut Buffer) {
        buf.content.clone_from_slice(&self.0.content);
    }
}

fn bench_grid(b: &Bench, width: u16, height: u16, cjk: bool, tag: &str) {
    let part = (width / 3) as usize;
    let chars = if cjk { (part - 2) / 2 } else { part - 2 };
    let source = if cjk { CJK } else { ALPHABET }.as_bytes();
    let segs = make_segments(height as usize * 3, chars, source);
    let other = make_segments(height as usize * 3, chars, &source[17..]);
    let area = Rect::new(0, 0, width, height);
    let mut frame = Buffer::empty(area);
    let cells = width as u64 * height as u64;
    b.report(&format!("{tag}.begin"), 200000 / cells + 1, 0, || {
        frame.reset();
        black_box(&frame);
    });
    b.report(&format!("{tag}.render"), 200000 / cells + 1, 0, || {
        frame.reset();
        paint_grid(&mut frame, &segs);
        black_box(&frame);
    });
    let mut a = Buffer::empty(area);
    paint_grid(&mut a, &segs);
    for pct in [0, 1, 10, 100] {
        let mut mixed = Vec::new();
        for y in 0..height as usize {
            let changed = (y * 100) / (height as usize) < pct || (pct == 1 && y == 0);
            for k in 0..3 {
                mixed.push(if changed { other[y * 3 + k].clone() } else { segs[y * 3 + k].clone() });
            }
        }
        let mut bb = Buffer::empty(area);
        paint_grid(&mut bb, &mixed);
        let name = format!("{tag}.pct{pct}");
        b.report(&format!("{name}.diff"), 100000 / cells + 1, 0, || {
            black_box(a.diff(&bb));
        });
        // Terminal::draw alternating between the two buffers: diff, SGR/cursor encode, flush, swap.
        let sink = Sink::default();
        let backend = CrosstermBackend::new(sink.clone());
        let mut terminal = Terminal::with_options(backend, TerminalOptions { viewport: Viewport::Fixed(area) }).unwrap();
        terminal.draw(|f| f.render_widget(Copy(&a), area)).unwrap();
        let mut flip = false;
        let mut step = || {
            sink.0.borrow_mut().clear();
            let src = if flip { &a } else { &bb };
            terminal.draw(|f| f.render_widget(Copy(src), area)).unwrap();
            flip = !flip;
        };
        step();
        step();
        let counted = sink.0.borrow().len();
        b.report(&format!("{name}.present"), 100000 / cells + 1, counted, || step());
    }
    // First frame: a fresh terminal paints everything.
    let sink = Sink::default();
    let backend = CrosstermBackend::new(sink.clone());
    let mut terminal = Terminal::with_options(backend, TerminalOptions { viewport: Viewport::Fixed(area) }).unwrap();
    terminal.draw(|f| f.render_widget(Copy(&a), area)).unwrap();
    let bytes = sink.0.borrow().len();
    b.report(&format!("{tag}.full_encode"), 100000 / cells + 1, bytes, || {
        let sink = Sink::default();
        let backend = CrosstermBackend::new(sink.clone());
        let mut terminal = Terminal::with_options(backend, TerminalOptions { viewport: Viewport::Fixed(area) }).unwrap();
        terminal.draw(|f| f.render_widget(Copy(&a), area)).unwrap();
        black_box(sink.0.borrow().len());
    });
}

fn long_text(source: &str, bytes: usize) -> String {
    let mut s = String::new();
    while s.len() < bytes {
        s.push_str(source);
    }
    s
}

fn bench_paragraph(b: &Bench) {
    let area = Rect::new(0, 0, 100, 500);
    let mut buf = Buffer::empty(area);
    let cases = [
        ("ascii", ALPHABET),
        ("cjk", CJK),
        ("combining", "e\u{301}a\u{300}o\u{302} u\u{308}n\u{303} z\u{30c} alpha beta gamma "),
    ];
    for (tag, source) in cases {
        let value = long_text(source, 12000);
        let trimmed = Paragraph::new(value.as_str()).wrap(Wrap { trim: true });
        b.report(&format!("paragraph.{tag}.word"), 40, 0, || {
            buf.reset();
            (&trimmed).render(area, &mut buf);
        });
        let kept = Paragraph::new(value.as_str()).wrap(Wrap { trim: false });
        b.report(&format!("paragraph.{tag}.wordkeep"), 40, 0, || {
            buf.reset();
            (&kept).render(area, &mut buf);
        });
        b.report(&format!("textwidth.{tag}"), 400, 0, || {
            black_box(UnicodeWidthStr::width(black_box(value.as_str())));
        });
    }
}

fn sin_approx(x: f64) -> f64 {
    let mut t = x - 6.283185307179586 * ((x / 6.283185307179586) as i64 as f64);
    if t > 3.141592653589793 {
        t -= 6.283185307179586;
    }
    let b = 4.0 / 3.141592653589793;
    let c = -4.0 / (3.141592653589793 * 3.141592653589793);
    b * t + c * t * if t < 0.0 { -t } else { t }
}

fn bench_widgets(b: &Bench, width: u16, height: u16, tag: &str) {
    let area = Rect::new(0, 0, width, height);
    let mut buf = Buffer::empty(area);
    let cells: Vec<String> = (0..1200usize)
        .map(|i| {
            let from = (i * 7) % 40;
            format!("r{} {}", i, &ALPHABET[from..from + 6 + i % 9])
        })
        .collect();
    let rows: Vec<Row> = (0..200usize).map(|r| Row::new((0..6).map(|c| Cell::from(cells[r * 6 + c].as_str())))).collect();
    let header = Row::new((0..6).map(|_| Cell::from("column").style(Style::default().add_modifier(Modifier::BOLD))));
    let table = Table::new(rows, [Constraint::Fill(1); 6])
        .header(header)
        .highlight_symbol(">")
        .row_highlight_style(Style::default().add_modifier(Modifier::REVERSED));
    let mut state = TableState::default().with_selected(Some(100)).with_offset(90);
    state.select_column(Some(2));
    b.report(&format!("table.{tag}"), 400, 0, || {
        buf.reset();
        StatefulWidget::render(&table, area, &mut buf, &mut state);
    });
    let items: Vec<ListItem> = (0..1000usize).map(|i| ListItem::new(cells[i % 1200].as_str())).collect();
    let list = List::new(items)
        .highlight_symbol("> ")
        .highlight_style(Style::default().add_modifier(Modifier::REVERSED));
    let mut lstate = ListState::default().with_selected(Some(500)).with_offset(490);
    b.report(&format!("list.{tag}"), 800, 0, || {
        buf.reset();
        StatefulWidget::render(&list, area, &mut buf, &mut lstate);
    });
    let mut sets: Vec<Vec<(f64, f64)>> = Vec::new();
    for s in 0..3 {
        sets.push((0..400).map(|i| (i as f64, 50.0 + 40.0 * sin_approx(((i + s * 60) as f64) / 25.0))).collect());
    }
    let datasets: Vec<Dataset> = (0..3)
        .map(|s| {
            Dataset::default()
                .name("series")
                .marker(Marker::Braille)
                .graph_type(GraphType::Line)
                .style(Style::default().fg(Color::Indexed(s as u8 + 1)))
                .data(&sets[s])
        })
        .collect();
    let chart = Chart::new(datasets)
        .x_axis(Axis::default().bounds([0.0, 400.0]).labels(vec![Span::raw("x"); 5]))
        .y_axis(Axis::default().bounds([0.0, 100.0]).labels(vec![Span::raw("y"); 5]));
    b.report(&format!("chart.{tag}"), 100, 0, || {
        buf.reset();
        (&chart).render(area, &mut buf);
    });
}

// Same as bench_gradient in bench.goose: block glyphs with heat-scale foregrounds over a fixed ground.
const HEAT: [u32; 7] = [0x1b1030, 0x45125a, 0x86195d, 0xc62a4a, 0xee5f2c, 0xf8a21c, 0xfde68a];
const EIGHTHS: [&str; 8] = ["▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"];

fn heat(t: i64) -> Color {
    let i = (t / 256).min(5) as usize;
    let f = t - i as i64 * 256;
    let channel = |shift: u32| {
        let from = ((HEAT[i] >> shift) & 255) as i64;
        let to = ((HEAT[i + 1] >> shift) & 255) as i64;
        (from + (to - from) * f / 256) as u8
    };
    Color::Rgb(channel(16), channel(8), channel(0))
}

fn paint_gradient(buf: &mut Buffer, phase: i64) {
    let ground = Color::Rgb(0x0b, 0x0b, 0x0c);
    for y in 0..buf.area.height as i64 {
        for x in 0..buf.area.width as i64 {
            let t = (x * 9 + y * 5 + phase * 37) % 1536;
            let glyph = EIGHTHS[((x + y + phase) % 8) as usize];
            buf.set_string(x as u16, y as u16, glyph, Style::default().fg(heat(t)).bg(ground));
        }
    }
}

fn bench_gradient(b: &Bench, width: u16, height: u16, tag: &str) {
    let area = Rect::new(0, 0, width, height);
    let cells = width as u64 * height as u64;
    let mut a = Buffer::empty(area);
    let mut bb = Buffer::empty(area);
    paint_gradient(&mut a, 0);
    b.report(&format!("{tag}.render"), 200000 / cells + 1, 0, || {
        bb.reset();
        paint_gradient(&mut bb, 1);
        black_box(&bb);
    });
    let sink = Sink::default();
    let backend = CrosstermBackend::new(sink.clone());
    let mut terminal = Terminal::with_options(backend, TerminalOptions { viewport: Viewport::Fixed(area) }).unwrap();
    terminal.draw(|f| f.render_widget(Copy(&a), area)).unwrap();
    let mut flip = false;
    let mut step = || {
        sink.0.borrow_mut().clear();
        let src = if flip { &a } else { &bb };
        terminal.draw(|f| f.render_widget(Copy(src), area)).unwrap();
        flip = !flip;
    };
    step();
    step();
    let counted = sink.0.borrow().len();
    b.report(&format!("{tag}.present"), 100000 / cells + 1, counted, || step());
    let sink = Sink::default();
    let backend = CrosstermBackend::new(sink.clone());
    let mut terminal = Terminal::with_options(backend, TerminalOptions { viewport: Viewport::Fixed(area) }).unwrap();
    terminal.draw(|f| f.render_widget(Copy(&a), area)).unwrap();
    let bytes = sink.0.borrow().len();
    b.report(&format!("{tag}.full_encode"), 100000 / cells + 1, bytes, || {
        let sink = Sink::default();
        let backend = CrosstermBackend::new(sink.clone());
        let mut terminal = Terminal::with_options(backend, TerminalOptions { viewport: Viewport::Fixed(area) }).unwrap();
        terminal.draw(|f| f.render_widget(Copy(&a), area)).unwrap();
        black_box(sink.0.borrow().len());
    });
}

fn main() {
    let filter = std::env::args().nth(1).unwrap_or_default();
    let b = Bench { filter };
    bench_grid(&b, 80, 24, false, "grid80x24");
    bench_grid(&b, 300, 100, false, "grid300x100");
    bench_grid(&b, 300, 100, true, "gridcjk300x100");
    bench_paragraph(&b);
    bench_widgets(&b, 120, 40, "120x40");
    bench_widgets(&b, 300, 100, "300x100");
    bench_gradient(&b, 80, 24, "gradient80x24");
    bench_gradient(&b, 160, 45, "gradient160x45");
}
