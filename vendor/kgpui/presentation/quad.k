namespace kgpui;
import math;

fn quad_revision(p: QuadPlan) -> i64 {
    let b = p.brush;
    var h: i64 = match b.kind { Solid => 1, Linear => 2, Slash => 3, Checker => 4 };
    h = h * 2 + (if p.dashed { 1 } else { 0 });
    h = h * 2 + (if b.oklab { 1 } else { 0 });
    for v in [p.bounds.w, p.bounds.h, p.pixels.w, p.pixels.h, p.pixels.x - p.bounds.x, p.pixels.y - p.bounds.y,
        b.direction.x, b.direction.y, b.offset, b.width, b.gap] { h = raster_mix(h, v); }
    if b.kind == BackgroundKind.Linear {
        h = raster_mix(h, (p.pixels.x as i64) & 3);
        h = raster_mix(h, (p.pixels.y as i64) & 3);
    }
    for c in [b.first, b.last, p.border] {
        for v in [c.r, c.g, c.b, c.a] { h = raster_mix(h, v); }
    }
    for i in 4 {
        h = raster_mix(h, p.widths[i]);
        h = raster_mix(h, p.radii[i]);
    }
    h + 4503599627370496
}
fn quad_byte(value: f32) -> u8 { round(clamp(value, 0.0, 1.0) * 255) as u8 }
fn append_quad(scene: Scene&, p: QuadPlan, version: i64) {
    let w = p.pixels.w as i64;
    let h = p.pixels.h as i64;
    let start = scene.begin_raster(version, w * h * 4);
    if start < 0 { return; }
    let dx = p.pixels.x - p.bounds.x + 0.5;
    let dy = p.pixels.y - p.bounds.y + 0.5;
    for y in h {
        for x in w {
            let c = p.quad_sample(dx + x, dy + y);
            let idx = start + 4 * (w * y + x);
            scene.raster_pixel(idx, Color { quad_byte(c.r), quad_byte(c.g), quad_byte(c.b) }, quad_byte(c.a));
        }
    }
    scene.finish_raster(version, start);
}
fn paint_quad(scene: Scene&, mask: Rect, q: PaintQuad, key: i64, scale: f32 = 1, opacity: f32 = 1) -> bool {
    if key <= 0 || key > 9007199254740991 { return false; }
    // Sample the outline of small rounded controls at 2x. Polygon
    // tessellation in the native renderer simplifies shallow arcs.
    let fine = q.border.alpha>0 && q.widths.top>0 && q.corners.top_left>=10 && q.bounds.h<=160 && q.bounds.w<=850;
    let density = if fine { max(scale,2.0) } else { scale };
    let p, ok = q.quad_plan(mask, density, opacity);
    if !ok { return false; }
    let r = p.pixels;
    if r.w <= 0 || r.h <= 0 { return true; }
    let dest = Rect { r.x / density, r.y / density, r.w / density, r.h / density };
    let b = q.bounds;
    let uniform_r = q.corners.top_left == q.corners.top_right &&
                    q.corners.top_left == q.corners.bottom_right &&
                    q.corners.top_left == q.corners.bottom_left;
    let max_r = min(b.w, b.h) * 0.5;
    let clamped_r = min(q.corners.top_left, max_r);

    // Fast GPU path 1: Solid or translucent fill (square, uniform rounded, or analytical circle)
    if p.border.a == 0 && p.brush.kind == BackgroundKind.Solid && uniform_r {
        if p.brush.first.a > 0 {
            let prev = scene.commands.len;
            if clamped_r >= max_r - 0.25 && abs(b.w - b.h) <= 0.5 && max_r > 0.5 {
                scene.draw(mask, b, q.background.first.ink, Paint.Ellipse);
            } else {
                // Prevent 1px midline double-alpha seam on translucent capsules when r == h/2 exactly
                let draw_r = if p.brush.first.a < 0.995 && clamped_r > max_r - 0.75 { max(0.0, max_r - 0.75) } else { clamped_r };
                scene.draw(mask, b, q.background.first.ink, Paint.Fill { draw_r });
            }
            if scene.commands.len > prev { scene.commands[prev].opacity = p.brush.first.a; }
        }
        return true;
    }

    // Fast GPU path 2: Solid border pass (uniform stroke or crisp edge hairlines)
    if p.brush.first.a == 0 && p.border.a > 0 && !p.dashed {
        let bw = q.widths;
        let uniform_b = bw.top == bw.right && bw.top == bw.bottom && bw.top == bw.left;
        if uniform_b && uniform_r && bw.top > 0 && !fine {
            let prev = scene.commands.len;
            scene.draw(mask, b, q.border.ink, Paint.Stroke { clamped_r, bw.top });
            if scene.commands.len > prev { scene.commands[prev].opacity = p.border.a; }
            return true;
        }
        if !p.rounded {
            if bw.top > 0 {
                let prev = scene.commands.len;
                scene.draw(mask, Rect { b.x, b.y, b.w, bw.top }, q.border.ink, Paint.Fill { 0 });
                if scene.commands.len > prev { scene.commands[prev].opacity = p.border.a; }
            }
            if bw.bottom > 0 {
                let prev = scene.commands.len;
                scene.draw(mask, Rect { b.x, b.y + b.h - bw.bottom, b.w, bw.bottom }, q.border.ink, Paint.Fill { 0 });
                if scene.commands.len > prev { scene.commands[prev].opacity = p.border.a; }
            }
            if bw.left > 0 {
                let prev = scene.commands.len;
                scene.draw(mask, Rect { b.x, b.y, bw.left, b.h }, q.border.ink, Paint.Fill { 0 });
                if scene.commands.len > prev { scene.commands[prev].opacity = p.border.a; }
            }
            if bw.right > 0 {
                let prev = scene.commands.len;
                scene.draw(mask, Rect { b.x + b.w - bw.right, b.y, bw.right, b.h }, q.border.ink, Paint.Fill { 0 });
                if scene.commands.len > prev { scene.commands[prev].opacity = p.border.a; }
            }
            return true;
        }
    }

    // Graceful GPU fallback if exotic software-rasterized quad exceeds texture budget (never black-screen!)
    if r.w > 8192 || r.h > 8192 || r.w * r.h > 4194304 {
        if p.brush.first.a > 0 {
            let prev = scene.commands.len;
            scene.draw(mask, b, q.background.first.ink, Paint.Fill { q.corners.top_left });
            if scene.commands.len > prev { scene.commands[prev].opacity = p.brush.first.a; }
        }
        return true;
    }
    let w = r.w as i64;
    let h = r.h as i64;
    let version = p.quad_revision();
    var start = scene.bytes.len;
    block {
        let cached = scene.images.get(key);
        if cached {
            if cached.version != version || cached.width != w || cached.height != h { return false; }
            start = cached.start;
        }
    }
    if start == scene.bytes.len {
        scene.append_quad(p, version);
        let added = scene.images.insert(key, ImageRef { version, w, h, start });
    }
    scene.draw(dest, dest, gray(255), Paint.Image { key, version, w, h, start });
    true
}
