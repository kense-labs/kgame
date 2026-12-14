namespace kgpui;
import dictionary;

struct PrepaintRange { start: i64, count: i64 }
struct PrepaintCall { listener: i64, parent: ChildBounds, range: PrepaintRange }
root struct Prepaint {
    running: bool, redraw: bool,
    calls:   PrepaintCall[>..<], children: ChildBounds[>..<], stack: i64[>..<],
    orders:  dictionary<i64, PrepaintRange>, indices: i64[>..<], seen: bool[>..<], work: i64[>..<],
}
// Override one parent's traversal for the next pass. Each index must occur
// exactly once. Snapshot slices always keep their original declaration order.
fn prepaint_order(pass: Prepaint&, parent: i64, indices: const i64[:]) -> bool {
    if pass.running || parent <= 0 || pass.orders.contains(parent) { return false; }
    pass.seen.clear();
    pass.seen.resize(indices.len, false);
    for index in indices {
        if index < 0 || index >= indices.len || pass.seen[index] { return false; }
        pass.seen[index] = true;
    }
    let inserted = pass.orders.insert(parent, PrepaintRange { pass.indices.len, indices.len });
    pass.indices.append(indices);
    true
}
fn reset_orders(pass: Prepaint&) {
    if pass.running { return; }
    pass.indices.clear();
    pass.orders.clear();
}
fn prepare_prepaint(pass: Prepaint&, ui: Elements&, tree: Tree&) -> bool {
    if pass.running { return false; }
    pass.redraw = false;
    pass.calls.clear(); pass.children.clear(); pass.stack.clear();
    if !ui.matches_tree(tree) || !tree.in_layout(0) { return false; }
    pass.stack.push(0);
    var used = 0;
    while pass.stack.len > 0 {
        let entry = pass.stack.pop();
        if entry < 0 {
            let i = -1 - entry;
            let start = pass.children.len;
            if !tree.append_child_bounds(i, pass.children) { return false; }
            let span = PrepaintRange { start, pass.children.len - start };
            pass.calls.push(PrepaintCall { ui.records[i].element.prepaint_listener, tree.child_bounds(i), span });
            continue;
        }
        if !tree.in_layout(entry) { continue; }
        let n = tree.nodes[entry];
        if ui.records[entry].element.prepaint_listener > 0 { pass.stack.push(-1 - entry); }
        let custom = pass.orders.get(n.id);
        let base = pass.stack.len;
        var child = n.tail;
        while child >= 0 {
            pass.stack.push(child);
            child = tree.nodes[child].previous;
        }
        if custom {
            let span: PrepaintRange = custom;
            if span.count != pass.stack.len - base { return false; }
            used++;
            pass.work.clear();
            for i in span.count { pass.work.push(pass.stack[pass.stack.len - 1 - pass.indices[span.start + i]]); }
            for i in span.count { pass.stack[base + i] = pass.work[span.count - 1 - i]; }
        }
    }
    used == pass.orders.count
}
// Freeze all geometry before delivering the first callback. The callback
// returns true to request another frame. Never short-circuit later listeners.
fn prepaint_elements<F>(ui: Elements&, tree: Tree&, pass: Prepaint&) -> bool {
    if pass.running { return false; }
    let ready = pass.prepare_prepaint(ui, tree);
    pass.reset_orders();
    if !ready { pass.calls.clear(); pass.children.clear(); return false; }
    pass.running = true;
    for call in pass.calls {
        let start = call.range.start;
        let children: const ChildBounds[:] = pass.children[start..start + call.range.count];
        if F(call.listener, call.parent, children) { pass.redraw = true; }
    }
    pass.running = false;
    true
}
