namespace kgpui;
import math;
import std;

// Fixed tracks have no weight and no content sizing. An upper bound of
// zero leaves a content or fractional track unbounded.
enum ContentSizing { Auto, MinContent, MaxContent }
struct Track { minimum: f32, maximum: f32, weight: f32, content: bool, sizing: ContentSizing = ContentSizing.Auto, percentage: bool }
struct Template { start: i64, count: i64, relative: bool }
fn fixed_track(px: f32) -> Track { Track { minimum: px, maximum: px, .. } }
fn percent_track(ratio: f32) -> Track { Track { minimum: ratio, maximum: ratio, percentage: true, .. } }
// A cyclic percentage contributes as auto during intrinsic measurement.
// Resolve against the whole content box before subtracting gaps or sizing fr.
fn resolve_tracks(input: const Track[:], available: f32, output: Track[>..<]&) {
    for t in input {
        if !t.percentage { output.push(t); }
        else if available < 0 { output.push(auto_track()); }
        else { output.push(fixed_track(available * t.minimum)); }
    }
}
fn auto_track(minimum: f32 = 0, maximum: f32 = 0) -> Track { Track { minimum: minimum, maximum: maximum, content: true, .. } }
fn min_content_track() -> Track { Track { content: true, sizing: ContentSizing.MinContent, .. } }
fn max_content_track() -> Track { Track { content: true, sizing: ContentSizing.MaxContent, .. } }
fn fr(weight: f32, minimum: f32 = 0, maximum: f32 = 0) -> Track { Track { minimum: minimum, maximum: maximum, weight: weight, .. } }
fn set_tracks(tree: Tree&, index: i64, columns: bool, specs: const Track[:], implicit: bool = false) -> bool {
    if index < 0 || index >= tree.nodes.len || specs.len > 65536 { return false; }
    let count = match tree.nodes[index].style.flow { Grid g => g.columns, _ => 0 };
    if count == 0 || (!implicit && columns && specs.len != 0 && specs.len != count) { return false; }
    var relative = false;
    for s in specs {
        if s.percentage {
            if s.content || s.weight != 0 || s.minimum != s.maximum { return false; }
            relative = true;
        }
        if !is_finite(s.minimum) || !is_finite(s.maximum) || !is_finite(s.weight) ||
           s.minimum < 0 || s.maximum < 0 || s.weight < 0 || (s.maximum > 0 && s.minimum > s.maximum) ||
           (s.content && s.weight > 0) || (!s.content && s.sizing != ContentSizing.Auto) { return false; }
    }
    let n = tree.nodes[index];
    let old = if implicit { if columns { n.auto_columns } else { n.auto_rows } }
              else if columns { n.columns } else { n.rows };
    var slot = Template { tree.tracks.len, specs.len, relative };
    if old.count >= specs.len {
        slot.start = old.start;
        for i in specs.len { tree.tracks[old.start + i] = specs[i]; }
    } else { tree.tracks.append(specs); }
    if implicit {
        if columns { tree.nodes[index].auto_columns = slot; } else { tree.nodes[index].auto_rows = slot; }
    } else if columns { tree.nodes[index].columns = slot; } else { tree.nodes[index].rows = slot; }
    true
}
fn grid_columns(tree: Tree&, index: i64, specs: const Track[:]) -> bool { tree.set_tracks(index, true, specs) }
fn grid_rows(tree: Tree&, index: i64, specs: const Track[:]) -> bool { tree.set_tracks(index, false, specs) }
fn grid_auto_columns(tree: Tree&, index: i64, specs: const Track[:]) -> bool { tree.set_tracks(index, true, specs, true) }
fn grid_auto_rows(tree: Tree&, index: i64, specs: const Track[:]) -> bool { tree.set_tracks(index, false, specs, true) }
fn limit_track(track: Track, size: f32) -> f32 {
    if track.maximum > 0 { min(size, track.maximum) } else { size }
}
// Grow auto tracks after accounting for fixed siblings and internal gaps.
// Redistribute any excess from tracks that reach their upper bound.
fn can_grow(track: Track, size: f32, spanning: bool, beyond_min: bool) -> bool {
    if !track.content || (track.maximum > 0 && size >= track.maximum) { return false; }
    if !spanning { return track.sizing == ContentSizing.Auto; }
    !beyond_min || track.sizing != ContentSizing.MinContent
}
fn grow_content(specs: const Track[:], sizes: f32[:], space: f32, original: const f32[:], beyond_min: bool = false) {
    var remaining = space;
    for size in sizes { remaining -= size; }
    // A track with a resolved single-item contribution has reached its
    // intrinsic growth limit. Fill unconstrained tracks before exceeding it.
    let spanning = original.len > 0;
    for phase in (if spanning { 2 } else { 1 }) {
        let prefer_empty = spanning && phase == 0;
        for pass in specs.len {
            if remaining <= 0.0001 { return; }
            var count = 0;
            for i in specs.len {
                let s = specs[i];
                if can_grow(s, sizes[i], spanning, beyond_min) && (!prefer_empty || original[i] == s.minimum) { count++; }
            }
            if count == 0 { break; }
            let step = remaining / count;
            var capped = false;
            for i in specs.len {
                let s = specs[i];
                if !can_grow(s, sizes[i], spanning, beyond_min) || (prefer_empty && original[i] != s.minimum) { continue; }
                let before = sizes[i];
                sizes[i] = limit_track(s, before + step);
                remaining -= sizes[i] - before;
                if sizes[i] < before + step { capped = true; }
            }
            if !capped { return; }
        }
    }
}
// Equal-span items see the same track sizes. Commit the maximum requested
// size per affected track only when the whole group has been measured.
struct TrackContribution { span: i64, start: i64, end: i64, space: f32, extra: f32 }
fn grow_spans(specs: const Track[:], sizes: f32[:], items: TrackContribution[:]) {
    if items.len == 0 { return; }
    sort(items) { a, b => a.span < b.span };
    var planned: f32[>..<] = [];
    planned.append(sizes);
    var scratch: f32[>..<] = [];
    var start = 0;
    for i in items.len {
        let item = items[i];
        scratch.clear();
        scratch.append(sizes[item.start..item.end]);
        grow_content(specs[item.start..item.end], scratch, item.space, sizes[item.start..item.end]);
        if item.extra > 0 {
            grow_content(specs[item.start..item.end], scratch, item.space + item.extra, sizes[item.start..item.end], true);
        }
        for j in item.start..item.end { planned[j] = max(planned[j], scratch[j - item.start]); }
        if i + 1 == items.len || items[i + 1].span != item.span {
            for j in start..i + 1 {
                for k in items[j].start..items[j].end { sizes[k] = planned[k]; }
            }
            start = i + 1;
        }
    }
}
// Share finite space evenly between minimum and maximum contributions.
// Saturate short ranges first, then redistribute their unused share.
fn fit_intrinsic(floors: const f32[:], sizes: f32[:], space: f32) {
    var free:     f64 = space;
    var capacity: f64 = 0;
    var active = 0;
    var shortest: f32 = 0;
    for i in sizes.len {
        free -= floors[i];
        sizes[i] = max(sizes[i], floors[i]);
        let room = sizes[i] - floors[i];
        if room > 0 {
            if active == 0 || room < shortest { shortest = room; }
            active++;
            capacity += room;
        }
    }
    if active == 0 || free >= capacity { return; }
    if free <= 0 {
        for i in sizes.len { sizes[i] = floors[i]; }
        return;
    }
    var share = free / active;
    if share > shortest {
        var ranges: f32[>..<] = [];
        for i in sizes.len {
            let room = sizes[i] - floors[i];
            if room > 0 { ranges.push(room); }
        }
        sort(ranges) { a, b => a < b };
        share = intrinsic_share(ranges, free);
    }
    for i in sizes.len { sizes[i] = min(sizes[i], floors[i] + (share as f32)); }
}

// Ranges are sorted, positive and together exceed the remaining space.
fn intrinsic_share(ranges: const f32[:], available: f64) -> f64 {
    var free = available;
    for i in ranges.len {
        let share = free / (ranges.len - i);
        if share <= ranges[i] { return share; }
        free -= ranges[i];
    }
    free
}

// A total below one consumes only that fraction of the free space.
fn fr_unit(space: f64, weight: f64) -> f64 {
    if space <= 0 || weight <= 0 { return 0; }
    if weight <= 1 { return space; }
    space / weight
}
// Freeze violated bounds in the direction of the net size adjustment.
fn flex_tracks(specs: const Track[:], sizes: f32[:], available: f32) {
    var flexible:  bool[>..<] = [];
    var remaining: f64        = available;
    for i in specs.len {
        flexible.push(specs[i].weight > 0);
        if !flexible[i] { remaining -= sizes[i]; }
    }
    for pass in specs.len {
        var weight: f64 = 0;
        for i in specs.len { if flexible[i] { weight += specs[i].weight; } }
        if weight <= 0 { return; }
        // A partial fr sum leaves unused space. Reapply this rule when a
        // minimum or cap freezes a track and removes it from the next pass.
        let unit = fr_unit(remaining, weight);
        var total: f64 = 0;
        for i in specs.len {
            if !flexible[i] { continue; }
            let s = specs[i];
            sizes[i] = limit_track(s, max(s.minimum, (unit * s.weight) as f32));
            total += sizes[i];
        }
        let target = unit * weight;
        let freeze_min = total > target;
        let freeze_max = total < target;
        var changed = false;
        for i in specs.len {
            if !flexible[i] { continue; }
            let ideal = unit * specs[i].weight;
            if (freeze_min && specs[i].minimum > ideal) || (freeze_max && specs[i].maximum > 0 && specs[i].maximum < ideal) {
                flexible[i] = false;
                remaining -= sizes[i];
                changed = true;
            }
        }
        if !changed { return; }
    }
}
// Boundaries of explicit tracks and one cycle of fixed implicit tracks.
// Negative indices count backwards from the explicit grid's first edge.
root struct TrackLines { min_content: f32, values: f32[>..<], cycle: f32[>..<], before: i64, lead: f32, between: f32 }
fn cycle_distance(cycle: const f32[:], index: i64) -> f32 {
    let period = cycle.len - 1;
    let rem = index % period;
    let offset = if rem < 0 { rem + period } else { rem };
    (index - offset) / period * cycle[period] + cycle[offset]
}
// Keep alignment outside the prefix sums so implicit periodic tracks remain
// constant-space. A span includes extra spacing between its tracks only.
fn align_tracks(lines: TrackLines&, alignment: Justify, available: f32, used: f32, count: i64) {
    let lead, between = spacing(alignment, if available < 0 { 0.0 } else { available - used }, count, false);
    lines.lead = lead;
    lines.between = between;
}
fn line_at(lines: TrackLines&, index: i64, step: f32) -> f32 {
    let raw = lines.track_distance(index, step);
    raw + lines.lead + index * lines.between
}
fn track_distance(lines: TrackLines&, index: i64, step: f32) -> f32 {
    if lines.cycle.len == 0 {
        if lines.values.len == 0 { return index * step; }
        return lines.values[index];
    }
    let at = index - lines.before;
    let base = -cycle_distance(lines.cycle, -lines.before);
    if at < 0 { return base + cycle_distance(lines.cycle, at); }
    let last = lines.values.len - 1;
    if at <= last { return base + lines.values[at]; }
    base + lines.values[last] + cycle_distance(lines.cycle, at - last)
}
fn track_axis(nodes: const Node[:], parent: i64, tracks: const Track[:], columns: bool, explicit: i64,
              before: i64, count: i64, available: f32, fallback: Track, lines: TrackLines&) -> f32 {
    let p = nodes[parent];
    let gap = p.style.axis_gap(columns, available);
    let template = if columns { p.columns } else { p.rows };
    let repeat = if columns { p.auto_columns } else { p.auto_rows };
    let cycle = tracks[repeat.start..repeat.start + repeat.count];
    var resolved: Track[>..<] = [];
    if repeat.relative && count > explicit { resolve_tracks(cycle, available, resolved); }
    let pattern = if resolved.len > 0 { resolved[0..resolved.len] } else { cycle };
    lines.cycle.clear();
    lines.before = 0;
    var expanded: Track[>..<] = [];
    var fixed = !fallback.content;
    if pattern.len > 0 {
        fixed = true;
        for t in pattern { if t.content || t.weight > 0 { fixed = false; break; } }
    }
    if count > explicit && fixed {
        lines.before = before;
        lines.cycle.push(0);
        if pattern.len == 0 { lines.cycle.push(fallback.minimum + gap); }
        else {
            var sum: f32 = 0;
            for t in pattern { sum += t.minimum + gap; lines.cycle.push(sum); }
        }
    } else if before > 0 {
        for i in before {
            expanded.push(if pattern.len > 0 { pattern[pattern.len - 1 - (before - i - 1) % pattern.len] } else { fallback });
        }
    }
    if !template.relative && (count == explicit || fixed) {
        if template.count >= explicit {
            return grid_lines(nodes, parent, tracks[template.start..template.start + explicit], columns, available, count, explicit, lines);
        }
    }
    if template.count >= explicit {
        let input = tracks[template.start..template.start + explicit];
        if template.relative { resolve_tracks(input, available, expanded); }
        else { expanded.append(input); }
    }
    else { expanded.resize(expanded.len + explicit, fr(1)); }
    if !fixed {
        for i in count - explicit - before { expanded.push(if pattern.len > 0 { pattern[i % pattern.len] } else { fallback }); }
    }
    grid_lines(nodes, parent, expanded, columns, available, count, explicit, lines)
}
fn grid_lines(nodes: const Node[:], parent: i64, specs: const Track[:], columns: bool,
              available: f32, count: i64, explicit: i64, lines: TrackLines&) -> f32 {
    let p = nodes[parent];
    let gap = p.style.axis_gap(columns, available);
    var sizes: f32[>..<] = [];
    var capped = false;
    var content_sized = false;
    var flexible = false;
    var unit: f64 = 0;
    for s in specs {
        sizes.push(s.minimum);
        if s.content { content_sized = true; }
        if s.weight > 0 {
            flexible = true;
            if s.maximum > 0 { capped = true; }
            if available < 0 { unit = max(unit, fr_unit(s.minimum, s.weight)); }
        }
    }
    let intrinsic = available < 0 && flexible;
    // Resolve content-sized tracks before asking how large a shared fr must
    // be to accommodate each item, including spans across fixed tracks.
    var spans: TrackContribution[>..<] = [];
    let bounded = columns && content_sized && p.intrinsic_range;
    var floors: f32[>..<] = [];
    let phases = if bounded && available != 0 { 2 } else if content_sized { 1 } else { 0 };
    let passes = phases + (if intrinsic { 1 } else { 0 });
    for phase in passes {
        let min_pass = bounded && phase == 0;
        if bounded && phase == 1 {
            floors.append(sizes);
            for i in specs.len { sizes[i] = specs[i].minimum; }
            spans.clear();
        }
        var child = p.first;
        while child >= 0 {
            let n = nodes[child];
            child = n.next;
            let start = (if columns { n.grid_col } else { n.grid_row }) - lines.before;
            let span = if columns { grid_span(p, n.style.col_span, explicit) } else { n.style.row_span };

            let a = max(0, start);
            let b = min(start + span, specs.len);
            if a >= b { continue; }
            var has_min = false;
            var has_max = false;
            var has_auto = false;
            if phase < phases {
                var crosses_fr = false;
                for i in a..b {
                    if specs[i].weight > 0 { crosses_fr = true; break; }
                    if specs[i].content {
                        match specs[i].sizing {
                            MinContent => { has_min = true; },
                            MaxContent => { has_max = true; },
                            Auto => { has_auto = true; },
                        }
                    }
                }
                if crosses_fr || !(has_min || has_max || has_auto) { continue; }
            }
            // A mixed span first fills the minimum on all eligible tracks.
            // Only the others can absorb space beyond a min-content track.
            let use_minimum = columns && (has_min || (min_pass && !has_max));
            let extent = if use_minimum { min_cross_width(n) } else if columns { cross_size(n, false) }
                else { n.baseline_shift + grid_intrinsic_height(n) };
            let content = n.edges.sum_axis(columns) + extent;
            var left = content - (b - a - 1) * gap;
            if lines.cycle.len > 0 {
                if start < 0 { left += cycle_distance(lines.cycle, start); }
                if start + span > b { left -= cycle_distance(lines.cycle, start + span - b); }
            }
            if phase < phases {
                if span == 1 {
                    if specs[a].content { sizes[a] = limit_track(specs[a], max(sizes[a], left)); }
                } else {
                    let extra = if use_minimum && has_min && (has_max || (has_auto && !min_pass)) { cross_size(n, false) - extent } else { 0.0 };
                    spans.push(TrackContribution { span, a, b, left, extra });
                }
            } else {
                // The initial unit already satisfies every fractional minimum.
                // Smaller candidates cannot raise that lower bound.
                var need: f64 = left;
                var sum:  f64 = 0;
                for i in a..b {
                    if specs[i].weight > 0 { sum += specs[i].weight; }
                    else { need -= sizes[i]; }
                }
                var candidate = fr_unit(need, sum);
                if candidate > 0 && capped && sum > 1 {
                    // Only a still uncapped sibling can absorb a shortfall.
                    for pass in b - a {
                        var free = need;
                        var weight = sum;
                        for i in a..b {
                            let s = specs[i];
                            if s.maximum > 0 && s.weight * candidate > s.maximum {
                                free -= s.maximum;
                                weight -= s.weight;
                            }
                        }
                        let next = fr_unit(free, weight);
                        if next <= candidate { break; }
                        candidate = next;
                    }
                }
                unit = max(unit, candidate);
            }
        }
        if phase < phases { grow_spans(specs, sizes, spans); }
    }
    var space = available - (specs.len - 1) * gap;
    if lines.cycle.len > 0 {
        space += cycle_distance(lines.cycle, -lines.before) - cycle_distance(lines.cycle, count - lines.before - specs.len);
    }
    if columns && available < 0 {
        // Capture the intrinsic minimum before fr expansion. The gap and
        // periodic implicit tracks were already deducted from space.
        var minimum = available - space;
        for i in sizes.len { minimum += if floors.len > 0 { floors[i] } else { sizes[i] }; }
        lines.min_content = max(0.0, minimum);
    } else if floors.len > 0 { fit_intrinsic(floors, sizes, space); }
    if intrinsic {
        for i in specs.len {
            let s = specs[i];
            if s.weight > 0 { sizes[i] = limit_track(s, max(s.minimum, (s.weight * unit) as f32)); }
        }
    } else if flexible { flex_tracks(specs, sizes, space); }
    let alignment = if columns { p.style.justify } else { p.style.align_content };
    if available >= 0 && content_sized && alignment == Justify.Stretch {
        grow_content(specs, sizes, space, []);
    }
    lines.values.clear();
    lines.values.push(0);
    var cursor: f32 = 0;
    for size in sizes { cursor += size + gap; lines.values.push(cursor); }
    let used = max(0.0, lines.track_distance(count, 0) - gap);
    lines.align_tracks(alignment, available, used, count);
    used
}
