namespace kgpui;
import std;
import math;

struct SvgBrush { ink: Color, alpha: f32 = 1, gradient: i64 = -1 }
struct SvgStop { offset: f32, brush: SvgBrush }
struct SvgGradient { id: const u8[:], units: bool, a: Point, b: Point, matrix: Affine, start: i64, end: i64 }
fn functional_color(s: const u8[:]) -> Rgba, bool {
    if s.len < 5 || s[s.len - 1] != 41 { return Rgba { .. }, false; }
    let hsl = s[..3] == "hsl";
    if !hsl && s[..3] != "rgb" { return Rgba { .. }, false; }
    var at = 3;
    if s[at] == 97 { at++; }
    if s[at] != 40 { return Rgba { .. }, false; }
    at++;
    svg_space(s, at);
    var channels = [1 as f32; 4];
    var commas = false;
    var percent = false;
    for i in 4 {
        let number, ok = svg_number(s, at, false);
        if !ok { return Rgba { .. }, false; }
        let unit = at < s.len && s[at] == 37;
        if unit { at++; }
        if i == 3 { channels[i] = color_unit(if unit { number / 100 } else { number }); }
        else if hsl && i == 0 {
            if unit { return Rgba { .. }, false; }
            var turns = number / 360;
            if at + 3 < s.len && s[at..at + 3] == "deg" { at += 3; }
            else if at + 3 < s.len && s[at..at + 3] == "rad" { turns = number / (2 * PI); at += 3; }
            else if at + 4 < s.len && s[at..at + 4] == "turn" { turns = number; at += 4; }
            else if at + 4 < s.len && s[at..at + 4] == "grad" { turns = number / 400; at += 4; }
            channels[i] = turns - floor(turns);
        } else {
            if hsl && !unit { return Rgba { .. }, false; }
            if i == 0 { percent = unit; }
            if !hsl && commas && unit != percent { return Rgba { .. }, false; }
            channels[i] = color_unit(if unit { number / 100 } else { number / 255 });
        }
        let before = at;
        svg_space(s, at);
        if i >= 2 && at == s.len - 1 { break; }
        if at >= s.len - 1 || i == 3 { return Rgba { .. }, false; }
        if i == 0 { commas = s[at] == 44; }
        if commas {
            if s[at] != 44 { return Rgba { .. }, false; }
            at++;
        } else if i == 2 {
            if s[at] != 47 { return Rgba { .. }, false; }
            at++;
        } else if before == at { return Rgba { .. }, false; }
        svg_space(s, at);
    }
    if hsl { return hsla(channels[0], channels[1], channels[2], channels[3]).to_rgb(), true; }
    return QuadColor { channels[0], channels[1], channels[2], channels[3] }.to_rgb(), true;
}
fn svg_rgba(s: const u8[:], current: Rgba) -> Rgba, bool {
    if s == "currentColor" { return current, true; }
    if s == "transparent" { return Rgba { .. }, true; }
    if s == "black" { return rgb(0), true; }
    if s == "white" { return rgb(0xffffff), true; }
    if s == "red" { return rgb(0xff0000), true; }
    if s == "blue" { return rgb(0x0000ff), true; }
    if s == "green" { return rgb(0x008000), true; }
    if s == "gold" { return rgb(0xffd700), true; }
    if s.len > 0 && s[0] == 35 { return parse_rgba(s); }
    functional_color(s)
}
fn svg_color(s: const u8[:], current: Color) -> Color, bool {
    let color, ok = svg_rgba(s, rgba(current));
    if !ok { return current, false; }
    return color.ink, true;
}
fn svg_brush(s: const u8[:], base: SvgBrush, current: Color, gradients: const SvgGradient[:], current_alpha: f32 = 1) -> SvgBrush, bool {
    if s.len == 0 || s == "inherit" { return base, true; }
    if s == "none" || s == "transparent" { return SvgBrush { alpha: 0, .. }, true; }
    if s.len > 6 && s[..5] == "url(#" && s[s.len - 1] == ')' {
        for i in gradients.len {
            if gradients[i].id == s[5..s.len - 1] { return SvgBrush { gradient: i, .. }, true; }
        }
        return base, false;
    }
    let color, ok = svg_rgba(s, rgba(current, current_alpha));
    return SvgBrush { ink: color.ink, alpha: color.alpha, .. }, ok;
}
fn collect_gradients(tags: const SvgTag[:], attrs: const SvgAttr[:], current: Color, view: Rect,
    gradients: SvgGradient[>..<]&, stops: SvgStop[>..<]&) -> bool {
    for i in tags.len {
        let tag = tags[i];
        if tag.name != "linearGradient" { continue; }
        let id = tag.attr(attrs, "id");
        if id.len == 0 { return false; }
        for g in gradients { if g.id == id { return false; } }
        let units = tag.attr(attrs, "gradientUnits");
        let user = units == "userSpaceOnUse";
        if !user && units.len != 0 && units != "objectBoundingBox" { return false; }
        let transform, valid = svg_transform(tag.attr(attrs, "gradientTransform"));
        if !valid { return false; }
        let keys = ["x1", "y1", "x2", "y2"];
        var coords = [0 as f32; 4];
        for j in 4 {
            let raw = tag.attr(attrs, keys[j]);
            let v, ok = svg_scalar(raw, if j == 2 { 1 } else { 0 }, true);
            if !ok { return false; }
            coords[j] = v;
            if user && (raw.len == 0 || raw[raw.len - 1] == '%') {
                coords[j] = if j % 2 == 0 { view.x + v * view.w } else { view.y + v * view.h };
            }
        }
        let start = stops.len;
        var last: f32 = 0;
        for j in i + 1..tag.end {
            let child = tags[j];
            if child.name != "stop" || child.parent != i { return false; }
            let color = child.attr(attrs, "stop-color");
            let stop, ok = svg_rgba(if color.len == 0 { "black" } else { color }, rgba(current));
            let pos, has_pos = svg_scalar(child.attr(attrs, "offset"), 0, true);
            let alpha, has_alpha = svg_scalar(child.attr(attrs, "stop-opacity"), 1, true);
            if !ok || !has_pos || !has_alpha { return false; }
            last = clamp(pos, last, 1.0);
            stops.push(SvgStop { last, SvgBrush { ink: stop.ink, alpha: stop.alpha * clamp(alpha, 0.0, 1.0), .. } });
        }
        if start == stops.len { return false; }
        gradients.push(SvgGradient { id, user, Point { coords[0], coords[1] }, Point { coords[2], coords[3] }, transform, start, stops.len });
    }
    true
}
// Compute the projected gradient coordinate directly in device space.
// Inverse mapping keeps diagonal gradients correct for non-square bounds.
struct Projection { x: f64, y: f64, offset: f64 }
fn projection(g: SvgGradient, matrix: Affine, box: Rect) -> Projection, bool {
    var m = matrix;
    if !g.units { m = m.compose_matrix(Affine { box.w, 0, 0, box.h, box.x, box.y }); }
    m = m.compose_matrix(g.matrix);
    let det = (m.a as f64) * m.d - (m.b as f64) * m.c;
    let dx = (g.b.x as f64) - g.a.x;
    let dy = (g.b.y as f64) - g.a.y;
    let len = dx * dx + dy * dy;
    if len == 0 { return Projection { 0, 0, 1 }, true; }
    if det == 0 || !is_finite(det) { return Projection { .. }, false; }
    let x = (dx * m.d - dy * m.b) / (det * len);
    let y = (dy * m.a - dx * m.c) / (det * len);
    let offset = -(dx * g.a.x + dy * g.a.y) / len - x * m.e - y * m.f;
    return Projection { x, y, offset }, is_finite(offset);
}
fn svg_channel(v: f64) -> u8 { round(clamp(v, 0.0, 255.0)) as u8 }
fn color_at(stops: const SvgStop[:], t: f64) -> SvgBrush {
    if t < stops[0].offset { return stops[0].brush; }
    for i in 1..stops.len {
        if t >= stops[i].offset { continue; }
        let a = stops[i - 1];
        let b = stops[i];
        let u = (t - a.offset) / (b.offset - a.offset);
        let v = 1 - u;
        let first = a.brush.ink;
        let last = b.brush.ink;
        let ink = Color { svg_channel(first.r * v + last.r * u), svg_channel(first.g * v + last.g * u), svg_channel(first.b * v + last.b * u) };
        return SvgBrush { ink: ink, alpha: (a.brush.alpha * v + b.brush.alpha * u) as f32, .. };
    }
    stops[stops.len - 1].brush
}
// Store straight RGBA for both hosts. Weight the destination by its alpha
// before mixing, including when the base image is transparent.
fn composite(dst: u8[:], i: i64, brush: SvgBrush, coverage: f64) {
    let alpha = coverage * brush.alpha;
    if alpha <= 0 { return; }
    let remaining = (1 - alpha) * dst[i + 3] / 255;
    let out = alpha + remaining;
    let c = brush.ink;
    dst[i] = svg_channel((alpha * c.r + remaining * dst[i]) / out);
    dst[i + 1] = svg_channel((alpha * c.g + remaining * dst[i + 1]) / out);
    dst[i + 2] = svg_channel((alpha * c.b + remaining * dst[i + 2]) / out);
    dst[i + 3] = svg_channel(255 * out);
}
fn composite_mask(mask: StrokeMask&, rgba: u8[:], brush: SvgBrush, opacity: f32, matrix: Affine, box: Rect, gradients: const SvgGradient[:], stops: const SvgStop[:], clips: const u32[:]) -> bool {
    var proj = Projection { .. };
    var start = 0;
    var end = 0;
    if brush.gradient >= 0 {
        let g = gradients[brush.gradient];
        let p, ok = g.projection(matrix, box);
        if !ok { return false; }
        proj = p;
        start = g.start;
        end = g.end;
    }
    for i in mask.bits.len {
        let bits = if clips.len == 0 { mask.bits[i] } else { clip_samples(clips[clips.len - mask.bits.len + i], mask.bits[i]) };
        if bits == 0 { continue; }
        var color = brush;
        if brush.gradient >= 0 {
            let t = proj.x * (i % mask.width + 0.5) + proj.y * (i / mask.width + 0.5) + proj.offset;
            color = color_at(stops[start..end], t);
        }
        composite(rgba, i * 4, color, popcount(bits) * opacity / 16.0);
    }
    true
}
