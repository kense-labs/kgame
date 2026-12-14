namespace kgpui;
import math;
import std;

struct JpegBits {
    at: i64, bits: i64, count: i64, failed: bool,
    dc: i64[4], run: i64,
}
struct JpegScan {
    first: i64, last: i64, high: i64, low: i64, count: i64,
    plane: i64[4], dc: i64[4], ac: i64[4],
}
// Stop before a marker. A stuffed FF 00 supplies exactly one byte.
fn jpeg_byte(b: JpegBits&, data: const u8[:]) -> bool {
    if b.at >= data.len { return false; }
    let v: i64 = data[b.at];
    if v == 255 {
        if b.at + 1 >= data.len || data[b.at + 1] != 0 { return false; }
        b.at++;
    }
    b.at++;
    b.bits = ((b.bits & ((1 << b.count) - 1)) << 8) | v;
    b.count += 8;
    true
}
fn jpeg_bits(b: JpegBits&, data: const u8[:], n: i64) -> i64 {
    while b.count < n {
        if !b.jpeg_byte(data) { b.failed = true; return 0; }
    }
    b.count -= n;
    (b.bits >> b.count) & ((1 << n) - 1)
}
fn jpeg_signed(b: JpegBits&, data: const u8[:], n: i64) -> i64 {
    if n == 0 { return 0; }
    let value = b.jpeg_bits(data, n);
    if value < 1 << (n - 1) { value + 1 - (1 << n) } else { value }
}
fn jpeg_symbol(b: JpegBits&, data: const u8[:], t: JpegCodes&) -> i64 {
    if b.count >= 8 || b.jpeg_byte(data) {
        let entry = t.quick[(b.bits >> (b.count - 8)) & 255];
        if entry != 0 { b.count -= entry >> 8; return entry & 255; }
    }
    var code = 0;
    for i in 1..t.longest + 1 {
        code = 2 * code + b.jpeg_bits(data, 1);
        if code < t.limit[i] { return t.values[t.base[i] + code - t.first[i]]; }
    }
    b.failed = true;
    0
}
fn jpeg_restart(b: JpegBits&, data: const u8[:], serial: i64) -> bool {
    if b.run != 0 || b.count > 7 || b.at >= data.len || data[b.at] != 255 { return false; }
    while b.at < data.len && data[b.at] == 255 { b.at++; }
    if b.at >= data.len || data[b.at] != 208 + serial % 8 { return false; }
    b.at++;
    b.count = 0;
    b.dc = [0; 4];
    true
}
// Annex G successive approximation. Existing nonzero coefficients take
// correction bits even when a run skips all remaining zero coefficients.
fn jpeg_refine(b: JpegBits&, data: const u8[:], t: JpegCodes&, band: i32[:], scan: JpegScan) -> bool {
    let step = 1 << scan.low;
    var k = scan.first;
    while k <= scan.last {
        var skip = 0;
        var fresh = 0;
        if b.run == 0 {
            let code = b.jpeg_symbol(data, t);
            skip = code >> 4;
            let size = code & 15;
            if size == 1 { fresh = if b.jpeg_bits(data, 1) == 1 { step } else { -step }; }
            else if size != 0 { return false; }
            else if skip == 15 { skip = 16; }
            else { b.run = (1 << skip) + b.jpeg_bits(data, skip); }
        }
        if b.failed { return false; }
        while k <= scan.last {
            let value: i64 = band[k];
            if value != 0 {
                if b.jpeg_bits(data, 1) == 1 && (abs(value) & step) == 0 {
                    band[k] = (if value > 0 { value + step } else { value - step }) as i32;
                }
            } else if b.run == 0 {
                if skip == 0 { break; }
                skip--;
            }
            k++;
            if b.run == 0 && skip == 0 && fresh == 0 { break; }
        }
        if b.run > 0 { b.run--; return !b.failed; }
        if skip != 0 { return false; }
        if fresh != 0 {
            if k > scan.last { return false; }
            band[k] = fresh as i32;
            k++;
        }
    }
    !b.failed
}
fn jpeg_block(f: JpegFrame&, b: JpegBits&, data: const u8[:], scan: JpegScan, i: i64, band: i32[:]) -> bool {
    let step = 1 << scan.low;
    if scan.first == 0 {
        if scan.high == 0 {
            let size = b.jpeg_symbol(data, f.codes[scan.dc[i]]);
            if size > 11 || b.failed { return false; }
            b.dc[i] += b.jpeg_signed(data, size);
            if abs(b.dc[i]) > 32767 { return false; }
            band[0] = (b.dc[i] * step) as i32;
        } else if b.jpeg_bits(data, 1) == 1 {
            band[0] = ((band[0]) | step) as i32;
        }
        if scan.last == 0 { return !b.failed; }
    }
    if scan.high != 0 { return b.jpeg_refine(data, f.codes[scan.ac[i]], band, scan); }
    if b.run > 0 { b.run--; return true; }
    var k = max(1, scan.first);
    while k <= scan.last {
        let code = b.jpeg_symbol(data, f.codes[scan.ac[i]]);
        if b.failed { return false; }
        let skip = code >> 4;
        let size = code & 15;
        if size == 0 {
            if skip == 15 { k += 16; if k > scan.last + 1 { return false; } continue; }
            if !f.progressive && skip != 0 { return false; }
            b.run = (1 << skip) - 1 + b.jpeg_bits(data, skip);
            return !b.failed;
        }
        k += skip;
        if k > scan.last || size > 10 { return false; }
        band[k] = (b.jpeg_signed(data, size) * step) as i32;
        k++;
    }
    !b.failed
}
fn jpeg_scan(f: JpegFrame&, header: const u8[:], data: const u8[:], at: i64&, coeff: i32[:], budget: i64&) -> bool {
    if header.len < 6 || f.count == 0 { return false; }
    let n: i64 = header[0];
    let end = n * 2 + 1;
    if n < 1 || n > f.count || header.len != end + 3 { return false; }
    let first: i64 = header[end];
    let last:  i64 = header[end + 1];
    let high:  i64 = header[end + 2] >> 4;
    let low:   i64 = header[end + 2] & 15;
    if f.progressive {
        if first > last || last > 63 || (first == 0 && last != 0) || (first > 0 && n != 1) ||
            low > 13 || high > 13 || (high > 0 && high != low + 1) { return false; }
    } else if first != 0 || last != 63 || high != 0 || low != 0 { return false; }
    var scan = JpegScan { first, last, high, low, n, .. };
    var cols = f.cols;
    var rows = f.rows;
    var blocks = 0;
    for i in n {
        let slot = header[1 + 2 * i];
        let tables: i64 = header[2 + 2 * i];
        let dc = tables >> 4;
        let ac = 4 + (tables & 15);
        if dc >= 4 || ac >= 8 || (first == 0 && high == 0 && f.codes[dc].longest == 0) ||
            (last > 0 && f.codes[ac].longest == 0) { return false; }
        var id = 0;
        while id < f.count && f.planes[id].id != slot { id++; }
        if id == f.count { return false; }
        scan.plane[i] = id;
        scan.dc[i] = dc;
        scan.ac[i] = ac;
        var p = f.planes[id];
        if first != 0 && p.levels[0] == 0 { return false; }
        if p.quant[0] == 0 {
            if f.tables[p.table * 64] == 0 { return false; }
            for j in 64 { p.quant[j] = f.tables[p.table * 64 + j]; }
        }
        for k in first..last + 1 {
            if p.levels[k] != (if high == 0 { 0 } else { high + 1 }) { return false; }
            p.levels[k] = low + 1;
        }
        f.planes[id] = p;
        if n == 1 { cols = (p.width + 7) / 8; rows = (p.height + 7) / 8; blocks = 1; }
        else { blocks += p.h * p.v; }
    }
    budget -= rows * cols * blocks * (last - first + 1);
    if blocks > 10 || budget < 0 { return false; }
    var b = JpegBits { at: at, .. };
    var mcu = 0;
    for y in rows {
        for x in cols {
            if f.restart > 0 && mcu > 0 && mcu % f.restart == 0 && !b.jpeg_restart(data, mcu / f.restart - 1) { return false; }
            for i in n {
                let id = scan.plane[i];
                let h = if n == 1 { 1 } else { f.planes[id].h };
                let v = if n == 1 { 1 } else { f.planes[id].v };
                for dy in v {
                    for dx in h {
                        let base = f.planes[id].offset + (y * v + dy) * f.planes[id].stride * 8 + (x * h + dx) * 64;
                        if !f.jpeg_block(b, data, scan, i, coeff[base..base + 64]) { return false; }
                    }
                }
            }
            mcu++;
        }
    }
    at = b.at;
    b.run == 0 && !b.failed && b.count <= 7
}
