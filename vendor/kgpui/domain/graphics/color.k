namespace kgpui;
import math;
import std;

struct Hsla { h: f32, s: f32, l: f32, a: f32 }
fn color_unit(x: f32) -> f32 { if is_finite(x) { clamp(x, 0.0, 1.0) } else { 0.0 } }
fn hsla(h: f32, s: f32, l: f32, a: f32 = 1) -> Hsla { Hsla { color_unit(h), color_unit(s), color_unit(l), color_unit(a) } }
fn black() -> Hsla { hsla(0, 0, 0) }
fn white() -> Hsla { hsla(0, 0, 1) }
fn transparent_black() -> Hsla { hsla(0, 0, 0, 0) }
fn transparent_white() -> Hsla { hsla(0, 0, 1, 0) }
fn opaque_grey(lightness: f32, opacity: f32) -> Hsla { hsla(0, 0, lightness, opacity) }
fn red() -> Hsla { hsla(0, 1, 0.5) }
fn green() -> Hsla { hsla(1.0 / 3, 1, 0.25) }
fn blue() -> Hsla { hsla(2.0 / 3, 1, 0.5) }
fn yellow() -> Hsla { hsla(1.0 / 6, 1, 0.5) }
fn rgb(hex: i64) -> Rgba {
    rgba(Color { ((hex >> 16) & 255) as u8, ((hex >> 8) & 255) as u8, (hex & 255) as u8 })
}
fn rgba(hex: i64) -> Rgba { rgba(rgb(hex >> 8).ink, ((hex & 255) as f32) / 255) }
fn packed(c: Rgba) -> i64 {
    let v: i64 = c.ink.r;
    ((v * 256 + c.ink.g) * 256 + c.ink.b) * 256 + ((color_unit(c.alpha) * 255) as! i64)
}
fn hex_space(c: u8) -> bool { c == 32 || (c >= 9 && c <= 13) }
fn parse_rgba(text: const u8[:]) -> Rgba, bool {
    var start = 0;
    var end = text.len;
    while start < end && hex_space(text[start]) { start++; }
    while end > start && hex_space(text[end - 1]) { end--; }
    let count = end - start - 1;
    if (count != 3 && count != 4 && count != 6 && count != 8) || text[start] != 35 { return Rgba { .. }, false; }
    var code = 0;
    for i in count {
        let v = text[start + 1 + i];
        var n = 0;
        if v >= 48 && v <= 57 { n = v - 48; }
        else if v >= 65 && v <= 70 { n = v - 55; }
        else if v >= 97 && v <= 102 { n = v - 87; }
        else { return Rgba { .. }, false; }
        if count <= 4 { code = code * 256 + n * 17; } else { code = code * 16 + n; }
    }
    if count == 3 || count == 6 { code = code * 256 + 255; }
    return rgba(code), true;
}
fn color_byte(x: f32) -> u8 { round(color_unit(x) * 255) as u8 }
fn write_hex(c: Rgba, out: u8[>..]&) {
    let digits = "0123456789abcdef";
    out.push(35);
    for v in [c.ink.r, c.ink.g, c.ink.b, color_byte(c.alpha)] {
        out.push(digits[v / 16]);
        out.push(digits[v % 16]);
    }
}
fn to_hsla(c: QuadColor) -> Hsla {
    let hi = max(c.r, max(c.g, c.b));
    let lo = min(c.r, min(c.g, c.b));
    let l = (hi + lo) / 2;
    let diff = hi - lo;
    if diff == 0 { return hsla(0, 0, l, c.a); }
    let s = if l < 0.5 { diff / (2 * l) } else { diff / (2 - 2 * l) };
    var h: f32 = 0;
    if hi == c.r { h = (c.g - c.b) / diff; if h < 0 { h += 6; } }
    else if hi == c.g { h = 2 + (c.b - c.r) / diff; }
    else { h = 4 + (c.r - c.g) / diff; }
    hsla(h / 6, s, l, c.a)
}
fn to_hsla(c: Rgba) -> Hsla { quad_color(c, 1).to_hsla() }
fn color_channels(c: Hsla) -> QuadColor {
    let h = color_unit(c.h) * 6;
    let l = color_unit(c.l);
    let chroma = (1 - abs(2 * l - 1)) * color_unit(c.s);
    let x = chroma * (1 - abs(h - 2 * floor(h / 2) - 1));
    let m = l - chroma / 2;
    let a = color_unit(c.a);
    if h < 1 { return QuadColor { m + chroma, m + x, m, a }; }
    if h < 2 { return QuadColor { m + x, m + chroma, m, a }; }
    if h < 3 { return QuadColor { m, m + chroma, m + x, a }; }
    if h < 4 { return QuadColor { m, m + x, m + chroma, a }; }
    if h < 5 { return QuadColor { m + x, m, m + chroma, a }; }
    QuadColor { m + chroma, m, m + x, a }
}
fn to_rgb(c: QuadColor) -> Rgba { rgba(Color { color_byte(c.r), color_byte(c.g), color_byte(c.b) }, color_unit(c.a)) }
fn to_rgb(c: Hsla) -> Rgba { c.color_channels().to_rgb() }
fn with_alpha(c: Rgba, a: f32) -> Rgba { rgba(c.ink, color_unit(a)) }
fn with_alpha(c: Hsla, a: f32) -> Hsla { Hsla { c.h, c.s, c.l, color_unit(a) } }
fn opacity(c: Rgba, factor: f32) -> Rgba { c.with_alpha(c.alpha * color_unit(factor)) }
fn opacity(c: Hsla, factor: f32) -> Hsla { c.with_alpha(c.a * color_unit(factor)) }
fn fade_out(c: Hsla&, factor: f32) { c.a *= 1 - color_unit(factor); }
fn grayscale(c: Hsla) -> Hsla { Hsla { c.h, 0, c.l, c.a } }
fn is_transparent(c: Hsla) -> bool { c.a == 0 }
fn is_opaque(c: Hsla) -> bool { c.a == 1 }
fn is_transparent(c: Rgba) -> bool { c.alpha == 0 }
fn is_opaque(c: Rgba) -> bool { c.alpha == 1 }
// GPUI's color tint retains the base alpha for partial overlays.
fn blend(a: QuadColor, b: QuadColor) -> QuadColor {
    if b.a >= 1 { return b; }
    if b.a <= 0 { return a; }
    let t = 1 - b.a;
    QuadColor { a.r * t + b.r * b.a, a.g * t + b.g * b.a, a.b * t + b.b * b.a, a.a }
}
fn blend(a: Rgba, b: Rgba) -> Rgba { quad_color(a, 1).blend(quad_color(b, 1)).to_rgb() }
fn blend(a: Hsla, b: Hsla) -> Hsla {
    if b.a >= 1 { return b; }
    if b.a <= 0 { return a; }
    a.color_channels().blend(b.color_channels()).to_hsla()
}
fn opacity(bg: QuadBackground, factor: f32) -> QuadBackground {
    var out = bg;
    out.first = bg.first.opacity(factor);
    out.last = bg.last.opacity(factor);
    out
}
fn is_transparent(bg: QuadBackground) -> bool { bg.first.is_transparent() && (bg.kind != BackgroundKind.Linear || bg.last.is_transparent()) }
fn solid_background(c: Hsla) -> QuadBackground { solid_background(c.to_rgb()) }
fn solid_background(c: Rgba) -> QuadBackground { solid_background(c.ink, c.alpha) }
fn interpolate(a: QuadColor, b: QuadColor, t: f32) -> QuadColor {
    QuadColor { a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t }
}
fn interpolate(a: Rgba, b: Rgba, t: f32) -> Rgba {
    quad_color(a, 1).interpolate(quad_color(b, 1), t).to_rgb()
}
fn interpolate(a: Hsla, b: Hsla, t: f32) -> Hsla {
    let delta = b.h - a.h;
    let h = a.h + (delta - floor(delta + 0.5)) * t;
    Hsla { h - floor(h), a.s + (b.s - a.s) * t, a.l + (b.l - a.l) * t, a.a + (b.a - a.a) * t }
}
// Convert premultiplied RGBA bytes to straight BGRA, in place.
fn swap_rgba_pa_to_bgra(data: u8[:]) -> bool {
    if data.len % 4 != 0 { return false; }
    for i in data.len / 4 {
        let at = 4 * i;
        let red = data[at];
        data[at] = data[at + 2];
        data[at + 2] = red;
        let alpha = (data[at + 3] as f32) / 255;
        if alpha > 0 {
            for channel in 3 { data[at + channel] = min(255.0, data[at + channel] / alpha) as! u8; }
        }
    }
    true
}
