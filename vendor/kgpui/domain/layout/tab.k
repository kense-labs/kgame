namespace kgpui;
import std;
import dictionary;

struct TabPolicy { index: i64, group: bool, stop: bool = true }
struct FocusHandle { id: i64 }
fn focus_handle(id: i64) -> FocusHandle { FocusHandle { id } }
fn is_focused(h: FocusHandle, state: State) -> bool { h.id > 0 && state.focus == h.id }
fn contains_focused(h: FocusHandle, tree: Tree&, state: State) -> bool {
    let found = tree.ids.get(state.focus);
    guard found else { return false; }
    var i: i64 = found;
    while i >= 0 && tree.nodes[i].active {
        if tree.nodes[i].id == h.id { return true; }
        i = tree.nodes[i].parent;
    }
    false
}
fn focus(h: FocusHandle, tree: Tree&, state: State&, keyboard: bool = true) -> bool {
    let found = tree.ids.get(h.id);
    guard found else { return false; }
    let n = tree.nodes[found];
    if !n.active || !n.focusable || n.target < 0 { return false; }
    state.focus = h.id;
    state.keyboard = keyboard;
    tree.reveal(h.id);
    true
}
fn blur(h: FocusHandle, state: State&) -> bool {
    if h.id <= 0 || state.focus != h.id { return false; }
    state.focus = 0;
    true
}
fn clear_focus(state: State&) -> bool {
    if state.focus == 0 { return false; }
    state.focus = 0;
    true
}

// Group indices form a signed lexicographic path. Share equal prefixes so
// nested groups need linear storage even when every container can focus.
struct TabPrefix { parent: i64, index: i64 }
fn hash(key: TabPrefix) -> u64 { hash_mix(hash_mix(key.parent as! u64) ^ hash_mix(hash_mix(key.index as! u64))) }
struct TabEdge { parent: i64, index: i64, branch: i64, target: i64 }
fn tab_before(a: TabEdge, b: TabEdge) -> bool {
    if a.parent != b.parent { return a.parent < b.parent; }
    if a.index != b.index { return a.index < b.index; }
    // A complete path precedes longer paths sharing its prefix.
    if a.branch != b.branch { return a.branch < b.branch; }
    a.target < b.target
}
fn rank_tabs(tree: Tree&) {
    tree.tab_order.clear();
    var prefixes = dictionary<TabPrefix, i64> { .. };
    var edges:  TabEdge[>..<] = [];
    var groups: i64[>..<]     = [];
    groups.resize(tree.nodes.len, 0);
    for i in tree.order {
        let n = tree.nodes[i];
        if !n.active { continue; }
        var group = if n.parent >= 0 { groups[n.parent] } else { 0 };
        if n.tab.group {
            let prefix = TabPrefix { group, n.tab.index };
            let next = prefixes.count + 1;
            let id: i64 = prefixes.get_or_insert(prefix, next);
            if id == next { edges.push(TabEdge { group, n.tab.index, id, -1 }); }
            group = id;
        }
        groups[i] = group;
        if n.target >= 0 && n.focusable {
            edges.push(TabEdge { group, n.tab.index, 0, n.target });
        }
    }
    sort(edges) { a, b => tab_before(a, b) };
    var start: i64[>..<] = [];
    start.resize(prefixes.count + 1, edges.len);
    for i in edges.len {
        let g = edges[i].parent;
        if start[g] == edges.len { start[g] = i; }
    }
    var pending: i64[>..<] = [];
    pending.push(start[0]);

    while pending.len > 0 {
        let i = pending.pop();
        if i == edges.len { continue; }
        let edge = edges[i];
        if i + 1 < edges.len && edges[i + 1].parent == edge.parent { pending.push(i + 1); }
        if edge.branch > 0 { pending.push(start[edge.branch]); }
        else { tree.targets[edge.target].tab_rank = tree.tab_order.len; tree.tab_order.push(edge.target); }
    }
}
fn is_tab_stop(t: Target) -> bool { t.focusable && t.tab_stop }
// A tree stores the permutation separately from the paint-ordered hit list.
// Standalone target slices can recover the same traversal from ranks alone.
fn adjacent_tab(targets: const Target[:], current: i64, reverse: bool, order: const i64[:] = []) -> i64 {
    if current >= targets.len { return 0; }
    let from = if current < 0 { -1 } else if targets[current].tab_rank >= 0 { targets[current].tab_rank } else { current };
    if from >= targets.len { return 0; }
    if order.len > 0 {
        if from >= order.len { return 0; }
        var index = if from < 0 && reverse { 0 } else { from };
        for step in order.len {
            index = (index + (if reverse { order.len - 1 } else { 1 })) % order.len;
            if order[index] < 0 || order[index] >= targets.len { return 0; }
            let t = targets[order[index]];
            if t.is_tab_stop() { return t.id; }
        }
        return 0;
    }
    let origin = if from < 0 && reverse { targets.len } else { from };
    var best = 0;
    var distance = targets.len + 1;
    for i in targets.len {
        let t = targets[i];
        if !t.is_tab_stop() { continue; }
        let rank = if t.tab_rank < 0 { i } else { t.tab_rank };
        if rank >= targets.len { return 0; }
        var delta = if reverse { origin - rank } else { rank - origin };
        if delta <= 0 { delta += targets.len; }
        if delta < distance { distance = delta; best = t.id; }
    }
    best
}
fn move_focus(tree: Tree&, state: State&, reverse: bool) -> bool {
    var current = -1;
    let found = tree.ids.get(state.focus);
    if found {
        let n = tree.nodes[found];
        if n.active && n.focusable { current = n.target; }
    }
    let id = adjacent_tab(tree.targets, current, reverse, tree.tab_order);
    if id == 0 { return false; }
    focus_handle(id).focus(tree, state)
}
fn focus_next(tree: Tree&, state: State&) -> bool { tree.move_focus(state, false) }
fn focus_prev(tree: Tree&, state: State&) -> bool { tree.move_focus(state, true) }
