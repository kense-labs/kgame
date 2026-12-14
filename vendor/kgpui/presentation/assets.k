namespace kgpui;
import std;
import math;

fn image_asset(scene: Scene&, mask: Rect, box: Rect, asset: Asset, fit: Fit) -> bool {
    if asset.key <= 0 || asset.version < 0 || asset.width <= 0 || asset.height <= 0 { return false; }
    let rect = asset.fit_rect(box, fit);
    scene.draw(intersection(mask, box), rect, gray(255), Paint.Asset { asset.key, asset.version });
    true
}

// Separable moving average with transparent padding. A constant denominator
// preserves coverage near the edges of the image.
fn blur_axis(src: const f32[:], dst: f32[:], width: i64, height: i64, radius: i64, vertical: bool) {
    let lines = if vertical { width } else { height };
    let len = if vertical { height } else { width };
    let stride = if vertical { width } else { 1 };
    for line in lines {
        let base = if vertical { line } else { line * width };
        var sum: f64 = 0;
        for i in min(len, radius) { sum += src[base + i * stride]; }
        for i in len {
            if i + radius < len { sum += src[base + (i + radius) * stride]; }
            if i > radius { sum -= src[base + (i - radius - 1) * stride]; }
            dst[base + i * stride] = (sum / (2 * radius + 1)) as f32;
        }
    }
}
struct Shadow { x: f32, y: f32, radius: f32, blur: i64, opacity: f32, ink: Color }
// The box is in logical pixels. Blur is the radius of each of three box
// filters. Cache the generated RGBA payload in the scene under key/version.
fn shadow(scene: Scene&, mask: Rect, r: Rect, key: i64, version: i64, s: Shadow) -> bool {
    for v in [r.w, r.h, r.x, r.y, s.opacity, s.radius, s.x, s.y] { if !is_finite(v) { return false; } }
    if s.blur < 0 || s.blur > 128 || s.radius < 0 || s.opacity < 0 || s.opacity > 1 ||
        r.w <= 0 || r.h <= 0 || r.w > 4096 || r.h > 4096 || key <= 0 || version < 0 { return false; }
    let margin = s.blur * 3;
    let w = (ceil(r.w) as i64) + 2 * margin;
    let h = (ceil(r.h) as i64) + 2 * margin;
    if w * h > 4194304 { return false; }
    let box = Rect { r.x + s.x - margin, r.y + s.y - margin, w, h };
    let visible = intersection(box, mask);
    if visible.w <= 0 || visible.h <= 0 || s.opacity == 0 { return true; }
    block {
        let cached = scene.images.get(key);
        if cached {
            if cached.version != version || cached.width != w || cached.height != h { return false; }
            scene.draw(mask, box, gray(255), Paint.Image { key, version, w, h, cached.start });
            return true;
        }
    }
    var alpha: f32[>..<] = [];
    var temp:  f32[>..<] = [];
    alpha.resize(w * h, 0);
    let corner = min(s.radius, min(r.w, r.h) / 2);
    for y in margin..h - margin {
        let dy = abs(y - margin + 0.5 - r.h / 2) - r.h / 2 + corner;
        for x in margin..w - margin {
            let dx = abs(x - margin + 0.5 - r.w / 2) - r.w / 2 + corner;
            alpha[y * w + x] = clamp(corner + 0.5 - sqrt(max(dx, 0.0) * max(dx, 0.0) + max(dy, 0.0) * max(dy, 0.0)) - min(0.0, max(dx, dy)), 0.0, 1.0);
        }
    }
    if s.blur > 0 {
        temp.resize(w * h, 0);
        for pass in 3 {
            blur_axis(alpha, temp, w, h, s.blur, false);
            blur_axis(temp, alpha, w, h, s.blur, true);
        }
    }
    var bytes: u8[>..<] = [];
    bytes.resize(w * h * 4, 0);
    for i in alpha.len {
        bytes[i * 4] = s.ink.r;
        bytes[i * 4 + 1] = s.ink.g;
        bytes[i * 4 + 2] = s.ink.b;
        bytes[i * 4 + 3] = round(clamp(alpha[i] * s.opacity, 0.0, 1.0) * 255) as u8;
    }
    scene.image_rgba(mask, box, key, version, w, h, bytes)
}
