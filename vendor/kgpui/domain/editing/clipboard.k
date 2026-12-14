namespace kgpui;
import std;

// The native text channel is NUL-terminated. Never acknowledge a cut if
// the platform would silently discard the suffix.
fn clipboard_text_valid(text: const u8[:]) -> bool {
    for b in text { if b == 0 { return false; } }
    valid_utf8(text)
}
fn copy_selection(e: Editor&, out: u8[>..]&) -> bool {
    let a = min(e.selection.anchor, e.selection.cursor);
    let b = max(e.selection.anchor, e.selection.cursor);
    if e.composing || a < 0 || b >= e.boundaries.len || a == b { return false; }
    let text = e.text[e.boundaries[a]..e.boundaries[b]];
    if !clipboard_text_valid(text) { return false; }
    out.clear();
    out.append(text);
    true
}
fn paste_text(e: Editor&, text: const u8[:], single_line: bool = false) -> bool {
    if e.composing || text.len == 0 || !clipboard_text_valid(text) { return false; }
    if !single_line { return e.insert_text(text); }
    var line: u8[>..] = [];
    for b in text { if b != 10 && b != 13 { line.push(b); } }
    line.len > 0 && e.insert_text(line)
}

enum ClipboardKind { Text, Path, Png, Jpeg, Tiff, Gif, Webp, Svg, Bmp, Ico, Pnm }
struct ClipboardEntry {
    kind: ClipboardKind, start: i64, end: i64, meta_end: i64, html_end: i64, has_metadata: bool,
}
root struct ClipboardItem {
    entries: ClipboardEntry[>..<], bytes: u8[>..<],
}
let MAX_CLIPBOARD_BYTES = 67108864;
let MAX_CLIPBOARD_ENTRIES = 1024;
fn reset_clipboard(item: ClipboardItem&) {
    item.entries.clear();
    item.bytes.clear();
}
fn valid_clipboard_entry(kind: ClipboardKind, data: const u8[:], metadata: const u8[:], html: const u8[:], has_metadata: bool) -> bool {
    match kind {
        Text => { if !valid_utf8(data) || !valid_utf8(metadata) || !valid_utf8(html) { return false; } },
        _ => {
            if data.len == 0 || metadata.len != 0 || html.len != 0 || has_metadata { return false; }
            match kind { Path => { if !clipboard_text_valid(data) { return false; } }, _ => {} }
        },
    }
    true
}
fn valid_item(item: ClipboardItem&) -> bool {
    if item.entries.len == 0 || item.entries.len > MAX_CLIPBOARD_ENTRIES || item.bytes.len > MAX_CLIPBOARD_BYTES { return false; }
    var end = 0;
    for e in item.entries {
        if e.start != end || e.end < end || e.meta_end < e.end || e.html_end < e.meta_end || e.html_end > item.bytes.len { return false; }
        if !e.has_metadata && e.end != e.meta_end { return false; }
        if !valid_clipboard_entry(e.kind, item.bytes[e.start..e.end], item.bytes[e.end..e.meta_end], item.bytes[e.meta_end..e.html_end], e.has_metadata) { return false; }
        end = e.html_end;
    }
    end == item.bytes.len
}
fn add_entry(item: ClipboardItem&, kind: ClipboardKind, data: const u8[:], metadata: const u8[:] = "", html: const u8[:] = "", has_metadata: bool = false) -> bool {
    if item.entries.len >= MAX_CLIPBOARD_ENTRIES || data.len + metadata.len + html.len > MAX_CLIPBOARD_BYTES - item.bytes.len { return false; }
    if !valid_clipboard_entry(kind, data, metadata, html, has_metadata) { return false; }
    let start = item.bytes.len;
    item.bytes.append(data);
    item.bytes.append(metadata);
    item.bytes.append(html);
    item.entries.push(ClipboardEntry { kind, start, start + data.len, start + data.len + metadata.len, item.bytes.len, has_metadata || metadata.len > 0 });
    true
}
fn clipboard_string(item: ClipboardItem&, out: u8[>..]&) -> bool {
    if !item.valid_item() { return false; }
    var value: u8[>..] = [];
    for e in item.entries {
        match e.kind { Text => { value.append(item.bytes[e.start..e.end]); }, _ => {} }
    }
    if value.len == 0 {
        for e in item.entries {
            match e.kind { Path => { value.append(item.bytes[e.start..e.end]); }, _ => {} }
        }
    }
    if value.len == 0 { return false; }
    out.clear();
    out.append(value);
    true
}
fn clipboard_metadata(item: ClipboardItem&, out: u8[>..]&) -> bool {
    if item.entries.len != 1 || !item.entries[0].has_metadata || !item.valid_item() { return false; }
    let e = item.entries[0];
    out.clear();
    out.append(item.bytes[e.end..e.meta_end]);
    true
}
fn paste_item(editor: Editor&, item: ClipboardItem&, single_line: bool = false) -> bool {
    var text: u8[>..] = [];
    item.clipboard_string(text) && editor.paste_text(text, single_line)
}

let CLIPBOARD_IMAGES = [ClipboardKind.Png, ClipboardKind.Jpeg, ClipboardKind.Webp, ClipboardKind.Gif, ClipboardKind.Svg, ClipboardKind.Bmp, ClipboardKind.Tiff, ClipboardKind.Ico, ClipboardKind.Pnm];
fn image_mime(kind: ClipboardKind) -> const u8[:] { match kind {
    Png => "image/png",
    Jpeg => "image/jpeg",
    Webp => "image/webp",
    Gif => "image/gif",
    Svg => "image/svg+xml",
    Bmp => "image/bmp",
    Tiff => "image/tiff",
    Ico => "image/ico",
    Pnm => "image/x-portable-anymap",
    _ => "",
} }
fn image_extension(kind: ClipboardKind) -> const u8[:] { match kind {
    Png => "png",
    Jpeg => "jpg",
    Webp => "webp",
    Gif => "gif",
    Svg => "svg",
    Bmp => "bmp",
    Tiff => "tiff",
    Ico => "ico",
    Pnm => "pnm",
    _ => "",
} }
fn clipboard_image_kind(mime: const u8[:]) -> ClipboardKind, bool {
    if mime == "image/jpg" { return ClipboardKind.Jpeg, true; }
    if mime == "image/tif" { return ClipboardKind.Tiff, true; }
    for kind in CLIPBOARD_IMAGES { if kind.image_mime() == mime { return kind, true; } }
    return ClipboardKind.Text, false;
}
