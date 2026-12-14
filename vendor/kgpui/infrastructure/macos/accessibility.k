namespace macos;
import ffi;
import dictionary;
import math;
import std;

struct AXItem { object: u64, node: kgpui::SemanticNode }
root struct AccessibilityHost {
    view:  u64, previous: u64, root: u64, generation: i64,
    edits: kgpui::AccessibleRequest[>..<], bytes: u8[>..<],
}
// One graphics window per process. Native callbacks only copy data. The
// application checks the original snapshot again when consuming a request.
var ax_type:       u64          = 0;
var ax_imp:        u64          = 0;
var ax_notify:     u64          = 0;
var ax_root:       u64          = 0;
var ax_generation: i64          = 0;
var ax_items:      AXItem[>..<] = [];
var ax_indices = dictionary<u64, i64> {};
var ax_events: kgpui::AccessibleRequest[>..<] = [];
var ax_bytes:  u8[>..<]                       = [];

fn ax_base(cmd: u64) -> u64 { send0(ax_imp, cls("NSAccessibilityElement"), cmd) }
fn ensure_ax_type() -> bool {
    if ax_type != 0 { return true; }
    let lib = ffi::dlopen("/usr/lib/libobjc.A.dylib");
    if lib == 0 { return false; }
    defer ffi::dlclose(lib);
    let alloc = ffi::dlsym(lib, "objc_allocateClassPair");
    let register = ffi::dlsym(lib, "objc_registerClassPair");
    let add = ffi::dlsym(lib, "class_addMethod");
    let dispose = ffi::dlsym(lib, "objc_disposeClassPair");
    ax_imp = ffi::dlsym(lib, "class_getMethodImplementation");
    ax_notify = ffi::dlsym(system.app, "NSAccessibilityPostNotification");
    if alloc == 0 || register == 0 || add == 0 || dispose == 0 || ax_imp == 0 || ax_notify == 0 { return false; }
    let t = allocate_class(alloc, cls("NSAccessibilityElement"), ffi::slice_ptr("KGPUIAccessibilityV2\0"), 0);
    if t == 0 { return false; }
    if add_method(add, t, selector("accessibilityPerformPress"), c_fn_ptr(ax_press), ffi::slice_ptr("B@:\0")) == 0 ||
        add_method(add, t, selector("accessibilityPerformIncrement"), c_fn_ptr(ax_increment), ffi::slice_ptr("B@:\0")) == 0 ||
        add_method(add, t, selector("accessibilityPerformDecrement"), c_fn_ptr(ax_decrement), ffi::slice_ptr("B@:\0")) == 0 ||
        add_method(add, t, selector("setAccessibilityFocused:"), c_fn_ptr(ax_focus), ffi::slice_ptr("v@:B\0")) == 0 ||
        add_method(add, t, selector("setAccessibilityValue:"), c_fn_ptr(ax_value), ffi::slice_ptr("v@:@\0")) == 0 ||
        add_method(add, t, selector("setAccessibilitySelectedTextRange:"), c_fn_ptr(ax_select), ffi::slice_ptr("v@:{_NSRange=QQ}\0")) == 0 ||
        add_method(add, t, selector("isAccessibilitySelectorAllowed:"), c_fn_ptr(ax_allowed), ffi::slice_ptr("B@::\0")) == 0 {
        class_operation(dispose, t);
        return false;
    }
    class_operation(register, t);
    ax_type = t;
    true
}
fn ax_role(role: kgpui::Role) -> u64 {
    match role {
        Window => string("AXWindow"), Group => string("AXGroup"), Button => string("AXButton"),
        Switch => string("AXCheckBox"), CheckBox => string("AXCheckBox"), TextField => string("AXTextField"),
        TextArea => string("AXTextArea"), Label => string("AXStaticText"), List => string("AXList"),
        ListItem => string("AXRow"), Link => string("AXLink"), Dialog => string("AXGroup"),
        Alert => string("AXGroup"), Article => string("AXGroup"), Cell => string("AXCell"),
        ColumnHeader => string("AXButton"), ComboBox => string("AXComboBox"), Feed => string("AXList"),
        Figure => string("AXImage"), Form => string("AXGroup"), Grid => string("AXGrid"),
        GridCell => string("AXCell"), Heading => string("AXHeading"), Image => string("AXImage"),
        ListBox => string("AXList"), ListBoxOption => string("AXRow"), Menu => string("AXMenu"),
        MenuItem => string("AXMenuItem"), MenuItemRadio => string("AXMenuItem"), Meter => string("AXLevelIndicator"),
        MultilineTextInput => string("AXTextArea"), Navigation => string("AXGroup"), Paragraph => string("AXStaticText"),
        ProgressIndicator => string("AXProgressIndicator"), RadioButton => string("AXRadioButton"), RadioGroup => string("AXRadioGroup"),
        Region => string("AXGroup"), Row => string("AXRow"), RowGroup => string("AXGroup"),
        RowHeader => string("AXStaticText"), Slider => string("AXSlider"), SpinButton => string("AXIncrementor"),
        Splitter => string("AXSplitter"), Status => string("AXGroup"), Tab => string("AXRadioButton"),
        TabList => string("AXTabGroup"), TabPanel => string("AXGroup"), Table => string("AXTable"),
        Timer => string("AXStaticText"), Toolbar => string("AXToolbar"), Tree => string("AXOutline"),
        TreeGrid => string("AXOutline"), TreeItem => string("AXRow"), MenuItemCheckBox => string("AXMenuItem"),
        TextInput => string("AXTextField"), SearchInput => string("AXTextField"),
    }
}
fn ax_index(obj: u64) -> i64 {
    if !ax_indices.contains(obj) { return -1; }
    ax_indices.get_or_insert(obj, -1)
}
fn allow_accessibility(obj: u64, cmd: u64, requested: u64) -> bool {
    let i = ax_index(obj);
    if requested == selector("accessibilityPerformPress") { return i >= 0 && kgpui::accepts_accessible(ax_items[i].node, kgpui::AccessibleAction.Press); }
    if requested == selector("setAccessibilityFocused:") { return i >= 0 && kgpui::accepts_accessible(ax_items[i].node, kgpui::AccessibleAction.Focus); }
    if requested == selector("accessibilityPerformIncrement") || requested == selector("accessibilityPerformDecrement") {
        return i >= 0 && kgpui::accepts_accessible(ax_items[i].node, kgpui::AccessibleAction.Increment);
    }
    if requested == selector("setAccessibilityValue:") {
        return i >= 0 && (kgpui::accepts_accessible(ax_items[i].node, kgpui::AccessibleAction.Value) ||
            kgpui::accepts_accessible(ax_items[i].node, kgpui::AccessibleAction.Number));
    }
    if requested == selector("setAccessibilitySelectedTextRange:") {
        return i >= 0 && kgpui::accepts_accessible(ax_items[i].node, kgpui::AccessibleAction.Select);
    }
    flag1(ax_base(cmd), obj, cmd, requested) != 0
}
fn ax_enqueue(obj: u64, kind: kgpui::AccessibleAction, value: u64, range: AXRange) -> bool {
    let i = ax_index(obj);
    if i < 0 || ax_events.len >= 4096 || !kgpui::accepts_accessible(ax_items[i].node, kind) { return false; }
    let start = ax_bytes.len;
    var number: f64 = 0;
    if kind == kgpui::AccessibleAction.Number {
        if value == 0 || flag1(system.msg, value, selector("isKindOfClass:"), cls("NSNumber")) == 0 { return false; }
        number = ax_double_value(system.msg, value, selector("doubleValue"));
        if !is_finite(number) { return false; }
    } else if kind == kgpui::AccessibleAction.Value {
        if value == 0 || flag1(system.msg, value, selector("isKindOfClass:"), cls("NSString")) == 0 { return false; }
        let size = call(value, "lengthOfBytesUsingEncoding:", 4);
        if size > (1048576 - start) as u64 { return false; }
        let text = ffi::bytes(get(value, "UTF8String"), size as i64);
        if text.len != size || !kgpui::valid_utf8(text) { return false; }
        ax_bytes.append(text);
    }
    if kind == kgpui::AccessibleAction.Select && (range.location > 0x7fffffff || range.length > 0x7fffffff - range.location) { return false; }
    ax_events.push(kgpui::AccessibleRequest { kgpui::SemanticTarget { ax_generation, ax_items[i].node.id }, kind, start, ax_bytes.len, kgpui::Utf16Range { range.location as i64, (range.location + range.length) as i64 }, number });
    true
}
fn ax_string(text: const u8[:]) -> u64 {
    get(pair(get(cls("NSString"), "alloc"), "initWithData:encoding:", data(text), 4), "autorelease")
}
fn ax_frame(r: kgpui::Rect, parent: kgpui::Rect, sx: f64, sy: f64) -> AXRect {
    AXRect { (r.x - parent.x) * sx, (parent.y + parent.h - r.y - r.h) * sy, r.w * sx, r.h * sy }
}
fn ax_numeric(value: f64) -> u64 {
    ax_number(system.msg, cls("NSNumber"), selector("numberWithDouble:"), value)
}
fn ax_properties(obj: u64, s: kgpui::Semantics&, n: kgpui::SemanticNode) {
    let a = n.aria;
    if a.selected >= 0 { set_value(obj, "setAccessibilitySelected:", a.selected as u64); }
    if a.expanded >= 0 { set_value(obj, "setAccessibilityExpanded:", a.expanded as u64); }
    if a.level > 0 { set_value(obj, "setAccessibilityDisclosureLevel:", (a.level - 1) as u64); }
    if a.position > 0 { set_value(obj, "setAccessibilityIndex:", (a.position - 1) as u64); }
    if a.has_min { set_value(obj, "setAccessibilityMinValue:", ax_numeric(a.minimum)); }
    if a.has_max { set_value(obj, "setAccessibilityMaxValue:", ax_numeric(a.maximum)); }
    if n.help_end > n.end && n.keys_end > n.help_end {
        let help = str(s.bytes[n.end..n.help_end], " · ", s.bytes[n.help_end..n.keys_end]);
        set_value(obj, "setAccessibilityHelp:", ax_string(help));
    } else if n.keys_end > n.end {
        set_value(obj, "setAccessibilityHelp:", ax_string(s.bytes[n.end..n.keys_end]));
    }
}
fn make_ax_item(s: kgpui::Semantics&, n: kgpui::SemanticNode, parent: u64, frame: AXRect, window: u64, reported: i64) -> u64 {
    let obj = get(get(ax_type, "new"), "autorelease");
    if obj == 0 { return 0; }
    set_value(obj, "setAccessibilityElement:", 1);
    set_value(obj, "setAccessibilityParent:", parent);
    set_value(obj, "setAccessibilityWindow:", window);
    set_value(obj, "setAccessibilityTopLevelUIElement:", window);
    set_value(obj, "setAccessibilityRole:", ax_role(n.role));
    if n.role == kgpui::Role.Switch { set_value(obj, "setAccessibilitySubrole:", string("AXSwitch")); }
    if n.role == kgpui::Role.Dialog { set_value(obj, "setAccessibilitySubrole:", string("AXDialog")); }
    set_value(obj, "setAccessibilityIdentifier:", string(str("kgpui-", n.id)));
    if n.role == kgpui::Role.SearchInput { set_value(obj, "setAccessibilitySubrole:", string("AXSearchField")); }
    ax_properties(obj, s, n);
    let label = ax_string(s.bytes[n.name..n.value]);
    set_value(obj, "setAccessibilityLabel:", label);
    set_value(obj, "setAccessibilityEnabled:", if n.enabled && !n.busy { 1 } else { 0 });
    ax_set_rect(system.msg, obj, selector("setAccessibilityFrameInParentSpace:"), frame);
    // Call base setters during publication. The overrides only handle
    // requests arriving later from an accessibility client.
    let focus = selector("setAccessibilityFocused:");
    notify1(ax_base(focus), obj, focus, if n.id == reported { 1 } else { 0 });
    var value = ax_string(s.bytes[n.value..n.end]);
    if !kgpui::editable(n.role) && (n.aria.has_number || n.checked >= 0 || (n.role == kgpui::Role.Tab && n.aria.selected >= 0)) {
        if n.end > n.value { set_value(obj, "setAccessibilityValueDescription:", value); }
        if n.aria.has_number { value = ax_numeric(n.aria.number); }
        else {
            let checked = if n.checked >= 0 { n.checked } else { n.aria.selected };
            value = call(cls("NSNumber"), "numberWithInteger:", checked as u64);
        }
    }
    else if n.role == kgpui::Role.Label && n.value == n.end { value = label; }
    let change = selector("setAccessibilityValue:");
    notify1(ax_base(change), obj, change, value);
    if kgpui::editable(n.role) {
        let a = min(n.anchor, n.cursor);
        let b = max(n.anchor, n.cursor);
        if a < 0 || b > kgpui::utf16_length(s.bytes[n.value..n.end]) { return 0; }
        let range = AXRange { a as u64, (b - a) as u64 };
        let select = selector("setAccessibilitySelectedTextRange:");
        ax_set_range(ax_base(select), obj, select, range);
        set_value(obj, "setAccessibilitySelectedText:", ax_substring(system.msg, value, selector("substringWithRange:"), range));
        set_value(obj, "setAccessibilityNumberOfCharacters:", get(value, "length"));
    }
    obj
}
fn attached(host: AccessibilityHost&) -> bool {
    if host.root == 0 || host.root != ax_root { return false; }
    let current = get(host.view, "accessibilityChildren");
    get(current, "count") == 1 && get(current, "firstObject") == host.root
}
fn clear_accessibility(host: AccessibilityHost&) {
    ax_indices.clear();
    ax_items.clear();
    ax_events.clear();
    ax_bytes.clear();
    host.edits.clear();
    host.bytes.clear();
    ax_generation = 0;
    ax_root = 0;
}
fn install(host: AccessibilityHost&, s: kgpui::Semantics&, viewport: kgpui::Rect, view: u64 = 0) -> bool {
    if host.root != ax_root || s.generation <= 0 || s.nodes.len == 0 || viewport.w <= 0 || viewport.h <= 0 ||
        !is_finite(viewport.w) || !is_finite(viewport.h) || !load_appkit() { return false; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    if flag0(system.msg, cls("NSThread"), selector("isMainThread")) == 0 || !ensure_ax_type() { return false; }
    let content = if view != 0 { view } else { get(sdl::cocoa_window(), "contentView") };
    if content == 0 || (host.root != 0 && (content != host.view || !host.attached())) { return false; }
    let window = get(content, "window");
    let bounds = ax_rect(system.msg, content, selector("bounds"));
    if bounds.w <= 0 || bounds.h <= 0 { return false; }
    let sx = bounds.w / viewport.w;
    let sy = bounds.h / viewport.h;
    var items:   AXItem[>..<] = [];
    var focused: u64          = 0;
    let reported = s.reported_focus();
    for i in s.nodes.len {
        let n = s.nodes[i];
        if n.parent < -1 || n.parent >= i || (i == 0) != (n.parent == -1) || n.name < 0 || n.value < n.name || n.end < n.value || n.help_end < n.end || n.keys_end < n.help_end || n.keys_end > s.bytes.len || !n.aria.valid_aria() || n.checked < -1 || n.checked > 2 { return false; }
        let parent = if i == 0 { content } else { items[n.parent].object };
        let r = if i == 0 { viewport } else { s.nodes[n.parent].bounds };
        let obj = make_ax_item(s, n, parent, ax_frame(n.bounds, r, sx, sy), window, reported);
        if obj == 0 { return false; }
        if i > 0 { set_value(parent, "accessibilityAddChildElement:", obj); }
        if n.id == reported { focused = obj; }
        items.push(AXItem { obj, n });
    }
    let root = items[0].object;
    let children = call(cls("NSArray"), "arrayWithObject:", root);
    if children == 0 { return false; }
    if host.root == 0 {
        host.previous = get(get(content, "accessibilityChildren"), "retain");
        host.view = get(content, "retain");
    }
    // AppKit can enqueue a press while the new frame is being built.
    // Let the caller drain it before replacing the current hierarchy.
    if ax_events.len>0 { return false; }
    let old = host.root;
    host.clear_accessibility();
    host.root = get(root, "retain");
    host.generation = s.generation;
    ax_root = root;
    ax_generation = s.generation;
    ax_items.append(items);
    for i in items.len { let added = ax_indices.insert(items[i].object, i); }
    set_value(content, "setAccessibilityChildren:", children);
    if old != 0 {
        ax_post(ax_notify, old, string("AXUIElementDestroyed"));
        notify0(system.msg, old, selector("release"));
    }
    ax_post(ax_notify, content, string("AXLayoutChanged"));
    if focused != 0 { ax_post(ax_notify, focused, string("AXFocusedUIElementChanged")); }
    true
}
fn close(host: AccessibilityHost&) {
    if host.root == 0 || host.root != ax_root { return; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    let restore = host.attached();
    host.clear_accessibility();
    if restore { set_value(host.view, "setAccessibilityChildren:", host.previous); }
    ax_post(ax_notify, host.root, string("AXUIElementDestroyed"));
    notify0(system.msg, host.root, selector("release"));
    notify0(system.msg, host.previous, selector("release"));
    notify0(system.msg, host.view, selector("release"));
    host.root = 0;
    host.previous = 0;
    host.view = 0;
    host.generation = 0;
}
fn drain(host: AccessibilityHost&, s: kgpui::Semantics&, state: kgpui::State&, actions: i64[>..<]&) -> i64 {
    if host.root == 0 || host.root != ax_root { return 0; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    defer ax_events.clear();
    defer ax_bytes.clear();
    host.edits.clear();
    host.bytes.clear();
    if host.generation != s.generation || !host.attached() { return 0; }
    host.bytes.append(ax_bytes);
    s.dispatch_accessible(state, actions, ax_events, host.edits)
}
fn take_requests(host: AccessibilityHost&, out: kgpui::AccessibleRequest[>..<]&, bytes: u8[>..<]&) {
    out.clear();
    bytes.clear();
    if host.root == 0 || host.root != ax_root || ax_events.len == 0 { return; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    if host.attached() {
        out.append(ax_events);
        bytes.append(ax_bytes);
    }
    ax_events.clear();
    ax_bytes.clear();
}
fn edit_field(host: AccessibilityHost&, s: kgpui::Semantics&, id: i64, e: kgpui::Editor&) -> bool {
    if host.root == 0 || host.root != ax_root || host.generation != s.generation || host.edits.len == 0 { return false; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    host.attached() && s.apply_accessible_edits(id, e, host.edits, host.bytes)
}

fn adjust_number(host: AccessibilityHost&, s: kgpui::Semantics&, id: i64, current: f64) -> f64, bool {
    if host.root == 0 || host.root != ax_root || host.generation != s.generation || host.edits.len == 0 { return current, false; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    if !host.attached() { return current, false; }
    return s.apply_accessible_number(id, current, host.edits);
}

// Exercise the same selectors as an AppKit client in a hidden child.
fn perform_accessible(host: AccessibilityHost&, event: kgpui::AccessibleRequest, text: const u8[:]) -> bool {
    if host.root == 0 || event.target.generation != host.generation { return false; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    if !host.attached() { return false; }
    for item in ax_items {
        if item.node.id != event.target.id { continue; }
        if !kgpui::accepts_accessible(item.node, event.kind) { return false; }
        let before = ax_events.len;
        match event.kind {
            Press => { return flag0(system.msg, item.object, selector("accessibilityPerformPress")) != 0; },
            Increment => { return flag0(system.msg, item.object, selector("accessibilityPerformIncrement")) != 0; },
            Decrement => { return flag0(system.msg, item.object, selector("accessibilityPerformDecrement")) != 0; },
            Number => { set_value(item.object, "setAccessibilityValue:", ax_numeric(event.number)); },
            Focus => { set_value(item.object, "setAccessibilityFocused:", 1); },
            Value => { set_value(item.object, "setAccessibilityValue:", ax_string(text)); },
            Select => {
                let r = event.range;
                if r.anchor < 0 || r.cursor < r.anchor { return false; }
                ax_set_range(system.msg, item.object, selector("setAccessibilitySelectedTextRange:"), AXRange { r.anchor as u64, (r.cursor - r.anchor) as u64 });
            },
        }
        return ax_events.len == before + 1;
    }
    false
}
