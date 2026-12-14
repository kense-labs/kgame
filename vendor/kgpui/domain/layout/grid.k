namespace kgpui;
import std;
import dictionary;

// Forward-only row-major placement. Each track stores the first free row.
// Skip directly to the next release when every candidate is blocked.
fn place_auto(nodes: Node[:], parent: i64, columns: i64) -> i64 {
    var free: i64[>..<] = [];
    free.resize(columns, 0);
    var child = nodes[parent].first;
    var rows = 0;
    var row = 0;
    var col = 0;
    while child >= 0 {
        let item = nodes[child];
        let span = min(columns, item.style.col_span);
        if col + span > columns { row++; col = 0; }
        while true {
            let partial = col > 0;
            var release = 0;
            var run = 0;
            while col < columns {
                let first = free[col];
                col++;
                if first > row {
                    if release == 0 || first < release { release = first; }
                    run = 0;
                } else {
                    run++;
                    if run == span { break; }
                }
            }
            if run == span { break; }
            // The first search may have started mid-row. Earlier tracks
            // can still become available on the very next row.
            row = if partial { row + 1 } else { max(row + 1, release) };
            col = 0;
        }
        nodes[child].grid_row = row;
        nodes[child].grid_col = col - span;
        let end = row + item.style.row_span;
        for j in col - span..col { free[j] = end; }
        rows = max(rows, end);
        child = item.next;
    }
    rows
}
fn arrange_grid(nodes: Node[:], i: i64, r: Rect, mask: Rect, tracks: i64, height: f32, specs: const Track[:]) {
    let p = nodes[i];
    let gap = p.style.axis_gap(false, r.h);
    let gap_x = p.style.axis_gap(true, r.w);
    let explicit = fit_columns(p.style, tracks, r.w);
    let rows, columns = place_grid(nodes, i, explicit);
    var y = TrackLines { .. };
    var x = TrackLines { .. };
    grid_widths(nodes, i, explicit, columns, r.w, specs, x);
    let used = grid_height(nodes, i, rows, height, specs, r.h, y);
    let width = max(0.0, (r.w - (columns - 1) * gap_x) / columns);
    if p.has_absolute {
        var j = p.visible_first;
        while j >= 0 {
            let s = nodes[j].style;
            if s.positioned() {
                // Keep the resolved containing block until arrange_absolute.
                // Out-of-flow children never contribute to track sizing.
                let left, w = grid_area_axis(s.col_start, s.abs_col_end, s.col_span, explicit, columns, leading_tracks(p.min_col_line, explicit), x, width + gap_x, gap_x, r.x, p.bounds.x, p.bounds.w);
                let top, h = grid_area_axis(s.row_start, s.abs_row_end, s.row_span, p.rows.count, max(rows, p.rows.count), leading_tracks(p.min_row_line, p.rows.count), y, height + gap, gap, r.y, p.bounds.y, p.bounds.h);
                let x0 = if p.style.rtl { r.x + r.w - (left - r.x) - w } else { left };
                nodes[j].bounds = Rect { x0, top, w, h };
            }
            j = nodes[j].visible_next;
        }
    }
    let limit = if p.style.scroll { max(0.0, used - r.h) } else { 0.0 };
    nodes[i].limit = limit;
    let offset = min(limit, max(0.0, p.offset));
    nodes[i].offset = offset;
    var child = p.first;
    while child >= 0 {
        let n = nodes[child];
        let dy, h, hint = grid_vertical(p.style, n, y, height, gap);
        if n.style.fraction > 0 && n.style.aspect_ratio > 0 && !n.style.specified_cross() && n.style.cross_fraction == 0 {
            // A percentage height only becomes definite once row sizing has finished.
            grid_horizontal(nodes, child, p, explicit, r.w, x, width, gap_x, hint);
        }
        nodes[child].bounds.x += r.x;
        nodes[child].bounds.y = r.y + dy - offset;
        nodes[child].bounds.h = h;
        nodes[child].mask = mask;
        child = n.next;
    }
}

fn grid_vertical(parent: Style, n: Node, y: TrackLines&, height: f32, gap: f32) -> f32, f32, f32 {
    let top = line_at(y, n.grid_row, height + gap);
    let bottom = line_at(y, n.grid_row + n.style.row_span, height + gap);
    let available = max(0.0, bottom - top - gap - y.between);
    var m = n.edges;
    m.top += n.baseline_shift;
    let height_hint = if n.style.fraction > 0 { available * n.style.fraction }
        else if n.style.specified_main() { n.style.basis }
        else if n.style.aspect_ratio > 0 { ratio_extent(n.bounds.w, n.style.aspect_ratio, false) }
        else { -1.0 };
    let dy, h = grid_axis(n.style, false, m, available, height_hint, n.intrinsic.height, item_alignment(parent, n.style));
    return top + dy, h, height_hint;
}

// Grid placement can put the first child below the first occupied row.
// Within that row prefer a participant, preserving source order for ties.
fn grid_baseline(nodes: const Node[:], p: Node, lines: TrackLines&, height: f32, gap: f32) -> f32 {
    var best = p.first;
    var child = nodes[best].next;
    while child >= 0 {
        let n = nodes[child];
        let prev = nodes[best];
        if n.grid_row < prev.grid_row || (n.grid_row == prev.grid_row && !participates(p.style, prev) && participates(p.style, n)) {
            best = child;
        }
        child = n.next;
    }
    let n = nodes[best];
    let y, h, hint = grid_vertical(p.style, n, lines, height, gap);
    p.style.edge_start(false) + y + baseline_at(n, h)
}

fn fit_columns(style: Style, tracks: i64, width: f32) -> i64 {
    let gap = style.axis_gap(true, width);
    var columns = tracks;
    if style.min_track > 0 {
        let fit = (width + gap) / (style.min_track + gap);
        if fit < tracks { columns = max(1, fit as! i64); }
    }
    columns
}

// Only rows with participating items need storage. Spanning items
// share the first row's baseline and contribute their shim to sizing.
struct RowBaseline { ascent: f32 }
// The row size is still indefinite during intrinsic track sizing. A cyclic
// percentage contributes its content before resolving against the final area.
fn grid_intrinsic_height(n: Node) -> f32 {
    let height = if n.style.fraction > 0 { n.intrinsic.height } else { base_size(n, false, 0) };
    constrained(n.style, height)
}
fn grid_ascent(nodes: const Node[:], n: Node) -> f32 {
    // Grid baseline shims use MIN_CONTENT, before the final cell width is known.
    // Keep that measurement separate from the baseline exported at layout width.
    let s = n.style;
    if s.baseline < 0 && n.count > 0 && (match s.flow { Row => true, _ => false }) {
        // An indefinite min-content request breaks at every opportunity.
        // A definite inline size instead uses ordinary greedy line packing.
        let width = max(0.0, cross_limit(s, s.cross) - 2 * s.inset_x);
        let fixed = if s.specified_main() { max(0.0, s.basis - 2 * s.inset_y) } else { -1.0 };
        let h, baseline = row_metrics(nodes, n, width, fixed, !s.specified_cross());
        return n.edges.top + baseline;
    }
    let height = grid_intrinsic_height(n);
    n.edges.top + baseline_at(n, height)
}
fn align_grid_baselines(nodes: Node[:], index: i64) {
    let p = nodes[index];
    var groups = dictionary<i64, RowBaseline> { .. };
    var i = p.first;
    while i >= 0 {
        let n = nodes[i];
        if participates(p.style, n) {
            var ascent = grid_ascent(nodes, n);
            nodes[i].baseline_shift = ascent;
            block {
                let saved = groups.get(n.grid_row);
                if saved { ascent = max(saved.ascent, ascent); }
            }
            let added = groups.insert(n.grid_row, RowBaseline { ascent });
        }
        i = n.next;
    }
    i = p.first;
    while i >= 0 {
        let n = nodes[i];
        if participates(p.style, n) {
            let row = groups.get(n.grid_row);
            if row { nodes[i].baseline_shift = row.ascent - n.baseline_shift; }
        }
        i = n.next;
    }
}
fn grid_height(nodes: Node[:], index: i64, rows: i64, height: f32, specs: const Track[:], available: f32, lines: TrackLines&) -> f32 {
    let p = nodes[index];
    if p.has_baseline { align_grid_baselines(nodes, index); }
    let before = leading_tracks(p.min_row_line, p.rows.count);
    let count = max(rows, before + p.rows.count);
    if p.rows.count == 0 && p.auto_rows.count == 0 {
        let used = count * height + max(0, count - 1) * p.style.axis_gap(false, available);
        lines.align_tracks(p.style.align_content, available, used, count);
        return used;
    }
    track_axis(nodes, index, specs, false, p.rows.count, before, count, available, fixed_track(height), lines)
}

// Grid resolves minimums independently. Only an absent maximum is
// inferred from the opposite maximum and a preferred aspect ratio.
fn grid_limit(preferred: f32, low: f32, high: f32, opposite: f32, ratio: f32, horizontal: bool) -> f32 {
    let bound = if high == 0 && opposite > 0 && ratio > 0 { ratio_extent(opposite, ratio, horizontal) } else { high };
    max(low, if bound > 0 { min(preferred, bound) } else { preferred })
}

fn grid_axis(style: Style, horizontal: bool, m: Sides, span: f32, fixed: f32, natural: f32, align: Align, reverse: bool = false) -> f32, f32 {
    let margin = style.margin;
    let count = margin.auto_count(horizontal);
    let available = span - m.sum_axis(horizontal);
    let stretch = match align { Stretch => count == 0, _ => false };
    let preferred = if fixed >= 0 { fixed } else if stretch { max(0.0, available) } else { natural };
    let limited = if (horizontal && style.zero_cross_max) || (!horizontal && style.zero_max) { 0.0 } else if horizontal { grid_limit(preferred, style.cross_min, style.cross_max, style.maximum, style.aspect_ratio, true) }
        else { grid_limit(preferred, style.minimum, style.maximum, style.cross_max, style.aspect_ratio, false) };
    // A narrow track may overflow, but a border box cannot consume its
    // own padding. Apply the floor before computing RTL and auto offsets.
    let size = max(limited, 2 * (if horizontal { style.inset_x } else { style.inset_y }));
    let spare = available - size;
    let start = m.leading(horizontal);
    // Auto margins consume positive space only. On overflow align the
    // margin box normally, even when one of its margins was auto.
    let shift = grid_offset(spare, count, margin.auto_start(horizontal), align, reverse);
    return start + shift, size;
}

fn grid_offset(spare: f32, count: i64, auto_start: bool, align: Align, reverse: bool) -> f32 {
    if count > 0 && spare > 0 { return if auto_start { spare / count } else { 0.0 }; }
    match align {
        Center => spare / 2,
        End => if reverse { 0.0 } else { spare },
        _ => if reverse { spare } else { 0.0 },
    }
}

// One record per item, including deliberate overlap. Do not materialize
// implicit rows; a single tall item may span a million of them.
struct GridArea { left: i64, top: i64, right: i64, bottom: i64, locked_row: bool, prefix_bottom: i64 }
struct GridCursor { col: i64, row: i64 }
fn grid_jump(x: i64, y: i64, right: i64, bottom: i64, left: i64, top: i64, end_x: i64, end_y: i64, vertical: bool) -> i64 {
    if y >= end_y || bottom <= top || x >= end_x || right <= left { return 0; }
    if vertical { end_y } else { end_x }
}
fn leading_tracks(earliest: i64, explicit: i64) -> i64 {
    max(0, -earliest - explicit - 1)
}
fn grid_start(line: i64, tracks: i64, before: i64) -> i64 {
    if line < 0 { before + tracks + 1 + line } else { before + max(0, line - 1) }
}
fn grid_span(p: Node, span: i64, explicit: i64) -> i64 {
    // A responsive grid keeps cards inside its fitted columns unless
    // the caller explicitly supplies implicit column sizing.
    if p.style.min_track > 0 && p.auto_columns.count == 0 { min(span, explicit) } else { span }
}
fn place_grid(nodes: Node[:], parent: i64, explicit: i64) -> i64, i64 {
    let p = nodes[parent];
    let dense = p.style.dense;
    let vertical = p.style.column_flow;
    let left = leading_tracks(p.min_col_line, explicit);
    let top = leading_tracks(p.min_row_line, p.rows.count);
    let extent = max(explicit + left, grid_span(p, p.widest, explicit));
    if !vertical && !dense && !p.has_lines && extent <= 65536 { return place_auto(nodes, parent, extent), extent; }
    var areas: GridArea[>..<] = [];
    var rows = 0;
    // Work in flow coordinates. Only the input lines and final cells
    // change axes. Track sizing stays in physical coordinates.
    var columns = if vertical { top + p.rows.count } else { extent };
    var cursors = dictionary<i64, GridCursor> { .. };
    var cursor_x = 0;
    var cursor_y = 0;
    // Definite items reserve cells first, then row-locked items, then
    // all remaining children in source order.
    for phase in 3 {
        var next = p.first;
        while next >= 0 {
            let index = next;
            next = nodes[index].next;
            let s = nodes[index].style;
            let first = if vertical { s.row_start } else { s.col_start };
            let second = if vertical { s.col_start } else { s.row_start };
            let fixed_x = first != 0;
            let fixed_y = second != 0;
            let stage = if !fixed_y { 2 } else if fixed_x { 0 } else { 1 };
            let span = grid_span(p, s.col_span, explicit);
            let w = if vertical { s.row_span } else { span };
            let h = if vertical { span } else { s.row_span };
            let x = grid_start(first, if vertical { p.rows.count } else { explicit }, if vertical { top } else { left });
            if phase == 0 && vertical { columns = max(columns, w); }
            if phase == 0 && fixed_x { columns = max(columns, x + w); }
            if phase != stage { continue; }
            var col = if fixed_x { x } else if fixed_y || dense { 0 } else { cursor_x };
            var row = if fixed_y { grid_start(second, if vertical { explicit } else { p.rows.count }, if vertical { left } else { top }) } else if dense { 0 } else { cursor_y };
            if phase == 1 && !dense {
                for a in areas {
                    if a.locked_row && row >= a.top && row < a.bottom { col = max(col, a.right); }
                }
            }
            if phase == 2 && !dense && fixed_x && col < cursor_x { row++; }
            // Once the column count is final, occupied areas only grow.
            // A dense search for this same span cannot find a new earlier gap.
            let cache = dense && phase == 2 && !fixed_x;
            let key = w * 1000001 + h;
            if cache {
                let saved = cursors.get(key);
                if saved { col = saved.col; row = saved.row; }
            }
            var release = 0;
            var partial = col > 0;
            while phase != 0 {
                if !fixed_y && !fixed_x && col + w > columns {
                    row = if partial { row + 1 } else { max(row + 1, release) };
                    col = 0;
                    partial = false;
                    release = 0;
                }
                var jump = 0;
                var k = areas.len;
                while k > 0 {
                    k--;
                    let a = areas[k];
                    if a.prefix_bottom <= row { break; }
                    let target = grid_jump(col, row, col + w, row + h, a.left, a.top, a.right, a.bottom, fixed_x);
                    if target == 0 { continue; }
                    if release == 0 || a.bottom < release { release = a.bottom; }
                    jump = max(jump, target);
                }
                if jump == 0 { break; }
                if fixed_x { row = jump; } else { col = jump; }
            }
            nodes[index].grid_row = if vertical { col } else { row };
            nodes[index].grid_col = if vertical { row } else { col };
            if cache { let added = cursors.insert(key, GridCursor { col + w, row }); }
            areas.push(GridArea { col, row, col + w, row + h, phase == 1, max(rows, row + h) });
            rows = max(rows, row + h);
            columns = max(columns, col + w);
            if phase == 2 { cursor_x = col + w; cursor_y = row; }
        }
    }
    if vertical { return columns, max(rows, extent); }
    return rows, columns;
}
fn column_lines(nodes: const Node[:], i: i64, specs: const Track[:], explicit: i64, columns: i64, available: f32, lines: TrackLines&) -> f32 {
    let before = leading_tracks(nodes[i].min_col_line, explicit);
    track_axis(nodes, i, specs, true, explicit, before, columns, available, auto_track(), lines)
}

// Resolve horizontal track widths before auto-row heights. The forward
// measurement pass uses these local widths for wrapping descendants.
fn grid_widths(nodes: Node[:], i: i64, explicit: i64, columns: i64, available: f32, specs: const Track[:], x: TrackLines&) {
    let p = nodes[i];
    let gap = p.style.axis_gap(true, available);
    if p.columns.count >= explicit || p.auto_columns.count > 0 {
        let measured = column_lines(nodes, i, specs, explicit, columns, available, x);
    }
    let width = max(0.0, (available - (columns - 1) * gap) / columns);
    var child = p.first;
    while child >= 0 {
        let n = nodes[child];
        grid_horizontal(nodes, child, p, explicit, available, x, width, gap, if n.style.specified_main() { n.style.basis } else { -1.0 });
        child = n.next;
    }
}

fn grid_horizontal(nodes: Node[:], child: i64, p: Node, explicit: i64, available: f32, x: TrackLines&, width: f32, gap: f32, height_hint: f32) {
    let n = nodes[child];
    let span = grid_span(p, n.style.col_span, explicit);
    let left = line_at(x, n.grid_col, width + gap);
    let right = line_at(x, n.grid_col + span, width + gap);
    let cell = max(0.0, right - left - gap - x.between);
    let m = n.style.margin.margins(cell);
    nodes[child].edges = m;
    let justify = match n.style.justify_self { Inherit => p.style.justify_items, _ => n.style.justify_self };
    let width_hint = if n.style.specified_cross() { n.style.cross } else if n.style.cross_fraction > 0 { n.style.cross_fraction * cell }
        else if n.style.aspect_ratio > 0 && height_hint >= 0 { ratio_extent(height_hint, n.style.aspect_ratio, true) } else { -1.0 };
    let dx, w = grid_axis(n.style, true, m, cell, width_hint, n.intrinsic.width, justify, p.style.rtl);
    let origin = if p.style.rtl { available - left - cell } else { left };
    nodes[child].bounds.x = origin + dx;
    nodes[child].bounds.w = w;
}

// Normalize the pair before rejecting out-of-grid lines. Zero is auto in
// the public API. The internal sentinel is -1 because line 0 is valid.
fn absolute_grid_line(first: i64, last: i64, span: i64, explicit: i64, count: i64, before: i64, trailing: bool) -> i64 {
    var a = if first < 0 { explicit + 1 + first } else { first - 1 };
    var b = if last < 0 { explicit + 1 + last } else { last - 1 };
    if first != 0 && last != 0 {
        if a == b { b++; }
        else if a > b { let swap = a; a = b; b = swap; }
    } else if span > 1 {
        if first != 0 { b = a + span; }
        else if last != 0 { a = b - span; }
    }
    if first == 0 && last == 0 { return -1; }
    if span == 1 && (if trailing { last == 0 } else { first == 0 }) { return -1; }
    let line = before + (if trailing { b } else { a });
    if line < 0 || line > count { -1 } else { line }
}
fn grid_area_axis(first: i64, last: i64, span: i64, explicit: i64, count: i64, before: i64, lines: TrackLines&, step: f32, gap: f32, origin: f32, edge: f32, extent: f32) -> f32, f32 {
    let a = absolute_grid_line(first, last, span, explicit, count, before, false);
    let b = absolute_grid_line(first, last, span, explicit, count, before, true);
    var low = edge;
    var high = edge + extent;
    if a >= 0 { low = origin + line_at(lines, a, step) - (if a == count && a > 0 { gap + lines.between } else { 0.0 }); }
    if b >= 0 { high = origin + line_at(lines, b, step) - (if b > 0 { gap + lines.between } else { 0.0 }); }
    // Static alignment uses the original edges even when a track starts
    // beyond the padding edge. Sizing clamps this signed extent to zero.
    return low, high - low;
}
