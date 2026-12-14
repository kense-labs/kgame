namespace kgpui;
import dictionary;

// One pair of stores per channel. Listener tokens are scoped
// to the channel. The subscriber can belong to a different typed store.
struct ViewBinding<S, T> { sender: Entity<S>, view: View<T>, prev: i64, next: i64 }
struct ViewChain { first: i64, last: i64 }
root struct ViewEvents<S, T, E> {
    serial: i64, draining: bool, tokens: i64[>..<], queue: Delivery<E>[>..<],
    chains: dictionary<i64, ViewChain>,
    views:  dictionary<i64, ViewBinding<S, T>>,
}
fn bind_listener<S, T, E>(events: ViewEvents<S, T, E>&, sender: Entity<S>, view: View<T>) -> i64 {
    if sender.generation <= 0 || view.revision <= 0 || events.serial == 9223372036854775807 { return 0; }
    events.serial++;
    let token = events.serial;
    events.tokens.push(token);
    let chain: ViewChain& = events.chains.get_or_insert(sender.slot, ViewChain { .. });
    let last = chain.last;
    if last == 0 { chain.first = token; }
    else {
        let prev = events.views.get(last);
        if prev { prev.next = token; }
    }
    chain.last = token;
    let added = events.views.insert(token, ViewBinding<S, T> { sender, view, last, 0 });
    assert(added);
    token
}
fn unsubscribe_view<S, T, E>(events: ViewEvents<S, T, E>&, token: i64) -> bool {
    let item = events.view_binding(token);
    if item.sender.generation == 0 { return false; }
    block {
        let chain = events.chains.get(item.sender.slot);
        guard chain else { return false; }
        if item.prev == 0 { chain.first = item.next; }
        else {
            let prev = events.views.get(item.prev);
            if prev { prev.next = item.next; }
        }
        if item.next == 0 { chain.last = item.prev; }
        else {
            let next = events.views.get(item.next);
            if next { next.prev = item.prev; }
        }
    }
    if item.prev == 0 && item.next == 0 { let removed = events.chains.remove(item.sender.slot); }
    events.views.remove(token)
}
fn emit_from<S, T, E>(events: ViewEvents<S, T, E>&, sources: Store<S>&, sender: Entity<S>, payload: E) -> bool {
    if !sources.alive(sender) { return false; }
    let start = events.queue.len;
    let chain = events.chains.get(sender.slot);
    guard chain else { return false; }
    var token = chain.first;
    while token != 0 {
        let binding = events.views.get(token);
        guard binding else { break; }
        if binding.sender.generation == sender.generation {
            events.queue.push(Delivery<E> { token, payload });
        }
        token = binding.next;
    }
    events.queue.len > start
}
// Snapshot both handles before a callback can mutate the subscription table.
fn view_binding<S, T, E>(events: ViewEvents<S, T, E>&, token: i64) -> ViewBinding<S, T> {
    let item = events.views.get(token);
    guard item else { return ViewBinding<S, T> { .. }; }
    ViewBinding<S, T> { item.sender, item.view, item.prev, item.next }
}
