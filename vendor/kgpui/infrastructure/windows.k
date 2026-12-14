namespace windows;
import gfx;
import ui;
import net;
import os;
import std;
import binary;

let CHILD = "--kgpui-window-v8";
let DEFER_FRAME: u8 = 33;
let BEGIN:       u8 = 1;
let DRAW:        u8 = 2;
let REPLAY:      u8 = 3;
let CLICK:       u8 = 4;
let KEY:         u8 = 5;
let READBACK:    u8 = 6;
let TITLE:       u8 = 7;
let INPUT:       u8 = 8;
let QUIT:        u8 = 9;
let UPLOAD:      u8 = 10;
let UNLOAD:      u8 = 11;

let TYPE_TEXT:  u8 = 12;
let CURSOR:     u8 = 13;
let VISIBLE:    u8 = 14;
let CLIP_READ:  u8 = 15;
let CLIP_WRITE: u8 = 16;
let SHORTCUT:   u8 = 17;

// One process owns each graphics context. A dedicated loopback connection
// carries length-prefixed frames. Only the child receives the launch nonce.
fn send_packet(fd: i64, body: const u8[:]) -> bool {
    if fd <= 0 || body.len == 0 || body.len > MAX_PACKET { return false; }
    var packet: u8[>..] = [];
    put(packet, body.len);
    packet.append(body);
    net::write_all(fd, packet)
}
fn read_to(fd: i64, data: u8[>..]&, size: i64) -> bool {
    let start = clock_ns();
    while data.len < size {
        if clock_ns() - start > 5000000000 || net::read(fd, data, size - data.len) <= 0 { return false; }
    }
    true
}
fn receive(fd: i64, data: u8[>..]&) -> bool {
    var header: u8[>..] = [];
    if fd <= 0 || data.len != 0 || !read_to(fd, header, 4) { return false; }
    let n: i64 = binary::u32le(header, 0);
    n > 0 && n <= MAX_PACKET && read_to(fd, data, n)
}
fn reap(process: i64) {
    if process <= 0 { return; }
    let start = clock_ns();
    while clock_ns() - start < 2000000000 {
        let status = proc_poll(process, 10);
        if status < 0 { return; }
        if (status & 4) != 0 {
            let code = proc_wait(process);
            proc_close(process);
            return;
        }
        sleep_ms(1);
    }
    let stopped = proc_kill(process, 9);
    let code = proc_wait(process);
    proc_close(process);
}

root struct Surface {
    frame_events:  kgpui::FrameEvent[>..<],
    geometry:      kgpui::WindowGeometry, geometry_changed: bool, display_changed: bool,
    visibility:    kgpui::WindowVisibility, resumed: bool,
    accepts_files: bool, drop_events: kgpui::FileDropEvent[>..<], drop_paths: kgpui::DroppedPath[>..<], drop_bytes: u8[>..<],
    ax_version:    i64, ax_generation: i64,
    ax_events:     kgpui::AccessibleRequest[>..<], ax_edits: kgpui::AccessibleRequest[>..<], ax_bytes: u8[>..<],
    marks:         desktop::Mark[>..<], mark_bytes: u8[>..<],
    menu_route:    kgpui::MenuRoute, menu_map: i64[>..<], menu_events: desktop::CommandAt[>..<], menu_opened: bool, menu_version: i64,
    next_route:    i64,
    cursor:        desktop::CursorState,
    process:       i64, fd: i64, owner: kgpui::Entity<kgpui::Window>,
    viewport:      kgpui::Rect, pointer: desktop::Pointer, focused: bool, drawing: bool,
    hidden:        bool, cached: bool, scale: f32,
    actions:       i64[>..<], events: gfx::Event[>..<], routes: desktop::EditRoute[>..<],
}
fn open<G>(s: Surface&, app: kgpui::App<G>&, root: i64, title: const u8[:], width: i64, height: i64, hidden: bool = false, headless: bool = false) -> bool {
    if s.process != 0 || app.stopped || root <= 0 || title.len > 4096 || !kgpui::valid_utf8(title) ||
        width < 1 || height < 1 || width > 16384 || height > 16384 { return false; }
    if is_child() { return false; }
    let listener = net::listen_tcp("127.0.0.1", 0);
    if listener <= 0 { return false; }
    defer net::close(listener);
    let port = net::local_port(listener);
    var nonce = [0 as u8; 32];
    if port <= 0 || !random_bytes(nonce) { return false; }
    var config: u8[>..] = [];
    put(config, port);
    config.append(nonce);
    put(config, width);
    put(config, height);
    config.push(if headless { 2 } else if hidden { 1 } else { 0 });
    config.append(title);
    var executable: u8[>..] = [];
    arg(0, executable);
    let cmd = str(executable, "\0", CHILD, "\0");
    let process = proc_spawn_ex(cmd, "", "", true, config, false, false);
    if process <= 0 { return false; }
    let fd = net::accept(listener, 5000);
    var hello: u8[>..] = [];
    if fd <= 0 || !net::set_timeout(fd, 5000, 5000) || !read_to(fd, hello, 32) || hello != nonce {
        if fd > 0 { net::close(fd); }
        reap(process);
        return false;
    }
    s.cursor = desktop::CursorState { .. };
    s.process = process;
    s.fd = fd;
    s.owner = app.open_window(root);
    s.hidden = hidden || headless;
    s.geometry = kgpui::WindowGeometry { .. };
    s.geometry_changed = false;
    s.display_changed = false;
    s.visibility = kgpui::WindowVisibility { .. };
    s.resumed = false;
    s.focused = false;
    s.cached = false;
    s.drawing = false;
    s.viewport = kgpui::Rect { .. };
    s.pointer = desktop::Pointer { -1, -1 };
    true
}
fn close<G>(s: Surface&, app: kgpui::App<G>&) {
    if s.process <= 0 { return; }
    let retired = app.close_window(s.owner);
    s.frame_events.clear();
    net::close(s.fd);
    s.fd = 0;
    reap(s.process);
    s.process = 0;
    s.geometry = kgpui::WindowGeometry { .. };
    s.geometry_changed = false;
    s.display_changed = false;
    s.visibility = kgpui::WindowVisibility { .. };
    s.resumed = false;
    s.drawing = false;
    s.cached = false;
    s.discard_requests();
    s.accepts_files = false;
    s.discard_files();
    s.ax_version = 0;
    s.ax_generation = 0;
    s.events.clear();
    s.marks.clear();
    s.mark_bytes.clear();
    s.actions.clear();
    s.routes.clear();
    s.menu_route = kgpui::MenuRoute { .. };
    s.menu_map.clear();
    s.menu_events.clear();
    s.menu_version = 0;
    s.menu_opened = false;
}

fn write_event(data: u8[>..]&, e: gfx::Event) {
    binary::write_i32le(data, e.kind);
    binary::write_i32le(data, e.scancode);
    binary::write_i32le(data, e.keycode);
    binary::write_i32le(data, e.mods);
    binary::write_i32le(data, e.button);
    binary::write_i32le(data, e.clicks);
    binary::write_u32le(data, e.codepoint);
    binary::write_f32le(data, e.x);
    binary::write_f32le(data, e.y);
    data.push(if e.down { 1 } else { 0 });
    data.push(if e.repeat { 1 } else { 0 });
}
fn read_event(c: Cursor&) -> gfx::Event {
    var e = gfx::Event { .. };
    e.kind = c.number() as! i32;
    e.scancode = c.number() as! i32;
    e.keycode = c.number() as! i32;
    e.mods = c.number() as! i32;
    e.button = c.number() as! i32;
    e.clicks = c.number() as! i32;
    e.codepoint = c.number() as u32;
    e.x = c.scalar();
    e.y = c.scalar();
    e.down = c.byte() != 0;
    e.repeat = c.byte() != 0;
    e
}
fn collect_frame(s: Surface&) -> bool {
    let request = [BEGIN];
    var reply: u8[>..] = [];
    if !send_packet(s.fd, request) || !receive(s.fd, reply) { return false; }
    s.decode_frame(reply)
}
fn decode_frame(s: Surface&, reply: const u8[:]) -> bool {
    s.discard_files();
    var c = Cursor { bytes: reply, .. };
    s.viewport.w = c.scalar();
    s.viewport.h = c.scalar();
    s.scale = c.scalar();
    // Bit 7 marks visibility and bit 5 introduces the geometry record.
    let encoded = c.byte();
    let flags = encoded & 0xdf;
    if flags > 1 && (flags < 128 || flags > 143) { return false; }
    s.visibility = kgpui::WindowVisibility { flags >= 128, (flags & 2) != 0, (flags & 4) != 0 };
    s.resumed = (flags & 8) != 0;
    if s.resumed && s.visibility.suspended() { return false; }
    s.focused = (flags & 1) != 0 && !s.visibility.suspended();
    var geometry = kgpui::WindowGeometry { .. };
    if (encoded & 32) != 0 { geometry = c.read_geometry(); }
    let event_count = c.number();
    s.menu_version = c.long();
    let opened = c.byte();
    let menus = c.number();
    if c.failed || event_count > 65536 || menus > MAX_MENU_EVENTS || opened > 1 || s.menu_version < 0 ||
        reply.len - c.pos < 38 * event_count + 8 * menus { return false; }
    s.menu_opened = opened != 0;
    s.events.clear();
    for i in event_count { s.events.push(c.read_event()); }
    s.menu_events.clear();
    var previous = 0;
    for i in menus {
        let before = c.number();
        let slot = c.number();
        if before < previous || before > event_count || slot < 1 || slot > kgpui::MENU_LIMIT { return false; }
        previous = before;
        s.menu_events.push(desktop::CommandAt { before, slot });
    }
    if !s.read_marks(c) || !s.read_drops(c) || !s.read_accessibility(c) { s.discard_files(); return false; }
    s.display_changed = s.geometry.display != geometry.display;
    s.geometry_changed = s.geometry != geometry;
    s.geometry = geometry;
    true
}
fn prepare_input<G>(s: Surface&, app: kgpui::App<G>&, tree: kgpui::Tree&) -> bool, bool {
    if s.process <= 0 || s.drawing || tree.nodes.len == 0 { return false, false; }
    if !kgpui::valid(app.entries, s.owner) { s.close(app); return false, false; }
    if !app.surface_matches(s.owner, tree) { return false, false; }
    let old = s.viewport;
    let old_scale = s.scale;
    let focused = s.focused;
    if !s.collect_frame() { s.close(app); return false, false; }
    let resized = old.w != s.viewport.w || old.h != s.viewport.h;
    if s.resumed || s.geometry_changed || old_scale != s.scale { let repaint = app.request_frame(s.owner); }
    if !app.prepare_surface(s.owner, tree, s.viewport, resized, s.focused && !focused, s.visibility) {
        s.close(app);
        return false, false;
    }
    s.frame_events.clear();
    let delivered = app.run_frame_callbacks(s.owner, clock_ns() / 1000000) { current, event =>
        if kgpui::apply_frame_focus(tree, current.entries[s.owner.slot].value.input, event.effect) {
            let redraw = current.request_frame(s.owner);
        }
        s.frame_events.push(event);
    };
    s.focused = s.focused && app.drawable_window(s.owner);
    s.next_route = 0;
    s.resolve_menus(app);
    if !s.focused || !kgpui::same_window(s.owner, app.active) { s.discard_requests(); }
    return true, resized;
}
fn finish_input<G>(s: Surface&, app: kgpui::App<G>&, tree: kgpui::Tree&, resized: bool, changed: bool) -> bool {
    s.menu_events.clear();
    let shape = s.cursor.cursor_frame(tree, s.pointer, s.events, s.routes, s.focused);
    let applied = s.update_cursor(shape);
    if resized || changed || s.drop_events.len != 0 || s.ax_events.len != 0 || s.menu_opened || !s.cached { let redraw = app.request_frame(s.owner); }
    s.drawing = true;
    true
}
fn begin_frame<G>(s: Surface&, app: kgpui::App<G>&, tree: kgpui::Tree&, bindings: const kgpui::Binding[:]) -> bool {
    let ready, resized = s.prepare_input(app, tree);
    if !ready { return false; }
    let changed = desktop::route_with_edits(tree, app.entries[s.owner.slot].value.input, s.pointer, s.actions, bindings, s.events, s.focused, s.routes, s.menu_events);
    s.finish_input(app, tree, resized, changed)
}
fn begin_element_frame<G, F>(s: Surface&, app: kgpui::App<G>&, tree: kgpui::Tree&, bindings: const kgpui::Binding[:] = []) -> bool {
    let ready, resized = s.prepare_input(app, tree);
    if !ready { return false; }
    let changed = desktop::route_listeners(tree, app.entries[s.owner.slot].value.input, s.pointer, s.actions, bindings, s.events, s.focused, s.routes, s.menu_events) { signal =>
        tree.dispatch_listeners(signal, s.actions) { listener, event => F(listener, event) }
    };
    if !kgpui::valid(app.entries, s.owner) { s.close(app); return false; }
    s.finish_input(app, tree, resized, changed)
}
fn begin_mapped_frame<G, F>(s: Surface&, app: kgpui::App<G>&, tree: kgpui::Tree&, router: kgpui::KeyRouter&, map: kgpui::Keymap&, contexts: kgpui::KeyContexts&, replay: kgpui::Key[>..<]&, now_ms: i64, wake_action: i64, bindings: const kgpui::Binding[:] = []) -> bool {
    if now_ms < 0 || wake_action <= 0 { return false; }
    let ready, resized = s.prepare_input(app, tree);
    if !ready { return false; }
    var state = app.entries[s.owner.slot].value.input;
    let changed = desktop::keymap_listeners(app, s.owner, router, map, contexts, tree, state, s.pointer, s.actions, s.events, s.focused, s.routes, replay, now_ms, wake_action, bindings, s.menu_events) { signal =>
        tree.dispatch_listeners(signal, s.actions) { listener, event => F(listener, event) }
    };
    if !kgpui::valid(app.entries, s.owner) { s.close(app); return false; }
    app.entries[s.owner.slot].value.input = state;
    s.finish_input(app, tree, resized, changed)
}
fn acknowledge(s: Surface&, data: const u8[:]) -> bool {
    var reply: u8[>..] = [];
    send_packet(s.fd, data) && receive(s.fd, reply) && reply.len == 1 && reply[0] == 1
}
fn finish_frame<G>(s: Surface&, app: kgpui::App<G>&, scene: kgpui::Scene&, redraw: bool = true) -> bool {
    if !s.drawing { return false; }
    if !kgpui::valid(app.entries, s.owner) { s.close(app); return false; }
    var data: u8[>..] = [];
    if !redraw && !app.drawable_window(s.owner) {
        if !s.acknowledge([DEFER_FRAME]) { s.close(app); return false; }
        s.drawing = false;
        return true;
    }
    if redraw || !s.cached {
        data.push(DRAW);
        if !encode_scene(scene, data) { return false; }
    } else { data.push(REPLAY); }
    if !s.acknowledge(data) { s.close(app); return false; }
    s.drawing = false;
    s.cached = true;
    true
}

fn read_pixels(s: Surface&, pixels: u8[>..]&) -> bool {
    let command = [READBACK];
    if !s.cached || s.drawing || pixels.len != 0 { return false; }
    send_packet(s.fd, command) && receive(s.fd, pixels) && pixels.len == (s.viewport.w as i64) * (s.viewport.h as i64) * 4
}
fn update_cursor(s: Surface&, shape: i64) -> bool {
    if s.process == 0 || shape < 0 || shape > 255 { return false; }
    let hidden = s.cursor.policy.hidden;
    if s.cursor.applied == shape && s.cursor.hidden == hidden { return true; }
    let command = [CURSOR, shape as u8, if hidden { 1 } else { 0 }];
    if !s.acknowledge(command) { s.cursor.applied = -1; return false; }
    s.cursor.applied = shape;
    s.cursor.hidden = hidden;
    true
}
fn hide_cursor_until_mouse_moves(s: Surface&) -> bool {
    if s.process == 0 || !s.focused { return false; }
    s.cursor.policy.hidden = true;
    s.update_cursor(max(0, s.cursor.applied))
}
fn is_cursor_visible(s: Surface&) -> bool {
    let command = [VISIBLE];
    s.process > 0 && s.acknowledge(command)
}
fn set_title(s: Surface&, title: const u8[:]) -> bool {
    if title.len > 4096 || !kgpui::valid_utf8(title) { return false; }
    var command: u8[>..] = [];
    command.push(TITLE);
    command.append(title);
    s.acknowledge(command)
}
fn text_input(s: Surface&, enabled: bool) -> bool {
    let command = [INPUT, if enabled { 1 } else { 0 }];
    s.acknowledge(command)
}
fn inject_click(s: Surface&, x: f32, y: f32) -> bool {
    if !s.hidden { return false; }
    var command: u8[>..] = [];
    command.push(CLICK);
    binary::write_f32le(command, x);
    binary::write_f32le(command, y);
    s.acknowledge(command)
}
fn inject_text(s: Surface&, text: const u8[:]) -> bool {
    if !s.hidden || text.len > 65536 || !kgpui::valid_utf8(text) { return false; }
    var command: u8[>..] = [];
    command.push(TYPE_TEXT);
    command.append(text);
    s.acknowledge(command)
}
// gfx inject_key cannot attach modifiers. Preserve ordering with queued
// mouse and text events by pumping before adding the shortcut.
fn inject_shortcut(s: Surface&, key: const u8[:], mods: i32) -> bool {
    if !s.hidden || s.process <= 0 || key.len == 0 || key.len > 128 || gfx::scancode(key) <= 0 { return false; }
    var command: u8[>..] = [];
    command.push(SHORTCUT);
    binary::write_i32le(command, mods);
    command.append(key);
    s.acknowledge(command)
}
fn read_clipboard(fd: i64, text: u8[>..]&) -> bool {
    var reply: u8[>..] = [];
    if !send_packet(fd, [CLIP_READ]) || !receive(fd, reply) || reply[0] != 1 || reply.len <= 1 ||
        reply.len > desktop::CLIPBOARD_LIMIT + 1 || !kgpui::clipboard_text_valid(reply[1..]) { return false; }
    text.clear();
    text.append(reply[1..]);
    true
}
fn write_clipboard(fd: i64, text: const u8[:]) -> bool {
    if text.len > desktop::CLIPBOARD_LIMIT || !kgpui::clipboard_text_valid(text) { return false; }
    var command: u8[>..] = [];
    command.push(CLIP_WRITE);
    command.append(text);
    var reply: u8[>..] = [];
    send_packet(fd, command) && receive(fd, reply) && reply.len == 1 && reply[0] == 1
}
fn clipboard_text(s: Surface&, out: u8[>..]&) -> bool {
    s.process > 0 && read_clipboard(s.fd, out)
}
fn set_clipboard_text(s: Surface&, text: const u8[:]) -> bool {
    s.process > 0 && write_clipboard(s.fd, text)
}
fn edit_events(fd: i64, editor: kgpui::Editor&, events: const gfx::Event[:], single_line: bool) -> bool {
    desktop::edit_with_clipboard(editor, events, single_line) { write, bytes =>
        if write { write_clipboard(fd, bytes) } else { read_clipboard(fd, bytes) }
    }
}
// Visit focus runs in event order when fields share the clipboard.
fn next_edit_target(s: Surface&) -> i64 {
    if !s.drawing { return 0; }
    while s.next_route < s.routes.len {
        let r = s.routes[s.next_route];
        if r.blur > 0 { return r.blur; }
        if r.target > 0 { return r.target; }
        s.next_route++;
    }
    0
}
fn skip_edit_target(s: Surface&) -> bool {
    let target = s.next_edit_target();
    if target == 0 { return false; }
    s.routes[s.next_route].blur = 0;
    s.routes[s.next_route].target = 0;
    s.next_route++;
    true
}
// Each event belongs to the editor focused when it arrived. Consume its
// route once, even when the editor declines the edit.
fn edit_frame<G>(s: Surface&, app: kgpui::App<G>&, target: i64, editor: kgpui::Editor&, single_line: bool = false, ordered: bool = false) -> bool {
    if ordered && s.next_edit_target() != target { return false; }
    if !s.drawing || target <= 0 || !kgpui::valid(app.entries, s.owner) { return false; }
    var changed = false;
    var at = if ordered { s.next_route } else { 0 };
    while at < s.routes.len {
        if s.routes[at].blur == target {
            changed = changed || editor.composing;
            editor.cancel_composition();
            s.routes[at].blur = 0;
            if ordered { break; }
        }
        if s.routes[at].target != target { at++; continue; }
        if s.events[at].kind == desktop::PREEDIT {
            let m = s.marks[s.events[at].codepoint];
            let updated = desktop::apply_mark(editor, m, s.mark_bytes);
            changed = changed || updated;
            s.routes[at].target = 0;
            at++;
            if ordered { break; }
            continue;
        }
        let first = at;
        while at < s.routes.len && s.routes[at].target == target && s.events[at].kind != desktop::PREEDIT {
            s.routes[at].target = 0;
            at++;
        }
        let edited = edit_events(s.fd, editor, s.events[first..at], single_line);
        changed = changed || edited;
        if ordered { break; }
    }
    if !ordered && editor.composing && (!s.focused || app.entries[s.owner.slot].value.input.focus != target) {
        editor.cancel_composition();
        changed = true;
    }
    if changed { let repaint = app.request_frame(s.owner); }
    changed
}
fn inject_key(s: Surface&, key: const u8[:]) -> bool {
    if !s.hidden || key.len > 128 { return false; }
    var command: u8[>..] = [];
    command.push(KEY);
    command.append(key);
    s.acknowledge(command)
}
fn request_close(s: Surface&) -> bool {
    let command = [QUIT];
    s.acknowledge(command)
}

fn upload_asset(s: Surface&, asset: kgpui::Asset, rgba: const u8[:]) -> bool {
    if asset.key <= 0 || asset.version < 0 || asset.width < 1 || asset.height < 1 || rgba.len > MAX_PACKET - 32 ||
        asset.width > rgba.len / 4 / asset.height || asset.width * asset.height * 4 != rgba.len { return false; }
    var command: u8[>..] = [];
    command.push(UPLOAD);
    binary::write_i64le(command, asset.key);
    binary::write_i64le(command, asset.version);
    put(command, asset.width);
    put(command, asset.height);
    command.append(rgba);
    s.acknowledge(command)
}
fn unload_asset(s: Surface&, key: i64) -> bool {
    var command: u8[>..] = [];
    command.push(UNLOAD);
    binary::write_i64le(command, key);
    s.acknowledge(command)
}
fn report(fd: i64, batch: InputBatch&, generation: i64, opened: bool, menus: const desktop::CommandAt[:]) -> bool {
    if menus.len > MAX_MENU_EVENTS { return false; }
    var reply: u8[>..] = [];
    let size = gfx::screen_size();
    binary::write_f32le(reply, size.x);
    binary::write_f32le(reply, size.y);
    binary::write_f32le(reply, gfx::display_scale());
    var flags: u8 = if gfx::focused() { 1 } else { 0 };
    if batch.visibility.known {
        flags = flags | 128;
        if batch.visibility.minimized { flags = flags | 2; }
        if batch.visibility.occluded { flags = flags | 4; }
        if batch.resume_pending && !batch.visibility.suspended() { flags = flags | 8; }
    }
    let geometry = batch.geometry.valid_geometry();
    reply.push(if geometry { flags | 32 } else { flags });
    if geometry { write_geometry(batch.geometry, reply); }
    put(reply, batch.events.len);
    binary::write_i64le(reply, generation);
    reply.push(if opened { 1 } else { 0 });
    put(reply, menus.len);
    for e in batch.events { write_event(reply, e); }
    for command in menus { put(reply, command.before); put(reply, command.id); }
    batch.write_marks(reply);
    if batch.accepts_files { reply.append(batch.file_packet); }
    batch.write_accessibility(reply) && send_packet(fd, reply)
}
fn display(ctx: ui::Context, images: desktop::Images&, scene: kgpui::Scene&, fonts: desktop::Fonts) {
    let size = gfx::screen_size();
    if size.x <= 0 || size.y <= 0 { return; }
    ui::input_from_gfx(ctx);
    desktop::present(ctx, scene, kgpui::Rect { 0, 0, size.x, size.y }, images, gfx::time(), fonts);
}
fn run_child<F>(fonts: desktop::Fonts) {
    var config: u8[>..] = [];
    read_stdin(config);
    if config.len < 45 || config.len > 4141 { return; }
    let port = binary::u32le(config, 0);
    if port < 1 || port > 65535 { return; }
    let width = binary::u32le(config, 36);
    let height = binary::u32le(config, 40);
    let hidden = config[44] != 0;
    if width < 1 || width > 16384 || height < 1 || height > 16384 { return; }
    let fd = net::connect_tcp("127.0.0.1", port as i32, 5000);
    if fd <= 0 { return; }
    defer net::close(fd);
    let flags = if hidden { gfx::WINDOW_HIDDEN | gfx::WINDOW_RESIZABLE } else { gfx::WINDOW_RESIZABLE };
    let opened = if config[44] == 2 { gfx::open_headless(width, height) } else { gfx::open(config[45..], width, height, flags) };
    if !opened { return; }
    defer gfx::close();
    var batch = InputBatch { offscreen: hidden, .. };
    var native_input = false;
    var bar = kgpui::MenuBar { .. };
    var menu_events: i64[>..<] = [];
    var generation = 0;
    var has_menu = false;
    var will_open = false;
    var commands: desktop::CommandAt[>..<] = [];
    defer { if batch.accepts_files { let removed = F(REMOVE_FILES, bar, 0, menu_events, batch); } }
    defer { if batch.accessible { let removed = F(REMOVE_AX, bar, 0, menu_events, batch); } }
    defer { if has_menu { let removed = F(REMOVE_MENU, bar, -1, menu_events, batch); } }
    defer { if native_input { let stopped = F(INPUT, bar, 0, menu_events, batch); } }
    let ctx = ui::create(14);
    if ctx.id == 0 { return; }
    defer ui::destroy(ctx);
    var images = desktop::Images { .. };
    defer images.evict(true);
    var scene = kgpui::Scene { .. };
    var pending = false;
    var cached = false;
    if !net::set_timeout(fd, 5000, 5000) || !net::write_all(fd, config[4..36]) { return; }
    loop {
        // While covered, wake immediately for parent commands but poll
        // the OS less often when no commands arrive.
        let ready = net::poll_read(fd, if batch.visibility.suspended() { 100 } else { 16 });
        if ready < 0 { return; }
        var packet: u8[>..] = [];
        if ready != 0 && !receive(fd, packet) { return; }
        let kind = if ready == 0 { 0 as u8 } else { packet[0] };
        if kind == BEGIN && pending { return; }
        if ready == 0 || kind == BEGIN || kind == PERFORM_MENU {
            if !gfx::frame() || !F(POLL_INPUT, bar, 0, menu_events, batch) { return; }
            var performed = false;
            if kind == PERFORM_MENU && has_menu && hidden && packet.len == 5 {
                let index: i64 = binary::u32le(packet, 1);
                performed = F(kind, bar, index, menu_events, batch);
            }
            if has_menu {
                menu_events.clear();
                let opened_now = F(POLL_MENU, bar, -1, menu_events, batch);
                will_open = opened_now || will_open;
                if commands.len + menu_events.len > MAX_MENU_EVENTS { return; }
                for slot in menu_events { commands.push(desktop::CommandAt { batch.events.len, slot }); }
            }
            if ready == 0 {
                if cached && !batch.resume_pending { display(ctx, images, scene, fonts); }
            } else if kind == PERFORM_MENU {
                let response = [if performed { 1 as u8 } else { 0 as u8 }];
                if !send_packet(fd, response) { return; }
            } else {
                if batch.accepts_files {
                    batch.file_packet.clear();
                    if !F(POLL_FILES, bar, 0, menu_events, batch) { return; }
                }
                if batch.accessible && !F(POLL_AX, bar, 0, menu_events, batch) { return; }
                if !F(POLL_GEOMETRY, bar, 0, menu_events, batch) { batch.geometry = kgpui::WindowGeometry { .. }; }
                if !report(fd, batch, generation, will_open, commands) { return; }
                batch.file_packet.clear();
                batch.reset_batch();
                commands.clear();
                will_open = false;
                pending = true;
            }
            continue;
        }
        let ack = [1 as u8];
        if kind == CONFIGURE {
            batch.request = read_window_request(packet);
            let ok = batch.request.valid_request() && F(kind, bar, 0, menu_events, batch);
            let response = [if ok { 1 as u8 } else { 0 as u8 }];
            if !send_packet(fd, response) { return; }
            continue;
        }
        if kind == DISPLAYS {
            var response: u8[>..] = [];
            batch.displays.clear();
            if packet.len != 1 || !F(kind, bar, 0, menu_events, batch) || !encode_displays(batch.displays, response) {
                response.clear();
                response.push(0);
            }
            if !send_packet(fd, response) { return; }
            continue;
        }
        if kind == INSTALL_FILES || kind == START_FILES || kind == REMOVE_FILES {
            var ok = false;
            if kind == INSTALL_FILES || (batch.accepts_files && (kind == START_FILES || packet.len == 1)) {
                batch.file_packet.clear();
                batch.file_packet.append(packet[1..]);
                ok = F(kind, bar, 0, menu_events, batch);
                batch.file_packet.clear();
                if ok && kind != START_FILES { batch.accepts_files = kind == INSTALL_FILES; }
            }
            let response = [if ok { 1 as u8 } else { 0 as u8 }];
            if !send_packet(fd, response) { return; }
            continue;
        }
        if kind == PUBLISH_AX || kind == REMOVE_AX || kind == PERFORM_AX {
            var ok = false;
            if kind == PUBLISH_AX || (kind == PERFORM_AX && hidden && batch.accessible) || (kind == REMOVE_AX && batch.accessible && packet.len == 1) {
                batch.ax_packet.clear();
                batch.ax_packet.append(packet[1..]);
                ok = F(kind, bar, 0, menu_events, batch);
                batch.ax_packet.clear();
                if ok && kind == PUBLISH_AX { batch.accessible = true; batch.ax_version++; }
                if ok && kind == REMOVE_AX { batch.accessible = false; }
            }
            let response = [if ok { 1 as u8 } else { 0 as u8 }];
            if !send_packet(fd, response) { return; }
            continue;
        }
        if kind == INSTALL_MENU || kind == REMOVE_MENU {
            var ok = false;
            if kind == INSTALL_MENU {
                ok = decode_menu(packet[1..], bar) && F(kind, bar, -1, menu_events, batch);
                if ok { generation++; has_menu = true; }
            } else if kind == REMOVE_MENU && has_menu && packet.len == 1 {
                ok = F(kind, bar, -1, menu_events, batch);
                if ok { generation++; has_menu = false; }
            }
            if ok { commands.clear(); will_open = false; }
            let response = [if ok { 1 as u8 } else { 0 as u8 }];
            if !send_packet(fd, response) { return; }
            continue;
        }
        if kind == INPUT && packet.len == 2 {
            let enabled = packet[1] != 0;
            if !enabled && native_input {
                if !gfx::frame() || !F(POLL_INPUT, bar, 0, menu_events, batch) || !batch.append_mark("", 0, 0) { return; }
                let stopped = F(INPUT, bar, 0, menu_events, batch);
                native_input = false;
            } else if enabled && !native_input {
                native_input = F(INPUT, bar, 1, menu_events, batch);
            }
            if !native_input { gfx::text_input(enabled); }
        } else if kind == INPUT_AREA || kind == INJECT_MARK {
            var ok = false;
            var c = Cursor { bytes: packet, pos: 1, .. };
            if kind == INPUT_AREA && native_input && pending {
                batch.caret = c.read_rect();
                ok = c.done() && F(INPUT_AREA, bar, 0, menu_events, batch);
            } else if kind == INJECT_MARK && native_input && hidden && packet.len >= 9 && packet.len <= 65545 {
                batch.cursor = c.number() as! i32;
                batch.length = c.number() as! i32;
                let text = packet[c.pos..];
                if valid_mark(text, batch.cursor, batch.length) && gfx::inject_focus(true) {
                    // Pump earlier synthetic text first. gfx injects it as a
                    // private SDL user event invisible to the native watch.
                    if !gfx::frame() || !F(POLL_INPUT, bar, 0, menu_events, batch) { return; }
                    batch.synthetic.clear();
                    batch.synthetic.append(text);
                    ok = F(INJECT_MARK, bar, 0, menu_events, batch);
                    if ok && (!gfx::frame() || !F(POLL_INPUT, bar, 0, menu_events, batch)) { return; }
                }
            }
            let response = [if ok { 1 as u8 } else { 0 as u8 }];
            if !send_packet(fd, response) { return; }
            continue;
        } else if kind == DEFER_FRAME && packet.len == 1 {
            if !pending { return; }
            pending = false;
            batch.resume_pending = true;
        } else if kind == DRAW || kind == REPLAY {
            if !pending { return; }
            if kind == DRAW {
                if !decode_scene(packet[1..], scene) { return; }
                cached = true;
            }
            if !cached { return; }
            if !batch.visibility.suspended() {
                display(ctx, images, scene, fonts);
                batch.resume_pending = false;
            }
            pending = false;
        } else if kind == CLICK && hidden {
            var c = Cursor { bytes: packet, pos: 1, .. };
            let x = c.scalar();
            let y = c.scalar();
            if !c.done() || !gfx::inject_focus(true) { return; }
            gfx::inject_mouse(x, y, gfx::MOUSE_LEFT, true);
            gfx::inject_mouse(x, y, gfx::MOUSE_LEFT, false);
        } else if kind == TYPE_TEXT && hidden {
            if !gfx::inject_focus(true) || !gfx::inject_text(packet[1..]) { return; }
        } else if kind == KEY && hidden {
            if !gfx::inject_focus(true) || !gfx::inject_key(packet[1..], true) || !gfx::inject_key(packet[1..], false) { return; }
        } else if kind == SHORTCUT && hidden && packet.len > 5 {
            if !gfx::inject_focus(true) || !gfx::frame() || !F(POLL_INPUT, bar, 0, menu_events, batch) || batch.events.len > 65534 { return; }
            var key = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode(packet[5..]) as i32, mods: binary::u32le(packet, 1) as! i32, down: true, .. };
            batch.events.push(key);
            key.down = false;
            batch.events.push(key);
        } else if kind == CLIP_READ && packet.len == 1 {
            var text:     u8[>..] = [];
            var response: u8[>..] = [];
            if desktop::exchange_clipboard(false, text) {
                response.push(1);
                response.append(text);
            } else { response.push(0); }
            if !send_packet(fd, response) { return; }
            continue;
        } else if kind == CLIP_WRITE {
            let ok = packet.len <= desktop::CLIPBOARD_LIMIT + 1 && kgpui::clipboard_text_valid(packet[1..]) && gfx::set_clipboard(packet[1..]);
            let response = [if ok { 1 as u8 } else { 0 as u8 }];
            if !send_packet(fd, response) { return; }
            continue;
        } else if kind == CURSOR && packet.len == 3 {
            let ok = desktop::apply_cursor(packet[1], packet[2] != 0);
            let response = [if ok { 1 as u8 } else { 0 as u8 }];
            if !send_packet(fd, response) { return; }
            continue;
        } else if kind == VISIBLE && packet.len == 1 {
            let response = [if gfx::cursor_visible() { 1 as u8 } else { 0 as u8 }];
            if !send_packet(fd, response) { return; }
            continue;
        } else if kind == TITLE { gfx::set_title(packet[1..]); }
        else if kind == READBACK && cached && !pending {
            let pixels = gfx::read_pixels(gfx::screen());
            if !send_packet(fd, pixels) { return; }
            continue;
        } else if kind == UPLOAD || kind == UNLOAD {
            var c = Cursor { bytes: packet, pos: 1, .. };
            let key = c.long();
            var ok = false;
            if kind == UNLOAD { ok = c.done() && images.unload_asset(key); }
            else {
                let version = c.long();
                let w = c.number();
                let h = c.number();
                ok = !c.failed && images.upload_asset(kgpui::Asset { key, version, w, h }, packet[c.pos..]);
            }
            let response = [if ok { 1 as u8 } else { 0 as u8 }];
            if !send_packet(fd, response) { return; }
            continue;
        } else if kind == QUIT {
            let sent = send_packet(fd, ack);
            return;
        } else { return; }
        if !send_packet(fd, ack) { return; }
    }
}
// Call before opening graphics or starting workers in a compiled application.
fn serve(fonts: desktop::Fonts = desktop::Fonts { faces: [], .. }) -> bool {
    if !is_child() { return false; }
    run_child(fonts) { kind, bar, index, commands, batch => kind == POLL_INPUT && batch.capture_plain() }
    true
}
fn is_child() -> bool {
    if arg_count() != 2 { return false; }
    var flag: u8[>..] = [];
    arg(1, flag);
    flag == CHILD
}
