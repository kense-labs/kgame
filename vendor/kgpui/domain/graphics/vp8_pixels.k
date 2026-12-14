namespace kgpui;
import math;
import std;

// Coordinates run from the lower left edge through the corner at 4,
// then along the top and into the four extended top-right samples.
fn vp8_angle(e: const i64[:], mode: i64, x: i64, y: i64) -> i64 {
    var center = 0;
    if mode == 2 { center = 5 + x; }
    else if mode == 3 { center = 3 - y; }
    else if mode == 4 { center = 6 + x + y; }
    else if mode == 5 { center = 4 + x - y; }
    else if mode == 6 || mode == 8 {
        let d = if mode == 6 { 1 } else { -1 };
        let t = if mode == 6 { 2 * x - y } else { 2 * y - x };
        if t >= 0 && t % 2 == 0 {
            let i = 4 + d * (t / 2);
            return (e[i] + e[i + d] + 1) / 2;
        }
        center = 4 + d * (if t < 0 { 1 + t } else { (t + 1) / 2 });
    } else if mode == 7 {
        let i = 5 + x + y / 2;
        if y % 2 == 0 && !(y == 2 && x == 3) { return (e[i] + e[i + 1] + 1) / 2; }
        center = i + 1;
        if x == 3 && y == 3 { center++; }
    } else {
        let i = 3 - y - x / 2;
        if i <= 0 { return e[0]; }
        if x % 2 == 0 { return (e[i] + e[i - 1] + 1) / 2; }
        center = i - 1;
    }
    (e[max(0, center - 1)] + 2 * e[center] + e[min(12, center + 1)] + 2) / 4
}
fn vp8_predict(p: u8[:], stride: i64, bx: i64, by: i64, size: i64, mode: i64) {
    let at = by * stride + bx;
    var edge = [0; 33];
    edge[size] = if by == 0 { 127 } else if bx == 0 { 129 } else { p[at - stride - 1] };
    var total = 0;
    var n = 0;
    for i in size {
        let a: i64 = if by > 0 { p[at - stride + i] } else { 127 };
        let l: i64 = if bx > 0 { p[at + i * stride - 1] } else { 129 };
        edge[size + 1 + i] = a;
        edge[size - 1 - i] = l;
        if size == 4 || by > 0 { total += a; n++; }
        if size == 4 || bx > 0 { total += l; n++; }
    }
    if size == 4 && mode >= 2 {
        let row = if bx % 16 == 12 { by - by % 16 } else { by };
        for i in 4 {
            edge[9 + i] = if row == 0 { 127 } else { p[(row - 1) * stride + min(stride - 1, bx + 4 + i)] };
        }
    }
    let dc = if n == 0 { 128 } else { (total + n / 2) / n };
    for y in size {
        for x in size {
            let value = if mode == 0 { dc }
                else if mode == 1 { clamp(edge[size + 1 + x] + edge[size - 1 - y] - edge[size], 0, 255) }
                else if size == 4 { vp8_angle(edge, mode, x, y) }
                else if mode == 2 { edge[size + 1 + x] } else { edge[size - 1 - y] };
            p[at + y * stride + x] = value as u8;
        }
    }
}
fn vp8_transform(v: i64[:], walsh: bool) {
    for pass in 2 {
        let step = if pass == 0 { 4 } else { 1 };
        for j in 4 {
            let i = j * (5 - step);
            let a = v[i];
            let b = v[i + step];
            let c = v[i + 2 * step];
            let d = v[i + 3 * step];
            if walsh {
                v[i] = a + b + c + d;
                v[i + step] = a + b - c - d;
                v[i + 2 * step] = a - b - c + d;
                v[i + 3 * step] = a - b + c - d;
            } else {
                let s = ((b * 85627) >> 16) + ((d * 35468) >> 16);
                let t = ((b * 35468) >> 16) - ((d * 85627) >> 16);
                v[i] = a + c + s;
                v[i + step] = a - c + t;
                v[i + 2 * step] = a - c - t;
                v[i + 3 * step] = a + c - s;
            }
        }
    }
    let bias = if walsh { 3 } else { 4 };
    for i in 16 { v[i] = (v[i] + bias) >> 3; }
}
fn vp8_residual(r: Vp8Reader&, data: const u8[:], p: const i64[:]) -> i64 {
    if r.vp8_bit(data, p[2]) == 0 { return 1; }
    if r.vp8_bit(data, p[3]) == 0 {
        if r.vp8_bit(data, p[4]) == 0 { return 2; }
        return 3 + r.vp8_bit(data, p[5]);
    }
    var group = 0;
    if r.vp8_bit(data, p[6]) == 0 { group = r.vp8_bit(data, p[7]); }
    else {
        let side = r.vp8_bit(data, p[8]);
        group = 2 + side * 2 + r.vp8_bit(data, p[9 + side]);
    }
    let bases = [5, 7, 11, 19, 35, 67];
    let offsets = [0, 1, 3, 6, 10, 15, 26];
    let probs = [159, 165, 145, 173, 148, 140, 176, 155, 140, 135, 180, 157, 141, 134, 130, 254, 254, 243, 230, 196, 177, 153, 140, 133, 130, 129];
    var extra = 0;
    for i in offsets[group]..offsets[group + 1] { extra = extra * 2 + r.vp8_bit(data, probs[i]); }
    bases[group] + extra
}
fn vp8_coefficients(r: Vp8Reader&, data: const u8[:], probs: const i64[:], q: Vp8Segment, kind: i64, above: i64&, left: i64&, v: i64[:], skip: bool) -> bool {
    let bands = [0, 1, 2, 3, 6, 4, 5, 6, 6, 6, 6, 6, 6, 6, 6, 7];
    let order = [0, 1, 4, 8, 5, 2, 3, 6, 9, 12, 13, 10, 7, 11, 14, 15];
    var context = above + left;
    var nz = 0;
    var check = true;
    let start = if kind == 0 { 1 } else { 0 };
    if !skip {
        for i in start..16 {
            let at = ((kind * 8 + bands[i]) * 3 + context) * 11;
            let p = probs[at..at + 11];
            if check && r.vp8_bit(data, p[0]) == 0 { break; }
            check = r.vp8_bit(data, p[1]) == 1;
            if !check { context = 0; continue; }
            let magnitude = r.vp8_residual(data, p);
            context = min(2, magnitude);
            nz = 1;
            let value = magnitude * (if i == 0 { q.dc[kind] } else { q.ac[kind] });
            v[order[i]] = if r.vp8_bit(data) == 1 { -value } else { value };
        }
    }
    above = nz;
    left = nz;
    nz != 0
}
fn vp8_reconstruct(r: Vp8Reader&, data: const u8[:], probs: const i64[:], q: Vp8Segment, b: Vp8Block&, top: Vp8Edge&, left: Vp8Edge&, plane: u8[:], stride: i64, mx: i64, my: i64, channel: i64) {
    let n = if channel == 0 { 4 } else { 2 };
    let kind = if channel != 0 { 2 } else if b.small { 3 } else { 0 };
    let base = if channel == 0 { 0 } else { 2 + channel * 2 };
    let x = mx * n * 4;
    let y = my * n * 4;
    var dc = [0; 16];
    if kind == 0 {
        if r.vp8_coefficients(data, probs, q, 1, top.nonzero[8], left.nonzero[8], dc, b.skip) {
            vp8_transform(dc, true);
            b.inner = true;
        }
    }
    if kind != 3 { vp8_predict(plane, stride, x, y, n * 4, if channel == 0 { b.mode[0] } else { b.uv }); }
    for j in n {
        for i in n {
            let bx = x + i * 4;
            let by = y + j * 4;
            let index = j * n + i;
            if kind == 3 { vp8_predict(plane, stride, bx, by, 4, b.mode[index]); }
            var v = [0; 16];
            v[0] = dc[index];
            let present = r.vp8_coefficients(data, probs, q, kind, top.nonzero[base + i], left.nonzero[base + j], v, b.skip);
            if present || v[0] != 0 {
                b.inner = true;
                vp8_transform(v, false);
                for row in 4 {
                    let at = (by + row) * stride + bx;
                    for col in 4 { plane[at + col] = clamp(v[row * 4 + col] + plane[at + col], 0, 255) as u8; }
                }
            }
        }
    }
}
// Centered 4:2:0 interpolation with edge replication. Keep six
// fractional bits through the studio-range YUV to RGB conversion.
fn vp8_rgb(out: u8[>..<]&, p: const u8[:], w: i64, h: i64) {
    let stride = ((w + 15) / 16) * 16;
    let area = stride * ((h + 15) / 16) * 16;
    let chroma = stride / 2;
    out.resize(w * h * 4, 255);
    for y in h {
        let row = y / 2 * chroma;
        let other = clamp(y / 2 + (if y % 2 == 0 { -1 } else { 1 }), 0, (h - 1) / 2) * chroma;
        for x in w {
            let col = x / 2;
            let near = clamp(col + (if x % 2 == 0 { -1 } else { 1 }), 0, (w - 1) / 2);
            var uv = [0; 2];
            for i in 2 {
                let base = area + i * (area / 4);
                let a: i64 = p[base + row + col];
                let b: i64 = p[base + row + near];
                let c: i64 = p[base + other + col];
                uv[i] = (9 * a + 3 * b + 3 * c + p[base + other + near] + 8) >> 4;
            }
            let light: i64 = p[y * stride + x];
            let l = (19077 * light) >> 8;
            let r = l + ((uv[1] * 26149) >> 8) - 14234;
            let g = l - ((uv[0] * 6419) >> 8) - ((uv[1] * 13320) >> 8) + 8708;
            let b = l + ((uv[0] * 33050) >> 8) - 17685;
            let at = (y * w + x) * 4;
            out[at] = clamp(r >> 6, 0, 255) as u8;
            out[at + 1] = clamp(g >> 6, 0, 255) as u8;
            out[at + 2] = clamp(b >> 6, 0, 255) as u8;
            out[at + 3] = 255;
        }
    }
}
