namespace kgpui;
import binary;
import math;
import std;

// PNG Third Edition, section 11.3.6. The container pass in read_png
// checks every chunk length and CRC, including ancillary animation data.
fn apng_control(data: const u8[:], info: PngInfo, first: bool) -> FrameControl, bool {
    var f = FrameControl { .. };
    if data.len != 26 || data[24] > 2 || data[25] > 1 { return f, false; }
    f.w = binary::u32be(data, 4);
    f.h = binary::u32be(data, 8);
    f.x = binary::u32be(data, 12);
    f.y = binary::u32be(data, 16);
    if f.w < 1 || f.h < 1 || f.x + f.w > info.w || f.y + f.h > info.h { return f, false; }
    if first && (f.w != info.w || f.h != info.h) { return f, false; }
    let num: i64 = binary::u16be(data, 20);
    let den: i64 = binary::u16be(data, 22);
    let divisor = if den == 0 { 100 } else { den };
    f.delay_us = if num == 0 { 1000 } else { (num * 1000000 + divisor / 2) / divisor };
    f.dispose = data[24];
    f.over = data[25] == 1;
    f.from_default = first;
    return f, true;
}
fn decode_render_png(out: RenderImage&, data: const u8[:]) -> bool {
    var idat: u8[>..] = [];
    let info, ok = read_png(data, idat);
    if !ok { return false; }
    var fallback: u8[>..<] = [];
    let width, height, decoded = png_pixels(fallback, info, idat);
    if !decoded { return false; }
    var pending = RenderImage { width: width, height: height, .. };
    var canvas:     u8[>..<] = [];
    var patch:      u8[>..<] = [];
    var compressed: u8[>..]  = [];
    var count = 0;
    var next = 0;
    var started = false;
    var f = FrameControl { .. };
    var at = 8;
    while at < data.len {
        let n: i64 = binary::u32be(data, at);
        let tag = data[at + 4..at + 8];
        let payload = data[at + 8..at + 8 + n];
        at += n + 12;
        if tag == "acTL" {
            if started || count != 0 || n != 8 { return false; }
            count = binary::u32be(payload, 0);
            if count < 1 || count > 4096 || count * fallback.len > 134217728 { return false; }
            pending.plays = binary::u32be(payload, 4);
            if pending.plays > 2147483647 { return false; }
            canvas.resize(fallback.len, 0);
        } else if tag == "IDAT" { started = true; }
        else if tag == "fdAT" {
            if f.w == 0 || f.from_default || n < 4 || binary::u32be(payload, 0) != next { return false; }
            next++;
            compressed.append(payload[4..]);
        } else if tag == "fcTL" || tag == "IEND" {
            if f.w != 0 {
                if !started { return false; }
                if f.from_default { pending.compose_frame(canvas, f, fallback); }
                else {
                    var sub = info;
                    sub.w = f.w;
                    sub.h = f.h;
                    if compressed.len == 0 { return false; }
                    let w, h, valid = png_pixels(patch, sub, compressed);
                    if !valid { return false; }
                    pending.compose_frame(canvas, f, patch);
                    compressed.clear();
                }
            }
            if tag == "IEND" { break; }
            if pending.frames.len >= count || n != 26 || binary::u32be(payload, 0) != next { return false; }
            let control, valid = apng_control(payload, info, !started);
            if !valid { return false; }
            f = control;
            next++;
        }
    }
    if count == 0 { return out.set_oriented(width, height, fallback, info.orientation); }
    if pending.frames.len != count { return false; }
    out.publish_animation(pending, data)
}

// Preserve the original API for callers that compose PNG patches.
fn apng_frame(image: RenderImage&, canvas: u8[:], f: FrameControl, patch: const u8[:]) {
    image.compose_frame(canvas, f, patch);
}
fn apng_blend(canvas: u8[:], at: i64, patch: const u8[:], src: i64, over: bool) {
    blend_patch(canvas, at, patch, src, over);
}
