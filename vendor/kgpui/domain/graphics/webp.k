namespace kgpui;
import std;

// Keep offsets while validating RIFF chunks. No borrowed input survives
// the call, including when a mutable download buffer backs the image.
struct WebpPayload { start: i64, end: i64, alpha: i64, alpha_end: i64, lossless: bool }
fn webp_size(data: const u8[:], at: i64) -> i64 {
    let high: i64 = data[at + 3];
    vp8_triplet(data, at) + (high << 24)
}
fn webp_chunk(data: const u8[:], pos: i64&) -> i64, i64, bool {
    if pos + 8 > data.len { return 0, 0, false; }
    let start = pos + 8;
    let size = webp_size(data, pos + 4);
    let end = start + size;
    pos = end + (size & 1);
    return start, end, pos <= data.len;
}
fn webp_record(p: WebpPayload&, tag: const u8[:], start: i64, end: i64) -> bool {
    if tag == "ALPH" {
        if p.alpha != 0 || p.start != 0 || end - start < 2 { return false; }
        p.alpha = start;
        p.alpha_end = end;
    } else if tag == "VP8 " || tag == "VP8L" {
        if p.start != 0 || end - start < 5 { return false; }
        p.lossless = tag == "VP8L";
        if p.lossless && p.alpha != 0 { return false; }
        p.start = start;
        p.end = end;
    }
    true
}
fn webp_pixels(out: u8[>..<]&, data: const u8[:], p: WebpPayload, width: i64, height: i64) -> i64, i64, bool {
    if p.start == 0 { return 0, 0, false; }
    let s = data[p.start..p.end];
    if p.lossless {
        if s[0] != 47 || s[4] >= 32 { return 0, 0, false; }
        let bits = webp_size(s, 1);
        let w = (bits & 16383) + 1;
        let h = ((bits >> 14) & 16383) + 1;
        if width != 0 && (width != w || height != h) { return 0, 0, false; }
        var pixels: i64[>..<] = [];
        if !vp8_lossless(pixels, s[5..], w, h) { return 0, 0, false; }
        out.resize(w * h * 4, 0);
        for i in pixels.len {
            let v = pixels[i];
            out[4 * i] = ((v >> 16) & 255) as u8;
            out[4 * i + 1] = ((v >> 8) & 255) as u8;
            out[4 * i + 2] = (v & 255) as u8;
            out[4 * i + 3] = (v >> 24) as u8;
        }
        return w, h, true;
    }
    if width != 0 && (s.len < 10 || (vp8_triplet(s, 6) & 16383) != width || ((vp8_triplet(s, 7) >> 8) & 16383) != height) { return 0, 0, false; }
    var planes: u8[>..<] = [];
    let w, h, ok = vp8_planes(planes, s);
    if !ok { return 0, 0, false; }
    vp8_rgb(out, planes, w, h);
    if p.alpha != 0 && !webp_alpha(out, data[p.alpha..p.alpha_end], w, h) { return 0, 0, false; }
    return w, h, true;
}
fn webp_frame(image: RenderImage&, canvas: u8[>..<]&, patch: u8[>..<]&, previous: FrameControl&, s: const u8[:]) -> bool {
    if s.len < 16 || image.frames.len >= 4096 || image.pixels.len + image.width * image.height * 4 > 134217728 { return false; }
    let delay = vp8_triplet(s, 12);
    let f = FrameControl { x: 2 * vp8_triplet(s, 0), y: 2 * vp8_triplet(s, 3),
           w: 1 + vp8_triplet(s, 6), h: 1 + vp8_triplet(s, 9),
           delay_us: if delay == 0 { 1000 } else { delay * 1000 }, dispose: s[15] & 1, over: (s[15] & 2) == 0, .. };
    if f.x + f.w > image.width || f.y + f.h > image.height { return false; }
    var pos = 16;
    var p = WebpPayload { .. };
    while pos < s.len {
        let start, end, valid = webp_chunk(s, pos);
        if !valid || !p.webp_record(s[start - 8..start - 4], start, end) { return false; }
    }
    let w, h, ok = webp_pixels(patch, s, p, f.w, f.h);
    if !ok { return false; }
    if canvas.len == 0 { canvas.resize(4 * image.width * image.height, 0); }
    image.compose_frame(canvas, f, patch, true, previous);
    previous = f;
    true
}
fn decode_render_webp(out: RenderImage&, data: const u8[:]) -> bool {
    if data.len < 20 || data.len > 67108864 || data[..4] != "RIFF" || data[8..12] != "WEBP" || webp_size(data, 4) + 8 != data.len { return false; }
    var p = WebpPayload { .. };
    var pending = RenderImage { .. };
    var canvas: u8[>..<] = [];
    var patch:  u8[>..<] = [];
    var pos = 12;
    var previous = FrameControl { .. };
    var animated = false;
    var started = false;
    var orientation = 1;
    while pos < data.len {
        let start, end, valid = webp_chunk(data, pos);
        if !valid { return false; }
        let tag = data[start - 8..start - 4];
        let s = data[start..end];
        if tag == "VP8X" {
            if start != 20 || s.len != 10 { return false; }
            pending.width = vp8_triplet(s, 4) + 1;
            pending.height = vp8_triplet(s, 7) + 1;
            if pending.width > 4096 || pending.height > 4096 { return false; }
            animated = (s[0] & 2) != 0;
        } else if tag == "ANIM" {
            if !animated || started || s.len != 6 { return false; }
            started = true;
            pending.plays = exif_short(s, 4, true);
        } else if tag == "ANMF" {
            if !started || !pending.webp_frame(canvas, patch, previous, s) { return false; }
        } else if tag == "EXIF" {
            if s.len >= 6 && s[..4] == "Exif" && s[4] == 0 && s[5] == 0 { orientation = exif_orientation(s[6..]); }
            else { orientation = exif_orientation(s); }
        } else if !p.webp_record(tag, start, end) { return false; }
    }
    if animated {
        if p.start != 0 || p.alpha != 0 || pending.frames.len == 0 { return false; }
        return out.publish_animation(pending, data);
    }
    let w, h, ok = webp_pixels(patch, data, p, pending.width, pending.height);
    ok && out.set_oriented(w, h, patch, orientation)
}
