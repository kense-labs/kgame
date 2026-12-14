namespace kgpui;
import std;
import math;

// Each pair of edges is in logical grapheme order. A right-to-left
// grapheme has its leading edge to the right of its trailing edge.
struct VisualCell { index: i64, left: f32, right: f32, rtl: bool }
fn shape_line(t: TextLayout&, e: Editor&, edges: const f32[:], height: f32) -> bool {
    t.shape_rows(e, [TextLine { 0, e.boundaries.len - 1, 0 }], edges, height)
}

fn edge_caret(cell: VisualCell, right: bool) -> Caret {
    let after = right != cell.rtl;
    Caret { cell.index + (if after { 1 } else { 0 }), after }
}
fn visual_hit(cells: const VisualCell[:], x: f32) -> Caret {
    if cells.len == 0 { return Caret { .. }; }
    var lo = 0;
    var hi = cells.len - 1;
    while lo < hi {
        let mid = lo + (hi - lo + 1) / 2;
        if cells[mid].left <= x { lo = mid; } else { hi = mid - 1; }
    }
    let cell = cells[lo];
    if lo + 1 < cells.len && x > cell.right && x - cell.right > cells[lo + 1].left - x {
        return cells[lo + 1].edge_caret(false);
    }
    cell.edge_caret(x - cell.left >= cell.right - x)
}
fn select_caret(e: Editor&, c: Caret, extend: bool) -> bool {
    if !e.select_range(if extend { e.selection.anchor } else { c.index }, c.index) { return false; }
    e.upstream = c.upstream;
    true
}
fn visual_move(t: TextLayout&, e: Editor&, right: bool, extend: bool) -> bool {
    if e.composing || e.revision != t.revision || t.visual.len == 0 { return false; }
    let s = e.selection;
    let current = Caret { s.cursor, e.upstream };
    let row = caret_row(t.lines, s.cursor, e.upstream);
    let line = t.lines[row];
    let x = t.caret_rect(current).x - t.line_left(row);
    let forward = right != t.rtl[row];
    if !extend && s.anchor != s.cursor {
        let anchor = Caret { s.anchor, false };
        let ax = t.caret_rect(anchor).x - t.line_left(row);
        let ar = caret_row(t.lines, s.anchor, false);
        let use_anchor = if ar == row { (ax > x) == right } else { (ar > row) == forward };
        return e.select_caret(if use_anchor { anchor } else { current }, false);
    }
    // Approach the destination from inside the glyph just crossed. This
    // preserves the correct logical index where two runs share an edge.
    var lo = line.start;
    var hi = line.end;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let c = t.visual[mid];
        let before = if right { c.right <= x + 0.02 } else { c.left < x - 0.02 };
        if before { lo = mid + 1; } else { hi = mid; }
    }
    var i = if right { lo } else { lo - 1 };
    while i >= line.start && i < line.end && t.visual[i].left == t.visual[i].right {
        i += if right { 1 } else { -1 };
    }
    if i >= line.start && i < line.end { return e.select_caret(t.visual[i].edge_caret(right), extend); }
    let other = row + (if forward { 1 } else { -1 });
    if other >= 0 && other < t.lines.len {
        let adjacent = t.lines[other];
        let side = t.line_left(other) + (if forward != t.rtl[other] { 0.0 } else { adjacent.width });
        return e.select_caret(t.hit_text(side, (other + 0.5) * t.height), extend);
    }
    true
}
