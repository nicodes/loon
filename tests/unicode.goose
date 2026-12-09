import loon from "..";
import os;
import std;

fn check_case(line: const u8[:], number: i64) {
    let parts = split(line, ' ');
    var text:       u8[>..]  = [];
    var boundaries: i64[>..] = [];
    for token in parts {
        if token == "÷" { boundaries.push(text.len); }
        else if token != "×" && token != "" {
            let code, ok = parse_int(token, 16);
            assert(ok);
            push_utf8(text, code);
        }
    }
    var next = 1;
    var offset = 0;
    while offset < text.len {
        let glyph = loon::detail_grapheme(text, offset);
        if next >= boundaries.len || glyph.end != boundaries[next] {
            print("Unexpected boundary on line ", number, " at byte ", glyph.end);
            assert(false);
        }
        next += 1;
        offset = glyph.end;
    }
    assert(next == boundaries.len);
}

// The block index must agree with a plain scan of the range table for every code point.
fn check_property_lookup() {
    var expected: u16[>..] = [];
    for code in 0x110000 { expected.push(0); }
    for range in loon::UNICODE_PROPERTIES {
        for code in (range.first as i64)..(range.last as i64) + 1 { expected[code] = range.flags; }
    }
    for code in 0x110000 {
        if code < 0x80 || (code >= 0xAC00 && code <= 0xD7A3) { continue; }
        assert(loon::detail_properties(code) == expected[code]);
    }
}

fn main() {
    check_property_lookup();
    var fixture: u8[>..] = [];
    assert(read_file("tests/data/GraphemeBreakTest.txt", fixture));
    let lines = split(fixture, '\n');
    var count = 0;
    for number in lines.len {
        let line = lines[number];
        let source, _, _ = split_once(line, '#');
        let test = trim(source);
        if test != "" {
            check_case(test, number + 1);
            count += 1;
        }
    }
    assert(count == 766);
    print(count, " Unicode 17.0 grapheme boundary cases passed");
}
