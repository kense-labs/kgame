namespace kgpui;
import dictionary;

struct Scope { index: i64, restore: i64 }
fn current_scope(tree: Tree&) -> i64 {
    if tree.scopes.len == 0 { return -1; }
    tree.scopes[tree.scopes.len - 1].index
}

// Overlay nodes belong to a Stack. Closing keeps the subtree available for reuse.
fn open_scope(tree: Tree&, state: State&, index: i64) -> bool {
    if index <= 0 || index >= tree.nodes.len { return false; }
    let parent = tree.nodes[index].parent;
    if !tree.nodes[parent].active { return false; }
    let stack = match tree.nodes[parent].style.flow { Stack => true, _ => false };
    if !stack { return false; }
    tree.scopes.push(Scope { index, state.focus });
    tree.nodes[index].hidden = false;
    let viewport = tree.nodes[0].bounds;
    tree.layout(viewport);
    state = State { keyboard: true, .. };
    let focused = tree.focus_next(state);
    true
}
fn close_scope(tree: Tree&, state: State&) -> bool {
    if tree.scopes.len == 0 { return false; }
    let scope = tree.scopes.pop();
    tree.nodes[scope.index].hidden = true;
    let viewport = tree.nodes[0].bounds;
    tree.layout(viewport);
    state = State { keyboard: true, .. };
    for t in tree.targets {
        if t.focusable && t.id == scope.restore { state.focus = t.id; break; }
    }
    tree.reveal(state.focus);
    true
}

enum Phase { Capture, Bubble }
// A listener returns true to stop propagation. Collect IDs before callbacks.
fn propagate<F>(tree: Tree&, target: i64) -> bool {
    let found = tree.ids.get(target);
    guard found else { return false; }
    var index: i64      = found;
    var path:  i64[>..] = [];
    let scope = tree.current_scope();
    while index >= 0 {
        let n = tree.nodes[index];
        if n.hidden || !n.active { return false; }
        path.push(n.id);
        if index == scope { break; }
        index = n.parent;
    }
    for step in path.len {
        if F(path[path.len - 1 - step], Phase.Capture) { return true; }
    }
    for id in path {
        if F(id, Phase.Bubble) { return true; }
    }
    false
}
