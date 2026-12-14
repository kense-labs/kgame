namespace kgpui;
import math;
import std;

// RFC 9649 figure 20. Pack each neighbourhood offset as 16*y + x + 7.
let VP8L_DISTANCE = [
    23, 8, 24, 22, 39, 9, 40, 38, 25, 21, 41, 37,
    55, 10, 56, 54, 26, 20, 57, 53, 42, 36, 71, 11,
    72, 70, 27, 19, 58, 52, 73, 69, 43, 35, 87, 74,
    68, 59, 51, 12, 88, 86, 28, 18, 89, 85, 44, 34,
    75, 67, 90, 84, 60, 50, 103, 13, 104, 102, 29, 17,
    105, 101, 45, 33, 91, 83, 76, 66, 106, 100, 61, 49,
    119, 14, 120, 118, 92, 82, 30, 16, 107, 99, 77, 65,
    121, 117, 46, 32, 122, 116, 62, 48, 108, 98, 93, 81,
    15, 123, 115, 78, 64, 31, 47, 109, 97, 63, 124, 114,
    94, 80, 79, 125, 113, 110, 96, 95, 126, 112, 111, 127,
];
struct LosslessBits { pos: i64, failed: bool }
fn ll_read(r: LosslessBits&, s: const u8[:], n: i64) -> i64 {
    if r.pos + n > s.len * 8 { r.failed = true; return 0; }
    let start = r.pos / 8;
    let shift = r.pos % 8;
    var v: i64 = s[start];
    if n + shift > 8 { let b: i64 = s[start + 1]; v += b << 8; }
    if n + shift > 16 { let c: i64 = s[start + 2]; v += c << 16; }
    r.pos += n;
    (v >> shift) & ((1 << n) - 1)
}
// A negative link is a literal. The single-symbol tree consumes no bits.
fn ll_build(nodes: i64[>..<]&, lengths: const i64[:]) -> i64, bool {
    var counts = [0; 16];
    var only = 0;
    var used = 0;
    for i in lengths.len {
        let n = lengths[i];
        if n > 0 { counts[n]++; only = i; used++; }
    }
    if used == 1 { return -1 - only, true; }
    if used == 0 || nodes.len + 2 * used > 4194304 { return 0, false; }
    var code = [0; 16];
    for n in 1..16 {
        code[n] = 2 * (code[n - 1] + counts[n - 1]);
        if code[n] + counts[n] > 1 << n { return 0, false; }
    }
    if code[15] + counts[15] != 32768 { return 0, false; }
    let base = nodes.len;
    nodes.push(0);
    nodes.push(0);
    for i in lengths.len {
        let n = lengths[i];
        var at = base;
        for j in n {
            let slot = at + ((code[n] >> (n - j - 1)) & 1);
            if j + 1 == n { nodes[slot] = -1 - i; }
            else {
                if nodes[slot] == 0 {
                    nodes[slot] = nodes.len;
                    nodes.push(0);
                    nodes.push(0);
                }
                at = nodes[slot];
            }
        }
        if n != 0 { code[n]++; }
    }
    return base, true;
}
fn ll_symbol(r: LosslessBits&, s: const u8[:], nodes: const i64[:], root: i64) -> i64 {
    var at = root;
    while at >= 0 { at = nodes[at + r.ll_read(s, 1)]; }
    -1 - at
}
fn ll_tree(r: LosslessBits&, s: const u8[:], nodes: i64[>..<]&, size: i64) -> i64, bool {
    var lengths = [0; 2328];
    if r.ll_read(s, 1) == 1 {
        let two = r.ll_read(s, 1);
        let width = 1 + 7 * r.ll_read(s, 1);
        let a = r.ll_read(s, width);
        if a >= size { return 0, false; }
        lengths[a] = 1;
        if two == 0 { return -1 - a, !r.failed; }
        let b = r.ll_read(s, 8);
        if b >= size { return 0, false; }
        lengths[b] = 1;
    } else {
        let order = [17, 18, 0, 1, 2, 3, 4, 5, 16, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15];
        var lens = [0; 19];
        let n = 4 + r.ll_read(s, 4);
        for i in n { lens[order[i]] = r.ll_read(s, 3); }
        var scratch: i64[>..<] = [];
        let root, valid = ll_build(scratch, lens);
        if !valid { return 0, false; }
        var limit = size;
        if r.ll_read(s, 1) == 1 {
            let bits = 2 + 2 * r.ll_read(s, 3);
            limit = 2 + r.ll_read(s, bits);
            if limit > size { return 0, false; }
        }
        var pos = 0;
        var previous = 8;
        for i in limit {
            if pos == size { break; }
            let v = r.ll_symbol(s, scratch, root);
            if v <= 15 {
                lengths[pos] = v;
                pos++;
                if v != 0 { previous = v; }
            } else {
                let count = if v == 18 { 11 + r.ll_read(s, 7) } else { 3 + r.ll_read(s, v - 14) };
                if pos + count > size { return 0, false; }
                if v == 16 { for j in count { lengths[pos + j] = previous; } }
                pos += count;
            }
        }
    }
    if r.failed { return 0, false; }
    ll_build(nodes, lengths[..size])
}
fn ll_distance(r: LosslessBits&, s: const u8[:], code: i64) -> i64 {
    if code < 4 { return code + 1; }
    let bits = (code >> 1) - 1;
    1 + ((2 + (code & 1)) << bits) + r.ll_read(s, bits)
}
fn ll_blocks(size: i64, bits: i64) -> i64 { ((size - 1) >> bits) + 1 }
fn ll_cache(r: LosslessBits&, s: const u8[:]) -> i64 {
    if r.ll_read(s, 1) == 0 { return 0; }
    let size = r.ll_read(s, 4);
    if size < 1 || size > 11 { -1 } else { size }
}
fn ll_image(r: LosslessBits&, s: const u8[:], out: i64[>..<]&, w: i64, h: i64, main: bool) -> bool {
    let cache_bits = r.ll_cache(s);
    if cache_bits < 0 { return false; }
    var groups = 1;
    var shift = 0;
    var across = 0;
    var map: i64[>..<] = [];
    if main && r.ll_read(s, 1) == 1 {
        shift = r.ll_read(s, 3) + 2;
        across = ll_blocks(w, shift);
        let bits = r.ll_cache(s);
        if bits < 0 || !r.ll_decode(s, map, across, ll_blocks(h, shift), bits, 1, 0, 0, []) { return false; }
        for v in map { groups = max(groups, 1 + ((v >> 8) & 65535)); }
    }
    if groups > 4096 { return false; }
    r.ll_decode(s, out, w, h, cache_bits, groups, shift, across, map)
}
fn ll_decode(r: LosslessBits&, s: const u8[:], out: i64[>..<]&, w: i64, h: i64, cache_bits: i64, groups: i64, shift: i64, across: i64, map: const i64[:]) -> bool {
    let colors = if cache_bits > 0 { 1 << cache_bits } else { 0 };
    let sizes = [280 + colors, 256, 256, 256, 40];
    var roots: i64[>..<] = [];
    var nodes: i64[>..<] = [];
    for i in groups * 5 {
        let root, valid = r.ll_tree(s, nodes, sizes[i % 5]);
        if !valid { return false; }
        roots.push(root);
    }
    var cache = [0; 2048];
    let count = w * h;
    out.resize(count, 0);
    var pos = 0;
    while pos < count {
        var group = 0;
        if shift != 0 { group = 5 * ((map[((pos / w) >> shift) * across + ((pos % w) >> shift)] >> 8) & 65535); }
        let symbol = r.ll_symbol(s, nodes, roots[group]);
        let start = pos;
        if symbol < 256 {
            let red = r.ll_symbol(s, nodes, roots[group + 1]);
            let blue = r.ll_symbol(s, nodes, roots[group + 2]);
            let alpha = r.ll_symbol(s, nodes, roots[group + 3]);
            out[pos] = (alpha << 24) | (red << 16) | (symbol << 8) | blue;
            pos++;
        } else if symbol < 280 {
            let length = r.ll_distance(s, symbol - 256);
            let code = r.ll_symbol(s, nodes, roots[group + 4]);
            let distance = r.ll_distance(s, code);
            var offset = distance - 120;
            if distance <= 120 {
                let pair = VP8L_DISTANCE[distance - 1];
                offset = max(1, (pair >> 4) * w + (pair & 15) - 7);
            }
            if offset > pos || pos + length > count { return false; }
            for i in length { out[pos] = out[pos - offset]; pos++; }
        } else {
            out[pos] = cache[symbol - 280];
            pos++;
        }
        if r.failed { return false; }
        if cache_bits != 0 {
            for j in start..pos {
                let hash = (0x1e35a7bd * out[j]) & 0xffffffff;
                cache[hash >> (32 - cache_bits)] = out[j];
            }
        }
    }
    !r.failed
}
