namespace kgpui;
import math;

// GDEF 1.2 MarkGlyphSetsDef uses 32-bit coverage offsets.
fn mark_filter(gdef: const u8[:], index: i64) -> const u8[:] {
    let empty = gdef[..0];
    if gdef.len < 14 || tt16(gdef, 0) != 1 || tt16(gdef, 2) < 2 { return empty; }
    let sets = ot_child(gdef, 12);
    if sets.len < 4 || tt16(sets, 0) != 1 || index < 0 || index >= tt16(sets, 2) || 8 + 4 * index > sets.len { return empty; }
    let offset = tt32(sets, 4 + 4 * index);
    if offset < 4 || offset >= sets.len { return empty; }
    sets[offset..]
}
fn anchor_point(gdef: const u8[:], coords: const f32[:], s: const u8[:]) -> f64, f64, bool {
    if s.len < 6 || tt16(s, 0) < 1 || tt16(s, 0) > 3 { return 0, 0, false; }
    var x: f64 = tt_signed(tt16(s, 2), 65536);
    var y: f64 = tt_signed(tt16(s, 4), 65536);
    if tt16(s, 0) == 3 {
        if s.len < 10 { return 0, 0, false; }
        x += layout_delta(gdef, coords, s, tt16(s, 6));
        y += layout_delta(gdef, coords, s, tt16(s, 8));
    }
    return x, y, true;
}
// MarkBasePos and MarkMarkPos share the same coverage and anchor matrix.
fn attach_mark(gdef: const u8[:], coords: const f32[:], s: const u8[:], parent: PositionedGlyph, mark: PositionedGlyph&, distance: i64, ligature: bool = false) -> bool {
    if s.len < 12 || tt16(s, 0) != 1 { return false; }
    let index = ot_index(ot_child(s, 2), mark.id);
    var row = ot_index(ot_child(s, 4), parent.id);
    if index < 0 || row < 0 { return false; }
    let columns = tt16(s, 6);
    let marks = ot_child(s, 8);
    var anchors = ot_child(s, 10);
    if marks.len < 6 + 4 * index || index >= tt16(marks, 0) || anchors.len < 2 || row >= tt16(anchors, 0) { return false; }
    if ligature {
        // MarkLigPos inserts a per-ligature table. A mark skipped by
        // GSUB belongs to its original component, a trailing mark to the last.
        anchors = ot_item(anchors, row);
        if anchors.len < 2 { return false; }
        let count = tt16(anchors, 0);
        if count == 0 || mark.component > count { return false; }
        row = if mark.component > 0 { mark.component - 1 } else { count - 1 };
    }
    let column = tt16(marks, 2 + 4 * index);
    if column >= columns { return false; }
    let mx, my, valid = anchor_point(gdef, coords, ot_child(marks, 4 + 4 * index));
    let px, py, found = anchor_point(gdef, coords, ot_child(anchors, 2 + 2 * (row * columns + column)));
    if !valid || !found { return false; }
    // Fractional variation deltas can cancel between the two anchors.
    mark.dx = parent.dx + (floor(px - mx + 0.5) as i64) - distance;
    mark.dy = parent.dy + (floor(py - my + 0.5) as i64);
    mark.attached = true;
    true
}
fn position_marks(gdef: const u8[:], coords: const f32[:], lookup: const u8[:], glyphs: PositionedGlyph[:], rtl: bool, budget: i64&) -> bool {
    let flags = tt16(lookup, 2);
    if flags != 0 && flags != 16 && (flags & 255) != 0 { return true; }
    let n = tt16(lookup, 4);
    var filter = gdef[..0];
    if flags == 16 {
        if 8 + 2 * n > lookup.len { return false; }
        filter = mark_filter(gdef, tt16(lookup, 6 + 2 * n));
        if filter.len == 0 { return false; }
    }
    let classes = ot_child(gdef, 4);
    var base = -1;
    var previous = -1;
    var pen = 0;
    var base_x = 0;
    var previous_x = 0;
    for at in glyphs.len {
        budget--;
        if budget < 0 { return false; }
        let id = glyphs[at].id;
        let mark = ot_index(classes, id, true) == 3;
        if mark && (flags == 0 || (flags == 16 && ot_index(filter, id) >= 0) || (flags >= 256 && !lookup_ignores(gdef, lookup, id))) {
            for j in n {
                budget--;
                if budget < 0 { return false; }
                var kind = tt16(lookup, 0);
                var s = ot_child(lookup, 6 + 2 * j);
                if kind == 9 && s.len >= 8 && tt16(s, 0) == 1 {
                    let offset = tt32(s, 4);
                    if offset < 8 || offset >= s.len { continue; }
                    kind = tt16(s, 2);
                    s = s[offset..];
                }
                if kind != 4 && kind != 5 && kind != 6 { continue; }
                let parent = if kind != 6 { base } else { previous };
                let distance = pen - (if kind != 6 { base_x } else { previous_x });
                if parent < 0 { continue; }
                let anchor = glyphs[parent];
                if attach_mark(gdef, coords, s, anchor, glyphs[at], distance, kind == 5) { break; }
            }
            previous = at;
            // An unanchored RTL mark shares its base origin in visual order.
            previous_x = if rtl && !glyphs[at].attached && glyphs[at].advance == 0 { base_x } else { pen };
        } else if !mark {
            base = at;
            base_x = pen;
            previous = -1;
        }
        pen += glyphs[at].advance;
    }
    true
}
