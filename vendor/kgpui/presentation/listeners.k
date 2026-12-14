namespace kgpui;

// Chained setters replace their own slot. listen() appends additional
// registrations, including multiple buttons and capture handlers.
struct ElementHandlers {
    down:           i64, up: i64, down_out: i64, up_out: i64, motion: i64, hover: i64,
    key_down:       i64, key_up: i64, scroll: i64, focus_in: i64, focus_out: i64, click: i64,
    down_button:    PointerButton = PointerButton.None,
    up_button:      PointerButton = PointerButton.None,
    outside_button: PointerButton = PointerButton.None,
}
fn handler_id(id: i64) -> i64 { if id > 0 { id } else { -1 } }
fn on_mouse_down(e: Element, button: PointerButton, id: i64) -> Element {
    var v = e; v.handlers.down = handler_id(id); v.handlers.down_button = button; v
}
fn on_mouse_up(e: Element, button: PointerButton, id: i64) -> Element {
    var v = e; v.handlers.up = handler_id(id); v.handlers.up_button = button; v
}
fn on_mouse_up_out(e: Element, button: PointerButton, id: i64) -> Element {
    var v = e; v.handlers.up_out = handler_id(id); v.handlers.outside_button = button; v
}
fn on_mouse_down_out(e: Element, id: i64) -> Element { var v = e; v.handlers.down_out = handler_id(id); v }
fn on_mouse_move(e: Element, id: i64) -> Element { var v = e; v.handlers.motion = handler_id(id); v }
fn on_hover(e: Element, id: i64) -> Element { var v = e; v.handlers.hover = handler_id(id); v }
fn on_key_down(e: Element, id: i64) -> Element { var v = e; v.handlers.key_down = handler_id(id); v }
fn on_key_up(e: Element, id: i64) -> Element { var v = e; v.handlers.key_up = handler_id(id); v }
fn on_scroll(e: Element, id: i64) -> Element { var v = e; v.handlers.scroll = handler_id(id); v }
fn on_focus_in(e: Element, id: i64) -> Element { var v = e; v.handlers.focus_in = handler_id(id); v }
fn on_focus_out(e: Element, id: i64) -> Element { var v = e; v.handlers.focus_out = handler_id(id); v }
fn on_click_event(e: Element, id: i64) -> Element { var v = e; v.handlers.click = handler_id(id); v }
fn occlude(e: Element) -> Element { e.track_pointer() }
fn cursor_pointer(e: Element) -> Element { var v = e.track_pointer(); v.cursor = CursorStyle.PointingHand; v }
fn active(e: Element, fill: Rgba) -> Element { e.pressed(fill) }

fn listen(ui: Elements&, index: i64, kind: EventKind, id: i64, phase: Phase = Phase.Bubble, button: PointerButton = PointerButton.None, outside: bool = false) -> bool {
    let h = EventListener { owner: index, id: id, kind: kind, phase: phase, button: button, outside: outside, .. };
    if !ui.writable_record(index) || !h.valid_listener() { ui.failed = true; return false; }
    let e = ui.records[index].element;
    if !outside && pointer_event(kind) { ui.records[index].element.pointer_target = true; }
    if !e.disabled && !e.busy { ui.listeners.push(h); }
    true
}
fn register_handlers(ui: Elements&, i: i64, h: ElementHandlers) -> bool {
    if h.down != 0 && !ui.listen(i, EventKind.PointerDown, h.down, Phase.Bubble, h.down_button) { return false; }
    if h.up != 0 && !ui.listen(i, EventKind.PointerUp, h.up, Phase.Bubble, h.up_button) { return false; }
    if h.down_out != 0 && !ui.listen(i, EventKind.PointerDown, h.down_out, Phase.Capture, PointerButton.None, true) { return false; }
    if h.up_out != 0 && !ui.listen(i, EventKind.PointerUp, h.up_out, Phase.Capture, h.outside_button, true) { return false; }
    if h.motion != 0 && !ui.listen(i, EventKind.PointerMove, h.motion) { return false; }
    if h.hover != 0 && (!ui.listen(i, EventKind.Enter, h.hover, Phase.Capture) || !ui.listen(i, EventKind.Leave, h.hover)) { return false; }
    if h.key_down != 0 && !ui.listen(i, EventKind.KeyDown, h.key_down) { return false; }
    if h.key_up != 0 && !ui.listen(i, EventKind.KeyUp, h.key_up) { return false; }
    if h.scroll != 0 && !ui.listen(i, EventKind.Scroll, h.scroll) { return false; }
    if h.focus_in != 0 && !ui.listen(i, EventKind.FocusIn, h.focus_in, Phase.Capture) { return false; }
    if h.focus_out != 0 && !ui.listen(i, EventKind.FocusOut, h.focus_out) { return false; }
    if h.click != 0 && !ui.listen(i, EventKind.Click, h.click) { return false; }
    true
}
