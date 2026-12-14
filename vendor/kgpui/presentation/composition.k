namespace kgpui;

// Element transformations are lazy. Passing the original value through
// preserves the identity, handlers and inherited style of an omitted branch.
fn map<F>(e: Element) { return F(e); }
fn when<F>(e: Element, condition: bool) -> Element {
    if condition { F(e) } else { e }
}
fn when_else<Yes, No>(e: Element, condition: bool) -> Element {
    if condition { Yes(e) } else { No(e) }
}
fn when_some<T, F>(e: Element, option: const T?) -> Element {
    guard option else { return e; }
    F(e, option)
}
fn when_none<T, F>(e: Element, option: const T?) -> Element {
    if option { e } else { F(e) }
}

// Each callback may add siblings at its parent and descendants below
// nodes created by that callback. A previous iteration's subtree is closed.
struct ChildScope { first: i64, parent: i64 }
fn accepts_child(scope: ChildScope, parent: i64) -> bool {
    scope.first == 0 || parent == scope.parent || parent >= scope.first
}
fn writable_record(ui: Elements&, parent: i64) -> bool {
    if ui.failed || parent < 0 || parent >= ui.records.len || !ui.scope.accepts_child(parent) {
        ui.failed = true;
        return false;
    }
    true
}
fn child_group<F>(ui: Elements&, parent: i64) -> bool {
    if !ui.writable_record(parent) { return false; }
    let outer = ui.scope;
    ui.scope = ChildScope { ui.records.len, parent };
    defer { ui.scope = outer; }
    F(&ui, parent);
    !ui.failed
}
fn when<F>(ui: Elements&, parent: i64, condition: bool) -> bool {
    if !condition { return !ui.failed; }
    ui.child_group(parent, F)
}
fn when_else<Yes, No>(ui: Elements&, parent: i64, condition: bool) -> bool {
    if condition { ui.child_group(parent, Yes) } else { ui.child_group(parent, No) }
}
fn when_some<T, F>(ui: Elements&, parent: i64, option: const T?) -> bool {
    guard option else { return !ui.failed; }
    ui.child_group(parent) { draft, index => F(&draft, index, option); }
}
fn when_none<T, F>(ui: Elements&, parent: i64, option: const T?) -> bool {
    if option { return !ui.failed; }
    ui.child_group(parent, F)
}
fn children(ui: Elements&, parent: i64, items: const Element[:]) -> bool {
    ui.child_group(parent) { draft, index =>
        for item in items {
            if draft.child(index, item) < 0 { break; }
        }
    }
}
fn children(ui: Elements&, parent: i64, item: const Element?) -> bool {
    if !ui.writable_record(parent) { return false; }
    guard item else { return true; }
    ui.child(parent, item) >= 0
}
fn children<T, F>(ui: Elements&, parent: i64, items: const T[:]) -> bool {
    if items.len == 0 { return ui.writable_record(parent); }
    for i in items.len {
        let ok = ui.child_group(parent) { draft, index => F(&draft, index, i, items[i]); };
        if !ok { return false; }
    }
    true
}
