namespace kgpui;
import dictionary;
import math;

struct Key { code: i64, modifiers: i64 }
struct Shortcut { scope: i64, keys: const Key[:], action: i64 }
struct Chord {
    focus:  i64, scope: i64, deadline: f64, deferred: i64,
    prefix: Key[>..<],
}
struct Resolution { action: i64, pending: bool, consumed: bool }

fn clear_chord(c: Chord&) {
    c.prefix.clear();
    c.deferred = 0;
}
fn expire(c: Chord&, tree: Tree&, focus: i64, now: f64) -> i64 {
    if c.prefix.len == 0 { return 0; }
    if focus != c.focus || tree.current_scope() != c.scope {
        c.clear_chord();
        return 0;
    }
    if now < c.deadline { return 0; }
    let action = c.deferred;
    c.clear_chord();
    action
}
fn begins(sequence: const Key[:], prefix: const Key[:]) -> bool {
    if sequence.len < prefix.len { return false; }
    for i in prefix.len {
        if sequence[i].code != prefix[i].code || sequence[i].modifiers != prefix[i].modifiers { return false; }
    }
    true
}

// Call expire before dispatching new input. Retry an unmatched continuation
// as the first key of a fresh chord. A delayed exact match fires on timeout.
fn stroke(c: Chord&, tree: Tree&, focus: i64, key: Key, bindings: const Shortcut[:], now: f64, timeout: f64) -> Resolution {
    if c.focus != focus || c.scope != tree.current_scope() || now >= c.deadline { c.clear_chord(); }
    c.scope = tree.current_scope();
    c.focus = focus;
    var start = c.scope;
    let found = tree.ids.get(focus);
    if found && tree.nodes[found].active { start = found; }
    loop {
        c.prefix.push(key);
        var index = start;
        loop {
            let scope = if index < 0 { 0 } else { tree.nodes[index].id };
            var exact = 0;
            var longer = false;
            for b in bindings {
                if b.scope != scope || !begins(b.keys, c.prefix) { continue; }
                if b.keys.len == c.prefix.len { exact = b.action; }
                else { longer = true; }
            }
            if longer {
                c.deadline = now + max(0.0, timeout);
                c.deferred = exact;
                return Resolution { 0, true, true };
            }
            if exact != 0 {
                c.clear_chord();
                return Resolution { exact, false, true };
            }
            if index < 0 || index == c.scope { break; }
            index = tree.nodes[index].parent;
        }
        let retry = c.prefix.len > 1;
        c.clear_chord();
        if !retry { return Resolution { .. }; }
    }
}

struct Drag {
    source: i64, origin_x: f32, origin_y: f32, active: bool,
}
enum Gesture {
    None,
    Click { id: i64 },
    Start { source: i64 },
    Move { source: i64, over: i64, dx: f32, dy: f32 },
    Drop { source: i64, over: i64 },
    Cancel { source: i64 },
}
fn gesture(drag: Drag&, state: State&, targets: const Target[:], event: Input, threshold: f32) -> Gesture {
    let source = drag.source;
    let action = dispatch(state, targets, event);
    if event.cancel {
        drag = Drag { .. };
        if source != 0 { return Gesture.Cancel { source }; }
        return Gesture.None;
    }
    if event.down {
        drag = Drag { state.capture, event.x, event.y, false };
    }
    if source != 0 && !event.down {
        var live = false;
        for t in targets { if t.id == source && t.enabled { live = true; break; } }
        if !live || (!event.up && state.capture != source) {
            drag = Drag { .. };
            return Gesture.Cancel { source };
        }
        let dx = event.x - drag.origin_x;
        let dy = event.y - drag.origin_y;
        let start = !drag.active && dx * dx + dy * dy >= threshold * threshold && (dx != 0 || dy != 0);
        if start { drag.active = true; }
        if event.up {
            let active = drag.active;
            drag = Drag { .. };
            if active {
                if state.hover == 0 { return Gesture.Cancel { source }; }
                return Gesture.Drop { source, state.hover };
            }
        } else if start { return Gesture.Start { source }; }
        else if drag.active { return Gesture.Move { source, state.hover, dx, dy }; }
    }
    if action != 0 { return Gesture.Click { action }; }
    Gesture.None
}
