namespace kgpui;
import std;
import math;

enum AnchorCorner { TopLeft, TopRight, BottomLeft, BottomRight }
enum AnchorFit { None, SwitchAxis, Clamp }
struct AnchorSpec {
    active:    bool,
    has_point: bool,
    point:     Point,
    corner:    AnchorCorner = AnchorCorner.TopLeft,
    offset_x:  f32,
    offset_y:  f32,
    margin:    f32,
    fit:       AnchorFit = AnchorFit.None,
}

fn valid_anchor(spec: AnchorSpec) -> bool {
    if !spec.active { return true; }
    is_finite(spec.point.x) && is_finite(spec.point.y) &&
        is_finite(spec.offset_x) && is_finite(spec.offset_y) &&
        is_finite(spec.margin) && spec.margin >= 0 && spec.margin <= 1000000
}

// Keep anchored overlays within viewport margins when they fit. SwitchAxis
// mirrors across the anchor point before clamping when the opposite side fits better.
fn resolve_anchor_axis(v_min: f32, v_span: f32, margin: f32, anchor: f32, length: f32, align_end: bool, fit: AnchorFit) -> f32 {
    let primary = if align_end { anchor - length } else { anchor };
    if fit == AnchorFit.None { return primary; }
    let span = max(0.0, v_span);
    if length >= span { return v_min; }
    let eff = min(margin, (span - length) / 2);
    let low = v_min + eff;
    let high = v_min + span - eff - length;
    if fit == AnchorFit.Clamp { return clamp(primary, low, high); }
    let overflow = max(0.0, low - primary) + max(0.0, primary - high);
    if overflow == 0 { return primary; }
    let flipped = if align_end { anchor } else { anchor - length };
    let alt = max(0.0, low - flipped) + max(0.0, flipped - high);
    let chosen = if alt < overflow { flipped } else { primary };
    clamp(chosen, low, high)
}

fn resolve_anchor(viewport: Rect, origin: Point, size: Size, spec: AnchorSpec) -> Rect {
    let w = max(0.0, size.width);
    let h = max(0.0, size.height);
    let ax = (if spec.has_point { spec.point.x } else { origin.x }) + spec.offset_x;
    let ay = (if spec.has_point { spec.point.y } else { origin.y }) + spec.offset_y;
    let align_right = spec.corner == AnchorCorner.TopRight || spec.corner == AnchorCorner.BottomRight;
    let align_bottom = spec.corner == AnchorCorner.BottomLeft || spec.corner == AnchorCorner.BottomRight;
    let x = resolve_anchor_axis(viewport.x, viewport.w, spec.margin, ax, w, align_right, spec.fit);
    let y = resolve_anchor_axis(viewport.y, viewport.h, spec.margin, ay, h, align_bottom, spec.fit);
    Rect { x, y, w, h }
}

fn set_deferred(tree: Tree&, index: i64, priority: i64 = 0) -> bool {
    if index <= 0 || index >= tree.nodes.len || priority < 0 { return false; }
    tree.nodes[index].defer_paint = true;
    tree.nodes[index].defer_priority = priority;
    tree.pinned = true;
    true
}

fn set_anchor(tree: Tree&, index: i64, spec: AnchorSpec) -> bool {
    if index <= 0 || index >= tree.nodes.len || !valid_anchor(spec) { return false; }
    tree.nodes[index].anchor = spec;
    if spec.active { tree.pinned = true; }
    true
}
