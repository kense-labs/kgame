namespace kgpui;
import math;

// CursivePos connects the previous exit to the current entry in logical
// order. Lookup direction chooses the baseline end independently of bidi.
fn cursive_anchor(gdef: const u8[:], coords: const f32[:], s: const u8[:], id: i64, exit_anchor: bool) -> i64, i64, bool {
    if s.len < 6 || tt16(s, 0) != 1 { return 0, 0, false; }
    let count = tt16(s, 4);
    let end = 6 + count * 4;
    if end > s.len { return 0, 0, false; }
    let index = ot_index(ot_child(s, 2), id);
    if index < 0 || index >= count { return 0, 0, false; }
    let field = 6 + index * 4 + (if exit_anchor { 2 } else { 0 });
    if tt16(s, field) < end { return 0, 0, false; }
    let x, y, ok = anchor_point(gdef, coords, ot_child(s, field));
    return floor(x + 0.5) as i64, floor(y + 0.5) as i64, ok;
}
fn position_cursive(gdef: const u8[:], coords: const f32[:], lookup: const u8[:], glyphs: PositionedGlyph[:], rtl: bool, budget: i64&) -> bool {
    // Walk away from the fixed end. Each vertical delta is resolved once,
    // even for a long connected word with intervening filtered marks.
    let reverse = (tt16(lookup, 2) & 1) != 0;
    var previous = -1;
    for step in glyphs.len {
        budget--;
        if budget < 0 { return false; }
        let at = if reverse { glyphs.len - 1 - step } else { step };
        if lookup_ignores(gdef, lookup, glyphs[at].id) { continue; }
        if previous < 0 { previous = at; continue; }
        let a = min(previous, at);
        let b = max(previous, at);
        previous = at;
        for j in tt16(lookup, 4) {
            budget--;
            if budget < 0 { return false; }
            var s = ot_child(lookup, 6 + j * 2);
            if tt16(lookup, 0) == 9 {
                if s.len < 8 || tt16(s, 0) != 1 || tt16(s, 2) != 3 { continue; }
                let offset = tt32(s, 4);
                if offset < 8 || offset >= s.len { continue; }
                s = s[offset..];
            }
            let x, y, found = cursive_anchor(gdef, coords, s, glyphs[a].id, true);
            if !found { continue; }
            let u, v, valid = cursive_anchor(gdef, coords, s, glyphs[b].id, false);
            if !valid { continue; }
            if rtl {
                glyphs[b].advance = u + glyphs[b].dx;
                glyphs[a].advance -= x + glyphs[a].dx;
                glyphs[a].dx = -x;
            } else {
                glyphs[a].advance = x + glyphs[a].dx;
                glyphs[b].advance -= u + glyphs[b].dx;
                glyphs[b].dx = -u;
            }
            if reverse { glyphs[a].dy = glyphs[b].dy + v - y; }
            else { glyphs[b].dy = glyphs[a].dy + y - v; }
            break;
        }
    }
    true
}

recursive fn ot_adjust(gdef: const u8[:], coords: const f32[:], list: const u8[:], lookup: const u8[:], run: GlyphRun&, at: i64, budget: i64&, depth: i64) -> i64 {
    if depth >= 8 || lookup.len < 6 || at < 0 || at >= run.glyphs.len { return 0; }
    if lookup_ignores(gdef, lookup, run.glyphs[at].id) { return 0; }
    for i in tt16(lookup, 4) {
        budget--;
        if budget < 0 { return 0; }
        var kind = tt16(lookup, 0);
        var s = ot_child(lookup, 6 + i * 2);
        if kind == 9 && s.len >= 8 && tt16(s, 0) == 1 {
            let offset = tt32(s, 4);
            if offset < 8 || offset >= s.len { continue; }
            kind = tt16(s, 2);
            s = s[offset..];
        }
        if s.len < 6 { continue; }
        if kind == 7 || kind == 8 {
            let n, records = ot_context(gdef, lookup, s, run.glyphs, at, kind == 8, budget);
            if n == 0 { continue; }
            // A matched rule with no records suppresses later rules.
            let end = at + n;
            for j in 0..records.len / 4 {
                budget--;
                if budget < 0 { return 0; }
                var index = at;
                var remaining = tt16(records, 4 * j);
                while remaining > 0 && index < end {
                    budget--;
                    if budget < 0 { return 0; }
                    index++;
                    if index < end && !lookup_ignores(gdef, lookup, run.glyphs[index].id) { remaining--; }
                }
                if index >= end { continue; }
                let nested = ot_item(list, tt16(records, 2 + 4 * j));
                ot_adjust(gdef, coords, list, nested, run, index, budget, depth + 1);
            }
            return max(1, end - at);
        }
        if kind == 1 {
            let index = ot_index(ot_child(s, 2), run.glyphs[at].id);
            let format = tt16(s, 4);
            if index < 0 || format > 255 { continue; }
            let size = ot_value_size(format);
            var p = 6;
            if tt16(s, 0) == 2 {
                if s.len < 8 || index >= tt16(s, 6) { continue; }
                p = 8 + index * size;
            } else if tt16(s, 0) != 1 { continue; }
            if p + size > s.len { continue; }
            run.glyphs[at].ot_position(s[p..], format, s, gdef, coords);
            return 1;
        }
        if kind == 2 {
            var next = at + 1;
            while next < run.glyphs.len && lookup_ignores(gdef, lookup, run.glyphs[next].id) {
                budget--;
                if budget < 0 { return 0; }
                next++;
            }
            if next == run.glyphs.len { return 0; }
            let step = ot_pair(gdef, coords, s, run.glyphs, at, next);
            if step > 0 { return step; }
        }
    }
    0
}
