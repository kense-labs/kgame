namespace kgpui;

// Compose against this face, retaining decomposed glyphs when a canonical
// composite is absent. Compatibility folding would change the user's text.
fn map_cluster(face: TrueTypeFace, text: const u8[:], units: NormalScalar[>..<]&) -> bool {
    if !normalized_scalars(text, units, Normalization.NFD) { return false; }
    var starter = -1;
    var previous = 0;
    var keep = 0;
    for i in units.len {
        let u = units[i];
        if starter >= 0 && (previous == 0 || previous < u.order) {
            let merged = canonical_pair(units[starter].cp, u.cp);
            if merged != 0 && face.glyph_id(merged) != 0 {
                units[starter].cp = merged;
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
    if face.covers_units(units) { return true; }
    // A font can omit intermediate glyphs or contain only an excluded scalar.
    if !normalized_scalars(text, units, Normalization.NFC) { return false; }
    face.covers_units(units) || face.original_scalars(text, units)
}
fn covers_units(face: TrueTypeFace, units: const NormalScalar[:]) -> bool {
    for u in units { if face.glyph_id(u.cp) == 0 { return false; } }
    true
}
// Select the same representation for each grapheme in coverage and shaping.
// Substitution and positioning still see the entire run.
fn mapped_scalars(face: TrueTypeFace, text: const u8[:], units: NormalScalar[>..<]&) -> bool {
    if !valid_utf8(text) { return false; }
    let first = next_grapheme(text, 0);
    if first == text.len { return face.map_cluster(text, units); }
    units.clear();
    var cluster: NormalScalar[>..<] = [];
    var at = 0;
    while at < text.len {
        let end = next_grapheme(text, at);
        if !face.map_cluster(text[at..end], cluster) { return false; }
        for u in cluster { units.push(NormalScalar { u.cp, u.order, at + u.start, at + u.end }); }
        at = end;
    }
    true
}
fn original_scalars(face: TrueTypeFace, text: const u8[:], units: NormalScalar[>..<]&) -> bool {
    units.clear();
    var at = 0;
    while at < text.len {
        let cp, size = utf8_decode(text, at);
        if face.glyph_id(cp) == 0 { return false; }
        units.push(NormalScalar { cp, combining_class(cp), at, at + size });
        at += size;
    }
    canonical_order(units);
    true
}
