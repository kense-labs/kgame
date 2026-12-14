namespace kgpui;
import binary;
import std;

// A bitmap file and the XOR plane in a classic icon share a DIB. All
// offsets here are relative to the DIB header, excluding the file header.
struct Dib {
    width:   i64, height: i64, depth: i64, top_down: bool, compression: i64,
    palette: i64, colors: i64, entry: i64, start: i64, length: i64, stride: i64,
    shift:   i64[4], maxima: i64[4],
}
fn dib_layout(d: Dib&, s: const u8[:], offset: i64, icon: bool) -> bool {
    if s.len < 12 { return false; }
    let size: i64 = binary::u32le(s, 0);
    if size > s.len { return false; }
    d.palette = size;
    if size == 12 {
        if binary::u16le(s, 8) != 1 { return false; }
        d.width = binary::u16le(s, 4);
        d.height = binary::u16le(s, 6);
        d.depth = binary::u16le(s, 10);
        d.entry = 3;
    } else {
        if size != 40 && size != 52 && size != 56 && size != 108 && size != 124 { return false; }
        if binary::u16le(s, 12) != 1 { return false; }
        d.width = binary::u32le(s, 4);
        d.height = binary::u32le(s, 8);
        if d.height >= 2147483648 {
            d.top_down = true;
            d.height = 4294967296 - d.height;
        }
        d.depth = binary::u16le(s, 14);
        d.compression = binary::u32le(s, 16);
        d.length = binary::u32le(s, 20);
        d.colors = binary::u32le(s, 32);
        d.entry = 4;
    }
    if icon {
        if d.height % 2 != 0 { return false; }
        d.height /= 2;
    }
    if d.width < 1 || d.height < 1 || d.width > 4096 || d.height > 4096 { return false; }
    let bits = d.depth;
    let kind = d.compression;
    if kind == 1 || kind == 2 {
        if d.top_down || icon || bits != (if kind == 1 { 8 } else { 4 }) { return false; }
    } else if kind == 3 || kind == 6 {
        if bits != 16 && bits != 32 { return false; }
        let n = if kind == 6 || size >= 56 { 4 } else { 3 };
        if size == 40 { d.palette += n * 4; }
        if d.palette < 40 + n * 4 || d.palette > s.len { return false; }
        var used = 0;
        for i in n {
            let mask: i64 = binary::u32le(s, 40 + i * 4);
            if mask == 0 {
                if i < 3 || kind == 6 { return false; }
                continue;
            }
            if mask >= 1 << bits || (mask & used) != 0 { return false; }
            used |= mask;
            var value = mask;
            while (value & 1) == 0 { value >>= 1; d.shift[i]++; }
            if (value & (value + 1)) != 0 { return false; }
            // Match the high eight bits used by GPUI for wide fields.
            while value > 255 { value >>= 1; d.shift[i]++; }
            d.maxima[i] = value;
        }
    } else if kind != 0 { return false; }
    if bits <= 8 {
        if bits != 1 && bits != 2 && bits != 4 && bits != 8 { return false; }
        if d.colors == 0 { d.colors = 1 << bits; }
        if d.colors > 1 << bits { return false; }
    } else if bits == 16 && kind == 0 {
        d.shift = [10, 5, 0, 0];
        d.maxima = [31, 31, 31, 0];
    } else if bits != 16 && bits != 24 && bits != 32 { return false; }
    let minimum = d.palette + d.entry * d.colors;
    d.start = if icon { minimum } else { offset };
    if d.start < minimum || d.start > s.len { return false; }
    d.stride = ((d.width * bits + 31) / 32) * 4;
    if kind == 1 || kind == 2 {
        if d.length == 0 { d.length = s.len - d.start; }
        return d.length <= s.len - d.start;
    }
    d.length = d.stride * d.height;
    d.length <= s.len - d.start
}
fn dib_index(d: Dib&, s: const u8[:], out: u8[:], pos: i64, index: i64) -> bool {
    if index >= d.colors { return false; }
    let at = d.palette + index * d.entry;
    out[pos] = s[at + 2];
    out[pos + 1] = s[at + 1];
    out[pos + 2] = s[at];
    out[pos + 3] = 255;
    true
}
// RLE positions are measured from the bottom left. Absolute runs are
// word-aligned even when the final nibble is unused.
fn dib_runs(d: Dib&, s: const u8[:], out: u8[:]) -> bool {
    let end = d.start + d.length;
    var at = d.start;
    var x = 0;
    var y = 0;
    for i in d.width * d.height {
        if !d.dib_index(s, out, i * 4, 0) { return false; }
    }
    while at + 2 <= end {
        let count: i64 = s[at];
        let value: i64 = s[at + 1];
        at += 2;
        if count == 0 && value <= 2 {
            if value == 1 { return true; }
            if y >= d.height { return false; }
            if value == 0 { x = 0; y++; continue; }
            if at + 2 > end { return false; }
            x += s[at];
            y += s[at + 1];
            if x >= d.width || y >= d.height { return false; }
            at += 2;
            continue;
        }
        let n = if count == 0 { value } else { count };
        if y >= d.height || x + n > d.width { return false; }
        let bytes = if count == 0 { (n * d.depth + 7) / 8 } else { 0 };
        if at + bytes + bytes % 2 > end { return false; }
        let start = 4 * ((d.height - 1 - y) * d.width + x);
        for i in n {
            let packed: i64 = if count == 0 { s[at + i * d.depth / 8] } else { value };
            let index = if d.depth == 8 { packed } else if i % 2 == 0 { packed >> 4 } else { packed & 15 };
            if !d.dib_index(s, out, start + i * 4, index) { return false; }
        }
        at += bytes + bytes % 2;
        x += n;
    }
    false
}
fn dib_pixels(d: Dib&, s: const u8[:], out: u8[>..<]&, icon: bool) -> bool {
    let w = d.width;
    let h = d.height;
    let bits = d.depth;
    let mask = d.start + d.length;
    let mask_stride = ((w + 31) / 32) * 4;
    let has_mask = icon && mask < s.len;
    if has_mask && mask_stride * h > s.len - mask { return false; }
    out.resize(w * h * 4, 0);
    if d.compression == 1 || d.compression == 2 { return d.dib_runs(s, out); }
    var any_alpha = false;
    for y in h {
        let row = d.start + y * d.stride;
        let dest = 4 * w * (if d.top_down { y } else { h - 1 - y });
        for x in w {
            let pos = dest + 4 * x;
            let at = row + x * bits / 8;
            if bits <= 8 {
                let byte: i64 = s[at];
                let index = (byte >> (8 - bits - (x * bits) % 8)) & ((1 << bits) - 1);
                if !d.dib_index(s, out, pos, index) { return false; }
            } else if d.maxima[0] != 0 {
                let raw: i64 = if bits == 16 { binary::u16le(s, at) } else { binary::u32le(s, at) };
                for c in 4 {
                    let m = d.maxima[c];
                    let v = (raw >> d.shift[c]) & m;
                    out[pos + c] = if m == 0 { 255 } else { ((v * 255 + m / 2) / m) as u8 };
                }
            } else {
                out[pos] = s[at + 2];
                out[pos + 1] = s[at + 1];
                out[pos + 2] = s[at];
                out[pos + 3] = if icon && bits == 32 { s[at + 3] } else { 255 };
                if out[pos + 3] != 0 { any_alpha = true; }
            }
        }
    }
    if icon {
        // Old 32-bit icons sometimes leave the reserved byte zero.
        let legacy = bits == 32 && d.compression == 0 && !any_alpha && has_mask;
        for y in h {
            let dest = 4 * w * (if d.top_down { y } else { h - 1 - y });
            for x in w {
                let alpha = dest + 4 * x + 3;
                if has_mask && ((s[mask + y * mask_stride + x / 8] >> (7 - x % 8)) & 1) != 0 { out[alpha] = 0; }
                else if legacy { out[alpha] = 255; }
            }
        }
    }
    true
}
fn decode_render_bmp(image: RenderImage&, data: const u8[:]) -> bool {
    if data.len < 26 || data.len > 67108864 || data[..2] != "BM" { return false; }
    let size:  i64 = binary::u32le(data, 2);
    let start: i64 = binary::u32le(data, 10);
    let end = if size == 0 { data.len } else { size };
    if end > data.len || start < 14 || start >= end { return false; }
    let s = data[14..end];
    var layout = Dib { .. };
    var pixels: u8[>..<] = [];
    layout.dib_layout(s, start - 14, false) && layout.dib_pixels(s, pixels, false) &&
        image.set_rgba(layout.width, layout.height, pixels)
}
