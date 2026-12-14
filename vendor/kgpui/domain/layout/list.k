namespace kgpui;
import std;
import math;

// In-order AVL sequence. Slot zero is the empty tree. A run represents
// consecutive equal heights, including unmeasured rows at the estimate.
struct HeightRun {
    left:   i64, right: i64, depth: i64, count: i64, sum: f64,
    length: i64, height: f32,
}
root struct Heights { runs: HeightRun[>..<], spare: i64[>..<], head: i64 }
fn row_count(h: Heights&) -> i64 {
    if h.head == 0 { return 0; }
    h.runs[h.head].count
}
fn new_run(h: Heights&, length: i64, height: f32) -> i64 {
    let run = HeightRun { 0, 0, 1, length, length * (height as f64), length, height };
    if h.spare.len > 0 {
        let id = h.spare.pop();
        h.runs[id] = run;
        return id;
    }
    h.runs.push(run);
    h.runs.len - 1
}
fn reset(h: Heights&, count: i64, estimate: f32) -> bool {
    if count < 0 || estimate <= 0 || !is_finite(estimate) { return false; }
    h.runs.clear();
    h.spare.clear();
    h.runs.push(HeightRun { .. });
    h.head = 0;
    if count > 0 { let id = h.new_run(count, estimate); h.head = id; }
    true
}
fn link_run(h: Heights&, l: i64, id: i64, r: i64) -> i64 {
    let a = h.runs[l];
    let b = h.runs[r];
    let n = h.runs[id];
    h.runs[id] = HeightRun { l, r, 1 + max(a.depth, b.depth), a.count + n.length + b.count,
        a.sum + n.length * (n.height as f64) + b.sum, n.length, n.height };
    id
}
// After descending the taller spine in join_runs the difference is at most two.
fn balance_runs(h: Heights&, l: i64, id: i64, r: i64) -> i64 {
    let a = h.runs[l];
    let b = h.runs[r];
    if a.depth > b.depth + 1 {
        let c = h.runs[a.right];
        if c.depth > h.runs[a.left].depth {
            let x = h.link_run(a.left, l, c.left);
            let y = h.link_run(c.right, id, r);
            return h.link_run(x, a.right, y);
        }
        let y = h.link_run(a.right, id, r);
        return h.link_run(a.left, l, y);
    }
    if b.depth > a.depth + 1 {
        let c = h.runs[b.left];
        if c.depth > h.runs[b.right].depth {
            let x = h.link_run(l, id, c.left);
            let y = h.link_run(c.right, r, b.right);
            return h.link_run(x, b.left, y);
        }
        let x = h.link_run(l, id, b.left);
        return h.link_run(x, r, b.right);
    }
    h.link_run(l, id, r)
}
recursive fn join_runs(h: Heights&, l: i64, id: i64, r: i64) -> i64 {
    let a = h.runs[l];
    let b = h.runs[r];
    if a.depth > b.depth + 1 {
        let y = h.join_runs(a.right, id, r);
        return h.balance_runs(a.left, l, y);
    }
    if b.depth > a.depth + 1 {
        let x = h.join_runs(l, id, b.left);
        return h.balance_runs(x, r, b.right);
    }
    h.link_run(l, id, r)
}
recursive fn split_runs(h: Heights&, id: i64, pos: i64) -> i64, i64 {
    let n = h.runs[id];
    if pos == 0 { return 0, id; }
    if pos == n.count { return id, 0; }
    let cut = pos - h.runs[n.left].count;
    if cut <= 0 {
        let l, mid = h.split_runs(n.left, pos);
        let r = h.join_runs(mid, id, n.right);
        return l, r;
    }
    if cut >= n.length {
        let mid, r = h.split_runs(n.right, cut - n.length);
        let l = h.join_runs(n.left, id, mid);
        return l, r;
    }
    h.runs[id].length = cut;
    let other = h.new_run(n.length - cut, n.height);
    let l = h.join_runs(n.left, id, 0);
    let r = h.join_runs(0, other, n.right);
    return l, r;
}
fn concat_runs(h: Heights&, left: i64, right: i64) -> i64 {
    if left == 0 || right == 0 { return left + right; }
    var a = left;
    var b = right;
    while h.runs[a].right != 0 { a = h.runs[a].right; }
    while h.runs[b].left != 0 { b = h.runs[b].left; }
    let l, id = h.split_runs(left, h.runs[left].count - h.runs[a].length);
    if h.runs[id].height != h.runs[b].height { return h.join_runs(l, id, right); }
    let other, r = h.split_runs(right, h.runs[b].length);
    h.runs[id].length += h.runs[other].length;
    h.spare.push(other);
    h.join_runs(l, id, r)
}
recursive fn free_runs(h: Heights&, id: i64) {
    if id == 0 { return; }
    let n = h.runs[id];
    h.free_runs(n.left);
    h.free_runs(n.right);
    h.spare.push(id);
}
recursive fn build_runs(h: Heights&, ids: const i64[:]) -> i64 {
    if ids.len == 0 { return 0; }
    let mid = ids.len / 2;
    let l = h.build_runs(ids[..mid]);
    let r = h.build_runs(ids[mid + 1..]);
    h.link_run(l, ids[mid], r)
}
fn replace_runs(h: Heights&, start: i64, remove: i64, added: const f32[:], repeat_count: i64 = 0, estimate: f32 = 0) {
    if h.runs.len == 0 { h.runs.push(HeightRun { .. }); }
    let left, tail = h.split_runs(h.head, start);
    let old, right = h.split_runs(tail, remove);
    h.free_runs(old);
    var ids: i64[>..<] = [];
    if repeat_count > 0 { ids.push(h.new_run(repeat_count, estimate)); }
    var i = 0;
    while i < added.len {
        let begin = i;
        i++;
        while i < added.len && added[i] == added[begin] { i++; }
        ids.push(h.new_run(i - begin, added[begin]));
    }
    let mid = h.build_runs(ids);
    let first = h.concat_runs(left, mid);
    let head = h.concat_runs(first, right);
    h.head = head;
}
fn measure(h: Heights&, index: i64, height: f32) -> bool {
    if index < 0 || index >= h.row_count() || height <= 0 || !is_finite(height) { return false; }
    if h.row_height(index) != height { h.replace_runs(index, 1, [height]); }
    true
}
fn row_height(h: Heights&, index: i64) -> f32 {
    var pos = index;
    var id = h.head;
    while id != 0 {
        let n = h.runs[id];
        let cut = pos - h.runs[n.left].count;
        if cut < 0 { id = n.left; }
        else if cut < n.length { return n.height; }
        else { pos = cut - n.length; id = n.right; }
    }
    0
}
fn prefix(h: Heights&, end: i64) -> f64 {
    var pos = clamp(end, 0, h.row_count());
    var id = h.head;
    var total: f64 = 0;
    while pos > 0 {
        let n = h.runs[id];
        let a = h.runs[n.left];
        if pos <= a.count { id = n.left; continue; }
        pos -= a.count;
        total += a.sum + min(n.length, pos) * (n.height as f64);
        pos -= n.length;
        id = n.right;
    }
    total
}
fn row_at(h: Heights&, y: f64) -> i64 {
    if !(y > 0) { return 0; }
    var pos = 0;
    var id = h.head;
    var top: f64 = 0;
    while id != 0 {
        let n = h.runs[id];
        let a = h.runs[n.left];
        if y < top + a.sum { id = n.left; continue; }
        top += a.sum;
        pos += a.count;
        if y < top + n.length * (n.height as f64) {
            return pos + (((y - top) / n.height) as! i64);
        }
        pos += n.length;
        top += n.length * (n.height as f64);
        id = n.right;
    }
    pos
}
fn visible(h: Heights&, viewport: f64, scroll: f64, overscan: i64) -> Visible {
    let count = h.row_count();
    if count == 0 || viewport <= 0 { return Visible { .. }; }
    let extra = clamp(overscan, 0, count);
    let top = clamp(scroll, 0.0, max(0.0, h.prefix(count) - viewport));
    let first = max(0, h.row_at(top) - extra);
    let bottom = top + viewport;
    let last = h.row_at(bottom);
    let end = if last < count && h.prefix(last) < bottom { last + 1 } else { last };
    Visible { first, end + min(count - end, extra), (h.prefix(first) - top) as f32 }
}

struct ListView { viewport: Rect, offset: f64, overscan: i64 }
fn scroll_to(view: ListView&, h: Heights&, offset: f64) {
    view.offset = clamp(offset, 0.0, max(0.0, h.prefix(h.row_count()) - view.viewport.h));
}
fn reveal_row(view: ListView&, h: Heights&, index: i64) -> bool {
    if index < 0 || index >= h.row_count() { return false; }
    let y = h.prefix(index);
    let end = y + h.row_height(index);
    if y < view.offset || h.row_height(index) >= view.viewport.h { view.scroll_to(h, y); }
    else if end > view.offset + view.viewport.h { view.scroll_to(h, end - view.viewport.h); }
    true
}
// Preserve the visible anchor when a row above it receives its final height.
fn resize_row(view: ListView&, h: Heights&, index: i64, height: f32) -> bool {
    if index < 0 || index >= h.row_count() { return false; }
    let first = h.row_at(view.offset);
    let old = h.row_height(index);
    if !h.measure(index, height) { return false; }
    var target = view.offset;
    if index < first { target += height - old; }
    if index == first && target >= h.prefix(index + 1) { target = h.prefix(index); }
    view.scroll_to(h, target);
    true
}
// Reuse the caller's arena. Only visible rows and their overscan enter it.
// Callback arguments are row index, uncut bounds, and clipped hit rectangle.
fn each_row<F>(view: ListView&, h: Heights&) {
    let v = view.viewport;
    let span = h.visible(v.h, view.offset, view.overscan);
    var y = v.y + span.offset;
    for i in span.first..span.end {
        let row = Rect { v.x, y, v.w, h.row_height(i) };
        F(i, row, intersection(row, v));
        y += row.h;
    }
}

// Preserve the same visible row and its intra-row offset across a splice.
// If it was removed, align the first replacement or successor to the top.
fn splice_rows(view: ListView&, h: Heights&, start: i64, remove: i64, added: const f32[:]) -> bool {
    let count = h.row_count();
    if start < 0 || start > count || remove < 0 || remove > count - start { return false; }
    if added.len > 9223372036854775807 - (count - remove) { return false; }
    for height in added { if height <= 0 || !is_finite(height) { return false; } }
    let anchor = h.row_at(view.offset);
    let inset = view.offset - h.prefix(anchor);
    let end = start + remove;
    h.replace_runs(start, remove, added);
    var target = view.offset;
    if anchor >= count { target = 0; }
    else if anchor >= end { target = h.prefix(anchor - remove + added.len) + inset; }
    else if anchor >= start { target = h.prefix(start); }
    view.scroll_to(h, target);
    true
}

struct Visible { first: i64, end: i64, offset: f32 }
fn uniform_list(count: i64, height: f32, viewport: f32, scroll: f32, overscan: i64) -> Visible {
    if count <= 0 || height <= 0 || viewport <= 0 || !is_finite(height) || !is_finite(viewport) || !is_finite(scroll) { return Visible { .. }; }
    let extra = clamp(overscan, 0, count);
    let step = height as f64;
    let top = clamp(scroll as f64, 0.0, max(0.0, count * step - viewport));
    let start = top / step;
    let first = max(0, (if start >= count { count } else { floor(start) as i64 }) - extra);
    let bottom = (top + viewport) / step;
    let last = if bottom >= count { count } else { ceil(bottom) as i64 };
    Visible { first, last + min(extra, count - last), (first * step - top) as f32 }
}
