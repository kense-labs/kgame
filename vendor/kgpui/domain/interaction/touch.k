namespace kgpui;
import math;
import std;

enum TouchPhase { Begin, Move, End, Cancel }
struct Contact { device: u64, finger: u64, x: f32, y: f32 }
root struct Touches {
    points: Contact[>..<], origin_x: f32, origin_y: f32, panning: bool,
}
struct TouchChange {
    accepted: bool, action: i64, count: i64,
    x:        f32, y: f32, dx: f32, dy: f32, scale: f32 = 1, rotation: f32,
}

fn clear_touches(t: Touches&, state: State&) {
    if t.points.len > 0 { state.capture = 0; state.hover = 0; }
    t.points.clear();
    t.panning = false;
}

// Fit the translation, rotation and uniform scale between consecutive
// point clouds. Match contacts by identity, never by platform event order.
// Membership changes establish a fresh baseline without moving the content.
fn transform(t: Touches&, index: i64, point: Contact) -> TouchChange {
    let count = t.points.len;
    let old = t.points[index];
    var x: f64 = 0;
    var y: f64 = 0;
    for p in t.points { x += p.x; y += p.y; }
    x /= count;
    y /= count;
    let dx = ((point.x as f64) - old.x) / count;
    let dy = ((point.y as f64) - old.y) / count;
    var change = TouchChange { accepted: true, count: count, x: (x + dx) as f32, y: (y + dy) as f32, dx: dx as f32, dy: dy as f32, .. };
    if count > 1 {
        var spread: f64 = 0;
        for p in t.points {
            let a = p.x - x;
            let b = p.y - y;
            spread += a * a + b * b;
        }
        // Only one contact changed. The centered coordinates sum to zero.
        if spread > 0 {
            let a = old.x - x;
            let b = old.y - y;
            let dot = spread + count * (a * dx + b * dy);
            let cross = count * (a * dy - b * dx);
            change.scale = (sqrt(dot * dot + cross * cross) / spread) as f32;
            if dot != 0 || cross != 0 { change.rotation = atan2(cross, dot) as f32; }
        }
    }
    t.points[index] = point;
    change
}

// Only a single unmoved contact may activate. A second finger, a cancelled
// contact or passing the slop threshold suppresses taps until all lift.
fn touch(t: Touches&, tree: Tree&, state: State&, phase: TouchPhase, p: Contact, slop: f32 = 6) -> TouchChange {
    var index = -1;
    for i in t.points.len {
        let item = t.points[i];
        if p.device == item.device && p.finger == item.finger { index = i; break; }
    }
    let ignored = TouchChange { count: t.points.len, .. };
    let cancel = match phase { Cancel => true, _ => false };
    if !cancel && (!is_finite(p.x) || !is_finite(p.y) || !is_finite(slop) || slop < 0) { return ignored; }
    if match phase { Begin => true, _ => false } {
        if index >= 0 { return ignored; }
        if t.points.len == 0 {
            t.origin_x = p.x;
            t.origin_y = p.y;
            t.panning = false;
            let down = dispatch(state, tree.targets, Input { x: p.x, y: p.y, down: true, .. });
        } else {
            t.panning = true;
            state.capture = 0;
            state.hover = 0;
        }
        t.points.push(p);
        return TouchChange { accepted: true, count: t.points.len, x: p.x, y: p.y, .. };
    }
    if index < 0 { return ignored; }
    var change = TouchChange { accepted: true, .. };
    if !cancel {
        change = t.transform(index, p);
        if !t.panning {
            let dx = p.x - t.origin_x;
            let dy = p.y - t.origin_y;
            if (dx != 0 || dy != 0) && dx * dx + dy * dy >= slop * slop {
                t.panning = true;
                state.capture = 0;
                state.hover = 0;
                change.dx = dx;
                change.dy = dy;
            } else {
                change.dx = 0;
                change.dy = 0;
                let up = match phase { End => true, _ => false };
                change.action = dispatch(state, tree.targets, Input { x: p.x, y: p.y, up: up, .. });
            }
        }
    }
    if match phase { Move => true, _ => false } { return change; }
    let last = t.points.pop();
    if index < t.points.len { t.points[index] = last; }
    state.capture = 0;
    state.hover = 0;
    t.panning = t.points.len > 0;
    change.count = t.points.len;
    change
}
