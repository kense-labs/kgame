namespace kgpui;
import std;
import math;

// Directional UTF-16 offsets. (-1,-1) means the host supplied no range.
struct Utf16Range { anchor: i64 = -1, cursor: i64 = -1 }
fn absent(r: Utf16Range) -> bool { r.anchor == -1 && r.cursor == -1 }
fn within(r: Utf16Range, length: i64) -> bool { min(r.anchor, r.cursor) >= 0 && max(r.anchor, r.cursor) <= length }
fn utf16_length(s: const u8[:]) -> i64 {
    var at = 0;
    var units = 0;
    while at < s.len {
        let cp, n = utf8_decode(s, at);
        units += if cp > 65535 { 2 } else { 1 };
        at += n;
    }
    units
}
fn selection_indices(e: Editor&, range: Utf16Range) -> Selection {
    Selection { e.grapheme_offset(range.anchor, range.anchor > range.cursor),
                e.grapheme_offset(range.cursor, range.cursor > range.anchor) }
}
fn selected_text_range(e: Editor&) -> Utf16Range {
    if e.composing {
        var display = Editor { .. };
        if !e.preview(display) { return Utf16Range { .. }; }
        return Utf16Range { display.units[display.selection.anchor], display.units[display.selection.cursor] };
    }
    Utf16Range { e.utf16_offset(e.selection.anchor), e.utf16_offset(e.selection.cursor) }
}
fn marked_text_range(e: Editor&) -> Utf16Range {
    if e.composing { e.marked } else { Utf16Range { .. } }
}
fn set_selected_text_range(e: Editor&, range: Utf16Range) -> bool {
    if e.units.len == 0 { return false; }
    if e.composing {
        var display = Editor { .. };
        if !e.preview(display) || !range.within(display.units[display.units.len - 1]) { return false; }
        display.selection = display.selection_indices(range);
        e.marked_selection = display.selected_text_range();
        return true;
    }
    if !range.within(e.units[e.units.len - 1]) { return false; }
    let indices = e.selection_indices(range);
    e.select_range(indices.anchor, indices.cursor)
}
// Render a provisional document. Never push preview changes onto either
// editor's undo stack. The original selection survives cancellation.
fn preview(e: Editor&, display: Editor&) -> bool {
    if !e.composing { return false; }
    var value: u8[>..] = [];
    value.append(e.text[..e.boundaries[e.replacement.anchor]]);
    value.append(e.preedit);
    value.append(e.text[e.boundaries[e.replacement.cursor]..]);
    if !display.load_text(value) { return false; }
    display.set_direction(e.direction);
    let selected = display.selection_indices(e.marked_selection);
    display.select_range(selected.anchor, selected.cursor)
}
fn text_for_range(e: Editor&, range: Utf16Range, out: u8[>..<]&) -> Utf16Range {
    var display = Editor { .. };
    if e.composing {
        if !e.preview(display) { return Utf16Range { .. }; }
        return display.copy_text_range(range, out);
    }
    e.copy_text_range(range, out)
}
fn copy_text_range(e: Editor&, range: Utf16Range, out: u8[>..<]&) -> Utf16Range {
    if e.units.len == 0 || !range.within(e.units[e.units.len - 1]) { return Utf16Range { .. }; }
    let s = e.selection_indices(range);
    out.clear();
    out.append(e.text[e.boundaries[min(s.anchor, s.cursor)]..e.boundaries[max(s.anchor, s.cursor)]]);
    Utf16Range { e.units[s.anchor], e.units[s.cursor] }
}
// A new mark may replace part of a previous one or extend outside it.
// Keep the union as one provisional splice against the committed document.
fn replace_and_mark(e: Editor&, text: const u8[:], selected: Utf16Range = Utf16Range { .. }, range: Utf16Range = Utf16Range { .. }) -> bool {
    if e.units.len == 0 || !valid_utf8(text) { return false; }
    let length = utf16_length(text);
    let relative = if selected.absent() { Utf16Range { length, length } } else { selected };
    if !relative.within(length) { return false; }
    var left = min(e.selection.anchor, e.selection.cursor);
    var right = max(e.selection.anchor, e.selection.cursor);
    var before: u8[>..] = [];
    var after:  u8[>..] = [];
    if e.composing {
        left = e.replacement.anchor;
        right = e.replacement.cursor;
        let base = e.boundaries[left];
        if range.absent() || (range.anchor == e.marked.anchor && range.cursor == e.marked.cursor) {
            // Preserve exact byte endpoints even when a mark joins its neighbor.
            before.append(e.preedit[..e.mark_bytes.anchor]);
            after.append(e.preedit[e.mark_bytes.cursor..]);
        } else {
            var display = Editor { .. };
            if !e.preview(display) || !range.within(display.units[display.units.len - 1]) { return false; }
            let indices = display.selection_indices(range);
            let start = display.boundaries[min(indices.anchor, indices.cursor)];
            let end = display.boundaries[max(indices.anchor, indices.cursor)];
            let delta = display.text.len - e.text.len;
            if start < base { left = boundary_at_or_after(e.boundaries, start); }
            if end > base + e.preedit.len { right = boundary_at_or_after(e.boundaries, end - delta); }
            let outer_left = e.boundaries[left];
            let outer_right = e.boundaries[right] + delta;
            if outer_left > start || outer_right < end { return false; }
            before.append(display.text[outer_left..start]);
            after.append(display.text[end..outer_right]);
        }
    } else if !range.absent() {
        if !range.within(e.units[e.units.len - 1]) { return false; }
        let indices = e.selection_indices(range);
        left = min(indices.anchor, indices.cursor);
        right = max(indices.anchor, indices.cursor);
    }
    let start = e.units[left] + utf16_length(before);
    e.preedit.clear();
    e.preedit.append(before);
    e.preedit.append(text);
    e.preedit.append(after);
    e.composing = true;
    e.replacement = Selection { left, right };
    e.mark_bytes = Selection { before.len, before.len + text.len };
    e.marked = Utf16Range { start, start + length };
    e.marked_selection = Utf16Range { start + relative.anchor, start + relative.cursor };
    true
}
// Accept the preview as one history record and preserve the IME's caret.
fn unmark_text(e: Editor&) -> bool {
    if !e.composing { return false; }
    let left = e.replacement.anchor;
    let right = e.replacement.cursor;
    let selected = e.marked_selection;
    let unchanged = e.text[e.boundaries[left]..e.boundaries[right]] == e.preedit;
    var value: u8[>..] = [];
    value.append(e.preedit);
    e.cancel_composition();
    if !unchanged && !e.replace_range(left, right, value) { return false; }
    let indices = e.selection_indices(selected);
    let moved = e.select_range(indices.anchor, indices.cursor);
    if !unchanged { e.history[e.position - 1].after = e.selection; }
    moved
}
fn replace_text_in_range(e: Editor&, text: const u8[:], range: Utf16Range = Utf16Range { .. }) -> bool {
    if !e.composing && range.absent() { return e.insert_text(text); }
    if !e.replace_and_mark(text, Utf16Range { .. }, range) { return false; }
    e.unmark_text()
}

// Query the layout of the displayed editor (the preview during composition).
// Walk logical indices to preserve document order across reordered runs.
fn selection_bounds_for_range(t: TextLayout&, e: Editor&, range: Utf16Range, origin: Point, out: Rect[>..<]&) -> bool {
    if e.composing || t.revision != e.revision || t.lines.len == 0 || e.units.len == 0 ||
        !range.within(e.units[e.units.len - 1]) || !is_finite(origin.x) || !is_finite(origin.y) { return false; }
    let s = e.selection_indices(range);
    let first = min(s.anchor, s.cursor);
    let end = max(s.anchor, s.cursor);
    out.clear();
    if first == end {
        var caret = t.caret_rect(Caret { first, first == e.selection.cursor && e.upstream });
        caret.x += origin.x;
        caret.y += origin.y;
        out.push(caret);
        return true;
    }
    let row = caret_row(t.lines, first, false);
    for i in row..t.lines.len {
        let line = t.lines[i];
        if line.start >= end { break; }
        let x = origin.x + t.line_left(i);
        let y = origin.y + i * t.height;
        let left = max(first, line.start);
        let right = min(end, line.end);
        if left >= right {
            out.push(Rect { x + t.line_x(line, line.end), y, 1, t.height });
            continue;
        }
        if t.visual.len == 0 {
            let a = t.line_x(line, left);
            out.push(Rect { x + a, y, max(1.0, t.line_x(line, right) - a), t.height });
            continue;
        }
        var a = t.advances[left];
        var b = t.trailing[left];
        for j in left + 1..right {
            let next = t.advances[j];
            let edge = t.trailing[j];
            if abs(b - next) > 0.02 || (b < a) != (edge < next) {
                out.push(Rect { x + min(a, b), y, max(1.0, abs(b - a)), t.height });
                a = next;
            }
            b = edge;
        }
        out.push(Rect { x + min(a, b), y, max(1.0, abs(b - a)), t.height });
    }
    out.len > 0
}
fn bounds_for_range(t: TextLayout&, e: Editor&, range: Utf16Range, origin: Point) -> Rect, bool {
    var fragments: Rect[>..<] = [];
    if !t.selection_bounds_for_range(e, range, origin, fragments) { return Rect { .. }, false; }
    return fragments[0], true;
}
fn character_index_for_point(t: TextLayout&, e: Editor&, point: Point, origin: Point) -> i64 {
    let x = point.x - origin.x;
    let y = point.y - origin.y;
    if e.composing || t.revision != e.revision || t.lines.len == 0 || !is_finite(x) || !is_finite(y) { return -1; }
    let caret = t.hit_text(x, y);
    e.utf16_offset(caret.index)
}

// Some hosts report the preedit selection in Unicode scalar positions.
fn compose_scalars(e: Editor&, text: const u8[:], start: i64, length: i64) -> bool {
    if start == -1 { return e.replace_and_mark(text); }
    if start < 0 || start > text.len || length < -1 || length > text.len { return false; }
    let end = start + max(0, length);
    var at = 0;
    var units = 0;
    var anchor = 0;
    for i in end {
        if at >= text.len { return false; }
        let cp, n = utf8_decode(text, at);
        units += if cp > 65535 { 2 } else { 1 };
        if i < start { anchor = units; }
        at += n;
    }
    e.replace_and_mark(text, Utf16Range { anchor, units })
}
