namespace kgpui;
import math;
import std;

// Local references only. Ambiguous IDs fail before publishing the raster.
fn svg_target(tags: const SvgTag[:], attrs: const SvgAttr[:], ref: const u8[:]) -> i64 {
    if ref.len < 2 || ref[0] != '#' { return -1; }
    var found = -1;
    for i in tags.len {
        if tags[i].attr(attrs, "id") != ref[1..] { continue; }
        if found >= 0 { return -1; }
        found = i;
    }
    found
}
fn clip_target(tags: const SvgTag[:], attrs: const SvgAttr[:], raw: const u8[:]) -> i64 {
    if raw.len < 7 || raw[..4] != "url(" || raw[raw.len - 1] != ')' { return -1; }
    var a = 4;
    var b = raw.len - 1;
    svg_space(raw, a);
    while b > a && (raw[b - 1] == 32 || raw[b - 1] == 9 || raw[b - 1] == 10 || raw[b - 1] == 13) { b--; }
    if b - a >= 2 && (raw[a] == 34 || raw[a] == 39) && raw[a] == raw[b - 1] { a++; b--; }
    if a >= b { return -1; }
    let id = svg_target(tags, attrs, raw[a..b]);
    if id < 0 || tags[id].name != "clipPath" { return -1; }
    id
}
fn clip_rule(tag: SvgTag, attrs: const SvgAttr[:], fallback: FillRule) -> FillRule, bool {
    let rule = tag.attr(attrs, "clip-rule");
    if rule == "evenodd" { return FillRule.EvenOdd, true; }
    if rule == "nonzero" { return FillRule.NonZero, true; }
    return fallback, rule.len == 0;
}
fn shape_scale(m: Affine) -> f32 {
    max(sqrt(m.a * m.a + m.b * m.b), sqrt(m.c * m.c + m.d * m.d))
}
// Find the unclipped geometry bounds in the target's own user space.
// The target transform is already part of the matrix at the call site.
fn object_box(tags: const SvgTag[:], attrs: const SvgAttr[:], target: i64, scale: f32) -> Rect, bool {
    var matrices: Affine[>..<] = [];
    var skip = target;
    var box = Rect { .. };
    var empty = true;
    var path = SvgPath { .. };
    for i in target..tags[target].end {
        let tag = tags[i];
        var m = Affine { .. };
        if tag.name == "defs" || tag.name == "clipPath" || tag.name == "linearGradient" || tag.name == "desc" || tag.name == "title" || tag.attr(attrs, "display") == "none" { skip = max(skip, tag.end); }
        if i < skip { matrices.push(m); continue; }
        if i != target {
            let op, ok = svg_transform(tag.attr(attrs, "transform"));
            if !ok { return box, false; }
            m = matrices[tag.parent - target].compose_matrix(op);
        }
        matrices.push(m);
        if tag.name == "g" || tag.name == "svg" { continue; }
        let factor = scale * shape_scale(m);
        if factor <= 0 || !is_finite(factor) || !path.shape_path(tag, attrs, 0.075 / factor) || !path.apply_transform(m) { return box, false; }
        let rect = path.bounds_of();
        if empty { box = rect; empty = false; }
        else {
            let x = min(box.x, rect.x);
            let y = min(box.y, rect.y);
            box = Rect { x, y, max(box.x + box.w, rect.x + rect.w) - x, max(box.y + box.h, rect.y + rect.h) - y };
        }
    }
    return box, true;
}

fn clip_shape(mask: StrokeMask&, tags: const SvgTag[:], attrs: const SvgAttr[:], index: i64, matrix: Affine, inherited: FillRule) -> bool {
    var tag = tags[index];
    if tag.attr(attrs, "display") == "none" || tag.attr(attrs, "visibility") == "hidden" { return true; }
    let op, ok = svg_transform(tag.attr(attrs, "transform"));
    let rule, valid = tag.clip_rule(attrs, inherited);
    if !ok || !valid || tag.attr(attrs, "style").len > 0 || tag.attr(attrs, "clip-path").len > 0 { return false; }
    var m = matrix.compose_matrix(op);
    var fill = rule;
    if tag.name == "use" {
        var link = tag.attr(attrs, "href");
        if link.len == 0 { link = tag.attr(attrs, "xlink:href"); }
        let id = svg_target(tags, attrs, link);
        let x, a = svg_scalar(tag.attr(attrs, "x"), 0);
        let y, b = svg_scalar(tag.attr(attrs, "y"), 0);
        if id < 0 || !a || !b { return false; }
        tag = tags[id];
        let tr, c = svg_transform(tag.attr(attrs, "transform"));
        let sub, d = tag.clip_rule(attrs, rule);
        if !c || !d || tag.attr(attrs, "clip-path").len > 0 || tag.attr(attrs, "style").len > 0 { return false; }
        if tag.attr(attrs, "display") == "none" || tag.attr(attrs, "visibility") == "hidden" { return true; }
        m = m.compose_matrix(Affine { e: x, f: y, .. }).compose_matrix(tr);
        fill = sub;
    }
    let scale = shape_scale(m);
    var path = SvgPath { .. };
    if !is_finite(scale) || scale <= 0 || !path.shape_path(tag, attrs, 0.075 / scale) || !path.apply_transform(m) { return false; }
    // fill_svg ORs sample bits, giving the union of sibling silhouettes.
    mask.fill_svg(path, fill)
}

fn clip_samples(parent: u32, shape: u32) -> u32 { parent & shape }
fn push_clip(mask: StrokeMask&, tags: const SvgTag[:], attrs: const SvgAttr[:], target: i64, matrix: Affine, clips: u32[>..<]&) -> bool {
    let size = mask.bits.len;
    let start = clips.len;
    if size <= 0 || start > 16777216 - size { return false; }
    clips.resize(start + size, 0);
    var seen: i64[>..<] = [];
    var ref = tags[target].attr(attrs, "clip-path");
    var base = matrix;
    loop {
        let id = clip_target(tags, attrs, ref);
        if id < 0 { return false; }
        for other in seen { if other == id { return false; } }
        seen.push(id);
        let tag = tags[id];
        let units = tag.attr(attrs, "clipPathUnits");
        let op, ok = svg_transform(tag.attr(attrs, "transform"));
        let rule, valid = tag.clip_rule(attrs, FillRule.NonZero);
        if !ok || !valid || tag.attr(attrs, "style").len > 0 { return false; }
        if units == "objectBoundingBox" {
            if seen.len > 1 { return false; }
            let box, good = object_box(tags, attrs, target, shape_scale(base));
            if !good { return false; }
            if box.w <= 0 || box.h <= 0 { return true; }
            base = base.compose_matrix(Affine { box.w, 0, 0, box.h, box.x, box.y });
        }
        else if units.len > 0 && units != "userSpaceOnUse" { return false; }
        base = base.compose_matrix(op);
        for i in size { mask.bits[i] = 0; }
        for j in id + 1..tag.end {
            let child = tags[j];
            if child.parent != id || child.name == "title" || child.name == "desc" { continue; }
            if !mask.clip_shape(tags, attrs, j, base, rule) { return false; }
        }
        for i in size {
            let parent = if seen.len > 1 { clips[start + i] } else if start > 0 { clips[start - size + i] } else { 65535 as u32 };
            clips[start + i] = clip_samples(parent, mask.bits[i]);
        }
        ref = tag.attr(attrs, "clip-path");
        if ref.len == 0 || ref == "none" { break; }
    }
    true
}
