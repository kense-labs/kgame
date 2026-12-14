namespace kgpui;

// Return one activation ID or zero. An inert top layer still blocks clicks.
fn dispatch(state: State&, targets: const Target[:], event: Input, order: const i64[:] = []) -> i64 {
    if event.cancel { state = State { .. }; return 0; }
    var hit = 0;
    var hitFocus = 0;
    var current = -1;
    var captured = false;
    var pressed_control = 0;
    var hit_control = 0;
    for i in targets.len {
        let t = targets[i];
        if t.focusable && t.id == state.focus { current = i; }
        if t.enabled && t.id == state.capture { captured = true; pressed_control = t.control; }
        if inside(t.bounds, event.x, event.y) {
            hit = if t.enabled { t.id } else { 0 };
            hit_control = if t.enabled { t.control } else { 0 };
            hitFocus = if t.focusable { t.id } else if t.enabled { t.focus_owner } else { 0 };
        }
    }
    state.hover = hit;
    if !captured { state.capture = 0; }
    if current < 0 { state.focus = 0; }
    if event.down {
        state.keyboard = false;
        state.capture = hit;
        state.focus = hitFocus;
    }
    if event.up {
        let pressed = state.capture;
        state.capture = 0;
        if pressed != 0 && pressed == hit { return hit; }
        // A press can cross decorations within the same enclosing control.
        if pressed != 0 && pressed_control != 0 && pressed_control == hit_control { return pressed_control; }
    }
    if event.tab && !event.down {
        state.keyboard = true;
        let next = adjacent_tab(targets, current, event.reverse, order);
        if next != 0 { state.focus = next; }
    }
    if event.activate {
        state.keyboard = true;
        for t in targets {
            if t.id == state.focus && t.enabled { return t.id; }
        }
    }
    0
}
