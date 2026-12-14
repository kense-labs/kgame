namespace kgpui;
import std;

struct PnmHeader { at: i64, width: i64, height: i64, depth: i64, maximum: i64 }
fn pnm_space(c: u8) -> bool { c == 32 || (c >= 9 && c <= 13) }
fn pnm_skip(data: const u8[:], start: i64) -> i64 {
    var at = start;
    while at < data.len {
        if data[at] == 35 { while at < data.len && data[at] != 10 && data[at] != 13 { at++; } }
        else if pnm_space(data[at]) { at++; }
        else { break; }
    }
    at
}
fn pnm_num(data: const u8[:], pos: i64&) -> i64 {
    pos = pnm_skip(data, pos);
    let start = pos;
    var v = 0;
    while pos < data.len && data[pos] >= 48 && data[pos] <= 57 {
        v = v * 10 + data[pos] - 48;
        if v > 65535 { return -1; }
        pos++;
    }
    if pos == start || (pos < data.len && data[pos] != 35 && !pnm_space(data[pos])) { return -1; }
    v
}
// Consume exactly the header terminator. Binary samples may themselves
// contain whitespace or a comment marker.
fn pnm_begin(data: const u8[:], at: i64) -> i64 {
    var p = at;
    if p < data.len && data[p] == 35 { while p < data.len && data[p] != 10 && data[p] != 13 { p++; } }
    if p >= data.len || !pnm_space(data[p]) { return -1; }
    if data[p] == 13 && p + 1 < data.len && data[p + 1] == 10 { return p + 2; }
    p + 1
}
fn pam_header(data: const u8[:]) -> PnmHeader {
    var h = PnmHeader { .. };
    var pos = 2;
    var tuple = 0;
    var mono = false;
    for line in 6 {
        pos = pnm_skip(data, pos);
        let start = pos;
        while pos < data.len && !pnm_space(data[pos]) { pos++; }
        let key = data[start..pos];
        if key == "ENDHDR" {
            if (tuple != 0 && tuple != h.depth) || (mono && h.maximum != 1) { return PnmHeader { .. }; }
            while pos < data.len && (data[pos] == 32 || data[pos] == 9) { pos++; }
            if pos >= data.len || (data[pos] != 10 && data[pos] != 13 && data[pos] != 35) { break; }
            h.at = pnm_begin(data, pos);
            return h;
        }
        if key == "TUPLTYPE" && tuple == 0 {
            pos = pnm_skip(data, pos);
            let begin = pos;
            while pos < data.len && !pnm_space(data[pos]) { pos++; }
            let name = data[begin..pos];
            mono = name == "BLACKANDWHITE" || name == "BLACKANDWHITE_ALPHA";
            if name == "GRAYSCALE" || name == "BLACKANDWHITE" { tuple = 1; }
            else if name == "GRAYSCALE_ALPHA" || name == "BLACKANDWHITE_ALPHA" { tuple = 2; }
            else if name == "RGB" { tuple = 3; }
            else if name == "RGB_ALPHA" { tuple = 4; }
            else { break; }
            continue;
        }
        let n = pnm_num(data, pos);
        if n <= 0 { break; }
        if key == "WIDTH" && h.width == 0 { h.width = n; }
        else if key == "HEIGHT" && h.height == 0 { h.height = n; }
        else if key == "DEPTH" && h.depth == 0 { h.depth = n; }
        else if key == "MAXVAL" && h.maximum == 0 { h.maximum = n; }
        else { break; }
    }
    PnmHeader { .. }
}
fn decode_render_pnm(image: RenderImage&, data: const u8[:]) -> bool {
    if data.len < 4 || data.len > 67108864 || data[0] != 80 || data[1] < 49 || data[1] > 55 || !pnm_space(data[2]) { return false; }
    let kind = (data[1] as i64) - 48;
    var h = PnmHeader { .. };
    if kind == 7 { h = pam_header(data); }
    else {
        var p = 2;
        h.width = pnm_num(data, p);
        h.height = pnm_num(data, p);
        h.depth = if kind == 3 || kind == 6 { 3 } else { 1 };
        h.maximum = if kind == 1 || kind == 4 { 1 } else { pnm_num(data, p) };
        h.at = pnm_begin(data, p);
    }
    if h.at <= 0 || h.width < 1 || h.width > 4096 || h.height < 1 || h.height > 4096 || h.maximum < 1 || h.depth < 1 || h.depth > 4 { return false; }
    let bytes = if h.maximum > 255 { 2 } else { 1 };
    let stride = if kind == 4 { (h.width + 7) / 8 } else { h.width * h.depth * bytes };
    if h.height * stride > data.len - h.at && kind >= 4 { return false; }
    var out: u8[>..<] = [];
    var pos = h.at;
    for y in h.height {
        for x in h.width {
            var rgba = [255 as u8; 4];
            for c in h.depth {
                var v = 0;
                if kind == 1 {
                    pos = pnm_skip(data, pos);
                    if pos >= data.len || data[pos] < 48 || data[pos] > 49 { return false; }
                    v = 49 - data[pos];
                    pos++;
                } else if kind < 4 { v = pnm_num(data, pos); }
                else if kind == 4 { v = 1 - (((data[h.at + y * stride + x / 8] as i64) >> (7 - x % 8)) & 1); }
                else {
                    v = data[pos];
                    pos++;
                    if bytes == 2 { v = v * 256 + data[pos]; pos++; }
                }
                if v < 0 || v > h.maximum { return false; }
                rgba[c] = ((v * 255 + h.maximum / 2) / h.maximum) as u8;
            }
            if h.depth < 3 {
                if h.depth == 2 { rgba[3] = rgba[1]; }
                rgba[1] = rgba[0]; rgba[2] = rgba[0];
            }
            out.append(rgba);
        }
    }
    image.set_rgba(h.width, h.height, out)
}
