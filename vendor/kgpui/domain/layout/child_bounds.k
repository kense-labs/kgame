namespace kgpui;

// All rectangles are in window coordinates. Layout excludes the immediate
// parent's scroll translation and includes all ancestor translations.
struct ChildBounds {
    id: i64, displayed: bool, layout: Rect, bounds: Rect, visible: Rect,
}
fn in_layout(tree: Tree&, index: i64) -> bool {
    if index < 0 || index >= tree.nodes.len { return false; }
    let start = tree.nodes[index].begin;
    start >= 0 && start < tree.order.len && tree.order[start] == index
}
fn child_bounds(tree: Tree&, index: i64) -> ChildBounds {
    if index < 0 || index >= tree.nodes.len { return ChildBounds { .. }; }
    let n = tree.nodes[index];
    if !tree.in_layout(index) { return ChildBounds { id: n.id, .. }; }
    var layout = n.bounds;
    if n.parent >= 0 {
        let p = tree.nodes[n.parent];
        if p.offset != 0 {
            let offset = physical(p.style, p.offset);
            if scrolls_x(p.style) { layout.x += offset; } else { layout.y += offset; }
        }
    }
    ChildBounds { n.id, true, layout, n.bounds, intersection(n.bounds, n.mask) }
}
// Traverse declaration links, including hidden slots and absolute children.
// Layout's visible sibling list omits hidden slots and can change on reflow.
fn append_child_bounds(tree: Tree&, parent: i64, out: ChildBounds[>..<]&) -> bool {
    if !tree.in_layout(parent) { return false; }
    let start = out.len;
    var i = tree.nodes[parent].tail;
    while i >= 0 {
        out.push(tree.child_bounds(i));
        i = tree.nodes[i].previous;
    }
    for j in (out.len - start) / 2 {
        let tmp = out[start + j];
        out[start + j] = out[out.len - j - 1];
        out[out.len - j - 1] = tmp;
    }
    true
}
