namespace macos;
import std;
import ffi;

// NSApplication owns a single menu bar. The target lives for the process
// because AppKit can still send actions from retained, superseded items.
var menu_target: u64       = 0;
var serial:      i64       = 0;
var installed:   i64       = 0;
var menu_events: i64[>..<] = [];
var opened_menu: bool      = false;
let TAG_STEP = 8192;
fn receive_command(target: u64, command: u64, sender: u64) {
    if target != menu_target || sender == 0 || (installed == 0 && dock_epoch == 0) { return; }
    if command == selector("menuWillOpen:") {
        var root = sender;
        while get(root, "supermenu") != 0 { root = get(root, "supermenu"); }
        if root == dock_root && dock_epoch != 0 { dock_opened = true; return; }
        if installed != 0 && root == get(get(cls("NSApplication"), "sharedApplication"), "mainMenu") { opened_menu = true; }
        return;
    }
    let tag = get(sender, "tag") as! i64;
    if tag < TAG_STEP || flag0(system.msg, sender, selector("isEnabled")) == 0 { return; }
    if tag / TAG_STEP == dock_epoch { dock_events.push(tag); return; }
    if tag / TAG_STEP != installed { return; }
    // Standard Edit commands belong to the responder of an open native panel.
    if command != selector("kgpuiCommand:") {
        let app = get(cls("NSApplication"), "sharedApplication");
        if get(app, "modalWindow") != 0 {
            let recipient = call(app, "targetForAction:", command);
            if recipient != 0 && recipient != menu_target &&
                flag3(system.msg, app, selector("sendAction:to:from:"), command, recipient, sender) != 0 { return; }
        }
    }
    menu_events.push(tag);
}
fn menu_selector(role: kgpui::MenuRole) -> u64 {
    match role {
        Custom => selector("kgpuiCommand:"), Cut => selector("cut:"), Copy => selector("copy:"),
        Paste => selector("paste:"), SelectAll => selector("selectAll:"), Undo => selector("undo:"), Redo => selector("redo:"),
    }
}
fn ensure_menu_target() -> bool {
    if menu_target != 0 { return true; }
    let lib = ffi::dlopen("/usr/lib/libobjc.A.dylib");
    if lib == 0 { return false; }
    defer ffi::dlclose(lib);
    let alloc = ffi::dlsym(lib, "objc_allocateClassPair");
    let register = ffi::dlsym(lib, "objc_registerClassPair");
    let add = ffi::dlsym(lib, "class_addMethod");
    if alloc == 0 || register == 0 || add == 0 { return false; }
    let type_id = allocate_class(alloc, cls("NSObject"), ffi::slice_ptr("KGPUIAppMenuTargetV1\0"), 0);
    if type_id == 0 { return false; }
    for role in [kgpui::MenuRole.Custom, kgpui::MenuRole.Cut, kgpui::MenuRole.Copy, kgpui::MenuRole.Paste, kgpui::MenuRole.SelectAll, kgpui::MenuRole.Undo, kgpui::MenuRole.Redo] {
        if add_method(add, type_id, menu_selector(role), c_fn_ptr(menu_command), ffi::slice_ptr("v@:@\0")) == 0 {
            let dispose = ffi::dlsym(lib, "objc_disposeClassPair");
            if dispose != 0 { class_operation(dispose, type_id); }
            return false;
        }
    }
    if add_method(add, type_id, selector("menuWillOpen:"), c_fn_ptr(menu_command), ffi::slice_ptr("v@:@\0")) == 0 {
        let dispose = ffi::dlsym(lib, "objc_disposeClassPair");
        if dispose != 0 { class_operation(dispose, type_id); }
        return false;
    }
    class_operation(register, type_id);
    menu_target = get(type_id, "new");
    menu_target != 0
}
fn modifier_mask(mods: i64) -> u64 {
    var mask: u64 = 0;
    if (mods & kgpui::MENU_COMMAND) != 0 { mask |= 1 << 20; }
    if (mods & kgpui::MENU_CONTROL) != 0 { mask |= 1 << 18; }
    if (mods & kgpui::MENU_ALT) != 0 { mask |= 1 << 19; }
    if (mods & kgpui::MENU_SHIFT) != 0 { mask |= 1 << 17; }
    mask
}
fn set_value(obj: u64, name: const u8[:], value: u64) {
    notify1(system.msg, obj, selector(name), value);
}
fn menu_object(title: const u8[:]) -> u64 {
    let menu = get(get(cls("NSMenu"), "new"), "autorelease");
    set_value(menu, "setTitle:", string(title));
    set_value(menu, "setAutoenablesItems:", 0);
    return menu;
}
struct NativeItem { item: u64, submenu: u64, action: i64, enabled: bool }
root struct MenuHost {
    route:      kgpui::MenuRoute,
    generation: i64, previous: u64, previous_services: u64, previous_holder: u64,
    main:       u64, services: u64, items: NativeItem[>..<],
}
// Some AppKit releases keep the first registered Services menu for the
// lifetime of the process. Move that same object between menu trees.
fn holder(menu: u64) -> u64 {
    let parent = get(menu, "supermenu");
    if parent == 0 { return 0; }
    let index = call(parent, "indexOfItemWithSubmenu:", menu);
    if index >= get(parent, "numberOfItems") { return 0; }
    call(parent, "itemAtIndex:", index)
}
fn restore_services(host: MenuHost&, app: u64) {
    if host.services == 0 { return; }
    set_value(holder(host.services), "setSubmenu:", 0);
    if host.previous_holder != 0 && get(host.previous_holder, "submenu") == 0 {
        set_value(host.previous_holder, "setSubmenu:", host.previous_services);
    }
    if host.previous_services == 0 { set_value(app, "setServicesMenu:", 0); }
}
fn build_items(main_menu: u64, bar: kgpui::MenuBar&, epoch: i64, items: NativeItem[>..<]&, service_index: i64&) -> bool {
    for i in bar.items.len {
        let entry = bar.items[i];
        let parent = if entry.parent < 0 { main_menu } else { items[entry.parent].submenu };
        if parent == 0 { return false; }
        let enabled = !entry.options.disabled && (entry.parent < 0 || items[entry.parent].enabled);
        let name = bar.bytes[entry.start..entry.end];
        let item = match entry.kind {
            Separator => get(cls("NSMenuItem"), "separatorItem"),
            _ => get(get(cls("NSMenuItem"), "new"), "autorelease"),
        };
        if item == 0 { return false; }
        var submenu: u64 = 0;
        match entry.kind {
            Separator => {},
            Action => {
                set_value(item, "setTitle:", string(name));
                set_value(item, "setTag:", (epoch * TAG_STEP + i + 1) as u64);
                set_value(item, "setTarget:", menu_target);
                set_value(item, "setAction:", menu_selector(entry.options.role));
                set_value(item, "setKeyEquivalent:", string(bar.bytes[entry.end..entry.key_end]));
                set_value(item, "setKeyEquivalentModifierMask:", modifier_mask(entry.options.modifiers));
                set_value(item, "setState:", if entry.options.checked { 1 } else { 0 });
            },
            _ => {
                submenu = menu_object(name);
                if submenu == 0 { return false; }
                set_value(item, "setTitle:", string(name));
                match entry.kind { Submenu => { set_value(submenu, "setDelegate:", menu_target); }, _ => {} }
                set_value(item, "setSubmenu:", submenu);
                match entry.kind { Services => { service_index = i; }, _ => {} }
            },
        }
        set_value(parent, "addItem:", item);
        set_value(item, "setEnabled:", if enabled { 1 } else { 0 });
        items.push(NativeItem { item, submenu, if enabled { entry.action } else { 0 }, enabled });
    }
    true
}
fn install(host: MenuHost&, bar: kgpui::MenuBar&) -> bool {
    if bar.dock || host.generation != installed || !bar.valid_menu() || !load_appkit() || serial >= 0x3ffffffffffff { return false; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    let app = get(cls("NSApplication"), "sharedApplication");
    if app == 0 || !ensure_menu_target() { return false; }
    if installed != 0 && get(app, "mainMenu") != host.main { return false; }
    let main_menu = menu_object("");
    if main_menu == 0 { return false; }
    var items: NativeItem[>..<] = [];
    var service_index = -1;
    let epoch = serial + 1;
    if !build_items(main_menu, bar, epoch, items, service_index) { return false; }
    var services: u64 = if service_index >= 0 { items[service_index].submenu } else { 0 };
    if installed == 0 {
        host.previous = get(get(app, "mainMenu"), "retain");
        host.previous_services = get(get(app, "servicesMenu"), "retain");
        host.previous_holder = get(holder(host.previous_services), "retain");
    }
    if services != 0 {
        let current = get(app, "servicesMenu");
        if current != 0 {
            set_value(holder(current), "setSubmenu:", 0);
            set_value(items[service_index].item, "setSubmenu:", current);
            services = current;
            items[service_index].submenu = current;
        } else {
            set_value(services, "setAutoenablesItems:", 1);
            set_value(app, "setServicesMenu:", services);
        }
    } else { host.restore_services(app); }
    set_value(app, "setMainMenu:", main_menu);
    host.main = main_menu;
    host.services = services;
    host.items.clear();
    host.items.append(items);
    serial = epoch;
    installed = epoch;
    host.generation = epoch;
    host.route = kgpui::MenuRoute { .. };
    opened_menu = false;
    menu_events.clear();
    true
}
fn close(host: MenuHost&) {
    if host.generation == 0 || host.generation != installed { return; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    let app = get(cls("NSApplication"), "sharedApplication");
    installed = 0;
    opened_menu = false;
    host.route = kgpui::MenuRoute { .. };
    menu_events.clear();
    if get(app, "mainMenu") == host.main {
        host.restore_services(app);
        set_value(app, "setMainMenu:", host.previous);
    }
    notify0(system.msg, host.previous_holder, selector("release"));
    host.previous_holder = 0;
    notify0(system.msg, host.previous, selector("release"));
    notify0(system.msg, host.previous_services, selector("release"));
    host.previous = 0;
    host.previous_services = 0;
    host.items.clear();
    host.generation = 0;
    host.main = 0;
    host.services = 0;
}
// Invoke AppKit's target/action dispatch, including the same callback as a click.
fn perform(host: MenuHost&, index: i64) -> bool {
    if installed == 0 || installed != host.generation || index < 0 || index >= host.items.len || host.items[index].action == 0 { return false; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    if get(get(cls("NSApplication"), "sharedApplication"), "mainMenu") != host.main { return false; }
    perform_item(host.items[index].item)
}
fn perform_item(item: u64) -> bool {
    if flag0(system.msg, item, selector("isEnabled")) == 0 { return false; }
    let menu = get(item, "menu");
    let pos = call(menu, "indexOfItem:", item);
    if menu == 0 || pos >= get(menu, "numberOfItems") { return false; }
    set_value(menu, "performActionForItemAtIndex:", pos);
    true
}
fn take_will_open(host: MenuHost&) -> bool {
    if host.generation == 0 || installed != host.generation || !opened_menu { return false; }
    opened_menu = false;
    true
}
fn install_window<G>(host: MenuHost&, app: kgpui::App<G>&, owner: kgpui::Entity<kgpui::Window>, bar: kgpui::MenuBar&) -> bool {
    if app.stopped || !app.drawable_window(owner) || !kgpui::same_window(owner, app.active) || !host.install(bar) { return false; }
    host.route = kgpui::MenuRoute { owner, host.generation };
    true
}
fn drain(host: MenuHost&, actions: i64[>..<]&) -> i64 {
    if host.route.generation != 0 { return 0; }
    host.drain_pending(actions)
}
fn drain_pending(host: MenuHost&, actions: i64[>..<]&) -> i64 {
    if installed == 0 || installed != host.generation { return 0; }
    drain_items(host.items, installed, menu_events, actions)
}
fn drain_items(items: NativeItem[>..<]&, epoch: i64, events: i64[>..<]&, actions: i64[>..<]&) -> i64 {
    let before = actions.len;
    for tag in events {
        let index = tag % TAG_STEP - 1;
        if tag / TAG_STEP != epoch || index < 0 || index >= items.len { continue; }
        let action = items[index].action;
        if action > 0 { actions.push(action); }
    }
    events.clear();
    actions.len - before
}

// A stale route cannot drain a newer installation. Once removed from the
// queue an action is never redirected to an unrelated active window.
fn drain_window<G>(host: MenuHost&, app: kgpui::App<G>&, actions: i64[>..<]&) -> i64 {
    let route = host.route;
    if route.generation == 0 || route.generation != host.generation { return 0; }
    var pending: i64[>..<] = [];
    let count = host.drain_pending(pending);
    let before = actions.len;
    for action in pending {
        let delivered = app.dispatch_menu(route, host.generation, action, actions);
    }
    actions.len - before
}
