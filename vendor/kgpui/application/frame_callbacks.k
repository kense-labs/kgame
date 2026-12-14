namespace kgpui;

// A callback owns its captured values. Mutable resources stay in the
// application's delivery block, outside the stored closure.
struct FrameContext { owner: Entity<Window>, serial: i64, now_ms: i64, focus: i64 }
struct FrameEffect { action: i64, value: i64, repaint: bool, focus_step: i64 }
struct FrameEvent { context: FrameContext, effect: FrameEffect }
struct FrameCall { owner: Entity<Window>, serial: i64, invoke: fn[64](FrameContext) -> FrameEffect }

fn queue_frame<F>(calls: FrameCall[>..<]&, owner: Entity<Window>, serial: i64, callback: F) -> i64 {
    let invoke = own_callable<fn[64](FrameContext) -> FrameEffect>(callback);
    calls.push(FrameCall { owner, serial, invoke });
    serial
}
fn compact_frames(calls: FrameCall[>..<]&) {
    var write = 0;
    for i in calls.len {
        if calls[i].serial != 0 {
            if write != i { calls[write] = calls[i]; }
            write++;
        }
    }
    while calls.len > write { let removed = calls.pop(); }
}
fn cancel_call(calls: FrameCall[>..<]&, serial: i64) -> bool {
    if serial <= 0 { return false; }
    for i in calls.len {
        if calls[i].serial == serial { calls[i].serial = 0; return true; }
    }
    false
}
fn on_next_frame<G, F>(app: App<G>&, owner: Entity<Window>, callback: F) -> i64 {
    if !valid(app.entries, owner) { return 0; }
    app.frame_serial++;
    queue_frame(app.frames, owner, app.frame_serial, callback)
}
fn cancel_frame<G>(app: App<G>&, serial: i64) -> bool {
    if !cancel_call(app.frames, serial) { return false; }
    if !app.dispatching_frames { compact_frames(app.frames); }
    true
}
fn retire_frames<G>(app: App<G>&, owner: Entity<Window>) {
    for i in app.frames.len {
        if same_window(app.frames[i].owner, owner) { app.frames[i].serial = 0; }
    }
    if !app.dispatching_frames { compact_frames(app.frames); }
}
fn frame_pending<G>(app: App<G>&) -> bool {
    for call in app.frames {
        if call.serial > 0 && app.drawable_window(call.owner) { return true; }
    }
    false
}
fn deliver_frame(call: FrameCall, now_ms: i64, focus: i64) -> FrameEvent {
    let context = FrameContext { call.owner, call.serial, now_ms, focus };
    FrameEvent { context, call.invoke(context) }
}
// Freeze the upper bound, not a slice. Delivery may append, cancel,
// suspend, close or shut down. No borrowed array element crosses F.
fn run_frame_callbacks<G, F>(app: App<G>&, owner: Entity<Window>, now_ms: i64) -> i64 {
    if now_ms < 0 || app.dispatching_frames || !app.drawable_window(owner) || app.frames.len == 0 { return 0; }
    app.dispatching_frames = true;
    defer {
        app.dispatching_frames = false;
        compact_frames(app.frames);
    }
    let stop = app.frames.len;
    var count = 0;
    for i in stop {
        if !app.drawable_window(owner) { break; }
        let call = app.frames[i];
        if call.serial > 0 && same_window(call.owner, owner) {
            app.frames[i].serial = 0;
            let event = deliver_frame(call, now_ms, app.entries[owner.slot].value.input.focus);
            if event.effect.repaint { let redraw = app.request_frame(owner); }
            count++;
            F(&app, event);
        }
    }
    count
}
fn apply_frame_focus(tree: Tree&, state: State&, effect: FrameEffect) -> bool {
    if effect.focus_step == 0 { return false; }
    tree.move_focus(state, effect.focus_step < 0)
}
