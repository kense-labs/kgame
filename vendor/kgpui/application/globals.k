namespace kgpui;

fn window_appearance<G>(app: App<G>&, handle: Entity<Window>) -> WindowAppearance {
    if !valid(app.entries, handle) { return WindowAppearance.Light; }
    app.entries[handle.slot].value.appearance
}

fn set_window_appearance<G>(app: App<G>&, handle: Entity<Window>, appearance: WindowAppearance) -> bool {
    if !valid(app.entries, handle) || app.stopped { return false; }
    if app.entries[handle.slot].value.appearance == appearance { return false; }
    app.entries[handle.slot].value.appearance = appearance;
    app.entries[handle.slot].value.appearance_revision++;
    app.entries[handle.slot].value.repaint = true;
    true
}

fn observe_global<G, T>(cell: GlobalCell<T>&, app: App<G>&, owner: Entity<Window>, tag: i64 = 0) -> i64 {
    if !valid(app.entries, owner) || app.stopped { return 0; }
    cell.bind_global_observer(owner, tag)
}

// Mutate a reactive global cell, bump its revision, coalesce pending flags
// across live window observers, and request repaints on their windows.
fn update_global<G, T, F>(cell: GlobalCell<T>&, app: App<G>&) -> bool {
    if app.stopped { return false; }
    var next = cell.value;
    let changed: bool = F(&next);
    if !changed { return false; }
    cell.value = next;
    cell.revision++;
    for i in cell.observers.len {
        let obs = cell.observers[i];
        if !obs.live { continue; }
        if valid(app.entries, obs.owner) {
            cell.observers[i].pending = true;
            let dirty = app.request_frame(obs.owner);
        } else {
            cell.observers[i].live = false;
            cell.observers[i].pending = false;
        }
    }
    true
}

// Deliver coalesced notifications to live window observers in registration order.
// Reentrant calls are ignored; unsubscribed or closed-window observers are skipped and pruned.
fn deliver_global<G, T, F>(cell: GlobalCell<T>&, app: App<G>&) -> i64 {
    if cell.draining || app.stopped { return 0; }
    cell.draining = true;
    defer { cell.draining = false; }
    defer cell.compact_global_observers();

    var batch: i64[>..<] = [];
    for i in cell.observers.len {
        let obs = cell.observers[i];
        if !obs.live || !obs.pending { continue; }
        if !valid(app.entries, obs.owner) {
            cell.observers[i].live = false;
            cell.observers[i].pending = false;
            continue;
        }
        cell.observers[i].pending = false;
        batch.push(obs.token);
    }
    var delivered = 0;
    for token in batch {
        let found = cell.index.get(token);
        guard found else { continue; }
        let slot: i64 = found;
        let obs = cell.observers[slot];
        if !obs.live || !valid(app.entries, obs.owner) { continue; }
        delivered++;
        F(obs.owner, obs.tag, cell.value, cell.revision, token);
    }
    delivered
}
