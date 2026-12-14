namespace kgpui;
import std;
import math;

struct HighlightStyle {
    has_color:      bool, color: Color,
    has_background: bool, background: Color, bg_alpha: f32 = 1,
    underline:      bool,
    strikethrough:  bool,
    weight:         i64,
    tag:            i64,
}

struct TextHighlight {
    start: i64,
    end:   i64,
    style: HighlightStyle,
}

struct StyledRun {
    start: i64,
    end:   i64,
    style: HighlightStyle,
}

fn is_utf8_boundary(text: const u8[:], pos: i64) -> bool {
    if pos < 0 || pos > text.len { return false; }
    if pos == 0 || pos == text.len { return true; }
    (text[pos] & 0xc0) != 0x80
}

fn valid_highlight_style(s: HighlightStyle) -> bool {
    s.weight >= 0 && s.weight <= 1000 && s.tag >= 0 &&
        s.bg_alpha >= 0 && s.bg_alpha <= 1
}

fn valid_highlights(text: const u8[:], highlights: const TextHighlight[:]) -> bool {
    if !valid_utf8(text) { return false; }
    for h in highlights {
        if h.start < 0 || h.end < h.start || h.end > text.len { return false; }
        if !is_utf8_boundary(text, h.start) || !is_utf8_boundary(text, h.end) { return false; }
        if !valid_highlight_style(h.style) { return false; }
    }
    true
}

fn merge_highlight(base: HighlightStyle, over: HighlightStyle) -> HighlightStyle {
    var out = base;
    if over.has_color { out.has_color = true; out.color = over.color; }
    if over.has_background { out.has_background = true; out.background = over.background; out.bg_alpha = over.bg_alpha; }
    if over.underline { out.underline = true; }
    if over.strikethrough { out.strikethrough = true; }
    if over.weight > 0 { out.weight = over.weight; }
    if over.tag > 0 { out.tag = over.tag; }
    out
}

// Partition [0, text.len) into contiguous non-overlapping runs covering every byte.
// Overlapping highlights merge in declaration order.
fn resolve_styled_runs(text: const u8[:], highlights: const TextHighlight[:], out: StyledRun[>..<]&) -> bool {
    out.clear();
    if !valid_highlights(text, highlights) { return false; }
    if text.len == 0 { return true; }
    var cuts: i64[>..<] = [0, text.len];
    for h in highlights {
        if h.start == h.end { continue; }
        cuts.push(h.start);
        cuts.push(h.end);
    }
    sort(cuts) { a, b => a < b };
    var unique = 0;
    for i in cuts.len {
        if unique == 0 || cuts[i] != cuts[unique - 1] {
            cuts[unique] = cuts[i];
            unique++;
        }
    }
    for i in unique - 1 {
        let a = cuts[i];
        let b = cuts[i + 1];
        if a >= b { continue; }
        var style = HighlightStyle { .. };
        for h in highlights {
            if h.start <= a && b <= h.end { style = merge_highlight(style, h.style); }
        }
        out.push(StyledRun { a, b, style });
    }
    true
}

// Map a horizontal coordinate x to the matching run's interactive tag (or 0).
fn hit_styled_tag(runs: const StyledRun[:], widths: const f32[:], origin_x: f32, x: f32) -> i64 {
    if runs.len != widths.len || !is_finite(origin_x) || !is_finite(x) || x < origin_x { return 0; }
    var cursor = origin_x;
    for i in runs.len {
        let w = max(0.0, widths[i]);
        if x >= cursor && x < cursor + w { return runs[i].style.tag; }
        cursor += w;
    }
    0
}
