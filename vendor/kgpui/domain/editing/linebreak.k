namespace kgpui;

// UAX #14 revision 55, default rules. Low six bits hold the resolved class.
// The next five flags encode East Asian, Pi, Pf, unassigned pictograph and U+25CC.
fn line_property(cp: u32) -> i64 {
    if cp < 128 { return LB_ASCII[cp]; }
    var lo = 0;
    var hi = LB_RANGES.len;
    while hi - lo > 1 {
        let mid = (lo + hi) / 2;
        if (LB_RANGES[mid] >> 11) <= cp { lo = mid; } else { hi = mid; }
    }
    LB_RANGES[lo] & 2047
}
fn mandatory(c: i64) -> bool { c == LB_BK || c == LB_CR || c == LB_LF || c == LB_NL }
fn line_alpha(c: i64) -> bool { c == LB_AL || c == LB_HL }
fn line_affix(c: i64) -> bool { c == LB_PR || c == LB_PO }
fn line_ideo(c: i64) -> bool { c == LB_ID || c == LB_EB || c == LB_EM }
fn line_korean(c: i64) -> bool { c == LB_JL || c == LB_JV || c == LB_JT || c == LB_H2 || c == LB_H3 }
fn aksara(p: i64) -> bool { (p & 63) == LB_AK || (p & 63) == LB_AS || (p & 1024) != 0 }

// Two sentinels at each end allow bounded lookahead. Context for spaces,
// numeric punctuation and regional indicators advances once per unit.
fn line_allowed(u: const i64[:], i: i64, nonspace: i64, numeric: bool, odd: bool) -> bool {
    let p = u[i - 2] & 63;
    let a = u[i - 1] & 63;
    let b = u[i] & 63;
    let c = u[i + 1] & 63;
    let s = u[nonspace] & 63;
    let before = u[nonspace - 1] & 63;
    // LB4–LB8a
    if a == LB_CR && b == LB_LF { return false; }
    if mandatory(a) { return true; }
    if mandatory(b) || b == LB_SP || b == LB_ZW { return false; }
    if s == LB_ZW { return true; }
    if (u[i - 1] & 2048) != 0 { return false; }
    // LB11–LB17
    if a == LB_WJ || b == LB_WJ || a == LB_GL { return false; }
    let hyphen = a == LB_HY || a == LB_HH;
    if b == LB_GL && a != LB_SP && a != LB_BA && !hyphen { return false; }
    if b == LB_CL || b == LB_CP || b == LB_EX || b == LB_SY || s == LB_OP { return false; }
    if s == LB_QU && (u[nonspace] & 128) != 0 &&
       (before == 0 || mandatory(before) || before == LB_OP || before == LB_QU || before == LB_GL || before == LB_SP || before == LB_ZW) { return false; }
    if b == LB_QU && (u[i] & 256) != 0 &&
       (c == 0 || mandatory(c) || c == LB_SP || c == LB_GL || c == LB_WJ || c == LB_CL || c == LB_QU ||
        c == LB_CP || c == LB_EX || c == LB_IS || c == LB_SY || c == LB_ZW) { return false; }
    if b == LB_IS { return a == LB_SP && c == LB_NU; }
    if (s == LB_CL || s == LB_CP) && b == LB_NS { return false; }
    if s == LB_B2 && b == LB_B2 { return false; }
    // LB18–LB22
    if a == LB_SP { return true; }
    if b == LB_QU && ((u[i] & 128) == 0 || (u[i - 1] & u[i + 1] & 64) == 0) { return false; }
    if a == LB_QU && ((u[i - 1] & 256) == 0 || (u[i - 2] & u[i] & 64) == 0) { return false; }
    if a == LB_CB || b == LB_CB { return true; }
    if hyphen && line_alpha(b) && (p == 0 || mandatory(p) || p == LB_SP || p == LB_ZW || p == LB_CB || p == LB_GL) { return false; }
    if b == LB_BA || b == LB_HH || b == LB_HY || b == LB_NS || a == LB_BB { return false; }
    if p == LB_HL && hyphen && b != LB_HL { return false; }
    if (a == LB_SY && b == LB_HL) || b == LB_IN { return false; }
    // LB23–LB25
    if (line_alpha(a) && b == LB_NU) || (a == LB_NU && line_alpha(b)) { return false; }
    if (a == LB_PR && line_ideo(b)) || (line_ideo(a) && b == LB_PO) { return false; }
    if (line_affix(a) && line_alpha(b)) || (line_alpha(a) && line_affix(b)) { return false; }
    if numeric && line_affix(b) { return false; }
    if line_affix(a) && b == LB_OP && (c == LB_NU || (c == LB_IS && (u[i + 2] & 63) == LB_NU)) { return false; }
    if b == LB_NU && (line_affix(a) || a == LB_HY || a == LB_IS || (numeric && a != LB_CL && a != LB_CP)) { return false; }
    // LB26–LB31
    if a == LB_JL && (b == LB_JL || b == LB_JV || b == LB_H2 || b == LB_H3) { return false; }
    if (a == LB_JV || a == LB_H2) && (b == LB_JV || b == LB_JT) { return false; }
    if (a == LB_JT || a == LB_H3) && b == LB_JT { return false; }
    if (line_korean(a) && b == LB_PO) || (a == LB_PR && line_korean(b)) { return false; }
    if line_alpha(a) && line_alpha(b) { return false; }
    if a == LB_AP && aksara(u[i]) { return false; }
    if aksara(u[i - 1]) && (b == LB_VF || b == LB_VI || (aksara(u[i]) && c == LB_VF)) { return false; }
    if aksara(u[i - 2]) && a == LB_VI && (b == LB_AK || (u[i] & 1024) != 0) { return false; }
    if a == LB_IS && line_alpha(b) { return false; }
    if (line_alpha(a) || a == LB_NU) && b == LB_OP && (u[i] & 64) == 0 { return false; }
    if a == LB_CP && (u[i - 1] & 64) == 0 && (line_alpha(b) || b == LB_NU) { return false; }
    if odd && b == LB_RI { return false; }
    if (a == LB_EB || (u[i - 1] & 512) != 0) && b == LB_EM { return false; }
    true
}

// Result indexed by UTF-8 byte offset. LB9 folds marks into the preceding
// base unless it is a separator. Keep the last scalar's ZWJ bit for LB8a.
fn line_breaks(text: const u8[:], flags: u8[>..<]&) {
    flags.clear();
    flags.resize(text.len + 1, 0);
    var u: i64[>..<] = [0, 0];
    var at = 0;
    while at < text.len {
        let cp, size = utf8_decode(text, at);
        var prop = line_property(cp);
        let cls = prop & 63;
        if cls == LB_CM || cls == LB_ZWJ {
            let prev = u[u.len - 1] & 63;
            let join = if cls == LB_ZWJ { 2048 } else { 0 };
            if prev != 0 && !mandatory(prev) && prev != LB_SP && prev != LB_ZW {
                u[u.len - 1] = (u[u.len - 1] & ~2048) | join;
                at += size;
                continue;
            }
            prop = LB_AL | join;
        }
        u.push((at << 12) | prop);
        at += size;
    }
    u.push(0);
    u.push(0);
    var nonspace = 1;
    var number = false;
    var odd = false;
    var i = 3;
    while i < u.len - 2 {
        let a = u[i - 1] & 63;
        if a != LB_SP { nonspace = i - 1; }
        odd = a == LB_RI && !odd;
        let closed = number && (a == LB_CL || a == LB_CP);
        number = a == LB_NU || (number && (a == LB_SY || a == LB_IS));
        if line_allowed(u, i, nonspace, number || closed, odd) { flags[u[i] >> 12] = 1; }
        i++;
    }
    flags[text.len] = 1;
}

// SA letters remain AL for default UAX #14. A native line iterator or
// browser dictionary may supply additional boundaries inside these runs.
fn dictionary_letter(cp: u32) -> bool {
    if cp < LB_DICTIONARY[0] || cp >= LB_DICTIONARY[LB_DICTIONARY.len - 1] { return false; }
    var lo = 0;
    var hi = LB_DICTIONARY.len;
    while lo < hi {
        let mid = (lo + hi) / 2;
        if LB_DICTIONARY[mid] <= cp { lo = mid + 1; } else { hi = mid; }
    }
    lo % 2 == 1
}
// Some spacing vowel signs (for example Myanmar U+102C) form their
// own grapheme but inherit the preceding line-break class under LB9.
enum DictionaryClass { Other, Letter, Mark }
fn dictionary_cluster(e: Editor&, i: i64) -> DictionaryClass {
    let start = e.boundaries[i];
    if e.text[start] < 0x80 { return DictionaryClass.Other; }
    let cp, size = utf8_decode(e.text, start);
    if dictionary_letter(cp) { return DictionaryClass.Letter; }
    if (line_property(cp) & 63) == LB_CM { return DictionaryClass.Mark; }
    DictionaryClass.Other
}
fn needs_dictionary(e: Editor&) -> bool {
    if e.dictionary_ready || e.boundaries.len < 3 { return false; }
    var left = false;
    for i in e.boundaries.len - 1 {
        let right = e.dictionary_cluster(i);
        if right == DictionaryClass.Mark { continue; }
        if left && right == DictionaryClass.Letter { return true; }
        left = right == DictionaryClass.Letter;
    }
    e.dictionary_ready = true;
    false
}

// Positions are UTF-16 offsets. Only look up offsets present in the
// editor's grapheme index. Keep all existing opportunities and reject
// the boundary after a trailing ZWJ, even if the host suggests it.
fn set_dictionary_breaks(e: Editor&, hints: const u8[:]) -> bool {
    let n = e.units.len - 1;
    if n < 0 || (hints.len != 0 && hints.len != e.units[n] + 1) { return false; }
    for v in hints { if v > 1 { return false; } }
    var flags: u8[>..<] = [];
    line_breaks(e.text, flags);
    var added = false;
    if hints.len > 0 {
        var left = false;
        for i in n {
            let right = e.dictionary_cluster(i);
            if right == DictionaryClass.Mark { continue; }
            let at = e.boundaries[i];
            let adjacent = left && right == DictionaryClass.Letter;
            left = right == DictionaryClass.Letter;
            if !adjacent || hints[e.units[i]] == 0 || flags[at] != 0 { continue; }
            if at >= 3 && e.text[at - 3] == 0xE2 && e.text[at - 2] == 0x80 && e.text[at - 1] == 0x8D { continue; }
            flags[at] = 1;
            added = true;
        }
    }
    if e.breaks.len == 0 {
        if added { e.revision++; }
    } else if e.breaks != flags { e.revision++; }
    e.breaks.clear();
    e.breaks.append(flags);
    e.dictionary_ready = true;
    true
}
