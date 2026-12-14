namespace kgpui;
import math;

// Separable eight-point inverse DCT. Cosine factors use 13 fractional
// bits. Retain two fractional bits after the column pass.
fn jpeg_idct_axis(values: i64[:], at: i64, step: i64, shift: i64) {
    let dc = values[at];
    let a = values[at + step];
    let b = values[at + 2 * step];
    let c = values[at + 3 * step];
    let d = values[at + 4 * step];
    let e = values[at + 5 * step];
    let f = values[at + 6 * step];
    let g = values[at + 7 * step];
    let bias = 1 << (shift - 1);
    if (a | b | c | d | e | f | g) == 0 {
        let flat = (dc * 8192 + bias) >> shift;
        for i in 8 { values[at + i * step] = flat; }
        return;
    }
    let sum = (dc + d) * 8192 + bias;
    let diff = (dc - d) * 8192 + bias;
    let even = [sum + 10703 * b + 4433 * f, diff + 4433 * b - 10704 * f,
        diff - 4433 * b + 10704 * f, sum - 10703 * b - 4433 * f];
    let shared = 9633 * (a + c + e + g);
    let outer = -7373 * (a + g);
    let inner = -20995 * (e + c);
    let left = shared - 3196 * (a + e);
    let right = shared - 16069 * (g + c);
    let odd = [left + outer + 12299 * a, right + inner + 25172 * c,
        left + inner + 16819 * e, right + outer + 2446 * g];
    for i in 4 {
        values[at + step * i] = (even[i] + odd[i]) >> shift;
        values[at + step * (7 - i)] = (even[i] - odd[i]) >> shift;
    }
}
fn jpeg_plane(p: JpegPlane&, coefficients: const i32[:], pixels: u8[:]) -> bool {
    if p.levels[0] == 0 { return false; }
    var work = [0; 64];
    for y in (p.height + 7) / 8 {
        let row = p.offset + y * 8 * p.stride;
        for x in (p.width + 7) / 8 {
            let base = row + x * 64;
            for i in 64 {
                let value = p.quant[i] * coefficients[base + i];
                if abs(value) > 8388608 { return false; }
                work[JPEG_ORDER[i]] = value;
            }
            for col in 8 { jpeg_idct_axis(work, col, 8, 11); }
            for j in 8 {
                jpeg_idct_axis(work, 8 * j, 1, 18);
                let dst = row + j * p.stride + x * 8;
                for i in 8 { pixels[dst + i] = clamp(128 + work[j * 8 + i], 0, 255) as u8; }
            }
        }
    }
    true
}
// Centered chroma samples. Alternate the tie direction to avoid a bias
// on flat gradients and replicate the last sample at odd image edges.
fn jpeg_sample(p: JpegPlane&, pixels: const u8[:], x: i64, y: i64, across: i64, down: i64) -> i64 {
    if p.h == across && p.v == down { return pixels[p.offset + y * p.stride + x]; }
    let u = x * p.h / across;
    let v = y * p.v / down;
    let row = p.offset + v * p.stride;
    let value: i64 = pixels[row + u];
    let horizontal = across == p.h * 2 && p.width > 2;
    let vertical = down == p.v * 2;
    if !horizontal && !vertical { return value; }
    let a = clamp(u + (if x % 2 == 0 { -1 } else { 1 }), 0, p.width - 1);
    let b = p.offset + clamp(v + (if y % 2 == 0 { -1 } else { 1 }), 0, p.height - 1) * p.stride;
    if horizontal && vertical {
        return (9 * value + 3 * (pixels[row + a] as i64) + 3 * (pixels[b + u] as i64) + pixels[b + a] + 8 - x % 2) / 16;
    }
    if horizontal && down == p.v { return (3 * value + pixels[row + a] + 1 + x % 2) / 4; }
    if vertical && across == p.h { return (3 * value + pixels[b + u] + 1 + y % 2) / 4; }
    value
}
fn jpeg_pixels(f: JpegFrame&, coefficients: const i32[:], out: u8[>..<]&) -> bool {
    var pixels: u8[>..<] = [];
    pixels.resize(f.samples, 0);
    for i in f.count {
        if !f.planes[i].jpeg_plane(coefficients, pixels) { return false; }
    }
    let rgb = f.count == 3 && !f.jfif && (f.adobe == 0 ||
        (f.adobe < 0 && f.planes[0].id == 82 && f.planes[1].id == 71 && f.planes[2].id == 66));
    let ycc = (f.count == 3 && !rgb) || (f.count == 4 && f.adobe == 2);
    out.resize(f.w * f.h * 4, 255);
    var values = [0; 4];
    for y in f.h {
        for x in f.w {
            for i in f.count { values[i] = f.planes[i].jpeg_sample(pixels, x, y, f.across, f.down); }
            let pos = (y * f.w + x) * 4;
            if ycc {
                let light = values[0];
                let blue = values[1] - 128;
                let red = values[2] - 128;
                values[0] = clamp(light + ((91881 * red + 32768) >> 16), 0, 255);
                values[1] = clamp(light + ((32768 - 22554 * blue - 46802 * red) >> 16), 0, 255);
                values[2] = clamp(light + ((116130 * blue + 32768) >> 16), 0, 255);
            }
            if f.count == 1 { values[1] = values[0]; values[2] = values[0]; }
            if f.count == 4 {
                // Adobe CMYK stores inverted channels. YCCK converts its
                // first three channels back to ordinary ink densities.
                let k = if f.adobe < 0 { 255 - values[3] } else { values[3] };
                for i in 3 {
                    let channel = if ycc || f.adobe < 0 { 255 - values[i] } else { values[i] };
                    values[i] = (channel * k + 127) / 255;
                }
            }
            for i in 3 { out[pos + i] = values[i] as u8; }
            out[pos + 3] = 255;
        }
    }
    true
}
