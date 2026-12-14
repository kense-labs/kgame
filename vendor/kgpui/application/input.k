namespace kgpui;

// Adapter boundary. Coordinates are logical pixels; the adapter translates
// device units and platform key identifiers before calling the use case.
enum WindowInput {
    Pointer { x: f32, y: f32, down: bool, up: bool, clicks: i64 = 1, modifiers: i64 = 0 },
    Auxiliary { x: f32, y: f32, button: PointerButton, down: bool, clicks: i64 = 1, modifiers: i64 = 0 },
    Wheel { delta: f32, modifiers: i64 = 0 },
    Key { code: i64, modifiers: i64, down: bool, repeat: bool, tab: bool, reverse: bool, activate: bool },
    Blur,
}
struct InputBatch { before: State, cursor: Point, changed: bool, blurred: bool }
fn begin_input(state: State, cursor: Point, actions: i64[>..<]&) -> InputBatch {
    actions.clear();
    InputBatch { state, cursor, false, false }
}
// One ordered batch per frame. Dispatch eagerly so later keys resolve in
// the focus scope selected by earlier pointer events.
fn route(batch: InputBatch&, tree: Tree&, state: State&, event: WindowInput, bindings: const Binding[:], actions: i64[>..<]&) {
    if batch.blurred { return; }
    var input = Input { .. };
    match event {
        Pointer p => {
            batch.cursor = Point { p.x, p.y };
            input.down = p.down;
            input.up = p.up;
        },
        Auxiliary p => { batch.cursor = Point { p.x, p.y }; },
        Wheel w => {
            let moved = tree.scroll_at(batch.cursor.x, batch.cursor.y, w.delta);
            batch.changed = batch.changed || moved;
        },
        Key k => {
            if k.activate { batch.changed = true; }
            if !k.down { return; }
            let action = tree.resolve(state.focus, k.code, k.modifiers, bindings);
            if action != 0 { actions.push(action); return; }
            input.tab = k.tab;
            input.reverse = k.reverse;
            input.activate = k.activate && !k.repeat;
        },
        Blur => {
            batch.blurred = true;
            batch.cursor = Point { -1, -1 };
            input.cancel = true;
        },
    }
    input.x = batch.cursor.x;
    input.y = batch.cursor.y;
    let id = dispatch(state, tree.targets, input, tree.tab_order);
    if id != 0 { actions.push(id); }
    if input.tab { tree.reveal(state.focus); batch.changed = true; }
}
fn end_input(batch: InputBatch, tree: Tree&, state: State&, actions: const i64[:]) -> bool {
    if !batch.blurred { let refresh = dispatch(state, tree.targets, Input { x: batch.cursor.x, y: batch.cursor.y, .. }); }
    let before = batch.before;
    batch.changed || actions.len > 0 || before.focus != state.focus || before.hover != state.hover ||
        before.capture != state.capture || before.keyboard != state.keyboard
}

enum CursorHideMode { Never, OnTyping, OnTypingAndAction }
enum CursorSignal { Motion, Blur, Typing, KeyboardAction }
struct CursorPolicy { mode: CursorHideMode = CursorHideMode.Never, hidden: bool }
fn observe_cursor(policy: CursorPolicy&, signal: CursorSignal) {
    match signal {
        Motion => { policy.hidden = false; },
        Blur => { policy.hidden = false; },
        Typing => { match policy.mode { Never => {}, _ => { policy.hidden = true; } } },
        KeyboardAction => { match policy.mode { OnTypingAndAction => { policy.hidden = true; }, _ => {} } },
    }
}
