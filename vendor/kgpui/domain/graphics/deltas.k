namespace kgpui;
import math;

// CFF2 blend, HVAR and MVAR share the same ItemVariationStore layout.
struct DeltaSet { data: i64, regions: i64, count: i64, axes: i64, total: i64 }
fn delta_set(s: const u8[:], store: i64, outer: i64) -> DeltaSet {
    let bad = DeltaSet { count: -1, .. };
    if store < 0 || store > s.len - 8 || tt16(s, store) != 1 || outer < 0 || outer >= tt16(s, store + 6) { return bad; }
    let address = store + 8 + outer * 4;
    if address + 4 > s.len { return bad; }
    let data = store + tt32(s, address);
    let regions = store + tt32(s, store + 2);
    if data + 6 > s.len || regions + 4 > s.len { return bad; }
    let count = tt16(s, data + 4);
    let axes = tt16(s, regions);
    let total = tt16(s, regions + 2);
    if data + 6 + 2 * count > s.len || regions + 4 + 6 * axes * total > s.len { return bad; }
    DeltaSet { data, regions + 4, count, axes, total }
}
fn region_factor(s: const u8[:], set: DeltaSet, row: i64, coordinates: const f32[:]) -> f64 {
    if row < 0 || row >= set.count || set.axes != coordinates.len { return -1; }
    let region = tt16(s, set.data + 6 + row * 2);
    if region >= set.total { return -1; }
    var p = set.regions + region * 6 * set.axes;
    var scalar: f64 = 1;
    for value in coordinates {
        let start = axis_unit(s, p);
        let peak = axis_unit(s, p + 2);
        let end = axis_unit(s, p + 4);
        p += 6;
        if peak == 0 || start > peak || peak > end || (start < 0 && end > 0) || value == peak { continue; }
        if value <= start || value >= end { return 0; }
        scalar *= if value < peak { ((value - start) as f64) / (peak - start) } else { ((end - value) as f64) / (end - peak) };
    }
    scalar
}
fn raw_delta(s: const u8[:], store: i64, outer: i64, inner: i64, coordinates: const f32[:]) -> f64, bool {
    let set = delta_set(s, store, outer);
    if set.count < 0 || set.count > 1024 || inner < 0 || inner >= tt16(s, set.data) { return 0, false; }
    let format = tt16(s, set.data + 2);
    let words = format & 32767;
    if words > set.count { return 0, false; }
    let unit = if format >= 32768 { 2 } else { 1 };
    let stride = unit * (set.count + words);
    var p = set.data + 6 + 2 * set.count + inner * stride;
    if p + stride > s.len { return 0, false; }
    var sum: f64 = 0;
    for i in set.count {
        let factor = region_factor(s, set, i, coordinates);
        if factor < 0 { return 0, false; }
        let width = if i < words { 2 * unit } else { unit };
        let value = tt_signed(cff_uint(s, p, width), 1 << (8 * width));
        sum += value * factor;
        p += width;
    }
    return sum, true;
}
fn checked_delta(s: const u8[:], store: i64, outer: i64, inner: i64, coordinates: const f32[:]) -> i64, bool {
    let sum, ok = raw_delta(s, store, outer, inner, coordinates);
    return floor(sum + 0.5) as i64, ok;
}
fn item_delta(s: const u8[:], store: i64, outer: i64, inner: i64, coordinates: const f32[:]) -> i64 {
    let value, ok = checked_delta(s, store, outer, inner, coordinates);
    value
}
fn delta_index(s: const u8[:], map: i64, id: i64) -> i64, i64 {
    if map < 0 || id < 0 { return -1, -1; }
    var outer = 0;
    var inner = id;
    if map != 0 {
        if map + 4 > s.len || s[map] > 1 { return -1, -1; }
        let format = s[map + 1] as i64;
        let width = 1 + ((format >> 4) & 3);
        let bits = (format & 15) + 1;
        let size = if s[map] == 0 { 2 } else { 4 };
        let n = cff_uint(s, map + 2, size);
        if n < 1 || map + 2 + size + n * width > s.len || bits > 8 * width || format >= 64 { return -1, -1; }
        let entry = cff_uint(s, map + 2 + size + width * min(id, n - 1), width);
        if entry < 0 { return -1, -1; }
        outer = entry >> bits;
        inner = entry & ((1 << bits) - 1);
    }
    return outer, inner;
}
fn advance_delta(v: FontVariation, id: i64) -> i64 {
    let s = v.advances;
    if !v.active || s.len < 20 || tt32(s, 0) != 65536 || id < 0 { return 0; }
    let map = tt32(s, 8);
    let outer, inner = delta_index(s, map, id);
    if outer < 0 { return 0; }
    item_delta(s, tt32(s, 4), outer, inner, v.coords[..v.count])
}
fn metric_delta(v: FontVariation, tag: const u8[:]) -> i64 {
    let s = v.metrics;
    if !v.active || s.len < 12 || tt32(s, 0) != 65536 { return 0; }
    let stride = tt16(s, 6);
    let n = tt16(s, 8);
    if stride < 8 || 12 + stride * n > s.len { return 0; }
    for i in n {
        let p = 12 + stride * i;
        if s[p..p + 4] == tag {
            return item_delta(s, tt16(s, 10), tt16(s, p + 4), tt16(s, p + 6), v.coords[..v.count]);
        }
    }
    0
}
