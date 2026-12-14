namespace kgpui;
import std;
import math;

// Resolve scalars before wrapping. Keep the original type for X9 and L1,
// and the explicit level for X10 even after resolving neighboring runs.
struct BidiUnit {
    raw:     i64, kind: i64, level: i64, explicit_level: i64,
    bracket: i64, mate: i64, cluster: i64,
}
struct BidiFrame { level: i64, force: i64, isolate: bool }
fn bidi_unit(cp: u32, cluster: i64) -> BidiUnit {
    let raw = bidi_type(cp);
    var lo = 0;
    var hi = 0;
    var bracket = 0;
    if raw == BC_ON {
        hi = BIDI_BRACKETS.len;
        while lo < hi {
            let mid = (lo + hi) / 2;
            if BIDI_BRACKETS[mid] < cp { lo = mid + 1; } else { hi = mid; }
        }
        if lo < BIDI_BRACKETS.len && BIDI_BRACKETS[lo] == cp { bracket = BIDI_PAIRS[lo]; }
    }
    BidiUnit { raw, raw, 0, 0, bracket, -1, cluster }
}
fn isolate_start(k: i64) -> bool { k >= BC_LRI && k <= BC_FSI }

// Match isolates in one pass, including nested FSI without repeated scans.
fn match_isolates(u: BidiUnit[:]) -> i64 {
    var stack: i64[>..<] = [];
    var base = -1;
    for i in u.len {
        let k = u[i].raw;
        if isolate_start(k) { stack.push(i); }
        else if k == BC_PDI && stack.len > 0 {
            let open = stack.pop();
            u[open].mate = i;
            u[i].mate = open;
        }
        else if k <= BC_AL {
            if stack.len == 0 {
                if base < 0 { base = min(k, 1); }
            }
            else {
                let open = stack[stack.len - 1];
                if u[open].kind == BC_FSI { u[open].kind = BC_LRI + min(k, 1); }
            }
        }
    }
    max(0, base)
}
fn embedding_level(level: i64, odd: bool) -> i64 {
    level + (if (level % 2 == 1) == odd { 2 } else { 1 })
}
// I1/I2 after N2. The only remaining kinds are L, R, EN and AN.
fn implicit_level(level: i64, kind: i64) -> i64 {
    let dir = level % 2;
    level + (if kind == dir { 0 } else if dir == 0 && kind >= BC_EN { 2 } else { 1 })
}
// X1–X9. Overflow embeddings and isolates have distinct pop rules.
fn explicit_levels(u: BidiUnit[:], base: i64) {
    var stack: BidiFrame[>..<] = [];
    stack.push(BidiFrame { base, -1, false });
    var isolates = 0;
    var excess = 0;
    var skipped = 0;
    for i in u.len {
        let k = u[i].kind;
        var top = stack[stack.len - 1];
        u[i].explicit_level = top.level;
        if isolate_start(k) || (k >= BC_LRE && k <= BC_RLO) {
            let isolate = isolate_start(k);
            if isolate && top.force >= 0 { u[i].kind = top.force; }
            let odd = k == BC_RLI || k == BC_RLE || k == BC_RLO;
            let next = embedding_level(top.level, odd);
            if next <= 125 && excess == 0 && skipped == 0 {
                let force = if k == BC_LRO { 0 } else if k == BC_RLO { 1 } else { -1 };
                stack.push(BidiFrame { next, force, isolate });
                if isolate { isolates++; }
            }
            else if isolate { skipped++; }
            else if skipped == 0 { excess++; }
        }
        else if k == BC_PDI {
            if skipped > 0 { skipped--; }
            else if isolates > 0 {
                excess = 0;
                isolates--;
                loop { let item = stack.pop(); if item.isolate { break; } }
            }
            top = stack[stack.len - 1];
            u[i].explicit_level = top.level;
            if top.force >= 0 { u[i].kind = top.force; }
        }
        else if k == BC_PDF {
            if skipped == 0 {
                if excess > 0 { excess--; }
                else if stack.len > 1 && !top.isolate { let item = stack.pop(); }
            }
        }
        else if k == BC_B { u[i].explicit_level = base; }
        else if top.force >= 0 && k != BC_BN { u[i].kind = top.force; }
    }
}
// W1–W7. EN and AN remain distinct until implicit levels are assigned.
fn weak_types(s: BidiUnit[:], sos: i64) {
    var prev = sos;
    var strong = sos;
    for i in s.len {
        if s[i].kind == BC_NSM { s[i].kind = prev; }
        let k = s[i].kind;
        prev = if k >= BC_LRI && k <= BC_PDI { BC_ON } else { k };
        if k <= BC_AL { strong = k; }
        if k == BC_EN && strong == BC_AL { s[i].kind = BC_AN; }
        if k == BC_AL { s[i].kind = BC_R; }
    }
    for i in 1..s.len - 1 {
        let a = s[i - 1].kind;
        let k = s[i].kind;
        if a == s[i + 1].kind && ((k == BC_ES && a == BC_EN) || (k == BC_CS && (a == BC_AN || a == BC_EN))) { s[i].kind = a; }
    }
    var at = 0;
    while at < s.len {
        if s[at].kind != BC_ET { at++; continue; }
        let first = at;
        while at < s.len && s[at].kind == BC_ET { at++; }
        if (first > 0 && s[first - 1].kind == BC_EN) || (at < s.len && s[at].kind == BC_EN) {
            for i in first..at { s[i].kind = BC_EN; }
        }
    }
    strong = sos;
    for i in s.len {
        let k = s[i].kind;
        if k >= BC_ES && k <= BC_CS { s[i].kind = BC_ON; }
        if k <= BC_R { strong = k; }
        if k == BC_EN && strong == BC_L { s[i].kind = BC_L; }
    }
}
fn neutral_context(k: i64) -> i64 {
    if k <= BC_AN { min(k, 1) } else { -1 }
}
// BD16 and N0. Match in sequence order, resolve outer pairs first.
fn bracket_types(s: BidiUnit[:], sos: i64, dir: i64) {
    var opens: i64[>..<] = [];
    for i in s.len {
        if s[i].kind != BC_ON { continue; }
        let key = s[i].bracket;
        if key > 0 {
            if opens.len == 63 { break; }
            opens.push(i);
        }
        else if key < 0 {
            var j = opens.len;
            while j > 0 {
                j--;
                let start = opens[j];
                if s[start].bracket == -key {
                    s[start].mate = i;
                    opens.resize(j, 0);
                    break;
                }
            }
        }
    }
    var before = sos;
    for i in s.len {
        let end = s[i].mate;
        if s[i].bracket > 0 && end > i {
            var found = -1;
            for j in i + 1..end {
                let k = neutral_context(s[j].kind);
                if k >= 0 { found = k; }
                if found == dir { break; }
            }
            if found >= 0 {
                let choice = if found == dir { dir } else { before };
                for p in [i, end] {
                    s[p].kind = choice;
                    var j = p + 1;
                    while j < s.len && s[j].raw == BC_NSM { s[j].kind = choice; j++; }
                }
            }
        }
        let k = neutral_context(s[i].kind);
        if k >= 0 { before = k; }
    }
}
fn resolve_sequence(s: BidiUnit[:], sos: i64, eos: i64) {
    let level = s[0].explicit_level;
    let dir = level % 2;
    weak_types(s, sos);
    bracket_types(s, sos, dir);
    var prev = sos;
    var at = 0;
    while at < s.len {
        let k = neutral_context(s[at].kind);
        if k >= 0 { prev = k; at++; continue; }
        let first = at;
        while at < s.len && neutral_context(s[at].kind) < 0 { at++; }
        let next = if at == s.len { eos } else { neutral_context(s[at].kind) };
        for i in first..at { s[i].kind = if prev == next { prev } else { dir }; }
    }
    for i in s.len {
        let k = s[i].kind;
        s[i].level = implicit_level(level, k);
    }
}
// X10. X9 controls consume no visual positions. Link discontinuous runs
// across isolates without changing their logical offsets.
fn bidi_levels(u: BidiUnit[:], requested: i64) -> i64 {
    for i in u.len { u[i].kind = u[i].raw; u[i].mate = -1; }
    let auto_level = match_isolates(u);
    let base = if requested == 2 { auto_level } else { requested };
    explicit_levels(u, base);
    var live: i64[>..<] = [];
    var rank: i64[>..<] = [];
    for i in u.len {
        rank.push(live.len);
        if u[i].raw < BC_LRE { live.push(i); }
        else { u[i].level = -1; }
    }
    var s:       BidiUnit[>..<] = [];
    var indices: i64[>..<]      = [];
    for p in live.len {
        let first = live[p];
        let level = u[first].explicit_level;
        if p > 0 && u[live[p - 1]].explicit_level == level { continue; }
        if u[first].raw == BC_PDI && u[first].mate >= 0 { continue; }
        let before = if p == 0 { base } else { u[live[p - 1]].explicit_level };
        s.clear();
        indices.clear();
        var j = p;
        loop {
            let i = live[j];
            s.push(u[i]);
            indices.push(i);
            j++;
            if j == live.len || u[live[j]].explicit_level != level {
                if isolate_start(u[i].raw) && u[i].mate >= 0 { j = rank[u[i].mate]; }
                else { break; }
            }
        }
        let after = if j == live.len || isolate_start(s[s.len - 1].raw) { base } else { u[live[j]].explicit_level };
        resolve_sequence(s, max(before, level) % 2, max(after, level) % 2);
        for i in s.len { u[indices[i]].level = s[i].level; }
    }
    base
}
// L1 applies separately to each wrapped line.
fn reset_line(u: BidiUnit[:], base: i64) {
    var trailing = true;
    var i = u.len;
    while i > 0 {
        i--;
        let k = u[i].raw;
        if k >= BC_LRE { continue; }
        if k == BC_S || k == BC_B { trailing = true; }
        else if k != BC_WS && k < BC_LRI { trailing = false; }
        if trailing { u[i].level = base; }
    }
}
// L2. The caller chooses scalar or grapheme indices, omitting X9 controls.
fn bidi_order(levels: const i64[:], order: i64[>..<]&) {
    order.clear();
    var top = 0;
    var low = 127;
    for i in levels.len {
        let level = levels[i];
        if level < 0 { continue; }
        order.push(i);
        top = max(top, level);
        if level % 2 == 1 { low = min(low, level); }
    }
    while top >= low {
        var at = 0;
        while at < order.len {
            if levels[order[at]] < top { at++; continue; }
            var start = at;
            while at < order.len && levels[order[at]] >= top { at++; }
            var end = at - 1;
            while start < end {
                let tmp = order[start];
                order[start] = order[end];
                order[end] = tmp;
                start++;
                end--;
            }
        }
        top--;
    }
}

fn paragraph_units(e: Editor&, u: BidiUnit[>..<]&, offsets: i64[>..<]&) {
    u.clear();
    offsets.clear();
    var first = 0;
    for i in e.boundaries.len - 1 {
        offsets.push(u.len);
        var at = e.boundaries[i];
        while at < e.boundaries[i + 1] {
            let cp, size = utf8_decode(e.text, at);
            let unit = bidi_unit(cp, i);
            u.push(unit);
            if unit.raw == BC_B {
                let base = bidi_levels(u[first..], if e.row_rtl(i) { 1 } else { 0 });
                first = u.len;
            }
            at += size;
        }
    }
    offsets.push(u.len);
    if first < u.len {
        let base = bidi_levels(u[first..], if e.row_rtl(u[first].cluster) { 1 } else { 0 });
    }
}
// Measure-only backends have advances but no host caret map. Resolve once
// per paragraph, then apply L1/L2 at the actual line boundaries. Combining
// marks and joined emoji move with the first visible scalar of the cluster.
fn reorder_edges(e: Editor&, rows: const TextLine[:], edges: f32[>..<]&) {
    var u:       BidiUnit[>..<] = [];
    var offsets: i64[>..<]      = [];
    e.paragraph_units(u, offsets);
    var levels: i64[>..<] = [];
    var order:  i64[>..<] = [];
    for row in rows {
        let base = if e.row_rtl(row.start) { 1 } else { 0 };
        reset_line(u[offsets[row.start]..offsets[row.end]], base);
        levels.clear();
        for i in row.start..row.end {
            var level = -1;
            for j in offsets[i]..offsets[i + 1] {
                if u[j].level >= 0 { level = u[j].level; break; }
            }
            levels.push(level);
        }
        bidi_order(levels, order);
        var x: f32 = 0;
        for j in order {
            let i = 2 * (row.start + j);
            let next = x + edges[i + 1];
            let odd = levels[j] % 2 == 1;
            edges[i] = if odd { next } else { x };
            edges[i + 1] = if odd { x } else { next };
            x = next;
        }
        var end = if base == 1 { x } else { 0.0 };
        for j in levels.len {
            let i = 2 * (row.start + j);
            if levels[j] < 0 { edges[i] = end; edges[i + 1] = end; }
            end = edges[i + 1];
        }
    }
}

// L4 for backends drawing unshaped glyphs. Preserve variation selectors
// and combining marks after the mirrored base. Unicode 17 targets are BMP.
fn mirrored_cluster(cluster: const u8[:], bytes: u8[>..<]&) -> bool {
    let cp, size = utf8_decode(cluster, 0);
    var lo = 0;
    var hi = MIRROR_KEYS.len;
    while lo < hi {
        let mid = (lo + hi) / 2;
        if MIRROR_KEYS[mid] < cp { lo = mid + 1; } else { hi = mid; }
    }
    if lo == MIRROR_KEYS.len || MIRROR_KEYS[lo] != cp { return false; }
    let v = MIRROR_VALUES[lo];
    bytes.clear();
    if v < 128 { bytes.push(v as! u8); }
    else {
        if v < 2048 { bytes.push((192 | (v >> 6)) as! u8); }
        else {
            bytes.push((224 | (v >> 12)) as! u8);
            bytes.push((128 | ((v >> 6) & 63)) as! u8);
        }
        bytes.push((128 | (v & 63)) as! u8);
    }
    bytes.append(cluster[size..]);
    true
}
