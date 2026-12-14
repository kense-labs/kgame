namespace kgpui;
import std;

// PackBits control bytes describe literals, repeated bytes, or a no-op.
fn tiff_pack(data: const u8[:], out: u8[:]) -> bool {
    var src = 0;
    var at = 0;
    while src < data.len {
        let code: i64 = data[src];
        src++;
        if code == 128 { continue; }
        let count = if code < 128 { code + 1 } else { 257 - code };
        if at + count > out.len { return false; }
        if code < 128 {
            if src + count > data.len { return false; }
            for i in count { out[at + i] = data[src + i]; }
            src += count;
        } else {
            if src == data.len { return false; }
            for i in count { out[at + i] = data[src]; }
            src++;
        }
        at += count;
    }
    at == out.len
}
fn tiff_reverse_byte(b: u8) -> u8 {
    let v: i64 = b;
    let a = ((v & 85) << 1) | ((v >> 1) & 85);
    let c = ((a & 51) << 2) | ((a >> 2) & 51);
    (((c & 15) << 4) | (c >> 4)) as u8
}
fn tiff_expand(out: u8[>..<]&, s: const u8[:], size: i64, codec: i64, reverse: bool) -> bool {
    if codec == 1 && !reverse {
        if s.len < size { return false; }
        out.clear();
        out.append(s[..size]);
        return true;
    }
    if !reverse && codec == 5 { return decode_lzw(out, s, 8, size, true); }
    if !reverse && codec == 32773 { out.resize(size, 0); return tiff_pack(s, out); }
    var input: u8[>..] = [];
    if reverse { for b in s { input.push(tiff_reverse_byte(b)); } }
    else { input.append(s); }
    out.resize(size, 0);
    if codec == 32773 { return tiff_pack(input, out); }
    if codec == 5 { return decode_lzw(out, input, 8, size, true); }
    if codec == 8 || codec == 32946 { return inflate_zlib(input, out); }
    if codec != 1 || input.len < size { return false; }
    for i in size { out[i] = input[i]; }
    true
}
