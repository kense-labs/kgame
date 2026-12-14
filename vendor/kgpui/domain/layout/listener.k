namespace kgpui;
enum PointerButton { None, Primary, Middle, Secondary, Other }
enum EventKind { PointerDown, PointerUp, PointerMove, Scroll, KeyDown, KeyUp, Click, Enter, Leave, FocusIn, FocusOut }

// Listener IDs belong to the consumer. Links and owners are local to a
// single committed tree, including when stable element IDs are reused.
struct EventListener {
    owner:   i64, id: i64, kind: EventKind, phase: Phase, button: PointerButton,
    outside: bool, next: i64 = -1,
}
struct ActionListener {
    owner: i64, action: i64, handler: i64, phase: Phase = Phase.Bubble, next: i64 = -1,
}
struct DragSource { kind: i64, payload: i64, handler: i64 }
struct DropTarget { kind: i64, drop_handler: i64, move_handler: i64 }
fn pointer_event(kind: EventKind) -> bool {
    match kind { KeyDown => false, KeyUp => false, FocusIn => false, FocusOut => false, _ => true }
}
fn valid_listener(h: EventListener) -> bool {
    if h.id <= 0 || h.id > 9007199254740991 { return false; }
    let mouse = h.kind == EventKind.PointerDown || h.kind == EventKind.PointerUp;
    if h.outside { return mouse && h.phase == Phase.Capture; }
    if !mouse && h.button != PointerButton.None { return false; }
    if h.kind == EventKind.Enter || h.kind == EventKind.FocusIn { return h.phase == Phase.Capture; }
    if h.kind == EventKind.Leave || h.kind == EventKind.FocusOut { return h.phase == Phase.Bubble; }
    true
}
fn attach_listener(tree: Tree&, h: EventListener) -> bool {
    let i = h.owner;
    if i < 0 || i >= tree.nodes.len || !h.valid_listener() || h.next != -1 { return false; }
    let k = tree.listeners.len;
    tree.listeners.push(h);
    if h.outside { tree.outside.push(k); return true; }
    if pointer_event(h.kind) && !tree.nodes[i].interactive { tree.interact(i, false, true); }
    let prior = tree.nodes[i].listener_tail;
    if prior < 0 { tree.nodes[i].listener_head = k; }
    else { tree.listeners[prior].next = k; }
    tree.nodes[i].listener_tail = k;
    true
}
fn matches_listener(h: EventListener, kind: EventKind, phase: Phase, button: PointerButton) -> bool {
    h.kind == kind && h.phase == phase && (h.button == PointerButton.None || h.button == button)
}
