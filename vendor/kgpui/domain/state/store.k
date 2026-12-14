namespace kgpui;
import std;
import math;
import dictionary;

// Handles are local to a typed store. Generation zero is always invalid.
struct Entity<T> { slot: i64, generation: i64 }
struct Entry<T> { value: T, generation: i64, live: bool, first: i64, last: i64, owner: Entity<Window>, revision: i64, writes: i64 }
struct Subscription { slot: i64, view: i64, prev: i64, next: i64, pending: bool }
root struct Store<T> {
    entries:   Entry<T>[>..], free: i64[>..<],
    observers: dictionary<i64, Subscription>, serial: i64,
    pending:   i64[>..<],
}
fn allocate<T>(entries: Entry<T>[>..]&, free: i64[>..<]&, value: T) -> Entity<T> {
    if free.len > 0 {
        let slot = free.pop();
        let generation = entries[slot].generation + 1;
        entries[slot] = Entry<T> { value, generation, true, 0, 0, Entity<Window> { .. }, 0, 0 };
        return Entity<T> { slot, generation };
    }
    let slot = entries.len;
    entries.push(Entry<T> { value, 1, true, 0, 0, Entity<Window> { .. }, 0, 0 });
    Entity<T> { slot, 1 }
}
fn valid<T>(entries: const Entry<T>[:], e: Entity<T>) -> bool {
    e.slot >= 0 && e.slot < entries.len && entries[e.slot].live &&
        entries[e.slot].generation == e.generation
}
fn create<T>(store: Store<T>&, value: T) -> Entity<T> {
    allocate(store.entries, store.free, value)
}
fn alive<T>(store: Store<T>&, e: Entity<T>) -> bool {
    valid(store.entries, e)
}
fn read<T>(store: Store<T>&, e: Entity<T>) -> T? {
    if !store.alive(e) { return null; }
    return store.entries[e.slot].value;
}
fn observe<T>(store: Store<T>&, e: Entity<T>, view: i64) -> i64 {
    if !store.alive(e) || view <= 0 { return 0; }
    store.serial++;
    let last = store.entries[e.slot].last;
    if last != 0 {
        let previous = store.observers.get(last);
        if previous { previous.next = store.serial; }
    } else { store.entries[e.slot].first = store.serial; }
    store.entries[e.slot].last = store.serial;
    let added = store.observers.insert(store.serial, Subscription { e.slot, view, last, 0, false });
    store.serial
}
fn detach<T>(store: Store<T>&, id: i64) -> bool {
    block {
        let sub = store.observers.get(id);
        guard sub else { return false; }
        if sub.prev == 0 { store.entries[sub.slot].first = sub.next; }
        else {
            let previous = store.observers.get(sub.prev);
            if previous { previous.next = sub.next; }
        }
        if sub.next == 0 { store.entries[sub.slot].last = sub.prev; }
        else {
            let next = store.observers.get(sub.next);
            if next { next.prev = sub.prev; }
        }
    }
    store.observers.remove(id)
}
fn destroy<T>(store: Store<T>&, e: Entity<T>) -> bool {
    if !store.alive(e) { return false; }
    while store.entries[e.slot].first != 0 {
        let first = store.entries[e.slot].first;
        let detached = store.detach(first);
        assert(detached);
    }
    store.entries[e.slot].live = false;
    store.entries[e.slot].value = default<T>();
    store.free.push(e.slot);
    true
}
fn change<T, F>(store: Store<T>&, e: Entity<T>) -> bool {
    if !store.alive(e) { return false; }
    let before = store.entries[e.slot];
    var value = before.value;
    F(&value);
    return store.commit_change(e, before.writes, value);
}
fn commit_change<T>(store: Store<T>&, e: Entity<T>, writes: i64, value: T) -> bool {
    if !store.alive(e) || store.entries[e.slot].writes != writes { return false; }
    store.entries[e.slot].value = value;
    store.entries[e.slot].writes++;
    store.notify(e)
}
// Queue observers without changing the entity value or its write version.
fn notify<T>(store: Store<T>&, e: Entity<T>) -> bool {
    if !store.alive(e) { return false; }
    var id = store.entries[e.slot].first;
    while id != 0 {
        let sub = store.observers.get(id);
        guard sub else { return false; }
        if !sub.pending {
            sub.pending = true;
            store.pending.push(id);
        }
        id = sub.next;
    }
    true
}
fn flush<T>(store: Store<T>&, views: i64[>..<]&) {
    views.clear();
    if store.pending.len == 0 { return; }
    var seen = dictionary<i64, bool> {};
    for id in store.pending {
        let sub = store.observers.get(id);
        if sub {
            sub.pending = false;
            if seen.insert(sub.view, true) { views.push(sub.view); }
        }
    }
    store.pending.clear();
}

fn dispose_store<T>(store: Store<T>&) {
    store.observers.clear();
    store.pending.clear();
    for i in store.entries.len {
        if store.entries[i].live {
            store.entries[i].live = false;
            store.entries[i].value = default<T>();
            store.free.push(i);
        }
    }
}
