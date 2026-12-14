namespace kgpui;

// Offsets refer to the borrowed CFF table. INDEX offsets are one-based,
// while DICT pointers are relative to the table or to a Private DICT.
struct CffIndex { count: i64, offsets: i64, width: i64, base: i64, end: i64 }
struct CffFont {
    chars:     CffIndex, globals: CffIndex, fonts: CffIndex, locals: CffIndex,
    select_at: i64, store: i64, wide: bool, initial: i64,
}
fn cff_uint(s: const u8[:], at: i64, width: i64) -> i64 {
    if at < 0 || width < 1 || width > 4 || at > s.len - width { return -1; }
    var x = 0;
    for i in width { x = x * 256 + s[at + i]; }
    x
}
fn cff_index(s: const u8[:], at: i64, wide: bool) -> CffIndex {
    let bad = CffIndex { end: -1, .. };
    let size = if wide { 4 } else { 2 };
    let n = cff_uint(s, at, size);
    if n < 0 { return bad; }
    let p = at + size;
    if n == 0 { return CffIndex { end: p, .. }; }
    if p >= s.len { return bad; }
    let width = s[p] as i64;
    let base = p + (n + 1) * width;
    if base >= s.len || cff_uint(s, p + 1, width) != 1 { return bad; }
    let end = base + cff_uint(s, p + 1 + n * width, width);
    if end <= base || end > s.len { return bad; }
    CffIndex { n, p + 1, width, base, end }
}
fn cff_item(s: const u8[:], index: CffIndex, id: i64) -> i64, i64 {
    if id < 0 || id >= index.count { return -1, -1; }
    let p = index.offsets + id * index.width;
    let a = index.base + cff_uint(s, p, index.width);
    let b = index.base + cff_uint(s, p + index.width, index.width);
    if a <= index.base || a > b || b > index.end || b > s.len { return -1, -1; }
    return a, b;
}
fn cff_integer(s: const u8[:], p: i64, dict: bool) -> i64, i64 {
    let b = s[p] as i64;
    if b >= 32 && b <= 246 { return b - 139, p + 1; }
    if b >= 247 && b <= 254 && p + 1 < s.len {
        let n = 108 + ((b - 247) % 4) * 256 + s[p + 1];
        return if b < 251 { n } else { -n }, p + 2;
    }
    if b == 28 && p + 3 <= s.len { return tt_signed(tt16(s, p + 1), 65536), p + 3; }
    if dict && b == 29 && p + 5 <= s.len { return tt_signed(tt32(s, p + 1), 4294967296), p + 5; }
    return 0, -1;
}
struct CffDict { chars: i64, fonts: i64, select_at: i64, private_at: i64, size: i64, subrs: i64, store: i64, initial: i64 }
fn cff_dict(s: const u8[:], d: CffDict&) -> bool {
    var p = 0;
    var last = 0;
    var prev = 0;
    var count = 0;
    while p < s.len {
        var op = s[p] as i64;
        if op >= 28 && op != 31 {
            prev = last;
            count++;
            if op == 30 {
                // Real operands occur in metrics and matrices, never offsets.
                p++;
                while p < s.len && (s[p] & 15) != 15 && (s[p] >> 4) != 15 { p++; }
                if p == s.len { return false; }
                p++;
                last = -1;
            } else {
                let value, next = cff_integer(s, p, true);
                if next < 0 { return false; }
                last = value;
                p = next;
            }
            continue;
        }
        p++;
        if op == 12 {
            if p == s.len { return false; }
            op = 256 + (s[p] as i64);
            p++;
        }
        if op == 17 || op == 18 || op == 19 || op == 22 || op == 24 || op == 292 || op == 293 {
            if count == 0 || last < 0 { return false; }
            if op == 17 { d.chars = last; }
            if op == 18 {
                if count != 2 || prev < 0 { return false; }
                d.private_at = last;
                d.size = prev;
            }
            if op == 19 { d.subrs = last; }
            if op == 22 { d.initial = last; }
            if op == 24 { d.store = last; }
            if op == 292 { d.fonts = last; }
            if op == 293 { d.select_at = last; }
        }
        count = 0;
    }
    count == 0
}
fn cff_local(s: const u8[:], d: CffDict, wide: bool, initial: i64&) -> CffIndex {
    if d.size == 0 { return CffIndex { .. }; }
    let end = d.private_at + d.size;
    var private_dict = CffDict { .. };
    if end > s.len || !cff_dict(s[d.private_at..end], private_dict) { return CffIndex { end: -1, .. }; }
    if wide { initial = private_dict.initial; }
    if private_dict.subrs == 0 { return CffIndex { .. }; }
    cff_index(s, d.private_at + private_dict.subrs, wide)
}
fn cff_open(s: const u8[:], count: i64, font: CffFont&) -> bool {
    if s.len < 5 || (s[0] != 1 && s[0] != 2) { return false; }
    let wide = s[0] == 2;
    font.wide = wide;
    let header = s[2] as i64;
    var d = CffDict { .. };
    if wide {
        let end = header + tt16(s, 3);
        if header < 5 || end > s.len || !cff_dict(s[header..end], d) { return false; }
        font.globals = cff_index(s, end, true);
    } else {
        if header < 4 { return false; }
        let names = cff_index(s, header, false);
        if names.count != 1 { return false; }
        let top = cff_index(s, names.end, false);
        let a, b = cff_item(s, top, 0);
        if top.count != 1 || a < 0 || !cff_dict(s[a..b], d) { return false; }
        let strings = cff_index(s, top.end, false);
        font.globals = cff_index(s, strings.end, false);
    }
    if font.globals.end < 0 || d.chars == 0 { return false; }
    font.chars = cff_index(s, d.chars, wide);
    if font.chars.count != count { return false; }
    font.store = d.store;
    if d.fonts > 0 {
        font.fonts = cff_index(s, d.fonts, wide);
        font.select_at = d.select_at;
        if font.fonts.count < 1 || (font.fonts.count > 1 && d.select_at == 0) || d.select_at >= s.len { return false; }
    } else {
        font.locals = cff_local(s, d, wide, font.initial);
        if font.locals.end < 0 { return false; }
    }
    true
}
fn cff_fd(s: const u8[:], at: i64, id: i64) -> i64 {
    if at == 0 { return 0; }
    if at >= s.len { return -1; }
    let format = s[at];
    if format == 0 { return cff_uint(s, at + 1 + id, 1); }
    if format != 3 && format != 4 { return -1; }
    let width = if format == 3 { 2 } else { 4 };
    let stride = width + width / 2;
    let n = cff_uint(s, at + 1, width);
    let p = at + 1 + width;
    if n < 1 || p + stride * n + width > s.len { return -1; }
    var lo = 0;
    var hi = n;
    while lo < hi {
        let mid = (lo + hi) / 2;
        if cff_uint(s, p + mid * stride, width) <= id { lo = mid + 1; } else { hi = mid; }
    }
    if lo == 0 || id >= cff_uint(s, p + lo * stride, width) { return -1; }
    cff_uint(s, p + (lo - 1) * stride + width, width / 2)
}
