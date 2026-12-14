namespace kgpui;
import dictionary;

struct GlobalObserver {
    token:   i64,
    owner:   Entity<Window>,
    tag:     i64,
    pending: bool,
    live:    bool,
}

// Reactive typed global cell with coalesced observer notifications and
// window-lifecycle pruning.
root struct GlobalCell<T> {
    value:      T,
    revision:   i64,
    next_token: i64,
    draining:   bool,
    observers:  GlobalObserver[>..<],
    index:      dictionary<i64, i64>,
}

fn read_global<T>(cell: GlobalCell<T>&) -> T { cell.value }

fn bind_global_observer<T>(cell: GlobalCell<T>&, owner: Entity<Window>, tag: i64) -> i64 {
    if owner.generation == 0 || tag < 0 { return 0; }
    cell.next_token++;
    let token = cell.next_token;
    let slot = cell.observers.len;
    cell.observers.push(GlobalObserver { token, owner, tag, false, true });
    let inserted = cell.index.insert(token, slot);
    token
}

fn unobserve_global<T>(cell: GlobalCell<T>&, token: i64) -> bool {
    let found = cell.index.get(token);
    guard found else { return false; }
    let slot: i64 = found;
    let removed = cell.index.remove(token);
    if slot >= 0 && slot < cell.observers.len && cell.observers[slot].live {
        cell.observers[slot].live = false;
        cell.observers[slot].pending = false;
        return true;
    }
    false
}

fn compact_global_observers<T>(cell: GlobalCell<T>&) {
    var keep = 0;
    cell.index.clear();
    for i in cell.observers.len {
        let obs = cell.observers[i];
        if !obs.live { continue; }
        cell.observers[keep] = obs;
        let inserted = cell.index.insert(obs.token, keep);
        keep++;
    }
    while cell.observers.len > keep { let dropped = cell.observers.pop(); }
}
