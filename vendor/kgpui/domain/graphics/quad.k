namespace kgpui;
import math;
import std;

struct BorderWidths { top: f32, right: f32, bottom: f32, left: f32 }
fn uniform_border(width: f32) -> BorderWidths { BorderWidths { width, width, width, width } }
enum BorderStyle { Solid, Dashed }
struct PaintQuad {
    bounds: Rect, corners: CornerRadii, background: QuadBackground,
    widths: BorderWidths, border: Rgba, style: BorderStyle,
}
struct QuadPlan {
    bounds: Rect, pixels: Rect, brush: QuadBrush, border: QuadColor, dashed: bool, rounded: bool,
    radii:  f32[4], widths: f32[4], speed: f32[4], arc: f32[4], prefix: f32[8], perimeter: f32,
}
fn quad_snap(v: f32) -> f32 {
    let n = ceil(abs(v) - 0.5);
    if v < 0 { -n } else { n }
}
fn quad_bounds(r: Rect, scale: f32) -> Rect {
    let x = quad_snap(r.x * scale);
    let y = quad_snap(r.y * scale);
    Rect { x, y, max(0.0, quad_snap((r.x + r.w) * scale) - x), max(0.0, quad_snap((r.y + r.h) * scale) - y) }
}
// Each straight edge and its following arc share one clockwise coordinate.
// Measure distance in periods so wider strokes get longer dashes.
fn dash_path(p: QuadPlan&) {
    for i in 4 {
        let next = (i + 1) % 4;
        let a = p.speed[i];
        let b = p.speed[next];
        let speed = if min(a, b) == 0 { max(a, b) } else { min(a, b) };
        p.arc[next] = speed;
        let span = if i % 2 == 0 { p.bounds.w } else { p.bounds.h };
        p.prefix[i * 2] = p.perimeter;
        p.perimeter += (span - p.radii[i] - p.radii[next]) * a;
        p.prefix[i * 2 + 1] = p.perimeter;
        p.perimeter += p.radii[next] * 1.570796327 * speed;
    }
}
fn quad_plan(q: PaintQuad, mask: Rect, scale: f32 = 1, opacity: f32 = 1) -> QuadPlan, bool {
    var p = QuadPlan { .. };
    let r = q.bounds;
    for v in [mask.x, mask.y, mask.w, mask.h, r.x, r.y, r.w, r.h] {
        if !is_finite(v) || abs(v) > 1000000 { return p, false; }
    }
    if !(scale > 0 && scale <= 8 && opacity >= 0 && opacity <= 1 && q.border.alpha >= 0 && q.border.alpha <= 1) { return p, false; }
    p.bounds = quad_bounds(r, scale);
    let brush, valid = prepare_quad_brush(q.background, p.bounds, scale, opacity);
    if !valid { return p, false; }
    p.brush = brush;
    p.border = quad_color(q.border, opacity);
    p.dashed = q.style == BorderStyle.Dashed;
    let radii = [q.corners.top_left, q.corners.top_right, q.corners.bottom_right, q.corners.bottom_left];
    let widths = [q.widths.top, q.widths.right, q.widths.bottom, q.widths.left];
    var stroke = false;
    for i in 4 {
        if !(radii[i] >= 0 && radii[i] <= 1000000 && widths[i] >= 0 && widths[i] <= 1000000) { return p, false; }
        p.radii[i] = min(radii[i] * scale, min(p.bounds.w, p.bounds.h) / 2);
        if p.radii[i] > 0 { p.rounded = true; }
        if widths[i] > 0 {
            p.widths[i] = max(1.0, quad_snap(widths[i] * scale));
            p.speed[i] = (1.0 / 3.0) / p.widths[i];
            stroke = true;
        }
    }
    if !stroke && !p.rounded { p.border.a = 0; }
    if (!stroke || p.border.a == 0) && brush.first.a == 0 && (brush.kind != BackgroundKind.Linear || brush.last.a == 0) { return p, true; }
    if p.dashed && p.rounded { p.dash_path(); }
    p.pixels = intersection(p.bounds, quad_bounds(mask, scale));
    if p.pixels.w <= 0 || p.pixels.h <= 0 { p.pixels = Rect { .. }; return p, true; }
    return p, true;
}
fn dash_coverage(p: QuadPlan, x: f32, y: f32, a: f32, b: f32, corner: i64) -> f32 {
    var t:     f32 = 0;
    var speed: f32 = 0;
    var span = p.perimeter;
    let horizontal = a < b;
    if !p.rounded {
        let width = if horizontal { max(p.widths[0], p.widths[2]) } else { max(p.widths[1], p.widths[3]) };
        if width == 0 { return 0; }
        speed = (1.0 / 3.0) / width;
        t = (if horizontal { x } else { y }) * speed;
        span = (if horizontal { p.bounds.w } else { p.bounds.h }) * speed - 0.666666667;
    } else if a >= 0 && b >= 0 {
        speed = p.arc[corner];
        let angle = atan2(b, a);
        let distance = angle * p.radii[corner] * speed;
        t = if corner % 2 == 0 { p.prefix[(corner * 2 + 7) % 8] + distance } else { p.prefix[corner * 2] - distance };
    } else if horizontal {
        let top = y < p.bounds.h / 2;
        speed = p.speed[if top { 0 } else { 2 }];
        t = if top { (x - p.radii[0]) * speed } else { p.prefix[5] - (x - p.radii[3]) * speed };
    } else {
        let left = x < p.bounds.w / 2;
        speed = p.speed[if left { 3 } else { 1 }];
        t = if left { p.prefix[7] - (y - p.radii[0]) * speed } else { p.prefix[2] + (y - p.radii[1]) * speed };
    }
    if span < 1 && (p.rounded || span <= 0.666666667) { return 1; }
    let period = span / max(1.0, floor(span));
    let phase = t + period / 2 - 0.333333333;
    let distance = abs(phase - floor(phase / period) * period - period / 2) - 0.333333333;
    if speed == 0 { return if distance < 0 { 1 } else { 0 }; }
    clamp(0.5 - distance / speed, 0.0, 1.0)
}
fn quad_over(base: QuadColor, top: QuadColor, coverage: f32) -> QuadColor {
    let a = top.a * coverage;
    let b = base.a * (1 - a);
    if a + b <= 0 { return QuadColor { .. }; }
    QuadColor { (top.r * a + base.r * b) / (a + b), (top.g * a + base.g * b) / (a + b),
        (top.b * a + base.b * b) / (a + b), a + b }
}
// Coordinates are device pixel centers relative to the full snapped quad.
// The inner arc is elliptical when adjacent edges have unequal widths.
fn quad_sample(p: QuadPlan, x: f32, y: f32) -> QuadColor {
    if x < 0 || y < 0 || x >= p.bounds.w || y >= p.bounds.h { return QuadColor { .. }; }
    var c = p.brush.quad_fill(p.bounds, x, y);
    if !p.rounded && p.border.a == 0 { return c; }
    let left = x < p.bounds.w / 2;
    let top = y < p.bounds.h / 2;
    let corner = if left { if top { 0 } else { 3 } } else { if top { 1 } else { 2 } };
    let r = p.radii[corner];
    let u = if left { -x } else { x - p.bounds.w };
    let v = if top { -y } else { y - p.bounds.h };
    let a = u + r;
    let b = v + r;
    let outer = if min(a, b) > 0 { sqrt(a * a + b * b) - r } else { max(u, v) };
    if outer >= 0.5 { return QuadColor { .. }; }
    if p.border.a > 0 {
        let w = p.widths[if left { 3 } else { 1 }];
        let h = p.widths[if top { 0 } else { 2 }];
        let dx: f32 = if w == 0 { -0.5 } else { w };
        let dy: f32 = if h == 0 { -0.5 } else { h };
        var inner = -max(u + dx, v + dy);
        if min(a, b) > 0 {
            if inner < 0 { inner = -1; }
            else if dx == dy { inner = -outer - dx; }
            else {
                let nx = a / (r - dx);
                let ny = b / (r - dy);
                inner = (1 - sqrt(nx * nx + ny * ny)) * (2 * r - dx - dy) / 2;
            }
        }
        if inner < 0.5 {
            var weight = clamp(0.5 - inner, 0.0, 1.0);
            if p.dashed { weight *= p.dash_coverage(x, y, a, b, corner); }
            c = quad_over(c, p.border, weight);
        }
    }
    c.a *= min(1.0, 0.5 - outer);
    c
}
