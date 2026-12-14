namespace macos;
import std;
import ffi;
import binary;

fn diffuse(x: u64) -> u64 {
    let c: u64 = 0x6eed0e9da4d94a4f;
    let v = x * c;
    (v ^ ((v >> 32) >> (v >> 60))) * c
}
// GPUI stores SeaHash of Rust str (UTF-8 plus the 0xff terminator), big endian.
fn text_hash(text: const u8[:]) -> u64 {
    var lanes = [0x16f11fe89b0d677c as u64, 0xb480a793d8e6c86c, 0x6fe2e5aaf078ebc9, 0x14f994a4c5259381];
    var pos = 0;
    while pos + 8 <= text.len {
        let lane = pos / 8 % 4;
        lanes[lane] = diffuse(lanes[lane] ^ binary::u64le(text, pos));
        pos += 8;
    }
    var tail: u64 = 255;
    var i = text.len;
    while i > pos { i--; tail = (tail << 8) | text[i]; }
    let index = pos / 8 % 4;
    lanes[index] = diffuse(lanes[index] ^ tail);
    diffuse(lanes[0] ^ lanes[1] ^ lanes[2] ^ lanes[3] ^ ((text.len + 1) as u64))
}

enum BoardKind { General, Find, Private }
root struct Pasteboard { name: u8[>..], unique: bool }
fn native(board: Pasteboard&) -> u64 {
    if board.name.len == 0 { return 0; }
    call(cls("NSPasteboard"), "pasteboardWithName:", string(board.name))
}
fn open(board: Pasteboard&, kind: BoardKind) -> bool {
    if board.name.len != 0 || !load_appkit() { return false; }
    let token = pool_push(system.push);
    defer pool_pop(system.pop, token);
    board.unique = false;
    let pasteboard = cls("NSPasteboard");
    var pb: u64 = 0;
    match kind {
        General => { pb = get(pasteboard, "generalPasteboard"); },
        Find => {
            let symbol = ffi::dlsym(system.app, "NSPasteboardNameFind");
            if symbol == 0 { return false; }
            pb = call(pasteboard, "pasteboardWithName:", ffi::load_u64(symbol));
        },
        Private => { pb = get(pasteboard, "pasteboardWithUniqueName"); board.unique = true; },
    }
    ffi::cstr(get(get(pb, "name"), "UTF8String"), board.name) && board.name.len > 0
}
fn close(board: Pasteboard&) {
    if board.name.len == 0 { return; }
    let token = pool_push(system.push);
    defer pool_pop(system.pop, token);
    if board.unique { notify0(system.msg, board.native(), selector("releaseGlobally")); }
    board.name.clear();
    board.unique = false;
}
fn uti(kind: kgpui::ClipboardKind) -> const u8[:] {
    match kind {
        Text => "public.utf8-plain-text", Path => "public.file-url", Png => "public.png",
        Jpeg => "public.jpeg", Tiff => "public.tiff", Gif => "com.compuserve.gif",
        Webp => "org.webmproject.webp", Svg => "public.svg-image", Bmp => "com.microsoft.bmp", Ico => "com.microsoft.ico", Pnm => "public.pbm",
    }
}
fn put_data(obj: u64, kind: const u8[:], bytes: const u8[:]) -> bool {
    let payload = data(bytes);
    payload != 0 && flag2(system.msg, obj, selector("setData:forType:"), payload, string(kind)) != 0
}
fn stage_entry(obj: u64, item: kgpui::ClipboardItem&, entry: kgpui::ClipboardEntry) -> bool {
    let bytes = item.bytes[entry.start..entry.end];
    let kind = uti(entry.kind);
    match entry.kind {
        Path => {
            if bytes.len == 0 || bytes[0] != '/' || !kgpui::clipboard_text_valid(bytes) { return false; }
            let url = pair(cls("NSURL"), "fileURLWithPath:isDirectory:", string(bytes), 0);
            let value = get(url, "absoluteString");
            return value != 0 && flag2(system.msg, obj, selector("setString:forType:"), value, string(kind)) != 0;
        },
        Text => {
            if entry.has_metadata {
                var hash: u8[>..] = [];
                binary::write_u64be(hash, text_hash(bytes));
                if !put_data(obj, "org.kense.kgpui.text-hash", hash) || !put_data(obj, "org.kense.kgpui.metadata", item.bytes[entry.end..entry.meta_end]) { return false; }
            }
            if entry.html_end > entry.meta_end && !put_data(obj, "public.html", item.bytes[entry.meta_end..entry.html_end]) { return false; }
        },
        _ => {},
    }
    put_data(obj, kind, bytes)
}
fn write_item(board: Pasteboard&, item: kgpui::ClipboardItem&) -> bool {
    if board.name.len == 0 || !item.valid_item() { return false; }
    let token = pool_push(system.push);
    defer pool_pop(system.pop, token);
    let pb = board.native();
    let array = get(cls("NSMutableArray"), "array");
    if pb == 0 || array == 0 { return false; }
    for entry in item.entries {
        let obj = get(get(cls("NSPasteboardItem"), "new"), "autorelease");
        if obj == 0 || !stage_entry(obj, item, entry) { return false; }
        notify1(system.msg, array, selector("addObject:"), obj);
    }
    let cleared = get(pb, "clearContents");
    if flag1(system.msg, pb, selector("writeObjects:"), array) == 0 { return false; }
    // AppKit accepts GPUI's legacy type names on NSPasteboard only.
    if item.entries.len == 1 && item.entries[0].has_metadata {
        let e = item.entries[0];
        var hash: u8[>..] = [];
        binary::write_u64be(hash, text_hash(item.bytes[..e.end]));
        return put_data(pb, "zed-text-hash", hash) && put_data(pb, "zed-metadata", item.bytes[e.end..e.meta_end]);
    }
    true
}
fn fetch(obj: u64, kind: const u8[:], out: u8[>..]&) -> bool {
    let payload = call(obj, "dataForType:", string(kind));
    if payload == 0 { return false; }
    let size = get(payload, "length");
    if size > kgpui::MAX_CLIPBOARD_BYTES { return false; }
    size == 0 || ffi::bytes(get(payload, "bytes"), size as i64, out)
}
fn has_type(types: u64, kind: const u8[:]) -> bool {
    flag1(system.msg, types, selector("containsObject:"), string(kind)) != 0
}
fn append_path(path: u64, draft: kgpui::ClipboardItem&, limit: i64) -> bool {
    if path == 0 || flag1(system.msg, path, selector("isKindOfClass:"), cls("NSString")) == 0 { return false; }
    var bytes: u8[>..] = [];
    let size = call(path, "lengthOfBytesUsingEncoding:", 4);
    if size == 0 || draft.bytes.len > limit || size > (limit - draft.bytes.len) as u64 || !ffi::bytes(get(path, "UTF8String"), size as i64, bytes) || bytes[0] != '/' { return false; }
    draft.add_entry(kgpui::ClipboardKind.Path, bytes)
}
fn decode_path(obj: u64, draft: kgpui::ClipboardItem&, limit: i64) -> bool {
    let path_type = uti(kgpui::ClipboardKind.Path);
    let raw = call(obj, "stringForType:", string(path_type));
    if raw == 0 { return false; }
    let url = call(cls("NSURL"), "URLWithString:", raw);
    if flag0(system.msg, url, selector("isFileURL")) == 0 { return false; }
    let host = ffi::cstr(get(get(url, "host"), "UTF8String"));
    if host.len > 0 && host != "localhost" { return false; }
    let path = get(url, "path");
    append_path(path, draft, limit)
}
fn decode_entry(obj: u64, legacy: u64, draft: kgpui::ClipboardItem&) -> bool {
    let types = get(obj, "types");
    var bytes: u8[>..] = [];
    var supported = false;
    let path_type = uti(kgpui::ClipboardKind.Path);
    if has_type(types, path_type) {
        if !decode_path(obj, draft, kgpui::MAX_CLIPBOARD_BYTES) { return false; }
        supported = true;
    }
    let text_type = uti(kgpui::ClipboardKind.Text);
    if has_type(types, text_type) || has_type(types, "public.html") {
        var html:     u8[>..] = [];
        var hash:     u8[>..] = [];
        var metadata: u8[>..] = [];
        if has_type(types, text_type) && !fetch(obj, text_type, bytes) { return false; }
        if has_type(types, "public.html") && !fetch(obj, "public.html", html) { return false; }
        let modern = has_type(types, "org.kense.kgpui.text-hash");
        let src = if modern { obj } else { legacy };
        let hash_type = if modern { "org.kense.kgpui.text-hash" } else { "zed-text-hash" };
        let meta_type = if modern { "org.kense.kgpui.metadata" } else { "zed-metadata" };
        let valid = src != 0 && fetch(src, hash_type, hash) && hash.len == 8 && binary::u64be(hash, 0) == text_hash(bytes) &&
            fetch(src, meta_type, metadata) && kgpui::valid_utf8(metadata);
        if !valid { metadata.clear(); }
        return draft.add_entry(kgpui::ClipboardKind.Text, bytes, metadata, html, valid);
    }
    if supported { return true; }
    for kind in kgpui::CLIPBOARD_IMAGES {
        if has_type(types, uti(kind)) { return fetch(obj, uti(kind), bytes) && draft.add_entry(kind, bytes); }
    }
    true
}
fn read_item(board: Pasteboard&, item: kgpui::ClipboardItem&) -> bool {
    if board.name.len == 0 { return false; }
    let token = pool_push(system.push);
    defer pool_pop(system.pop, token);
    let pb = board.native();
    let before = get(pb, "changeCount");
    let objects = get(pb, "pasteboardItems");
    let n = get(objects, "count");
    if n == 0 || n > kgpui::MAX_CLIPBOARD_ENTRIES { return false; }
    var draft = kgpui::ClipboardItem { .. };
    for i in 0..(n as i64) {
        if !decode_entry(call(objects, "objectAtIndex:", i as u64), if n == 1 { pb } else { 0 }, draft) { return false; }
    }
    if draft.entries.len == 0 || before != get(pb, "changeCount") { return false; }
    item.reset_clipboard();
    item.entries.append(draft.entries);
    item.bytes.append(draft.bytes);
    true
}

fn exchange_clipboard(board: Pasteboard&, write: bool, bytes: u8[>..]&) -> bool {
    var item = kgpui::ClipboardItem { .. };
    if write { return item.add_entry(kgpui::ClipboardKind.Text, bytes) && board.write_item(item); }
    board.read_item(item) && item.clipboard_string(bytes)
}
// Use the same acknowledged cut semantics as the portable desktop adapter.
fn edit_clipboard(board: Pasteboard&, editor: kgpui::Editor&, action: kgpui::ClipboardAction, single_line: bool = false) -> bool {
    editor.clipboard_action(action, single_line) { write, bytes => board.exchange_clipboard(write, bytes) }
}
