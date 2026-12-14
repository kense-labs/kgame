namespace macos;

// NSWindowOcclusionStateVisible is bit 1. A partially covered window
// must still draw. Keep AppKit handles local to this main-thread poll.
fn window_visibility(view_window: u64 = 0) -> kgpui::WindowVisibility {
    let unknown = kgpui::WindowVisibility { .. };
    if !load_appkit() { return unknown; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    if flag0(system.msg, cls("NSThread"), selector("isMainThread")) == 0 { return unknown; }
    let window = if view_window == 0 { sdl::cocoa_window() } else { view_window };
    if window == 0 { return unknown; }
    let minimized = flag0(system.msg, window, selector("isMiniaturized")) != 0;
    kgpui::WindowVisibility { true, minimized, (get(window, "occlusionState") & 2) == 0 }
}
