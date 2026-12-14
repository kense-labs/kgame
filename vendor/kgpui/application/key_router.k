namespace kgpui;
import std;

// A zero action delivers the original stroke to the caller. A positive
// action replaces one or more strokes. Deliveries are appended in order.
struct KeyDelivery { key: Key, action: i64 }
root struct KeyRouter {
    owner: Entity<Window>, focus: i64, context_version: i64, map_version: i64,
    timer: i64, deadline: i64, remaining: i64, paused: bool, prefix: Key[>..<],
}
fn reset_keys<G>(app: App<G>&, router: KeyRouter&) {
    if router.timer != 0 { let removed = app.cancel_timer(router.timer); }
    router.prefix.clear();
    router.timer = 0;
    router.deadline = 0;
    router.paused = false;
    router.remaining = 0;
}
fn check_keys<G>(app: App<G>&, router: KeyRouter&, owner: Entity<Window>, focus: i64, map: Keymap&, stack: KeyContexts&) -> bool {
    let live = valid(app.entries, owner) && !app.stopped;
    if !live || router.owner != owner || router.focus != focus || router.map_version != map.version || router.context_version != stack.version {
        app.reset_keys(router);
    }
    router.owner = owner;
    router.focus = focus;
    router.map_version = map.version;
    router.context_version = stack.version;
    live
}
fn pause_keys<G>(app: App<G>&, router: KeyRouter&, now_ms: i64) -> bool {
    if router.paused || router.timer == 0 || now_ms < 0 || now_ms >= router.deadline || !valid(app.entries, router.owner) { return false; }
    if !app.cancel_timer(router.timer) { return false; }
    router.remaining = router.deadline - now_ms;
    router.paused = true;
    router.timer = 0;
    true
}
fn resume_keys<G>(app: App<G>&, router: KeyRouter&, now_ms: i64, wake_action: i64) -> bool {
    if !router.paused || now_ms < 0 || wake_action <= 0 || now_ms > 9223372036854775807 - router.remaining || !valid(app.entries, router.owner) { return false; }
    router.deadline = now_ms + router.remaining;
    router.timer = app.schedule(router.owner, router.deadline, wake_action);
    router.paused = false;
    router.remaining = 0;
    true
}
// Replay the longest complete prefix. Without a match pass through its
// first key and retry the suffix. The loop always consumes at least one.
fn replay_keys(router: KeyRouter&, map: Keymap&, stack: KeyContexts&, out: KeyDelivery[>..<]&) {
    var matches = KeyMatches { .. };
    var start = 0;
    while start < router.prefix.len {
        var end = router.prefix.len;
        var action = 0;
        while end > start {
            map.matches_for(stack, router.prefix[start..end], matches);
            if matches.exact.len > 0 { action = map.rules[matches.exact[0].index].action; break; }
            end--;
        }
        if action == 0 { end = start + 1; }
        out.push(KeyDelivery { router.prefix[end - 1], action });
        start = end;
    }
}
fn expire_keys<G>(app: App<G>&, router: KeyRouter&, owner: Entity<Window>, focus: i64, map: Keymap&, stack: KeyContexts&, now_ms: i64, out: KeyDelivery[>..<]&) -> bool {
    if !app.check_keys(router, owner, focus, map, stack) || router.prefix.len == 0 || router.paused || now_ms < router.deadline { return false; }
    router.replay_keys(map, stack, out);
    app.reset_keys(router);
    true
}
fn route_key<G>(app: App<G>&, router: KeyRouter&, owner: Entity<Window>, focus: i64, map: Keymap&, stack: KeyContexts&, key: Key, now_ms: i64, wake_action: i64, out: KeyDelivery[>..<]&, timeout_ms: i64 = 1000) -> bool {
    if now_ms < 0 || timeout_ms <= 0 || now_ms > 9223372036854775807 - timeout_ms || wake_action <= 0 { return false; }
    let expired = app.expire_keys(router, owner, focus, map, stack, now_ms, out);
    if !valid(app.entries, owner) || app.stopped { return false; }
    var matches = KeyMatches { .. };
    loop {
        router.prefix.push(key);
        map.matches_for(stack, router.prefix, matches);
        if matches.pending {
            if router.timer > 0 { let removed = app.cancel_timer(router.timer); }
            router.deadline = now_ms + timeout_ms;
            router.timer = app.schedule(owner, router.deadline, wake_action);
            router.paused = false;
            router.remaining = 0;
            return true;
        }
        if matches.exact.len > 0 {
            out.push(KeyDelivery { key, map.rules[matches.exact[0].index].action });
            app.reset_keys(router);
            return true;
        }
        let last = router.prefix.pop();
        if router.prefix.len == 0 { out.push(KeyDelivery { key, 0 }); return true; }
        router.replay_keys(map, stack, out);
        app.reset_keys(router);
    }
}

fn flush_keys(delivered: const KeyDelivery[:], replay: Key[>..<]&, actions: i64[>..<]&) {
    for result in delivered {
        if result.action == 0 { replay.push(result.key); } else { actions.push(result.action); }
    }
}
fn flush_expired_keys<G>(app: App<G>&, router: KeyRouter&, owner: Entity<Window>, focus: i64, map: Keymap&, contexts: KeyContexts&, now_ms: i64, replay: Key[>..<]&, actions: i64[>..<]&) {
    var delivered: KeyDelivery[>..<] = [];
    if app.expire_keys(router, owner, focus, map, contexts, now_ms, delivered) {
        flush_keys(delivered, replay, actions);
    }
}
fn route_mapped<G, F>(batch: InputBatch&, tree: Tree&, state: State&, input: WindowInput, bindings: const Binding[:], actions: i64[>..<]&,
    app: App<G>&, owner: Entity<Window>, router: KeyRouter&, map: Keymap&, contexts: KeyContexts&, replay: Key[>..<]&, now_ms: i64, wake_action: i64) -> bool {
    if batch.blurred { return false; }
    match input {
        Blur => { app.reset_keys(router); },
        Key k => {
            if k.down {
                if router.prefix.len > 0 && now_ms >= router.deadline {
                    app.flush_expired_keys(router, owner, state.focus, map, contexts, now_ms, replay, actions);
                }
                let e = batch.input_signal(tree, state, input);
                let prevented = batch.deliver_input(tree, actions, e) { signal => F(signal) };
                if prevented {
                    app.reset_keys(router);
                    return true;
                }
                var delivered: KeyDelivery[>..<] = [];
                var handled = app.route_key(router, owner, state.focus, map, contexts, Key { k.code, k.modifiers }, now_ms, wake_action, delivered);
                // Only the last unbound stroke still belongs to this event.
                // Replay earlier strokes without invoking the listener twice.
                if handled && router.prefix.len == 0 && delivered.len > 0 && delivered[delivered.len - 1].action == 0 {
                    let fallback = delivered.pop();
                    handled = false;
                }
                flush_keys(delivered, replay, actions);
                if handled { batch.changed = true; return true; }
                return batch.complete_input(tree, state, input, bindings, actions, e, false) { signal => F(signal) };
            }
        },
        _ => {},
    }
    batch.route_input(tree, state, input, bindings, actions) { signal => F(signal) }
}
