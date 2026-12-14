namespace kgpui;
import std;

struct Timer { serial: i64, deadline: i64, owner: Entity<Window>, action: i64 }
root struct App<G> {
    frames:             FrameCall[>..<], frame_serial: i64, dispatching_frames: bool,
    stopped:            bool,
    prefer_job:         bool,
    globals:            G, entries: Entry<Window>[>..], free: i64[>..<], timers: Timer[>..<],
    serial:             i64, active: Entity<Window>,
    jobs:               Entry<Job>[>..], spare: i64[>..<], head: i64, tail: i64,
    animation_epoch_ms: i64,
}
fn open_window<G>(app: App<G>&, root: i64) -> Entity<Window> {
    if app.stopped { return Entity<Window> { .. }; }
    assert(root > 0);
    let handle = allocate(app.entries, app.free, Window { root: root, repaint: true, .. });
    let activated = app.activate_window(handle);
    handle
}
fn activate_window<G>(app: App<G>&, handle: Entity<Window>) -> bool {
    if !valid(app.entries, handle) { return false; }
    if valid(app.entries, app.active) && app.active.slot != handle.slot {
        let previous = app.active.slot;
        app.entries[previous].value.input = State { .. };
        app.entries[previous].value.repaint = true;
    }
    app.active = handle;
    app.entries[handle.slot].value.repaint = true;
    true
}
fn drawable_window<G>(app: App<G>&, handle: Entity<Window>) -> bool {
    valid(app.entries, handle) && app.entries[handle.slot].value.drawable()
}
fn visibility<G>(app: App<G>&, handle: Entity<Window>, change: WindowChange) -> bool {
    if !valid(app.entries, handle) { return false; }
    app.entries[handle.slot].value = app.entries[handle.slot].value.changed_visibility(change);
    true
}
fn request_frame<G>(app: App<G>&, handle: Entity<Window>) -> bool {
    if !valid(app.entries, handle) { return false; }
    app.entries[handle.slot].value.repaint = true;
    true
}
fn take_frame<G>(app: App<G>&, handle: Entity<Window>) -> bool {
    if !app.drawable_window(handle) { return false; }
    let dirty = app.entries[handle.slot].value.repaint;
    app.entries[handle.slot].value.repaint = false;
    dirty
}
fn set_global<G>(app: App<G>&, value: G) {
    if app.stopped { return; }
    app.globals = value;
    for i in app.entries.len {
        if app.entries[i].live { app.entries[i].value.repaint = true; }
    }
}

fn earlier(a: Timer, b: Timer) -> bool {
    a.deadline < b.deadline || (a.deadline == b.deadline && a.serial < b.serial)
}
fn sift_up(heap: Timer[:], index: i64) {
    var i = index;
    let value = heap[i];
    while i > 0 {
        let parent = (i - 1) / 2;
        if !earlier(value, heap[parent]) { break; }
        heap[i] = heap[parent];
        i = parent;
    }
    heap[i] = value;
}
fn sift_down(heap: Timer[:], index: i64) {
    var i = index;
    let value = heap[i];
    while 2 * i + 1 < heap.len {
        var child = 2 * i + 1;
        if child + 1 < heap.len && earlier(heap[child + 1], heap[child]) { child++; }
        if !earlier(heap[child], value) { break; }
        heap[i] = heap[child];
        i = child;
    }
    heap[i] = value;
}

// Absolute monotonic deadlines, in the same units as poll_timer's clock.
fn schedule<G>(app: App<G>&, owner: Entity<Window>, deadline: i64, action: i64) -> i64 {
    if !valid(app.entries, owner) || action <= 0 { return 0; }
    app.serial++;
    let index = app.timers.len;
    app.timers.push(Timer { app.serial, deadline, owner, action });
    sift_up(app.timers, index);
    app.serial
}
fn remove_at(heap: Timer[>..<]&, index: i64) {
    let last = heap.pop();
    if index >= heap.len { return; }
    heap[index] = last;
    if index > 0 && earlier(last, heap[(index - 1) / 2]) { sift_up(heap, index); }
    else { sift_down(heap, index); }
}
fn cancel_timer<G>(app: App<G>&, serial: i64) -> bool {
    for i in app.timers.len {
        if app.timers[i].serial == serial { remove_at(app.timers, i); return true; }
    }
    false
}
fn poll_timer<G>(app: App<G>&, now: i64) -> Timer {
    while app.timers.len > 0 && app.timers[0].deadline <= now {
        let due = app.timers[0];
        remove_at(app.timers, 0);
        if app.request_frame(due.owner) { return due; }
    }
    Timer { .. }
}
fn close_window<G>(app: App<G>&, handle: Entity<Window>) -> bool {
    if !valid(app.entries, handle) { return false; }
    app.entries[handle.slot].live = false;
    app.retire_jobs(handle);
    app.retire_frames(handle);
    app.free.push(handle.slot);
    if app.active.slot == handle.slot { app.active = Entity<Window> { .. }; }
    // Compact once and rebuild the heap in linear time.
    var keep = 0;
    for i in app.timers.len {
        let t = app.timers[i];
        if t.owner.slot != handle.slot {
            app.timers[keep] = t;
            keep++;
        }
    }
    while app.timers.len > keep { let dropped = app.timers.pop(); }
    var parent = keep / 2;
    while parent > 0 { parent--; sift_down(app.timers, parent); }
    true
}

// Advance a K task once per host pump. A false pump result cancels and drains
// the scope. The owner is checked before publishing completed work.
fn drive<G, T, F>(app: App<G>&, owner: Entity<Window>, work: task<T>) -> T, bool {
    task_scope(work) { scope =>
        while valid(app.entries, owner) {
            let pending = scope.step();
            if scope.finished(0) {
                let result = scope.join(0);
                if app.request_frame(owner) { return result, true; }
                return default<T>(), false;
            }
            if !F() { break; }
        }
        scope.cancel(0);
    }
    return default<T>(), false;
}

// Terminal, idempotent shutdown. Invalidate all owners before joining
// workers. The host disposes its stores and platform resources separately.
fn shutdown<G>(app: App<G>&) {
    if app.stopped { return; }
    app.stopped = true;
    app.active = Entity<Window> { .. };
    app.globals = default<G>();
    app.timers.clear();
    app.frames.clear();
    for slot in app.entries.len {
        app.entries[slot].live = false;
        app.entries[slot].value = Window { .. };
    }
    for slot in app.jobs.len { app.jobs[slot].live = false; }
    app.head = 0;
    app.tail = 0;
}
