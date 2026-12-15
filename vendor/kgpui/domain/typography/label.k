namespace kgpui;
import math;
import std;

// Glyph positions are relative to the left baseline, in device pixels.
// Byte ranges and caret stops always refer to the original UTF-8 input.
struct LabelGlyph {
    face: i64, id: i64, start: i64, end: i64, x: f32, y: f32, advance: f32,
}
struct LabelStop { offset: i64, x: f32 }
root struct LabelLayout {
    glyphs: LabelGlyph[>..<], stops: LabelStop[>..<],
    width:  f32, ascent: f32, descent: f32, visible: i64, truncated: bool,
}

fn covering_face(faces: const TrueTypeFace[:], cluster: const u8[:], joining: bool = false) -> i64 {
    var units: NormalScalar[>..<] = [];
    for i in faces.len {
        if !joining && cluster.len > 1 {
            if faces[i].mapped_scalars(cluster, units) { return i; }
            continue;
        }
        var at = 0;
        while at < cluster.len {
            let cp, n = utf8_decode(cluster, at);
            if !(joining && (cp == 0x200c || cp == 0x200d)) && faces[i].glyph_id(cp) == 0 { break; }
            at += n;
        }
        if at == cluster.len { return i; }
    }
    -1
}
fn append_label_run(layout: LabelLayout&, face: TrueTypeFace, index: i64, size: f32, text: const u8[:], base: i64, script_tag: const u8[:] = "latn", odd: bool = false, forms: const i64[:] = []) -> bool {
    var run = GlyphRun { .. };
    if !face.shape_script(text, run, script_tag, forms) { return false; }
    let unit = size / face.units;
    layout.ascent = max(layout.ascent, face.ascent * unit);
    layout.descent = min(layout.descent, face.descent * unit);
    let x = layout.width;
    var pen = 0;
    var base_pen = 0;
    for g in run.glyphs {
        // A zero-advance RTL mark without an anchor precedes the base
        // in visual order. Attached marks already carry the GPOS delta.
        if g.advance != 0 { base_pen = pen; }
        let origin = if odd && g.advance == 0 && !g.attached { base_pen } else { pen };
        layout.glyphs.push(LabelGlyph { index, g.id, base + g.start, base + g.end,
            x + (origin + g.dx) * unit, -g.dy * unit, g.advance * unit });
        pen += g.advance;
    }
    layout.width = x + pen * unit;
    true
}
// Coalesce adjacent graphemes before substitution so ligatures and pair
// positioning survive. Never combine glyphs across a change of face.
fn compose_label(layout: LabelLayout&, faces: const TrueTypeFace[:], text: const u8[:], size: f32) -> bool {
    layout.glyphs.clear();
    layout.stops.clear();
    layout.width = 0;
    layout.ascent = 0;
    layout.descent = 0;
    layout.truncated = false;
    layout.visible = text.len;
    var first = 0;
    var selected = -1;
    var at = 0;
    while at < text.len {
        let end = next_grapheme(text, at);
        let index = covering_face(faces, text[at..end]);
        if index < 0 { return false; }
        if index != selected {
            if selected >= 0 && !layout.append_label_run(faces[selected], selected, size, text[first..at], first) { return false; }
            first = at;
            selected = index;
        }
        at = end;
    }
    if selected >= 0 && !layout.append_label_run(faces[selected], selected, size, text[first..], first) { return false; }
    true
}
// A combining sequence has only outer stops. In a ligature spanning several
// graphemes, divide the advance evenly in the absence of font caret data.
fn label_stops(layout: LabelLayout&, edges: const i64[:]) {
    layout.stops.push(LabelStop { 0, 0 });
    var next = 1;
    var x: f32 = 0;
    var i = 0;
    while i < layout.glyphs.len {
        let g = layout.glyphs[i];
        if g.start >= layout.visible { break; }
        var end = g.end;
        var advance = g.advance;
        i++;
        while i < layout.glyphs.len && layout.glyphs[i].start < end {
            end = max(end, layout.glyphs[i].end);
            advance += layout.glyphs[i].advance;
            i++;
        }
        let first = next;
        while next < edges.len && edges[next] <= end && edges[next] <= layout.visible { next++; }
        let count = next - first;
        for j in count {
            layout.stops.push(LabelStop { edges[first + j], x + advance * (j + 1) / count });
        }
        x += advance;
    }
    if !layout.truncated && layout.stops.len > 1 { layout.stops[layout.stops.len - 1].x = layout.width; }
}
// Space complete clusters in an LTR control label. Keep combining marks
// on their base, preserve ligatures, and leave no extra space at either end.
// Complex visual runs own their own shaping and caret stops.
fn space_clusters(layout: LabelLayout&, edges: const i64[:], spacing: f32) {
    var next = 1;
    var first = 0;
    var delta: f32 = 0;
    var end = 0;
    var advance: f32 = 0;
    for i in layout.glyphs.len {
        let g = layout.glyphs[i];
        if next < edges.len && g.start >= edges[next] && g.start >= end {
            if advance > 0 {
                let gap = max(-advance, spacing);
                layout.glyphs[first].advance += gap;
                delta += gap;
            }
            first = i;
            advance = 0;
            while next < edges.len && edges[next] <= g.start { next++; }
        }
        end = max(end, g.end);
        advance += g.advance;
        layout.glyphs[i].x += delta;
    }
    layout.width += delta;
}

fn compose_prefix(layout: LabelLayout&, faces: const TrueTypeFace[:], text: const u8[:], size: f32, edges: const i64[:], visual: bool, base: i64, spacing: f32) -> bool {
    if visual { return layout.compose_visual(faces, text, size, edges, base); }
    let cut = edges[edges.len - 1];
    if !layout.compose_label(faces, text[..cut], size) { return false; }
    layout.truncated = cut < text.len;
    if layout.truncated && !layout.visual_ellipsis(faces, size, text.len) { return false; }
    if spacing != 0 { layout.space_clusters(edges, spacing); }
    true
}
// A negative limit disables ellipsis. Keep the previous layout on failure.
fn layout_label(out: LabelLayout&, faces: const TrueTypeFace[:], text: const u8[:], size: f32, limit: f32 = -1, direction: Direction = Direction.Auto, spacing: f32 = 0) -> bool {
    if faces.len == 0 || faces.len > 64 || text.len > 4096 || !valid_utf8(text) ||
        !(size > 0 && size <= 4096) || !is_finite(limit) || !is_finite(spacing) || abs(spacing) > size { return false; }
    for face in faces { if face.units <= 0 { return false; } }
    var edges: i64[>..<] = [];
    edges.push(0);
    var at = 0;
    while at < text.len {
        at = next_grapheme(text, at);
        edges.push(at);
    }
    var layout = LabelLayout { .. };
    let use_bidi, base = label_direction(text, direction);
    if !layout.compose_prefix(faces, text, size, edges, use_bidi, base, spacing) { return false; }
    if limit >= 0 && layout.width > limit {
        if !layout.compose_prefix(faces, text, size, edges[..1], use_bidi, base, spacing) || layout.width > limit { return false; }
        var lo = 0;
        var hi = edges.len - 1;
        while lo + 1 < hi {
            let mid = (lo + hi) / 2;
            if !layout.compose_prefix(faces, text, size, edges[..mid + 1], use_bidi, base, spacing) { return false; }
            if layout.width <= limit { lo = mid; } else { hi = mid; }
        }
        if layout.visible != edges[lo] && !layout.compose_prefix(faces, text, size, edges[..lo + 1], use_bidi, base, spacing) { return false; }
    }
    if !use_bidi { layout.label_stops(edges); }
    out.glyphs.clear();
    out.glyphs.append(layout.glyphs);
    out.stops.clear();
    out.stops.append(layout.stops);
    out.width = layout.width;
    out.ascent = layout.ascent;
    out.descent = layout.descent;
    out.visible = layout.visible;
    out.truncated = layout.truncated;
    true
}
// Direction changes can give one byte boundary two visual positions,
// or two boundaries a common position. Choose a side explicitly.
fn label_caret(layout: LabelLayout&, offset: i64, prefer_left: bool = false) -> f32 {
    var position: f32 = -1;
    for stop in layout.stops {
        if stop.offset == offset {
            position = stop.x;
            if prefer_left { break; }
        }
    }
    position
}
fn label_hit(layout: LabelLayout&, x: f32, prefer_left: bool = false) -> i64 {
    if layout.stops.len == 0 || !is_finite(x) { return 0; }
    if layout.truncated && layout.glyphs.len > 0 {
        let first = layout.glyphs[0];
        let last = layout.glyphs[layout.glyphs.len - 1];
        if first.start == layout.visible && x <= first.advance { return layout.visible; }
        if last.start == layout.visible && x >= layout.width - last.advance { return layout.visible; }
    }
    var nearest = 0;
    for i in 1..layout.stops.len {
        let distance = abs(layout.stops[i].x - x);
        let previous = abs(layout.stops[nearest].x - x);
        if distance < previous || (distance == previous && !prefer_left) { nearest = i; }
    }
    layout.stops[nearest].offset
}

// Project visual glyphs back to logical graphemes before breaking lines.
// Distribute ligatures with the same equal-share rule as caret placement.
fn cluster_advances(layout: LabelLayout&, text: const u8[:], scale: i64, widths: f32[>..<]&) -> bool {
    if scale < 1 || layout.truncated || layout.visible != text.len { return false; }
    var owner: i64[>..<] = [];
    var start = 0;
    widths.clear();
    while start < text.len {
        let end = next_grapheme(text, start);
        for i in start..end { owner.push(widths.len); }
        widths.push(0);
        start = end;
    }
    for glyph in layout.glyphs {
        if glyph.start < 0 || glyph.end <= glyph.start || glyph.end > text.len { return false; }
        let first = owner[glyph.start];
        let end = owner[glyph.end - 1] + 1;
        let step = glyph.advance / ((end - first) * scale);
        for i in first..end { widths[i] += step; }
    }
    true
}
