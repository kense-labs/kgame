namespace kgpui;
enum CursorStyle { Arrow, IBeam, Crosshair, ClosedHand, OpenHand, PointingHand, ResizeLeft, ResizeRight, ResizeLeftRight, ResizeUp, ResizeDown, ResizeUpDown, ResizeUpLeftDownRight, ResizeUpRightDownLeft, ResizeColumn, ResizeRow, IBeamCursorForVerticalLayout, OperationNotAllowed, DragLink, DragCopy, ContextualMenu, Wait, Progress, Move, Inherit }
fn css_cursor(style: CursorStyle) -> const u8[:] {
    match style {
        Arrow => "default",
        IBeam => "text",
        Crosshair => "crosshair",
        ClosedHand => "grabbing",
        OpenHand => "grab",
        PointingHand => "pointer",
        ResizeLeft => "w-resize",
        ResizeRight => "e-resize",
        ResizeLeftRight => "ew-resize",
        ResizeUp => "n-resize",
        ResizeDown => "s-resize",
        ResizeUpDown => "ns-resize",
        ResizeUpLeftDownRight => "nwse-resize",
        ResizeUpRightDownLeft => "nesw-resize",
        ResizeColumn => "col-resize",
        ResizeRow => "row-resize",
        IBeamCursorForVerticalLayout => "vertical-text",
        OperationNotAllowed => "not-allowed",
        DragLink => "alias",
        DragCopy => "copy",
        ContextualMenu => "context-menu",
        Wait => "wait",
        Progress => "progress",
        Move => "move",
        Inherit => "inherit",
    }
}

// Follow the same clipped, frontmost target as pointer dispatch. Disabled
// controls still occlude lower targets and may request NotAllowed.
fn cursor_at(tree: Tree&, x: f32, y: f32) -> CursorStyle {
    match tree.window_cursor { Inherit => {}, _ => { return tree.window_cursor; } }
    var i = tree.targets.len;
    while i > 0 {
        i -= 1;
        let t = tree.targets[i];
        if !inside(t.bounds, x, y) { continue; }
        let found = tree.ids.get(t.id);
        guard found else { return CursorStyle.Arrow; }
        var n: i64 = found;
        while n >= 0 {
            let style = tree.nodes[n].cursor_style;
            match style { Inherit => {}, _ => { return style; } }
            n = tree.nodes[n].parent;
        }
        break;
    }
    CursorStyle.Arrow
}
