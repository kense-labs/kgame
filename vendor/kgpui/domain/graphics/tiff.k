namespace kgpui;
import std;
import math;
import binary;

struct TiffField { at: i64, n: i64, unit: i64 }
struct TiffPage {
    little:  bool, tags: TiffField[348],
    w:       i64, h: i64, depth: i64, channels: i64, photo: i64, codec: i64, extra: i64,
    reverse: bool, separate: bool, predict: bool, floating: bool, tiled: bool,
    width:   i64, height: i64, cols: i64, rows: i64, offsets: i64, counts: i64,
}
fn tiff_get(p: TiffPage&, s: const u8[:], tag: i64, fallback: i64 = 0, index: i64 = 0) -> i64 {
    let field = p.tags[tag];
    if index >= field.n { return fallback; }
    let at = field.at + field.unit * index;
    if field.unit == 1 { return s[at]; }
    if field.unit == 2 { return exif_short(s, at, p.little); }
    exif_long(s, at, p.little)
}
fn tiff_directory(p: TiffPage&, s: const u8[:]) -> bool {
    if s.len < 14 || s.len > 67108864 { return false; }
    p.little = s[..2] == "II";
    if (!p.little && s[..2] != "MM") || exif_short(s, 2, p.little) != 42 { return false; }
    let offset = exif_long(s, 4, p.little);
    if offset < 8 || offset + 2 > s.len { return false; }
    let count = exif_short(s, offset, p.little);
    if offset + 6 + 12 * count > s.len { return false; }
    for i in count {
        let at = offset + 2 + 12 * i;
        let tag = exif_short(s, at, p.little);
        if tag >= 348 { continue; }
        let kind = exif_short(s, at + 2, p.little);
        if kind != 1 && kind != 3 && kind != 4 && kind != 7 { continue; }
        let n = exif_long(s, at + 4, p.little);
        let unit = if kind == 3 { 2 } else if kind == 4 { 4 } else { 1 };
        let start = if n * unit <= 4 { at + 8 } else { exif_long(s, at + 8, p.little) };
        if n * unit + start > s.len || p.tags[tag].n != 0 { return false; }
        p.tags[tag] = TiffField { start, n, unit };
    }
    p.w = p.tiff_get(s, 256);
    p.h = p.tiff_get(s, 257);
    if p.w < 1 || p.h < 1 || p.w > 4096 || p.h > 4096 { return false; }
    p.depth = p.tiff_get(s, 258, 1);
    p.channels = p.tiff_get(s, 277, 1);
    p.photo = p.tiff_get(s, 262, -1);
    p.codec = p.tiff_get(s, 259, 1);
    p.extra = p.tiff_get(s, 338);
    let samples = if p.photo == 2 || p.photo == 6 { 3 } else if p.photo == 5 { 4 } else { 1 };
    if p.photo < 0 || p.photo == 4 || p.photo > 6 || p.channels < samples || p.channels > min(4, samples + 1) || p.extra > 2 { return false; }
    if p.photo == 3 && (p.depth > 8 || p.tags[320].unit != 2 || p.tags[320].n != 3 * (1 << p.depth) || p.channels != 1) { return false; }
    if p.photo == 6 && p.codec != 7 { return false; }
    let planar = p.tiff_get(s, 284, 1);
    let fill = p.tiff_get(s, 266, 1);
    let predictor = p.tiff_get(s, 317, 1);
    if planar < 1 || planar > 2 || fill < 1 || fill > 2 || predictor < 1 || predictor > 2 { return false; }
    p.separate = planar == 2;
    p.reverse = fill == 2;
    p.predict = predictor == 2;
    let format = p.tiff_get(s, 339, 1);
    p.floating = p.depth == 32 && format == 3;
    if !p.floating && (format != 1 || (p.depth != 1 && p.depth != 2 && p.depth != 4 && p.depth != 8 && p.depth != 16)) { return false; }
    if p.predict && (p.depth < 8 || p.floating) { return false; }
    for i in p.channels {
        if p.tiff_get(s, 258, p.depth, i) != p.depth || p.tiff_get(s, 339, format, i) != format { return false; }
    }
    if p.codec != 1 && p.codec != 5 && p.codec != 7 && p.codec != 8 && p.codec != 32946 && p.codec != 32773 { return false; }
    p.tiled = p.tags[324].n != 0;
    p.width = if p.tiled { p.tiff_get(s, 322) } else { p.w };
    p.height = if p.tiled { p.tiff_get(s, 323) } else { min(p.h, p.tiff_get(s, 278, p.h)) };
    if p.width < 1 || p.height < 1 || p.width > 4096 || p.height > 4096 { return false; }
    p.cols = (p.w + p.width - 1) / p.width;
    p.rows = (p.h + p.height - 1) / p.height;
    p.offsets = if p.tiled { 324 } else { 273 };
    p.counts = if p.tiled { 325 } else { 279 };
    let parts = p.cols * p.rows * (if p.separate { p.channels } else { 1 });
    parts <= 65536 && p.tags[p.offsets].n == parts && p.tags[p.counts].n == parts
}

fn tiff_jpeg(p: TiffPage&, s: const u8[:], part: const u8[:], height: i64, buf: u8[>..<]&) -> bool {
    if p.depth != 8 || p.predict || p.separate || p.reverse || part.len < 4 || part[0] != 255 || part[1] != 216 { return false; }
    if p.photo != 1 && p.photo != 2 && p.photo != 6 { return false; }
    if p.channels != (if p.photo == 1 { 1 } else { 3 }) { return false; }
    let tables = p.tags[347];
    var stream: u8[>..] = [255, 216];
    if tables.n != 0 {
        if tables.unit != 1 || tables.n < 4 { return false; }
        let t = s[tables.at..tables.at + tables.n];
        if t[0] != 255 || t[1] != 216 || t[t.len - 2] != 255 || t[t.len - 1] != 217 { return false; }
        stream.append(t[2..t.len - 2]);
    }
    if p.photo == 2 {
        let rgb = [255 as u8, 238, 0, 14, 65, 100, 111, 98, 101, 0, 100, 0, 0, 0, 0, 0];
        stream.append(rgb);
    }
    stream.append(part[2..]);
    var ignored = 1;
    let w, h, ok = read_jpeg(buf, stream, ignored, p.width, height);
    ok && w == p.width && h == height
}
fn tiff_samples(p: TiffPage&, s: const u8[:], raw: const u8[:], out: u8[:], x: i64, y: i64, plane: i64) {
    let n = if p.separate { 1 } else { p.channels };
    let stride = (p.width * n * p.depth + 7) / 8;
    let maximum = (1 << p.depth) - 1;
    for j in min(p.height, p.h - y) {
        var prior = [0; 4];
        for i in min(p.width, p.w - x) {
            let pos = 4 * ((y + j) * p.w + x + i);
            if p.codec == 7 {
                let from = 4 * (j * p.width + i);
                for c in 4 { out[pos + c] = raw[from + c]; }
                continue;
            }
            for c in n {
                let bit = (i * n + c) * p.depth;
                let at = j * stride + bit / 8;
                var value = 0;
                if p.floating {
                    let v = tiff_float(raw, at, p.little);
                    value = if !(v > 0) { 0 } else if v >= 1 { 255 } else { floor(v * 255 + 0.5) as i64 };
                } else {
                    let packed: i64 = raw[at];
                    var sample = if p.depth == 16 { exif_short(raw, at, p.little) } else { (packed >> (8 - p.depth - bit % 8)) & maximum };
                    if p.predict {
                        sample = (sample + prior[c]) & maximum;
                        prior[c] = sample;
                    }
                    if p.photo == 3 {
                        for k in 3 {
                            let channel = p.tiff_get(s, 320, 0, sample + k * (maximum + 1));
                            out[pos + k] = (channel >> 8) as u8;
                        }
                        continue;
                    }
                    value = (sample * 255 + maximum / 2) / maximum;
                }
                out[pos + plane + c] = value as u8;
            }
        }
    }
}
fn tiff_color(p: TiffPage&, pixels: u8[:]) {
    if p.codec == 7 || p.photo == 3 || (p.photo == 2 && p.extra != 1) { return; }
    for i in p.w * p.h {
        let at = 4 * i;
        if p.photo == 5 {
            let black: i64 = pixels[at + 3];
            for c in 3 {
                let ink: i64 = pixels[at + c];
                pixels[at + c] = (((255 - black) * (255 - ink) + 127) / 255) as u8;
            }
            pixels[at + 3] = 255;
            continue;
        }
        if p.photo <= 1 {
            let gray: i64 = pixels[at];
            if p.channels == 2 { pixels[at + 3] = pixels[at + 1]; }
            for c in 3 { pixels[at + c] = (if p.photo == 0 { 255 - gray } else { gray }) as u8; }
        }
        let alpha: i64 = pixels[at + 3];
        if p.extra == 1 && alpha < 255 {
            for c in 3 {
                let v: i64 = pixels[at + c];
                pixels[at + c] = if alpha == 0 { 0 } else { min(255, (255 * v + alpha / 2) / alpha) as u8 };
            }
        }
    }
}
fn decode_render_tiff(image: RenderImage&, data: const u8[:]) -> bool {
    var p = TiffPage { .. };
    if !p.tiff_directory(data) { return false; }
    var raw:    u8[>..<] = [];
    var pixels: u8[>..<] = [];
    pixels.resize(p.w * p.h * 4, 255);
    let n = if p.separate { 1 } else { p.channels };
    let stride = (p.width * n * p.depth + 7) / 8;
    var budget = 268435456;
    for i in p.tags[p.offsets].n {
        let x = i % p.cols * p.width;
        let y = (i / p.cols) % p.rows * p.height;
        let height = if p.tiled { p.height } else { min(p.height, p.h - y) };
        let at = p.tiff_get(data, p.offsets, 0, i);
        let size = p.tiff_get(data, p.counts, 0, i);
        budget -= size + stride * height;
        if p.codec == 7 { budget -= p.tags[347].n; }
        if at < 8 || size < 1 || at + size > data.len || budget < 0 { return false; }
        let part = data[at..at + size];
        if p.codec == 7 {
            if !p.tiff_jpeg(data, part, height, raw) { return false; }
        } else if !tiff_expand(raw, part, stride * height, p.codec, p.reverse) { return false; }
        p.tiff_samples(data, raw, pixels, x, y, i / (p.cols * p.rows));
    }
    p.tiff_color(pixels);
    image.set_oriented(p.w, p.h, pixels, p.tiff_get(data, 274, 1))
}
fn tiff_float(data: const u8[:], at: i64, little: bool) -> f32 {
    if little { let v, ok = binary::read_f32le(data, at); return v; }
    let v, ok = binary::read_f32be(data, at);
    v
}
