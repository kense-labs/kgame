namespace kgpui;
import math;

fn image_stamp(p: ImagePlan, asset: Asset) -> i64 {
    var h = raster_mix(asset.version, asset.width);
    h = raster_mix(h, asset.height);
    for v in [p.source.x, p.source.y, p.source.w, p.source.h, p.bounds.w, p.bounds.h,
        p.pixels.x - p.bounds.x, p.pixels.y - p.bounds.y, p.pixels.w, p.pixels.h, p.opacity] { h = raster_mix(h, v); }
    for v in p.radii { h = raster_mix(h, v); }
    h = raster_mix(h, if p.grayscale { 1 } else { 0 });
    h % 2251799813685248 + 2251799813685248
}
fn append_image(scene: Scene&, p: ImagePlan, asset: Asset, source: const u8[:], version: i64) {
    let w = p.pixels.w as i64;
    let h = p.pixels.h as i64;
    let start = scene.begin_raster(version, w * h * 4);
    if start < 0 { return; }
    let dx = p.pixels.x - p.bounds.x + 0.5;
    let dy = p.pixels.y - p.bounds.y + 0.5;
    var taps: ImageTap[>..<] = [];
    for x in w { taps.push(image_tap(dx + x, p.bounds.w, p.source.x, p.source.w, asset.width)); }
    for y in h {
        let v = image_tap(dy + y, p.bounds.h, p.source.y, p.source.h, asset.height);
        for x in w {
            let color = image_sample(source, asset.width, taps[x], v, p.grayscale);
            let ink = Color { quad_byte(color.r), quad_byte(color.g), quad_byte(color.b) };
            let alpha = quad_byte(color.a * p.image_coverage(dx + x, dy + y));
            scene.raster_pixel(start + 4 * (y * w + x), ink, alpha);
        }
    }
    scene.finish_raster(version, start);
}
fn paint_image(scene: Scene&, mask: Rect, box: Rect, image: RenderImage&, key: i64,
    style: ImageStyle = ImageStyle { .. }, frame: i64 = 0, scale: f32 = 1) -> bool {
    scene.paint_frames(mask, box, image.image_info(), image.frames, image.pixels, key, style, frame, scale)
}
fn paint_frames(scene: Scene&, mask: Rect, box: Rect, image: ImageInfo, frames: const ImageFrame[:], pixels: const u8[:], key: i64,
    style: ImageStyle = ImageStyle { .. }, frame: i64 = 0, scale: f32 = 1) -> bool {
    if key <= 0 || key > 9007199254740991 || frames.len == 0 || frame < 0 { return false; }
    // The cached index may outlive an asynchronous replacement.
    let index = min(frame, frames.len - 1);
    let asset = Asset { key, frames[index].revision, image.width, image.height };
    let p, ok = asset.image_plan(box, mask, style, scale);
    if !ok || asset.version < 0 || asset.version >= 4503599627370496 { return false; }
    let bytes = asset.width * asset.height * 4;
    if index >= pixels.len / bytes { return false; }
    let r = p.pixels;
    if r.w <= 0 || r.h <= 0 { return true; }
    let w = r.w as i64;
    let h = r.h as i64;
    let version = p.image_stamp(asset);
    var start = scene.bytes.len;
    block {
        let cached = scene.images.get(key);
        if cached {
            if cached.version != version || cached.width != w || cached.height != h { return false; }
            start = cached.start;
        }
    }
    if start == scene.bytes.len {
        scene.append_image(p, asset, pixels[index * bytes..(index + 1) * bytes], version);
        let added = scene.images.insert(key, ImageRef { version, w, h, start });
    }
    let dest = Rect { r.x / scale, r.y / scale, r.w / scale, r.h / scale };
    scene.draw(dest, dest, gray(255), Paint.Image { key, version, w, h, start });
    true
}
