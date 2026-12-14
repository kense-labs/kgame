namespace kgpui;
import math;
import std;

// Logical units. Radii are clockwise from the top left. Blur is the
// standard deviation in logical pixels, independent of device scale.
struct CornerRadii { top_left: f32, top_right: f32, bottom_right: f32, bottom_left: f32 }
struct BoxShadow { offset: Point, blur_radius: f32, spread_radius: f32, ink: Color, opacity: f32 = 1, inset: bool }
struct ShadowCorner { radius: f32, power: f32, peak: f32 }
struct ShadowField {
    center: Point, half: Point, short_edge: f32, inverse: f32, corners: ShadowCorner[4],
}
struct ShadowPlan {
    pixels: Rect, shape: ShadowField, element: ShadowField, ink: Color, opacity: f32, inset: bool,
}
fn uniform_corners(radius: f32) -> CornerRadii { CornerRadii { radius, radius, radius, radius } }
fn shadow_cover(r: Rect, scale: f32) -> Rect {
    let x = floor(r.x * scale);
    let y = floor(r.y * scale);
    if r.w <= 0 || r.h <= 0 { return Rect { x, y, 0, 0 }; }
    Rect { x, y, ceil((r.x + r.w) * scale) - x, ceil((r.y + r.h) * scale) - y }
}
// Seventh-degree approximation from Raph Levien's blurred rounded
// rectangles. The early saturation avoids overflow far outside the blur.
fn shadow_erf(value: f32) -> f32 {
    let x = clamp(value, -10.0, 10.0) * 1.1283791670955126;
    let q = x * x;
    let p = x * (1 + q * (0.24295 + q * (0.03395 + q * 0.0104)));
    p / sqrt(1 + p * p)
}
fn shadow_field(r: Rect, radii: CornerRadii, scale: f32, shrink: f32, sigma: f32) -> ShadowField {
    var f = ShadowField { .. };
    f.short_edge = min(r.w, r.h);
    if f.short_edge <= 0 { return f; }
    f.half = Point { r.w / 2, r.h / 2 };
    f.center = Point { r.x + f.half.x, r.y + f.half.y };
    let s: f32 = max(sigma * 1.41421356, 0.000001);
    if sigma > 0 {
        f.inverse = 1 / s;
        let x = f.half.x / s;
        let y = f.half.y / s;
        let adjust = 0.625 * s * (exp(-x * x) - exp(-y * y));
        f.half.x += min(0.0, adjust);
        f.half.y -= max(0.0, adjust);
    }
    let values = [radii.top_left, radii.top_right, radii.bottom_right, radii.bottom_left];
    let limit = f.short_edge / 2;
    for i in 4 {
        let radius = max(0.0, values[i] - shrink) * scale;
        if sigma == 0 {
            f.corners[i] = ShadowCorner { radius, 2, 1 };
        } else {
            let a = min(limit, sqrt(radius * radius + 1.3225 * s * s));
            let b = min(limit, sqrt(radius * radius + 4 * s * s));
            let amplitude = shadow_erf((max(f.half.x, f.half.y) - radius / 4) / s);
            f.corners[i] = ShadowCorner { b, 2 * b / a, amplitude / 2 };
        }
    }
    f
}
fn shadow_coverage(f: ShadowField, x: f32, y: f32) -> f32 {
    if f.short_edge <= 0 { return 0; }
    let dx = x - f.center.x;
    let dy = y - f.center.y;
    let index = if dy < 0 { if dx < 0 { 0 } else { 1 } } else { if dx < 0 { 3 } else { 2 } };
    let corner = f.corners[index];
    let a = abs(dx) - f.half.x + corner.radius;
    let b = abs(dy) - f.half.y + corner.radius;
    var d = max(a, b);
    if min(a, b) > 0 {
        if corner.power == 2 { d = sqrt(a * a + b * b); }
        else { d = pow(pow(a, corner.power) + pow(b, corner.power), 1 / corner.power); }
    }
    d -= corner.radius;
    if f.inverse == 0 { return clamp(0.5 - d, 0.0, 1.0); }
    if d * f.inverse > 5 { return 0; }
    let integral = shadow_erf((f.short_edge + d) * f.inverse) - shadow_erf(d * f.inverse);
    clamp(corner.peak * integral, 0.0, 1.0)
}
fn valid_shadow(layer: BoxShadow) -> bool {
    for v in [layer.offset.x, layer.offset.y, layer.spread_radius] {
        if !is_finite(v) || abs(v) > 1000000 { return false; }
    }
    layer.blur_radius >= 0 && layer.blur_radius <= 1000000 && layer.opacity >= 0 && layer.opacity <= 1
}
fn shadow_plan(mask: Rect, box: Rect, radii: CornerRadii, layer: BoxShadow, scale: f32, opacity: f32) -> ShadowPlan, bool {
    var plan = ShadowPlan { .. };
    for v in [mask.x, mask.y, mask.w, mask.h, box.x, box.y, box.w, box.h] {
        if !is_finite(v) || abs(v) > 1000000 { return plan, false; }
    }
    for v in [radii.top_left, radii.top_right, radii.bottom_right, radii.bottom_left] {
        if !(v >= 0 && v <= 1000000) { return plan, false; }
    }
    if !(scale > 0 && scale <= 8 && opacity >= 0 && opacity <= 1 && layer.valid_shadow()) { return plan, false; }
    plan.opacity = opacity * layer.opacity;
    plan.ink = layer.ink;
    plan.inset = layer.inset;
    if box.w <= 0 || box.h <= 0 || mask.w <= 0 || mask.h <= 0 || plan.opacity == 0 { return plan, true; }
    let spread = if layer.inset { -layer.spread_radius } else { layer.spread_radius };
    let shape = shadow_cover(Rect { box.x + layer.offset.x - spread, box.y + layer.offset.y - spread,
        box.w + 2 * spread, box.h + 2 * spread }, scale);
    let sigma = layer.blur_radius * scale;
    let margin = ceil(3 * sigma);
    var bounds = Rect { shape.x - margin, shape.y - margin, shape.w + 2 * margin, shape.h + 2 * margin };
    if layer.inset {
        bounds = shadow_cover(box, scale);
        plan.element = shadow_field(bounds, radii, scale, 0, 0);
    } else if shape.w <= 0 || shape.h <= 0 { return plan, true; }
    plan.pixels = intersection(bounds, shadow_cover(mask, scale));
    if plan.pixels.w <= 0 || plan.pixels.h <= 0 { plan.pixels = Rect { .. }; return plan, true; }
    if plan.pixels.w > 8192 || plan.pixels.h > 8192 || plan.pixels.w * plan.pixels.h > 4194304 { return plan, false; }
    plan.shape = shadow_field(shape, radii, scale, if layer.inset { layer.spread_radius } else { 0 }, sigma);
    return plan, true;
}
fn shadow_alpha(p: ShadowPlan, x: f32, y: f32) -> f32 {
    let amount = p.shape.shadow_coverage(x, y);
    if p.inset { return p.opacity * (1 - amount) * p.element.shadow_coverage(x, y); }
    p.opacity * amount
}
