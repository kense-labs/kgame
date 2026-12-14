namespace kgpui;

// Deterministic headless test driver analogous to GPUI's VisualTestContext.
// Callers own root stores (App, Tree, Keymap, KeyContexts, KeyRouter); the driver
// coordinates simulated clock, window, interaction state, drag session, and input dispatch.
root struct TestDriver {
    window:   Entity<Window>,
    viewport: Rect,
    now_ms:   i64,
    state:    State,
    drag:     DragSession,
    pointer:  Point,
    actions:  i64[>..<],
    replay:   Key[>..<],
}

fn open_test_driver<G>(driver: TestDriver&, app: App<G>&, width: f32, height: f32, root_id: i64 = 1) -> bool {
    if width <= 0 || height <= 0 || root_id <= 0 { return false; }
    driver.viewport = Rect { 0, 0, width, height };
    driver.window = app.open_window(root_id);
    driver.pointer = Point { -1, -1 };
    driver.now_ms = 0;
    valid(app.entries, driver.window)
}

fn advance_ms(driver: TestDriver&, delta_ms: i64) -> i64 {
    if delta_ms > 0 { driver.now_ms += delta_ms; }
    driver.now_ms
}

fn send_input<G, F>(driver: TestDriver&, app: App<G>&, tree: Tree&, keymap: Keymap&, contexts: KeyContexts&, router: KeyRouter&, input: WindowInput, wake_action: i64 = 999999) -> bool {
    var batch = begin_input(driver.state, driver.pointer, driver.actions);
    let handled = batch.route_element_actions(tree, driver.state, input, [], driver.actions,
        app, driver.window, router, keymap, contexts, driver.replay, driver.now_ms, wake_action) { sig =>
        F(sig)
    };
    driver.pointer = batch.cursor;
    let changed = batch.end_input(tree, driver.state, driver.actions);
    if changed { let dirty = app.request_frame(driver.window); }
    handled
}

fn simulate_click<G, F>(driver: TestDriver&, app: App<G>&, tree: Tree&, keymap: Keymap&, contexts: KeyContexts&, router: KeyRouter&, x: f32, y: f32) -> bool {
    driver.send_input(app, tree, keymap, contexts, router, WindowInput.Pointer { x, y, true, true }) { sig => F(sig) }
}

fn simulate_move<G, F>(driver: TestDriver&, app: App<G>&, tree: Tree&, keymap: Keymap&, contexts: KeyContexts&, router: KeyRouter&, x: f32, y: f32) -> bool {
    driver.send_input(app, tree, keymap, contexts, router, WindowInput.Pointer { x, y, false, false }) { sig => F(sig) }
}

fn simulate_key<G, F>(driver: TestDriver&, app: App<G>&, tree: Tree&, keymap: Keymap&, contexts: KeyContexts&, router: KeyRouter&, code: i64, modifiers: i64 = 0, tab: bool = false, shift: bool = false, activate: bool = false) -> bool {
    driver.send_input(app, tree, keymap, contexts, router, WindowInput.Key { code, modifiers, true, false, tab, shift, activate }) { sig => F(sig) }
}

fn simulate_drag<CanDrop>(driver: TestDriver&, tree: Tree&, from: Point, to: Point) -> DragEvent {
    let _ = driver.drag.step_drag(tree, WindowInput.Pointer { from.x, from.y, true, false }) { tid, s => CanDrop(tid, s) };
    let mid = Point { (from.x + to.x) / 2, (from.y + to.y) / 2 };
    let _ = driver.drag.step_drag(tree, WindowInput.Pointer { mid.x, mid.y, false, false }) { tid, s => CanDrop(tid, s) };
    let _ = driver.drag.step_drag(tree, WindowInput.Pointer { to.x, to.y, false, false }) { tid, s => CanDrop(tid, s) };
    driver.drag.step_drag(tree, WindowInput.Pointer { to.x, to.y, false, true }) { tid, s => CanDrop(tid, s) }
}
