namespace kgpui;

// Right and left joining are bits 0 and 1. Join-causing characters
// participate on both sides without taking contextual forms themselves.
fn joining_type(cp: u32) -> i64 {
    var lo = 0;
    var hi = JOINING_RANGES.len;
    while lo < hi {
        let mid = (lo + hi) / 2;
        if (JOINING_RANGES[mid] >> 4) <= cp { lo = mid + 1; } else { hi = mid; }
    }
    if lo == 0 { 0 } else { JOINING_RANGES[lo - 1] & 15 }
}
let FORM_ISOL = 1;
let FORM_FINA = 2;
let FORM_INIT = 4;
let FORM_MEDI = 8;
let ALL_FORMS = 16;

// Resolve in logical order, before font fallback. The mask at a UTF-8
// start byte selects one GSUB form. Transparent marks preserve context.
fn arabic_forms(text: const u8[:], out: i64[>..<]&) -> bool {
    if text.len > 4096 || !valid_utf8(text) { return false; }
    out.clear();
    out.resize(text.len, 0);
    var previous = -1;
    var at = 0;
    while at < text.len {
        let cp, n = utf8_decode(text, at);
        let kind = joining_type(cp);
        if kind != 8 {
            let connect = previous >= 0 && (kind & 1) != 0;
            if connect && out[previous] != 0 {
                out[previous] = if out[previous] == FORM_FINA { FORM_MEDI } else { FORM_INIT };
            }
            if kind >= 1 && kind <= 3 { out[at] = if connect { FORM_FINA } else { FORM_ISOL }; }
            previous = if (kind & 2) != 0 { at } else { -1 };
        }
        at += n;
    }
    true
}
fn arabic_letter(cp: u32) -> bool {
    (cp >= 0x600 && cp <= 0x6ff) || (cp >= 0x750 && cp <= 0x77f) ||
        (cp >= 0x870 && cp <= 0x8ff) || (cp >= 0xfb50 && cp <= 0xfdff) ||
        (cp >= 0xfe70 && cp <= 0xfefc) || (cp >= 0x10ec0 && cp <= 0x10eff)
}

// Canonical two-scalar Arabic compositions from UnicodeData. Retain
// byte positions from the input even when a vowel intervenes.
fn compose_arabic(base: u32, mark: u32) -> u32 {
    if base == 0x627 {
        if mark == 0x653 { return 0x622; }
        if mark == 0x654 { return 0x623; }
        if mark == 0x655 { return 0x625; }
    }
    if mark != 0x654 { return 0; }
    if base == 0x648 { return 0x624; }
    if base == 0x64a { return 0x626; }
    if base == 0x6d5 { return 0x6c0; }
    if base == 0x6c1 { return 0x6c2; }
    if base == 0x6d2 { return 0x6d3; }
    0
}
fn arabic_vowel(cp: u32) -> bool { (cp >= 0x64b && cp <= 0x652) || cp == 0x670 }
fn arabic_composite(cp: u32) -> bool {
    (cp >= 0x622 && cp <= 0x626) || cp == 0x6c0 || cp == 0x6c2 || cp == 0x6d3
}
fn arabic_cluster(face: TrueTypeFace, run: GlyphRun&, text: const u8[:], start: i64, form: i64) -> i64 {
    let cp, n = utf8_decode(text, start);
    var composite = cp;
    var end = start + n;
    var modifier = -1;
    while end < text.len {
        let mark, size = utf8_decode(text, end);
        if !arabic_vowel(mark) {
            let combined = compose_arabic(composite, mark);
            if combined == 0 || face.glyph_id(combined) == 0 { break; }
            composite = combined;
            modifier = end;
        }
        end += size;
    }
    if !arabic_composite(composite) || end == start + n { return start; }
    let id = face.glyph_id(composite);
    if id == 0 { return start; }
    run.glyphs.push(PositionedGlyph { id: id, start: start, end: end, form: form, .. });
    var at = start + n;
    while at < end {
        let mark, size = utf8_decode(text, at);
        if at != modifier {
            let glyph = face.glyph_id(mark);
            if glyph == 0 { return -1; }
            run.glyphs.push(PositionedGlyph { id: glyph, start: start, end: end, .. });
        }
        at += size;
    }
    end
}

fn available_forms(active: const i64[:]) -> i64 {
    var mask = FORM_ISOL;
    for value in active { mask = mask | value; }
    mask
}
fn supported_forms(face: TrueTypeFace) -> i64 {
    var active = [0; 1024];
    if !ot_plan(face.substitutions, true, active, "arab", 1, face.variation.coords[..min(face.axis_count(), 16)]) { return FORM_ISOL; }
    available_forms(active)
}

// Place shadda before an adjacent short vowel. A reordered pair shares
// the original byte interval so caret and ellipsis boundaries stay valid.
fn reorder_shadda(glyphs: PositionedGlyph[:], text: const u8[:]) {
    for i in glyphs.len {
        if i == 0 { continue; }
        let cp, size = utf8_decode(text, glyphs[i].start);
        if cp != 0x651 { continue; }
        let vowel, n = utf8_decode(text, glyphs[i - 1].start);
        if vowel < 0x64b || vowel > 0x650 { continue; }
        let end = glyphs[i].end;
        let first = glyphs[i - 1];
        glyphs[i - 1] = glyphs[i];
        glyphs[i - 1].start = first.start;
        glyphs[i] = first;
        glyphs[i].end = end;
    }
}
