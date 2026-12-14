namespace kgpui;

// One emitter belongs to one publisher. Unlike observe(), event delivery
// preserves multiplicity and order. Listener ids are never reused.
struct Listener<T> { token: i64, entity: Entity<T> }
struct Delivery<E> { token: i64, payload: E }
root struct Emitter<T, E> {
    serial: i64, listeners: Listener<T>[>..<], queue: Delivery<E>[>..<], draining: bool,
}
fn subscribe<T, E>(bus: Emitter<T, E>&, store: Store<T>&, entity: Entity<T>) -> i64 {
    if !store.alive(entity) { return 0; }
    bus.serial++;
    bus.listeners.push(Listener<T> { bus.serial, entity });
    bus.serial
}
// Appending monotone tokens and removing in order keeps this array sorted.
fn listener_index<T, E>(bus: Emitter<T, E>&, token: i64) -> i64 {
    var low = 0;
    var high = bus.listeners.len;
    while low < high {
        let mid = low + (high - low) / 2;
        if bus.listeners[mid].token < token { low = mid + 1; } else { high = mid; }
    }
    if low < bus.listeners.len && bus.listeners[low].token == token { return low; }
    -1
}
fn unsubscribe<T, E>(bus: Emitter<T, E>&, token: i64) -> bool {
    let i = bus.listener_index(token);
    if i < 0 { return false; }
    for j in i + 1..bus.listeners.len { bus.listeners[j - 1] = bus.listeners[j]; }
    let removed = bus.listeners.pop();
    true
}
fn emit<T, E>(bus: Emitter<T, E>&, event: E) {
    for listener in bus.listeners { bus.queue.push(Delivery<E> { listener.token, event }); }
}
// Only dispatch the batch present at entry. A subscriber may unsubscribe,
// emit or replace its entity during a callback without invalidating traversal.
fn deliver<T, E, F>(bus: Emitter<T, E>&, store: Store<T>&) -> i64 {
    if bus.draining { return 0; }
    bus.draining = true;
    let count = bus.queue.len;
    defer { bus.draining = false; }
    defer consume_deliveries(bus.queue, count);
    var committed = 0;
    for i in count {
        let message = bus.queue[i];
        let index = bus.listener_index(message.token);
        if index < 0 { continue; }
        let target = bus.listeners[index].entity;
        if !store.alive(target) { let removed = bus.unsubscribe(message.token); continue; }
        let before = store.entries[target.slot];
        var model = before.value;
        F(&model, message.payload);
        if store.commit_change(target, before.writes, model) { committed++; }
    }
    committed
}
fn consume_deliveries<E>(queue: Delivery<E>[>..<]&, count: i64) {
    for i in count..queue.len { queue[i - count] = queue[i]; }
    queue.resize(queue.len - count, default<Delivery<E>>());
}
