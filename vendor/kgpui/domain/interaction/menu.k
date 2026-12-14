namespace kgpui;

enum MenuKind { Submenu, Action, Separator, Services }
enum MenuRole { Custom, Cut, Copy, Paste, SelectAll, Undo, Redo }
let MENU_COMMAND = 1;
let MENU_CONTROL = 2;
let MENU_ALT = 4;
let MENU_SHIFT = 8;
let MENU_LIMIT = 4096;
struct MenuOptions {
    checked: bool, disabled: bool, role: MenuRole = MenuRole.Custom, modifiers: i64,
}
struct MenuItem {
    parent: i64, kind: MenuKind, action: i64, options: MenuOptions,
    start:  i64, end: i64, key_end: i64,
}
root struct MenuBar {
    items: MenuItem[>..<], bytes: u8[>..<], dock: bool,
}
fn menu_string(text: const u8[:]) -> bool {
    for c in text { if c == 0 { return false; } }
    valid_utf8(text)
}
fn valid_menu_item(bar: MenuBar&, index: i64, parent: i64, kind: MenuKind, name: const u8[:], action: i64, key: const u8[:], options: MenuOptions) -> bool {
    if index >= MENU_LIMIT || parent < -1 || parent >= index || !menu_string(name) || !menu_string(key) { return false; }
    if parent != -1 {
        match bar.items[parent].kind { Submenu => {}, _ => { return false; } }
    } else if !bar.dock { match kind { Submenu => {}, _ => { return false; } } }
    if bar.dock { match kind { Services => { return false; }, _ => {} } }
    if options.modifiers < 0 || options.modifiers > 15 || (key.len == 0 && options.modifiers != 0) { return false; }
    match kind {
        Action => { return action > 0 && name.len > 0; },
        _ => {
            if action != 0 || key.len != 0 || options.checked { return false; }
            match options.role { Custom => {}, _ => { return false; } }
            match kind { Separator => { return name.len == 0; }, _ => { return name.len > 0; } }
        },
    }
}
fn append_menu_item(bar: MenuBar&, parent: i64, kind: MenuKind, name: const u8[:], action: i64, key: const u8[:], options: MenuOptions) -> i64 {
    let i = bar.items.len;
    if !bar.valid_menu_item(i, parent, kind, name, action, key, options) { return -1; }
    match kind {
        Services => { for e in bar.items { match e.kind { Services => { return -1; }, _ => {} } } },
        _ => {},
    }
    let start = bar.bytes.len;
    bar.bytes.append(name);
    bar.bytes.append(key);
    bar.items.push(MenuItem { parent, kind, action, options, start, start + name.len, bar.bytes.len });
    i
}
fn add_menu(bar: MenuBar&, parent: i64, name: const u8[:], disabled: bool = false) -> i64 {
    bar.append_menu_item(parent, MenuKind.Submenu, name, 0, "", MenuOptions { disabled: disabled, .. })
}
fn add_menu_action(bar: MenuBar&, parent: i64, name: const u8[:], action: i64, key: const u8[:] = "", options: MenuOptions = MenuOptions { .. }) -> i64 {
    bar.append_menu_item(parent, MenuKind.Action, name, action, key, options)
}
fn add_separator(bar: MenuBar&, parent: i64) -> i64 {
    bar.append_menu_item(parent, MenuKind.Separator, "", 0, "", MenuOptions { .. })
}
fn add_services(bar: MenuBar&, parent: i64, name: const u8[:]) -> i64 {
    bar.append_menu_item(parent, MenuKind.Services, name, 0, "", MenuOptions { .. })
}
fn valid_menu(bar: MenuBar&) -> bool {
    if bar.items.len == 0 || bar.items.len > MENU_LIMIT { return false; }
    var start = 0;
    var services = false;
    for i in bar.items.len {
        let e = bar.items[i];
        if e.start != start || e.end < start || e.key_end < e.end || e.key_end > bar.bytes.len { return false; }
        if !bar.valid_menu_item(i, e.parent, e.kind, bar.bytes[start..e.end], e.action, bar.bytes[e.end..e.key_end], e.options) { return false; }
        match e.kind { Services => { if services { return false; } services = true; }, _ => {} }
        start = e.key_end;
    }
    start == bar.bytes.len
}
fn menu_enabled(bar: MenuBar&, index: i64) -> bool {
    if index < 0 || index >= bar.items.len { return false; }
    var i = index;
    while i >= 0 {
        let e = bar.items[i];
        if e.options.disabled || e.parent >= i || e.parent < -1 { return false; }
        i = e.parent;
    }
    true
}
fn menu_action(bar: MenuBar&, index: i64) -> i64 {
    if !bar.menu_enabled(index) { return 0; }
    match bar.items[index].kind { Action => bar.items[index].action, _ => 0 }
}
