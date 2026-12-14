namespace kgpui;
import binary;

// Keep the content revision exactly representable in a browser Number.
// Translation by whole device pixels changes only the destination.
fn raster_mix(h: i64, v: f32) -> i64 {
    let bits: i64 = binary::bits_of_f32(v);
    (h * 1021 + bits) % 4503599627370449
}
// Shadows and sampled images use separate 51-bit ranges. The upper half of
// the 53-bit revision range is reserved for styled quads.
// Cached pixels outlive a frame. Commands always refer to scene.bytes,
// so recycling this bounded cache cannot invalidate queued draws.
fn clear_raster_cache(scene: Scene&) {
    scene.shadow_tiles.clear();
    scene.shadow_pixels.clear();
}
fn begin_raster(scene: Scene&, version: i64, bytes: i64) -> i64 {
    block {
        let tile = scene.shadow_tiles.get(version);
        if tile && tile + bytes <= scene.shadow_pixels.len {
            scene.bytes.append(scene.shadow_pixels[tile..tile + bytes]);
            return -1;
        }
    }
    if bytes + scene.shadow_pixels.len > 16777216 || scene.shadow_tiles.count >= 1024 {
        scene.clear_raster_cache();
    }
    let start = scene.shadow_pixels.len;
    scene.shadow_pixels.resize(start + bytes, 0);
    start
}
fn finish_raster(scene: Scene&, version: i64, start: i64) {
    let stored = scene.shadow_tiles.insert(version, start);
    scene.bytes.append(scene.shadow_pixels[start..]);
}
fn raster_pixel(scene: Scene&, idx: i64, ink: Color, alpha: u8) {
    scene.shadow_pixels[idx] = ink.r;
    scene.shadow_pixels[idx + 1] = ink.g;
    scene.shadow_pixels[idx + 2] = ink.b;
    scene.shadow_pixels[idx + 3] = alpha;
}
