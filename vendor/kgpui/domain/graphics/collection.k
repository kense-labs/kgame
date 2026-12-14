namespace kgpui;

// Directory offsets and table offsets in a TTC are both file-relative.
// Slicing at the face directory would lose tables shared with earlier faces.
fn font_header(s: const u8[:]) -> i64, i64 {
    if s.len < 12 { return 0, 0; }
    if tt32(s, 0) == 65536 || s[..4] == "true" || s[..4] == "OTTO" {
        if 12 + 16 * tt16(s, 4) > s.len { return 0, 0; }
        return 1, 0;
    }
    if s[..4] != "ttcf" { return 0, 0; }
    let version = tt32(s, 4);
    if version != 65536 && version != 131072 { return 0, 0; }
    let count = tt32(s, 8);
    let end = 12 + 4 * count + (if version == 131072 { 12 } else { 0 });
    if end > s.len { return 0, 0; }
    return count, end;
}
// Counts directory slots. Each face is validated independently when opened.
fn font_count(s: const u8[:]) -> i64 {
    let count, end = font_header(s);
    count
}
fn font_directory(s: const u8[:], index: i64) -> i64 {
    let count, end = font_header(s);
    if index < 0 || index >= count { return -1; }
    if end == 0 { return 0; }
    let dir = tt32(s, 12 + 4 * index);
    if dir < end || dir + 12 > s.len { return -1; }
    if tt32(s, dir) != 65536 && s[dir..dir + 4] != "true" && s[dir..dir + 4] != "OTTO" { return -1; }
    if dir + 12 + 16 * tt16(s, dir + 4) > s.len { return -1; }
    dir
}

// Macintosh platform encoding zero uses Mac Roman. Bytes 0..127 map directly.
const MAC_ROMAN = [196, 197, 199, 201, 209, 214, 220, 225, 224, 226, 228, 227, 229, 231, 233, 232, 234, 235, 237, 236, 238, 239, 241, 243, 242, 244, 246, 245, 250, 249, 251, 252, 8224, 176, 162, 163, 167, 8226, 182, 223, 174, 169, 8482, 180, 168, 8800, 198, 216, 8734, 177, 8804, 8805, 165, 181, 8706, 8721, 8719, 960, 8747, 170, 186, 937, 230, 248, 191, 161, 172, 8730, 402, 8776, 8710, 171, 187, 8230, 160, 192, 195, 213, 338, 339, 8211, 8212, 8220, 8221, 8216, 8217, 247, 9674, 255, 376, 8260, 8364, 8249, 8250, 64257, 64258, 8225, 183, 8218, 8222, 8240, 194, 202, 193, 203, 200, 205, 206, 207, 204, 211, 212, 63743, 210, 218, 219, 217, 305, 710, 732, 175, 728, 729, 730, 184, 733, 731, 711];

// Unicode and Windows name records use UTF-16BE. Decode into temporary
// storage so a malformed surrogate never publishes a partial family name.
fn decode_name(s: const u8[:], out: u8[>..<]&, roman: bool) -> bool {
    if s.len == 0 || (!roman && s.len % 2 != 0) { return false; }
    out.clear();
    var p = 0;
    while p < s.len {
        var v = if roman { s[p] as i64 } else { tt16(s, p) };
        if roman && v >= 128 { v = MAC_ROMAN[v - 128]; }
        p += if roman { 1 } else { 2 };
        if v >= 0xd800 && v < 0xdc00 {
            if p == s.len { return false; }
            let low = tt16(s, p);
            if low < 0xdc00 || low > 0xdfff { return false; }
            v = 65536 + (v - 0xd800) * 1024 + low - 0xdc00;
            p += 2;
        } else if v == 0 || (v >= 0xdc00 && v <= 0xdfff) { return false; }
        if v < 128 { out.push(v as! u8); continue; }
        if v < 2048 { out.push((192 | (v >> 6)) as! u8); }
        else {
            if v < 65536 { out.push((224 | (v >> 12)) as! u8); }
            else {
                out.push((240 | (v >> 18)) as! u8);
                out.push((128 | ((v >> 12) & 63)) as! u8);
            }
            out.push((128 | ((v >> 6) & 63)) as! u8);
        }
        out.push((128 | (v & 63)) as! u8);
    }
    true
}
fn font_name(face: TrueTypeFace, out: u8[>..<]&, id: i64 = 16, language: i64 = 0x409) -> bool {
    if id == 16 && language == 0x409 && face.family_name.len > 0 {
        out.clear();
        out.append(face.family_name);
        return true;
    }
    let s = face.names;
    if s.len < 6 || tt16(s, 0) > 1 { return false; }
    let count = tt16(s, 2);
    let start = tt16(s, 4);
    if start < 6 + 12 * count || start >= s.len { return false; }
    var best = -1;
    var budget = 1048576;
    var bytes: u8[>..<] = [];
    for i in count {
        let p = 6 + 12 * i;
        let platform = tt16(s, p);
        let encoding = tt16(s, p + 2);
        let roman = platform == 1 && encoding == 0;
        if !roman && platform != 0 && !(platform == 3 && (encoding == 1 || encoding == 10)) { continue; }
        let name = tt16(s, p + 6);
        if name != id && !(id == 16 && name == 1) && !(id == 17 && name == 2) { continue; }
        let lang = tt16(s, p + 4);
        let english = (roman && lang == 0) || (!roman && lang == 0x409);
        let requested = if roman { english && language == 0x409 } else { lang == language };
        let rank = (if requested { 8 } else if english { 4 } else { 0 }) +
            (if name == id { 2 } else { 0 }) + (if roman { 0 } else { 1 });
        if rank <= best { continue; }
        let a = start + tt16(s, p + 10);
        let b = a + tt16(s, p + 8);
        if b > s.len { continue; }
        budget -= b - a;
        if budget < 0 { break; }
        if !decode_name(s[a..b], bytes, roman) { continue; }
        out.clear();
        out.append(bytes);
        best = rank;
        if best == 11 { break; }
    }
    best >= 0
}
