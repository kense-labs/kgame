namespace kwrok;
import os;
import std;

// Pure-K PNG encoder (8-bit RGBA, uncompressed deflate stored blocks + IEEE CRC32 + Adler32).
// Used by `--screenshot <scene> <out.png>` to dump real Metal RGBA framebuffers directly to PNG.

fn push_be32(out: u8[>..]&, v: u32) {
    out.push(((v >> 24) & 255) as u8);
    out.push(((v >> 16) & 255) as u8);
    out.push(((v >> 8) & 255) as u8);
    out.push((v & 255) as u8);
}

fn push_le16(out: u8[>..]&, v: u32) {
    out.push((v & 255) as u8);
    out.push(((v >> 8) & 255) as u8);
}

fn crc32_bytes(data: const u8[:]) -> u32 {
    var crc: u32 = 0xffffffff;
    for b in data {
        crc ^= b;
        for _ in 0..8 {
            if (crc & 1) != 0 {
                crc = (crc >> 1) ^ 0xedb88320;
            } else {
                crc = crc >> 1;
            }
        }
    }
    crc ^ 0xffffffff
}

fn append_png_chunk(out: u8[>..]&, tag: const u8[:], payload: const u8[:]) {
    push_be32(out, payload.len as! u32);
    let crc_start = out.len;
    out.append(tag);
    out.append(payload);
    let crc = crc32_bytes(out[crc_start..]);
    push_be32(out, crc);
}

fn write_rgba_png(path: const u8[:], width: i64, height: i64, rgba_pixels: const u8[:]) -> bool {
    var png:u8[>..]=[];
    if !encode_rgba_png(width,height,rgba_pixels,png) { return false; }
    write_file_atomic(path,png)
}
fn encode_rgba_png(width:i64,height:i64,rgba_pixels:const u8[:],png:u8[>..]&) -> bool {
    png.clear();
    if width<=0 || height<=0 || width>rgba_pixels.len/4/height { return false; }

    // Build raw filtered scanlines (filter byte 0 = None before each RGBA row)
    let row_bytes = width * 4;
    let raw_len = height * (1 + row_bytes);
    var raw: u8[>..] = [];
    var s1: u32 = 1;
    var s2: u32 = 0;
    for y in 0..height {
        raw.push(0);
        s1 = (s1 + 0) % 65521;
        s2 = (s2 + s1) % 65521;
        let row_off = y * row_bytes;
        for x in 0..row_bytes {
            let b = rgba_pixels[row_off + x];
            raw.push(b);
            s1 += b;
            if s1 >= 65521 { s1 -= 65521; }
            s2 += s1;
            if s2 >= 65521 { s2 -= 65521; }
        }
    }
    let adler: u32 = (s2 << 16) | s1;

    // Wrap raw scanlines in valid zlib stored deflate blocks (max 65535 bytes per block)
    var zbuf: u8[>..] = [];
    zbuf.push(0x78); // CMF: deflate, 32K window
    zbuf.push(0x01); // FLG: no dict, check bits valid (0x7801 % 31 == 0)
    var pos: i64 = 0;
    while pos < raw.len {
        let rem = raw.len - pos;
        let chunk = if rem > 65535 { 65535 } else { rem };
        let is_final: u8 = if pos + chunk >= raw.len { 1 } else { 0 };
        zbuf.push(is_final);
        let len16 = chunk as! u32;
        push_le16(zbuf, len16);
        push_le16(zbuf, (~len16) & 0xffff);
        zbuf.append(raw[pos..pos + chunk]);
        pos += chunk;
    }
    push_be32(zbuf, adler);

    // Assemble PNG file
    png.append([137, 80, 78, 71, 13, 10, 26, 10]); // PNG signature

    var ihdr: u8[>..] = [];
    push_be32(ihdr, width as! u32);
    push_be32(ihdr, height as! u32);
    ihdr.push(8); // bit depth 8
    ihdr.push(6); // color type 6 = RGBA
    ihdr.push(0); // compression
    ihdr.push(0); // filter
    ihdr.push(0); // interlace
    append_png_chunk(png, "IHDR", ihdr);
    append_png_chunk(png, "IDAT", zbuf);
    append_png_chunk(png, "IEND", "");

    true
}
