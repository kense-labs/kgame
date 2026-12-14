namespace kgpui;
import math;
import std;

fn shadow_revision(p: ShadowPlan) -> i64 {
    var h: i64 = (p.ink.r as i64) * 65536 + (p.ink.g as i64) * 256 + p.ink.b;
    h = raster_mix(h, p.opacity);
    h = raster_mix(h, p.pixels.w);
    h = raster_mix(h, p.pixels.h);
    for i in 2 {
        if i == 1 && !p.inset { break; }
        let f = if i == 0 { p.shape } else { p.element };
        for v in [f.center.x - p.pixels.x, f.center.y - p.pixels.y, f.half.x, f.half.y, f.short_edge, f.inverse] {
            h = raster_mix(h, v);
        }
        for c in f.corners {
            h = raster_mix(h, c.radius);
            h = raster_mix(h, c.power);
            h = raster_mix(h, c.peak);
        }
    }
    h % 2251799813685248
}
fn clear_shadow_cache(scene: Scene&) { scene.clear_raster_cache(); }
fn append_shadow(scene: Scene&, plan: ShadowPlan, version: i64) {
    let r = plan.pixels;
    let w = r.w as i64;
    let h = r.h as i64;
    let bytes = w * h * 4;
    let start = scene.begin_raster(version, bytes);
    if start < 0 { return; }
    for y in h {
        for x in w {
            let idx = start + 4 * (w * y + x);
            let a = plan.shadow_alpha(r.x + x + 0.5, r.y + y + 0.5);
            scene.raster_pixel(idx, plan.ink, round(a * 255) as u8);
        }
    }
    scene.finish_raster(version, start);
}
struct ShadowDraw { key: i64, version: i64, start: i64, plan: ShadowPlan }
// Reserve one image key per input layer, including skipped layers. Check
// every draw in this pass before committing any commands or image bytes.
fn paint_shadow_layers(scene: Scene&, mask: Rect, box: Rect, radii: CornerRadii, layers: const BoxShadow[:], first_key: i64, inset: bool, scale: f32, opacity: f32, pixel_budget: i64 = 16777216) -> bool {
    if first_key <= 0 || layers.len > 9007199254740992 - first_key { return false; }
    var draws: ShadowDraw[>..<] = [];
    if pixel_budget < 0 { return false; }
    var remaining = min(pixel_budget, 16777216);
    for i in layers.len {
        if layers[i].inset != inset { continue; }
        let plan, valid = shadow_plan(mask, box, radii, layers[i], scale, opacity);
        if !valid { return false; }
        if plan.pixels.w <= 0 { continue; }
        let w = plan.pixels.w as i64;
        let h = plan.pixels.h as i64;
        let key = first_key + i;
        let version = plan.shadow_revision();
        var start = -1;
        let cached = scene.images.get(key);
        if cached {
            if cached.version != version || cached.width != w || cached.height != h { return false; }
            start = cached.start;
        } else {
            remaining -= w * h;
            if remaining < 0 { return false; }
        }
        draws.push(ShadowDraw { key, version, start, plan });
    }
    for d in draws {
        let p = d.plan;
        let r = p.pixels;
        let w = r.w as i64;
        let h = r.h as i64;
        let target = Rect { r.x / scale, r.y / scale, r.w / scale, r.h / scale };
        var start = d.start;
        if start < 0 {
            start = scene.bytes.len;
            scene.append_shadow(p, d.version);
            let added = scene.images.insert(d.key, ImageRef { d.version, w, h, start });
        }
        scene.draw(mask, target, gray(255), Paint.Image { d.key, d.version, w, h, start });
    }
    true
}
fn paint_drop_shadows(scene: Scene&, mask: Rect, box: Rect, radii: CornerRadii, layers: const BoxShadow[:], first_key: i64, scale: f32 = 1, opacity: f32 = 1) -> bool {
    scene.paint_shadow_layers(mask, box, radii, layers, first_key, false, scale, opacity)
}
fn paint_inset_shadows(scene: Scene&, mask: Rect, box: Rect, radii: CornerRadii, layers: const BoxShadow[:], first_key: i64, scale: f32 = 1, opacity: f32 = 1) -> bool {
    scene.paint_shadow_layers(mask, box, radii, layers, first_key, true, scale, opacity)
}
