namespace kgpui;
import std;

fn exif_short(data: const u8[:], at: i64, little: bool) -> i64 {
    let a: i64 = data[at];
    let b: i64 = data[at + 1];
    if little { a + 256 * b } else { 256 * a + b }
}
fn exif_long(data: const u8[:], at: i64, little: bool) -> i64 {
    let a = exif_short(data, at, little);
    let b = exif_short(data, at + 2, little);
    if little { a + 65536 * b } else { 65536 * a + b }
}
// Only IFD0 describes the full image. Never follow thumbnail offsets
// or subdirectories, and ignore invalid optional metadata.
fn exif_orientation(data: const u8[:]) -> i64 {
    if data.len < 10 { return 1; }
    let little = data[..2] == "II";
    if (!little && data[..2] != "MM") || exif_short(data, 2, little) != 42 { return 1; }
    let offset = exif_long(data, 4, little);
    if offset < 8 || offset + 2 > data.len { return 1; }
    let entries = exif_short(data, offset, little);
    if offset + 2 + 12 * entries > data.len { return 1; }
    for i in entries {
        let at = offset + 2 + 12 * i;
        if exif_short(data, at, little) == 274 && exif_short(data, at + 2, little) == 3 &&
            exif_long(data, at + 4, little) == 1 {
            let value = exif_short(data, at + 8, little);
            if value >= 1 && value <= 8 { return value; }
        }
    }
    1
}
fn set_oriented(image: RenderImage&, w: i64, h: i64, pixels: const u8[:], orientation: i64) -> bool {
    if orientation <= 1 || orientation > 8 { return image.set_rgba(w, h, pixels); }
    if w < 1 || h < 1 || w > 4096 || h > 4096 || pixels.len != 4 * w * h { return false; }
    let swap = orientation >= 5;
    let width = if swap { h } else { w };
    let height = if swap { w } else { h };
    let flip_x = orientation == 2 || orientation == 3 || orientation == 6 || orientation == 7;
    let flip_y = orientation == 3 || orientation == 4 || orientation == 7 || orientation == 8;
    image.pixels.resize(pixels.len, 0);
    for y in height {
        let v = if flip_y { height - y - 1 } else { y };
        for x in width {
            let u = if flip_x { width - x - 1 } else { x };
            let source = 4 * (if swap { u * w + v } else { v * w + u });
            let at = (y * width + x) * 4;
            for c in 4 { image.pixels[at + c] = pixels[source + c]; }
        }
    }
    image.finish_still(width, height);
    true
}
