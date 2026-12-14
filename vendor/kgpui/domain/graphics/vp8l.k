namespace kgpui;
import math;
import std;

// Packed ARGB arithmetic must never carry into the adjacent channel.
fn ll_sum(a: i64, b: i64) -> i64 {
    let mask = 0x00ff00ff;
    let lo = ((a & mask) + (b & mask)) & mask;
    let hi = (((a >> 8) & mask) + ((b >> 8) & mask)) & mask;
    lo | (hi << 8)
}
fn ll_average(a: i64, b: i64) -> i64 { (a & b) + (((a ^ b) & 0xfefefefe) >> 1) }
fn ll_predict(mode: i64, l: i64, t: i64, tl: i64, tr: i64) -> i64 {
    if mode == 0 { return 0xff000000; }
    if mode == 1 { return l; }
    if mode == 2 { return t; }
    if mode == 3 { return tr; }
    if mode == 4 { return tl; }
    if mode == 5 { return ll_average(ll_average(l, tr), t); }
    if mode == 6 { return ll_average(l, tl); }
    if mode == 7 { return ll_average(l, t); }
    if mode == 8 { return ll_average(tl, t); }
    if mode == 9 { return ll_average(t, tr); }
    if mode == 10 { return ll_average(ll_average(l, tl), ll_average(t, tr)); }
    var value = 0;
    var score = 0;
    for c in 4 {
        let shift = c * 8;
        let a = (l >> shift) & 255;
        let b = (t >> shift) & 255;
        let d = (tl >> shift) & 255;
        if mode == 11 { score += abs(b - d) - abs(a - d); }
        else {
            let mid = (a + b) / 2;
            let v = if mode == 12 { a + b - d } else { mid + (mid - d) / 2 };
            value |= clamp(v, 0, 255) << shift;
        }
    }
    if mode == 11 { if score < 0 { l } else { t } } else { value }
}
fn ll_signed(x: i64) -> i64 { ((x + 128) & 255) - 128 }
fn ll_color(v: i64, m: i64) -> i64 {
    let g = ll_signed(v >> 8);
    let red = ((v >> 16) + ((ll_signed(m) * g) >> 5)) & 255;
    let blue = v + ((ll_signed(m >> 8) * g) >> 5) + ((ll_signed(m >> 16) * ll_signed(red)) >> 5);
    (v & 0xff00ff00) | (red << 16) | (blue & 255)
}
struct LosslessTransform { kind: i64, width: i64, shift: i64, start: i64, colors: i64 }
fn ll_reverse(p: i64[>..<]&, h: i64, f: LosslessTransform, aux: const i64[:]) -> bool {
    let w = f.width;
    let across = ll_blocks(w, f.shift);
    if f.kind == 3 {
        // Expand backwards so packed source indices stay intact.
        let bits = 8 >> f.shift;
        p.resize(w * h, 0);
        for i in w * h {
            let at = w * h - i - 1;
            let x = at % w;
            let src = p[(at / w) * across + (x >> f.shift)];
            let index = (src >> (8 + ((x * bits) & 7))) & ((1 << bits) - 1);
            p[at] = if index < f.colors { aux[f.start + index] } else { 0 };
        }
    } else if f.kind == 2 {
        for i in w * h {
            let green = (p[i] >> 8) & 255;
            p[i] = ll_sum(p[i], green * 65537);
        }
    } else {
        for y in h {
            let row = f.start + (y >> f.shift) * across;
            for x in w {
                let at = y * w + x;
                let m = aux[row + (x >> f.shift)];
                if f.kind == 1 { p[at] = ll_color(p[at], m); continue; }
                var predicted = 0xff000000;
                if x == 0 {
                    if y != 0 { predicted = p[at - w]; }
                } else if y == 0 { predicted = p[at - 1]; }
                else {
                    let mode = (m >> 8) & 255;
                    if mode > 13 { return false; }
                    predicted = ll_predict(mode, p[at - 1], p[at - w], p[at - w - 1], p[at - w + 1]);
                }
                p[at] = ll_sum(p[at], predicted);
            }
        }
    }
    true
}
fn vp8_lossless(p: i64[>..<]&, s: const u8[:], w: i64, h: i64) -> bool {
    if w < 1 || h < 1 || w > 4096 || h > 4096 { return false; }
    var r = LosslessBits { .. };
    var transforms: LosslessTransform[4];
    var seen = 0;
    var count = 0;
    var width = w;
    var aux:  i64[>..<] = [];
    var tile: i64[>..<] = [];
    while r.ll_read(s, 1) == 1 {
        let kind = r.ll_read(s, 2);
        if (seen & (1 << kind)) != 0 { return false; }
        seen |= 1 << kind;
        var t = LosslessTransform { kind: kind, width: width, start: aux.len, .. };
        if kind == 3 {
            t.colors = r.ll_read(s, 8) + 1;
            t.shift = if t.colors <= 2 { 3 } else if t.colors <= 4 { 2 } else if t.colors <= 16 { 1 } else { 0 };
            width = ll_blocks(width, t.shift);
            if !r.ll_image(s, tile, t.colors, 1, false) { return false; }
            for i in 1..tile.len { tile[i] = ll_sum(tile[i], tile[i - 1]); }
            aux.append(tile);
        } else if kind != 2 {
            t.shift = r.ll_read(s, 3) + 2;
            if !r.ll_image(s, tile, ll_blocks(width, t.shift), ll_blocks(h, t.shift), false) { return false; }
            aux.append(tile);
        }
        transforms[count] = t;
        count++;
    }
    if !r.ll_image(s, p, width, h, true) { return false; }
    for i in count {
        if !ll_reverse(p, h, transforms[count - i - 1], aux) { return false; }
    }
    true
}
fn webp_alpha(out: u8[:], data: const u8[:], w: i64, h: i64) -> bool {
    if data.len < 2 || data[0] >= 32 || (data[0] & 3) > 1 { return false; }
    let method = data[0] & 3;
    let filter = (data[0] >> 2) & 3;
    var p: i64[>..<] = [];
    if method == 1 {
        if !vp8_lossless(p, data[1..], w, h) { return false; }
    } else if data.len != w * h + 1 { return false; }
    for y in h {
        for x in w {
            let i = y * w + x;
            let at = i * 4 + 3;
            var pred = 0;
            if filter != 0 && i != 0 {
                if x == 0 { pred = out[at - w * 4]; }
                else if y == 0 || filter == 1 { pred = out[at - 4]; }
                else if filter == 2 { pred = out[at - w * 4]; }
                else {
                    let l: i64 = out[at - 4];
                    pred = clamp(l + out[at - w * 4] - out[at - w * 4 - 4], 0, 255);
                }
            }
            let v: i64 = if method == 1 { (p[i] >> 8) & 255 } else { data[1 + i] };
            out[at] = ((pred + v) & 255) as u8;
        }
    }
    true
}
