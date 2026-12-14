namespace kgpui;
import std;
import math;
import dictionary;

enum Flow { Column, Row, Stack, Grid { columns: i64, row_height: f32 } }
enum Justify { Start, Center, End, Between, Around, Evenly, Stretch }
enum Align { Stretch, Start, Center, End, Inherit, Baseline }
struct Style {
    zero_basis:    bool, zero_cross: bool, zero_max: bool, zero_cross_max: bool,
    bias_x:        f32, bias_y: f32, clip_padding: bool, frame: Sides,
    aspect_ratio:  f32, cross_fraction: f32, cross_min: f32, cross_max: f32,
    baseline:      f32 = -1,
    rtl:           bool,
    abs_col_end:   i64, abs_row_end: i64,
    col_start:     i64, row_start: i64, dense: bool, column_flow: bool,
    justify_items: Align              = Align.Stretch, justify_self: Align = Align.Inherit,
    margin:        Margin             = Margin { .. }, offsets: Insets = Insets { .. }, position: Position = Position.Relative,
    min_track:     f32, col_span: i64 = 1, row_span: i64 = 1,
    flow:          Flow               = Flow.Column, align: Align = Align.Stretch,
    justify:       Justify            = Justify.Start,
    maximum:       f32, fraction: f32,
    gap:           f32, gap_x: Length = Length.Auto, gap_y: Length = Length.Auto, inset_x: f32, inset_y: f32,
    basis:         f32, cross: f32, grow: f32, shrink: f32, minimum: f32,
    clip:          bool, scroll: bool, wrap: bool,
    reverse:       bool, wrap_reverse: bool, align_content: Justify = Justify.Start, align_self: Align = Align.Inherit,
}
struct Size { width: f32, height: f32 }
struct Pin { anchor: i64, width: f32, height: f32, gap: f32 }
struct Node {
    control:           i64 = -1,
    listener_head:     i64 = -1, listener_tail: i64 = -1,
    action_head:       i64 = -1, action_tail: i64 = -1,
    drag_source:       DragSource, drop_target: DropTarget,
    context_start:     i64, context_end: i64,
    tab:               TabPolicy,
    scroll_begin:      i64         = -1, scroll_count: i64, scroll_sorted: bool,
    cursor_style:      CursorStyle = CursorStyle.Inherit,
    has_baseline:      bool, percent_children: bool, baseline_shift: f32,
    measured_baseline: f32 = -1, min_content_width: f32, intrinsic_range: bool,
    baseline_resolved: bool, has_lines: bool,
    edges:             Sides, visible_first: i64 = -1, visible_next: i64 = -1, has_absolute: bool,
    tail:              i64                       = -1, previous: i64 = -1, width_dependent: bool, measured_width: f32 = -1,
    first_rule:        i64                       = -1, last_rule: i64 = -1, query_owner: i64 = -1, collapsed: bool,
    columns:           Template, rows: Template, auto_columns: Template, auto_rows: Template,
    min_col_line:      i64, min_row_line: i64, widest: i64,
    pin:               Pin,
    defer_paint:       bool, defer_priority: i64, anchor: AnchorSpec,
    group_id:          u64, invisible: bool, paint_only: bool,
    grid_row:          i64, grid_col: i64,
    id:                i64, parent: i64, style: Style,
    count:             i64, natural: f32, frozen: bool, violation: f32,
    first:             i64 = -1, next: i64 = -1,
    paragraph:         ParagraphMeasure,
    content:           Size, intrinsic: Size,
    bounds:            Rect, mask: Rect, extent: f32, offset: f32, limit: f32,
    active:            bool, hidden: bool,
    begin:             i64, end: i64, target: i64 = -1, local_x: f32, local_y: f32,
    interactive:       bool, focusable: bool, enabled: bool,
}
root struct Tree {
    listeners:        EventListener[>..<], outside: i64[>..<],
    action_listeners: ActionListener[>..<], context_bytes: u8[>..<],
    tab_order:        i64[>..<],
    scroll_dirty:     bool, scroll_requests: ScrollRequest[>..<], scroll_slots: i64[>..<],
    window_cursor:    CursorStyle = CursorStyle.Inherit,
    rules:            Rule[>..<],
    tracks:           Track[>..<],
    clusters:         ClusterMetric[>..<],
    pinned:           bool,
    scopes:           Scope[>..<],
    nodes:            Node[>..<], ids: dictionary<i64, i64>,
    order:            i64[>..<], targets: Target[>..<],
}

// Indices are local to this tree. IDs persist across rebuilds.
fn add(tree: Tree&, parent: i64, id: i64, style: Style) -> i64 {
    let index = tree.nodes.len;
    if id <= 0 || tree.ids.contains(id) { return -1; }
    if parent >= index || parent < -1 || (parent == -1) != (index == 0) { return -1; }
    if parent >= 0 && tree.nodes[parent].paragraph.height > 0 { return -1; }
    if !valid_style(style) { return -1; }
    let inserted = tree.ids.insert(id, index);
    tree.nodes.push(Node { id: id, parent: parent, style: style, .. });
    if parent >= 0 {
        tree.nodes[index].previous = tree.nodes[parent].tail;
        tree.nodes[parent].tail = index;
    }
    index
}
// Percent gaps contribute zero when measuring an indefinite axis.
fn axis_gap(style: Style, horizontal: bool, available: f32) -> f32 {
    let length = if horizontal { style.gap_x } else { style.gap_y };
    if length.automatic() { style.gap } else { length.resolve(max(0.0, available)) }
}
fn valid_style(style: Style) -> bool {
    if !is_finite(style.baseline) || (style.baseline < 0 && style.baseline != -1) { return false; }
    for length in [style.gap_x, style.gap_y] {
        let v = length.resolve(1);
        if !is_finite(v) || v < 0 { return false; }
    }
    if !(abs(style.bias_x) <= style.inset_x && abs(style.bias_y) <= style.inset_y) { return false; }
    for v in [style.frame.left, style.frame.right, style.frame.top, style.frame.bottom] { if v < 0 || !is_finite(v) { return false; } }
    if !valid_edges(style) { return false; }
    for v in [style.aspect_ratio, style.cross_fraction, style.cross_min, style.cross_max, style.min_track, style.gap, style.inset_x, style.inset_y, style.basis, style.cross, style.maximum,
              style.minimum, style.grow, style.shrink, style.fraction] {
        if !is_finite(v) || v < 0 { return false; }
    }
    if style.col_start < -65536 || style.col_start > 65536 || style.row_start < -1000000 || style.row_start > 1000000 { return false; }
    if style.abs_col_end < -65536 || style.abs_col_end > 65536 || style.abs_row_end < -1000000 || style.abs_row_end > 1000000 { return false; }
    if style.col_span > 1000000 { return false; }
    if style.col_span < 1 || style.row_span < 1 || style.row_span > 1000000 { return false; }
    if style.cross_max > 0 && style.cross_min > style.cross_max { return false; }
    if style.maximum > 0 && style.minimum > style.maximum { return false; }
    match style.flow {
        Grid g => { if g.columns <= 0 || g.columns > 65536 || g.row_height <= 0 || !is_finite(g.row_height) { return false; } },
        _ => {},
    }
    true
}
fn interact(tree: Tree&, index: i64, focusable: bool, enabled: bool) {
    tree.nodes[index].interactive = true;
    tree.nodes[index].focusable = focusable;
    tree.nodes[index].enabled = enabled;
}

fn constrained(s: Style, extent: f32) -> f32 {
    let value = max(s.minimum, extent);
    if s.zero_max || s.maximum > 0 { min(value, s.maximum) } else { value }
}

fn cross_limit(s: Style, extent: f32) -> f32 {
    let v = max(s.cross_min, extent);
    if s.zero_cross_max || s.cross_max > 0 { min(s.cross_max, v) } else { v }
}
fn ratio_extent(size: f32, aspect: f32, width: bool) -> f32 {
    let result = if width { size * aspect } else { size / aspect };
    if is_finite(result) { result } else { 0.0 }
}
fn ratio_cross_limit(s: Style, row: bool, extent: f32) -> f32 {
    if s.aspect_ratio <= 0 || s.zero_cross_max { return cross_limit(s, extent); }
    let low = if s.cross_min > 0 { s.cross_min } else { ratio_extent(s.minimum, s.aspect_ratio, !row) };
    let high = if s.cross_max > 0 { s.cross_max } else { ratio_extent(s.maximum, s.aspect_ratio, !row) };
    max(low, if high > 0 { min(extent, high) } else { extent })
}
fn base_size(n: Node, row: bool, space: f32) -> f32 {
    if n.style.fraction > 0 { return space * n.style.fraction; }
    if n.style.specified_main() { return n.style.basis; }
    if n.style.aspect_ratio > 0 && n.style.specified_cross() {
        return ratio_extent(n.style.cross, n.style.aspect_ratio, row);
    }
    if row { n.intrinsic.width } else { n.intrinsic.height }
}
fn cross_size(n: Node, row: bool, container: f32 = -1) -> f32 {
    let s = n.style;
    if s.specified_cross() { return ratio_cross_limit(s, row, s.cross); }
    if s.cross_fraction > 0 && container >= 0 { return ratio_cross_limit(s, row, container * s.cross_fraction); }
    if s.aspect_ratio > 0 && s.specified_main() {
        return cross_limit(s, ratio_extent(constrained(s, s.basis), s.aspect_ratio, !row));
    }
    cross_limit(s, if row { n.intrinsic.height } else { n.intrinsic.width })
}

fn min_cross_width(n: Node) -> f32 {
    if n.style.specified_cross() || (n.style.aspect_ratio > 0 && n.style.specified_main()) { return cross_size(n, false); }
    cross_limit(n.style, n.min_content_width)
}

// Parents are always allocated before children. Build visible sibling chains
// and propagate leaf measurements in reverse allocation order.
fn measure_content(nodes: Node[:], tracks: const Track[:]) {
    var i = nodes.len;
    while i > 0 { i--; measure_node(nodes, i, tracks); }
}
fn measure_node(nodes: Node[:], i: i64, tracks: const Track[:]) {
    nodes[i].first = -1;
    nodes[i].visible_first = -1;
    nodes[i].has_absolute = false;
    nodes[i].has_lines = false;
    nodes[i].has_baseline = false;
    nodes[i].percent_children = false;
    nodes[i].min_col_line = 0;
    nodes[i].min_row_line = 0;
    nodes[i].widest = 1;
    nodes[i].count = 0;
    nodes[i].measured_width = -1;
    var previous = nodes[i].tail;
    while previous >= 0 {
        if !nodes[previous].hidden && !nodes[previous].collapsed {
            nodes[previous].visible_next = nodes[i].visible_first;
            nodes[i].visible_first = previous;
            if nodes[previous].style.positioned() {
                nodes[i].has_absolute = true;
                previous = nodes[previous].previous;
                continue;
            }
            let cell = nodes[previous].style;
            nodes[previous].baseline_shift = 0;
            if cell.cross_fraction > 0 { nodes[i].percent_children = true; }
            if participates(nodes[i].style, nodes[previous]) { nodes[i].has_baseline = true; }
            if cell.col_start != 0 || cell.row_start != 0 {
                nodes[i].has_lines = true;
                nodes[i].min_col_line = min(nodes[i].min_col_line, cell.col_start);
                nodes[i].min_row_line = min(nodes[i].min_row_line, cell.row_start);
            }
            nodes[i].widest = max(nodes[i].widest, cell.col_span);
            nodes[previous].edges = nodes[previous].style.margin.margins(0);
            nodes[previous].next = nodes[i].first;
            nodes[i].first = previous;
            nodes[i].count++;
        }
        previous = nodes[previous].previous;
    }
    let n = nodes[i];
    let s = n.style;
    let row = match s.flow { Row => true, _ => false };
    let stack = match s.flow { Stack => true, _ => false };
    let grid = match s.flow { Grid => true, _ => false };
    var child = n.first;
    var dependent = match s.flow { Grid => s.min_track > 0, Row => s.wrap, _ => false };
    var main:  f32 = 0;
    var cross: f32 = 0;
    var group = BaselineGroup { .. };
    var minimum: f32 = 0;
    var packed:  f32 = 0;
    let capped_wrap = row && s.wrap && s.cross_max > 0 && n.parent >= 0 &&
        (match nodes[n.parent].style.flow { Row => false, _ => true });
    let gap = s.axis_gap(true, -1);
    var ranged = false;
    while child >= 0 {
        let item = nodes[child];
        if row && needs_row_fit(s, item) { dependent = true; }
        if !row && !s.wrap && item.width_dependent && !item.style.specified_main() &&
            (grid || item.style.fraction == 0) && item.first_rule < 0 { dependent = true; }
        let basis = if item.style.specified_main() { item.style.basis }
            else if row { item.intrinsic.width } else { item.intrinsic.height };
        let extent = constrained(item.style, basis) + item.edges.sum_axis(row);
        if stack { main = max(main, extent); }
        else { main += extent; }
        let preferred = cross_size(item, row);
        cross = max(cross, preferred + item.edges.sum_axis(!row));
        // An unwrapped row must fit all its children. A wrapped row only
        // needs the widest unbreakable child, including its own margins.
        if row {
            let min_basis = if item.style.specified_main() { item.style.basis } else { item.min_content_width };
            let min_extent = constrained(item.style, min_basis) + item.edges.sum_axis(true);
            if capped_wrap {
                // A definite max-width limits line collection even during
                // min-content measurement, so adjacent children can share a line.
                packed = if child == n.first || packed + gap + extent > s.cross_max { extent } else { packed + gap + extent };
                minimum = max(minimum, packed);
            } else if s.wrap { minimum = max(minimum, min_extent); } else { minimum += min_extent; }
        } else {
            let min_width = min_cross_width(item);
            minimum = max(minimum, min_width + item.edges.sum_axis(true));
            if min_width < preferred { ranged = true; }
        }
        if row && participates(s, item) { group.include_baseline(item, preferred); }
        child = item.next;
    }
    nodes[i].measured_baseline = s.baseline;
    nodes[i].baseline_resolved = s.baseline >= 0 || group.count > 0;
    if group.count > 0 {
        cross = max(cross, group.ascent + group.descent);
        if s.baseline < 0 { nodes[i].measured_baseline = s.edge_start(false) + group.ascent; }
    }
    if !stack && n.count > 0 { main += (n.count - 1) * s.axis_gap(row, -1); }
    if row && !s.wrap && n.count > 1 { minimum += (n.count - 1) * gap; }
    if capped_wrap { main = minimum; }
    nodes[i].intrinsic_range = ranged;
    match s.flow {
        Grid g => {
            if n.count > 0 || n.rows.count > 0 || n.columns.count > 0 {
                let rows, columns = place_grid(nodes, i, g.columns);
                var lines = TrackLines { .. };
                main = grid_height(nodes, i, rows, g.row_height, tracks, -1, lines);
                if n.columns.count == g.columns || n.auto_columns.count > 0 {
                    cross = column_lines(nodes, i, tracks, g.columns, columns, -1, lines);
                    minimum = lines.min_content;
                } else {
                    cross = columns * max(s.min_track, cross) + (columns - 1) * s.axis_gap(true, -1);
                    minimum = columns * s.min_track + (columns - 1) * s.axis_gap(true, -1);
                }
            }
        },
        _ => {},
    }
    if n.first_rule >= 0 { main = 0; cross = 0; minimum = 0; }
    let w = if row { main } else { cross };
    let h = if row { cross } else { main };
    let content_min = if n.paragraph.height > 0 { n.paragraph.minimum } else { n.content.width };
    nodes[i].min_content_width = max(content_min, min(w, minimum)) + 2 * s.inset_x;
    nodes[i].intrinsic = Size { max(w, n.content.width) + 2 * s.inset_x, max(h, n.content.height) + 2 * s.inset_y };
    nodes[i].width_dependent = dependent || s.aspect_ratio > 0 || n.paragraph.height > 0;
}
// Revisit just the size-contained branch after a query changes. The original
// sibling chain retains currently collapsed children for future breakpoints.
fn remeasure(nodes: Node[:], root: i64, tracks: const Track[:]) {
    var pending: i64[>..<] = [root];
    var index = 0;
    while index < pending.len {
        var child = nodes[pending[index]].tail;
        while child >= 0 {
            if !nodes[child].hidden && !nodes[child].collapsed { pending.push(child); }
            child = nodes[child].previous;
        }
        index++;
    }
    while index > 0 { index--; measure_node(nodes, pending[index], tracks); }
}

// Resolve flexible lengths against the original basis. A minimum and a
// maximum can both be violated in one pass. Freeze only the side responsible
// for the net violation, then recompute shares for all remaining siblings.
fn distribute(nodes: Node[:], first: i64, stop: i64, horizontal: bool, space: f32, gap: f32) -> f32 {
    var child = first;
    var used: f32 = 0;
    var count = 0;
    var flexible = false;
    var margins: f32 = 0;
    while child != stop {
        let s = nodes[child].style;
        let basis = max(base_size(nodes[child], horizontal, space), s.inset_span(horizontal));
        nodes[child].natural = basis;
        nodes[child].extent = constrained(s, basis);
        used += nodes[child].extent;
        margins += nodes[child].edges.sum_axis(horizontal);
        flexible = flexible || s.grow > 0 || s.shrink > 0;
        child = nodes[child].next;
        count++;
    }
    let gaps = max(0, count - 1) * gap;
    used += gaps + margins;
    if used == space || !flexible { return used; }
    let grow = used < space;
    child = first;
    while child != stop {
        let n = nodes[child];
        nodes[child].frozen = (n.style.grow == 0 && n.style.shrink == 0) ||
            (grow && n.natural > n.extent) || (!grow && n.natural < n.extent);
        child = n.next;
    }
    var initial: f32 = 0;
    for pass in count {
        var total:  f32 = 0;
        var factor: f32 = 0;
        var weight: f32 = 0;
        child = first;
        while child != stop {
            let n = nodes[child];
            if n.frozen { total += n.extent; }
            else {
                total += n.natural;
                factor += if grow { n.style.grow } else { n.style.shrink };
                weight += if grow { n.style.grow } else { n.style.shrink * (n.natural - n.style.inset_span(horizontal)) };
            }
            child = n.next;
        }
        if weight == 0 { break; }
        var free = space - (total + gaps + margins);
        if pass == 0 { initial = free; }
        // Taffy 0.15 accounts for line gaps in the partial-factor cap.
        if factor < 1 {
            let cap = initial * factor - gaps;
            free = if grow { min(cap, free) } else { max(cap, free) };
        }
        var violation: f32 = 0;
        used = 0;
        child = first;
        while child != stop {
            let n = nodes[child];
            if !n.frozen {
                let share = if grow { n.style.grow } else { n.style.shrink * (n.natural - n.style.inset_span(horizontal)) };
                let request = if free == 0 { n.extent } else { n.natural + free * (share / weight) };
                let result = constrained(n.style, request);
                nodes[child].extent = result;
                nodes[child].violation = result - request;
                violation += result - request;
            }
            used += nodes[child].extent;
            child = n.next;
        }
        used += gaps + margins;
        if violation == 0 { break; }
        child = first;
        while child != stop {
            let v = nodes[child].violation;
            if (violation > 0 && v > 0) || (violation < 0 && v < 0) { nodes[child].frozen = true; }
            child = nodes[child].next;
        }
    }
    used
}

fn spacing(justify: Justify, extra: f32, count: i64, reverse: bool) -> f32, f32 {
    if count < 1 { return 0, 0; }
    if extra < 0 {
        match justify {
            Center => { return extra / 2, 0; },
            End => { return extra, 0; },
            Start => { return 0, 0; },
            // Distributed alignment falls back to physical start on overflow.
            _ => { return if reverse { extra } else { 0.0 }, 0; },
        }
    }
    match justify {
        Start => { return 0, 0; },
        Stretch => { return 0, 0; },
        Center => { return extra / 2, 0; },
        End => { return extra, 0; },
        Between => { if count == 1 { return 0, 0; } return 0, extra / (count - 1); },
        Around => { return extra / count / 2, extra / count; },
        Evenly => { return extra / (count + 1), extra / (count + 1); },
    }
}

fn item_alignment(parent: Style, item: Style) -> Align {
    match item.align_self { Inherit => parent.align, _ => item.align_self }
}
// Distance from the border-box top. A leaf without a typographic
// baseline synthesizes one at its bottom edge.
struct BaselineGroup { count: i64, ascent: f32, descent: f32 }
fn participates(parent: Style, n: Node) -> bool {
    match item_alignment(parent, n.style) { Baseline => n.style.margin.auto_count(false) == 0, _ => false }
}
fn baseline_at(n: Node, height: f32) -> f32 {
    if n.baseline_resolved { n.measured_baseline } else { height }
}
fn include_baseline(group: BaselineGroup&, n: Node, height: f32) {
    let base = baseline_at(n, height);
    group.ascent = max(group.ascent, base + n.edges.top);
    group.descent = max(group.descent, height - base + n.edges.bottom);
    group.count++;
}
fn item_breadth(n: Node, row: bool, align: Align, breadth: f32, container: f32) -> f32 {
    let s = n.style;
    if s.specified_cross() { return ratio_cross_limit(s, row, s.cross); }
    if s.cross_fraction > 0 && container >= 0 { return ratio_cross_limit(s, row, container * s.cross_fraction); }
    if s.aspect_ratio > 0 && (row || s.specified_main()) {
        let main = if row { n.extent } else { constrained(s, s.basis) };
        return cross_limit(s, ratio_extent(main, s.aspect_ratio, !row));
    }
    let preferred = cross_size(n, row);
    let available = max(0.0, breadth - n.edges.sum_axis(!row));
    if n.style.margin.auto_count(!row) > 0 { return cross_limit(s, min(available, preferred)); }
    cross_limit(s, match align { Stretch => available, _ => min(available, preferred) })
}
fn cross_offset(s: Style, n: Node, row: bool, align: Align, width: f32, breadth: f32, group: BaselineGroup) -> f32 {
    let m = n.style.margin;
    let remaining = breadth - width - n.edges.sum_axis(!row);
    let shift = match align { Center => remaining / 2, End => remaining, _ => 0.0 };
    let cross_autos = m.auto_count(!row);
    var cross = n.edges.leading(!row);
    if cross_autos > 0 {
        if m.auto_start(!row) { cross += remaining / cross_autos; }
    } else if !row && s.wrap && (match align { Baseline => true, _ => false }) {
        // Wrapped columns already reverse the line order in RTL.
        if s.wrap_reverse { cross += remaining; }
    } else if row && participates(s, n) && group.count > 1 {
        let baseline = if s.wrap && s.wrap_reverse { breadth - group.descent } else { group.ascent };
        cross = baseline - baseline_at(n, width);
    } else { cross += if (s.wrap && s.wrap_reverse) != (s.rtl && !row) { remaining - shift } else { shift }; }
    cross
}

fn row_baseline(nodes: const Node[:], s: Style, first: i64, line: f32, group: BaselineGroup, container: f32) -> f32 {
    var item = first;
    if group.count > 0 {
        while !participates(s, nodes[item]) { item = nodes[item].next; }
    }
    let n = nodes[item];
    let align = item_alignment(s, n.style);
    let height = item_breadth(n, true, align, line, container);
    s.edge_start(false) + cross_offset(s, n, true, align, height, line, group) + baseline_at(n, height)
}

fn main_spacing(s: Style, extra: f32, count: i64, autos: i64) -> f32, f32, f32 {
    let share = if autos > 0 { max(0.0, extra) / autos } else { 0.0 };
    let spare = if share > 0 { 0.0 } else if s.scroll { max(0.0, extra) } else { extra };
    let lead, between = spacing(s.justify, spare, count, s.reverse);
    return lead, between, share;
}

fn arrange_line(nodes: Node[:], s: Style, inner: Rect, mask: Rect, row: bool, first: i64, stop: i64, count: i64, offset: f32, used: f32, container: f32) {
    let space = if row { inner.w } else { inner.h };
    let breadth = if row { inner.h } else { inner.w };
    let gap = s.axis_gap(row, space);
    var autos = 0;
    var group = BaselineGroup { .. };
    var scan = first;
    while scan != stop {
        if row && participates(s, nodes[scan]) {
            group.include_baseline(nodes[scan], item_breadth(nodes[scan], true, Align.Baseline, breadth, container));
        }
        autos += nodes[scan].style.margin.auto_count(row);
        scan = nodes[scan].next;
    }
    let lead, between, share = main_spacing(s, space - used, count, autos);
    var cursor = lead - offset;
    var child = first;
    while child != stop {
        let n = nodes[child];
        let align = item_alignment(s, n.style);
        let width = item_breadth(n, row, align, breadth, container);
        let m = n.style.margin;
        let cross = cross_offset(s, n, row, align, width, breadth, group);
        let outer = n.extent + n.edges.sum_axis(row) + share * m.auto_count(row);
        let start = if s.reverse != (s.rtl && row) { space - cursor - outer } else { cursor };
        let main = start + n.edges.leading(row) + (if m.auto_start(row) { share } else { 0.0 });
        nodes[child].bounds = if row { Rect { inner.x + main, inner.y + cross, n.extent, width } }
            else { Rect { inner.x + cross, inner.y + main, width, n.extent } };
        nodes[child].mask = mask;
        cursor += outer + gap + between;
        child = n.next;
    }
}

struct FlexLine { first: i64, stop: i64, count: i64, breadth: f32 }
fn line_spacing(s: Style, extra: f32, count: i64) -> f32, f32, f32 {
    let lead, between = spacing(s.align_content, extra, count, s.wrap_reverse);
    let stretch = match s.align_content { Stretch => max(0.0, extra) / count, _ => 0.0 };
    return lead, between, stretch;
}

fn arrange_wrapped(nodes: Node[:], i: i64, inner: Rect, mask: Rect, row: bool) {
    let p = nodes[i];
    let s = p.style;
    let space = if row { inner.w } else { inner.h };
    let breadth = if row { inner.h } else { inner.w };
    let gap = s.axis_gap(row, space);
    let cross_gap = s.axis_gap(!row, breadth);
    var lines: FlexLine[>..<] = [];
    var total: f32            = 0;
    var first = p.first;
    while first >= 0 {
        let stop, count, line, group = wrap_line(nodes, s, first, row, space, gap, false, breadth);
        lines.push(FlexLine { first, stop, count, line });
        total += line;
        if stop >= 0 { total += cross_gap; }
        first = stop;
    }
    let limit = if s.scroll { max(0.0, total - breadth) } else { 0.0 };
    nodes[i].limit = limit;
    let offset = clamp(p.offset, 0.0, limit);
    nodes[i].offset = offset;
    let extra = breadth - total + limit;
    let lead, between, stretch = line_spacing(s, extra, lines.len);
    var cursor = lead - offset;
    for line in lines {
        let size = line.breadth + stretch;
        let cross = if s.wrap_reverse != (s.rtl && !row) { breadth - cursor - size } else { cursor };
        let area = if row { Rect { inner.x, inner.y + cross, space, size } }
            else { Rect { inner.x + cross, inner.y, size, space } };
        let used = distribute(nodes, line.first, line.stop, row, space, gap);
        arrange_line(nodes, s, area, mask, row, line.first, line.stop, line.count, 0, used, breadth);
        cursor += size + cross_gap + between;
    }
}

fn arrange(nodes: Node[:], i: i64, tracks: const Track[:], clusters: const ClusterMetric[:]) {
    let p = nodes[i];
    let s = p.style;
    let r = p.bounds;
    let inner = s.content_box(r);
    let mask = s.child_mask(r, p.mask);
    resolve_margins(nodes, i, inner.w);
    if p.width_dependent && p.measured_width != inner.w {
        fit_children(nodes, i, inner.w, tracks, clusters);
    }
    arrange_flow(nodes, i, tracks, p, s, inner, mask);
    if p.has_absolute { arrange_absolute(nodes, i, mask, p.offset, tracks, clusters); }
}
fn arrange_flow(nodes: Node[:], i: i64, tracks: const Track[:], p: Node, s: Style, inner: Rect, mask: Rect) {
    nodes[i].limit = 0;
    // A grid with only positioned children still has explicit tracks.
    if p.first < 0 {
        let grid = match s.flow { Grid => true, _ => false };
        if !grid || !p.has_absolute { nodes[i].offset = 0; return; }
    }
    match s.flow {
        Grid g => { arrange_grid(nodes, i, inner, mask, g.columns, g.row_height, tracks); return; },
        Stack => {
            var child = p.first;
            while child >= 0 {
                nodes[child].bounds = margin_box(inner, nodes[child].edges);
                nodes[child].mask = mask;
                child = nodes[child].next;
            }
            return;
        },
        _ => {},
    }
    let row = match s.flow { Row => true, _ => false };
    // Resolve a percentage cross size against the definite container
    // before applying min/max bounds independently to each dimension.
    var item = if p.percent_children { p.first } else { -1 };
    while item >= 0 {
        let n = nodes[item];
        if n.style.cross_fraction > 0 && !n.style.specified_cross() {
            let cross = (if row { inner.h } else { inner.w }) * n.style.cross_fraction;
            if n.style.aspect_ratio > 0 {
                let basis = ratio_extent(cross, n.style.aspect_ratio, row);
                if row { nodes[item].intrinsic.width = basis; } else { nodes[item].intrinsic.height = basis; }
            }
            // An auto-height parent only acquires a definite cross size after
            // intrinsic measurement. Repack the baseline without resizing it.
            if row && n.style.baseline < 0 && n.count > 0 && participates(s, n) &&
                n.measured_width >= 0 && (match n.style.flow { Row => true, _ => false }) {
                let fixed = max(0.0, ratio_cross_limit(n.style, true, cross) - 2 * n.style.inset_y);
                let height, baseline = row_metrics(nodes, n, n.measured_width, fixed);
                nodes[item].measured_baseline = baseline;
                nodes[item].baseline_resolved = true;
            }
        }
        item = n.next;
    }
    if s.wrap { arrange_wrapped(nodes, i, inner, mask, row); return; }
    let space = if row { inner.w } else { inner.h };
    let used = distribute(nodes, p.first, -1, row, space, s.axis_gap(row, space));
    let limit = if s.scroll { max(0.0, used - space) } else { 0.0 };
    nodes[i].limit = limit;
    let offset = clamp(p.offset, 0.0, limit);
    nodes[i].offset = offset;
    arrange_line(nodes, s, inner, mask, row, p.first, -1, p.count, offset, used, if row { inner.h } else { inner.w });
}

fn scrolls_x(style: Style) -> bool {
    match style.flow { Row => !style.wrap, Column => style.wrap, _ => false }
}

// Offsets count from logical start. Coordinates and wheel deltas are physical.
fn physical(style: Style, value: f32) -> f32 {
    let reverse = match style.flow { Grid => false, Stack => false, _ => if style.wrap { style.wrap_reverse } else { style.reverse } };
    if reverse != (style.rtl && scrolls_x(style)) { -value } else { value }
}

// Translations do not change measured dimensions, sibling widths or paint
// order. Derive coordinates from parent-local positions to avoid drift.
fn set_offset(tree: Tree&, index: i64, requested: f32) {
    let root = tree.nodes[index];
    let offset = clamp(requested, 0.0, root.limit);
    if offset == root.offset { return; }
    tree.nodes[index].offset = offset;
    if tree.pinned {
        let viewport = tree.nodes[0].bounds;
        tree.layout_geometry(viewport);
        return;
    }
    var previous = -1;
    var mask = root.mask;
    var x: f32 = 0;
    var y: f32 = 0;
    for k in root.begin + 1..root.end {
        let i = tree.order[k];
        let parent = tree.nodes[i].parent;
        if parent != previous {
            previous = parent;
            let p = tree.nodes[parent];
            let s = p.style;
            let r = p.bounds;
            mask = s.child_mask(r, p.mask);
            let horizontal = scrolls_x(s);
            x = r.x - (if horizontal { physical(p.style, p.offset) } else { 0.0 });
            y = r.y - (if horizontal { 0.0 } else { physical(p.style, p.offset) });
        }
        tree.nodes[i].bounds.x = x + tree.nodes[i].local_x;
        tree.nodes[i].bounds.y = y + tree.nodes[i].local_y;
        tree.nodes[i].mask = mask;
        let target = tree.nodes[i].target;
        if target >= 0 { tree.targets[target].bounds = intersection(tree.nodes[i].bounds, mask); }
    }
}

// Walk without recursion, including when siblings were created before grandchildren.
fn layout(tree: Tree&, viewport: Rect) {
    tree.layout_geometry(viewport);
    let moved = tree.flush_scroll();
}
struct DeferredNode { index: i64, priority: i64, seq: i64 }
fn deferred_before(a: DeferredNode, b: DeferredNode) -> bool {
    if a.priority != b.priority { a.priority < b.priority } else { a.seq < b.seq }
}
fn group_ancestor(tree: Tree&, index: i64, group: u64) -> i64 {
    if group == 0 || index < 0 || index >= tree.nodes.len { return -1; }
    var cur = tree.nodes[index].parent;
    while cur >= 0 {
        let n = tree.nodes[cur];
        if !n.active || n.hidden { return -1; }
        if n.group_id == group { return cur; }
        cur = n.parent;
    }
    -1
}
fn emit_subtree(tree: Tree&, root: i64, viewport: Rect, scope: i64, pending: DeferredNode[>..<]&, seq: i64&, custom_tabs: bool&) {
    var i = root;
    while i >= 0 {
        var hidden = tree.nodes[i].hidden;
        let postponed = i != root && tree.nodes[i].defer_paint && !hidden;
        if postponed {
            pending.push(DeferredNode { i, tree.nodes[i].defer_priority, seq });
            seq++;
        } else {
            if i > 0 && !tree.nodes[i].style.positioned() {
                let parent = tree.nodes[tree.nodes[i].parent];
                let o = tree.nodes[i].style.offsets;
                tree.nodes[i].bounds.x += relative_shift(o.left, o.right, max(0.0, parent.bounds.w - 2 * parent.style.inset_x));
                tree.nodes[i].bounds.y += relative_shift(o.top, o.bottom, max(0.0, parent.bounds.h - 2 * parent.style.inset_y));
            }
            let pin = tree.nodes[i].pin;
            if pin.width > 0 {
                let anchor = tree.nodes[pin.anchor];
                hidden = hidden || anchor.begin < 0 || anchor.begin >= tree.order.len || tree.order[anchor.begin] != pin.anchor;
                let parent = tree.nodes[i].parent;
                tree.nodes[i].bounds = anchored(tree.nodes[parent].bounds, anchor.bounds, pin.width, pin.height, pin.gap);
            }
            if i == root && root > 0 { tree.nodes[i].mask = viewport; }
            if !hidden && tree.nodes[i].anchor.active {
                let b = tree.nodes[i].bounds;
                tree.nodes[i].bounds = resolve_anchor(viewport, Point { b.x, b.y }, Size { b.w, b.h }, tree.nodes[i].anchor);
            }
            tree.nodes[i].active = !hidden && !tree.nodes[i].paint_only && (scope < 0 || scope == i ||
                (tree.nodes[i].parent >= 0 && tree.nodes[tree.nodes[i].parent].active));
            tree.nodes[i].scroll_begin = -1;
            tree.nodes[i].begin = if hidden { -1 } else { tree.order.len };
            if !hidden { tree.order.push(i); }
            tree.nodes[i].target = -1;
            let n = tree.nodes[i];
            if n.parent >= 0 {
                let p = tree.nodes[n.parent];
                let horizontal = scrolls_x(p.style);
                tree.nodes[i].local_x = n.bounds.x - p.bounds.x + (if horizontal { physical(p.style, p.offset) } else { 0.0 });
                tree.nodes[i].local_y = n.bounds.y - p.bounds.y + (if horizontal { 0.0 } else { physical(p.style, p.offset) });
            }
            if n.active && (n.tab.group || n.tab.index != 0) { custom_tabs = true; }
            if n.interactive && n.active && !n.invisible {
                tree.nodes[i].target = tree.targets.len;
                let owner = n.control;
                let control = if owner >= 0 && owner <= i && tree.nodes[owner].active && tree.nodes[owner].enabled { tree.nodes[owner].id } else { 0 };
                let focus = if control != 0 && tree.nodes[owner].focusable { control } else { 0 };
                tree.targets.push(Target { n.id, intersection(n.bounds, n.mask), n.focusable, n.enabled, n.tab.stop, -1, focus, control });
            }
            if !hidden {
                if n.first_rule >= 0 && tree.apply_queries(i) { remeasure(tree.nodes, i, tree.tracks); }
                arrange(tree.nodes, i, tree.tracks, tree.clusters);
            }
        }
        if !hidden && !postponed && tree.nodes[i].visible_first >= 0 {
            i = tree.nodes[i].visible_first;
        } else {
            var skipped = postponed;
            while i >= 0 {
                if !skipped { tree.nodes[i].end = tree.order.len; }
                if i == root { i = -1; break; }
                if tree.nodes[i].visible_next >= 0 { break; }
                i = tree.nodes[i].parent;
                skipped = false;
            }
            if i >= 0 { i = tree.nodes[i].visible_next; }
        }
    }
}
fn layout_geometry(tree: Tree&, viewport: Rect) {
    for index in tree.order {
        tree.nodes[index].active = false;
        tree.nodes[index].begin = -1;
        tree.nodes[index].end = 0;
    }
    tree.order.clear();
    tree.scroll_slots.clear();
    tree.targets.clear();
    tree.tab_order.clear();
    if tree.nodes.len == 0 { return; }
    measure_content(tree.nodes, tree.tracks);
    tree.nodes[0].bounds = viewport;
    tree.nodes[0].mask = viewport;
    var custom_tabs = false;
    let scope = tree.current_scope();
    var pending: DeferredNode[>..<] = [];
    var seq = 0;
    tree.emit_subtree(0, viewport, scope, pending, seq, custom_tabs);
    while pending.len > 0 {
        var best = 0;
        for k in 1..pending.len {
            if deferred_before(pending[k], pending[best]) { best = k; }
        }
        let next = pending[best];
        let last = pending.pop();
        if best < pending.len { pending[best] = last; }
        tree.emit_subtree(next.index, viewport, scope, pending, seq, custom_tabs);
    }
    if custom_tabs { tree.rank_tabs(); }
}

// Bubble wheel movement from the innermost viewport to its ancestors.
fn scroll_at(tree: Tree&, x: f32, y: f32, delta: f32) -> bool {
    tree.pan_at(x, y, delta, delta)
}
// Touch deltas are independent along the two axes. A horizontal carousel
// should let a vertical pan reach its enclosing scrolling column.
fn pan_at(tree: Tree&, x: f32, y: f32, dx: f32, dy: f32) -> bool {
    var index = tree.order.len;
    while index > 0 {
        index--;
        var i = tree.order[index];
        let n = tree.nodes[i];
        if !n.active || !inside(intersection(n.bounds, n.mask), x, y) { continue; }
        if !n.interactive && !n.style.scroll { continue; }
        while i >= 0 {
            let p = tree.nodes[i];
            if !p.active { break; }
            let delta = if scrolls_x(p.style) { dx } else { dy };
            let offset = min(p.limit, max(0.0, p.offset + physical(p.style, delta)));
            if offset != p.offset {
                tree.set_offset(i, offset);
                return true;
            }
            i = p.parent;
        }
        return false;
    }
    false
}

// Scroll each enclosing viewport just enough to show the focused element.
fn reveal(tree: Tree&, id: i64) {
    let found = tree.ids.get(id);
    guard found else { return; }
    let index: i64 = found;
    var parent = tree.nodes[index].parent;
    while parent >= 0 {
        let p = tree.nodes[parent];
        if p.limit > 0 {
            let r = tree.nodes[index].bounds;
            let row = scrolls_x(p.style);
            let start = if row { r.x - p.bounds.x - p.style.edge_start(true) } else { r.y - p.bounds.y - p.style.edge_start(false) };
            let end = start + (if row { r.w - p.bounds.w + 2 * p.style.inset_x } else { r.h - p.bounds.h + 2 * p.style.inset_y });
            let delta = if start < 0 { start } else { max(0.0, end) };
            if delta != 0 {
                tree.set_offset(parent, p.offset + physical(p.style, delta));
            }
        }
        parent = p.parent;
    }
}

// Prefer below the anchor. Flip if more space is available above and
// clamp the surface into the host viewport, including nonzero origins.
fn anchored(host: Rect, anchor: Rect, width: f32, height: f32, gap: f32) -> Rect {
    let w = min(host.w, max(0.0, width));
    let h = min(host.h, max(0.0, height));
    let below = anchor.y + anchor.h + gap;
    let above = anchor.y - gap - h;
    let use_above = below + h > host.y + host.h && anchor.y - host.y > host.y + host.h - anchor.y - anchor.h;
    let y = if use_above { above } else { below };
    Rect { clamp(anchor.x, host.x, host.x + host.w - w), clamp(y, host.y, host.y + host.h - h), w, h }
}

// Build off to the side. Invalid trees leave the current tree and input
// untouched. Never reuse frame-local indices from the old allocation order.
fn rebuild<F>(tree: Tree&, state: State&, viewport: Rect) -> bool {
    var draft = Tree { .. };
    if !F(draft) || draft.nodes.len == 0 { return false; }
    for i in draft.nodes.len {
        if !draft.nodes[i].style.scroll { continue; }
        let old = tree.ids.get(draft.nodes[i].id);
        if old && tree.nodes[old].style.scroll { draft.nodes[i].offset = tree.nodes[old].offset; }
    }
    var restore = state.focus;
    for scope in tree.scopes {
        let id = tree.nodes[scope.index].id;
        let next = draft.ids.get(id);
        if !next || draft.nodes[next].hidden {
            restore = scope.restore;
            break;
        }
        let parent = draft.nodes[next].parent;
        if parent < 0 { return false; }
        let stack = match draft.nodes[parent].style.flow { Stack => true, _ => false };
        if !stack { return false; }
        let ancestor = draft.current_scope();
        var path = parent;
        while path >= 0 && path != ancestor && !draft.nodes[path].hidden {
            path = draft.nodes[path].parent;
        }
        if path != ancestor { return false; }
        draft.scopes.push(Scope { next, scope.restore });
    }
    tree.commit_scroll(draft);
    tree.order.clear();
    tree.nodes.clear();
    tree.listeners.clear();
    tree.listeners.append(draft.listeners);
    tree.outside.clear();
    tree.outside.append(draft.outside);
    tree.action_listeners.clear();
    tree.action_listeners.append(draft.action_listeners);
    tree.context_bytes.clear();
    tree.context_bytes.append(draft.context_bytes);
    tree.scopes.clear();
    tree.ids.clear();
    tree.pinned = draft.pinned;
    tree.window_cursor = draft.window_cursor;
    tree.rules.clear();
    tree.rules.append(draft.rules);
    tree.clusters.clear();
    tree.clusters.append(draft.clusters);
    tree.tracks.clear();
    tree.tracks.append(draft.tracks);
    tree.nodes.append(draft.nodes);
    tree.scopes.append(draft.scopes);
    for i in tree.nodes.len { let added = tree.ids.insert(tree.nodes[i].id, i); }
    tree.layout(viewport);
    state.focus = 0;
    state.hover = 0;
    var capture = 0;
    for t in tree.targets {
        if t.id == restore && t.focusable { state.focus = restore; }
        if t.id == state.capture && t.enabled { capture = t.id; }
    }
    state.capture = capture;
    true
}

// The anchor must be in an earlier branch of the same stack, so its
// geometry is final by the time layout reaches the floating child.
fn pin_to(tree: Tree&, panel: i64, anchor: i64, width: f32, height: f32, gap: f32) -> bool {
    if panel <= 0 || anchor <= 0 || max(panel, anchor) >= tree.nodes.len || width <= 0 || height <= 0 ||
        gap < 0 || !is_finite(width) || !is_finite(height) || !is_finite(gap) { return false; }
    let parent = tree.nodes[panel].parent;
    let stack = match tree.nodes[parent].style.flow { Stack => true, _ => false };
    if !stack { return false; }
    var branch = anchor;
    while branch >= 0 && tree.nodes[branch].parent != parent { branch = tree.nodes[branch].parent; }
    if branch < 0 || branch >= panel { return false; }
    tree.nodes[panel].pin = Pin { anchor, width, height, gap };
    tree.pinned = true;
    true
}

// Free space excludes the sizes already assigned to the items and their margins.
// In reverse order the last logical item lies after all count - 1 inner gaps.
fn visual_lead(free: f32, lead: f32, between: f32, count: i64, reverse: bool) -> f32 {
    if reverse { free - lead - between * (count - 1) } else { lead }
}

// The first column in visual order supplies its topmost item's baseline.
// Distribute just that column, including flex factors and auto margins.
fn column_baseline(nodes: Node[:], n: Node, space: f32) -> f32 {
    let s = n.style;
    let gap = s.axis_gap(false, space);
    var first = n.first;
    while first >= 0 {
        let stop, count, line, group = wrap_line(nodes, s, first, false, space, gap);
        if s.wrap && s.wrap_reverse && stop >= 0 { first = stop; continue; }
        let used = distribute(nodes, first, stop, false, space, gap);
        var item = first;
        var last = first;
        var autos = 0;
        while item != stop {
            autos += nodes[item].style.margin.auto_count(false);
            last = item;
            item = nodes[item].next;
        }
        let lead, between, share = main_spacing(s, space - used, count, autos);
        let child = nodes[if s.reverse { last } else { first }];
        let start = visual_lead(space - used - share * autos, lead, between, count, s.reverse);
        let margin = if child.style.margin.auto_start(false) { share } else { child.edges.top };
        return s.edge_start(false) + start + margin + baseline_at(child, child.extent);
    }
    0
}

fn needs_row_fit(parent: Style, n: Node) -> bool {
    if n.first_rule >= 0 || (n.count == 0 && n.paragraph.height == 0) { return false; }
    if n.width_dependent && !n.style.specified_cross() && n.style.cross_fraction == 0 { return true; }
    // Even when the height is definite, the first baseline depends on line packing.
    match n.style.flow { Stack => false, _ => n.style.baseline < 0 && participates(parent, n) }
}

// Resolve width-dependent heights before the outer column distributes space.
// The forward walk feeds content widths down. The reverse walk folds adjusted
// heights back through auto-sized descendants without using the call stack.
fn fit_children(nodes: Node[:], root: i64, breadth: f32, tracks: const Track[:], clusters: const ClusterMetric[:], include_root: bool = false) {
    var work: i64[>..<] = [root];
    nodes[root].measured_width = breadth;
    var index = 0;
    while index < work.len {
        let parent = nodes[work[index]];
        index++;
        let stack = match parent.style.flow { Stack => true, _ => false };
        let column = match parent.style.flow { Column => !parent.style.wrap, _ => false };
        let current = work[index - 1];
        resolve_margins(nodes, current, parent.measured_width);
        match parent.style.flow {
            Row => {
                var item = parent.first;
                while item >= 0 && !needs_row_fit(parent.style, nodes[item]) { item = nodes[item].next; }
                if item < 0 { continue; }
                let gap = parent.style.axis_gap(true, parent.measured_width);
                var first = parent.first;
                while first >= 0 {
                    let stop, count, line, group = wrap_line(nodes, parent.style, first, true, parent.measured_width, gap);
                    let used = distribute(nodes, first, stop, true, parent.measured_width, gap);
                    item = first;
                    while item != stop {
                        let n = nodes[item];
                        if needs_row_fit(parent.style, n) {
                            nodes[item].measured_width = max(0.0, n.extent - 2 * n.style.inset_x);
                            work.push(item);
                        }
                        item = n.next;
                    }
                    first = stop;
                }
            },
            Grid g => {
                let explicit = fit_columns(parent.style, g.columns, parent.measured_width);
                let rows, cols = place_grid(nodes, current, explicit);
                var lines = TrackLines { .. };
                grid_widths(nodes, current, explicit, cols, parent.measured_width, tracks, lines);
                var item = parent.first;
                while item >= 0 {
                    let n = nodes[item];
                    if n.width_dependent && n.first_rule < 0 && !n.style.specified_main() {
                        nodes[item].measured_width = max(0.0, n.bounds.w - 2 * n.style.inset_x);
                        work.push(item);
                    }
                    item = n.next;
                }
            },
            _ => {},
        }
        if !stack && !column { continue; }
        var child = parent.first;
        while child >= 0 {
            let n = nodes[child];
            if n.width_dependent && n.first_rule < 0 && (stack || (!n.style.specified_main() && n.style.fraction == 0)) {
                let align = item_alignment(parent.style, n.style);
                let width = if stack { parent.measured_width - n.edges.sum_axis(true) } else { item_breadth(n, false, align, parent.measured_width, parent.measured_width) };
                nodes[child].measured_width = max(0.0, width - 2 * n.style.inset_x);
                work.push(child);
            }
            child = n.next;
        }
    }
    let stop_at = if include_root { 0 } else { 1 };
    while index > stop_at {
        index--;
        let i = work[index];
        let n = nodes[i];
        let s = n.style;
        let width = n.measured_width;
        if n.paragraph.height > 0 {
            nodes[i].intrinsic.height = n.paragraph.wrapped_height(clusters, width) + 2 * s.inset_y;
            continue;
        }
        let in_row = n.parent >= 0 && (match nodes[n.parent].style.flow { Row => true, _ => false });
        let fixed = if in_row && s.specified_cross() { max(0.0, ratio_cross_limit(s, true, s.cross) - 2 * s.inset_y) } else { -1.0 };
        let export_baseline = in_row && n.count > 0 && s.baseline < 0 && participates(nodes[n.parent].style, n);
        var height: f32 = 0;
        match s.flow {
            Grid g => {
                if n.count > 0 || n.rows.count > 0 {
                    let cols = fit_columns(s, g.columns, width);
                    let rows, placed_columns = place_grid(nodes, i, cols);
                    var lines = TrackLines { .. };
                    height = grid_height(nodes, i, rows, g.row_height, tracks, fixed, lines);
                    if export_baseline {
                        nodes[i].baseline_resolved = true;
                        nodes[i].measured_baseline = grid_baseline(nodes, n, lines, g.row_height, s.axis_gap(false, fixed));
                    }
                }
            },
            Row => {
                let h, baseline = row_metrics(nodes, n, width, fixed);
                height = h;
                if n.count > 0 && s.baseline < 0 {
                    nodes[i].baseline_resolved = true;
                    nodes[i].measured_baseline = baseline;
                    if export_baseline && fixed < 0 {
                        let outer = cross_limit(s, max(h, n.content.height) + 2 * s.inset_y);
                        let inner = max(0.0, outer - 2 * s.inset_y);
                        if n.percent_children || inner != h {
                            let used, resolved = row_metrics(nodes, n, width, inner);
                            nodes[i].measured_baseline = resolved;
                        }
                    }
                }
            },
            _ => {
                let stack = match s.flow { Stack => true, _ => false };
                var child = n.first;
                while child >= 0 {
                    let item = nodes[child];
                    let preferred = if item.style.specified_main() { item.style.basis } else { item.intrinsic.height };
                    let extent = constrained(item.style, preferred) + item.edges.sum_axis(false);
                    if stack { height = max(height, extent); } else { height += extent; }
                    child = item.next;
                }
                if !stack && n.count > 1 { height += s.axis_gap(false, -1) * (n.count - 1); }
                if !stack && export_baseline {
                    let space = if fixed >= 0 { fixed } else { height };
                    let baseline = column_baseline(nodes, n, space);
                    nodes[i].baseline_resolved = true;
                    nodes[i].measured_baseline = baseline;
                }
            },
        }
        nodes[i].intrinsic.height = if s.aspect_ratio > 0 {
            let outer = if s.cross_fraction > 0 && n.parent >= 0 && (match nodes[n.parent].style.flow { Column => true, _ => false }) {
                nodes[n.parent].measured_width * s.cross_fraction
            } else { width + 2 * s.inset_x };
            ratio_extent(outer, s.aspect_ratio, false)
        } else { max(n.content.height, height) + 2 * s.inset_y };
    }
}

fn row_metrics(nodes: const Node[:], n: Node, width: f32, fixed: f32, min_content: bool = false) -> f32, f32 {
    let s = n.style;
    var height: f32 = 0;
    let gap = s.axis_gap(true, width);
    let cross_gap = s.axis_gap(false, fixed);
    var first = n.first;
    var lines = 0;
    var visual = first;
    var natural: f32 = 0;
    var baseline_group = BaselineGroup { .. };
    while first >= 0 {
        let stop, count, line, group = wrap_line(nodes, s, first, true, width, gap, min_content, fixed);
        if lines == 0 || s.wrap_reverse {
            visual = first;
            natural = line;
            baseline_group = group;
        }
        lines++;
        height += line;
        if stop >= 0 { height += cross_gap; }
        first = stop;
    }
    if lines > 0 && s.baseline < 0 {
        let breadth = if fixed >= 0 { fixed } else { height };
        var offset: f32 = 0;
        var size = breadth;
        if s.wrap {
            let extra = breadth - height;
            let lead, between, stretch = line_spacing(s, extra, lines);
            size = natural + stretch;
            // The visual first line is the last logical line in wrap-reverse.
            offset = visual_lead(extra - stretch * lines, lead, between, lines, s.wrap_reverse);
        }
        // Overflow can move a real baseline above the border box.
        return height, offset + row_baseline(nodes, s, visual, size, baseline_group, fixed);
    }
    return height, s.baseline;
}

fn wrap_line(nodes: const Node[:], parent: Style, first: i64, row: bool, space: f32, gap: f32, min_content: bool = false, container: f32 = -1) -> i64, i64, f32, BaselineGroup {
    var group = BaselineGroup { .. };
    var stop = first;
    var count = 0;
    var line:   f32 = 0;
    var extent: f32 = 0;
    while stop >= 0 {
        let n = nodes[stop];
        let length = constrained(n.style, max(base_size(n, row, space), n.style.inset_span(row))) + n.edges.sum_axis(row);
        if parent.wrap && count > 0 && (min_content || extent + gap + length > space) { break; }
        if count > 0 { extent += gap; }
        extent += length;
        // Percentages use the whole container, even when a line is stretched.
        let cross = cross_size(n, row, container);
        line = max(line, cross + n.edges.sum_axis(!row));
        if row && participates(parent, n) { group.include_baseline(n, cross); }
        stop = n.next;
        count++;
    }
    return stop, count, max(line, group.ascent + group.descent), group;
}
