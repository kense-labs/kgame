namespace kgpui;

// Each reattachment invalidates every previous view, even on the same
// window. The Store owns revisions. The application owns live windows.
struct View<T> { model: Entity<T>, owner: Entity<Window>, revision: i64 }
fn bind_view<T>(store: Store<T>&, model: Entity<T>, owner: Entity<Window>) -> View<T>, Entity<Window> {
    if !store.alive(model) || owner.generation == 0 { return View<T> { .. }, Entity<Window> { .. }; }
    let previous = store.entries[model.slot].owner;
    store.entries[model.slot].owner = owner;
    store.entries[model.slot].revision++;
    return View<T> { model, owner, store.entries[model.slot].revision }, previous;
}
fn owns_view<T>(store: Store<T>&, view: View<T>) -> bool {
    if !store.alive(view.model) || view.revision == 0 || view.owner.generation == 0 { return false; }
    let entry = store.entries[view.model.slot];
    entry.revision == view.revision && entry.owner.slot == view.owner.slot && entry.owner.generation == view.owner.generation
}
fn release_view<T>(store: Store<T>&, view: View<T>) -> bool {
    if !store.owns_view(view) { return false; }
    store.entries[view.model.slot].owner = Entity<Window> { .. };
    store.entries[view.model.slot].revision++;
    true
}
