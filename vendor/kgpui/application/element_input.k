namespace kgpui;
import dictionary;

struct ListenerCall { id: i64, owner: i64 }
// An outside listener observes physical coordinates during capture, even
// when a different node owns pointer capture. Collect calls before invoking
// user code so registration cannot extend the current dispatch.
fn dispatch_listeners<F>(tree: Tree&, signal: RoutedEvent, actions: i64[>..<]&) -> EventReply {
    var result = EventReply { .. };
    let found = tree.ids.get(signal.current);
    guard found else { return result; }
    let index: i64 = found;
    let node = tree.nodes[index];
    if !node.active || node.hidden { return result; }
    var calls: ListenerCall[>..<] = [];
    if signal.phase == Phase.Capture && (signal.kind == EventKind.PointerDown || signal.kind == EventKind.PointerUp) &&
        (index == 0 || index == tree.current_scope()) {
        for k in tree.outside {
            let h = tree.listeners[k];
            let n = tree.nodes[h.owner];
            if !n.active || n.hidden || (n.interactive && !n.enabled) || !h.matches_listener(signal.kind, signal.phase, signal.button) { continue; }
            let visible = intersection(n.mask, n.bounds);
            if !inside(visible, signal.position.x, signal.position.y) { calls.push(ListenerCall { h.id, n.id }); }
        }
    }
    if !node.interactive || node.enabled {
        var k = node.listener_head;
        while k >= 0 {
            let h = tree.listeners[k];
            if h.matches_listener(signal.kind, signal.phase, signal.button) { calls.push(ListenerCall { h.id, node.id }); }
            k = h.next;
        }
    }
    var e = signal;
    for call in calls {
        e.current = call.owner;
        let reply = F(call.id, e);
        if reply.action > 0 { actions.push(reply.action); }
        if reply.redraw { result.redraw = true; }
        if reply.prevent { result.prevent = true; e.prevented = true; }
        if reply.stop { result.stop = true; break; }
    }
    result
}
fn route_element_input<F>(batch: InputBatch&, tree: Tree&, state: State&, input: WindowInput, bindings: const Binding[:], actions: i64[>..<]&) -> bool {
    batch.route_input(tree, state, input, bindings, actions) { signal =>
        tree.dispatch_listeners(signal, actions) { listener, event => F(listener, event) }
    }
}
