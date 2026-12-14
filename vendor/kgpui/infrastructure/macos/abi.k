namespace macos;

// Apple 64-bit ABI. Only object, selector, pointer and integer arguments.
// Fixed arities matter on arm64. Geometry signatures follow below.
extern ptr fn pool_push(fp: u64) -> u64;
extern ptr fn pool_pop(fp: u64, token: u64);
extern ptr fn lookup(fp: u64, name: u64) -> u64;
extern ptr fn send0(fp: u64, obj: u64, sel: u64) -> u64;
extern ptr fn send1(fp: u64, obj: u64, sel: u64, a: u64) -> u64;
extern ptr fn send2(fp: u64, obj: u64, sel: u64, a: u64, b: u64) -> u64;
extern ptr fn notify0(fp: u64, obj: u64, sel: u64);
extern ptr fn notify1(fp: u64, obj: u64, sel: u64, a: u64);
extern ptr fn flag0(fp: u64, obj: u64, sel: u64) -> u8;
extern ptr fn flag1(fp: u64, obj: u64, sel: u64, a: u64) -> u8;
extern ptr fn flag2(fp: u64, obj: u64, sel: u64, a: u64, b: u64) -> u8;
extern ptr fn allocate_class(fp: u64, parent: u64, name: u64, extra: u64) -> u64;
extern ptr fn class_operation(fp: u64, type_id: u64);
extern ptr fn add_method(fp: u64, type_id: u64, sel: u64, imp: u64, encoding: u64) -> u8;
extern ptr fn flag3(fp: u64, obj: u64, sel: u64, a: u64, b: u64, c: u64) -> u8;

export raw "kgpui_menu_command" fn menu_command(target: u64, command: u64, sender: u64) {
    receive_command(target, command, sender);
}

export raw "kgpui_dock_menu" fn dock_callback(target: u64, command: u64, app: u64) -> u64 {
    if target != dock_proxy || dock_epoch == 0 { return 0; }
    dock_root
}
export raw "kgpui_dock_responds" fn dock_responds(target: u64, command: u64, requested: u64) -> u8 {
    if flag1(system.msg, dock_type, selector("instancesRespondToSelector:"), requested) != 0 { return 1; }
    if target != dock_proxy { return 0; }
    flag1(system.msg, prior_delegate, command, requested)
}
export raw "kgpui_dock_forward" fn dock_forward(target: u64, command: u64, requested: u64) -> u64 {
    if target != dock_proxy || flag1(system.msg, prior_delegate, selector("respondsToSelector:"), requested) == 0 { return 0; }
    prior_delegate
}

// AppKit geometry on Apple Silicon. NSRect is four CGFloat values.
struct AXRect { x: f64, y: f64, w: f64, h: f64 }
struct AXRange { location: u64, length: u64 }
extern ptr fn ax_rect(fp: u64, obj: u64, sel: u64) -> AXRect;
extern ptr fn ax_set_rect(fp: u64, obj: u64, sel: u64, rect: AXRect);
extern ptr fn ax_range(fp: u64, obj: u64, sel: u64) -> AXRange;
extern ptr fn ax_set_range(fp: u64, obj: u64, sel: u64, range: AXRange);
extern ptr fn ax_substring(fp: u64, obj: u64, sel: u64, range: AXRange) -> u64;
extern ptr fn ax_double_value(fp: u64, obj: u64, sel: u64) -> f64;
extern ptr fn ax_number(fp: u64, obj: u64, sel: u64, value: f64) -> u64;
extern ptr fn ax_post(fp: u64, obj: u64, notification: u64);
export raw "kgpui_ax_press" fn ax_press(obj: u64, cmd: u64) -> u8 {
    if ax_enqueue(obj, kgpui::AccessibleAction.Press, 0, AXRange { .. }) { return 1; }
    0
}
export raw "kgpui_ax_increment" fn ax_increment(obj: u64, cmd: u64) -> u8 {
    if ax_enqueue(obj, kgpui::AccessibleAction.Increment, 0, AXRange { .. }) { return 1; }
    0
}
export raw "kgpui_ax_decrement" fn ax_decrement(obj: u64, cmd: u64) -> u8 {
    if ax_enqueue(obj, kgpui::AccessibleAction.Decrement, 0, AXRange { .. }) { return 1; }
    0
}
export raw "kgpui_ax_focus" fn ax_focus(obj: u64, cmd: u64, focused: u8) {
    if focused != 0 { let queued = ax_enqueue(obj, kgpui::AccessibleAction.Focus, 0, AXRange { .. }); }
}
export raw "kgpui_ax_value" fn ax_value(obj: u64, cmd: u64, value: u64) {
    let i = ax_index(obj);
    if i < 0 { return; }
    let kind = if ax_items[i].node.adjustable() { kgpui::AccessibleAction.Number } else { kgpui::AccessibleAction.Value };
    let queued = ax_enqueue(obj, kind, value, AXRange { .. });
}
export raw "kgpui_ax_select" fn ax_select(obj: u64, cmd: u64, range: AXRange) {
    let queued = ax_enqueue(obj, kgpui::AccessibleAction.Select, 0, range);
}
export raw "kgpui_ax_allowed" fn ax_allowed(obj: u64, cmd: u64, requested: u64) -> u8 {
    if allow_accessibility(obj, cmd, requested) { return 1; }
    0
}

struct NativePoint { x: f64, y: f64 }
extern ptr fn drag_location(fp: u64, obj: u64, sel: u64) -> NativePoint;
extern ptr fn convert_location(fp: u64, obj: u64, sel: u64, point: NativePoint, view: u64) -> NativePoint;
export raw "kgpui_drag_hover" fn drag_hover(view: u64, cmd: u64, sender: u64) -> u64 {
    drag_update(view, cmd, sender)
}
export raw "kgpui_drag_submit" fn drag_submit(view: u64, cmd: u64, sender: u64) -> u8 {
    if drag_update(view, cmd, sender) != 0 { return 1; }
    0
}
export raw "kgpui_drag_exit" fn drag_exit(view: u64, cmd: u64, sender: u64) {
    if view == drop_view && (sender == 0 || get(sender, "draggingSequenceNumber") == drop_sequence) { finish_drag(); }
}
extern ptr fn drag_image(fp: u64, obj: u64, sel: u64, rect: AXRect, image: u64);
extern ptr fn drag_begin(fp: u64, obj: u64, sel: u64, items: u64, event: u64, source: u64) -> u64;
extern ptr fn window_location(fp: u64, obj: u64, sel: u64, point: NativePoint) -> NativePoint;
extern ptr fn adopt_protocol(fp: u64, cls: u64, proto: u64) -> u8;
export raw "kgpui_drag_mouse" fn drag_mouse(view: u64, cmd: u64, event: u64) {
    if view == drop_view {
        release_drag_event();
        if cmd == selector("mouseDown:") { source_event = get(event, "retain"); }
    }
    notify1(system.msg, get(view, "nextResponder"), cmd, event);
}
export raw "kgpui_drag_first_mouse" fn drag_first_mouse(view: u64, cmd: u64, event: u64) -> u8 {
    flag1(system.msg, get(view, "superview"), cmd, event)
}
export raw "kgpui_drag_mask" fn drag_mask(view: u64, cmd: u64, session: u64, context: i64) -> u64 {
    if view != drop_view { return 0; }
    if context == 1 && source_move { return 17; }
    1
}
export raw "kgpui_drag_end" fn drag_end(view: u64, cmd: u64, session: u64, point: NativePoint, operation: u64) {
    end_source(view, session, point, operation);
}
