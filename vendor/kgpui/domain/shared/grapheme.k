// UTF-8 decoding and grapheme rules adapted from the workspace ktui/unicode.k.
// Position units in this module are bytes. See UNICODE-LICENSE.txt.
namespace kgpui;

fn unicode_properties(cp: u32) -> i64 {
    if cp >= 32 && cp <= 126 { return 128; }
    var lo = 0;
    var hi = UNICODE_TRANSITIONS.len;
    while hi - lo > 1 {
        let mid = (lo + hi) / 2;
        if (UNICODE_TRANSITIONS[mid] >> 9) <= cp { lo = mid; } else { hi = mid; }
    }
    return UNICODE_TRANSITIONS[lo] & 511;
}

// Unicode 17 extended grapheme boundaries, UAX #29 GB3 through GB999.
// State is scoped to the current cluster, so RI pairs restart at every boundary.
fn join_break_classes(a: i64, b: i64, odd_ri: bool, pictographic_join: bool, conjunct: bool) -> bool {
    if a == GCB_CR && b == GCB_LF { return true; }
    if (a >= GCB_CR && a <= GCB_CONTROL) || (b >= GCB_CR && b <= GCB_CONTROL) { return false; }
    if a == GCB_L && (b == GCB_L || b == GCB_V || b == GCB_LV || b == GCB_LVT) { return true; }
    if (a == GCB_LV || a == GCB_V) && (b == GCB_V || b == GCB_T) { return true; }
    if (a == GCB_LVT || a == GCB_T) && b == GCB_T { return true; }
    if b == GCB_EXTEND || b == GCB_ZWJ || b == GCB_SPACINGMARK || a == GCB_PREPEND { return true; }
    return conjunct || pictographic_join || (odd_ri && a == GCB_REGIONAL_INDICATOR && b == GCB_REGIONAL_INDICATOR);
}

fn next_grapheme(s: const u8[:], at: i64) -> i64 {
    if at < 0 || at >= s.len { return at; }
    let cp, n = utf8_decode(s, at);
    let first = unicode_properties(cp);
    var last = first & 15;

    var pict = (first & 16) != 0;
    var after_pict_zwj = false;
    var ri = last == GCB_REGIONAL_INDICATOR;
    var indic = if ((first >> 5) & 3) == 1 { 1 } else { 0 };
    var end = at + n;
    while end < s.len {
        if s[end] >= 32 && s[end] <= 126 && last != GCB_PREPEND { break; }
        let next, len = utf8_decode(s, end);
        let props = unicode_properties(next);
        let kind = props & 15;
        let incb = (props >> 5) & 3;
        let emoji_join = after_pict_zwj && (props & 16) != 0;
        if !join_break_classes(last, kind, ri, emoji_join, indic == 2 && incb == 1) { break; }
        if incb == 1 { indic = 1; }
        else if incb == 3 && indic > 0 { indic = 2; }
        else if incb == 0 { indic = 0; }
        after_pict_zwj = pict && kind == GCB_ZWJ;
        if kind != GCB_EXTEND { pict = (props & 16) != 0; }
        ri = !ri && kind == GCB_REGIONAL_INDICATOR;
        last = kind;
        end += len;
    }
    return end;
}
