namespace kgpui;
import std;
import math;

fn text_align(e: Element, align: TextAlign) -> Element {
    var out = e; out.alignment = align; out
}
fn text_left(e: Element) -> Element { e.text_align(TextAlign.Left) }
fn text_center(e: Element) -> Element { e.text_align(TextAlign.Center) }
fn text_right(e: Element) -> Element { e.text_align(TextAlign.Right) }
fn whitespace_normal(e: Element) -> Element { var out = e; out.space = WhiteSpace.Normal; out }
fn whitespace_nowrap(e: Element) -> Element { var out = e; out.space = WhiteSpace.Nowrap; out }
fn text_ellipsis(e: Element) -> Element { var out = e; out.ellipsis = true; out }
fn truncate(e: Element) -> Element { var out = e.whitespace_nowrap().text_ellipsis(); out.style.clip = true; out }
fn line_clamp(e: Element, lines: i64) -> Element {
    var out = e;
    out.max_lines = if lines > 0 { lines } else { -1 };
    out.style.clip = true;
    out
}

struct LabelRange { start: i64, end: i64, more: bool }
fn next_label_row(cursor: RowCursor&, metrics: const ClusterMetric[:], offsets: const i64[:], length: i64, width: f32) -> LabelRange {
    let first = cursor.start;
    let start = if first < offsets.len { offsets[first] } else { length };
    while cursor.index < metrics.len {
        let end = cursor.advance_row(metrics[cursor.index], width);
        if end >= 0 { return LabelRange { start, offsets[end], true }; }
    }
    LabelRange { start, length, false }
}

fn paint_label_rows(ui: Elements&, record: ElementRecord, scene: Scene&, mask: Rect, box: Rect, rtl: bool) {
    let e = record.element;
    let text = ui.bytes[record.text..record.name];
    let p = record.paragraph;
    let metrics = ui.metrics[p.start..p.start + p.count];
    let offsets = ui.offsets[p.start..p.start + p.count];
    let rows = if p.count > 0 {
        p.wrapped_lines(ui.metrics, box.w)
    } else {
        let n = label_rows(text);
        if e.max_lines > 0 { min(e.max_lines, n) } else { n }
    };
    let height = if e.leading > 0 { e.leading } else if p.height > 0 { p.height } else { box.h / rows };
    let top = box.y + (box.h - height * rows) / 2;
    let clip = intersection(mask, box);
    if clip.w <= 0 || clip.h <= 0 { return; }
    var cursor = RowCursor { .. };
    var offset = 0;
    for row in rows {
        let span = if p.count > 0 {
            cursor.next_label_row(metrics, offsets, text.len, box.w)
        } else {
            let end, next = label_row(text, offset);
            let start = offset;
            offset = next;
            LabelRange { start, end, next <= text.len }
        };
        let cut = span.more && row + 1 == rows;
        if span.start == span.end && !cut { continue; }
        let line = Rect { box.x, top + height * row, box.w, height };
        let bytes = text[span.start..span.end];
        let right = e.alignment == TextAlign.Right;
        if cut {
            scene.label(clip, line, e.ink, str(bytes, "…"), e.font_size, e.alignment == TextAlign.Left, true, rtl, e.weight, right, e.spacing);
        } else {
            scene.label(clip, line, e.ink, bytes, e.font_size, e.alignment == TextAlign.Left, e.ellipsis, rtl, e.weight, right, e.spacing);
        }
        scene.commands[scene.commands.len - 1].opacity = e.ink_alpha;
        if e.has_underline && line.h >= 2 {
            scene.draw(clip, Rect { line.x, line.y + line.h - 2, line.w, 1 }, e.ink, Paint.Fill { 0 });
            if scene.commands.len > 0 { scene.commands[scene.commands.len - 1].opacity = e.ink_alpha; }
        }
        if e.has_line_through && line.h >= 2 {
            scene.draw(clip, Rect { line.x, line.y + line.h / 2, line.w, 1 }, e.ink, Paint.Fill { 0 });
            if scene.commands.len > 0 { scene.commands[scene.commands.len - 1].opacity = e.ink_alpha; }
        }
    }
}
