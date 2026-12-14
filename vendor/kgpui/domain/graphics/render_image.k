namespace kgpui;
import math;
import std;

// Straight-alpha RGBA8 canvases, including the visible result of every
// animation frame before disposal. Frame boundaries are in microseconds.
struct ImageFrame { end_us: i64, revision: i64 }
root struct RenderImage {
    width:  i64, height: i64, plays: i64, revision: i64,
    frames: ImageFrame[>..<], pixels: u8[>..<],
}
struct ImageInfo { width: i64, height: i64, plays: i64, revision: i64 }
fn image_info(image: RenderImage&) -> ImageInfo {
    ImageInfo { image.width, image.height, image.plays, image.revision }
}
struct ImageSample { index: i64, wait_us: i64 }
fn image_revision(data: const u8[:]) -> i64 {
    var h = 1;
    // 2^52 is congruent to 47 modulo the image revision prime.
    // The high part stays below 1022, so one final subtraction suffices.
    for b in data {
        let v = h * 1021 + b;
        h = (v & 4503599627370495) + 47 * (v >> 52);
    }
    if h >= 4503599627370449 { h - 4503599627370449 } else { h }
}
fn set_rgba(image: RenderImage&, width: i64, height: i64, pixels: const u8[:]) -> bool {
    if width <= 0 || height <= 0 || width > 4096 || height > 4096 || width * height * 4 != pixels.len { return false; }
    image.pixels.clear();
    image.pixels.append(pixels);
    image.finish_still(width, height);
    true
}
fn finish_still(image: RenderImage&, width: i64, height: i64) {
    let frame = ImageFrame { 0, image_revision(image.pixels) };
    image.width = width;
    image.height = height;
    image.plays = 1;
    image.revision = frame.revision;
    image.frames.clear();
    image.frames.push(frame);
}
fn sample_image(image: RenderImage&, elapsed_us: i64, reduced: bool = false) -> ImageSample {
    image.image_info().sample_frames(image.frames, elapsed_us, reduced)
}
fn sample_frames(image: ImageInfo, frames: const ImageFrame[:], elapsed_us: i64, reduced: bool = false) -> ImageSample {
    let last = frames.len - 1;
    if last < 0 { return ImageSample { -1, -1 }; }
    if last == 0 || reduced { return ImageSample { 0, -1 }; }
    let period = frames[last].end_us;
    if period <= 0 { return ImageSample { -1, -1 }; }
    let time = max(0, elapsed_us);
    // Comparing the quotient avoids multiplying long delays by the play count.
    if image.plays > 0 && time / period >= image.plays { return ImageSample { last, -1 }; }
    let phase = time % period;
    var lo = 0;
    var hi = last;
    while lo < hi {
        let mid = (lo + hi) / 2;
        if frames[mid].end_us <= phase { lo = mid + 1; } else { hi = mid; }
    }
    if lo == last && image.plays > 0 && time / period == image.plays - 1 { return ImageSample { last, -1 }; }
    ImageSample { lo, frames[lo].end_us - phase }
}

struct ImageStyle { fit: Fit, corners: CornerRadii, grayscale: bool, opacity: f32 = 1 }
struct ImagePlan {
    source: Rect, bounds: Rect, pixels: Rect, radii: f32[4], grayscale: bool, opacity: f32,
}
// Select the source tile once for the element. Additional masks restrict
// destination pixels only, preserving the sampling phase across split draws.
fn image_plan(asset: Asset, box: Rect, mask: Rect, style: ImageStyle, scale: f32 = 1) -> ImagePlan, bool {
    var plan = ImagePlan { grayscale: style.grayscale, opacity: style.opacity, .. };
    if asset.width < 1 || asset.height < 1 || asset.width > 4096 || asset.height > 4096 ||
        !(scale > 0 && scale <= 8 && style.opacity >= 0 && style.opacity <= 1) { return plan, false; }
    for v in [box.x, box.y, box.w, box.h, mask.x, mask.y, mask.w, mask.h] {
        if !is_finite(v) || abs(v) > 1000000 { return plan, false; }
    }
    let c = style.corners;
    let radii = [c.top_left, c.top_right, c.bottom_right, c.bottom_left];
    for radius in radii { if !(radius >= 0 && radius <= 1000000) { return plan, false; } }
    if box.w <= 0 || box.h <= 0 || mask.w <= 0 || mask.h <= 0 || style.opacity == 0 { return plan, true; }
    let fit = asset.fit_rect(box, style.fit);
    let visible = intersection(box, fit);
    plan.bounds = quad_bounds(visible, scale);
    plan.pixels = intersection(plan.bounds, quad_bounds(mask, scale));
    if plan.pixels.w <= 0 || plan.pixels.h <= 0 { plan.pixels = Rect { .. }; return plan, true; }
    if plan.pixels.w > 8192 || plan.pixels.h > 8192 || plan.pixels.w * plan.pixels.h > 4194304 { return plan, false; }
    let limit = min(visible.w, visible.h) / 2;
    for i in 4 { plan.radii[i] = min(limit, radii[i]) * scale; }
    let x = clamp(round((visible.x - fit.x) / fit.w * asset.width), 0.0, asset.width - 1);
    let y = clamp(round((visible.y - fit.y) / fit.h * asset.height), 0.0, asset.height - 1);
    let w = clamp(round(visible.w / fit.w * asset.width), 1.0, asset.width - x);
    let h = clamp(round(visible.h / fit.h * asset.height), 1.0, asset.height - y);
    plan.source = Rect { x, y, w, h };
    return plan, true;
}
struct ImageTap { first: i64, last: i64, weight: f32 }
fn image_tap(center: f32, extent: f32, offset: f32, span: f32, limit: i64) -> ImageTap {
    let position = clamp(offset + center * span / extent - 0.5, 0.0, limit - 1);
    let a = floor(position) as i64;
    ImageTap { a, min(a + 1, limit - 1), position - a }
}
fn image_sample(source: const u8[:], width: i64, u: ImageTap, v: ImageTap, gray: bool) -> QuadColor {
    let a = (v.first * width + u.first) * 4;
    let b = (v.first * width + u.last) * 4;
    let stride = (v.last - v.first) * width * 4;
    var channels: f32[4] = [0; 4];
    for j in 4 {
        let top = (1 - u.weight) * source[a + j] + u.weight * source[b + j];
        let bottom = (1 - u.weight) * source[a + stride + j] + u.weight * source[b + stride + j];
        channels[j] = ((1 - v.weight) * top + v.weight * bottom) / 255;
    }
    if gray {
        let luma = channels[0] * 0.2126 + channels[1] * 0.7152 + channels[2] * 0.0722;
        return QuadColor { luma, luma, luma, channels[3] };
    }
    QuadColor { channels[0], channels[1], channels[2], channels[3] }
}
fn image_coverage(p: ImagePlan, x: f32, y: f32) -> f32 {
    let left = x < p.bounds.w / 2;
    let top = y < p.bounds.h / 2;
    let i = if left { if top { 0 } else { 3 } } else { if top { 1 } else { 2 } };
    let r = p.radii[i];
    let a = r - min(x, p.bounds.w - x);
    let b = r - min(y, p.bounds.h - y);
    if a <= 0 || b <= 0 { return p.opacity; }
    p.opacity * clamp(r + 0.5 - sqrt(a * a + b * b), 0.0, 1.0)
}
