namespace macos;
import std;
import ffi;

var dock_type:      u64       = 0;
var dock_proxy:     u64       = 0;
var prior_delegate: u64       = 0;
var dock_root:      u64       = 0;
var dock_epoch:     i64       = 0;
var dock_events:    i64[>..<] = [];
var dock_opened = false;

root struct DockHost { generation: i64, items: NativeItem[>..<] }

// NSApplication keeps a weak delegate. Forward optional callbacks to the
// graphics host for the entire time that our Dock menu is installed.
fn ensure_dock_type() -> bool {
    if dock_type != 0 { return true; }
    let lib = ffi::dlopen("/usr/lib/libobjc.A.dylib");
    if lib == 0 { return false; }
    defer ffi::dlclose(lib);
    let alloc = ffi::dlsym(lib, "objc_allocateClassPair");
    let register = ffi::dlsym(lib, "objc_registerClassPair");
    let add = ffi::dlsym(lib, "class_addMethod");
    let dispose = ffi::dlsym(lib, "objc_disposeClassPair");
    if alloc == 0 || register == 0 || add == 0 || dispose == 0 { return false; }
    let t = allocate_class(alloc, cls("NSObject"), ffi::slice_ptr("KGPUIDockDelegateV1\0"), 0);
    if t == 0 { return false; }
    if add_method(add, t, selector("applicationDockMenu:"), c_fn_ptr(dock_callback), ffi::slice_ptr("@@:@\0")) == 0 ||
        add_method(add, t, selector("respondsToSelector:"), c_fn_ptr(dock_responds), ffi::slice_ptr("B@::\0")) == 0 ||
        add_method(add, t, selector("forwardingTargetForSelector:"), c_fn_ptr(dock_forward), ffi::slice_ptr("@@::\0")) == 0 {
        class_operation(dispose, t);
        return false;
    }
    class_operation(register, t);
    dock_type = t;
    true
}
fn owns_dock(host: DockHost&) -> bool {
    dock_epoch != 0 && dock_epoch == host.generation && get(get(cls("NSApplication"), "sharedApplication"), "delegate") == dock_proxy
}
fn install(host: DockHost&, bar: kgpui::MenuBar&) -> bool {
    if !bar.dock || host.generation != dock_epoch || !bar.valid_menu() || !load_appkit() || serial >= 0x3ffffffffffff { return false; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    let app = get(cls("NSApplication"), "sharedApplication");
    if app == 0 || !ensure_menu_target() || !ensure_dock_type() { return false; }
    if dock_epoch != 0 && !host.owns_dock() { return false; }
    let menu = menu_object("");
    if menu == 0 { return false; }
    set_value(menu, "setDelegate:", menu_target);
    var items: NativeItem[>..<] = [];
    var service_index = -1;
    let epoch = serial + 1;
    if !build_items(menu, bar, epoch, items, service_index) { return false; }
    let first = dock_epoch == 0;
    if first {
        dock_proxy = get(dock_type, "new");
        if dock_proxy == 0 { return false; }
        prior_delegate = get(get(app, "delegate"), "retain");
    }
    let old = dock_root;
    dock_root = get(menu, "retain");
    serial = epoch;
    dock_epoch = epoch;
    host.generation = epoch;
    host.items.clear();
    host.items.append(items);
    dock_opened = false;
    dock_events.clear();
    if first { set_value(app, "setDelegate:", dock_proxy); }
    notify0(system.msg, old, selector("release"));
    true
}
fn close(host: DockHost&) {
    if dock_epoch == 0 || host.generation != dock_epoch { return; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    let app = get(cls("NSApplication"), "sharedApplication");
    dock_epoch = 0;
    if get(app, "delegate") == dock_proxy { set_value(app, "setDelegate:", prior_delegate); }
    notify0(system.msg, prior_delegate, selector("release"));
    notify0(system.msg, dock_proxy, selector("release"));
    notify0(system.msg, dock_root, selector("release"));
    prior_delegate = 0;
    dock_proxy = 0;
    dock_root = 0;
    dock_events.clear();
    dock_opened = false;
    host.generation = 0;
    host.items.clear();
}
fn perform(host: DockHost&, index: i64) -> bool {
    if !host.owns_dock() || index < 0 || index >= host.items.len || host.items[index].action == 0 { return false; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    perform_item(host.items[index].item)
}
fn take_will_open(host: DockHost&) -> bool {
    if !dock_opened || !host.owns_dock() { return false; }
    dock_opened = false;
    true
}
fn drain(host: DockHost&, actions: i64[>..<]&) -> i64 {
    if !host.owns_dock() { return 0; }
    drain_items(host.items, dock_epoch, dock_events, actions)
}
