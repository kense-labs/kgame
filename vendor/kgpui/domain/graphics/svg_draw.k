namespace kgpui;
import std;
import math;

struct SvgStyle {
    matrix: Affine   = Affine { .. }, ink: Color, fill: SvgBrush = SvgBrush { .. }, stroke: SvgBrush = SvgBrush { alpha: 0, .. },
    rule:   FillRule = FillRule.NonZero, width: f32 = 1, fill_alpha: f32 = 1, stroke_alpha: f32 = 1, ink_alpha: f32 = 1,
}
fn presentation(s: SvgStyle&, tag: SvgTag, attrs: const SvgAttr[:], gradients: const SvgGradient[:]) -> bool {
    let op, transformed = svg_transform(tag.attr(attrs, "transform"));
    if !transformed { return false; }
    s.matrix = s.matrix.compose_matrix(op);
    let color = tag.attr(attrs, "color");
    if color.len > 0 {
        let ink, ok = svg_rgba(color, rgba(s.ink, s.ink_alpha));
        if !ok { return false; }
        s.ink = ink.ink; s.ink_alpha = ink.alpha;
    }
    let fill, fill_ok = svg_brush(tag.attr(attrs, "fill"), s.fill, s.ink, gradients, s.ink_alpha);
    let stroke, stroke_ok = svg_brush(tag.attr(attrs, "stroke"), s.stroke, s.ink, gradients, s.ink_alpha);
    let fa, fok = svg_scalar(tag.attr(attrs, "fill-opacity"), s.fill_alpha, true);
    let sa, sok = svg_scalar(tag.attr(attrs, "stroke-opacity"), s.stroke_alpha, true);
    let width, wok = svg_scalar(tag.attr(attrs, "stroke-width"), s.width);
    if !fill_ok || !stroke_ok || !fok || !sok || !wok || width < 0 { return false; }
    s.fill = fill;
    s.stroke = stroke;
    s.fill_alpha = clamp(fa, 0.0, 1.0);
    s.stroke_alpha = clamp(sa, 0.0, 1.0);
    s.width = width;
    let rule = tag.attr(attrs, "fill-rule");
    if rule == "evenodd" { s.rule = FillRule.EvenOdd; }
    else if rule == "nonzero" { s.rule = FillRule.NonZero; }
    else if rule.len > 0 { return false; }
    true
}

fn shape_path(path: SvgPath&, tag: SvgTag, attrs: const SvgAttr[:], tolerance: f32) -> bool {
    let name = tag.name;
    let origin = Point { .. };
    if name == "path" { return path.svg_path(tag.attr(attrs, "d"), 1, origin, tolerance); }
    if name == "polygon" || name == "polyline" {
        let text = str("M", tag.attr(attrs, "points"), if name == "polygon" { "Z" } else { "" });
        return path.svg_path(text, 1, origin, tolerance);
    }
    if name == "line" {
        let x1, a = svg_scalar(tag.attr(attrs, "x1"), 0);
        let x2, b = svg_scalar(tag.attr(attrs, "x2"), 0);
        let y1, c = svg_scalar(tag.attr(attrs, "y1"), 0);
        let y2, d = svg_scalar(tag.attr(attrs, "y2"), 0);
        if !a || !b || !c || !d { return false; }
        let text = str("M", x1, " ", y1, "L", x2, " ", y2);
        return path.svg_path(text, 1, origin, tolerance);
    }
    if name == "ellipse" || name == "circle" {
        let x, a = svg_scalar(tag.attr(attrs, "cx"), 0);
        let y, b = svg_scalar(tag.attr(attrs, "cy"), 0);
        let rx, c = svg_scalar(tag.attr(attrs, if name == "circle" { "r" } else { "rx" }), 0);
        let ry, d = svg_scalar(tag.attr(attrs, if name == "circle" { "r" } else { "ry" }), 0);
        if !a || !b || !c || !d || rx <= 0 || ry <= 0 { return false; }
        let arc = str("A", rx, " ", ry, " 0 1 0 ");
        let text = str("M", x - rx, " ", y, arc, x + rx, " ", y, arc, x - rx, " ", y, "Z");
        return path.svg_path(text, 1, origin, tolerance);
    }
    if name != "rect" { return false; }
    let x, a = svg_scalar(tag.attr(attrs, "x"), 0);
    let y, b = svg_scalar(tag.attr(attrs, "y"), 0);
    let w, c = svg_scalar(tag.attr(attrs, "width"), 0);
    let h, d = svg_scalar(tag.attr(attrs, "height"), 0);
    let rw, e = svg_scalar(tag.attr(attrs, "rx"), -1);
    let rh, f = svg_scalar(tag.attr(attrs, "ry"), -1);
    if !a || !b || !c || !d || !e || !f || w <= 0 || h <= 0 { return false; }
    let rx = min(w / 2, if rw < 0 { max(0.0, rh) } else { rw });
    let ry = min(h / 2, if rh < 0 { max(0.0, rw) } else { rh });
    let arc = str("A", rx, " ", ry, " 0 0 1 ");
    let text = str("M", x + rx, " ", y, "H", x + w - rx, arc, x + w, " ", y + ry, "V", y + h - ry, arc, x + w - rx, " ", y + h,
          "H", x + rx, arc, x, " ", y + h - ry, "V", y + ry, arc, x + rx, " ", y, "Z");
    path.svg_path(text, 1, origin, tolerance)
}
fn bounds_of(path: SvgPath&) -> Rect {
    var a = path.points[0];
    var b = a;
    for p in path.points {
        a.x = min(a.x, p.x);
        a.y = min(a.y, p.y);
        b.x = max(b.x, p.x);
        b.y = max(b.y, p.y);
    }
    Rect { a.x, a.y, b.x - a.x, b.y - a.y }
}
fn paint_shape(path: SvgPath&, mask: StrokeMask&, dst: u8[:], s: SvgStyle, tag: SvgTag, attrs: const SvgAttr[:],
    gradients: const SvgGradient[:], stops: const SvgStop[:], clips: const u32[:]) -> bool {
    let m = s.matrix;
    let sx = sqrt(m.a * m.a + m.b * m.b);
    let sy = sqrt(m.c * m.c + m.d * m.d);
    let scale = max(sx, sy);
    if !is_finite(scale) || scale == 0 { return false; }
    if !path.shape_path(tag, attrs, 0.075 / scale) { return false; }
    let box = path.bounds_of();
    if !path.apply_transform(m) { return false; }
    if s.fill.alpha > 0 && s.fill_alpha > 0 {
        for i in mask.bits.len { mask.bits[i] = 0; }
        if !mask.fill_svg(path, s.rule) || !mask.composite_mask(dst, s.fill, s.fill_alpha, m, box, gradients, stops, clips) { return false; }
    }
    if s.stroke.alpha > 0 && s.stroke_alpha > 0 && s.width > 0 {
        if abs(sx - sy) > scale * 0.0001 || abs(m.a * m.c + m.b * m.d) > scale * scale * 0.0001 { return false; }
        for i in mask.bits.len { mask.bits[i] = 0; }
        if !mask.stroke_svg(path, s.width * scale) || !mask.composite_mask(dst, s.stroke, s.stroke_alpha, m, box, gradients, stops, clips) { return false; }
    }
    true
}
struct OpacityLayer { end: i64, alpha: f32 }
fn draw_document(xml: const u8[:], width: i64, height: i64, current: Color, layers: u8[>..<]&) -> bool {
    var tags:  SvgTag[>..<]  = [];
    var attrs: SvgAttr[>..<] = [];
    if !svg_tokens(xml, tags, attrs) { return false; }
    let root = tags[0];
    var v = [0 as f32; 4];
    let spec = root.attr(attrs, "viewBox");
    if spec.len > 0 {
        if numbers(spec, v) != 4 { return false; }
    } else {
        let w, a = svg_scalar(root.attr(attrs, "width"), width);
        let h, b = svg_scalar(root.attr(attrs, "height"), height);
        if !a || !b { return false; }
        v[2] = w; v[3] = h;
    }
    let view = Rect { v[0], v[1], v[2], v[3] };
    if view.w <= 0 || view.h <= 0 { return false; }
    let ratio = root.attr(attrs, "preserveAspectRatio");
    let sx = width / view.w;
    let sy = height / view.h;
    let scale = min(sx, sy);
    var matrix = Affine { scale, 0, 0, scale, (width - view.w * scale) / 2 - view.x * scale, (height - view.h * scale) / 2 - view.y * scale };
    if ratio == "none" { matrix = Affine { sx, 0, 0, sy, -view.x * sx, -view.y * sy }; }
    else if ratio.len != 0 && ratio != "xMidYMid" && ratio != "xMidYMid meet" { return false; }
    var gradients: SvgGradient[>..<] = [];
    var stops:     SvgStop[>..<]     = [];
    if !collect_gradients(tags, attrs, current, view, gradients, stops) { return false; }
    var styles: SvgStyle[>..<]     = [];
    var stack:  OpacityLayer[>..<] = [];
    var mask = StrokeMask { .. };
    if !mask.reset(width, height) { return false; }
    var path = SvgPath { .. };
    let size = width * height * 4;
    layers.resize(size, 0);
    var clips: u32[>..<] = [];
    var ends:  i64[>..<] = [];
    var skip = 0;
    for i in tags.len {
        let tag = tags[i];
        var style = if i == 0 { SvgStyle { matrix: matrix, ink: current, .. } } else { styles[tag.parent] };
        let name = tag.name;
        if name == "clipPath" || name == "defs" || name == "title" || name == "desc" || name == "linearGradient" || tag.attr(attrs, "display") == "none" {
            skip = max(skip, tag.end);
        }
        if i >= skip {
            for j in tag.start..tag.start + tag.count {
                let key = attrs[j].key;
                if key == "style" || key == "mask" || key == "filter" || key == "stroke-dasharray" { return false; }
            }
            if !style.presentation(tag, attrs, gradients) { return false; }
            let clip = tag.attr(attrs, "clip-path");
            if clip.len > 0 && clip != "none" {
                if !mask.push_clip(tags, attrs, i, style.matrix, clips) { return false; }
                ends.push(tag.end);
            }
            let opacity, ok = svg_scalar(tag.attr(attrs, "opacity"), 1, true);
            if !ok { return false; }
            if opacity < 1 {
                if layers.len > 67108864 - size { return false; }
                stack.push(OpacityLayer { tag.end, max(0.0, opacity) });
                layers.resize(layers.len + size, 0);
            }
            if name != "svg" && name != "g" {
                if !path.paint_shape(mask, layers[layers.len - size..], style, tag, attrs, gradients, stops, clips) { return false; }
            }
        }
        styles.push(style);
        while ends.len > 0 && ends[ends.len - 1] == i + 1 {
            let end = ends.pop();
            clips.resize(clips.len - mask.bits.len, 0);
        }
        while stack.len > 0 && stack[stack.len - 1].end == i + 1 {
            let layer = stack.pop();
            let src = layers.len - size;
            for pixel in width * height {
                let k = src + 4 * pixel;
                if layers[k + 3] == 0 { continue; }
                let color = Color { layers[k], layers[k + 1], layers[k + 2] };
                let coverage = layer.alpha * layers[k + 3] / 255;
                composite(layers, k - size, SvgBrush { ink: color, .. }, coverage);
            }
            layers.resize(src, 0);
        }
    }
    true
}
// Publish only a complete image. Errors leave the caller's previous raster intact.
fn raster_svg(rgba: u8[>..<]&, xml: const u8[:], width: i64, height: i64, current: Color = Color { .. }) -> bool {
    var layers: u8[>..<] = [];
    if !draw_document(xml, width, height, current, layers) { return false; }
    rgba.clear();
    rgba.append(layers);
    true
}
