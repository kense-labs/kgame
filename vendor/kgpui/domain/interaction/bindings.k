namespace kgpui;

struct Binding { scope: i64, key: i64, modifiers: i64, action: i64 }
fn resolve(tree: Tree&, focus: i64, key: i64, modifiers: i64, bindings: const Binding[:]) -> i64 {
    var index = tree.current_scope();
    let found = tree.ids.get(focus);
    if found && tree.nodes[found].active { index = found; }
    // Innermost context first, last declaration wins in each context.
    loop {
        let scope = if index < 0 { 0 } else { tree.nodes[index].id };
        var i = bindings.len;
        while i > 0 {
            i--;
            let b = bindings[i];
            if b.scope == scope && b.key == key && b.modifiers == modifiers { return b.action; }
        }
        if index < 0 || index == tree.current_scope() { break; }
        index = tree.nodes[index].parent;
    }
    0
}
