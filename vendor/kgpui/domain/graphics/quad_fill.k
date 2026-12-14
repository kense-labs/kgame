namespace kgpui;
import math;
import std;

// Colors have straight alpha. The default is fully transparent.
struct Rgba { ink: Color, alpha: f32 }
fn rgba(ink: Color, alpha: f32 = 1) -> Rgba { Rgba { ink, alpha } }
enum BackgroundKind { Solid, Linear, Slash, Checker }
struct QuadBackground {
    kind:  BackgroundKind, first: Rgba, last: Rgba,
    angle: f32, start: f32, end: f32 = 1, oklab: bool,
    width: f32, gap: f32,
}
fn solid_background(ink: Color, alpha: f32 = 1) -> QuadBackground {
    QuadBackground { first: rgba(ink, alpha), .. }
}
fn linear_gradient(angle: f32, first: Rgba, last: Rgba, start: f32 = 0, end: f32 = 1, oklab: bool = false) -> QuadBackground {
    QuadBackground { BackgroundKind.Linear, first, last, angle, start, end, oklab, .. }
}
fn pattern_slash(color: Rgba, width: f32, gap: f32) -> QuadBackground {
    QuadBackground { kind: BackgroundKind.Slash, first: color, width: width, gap: gap, .. }
}
fn checkerboard(color: Rgba, size: f32) -> QuadBackground {
    QuadBackground { kind: BackgroundKind.Checker, first: color, width: size, .. }
}
struct QuadColor { r: f32, g: f32, b: f32, a: f32 }
struct QuadBrush {
    kind:      BackgroundKind, first: QuadColor, last: QuadColor,
    direction: Point, offset: f32, oklab: bool, width: f32, gap: f32,
}
fn quad_color(c: Rgba, opacity: f32) -> QuadColor {
    QuadColor { (c.ink.r as f32) / 255, (c.ink.g as f32) / 255, (c.ink.b as f32) / 255, c.alpha * opacity }
}
// GPUI uses a 2.2 transfer exponent for Oklab gradients.
fn quad_lab(c: QuadColor) -> QuadColor {
    let r = pow(c.r, 2.2 as f32);
    let g = pow(c.g, 2.2 as f32);
    let b = pow(c.b, 2.2 as f32);
    let l = cbrt(r * 0.41222147 + g * 0.53633254 + b * 0.05144599);
    let m = cbrt(r * 0.21190350 + g * 0.68069955 + b * 0.10739696);
    let s = cbrt(r * 0.08830246 + g * 0.28171884 + b * 0.62997870);
    QuadColor { l * 0.21045426 + m * 0.79361779 - s * 0.00407205,
        l * 1.97799850 - m * 2.42859221 + s * 0.45059371,
        l * 0.02590404 + m * 0.78277177 - s * 0.80867577, c.a }
}
fn quad_channel(value: f32) -> f32 { pow(clamp(value, 0.0, 1.0), 0.45454545 as f32) }
fn quad_rgb(c: QuadColor) -> QuadColor {
    let x = c.r + c.g * 0.39633778 + c.b * 0.21580376;
    let y = c.r - c.g * 0.10556135 - c.b * 0.06385417;
    let z = c.r - c.g * 0.08948418 - c.b * 1.29148555;
    let l = x * x * x;
    let m = y * y * y;
    let s = z * z * z;
    QuadColor { quad_channel(l * 4.07674166 - m * 3.30771159 + s * 0.23096993),
        quad_channel(m * 2.60975740 - l * 1.26843800 - s * 0.34131940),
        quad_channel(s * 1.70761470 - l * 0.00419609 - m * 0.70341861), c.a }
}
fn prepare_quad_brush(bg: QuadBackground, box: Rect, scale: f32, opacity: f32) -> QuadBrush, bool {
    var brush = QuadBrush { kind: bg.kind, first: quad_color(bg.first, opacity), last: quad_color(bg.last, opacity), .. };
    for a in [bg.first.alpha, bg.last.alpha] { if !(a >= 0 && a <= 1) { return brush, false; } }
    if bg.kind == BackgroundKind.Linear {
        for v in [bg.angle, bg.start, bg.end] { if !is_finite(v) || abs(v) > 1000000 { return brush, false; } }
        brush.oklab = bg.oklab;
        if bg.oklab { brush.first = quad_lab(brush.first); brush.last = quad_lab(brush.last); }
        let angle = (bg.angle - floor(bg.angle / 360) * 360 - 90) * 0.01745329252;
        let extent = max(box.w, box.h);
        if min(box.w, box.h) <= 0 { return brush, true; }
        let x = cos(angle) * (box.w / extent);
        let y = sin(angle) * (box.h / extent);
        let length = sqrt(x * x + y * y) * (if abs(x) > abs(y) { box.w } else { box.h });
        let span = bg.end - bg.start;
        let factor: f32 = if abs(span) < 1e-25 { 1e25 } else { 1 / span };
        brush.direction = Point { x / length * factor, y / length * factor };
        brush.offset = (0.5 - bg.start) * factor;
    } else if bg.kind != BackgroundKind.Solid {
        if !(bg.width > 0 && bg.width <= 1000000 && bg.gap >= 0 && bg.gap <= 1000000) { return brush, false; }
        brush.width = bg.width * scale;
        brush.gap = bg.gap * scale;
        if bg.kind == BackgroundKind.Slash {
            // Reproduce GPUI's packed pattern parameter, including the
            // single-precision rounding before the two lengths are read.
            if brush.width >= 257 || brush.gap >= 257 { return brush, false; }
            let encoded = floor(brush.width * 255) * 65535 + floor(brush.gap * 255);
            brush.width = (encoded / 65535) / 255;
            brush.gap = (((encoded as i64) % 65535) as f32) / 255;
        }
        if brush.width < 0.0001 { return brush, false; }
    }
    return brush, true;
}
// The 4x4 ordered dither follows screen coordinates across clipped draws.
fn quad_dither(x: i64, y: i64) -> f32 {
    let z = x ^ y;
    let level = ((z & 1) << 3) | ((y & 1) << 2) | (z & 2) | ((y & 2) >> 1);
    (level - 7.5) / 2040
}
fn quad_fill(b: QuadBrush, box: Rect, x: f32, y: f32) -> QuadColor {
    var c = b.first;
    if b.kind == BackgroundKind.Linear {
        let t = clamp((x - box.w / 2) * b.direction.x + (y - box.h / 2) * b.direction.y + b.offset, 0.0, 1.0);
        c.r += (b.last.r - c.r) * t;
        c.g += (b.last.g - c.g) * t;
        c.b += (b.last.b - c.b) * t;
        c.a += (b.last.a - c.a) * t;
        if b.oklab { c = quad_rgb(c); }
        let d = quad_dither(floor(box.x + x) as i64, floor(box.y + y) as i64);
        c.r += d;
        c.g += d;
        c.b += d;
        c.a = clamp(c.a + d * 1.5, 0.0, 1.0);
    } else if b.kind == BackgroundKind.Checker {
        if (((floor(x / b.width) as i64) + (floor(y / b.width) as i64)) & 1) == 0 { c.a = 0; }
    } else if b.kind == BackgroundKind.Slash {
        let period = b.width + b.gap;
        let phase = x + y - floor((x + y) / period) * period;
        c.a *= clamp(0.5 + (b.width / 2 - min(phase, period - phase)) * 0.70710678, 0.0, 1.0);
    }
    c
}
