namespace kgpui;

// Payloads are values. Handles are checked against the owning App on every
// transition. Reusing a window slot must not resurrect a pending delivery.
struct Transfer<T> {
    active:      bool, source: Entity<Window>, element: i64, payload: T,
    destination: Entity<Window>, over: i64,
}
fn same_window(a: Entity<Window>, b: Entity<Window>) -> bool {
    a.slot == b.slot && a.generation != 0 && a.generation == b.generation
}
fn drop_target(targets: const Target[:], x: f32, y: f32) -> i64 {
    var i = targets.len;
    while i > 0 {
        i--;
        let target = targets[i];
        if inside(target.bounds, x, y) { return if target.enabled { target.id } else { 0 }; }
    }
    0
}
fn begin_transfer<G, T>(d: Transfer<T>&, app: App<G>&, owner: Entity<Window>, source: i64, payload: T) -> bool {
    if d.active || source <= 0 || !app.drawable_window(owner) || app.entries[owner.slot].value.input.capture != source { return false; }
    app.entries[owner.slot].value.input.capture = 0;
    app.entries[owner.slot].value.input.hover = 0;
    let repaint = app.request_frame(owner);
    d = Transfer<T> { active: true, source: owner, element: source, payload: payload, .. };
    true
}
fn cancel_transfer<G, T>(d: Transfer<T>&, app: App<G>&) {
    if d.active {
        let redraw = app.request_frame(d.destination);
        let refresh = app.request_frame(d.source);
    }
    d = Transfer<T> { .. };
}
fn transfer_live<G, T>(d: Transfer<T>&, app: App<G>&, source: const Target[:]) -> bool {
    if !d.active || !app.drawable_window(d.source) { return false; }
    for target in source { if target.id == d.element { return target.enabled; } }
    false
}
fn hover_transfer<G, T>(d: Transfer<T>&, app: App<G>&, source: const Target[:], dest: Entity<Window>, targets: const Target[:], x: f32, y: f32) -> i64 {
    if !d.transfer_live(app, source) { d.cancel_transfer(app); return 0; }
    let hit = if app.drawable_window(dest) { drop_target(targets, x, y) } else { 0 };
    if !same_window(d.destination, dest) || hit != d.over {
        let old = app.request_frame(d.destination);
        d.destination = dest;
        d.over = hit;
        let refresh = app.request_frame(dest);
    }
    hit
}
// Re-hit-test to detect disappearing, disabled, obscured or moved controls.
// Consume the session even when validation fails.
fn finish_transfer<G, T>(d: Transfer<T>&, app: App<G>&, source: const Target[:], dest: Entity<Window>, targets: const Target[:], x: f32, y: f32) -> T, bool {
    let accept = d.transfer_live(app, source) && d.over > 0 && same_window(d.destination, dest) &&
        app.drawable_window(dest) && drop_target(targets, x, y) == d.over;
    let value = d.payload;
    d.cancel_transfer(app);
    if !accept { return default<T>(), false; }
    return value, true;
}
