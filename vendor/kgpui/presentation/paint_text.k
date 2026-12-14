namespace kgpui;
import math;
import std;

// Each layout belongs to one editor. Rebuild on text, width or font changes.
fn paint_text(t: TextLayout&, e: Editor&, scene: Scene&, origin: Point, mask: Rect, ink: Color, highlight: Color, focused: bool, upstream: bool = false) -> bool {
    if t.revision != e.revision || t.lines.len == 0 { return false; }
    let left = min(e.selection.cursor, e.selection.anchor);
    let right = max(e.selection.cursor, e.selection.anchor);
    let first = clamp((mask.y - origin.y) / t.height, 0.0, t.lines.len) as! i64;
    var run_index = 0;
    var fragment: u8[>..<] = [];
    while run_index < t.runs.len && t.runs[run_index].row < first { run_index++; }
    for i in first..t.lines.len {
        let y = origin.y + i * t.height;
        if y >= mask.y + mask.h { break; }
        let line = t.lines[i];
        let x = origin.x + t.line_left(i);
        if t.visual.len > 0 { if right > left && right > line.start && left <= line.end {
            t.visual_selection(scene, mask, Point { x, y }, highlight, left, right, line);
            if right > line.end && i + 1 < t.lines.len && t.lines[i + 1].start > line.end {
                scene.draw(mask, Rect { if t.rtl[i] { max(origin.x, x - 2) } else { x + line.width }, y, 2, t.height }, highlight, Paint.Fill { 0 });
            }
        } }
        else if right > line.start && left <= line.end && left != right {
            let a = t.line_x(line, left);
            var b = t.line_x(line, right);
            if right > line.end && i + 1 < t.lines.len && t.lines[i + 1].start > line.end { b += 2; }
            if b > a { scene.draw(mask, Rect { x + a, y, b - a, t.height }, highlight, Paint.Fill { 0 }); }
        }
        if run_index < t.runs.len && t.runs[run_index].row == i {
            while run_index < t.runs.len && t.runs[run_index].row == i {
                let run = t.runs[run_index];
                let a = t.advances[run.start];
                let b = t.trailing[run.end - 1];
                run.run_text(e, fragment);
                scene.label(mask, Rect { x + min(a, b), y, abs(a - b), t.height }, ink, fragment, 0, true, false, run.rtl);
                run_index++;
            }
        }
        else if t.measured_cells {
            var bytes: u8[>..<] = [];
            for cell in t.visual[line.start..line.end] {
                if cell.left == cell.right || x + cell.right <= mask.x || x + cell.left >= mask.x + mask.w { continue; }
                let cluster = e.text[e.boundaries[cell.index]..e.boundaries[cell.index + 1]];
                let box = Rect { x + cell.left, y, cell.right - cell.left, t.height };
                if cell.rtl && mirrored_cluster(cluster, bytes) {
                    scene.label(mask, box, ink, bytes, 0, true);
                }
                else { scene.label(mask, box, ink, cluster, 0, true); }
            }
        }
        else if line.start < line.end {
            scene.label(mask, Rect { x, y, line.width, t.height }, ink, e.text[e.boundaries[line.start]..e.boundaries[line.end]], 0, false, false, t.rtl[i]);
        }
    }
    if focused && left == right {
        var r = t.caret_rect(Caret { left, upstream });
        if t.wrap > 0 && r.x == t.wrap { r.x = max(0.0, t.wrap - r.w); }
        r.x += origin.x;
        r.y += origin.y;
        scene.draw(mask, r, ink, Paint.Fill { 0 });
    }
    true
}

fn visual_selection(t: TextLayout&, scene: Scene&, mask: Rect, origin: Point, ink: Color, start: i64, end: i64, line: TextLine) {
    var a: f32 = 0;
    var b: f32 = 0;
    for c in t.visual[line.start..line.end] {
        if c.index < start || c.index >= end || c.left == c.right { continue; }
        if c.left > b + 0.02 {
            if b > a { scene.draw(mask, Rect { origin.x + a, origin.y, b - a, t.height }, ink, Paint.Fill { 0 }); }
            a = c.left;
        }
        b = max(b, c.right);
    }
    if b > a { scene.draw(mask, Rect { origin.x + a, origin.y, b - a, t.height }, ink, Paint.Fill { 0 }); }
}

// Underline the whole preedit independently of its internal selection.
fn underline_marked_text(t: TextLayout&, display: Editor&, range: Utf16Range, scene: Scene&, origin: Point, mask: Rect, ink: Color) -> bool {
    if range.absent() || range.anchor == range.cursor { return false; }
    var fragments: Rect[>..<] = [];
    if !t.selection_bounds_for_range(display, range, origin, fragments) { return false; }
    for r in fragments {
        let rect = intersection(mask, Rect { r.x, r.y + r.h - 1, r.w, 1 });
        if rect.w > 0 && rect.h > 0 { scene.draw(mask, rect, ink, Paint.Fill { 0 }); }
    }
    true
}
