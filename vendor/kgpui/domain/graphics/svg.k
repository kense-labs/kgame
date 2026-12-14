namespace kgpui;
import std;
import math;

// SVG path data in local device coordinates. Subpaths share the vertex
// buffer but are never connected across a move command.
root struct SvgPath { points: Point[>..<], starts: i64[>..<] }
fn svg_space(s: const u8[:], i: i64&) {
    while i < s.len && (s[i] == 32 || s[i] == 9 || s[i] == 10 || s[i] == 13) { i++; }
}
fn digit_at(s: const u8[:], i: i64) -> bool { i < s.len && s[i] >= '0' && s[i] <= '9' }
fn svg_number(s: const u8[:], i: i64&, flag: bool) -> f32, bool {
    if i >= s.len { return 0, false; }
    if flag {
        if s[i] != '0' && s[i] != '1' { return 0, false; }
        let v = s[i] - '0';
        i++;
        return v, true;
    }
    let start = i;
    if s[i] == '+' || s[i] == '-' { i++; }
    let digits = i;
    while digit_at(s, i) { i++; }
    let whole = i - digits;
    if i < s.len && s[i] == '.' {
        i++;
        let before = i;
        while digit_at(s, i) { i++; }
        if whole == 0 && i == before { return 0, false; }
    } else if whole == 0 { return 0, false; }
    if i < s.len && (s[i] == 'e' || s[i] == 'E') {
        i++;
        if i < s.len && (s[i] == '+' || s[i] == '-') { i++; }
        if !digit_at(s, i) { return 0, false; }
        while digit_at(s, i) { i++; }
    }
    var token = [0 as u8; 64];
    if i - start > token.len { return 0, false; }
    for j in i - start { token[j] = s[start + j]; }
    let value, ok = parse_flt(token[..i - start]);
    if !ok || !is_finite(value) || abs(value) > 10000000 { return 0, false; }
    return value as f32, true;
}

// Convert the endpoint form to an ellipse in its rotated coordinate frame.
// Increase small radii to span the endpoints, then bound chord error by
// the maximum radius times the corresponding unit circle sagitta.
fn arc_to(path: PathBuilder&, end: Point, rx: f64, ry: f64, angle: f64, large: bool, sweep: bool, tolerance: f64) -> bool {
    if path.vertices.len == 0 || rx < 0 || ry < 0 || tolerance <= 0 { return false; }
    let start = path.vertices[path.vertices.len - 1];
    if start.x == end.x && start.y == end.y { return true; }
    if rx == 0 || ry == 0 { return path.line_to(end); }
    let phi = angle * PI / 180;
    let c = cos(phi);
    let s = sin(phi);
    let dx = ((start.x as f64) - end.x) * 0.5;
    let dy = ((start.y as f64) - end.y) * 0.5;
    let u = (c * dx + s * dy) / rx;
    let v = (c * dy - s * dx) / ry;
    let norm = sqrt(u * u + v * v);
    if !is_finite(norm) || norm <= 0 { return false; }
    let k = max(1.0, norm);
    let a = rx * k;
    let b = ry * k;
    let x = u / k;
    let y = v / k;
    let h = sqrt(max(0.0, 1 / (x * x + y * y) - 1)) * (if large == sweep { -1.0 } else { 1.0 });
    let cx = h * y;
    let cy = -h * x;
    let theta = atan2(y - cy, x - cx);
    var delta = atan2(-y - cy, -x - cx) - theta;
    if sweep && delta < 0 { delta += 2 * PI; }
    if !sweep && delta > 0 { delta -= 2 * PI; }
    let step = 2 * acos(clamp(1 - tolerance / max(a, b), 0.0, 1.0));
    if !is_finite(step) || step <= 0 || !is_finite(delta) || abs(delta) > step * 65536 { return false; }
    let count = max(1, ceil(abs(delta) / step) as i64);
    for i in 1..count {
        let t = theta + delta * i / count;
        let px = a * (cx + cos(t));
        let py = b * (cy + sin(t));
        let point = Point { (end.x + dx + c * px - s * py) as f32, (end.y + dy + s * px + c * py) as f32 };
        if !path.line_to(point) { return false; }
    }
    path.line_to(end)
}

fn add_contour(out: SvgPath&, path: PathBuilder&) {
    if path.vertices.len < 2 { return; }
    out.starts.push(out.points.len);
    out.points.append(path.vertices);
}
fn read_svg(out: SvgPath&, s: const u8[:], scale: f32, origin: Point, tolerance: f32) -> bool {
    if scale <= 0 || !is_finite(scale) || tolerance <= 0 || !is_finite(tolerance) || !finite_point(origin) { return false; }
    var i = 0;
    var path = PathBuilder { .. };
    var pos = origin;
    var control = origin;
    var cmd:  u8 = 0;
    var prev: u8 = 0;
    var relative = false;
    while i < s.len {
        svg_space(s, i);
        if i == s.len { break; }
        let ch = s[i];
        let letter = (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z');
        if letter {
            relative = ch >= 'a';
            cmd = if relative { ch - 32 } else { ch };
            i++;
        }
        if cmd == 0 || (path.vertices.len == 0 && cmd != 'M') { return false; }
        if cmd == 'Z' {
            if path.vertices.len > 1 && !path.close_path() { return false; }
            pos = path.vertices[0];
            cmd = 0;
            prev = 0;
            continue;
        }
        let arity = if cmd == 'H' || cmd == 'V' { 1 } else if cmd == 'M' || cmd == 'L' || cmd == 'T' { 2 }
            else if cmd == 'Q' || cmd == 'S' { 4 } else if cmd == 'C' { 6 } else if cmd == 'A' { 7 } else { 0 };
        if arity == 0 { return false; }
        var values = [0 as f32; 7];
        for j in arity {
            svg_space(s, i);
            if (j > 0 || !letter) && i < s.len && s[i] == ',' { i++; svg_space(s, i); }
            let value, ok = svg_number(s, i, cmd == 'A' && (j == 3 || j == 4));
            if !ok { return false; }
            values[j] = value;
        }
        let base = if relative { pos } else { origin };
        let first = Point { base.x + scale * values[0], base.y + scale * values[1] };
        let reflected = Point { 2 * pos.x - control.x, 2 * pos.y - control.y };
        var end = first;
        if cmd == 'H' { end.y = pos.y; }
        if cmd == 'V' { end = Point { pos.x, base.y + scale * values[0] }; }
        if arity > 2 { end = Point { base.x + scale * values[arity - 2], base.y + scale * values[arity - 1] }; }
        if cmd == 'M' {
            out.add_contour(path);
            if !path.move_to(end) { return false; }
        } else if cmd == 'Q' || cmd == 'T' {
            control = if cmd == 'Q' { first } else if prev == 'Q' || prev == 'T' { reflected } else { pos };
            if !path.quadratic_to(control, end, tolerance) { return false; }
        } else if cmd == 'C' || cmd == 'S' {
            let b = if cmd == 'C' { first } else if prev == 'C' || prev == 'S' { reflected } else { pos };
            control = Point { base.x + scale * values[arity - 4], base.y + scale * values[arity - 3] };
            if !path.cubic_to(b, control, end, tolerance) { return false; }
        } else if cmd == 'A' {
            if !path.arc_to(end, values[0] * scale, values[1] * scale, values[2], values[3] != 0, values[4] != 0, tolerance) { return false; }
        } else if !path.line_to(end) { return false; }
        pos = end;
        prev = cmd;
        if cmd == 'M' { cmd = 'L'; }
    }
    out.add_contour(path);
    out.starts.len > 0
}
fn svg_path(out: SvgPath&, data: const u8[:], scale: f32 = 1, origin: Point = Point { .. }, tolerance: f32 = 0.0625) -> bool {
    out.starts.clear();
    out.points.clear();
    if out.read_svg(data, scale, origin, tolerance) { return true; }
    out.starts.clear();
    out.points.clear();
    false
}
fn stroke_svg(mask: StrokeMask&, path: SvgPath&, width: f32) -> bool {
    for i in path.starts.len {
        let end = if i + 1 < path.starts.len { path.starts[i + 1] } else { path.points.len };
        if !mask.stroke_mask(path.points[path.starts[i]..end], width) { return false; }
    }
    path.starts.len > 0
}

enum FillRule { NonZero, EvenOdd }
struct SvgEdge { first: i64, last: i64, a: Point, b: Point, winding: i64 }
struct Crossing { x: i64, winding: i64 }
// Sample centers have device coordinates (i+0.5)/4. Use half-open ranges
// in both directions, so a shared vertex crosses a scanline only once.
fn sample_index(x: f64, limit: i64) -> i64 {
    ceil(clamp(4 * x - 0.5, 0.0, 4 * limit)) as i64
}
// Half-open coverage in one of the four sample rows in a pixel.
fn sample_span(left: i64, right: i64, row: i64) -> u32 {
    let one: u32 = 1;
    return ((one << right) - (one << left)) << (row * 4);
}
fn fill_svg(m: StrokeMask&, path: SvgPath&, rule: FillRule = FillRule.NonZero) -> bool {
    if path.starts.len == 0 || m.bits.len == 0 { return false; }
    var edges: SvgEdge[>..<] = [];
    for loop_id in path.starts.len {
        let first = path.starts[loop_id];
        let end = if loop_id + 1 < path.starts.len { path.starts[loop_id + 1] } else { path.points.len };
        if first < 0 || first >= end || end > path.points.len { return false; }
        var a = path.points[end - 1];
        for i in first..end {
            let b = path.points[i];
            if !finite_point(a) || !finite_point(b) { return false; }
            let top = sample_index(min(a.y, b.y), m.height);
            let bottom = sample_index(max(a.y, b.y), m.height);
            if top < bottom {
                if a.y < b.y { edges.push(SvgEdge { top, bottom, a, b, 1 }); }
                else { edges.push(SvgEdge { top, bottom, b, a, -1 }); }
            }
            a = b;
        }
    }
    sort(edges) { a, b => a.first < b.first };
    var active: SvgEdge[>..<]  = [];
    var events: Crossing[>..<] = [];
    var next = 0;
    var y = 0;
    while next < edges.len || active.len > 0 {
        if active.len == 0 { y = edges[next].first; }
        while next < edges.len && edges[next].first == y { active.push(edges[next]); next++; }
        events.clear();
        var count = 0;
        let line = (y + 0.5) / 4;
        for i in active.len {
            let e = active[i];
            // Divide once, after combining the two weights. Dividing each
            // weight first can move an exact hit across a sample center.
            let num = (e.b.y - line) * e.a.x + (line - e.a.y) * e.b.x;
            let x = sample_index(num / ((e.b.y as f64) - e.a.y), m.width);
            events.push(Crossing { x, e.winding });
            if y + 1 < e.last { active[count] = e; count++; }
        }
        while active.len > count { let removed = active.pop(); }
        sort(events) { a, b => a.x < b.x };
        var winding = 0;
        var start = 0;
        for event in events {
            let inside = match rule { NonZero => winding != 0, EvenOdd => (winding & 1) != 0 };
            if inside && start < event.x {
                let first = start / 4;
                let last = (event.x - 1) / 4;
                let base = (y / 4) * m.width;
                let row = y % 4;
                if first == last {
                    m.bits[base + first] |= sample_span(start % 4, event.x - first * 4, row);
                } else {
                    m.bits[base + first] |= sample_span(start % 4, 4, row);
                    let full = sample_span(0, 4, row);
                    for x in first + 1..last { m.bits[base + x] |= full; }
                    m.bits[base + last] |= sample_span(0, event.x - last * 4, row);
                }
            }
            winding += event.winding;
            start = event.x;
        }
        y++;
    }
    true
}

// SVG matrix(a b c d e f) convention. Validate all vertices before
// changing any, including when composing a rotation with a large scale.
struct Affine { a: f32 = 1, b: f32, c: f32, d: f32 = 1, e: f32, f: f32 }
fn map_point(t: Affine, p: Point) -> Point {
    Point { t.a * p.x + t.c * p.y + t.e, t.b * p.x + t.d * p.y + t.f }
}
fn apply_transform(path: SvgPath&, t: Affine) -> bool {
    for v in [t.a, t.b, t.c, t.d, t.e, t.f] { if !is_finite(v) { return false; } }
    for p in path.points { if !finite_point(t.map_point(p)) { return false; } }
    for i in path.points.len { path.points[i] = t.map_point(path.points[i]); }
    true
}
