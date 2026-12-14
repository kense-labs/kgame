namespace kgpui;

// Defer painting and hit-testing to an overlay pass ordered by (priority, declaration).
fn deferred(e: Element, priority: i64 = 0) -> Element {
    var v = e;
    v.defer_paint = true;
    v.defer_priority = priority;
    v
}
fn with_priority(e: Element, priority: i64) -> Element {
    var v = e;
    v.defer_paint = true;
    v.defer_priority = priority;
    v
}
// Position out-of-flow relative to an anchor corner, optional window point, and fit policy.
fn anchored(e: Element) -> Element {
    var v = e;
    v.anchor.active = true;
    if !v.style.positioned() { v.style.position = absolute(); }
    v
}
fn anchor_corner(e: Element, corner: AnchorCorner) -> Element {
    var v = e.anchored();
    v.anchor.corner = corner;
    v
}
fn anchor_position(e: Element, point: Point) -> Element {
    var v = e.anchored();
    v.anchor.has_point = true;
    v.anchor.point = point;
    v
}
fn anchor_position(e: Element, x: f32, y: f32) -> Element {
    e.anchor_position(Point { x, y })
}
fn anchor_offset(e: Element, offset: Point) -> Element {
    var v = e.anchored();
    v.anchor.offset_x = offset.x;
    v.anchor.offset_y = offset.y;
    v
}
fn anchor_offset(e: Element, dx: f32, dy: f32) -> Element {
    e.anchor_offset(Point { dx, dy })
}
fn anchor_fit(e: Element, fit: AnchorFit) -> Element {
    var v = e.anchored();
    v.anchor.fit = fit;
    v
}
fn snap_to_window_with_margin(e: Element, margin: f32) -> Element {
    var v = e.anchored();
    v.anchor.margin = margin;
    if v.anchor.fit == AnchorFit.None { v.anchor.fit = AnchorFit.SwitchAxis; }
    v
}
fn snap_to_window(e: Element) -> Element {
    e.snap_to_window_with_margin(0)
}
