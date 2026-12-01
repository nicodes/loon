<!-- Generated from private documentation source. Do not edit directly. Source SHA256: a206b0b086f11943d69398c5057864ec14859c6588298bee64775716d77ce99f -->

# Loon

Loon is a terminal UI library written in Goose. Build terminal layouts, draw styled text, widgets, and graphics into a cell grid, then inspect or compare frames. Present frames in a terminal or inspect them in memory. The package uses the Goose standard library and calls operating system APIs through Goose declarations.

## Run the example

Install [Goose v2026.4](https://github.com/aardappel/goose/releases/tag/v2026.4), then run an example from the checkout.

```sh
git clone https://github.com/nicodes/loon.git
cd loon
goose run examples/operations_dashboard.goose
```

| Example | What it draws |
| --- | --- |
| [Operations dashboard](examples/operations_dashboard.goose) | Deployment table, incident list, resource gauges, and a request chart |
| [Release planner](examples/release_planner.goose) | Month view, maintenance dates, wrapped release notes, and progress |
| [Site map](examples/site_map.goose) | A world map, network routes, and latency bars |
| [Selectable list](examples/list.goose) | A compact example of frame drawing and presentation |

## Use Loon in an application

Declare the package in your Goose entry file. Replace `main` with a tag or full commit SHA to pin a version. Use a relative directory such as `../loon` to develop against a local checkout.

```goose
import loon from "nicodes/loon@main";
import os;

fn main() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 16, 3));
    let body = loon::panel(frame, frame.area, " Loon ");
    loon::text(frame, body, body.x, body.y, "Hello, Goose!", loon::Style { bold: true, .. });

    var output: u8[>..] = [];
    loon::snapshot(frame, output);
    write_stdout(output);
}
```

`begin` starts a blank frame and returns `false` for negative dimensions, dimensions above 4096 cells, or more than 1,048,576 total cells. A rejected size preserves the frame. Rectangles use zero-based column and row coordinates. `split` divides an area into fixed and weighted tracks. `border`, `panel`, `fill`, and `text` clip to the frame. Write through the drawing functions to keep wide cells intact.

## Draw a screen

| Task | API |
| --- | --- |
| Arrange regions | `split` for fixed and weighted tracks. `arrange` for minimum, maximum, fixed, percentage, ratio, and fill constraints with margins, spacing, overlap, and justification. |
| Style and write text | `Style`, `StylePatch`, `parse_color`, `palette_color`, `text`, `paragraph`, `Span`, `Line`, and `masked_text`. Paragraphs support alignment, wrapping, and scroll offsets. |
| Draw panels and overlays | `draw_block`, `panel`, `draw_border`, `shadow`, `fill`, `clear`, and `style_area`. Blocks support padding, border sides, top and bottom titles, and merged line borders. Custom border glyphs occupy one cell. |
| Organize content | `list`, `table`, `tabs`, `calendar`, and `scrollbar`. Keep selection and scroll state in application code. |
| Show data | `gauge`, `line_gauge`, `sparkline`, `bar_chart`, and `chart`. Charts support line, scatter, bar, and area datasets with axes, ticks, and legends. |
| Draw shapes and maps | `Canvas` supports dots, blocks, bars, half blocks, and braille. Add points, lines, rectangles, circles, coastline maps, and labels. Use `canvas_layer` to render and clear a layer before drawing the next one. |

`text` draws one row. It clips whole grapheme clusters, treats East Asian ambiguous characters as one cell, and replaces controls and malformed UTF-8. `text_width` uses the same width rules. Unicode segmentation data is pinned to 17.0.0. Emoji widths can vary across terminal emulators. [Unicode data license](licenses/unicode.txt)

The included coastlines use [Natural Earth public domain data](https://www.naturalearthdata.com/about/terms-of-use/). The Material Design and Tailwind palette data include their [source license](licenses/ratatui.txt).

## Open a terminal session

On Linux and macOS, use `import loon.posix;` with your `import loon from …` declaration. On Windows, use `import loon.windows;`. Both modules offer `run` to open a session and restore the terminal after your drawing function returns. Use `draw` to render a frame at the current viewport size and `input` to read bytes with a timeout. The [POSIX](examples/terminal_posix.goose) and [Windows](examples/terminal_windows.goose) examples show the loop. Press `j` or `k` to move and `q` to quit.

```sh
# Linux or macOS
goose run examples/terminal_posix.goose
# Windows
goose run examples/terminal_windows.goose
```

The default viewport uses the alternate screen. Choose `loon::fixed_viewport(rect)` to draw into an existing rectangle or `loon::inline_viewport(height)` to reserve rows in the normal screen. Pass the viewport and a `ColorProfile` through `TerminalOptions`. Sessions require a terminal on standard input and output.

Windows reads the visible console dimensions through the Win32 console API. On POSIX, `probe_size` uses an XTerm text-area-size report when the terminal answers. Use `TerminalOptions.size` to supply a fallback and `set_size` when your application obtains a new size elsewhere. The POSIX example accepts fallback dimensions after `--`, such as `goose run examples/terminal_posix.goose -- 100 30`.

## Inspect frames

- `snapshot` appends a newline after each row and returns plain text in the supplied output buffer. It preserves trailing spaces and omits the continuation cells of wide glyphs.
- `cell_at` gives the style and width at a coordinate. `glyph_at` gives the associated UTF-8 text. A width of zero marks the continuation of a wide glyph.
- `diff` returns row-major changed coordinates in a caller-owned buffer. A size change sets `Damage.full`. Cursor changes are reported separately.
- `present` computes the diff and updates a second `Frame` that acts as an in-memory display. `draw` runs a drawing function, presents the frame, and returns its damage.
- `resize` preserves visible content within the new size. `blit` copies a rectangle from one frame to another. `scroll_up` moves old rows to a `Scrollback` value that tests can inspect or capture as text.

Run the checks from the repository root.

```sh
for suite in ansi graphics headless layout_text unicode widgets; do
  goose run --debug "tests/$suite.goose"
done
# Linux or macOS
goose run --debug tests/terminal_posix.goose
# Windows
goose run --debug tests/terminal_windows.goose
```
