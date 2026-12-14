namespace kgpui;
import dictionary;

// Reconcile a visible slice atomically by stable item ID. Offscreen state
// belongs to the model. Slot reuse invalidates delayed row callbacks.
root struct RowPool<T> {
    entries: Entry<T>[>..], free: i64[>..<],
    bound:   dictionary<i64, Entity<T>>, wanted: dictionary<i64, bool>,
    keys:    i64[>..<], order: Entity<T>[>..<],
}
fn reconcile<T, F>(pool: RowPool<T>&, keys: const i64[:]) -> bool {
    pool.wanted.clear();
    for key in keys {
        if key <= 0 || pool.wanted.contains(key) { return false; }
        let unique = pool.wanted.insert(key, true);
    }
    for i in pool.keys.len {
        let key = pool.keys[i];
        if !pool.wanted.contains(key) {
            let slot = pool.order[i].slot;
            pool.entries[slot].live = false;
            pool.entries[slot].value = default<T>();
            pool.free.push(slot);
            let removed = pool.bound.remove(key);
        }
    }
    pool.order.clear();
    pool.keys.clear();
    for key in keys {
        pool.keys.push(key);
        let cached = pool.bound.get(key);
        if cached {
            pool.order.push(cached);
        } else {
            let value = F(key);
            let handle = allocate(pool.entries, pool.free, value);
            let added = pool.bound.insert(key, handle);
            pool.order.push(handle);
        }
    }
    true
}
fn row_value<T>(pool: RowPool<T>&, token: Entity<T>) -> T? {
    if !valid(pool.entries, token) { return null; }
    return pool.entries[token.slot].value;
}
