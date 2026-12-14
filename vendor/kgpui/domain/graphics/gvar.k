namespace kgpui;
import math;

// The gvar header shares peak tuples across glyphs. A glyph can have an
// empty data span even when the table covers the entire font.
fn gvar_valid(s: const u8[:], axes: i64, glyphs: i64) -> bool {
    if s.len < 20 || tt32(s, 0) != 65536 || tt16(s, 4) != axes || tt16(s, 12) != glyphs { return false; }
    let stride = if (tt16(s, 14) & 1) == 0 { 2 } else { 4 };
    let data = tt32(s, 16);
    data >= 20 + (glyphs + 1) * stride && data <= s.len && tt32(s, 8) + 2 * axes * tt16(s, 6) <= s.len
}
fn gvar_offset(s: const u8[:], id: i64) -> i64 {
    tt32(s, 16) + (if (tt16(s, 14) & 1) == 0 { 2 * tt16(s, 20 + 2 * id) } else { tt32(s, 20 + 4 * id) })
}
// An empty list denotes every point including the four phantom points.
fn unpack_indices(s: const u8[:], p: i64&, limit: i64, out: i64[>..<]&) -> bool {
    out.clear();
    if p >= s.len { return false; }
    var n = s[p] as i64;
    p++;
    if n >= 128 {
        if p >= s.len { return false; }
        n = (n - 128) * 256 + s[p];
        p++;
    }
    var index = 0;
    while out.len < n {
        if p >= s.len { return false; }
        let control = s[p] as i64;
        p++;
        let count = 1 + (control & 127);
        let size = 1 + (control >> 7);
        if count + out.len > n || p + size * count > s.len { return false; }
        for i in count {
            index += if size == 1 { s[p] } else { tt16(s, p) };
            if index >= limit { return false; }
            out.push(index);
            p += size;
        }
    }
    true
}
struct PointDelta { x: f32, y: f32, touched: bool }
fn unpack_axis(s: const u8[:], p: i64&, indices: const i64[:], out: PointDelta[:], horizontal: bool) -> bool {
    let total = if indices.len == 0 { out.len } else { indices.len };
    var at = 0;
    while at < total {
        if p >= s.len { return false; }
        let control = s[p] as i64;
        p++;
        let count = (control & 63) + 1;
        let width = if (control & 128) != 0 { 0 } else if (control & 64) != 0 { 2 } else { 1 };
        if at + count > total || p + count * width > s.len { return false; }
        for i in count {
            let index = if indices.len == 0 { at } else { indices[at] };
            let d = if width == 0 { 0 } else if width == 1 { tt_signed(s[p], 256) } else { tt_signed(tt16(s, p), 65536) };
            if horizontal { out[index].x += d; } else { out[index].y += d; }
            out[index].touched = true;
            at++;
            p += width;
        }
    }
    true
}
// Infer untouched coordinates on each closed contour, always against
// original design points. Only explicitly encoded points are anchors.
fn infer_axis(value: f32, a: f32, b: f32, da: f32, db: f32) -> f32 {
    if a == b { return if da == db { da } else { 0 }; }
    if value <= min(a, b) { return if a < b { da } else { db }; }
    if value >= max(a, b) { return if a < b { db } else { da }; }
    da + (value - a) * ((db - da) / (b - a))
}
fn infer_contours(points: const Point[:], ends: const i64[:], base: i64, delta: PointDelta[:]) -> bool {
    var start = 0;
    for end in ends {
        let stop = end - base;
        if stop > points.len || stop <= start { return false; }
        var first = start;
        while first < stop && !delta[first].touched { first++; }
        if first < stop {
            var left = first;
            loop {
                var right = left;
                loop {
                    right++;
                    if right == stop { right = start; }
                    if delta[right].touched { break; }
                }
                var cursor = left;
                loop {
                    cursor++;
                    if cursor == stop { cursor = start; }
                    if cursor == right { break; }
                    let pt = points[cursor];
                    delta[cursor].x = infer_axis(pt.x, points[left].x, points[right].x, delta[left].x, delta[right].x);
                    delta[cursor].y = infer_axis(pt.y, points[left].y, points[right].y, delta[left].y, delta[right].y);
                }
                left = right;
                if left == first { break; }
            }
        }
        start = stop;
    }
    true
}
fn tuple_weight(s: const u8[:], peak: i64, bounds: const u8[:], coords: const f32[:]) -> f32 {
    var factor: f32 = 1;
    for i in coords.len {
        let mid = axis_unit(s, peak + i * 2);
        let x = coords[i];
        if mid == 0 || x == mid { continue; }
        let a = if bounds.len > 0 { axis_unit(bounds, i * 2) } else { min(mid, 0.0) };
        let b = if bounds.len > 0 { axis_unit(bounds, (i + coords.len) * 2) } else { max(mid, 0.0) };
        if a > mid || mid > b || (a < 0 && b > 0) { continue; }
        if x <= a || x >= b { return 0; }
        factor *= if x < mid { (x - a) / (mid - a) } else { (b - x) / (b - mid) };
    }
    factor
}
// Composite tuples address component translations. They do not use
// inferred contour points. Metrics-only requests can skip inference too.
fn glyph_deltas(face: TrueTypeFace, id: i64, count: i64, points: const Point[:], ends: const i64[:], base: i64, out: Point[>..<]&) -> bool {
    let v = face.variation;
    let s = v.glyphs;
    if !gvar_valid(s, v.count, face.count) || id < 0 || id >= face.count || count < 0 || count > 65536 { return false; }
    let a = gvar_offset(s, id);
    let b = gvar_offset(s, id + 1);
    if b > s.len || b < a { return false; }
    out.clear();
    out.resize(count + 4, Point { .. });
    if a == b { return true; }
    let glyph = s[a..b];
    if glyph.len < 4 { return false; }
    let flags = tt16(glyph, 0);
    let header_end = tt16(glyph, 2);
    if header_end < 4 || header_end > glyph.len { return false; }
    var shared: i64[>..<]        = [];
    var own:    i64[>..<]        = [];
    var delta:  PointDelta[>..<] = [];
    var data = header_end;
    if (flags & 32768) != 0 && !unpack_indices(glyph, data, out.len, shared) { return false; }
    var h = 4;
    var budget = 2000000;
    let width = v.count * 2;
    for tuple in flags & 4095 {
        if h + 4 > header_end { return false; }
        let end = data + tt16(glyph, h);
        if end > glyph.len { return false; }
        let key = tt16(glyph, h + 2);
        h += 4;
        let embedded = (key & 32768) != 0;
        let index = key & 4095;
        if !embedded && index >= tt16(s, 6) { return false; }
        let peak = if embedded { a + h } else { tt32(s, 8) + width * index };
        if embedded { h += width; }
        let start = h;
        if (key & 16384) != 0 { h += 2 * width; }
        if h > header_end { return false; }
        let factor = tuple_weight(s, peak, glyph[start..h], v.coords[..v.count]);
        if factor != 0 {
            let payload = glyph[data..end];
            var p = 0;
            let private_points = (key & 8192) != 0;
            if private_points && !unpack_indices(payload, p, out.len, own) { return false; }
            let indices = if private_points { own[..] } else { shared[..] };
            budget -= out.len + indices.len;
            if budget < 0 { return false; }
            delta.clear();
            delta.resize(out.len, PointDelta { .. });
            if !unpack_axis(payload, p, indices, delta, true) || !unpack_axis(payload, p, indices, delta, false) { return false; }
            if indices.len > 0 && !infer_contours(points, ends, base, delta) { return false; }
            for i in out.len {
                out[i].x += factor * delta[i].x;
                out[i].y += factor * delta[i].y;
            }
        }
        data = end;
    }
    true
}
fn variation_points(glyph: const u8[:]) -> i64 {
    if glyph.len == 0 { return 0; }
    if glyph.len < 10 { return -1; }
    let n = tt_signed(tt16(glyph, 0), 65536);
    if n == 0 { return 0; }
    if n > 0 {
        if 10 + 2 * n > glyph.len { return -1; }
        return tt16(glyph, 8 + 2 * n) + 1;
    }
    var p = 10;
    for i in 256 {
        if p + 6 > glyph.len { return -1; }
        let flags = tt16(glyph, p);
        p += if (flags & 1) == 0 { 6 } else { 8 };
        if (flags & 8) != 0 { p += 2; }
        if (flags & 64) != 0 { p += 4; }
        if (flags & 128) != 0 { p += 8; }
        if p > glyph.len { return -1; }
        if (flags & 32) == 0 { return i + 1; }
    }
    -1
}
fn phantom_advance(face: TrueTypeFace, id: i64) -> i64 {
    let count = variation_points(face.outlines[face.tt_location(id)..face.tt_location(id + 1)]);
    var delta: Point[>..<] = [];
    if !face.glyph_deltas(id, count, [], [], 0, delta) { return 0; }
    floor(delta[count + 1].x - delta[count].x + 0.5) as i64
}
