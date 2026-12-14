namespace kgpui;
import std;
import dictionary;

struct ActionDispatchResult {
    handled: bool,
    stopped: bool,
    redraw:  bool,
    invoked: i64,
}

fn valid_key_context(text: const u8[:]) -> bool {
    if text.len == 0 { return true; }
    var probe = KeyContexts { .. };
    probe.push_context(text)
}

fn set_key_context(tree: Tree&, index: i64, text: const u8[:]) -> bool {
    if index < 0 || index >= tree.nodes.len || !valid_key_context(text) { return false; }
    if text.len == 0 {
        tree.nodes[index].context_start = 0;
        tree.nodes[index].context_end = 0;
        return true;
    }
    let start = tree.context_bytes.len;
    tree.context_bytes.append(text);
    tree.nodes[index].context_start = start;
    tree.nodes[index].context_end = tree.context_bytes.len;
    true
}

fn valid_action_listener(h: ActionListener) -> bool {
    h.action > 0 && h.action <= 9007199254740991 &&
        h.handler > 0 && h.handler <= 9007199254740991 &&
        h.next == -1
}

fn attach_action_listener(tree: Tree&, h: ActionListener) -> bool {
    let i = h.owner;
    if i < 0 || i >= tree.nodes.len || !h.valid_action_listener() { return false; }
    let k = tree.action_listeners.len;
    tree.action_listeners.push(h);
    let prior = tree.nodes[i].action_tail;
    if prior < 0 { tree.nodes[i].action_head = k; }
    else { tree.action_listeners[prior].next = k; }
    tree.nodes[i].action_tail = k;
    true
}

fn focus_path(tree: Tree&, target: i64, out: i64[>..<]&) -> bool {
    out.clear();
    if tree.nodes.len == 0 { return false; }
    let scope = tree.current_scope();
    var index = -1;
    if target > 0 {
        let found = tree.ids.get(target);
        if found {
            let candidate: i64 = found;
            if candidate >= 0 && candidate < tree.nodes.len && tree.nodes[candidate].active && !tree.nodes[candidate].hidden {
                index = candidate;
            }
        }
    }
    if index < 0 {
        let fallback = if scope < 0 { 0 } else { scope };
        if fallback >= 0 && fallback < tree.nodes.len && tree.nodes[fallback].active && !tree.nodes[fallback].hidden {
            index = fallback;
        } else {
            return false;
        }
    }
    while index >= 0 {
        let n = tree.nodes[index];
        if n.hidden || !n.active { out.clear(); return false; }
        out.push(index);
        if index == scope { break; }
        index = n.parent;
    }
    // Reverse to outer -> inner order.
    for i in out.len / 2 {
        let tmp = out[i];
        out[i] = out[out.len - 1 - i];
        out[out.len - 1 - i] = tmp;
    }
    out.len > 0
}

// Derive the active KeyContexts stack from the focused ancestor path.
// Preserves stack.version when the effective context layers are unchanged
// so pending multi-stroke keymap chords do not reset spuriously.
fn build_key_contexts(tree: Tree&, focus: i64, out: KeyContexts&) -> bool {
    var path: i64[>..<] = [];
    let ok = tree.focus_path(focus, path);
    var layers: i64[>..<] = [];
    if ok {
        for idx in path {
            let n = tree.nodes[idx];
            if n.context_end > n.context_start { layers.push(idx); }
        }
    }
    var unchanged = layers.len == out.layers.len;
    if unchanged {
        for i in layers.len {
            let n = tree.nodes[layers[i]];
            let slice = tree.context_bytes[n.context_start..n.context_end];
            let start = out.layers[i].offset;
            let stop = if i + 1 < out.layers.len { out.layers[i + 1].offset } else { out.bytes.len };
            if out.bytes[start..stop] != slice { unchanged = false; break; }
        }
    }
    if unchanged { return true; }
    out.layers.clear();
    out.tags.clear();
    out.bytes.clear();
    if layers.len == 0 {
        out.version++;
        return true;
    }
    for idx in layers {
        let n = tree.nodes[idx];
        if !out.push_context(tree.context_bytes[n.context_start..n.context_end]) { return false; }
    }
    true
}

struct ActionCall { handler: i64, owner_id: i64, phase: Phase }

// Dispatch a semantic action along the active focus path: Capture (outer -> inner),
// then Bubble (inner -> outer). Collects handlers before invocation for snapshot safety.
fn dispatch_action<F>(tree: Tree&, target: i64, action: i64) -> ActionDispatchResult {
    var result = ActionDispatchResult { .. };
    if action <= 0 { return result; }
    var path: i64[>..<] = [];
    if !tree.focus_path(target, path) { return result; }
    var calls: ActionCall[>..<] = [];
    for idx in path {
        let n = tree.nodes[idx];
        if n.interactive && !n.enabled { continue; }
        var k = n.action_head;
        while k >= 0 {
            let h = tree.action_listeners[k];
            if h.action == action && h.phase == Phase.Capture {
                calls.push(ActionCall { h.handler, n.id, Phase.Capture });
            }
            k = h.next;
        }
    }
    var i = path.len;
    while i > 0 {
        i--;
        let n = tree.nodes[path[i]];
        if n.interactive && !n.enabled { continue; }
        var k = n.action_head;
        while k >= 0 {
            let h = tree.action_listeners[k];
            if h.action == action && h.phase == Phase.Bubble {
                calls.push(ActionCall { h.handler, n.id, Phase.Bubble });
            }
            k = h.next;
        }
    }
    for call in calls {
        result.invoked++;
        result.handled = true;
        let reply: EventReply = F(call.handler, call.owner_id, call.phase);
        if reply.redraw { result.redraw = true; }
        if reply.stop { result.stopped = true; break; }
    }
    result
}
