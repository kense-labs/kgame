namespace win32;
import ffi;

let MF_STRING:    u64 = 0;
let MF_GRAYED:    u64 = 1;
let MF_CHECKED:   u64 = 8;
let MF_POPUP:     u64 = 16;
let MF_SEPARATOR: u64 = 0x800;

fn destroy_win32_menu(hmenu: u64) -> bool {
    if !load_win32() || hmenu == 0 { return false; }
    win_i32_1(system.destroy_menu, hmenu) != 0
}

fn menu_item_count(hmenu: u64) -> i64 {
    if !load_win32() || hmenu == 0 || system.menu_item_count == 0 { return -1; }
    win_i32_1(system.menu_item_count, hmenu)
}

// Materialize a validated kgpui::MenuBar into a native Win32 HMENU hierarchy.
// On partial failure, destroys the root HMENU (which recursively frees attached submenus).
fn build_win32_menu(bar: kgpui::MenuBar&) -> u64 {
    if !load_win32() || !bar.valid_menu() { return 0; }
    let root = if bar.dock { win_u64_0(system.create_popup) } else { win_u64_0(system.create_menu) };
    if root == 0 { return 0; }
    var handles: u64[>..<] = [];
    handles.resize(bar.items.len, 0);
    var wide: u8[>..] = [];
    for i in bar.items.len {
        let item = bar.items[i];
        let parent_menu = if item.parent < 0 { root } else { handles[item.parent] };
        if parent_menu == 0 { let ignored = destroy_win32_menu(root); return 0; }
        match item.kind {
            Separator => {
                if win_i32_4(system.append_menu_w, parent_menu, MF_SEPARATOR, 0, 0) == 0 {
                    let ignored = destroy_win32_menu(root);
                    return 0;
                }
            },
            Submenu => {
                let sub = win_u64_0(system.create_popup);
                if sub == 0 || !utf8_to_utf16le(bar.bytes[item.start..item.end], wide) {
                    if sub != 0 { let ignored = destroy_win32_menu(sub); }
                    let ignored = destroy_win32_menu(root);
                    return 0;
                }
                var flags = MF_POPUP;
                if item.options.disabled { flags |= MF_GRAYED; }
                if win_i32_4(system.append_menu_w, parent_menu, flags, sub, ffi::slice_ptr(wide)) == 0 {
                    let ignored = destroy_win32_menu(sub);
                    let ignored = destroy_win32_menu(root);
                    return 0;
                }
                handles[i] = sub;
            },
            Action => {
                if !utf8_to_utf16le(bar.bytes[item.start..item.end], wide) {
                    let ignored = destroy_win32_menu(root);
                    return 0;
                }
                var flags = MF_STRING;
                if item.options.disabled { flags |= MF_GRAYED; }
                if item.options.checked { flags |= MF_CHECKED; }
                if win_i32_4(system.append_menu_w, parent_menu, flags, item.action as u64, ffi::slice_ptr(wide)) == 0 {
                    let ignored = destroy_win32_menu(root);
                    return 0;
                }
            },
            Services => {},
        }
    }
    root
}
