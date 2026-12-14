namespace kgpui;
import std;
import math;

// Physical edges keep their meaning under row-reverse and wrap-reverse.
// A ratio of 1 is 100%. Auto differs from a definite zero on every axis.
enum Length { Auto, Px { value: f32 }, Ratio { value: f32 } }
fn px(v: f32) -> Length { Length.Px { v } }
fn percent(v: f32) -> Length { Length.Ratio { v } }
fn automatic(v: Length) -> bool { match v { Auto => true, _ => false } }
fn resolve(v: Length, span: f32) -> f32 {
    match v { Auto => 0.0, Px p => p.value, Ratio p => p.value * span }
}
struct Insets {
    left: Length = Length.Auto, right: Length = Length.Auto, top: Length = Length.Auto, bottom: Length = Length.Auto,
}
struct Margin {
    left: Length = Length.Px { 0 }, right: Length = Length.Px { 0 }, top: Length = Length.Px { 0 }, bottom: Length = Length.Px { 0 },
}
enum Position { Relative, Absolute { width: Length, height: Length } }
fn absolute(width: Length = Length.Auto, height: Length = Length.Auto) -> Position { Position.Absolute { width, height } }
fn positioned(style: Style) -> bool { match style.position { Absolute => true, _ => false } }
fn valid_edges(s: Style) -> bool {
    let m = s.margin;
    let o = s.offsets;
    for v in [m.left, m.right, m.top, m.bottom, o.left, o.right, o.top, o.bottom] {
        if !is_finite(v.resolve(1)) { return false; }
    }
    match s.position {
        Absolute a => { for v in [a.width, a.height] { if !is_finite(v.resolve(1)) || v.resolve(1) < 0 { return false; } } },
        _ => {},
    }
    true
}
struct Sides { left: f32, right: f32, top: f32, bottom: f32 }
fn margins(m: Margin, width: f32) -> Sides {
    Sides { m.left.resolve(width), m.right.resolve(width), m.top.resolve(width), m.bottom.resolve(width) }
}
fn sum_axis(m: Sides, horizontal: bool) -> f32 {
    if horizontal { m.left + m.right } else { m.top + m.bottom }
}
fn leading(m: Sides, horizontal: bool) -> f32 { if horizontal { m.left } else { m.top } }
fn auto_start(m: Margin, horizontal: bool) -> bool { if horizontal { m.left.automatic() } else { m.top.automatic() } }
fn auto_end(m: Margin, horizontal: bool) -> bool { if horizontal { m.right.automatic() } else { m.bottom.automatic() } }
fn auto_count(m: Margin, horizontal: bool) -> i64 {
    (if m.auto_start(horizontal) { 1 } else { 0 }) + (if m.auto_end(horizontal) { 1 } else { 0 })
}
fn resolve_margins(nodes: Node[:], parent: i64, width: f32) {
    var i = nodes[parent].first;
    while i >= 0 {
        nodes[i].edges = nodes[i].style.margin.margins(width);
        i = nodes[i].next;
    }
}
fn margin_box(box: Rect, m: Sides) -> Rect {
    Rect { box.x + m.left, box.y + m.top, max(0.0, box.w - m.sum_axis(true)), max(0.0, box.h - m.sum_axis(false)) }
}
fn relative_shift(start: Length, end: Length, span: f32) -> f32 {
    if start.automatic() { -end.resolve(span) } else { start.resolve(span) }
}
fn static_alignment(parent: Style, child: Style, horizontal: bool) -> f32 {
    let shift = logical_alignment(parent, child, horizontal);
    if parent.rtl && horizontal { 1 - shift } else { shift }
}
fn logical_alignment(parent: Style, child: Style, horizontal: bool) -> f32 {
    match parent.flow {
        Grid => {
            let align = if horizontal { match child.justify_self { Inherit => parent.justify_items, _ => child.justify_self } }
                        else { item_alignment(parent, child) };
            return match align { Center => 0.5, End => 1.0, _ => 0.0 };
        },
        _ => {},
    }
    let row = match parent.flow { Row => true, Column => false, _ => { return 0; } };
    if row == horizontal {
        let shift: f32 = match parent.justify { Center => 0.5, Around => 0.5, Evenly => 0.5, End => 1.0, _ => 0.0 };
        return if parent.reverse { 1 - shift } else { shift };
    }
    let shift: f32 = match item_alignment(parent, child) { Center => 0.5, End => 1.0, _ => 0.0 };
    if parent.wrap_reverse { 1 - shift } else { shift }
}
// Definite insets refer to the padding box. When both are auto, use
// the static position in the content box, ignoring other siblings.
fn absolute_axis(parent: Style, n: Node, horizontal: bool, extent: f32, dimension: Length, m: Sides) -> f32, f32 {
    let span = max(0.0, extent);
    let s = n.style;
    let first = if horizontal { s.offsets.left } else { s.offsets.top };
    let last = if horizontal { s.offsets.right } else { s.offsets.bottom };
    let a = first.resolve(span);
    let b = last.resolve(span);
    let outer = m.sum_axis(horizontal);
    let before = m.leading(horizontal);
    let remaining = max(0.0, span - a - b) - outer;
    let both = !first.automatic() && !last.automatic();
    let natural = if horizontal { n.intrinsic.width } else { n.intrinsic.height };
    let align = if horizontal { s.justify_self } else { s.align_self };
    let stretch = match align { Stretch => true, Inherit => true, _ => false };
    var size = if dimension.automatic() { if both && stretch { max(0.0, remaining) } else { natural } } else { dimension.resolve(span) };
    let row = match parent.flow { Row => true, _ => false };
    if horizontal == row { size = constrained(s, size); } else { size = cross_limit(s, size); }
    if both {
        let rtl = horizontal && parent.rtl;
        let low = if rtl { min(a, span - b) } else { a };
        let high = if rtl { span - b } else { max(a, span - b) };
        let count = s.margin.auto_count(horizontal);
        let spare = remaining - size;
        if count > 0 {
            if !s.margin.auto_start(horizontal) { return low + before, size; }
            if horizontal && count == 2 && spare < 0 { return low + (if rtl { spare } else { 0.0 }), size; }
            return low + spare / count, size;
        }
        let shift = match align { Center => spare / 2, End => spare, _ => 0.0 };
        let start = low + (if rtl { spare - shift } else { shift });
        let normal = match align { Inherit => true, _ => false };
        if spare < 0 && !normal {
            let left = min(low, 0.0);
            let right = max(high, span) - outer - size;
            if rtl && right < left { return right + before, size; }
            return max(left, min(right, start)) + before, size;
        }
        return start + before, size;
    }
    if !first.automatic() { return a + before, size; }
    if !last.automatic() { return span - b - outer + before - size, size; }
    let padding = match parent.flow { Grid => 0.0, _ => if horizontal { parent.inset_x } else { parent.inset_y } };
    let origin = match parent.flow { Grid => 0.0, _ => parent.edge_start(horizontal) };
    return origin + before + static_alignment(parent, s, horizontal) * (extent - 2 * padding - outer - size), size;
}
fn absolute_box(p: Node, n: Node, width: Length, height: Length) -> Rect {
    let r = match p.style.flow { Grid => n.bounds, _ => p.bounds };
    let m = n.style.margin.margins(max(0.0, r.w));
    let aspect = n.style.aspect_ratio;
    let o = n.style.offsets;
    if aspect > 0 && width.automatic() && (!height.automatic() || ((o.left.automatic() || o.right.automatic()) && !o.top.automatic() && !o.bottom.automatic())) {
        let y, h = absolute_axis(p.style, n, false, r.h, height, m);
        let x, w = absolute_axis(p.style, n, true, r.w, px(ratio_extent(h, aspect, true)), m);
        return Rect { r.x + x, r.y + y, w, h };
    }
    let x, w = absolute_axis(p.style, n, true, r.w, width, m);
    let derived = aspect > 0 && height.automatic() && (!width.automatic() || (!o.left.automatic() && !o.right.automatic()));
    let y, h = absolute_axis(p.style, n, false, r.h, if derived { px(ratio_extent(w, aspect, false)) } else { height }, m);
    Rect { r.x + x, r.y + y, w, h }
}

// In-flow children have already applied the old clamped scroll offset.
// Extend the range for positioned overflow before committing translations.
fn arrange_absolute(nodes: Node[:], i: i64, mask: Rect, requested: f32, tracks: const Track[:], clusters: const ClusterMetric[:]) {
    let p = nodes[i];
    let s = p.style;
    let horizontal = scrolls_x(s);
    let reverse = physical(s, 1) < 0;
    let padding = (if horizontal { s.inset_x } else { s.inset_y }) - physical(s, if horizontal { s.bias_x } else { s.bias_y });
    let start = if horizontal { p.bounds.x } else { p.bounds.y };
    let span = if horizontal { p.bounds.w } else { p.bounds.h };
    var limit = p.limit;
    var j = p.visible_first;
    while j >= 0 {
        let n = nodes[j];
        match n.style.position {
            Absolute a => {
                var r = absolute_box(p, n, a.width, a.height);
                if a.height.automatic() && n.width_dependent && n.first_rule < 0 {
                    fit_children(nodes, j, max(0.0, r.w - 2 * n.style.inset_x), tracks, clusters, true);
                    r = absolute_box(p, nodes[j], a.width, a.height);
                }
                nodes[j].bounds = r;
                nodes[j].mask = mask;
                if s.scroll && !n.defer_paint && !n.anchor.active {
                    let low = if horizontal { r.x } else { r.y };
                    let high = low + (if horizontal { r.w } else { r.h });
                    limit = max(limit, if reverse { start + padding - low } else { high + padding - start - span });
                }
            },
            _ => {},
        }
        j = n.visible_next;
    }
    let offset = clamp(requested, 0.0, limit);
    nodes[i].offset = offset;
    nodes[i].limit = limit;
    if offset == 0 { return; }
    j = p.visible_first;
    while j >= 0 {
        let old = if nodes[j].style.positioned() { 0.0 } else { p.offset };
        let delta = physical(s, old - offset);
        if horizontal { nodes[j].bounds.x += delta; } else { nodes[j].bounds.y += delta; }
        j = nodes[j].visible_next;
    }
}
