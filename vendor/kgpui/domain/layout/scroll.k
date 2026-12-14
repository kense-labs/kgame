namespace kgpui;
import dictionary;
import math;

// Handles are values scoped to the caller's tree. Indices are resolved anew
// after each rebuild. Commands are owned by the tree, so copies share intent.
struct ScrollHandle { id: i64 }
fn scroll_handle(id: i64) -> ScrollHandle { ScrollHandle { id } }
enum ScrollIntent { Reveal, Start, End, First, Anchor, Translation }
struct ScrollRequest { owner: i64, intent: ScrollIntent, index: i64, within: f32, x: f32 = 0, y: f32 = 0 }
struct ScrollAnchor { owner: i64, item: i64, within: f32 }
fn scroll_node(h: ScrollHandle, tree: Tree&) -> i64 {
    let found = tree.ids.get(h.id);
    guard found else { return -1; }
    let i: i64 = found;
    if tree.in_layout(i) && tree.nodes[i].style.scroll { i } else { -1 }
}
fn bounds(h: ScrollHandle, tree: Tree&) -> Rect {
    let i = h.scroll_node(tree);
    if i < 0 { return Rect { .. }; }
    let p = tree.nodes[i];
    let s = p.style;
    s.content_box(p.bounds)
}
fn scroll_point(style: Style, d: f32) -> Point {
    if scrolls_x(style) { Point { d, 0 } } else { Point { 0, d } }
}
fn offset(h: ScrollHandle, tree: Tree&) -> Point {
    let i = h.scroll_node(tree);
    if i < 0 { return Point { .. }; }
    let p = tree.nodes[i];
    scroll_point(p.style, -physical(p.style, p.offset))
}
fn max_offset(h: ScrollHandle, tree: Tree&) -> Point {
    let i = h.scroll_node(tree);
    if i < 0 { return Point { .. }; }
    let p = tree.nodes[i];
    scroll_point(p.style, p.limit)
}
fn is_scrolled_to_end(h: ScrollHandle, tree: Tree&, tolerance: f32 = 0.5) -> bool {
    let i = h.scroll_node(tree);
    i >= 0 && tolerance >= 0 && is_finite(tolerance) && tree.nodes[i].limit - tree.nodes[i].offset <= tolerance
}
// Main-axis coordinates measured from logical start. Reversing the axis
// changes the reference edge as well as the direction of translation.
fn scroll_span(p: Node, r: Rect) -> f32, f32 {
    let x = scrolls_x(p.style);
    let extent = if x { r.w } else { r.h };
    let viewport = if x { p.bounds.w } else { p.bounds.h };
    let inset = (if x { p.style.inset_x } else { p.style.inset_y }) + physical(p.style, if x { p.style.bias_x } else { p.style.bias_y });
    let start = if x { r.x - p.bounds.x } else { r.y - p.bounds.y };
    let a = if physical(p.style, 1) < 0 { viewport - start - extent } else { start };
    return a - inset, a - inset + extent;
}
fn scroll_size(p: Node) -> f32 {
    if scrolls_x(p.style) { max(0.0, p.bounds.w - 2 * p.style.inset_x) } else { max(0.0, p.bounds.h - 2 * p.style.inset_y) }
}
// Lazily build a declaration index only for queried containers. Translations
// preserve sibling order, so ordinary scrolling retains the index.
fn index_scroll(tree: Tree&, i: i64) {
    let p = tree.nodes[i];
    if p.scroll_begin >= 0 { return; }
    let base = tree.scroll_slots.len;
    var child = p.tail;
    var sorted = true;
    var next: f32 = 0;
    while child >= 0 {
        if !tree.in_layout(child) { sorted = false; }
        else {
            let a, b = scroll_span(p, tree.nodes[child].bounds);
            if tree.scroll_slots.len > base && b > next { sorted = false; }
            next = a;
        }
        tree.scroll_slots.push(child);
        child = tree.nodes[child].previous;
    }
    tree.nodes[i].scroll_begin = base;
    tree.nodes[i].scroll_count = tree.scroll_slots.len - base;
    tree.nodes[i].scroll_sorted = sorted;
}
fn children_count(h: ScrollHandle, tree: Tree&) -> i64 {
    let i = h.scroll_node(tree);
    if i < 0 { return 0; }
    tree.index_scroll(i);
    tree.nodes[i].scroll_count
}
fn scroll_child(tree: Tree&, parent: i64, index: i64) -> i64 {
    tree.index_scroll(parent);
    let p = tree.nodes[parent];
    if index < 0 || index >= p.scroll_count { return -1; }
    let child = tree.scroll_slots[p.scroll_begin + p.scroll_count - 1 - index];
    if tree.in_layout(child) { child } else { -1 }
}
fn bounds_for_item(h: ScrollHandle, tree: Tree&, index: i64) -> Rect, bool {
    let i = h.scroll_node(tree);
    if i < 0 { return Rect { .. }, false; }
    let child = tree.scroll_child(i, index);
    if child < 0 { return Rect { .. }, false; }
    return tree.child_bounds(child).layout, true;
}
fn scroll_edge(h: ScrollHandle, tree: Tree&, bottom: bool) -> i64, f32 {
    let i = h.scroll_node(tree);
    if i < 0 { return -1, 0; }
    tree.index_scroll(i);
    let p = tree.nodes[i];
    if p.scroll_count == 0 { return -1, 0; }
    let edge = if bottom { scroll_size(p) } else { 0.0 };
    var best = -1;
    if p.scroll_sorted {
        var low = 0;
        var high = p.scroll_count;
        while low < high {
            let mid = low + (high - low) / 2;
            let index = tree.scroll_child(i, mid);
            let a, b = scroll_span(p, tree.nodes[index].bounds);
            if a <= edge { low = mid + 1; } else { high = mid; }
        }
        best = max(0, low - 1);
        let child = tree.scroll_child(i, best);
        let a, b = scroll_span(p, tree.nodes[child].bounds);
        if b < edge && low < p.scroll_count { best = low; }
    } else {
        // Gaps select the next item. Overlapping rows keep declaration order.
        var rank = 3;
        var distance: f32 = 0;
        for k in p.scroll_count {
            let child = tree.scroll_child(i, k);
            if child < 0 { continue; }
            let a, b = scroll_span(p, tree.nodes[child].bounds);
            let group = if a <= edge && edge <= b { 0 } else if a > edge { 1 } else { 2 };
            let d = if group == 2 { edge - b } else { abs(a - edge) };
            if group < rank || (group == rank && d < distance) { best = k; rank = group; distance = d; }
        }
    }
    if best < 0 { return -1, 0; }
    let child = tree.scroll_child(i, best);
    let a, b = scroll_span(p, tree.nodes[child].bounds);
    return best, (if bottom { b } else { a }) - edge;
}
fn logical_scroll_top(h: ScrollHandle, tree: Tree&) -> i64, f32 { return h.scroll_edge(tree, false); }
fn logical_scroll_bottom(h: ScrollHandle, tree: Tree&) -> i64, f32 { return h.scroll_edge(tree, true); }
fn top_item(h: ScrollHandle, tree: Tree&) -> i64 { let index, d = h.logical_scroll_top(tree); index }
fn bottom_item(h: ScrollHandle, tree: Tree&) -> i64 { let index, d = h.logical_scroll_bottom(tree); index }
fn scroll_anchor(h: ScrollHandle, tree: Tree&) -> ScrollAnchor {
    let index, d = h.logical_scroll_top(tree);
    if index < 0 { return ScrollAnchor { .. }; }
    let child = tree.scroll_child(h.scroll_node(tree), index);
    ScrollAnchor { h.id, tree.nodes[child].id, d }
}
fn cancel_scroll(h: ScrollHandle, tree: Tree&) -> bool {
    for i in tree.scroll_requests.len {
        if tree.scroll_requests[i].owner == h.id {
            let last = tree.scroll_requests.pop();
            if i < tree.scroll_requests.len { tree.scroll_requests[i] = last; }
            return true;
        }
    }
    false
}
fn set_offset(h: ScrollHandle, tree: Tree&, position: Point) -> bool {
    let i = h.scroll_node(tree);
    if !is_finite(position.x) || !is_finite(position.y) { return false; }
    if i < 0 { return tree.queue_scroll(ScrollRequest { h.id, ScrollIntent.Translation, 0, 0, position.x, position.y }); }
    let s = tree.nodes[i].style;
    let d = if scrolls_x(s) { position.x } else { position.y };
    let cancelled = h.cancel_scroll(tree);
    let before = tree.nodes[i].offset;
    tree.set_offset(i, -physical(s, d));
    if before != tree.nodes[i].offset { tree.scroll_dirty = true; }
    true
}
fn queue_scroll(tree: Tree&, request: ScrollRequest) -> bool {
    if request.owner <= 0 || request.index < 0 || !is_finite(request.within) || !is_finite(request.x) || !is_finite(request.y) { return false; }
    for i in tree.scroll_requests.len {
        if tree.scroll_requests[i].owner == request.owner { tree.scroll_requests[i] = request; return true; }
    }
    tree.scroll_requests.push(request);
    true
}
fn scroll_to_item(h: ScrollHandle, tree: Tree&, index: i64) -> bool { tree.queue_scroll(ScrollRequest { h.id, ScrollIntent.Reveal, index, 0, .. }) }
fn scroll_to_top_of_item(h: ScrollHandle, tree: Tree&, index: i64) -> bool { tree.queue_scroll(ScrollRequest { h.id, ScrollIntent.Start, index, 0, .. }) }
fn scroll_to_bottom(h: ScrollHandle, tree: Tree&) -> bool { tree.queue_scroll(ScrollRequest { h.id, ScrollIntent.End, 0, 0, .. }) }
fn scroll_to_top(h: ScrollHandle, tree: Tree&) -> bool { tree.queue_scroll(ScrollRequest { h.id, ScrollIntent.First, 0, 0, .. }) }
fn restore_scroll(h: ScrollHandle, tree: Tree&, anchor: ScrollAnchor) -> bool {
    anchor.owner == h.id && anchor.item > 0 && tree.queue_scroll(ScrollRequest { h.id, ScrollIntent.Anchor, anchor.item, anchor.within, .. })
}
fn flush_scroll(tree: Tree&) -> bool {
    if tree.scroll_requests.len == 0 { return false; }
    var changed = false;
    var keep = 0;
    for k in tree.scroll_requests.len {
        let request = tree.scroll_requests[k];
        let i = scroll_handle(request.owner).scroll_node(tree);
        var pending = i < 0;
        if i >= 0 {
            let p = tree.nodes[i];
            var target: f32 = 0;
            if request.intent == ScrollIntent.End { target = p.limit; }
            else if request.intent == ScrollIntent.Translation {
                target = -physical(p.style, if scrolls_x(p.style) { request.x } else { request.y });
            }
            else if request.intent != ScrollIntent.First {
                var child = -1;
                if request.intent == ScrollIntent.Anchor {
                    let found = tree.ids.get(request.index);
                    if found && tree.in_layout(found) && tree.nodes[found].parent == i { child = found; }
                } else { child = tree.scroll_child(i, request.index); }
                if child < 0 { pending = request.intent != ScrollIntent.Anchor; }
                else {
                    let a, b = scroll_span(p, tree.nodes[child].bounds);
                    let size = scroll_size(p);
                    var delta = a - request.within;
                    if request.intent == ScrollIntent.Reveal && b - a <= size && a >= 0 { delta = max(0.0, b - size); }
                    target = p.offset + delta;
                }
                if child < 0 { target = p.offset; }
            }
            if !pending {
                tree.set_offset(i, target);
                if p.offset != tree.nodes[i].offset { changed = true; }
            }
        }
        if pending { tree.scroll_requests[keep] = request; keep++; }
    }
    tree.scroll_requests.resize(keep, ScrollRequest { .. });
    if changed { tree.scroll_dirty = true; }
    changed
}

// Commit requests only after validating the entire replacement. Discard
// intents belonging to removed scrollers before an ID can be reused.
fn commit_scroll(tree: Tree&, draft: Tree&) {
    var keep = 0;
    for i in tree.scroll_requests.len {
        let request = tree.scroll_requests[i];
        let old = tree.ids.get(request.owner);
        let next = draft.ids.get(request.owner);
        if old && tree.nodes[old].style.scroll && (!next || !draft.nodes[next].style.scroll) { continue; }
        tree.scroll_requests[keep] = request;
        keep++;
    }
    tree.scroll_requests.resize(keep, ScrollRequest { .. });
    for request in draft.scroll_requests { let accepted = tree.queue_scroll(request); }
}
