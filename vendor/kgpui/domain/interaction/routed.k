namespace kgpui;
import dictionary;

// The hit remains the physical target during pointer capture.
struct RoutedEvent {
    kind:     EventKind, button: PointerButton, phase: Phase, target: i64, current: i64, related: i64, hit: i64,
    position: Point, delta: f32, code: i64, modifiers: i64, repeated: bool, keyboard: bool, prevented: bool, clicks: i64 = 0,
}
struct EventReply { stop: bool, prevent: bool, action: i64, redraw: bool }
fn hit_target(tree: Tree&, point: Point) -> i64 {
    var i = tree.targets.len;
    while i > 0 {
        i--;
        let t = tree.targets[i];
        if inside(t.bounds, point.x, point.y) { return if t.enabled { t.id } else { 0 }; }
    }
    0
}
fn contains_target(tree: Tree&, ancestor: i64, target: i64) -> bool {
    let found = tree.ids.get(target);
    guard found else { return false; }
    var i: i64 = found;
    while i >= 0 && tree.nodes[i].active && !tree.nodes[i].hidden {
        if tree.nodes[i].id == ancestor { return true; }
        i = tree.nodes[i].parent;
    }
    false
}
// Boundary notifications skip the ancestors shared by the two paths.
// Leaving travels upwards, entering travels downwards.
fn boundary<F>(tree: Tree&, target: i64, related: i64, enter: bool) -> bool {
    let found = tree.ids.get(target);
    guard found else { return false; }
    var path: i64[>..] = [];
    var i:    i64      = found;
    while i >= 0 && tree.nodes[i].active && !tree.nodes[i].hidden {
        path.push(tree.nodes[i].id);
        i = tree.nodes[i].parent;
    }
    let other = tree.ids.get(related);
    var count = path.len;
    if other {
        i = other;
        var depth = 0;
        while i >= 0 && tree.nodes[i].active && !tree.nodes[i].hidden { depth++; i = tree.nodes[i].parent; }
        i = other;
        while depth > count { depth--; i = tree.nodes[i].parent; }
        while depth > 0 && tree.nodes[i].id != path[count - depth] { depth--; i = tree.nodes[i].parent; }
        count -= depth;
    }
    for n in count {
        if F(path[if enter { count - 1 - n } else { n }], if enter { Phase.Capture } else { Phase.Bubble }) { return true; }
    }
    false
}
