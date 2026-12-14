namespace kgpui;
import math;

fn press_semantic(s: Semantics&, target: SemanticTarget, state: State&) -> i64 {
    let i = s.actionable(target);
    if i < 0 { return 0; }
    let n = s.nodes[i];
    if !kgpui::pressable(n.role) { return 0; }
    if n.focusable { state.focus = n.id; state.keyboard = true; s.focus = n.id; }
    n.id
}
// Host offsets are UTF-16. Validate them before altering text or undo history.
fn edit_semantic(s: Semantics&, target: SemanticTarget, e: Editor&, text: const u8[:], anchor: i64, cursor: i64) -> bool {
    let i = s.actionable(target);
    if i < 0 { return false; }
    let n = s.nodes[i];
    if !kgpui::editable(n.role) || n.revision != e.revision || e.text != s.bytes[n.value..n.end] { return false; }
    e.replace_utf16(text, anchor, cursor)
}

fn focus_semantic(s: Semantics&, target: SemanticTarget, state: State&) -> bool {
    let i = s.actionable(target);
    if i < 0 || !s.nodes[i].focusable { return false; }
    s.focus = target.id;
    state.focus = target.id;
    state.keyboard = true;
    true
}

enum AccessibleAction { Press, Focus, Value, Select, Increment, Decrement, Number }
fn numeric_action(kind: AccessibleAction) -> bool {
    kind == AccessibleAction.Increment || kind == AccessibleAction.Decrement || kind == AccessibleAction.Number
}
struct AccessibleRequest {
    target: SemanticTarget, kind: AccessibleAction, start: i64, end: i64, range: Utf16Range, number: f64 = 0,
}
fn accepts_accessible(node: SemanticNode, kind: AccessibleAction) -> bool {
    if !node.enabled || node.busy { return false; }
    match kind {
        Press => pressable(node.role),
        Focus => node.focusable,
        Value => editable(node.role),
        Select => editable(node.role),
        _ => node.adjustable(),
    }
}
// Stage mutations for the owning control, whose data may have changed
// since publication. Press and focus are applied immediately.
fn dispatch_accessible(s: Semantics&, state: State&, actions: i64[>..<]&, requests: const AccessibleRequest[:], edits: AccessibleRequest[>..<]&) -> i64 {
    var count = 0;
    for event in requests {
        let i = s.actionable(event.target);
        if i < 0 || !accepts_accessible(s.nodes[i], event.kind) { continue; }
        if event.kind == AccessibleAction.Number && !is_finite(event.number) { continue; }
        match event.kind {
            Press => {
                let action = s.press_semantic(event.target, state);
                if action > 0 { actions.push(action); count++; }
            },
            Focus => { if s.focus_semantic(event.target, state) { count++; } },
            _ => { edits.push(event); count++; },
        }
    }
    count
}
fn apply_accessible_edits(s: Semantics&, id: i64, e: Editor&, edits: AccessibleRequest[>..<]&, bytes: const u8[:]) -> bool {
    if id <= 0 { return false; }
    var replacement = -1;
    var range = Utf16Range { .. };
    for i in edits.len {
        let event = edits[i];
        if event.target.id != id || event.target.generation != s.generation { continue; }
        if event.kind != AccessibleAction.Select && event.kind != AccessibleAction.Value { continue; }
        edits[i].target.id = 0;
        if event.kind == AccessibleAction.Value {
            replacement = i;
            range = Utf16Range { .. };
        } else if event.kind == AccessibleAction.Select { range = event.range; }
    }
    if replacement < 0 && range.absent() { return false; }
    let target = SemanticTarget { s.generation, id };
    if replacement >= 0 {
        let event = edits[replacement];
        if event.start < 0 || event.end < event.start || event.end > bytes.len { return false; }
        let value = bytes[event.start..event.end];
        if range.absent() {
            let units = utf16_length(value);
            range = Utf16Range { units, units };
        }
        return s.edit_semantic(target, e, value, range.anchor, range.cursor);
    }
    let i = s.actionable(target);
    if i < 0 { return false; }
    let n = s.nodes[i];
    s.edit_semantic(target, e, s.bytes[n.value..n.end], range.anchor, range.cursor)
}

// Process each request once, clamping after every operation. A stale
// value consumes its requests so they cannot revive if it changes back.
fn apply_accessible_number(s: Semantics&, id: i64, current: f64, edits: AccessibleRequest[>..<]&) -> f64, bool {
    if id <= 0 { return current, false; }
    let index = s.actionable(SemanticTarget { s.generation, id });
    let valid = index >= 0 && s.nodes[index].adjustable() && s.nodes[index].aria.number == current;
    var value = current;
    for i in edits.len {
        let event = edits[i];
        if event.target.id != id || !numeric_action(event.kind) { continue; }
        edits[i].target.id = 0;
        if !valid || event.target.generation != s.generation { continue; }
        let a = s.nodes[index].aria;
        if event.kind == AccessibleAction.Number {
            if is_finite(event.number) { value = a.bounded_number(value, event.number); }
        } else {
            value = a.step_number(value, event.kind == AccessibleAction.Increment);
        }
    }
    return value, valid && value != current;
}
