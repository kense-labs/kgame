namespace kgpui;

// Ready jobs use 1-based links. The callback receives a snapshot, so it can
// cancel itself or close its window without retaining a reference into jobs.
struct Job { owner: Entity<Window>, action: i64, prev: i64, next: i64 }
fn enqueue<G>(app: App<G>&, slot: i64) {
    app.jobs[slot].value.prev = app.tail;
    app.jobs[slot].value.next = 0;
    if app.tail == 0 { app.head = slot + 1; }
    else { app.jobs[app.tail - 1].value.next = slot + 1; }
    app.tail = slot + 1;
}
fn unlink_job<G>(app: App<G>&, slot: i64) {
    let job = app.jobs[slot].value;
    if job.prev == 0 { app.head = job.next; }
    else { app.jobs[job.prev - 1].value.next = job.next; }
    if job.next == 0 { app.tail = job.prev; }
    else { app.jobs[job.next - 1].value.prev = job.prev; }
}
fn submit<G>(app: App<G>&, owner: Entity<Window>, action: i64) -> Entity<Job> {
    if !valid(app.entries, owner) || action <= 0 { return Entity<Job> { .. }; }
    let token = allocate(app.jobs, app.spare, Job { owner, action, 0, 0 });
    app.enqueue(token.slot);
    token
}
fn cancel_job<G>(app: App<G>&, token: Entity<Job>) -> bool {
    if !valid(app.jobs, token) { return false; }
    app.unlink_job(token.slot);
    app.jobs[token.slot].live = false;
    app.spare.push(token.slot);
    true
}
fn retire_jobs<G>(app: App<G>&, owner: Entity<Window>) {
    var link = app.head;
    while link != 0 {
        let slot = link - 1;
        let entry = app.jobs[slot];
        link = entry.value.next;
        if entry.value.owner.slot == owner.slot {
            let removed = app.cancel_job(Entity<Job> { slot, entry.generation });
        }
    }
}
// Each step returns true when finished. Move unfinished work to the tail
// before calling user code so newly submitted jobs cannot jump the queue.
fn pump<G, F>(app: App<G>&, budget: i64) -> i64 {
    var used = 0;
    while used < budget && app.head != 0 {
        let slot = app.head - 1;
        let entry = app.jobs[slot];
        let token = Entity<Job> { slot, entry.generation };
        app.unlink_job(slot);
        app.enqueue(slot);
        let finished = F(token, entry.value.owner, entry.value.action);
        if finished && app.cancel_job(token) {
            let dirty = app.request_frame(entry.value.owner);
        }
        used++;
    }
    used
}

// A callback receives either a ready job (serial zero) or a consumed timer.
// Budgets span both queues. Remember the turn even when the host can only
// execute a single callback on each wakeup.
struct Work { owner: Entity<Window>, action: i64, token: Entity<Job>, serial: i64 }
fn advance<G, F>(app: App<G>&, now: i64, budget: i64) -> i64 {
    var steps = 0;
    while steps < budget && !app.stopped {
        let due = app.timers.len > 0 && app.timers[0].deadline <= now;
        if due && (app.head == 0 || !app.prefer_job) {
            let alarm = app.poll_timer(now);
            if alarm.serial == 0 { continue; }
            app.prefer_job = true;
            let done = F(Work { alarm.owner, alarm.action, Entity<Job> { .. }, alarm.serial });
            if !done { let next = app.submit(alarm.owner, alarm.action); }
        } else if app.head != 0 {
            app.prefer_job = false;
            let ran = app.pump(1) { token, owner, action =>
                F(Work { owner, action, token, 0 })
            };
        } else { break; }
        steps++;
    }
    steps
}

// A negative result means no outstanding work. Timers use the host's
// monotonic time unit. Pending frame invalidations are consumed separately.
fn next_wake<G>(app: App<G>&, now: i64) -> i64 {
    if app.head != 0 || app.frame_pending() { return now; }
    if app.timers.len == 0 { return -1; }
    if now >= app.timers[0].deadline { return now; }
    app.timers[0].deadline
}

// Use milliseconds on the same monotonic clock for now and deadlines.
// Pending worker replies need a finite timeout if the wake event is lost.
fn sleep_delay(now: i64, deadline: i64, scheduled: bool, pending: i64) -> i64 {
    if now < 0 { return 0; }
    if !scheduled { return if pending > 0 { 1000 } else { -1 }; }
    if deadline <= now { return 0; }
    let delay = deadline - now;
    if pending > 0 && delay > 1000 { return 1000; }
    if delay > 2147483647 { return 2147483647; }
    delay
}
fn wait_ms<G>(app: App<G>&, now: i64, pending: i64 = 0) -> i32 {
    if app.stopped || app.head != 0 || app.frame_pending() { return 0; }
    for entry in app.entries { if entry.live && entry.value.repaint && entry.value.drawable() { return 0; } }
    sleep_delay(now, app.next_wake(now), app.timers.len > 0, pending) as i32
}
