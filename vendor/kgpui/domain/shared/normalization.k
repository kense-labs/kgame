namespace kgpui;

fn canonical_pair(a: i64, b: i64) -> i64 {
    if a < 0 || a > 0x10ffff || b < 0 || b > 0x10ffff { return 0; }
    if a >= 0x1100 && a < 0x1113 && b >= 0x1161 && b < 0x1176 {
        return 0xac00 + ((a - 0x1100) * 21 + b - 0x1161) * 28;
    }
    if a >= 0xac00 && a < 0xd7a4 && (a - 0xac00) % 28 == 0 && b > 0x11a7 && b < 0x11c3 {
        return a + b - 0x11a7;
    }
    let key = (a << 21) | b;
    var lo = 0;
    var hi = COMPOSITION_PAIRS.len;
    while lo < hi {
        let mid = (lo + hi) / 2;
        let pair = COMPOSITION_PAIRS[mid] >> 21;
        if pair == key { return COMPOSITION_PAIRS[mid] & 0x1fffff; }
        if pair < key { lo = mid + 1; } else { hi = mid; }
    }
    0
}

enum Normalization { NFC, NFD, NFKC, NFKD }
struct NormalScalar { cp: i64, order: i64, start: i64, end: i64 }
fn combining_class(cp: i64) -> i64 {
    if cp < 768 { return 0; }
    var lo = 0;
    var hi = COMBINING_CLASSES.len;
    while lo < hi {
        let mid = (lo + hi) / 2;
        let key = COMBINING_CLASSES[mid] >> 8;
        if key == cp { return COMBINING_CLASSES[mid] & 255; }
        if key < cp { lo = mid + 1; } else { hi = mid; }
    }
    0
}
fn decomposition(cp: i64, compatibility: bool) -> i64 {
    if cp < 160 { return 0; }
    var lo = 0;
    var hi = DECOMPOSITIONS.len;
    while lo < hi {
        let mid = (lo + hi) / 2;
        let entry = DECOMPOSITIONS[mid];
        let key = entry >> 20;
        if key == cp { return if compatibility || (entry & 32) == 0 { entry } else { 0 }; }
        if key < cp { lo = mid + 1; } else { hi = mid; }
    }
    0
}
recursive fn decompose_scalar(cp: i64, start: i64, end: i64, compatibility: bool, out: NormalScalar[>..<]&) {
    if cp >= 0xac00 && cp < 0xd7a4 {
        let syllable = cp - 0xac00;
        out.push(NormalScalar { 0x1100 + syllable / 588, 0, start, end });
        out.push(NormalScalar { 0x1161 + (syllable / 28) % 21, 0, start, end });
        if syllable % 28 != 0 { out.push(NormalScalar { 0x11a7 + syllable % 28, 0, start, end }); }
        return;
    }
    let entry = decomposition(cp, compatibility);
    if entry == 0 {
        out.push(NormalScalar { cp, combining_class(cp), start, end });
        return;
    }
    let at = (entry >> 6) & 16383;
    for i in entry & 31 { decompose_scalar(DECOMPOSED_SCALARS[at + i], start, end, compatibility, out); }
}
// A stable counting pass keeps equal classes in source order and bounds
// work on long runs of non-starters. Already ordered runs need no scratch.
fn canonical_order(units: NormalScalar[:]) {
    var scratch: NormalScalar[>..<] = [];
    var at = 0;
    while at < units.len {
        if units[at].order == 0 { at++; continue; }
        let start = at;
        var previous = 0;
        var sorted = true;
        while at < units.len && units[at].order != 0 {
            if units[at].order < previous { sorted = false; }
            previous = units[at].order;
            at++;
        }
        if sorted { continue; }
        var offsets = [0; 256];
        for i in start..at { offsets[units[i].order]++; }
        var total = 0;
        for i in offsets.len {
            let n = offsets[i];
            offsets[i] = total;
            total += n;
        }
        scratch.resize(total, NormalScalar { .. });
        for i in start..at {
            let key = units[i].order;
            scratch[offsets[key]] = units[i];
            offsets[key]++;
        }
        for i in total { units[start + i] = scratch[i]; }
    }
}
fn canonical_compose(units: NormalScalar[>..<]&) {
    var starter = -1;
    var previous = 0;
    var keep = 0;
    for i in units.len {
        let u = units[i];
        if starter >= 0 && (previous == 0 || previous < u.order) {
            let cp = canonical_pair(units[starter].cp, u.cp);
            if cp != 0 {
                units[starter].cp = cp;
                units[starter].start = min(units[starter].start, u.start);
                units[starter].end = max(units[starter].end, u.end);
                continue;
            }
        }
        if u.order == 0 { starter = keep; }
        previous = u.order;
        units[keep] = u;
        keep++;
    }
    units.resize(keep, NormalScalar { .. });
}
fn normalized_scalars(text: const u8[:], out: NormalScalar[>..<]&, form: Normalization = Normalization.NFC) -> bool {
    if !valid_utf8(text) { return false; }
    let compatibility = form == Normalization.NFKC || form == Normalization.NFKD;
    out.clear();
    var at = 0;
    while at < text.len {
        let cp, size = utf8_decode(text, at);
        decompose_scalar(cp, at, at + size, compatibility, out);
        at += size;
    }
    canonical_order(out);
    if form == Normalization.NFC || form == Normalization.NFKC { canonical_compose(out); }
    true
}
fn emit_scalar(cp: i64, bytes: u8[>..<]&) {
    if cp < 128 { bytes.push(cp as! u8); return; }
    if cp < 2048 { bytes.push((192 | (cp >> 6)) as! u8); }
    else {
        if cp < 65536 { bytes.push((224 | (cp >> 12)) as! u8); }
        else {
            bytes.push((240 | (cp >> 18)) as! u8);
            bytes.push((128 | ((cp >> 12) & 63)) as! u8);
        }
        bytes.push((128 | ((cp >> 6) & 63)) as! u8);
    }
    bytes.push((128 | (cp & 63)) as! u8);
}
fn normalize_utf8(text: const u8[:], out: u8[>..<]&, form: Normalization = Normalization.NFC) -> bool {
    var units: NormalScalar[>..<] = [];
    if !normalized_scalars(text, units, form) { return false; }
    out.clear();
    for u in units { emit_scalar(u.cp, out); }
    true
}
