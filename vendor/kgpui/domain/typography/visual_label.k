namespace kgpui;
import math;
import std;

fn label_direction(text: const u8[:], direction: Direction) -> bool, i64 {
    if direction == Direction.Rtl { return true, 1; }
    var ascii = true;
    for byte in text { if byte >= 128 { ascii = false; break; } }
    if ascii { return false, 0; }
    var state = BaseDirection { .. };
    var at = 0;
    var mixed = false;
    while at < text.len {
        let cp, n = utf8_decode(text, at);
        let kind = bidi_type(cp);
        if devanagari(cp) || kind == BC_R || kind == BC_AL || kind == BC_AN || kind >= BC_LRI || cp == 0x200e { mixed = true; }
        if direction == Direction.Auto { state.accept_class(bidi_class(cp)); }
        at += n;
    }
    return mixed, if state.strong == 2 { 1 } else { 0 };
}
fn visual_stop(layout: LabelLayout&, offset: i64, x: f32) {
    let n = layout.stops.len;
    if n > 0 && layout.stops[n - 1].offset == offset && abs(layout.stops[n - 1].x - x) < 0.0001 { return; }
    layout.stops.push(LabelStop { offset, x });
}
// Each group owns whole graphemes. Marks keep their base-relative offsets
// when the surrounding groups move into visual order.
struct LabelGroup { first: i64, end: i64, from: i64, to: i64, pen: f32, width: f32 }
fn visual_span(layout: LabelLayout&, face: TrueTypeFace, index: i64, size: f32, text: const u8[:], edges: const i64[:], odd: bool, forms: const i64[:]) -> bool {
    var shown:  u8[>..<]  = [];
    var mirror: u8[>..<]  = [];
    var source: i64[>..<] = [];
    source.push(edges[0]);
    var dev = false;
    var hebrew = false;
    var arabic = false;
    for i in 0..edges.len - 1 {
        let cluster = text[edges[i]..edges[i + 1]];
        let cp, n = utf8_decode(cluster, 0);
        if devanagari(cp) { dev = true; }
        if arabic_letter(cp) && bidi_type(cp) == BC_AL { arabic = true; }
        if cp >= 0x590 && cp <= 0x5ff { hebrew = true; }
        if odd && mirrored_cluster(cluster, mirror) && covering_face([face], mirror) == 0 {
            shown.append(mirror);
            let replacement = mirror.len - cluster.len + n;
            for j in 1..replacement { source.push(edges[i]); }
            source.push(edges[i] + n);
            for j in n..cluster.len { source.push(edges[i] + j + 1); }
        } else {
            shown.append(cluster);
            for j in cluster.len { source.push(edges[i] + j + 1); }
        }
    }
    var run = LabelLayout { .. };
    var masks: i64[>..<] = [];
    if arabic {
        for i in shown.len { masks.push(forms[source[i]]); }
    }
    let script = if arabic { "arab" } else if hebrew { "hebr" } else if dev { "dev2" } else { "latn" };
    if !run.append_label_run(face, index, size, shown, 0, script, odd, masks) { return false; }
    layout.ascent = max(layout.ascent, run.ascent);
    layout.descent = min(layout.descent, run.descent);
    var groups: LabelGroup[>..<] = [];
    var at = 0;
    var edge = 0;
    var pen: f32 = 0;
    while at < run.glyphs.len {
        if edge + 1 >= edges.len { return false; }
        let first = at;
        let begin = edge;
        let start = pen;
        edge++;
        while at < run.glyphs.len && source[run.glyphs[at].start] < edges[edge] {
            let finish = source[run.glyphs[at].end];
            while edge + 1 < edges.len && edges[edge] < finish { edge++; }
            pen += run.glyphs[at].advance;
            at++;
        }
        if first == at { return false; }
        groups.push(LabelGroup { first, at, begin, edge, start, pen - start });
    }
    if edge + 1 != edges.len { return false; }
    let origin = layout.width;
    for j in groups.len {
        let group = groups[if odd { groups.len - j - 1 } else { j }];
        let x = origin + (if odd { run.width - group.pen - group.width } else { group.pen });
        for k in group.first..group.end {
            var g = run.glyphs[k];
            g.x += x - group.pen;
            g.start = source[g.start];
            g.end = source[g.end];
            layout.glyphs.push(g);
        }
        let count = group.to - group.from;
        for k in 0..count + 1 {
            let boundary = if odd { group.to - k } else { group.from + k };
            layout.visual_stop(edges[boundary], x + group.width * k / count);
        }
    }
    layout.width += run.width;
    true
}
fn visual_ellipsis(layout: LabelLayout&, faces: const TrueTypeFace[:], size: f32, end: i64) -> bool {
    let face = covering_face(faces, "…");
    if face < 0 || !layout.append_label_run(faces[face], face, size, "…", layout.visible) { return false; }
    layout.glyphs[layout.glyphs.len - 1].end = end;
    true
}
fn compose_visual(layout: LabelLayout&, faces: const TrueTypeFace[:], text: const u8[:], size: f32, edges: const i64[:], base: i64) -> bool {
    layout.glyphs.clear();
    layout.stops.clear();
    layout.width = 0;
    layout.ascent = 0;
    layout.descent = 0;
    layout.visible = edges[edges.len - 1];
    layout.truncated = layout.visible < text.len;
    if layout.truncated && base == 1 && !layout.visual_ellipsis(faces, size, text.len) { return false; }
    var units:    BidiUnit[>..<] = [];
    var levels:   i64[>..<]      = [];
    var selected: i64[>..<]      = [];
    var scripts:  i64[>..<]      = [];
    var forms:    i64[>..<]      = [];
    for i in 0..edges.len - 1 {
        levels.push(-1);
        selected.push(-1);
        scripts.push(0);
        var at = edges[i];
        while at < edges[i + 1] {
            let cp, n = utf8_decode(text, at);
            units.push(bidi_unit(cp, i));
            at += n;
        }
    }
    let resolved = bidi_levels(units, base);
    reset_line(units, resolved);
    var mirror: u8[>..<] = [];
    var features = [0; 64];
    var modern = [0; 64];
    var decomposed: NormalScalar[>..<] = [];
    for unit in units {
        let i = unit.cluster;
        if unit.level < 0 || levels[i] >= 0 { continue; }
        levels[i] = unit.level;
        let cluster = text[edges[i]..edges[i + 1]];
        let cp, n = utf8_decode(cluster, 0);
        if unit.raw >= BC_LRI || cp == 0x200e || cp == 0x200f || cp == 0x61c { continue; }
        if unit.raw == BC_AL {
            if !arabic_letter(cp) { return false; }
            if forms.len == 0 && !arabic_forms(text[..layout.visible], forms) { return false; }
            scripts[i] = 2;
        } else if cp >= 0x590 && cp <= 0x5ff { scripts[i] = 1; }
        if devanagari(cp) { scripts[i] = 3; }
        if unit.level % 2 == 1 && mirrored_cluster(cluster, mirror) { selected[i] = covering_face(faces, mirror); }
        if scripts[i] == 3 {
            if !normalized_scalars(cluster, decomposed, Normalization.NFD) { return false; }
            for j in faces.len {
                if !faces[j].dev_covers(decomposed) { continue; }
                if selected[i] < 0 { selected[i] = j; }
                if modern[j] == 0 { modern[j] = if faces[j].dev_script() { 1 } else { -1 }; }
                if modern[j] == 1 { selected[i] = j; break; }
            }
        } else if scripts[i] == 2 {
            let mask = forms[edges[i]];
            for j in faces.len {
                if covering_face(faces[j..j + 1], cluster, true) < 0 { continue; }
                if mask > FORM_ISOL {
                    if features[j] == 0 { features[j] = faces[j].supported_forms(); }
                    if (features[j] & mask) == 0 { continue; }
                }
                selected[i] = j;
                break;
            }
        } else if selected[i] < 0 { selected[i] = covering_face(faces, cluster); }
        if selected[i] < 0 { return false; }
    }
    var order: i64[>..<] = [];
    bidi_order(levels, order);
    var at = 0;
    while at < order.len {
        let i = order[at];
        let index = selected[i];
        let odd = levels[i] % 2 == 1;
        at++;
        if index < 0 { continue; }
        let step = if odd { -1 } else { 1 };
        var last = i;
        var script = scripts[i];
        while at < order.len && order[at] == last + step && levels[order[at]] == levels[i] && selected[order[at]] == index {
            let next = scripts[order[at]];
            if (script == 3) != (next == 3) { break; }
            if script != 0 && next != 0 && script != next { break; }
            if next != 0 { script = next; }
            last = order[at];
            at++;
        }
        if !layout.visual_span(faces[index], index, size, text, edges[min(i, last)..max(i, last) + 2], odd, forms) { return false; }
    }
    if layout.stops.len == 0 { layout.visual_stop(0, layout.width); }
    if layout.truncated && base == 0 && !layout.visual_ellipsis(faces, size, text.len) { return false; }
    true
}
