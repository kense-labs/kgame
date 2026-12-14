namespace kgpui;
import binary;
import std;

// Transient typed path components. The caller can release the backing
// strings as soon as the path is interned.
struct ElementId { tag: u8, text: const u8[:], value: u64, extra: u64 }
fn name_id(text: const u8[:]) -> ElementId { ElementId { 1, text, 0, 0 } }
fn integer_id(value: u64) -> ElementId { ElementId { 2, "", value, 0 } }
fn indexed_id(text: const u8[:], index: i64) -> ElementId { ElementId { 3, text, index as! u64, 0 } }
fn path_id(path: const u8[:]) -> ElementId { ElementId { 4, path, 0, 0 } }
fn uuid_id(bytes: const u8[:]) -> ElementId { ElementId { 5, bytes, 0, 0 } }
fn opaque_id(bytes: const u8[:]) -> ElementId { ElementId { 6, bytes, 0, 0 } }
fn location_id(file: const u8[:], line: i64, column: i64) -> ElementId {
    if line < 0 || column < 0 { return ElementId { .. }; }
    ElementId { 7, file, line as u64, column as u64 }
}
fn focus_id(handle: FocusHandle) -> ElementId {
    if handle.id <= 0 { return ElementId { .. }; }
    ElementId { 8, "", handle.id as u64, 0 }
}
fn valid_id_part(k: ElementId) -> bool {
    if k.tag == 1 || k.tag == 3 || k.tag == 7 { return valid_utf8(k.text); }
    if k.tag == 2 { return k.text.len == 0; }
    if k.tag == 4 { return true; }
    if k.tag == 5 { return k.text.len == 16; }
    if k.tag == 6 { return k.text.len == 20; }
    if k.tag == 8 { return k.value > 0 && k.text.len == 0; }
    if k.tag == 9 { return k.extra > 0 && valid_utf8(k.text); }
    false
}
// Length prefixes distinguish segments, including empty and embedded NULs.
fn encode_path(out: u8[>..]&, parts: const ElementId[:]) -> bool {
    out.clear();
    if parts.len == 0 { return false; }
    for part in parts {
        if !part.valid_id_part() { return false; }
        out.push(part.tag);
        binary::write_u64le(out, part.value);
        binary::write_u64le(out, part.extra);
        binary::write_u64le(out, part.text.len as u64);
        out.append(part.text);
    }
    true
}
struct PathEntry { owner: i64, id: i64, start: i64, end: i64, next: i64, record: i64, digest: u64 }
fn find_path(entries: const PathEntry[:], bytes: const u8[:], first: i64, owner: i64, path: const u8[:]) -> i64 {
    var i = first;
    while i >= 0 {
        let key = entries[i];
        if key.owner == owner && bytes[key.start..key.end] == path { return i; }
        i = key.next;
    }
    -1
}
fn path_digest(owner: i64, bytes: const u8[:]) -> u64 {
    var h = hash_mix(owner as u64);
    var i = 0;
    while i + 8 <= bytes.len {
        h = hash_mix(h ^ binary::u64le(bytes, i));
        i += 8;
    }
    for j in i..bytes.len { h = hash_mix(h ^ bytes[j]); }
    hash_mix(h ^ (bytes.len as u64))
}
