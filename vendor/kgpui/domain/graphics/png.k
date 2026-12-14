namespace kgpui;
import binary;
import std;

struct PngInfo {
    w:       i64, h: i64, depth: i64, kind: i64, channels: i64, interlace: bool, orientation: i64 = 1,
    palette: u8[768], trans: u8[256], palette_size: i64, trans_size: i64,
}
fn png_crc(data: const u8[:], table: const u32[:]) -> u32 {
    var crc: u32 = 0xffffffff;
    for b in data { crc = table[(crc ^ b) & 255] ^ (crc >> 8); }
    crc ^ 0xffffffff
}
fn read_png(s: const u8[:], compressed: u8[>..]&) -> PngInfo, bool {
    let signature = [137 as u8, 80, 78, 71, 13, 10, 26, 10];
    var p = PngInfo { .. };
    if s.len < 45 || s.len > 67108864 || s[..8] != signature { return p, false; }
    var table = [0 as u32; 256];
    for i in table.len {
        var v = i as u32;
        for j in 8 {
            let odd = (v & 1) != 0;
            v >>= 1;
            if odd { v ^= 0xedb88320; }
        }
        table[i] = v;
    }
    var at = 8;
    var started = false;
    var ended = false;
    while s.len - at >= 12 {
        let n: i64 = binary::u32be(s, at);
        if n > s.len - at - 12 { return p, false; }
        let kind = s[at + 4..at + 8];
        for ch in kind {
            if !((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z')) { return p, false; }
        }
        let data = s[at + 8..at + 8 + n];
        if png_crc(s[at + 4..at + 8 + n], table) != binary::u32be(s, at + 8 + n) { return p, false; }
        if started && kind != "IDAT" { ended = true; }
        if at == 8 {
            if kind != "IHDR" || n != 13 { return p, false; }
            p.w = binary::u32be(data, 0);
            p.h = binary::u32be(data, 4);
            if p.w < 1 || p.h < 1 || p.w > 4096 || p.h > 4096 || data[10] != 0 || data[11] != 0 || data[12] > 1 { return p, false; }
            p.depth = data[8];
            p.kind = data[9];
            p.interlace = data[12] == 1;
            if p.kind == 0 || p.kind == 3 { p.channels = 1; }
            else if p.kind == 2 { p.channels = 3; }
            else if p.kind == 4 { p.channels = 2; }
            else if p.kind == 6 { p.channels = 4; }
            else { return p, false; }
            let packed = p.channels == 1 && (p.depth == 1 || p.depth == 2 || p.depth == 4);
            if !packed && p.depth != 8 && !(p.depth == 16 && p.kind != 3) { return p, false; }
        } else if kind == "eXIf" {
            p.orientation = exif_orientation(data);
        } else if kind == "PLTE" {
            if started || p.palette_size != 0 || p.trans_size != 0 || n < 3 || n > 768 || n % 3 != 0 || p.kind == 0 || p.kind == 4 { return p, false; }
            if p.kind == 3 && n / 3 > 1 << p.depth { return p, false; }
            p.palette_size = n; for j in n { p.palette[j] = data[j]; }
        } else if kind == "tRNS" {
            if started || p.trans_size > 0 || n == 0 { return p, false; }
            if !((p.kind == 0 && n == 2) || (p.kind == 2 && n == 6) || (p.kind == 3 && n <= p.palette_size / 3)) { return p, false; }
            if p.kind != 3 {
                for j in p.channels { if (binary::u16be(data, 2 * j) as i64) >= 1 << p.depth { return p, false; } }
            }
            p.trans_size = n; for j in n { p.trans[j] = data[j]; }
        } else if kind == "IDAT" {
            if ended || (p.kind == 3 && p.palette_size == 0) { return p, false; }
            compressed.append(data);
            started = true;
        } else if kind == "IEND" {
            return p, n == 0 && at + 12 == s.len && compressed.len > 0;
        } else if (kind[0] & 32) == 0 { return p, false; }
        at += n + 12;
    }
    return p, false;
}
struct PngPass { x: i64, y: i64, dx: i64, dy: i64 }
let passes = [
    PngPass { 0, 0, 8, 8 }, PngPass { 4, 0, 8, 8 }, PngPass { 0, 4, 4, 8 }, PngPass { 2, 0, 4, 4 },
    PngPass { 0, 2, 2, 4 }, PngPass { 1, 0, 2, 2 }, PngPass { 0, 1, 1, 2 }, PngPass { 0, 0, 1, 1 },
];
fn pass_size(p: PngInfo, pass: PngPass) -> i64, i64, i64 {
    let w = max(0, (p.w - pass.x + pass.dx - 1) / pass.dx);
    let h = max(0, (p.h - pass.y + pass.dy - 1) / pass.dy);
    return w, h, (w * p.channels * p.depth + 7) / 8;
}
fn paeth(left: i64, up: i64, corner: i64) -> i64 {
    let a = abs(up - corner);
    let b = abs(left - corner);
    let c = abs(left + up - 2 * corner);
    if a <= b && a <= c { return left; }
    if b <= c { return up; }
    corner
}
fn unfilter(data: u8[:], at: i64, n: i64, step: i64, first: bool) -> bool {
    let filter = data[at - 1];
    if filter > 4 { return false; }
    if filter == 0 { return true; }
    for i in n {
        let k = at + i;
        let a: i64 = if i < step { 0 } else { data[k - step] };
        let b: i64 = if first { 0 } else { data[k - n - 1] };
        let c: i64 = if first || i < step { 0 } else { data[k - n - 1 - step] };
        let prediction = if filter == 1 { a } else if filter == 2 { b } else if filter == 3 { (a + b) / 2 } else { paeth(a, b, c) };
        data[k] += prediction as u8;
    }
    true
}
fn png_row(p: PngInfo, src: const u8[:], out: u8[:], width: i64, stride: i64) -> bool {
    let maximum = (1 << p.depth) - 1;
    var values = [0 as u8; 4];
    for x in width {
        let dest = x * stride;
        var transparent = p.trans_size > 0;
        for j in p.channels {
            let k = x * p.channels + j;
            var v = 0;
            if p.depth == 16 { v = binary::u16be(src, k * 2); }
            else if p.depth == 8 { v = src[k]; }
            else {
                let bit = k * p.depth;
                v = ((src[bit / 8] as i64) >> (8 - p.depth - bit % 8)) & maximum;
            }
            if p.kind == 3 {
                if 3 * v >= p.palette_size { return false; }
                for i in 3 { out[dest + i] = p.palette[3 * v + i]; }
                out[dest + 3] = if v < p.trans_size { p.trans[v] } else { 255 };
            } else {
                if transparent && v != binary::u16be(p.trans, 2 * j) { transparent = false; }
                values[j] = ((v * 255 + maximum / 2) / maximum) as u8;
            }
        }
        if p.kind == 3 { continue; }
        let mono = p.kind == 0 || p.kind == 4;
        out[dest] = values[0];
        out[dest + 1] = if mono { values[0] } else { values[1] };
        out[dest + 2] = if mono { values[0] } else { values[2] };
        out[dest + 3] = if transparent { 0 } else if p.kind >= 4 { values[p.channels - 1] } else { 255 };
    }
    true
}
fn decode_png(rgba: u8[>..<]&, data: const u8[:]) -> i64, i64, bool {
    var compressed: u8[>..] = [];
    let p, ok = read_png(data, compressed);
    if !ok { return 0, 0, false; }
    png_pixels(rgba, p, compressed)
}
fn png_pixels(rgba: u8[>..<]&, p: PngInfo, compressed: const u8[:]) -> i64, i64, bool {
    let start = if p.interlace { 0 } else { 7 };
    let end = if p.interlace { 7 } else { 8 };
    var size = 0;
    for i in start..end {
        let w, h, n = p.pass_size(passes[i]);
        if w > 0 { size += h * (n + 1); }
    }
    var raw: u8[>..<] = [];
    raw.resize(size, 0);
    if !inflate_zlib(compressed, raw) { return 0, 0, false; }
    var pixels: u8[>..<] = [];
    pixels.resize(p.w * p.h * 4, 0);
    var pos = 0;
    let step = (p.channels * p.depth + 7) / 8;
    for i in start..end {
        let pass = passes[i];
        let w, h, n = p.pass_size(pass);
        if w == 0 { continue; }
        for y in h {
            let dst = 4 * ((pass.y + y * pass.dy) * p.w + pass.x);
            if !unfilter(raw, pos + 1, n, step, y == 0) || !p.png_row(raw[pos + 1..pos + 1 + n], pixels[dst..], w, 4 * pass.dx) { return 0, 0, false; }
            pos += n + 1;
        }
    }
    rgba.clear();
    rgba.append(pixels);
    return p.w, p.h, true;
}
