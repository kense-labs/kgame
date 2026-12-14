namespace kgpui;
import std;
import math;

// Borrow names and values from the input for this render only. Parent and
// subtree-end indices allow forward references without recursive descent.
struct SvgAttr { key: const u8[:], value: const u8[:] }
struct SvgTag { name: const u8[:], parent: i64, start: i64, count: i64, end: i64 }
fn xml_name(s: const u8[:], i: i64&) -> const u8[:] {
    let begin = i;
    while i < s.len {
        let b = s[i];
        if !((b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || b == '_' || (i > begin && (b == '-' || b == ':' || digit_at(s, i)))) { break; }
        i++;
    }
    s[begin..i]
}
fn svg_tokens(s: const u8[:], tags: SvgTag[>..<]&, attrs: SvgAttr[>..<]&) -> bool {
    if !valid_utf8(s) { return false; }
    var i = 0;
    var parent = -1;
    while i < s.len {
        svg_space(s, i);
        if i == s.len { break; }
        if s[i] != '<' {
            if parent < 0 || (tags[parent].name != "title" && tags[parent].name != "desc") { return false; }
            while i < s.len && s[i] != '<' { i++; }
            continue;
        }
        if i + 4 <= s.len && s[i..i + 4] == "<!--" {
            i += 4;
            while i + 3 <= s.len && s[i..i + 3] != "-->" { i++; }
            if i + 3 > s.len { return false; }
            i += 3;
            continue;
        }
        if tags.len == 0 && i + 5 <= s.len && s[i..i + 5] == "<?xml" {
            i += 5;
            while i + 2 <= s.len && s[i..i + 2] != "?>" { i++; }
            if i + 2 > s.len { return false; }
            i += 2;
            continue;
        }
        i++;
        if i >= s.len { return false; }
        let closing = s[i] == '/';
        if closing { i++; }
        let name = xml_name(s, i);
        if name.len == 0 { return false; }
        if closing {
            svg_space(s, i);
            if parent < 0 || name != tags[parent].name || i >= s.len || s[i] != '>' { return false; }
            tags[parent].end = tags.len;
            parent = tags[parent].parent;
            i++;
            continue;
        }
        if (parent < 0 && tags.len != 0) || (name == "svg") != (tags.len == 0) { return false; }
        let start = attrs.len;
        loop {
            let before = i;
            svg_space(s, i);
            if i >= s.len { return false; }
            if s[i] == '>' || s[i] == '/' { break; }
            if before == i || attrs.len - start >= 128 { return false; }
            let key = xml_name(s, i);
            if key.len == 0 { return false; }
            for j in start..attrs.len { if attrs[j].key == key { return false; } }
            svg_space(s, i);
            if i >= s.len || s[i] != '=' { return false; }
            i++;
            svg_space(s, i);
            if i >= s.len || (s[i] != 34 && s[i] != 39) { return false; }
            let quote = s[i];
            i++;
            let a = i;
            while i < s.len && s[i] != quote {
                if s[i] == '<' || s[i] == '&' || s[i] == 0 { return false; }
                i++;
            }
            if i == s.len { return false; }
            attrs.push(SvgAttr { key, s[a..i] });
            i++;
        }
        let empty = s[i] == '/';
        if empty { i++; }
        if i >= s.len || s[i] != '>' { return false; }
        i++;
        let index = tags.len;
        tags.push(SvgTag { name, parent, start, attrs.len - start, index + 1 });
        if !empty { parent = index; }
    }
    parent < 0 && tags.len > 0
}
fn attr(tag: SvgTag, attrs: const SvgAttr[:], key: const u8[:]) -> const u8[:] {
    for i in tag.start..tag.start + tag.count {
        if attrs[i].key == key { return attrs[i].value; }
    }
    ""
}
fn svg_scalar(s: const u8[:], fallback: f32, percent: bool = false) -> f32, bool {
    if s.len == 0 { return fallback, true; }
    var i = 0;
    svg_space(s, i);
    let n, ok = svg_number(s, i, false);
    var value = n;
    if percent && i < s.len && s[i] == '%' { value /= 100; i++; }
    svg_space(s, i);
    return value, ok && i == s.len;
}
fn numbers(s: const u8[:], values: f32[:]) -> i64 {
    var i = 0;
    var count = 0;
    svg_space(s, i);
    while i < s.len {
        if count >= values.len { return -1; }
        let n, ok = svg_number(s, i, false);
        if !ok { return -1; }
        values[count] = n;
        count++;
        svg_space(s, i);
        if i < s.len && s[i] == ',' {
            i++;
            svg_space(s, i);
            if i == s.len { return -1; }
        }
    }
    count
}
fn compose_matrix(t: Affine, v: Affine) -> Affine {
    Affine { t.a * v.a + t.c * v.b, t.b * v.a + t.d * v.b, t.a * v.c + t.c * v.d, t.b * v.c + t.d * v.d,
        t.a * v.e + t.c * v.f + t.e, t.b * v.e + t.d * v.f + t.f }
}
fn svg_transform(s: const u8[:]) -> Affine, bool {
    var result = Affine { .. };
    var i = 0;
    svg_space(s, i);
    while i < s.len {
        let name = xml_name(s, i);
        svg_space(s, i);
        if i >= s.len || s[i] != '(' { return result, false; }
        i++;
        let start = i;
        while i < s.len && s[i] != ')' { i++; }
        if i == s.len { return result, false; }
        var v = [0 as f32; 6];
        let n = numbers(s[start..i], v);
        var op = Affine { .. };
        if name == "matrix" && n == 6 { op = Affine { v[0], v[1], v[2], v[3], v[4], v[5] }; }
        else if name == "translate" && (n == 1 || n == 2) { op.e = v[0]; op.f = v[1]; }
        else if name == "scale" && (n == 1 || n == 2) { op.a = v[0]; op.d = if n == 1 { v[0] } else { v[1] }; }
        else if name == "rotate" && (n == 1 || n == 3) {
            let angle = v[0] * PI / 180;
            let c = cos(angle);
            let b = sin(angle);
            op = Affine { c, b, -b, c, v[1] * (1 - c) + v[2] * b, v[2] * (1 - c) - v[1] * b };
        } else { return result, false; }
        result = result.compose_matrix(op);
        i++;
        svg_space(s, i);
        if i < s.len && s[i] == ',' { i++; svg_space(s, i); if i == s.len { return result, false; } }
    }
    return result, true;
}
