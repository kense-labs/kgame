namespace kgpui;
import math;
import std;

// A key frame has one arithmetic stream for prediction modes and
// up to eight independent streams for the residual rows (RFC 6386).
struct Vp8Reader { pos: i64, end: i64, span: i64 = 255, value: i64, failed: bool }
fn vp8_stream(data: const u8[:], begin: i64, end: i64) -> Vp8Reader {
    var r = Vp8Reader { pos: (begin + 1) * 8, end: end * 8, .. };
    if begin < end { r.value = data[begin]; }
    else { r.failed = true; }
    r
}
fn vp8_bit(r: Vp8Reader&, data: const u8[:], probability: i64 = 128) -> i64 {
    let split = 1 + (((r.span - 1) * probability) >> 8);
    let high = r.value >= split;
    if high { r.value -= split; r.span -= split; }
    else { r.span = split; }
    while r.span < 128 {
        r.span *= 2;
        r.value *= 2;
        if r.pos < r.end { r.value |= (data[r.pos >> 3] >> (7 - (r.pos & 7))) & 1; }
        else if r.pos >= r.end + 8 { r.failed = true; }
        r.pos++;
    }
    if high { 1 } else { 0 }
}
fn vp8_uint(r: Vp8Reader&, data: const u8[:], n: i64) -> i64 {
    var v = 0;
    for i in n { v = 2 * v + r.vp8_bit(data); }
    v
}
fn vp8_delta(r: Vp8Reader&, data: const u8[:], n: i64) -> i64 {
    if r.vp8_bit(data) == 0 { return 0; }
    let value = r.vp8_uint(data, n);
    if r.vp8_bit(data) == 1 { -value } else { value }
}
fn vp8_triplet(data: const u8[:], at: i64) -> i64 {
    let a: i64 = data[at];
    let b: i64 = data[at + 1];
    let c: i64 = data[at + 2];
    a + b * 256 + c * 65536
}
struct Vp8Segment {
    dc: i64[4], ac: i64[4], strength: i64,
}
struct Vp8Header {
    modes:  Vp8Reader, parts: Vp8Reader[8], count: i64,
    map:    bool, segment_prob: i64[3], segments: Vp8Segment[4],
    simple: bool, sharp: i64, intra_delta: i64, skip: i64 = -1, probs: i64[1056],
}
fn vp8_header(f: Vp8Header&, data: const u8[:]) -> bool {
    let size = vp8_triplet(data, 0) >> 5;
    if size < 1 || size + 10 > data.len { return false; }
    var r = vp8_stream(data, 10, 10 + size);
    if r.vp8_bit(data) != 0 { return false; }
    r.vp8_bit(data);
    var absolute = false;
    var q = [0; 4];
    var level = [0; 4];
    if r.vp8_bit(data) == 1 {
        f.map = r.vp8_bit(data) == 1;
        if r.vp8_bit(data) == 1 {
            absolute = r.vp8_bit(data) == 1;
            for i in 4 { q[i] = r.vp8_delta(data, 7); }
            for i in 4 { level[i] = r.vp8_delta(data, 6); }
        }
        if f.map {
            for i in 3 { f.segment_prob[i] = if r.vp8_bit(data) == 1 { r.vp8_uint(data, 8) } else { 255 }; }
        }
    }
    f.simple = r.vp8_bit(data) == 1;
    let base_level = r.vp8_uint(data, 6);
    f.sharp = r.vp8_uint(data, 3);
    var adjustment = 0;
    if r.vp8_bit(data) == 1 && r.vp8_bit(data) == 1 {
        for i in 8 {
            let delta = r.vp8_delta(data, 6);
            if i == 0 { adjustment = delta; }
            if i == 4 { f.intra_delta = delta; }
        }
    }
    f.count = 1 << r.vp8_uint(data, 2);
    var offset = 10 + size + 3 * (f.count - 1);
    if offset > data.len { return false; }
    for i in f.count {
        let end = if i + 1 == f.count { data.len } else { offset + vp8_triplet(data, 10 + size + 3 * i) };
        if end > data.len { return false; }
        f.parts[i] = vp8_stream(data, offset, end);
        offset = end;
    }
    let base_q = r.vp8_uint(data, 7);
    var d = [0; 5];
    for i in 5 { d[i] = r.vp8_delta(data, 4); }
    for i in 4 {
        let quant = q[i] + (if absolute { 0 } else { base_q });
        let ydc = VP8_DC[clamp(quant + d[0], 0, 127)];
        let yac = VP8_AC[clamp(quant, 0, 127)];
        let dc2 = 2 * VP8_DC[clamp(quant + d[1], 0, 127)];
        let ac2 = max(8, VP8_AC[clamp(quant + d[2], 0, 127)] * 155 / 100);
        let uvdc = VP8_DC[clamp(quant + d[3], 0, 117)];
        let uvac = VP8_AC[clamp(quant + d[4], 0, 127)];
        let strength = level[i] + (if absolute { 0 } else { base_level }) + adjustment;
        f.segments[i] = Vp8Segment { [ydc, dc2, uvdc, ydc], [yac, ac2, uvac, yac], strength };
    }
    r.vp8_bit(data);
    for i in 1056 {
        f.probs[i] = if r.vp8_bit(data, VP8_UPDATE[i]) == 1 { r.vp8_uint(data, 8) } else { VP8_TOKEN[i] };
    }
    if r.vp8_bit(data) == 1 { f.skip = r.vp8_uint(data, 8); }
    f.modes = r;
    !r.failed
}

struct Vp8Edge { mode: i64[4], nonzero: i64[9] }
struct Vp8Block { segment: i64, skip: bool, small: bool, mode: i64[16], uv: i64, inner: bool }
fn vp8_mode(r: Vp8Reader&, data: const u8[:], top: i64, left: i64) -> i64 {
    let p = (top * 10 + left) * 9;
    for i in 3 { if r.vp8_bit(data, VP8_MODE[p + i]) == 0 { return i; } }
    if r.vp8_bit(data, VP8_MODE[p + 3]) == 0 {
        if r.vp8_bit(data, VP8_MODE[p + 4]) == 0 { return 3; }
        return 5 + r.vp8_bit(data, VP8_MODE[p + 5]);
    }
    if r.vp8_bit(data, VP8_MODE[p + 6]) == 0 { return 4; }
    if r.vp8_bit(data, VP8_MODE[p + 7]) == 0 { return 7; }
    8 + r.vp8_bit(data, VP8_MODE[p + 8])
}
fn vp8_modes(f: Vp8Header&, data: const u8[:], top: Vp8Edge&, left: Vp8Edge&) -> Vp8Block {
    var b = Vp8Block { .. };
    var r = f.modes;
    if f.map {
        let side = r.vp8_bit(data, f.segment_prob[0]);
        b.segment = side * 2 + r.vp8_bit(data, f.segment_prob[side + 1]);
    }
    b.skip = f.skip >= 0 && r.vp8_bit(data, f.skip) == 1;
    b.small = r.vp8_bit(data, 145) == 0;
    if b.small {
        for y in 4 {
            for x in 4 {
                let mode = r.vp8_mode(data, top.mode[x], left.mode[y]);
                b.mode[4 * y + x] = mode;
                top.mode[x] = mode;
                left.mode[y] = mode;
            }
        }
    } else {
        let side = r.vp8_bit(data, 156);
        let modes = [0, 2, 3, 1];
        let mode = modes[side * 2 + r.vp8_bit(data, if side == 0 { 163 } else { 128 })];
        b.mode[0] = mode;
        for i in 4 { top.mode[i] = mode; left.mode[i] = mode; }
    }
    if r.vp8_bit(data, 142) == 1 {
        b.uv = if r.vp8_bit(data, 114) == 0 { 2 } else if r.vp8_bit(data, 183) == 0 { 3 } else { 1 };
    }
    f.modes = r;
    b
}
fn vp8_planes(planes: u8[>..<]&, data: const u8[:], filter: bool = true) -> i64, i64, bool {
    if data.len < 10 || (data[0] & 17) != 16 || (data[0] & 14) > 6 || data[3] != 157 || data[4] != 1 || data[5] != 42 { return 0, 0, false; }
    let w = vp8_triplet(data, 6) & 16383;
    let h = (vp8_triplet(data, 7) >> 8) & 16383;
    if w == 0 || h == 0 || w > 4096 || h > 4096 { return 0, 0, false; }
    let cols = (w + 15) / 16;
    let rows = (h + 15) / 16;
    let area = cols * rows * 256;
    planes.resize(area + area / 2, 0);
    var f = Vp8Header { .. };
    if !f.vp8_header(data) { return 0, 0, false; }
    var above: Vp8Edge[>..<] = [];
    above.resize(cols, Vp8Edge { .. });
    var levels: u8[>..<] = [];
    for y in rows {
        var left = Vp8Edge { .. };
        var r = f.parts[y % f.count];
        for x in cols {
            var b = f.vp8_modes(data, above[x], left);
            if f.modes.failed { return 0, 0, false; }
            let q = f.segments[b.segment];
            for c in 3 {
                let start = if c == 0 { 0 } else { area + (c - 1) * area / 4 };
                let stride = if c == 0 { cols * 16 } else { cols * 8 };
                r.vp8_reconstruct(data, f.probs, q, b, above[x], left, planes[start..], stride, x, y, c);
            }
            if !b.skip && r.failed { return 0, 0, false; }
            let level = clamp(q.strength + (if b.small { f.intra_delta } else { 0 }), 0, 63);
            levels.push((level + (if b.small || b.inner { 64 } else { 0 })) as u8);
        }
        f.parts[y % f.count] = r;
    }
    // Prediction must see unfiltered neighbours until all blocks are decoded.
    if filter {
        for y in rows {
            for x in cols {
                let code = levels[y * cols + x];
                let level: i64 = code & 63;
                vp8_filter(planes, cols * 16, x, y, 16, level, f.sharp, f.simple, code >= 64);
                if !f.simple {
                    for c in 2 { vp8_filter(planes[area + c * area / 4..], cols * 8, x, y, 8, level, f.sharp, false, code >= 64); }
                }
            }
        }
    }
    return w, h, true;
}
