namespace kgpui;
import dictionary;

// Append provisional bindings after the previous frame's prefix.
// One pass on exit keeps either the requested set or the old prefix.
struct StateBinding<T> { entity: Entity<T>, used: bool }
root struct KeyedState<T> {
    view:  i64, active: bool, initializing: bool,
    bound: dictionary<i64, StateBinding<T>>, keys: i64[>..<],
}
fn state_frame<T, F>(table: KeyedState<T>&, store: Store<T>&, view: i64) -> bool {
    if view <= 0 || table.active || (table.keys.len > 0 && table.view != view) { return false; }
    table.active = true;
    table.view = view;
    let previous = table.keys.len;
    let committed = F(&table, &store);
    var write = 0;
    for i in table.keys.len {
        let key = table.keys[i];
        var keep = false;
        block {
            let binding = table.bound.get(key);
            guard binding else { abort("Missing state binding"); }
            keep = if committed { binding.used } else { i < previous };
            if keep {
                binding.used = false;
                table.keys[write] = key;
                write++;
            } else {
                let removed = store.destroy(binding.entity);
            }
        }
        if !keep { let erased = table.bound.remove(key); }
    }
    while table.keys.len > write { let discarded = table.keys.pop(); }
    table.active = false;
    committed
}
fn retain_state<T, F>(table: KeyedState<T>&, store: Store<T>&, key: i64) -> Entity<T> {
    if !table.active || key <= 0 || table.initializing { return Entity<T> { .. }; }
    block {
        let cached = table.bound.get(key);
        if cached {
            if !store.alive(cached.entity) { return Entity<T> { .. }; }
            cached.used = true;
            return cached.entity;
        }
    }
    table.initializing = true;
    let initial = F(key);
    table.initializing = false;
    let value = store.create(initial);
    let observer = store.observe(value, table.view);
    let added = table.bound.insert(key, StateBinding<T> { value, true });
    table.keys.push(key);
    value
}
fn release_state<T>(table: KeyedState<T>&, store: Store<T>&) -> bool {
    if table.active { return false; }
    if table.keys.len == 0 { return true; }
    table.state_frame(store, table.view) { items, values => true }
}
