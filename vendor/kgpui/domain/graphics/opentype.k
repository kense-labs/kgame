namespace kgpui;
import math;

// Units are font design units. Clusters are half-open UTF-8 byte ranges.
struct PositionedGlyph {
    id: i64, start: i64, end: i64, advance: i64, dx: i64, dy: i64, attached: bool, form: i64, component: i64,
}
root struct GlyphRun { glyphs: PositionedGlyph[>..<], width: i64 }

// Every offset is relative to its containing table. Empty spans denote
// absent or truncated children and never alias the parent's header.
fn ot_child(s: const u8[:], p: i64) -> const u8[:] {
    if p < 0 || p + 2 > s.len { return s[..0]; }
    let a = tt16(s, p);
    if a == 0 || a >= s.len { return s[..0]; }
    s[a..]
}
fn ot_item(s: const u8[:], i: i64) -> const u8[:] {
    if s.len < 2 || i < 0 || i >= tt16(s, 0) { return s[..0]; }
    ot_child(s, 2 + 2 * i)
}
fn ot_find(s: const u8[:], tag: const u8[:]) -> const u8[:] {
    if s.len < 2 || 2 + tt16(s, 0) * 6 > s.len { return s[..0]; }
    for i in tt16(s, 0) {
        let p = 2 + 6 * i;
        if s[p..p + 4] == tag { return ot_child(s, p + 4); }
    }
    s[..0]
}
// Both Coverage and ClassDef use sorted ranges in format 2.
fn ot_index(s: const u8[:], id: i64, classes: bool = false) -> i64 {
    let missing = if classes { 0 } else { -1 };
    if s.len < 4 { return missing; }
    let kind = tt16(s, 0);
    let count = tt16(s, 2);
    if kind == 1 && classes {
        let i = id - count;
        if s.len < 6 || i < 0 || i >= tt16(s, 4) || 8 + 2 * i > s.len { return 0; }
        return tt16(s, 6 + 2 * i);
    }
    let stride = if kind == 1 { 2 } else { 6 };
    if (kind != 1 && kind != 2) || 4 + stride * count > s.len { return missing; }
    var lo = 0;
    var hi = count;
    while lo < hi {
        let i = (lo + hi) / 2;
        let p = 4 + i * stride;
        let first = tt16(s, p);
        if id < first { hi = i; }
        else if kind == 1 {
            if id == first { return i; }
            lo = i + 1;
        } else if id > tt16(s, p + 2) { lo = i + 1; }
        else { return tt16(s, p + 4) + (if classes { 0 } else { id - first }); }
    }
    missing
}

// Select default script features, deduplicate references and preserve LookupList order.
fn ot_plan(s: const u8[:], substitutions: bool, active: i64[:], script_tag: const u8[:] = "latn", stage: i64 = 0, coords: const f32[:] = []) -> bool {
    if s.len < 10 || tt16(s, 0) != 1 { return false; }
    let scripts = ot_child(s, 4);
    var script = ot_find(scripts, script_tag);
    if script.len == 0 { script = ot_find(scripts, "DFLT"); }
    if script.len == 0 { return true; }
    let lang = ot_child(script, 0);
    let features = ot_child(s, 6);
    let alternates = feature_alternates(s, coords);
    if lang.len == 0 { return true; }
    if lang.len < 6 || features.len < 2 || 6 + 2 * tt16(lang, 4) > lang.len { return false; }
    var budget = 65536;
    for i in 0..tt16(lang, 4) + 1 {
        let index = if i == 0 { tt16(lang, 2) } else { tt16(lang, 4 + i * 2) };
        if i == 0 && index == 65535 { continue; }
        let p = 2 + index * 6;
        if index >= tt16(features, 0) || p + 6 > features.len { return false; }
        let tag = features[p..p + 4];
        var mask = ALL_FORMS;
        if substitutions && (tag == "rvrn") != (stage == -1) { continue; }
        if script_tag == "arab" && substitutions && stage != -1 {
            if tag == "isol" { mask = FORM_ISOL; }
            else if tag == "fina" { mask = FORM_FINA; }
            else if tag == "init" { mask = FORM_INIT; }
            else if tag == "medi" { mask = FORM_MEDI; }
            let phase = if mask != ALL_FORMS { 1 } else if tag == "rlig" { 2 } else if tag == "ccmp" || tag == "locl" || i == 0 { 0 } else { 3 };
            if stage != phase { continue; }
        }
        if script_tag == "dev2" && stage != -1 {
            if substitutions {
                let phase = if i == 0 { 0 } else { dev_stage(tag) };
                if stage != phase { continue; }
                if tag == "half" { mask = DEV_HALF; }
                if tag == "rphf" { mask = DEV_REPH; }
            } else if i != 0 && tag != "kern" && tag != "mark" && tag != "mkmk" && tag != "dist" && tag != "abvm" && tag != "blwm" { continue; }
        } else if i != 0 && mask == ALL_FORMS && stage != -1 {
            if substitutions {
                if tag != "liga" && tag != "clig" && tag != "rlig" && tag != "calt" && tag != "ccmp" && !(script_tag == "arab" && (tag == "rclt" || tag == "locl")) { continue; }
            } else if tag != "kern" && tag != "mark" && tag != "mkmk" && tag != "curs" { continue; }
        }
        let feature = select_feature(features, index, alternates);
        if feature.len < 4 || 4 + 2 * tt16(feature, 2) > feature.len { return false; }
        budget -= tt16(feature, 2);
        if budget < 0 { return false; }
        for j in tt16(feature, 2) {
            let lookup = tt16(feature, 4 + j * 2);
            if lookup >= active.len { return false; }
            active[lookup] = active[lookup] | mask;
        }
    }
    true
}
fn ot_value_size(format: i64) -> i64 {
    var n = 0;
    for i in 8 { if (format & (1 << i)) != 0 { n += 2; } }
    n
}
fn ot_position(g: PositionedGlyph&, s: const u8[:], format: i64, parent: const u8[:], gdef: const u8[:], coords: const f32[:]) {
    var p = 0;
    for i in 8 {
        if (format & (1 << i)) == 0 { continue; }
        let raw = tt16(s, p);
        p += 2;
        if i == 3 || i == 7 { continue; }
        let amount = if i < 4 { tt_signed(raw, 65536) } else { floor(layout_delta(gdef, coords, parent, raw) + 0.5) as i64 };
        if i == 0 || i == 4 { g.dx += amount; }
        else if i == 1 || i == 5 { g.dy += amount; }
        else { g.advance += amount; }
    }
}
// Return the next cursor step, or zero to try the next subtable.
fn ot_pair(gdef: const u8[:], coords: const f32[:], s: const u8[:], glyphs: PositionedGlyph[:], a: i64, b: i64) -> i64 {
    if s.len < 10 { return 0; }
    let coverage = ot_index(ot_child(s, 2), glyphs[a].id);
    if coverage < 0 { return 0; }
    let v1 = tt16(s, 4);
    let v2 = tt16(s, 6);
    if v1 > 255 || v2 > 255 { return 0; }
    let first = ot_value_size(v1);
    let stride = first + ot_value_size(v2);
    var records = s;
    var p = 0;
    if tt16(s, 0) == 1 {
        if coverage >= tt16(s, 8) { return 0; }
        records = ot_child(s, 10 + 2 * coverage);
        if records.len < 2 { return 0; }
        let n = tt16(records, 0);
        if 2 + n * (stride + 2) > records.len { return 0; }
        var lo = 0;
        var hi = n;
        while lo < hi {
            let i = (lo + hi) / 2;
            if tt16(records, 2 + i * (stride + 2)) < glyphs[b].id { lo = i + 1; } else { hi = i; }
        }
        p = 2 + lo * (stride + 2);
        if lo == n || tt16(records, p) != glyphs[b].id { return 0; }
        p += 2;
    } else if tt16(s, 0) == 2 && s.len >= 16 {
        let left = ot_index(ot_child(s, 8), glyphs[a].id, true);
        let right = ot_index(ot_child(s, 10), glyphs[b].id, true);
        let columns = tt16(s, 14);
        if left >= tt16(s, 12) || right >= columns { return 0; }
        p = 16 + (left * columns + right) * stride;
    } else { return 0; }
    if p + stride > records.len { return 0; }
    glyphs[a].ot_position(records[p..], v1, records, gdef, coords);
    glyphs[b].ot_position(records[p + first..], v2, records, gdef, coords);
    if v2 != 0 { b - a + 1 } else { b - a }
}

// GSUB may match a base and a later mark across non-participating marks.
// Leave skipped marks in logical order for the subsequent GPOS pass.
struct LigatureFilter { flags: i64, classes: const u8[:], marks: const u8[:], attachment: const u8[:] }
fn skip_component(filter: LigatureFilter, id: i64) -> bool {
    if filter.flags == 0 { return false; }
    let kind = ot_index(filter.classes, id, true);
    if kind == 1 { return (filter.flags & 2) != 0; }
    if kind == 2 { return (filter.flags & 4) != 0; }
    if kind != 3 { return false; }
    if (filter.flags & 8) != 0 { return true; }
    if (filter.flags & 16) != 0 { return ot_index(filter.marks, id) < 0; }
    filter.flags >= 256 && ot_index(filter.attachment, id, true) != filter.flags / 256
}
fn lookup_ignores(gdef: const u8[:], lookup: const u8[:], id: i64) -> bool {
    let flags = tt16(lookup, 2);
    var filter = LigatureFilter { flags, ot_child(gdef, 4), gdef[..0], ot_child(gdef, 10) };
    if flags > 1 {
        if (flags & 224) != 0 { return true; }
        if (flags & 16) != 0 {
            let offset = 6 + 2 * tt16(lookup, 4);
            if offset + 2 > lookup.len { return true; }
            filter.marks = mark_filter(gdef, tt16(lookup, offset));
            if filter.marks.len == 0 { return true; }
        } else if flags >= 256 && filter.attachment.len == 0 { return true; }
        return filter.skip_component(id);
    }
    false
}
fn ot_ligature(s: const u8[:], gdef: const u8[:], lookup: const u8[:], run: GlyphRun&, at: i64, coverage: i64, count: i64, budget: i64&) -> bool {
    if s.len < 6 || tt16(s, 0) != 1 || coverage >= tt16(s, 4) { return false; }
    let group = ot_child(s, 6 + 2 * coverage);
    if group.len < 2 { return false; }
    for i in tt16(group, 0) {
        budget--;
        if budget < 0 { return false; }
        let lig = ot_item(group, i);
        if lig.len < 4 { continue; }
        let id = tt16(lig, 0);
        let n = tt16(lig, 2);
        if id >= count || n < 2 || n > run.glyphs.len - at || 2 + 2 * n > lig.len { continue; }
        var pos = at + 1;
        var matched = 1;
        while matched < n && pos < run.glyphs.len {
            budget--;
            if budget < 0 { return false; }
            let component = run.glyphs[pos].id;
            if !lookup_ignores(gdef, lookup, component) {
                if tt16(lig, 2 + 2 * matched) != component { break; }
                matched++;
            }
            pos++;
        }
        if matched != n { continue; }
        run.glyphs[at].id = id;
        run.glyphs[at].end = run.glyphs[pos - 1].end;
        var write = at + 1;
        if pos > at + n {
            var component = 1;
            for j in at + 1..pos {
                if lookup_ignores(gdef, lookup, run.glyphs[j].id) {
                    run.glyphs[write] = run.glyphs[j];
                    run.glyphs[write].start = run.glyphs[at].start;
                    run.glyphs[write].end = run.glyphs[at].end;
                    run.glyphs[write].component = component;
                    write++;
                } else { component++; }
            }
        }
        for j in pos..run.glyphs.len { run.glyphs[write] = run.glyphs[j]; write++; }
        for j in 1..n { let removed = run.glyphs.pop(); }
        return true;
    }
    false
}
// Format 1 stores glyph IDs, 2 stores class IDs and 3 stores Coverage offsets.
// Rule-set formats select the first input before testing the remaining inputs.
fn ot_rule(gdef: const u8[:], lookup: const u8[:], s: const u8[:], rule: const u8[:], glyphs: const PositionedGlyph[:], at: i64, chain: bool, budget: i64&) -> i64, i64 {
    let kind = tt16(s, 0);
    var p = if kind == 3 { 2 } else { 0 };
    var inputs = 0;
    for part in 3 {
        if !chain && part != 1 { continue; }
        if p + 2 > rule.len { return 0, 0; }
        let n = tt16(rule, p);
        p += 2;
        if part == 1 {
            inputs = 1;
            if n == 0 { return 0, 0; }
            if !chain { p += 2; }
        }
        let skip = if part == 1 && kind != 3 { 1 } else { 0 };
        if p + 2 * (n - skip) > rule.len { return 0, 0; }
        var index = if part == 0 { at - 1 } else if part == 1 { at + skip } else { at + inputs };
        let stride = if part == 0 { -1 } else { 1 };
        for i in skip..n {
            budget--;
            if budget < 0 { return 0, 0; }
            while index >= 0 && index < glyphs.len && lookup_ignores(gdef, lookup, glyphs[index].id) {
                budget--;
                if budget < 0 { return 0, 0; }
                index += stride;
            }
            if part == 1 { inputs = index - at + 1; }
            if index < 0 || index >= glyphs.len { return 0, 0; }
            let id = glyphs[index].id;
            index += stride;
            if kind == 3 {
                if ot_index(ot_child(s, p), id) < 0 { return 0, 0; }
            } else if kind == 2 {
                let classes = ot_child(s, if chain { 4 + 2 * part } else { 4 });
                if ot_index(classes, id, true) != tt16(rule, p) { return 0, 0; }
            } else if id != tt16(rule, p) { return 0, 0; }
            p += 2;
        }
    }
    let count_at = if chain { p } else if kind == 3 { 4 } else { 2 };
    if chain { p += 2; }
    if count_at + 2 > rule.len || p + 4 * tt16(rule, count_at) > rule.len { return 0, 0; }
    return inputs, p;
}
fn ot_context(gdef: const u8[:], lookup: const u8[:], s: const u8[:], glyphs: const PositionedGlyph[:], at: i64, chain: bool, budget: i64&) -> i64, const u8[:] {
    let kind = tt16(s, 0);
    let empty = s[..0];
    if kind == 3 {
        let n, p = ot_rule(gdef, lookup, s, s, glyphs, at, chain, budget);
        if n == 0 { return 0, empty; }
        let count = tt16(s, if chain { p - 2 } else { 4 });
        return n, s[p..p + 4 * count];
    }
    if kind != 1 && kind != 2 { return 0, empty; }
    let id = glyphs[at].id;
    let coverage = ot_index(ot_child(s, 2), id);
    if coverage < 0 { return 0, empty; }
    let base = if kind == 1 { 4 } else if chain { 10 } else { 6 };
    let index = if kind == 1 { coverage } else { ot_index(ot_child(s, if chain { 6 } else { 4 }), id, true) };
    if s.len < base + 2 || index >= tt16(s, base) { return 0, empty; }
    let group = ot_child(s, base + 2 + 2 * index);
    if group.len < 2 { return 0, empty; }
    for i in tt16(group, 0) {
        budget--;
        if budget < 0 { break; }
        let rule = ot_item(group, i);
        let n, p = ot_rule(gdef, lookup, s, rule, glyphs, at, chain, budget);
        if n > 0 {
            let count = tt16(rule, if chain { p - 2 } else { 2 });
            return n, rule[p..p + 4 * count];
        }
    }
    return 0, empty;
}
// GSUB MultipleSubst. Validate the entire expansion before moving any
// glyphs. Every component inherits its source range and joining mask.
fn ot_multiple(s: const u8[:], run: GlyphRun&, at: i64, coverage: i64, count: i64, budget: i64&) -> i64 {
    if tt16(s, 0) != 1 || coverage >= tt16(s, 4) { return 0; }
    let sequence = ot_child(s, 6 + 2 * coverage);
    if sequence.len < 2 { return 0; }
    let n = tt16(sequence, 0);
    let old = run.glyphs.len;
    if n < 1 || 2 + 2 * n > sequence.len { return 0; }
    budget -= n + old - at;
    if old + n - 1 > 16384 || budget < 0 { budget = -1; return 0; }
    for i in n { if tt16(sequence, 2 + 2 * i) >= count { return 0; } }
    let original = run.glyphs[at];
    run.glyphs.resize(old + n - 1, original);
    var j = old;
    while j > at + 1 { j--; run.glyphs[j + n - 1] = run.glyphs[j]; }
    for i in n {
        run.glyphs[at + i] = original;
        run.glyphs[at + i].id = tt16(sequence, 2 + 2 * i);
    }
    n
}
recursive fn ot_substitute(gdef: const u8[:], list: const u8[:], lookup: const u8[:], run: GlyphRun&, at: i64, count: i64, budget: i64&, depth: i64) -> i64 {
    if depth >= 8 || lookup.len < 6 || at < 0 || at >= run.glyphs.len { return 0; }
    if lookup_ignores(gdef, lookup, run.glyphs[at].id) { return 0; }
    for i in tt16(lookup, 4) {
        budget--;
        if budget < 0 { return 0; }
        var kind = tt16(lookup, 0);
        var s = ot_child(lookup, 6 + i * 2);
        if kind == 7 && s.len >= 8 && tt16(s, 0) == 1 {
            let offset = tt32(s, 4);
            if offset < 8 || offset >= s.len { continue; }
            kind = tt16(s, 2);
            s = s[offset..];
        }
        if s.len < 6 { continue; }
        if kind == 5 || kind == 6 {
            let n, records = ot_context(gdef, lookup, s, run.glyphs, at, kind == 6, budget);
            if n == 0 { continue; }
            // A matched rule with no records suppresses later rules.
            var end = at + n;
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
                let before = run.glyphs.len;
                let step = ot_substitute(gdef, list, nested, run, index, count, budget, depth + 1);
                end = max(at, end - (before - run.glyphs.len));
            }
            return max(1, end - at);
        }
        let id = run.glyphs[at].id;
        let coverage = ot_index(ot_child(s, 2), id);
        if coverage < 0 { continue; }
        if kind == 2 {
            let expanded = ot_multiple(s, run, at, coverage, count, budget);
            if expanded > 0 { return expanded; }
        }
        if kind == 4 && ot_ligature(s, gdef, lookup, run, at, coverage, count, budget) { return 1; }
        if kind == 1 {
            var next = count;
            if tt16(s, 0) == 1 { next = (id + tt16(s, 4)) % 65536; }
            if tt16(s, 0) == 2 && coverage < tt16(s, 4) && 8 + 2 * coverage <= s.len {
                next = tt16(s, 6 + coverage * 2);
            }
            if next < count { run.glyphs[at].id = next; return 1; }
        }
    }
    0
}
fn ot_apply(face: TrueTypeFace, run: GlyphRun&, substitutions: bool, script_tag: const u8[:] = "latn", stage: i64 = 0) -> bool {
    let coords = face.variation.coords[..min(face.axis_count(), 16)];
    let table = if substitutions { face.substitutions } else { face.positions };
    if table.len == 0 {
        if substitutions && script_tag == "arab" {
            for g in run.glyphs { if g.form > FORM_ISOL { return false; } }
        }
        return true;
    }
    let list = ot_child(table, 8);
    var active = [0; 1024];
    if !ot_plan(table, substitutions, active, script_tag, stage, coords) || list.len < 2 { return false; }
    if substitutions && script_tag == "arab" && stage == 1 {
        let available = available_forms(active);
        for g in run.glyphs { if g.form > FORM_ISOL && (available & g.form) == 0 { return false; } }
    }
    var budget = 2000000;
    for i in active.len {
        if active[i] == 0 { continue; }
        let lookup = ot_item(list, i);
        if lookup.len < 6 || 6 + 2 * tt16(lookup, 4) > lookup.len { return false; }
        var kind = tt16(lookup, 0);
        if !substitutions && kind == 9 {
            let wrapper = ot_child(lookup, 6);
            if wrapper.len >= 8 { kind = tt16(wrapper, 2); }
        }
        let rtl = script_tag == "arab" || script_tag == "hebr";
        if !substitutions && kind == 3 {
            if !position_cursive(face.definitions, coords, lookup, run.glyphs, rtl, budget) { return false; }
            continue;
        }
        if !substitutions && (kind == 4 || kind == 5 || kind == 6) {
            if !position_marks(face.definitions, coords, lookup, run.glyphs, rtl, budget) { return false; }
            continue;
        }
        var at = 0;
        while at < run.glyphs.len {
            budget--;
            if budget < 0 { return false; }
            if substitutions {
                if (active[i] & (ALL_FORMS | run.glyphs[at].form)) == 0 { at++; continue; }
                let step = ot_substitute(face.definitions, list, lookup, run, at, face.count, budget, 0);
                at += max(1, step);
                continue;
            }
            let step = ot_adjust(face.definitions, coords, list, lookup, run, at, budget, 0);
            at += max(1, step);
        }
    }
    budget >= 0
}
fn shape_latin(face: TrueTypeFace, text: const u8[:], out: GlyphRun&) -> bool {
    face.shape_script(text, out, "latn")
}
fn shape_script(face: TrueTypeFace, text: const u8[:], out: GlyphRun&, script_tag: const u8[:], forms: const i64[:] = []) -> bool {
    if script_tag.len != 4 || text.len > 4096 || !valid_utf8(text) { return false; }
    var run = GlyphRun { .. };
    let arabic = script_tag == "arab";
    var local: i64[>..<] = [];
    if arabic {
        if forms.len == 0 {
            if !arabic_forms(text, local) { return false; }
        } else if forms.len != text.len { return false; }
    }
    var at = 0;
    let dev = script_tag == "dev2";
    if dev {
        if !face.dev_input(run, text) { return false; }
        at = text.len;
    } else if !arabic {
        var ascii = true;
        for byte in text { if byte >= 128 { ascii = false; break; } }
        if !ascii {
            var units: NormalScalar[>..<] = [];
            if !face.mapped_scalars(text, units) { return false; }
            for u in units {
                run.glyphs.push(PositionedGlyph { id: face.glyph_id(u.cp), start: u.start, end: u.end, .. });
            }
            at = text.len;
        }
    }
    while at < text.len {
        let cp, n = utf8_decode(text, at);
        let form = if !arabic { 0 } else if forms.len > 0 { forms[at] } else { local[at] };
        if arabic && (arabic_composite(cp) || cp == 0x627 || cp == 0x648 || cp == 0x64a || cp == 0x6d5 || cp == 0x6c1 || cp == 0x6d2) {
            let end = face.arabic_cluster(run, text, at, form);
            if end < 0 { return false; }
            if end > at { at = end; continue; }
        }
        let control = arabic && (cp == 0x200c || cp == 0x200d);
        let id = if control { face.count } else { face.glyph_id(cp) };
        if id == 0 { return false; }
        run.glyphs.push(PositionedGlyph { id: id, start: at, end: at + n, form: form, .. });
        at += n;
    }
    if arabic { reorder_shadda(run.glyphs, text); }
    // Required variation alternates precede script-specific substitution.
    if face.variation.axes.len > 0 && !face.ot_apply(run, true, script_tag, -1) { return false; }
    // Composition precedes positional forms, required ligatures and contextual alternates.
    let stages = if arabic { 4 } else if dev { 13 } else { 1 };
    for stage in stages {
        if dev && stage == 12 { face.dev_reorder(run); }
        if !face.ot_apply(run, true, script_tag, stage) { return false; }
    }
    if dev {
        // A presentation ligature can absorb another consonant. Dependent
        // vowels sharing the latter interval now belong to the ligature.
        for i in 1..run.glyphs.len {
            if run.glyphs[i].end == run.glyphs[i - 1].end { run.glyphs[i].start = run.glyphs[i - 1].start; }
        }
    }
    if arabic || dev {
        var keep = 0;
        for i in run.glyphs.len {
            if run.glyphs[i].id == face.count { continue; }
            run.glyphs[keep] = run.glyphs[i];
            keep++;
        }
        run.glyphs.resize(keep, PositionedGlyph { .. });
    }
    let classes = ot_child(face.definitions, 4);
    for i in run.glyphs.len {
        let id = run.glyphs[i].id;
        run.glyphs[i].advance = if ot_index(classes, id, true) == 3 { 0 } else { face.glyph_advance(id) };
    }
    if !face.ot_apply(run, false, script_tag) { return false; }
    let tracking = face.font_tracking();
    if tracking != 0 {
        for i in run.glyphs.len {
            if run.glyphs[i].advance != 0 { run.glyphs[i].advance += tracking; }
        }
    }
    out.glyphs.clear();
    out.glyphs.append(run.glyphs);
    out.width = 0;
    for glyph in run.glyphs { out.width += glyph.advance; }
    true
}
