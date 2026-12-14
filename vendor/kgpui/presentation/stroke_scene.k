namespace kgpui;
import math;
import std;

fn rasterize_strokes(scene: Scene&, first: i64, box: Rect, mask: Rect, key: i64, version: i64, scale: i64 = 1) -> bool {
    if first < 0 || first >= scene.commands.len || scale <= 0 || box.w <= 0 || box.h <= 0 ||
        !is_finite(box.w) || !is_finite(box.h) || box.w * scale > 4096 || box.h * scale > 4096 { return false; }
    let ink = scene.commands[first].ink;
    var bitmap = StrokeMask { .. };
    if !bitmap.reset(ceil(box.w * scale) as i64, ceil(box.h * scale) as i64) { return false; }
    var points: Point[>..<] = [];
    for i in first..scene.commands.len {
        let cmd = scene.commands[i];
        if cmd.clip.x != mask.x || cmd.clip.y != mask.y || cmd.clip.w != mask.w || cmd.clip.h != mask.h { return false; }
        let r = cmd.rect;
        if cmd.ink.r != ink.r || cmd.ink.g != ink.g || cmd.ink.b != ink.b { return false; }
        match cmd.paint {
            Path p => {
                if p.period != 0 || p.width <= 0 { return false; }
                points.clear();
                for q in scene.points[p.start..p.start + p.length] {
                    points.push(Point { (q.x + r.x + r.w / 2 - box.x) * scale, (q.y + r.y + r.h / 2 - box.y) * scale });
                }
                if !bitmap.stroke_mask(points, p.width * scale) { return false; }
            },
            _ => { return false; },
        }
    }
    bitmap.tint(ink);
    if mask.w <= 0 || mask.h <= 0 || !scene.image_rgba(mask, box, key, version, bitmap.width, bitmap.height, bitmap.rgba) { return false; }
    let image = scene.commands.pop();
    while scene.commands.len > first { let old = scene.commands.pop(); }
    scene.commands.push(image);
    true
}
