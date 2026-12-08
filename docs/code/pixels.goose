import platform;
import loon from "nicodes/loon@v0.1.0";
import os;

const FISH = """
    ....BBB.........
    ..BBBBBBB....BB.
    .BBBWKBBBBB.BBB.
    BBBBBBBBBBBBBB..
    .BBBBBBBBBBBBBB.
    ..BBBBBBBBB.BBB.
    ....BBB.......BB
    """;

fn main() {
    // Index the palette by the characters of the art. "." is always transparent.
    var fish = loon::Image { .. };
    let palette = [loon::pixel(0x2d7fd3), loon::pixel(0xffffff), loon::pixel(0x101820)];
    assert(loon::image_parse(fish, FISH, "BWK", palette));

    for mode in [loon::SurfaceMode.HalfBlock, loon::SurfaceMode.Braille] {
        var frame = loon::Frame { .. };
        assert(loon::begin(frame, 18, 5));
        let area = loon::Rect { 0, 0, 18, 5 };

        // Size the surface to cover the cell area exactly in this mode, then draw pixels.
        var surface = loon::Surface { .. };
        assert(loon::surface_fit(surface, area, mode));
        loon::surface_fill_rect(surface, loon::Rect { 0, 0, surface.width, 2 }, loon::pixel_rgba(0x66ccff, 80));
        loon::surface_line(surface, 0, surface.height - 1, surface.width - 1, surface.height - 1, loon::pixel(0x88aa44));
        loon::draw_image(surface, fish, 1, 1);
        loon::render_surface(frame, area, surface, mode);

        print(mode, " -> surface ", surface.width, "x", surface.height, " pixels");
        var output: u8[>..] = [];
        loon::snapshot(frame, output);
        write_stdout(output);
    }
}
