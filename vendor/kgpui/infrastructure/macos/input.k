namespace macos_ime;
import std;
import gfx;
import math;
import ffi;

root struct Input {
    injected:     u8[>..<],
    frame_id:     u64,
    window:       u64, check: u64, remove: u64, dimensions: u64, area: u64,
    synchronized: bool, events: gfx::Event[>..<], marks: desktop::Mark[>..<], bytes: u8[>..<],
}
var active_window: u32                 = 0;
var pending:       desktop::Mark[>..<] = [];
var payload:       u8[>..<]            = [];
var anchors:       i32[>..<]           = [];
var overflow = false;

fn symbol(name: const u8[:]) -> u64 {
    sdl::symbol(name)
}
fn reset_pending() {
    pending.clear();
    payload.clear();
    anchors.clear();
    overflow = false;
}
fn anchor(kind: i32) -> bool {
    kind == gfx::EVENT_TEXT || kind == gfx::EVENT_KEY || kind == gfx::EVENT_MOUSE_BUTTON
}
// SDL3 event.type at 0, windowID at 16. The text pointer at 24 is
// temporary. Copy preedit data before returning control to SDL.
fn observe(event: u64) {
    if overflow || active_window == 0 || event == 0 { return; }
    let kind = ffi::load_u32(event);
    if kind != 0x300 && kind != 0x301 && kind != 0x302 && kind != 0x303 && kind != 0x401 && kind != 0x402 { return; }
    let id = ffi::load_u32(event + 16);
    if id != 0 && id != active_window { return; }
    if anchors.len >= 65536 || pending.len >= 4096 { overflow = true; return; }
    if kind == 0x300 || kind == 0x301 { anchors.push(gfx::EVENT_KEY); return; }
    if kind == 0x401 || kind == 0x402 { anchors.push(gfx::EVENT_MOUSE_BUTTON); return; }
    let address = ffi::load_u64(event + 24);
    if address == 0 { return; }
    let text = ffi::cstr(address);
    if kind == 0x303 {
        for b in text {
            if (b & 192) != 128 {
                if anchors.len >= 65536 { overflow = true; return; }
                anchors.push(gfx::EVENT_TEXT);
            }
        }
        return;
    }
    if payload.len + text.len > 1048576 { overflow = true; return; }
    let start = payload.len;
    payload.append(text);
    pending.push(desktop::Mark { anchors.len, start, payload.len, ffi::load_i32(event + 32), ffi::load_i32(event + 36) });
}
fn open(input: Input&, host: desktop::Host&) -> bool {
    host.opened && input.open_window_input()
}
fn open_window_input(input: Input&) -> bool {
    if input.window != 0 || active_window != 0 { return false; }
    let check = symbol("SDL_IsMainThread");
    let add = symbol("SDL_AddEventWatch");
    let id = symbol("SDL_GetWindowID");
    input.remove = symbol("SDL_RemoveEventWatch");
    input.dimensions = symbol("SDL_GetWindowSize");
    input.area = symbol("SDL_SetTextInputArea");
    if check == 0 || add == 0 || id == 0 || input.remove == 0 ||
        input.dimensions == 0 || input.area == 0 { return false; }
    let window = sdl::single_window();
    if window == 0 { return false; }
    let owner = window_id(id, window);
    if owner == 0 || watch(add, c_fn_ptr(text_watch), check) == 0 { return false; }
    reset_pending();
    input.check = check;
    input.window = window;
    active_window = owner;
    gfx::text_input(true);
    true
}
fn close(input: Input&) {
    if input.window == 0 { return; }
    unwatch(input.remove, c_fn_ptr(text_watch), input.check);
    active_window = 0;
    input.window = 0;
    input.injected.clear();
    input.frame_id = 0;
    reset_pending();
    input.events.clear();
    input.marks.clear();
    input.bytes.clear();
    gfx::text_input(false);
}
fn candidate_area(input: Input&, host: desktop::Host&, caret: kgpui::Rect) -> bool {
    host.active && input.position_area(host.viewport, caret)
}
fn position_area(input: Input&, viewport: kgpui::Rect, caret: kgpui::Rect) -> bool {
    if input.window == 0 || viewport.w <= 0 || viewport.h <= 0 { return false; }
    let rect = ffi::alloc(16);
    if rect == 0 { return false; }
    defer ffi::free(rect);
    if window_size(input.dimensions, input.window, rect, rect + 4) == 0 { return false; }
    let x = ffi::load_i32(rect) / viewport.w;
    let y = ffi::load_i32(rect + 4) / viewport.h;
    if x <= 0 || y <= 0 || caret.w < 0 || caret.h <= 0 { return false; }
    let values = [caret.x * x, caret.y * y, caret.w * x, caret.h * y];
    for i in values.len {
        let v = values[i];
        if !is_finite(v) || v < -2147483648 || v >= 2147483648 { return false; }
        // Retina caret origins and widths can be half points. SDL accepts
        // integer window coordinates, even with checked numeric conversions.
        let point=floor(v) as i32;
        ffi::store_i32(rect + (i * 4) as u64, if i < 2 { point } else { max(1, point) });
    }
    set_area(input.area, input.window, rect, 0) != 0
}

// SDL delivers preedits between events visible to gfx. Check the observed
// boundaries before routing. A dropped anchor must never retarget a mark.
fn collect(input: Input&, events: const gfx::Event[:]) -> bool {
    defer reset_pending();
    input.injected.clear();
    input.events.clear();
    input.bytes.clear();
    input.marks.clear();
    var at = 0;
    if pending.len != 0 {
        for e in events {
            if e.kind == gfx::EVENT_FOCUS_LOST { overflow = true; break; }
            if !anchor(e.kind) { continue; }
            if at >= anchors.len || anchors[at] != e.kind { overflow = true; break; }
            at++;
        }
        if at != anchors.len { overflow = true; }
    }
    if overflow || pending.len == 0 {
        input.events.append(events);
        return !overflow;
    }
    input.bytes.append(payload);
    input.marks.append(pending);
    at = 0;
    var next = 0;
    for i in 0..events.len + 1 {
        while next < pending.len && pending[next].before == at {
            input.events.push(gfx::Event { kind: desktop::PREEDIT, codepoint: next as u32, .. });
            next++;
        }
        if i == events.len { break; }
        if anchor(events[i].kind) { at++; }
        input.events.push(events[i]);
    }
    true
}
fn begin_frame(input: Input&, host: desktop::Host&, tree: kgpui::Tree&, bindings: const kgpui::Binding[:]) -> bool {
    if input.window == 0 || !host.opened || host.active || tree.nodes.len == 0 || !gfx::frame() { return false; }
    input.synchronized = input.collect(gfx::events());
    if !host.route_frame(tree, bindings, input.events) { return false; }
    input.frame_id = host.frame_id;
    true
}
fn edit_frame(input: Input&, host: desktop::Host&, target: i64, editor: kgpui::Editor&, single_line: bool = false) -> bool {
    if input.window == 0 || !host.active || input.frame_id != host.frame_id || target <= 0 { return false; }
    var changed = false;
    if !input.synchronized && editor.composing { editor.cancel_composition(); changed = true; }
    var i = 0;
    while i < host.routes.len {
        if host.routes[i].blur == target {
            changed = changed || editor.composing;
            editor.cancel_composition();
            host.routes[i].blur = 0;
        }
        if host.routes[i].target != target || i >= input.events.len { i++; continue; }
        let e = input.events[i];
        if e.kind == desktop::PREEDIT {
            host.routes[i].target = 0;
            let mark = input.marks[e.codepoint];
            let updated = desktop::apply_mark(editor, mark, input.bytes);
            changed = changed || updated;
            i++;
        } else {
            let first = i;
            while i < input.events.len && host.routes[i].target == target && input.events[i].kind != desktop::PREEDIT {
                host.routes[i].target = 0;
                i++;
            }
            let edited = desktop::edit_batch(editor, input.events[first..i], single_line);
            changed = changed || edited;
        }
    }
    if editor.composing && host.state.focus != target { editor.cancel_composition(); changed = true; }
    host.dirty = host.dirty || changed;
    changed
}

// Used by the hidden-window test hook. SDL copies the event structure,
// while the text buffer must live until the next poll completes.
fn queue_mark(input: Input&, text: const u8[:], start: i32, length: i32) -> bool {
    if input.window == 0 || input.injected.len != 0 { return false; }
    let push = symbol("SDL_PushEvent");
    if push == 0 { return false; }
    let p = ffi::alloc(128);
    if p == 0 { return false; }
    defer ffi::free(p);
    for i in 16 { ffi::store_u64(p + (i * 8) as u64, 0); }
    input.injected.append(text);
    input.injected.push(0);
    ffi::store_u32(p, 0x302);
    ffi::store_u32(p + 16, active_window);
    ffi::store_u64(p + 24, ffi::slice_ptr(input.injected));
    ffi::store_i32(p + 32, start);
    ffi::store_i32(p + 36, length);
    if push_event(push, p) == 0 { input.injected.clear(); return false; }
    true
}
