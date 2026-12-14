namespace kgpui;

fn deliver_input<F>(batch: InputBatch&, tree: Tree&, actions: i64[>..<]&, signal: RoutedEvent) -> bool {
    var e = signal;
    let entering = e.kind == EventKind.Enter || e.kind == EventKind.FocusIn;
    if entering || e.kind == EventKind.Leave || e.kind == EventKind.FocusOut {
        let stopped = tree.boundary(e.target, e.related, entering) { id, phase =>
            e.current = id; e.phase = phase;
            let reply = F(e);
            if reply.action > 0 { actions.push(reply.action); }
            if reply.redraw { batch.changed = true; }
            reply.stop
        };
        return false;
    }
    let stopped = tree.propagate(e.target) { id, phase =>
        e.current = id; e.phase = phase;
        let reply = F(e);
        if reply.action > 0 { actions.push(reply.action); }
        if reply.redraw { batch.changed = true; }
        if reply.prevent { e.prevented = true; }
        reply.stop
    };
    e.prevented
}
fn transitions<F>(batch: InputBatch&, tree: Tree&, actions: i64[>..<]&, before: State, after: State) {
    for focus in [false, true] {
        let old = if focus { before.focus } else { before.hover };
        let next = if focus { after.focus } else { after.hover };
        if old == next { continue; }
        for entering in [false, true] {
            let target = if entering { next } else { old };
            if target == 0 { continue; }
            let kind = if focus { if entering { EventKind.FocusIn } else { EventKind.FocusOut } } else { if entering { EventKind.Enter } else { EventKind.Leave } };
            let e = RoutedEvent { kind: kind, target: target, related: if entering { old } else { next }, hit: after.hover, position: batch.cursor, keyboard: after.keyboard, .. };
            let ignored = batch.deliver_input(tree, actions, e) { signal => F(signal) };
        }
    }
}
// A prevented release must still end capture. A window blur is unconditional.
fn route_single<F>(batch: InputBatch&, tree: Tree&, state: State&, input: WindowInput, bindings: const Binding[:], actions: i64[>..<]&) -> bool {
    if batch.blurred { return false; }
    let e = batch.input_signal(tree, state, input);
    let blur = match input { Blur => true, _ => false };
    let prevented = !blur && batch.deliver_input(tree, actions, e) { signal => F(signal) };
    batch.complete_input(tree, state, input, bindings, actions, e, prevented) { signal => F(signal) }
}
fn input_signal(batch: InputBatch&, tree: Tree&, before: State, input: WindowInput) -> RoutedEvent {
    var e = RoutedEvent { position: batch.cursor, .. };
    match input {
        Pointer p => {
            batch.cursor = Point { p.x, p.y };
            e.position = batch.cursor;
            e.kind = if p.down { EventKind.PointerDown } else if p.up { EventKind.PointerUp } else { EventKind.PointerMove };
            e.modifiers = p.modifiers;
            if p.down || p.up { e.button = PointerButton.Primary; e.clicks = p.clicks; }
            if !p.down { e.target = before.capture; }
        },
        Auxiliary p => {
            batch.cursor = Point { p.x, p.y };
            e.position = batch.cursor;
            e.kind = if p.down { EventKind.PointerDown } else { EventKind.PointerUp };
            e.button = p.button; e.modifiers = p.modifiers; e.clicks = p.clicks;
        },
        Wheel w => { e.kind = EventKind.Scroll; e.delta = w.delta; e.modifiers = w.modifiers; },
        Key k => {
            e.kind = if k.down { EventKind.KeyDown } else { EventKind.KeyUp };
            e.code = k.code; e.modifiers = k.modifiers; e.repeated = k.repeat; e.keyboard = true;
            e.target = before.focus;
        },
        Blur => {},
    }
    e.hit = tree.hit_target(batch.cursor);
    if !e.keyboard && e.target == 0 { e.target = e.hit; }
    if e.target == 0 && tree.nodes.len > 0 {
        let scope = tree.current_scope();
        e.target = tree.nodes[if scope < 0 { 0 } else { scope }].id;
    }
    e
}
fn complete_input<F>(batch: InputBatch&, tree: Tree&, state: State&, input: WindowInput, bindings: const Binding[:], actions: i64[>..<]&, event: RoutedEvent, prevented: bool) -> bool {
    let before = state;
    var e = event;
    let release = e.kind == EventKind.PointerUp && e.button == PointerButton.Primary;
    let activation = match input {
        Key k => k.down && k.activate && !k.repeat && tree.resolve(before.focus, k.code, k.modifiers, bindings) == 0,
        _ => release,
    };
    let start = actions.len;
    if !prevented { batch.route(tree, state, input, bindings, actions); }
    else {
        if release { state.capture = 0; }
        if !e.keyboard { state.hover = e.hit; }
    }
    var clicked = 0;
    if activation && actions.len > start { clicked = actions.pop(); }
    batch.transitions(tree, actions, before, state) { signal => F(signal) };
    if clicked != 0 {
        e.kind = EventKind.Click; e.target = clicked;
        let cancel = batch.deliver_input(tree, actions, e) { signal => F(signal) };
        if !cancel { actions.push(clicked); } else { return true; }
    }
    prevented
}
fn route_input<F>(batch: InputBatch&, tree: Tree&, state: State&, input: WindowInput, bindings: const Binding[:], actions: i64[>..<]&) -> bool {
    match input {
        Pointer p => {
            if p.down && p.up {
                let first = batch.route_single(tree, state, WindowInput.Pointer { p.x, p.y, true, false, p.clicks, p.modifiers }, bindings, actions) { signal => F(signal) };
                let last = batch.route_single(tree, state, WindowInput.Pointer { p.x, p.y, false, true, p.clicks, p.modifiers }, bindings, actions) { signal => F(signal) };
                return first || last;
            }
        },
        _ => {},
    }
    batch.route_single(tree, state, input, bindings, actions) { signal => F(signal) }
}

// An exhausted inner list lets a scroll continue to its containing viewport.
fn route_list_scroll(list: ListState&, h: Heights&, owner: i64, event: RoutedEvent) -> EventReply {
    if event.kind != EventKind.Scroll || event.phase != Phase.Bubble || event.current != owner || event.prevented { return EventReply { .. }; }
    let moved = list.scroll_by(h, event.delta);
    EventReply { stop: moved, prevent: moved, redraw: moved, .. }
}

fn refresh_transitions<F>(batch: InputBatch&, tree: Tree&, current: State&, output: i64[>..<]&) {
    let old = current;
    let refresh = dispatch(current, tree.targets, Input { x: batch.cursor.x, y: batch.cursor.y, .. });
    batch.transitions(tree, output, old, current) { signal => F(signal) };
}
