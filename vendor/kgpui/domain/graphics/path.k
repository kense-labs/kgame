namespace kgpui;
import math;
import std;

// One subpath in local pixel coordinates, relative to its destination center.
root struct PathBuilder { vertices: Point[>..<] }
struct Cubic { a: Point, b: Point, c: Point, d: Point, depth: i64 }
fn finite_point(p: Point) -> bool { is_finite(p.x) && is_finite(p.y) }
fn move_to(path: PathBuilder&, p: Point) -> bool {
    if !finite_point(p) { return false; }
    path.vertices.clear();
    path.vertices.push(p);
    true
}
fn line_to(path: PathBuilder&, p: Point) -> bool {
    if path.vertices.len == 0 || !finite_point(p) { return false; }
    path.vertices.push(p);
    true
}
fn midpoint(a: Point, b: Point) -> Point { Point { a.x * 0.5 + b.x * 0.5, a.y * 0.5 + b.y * 0.5 } }
fn near_segment(p: Point, a: Point, b: Point, tolerance: f32) -> bool {
    let dx = (b.x as f64) - a.x;
    let dy = (b.y as f64) - a.y;
    let x = (p.x as f64) - a.x;
    let y = (p.y as f64) - a.y;
    let len = dx * dx + dy * dy;
    let t = if len == 0 { 0.0 } else { clamp((x * dx + y * dy) / len, 0.0, 1.0) };
    let u = x - t * dx;
    let v = y - t * dy;
    u * u + v * v <= (tolerance as f64) * tolerance
}
// A Bezier is inside its control polygon. Require both control points
// inside the chord's tolerance capsule, including when the endpoints coincide.
fn cubic_to(path: PathBuilder&, b: Point, c: Point, d: Point, tolerance: f32 = 0.25) -> bool {
    let start = path.vertices.len;
    if start == 0 || tolerance <= 0 || !is_finite(tolerance) || !finite_point(b) || !finite_point(c) || !finite_point(d) { return false; }
    var stack = [Cubic { .. }; 17];
    stack[0] = Cubic { path.vertices[start - 1], b, c, d, 0 };
    var count = 1;
    while count > 0 {
        count--;
        let q = stack[count];
        if near_segment(q.b, q.a, q.d, tolerance) && near_segment(q.c, q.a, q.d, tolerance) {
            path.vertices.push(q.d);
            continue;
        }
        if q.depth == 16 {
            while path.vertices.len > start { let removed = path.vertices.pop(); }
            return false;
        }
        let ab = midpoint(q.a, q.b);
        let bc = midpoint(q.b, q.c);
        let cd = midpoint(q.c, q.d);
        let left = midpoint(ab, bc);
        let right = midpoint(bc, cd);
        let center = midpoint(left, right);
        stack[count] = Cubic { center, right, cd, q.d, q.depth + 1 };
        stack[count + 1] = Cubic { q.a, ab, left, center, q.depth + 1 };
        count += 2;
    }
    true
}
fn quadratic_to(path: PathBuilder&, control: Point, end: Point, tolerance: f32 = 0.25) -> bool {
    if path.vertices.len == 0 { return false; }
    let a = path.vertices[path.vertices.len - 1];
    let b = Point { a.x / 3.0 + control.x * (2.0 / 3.0), a.y / 3.0 + control.y * (2.0 / 3.0) };
    let c = Point { end.x / 3.0 + control.x * (2.0 / 3.0), end.y / 3.0 + control.y * (2.0 / 3.0) };
    path.cubic_to(b, c, end, tolerance)
}
fn close_path(path: PathBuilder&) -> bool {
    if path.vertices.len < 2 { return false; }
    let first = path.vertices[0];
    let last = path.vertices[path.vertices.len - 1];
    if first.x != last.x || first.y != last.y { path.vertices.push(first); }
    true
}

// Rasterize small static strokes at device pixel resolution. A bit per
// sample keeps overlapping segments from accumulating opacity at joins.
root struct StrokeMask { width: i64, height: i64, bits: u32[>..<], rgba: u8[>..<] }
fn reset(m: StrokeMask&, width: i64, height: i64) -> bool {
    if width <= 0 || height <= 0 || width > 4096 || height > 4096 { return false; }
    m.width = width;
    m.height = height;
    m.bits.clear();
    m.bits.resize(width * height, 0);
    m.rgba.clear();
    true
}
fn stroke_mask(m: StrokeMask&, points: const Point[:], width: f32) -> bool {
    if !is_finite(width) || width <= 0 || points.len < 2 || m.bits.len == 0 { return false; }
    for p in points { if !finite_point(p) { return false; } }
    let radius: f32 = width / 2;
    for i in 1..points.len {
        let a = points[i - 1];
        let b = points[i];
        let x0 = clamp(min(a.x, b.x) - radius, 0.0, m.width) as! i64;
        let y0 = clamp(min(a.y, b.y) - radius, 0.0, m.height) as! i64;
        let x1 = clamp(max(a.x, b.x) + radius + 1, 0.0, m.width) as! i64;
        let y1 = clamp(max(a.y, b.y) + radius + 1, 0.0, m.height) as! i64;
        for y in y0..y1 {
            for x in x0..x1 {
                let slot = y * m.width + x;
                if m.bits[slot] == 65535 { continue; }
                var bits = m.bits[slot];
                for sample in 16 {
                    let p = Point { x + (sample % 4 + 0.5) * 0.25, y + (sample / 4 + 0.5) * 0.25 };
                    if near_segment(p, a, b, radius) { bits |= (1 as u32) << sample; }
                }
                m.bits[slot] = bits;
            }
        }
    }
    true
}
fn tint(m: StrokeMask&, ink: Color) {
    m.rgba.clear();
    for bits in m.bits {
        var count = 0;
        var value = bits;
        while value > 0 { count++; value = value & (value - 1); }
        m.rgba.push(ink.r);
        m.rgba.push(ink.g);
        m.rgba.push(ink.b);
        m.rgba.push(((count * 255 + 8) / 16) as u8);
    }
}
