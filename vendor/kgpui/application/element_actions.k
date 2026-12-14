namespace kgpui;

enum ElementSignal {
    Event { listener: i64, event: RoutedEvent },
    Action { action: i64, handler: i64, owner: i64, phase: Phase },
}

// Programmatically dispatch an action along the focused element path (e.g. from menus or command palette).
fn dispatch_focus_action<F>(tree: Tree&, state: State, action: i64) -> ActionDispatchResult {
    tree.dispatch_action(state.focus, action) { handler, owner_id, phase => F(handler, owner_id, phase) }
}

// Sync key contexts from the focused element path, route keyboard/pointer events
// through element listeners + multi-stroke keymap, and dispatch matched actions
// to capture_action / on_action listeners along the focus chain.
fn route_element_actions<G, F>(batch: InputBatch&, tree: Tree&, state: State&, input: WindowInput, bindings: const Binding[:], actions: i64[>..<]&,
    app: App<G>&, owner: Entity<Window>, router: KeyRouter&, map: Keymap&, contexts: KeyContexts&, replay: Key[>..<]&, now_ms: i64, wake_action: i64) -> bool {
    let synced = tree.build_key_contexts(state.focus, contexts);
    let before = actions.len;
    let handled = batch.route_mapped(tree, state, input, bindings, actions, app, owner, router, map, contexts, replay, now_ms, wake_action) { signal =>
        tree.dispatch_listeners(signal, actions) { listener, event =>
            let sig: ElementSignal = ElementSignal.Event { listener, event };
            F(sig)
        }
    };
    let synced_after = tree.build_key_contexts(state.focus, contexts);
    var keep = before;
    for i in before..actions.len {
        let action = actions[i];
        let res = tree.dispatch_action(state.focus, action) { handler, owner_id, phase =>
            let sig: ElementSignal = ElementSignal.Action { action, handler, owner_id, phase };
            F(sig)
        };
        if res.redraw { batch.changed = true; }
        if !res.handled {
            actions[keep] = action;
            keep++;
        }
    }
    while actions.len > keep { let dropped = actions.pop(); }
    handled
}
