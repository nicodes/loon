<!-- Generated from private documentation source. Do not edit directly. Source SHA256: dc7868e0738ec32b02221ff1f4b12ea3c2eec86bed16dcd0fb5efc41ca738794 -->

# Loon

Loon is a headless terminal UI library written in Goose. Draw styled text and widgets into a cell grid, then inspect the result or compare it with another frame. The package uses the Goose standard library and runs without a terminal session.

## Run the example

Install [Goose v2026.4](https://github.com/aardappel/goose/releases/tag/v2026.4), then run the list example from the checkout.

```sh
git clone https://github.com/nicodes/loon.git
cd loon
goose run examples/list.goose
```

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

Use `ListState` and `list_move` to own selection in application code. `list` draws the visible rows and adjusts the scroll offset to keep the selection in view.

`text` draws one row. It clips whole grapheme clusters, treats East Asian ambiguous characters as one cell, and replaces controls and malformed UTF-8. `text_width` uses the same width rules. Unicode segmentation data is pinned to 17.0.0. Emoji widths can vary across terminal emulators. [Unicode data license](LICENSE-UNICODE)

## Inspect frames

- `snapshot` appends a newline after each row and returns plain text in the supplied output buffer. It preserves trailing spaces and omits the continuation cells of wide glyphs.
- `cell_at` gives the style and width at a coordinate. `glyph_at` gives the associated UTF-8 text. A width of zero marks the continuation of a wide glyph.
- `diff` returns row-major changed coordinates in a caller-owned buffer. A size change sets `Damage.full`. Cursor changes are reported separately.
- `present` computes the diff and updates a second `Frame` that acts as an in-memory display. Tests can inspect the cells, cursor, or snapshot of that display.

Run the checks from the repository root.

```sh
goose run --debug tests/headless.goose
goose run --debug tests/unicode.goose
```
