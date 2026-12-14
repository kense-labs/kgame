namespace kgpui;
import math;
import std;

// Heights stays separate so fixed and measured lists share the same run tree.
enum ScrollStrategy { Nearest, Top, Center, Bottom }
enum FollowMode { Normal, Tail }
enum ListAlignment { Top, Bottom }
struct ListOffset { index: i64, within: f64 }
struct ListRequest { index: i64, strategy: ScrollStrategy, strict: bool, margin: i64 }
struct ListState {
    view:    ListView, alignment: ListAlignment, flipped: bool,
    follow:  FollowMode, following: bool, dragging: bool, ready: bool,
    request: ListRequest, pending: bool,
}
fn list_limit(list: ListState, h: Heights&) -> f64 {
    max(0.0, h.prefix(h.row_count()) - list.view.viewport.h)
}
fn is_scrollable(list: ListState, h: Heights&) -> bool { list.ready && list.list_limit(h) > 0 }
fn is_scrolled_to_end(list: ListState, h: Heights&) -> bool {
    list.ready && list.view.offset >= list.list_limit(h)
}
fn set_follow_mode(list: ListState&, mode: FollowMode) {
    list.follow = mode;
    list.following = mode == FollowMode.Tail;
    if list.following { list.pending = false; }
}
fn pause_following_tail(list: ListState&) { list.following = false; }
fn scroll_to_end(list: ListState&, h: Heights&) {
    list.pending = false;
    list.view.offset = list.list_limit(h);
    list.following = list.follow == FollowMode.Tail;
}
fn scroll_by(list: ListState&, h: Heights&, delta: f64) -> bool {
    if !list.ready || !is_finite(delta) || delta == 0 { return false; }
    let before = list.view.offset;
    list.view.scroll_to(h, before + delta);
    list.pending = false;
    list.following = list.follow == FollowMode.Tail && list.is_scrolled_to_end(h);
    before != list.view.offset
}
fn item_start(list: ListState, h: Heights&, index: i64) -> f64 {
    let total = h.prefix(h.row_count());
    let gap = if list.alignment == ListAlignment.Bottom { max(0.0, list.view.viewport.h - total) } else { 0.0 };
    gap + (if list.flipped { total - h.prefix(index + 1) } else { h.prefix(index) })
}
fn logical_scroll_top(list: ListState, h: Heights&) -> ListOffset {
    let count = h.row_count();
    if count == 0 { return ListOffset { 0, 0 }; }
    var i = min(count - 1, h.row_at(list.view.offset));
    if list.flipped {
        let edge = h.prefix(count) - list.view.offset;
        i = h.row_at(edge);
        if i > 0 && h.prefix(i) == edge { i--; }
        i = min(count - 1, i);
    }
    ListOffset { i, max(0.0, list.view.offset - list.item_start(h, i)) }
}
fn bounds_for_item(list: ListState, h: Heights&, index: i64) -> Rect, bool {
    if !list.ready || index < 0 || index >= h.row_count() { return Rect { .. }, false; }
    let v = list.view.viewport;
    let y = list.item_start(h, index) - list.view.offset;
    return Rect { v.x, v.y + (y as f32), v.w, h.row_height(index) }, true;
}
fn scroll_to(list: ListState&, h: Heights&, anchor: ListOffset) -> bool {
    if anchor.index < 0 || anchor.index >= h.row_count() || !is_finite(anchor.within) || anchor.within < 0 { return false; }
    list.pending = false;
    list.view.scroll_to(h, list.item_start(h, anchor.index) + anchor.within);
    list.following = list.follow == FollowMode.Tail && list.is_scrolled_to_end(h);
    true
}
fn scroll_to_item(list: ListState&, index: i64, strategy: ScrollStrategy = ScrollStrategy.Nearest, margin: i64 = 0, strict: bool = false) -> bool {
    if index < 0 || margin < 0 { return false; }
    list.request = ListRequest { index, strategy, strict, margin };
    list.pending = true;
    list.following = false;
    true
}
fn scroll_to_item_strict(list: ListState&, index: i64, strategy: ScrollStrategy, margin: i64 = 0) -> bool {
    list.scroll_to_item(index, strategy, margin, true)
}
fn scroll_to_reveal_item(list: ListState&, index: i64) -> bool { list.scroll_to_item(index) }
fn layout_list(list: ListState&, h: Heights&, viewport: Rect) -> bool {
    if viewport.w <= 0 || viewport.h <= 0 || !is_finite(viewport.x + viewport.w) || !is_finite(viewport.y + viewport.h) { return false; }
    let first = !list.ready;
    list.ready = true;
    list.view.viewport = viewport;
    if list.following || (first && list.alignment == ListAlignment.Bottom) { list.view.offset = list.list_limit(h); }
    else { list.view.scroll_to(h, list.view.offset); }
    let req = list.request;
    if !list.pending || req.index >= h.row_count() { return true; }
    list.pending = false;
    let start = list.item_start(h, req.index);
    let height = h.row_height(req.index) as f64;
    let end = start + height;
    let margin = height * req.margin;
    let above = start < list.view.offset + margin;
    let below = end > list.view.offset + viewport.h;
    if !req.strict && !above && !below { return true; }
    let target = match req.strategy {
        Top => start - margin,
        Center => start + (height - viewport.h - margin) / 2,
        Bottom => end - viewport.h,
        Nearest => if above { start - margin } else if below { end - viewport.h } else { list.view.offset },
    };
    list.view.scroll_to(h, target);
    true
}
fn visible_rows(list: ListState, h: Heights&) -> Visible {
    if !list.ready || h.row_count() == 0 { return Visible { .. }; }
    let y = if list.flipped { list.list_limit(h) - list.view.offset } else { list.view.offset };
    let span = h.visible(list.view.viewport.h, y, list.view.overscan);
    let first = if list.flipped { span.end - 1 } else { span.first };
    Visible { span.first, span.end, (list.item_start(h, first) - list.view.offset) as f32 }
}
fn each_row<F>(list: ListState, h: Heights&) {
    let span = list.visible_rows(h);
    var cursor: f64 = span.offset;
    let v = list.view.viewport;
    for j in span.end - span.first {
        let index = if list.flipped { span.end - j - 1 } else { span.first + j };
        let r = Rect { v.x, v.y + (cursor as f32), v.w, h.row_height(index) };
        F(index, r, intersection(r, v));
        cursor += r.h;
    }
}
fn preserve_list(list: ListState&, h: Heights&, anchor: ListOffset, previous_limit: f64) {
    let limit = list.list_limit(h);
    if list.following { list.view.offset = limit; }
    else if list.dragging && previous_limit > 0 { list.view.scroll_to(h, list.view.offset / previous_limit * limit); }
    else if anchor.index >= 0 && anchor.index < h.row_count() {
        list.view.scroll_to(h, list.item_start(h, anchor.index) + min(anchor.within, h.row_height(anchor.index)));
    } else { list.view.scroll_to(h, list.view.offset); }
}
// Validate all measurements before modifying the index. Capture one anchor
// across the batch, even when rows on both sides of it change.
fn remeasure_items<F>(list: ListState&, h: Heights&, first: i64, end: i64) -> bool {
    if first < 0 || end < first || end > h.row_count() { return false; }
    var sizes: f32[>..<] = [];
    for index in first..end {
        let height: f32 = F(index);
        if !is_finite(height) || height <= 0 { return false; }
        sizes.push(height);
    }
    if end > h.row_count() { return false; }
    if first == end { return true; }
    let anchor = list.logical_scroll_top(h);
    let limit = list.list_limit(h);
    h.replace_runs(first, end - first, sizes);
    list.preserve_list(h, anchor, limit);
    true
}
fn splice(list: ListState&, h: Heights&, first: i64, remove: i64, count: i64, estimate: f32) -> bool {
    let n = h.row_count();
    if first < 0 || first > n || remove < 0 || remove > n - first || count < 0 || count > 9223372036854775807 - (n - remove) || !is_finite(estimate) || estimate <= 0 { return false; }
    var anchor = list.logical_scroll_top(h);
    let limit = list.list_limit(h);
    if n == 0 { anchor.index = -1; }
    else if anchor.index >= first + remove { anchor.index = anchor.index - remove + count; }
    else if anchor.index >= first { anchor = ListOffset { first, 0 }; }
    h.replace_runs(first, remove, [], count, estimate);
    list.preserve_list(h, anchor, limit);
    true
}
fn scrollbar_drag_started(list: ListState&) { list.dragging = true; }
fn scrollbar_drag_ended(list: ListState&) { list.dragging = false; }
fn set_offset_from_scrollbar(list: ListState&, h: Heights&, offset: f64) -> bool {
    if !list.ready || !is_finite(offset) { return false; }
    list.scroll_by(h, offset - list.view.offset)
}
fn item_is_above_viewport(list: ListState, h: Heights&, index: i64) -> bool {
    let r, ok = list.bounds_for_item(h, index);
    ok && r.y + r.h <= list.view.viewport.y
}
fn item_is_below_viewport(list: ListState, h: Heights&, index: i64) -> bool {
    let r, ok = list.bounds_for_item(h, index);
    ok && r.y >= list.view.viewport.y + list.view.viewport.h
}
