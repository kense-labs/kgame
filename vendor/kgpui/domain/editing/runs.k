namespace kgpui;
import std;
import math;

// Store only rows whose paragraph context changes line-local resolution.
// A run keeps logical grapheme boundaries, even when drawn right to left.
struct HostRun { row: i64, start: i64, end: i64, rtl: bool }
fn run_text(run: HostRun, e: Editor&, data: u8[>..<]&) {
    data.clear();
    // LRO / RLO: a separate line shape has an implicit end of paragraph.
    data.append([0xe2, 0x80, if run.rtl { 0xae } else { 0xad }]);
    data.append(e.text[e.boundaries[run.start]..e.boundaries[run.end]]);
}

// A host may shape neighbors together only when their logical indices
// are consecutive in the direction of their common resolved level.
fn joins_run(prev: i64, index: i64, level: i64, next: i64) -> bool {
    level == next && index == prev + (if level % 2 == 1 { -1 } else { 1 })
}

fn host_runs(e: Editor&, rows: const TextLine[:], runs: HostRun[>..<]&) {
    runs.clear();
    if rows.len < 2 { return; }
    var mixed = e.direction == Direction.Rtl;
    var pos = 0;
    while !mixed && pos < e.text.len {
        let cp, size = utf8_decode(e.text, pos);
        if cp >= 128 {
            let kind = bidi_type(cp);
            mixed = kind == BC_R || kind == BC_AL || kind == BC_AN || (kind >= BC_LRI && kind <= BC_PDF);
        }
        pos += size;
    }
    if !mixed { return; }
    var units:   BidiUnit[>..<] = [];
    var offsets: i64[>..<]      = [];
    e.paragraph_units(units, offsets);
    var local:  BidiUnit[>..<] = [];
    var levels: i64[>..<]      = [];
    var order:  i64[>..<]      = [];
    for r in rows.len {
        let row = rows[r];
        if row.start == row.end { continue; }
        let a = offsets[row.start];
        let b = offsets[row.end];
        if (a == 0 || units[a - 1].raw == BC_B) && (b == units.len || units[b].raw == BC_B) { continue; }
        let base = if e.row_rtl(row.start) { 1 } else { 0 };
        local.clear();
        local.append(units[a..b]);
        let resolved = bidi_levels(local, base);
        reset_line(local, base);
        reset_line(units[a..b], base);
        var changed = false;
        for i in local.len {
            if local[i].level != units[a + i].level { changed = true; break; }
        }
        if !changed { continue; }
        levels.clear();
        for i in row.start..row.end {
            var level = -1;
            for j in offsets[i]..offsets[i + 1] {
                if units[j].raw < BC_LRE { level = units[j].level; break; }
            }
            levels.push(level);
        }
        bidi_order(levels, order);
        var prev = -1;
        for j in order {
            let index = row.start + j;
            // Isolates participate in L2 but have no glyph of their own.
            if units[offsets[index]].raw >= BC_LRI && units[offsets[index]].raw <= BC_PDI { continue; }
            let odd = levels[j] % 2 == 1;
            if prev >= 0 && joins_run(prev, j, levels[prev], levels[j]) {
                if odd { runs[runs.len - 1].start = index; }
                else { runs[runs.len - 1].end = index + 1; }
            }
            else { runs.push(HostRun { r, index, index + 1, odd }); }
            prev = j;
        }
    }
}
// Host measurements are local to each run. Translate once into row space.
// Formatting controls omitted from the shaped substrings own no advance.
fn place_runs(e: Editor&, rows: const TextLine[:], runs: const HostRun[:], edges: f32[>..<]&) {
    var at = 0;
    while at < runs.len {
        let r = runs[at].row;
        let row = rows[r];
        var x: f32 = 0;
        while at < runs.len && runs[at].row == r {
            let run = runs[at];
            var width: f32 = 0;
            for i in run.start..run.end {
                let a = edges[2 * i];
                let b = edges[2 * i + 1];
                width = max(width, max(a, b));
                edges[2 * i] = x + (if run.rtl { max(a, b) } else { min(a, b) });
                edges[2 * i + 1] = x + (if run.rtl { min(a, b) } else { max(a, b) });
            }
            x += width;
            at++;
        }
        var end = if e.row_rtl(row.start) { x } else { 0.0 };
        for i in row.start..row.end {
            let cp, size = utf8_decode(e.text, e.boundaries[i]);
            if bidi_type(cp) >= BC_LRI && size == e.boundaries[i + 1] - e.boundaries[i] {
                edges[2 * i] = end;
                edges[2 * i + 1] = end;
            }
            end = edges[2 * i + 1];
        }
    }
}
