namespace win32;
import ffi;
import std;

let CF_UNICODETEXT: u64 = 13;
let GMEM_MOVEABLE:  u64 = 2;

fn clipboard_sequence() -> u32 {
    if !load_win32() { return 0; }
    win_u32_0(system.seq_number)
}

fn write_clipboard_inner(item: kgpui::ClipboardItem&, check_seq: bool, expected_seq: u32) -> bool {
    if !load_win32() || !item.valid_item() { return false; }
    var found = -1;
    for i in item.entries.len {
        if item.entries[i].kind == kgpui::ClipboardKind.Text { found = i; break; }
    }
    if found < 0 { return false; }
    let entry = item.entries[found];
    var wide: u8[>..] = [];
    if !utf8_to_utf16le(item.bytes[entry.start..entry.end], wide) { return false; }
    let hmem = win_u64_2(system.global_alloc, GMEM_MOVEABLE, wide.len as u64);
    if hmem == 0 { return false; }
    let dst = win_u64_1(system.global_lock, hmem);
    if dst == 0 {
        let ignored = win_u64_1(system.global_free, hmem);
        return false;
    }
    let copied = ffi::write_bytes(dst, wide);
    let unlocked = win_i32_1(system.global_unlock, hmem);
    if !copied {
        let ignored = win_u64_1(system.global_free, hmem);
        return false;
    }
    if win_i32_1(system.open_clipboard, 0) == 0 {
        let ignored = win_u64_1(system.global_free, hmem);
        return false;
    }
    defer { let closed = win_i32_0(system.close_clipboard); }
    // Verify sequence number under the OS clipboard lock to avoid TOCTOU races.
    if check_seq && win_u32_0(system.seq_number) != expected_seq {
        let ignored = win_u64_1(system.global_free, hmem);
        return false;
    }
    if win_i32_0(system.empty_clipboard) == 0 {
        let ignored = win_u64_1(system.global_free, hmem);
        return false;
    }
    if win_u64_2(system.set_clipboard_data, CF_UNICODETEXT, hmem) == 0 {
        let ignored = win_u64_1(system.global_free, hmem);
        return false;
    }
    true
}

// Write the first UTF-8 text entry of item into the Win32 system clipboard.
// Ownership of the GlobalAlloc handle transfers to Windows only on SetClipboardData success.
fn write_clipboard_text(item: kgpui::ClipboardItem&) -> bool {
    write_clipboard_inner(item, false, 0)
}

// Optimistic write: refuse to overwrite if another process updated the clipboard since expected_seq.
fn write_clipboard_if_unchanged(expected_seq: u32, item: kgpui::ClipboardItem&) -> bool {
    write_clipboard_inner(item, true, expected_seq)
}

// Read CF_UNICODETEXT from the Win32 system clipboard into out.
fn read_clipboard_text(out: kgpui::ClipboardItem&) -> bool {
    if !load_win32() { return false; }
    if system.has_format != 0 && win_i32_1(system.has_format, CF_UNICODETEXT) == 0 { return false; }
    if win_i32_1(system.open_clipboard, 0) == 0 { return false; }
    defer { let closed = win_i32_0(system.close_clipboard); }
    let hmem = win_u64_1(system.get_clipboard_data, CF_UNICODETEXT);
    if hmem == 0 { return false; }
    var byte_len = win_u64_1(system.global_size, hmem) as i64;
    if byte_len <= 0 || byte_len > kgpui::MAX_CLIPBOARD_BYTES * 2 { return false; }
    let src = win_u64_1(system.global_lock, hmem);
    if src == 0 { return false; }
    var raw: u8[>..] = [];
    let ok = ffi::bytes(src, byte_len, raw);
    let unlocked = win_i32_1(system.global_unlock, hmem);
    if !ok { return false; }
    var text: u8[>..] = [];
    if !utf16le_to_utf8(raw, text) { return false; }
    out.reset_clipboard();
    out.add_entry(kgpui::ClipboardKind.Text, text)
}
