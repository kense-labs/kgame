namespace win32;
import ffi;
import std;
import binary;

struct Runtime {
    user32:             u64,
    kernel32:           u64,
    open_clipboard:     u64,
    close_clipboard:    u64,
    empty_clipboard:    u64,
    get_clipboard_data: u64,
    set_clipboard_data: u64,
    has_format:         u64,
    seq_number:         u64,
    global_alloc:       u64,
    global_lock:        u64,
    global_unlock:      u64,
    global_size:        u64,
    global_free:        u64,
    is_window:          u64,
    is_iconic:          u64,
    is_zoomed:          u64,
    is_visible:         u64,
    desktop_window:     u64,
    foreground_window:  u64,
    window_rect:        u64,
    client_rect:        u64,
    dpi_for_window:     u64,
    monitor_from_win:   u64,
    monitor_info:       u64,
    move_window:        u64,
    show_window:        u64,
    set_foreground:     u64,
    create_menu:        u64,
    create_popup:       u64,
    destroy_menu:       u64,
    append_menu_w:      u64,
    menu_item_count:    u64,
}

var system = Runtime { .. };

fn load_win32() -> bool {
    if system.user32 != 0 && system.kernel32 != 0 { return true; }
    let u = ffi::dlopen("user32.dll");
    let k = ffi::dlopen("kernel32.dll");
    if u == 0 || k == 0 { return false; }
    let r = Runtime {
        user32:             u,
        kernel32:           k,
        open_clipboard:     ffi::dlsym(u, "OpenClipboard"),
        close_clipboard:    ffi::dlsym(u, "CloseClipboard"),
        empty_clipboard:    ffi::dlsym(u, "EmptyClipboard"),
        get_clipboard_data: ffi::dlsym(u, "GetClipboardData"),
        set_clipboard_data: ffi::dlsym(u, "SetClipboardData"),
        has_format:         ffi::dlsym(u, "IsClipboardFormatAvailable"),
        seq_number:         ffi::dlsym(u, "GetClipboardSequenceNumber"),
        global_alloc:       ffi::dlsym(k, "GlobalAlloc"),
        global_lock:        ffi::dlsym(k, "GlobalLock"),
        global_unlock:      ffi::dlsym(k, "GlobalUnlock"),
        global_size:        ffi::dlsym(k, "GlobalSize"),
        global_free:        ffi::dlsym(k, "GlobalFree"),
        is_window:          ffi::dlsym(u, "IsWindow"),
        is_iconic:          ffi::dlsym(u, "IsIconic"),
        is_zoomed:          ffi::dlsym(u, "IsZoomed"),
        is_visible:         ffi::dlsym(u, "IsWindowVisible"),
        desktop_window:     ffi::dlsym(u, "GetDesktopWindow"),
        foreground_window:  ffi::dlsym(u, "GetForegroundWindow"),
        window_rect:        ffi::dlsym(u, "GetWindowRect"),
        client_rect:        ffi::dlsym(u, "GetClientRect"),
        dpi_for_window:     ffi::dlsym(u, "GetDpiForWindow"),
        monitor_from_win:   ffi::dlsym(u, "MonitorFromWindow"),
        monitor_info:       ffi::dlsym(u, "GetMonitorInfoW"),
        move_window:        ffi::dlsym(u, "MoveWindow"),
        show_window:        ffi::dlsym(u, "ShowWindow"),
        set_foreground:     ffi::dlsym(u, "SetForegroundWindow"),
        create_menu:        ffi::dlsym(u, "CreateMenu"),
        create_popup:       ffi::dlsym(u, "CreatePopupMenu"),
        destroy_menu:       ffi::dlsym(u, "DestroyMenu"),
        append_menu_w:      ffi::dlsym(u, "AppendMenuW"),
        menu_item_count:    ffi::dlsym(u, "GetMenuItemCount"),
    };
    if r.open_clipboard == 0 || r.close_clipboard == 0 || r.empty_clipboard == 0 ||
        r.get_clipboard_data == 0 || r.set_clipboard_data == 0 || r.seq_number == 0 ||
        r.global_alloc == 0 || r.global_lock == 0 || r.global_unlock == 0 || r.global_free == 0 ||
        r.is_window == 0 || r.is_iconic == 0 || r.is_visible == 0 || r.window_rect == 0 ||
        r.client_rect == 0 || r.create_menu == 0 || r.create_popup == 0 || r.destroy_menu == 0 ||
        r.append_menu_w == 0 {
        return false;
    }
    system = r;
    true
}

// Encode valid UTF-8 to NUL-terminated UTF-16LE for Win32 W-APIs.
fn utf8_to_utf16le(text: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if !kgpui::valid_utf8(text) { return false; }
    var pos = 0;
    while pos < text.len {
        let cp, step = kgpui::utf8_decode(text, pos);
        if step <= 0 { out.clear(); return false; }
        if cp < 0x10000 {
            binary::write_u16le(out, cp as u16);
        } else {
            let v = cp - 0x10000;
            let hi = (0xd800 + (v >> 10)) as u16;
            let lo = (0xdc00 + (v & 0x3ff)) as u16;
            binary::write_u16le(out, hi);
            binary::write_u16le(out, lo);
        }
        pos += step;
    }
    binary::write_u16le(out, 0);
    true
}

fn push_utf8_scalar(cp: i64, out: u8[>..]&) -> bool {
    if cp < 0 || cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff) { return false; }
    if cp < 0x80 {
        out.push(cp as u8);
    } else if cp < 0x800 {
        out.push((0xc0 | (cp >> 6)) as u8);
        out.push((0x80 | (cp & 0x3f)) as u8);
    } else if cp < 0x10000 {
        out.push((0xe0 | (cp >> 12)) as u8);
        out.push((0x80 | ((cp >> 6) & 0x3f)) as u8);
        out.push((0x80 | (cp & 0x3f)) as u8);
    } else {
        out.push((0xf0 | (cp >> 18)) as u8);
        out.push((0x80 | ((cp >> 12) & 0x3f)) as u8);
        out.push((0x80 | ((cp >> 6) & 0x3f)) as u8);
        out.push((0x80 | (cp & 0x3f)) as u8);
    }
    true
}

// Decode NUL-terminated UTF-16LE bytes to UTF-8. Rejects unpaired surrogates.
fn utf16le_to_utf8(bytes: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var pos = 0;
    while pos + 1 < bytes.len {
        let unit = binary::u16le(bytes, pos) as i64;
        pos += 2;
        if unit == 0 { break; }
        if unit >= 0xd800 && unit <= 0xdbff {
            if pos + 1 >= bytes.len { out.clear(); return false; }
            let lo = binary::u16le(bytes, pos) as i64;
            pos += 2;
            if lo < 0xdc00 || lo > 0xdfff { out.clear(); return false; }
            let cp = 0x10000 + ((unit - 0xd800) << 10) + (lo - 0xdc00);
            if !push_utf8_scalar(cp, out) { out.clear(); return false; }
        } else if unit >= 0xdc00 && unit <= 0xdfff {
            out.clear();
            return false;
        } else {
            if !push_utf8_scalar(unit, out) { out.clear(); return false; }
        }
    }
    kgpui::valid_utf8(out)
}
