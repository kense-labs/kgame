namespace kgpui;
import binary;
import math;
import std;

// ITU-T T.81, Huffman coded 8-bit DCT frames. Coefficients stay in
// zigzag order until the inverse transform, including across scans.
let JPEG_ORDER = [
    0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5,
    12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28,
    35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51,
    58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63,
];
struct JpegCodes {
    first: i64[17], limit: i64[17], base: i64[17], values: u8[256], quick: i64[256], longest: i64,
}
struct JpegPlane {
    id:     i64, h: i64, v: i64, table: i64, offset: i64, stride: i64, width: i64, height: i64,
    levels: i64[64], quant: i64[64],
}
struct JpegFrame {
    w:           i64, h: i64, count: i64, across: i64, down: i64, cols: i64, rows: i64, samples: i64,
    progressive: bool, restart: i64, adobe: i64 = -1, jfif: bool,
    planes:      JpegPlane[4], codes: JpegCodes[8], tables: i64[256],
}
fn jpeg_header(f: JpegFrame&, s: const u8[:], progressive: bool) -> bool {
    if s.len < 9 || s[0] != 8 || f.count != 0 { return false; }
    f.h = binary::u16be(s, 1);
    f.w = binary::u16be(s, 3);
    f.count = s[5];
    f.progressive = progressive;
    if f.w == 0 || f.h == 0 || f.w > 4096 || f.h > 4096 || s.len != 6 + 3 * f.count ||
        (f.count != 1 && f.count != 3 && f.count != 4) { return false; }
    for i in f.count {
        let p = 6 + 3 * i;
        let id = s[p];
        let h: i64 = s[p + 1] >> 4;
        let v: i64 = s[p + 1] & 15;
        if h < 1 || h > 4 || v < 1 || v > 4 || s[p + 2] > 3 { return false; }
        for j in i { if f.planes[j].id == id { return false; } }
        f.planes[i] = JpegPlane { id: id, h: h, v: v, table: s[p + 2], .. };
        f.across = max(f.across, h);
        f.down = max(f.down, v);
    }
    f.cols = (f.w + 8 * f.across - 1) / (8 * f.across);
    f.rows = (f.h + 8 * f.down - 1) / (8 * f.down);
    for i in f.count {
        var p = f.planes[i];
        p.width = (f.w * p.h + f.across - 1) / f.across;
        p.height = (f.h * p.v + f.down - 1) / f.down;
        p.stride = f.cols * p.h * 8;
        p.offset = f.samples;
        f.samples += p.stride * f.rows * p.v * 8;
        f.planes[i] = p;
    }
    f.samples <= 41943040
}
fn jpeg_quant(f: JpegFrame&, s: const u8[:]) -> bool {
    var at = 0;
    while at < s.len {
        let slot: i64 = s[at] & 15;
        let size: i64 = (s[at] >> 4) + 1;
        at++;
        if slot > 3 || size > 2 || at + 64 * size > s.len { return false; }
        for i in 64 {
            let q: i64 = if size == 1 { s[at] } else { binary::u16be(s, at) };
            if q == 0 { return false; }
            f.tables[slot * 64 + i] = q;
            at += size;
        }
    }
    at != 0
}
fn jpeg_codes(f: JpegFrame&, s: const u8[:]) -> bool {
    var at = 0;
    while at < s.len {
        if s.len - at < 17 { return false; }
        let slot: i64 = s[at] & 15;
        let kind: i64 = s[at] >> 4;
        if slot > 3 || kind > 1 { return false; }
        var table = JpegCodes { .. };
        var code = 0;
        var used = 0;
        for n in 1..17 {
            let count: i64 = s[at + n];
            code *= 2;
            // All-ones codes are reserved for padding.
            if code + count >= 1 << n || used + count > 256 || at + 17 + used + count > s.len { return false; }
            table.first[n] = code;
            table.limit[n] = code + count;
            table.base[n] = used;
            if count > 0 { table.longest = n; }
            for j in count {
                let value: i64 = s[at + 17 + used];
                if kind == 0 && value > 11 { return false; }
                table.values[used] = value as u8;
                if n <= 8 {
                    let start = code << (8 - n);
                    for k in 1 << (8 - n) { table.quick[start + k] = n * 256 + value; }
                }
                used++;
                code++;
            }
        }
        if used == 0 { return false; }
        f.codes[slot + kind * 4] = table;
        at += 17 + used;
    }
    at != 0
}

fn read_jpeg(out: u8[>..<]&, data: const u8[:], orientation: i64&, expected_w: i64 = 0, expected_h: i64 = 0) -> i64, i64, bool {
    if data.len < 4 || data.len > 67108864 || data[0] != 255 || data[1] != 216 { return 0, 0, false; }
    var f = JpegFrame { .. };
    var coeff: i32[>..<] = [];
    var at = 2;
    var budget = 536870912;
    var scans = 0;
    while at < data.len {
        if data[at] != 255 { break; }
        while at < data.len && data[at] == 255 { at++; }
        if at == data.len { break; }
        let tag = data[at];
        at++;
        if tag == 217 {
            if scans == 0 || !f.jpeg_pixels(coeff, out) { break; }
            return f.w, f.h, true;
        }
        if at + 2 > data.len { break; }
        let size: i64 = binary::u16be(data, at);
        if size < 2 || at + size > data.len { break; }
        let s = data[at + 2..at + size];
        at += size;
        if tag == 192 || tag == 193 || tag == 194 {
            if !f.jpeg_header(s, tag == 194) { break; }
            if expected_w != 0 && (expected_w != f.w || expected_h != f.h) { break; }
        } else if tag == 219 {
            if !f.jpeg_quant(s) { break; }
        } else if tag == 196 {
            if !f.jpeg_codes(s) { break; }
        } else if tag == 221 {
            if s.len != 2 { break; }
            f.restart = binary::u16be(s, 0);
        } else if tag == 218 {
            scans++;
            if scans > 256 || f.count == 0 { break; }
            if coeff.len == 0 { coeff.resize(f.samples, 0); }
            if !f.jpeg_scan(s, data, at, coeff, budget) { break; }
        } else if tag >= 224 && tag <= 239 {
            if tag == 224 && s.len >= 5 && s[..4] == "JFIF" && s[4] == 0 { f.jfif = true; }
            if tag == 225 && s.len >= 6 && s[..4] == "Exif" && s[4] == 0 && s[5] == 0 {
                orientation = exif_orientation(s[6..]);
            }
            if tag == 238 && s.len >= 12 && s[..5] == "Adobe" { f.adobe = s[11]; }
        } else if tag != 254 { break; }
    }
    return 0, 0, false;
}
fn decode_jpeg(out: u8[>..<]&, data: const u8[:]) -> i64, i64, bool {
    var orientation = 1;
    read_jpeg(out, data, orientation)
}
fn decode_render_jpeg(image: RenderImage&, data: const u8[:]) -> bool {
    var pixels: u8[>..<] = [];
    var orientation = 1;
    let w, h, ok = read_jpeg(pixels, data, orientation);
    ok && image.set_oriented(w, h, pixels, orientation)
}
