namespace kgpui;
import binary;
import std;

// Borrow the sfnt tables. Their backing bytes must outlive the face.
struct TrueTypeFace {
    substitutions: const u8[:], positions: const u8[:], definitions: const u8[:],
    mapping:       const u8[:], metrics: const u8[:], locations: const u8[:], outlines: const u8[:],
    names:         const u8[:], weight: i64, italic: bool, width_class: i64,
    units:         i64, ascent: i64, descent: i64, count: i64, advances: i64, long_offsets: bool, cff: CffFont, variation: FontVariation,
    tracking:      const u8[:], point_size: f32,
    // Optional decoded name (ID 16, en-US), borrowed for the lifetime of this face.
    family_name: const u8[:],
}
fn tt16(s: const u8[:], i: i64) -> i64 { binary::u16be(s, i) }
fn tt32(s: const u8[:], i: i64) -> i64 { binary::u32be(s, i) }
fn tt_signed(n: i64, limit: i64) -> i64 { if n >= limit / 2 { n - limit } else { n } }
fn tt_table(s: const u8[:], dir: i64, tag: const u8[:]) -> const u8[:] {
    if dir < 0 || dir > s.len - 12 || dir + 12 + 16 * tt16(s, dir + 4) > s.len { return s[..0]; }
    for i in tt16(s, dir + 4) {
        let p = dir + 12 + i * 16;
        if s[p..p + 4] != tag { continue; }
        let a = tt32(s, p + 8);
        let b = a + tt32(s, p + 12);
        if b <= s.len { return s[a..b]; }
    }
    s[..0]
}
fn tt_mapping(s: const u8[:]) -> const u8[:] {
    var best = s[..0];
    if s.len < 4 || 4 + 8 * tt16(s, 2) > s.len { return best; }
    for i in tt16(s, 2) {
        let p = 4 + 8 * i;
        let platform = tt16(s, p);
        let encoding = tt16(s, p + 2);
        if platform != 0 && !(platform == 3 && (encoding == 1 || encoding == 10)) { continue; }
        let start = tt32(s, p + 4);
        if start + 16 > s.len { continue; }
        let t = s[start..];
        if tt16(t, 0) == 12 {
            let n = tt32(t, 4);
            if n <= t.len && n >= 16 + 12 * tt32(t, 12) { return t[..n]; }
        } else if tt16(t, 0) == 4 {
            let n = tt16(t, 2);
            let twice = tt16(t, 6);
            if twice > 0 && twice % 2 == 0 && n <= t.len && n >= 16 + twice * 4 { best = t[..n]; }
        }
    }
    best
}
fn tt_location(f: TrueTypeFace, id: i64) -> i64 {
    if f.cff.chars.count > 0 { return 0; }
    if f.long_offsets { tt32(f.locations, id * 4) } else { 2 * tt16(f.locations, id * 2) }
}
fn truetype(s: const u8[:], index: i64 = 0) -> TrueTypeFace, bool {
    let no_axes = FontVariation { axes: s[..0], mapping: s[..0], advances: s[..0], metrics: s[..0], glyphs: s[..0], .. };
    let empty = TrueTypeFace { substitutions: s[..0], positions: s[..0], definitions: s[..0], mapping: s[..0], metrics: s[..0], locations: s[..0], outlines: s[..0], names: s[..0], variation: no_axes, tracking: s[..0], .. };
    let dir = font_directory(s, index);
    if dir < 0 { return empty, false; }
    let head = tt_table(s, dir, "head");
    let hhea = tt_table(s, dir, "hhea");
    let maxp = tt_table(s, dir, "maxp");
    if head.len < 54 || hhea.len < 36 || maxp.len < 6 || tt16(head, 50) > 1 { return empty, false; }
    let style = tt_table(s, dir, "OS/2");
    let mac = tt16(head, 44);
    var weight = if (mac & 1) != 0 { 700 } else { 400 };
    var italic = (mac & 2) != 0;
    var width = 5;
    if style.len >= 8 {
        let w = tt16(style, 4);
        let c = tt16(style, 6);
        if w >= 1 && w <= 1000 { weight = w; }
        if c >= 1 && c <= 9 { width = c; }
    }
    if style.len >= 64 && (tt16(style, 62) & 513) != 0 { italic = true; }
    let post = tt_table(s, dir, "post");
    if post.len >= 8 && tt32(post, 4) != 0 { italic = true; }
    let compact = s[dir..dir + 4] == "OTTO";
    var outlines = tt_table(s, dir, if compact { "CFF " } else { "glyf" });
    var cff = CffFont { .. };
    if compact {
        if outlines.len == 0 { outlines = tt_table(s, dir, "CFF2"); }
        if !cff_open(outlines, tt16(maxp, 4), cff) { return empty, false; }
    }
    let ascent = tt_signed(tt16(hhea, 4), 65536);
    let descent = tt_signed(tt16(hhea, 6), 65536);
    let variation = FontVariation {
        axes:   tt_table(s, dir, "fvar"), mapping: tt_table(s, dir, "avar"), advances: tt_table(s, dir, "HVAR"), metrics: tt_table(s, dir, "MVAR"), glyphs: tt_table(s, dir, "gvar"),
        weight: weight, italic: italic, ascent: ascent, descent: descent, ..
    };
    let f = TrueTypeFace {
        tt_table(s, dir, "GSUB"), tt_table(s, dir, "GPOS"), tt_table(s, dir, "GDEF"),
        tt_mapping(tt_table(s, dir, "cmap")), tt_table(s, dir, "hmtx"), tt_table(s, dir, "loca"), outlines,
        tt_table(s, dir, "name"), weight, italic, width,
        tt16(head, 18), ascent, descent,
        tt16(maxp, 4), tt16(hhea, 34), tt16(head, 50) == 1, cff, variation, tt_table(s, dir, "trak"), 12, s[..0],
    };
    let stride = if f.long_offsets { 4 } else { 2 };
    if f.units < 16 || f.units > 16384 || f.mapping.len == 0 || f.outlines.len == 0 ||
        f.advances < 1 || f.advances > f.count || f.metrics.len < 2 * (f.advances + f.count) ||
        (!compact && f.locations.len < stride * (f.count + 1)) { return empty, false; }
    if compact { return f, true; }
    var prev = 0;
    for i in 0..f.count + 1 {
        let offset = f.tt_location(i);
        if offset < prev || offset > f.outlines.len { return empty, false; }
        prev = offset;
    }
    return f, true;
}
fn glyph_id(f: TrueTypeFace, cp: i64) -> i64 {
    let t = f.mapping;
    if cp < 0 || cp > 0x10ffff || t.len < 16 { return 0; }
    let wide = tt16(t, 0) == 12;
    let n = if wide { tt32(t, 12) } else { tt16(t, 6) / 2 };
    var lo = 0;
    var hi = n;
    while lo < hi {
        let mid = (lo + hi) / 2;
        let last = if wide { tt32(t, 20 + mid * 12) } else { tt16(t, 14 + mid * 2) };
        if cp > last { lo = mid + 1; } else { hi = mid; }
    }
    if lo == n { return 0; }
    var id = 0;
    if wide {
        let start = tt32(t, 16 + 12 * lo);
        if cp < start { return 0; }
        id = tt32(t, 24 + 12 * lo) + cp - start;
    } else {
        let p = 16 + 2 * (n + lo);
        let start = tt16(t, p);
        if cp < start { return 0; }
        let range = tt16(t, p + 4 * n);
        id = cp;
        if range != 0 {
            let addr = p + 4 * n + range + 2 * (cp - start);
            if addr + 2 > t.len { return 0; }
            id = tt16(t, addr);
            if id == 0 { return 0; }
        }
        id = (id + tt16(t, p + 2 * n)) % 65536;
    }
    if id < f.count { id } else { 0 }
}
fn glyph_advance(f: TrueTypeFace, id: i64) -> i64 {
    if id < 0 || id >= f.count { return 0; }
    let width = tt16(f.metrics, 4 * min(id, f.advances - 1));
    if !f.variation.active { return width; }
    if f.variation.advances.len == 0 && !f.cff.wide { return width + f.phantom_advance(id); }
    width + f.variation.advance_delta(id)
}

root struct GlyphOutline {
    points: Point[>..<], flags: i64[>..<], ends: i64[>..<], components: i64, left_shift: f32,
}
fn tt_simple(g: GlyphOutline&, s: const u8[:], contours: i64) -> bool {
    if contours == 0 { return true; }
    let base = g.points.len;
    var p = 10 + 2 * contours;
    if p + 2 > s.len { return false; }
    var end = base;
    for i in contours {
        let next = base + tt16(s, 10 + 2 * i) + 1;
        if next <= end || next > 65536 { return false; }
        g.ends.push(next);
        end = next;
    }
    p += 2 + tt16(s, p);
    while g.flags.len < end {
        if p >= s.len { return false; }
        let flag: i64 = s[p];
        p++;
        var count = 1;
        if (flag & 8) != 0 {
            if p >= s.len { return false; }
            count += s[p];
            p++;
        }
        if g.flags.len + count > end { return false; }
        for j in count { g.flags.push(flag); }
    }
    for axis in 2 {
        var value = 0;
        let short_bit = 2 << axis;
        let same_bit = 16 << axis;
        for i in base..end {
            let flag = g.flags[i];
            let same = (flag & same_bit) != 0;
            if (flag & short_bit) != 0 {
                if p >= s.len { return false; }
                let delta: i64 = s[p];
                value += if same { delta } else { -delta };
                p++;
            } else if !same {
                if p + 2 > s.len { return false; }
                value += tt_signed(tt16(s, p), 65536);
                p += 2;
            }
            if axis == 0 { g.points.push(Point { value, 0 }); }
            else { g.points[i].y = value; }
        }
    }
    true
}
fn tt_factor(s: const u8[:], p: i64) -> f32 { (tt_signed(tt16(s, p), 65536) as f32) / 16384 }
recursive fn tt_outline(f: TrueTypeFace, g: GlyphOutline&, id: i64, depth: i64) -> bool {
    if f.cff.chars.count > 0 || id < 0 || id >= f.count || depth > 16 || g.components >= 256 { return false; }
    g.components++;
    let s = f.outlines[f.tt_location(id)..f.tt_location(id + 1)];
    if s.len == 0 { return true; }
    if s.len < 10 { return false; }
    let contours = tt_signed(tt16(s, 0), 65536);
    let base = g.points.len;
    if contours >= 0 {
        var delta: Point[>..<] = [];
        let first_end = g.ends.len;
        if !g.tt_simple(s, contours) { return false; }
        if !f.variation.active { return true; }
        let n = g.points.len - base;
        if !f.glyph_deltas(id, n, g.points[base..], g.ends[first_end..], base, delta) { return false; }
        if depth == 0 { g.left_shift = delta[n].x; }
        for i in n {
            g.points[base + i].x += delta[i].x;
            g.points[base + i].y += delta[i].y;
        }
        return true;
    }
    var component = 0;
    var adjustments = [Point { .. }; 256];
    var count = 0;
    if f.variation.active {
        var delta: Point[>..<] = [];
        count = variation_points(s);
        if !f.glyph_deltas(id, count, [], [], 0, delta) { return false; }
        if depth == 0 { g.left_shift = delta[count].x; }
        for i in count { adjustments[i] = delta[i]; }
    }
    var p = 10;
    while true {
        if p + 6 > s.len { return false; }
        let flags = tt16(s, p);
        let child = tt16(s, p + 2);
        let words = (flags & 1) != 0;
        let xy = (flags & 2) != 0;
        p += 4;
        if words && p + 4 > s.len { return false; }
        let x = if words { tt16(s, p) } else { s[p] as i64 };
        let y = if words { tt16(s, p + 2) } else { s[p + 1] as i64 };
        p += if words { 4 } else { 2 };
        var t = Affine { .. };
        let kind = flags & 0xc8;
        if kind == 8 || kind == 64 || kind == 128 {
            let size = if kind == 8 { 2 } else if kind == 64 { 4 } else { 8 };
            if p + size > s.len { return false; }
            t.a = tt_factor(s, p);
            t.d = tt_factor(s, p + size - 2);
            if kind == 128 { t.b = tt_factor(s, p + 2); t.c = tt_factor(s, p + 4); }
            p += size;
        } else if kind != 0 { return false; }
        let first = g.points.len;
        if !f.tt_outline(g, child, depth + 1) { return false; }
        var offset = Point { .. };
        if xy {
            let limit = if words { 65536 } else { 256 };
            offset = Point { tt_signed(x, limit), tt_signed(y, limit) };
            if f.variation.active {
                if component >= count { return false; }
                offset.x += adjustments[component].x;
                offset.y += adjustments[component].y;
            }
            if (flags & 0x800) != 0 { offset = t.map_point(offset); }
        } else {
            if base + x >= first || first + y >= g.points.len { return false; }
            let a = g.points[base + x];
            let b = t.map_point(g.points[first + y]);
            offset = Point { a.x - b.x, a.y - b.y };
        }
        component++;
        t.e = offset.x;
        t.f = offset.y;
        for i in first..g.points.len { g.points[i] = t.map_point(g.points[i]); }
        if (flags & 32) == 0 { return true; }
    }
    false
}

// Consecutive off-curve controls imply a midpoint, including across the seam.
fn glyph_path(f: TrueTypeFace, id: i64, origin: Point, size: f32, out: SvgPath&) -> bool {
    if !(size > 0 && size <= 4096) || !finite_point(origin) { return false; }
    if id < 0 || id >= f.count { return false; }
    let scale = size / f.units;
    let t = Affine { a: scale, d: -scale, e: origin.x, f: origin.y, .. };
    if f.cff.chars.count > 0 { return f.compact_path(id, t, out); }
    var g = GlyphOutline { .. };
    if !f.tt_outline(g, id, 0) { return false; }
    // Component translations are in the parent design space. Subtract
    // the left phantom displacement only once, at the final pen origin.
    for i in g.points.len {
        g.points[i].x -= g.left_shift;
        g.points[i] = t.map_point(g.points[i]);
    }
    var path = PathBuilder { .. };
    var result = SvgPath { .. };
    var base = 0;
    for end in g.ends {
        let first = g.points[base];
        let last = g.points[end - 1];
        let start = if (g.flags[base] & 1) != 0 { first } else if (g.flags[end - 1] & 1) != 0 { last } else { midpoint(first, last) };
        if !path.move_to(start) { return false; }
        var pending = false;
        var control = start;
        for i in base..end {
            let point = g.points[i];
            let curve = (g.flags[i] & 1) == 0;
            if pending {
                let dest = if curve { midpoint(control, point) } else { point };
                if !path.quadratic_to(control, dest, 0.0625) { return false; }
            } else if !curve && i != base && !path.line_to(point) { return false; }
            pending = curve;
            control = point;
            if result.points.len + path.vertices.len > 131072 { return false; }
        }
        if pending && !path.quadratic_to(control, start, 0.0625) { return false; }
        result.add_contour(path);
        base = end;
    }
    out.points.clear();
    out.starts.clear();
    out.points.append(result.points);
    out.starts.append(result.starts);
    true
}
