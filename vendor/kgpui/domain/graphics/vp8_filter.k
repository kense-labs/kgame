namespace kgpui;
import math;
import std;

fn vp8_edge(p: u8[:], pos: i64, step: i64, limit: i64, inner: i64, hev: i64, outer: bool, simple: bool) {
    let a: i64 = p[pos - 2 * step];
    let b: i64 = p[pos - step];
    let c: i64 = p[pos];
    let d: i64 = p[pos + step];
    if 2 * abs(b - c) + abs(a - d) / 2 > limit { return; }
    if !simple {
        for i in 3 {
            let l = pos - (i + 1) * step;
            let r = pos + i * step;
            if abs((p[l] as i64) - p[l - step]) > inner || abs((p[r] as i64) - p[r + step]) > inner { return; }
        }
    }
    let high = simple || abs(a - b) > hev || abs(c - d) > hev;
    let delta = clamp(3 * (c - b) + (if high || outer { clamp(a - d, -128, 127) } else { 0 }), -128, 127);
    if outer && !high {
        for i in 3 {
            let adjust = ((27 - 9 * i) * delta + 63) >> 7;
            let l = pos - (i + 1) * step;
            let r = pos + i * step;
            p[l] = clamp(p[l] + adjust, 0, 255) as u8;
            p[r] = clamp(p[r] - adjust, 0, 255) as u8;
        }
    } else {
        let right = min(127, delta + 4) >> 3;
        let left = min(127, delta + 3) >> 3;
        p[pos - step] = clamp(b + left, 0, 255) as u8;
        p[pos] = clamp(c - right, 0, 255) as u8;
        if !high {
            let half = (right + 1) >> 1;
            p[pos - 2 * step] = clamp(a + half, 0, 255) as u8;
            p[pos + step] = clamp(d - half, 0, 255) as u8;
        }
    }
}
fn vp8_filter(p: u8[:], stride: i64, x: i64, y: i64, size: i64, level: i64, sharp: i64, simple: bool, inside: bool) {
    if level == 0 { return; }
    var inner = level;
    if sharp != 0 { inner = clamp(level >> (if sharp > 4 { 2 } else { 1 }), 1, 9 - sharp); }
    let hev = if level >= 40 { 2 } else if level >= 15 { 1 } else { 0 };
    let base = (x + y * stride) * size;
    for axis in 2 {
        let step = if axis == 0 { 1 } else { stride };
        let along = if axis == 0 { stride } else { 1 };
        for i in size / 4 {
            if i == 0 {
                if (axis == 0 && x == 0) || (axis == 1 && y == 0) { continue; }
            } else if !inside { break; }
            let limit = level * 2 + inner + (if i == 0 { 4 } else { 0 });
            for j in size { vp8_edge(p, base + i * step * 4 + j * along, step, limit, inner, hev, i == 0, simple); }
        }
    }
}
