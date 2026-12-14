namespace kgpui;

fn on_drag(e: Element, kind: i64, payload: i64, handler: i64 = 0) -> Element {
    var v = e.track_pointer();
    v.drag_source = DragSource {
        kind:    if kind > 0 { kind } else { -1 },
        payload: payload,
        handler: if handler >= 0 { handler } else { -1 },
    };
    v
}

fn on_drop(e: Element, kind: i64, handler: i64) -> Element {
    var v = e.track_pointer();
    v.drop_target.kind = if kind >= 0 { kind } else { -1 };
    v.drop_target.drop_handler = if handler > 0 { handler } else { -1 };
    v
}

fn on_drag_move(e: Element, kind: i64, handler: i64) -> Element {
    var v = e.track_pointer();
    v.drop_target.kind = if kind >= 0 { kind } else { -1 };
    v.drop_target.move_handler = if handler > 0 { handler } else { -1 };
    v
}

fn drag_over(e: Element, fill: Rgba, kind: i64 = 0) -> Element {
    var v = e;
    v.has_drag_over = true;
    v.drag_over_fill = fill;
    v.drag_over_kind = if kind >= 0 { kind } else { -1 };
    v
}

fn drag_over(e: Element, fill: Hsla, kind: i64 = 0) -> Element {
    e.drag_over(fill.to_rgb(), kind)
}
