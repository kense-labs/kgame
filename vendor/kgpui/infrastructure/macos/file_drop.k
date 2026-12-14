namespace macos;
import ffi;
import math;
import std;

struct FileDropHost { view: u64 }
var drop_type:     u64 = 0;
var drop_view:     u64 = 0;
var drop_sequence: u64 = 0;
var drop_viewport = kgpui::Rect { .. };
var drop_targets: kgpui::Target[>..<] = [];
var drop_drag = kgpui::FileDrag { .. };
var drop_files = kgpui::ClipboardItem { .. };
var drop_queue = kgpui::FileDrops { .. };

fn ensure_drop_type() -> bool {
    if drop_type != 0 { return true; }
    let lib = ffi::dlopen("/usr/lib/libobjc.A.dylib");
    if lib == 0 { return false; }
    defer ffi::dlclose(lib);
    let alloc = ffi::dlsym(lib, "objc_allocateClassPair");
    let register = ffi::dlsym(lib, "objc_registerClassPair");
    let add = ffi::dlsym(lib, "class_addMethod");
    let dispose = ffi::dlsym(lib, "objc_disposeClassPair");
    if alloc == 0 || register == 0 || add == 0 || dispose == 0 { return false; }
    let adopt = ffi::dlsym(lib, "class_addProtocol");
    let proto = ffi::dlsym(lib, "objc_getProtocol");
    if adopt == 0 || proto == 0 { return false; }
    let source = named(proto, "NSDraggingSource");
    if source == 0 { return false; }
    let t = allocate_class(alloc, cls("NSView"), ffi::slice_ptr("KGPUIFileDestinationV1\0"), 0);
    if t == 0 { return false; }
    if adopt_protocol(adopt, t, source) == 0 ||
        add_method(add, t, selector("mouseDown:"), c_fn_ptr(drag_mouse), ffi::slice_ptr("v@:@\0")) == 0 ||
        add_method(add, t, selector("mouseUp:"), c_fn_ptr(drag_mouse), ffi::slice_ptr("v@:@\0")) == 0 ||
        add_method(add, t, selector("acceptsFirstMouse:"), c_fn_ptr(drag_first_mouse), ffi::slice_ptr("B@:@\0")) == 0 ||
        add_method(add, t, selector("draggingSession:sourceOperationMaskForDraggingContext:"), c_fn_ptr(drag_mask), ffi::slice_ptr("Q@:@q\0")) == 0 ||
        add_method(add, t, selector("draggingSession:endedAtPoint:operation:"), c_fn_ptr(drag_end), ffi::slice_ptr("v@:@{CGPoint=dd}Q\0")) == 0 ||
        add_method(add, t, selector("draggingEntered:"), c_fn_ptr(drag_hover), ffi::slice_ptr("Q@:@\0")) == 0 ||
        add_method(add, t, selector("draggingUpdated:"), c_fn_ptr(drag_hover), ffi::slice_ptr("Q@:@\0")) == 0 ||
        add_method(add, t, selector("performDragOperation:"), c_fn_ptr(drag_submit), ffi::slice_ptr("B@:@\0")) == 0 ||
        add_method(add, t, selector("draggingEnded:"), c_fn_ptr(drag_exit), ffi::slice_ptr("v@:@\0")) == 0 ||
        add_method(add, t, selector("draggingExited:"), c_fn_ptr(drag_exit), ffi::slice_ptr("v@:@\0")) == 0 ||
        add_method(add, t, selector("concludeDragOperation:"), c_fn_ptr(drag_exit), ffi::slice_ptr("v@:@\0")) == 0 {
        class_operation(dispose, t);
        return false;
    }
    class_operation(register, t);
    drop_type = t;
    true
}
fn read_drop_files(pb: u64, paths: kgpui::ClipboardItem&) -> bool {
    if pb == 0 { return false; }
    let version = get(pb, "changeCount");
    let items = get(pb, "pasteboardItems");
    let count = get(items, "count");
    if count > kgpui::MAX_CLIPBOARD_ENTRIES { return false; }
    var draft = kgpui::ClipboardItem { .. };
    if has_type(get(pb, "types"), "public.file-url") {
        for i in count {
            let obj = call(items, "objectAtIndex:", i);
            if !decode_path(obj, draft, kgpui::DROP_BYTE_LIMIT / 2) { return false; }
        }
    } else {
        let names = call(pb, "propertyListForType:", string("NSFilenamesPboardType"));
        if flag1(system.msg, names, selector("isKindOfClass:"), cls("NSArray")) == 0 { return false; }
        let n = get(names, "count");
        if n > kgpui::MAX_CLIPBOARD_ENTRIES { return false; }
        for i in n {
            if !append_path(call(names, "objectAtIndex:", i), draft, kgpui::DROP_BYTE_LIMIT / 2) { return false; }
        }
    }
    if draft.entries.len == 0 || version != get(pb, "changeCount") { return false; }
    paths.reset_clipboard();
    paths.entries.append(draft.entries);
    paths.bytes.append(draft.bytes);
    true
}
fn finish_drag() {
    if !drop_drag.active { return; }
    let recorded = drop_queue.record_drop(drop_drag, kgpui::FileDropPhase.Exited, drop_files);
    let exited = drop_drag.exit_files(drop_drag.serial);
    drop_sequence = 0;
    drop_files.reset_clipboard();
}
fn drop_position(view: u64, location: NativePoint) -> kgpui::Point {
    let bounds = ax_rect(system.msg, view, selector("bounds"));
    if bounds.w <= 0 || bounds.h <= 0 { return kgpui::Point { .. }; }
    let p = convert_location(system.msg, view, selector("convertPoint:fromView:"), location, 0);
    let x = drop_viewport.x + ((p.x - bounds.x) * drop_viewport.w / bounds.w) as f32;
    let y = drop_viewport.y + ((bounds.y + bounds.h - p.y) * drop_viewport.h / bounds.h) as f32;
    kgpui::Point { x, y }
}
fn drag_update(view: u64, cmd: u64, sender: u64) -> u64 {
    if view == 0 || view != drop_view || sender == 0 || get(view, "superview") == 0 { return 0; }
    let seq = get(sender, "draggingSequenceNumber");
    let entering = cmd == selector("draggingEntered:");
    let submitting = cmd == selector("performDragOperation:");
    if entering { finish_drag(); }
    else if !drop_drag.active || drop_drag.submitted || seq != drop_sequence { return 0; }
    let mask = get(sender, "draggingSourceOperationMask");
    let local_move = (mask & 16) != 0 && source_move && get(sender, "draggingSource") == view;
    let op: u64 = if local_move { 16 } else if (mask & 1) != 0 { 1 } else if (mask & 4) != 0 { 4 } else { 0 };
    let bounds = ax_rect(system.msg, view, selector("bounds"));
    // Reserve space for both destination Exited and source Ended.
    if op == 0 || bounds.w <= 0 || bounds.h <= 0 || drop_queue.events.len >= kgpui::DROP_EVENT_LIMIT - 2 { finish_drag(); return 0; }
    let location = drag_location(system.msg, sender, selector("draggingLocation"));
    let position = drop_position(view, location);
    let x = position.x;
    let y = position.y;
    let target = if drop_viewport.inside(x, y) { kgpui::drop_target(drop_targets, x, y) } else { 0 };
    if entering {
        if !read_drop_files(get(sender, "draggingPasteboard"), drop_files) || !drop_drag.enter_files(position, target) { return 0; }
        drop_sequence = seq;
        if drop_queue.bytes.len + 2 * drop_files.bytes.len > kgpui::DROP_BYTE_LIMIT ||
            drop_queue.paths.len + 2 * drop_files.entries.len > kgpui::DROP_EVENT_LIMIT ||
            !drop_queue.record_drop(drop_drag, kgpui::FileDropPhase.Entered, drop_files) {
            let cancelled = drop_drag.exit_files(drop_drag.serial);
            drop_files.reset_clipboard();
            drop_sequence = 0;
            return 0;
        }
    } else if submitting {
        var current = kgpui::ClipboardItem { .. };
        if !read_drop_files(get(sender, "draggingPasteboard"), current) || current.bytes != drop_files.bytes ||
            current.entries != drop_files.entries || !drop_drag.submit_files(drop_drag.serial, position, target) ||
            !drop_queue.record_drop(drop_drag, kgpui::FileDropPhase.Submit, drop_files) { finish_drag(); return 0; }
    } else {
        if !drop_drag.track_files(drop_drag.serial, position, target) ||
            !drop_queue.record_drop(drop_drag, kgpui::FileDropPhase.Pending, drop_files) { finish_drag(); return 0; }
    }
    if submitting && op == 16 { drop_queue.events[drop_queue.events.len - 1].result = kgpui::FileDropResult.Move; }
    if submitting && op == 1 { drop_queue.events[drop_queue.events.len - 1].result = kgpui::FileDropResult.Copy; }
    if target > 0 { op } else { 0 }
}
fn install(host: FileDropHost&, viewport: kgpui::Rect, targets: const kgpui::Target[:], view: u64 = 0) -> bool {
    if host.view != drop_view || !is_finite(viewport.x + viewport.w) || !is_finite(viewport.y + viewport.h) ||
        viewport.w <= 0 || viewport.h <= 0 || !load_appkit() { return false; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    if flag0(system.msg, cls("NSThread"), selector("isMainThread")) == 0 || !ensure_drop_type() { return false; }
    let content = if view != 0 { view } else { get(sdl::cocoa_window(), "contentView") };
    if content == 0 || (drop_view != 0 && get(drop_view, "superview") != content) { return false; }
    if drop_view == 0 {
        let destination = get(drop_type, "new");
        if destination == 0 { return false; }
        let bounds = ax_rect(system.msg, content, selector("bounds"));
        ax_set_rect(system.msg, destination, selector("setFrame:"), bounds);
        set_value(destination, "setAutoresizingMask:", 18);
        set_value(destination, "setAccessibilityElement:", 0);
        let types = get(cls("NSMutableArray"), "array");
        set_value(types, "addObject:", string("public.file-url"));
        set_value(types, "addObject:", string("NSFilenamesPboardType"));
        set_value(destination, "registerForDraggedTypes:", types);
        set_value(content, "addSubview:", destination);
        drop_view = destination;
        host.view = destination;
    }
    drop_viewport = viewport;
    drop_targets.clear();
    drop_targets.append(targets);
    true
}
fn drain(host: FileDropHost&, out: kgpui::FileDrops&) -> i64 {
    out.clear_drops();
    if host.view == 0 || host.view != drop_view { return 0; }
    out.events.append(drop_queue.events);
    out.paths.append(drop_queue.paths);
    out.bytes.append(drop_queue.bytes);
    drop_queue.clear_drops();
    out.events.len
}
fn close(host: FileDropHost&) {
    if host.view == 0 || host.view != drop_view { return; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    finish_drag();
    drop_queue.clear_drops();
    drop_targets.clear();
    release_drag_event();
    source_session = 0;
    source_move = false;
    drop_view = 0;
    notify0(system.msg, host.view, selector("unregisterDraggedTypes"));
    notify0(system.msg, host.view, selector("removeFromSuperview"));
    notify0(system.msg, host.view, selector("release"));
    host.view = 0;
}

// AppKit needs the initiating mouse-down event even if the application
// begins the drag several graphics frames later.
var source_event:   u64 = 0;
var source_session: u64 = 0;
var source_serial:  i64 = 0;
var source_move = false;
fn release_drag_event() {
    let event = source_event;
    source_event = 0;
    notify0(system.msg, event, selector("release"));
}
fn drag_items(paths: kgpui::ClipboardItem&, location: NativePoint) -> u64 {
    if !paths.valid_item() || paths.bytes.len > kgpui::DROP_BYTE_LIMIT / 2 { return 0; }
    let list = get(cls("NSMutableArray"), "array");
    let workspace = get(cls("NSWorkspace"), "sharedWorkspace");
    let frame = AXRect { location.x - 16, location.y - 16, 32, 32 };
    for e in paths.entries {
        if e.kind != kgpui::ClipboardKind.Path || paths.bytes[e.start] != '/' { return 0; }
        let path = string(paths.bytes[e.start..e.end]);
        let url = call(cls("NSURL"), "fileURLWithPath:", path);
        let image = call(workspace, "iconForFile:", path);
        if url == 0 || image == 0 { return 0; }
        let item = get(call(get(cls("NSDraggingItem"), "alloc"), "initWithPasteboardWriter:", url), "autorelease");
        if item == 0 { return 0; }
        drag_image(system.msg, item, selector("setDraggingFrame:contents:"), frame, image);
        set_value(list, "addObject:", item);
    }
    list
}
fn start_external_drag(host: FileDropHost&, paths: kgpui::ClipboardItem&, allow_local_move: bool = false) -> bool {
    if host.view == 0 || host.view != drop_view || source_event == 0 || source_session != 0 || source_serial == 0x7fffffffffffffff { return false; }
    let pool = pool_push(system.push);
    defer pool_pop(system.pop, pool);
    let window = get(host.view, "window");
    if window == 0 || get(source_event, "window") != window || (get(cls("NSEvent"), "pressedMouseButtons") & 1) == 0 { return false; }
    let point = drag_location(system.msg, source_event, selector("locationInWindow"));
    let local = convert_location(system.msg, host.view, selector("convertPoint:fromView:"), point, 0);
    let items = drag_items(paths, local);
    if items == 0 { return false; }
    begin_file_session(host.view, items, allow_local_move)
}
fn begin_file_session(view: u64, items: u64, allow_local_move: bool) -> bool {
    if source_session != 0 || source_event == 0 || drop_view == 0 || items == 0 { return false; }
    if drop_queue.events.len >= kgpui::DROP_EVENT_LIMIT - 1 { return false; }
    source_move = allow_local_move;
    let session = drag_begin(system.msg, view, selector("beginDraggingSessionWithItems:event:source:"), items, source_event, drop_view);
    release_drag_event();
    if session == 0 { source_move = false; return false; }
    source_session = session;
    source_serial++;
    true
}
fn end_source(view: u64, session: u64, point: NativePoint, operation: u64) {
    if view != drop_view || session == 0 || session != source_session { return; }
    source_session = 0;
    source_move = false;
    release_drag_event();
    let window = get(view, "window");
    let p = window_location(system.msg, window, selector("convertPointFromScreen:"), point);
    let position = drop_position(view, p);
    let result = if operation == 1 { kgpui::FileDropResult.Copy } else if operation == 16 { kgpui::FileDropResult.Move } else { kgpui::FileDropResult.None };
    drop_queue.events.push(kgpui::FileDropEvent { phase: kgpui::FileDropPhase.Ended, session: source_serial, position: position, result: result, .. });
}
