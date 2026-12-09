namespace loon;

import std;
import .unicode_data;
import .unicode_table;

// The low four bits in the property table hold Grapheme_Cluster_Break.
const GCB_MASK = 15;
const CR = 1;
const LF = 2;
const CONTROL = 3;
const EXTEND = 4;
const ZWJ = 5;
const REGIONAL_INDICATOR = 6;
const PREPEND = 7;
const SPACING_MARK = 8;
const HANGUL_L = 9;
const HANGUL_V = 10;
const HANGUL_T = 11;
const HANGUL_LV = 12;
const HANGUL_LVT = 13;

const INCB_MASK = 48;
const INCB_CONSONANT = 16;
const INCB_EXTEND = 32;
const INCB_LINKER = 48;
const PICTOGRAPHIC = 64;
const EMOJI_PRESENTATION = 128;
const WIDE = 256;
const EMOJI = 512;

struct Rune { value: i64, end: i64, valid: bool }
struct Grapheme { end: i64, width: i32, replace: bool }

fn detail_decode(text: const u8[:], at: i64) -> Rune {
    let lead = text[at] as i64;
    if lead < 0x80 { return Rune { lead, at + 1, true }; }
    if lead < 0xC2 || lead > 0xF4 { return Rune { 0xFFFD, at + 1, false }; }
    // Complete two- and three-byte sequences without the special overlong and surrogate leads.
    if lead < 0xE0 {
        if at + 1 < text.len {
            let second = text[at + 1] as i64;
            if (second & 0xC0) == 0x80 { return Rune { ((lead & 0x1F) << 6) | (second & 0x3F), at + 2, true }; }
        }
    } else if lead < 0xF0 && lead != 0xE0 && lead != 0xED && at + 2 < text.len {
        let second = text[at + 1] as i64;
        let third = text[at + 2] as i64;
        if (second & 0xC0) == 0x80 && (third & 0xC0) == 0x80 {
            return Rune { ((lead & 0x0F) << 12) | ((second & 0x3F) << 6) | (third & 0x3F), at + 3, true };
        }
    }

    let size = if lead < 0xE0 { 2 } else if lead < 0xF0 { 3 } else { 4 };
    var value = lead & (0x7F >> size);
    var end = at + 1;
    while end - at < size && end < text.len {
        let byte = text[end] as i64;
        if byte < 0x80 || byte > 0xBF { break; }
        if end == at + 1 && ((lead == 0xE0 && byte < 0xA0) || (lead == 0xED && byte >= 0xA0)
                            || (lead == 0xF0 && byte < 0x90) || (lead == 0xF4 && byte >= 0x90)) { break; }
        value = (value << 6) | (byte & 0x3F);
        end += 1;
    }
    if end - at == size { return Rune { value, end, true }; }
    return Rune { 0xFFFD, end, false };
}

fn detail_properties(code: i64) -> u16 {
    if code < 0x80 {
        if code == 13 { return CR; }
        if code == 10 { return LF; }
        if code < 32 || code == 127 { return CONTROL; }
        if (code >= 48 && code <= 57) || code == 35 || code == 42 { return EMOJI; }
        return 0;
    }
    if code >= 0xAC00 && code <= 0xD7A3 {
        return WIDE | (if (code - 0xAC00) % 28 == 0 { HANGUL_LV } else { HANGUL_LVT });
    }
    return UNICODE_FLAGS[((UNICODE_PAGE[code >> 8] as i64) << 8) | (code & 255)];
}

fn detail_is_control(kind: u16) -> bool { kind == CR || kind == LF || kind == CONTROL }

fn detail_is_base(kind: u16) -> bool {
    kind != EXTEND && kind != ZWJ && kind != PREPEND && kind != SPACING_MARK
}

// Unicode Standard Annex #29, rules GB3 through GB13, in precedence order.
fn detail_break(previous: u16, next: u16, indic_linked: bool, emoji_zwj: bool, odd_ri: bool) -> bool {
    let a = previous & GCB_MASK;
    let b = next & GCB_MASK;
    if a == CR && b == LF { return false; }
    if detail_is_control(a) || detail_is_control(b) { return true; }
    if a == HANGUL_L && (b == HANGUL_L || b == HANGUL_V || b == HANGUL_LV || b == HANGUL_LVT) { return false; }
    if (a == HANGUL_LV || a == HANGUL_V) && (b == HANGUL_V || b == HANGUL_T) { return false; }
    if (a == HANGUL_LVT || a == HANGUL_T) && b == HANGUL_T { return false; }
    if b == EXTEND || b == ZWJ || b == SPACING_MARK || a == PREPEND { return false; }
    if indic_linked && (next & INCB_MASK) == INCB_CONSONANT { return false; }
    if emoji_zwj && (next & PICTOGRAPHIC) != 0 { return false; }
    return !(odd_ri && b == REGIONAL_INDICATOR);
}

fn detail_grapheme(text: const u8[:], at: i64) -> Grapheme {
    let byte = text[at];
    if byte >= 32 && byte < 127 && (at + 1 == text.len || text[at + 1] < 128) {
        return Grapheme { at + 1, 1, false };
    }
    return detail_cluster(text, at);
}

fn detail_cluster(text: const u8[:], at: i64) -> Grapheme {
    let first = detail_decode(text, at);
    if !first.valid { return Grapheme { first.end, 1, true }; }
    var previous = detail_properties(first.value);
    let kind = previous & GCB_MASK;
    var base = detail_is_base(kind);
    var wide = base && (previous & WIDE) != 0;
    var emoji = base && (previous & EMOJI_PRESENTATION) != 0;
    var pictographic = (previous & PICTOGRAPHIC) != 0;
    var emoji_zwj = false;
    var odd_ri = kind == REGIONAL_INDICATOR;
    var indic = (previous & INCB_MASK) == INCB_CONSONANT;
    var indic_linked = false;
    var end = first.end;
    // A plain base character, such as a CJK ideograph, a box-drawing glyph or a Hangul syllable, ends its
    // cluster when the next character has no cluster-break property of its own.
    if base && (previous & (INCB_MASK | PICTOGRAPHIC | EMOJI_PRESENTATION | EMOJI)) == 0
            && (kind == 0 || kind == HANGUL_LV || kind == HANGUL_LVT) {
        if end == text.len || text[end] < 128 { return Grapheme { end, if wide { 2 } else { 1 }, false }; }
        let following = detail_decode(text, end);
        if following.valid && (detail_properties(following.value) & GCB_MASK) == 0 {
            return Grapheme { end, if wide { 2 } else { 1 }, false };
        }
    }
    while end < text.len {
        // Plain printable ASCII always starts a new cluster, except after a Prepend character.
        let lead = text[end];
        if lead >= 32 && lead < 127 && (previous & GCB_MASK) != PREPEND { break; }
        let rune = detail_decode(text, end);
        if !rune.valid { break; }
        let next = detail_properties(rune.value);
        if detail_break(previous, next, indic_linked, emoji_zwj, odd_ri) { break; }

        let next_kind = next & GCB_MASK;
        if detail_is_base(next_kind) {
            base = true;
            wide = wide || (next & WIDE) != 0;
            emoji = emoji || (next & EMOJI_PRESENTATION) != 0 || emoji_zwj;
        }
        if rune.value == 0xFE0F && (previous & EMOJI) != 0 { emoji = true; }
        if rune.value == 0xFE0E && end == first.end { emoji = false; }
        if rune.value == 0x20E3 && (first.value == 35 || first.value == 42
                                    || (first.value >= 48 && first.value <= 57)) { emoji = true; }

        odd_ri = next_kind == REGIONAL_INDICATOR && !odd_ri;
        emoji_zwj = next_kind == ZWJ && pictographic;
        if next_kind != EXTEND { pictographic = (next & PICTOGRAPHIC) != 0; }
        match next & INCB_MASK {
            INCB_CONSONANT => { indic = true; indic_linked = false; },
            INCB_LINKER => { indic_linked = indic; },
            INCB_EXTEND => {},
            _ => { indic = false; indic_linked = false; },
        }
        previous = next;
        end = rune.end;
    }
    if !base || detail_is_control(kind) { return Grapheme { end, 1, true }; }
    return Grapheme { end, if wide || emoji { 2 } else { 1 }, false };
}

// A two- or three-byte sequence that is valid and not an overlong, surrogate or noncharacter special lead, as the code
// point, or -1 for anything else (the general decoder then handles it).
fn detail_simple_rune(text: const u8[:], at: i64) -> i64 {
    let lead = text[at] as i64;
    if lead >= 0xC2 && lead < 0xE0 {
        if at + 1 < text.len && (text[at + 1] & 0xC0) == 0x80 { return ((lead & 0x1F) << 6) | ((text[at + 1] as i64) & 0x3F); }
    } else if lead >= 0xE1 && lead < 0xF0 && lead != 0xED && at + 2 < text.len {
        if (text[at + 1] & 0xC0) == 0x80 && (text[at + 2] & 0xC0) == 0x80 {
            return ((lead & 0x0F) << 12) | (((text[at + 1] as i64) & 0x3F) << 6) | ((text[at + 2] as i64) & 0x3F);
        }
    }
    return -1;
}

fn detail_flags(code: i64) -> u16 {
    return UNICODE_FLAGS[((UNICODE_PAGE[code >> 8] as i64) << 8) | (code & 255)];
}

// Width of text. Printable ASCII, plain base characters (ideographs, Hangul syllables, box-drawing glyphs) and a
// letter followed by combining marks are resolved here without the cluster-break state machine; everything else
// (emoji, joiners, Indic scripts, controls, invalid bytes) goes to `detail_grapheme`.
fn text_width(value: const u8[:]) -> i64 {
    var width = 0;
    var offset = 0;
    while offset < value.len {
        // A run of printable ASCII is one cell per byte.
        while offset < value.len && value[offset] >= 32 && value[offset] < 127
              && (offset + 1 == value.len || value[offset + 1] < 128) { width += 1; offset += 1; }
        if offset == value.len { break; }
        var handled = false;
        let lead = value[offset];
        if lead >= 128 {
            var code = detail_simple_rune(value, offset);
            while code >= 0x80 {
                let hangul = code >= 0xAC00 && code <= 0xD7A3;
                let kind: u16 = if hangul { WIDE | HANGUL_LV } else { detail_flags(code) };
                if (kind & (INCB_MASK | PICTOGRAPHIC | EMOJI_PRESENTATION | EMOJI)) != 0
                        || ((kind & GCB_MASK) != 0 && (kind & GCB_MASK) != HANGUL_LV) { break; }
                let end = offset + (if code < 0x800 { 2 } else { 3 });
                let cells = if (kind & WIDE) != 0 { 2 } else { 1 };
                if end == value.len || value[end] < 128 {
                    width += cells;
                    offset = end;
                    handled = true;
                    break;
                }
                let next = detail_simple_rune(value, end);
                if next < 0x80 || (next >= 0xAC00 && next <= 0xD7A3) || (detail_flags(next) & GCB_MASK) != 0 { break; }
                // The next character starts its own cluster and is already decoded: carry on from it.
                width += cells;
                offset = end;
                code = next;
                handled = true;
            }
        } else if lead >= 32 && lead < 127 && lead != 35 && lead != 42 && (lead < 48 || lead > 57) {
            // A letter or symbol with combining marks after it: marks of plain Extend class add no width.
            var end = offset + 1;
            var marks = 0;
            while end < value.len && value[end] >= 128 {
                let mark = detail_simple_rune(value, end);
                if mark < 0x80 { break; }
                let kind = detail_flags(mark);
                if (kind & (GCB_MASK | PICTOGRAPHIC | EMOJI_PRESENTATION | EMOJI | WIDE)) != EXTEND
                        || (kind & INCB_MASK) == INCB_LINKER { break; }
                end += if mark < 0x800 { 2 } else { 3 };
                marks += 1;
            }
            let settled = if end == value.len || value[end] < 128 { true } else {
                let after = detail_simple_rune(value, end);
                after >= 0x80 && (detail_flags(after) & GCB_MASK) != EXTEND && (detail_flags(after) & GCB_MASK) != ZWJ
                    && (detail_flags(after) & GCB_MASK) != SPACING_MARK
            };
            if marks > 0 && settled {
                width += 1;
                offset = end;
                handled = true;
            }
        }
        if handled { continue; }
        let glyph = detail_grapheme(value, offset);
        width += glyph.width;
        offset = glyph.end;
    }
    return width;
}
