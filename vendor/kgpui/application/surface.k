namespace kgpui;

// Apply native changes before routing the first event for a frame. The
// generation and root must both match the tree bound by the application.
fn surface_matches<G>(app: App<G>&, owner: Entity<Window>, tree: Tree&) -> bool {
    !app.stopped && valid(app.entries, owner) && tree.nodes.len > 0 && app.entries[owner.slot].value.root == tree.nodes[0].id
}
fn prepare_surface<G>(app: App<G>&, owner: Entity<Window>, tree: Tree&, viewport: Rect, resized: bool, gained: bool, sample: WindowVisibility = WindowVisibility { .. }) -> bool {
    if !app.surface_matches(owner, tree) { return false; }
    if sample.known {
        let w = app.entries[owner.slot].value;
        app.entries[owner.slot].value = w.sample_visibility(sample, viewport.w <= 0 || viewport.h <= 0);
    } else if resized {
        let change = if viewport.w > 0 && viewport.h > 0 { WindowChange.Restore } else { WindowChange.Minimize };
        let visible = app.visibility(owner, change);
    }
    if !app.drawable_window(owner) { return true; }
    if gained { let activated = app.activate_window(owner); }
    if prepare_layout(tree, viewport, resized || app.entries[owner.slot].value.repaint) { let requested = app.request_frame(owner); }
    true
}

// A programmatic translation may happen between otherwise clean frames.
// Consume its redraw exactly once and before routing the next input batch.
fn prepare_layout(tree: Tree&, viewport: Rect, dirty: bool) -> bool {
    if dirty { tree.layout(viewport); } else { let moved = tree.flush_scroll(); }
    let changed = tree.scroll_dirty;
    tree.scroll_dirty = false;
    dirty || changed
}
