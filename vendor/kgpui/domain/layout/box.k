namespace kgpui;
import math;
import std;

// Physical lengths are projected once the parent axis is known. A basis
// overrides the main size only in flex layout. Auto keeps the physical size.
struct BoxSizing {
    width: Length = Length.Auto, height: Length = Length.Auto, basis: Length = Length.Auto,
    min_w: f32    = -1, min_h: f32 = -1, max_w: f32 = -1, max_h: f32 = -1,
}
fn specified_main(s: Style) -> bool { s.basis > 0 || s.zero_basis }
fn specified_cross(s: Style) -> bool { s.cross > 0 || s.zero_cross }
fn resolve_box(spec: BoxSizing, original: Style, parent: Flow) -> Style, bool {
    var s = original;
    for length in [spec.width, spec.height, spec.basis] {
        let v = length.resolve(1);
        if !is_finite(v) || v < 0 { return s, false; }
    }
    for v in [spec.min_w, spec.min_h, spec.max_w, spec.max_h] {
        if !is_finite(v) || (v < 0 && v != -1) { return s, false; }
    }
    let row = match parent { Row => true, _ => false };
    let flex = match parent { Row => true, Column => true, _ => false };
    let main = if flex && !s.positioned() && !spec.basis.automatic() { spec.basis } else if row { spec.width } else { spec.height };
    let cross = if row { spec.height } else { spec.width };
    match main {
        Px v => { s.basis = v.value; s.fraction = 0; s.zero_basis = v.value == 0; },
        Ratio v => { s.fraction = v.value; s.basis = 0; s.zero_basis = v.value == 0; },
        Auto => {},
    }
    match cross {
        Px v => { s.cross = v.value; s.cross_fraction = 0; s.zero_cross = v.value == 0; },
        Ratio v => { s.cross_fraction = v.value; s.cross = 0; s.zero_cross = v.value == 0; },
        Auto => {},
    }
    match s.position {
        Absolute a => {
            let width = if spec.width.automatic() { a.width } else { spec.width };
            let height = if spec.height.automatic() { a.height } else { spec.height };
            s.position = absolute(width, height);
        },
        _ => {},
    }
    let low = if row { spec.min_w } else { spec.min_h };
    let high = if row { spec.max_w } else { spec.max_h };
    let cross_low = if row { spec.min_h } else { spec.min_w };
    let cross_high = if row { spec.max_h } else { spec.max_w };
    if low >= 0 { s.minimum = low; }
    if high >= 0 { s.maximum = high; s.zero_max = high == 0; }
    if cross_low >= 0 { s.cross_min = cross_low; }
    if cross_high >= 0 { s.cross_max = cross_high; s.zero_cross_max = cross_high == 0; }
    if (s.zero_max && s.minimum > 0) || (s.zero_cross_max && s.cross_min > 0) { return s, false; }
    return s, true;
}

// The symmetric inset is half the total. The bias moves the origin
// without changing the available span, including in reversed layouts.
fn inset_span(s: Style, horizontal: bool) -> f32 { 2 * (if horizontal { s.inset_x } else { s.inset_y }) }
fn edge_start(s: Style, horizontal: bool) -> f32 {
    if horizontal { s.inset_x + s.bias_x } else { s.inset_y + s.bias_y }
}
fn content_box(s: Style, r: Rect) -> Rect {
    Rect { r.x + s.edge_start(true), r.y + s.edge_start(false), max(0.0, r.w - 2 * s.inset_x), max(0.0, r.h - 2 * s.inset_y) }
}
fn child_mask(s: Style, r: Rect, inherited: Rect) -> Rect {
    if s.scroll { return intersection(s.content_box(r), inherited); }
    if !s.clip { return inherited; }
    if !s.clip_padding { return intersection(s.content_box(r), inherited); }
    let b = s.frame;
    intersection(Rect { r.x + b.left, r.y + b.top, max(0.0, r.w - b.left - b.right), max(0.0, r.h - b.top - b.bottom) }, inherited)
}
