namespace kgpui;

// GDEF 1.3 owns the ItemVariationStore. ValueRecord and Anchor offsets
// use their own immediate parent as the base for each VariationIndex.
fn layout_delta(gdef: const u8[:], coords: const f32[:], parent: const u8[:], offset: i64) -> f64 {
    if coords.len == 0 || offset <= 0 || offset + 6 > parent.len || tt16(parent, offset + 4) != 32768 { return 0; }
    if gdef.len < 18 || tt16(gdef, 0) != 1 || tt16(gdef, 2) < 3 { return 0; }
    let store = tt32(gdef, 14);
    if store < 18 { return 0; }
    let value, ok = raw_delta(gdef, store, tt16(parent, offset), tt16(parent, offset + 2), coords);
    value
}

// Layout 1.1 picks the first matching condition set. Offsets in the
// condition array and alternate feature array are relative to their
// respective owners. Unknown condition formats do not match.
fn layout_child(s: const u8[:], p: i64) -> const u8[:] {
    if p < 0 || p > s.len - 4 { return s[..0]; }
    let start = tt32(s, p);
    if start == 0 || start >= s.len { return s[..0]; }
    s[start..]
}
fn feature_alternates(s: const u8[:], coords: const f32[:]) -> const u8[:] {
    let empty = s[..0];
    if s.len < 14 || tt32(s, 0) != 65537 { return empty; }
    let records = layout_child(s, 10);
    if records.len < 8 || tt32(records, 0) != 65536 { return empty; }
    let count = tt32(records, 4);
    var budget = 65536;
    if count > budget || 8 + 8 * count > records.len { return empty; }
    for i in count {
        let p = 8 + i * 8;
        let conditions = layout_child(records, p);
        if conditions.len < 2 && tt32(records, p) != 0 { continue; }
        let n = if conditions.len == 0 { 0 } else { tt16(conditions, 0) };
        budget -= n;
        if budget < 0 { return empty; }
        if n > 0 && 2 + n * 4 > conditions.len { continue; }
        var match_all = true;
        for j in n {
            let c = layout_child(conditions, 2 + 4 * j);
            if c.len < 8 || tt16(c, 0) != 1 { match_all = false; break; }
            let axis = tt16(c, 2);
            if axis >= coords.len || coords[axis] < axis_unit(c, 4) || coords[axis] > axis_unit(c, 6) { match_all = false; break; }
        }
        if !match_all { continue; }
        let substitutions = layout_child(records, p + 4);
        if substitutions.len < 6 || tt32(substitutions, 0) != 65536 || 6 + 6 * tt16(substitutions, 4) > substitutions.len { return empty; }
        return substitutions;
    }
    empty
}
fn select_feature(features: const u8[:], index: i64, alternates: const u8[:]) -> const u8[:] {
    if alternates.len >= 6 {
        var lo = 0;
        var hi = tt16(alternates, 4);
        while lo < hi {
            let mid = (lo + hi) / 2;
            let p = 6 + 6 * mid;
            let key = tt16(alternates, p);
            if index == key { return layout_child(alternates, p + 2); }
            if index < key { hi = mid; } else { lo = mid + 1; }
        }
    }
    ot_child(features, 6 + 6 * index)
}
