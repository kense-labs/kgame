namespace kgpui;

// Queue indices refer to the installed snapshot. Resolve against its
// original window generation so reused slots cannot receive stale actions.
struct MenuRoute {
    owner: Entity<Window>, generation: i64,
}
fn accepts_menu<G>(app: App<G>&, route: MenuRoute, generation: i64) -> bool {
    generation > 0 && route.generation == generation && !app.stopped && same_window(route.owner, app.active) && app.drawable_window(route.owner)
}
fn dispatch_menu<G>(app: App<G>&, route: MenuRoute, generation: i64, action: i64, actions: i64[>..<]&) -> bool {
    if action <= 0 || !app.accepts_menu(route, generation) { return false; }
    if !app.request_frame(route.owner) { return false; }
    actions.push(action);
    true
}
