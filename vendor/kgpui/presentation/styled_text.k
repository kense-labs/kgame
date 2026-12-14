namespace kgpui;
import std;
import math;

fn styled_text(ui: Elements&, index: i64, highlights: const TextHighlight[:]) -> bool {
    if !ui.writable_record(index) { return false; }
    let record = ui.records[index];
    let text = ui.bytes[record.text..record.name];
    if !valid_highlights(text, highlights) {
        ui.failed = true;
        return false;
    }
    ui.records[index].highlight_start = ui.highlights.len;
    ui.records[index].highlight_count = highlights.len;
    ui.highlights.append(highlights);
    true
}

fn styled_run_widths(text: const u8[:], runs: const StyledRun[:], box_w: f32, widths: f32[>..<]&) {
    widths.clear();
    if text.len == 0 || runs.len == 0 { return; }
    var total_units: f32       = 0;
    var counts:      f32[>..<] = [];
    for r in runs {
        var pos = r.start;
        var n: f32 = 0;
        while pos < r.end {
            pos = next_grapheme(text, pos);
            n += 1;
        }
        counts.push(n);
        total_units += n;
    }
    if total_units <= 0 {
        for r in runs { widths.push(0); }
        return;
    }
    for c in counts { widths.push(box_w * (c / total_units)); }
}

fn paint_styled_text(ui: Elements&, record: ElementRecord, scene: Scene&, mask: Rect, box: Rect, rtl: bool) {
    let e = record.element;
    let text = ui.bytes[record.text..record.name];
    let hl = ui.highlights[record.highlight_start..record.highlight_start + record.highlight_count];
    var runs: StyledRun[>..<] = [];
    if !resolve_styled_runs(text, hl, runs) || runs.len == 0 { return; }
    let clip = intersection(mask, box);
    if clip.w <= 0 || clip.h <= 0 { return; }
    var widths: f32[>..<] = [];
    styled_run_widths(text, runs, box.w, widths);
    let height = if e.leading > 0 { e.leading } else { box.h };
    let top = box.y + (box.h - height) / 2;
    var x = box.x;
    for i in runs.len {
        let r = runs[i];
        let w = widths[i];
        let span_rect = Rect { x, top, w, height };
        if r.style.has_background && r.style.bg_alpha > 0 && w > 0 {
            scene.draw(clip, span_rect, r.style.background, Paint.Fill { 2 });
            if scene.commands.len > 0 { scene.commands[scene.commands.len - 1].opacity = r.style.bg_alpha * e.alpha; }
        }
        let ink = if r.style.has_color { r.style.color } else { e.ink };
        let weight = if r.style.weight > 0 { r.style.weight } else { e.weight };
        scene.label(clip, span_rect, ink, text[r.start..r.end], e.font_size, true, false, rtl, weight, false);
        if scene.commands.len > 0 { scene.commands[scene.commands.len - 1].opacity = e.ink_alpha; }
        if (r.style.underline || e.has_underline) && height >= 2 && w > 0 {
            scene.draw(clip, Rect { x, top + height - 2, w, 1 }, ink, Paint.Fill { 0 });
            if scene.commands.len > 0 { scene.commands[scene.commands.len - 1].opacity = e.ink_alpha; }
        }
        if (r.style.strikethrough || e.has_line_through) && height >= 2 && w > 0 {
            scene.draw(clip, Rect { x, top + height / 2, w, 1 }, ink, Paint.Fill { 0 });
            if scene.commands.len > 0 { scene.commands[scene.commands.len - 1].opacity = e.ink_alpha; }
        }
        x += w;
    }
}

fn hit_interactive_text(ui: Elements&, tree: Tree&, element_id: i64, point: Point) -> i64 {
    let found = tree.ids.get(element_id);
    guard found else { return 0; }
    let idx: i64 = found;
    if idx < 0 || idx >= ui.records.len || idx >= tree.nodes.len { return 0; }
    let n = tree.nodes[idx];
    if !n.active || n.hidden || n.invisible { return 0; }
    let visible = intersection(n.mask, n.bounds);
    if !inside(visible, point.x, point.y) { return 0; }
    let record = ui.records[idx];
    if record.highlight_count <= 0 { return 0; }
    let box = n.style.content_box(n.bounds);
    if !inside(box, point.x, point.y) { return 0; }
    let text = ui.bytes[record.text..record.name];
    let hl = ui.highlights[record.highlight_start..record.highlight_start + record.highlight_count];
    var runs: StyledRun[>..<] = [];
    if !resolve_styled_runs(text, hl, runs) { return 0; }
    var widths: f32[>..<] = [];
    styled_run_widths(text, runs, box.w, widths);
    hit_styled_tag(runs, widths, box.x, point.x)
}
