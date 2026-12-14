namespace kgpui;
import math;

// Keep the pen in design units. Transform once per point to avoid
// accumulating pixel rounding errors on long contours.
struct TypePen { x: f32, y: f32, transform: Affine }
fn advance_pen(p: TypePen&, x: f32, y: f32) -> Point {
    p.x += x;
    p.y += y;
    p.transform.map_point(Point { p.x, p.y })
}
fn type_curve(p: TypePen&, path: PathBuilder&, a: f32, b: f32, c: f32, d: f32, e: f32, f: f32) -> bool {
    let one = p.advance_pen(a, b);
    let two = p.advance_pen(c, d);
    let end = p.advance_pen(e, f);
    path.cubic_to(one, two, end, 0.0625)
}
fn type_flex(p: TypePen&, path: PathBuilder&, op: i64, v: const f32[:]) -> bool {
    if op == 34 && v.len == 7 {
        return p.type_curve(path, v[0], 0, v[1], v[2], v[3], 0) &&
            p.type_curve(path, v[4], 0, v[5], -v[2], v[6], 0);
    }
    if op == 35 && v.len == 13 {
        return p.type_curve(path, v[0], v[1], v[2], v[3], v[4], v[5]) &&
            p.type_curve(path, v[6], v[7], v[8], v[9], v[10], v[11]);
    }
    if op == 36 && v.len == 9 {
        return p.type_curve(path, v[0], v[1], v[2], v[3], v[4], 0) &&
            p.type_curve(path, v[5], 0, v[6], v[7], v[8], -v[1] - v[3] - v[7]);
    }
    if op == 37 && v.len == 11 {
        let x = v[0] + v[2] + v[4] + v[6] + v[8];
        let y = v[1] + v[3] + v[5] + v[7] + v[9];
        let horizontal = abs(x) > abs(y);
        return p.type_curve(path, v[0], v[1], v[2], v[3], v[4], v[5]) &&
            p.type_curve(path, v[6], v[7], v[8], v[9], if horizontal { v[10] } else { -x }, if horizontal { -y } else { v[10] });
    }
    false
}
fn type_draw(p: TypePen&, path: PathBuilder&, op: i64, v: const f32[:]) -> bool {
    let n = v.len;
    if n == 0 { return false; }
    if op == 24 && (n < 8 || n % 6 != 2) { return false; }
    if op == 25 && (n < 8 || n % 2 != 0) { return false; }
    var i = 0;
    var horizontal = op == 6 || op == 27 || op == 31;
    while i < n {
        if path.vertices.len > 131072 { return false; }
        let left = n - i;
        if op == 5 || (op == 24 && left == 2) || (op == 25 && left > 6) {
            if left < 2 || !path.line_to(p.advance_pen(v[i], v[i + 1])) { return false; }
            i += 2;
        } else if op == 6 || op == 7 {
            let point = if horizontal { p.advance_pen(v[i], 0) } else { p.advance_pen(0, v[i]) };
            if !path.line_to(point) { return false; }
            horizontal = !horizontal;
            i++;
        } else if op == 8 || op == 24 || op == 25 {
            if left < 6 || !p.type_curve(path, v[i], v[i + 1], v[i + 2], v[i + 3], v[i + 4], v[i + 5]) { return false; }
            i += 6;
        } else if op == 26 || op == 27 || op == 30 || op == 31 {
            let alternating = op >= 30;
            var extra: f32 = 0;
            if !alternating && i == 0 && n % 4 == 1 { extra = v[i]; i++; }
            if i + 4 > n { return false; }
            let a = v[i];
            let b = v[i + 1];
            let c = v[i + 2];
            let d = v[i + 3];
            i += 4;
            var last: f32 = 0;
            if alternating && i + 1 == n { last = v[i]; i++; }
            let end_x = if horizontal == alternating { last } else { d };
            let end_y = if horizontal == alternating { d } else { last };
            if !p.type_curve(path, if horizontal { a } else { extra }, if horizontal { extra } else { a }, b, c, end_x, end_y) { return false; }
            if alternating { horizontal = !horizontal; }
        } else { return false; }
    }
    true
}
struct TypeFrame { cursor: i64, end: i64 }
fn run_type2(s: const u8[:], font: CffFont, local: CffIndex, initial: i64, coords: const f32[:], id: i64, t: Affine, result: SvgPath&) -> bool {
    let start, limit = cff_item(s, font.chars, id);
    if start < 0 { return false; }
    var cursor = start;
    var end = limit;
    var pen = TypePen { transform: t, .. };
    var path = PathBuilder { .. };
    var frames = [TypeFrame { .. }; 10];
    var depth = 0;
    var values = [0.0 as f32; 513];
    var n = 0;
    var hints = 0;
    var width = !font.wide;
    var variation = initial;
    var regions = -1;
    var factors = [0.0 as f32; 513];
    var budget = 100000;
    loop {
        budget--;
        if budget < 0 || path.vertices.len + result.points.len > 131072 { return false; }
        if cursor == end && !font.wide { return false; }
        let op = if cursor == end { 11 } else { s[cursor] as i64 };
        cursor++;
        if op == 28 || op >= 32 {
            if n >= values.len { return false; }
            if op == 255 {
                if cursor + 4 > end { return false; }
                values[n] = tt_signed(tt32(s, cursor), 4294967296) / 65536.0;
                cursor += 4;
            } else {
                let number, next = cff_integer(s[..end], cursor - 1, false);
                if next < 0 { return false; }
                values[n] = number;
                cursor = next;
            }
            n++;
            continue;
        }
        if op == 10 || op == 29 || (font.wide && (op == 15 || op == 16)) {
            if n < 1 { return false; }
            n--;
            if floor(values[n]) != values[n] { return false; }
            let index = values[n] as i64;
            if op == 15 { variation = index; regions = -1; continue; }
            if op == 16 {
                if font.store == 0 { return false; }
                // Region weights are constant until the next vsindex.
                if regions < 0 {
                    let set = delta_set(s, font.store + 2, variation);
                    regions = set.count;
                    if regions < 0 || regions >= factors.len { return false; }
                    if coords.len > 0 {
                        for j in regions {
                            factors[j] = region_factor(s, set, j, coords) as! f32;
                            if factors[j] < 0 { return false; }
                        }
                    }
                }
                if regions < 0 || index < 1 || index * (regions + 1) > n { return false; }
                // Defaults precede one contiguous vector of deltas per operand.
                let base = n - index * (regions + 1);
                if coords.len > 0 {
                    budget -= index * regions;
                    if budget < 0 { return false; }
                    for j in regions {
                        let factor = factors[j];
                        for i in index {
                            values[base + i] += factor * values[base + index + i * regions + j];
                        }
                    }
                }
                n -= index * regions;
                continue;
            }
            if depth == frames.len { return false; }
            let subrs = if op == 10 { local } else { font.globals };
            let bias = if subrs.count < 1240 { 107 } else if subrs.count < 33900 { 1131 } else { 32768 };
            let a, b = cff_item(s, subrs, index + bias);
            if a < 0 { return false; }
            frames[depth] = TypeFrame { cursor, end };
            depth++;
            cursor = a;
            end = b;
            continue;
        }
        if op == 11 {
            if depth == 0 {
                if !font.wide || cursor <= end || n != 0 { return false; }
                break;
            }
            depth--;
            cursor = frames[depth].cursor;
            end = frames[depth].end;
            continue;
        }
        if op == 14 {
            if font.wide || n > (if width { 1 } else { 0 }) { return false; }
            break;
        }
        if op == 1 || op == 3 || op == 18 || op == 23 || op == 19 || op == 20 {
            if !width && n % 2 != 0 { return false; }
            hints += n / 2;
            if hints > 96 { return false; }
            if op == 19 || op == 20 {
                cursor += (hints + 7) / 8;
                if cursor > end { return false; }
            }
        } else if op == 4 || op == 21 || op == 22 {
            let need = if op == 21 { 2 } else { 1 };
            if n != need && !(width && n == need + 1) { return false; }
            result.add_contour(path);
            let x = if op == 4 { 0.0 } else { values[n - need] };
            let y = if op == 22 { 0.0 } else { values[n - 1] };
            if !path.move_to(pen.advance_pen(x, y)) { return false; }
        } else if op == 12 {
            if cursor == end || !pen.type_flex(path, s[cursor], values[..n]) { return false; }
            cursor++;
        } else if !pen.type_draw(path, op, values[..n]) { return false; }
        n = 0;
        width = false;
    }
    result.add_contour(path);
    true
}
fn compact_path(f: TrueTypeFace, id: i64, t: Affine, out: SvgPath&) -> bool {
    let font = f.cff;
    let s = f.outlines;
    var local = font.locals;
    var initial = font.initial;
    if font.fonts.count > 0 {
        let fd = cff_fd(s, font.select_at, id);
        let a, b = cff_item(s, font.fonts, fd);
        var d = CffDict { .. };
        if a < 0 || !cff_dict(s[a..b], d) { return false; }
        local = cff_local(s, d, font.wide, initial);
        if local.end < 0 { return false; }
    }
    var result = SvgPath { .. };
    let count = if f.variation.active { f.variation.count } else { 0 };
    if !run_type2(s, font, local, initial, f.variation.coords[..count], id, t, result) { return false; }
    out.points.clear();
    out.starts.clear();
    out.points.append(result.points);
    out.starts.append(result.starts);
    true
}
