namespace background;
import channel;
import dictionary;

// Worker messages contain flat copies, never references into the UI store.
// Join all producers before releasing the channel in the UI owner.
struct Result<T, R> { view: kgpui::View<T>, value: R }
fn post<T, R>(queue: channel::Channel<Result<T, R>>, view: kgpui::View<T>, value: R) -> i32 {
    channel::try_send(queue, Result<T, R> { view, value })
}
struct Drain { received: i64, applied: i64, closed: bool }
fn drain<G, T, R, F>(queue: channel::Channel<Result<T, R>>, app: kgpui::App<G>&, store: kgpui::Store<T>&, budget: i64) -> Drain {
    var result = Drain { .. };
    if budget <= 0 { return result; }
    for step in budget {
        let message, status = channel::try_recv(queue);
        if status <= 0 {
            result.closed = status < 0;
            break;
        }
        result.received++;
        let accepted = app.publish(store, message.view) { model => F(&model, message.value); };
        if accepted { result.applied++; }
    }
    result
}

// The UI owns each cancellation channel until it consumes the reply.
// Workers borrow only is_closed, including during cooperative cancellation.
enum Priority { User, Normal, Idle }
struct Cancellation { signal: channel::Channel<i64> }
fn cancelled(c: Cancellation) -> bool { channel::is_closed(c.signal) }
struct Request<T, Q> { id: i64, view: kgpui::View<T>, value: Q, cancel: Cancellation }
struct Reply<T, R> { id: i64, view: kgpui::View<T>, value: R }
struct Ports<T, Q, R> {
    user:   channel::Channel<Request<T, Q>>, normal: channel::Channel<Request<T, Q>>,
    idle:   channel::Channel<Request<T, Q>>, wake: channel::Channel<i64>,
    output: channel::Channel<Reply<T, R>>,
}
root struct Pool<T, Q, R> {
    ports:  Ports<T, Q, R>, threads: i64[>..<], capacity: i64, pending: i64, stopped: bool,
    serial: i64, tokens: dictionary<i64, Cancellation>,
}
fn lane<T, Q, R>(ports: Ports<T, Q, R>, priority: Priority) -> channel::Channel<Request<T, Q>> {
    match priority { User => ports.user, Normal => ports.normal, Idle => ports.idle }
}
// Each accepted request issues one permit. Reserve turns for lower priority
// queues even under sustained demand. Otherwise prefer user-facing work.
fn preferred(turn: i64) -> Priority {
    if turn == 6 { return Priority.Idle; }
    if turn == 2 || turn == 5 { return Priority.Normal; }
    Priority.User
}
fn take<T, Q, R>(ports: Ports<T, Q, R>, turn: i64) -> Request<T, Q> {
    loop {
        for priority in [preferred(turn), Priority.User, Priority.Normal, Priority.Idle] {
            let task_item, ok = channel::try_recv(ports.lane(priority));
            if ok == 1 { return task_item; }
        }
        // A peer can consume the last item after another lane was scanned.
        // This worker still owns a permit, so at least one item remains.
    }
}
// A successful step has already published the reply. Hosts may signal the
// event loop at this point without racing the channel write.
fn serve_one<T, Q, R, F>(ports: Ports<T, Q, R>) -> bool {
    let turn, ok = channel::recv_async(ports.wake).join();
    if !ok { return false; }
    let request = ports.take(turn);
    var value = default<R>();
    if !request.cancel.cancelled() { value = F(request.value, request.cancel); }
    // Always return one credit, even for a job cancelled before dispatch.
    let reply = Reply<T, R> { request.id, request.view, value };
    assert(channel::try_send(ports.output, reply) == 1);
    true
}
fn serve_cancelable<T, Q, R, F>(ports: Ports<T, Q, R>) {
    loop {
        let ready = serve_one(ports) { value, cancel => F(value, cancel) };
        if !ready { break; }
    }
}
fn serve<T, Q, R, F>(ports: Ports<T, Q, R>) {
    serve_cancelable(ports) { value, cancel => F(value) };
}
fn stop<T, Q, R>(pool: Pool<T, Q, R>&) -> bool {
    if pool.capacity == 0 || pool.stopped { return false; }
    pool.stopped = true;
    channel::close(pool.ports.wake);
    var clean = true;
    for thread in pool.threads {
        let ok = thread_wait(thread);
        if !ok { clean = false; }
    }
    pool.threads.clear();
    channel::close(pool.ports.output);
    clean
}
fn release_ports<T, Q, R>(p: Ports<T, Q, R>) {
    channel::release(p.user);
    channel::release(p.normal);
    channel::release(p.idle);
    channel::release(p.wake);
    channel::release(p.output);
}
fn cancel_all<T, Q, R>(pool: Pool<T, Q, R>&) {
    pool.tokens.each() { id, c => channel::close(c.signal); };
}
fn release_pool<T, Q, R>(pool: Pool<T, Q, R>&) {
    if pool.capacity == 0 { return; }
    pool.cancel_all();
    if !pool.stopped { let clean = pool.stop(); }
    pool.tokens.each() { id, c => channel::release(c.signal); };
    pool.tokens.clear();
    pool.ports.release_ports();
    pool.capacity = 0;
    pool.pending = 0;
}
fn start_pool<T, Q, R, F>(pool: Pool<T, Q, R>&, workers: i64, capacity: i64) -> bool {
    if pool.capacity != 0 || workers <= 0 || capacity <= 0 { return false; }
    let ports = Ports<T, Q, R> { channel::open<Request<T, Q>>(capacity), channel::open<Request<T, Q>>(capacity),
            channel::open<Request<T, Q>>(capacity), channel::open<i64>(capacity), channel::open<Reply<T, R>>(capacity) };
    if ports.user.id == 0 || ports.normal.id == 0 || ports.idle.id == 0 || ports.wake.id == 0 || ports.output.id == 0 {
        ports.release_ports();
        return false;
    }
    pool.capacity = capacity;
    pool.stopped = false;
    pool.ports = ports;
    for i in workers {
        let id = F(pool.ports);
        if id < 0 { pool.release_pool(); return false; }
        pool.threads.push(id);
    }
    true
}
// IDs are local to this pool and not recycled on restart. Zero means full
// or stopped. One credit is held until the UI consumes a reply.
fn submit_work<T, Q, R>(pool: Pool<T, Q, R>&, view: kgpui::View<T>, value: Q, priority: Priority = Priority.Normal) -> i64 {
    if pool.stopped || pool.pending >= pool.capacity { return 0; }
    let cancel = Cancellation { channel::open<i64>(1) };
    if cancel.signal.id == 0 { return 0; }
    let id = pool.serial + 1;
    let request = Request<T, Q> { id, view, value, cancel };
    if channel::try_send(pool.ports.lane(priority), request) != 1 {
        channel::release(cancel.signal);
        return 0;
    }
    let added = pool.tokens.insert(id, cancel);
    assert(added);
    pool.pending++;
    pool.serial = id;
    assert(channel::try_send(pool.ports.wake, (id - 1) % 7) == 1);
    id
}
fn offer<T, Q, R>(pool: Pool<T, Q, R>&, view: kgpui::View<T>, value: Q) -> bool {
    pool.submit_work(view, value) != 0
}
fn cancel_work<T, Q, R>(pool: Pool<T, Q, R>&, id: i64) -> bool {
    let c = pool.tokens.get(id);
    guard c else { return false; }
    if c.cancelled() { return false; }
    channel::close(c.signal);
    true
}
fn collect_results<G, T, Q, R, F>(pool: Pool<T, Q, R>&, app: kgpui::App<G>&, store: kgpui::Store<T>&, budget: i64) -> Drain {
    if pool.capacity == 0 { return Drain { closed: true, .. }; }
    var d = Drain { .. };
    let output = pool.ports.output;
    while d.received < budget && pool.capacity > 0 && output.id == pool.ports.output.id {
        let reply, status = channel::try_recv(output);
        if status <= 0 { d.closed = status < 0; break; }
        var skip = false;
        block {
            let token = pool.tokens.get(reply.id);
            guard token else { assert(false); break; }
            skip = token.cancelled();
            channel::release(token.signal);
        }
        assert(pool.tokens.remove(reply.id));
        pool.pending--;
        d.received++;
        if skip { continue; }
        let accepted = app.publish(store, reply.view) { model => F(&model, reply.value); };
        if accepted { d.applied++; }
    }
    d
}
