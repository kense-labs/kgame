namespace kgpui;

struct ElementActions {
    bubble_action:  i64, bubble_handler: i64,
    capture_action: i64, capture_handler: i64,
}

fn on_action(e: Element, action: i64, handler: i64) -> Element {
    var v = e;
    v.action_hooks.bubble_action = if action > 0 { action } else { -1 };
    v.action_hooks.bubble_handler = if handler > 0 { handler } else { -1 };
    v
}

fn capture_action(e: Element, action: i64, handler: i64) -> Element {
    var v = e;
    v.action_hooks.capture_action = if action > 0 { action } else { -1 };
    v.action_hooks.capture_handler = if handler > 0 { handler } else { -1 };
    v
}

fn key_context(ui: Elements&, index: i64, context: const u8[:]) -> bool {
    if !ui.writable_record(index) || !valid_key_context(context) {
        ui.failed = true;
        return false;
    }
    if context.len == 0 {
        ui.records[index].context_start = 0;
        ui.records[index].context_end = 0;
        return true;
    }
    let start = ui.bytes.len;
    ui.bytes.append(context);
    ui.records[index].context_start = start;
    ui.records[index].context_end = ui.bytes.len;
    true
}

fn on_action(ui: Elements&, index: i64, action: i64, handler: i64, phase: Phase = Phase.Bubble) -> bool {
    let h = ActionListener { owner: index, action: action, handler: handler, phase: phase, .. };
    if !ui.writable_record(index) || !h.valid_action_listener() {
        ui.failed = true;
        return false;
    }
    let e = ui.records[index].element;
    if !e.disabled && !e.busy { ui.action_listeners.push(h); }
    true
}

fn capture_action(ui: Elements&, index: i64, action: i64, handler: i64) -> bool {
    ui.on_action(index, action, handler, Phase.Capture)
}

fn register_action_hooks(ui: Elements&, index: i64, hooks: ElementActions) -> bool {
    if (hooks.bubble_action != 0 || hooks.bubble_handler != 0) &&
        !ui.on_action(index, hooks.bubble_action, hooks.bubble_handler, Phase.Bubble) {
        return false;
    }
    if (hooks.capture_action != 0 || hooks.capture_handler != 0) &&
        !ui.on_action(index, hooks.capture_action, hooks.capture_handler, Phase.Capture) {
        return false;
    }
    true
}
