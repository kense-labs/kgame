namespace kgpui;

// UAX #9 P1–P3. Paragraph levels and visual order live in reorder.k.
// Compress classes to neutral, L, R/AL, isolate, PDI and paragraph separator.
enum Direction { Ltr, Rtl, Auto }
fn bidi_type(cp: u32) -> i64 {
    var lo = 0;
    var hi = BIDI_TYPES.len;
    while hi - lo > 1 {
        let mid = (lo + hi) / 2;
        if (BIDI_TYPES[mid] >> 5) <= cp { lo = mid; } else { hi = mid; }
    }
    BIDI_TYPES[lo] & 31
}
fn bidi_class(cp: u32) -> i64 {
    let k = bidi_type(cp);
    if k == BC_L { 1 } else if k == BC_R || k == BC_AL { 2 }
    else if k >= BC_LRI && k <= BC_FSI { 3 } else if k == BC_PDI { 4 }
    else if k == BC_B { 5 } else { 0 }
}
struct BaseDirection { depth: i64, strong: i64 }
fn accept_class(state: BaseDirection&, kind: i64) {
    if kind == 5 { state = BaseDirection { .. }; return; }
    if state.strong != 0 { return; }
    if kind == 3 { state.depth++; }
    else if kind == 4 { if state.depth > 0 { state.depth--; } }
    else if state.depth == 0 && (kind == 1 || kind == 2) { state.strong = kind; }
}
fn set_direction(e: Editor&, direction: Direction) {
    if e.direction == direction { return; }
    e.direction = direction;
    e.paragraph_rtl.clear();
    e.revision++;
    e.upstream = false;
}
// Resolve once per edit. A line separator such as U+2028 ends a visual
// line but does not reset the paragraph. CRLF is a single grapheme.
fn resolve_directions(e: Editor&) {
    var state = BaseDirection { .. };
    var first = 0;
    let n = e.boundaries.len - 1;
    e.paragraph_rtl.clear();
    e.paragraph_rtl.resize(n + 1, false);
    for i in n {
        var at = e.boundaries[i];
        while at < e.boundaries[i + 1] {
            let cp, size = utf8_decode(e.text, at);
            let kind = bidi_class(cp);
            if kind == 5 {
                if state.strong == 2 { for j in first..i + 1 { e.paragraph_rtl[j] = true; } }
                first = i + 1;
            }
            state.accept_class(kind);
            at += size;
        }
    }
    if state.strong == 2 { for j in first..n + 1 { e.paragraph_rtl[j] = true; } }
}
fn row_rtl(e: Editor&, index: i64) -> bool {
    if index < 0 || index >= e.boundaries.len { return false; }
    if e.direction != Direction.Auto { return e.direction == Direction.Rtl; }
    if e.paragraph_rtl.len == 0 { e.resolve_directions(); }
    e.paragraph_rtl[index]
}
