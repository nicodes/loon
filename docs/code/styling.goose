import loon from "nicodes/loon@v0.6.0";
import os;

fn main() {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 30, 4));

    // Styles are plain values. Colors are Default, a 0-255 palette index or truecolor.
    let accent = loon::Style { fg: loon::rgb(0x4dd0e1), bold: true, .. };
    loon::text(frame, frame.area, 0, 0, "Accent", accent);

    // A StylePatch changes only the fields it names; Line and Span carry patches.
    let warning = loon::StylePatch { fg: loon::ColorChange.Set { loon::rgb(0xffb300) }, bold: loon::Toggle.On, .. };
    let spans = [loon::Span { "Disk ", .. }, loon::Span { "92%", warning }];
    let lines = [loon::Line { spans, .. }];
    loon::paragraph(frame, loon::Rect { 0, 1, 30, 1 }, lines);

    // Names and hex strings parse, and palettes give shades by name.
    let color, ok = loon::parse_color("#ff8800");
    let teal, found = loon::palette_color(loon::Palette.Tailwind, "teal", 500);
    assert(ok && found);
    loon::text(frame, frame.area, 0, 2, "parsed", loon::Style { fg: color, .. });
    loon::text(frame, frame.area, 8, 2, "teal-500", loon::Style { fg: teal, .. });

    // The same frame as plain text and as escape sequences for each color profile.
    var plain: u8[>..] = [];
    loon::snapshot(frame, plain);
    write_stdout(plain);
    for profile in [loon::ColorProfile.Monochrome, loon::ColorProfile.Ansi16,
                    loon::ColorProfile.Ansi256, loon::ColorProfile.TrueColor] {
        var ansi: u8[>..] = [];
        loon::ansi_snapshot(frame, ansi, profile);
        var shown: u8[>..] = [];
        for byte in ansi { if byte == 27 { shown.append("\\e"); } else { shown.push(byte); } }
        print("\n", profile, ": accent sent as ", loon::color_for_profile(loon::rgb(0x4dd0e1), profile));
        write_stdout(shown);
    }
}
