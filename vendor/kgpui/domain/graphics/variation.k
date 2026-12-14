namespace kgpui;
import math;

// Axis tags and values are supplied in user coordinates. An instance owns
// its normalized position while borrowing all font data from the base face.
struct AxisSetting { tag: const u8[:], value: f32 }
struct FontAxis { tag: const u8[:], low: f32, normal: f32, high: f32, name_id: i64, hidden: bool }
struct FontVariation {
    axes:   const u8[:], mapping: const u8[:], advances: const u8[:], metrics: const u8[:], glyphs: const u8[:],
    coords: f32[16], count: i64, active: bool, weight: i64, italic: bool, ascent: i64, descent: i64,
}
fn axis_count(face: TrueTypeFace) -> i64 {
    let s = face.variation.axes;
    if s.len < 16 || tt32(s, 0) != 65536 { return 0; }
    let n = tt16(s, 8);
    if tt16(s, 4) < 16 || tt16(s, 10) < 20 || tt16(s, 4) + n * tt16(s, 10) > s.len { return 0; }
    n
}
fn axis_fixed(s: const u8[:], at: i64) -> f32 {
    tt_signed(tt32(s, at), 4294967296) / 65536.0
}
fn axis_info(face: TrueTypeFace, index: i64) -> FontAxis, bool {
    let s = face.variation.axes;
    let empty = FontAxis { tag: s[..0], .. };
    if index < 0 || index >= face.axis_count() { return empty, false; }
    let p = tt16(s, 4) + index * tt16(s, 10);
    let axis = FontAxis { s[p..p + 4], axis_fixed(s, p + 4), axis_fixed(s, p + 8), axis_fixed(s, p + 12), tt16(s, p + 18), (tt16(s, p + 16) & 1) != 0 };
    return axis, axis.low <= axis.normal && axis.normal <= axis.high;
}
fn axis_unit(s: const u8[:], p: i64) -> f32 {
    tt_signed(tt16(s, p), 65536) / 16384.0
}
fn remap_axes(v: FontVariation&) -> bool {
    let s = v.mapping;
    if s.len == 0 { return true; }
    if s.len < 8 || tt16(s, 6) != v.count { return false; }
    let version = tt32(s, 0);
    if version != 65536 && version != 131072 { return false; }
    var p = 8;
    for i in v.count {
        if p + 2 > s.len { return false; }
        let n = tt16(s, p);
        p += 2;
        if n == 0 && version == 131072 { continue; }
        if n < 3 || p + 4 * n > s.len { return false; }
        let value = v.coords[i];
        var x: f32 = -1;
        var y: f32 = -1;
        var zero = false;
        for j in n {
            let a = axis_unit(s, p);
            let b = axis_unit(s, p + 2);
            p += 4;
            if j == 0 {
                if a != -1 || b != -1 { return false; }
                continue;
            }
            if a <= x || b < y { return false; }
            if a == 0 && b == 0 { zero = true; }
            if value > x && value <= a { v.coords[i] = y + (b - y) * ((value - x) / (a - x)); }
            x = a;
            y = b;
        }
        if !zero || x != 1 || y != 1 { return false; }
    }
    if version == 65536 { return true; }
    if p + 8 > s.len { return false; }
    let map = tt32(s, p);
    let store = tt32(s, p + 4);
    if store == 0 { return map == 0; }
    if store < p + 8 || (map != 0 && map < p + 8) { return false; }
    // All axes read one immutable post-segment location. Updating the
    // input in place would make later axes depend on declaration order.
    let location = v.coords;
    for i in v.count {
        let outer, inner = delta_index(s, map, i);
        if outer == 65535 && inner == 65535 { continue; }
        let delta, ok = checked_delta(s, store, outer, inner, location[..v.count]);
        if !ok { return false; }
        let base = floor(location[i] * 16384 + 0.5);
        v.coords[i] = clamp(base + delta, -16384.0, 16384.0) / 16384;
    }
    true
}
// Every instance is relative to the original defaults, including when
// called on an existing instance. Reject ambiguous duplicate settings.
fn font_instance(face: TrueTypeFace, settings: const AxisSetting[:]) -> TrueTypeFace, bool {
    var result = face;
    var v = face.variation;
    v.count = face.axis_count();
    if v.count < 1 || v.count > v.coords.len || settings.len > v.count { return face, false; }
    if !face.cff.wide && !gvar_valid(v.glyphs, v.count, face.count) { return face, false; }
    result.weight = v.weight;
    result.italic = v.italic;
    v.active = false;
    var matched = 0;
    for i in v.count {
        let axis, ok = face.axis_info(i);
        if !ok { return face, false; }
        var value = axis.normal;
        var supplied = false;
        for setting in settings {
            if setting.tag != axis.tag { continue; }
            if supplied || !is_finite(setting.value) { return face, false; }
            value = clamp(setting.value, axis.low, axis.high);
            supplied = true;
            matched++;
        }
        if axis.tag == "wght" { result.weight = round(clamp(value, 1.0, 1000.0)) as i64; }
        if axis.tag == "ital" { result.italic = value >= 0.5; }
        if axis.tag == "slnt" && value != 0 { result.italic = true; }
        let diff = value - axis.normal;
        v.coords[i] = if diff < 0 { diff / (axis.normal - axis.low) } else if diff > 0 { diff / (axis.high - axis.normal) } else { 0 };
    }
    if matched != settings.len || !remap_axes(v) { return face, false; }
    for i in v.count {
        v.coords[i] = floor(v.coords[i] * 16384 + 0.5) / 16384;
        if v.coords[i] != 0 { v.active = true; }
    }
    result.variation = v;
    result.ascent = v.ascent + v.metric_delta("hasc");
    result.descent = v.descent + v.metric_delta("hdsc");
    return result, true;
}
