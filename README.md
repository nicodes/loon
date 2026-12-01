<!-- Generated from private documentation source. Do not edit directly. Source SHA256: 2cc5d58c24a5933cb42434c9a4ae5c3ce1b8428fc3f03b8e469ad5547b38c536 -->

# Loon

Loon is a terminal UI library written in Goose. Build terminal layouts, draw styled text, widgets, and graphics into a cell grid, then inspect or compare frames. Present frames in a terminal or inspect them in memory. The package uses the Goose standard library and calls operating system APIs through Goose declarations.

## Run the examples

Install [Goose v2026.4](https://github.com/aardappel/goose/releases/tag/v2026.4), then run an example from the checkout.

```sh
git clone https://github.com/nicodes/loon.git
cd loon
goose run examples/operations_dashboard.goose
```

| Example | What it draws |
| --- | --- |
| [Operations dashboard](examples/operations_dashboard.goose) | Colored service states, resource gauges, and a request chart |
| [Release planner](examples/release_planner.goose) | Month view, maintenance dates, wrapped release notes, and progress |
| [Site map](examples/site_map.goose) | A world map, network routes, and latency bars |
| [Widget tour](examples/list.goose) | An expandable environment tree and a detail pane |
| [Incident search](examples/incident_search.goose) | Severity colors, fuzzy-filtered results, and an incident detail pane |

Pass `-- --ansi` to a preview to include colors. After [installing the locked toolchain](#run-checks), use `mise run example` on Linux, macOS, or Windows to open the chooser. Use the arrow keys or mouse wheel to select an example, Enter to open it, and F1 to return. You can also launch an example directly.

| Live example | Command | Controls |
| --- | --- | --- |
| Operations dashboard | `mise run example dashboard` | Left and Right switch views. Up, Down, or the mouse wheel select a service. Space pauses or resumes the metrics. `q` quits. |
| Incident search | `mise run example search` | Type or paste to filter. Up, Down, or the mouse wheel select a result. Enter opens details. Escape goes back or quits. |
| Widget tour | `mise run example widgets` | Tab switches among the tree, release calendar, and probe map. The footer shows the controls for each panel. `q` quits. |

All three examples share a theme, use sample data, and adapt to terminal size. The dashboard updates on a timer, incident search redraws as you filter, and the widget tour responds to changes in the tree, month, and map layers. The chooser and examples use `loon_terminal::run_loop`.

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
| Show data | `gauge`, `line_gauge`, `sparkline`, `bar_chart`, and `chart`. Gauges accept gradient stops. Charts support line, scatter, bar, and area datasets with axes, ticks, and configurable legend limits. |
| Draw shapes and maps | `Canvas` supports dots, blocks, bars, half blocks, and braille. Add points, lines, rectangles, circles, coastline maps, and labels. Use `canvas_layer` to render and clear a layer before drawing the next one. |

`text` draws one row. It clips whole grapheme clusters, treats East Asian ambiguous characters as one cell, and replaces controls and malformed UTF-8. `text_width` uses the same width rules. Unicode segmentation data is pinned to 17.0.0. Emoji widths can vary across terminal emulators.

The included coastlines use [Natural Earth public domain data](https://www.naturalearthdata.com/about/terms-of-use/).

## Open a terminal session

The Loon package import includes the shared `loon_terminal` API. For a live session, also import `loon.terminal.posix` on Linux and macOS or `loon.terminal.windows` on Windows. Pass the corresponding session type to `loon_terminal::run<loon_posix::Session>(options, app)` or `loon_terminal::run<loon_windows::Session>(options, app)`. The same `fn app<Session>(session: Session&) -> bool` works with either type, and `run` restores terminal modes when it returns.

Use `loon_terminal::draw` to render a frame at the current viewport size and `loon_terminal::input` to read bytes with a timeout. Call `loon_terminal::refresh_size` to check for a geometry change. The examples share a single app loop and choose the backend through a [POSIX](examples/terminal/posix.goose) or [Windows](examples/terminal/windows.goose) entry point.

The default viewport uses the alternate screen. Choose `loon::fixed_viewport(rect)` to draw into an existing rectangle or `loon::inline_viewport(height)` to reserve rows in the normal screen. Pass the viewport and a `ColorProfile` through `TerminalOptions`. Sessions require a terminal on standard input and output.

Windows reads the visible console dimensions through the Win32 console API. On POSIX, `refresh_size` waits up to 75 milliseconds for an XTerm text-area-size report. Use `TerminalOptions.size` to supply a fallback and `loon_posix::set_size` when your application obtains a new size elsewhere. To supply fallback dimensions for an example, run `mise run example dashboard 100 30`.

Use `loon_terminal::insert_before(session, display, height)` with a drawing block to print styled rows above an inline UI and repaint its last frame. `loon_terminal::scroll_region` scrolls a half-open range of rows in a fullscreen session, with positive counts scrolling up. Use `try_draw` when your draw callback can fail before presentation.

## Handle events and edit text

Create an `EventDecoder` and pass it with a byte array to `loon_terminal::read_event`. Keep the decoder across calls so it can assemble split UTF-8 and terminal sequences across timeouts. Escape waits briefly for a possible sequence. A key event contains a key code, modifiers, and an action when the terminal supplies it. Paste events write their text into the byte array. Enable mouse, focus, bracketed paste, or extended key reporting through `TerminalOptions.input` as supported by the terminal. Pair `detect_color_profile()` with `TerminalOptions.profile` to select colors using the environment.

`loon_terminal::run_loop` draws a model, dispatches events to an update callback, and redraws when requested. Use `post` to queue a message and `set_timer` to schedule one-shot or repeating ticks. `Editor` and `editor_handle` support single-line and multiline editing, masking, and whole-grapheme deletion. Compose interactive screens with `fuzzy_filter`, `tree`, `file_picker`, `scroll_view`, `paginator`, `key_help`, `spinner`, and `clock_display`.

## Inspect frames

- `snapshot` appends a newline after each row and returns plain text in the supplied output buffer. It preserves trailing spaces and omits the continuation cells of wide glyphs.
- `cell_at` gives the style and width at a coordinate. `glyph_at` gives the associated UTF-8 text. A width of zero marks the continuation of a wide glyph.
- `diff` returns row-major changed coordinates in a caller-owned buffer. A size change sets `Damage.full`. Cursor changes are reported separately.
- `present` computes the diff and updates a second `Frame` that acts as an in-memory display. `draw` runs a drawing function, presents the frame, and returns its damage.
- `resize` preserves visible content within the new size. `blit` copies a rectangle between frames or between overlapping regions of the same frame. `scroll_up` moves old rows to a `Scrollback` value that tests can inspect or capture as text.
- `join_frames` composes styled frames horizontally or vertically. `ansi_snapshot` renders frame styles into a string. `ansi_text` and `ansi_hyperlink` append styled text and OSC 8 links to a standalone output buffer.
- Run a terminal app with `loon_test::Session` to inject bytes, simulate window sizes, and assert frames, cursor positions, and scrollback without opening a terminal.

## Run checks

Install [mise](https://mise.jdx.dev/getting-started.html) v2026.9.12 or newer to use the same locked Goose toolchain and checks as CI. The test task uses Bash. On Windows, run the checks from Git Bash.

```sh
mise trust
mise install --locked
mise run check
```

Run an individual suite with `mise exec -- goose run --debug tests/events.goose`.

## License

Loon is available under the [MIT License](LICENSE).

### Third-party notices

<details>
<summary>Unicode License V3 for character property data and grapheme test data</summary>

```text
UNICODE LICENSE V3

COPYRIGHT AND PERMISSION NOTICE

Copyright © 1991-2026 Unicode, Inc.

NOTICE TO USER: Carefully read the following legal agreement. BY
DOWNLOADING, INSTALLING, COPYING OR OTHERWISE USING DATA FILES, AND/OR
SOFTWARE, YOU UNEQUIVOCALLY ACCEPT, AND AGREE TO BE BOUND BY, ALL OF THE
TERMS AND CONDITIONS OF THIS AGREEMENT. IF YOU DO NOT AGREE, DO NOT
DOWNLOAD, INSTALL, COPY, DISTRIBUTE OR USE THE DATA FILES OR SOFTWARE.

Permission is hereby granted, free of charge, to any person obtaining a
copy of data files and any associated documentation (the "Data Files") or
software and any associated documentation (the "Software") to deal in the
Data Files or Software without restriction, including without limitation
the rights to use, copy, modify, merge, publish, distribute, and/or sell
copies of the Data Files or Software, and to permit persons to whom the
Data Files or Software are furnished to do so, provided that either (a)
this copyright and permission notice appear with all copies of the Data
Files or Software, or (b) this copyright and permission notice appear in
associated Documentation.

THE DATA FILES AND SOFTWARE ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY
KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT OF
THIRD PARTY RIGHTS.

IN NO EVENT SHALL THE COPYRIGHT HOLDER OR HOLDERS INCLUDED IN THIS NOTICE
BE LIABLE FOR ANY CLAIM, OR ANY SPECIAL INDIRECT OR CONSEQUENTIAL DAMAGES,
OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS,
WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THE DATA
FILES OR SOFTWARE.

Except as contained in this notice, the name of a copyright holder shall
not be used in advertising or otherwise to promote the sale, use or other
dealings in these Data Files or Software without prior written
authorization of the copyright holder.
```

</details>

<details>
<summary>Ratatui MIT License for Material Design and Tailwind palette data</summary>

```text
The MIT License (MIT)

Copyright (c) 2016-2022 Florian Dehau
Copyright (c) 2023-2025 The Ratatui Developers

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

</details>
