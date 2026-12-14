namespace kgpui;
import dictionary;
fn subscribe_view<S, T, E, G>(events: ViewEvents<S, T, E>&, app: App<G>&, sources: Store<S>&, sender: Entity<S>, targets: Store<T>&, view: View<T>) -> i64 {
    if !sources.alive(sender) || !app.attached(targets, view) { return 0; }
    events.bind_listener(sender, view)
}
fn notify_view<G, T>(app: App<G>&, store: Store<T>&, view: View<T>) -> bool {
    app.attached(store, view) && store.notify(view.model) && app.request_frame(view.owner)
}
fn deliver_views<S, T, E, G, F>(events: ViewEvents<S, T, E>&, app: App<G>&, sources: Store<S>&, targets: Store<T>&) -> i64 {
    if events.draining { return 0; }
    events.draining = true;
    let count = events.queue.len;
    defer { events.draining = false; }
    defer events.prune_views(app, sources, targets);
    defer consume_deliveries(events.queue, count);
    var committed = 0;
    for i in count {
        let message = events.queue[i];
        let item = events.view_binding(message.token);
        if item.sender.generation == 0 { continue; }
        let view = item.view;
        let sender = item.sender;
        if !sources.alive(sender) || !app.attached(targets, view) {
            let removed = events.unsubscribe_view(message.token);
            continue;
        }
        let before = targets.entries[view.model.slot];
        var value = before.value;
        F(&value, sender, message.payload, message.token);
        if !sources.alive(sender) || !app.attached(targets, view) || !events.views.contains(message.token) { continue; }
        if targets.commit_change(view.model, before.writes, value) {
            let dirty = app.request_frame(view.owner);
            committed++;
        }
    }
    committed
}

// Compact dead and detached listeners once per batch, preserving order.
fn prune_views<S, T, E, G>(events: ViewEvents<S, T, E>&, app: App<G>&, sources: Store<S>&, targets: Store<T>&) {
    var n = 0;
    for i in events.tokens.len {
        let token = events.tokens[i];
        let item = events.view_binding(token);
        if item.sender.generation == 0 { continue; }
        if sources.alive(item.sender) && app.attached(targets, item.view) {
            events.tokens[n] = token;
            n++;
        } else { let removed = events.unsubscribe_view(token); }
    }
    events.tokens.resize(n, 0);
}
