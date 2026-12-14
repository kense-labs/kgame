namespace kgpui;
import std;
import math;
import dictionary;

enum DragPhase { Idle, Armed, Active }

struct DragSession {
    phase:         DragPhase = DragPhase.Idle,
    source_id:     i64,
    kind:          i64,
    payload:       i64,
    start_handler: i64,
    origin:        Point,
    position:      Point,
    over_id:       i64,
    threshold:     f32 = 4.0,
}

enum DragEvent {
    None,
    Started { source_id: i64, kind: i64, payload: i64, handler: i64, position: Point },
    Moved { source_id: i64, target_id: i64, kind: i64, payload: i64, handler: i64, position: Point },
    Dropped { source_id: i64, target_id: i64, kind: i64, payload: i64, handler: i64, position: Point },
    Cancelled { source_id: i64, kind: i64, payload: i64 },
}

fn valid_drag_source(src: DragSource) -> bool {
    if src.kind == 0 && src.payload == 0 && src.handler == 0 { return true; }
    src.kind > 0 && src.handler >= 0 && src.handler <= 9007199254740991
}

fn valid_drop_target(dst: DropTarget) -> bool {
    if dst.kind == 0 && dst.drop_handler == 0 && dst.move_handler == 0 { return true; }
    dst.kind >= 0 &&
        dst.drop_handler >= 0 && dst.drop_handler <= 9007199254740991 &&
        dst.move_handler >= 0 && dst.move_handler <= 9007199254740991 &&
        (dst.drop_handler > 0 || dst.move_handler > 0)
}

fn drag_exceeds_threshold(origin: Point, pos: Point, threshold: f32) -> bool {
    if !is_finite(origin.x) || !is_finite(origin.y) || !is_finite(pos.x) || !is_finite(pos.y) || !is_finite(threshold) || threshold < 0 {
        return false;
    }
    let dx = pos.x - origin.x;
    let dy = pos.y - origin.y;
    dx * dx + dy * dy >= threshold * threshold && (dx != 0 || dy != 0)
}

fn cancel_drag(session: DragSession&) -> DragEvent {
    let was_active = session.phase == DragPhase.Active;
    let src = session.source_id;
    let kind = session.kind;
    let payload = session.payload;
    session = DragSession { threshold: session.threshold, .. };
    if was_active { DragEvent.Cancelled { src, kind, payload } } else { DragEvent.None }
}

fn reconcile_drag(session: DragSession&, tree: Tree&) -> DragEvent {
    if session.phase == DragPhase.Idle { return DragEvent.None; }
    let found = tree.ids.get(session.source_id);
    guard found else { return session.cancel_drag(); }
    let idx: i64 = found;
    if idx < 0 || idx >= tree.nodes.len || !tree.nodes[idx].active || tree.nodes[idx].hidden ||
        tree.nodes[idx].drag_source.kind != session.kind {
        return session.cancel_drag();
    }
    if session.over_id > 0 {
        let over = tree.ids.get(session.over_id);
        if !over || !tree.nodes[over].active || tree.nodes[over].hidden { session.over_id = 0; }
    }
    DragEvent.None
}

fn find_drag_source(tree: Tree&, point: Point) -> i64 {
    var k = tree.order.len;
    while k > 0 {
        k--;
        var i = tree.order[k];
        let n = tree.nodes[i];
        if !n.active || n.hidden || (n.interactive && !n.enabled) { continue; }
        if !inside(intersection(n.bounds, n.mask), point.x, point.y) { continue; }
        while i >= 0 {
            let cur = tree.nodes[i];
            if !cur.active || cur.hidden { break; }
            if cur.drag_source.kind > 0 && (!cur.interactive || cur.enabled) { return i; }
            i = cur.parent;
        }
        return -1;
    }
    -1
}

fn find_drop_target<CanDrop>(tree: Tree&, session: DragSession, point: Point) -> i64 {
    if session.kind <= 0 { return -1; }
    var k = tree.order.len;
    while k > 0 {
        k--;
        let i = tree.order[k];
        let n = tree.nodes[i];
        if !n.active || n.hidden || (n.interactive && !n.enabled) { continue; }
        if !inside(intersection(n.bounds, n.mask), point.x, point.y) { continue; }
        let dst = n.drop_target;
        if (dst.drop_handler > 0 || dst.move_handler > 0) && (dst.kind == 0 || dst.kind == session.kind) {
            if CanDrop(n.id, session) { return i; }
        }
    }
    -1
}

fn is_drag_over(session: DragSession, tree: Tree&, element_id: i64, kind: i64 = 0) -> bool {
    if session.phase != DragPhase.Active || session.over_id <= 0 { return false; }
    if kind > 0 && session.kind != kind { return false; }
    tree.contains_target(element_id, session.over_id)
}

// Advance an in-app drag session from one window input.
// CanDrop(target_id, session) -> bool filters candidate drop targets dynamically.
fn step_drag<CanDrop>(session: DragSession&, tree: Tree&, input: WindowInput, threshold: f32 = 4.0) -> DragEvent {
    let stale = session.reconcile_drag(tree);
    match stale {
        Cancelled => { return stale; },
        _ => {},
    }
    match input {
        Blur => { return session.cancel_drag(); },
        Pointer p => {
            let pos = Point { p.x, p.y };
            if p.down {
                if p.up {
                    let ignored = session.cancel_drag();
                    return DragEvent.None;
                }
                let src_idx = tree.find_drag_source(pos);
                if src_idx >= 0 {
                    let n = tree.nodes[src_idx];
                    session = DragSession {
                        phase:         DragPhase.Armed,
                        source_id:     n.id,
                        kind:          n.drag_source.kind,
                        payload:       n.drag_source.payload,
                        start_handler: n.drag_source.handler,
                        origin:        pos,
                        position:      pos,
                        over_id:       0,
                        threshold:     if is_finite(threshold) && threshold >= 0 { threshold } else { 4.0 },
                    };
                } else {
                    let ignored = session.cancel_drag();
                }
                return DragEvent.None;
            }
            if session.phase == DragPhase.Idle { return DragEvent.None; }
            if session.phase == DragPhase.Armed {
                if p.up {
                    let ignored = session.cancel_drag();
                    return DragEvent.None;
                }
                if !drag_exceeds_threshold(session.origin, pos, session.threshold) {
                    session.position = pos;
                    return DragEvent.None;
                }
                session.phase = DragPhase.Active;
                session.position = pos;
                let dst_idx = tree.find_drop_target(session, pos) { tid, s => CanDrop(tid, s) };
                session.over_id = if dst_idx >= 0 { tree.nodes[dst_idx].id } else { 0 };
                return DragEvent.Started { session.source_id, session.kind, session.payload, session.start_handler, pos };
            }
            // Active drag
            session.position = pos;
            let dst_idx = tree.find_drop_target(session, pos) { tid, s => CanDrop(tid, s) };
            let target_id = if dst_idx >= 0 { tree.nodes[dst_idx].id } else { 0 };
            if p.up {
                let src = session.source_id;
                let kind = session.kind;
                let payload = session.payload;
                let drop_handler = if dst_idx >= 0 { tree.nodes[dst_idx].drop_target.drop_handler } else { 0 };
                session = DragSession { threshold: session.threshold, .. };
                if target_id > 0 && drop_handler > 0 {
                    return DragEvent.Dropped { src, target_id, kind, payload, drop_handler, pos };
                }
                return DragEvent.Cancelled { src, kind, payload };
            }
            session.over_id = target_id;
            let move_handler = if dst_idx >= 0 { tree.nodes[dst_idx].drop_target.move_handler } else { 0 };
            return DragEvent.Moved { session.source_id, target_id, session.kind, session.payload, move_handler, pos };
        },
        _ => DragEvent.None,
    }
}
