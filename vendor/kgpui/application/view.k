namespace kgpui;

fn attach<G, T>(app: App<G>&, store: Store<T>&, model: Entity<T>, window: Entity<Window>) -> View<T> {
    if !valid(app.entries, window) { return View<T> { .. }; }
    let view, previous = store.bind_view(model, window);
    if view.revision > 0 {
        let old_dirty = app.request_frame(previous);
        let dirty = app.request_frame(window);
    }
    view
}
fn attached<G, T>(app: App<G>&, store: Store<T>&, view: View<T>) -> bool {
    valid(app.entries, view.owner) && store.owns_view(view)
}
fn unmount<G, T>(app: App<G>&, store: Store<T>&, view: View<T>) -> bool {
    if !valid(app.entries, view.owner) || !store.release_view(view) { return false; }
    app.request_frame(view.owner)
}
fn publish<G, T, F>(app: App<G>&, store: Store<T>&, view: View<T>) -> bool {
    if !app.attached(store, view) { return false; }
    let before = store.entries[view.model.slot];
    var value = before.value;
    F(&value);
    if !app.attached(store, view) { return false; }
    let updated = store.commit_change(view.model, before.writes, value);
    updated && app.request_frame(view.owner)
}
