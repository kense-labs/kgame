namespace kgpui;
import std;

fn gif_lzw(out: u8[>..<]&, data: const u8[:], minimum: i64, limit: i64) -> bool {
    limit <= 16777216 && decode_lzw(out, data, minimum, limit, false)
}
fn gif_word(s: const u8[:], i: i64) -> i64 {
    s[i] + 256 * (s[i + 1] as i64)
}
fn gif_blocks(data: const u8[:], pos: i64&, out: u8[>..<]&, collect: bool) -> bool {
    out.clear();
    while pos < data.len {
        let size: i64 = data[pos];
        pos++;
        if size == 0 { return true; }
        if pos + size > data.len { return false; }
        if collect { out.append(data[pos..pos + size]); }
        pos += size;
    }
    false
}
fn gif_patch(patch: u8[>..<]&, indices: const u8[:], palette: const u8[:], f: FrameControl, transparent: i64, interlaced: bool) -> bool {
    patch.resize(4 * indices.len, 0);
    let start = [0, 4, 2, 1];
    let step = [8, 8, 4, 2];
    var src = 0;
    for pass in 4 {
        var y = start[pass];
        while y < f.h {
            var dest = 4 * y * f.w;
            for x in f.w {
                let index: i64 = indices[src];
                src++;
                if index == transparent {
                    patch[dest + 3] = 0;
                } else {
                    if index * 3 + 2 >= palette.len { return false; }
                    for c in 3 { patch[dest + c] = palette[index * 3 + c]; }
                    patch[dest + 3] = 255;
                }
                dest += 4;
            }
            y += if interlaced { step[pass] } else { 1 };
        }
        if !interlaced { break; }
    }
    true
}
fn gif_colors(flags: i64) -> i64 {
    if (flags & 128) == 0 { 0 } else { 6 << (flags & 7) }
}
fn decode_render_gif(out: RenderImage&, data: const u8[:]) -> bool {
    if data.len < 14 || data.len > 67108864 || (data[..6] != "GIF87a" && data[..6] != "GIF89a") { return false; }
    let w = gif_word(data, 6);
    let h = gif_word(data, 8);
    if w < 1 || h < 1 || w > 4096 || h > 4096 { return false; }
    let global_size = gif_colors(data[10]);
    var pos = 13 + global_size;
    if pos > data.len { return false; }
    var pending = RenderImage { width: w, height: h, plays: 1, .. };
    var canvas:     u8[>..<] = [];
    var compressed: u8[>..<] = [];
    var indices:    u8[>..<] = [];
    var patch:      u8[>..<] = [];
    var delay = 0;
    var disposal = 0;
    var transparent = -1;
    while pos < data.len {
        let tag = data[pos];
        pos++;
        if tag == 59 {
            return pending.frames.len > 0 && out.publish_animation(pending, data);
        }
        if tag == 33 {
            if pos >= data.len { return false; }
            let label = data[pos];
            pos++;
            if label == 249 {
                if pos + 6 > data.len || data[pos] != 4 || data[pos + 5] != 0 { return false; }
                let flags: i64 = data[pos + 1];
                disposal = (flags >> 2) & 7;
                if disposal > 3 { return false; }
                delay = gif_word(data, pos + 2);
                transparent = if (flags & 1) != 0 { data[pos + 4] } else { -1 };
                pos += 6;
                continue;
            }
            if label == 255 && pos + 12 <= data.len && data[pos] == 11 {
                let app = data[pos + 1..pos + 12];
                if app == "NETSCAPE2.0" || app == "ANIMEXTS1.0" {
                    pos += 12;
                    if pos + 5 > data.len || data[pos] != 3 || data[pos + 1] != 1 { return false; }
                    let loops = gif_word(data, pos + 2);
                    pending.plays = if loops == 0 { 0 } else { loops + 1 };
                }
            }
            if !gif_blocks(data, pos, compressed, false) { return false; }
            // A plain text block consumes its graphic control extension.
            if label == 1 { delay = 0; disposal = 0; transparent = -1; }
            continue;
        }
        if tag != 44 || pos + 9 > data.len || pending.frames.len >= 4096 ||
            pending.pixels.len + w * h * 4 > 134217728 { return false; }
        let f = FrameControl { x: gif_word(data, pos), y: gif_word(data, pos + 2),
            w:        gif_word(data, pos + 4), h: gif_word(data, pos + 6),
            delay_us: if delay == 0 { 10000 } else { delay * 10000 },
            dispose: if disposal < 2 { 0 } else { disposal - 1 }, over: true, .. };
        if f.w == 0 || f.h == 0 || f.x + f.w > w || f.y + f.h > h { return false; }
        let flags: i64 = data[pos + 8];
        pos += 9;
        let local = gif_colors(flags);
        let begin = if local == 0 { 13 } else { pos };
        let size = if local == 0 { global_size } else { local };
        pos += local;
        if size == 0 || pos >= data.len { return false; }
        let minimum: i64 = data[pos];
        pos++;
        if !gif_blocks(data, pos, compressed, true) || !gif_lzw(indices, compressed, minimum, f.w * f.h) ||
            !gif_patch(patch, indices, data[begin..begin + size], f, transparent, (flags & 64) != 0) { return false; }
        if canvas.len == 0 { canvas.resize(w * h * 4, 0); }
        pending.compose_frame(canvas, f, patch);
        delay = 0;
        disposal = 0;
        transparent = -1;
    }
    false
}
