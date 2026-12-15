namespace desktop;
import std;
import math;
import vec;
import dictionary;
import gfx;
import ui;

struct Pointer { x: f32, y: f32 }
fn collect(tree: kgpui::Tree&, state: kgpui::State&, pointer: Pointer&, actions: i64[>..<]&, bindings: const kgpui::Binding[:]) -> bool {
    let events = gfx::events();
    route_events(tree, state, pointer, actions, bindings, events, gfx::focused())
}
fn route_events(tree: kgpui::Tree&, state: kgpui::State&, pointer: Pointer&, actions: i64[>..<]&, bindings: const kgpui::Binding[:], events: const gfx::Event[:], focused: bool) -> bool {
    var routes: EditRoute[>..<] = [];
    route_with_edits(tree, state, pointer, actions, bindings, events, focused, routes)
}
// A native command occurs between two graphics input batches.
struct CommandAt { before: i64, id: i64 }
let PREEDIT: i32 = -1;
struct Mark { before: i64, start: i64, end: i64, cursor: i32, length: i32 }
fn apply_mark(editor: kgpui::Editor&, mark: Mark, bytes: const u8[:]) -> bool {
    if mark.start == mark.end {
        let changed = editor.composing;
        editor.cancel_composition();
        return changed;
    }
    editor.compose_scalars(bytes[mark.start..mark.end], mark.cursor, mark.length)
}
struct EditRoute { target: i64, blur: i64, keyboard_action: bool }
fn route_with_edits(tree: kgpui::Tree&, state: kgpui::State&, pointer: Pointer&, actions: i64[>..<]&, bindings: const kgpui::Binding[:], events: const gfx::Event[:], focused: bool, routes: EditRoute[>..<]&, commands: const CommandAt[:] = []) -> bool {
    route_filtered(tree, state, pointer, actions, bindings, events, focused, routes, commands) { i, focus, output => false }
}
enum StreamStep { Before, Deliver { input: kgpui::WindowInput } }
// Deliver shortcuts before default traversal and activation. The last
// callback also runs on empty batches, so a timer wake can expire a prefix.
fn route_filtered<F>(tree: kgpui::Tree&, state: kgpui::State&, pointer: Pointer&, actions: i64[>..<]&, bindings: const kgpui::Binding[:], events: const gfx::Event[:], focused: bool, routes: EditRoute[>..<]&, commands: const CommandAt[:]) -> bool {
    route_stream(tree, state, pointer, actions, events, focused, routes, commands) { i, batch, current, output, step =>
        let stage: StreamStep = step; match stage {
            Deliver d => { batch.route(tree, current, d.input, bindings, output); false },
            Before => F(i, current.focus, &output),
        }
    }
}
fn route_stream<F>(tree: kgpui::Tree&, state: kgpui::State&, pointer: Pointer&, actions: i64[>..<]&, events: const gfx::Event[:], focused: bool, routes: EditRoute[>..<]&, commands: const CommandAt[:]) -> bool {
    routes.clear();
    routes.resize(events.len, EditRoute { .. });
    var batch = kgpui::begin_input(state, kgpui::Point { pointer.x, pointer.y }, actions);
    if !focused {
        // No key events are delivered while unfocused. Preserve a blur even
        // if this backend reports only the final focus state.
        if state.focus > 0 {
            if routes.len == 0 { routes.push(EditRoute { .. }); }
            routes[0].blur = state.focus;
        }
        let ignored = F(0, &batch, &state, &actions, StreamStep.Deliver { kgpui::WindowInput.Blur });
    }
    else {
        var next = 0;
        for i in 0..events.len + 1 {
            if batch.blurred { break; }
            while next < commands.len && commands[next].before == i {
                if commands[next].id > 0 { actions.push(commands[next].id); }
                next++;
            }
            let handled = F(i, &batch, &state, &actions, StreamStep.Before);
            if i == events.len { break; }
            let e = events[i];
            let focus = state.focus;
            let before = actions.len;
            if handled && e.kind == gfx::EVENT_KEY {
                routes[i].keyboard_action = true;
                batch.changed = true;
                continue;
            }
            var consumed = false;
            if e.kind == gfx::EVENT_FOCUS_LOST {
                consumed = F(i, &batch, &state, &actions, StreamStep.Deliver { kgpui::WindowInput.Blur });
            } else if e.kind == gfx::EVENT_MOUSE_BUTTON || e.kind == gfx::EVENT_MOUSE_MOTION {
                let left = e.kind == gfx::EVENT_MOUSE_BUTTON && e.button == gfx::MOUSE_LEFT;
                // The host can synthesize a button release before focus loss.
                if left && !e.down && i + 1 < events.len && events[i + 1].kind == gfx::EVENT_FOCUS_LOST { continue; }
                if !left && e.kind == gfx::EVENT_MOUSE_BUTTON {
                    let button = if e.button == gfx::MOUSE_RIGHT { kgpui::PointerButton.Secondary } else if e.button == gfx::MOUSE_MIDDLE { kgpui::PointerButton.Middle } else { kgpui::PointerButton.Other };
                    consumed = F(i, &batch, &state, &actions, StreamStep.Deliver { kgpui::WindowInput.Auxiliary { e.x, e.y, button, e.down, max(1, e.clicks), e.mods } });
                } else {
                    consumed = F(i, &batch, &state, &actions, StreamStep.Deliver { kgpui::WindowInput.Pointer { e.x, e.y, left && e.down, left && !e.down, max(1, e.clicks), e.mods } });
                }
            } else if e.kind == gfx::EVENT_MOUSE_WHEEL {
                consumed = F(i, &batch, &state, &actions, StreamStep.Deliver { kgpui::WindowInput.Wheel { -e.y * 32, e.mods } });
            } else if e.kind == gfx::EVENT_KEY {
                let activate = e.scancode == gfx::scancode("Return") || e.scancode == gfx::scancode("Space");
                let key = kgpui::WindowInput.Key { e.scancode, e.mods, e.down, e.repeat, e.scancode == gfx::scancode("Tab"), (e.mods & gfx::MOD_SHIFT) != 0, activate };
                consumed = F(i, &batch, &state, &actions, StreamStep.Deliver { key });
            }
            routes[i].keyboard_action = e.kind == gfx::EVENT_KEY && (consumed || actions.len > before);
            if focus != state.focus { routes[i].blur = focus; }
            else if !consumed && actions.len == before && (e.kind == gfx::EVENT_KEY || e.kind == gfx::EVENT_TEXT || e.kind == PREEDIT) {
                routes[i].target = focus;
            }
        }
    }
    pointer.x = batch.cursor.x;
    pointer.y = batch.cursor.y;
    batch.end_input(tree, state, actions)
}

fn route_listeners<F>(tree: kgpui::Tree&, state: kgpui::State&, pointer: Pointer&, actions: i64[>..<]&, bindings: const kgpui::Binding[:], events: const gfx::Event[:], focused: bool, routes: EditRoute[>..<]&, commands: const CommandAt[:] = []) -> bool {
    route_stream(tree, state, pointer, actions, events, focused, routes, commands) { i, batch, current, output, step =>
        let stage: StreamStep = step; match stage {
            Before => {
                if i == events.len {
                    batch.refresh_transitions(tree, current, output) { signal => F(signal) };
                }
                false
            },
            Deliver d => batch.route_input(tree, current, d.input, bindings, output) { signal => F(signal) },
        }
    }
}
fn begin_event_frame<F>(host: Host&, tree: kgpui::Tree&, bindings: const kgpui::Binding[:] = []) -> bool {
    if !host.opened || host.active || tree.nodes.len == 0 || !gfx::frame() { return false; }
    let events = gfx::events();
    let focused = host.prepare_input(tree);
    let changed = route_listeners(tree, host.state, host.pointer, host.actions, bindings, events, focused, host.routes) { signal => F(signal) };
    host.finish_input(tree, events, focused, changed)
}

fn color(c: kgpui::Color, opacity: f32 = 1) -> ui::Color { ui::rgba(c.r, c.g, c.b, (kgpui::color_unit(opacity) * 255 + 0.5) as! i64) }
fn box(r: kgpui::Rect) -> ui::Rect { ui::rect(r.x, r.y, r.w, r.h) }
struct Texture { handle: gfx::Texture, version: i64, width: i64, height: i64, frame: i64 }
root struct Images {
    sheets: gfx::Texture[4]     = [gfx::Texture { 0 }; 4],
    pages:  kgpui::AtlasPage[4] = [kgpui::AtlasPage { .. }; 4],
    tiles:  dictionary<i64, Tile>, font_revision: i64, glyphs: GlyphStats,
    assets: dictionary<i64, Texture>, frame: i64, entries: dictionary<i64, Texture> }
fn retain(images: Images&, key: i64, version: i64, width: i64, height: i64, data: const u8[:]) -> gfx::Texture {
    let entry: Texture& = images.entries.get_or_insert(key, Texture { .. });
    entry.frame = images.frame;
    if entry.handle.id != 0 && entry.version == version && entry.width == width && entry.height == height {
        return entry.handle;
    }
    let handle = gfx::texture2d(width, height);
    if handle.id == 0 { return handle; }
    if !gfx::update_texture(handle, data) {
        gfx::release(handle);
        return gfx::Texture { 0 };
    }
    if entry.handle.id != 0 { gfx::release(entry.handle); }
    entry.handle = handle;
    entry.version = version;
    entry.width = width;
    entry.height = height;
    handle
}
fn evict(images: Images&, all: bool = false) {
    if all { images.clear_fonts(); }
    else {
        for i in images.pages.len {
            let used = images.pages[i].used;
            if used > 0 && images.frame - used >= 120 { images.clear_page(i); }
        }
    }
    if all {
        images.assets.each() { key, item => gfx::release(item.handle); };
        images.assets.clear();
    }
    var remove: i64[>..] = [];
    images.entries.each() { key, item =>
        if all || item.frame != images.frame {
            if item.handle.id != 0 { gfx::release(item.handle); }
            remove.push(key);
        }
    };
    for key in remove { let removed = images.entries.remove(key); }
}

// Use a shared convex contour for the fill and hairline of a rounded
// control. Eight segments per quadrant keep pill edges smooth.
fn smooth_control(ctx: ui::Context, bounds: kgpui::Rect, radius: f32, width: f32, ink: ui::Color) {
    let half = width*0.5;
    let outer = min(radius,min(bounds.w,bounds.h)*0.5);
    if outer < 9 || outer <= half {
        if width > 0 { ui::stroke_rect(ctx,box(bounds),radius,width,ink); }
        else { ui::fill_rect(ctx,box(bounds),radius,ink); }
        return;
    }
    let r = outer-half;
    let left = bounds.x+outer;
    let right = bounds.x+bounds.w-outer;
    let top = bounds.y+outer;
    let bottom = bounds.y+bounds.h-outer;
    let arc: f32[9] = [0,0.19509032,0.38268343,0.55557023,0.70710678,0.83146961,0.92387953,0.98078528,1];
    var pts: float2[36] = [float2 { 0,0 };36];
    var count = 0;
    for q in 0..4 {
        for i in 0..9 {
            // A capsule has two zero-length straight edges.
            if i == 8 && ((q%2 == 0 && right-left < 0.01) || (q%2 == 1 && bottom-top < 0.01)) { continue; }
            let a = r*arc[i];
            let b = r*arc[8-i];
            pts[count] = if q == 0 { float2 { left-b,top-a } }
                else if q == 1 { float2 { right+a,top-b } }
                else if q == 2 { float2 { right+b,bottom+a } }
                else { float2 { left-a,bottom+b } };
            count++;
        }
    }
    if width > 0 { ui::stroke_polygon(ctx,pts[..count],width,ink); }
    else { ui::fill_polygon(ctx,pts[..count],ink); }
}

fn render(ctx: ui::Context, scene: kgpui::Scene&, viewport: kgpui::Rect, images: Images&, seconds: f64 = 0, fonts: Fonts = Fonts { faces: [], .. }) {
    images.frame++;
    images.glyphs = GlyphStats { .. };
    if fonts.faces.len > 0 && images.font_revision != fonts.revision {
        images.clear_fonts();
        images.font_revision = fonts.revision;
    }
    let font = ui::font(ctx);
    for c in scene.commands {
        let r = c.rect;
        let ink = color(c.ink, c.opacity);
        ui::push_scissor(ctx, box(c.clip));
        match c.paint {
            Fill f => smooth_control(ctx,r,f.radius,0,ink),
            Stroke s => smooth_control(ctx,r,s.radius,s.width,ink),
            Ellipse => ui::fill_circle(ctx, box(r), ink),
            Line l => ui::stroke_line(ctx, r.x, r.y, r.x + r.w, r.y + r.h, l.width, ink),
            Gradient g => {
                let end = color(g.end, c.opacity);
                if g.vertical { ui::fill_rect_multi_color(ctx, box(r), ink, ink, end, end); }
                else { ui::fill_rect_multi_color(ctx, box(r), ink, end, end, ink); }
            },
            Path p => {
                var points: float2[>..] = [];
                let phase = if p.period > 0 { seconds / p.period } else { 0.0 };
                let angle = (phase - floor(phase)) * 2 * PI;
                let cs = cos(angle) as f32;
                let sn = sin(angle) as f32;
                for q in scene.points[p.start..p.start + p.length] {
                    points.push(float2 { r.x + r.w / 2 + cs * q.x - sn * q.y, r.y + r.h / 2 + sn * q.x + cs * q.y });
                }
                if p.width == 0 { ui::fill_polygon(ctx, points, ink); }
                else { ui::stroke_polyline(ctx, points, p.width, ink); }
            },
            Asset a => {
                let image = images.assets.get(a.key);
                if image && image.version == a.version { ui::draw_image(ctx, box(r), ui::texture_image(image.handle), ink); }
            },
            Image im => {
                let pixels = scene.bytes[im.start..im.start + im.width * im.height * 4];
                let handle = images.retain(im.key, im.version, im.width, im.height, pixels);
                if handle.id != 0 { ui::draw_image(ctx, box(r), ui::texture_image(handle), ink); }
            },
            Text t => {
                let text = scene.bytes[t.start..t.start + t.length];
                if fonts.faces.len > 0 {
                    if images.draw_label(ctx, c, text, fonts) { continue; }
                    images.glyphs.fallbacks++;
                }
                if t.ellipsis && ui::text_width(font, text) > r.w {
                    var editor = kgpui::Editor { .. };
                    if !editor.load_text(text) || ui::text_width(font, "…") > r.w { continue; }
                    var lo = 0;
                    var hi = editor.boundaries.len - 1;
                    while lo + 1 < hi {
                        let mid = lo + (hi - lo) / 2;
                        if ui::text_width(font, str(text[..editor.boundaries[mid]], "…")) <= r.w { lo = mid; } else { hi = mid; }
                    }
                    let fit = str(text[..editor.boundaries[lo]], "…");
                    let fitted = ui::text_width(font, fit);
                    let box = ui::rect(r.x + kgpui::label_offset(r.w - fitted, t.left, t.right), r.y + (r.h - 20) / 2, fitted + 1, 20);
                    ui::draw_text(ctx, box, fit, font, ui::rgba(0, 0, 0, 0), ink);
                    continue;
                }
                let width = ui::text_width(font, text);
                let line = ui::rect(r.x + kgpui::label_offset(r.w - width, t.left, t.right), r.y + (r.h - 20) / 2, width + 1, 20);
                ui::draw_text(ctx, line, text, font, ui::rgba(0, 0, 0, 0), ink);
            },
        }
    }
    ui::push_scissor(ctx, box(viewport));
}

fn present(ctx: ui::Context, scene: kgpui::Scene&, viewport: kgpui::Rect, images: Images&, seconds: f64 = 0, fonts: Fonts = Fonts { faces: [], .. }, transparent: bool = false) {
    if ui::window_find(ctx, "kgpui") { ui::window_set_bounds(ctx, "kgpui", box(viewport)); }
    if ui::begin(ctx, "kgpui", box(viewport), ui::WINDOW_NO_SCROLLBAR) {
        render(ctx, scene, viewport, images, seconds, fonts);
    }
    ui::end(ctx);
    if transparent { gfx::begin_screen(float4 { 0, 0, 0, 0 }); }
    else { gfx::begin_screen(float4 { 0.086, 0.086, 0.094, 1 }); }
    gfx::end_pass();
    ui::render(ctx);
    images.evict();
}

let CLIPBOARD_LIMIT = 16777216;
fn exchange_clipboard(write: bool, text: u8[>..]&) -> bool {
    if write { return text.len <= CLIPBOARD_LIMIT && kgpui::clipboard_text_valid(text) && gfx::set_clipboard(text); }
    // The OS selection can change between the length query and the read.
    var bytes: u8[>..] = [];
    for attempt in 3 {
        let n = gfx::clipboard_into(bytes);
        if n <= 0 || n > CLIPBOARD_LIMIT { return false; }
        if n <= bytes.len {
            if !kgpui::clipboard_text_valid(bytes[..n]) { return false; }
            text.clear();
            text.append(bytes[..n]);
            return true;
        }
        bytes.resize(n, 0);
    }
    false
}
fn edit_batch(editor: kgpui::Editor&, events: const gfx::Event[:], single_line: bool = false) -> bool {
    edit_with_clipboard(editor, events, single_line) { write, bytes => exchange_clipboard(write, bytes) }
}

// gfx emits one event per scalar. Commit contiguous text in one history
// entry, preserving ordering across key, focus and pointer boundaries.
fn edit_with_clipboard<F>(editor: kgpui::Editor&, events: const gfx::Event[:], single_line: bool = false) -> bool {
    var changed = false;
    var at = 0;
    while at < events.len {
        if events[at].kind != gfx::EVENT_TEXT {
            if events[at].kind == gfx::EVENT_FOCUS_LOST {
                let cancel = editor.composing;
                editor.cancel_composition();
                return changed || cancel;
            }
            let e = events[at];
            let handled = if e.kind == gfx::EVENT_KEY && e.down && (e.mods & (gfx::MOD_CTRL | gfx::MOD_GUI)) != 0 &&
                (e.scancode == gfx::scancode("X") || e.scancode == gfx::scancode("C") || e.scancode == gfx::scancode("V")) {
                let action = if e.scancode == gfx::scancode("V") { kgpui::ClipboardAction.Paste }
                    else if e.scancode == gfx::scancode("X") { kgpui::ClipboardAction.Cut } else { kgpui::ClipboardAction.Copy };
                editor.clipboard_action(action, single_line) { write, bytes => F(write, bytes) }
            } else { edit_key(editor, e) };
            changed = changed || handled;
            at++;
            continue;
        }
        var text: u8[>..] = [];
        while at < events.len && events[at].kind == gfx::EVENT_TEXT {
            let cp = events[at].codepoint;
            at++;
            if single_line && (cp == 10 || cp == 13) { continue; }
            if cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff) { continue; }
            push_utf8(text, cp);
        }
        if text.len > 0 {
            let handled = editor.replace_text_in_range(text);
            changed = changed || handled;
        }
    }
    changed
}

// The caller chooses the focused editor. Consume events in platform order.
fn edit(editor: kgpui::Editor&, e: gfx::Event, single_line: bool = false) -> bool {
    edit_batch(editor, [e], single_line)
}
fn edit_key(editor: kgpui::Editor&, e: gfx::Event) -> bool {
    if e.kind != gfx::EVENT_KEY || !e.down || editor.composing { return false; }
    let key = e.scancode;
    let shift = (e.mods & gfx::MOD_SHIFT) != 0;
    if (e.mods & (gfx::MOD_CTRL | gfx::MOD_GUI)) != 0 {
        if key == gfx::scancode("Z") { return if shift { editor.redo() } else { editor.undo() }; }
        if key == gfx::scancode("A") {
            let end = editor.boundaries.len - 1;
            return editor.select_range(0, end);
        }
        return false;
    }
    if key == gfx::scancode("Home") || key == gfx::scancode("End") {
        let to = if key == gfx::scancode("Home") { 0 } else { editor.boundaries.len - 1 };
        return editor.select_range(if shift { editor.selection.anchor } else { to }, to);
    }
    if key == gfx::scancode("Left") || key == gfx::scancode("Right") {
        editor.move_cursor(key == gfx::scancode("Right"), shift);
        return true;
    }
    if key == gfx::scancode("Backspace") || key == gfx::scancode("Delete") {
        return editor.erase(key == gfx::scancode("Backspace"));
    }
    false
}

fn measure_text(ctx: ui::Context, t: kgpui::TextLayout&, e: kgpui::Editor&, wrap: f32, height: f32) -> bool {
    let font = ui::font(ctx);
    t.typeset(e, wrap, height) { cluster => ui::text_width(font, cluster) }
}

// Register before rendering. An unsuccessful replacement keeps the last image.
fn load_asset(images: Images&, key: i64, version: i64, path: const u8[:]) -> kgpui::Asset {
    if key <= 0 || version < 0 { return kgpui::Asset { .. }; }
    block {
        let found = images.assets.get(key);
        if found && found.version == version { return kgpui::Asset { key, version, found.width, found.height }; }
    }
    let handle = gfx::load_texture(path, 0);
    if handle.id == 0 { return kgpui::Asset { .. }; }
    let info = gfx::texture_info(handle);
    let entry: Texture& = images.assets.get_or_insert(key, Texture { .. });
    if entry.handle.id != 0 { gfx::release(entry.handle); }
    entry = Texture { handle, version, info.width, info.height, 0 };
    kgpui::Asset { key, version, info.width, info.height }
}
fn unload_asset(images: Images&, key: i64) -> bool {
    block {
        let found = images.assets.get(key);
        guard found else { return false; }
        gfx::release(found.handle);
    }
    images.assets.remove(key)
}

// A visual arrow key follows the glyphs on screen. Command shortcuts and
// logical deletion continue through the regular editor action path.
fn visual_key(t: kgpui::TextLayout&, e: kgpui::Editor&, key: i32, mods: i32) -> bool {
    if (mods & (gfx::MOD_CTRL | gfx::MOD_GUI)) != 0 { return false; }
    if key != gfx::scancode("Left") && key != gfx::scancode("Right") { return false; }
    t.visual_move(e, key == gfx::scancode("Right"), (mods & gfx::MOD_SHIFT) != 0)
}

// One graphics context per process. Pair begin_frame with finish_frame
// even on a clean frame: the graphics backend still needs the cached scene.
root struct Host {
    frames:     kgpui::FrameCall[>..<], frame_events: kgpui::FrameEvent[>..<],
    generation: i64, frame_serial: i64,
    visibility: kgpui::WindowVisibility,
    frame_id:   u64,
    cursor:     CursorState, routes: EditRoute[>..<],
    opened:     bool, active: bool, dirty: bool, next_frame: bool,
    // Optional device-scale submission. Keep layout, accessibility and input
    // in points, then scale *before* the integer native drawing commands.
    // Leave at 1 for clients using the UI context's own scale.
    pixel_scale:f32=1,
    transparent_background:bool=false,
    ctx:        ui::Context, viewport: kgpui::Rect, pointer: Pointer,
    actions:    i64[>..<], state: kgpui::State,
}
fn open(host: Host&, title: const u8[:], width: i64, height: i64, headless: bool = false, hidden: bool = false) -> bool {
    if host.opened || width <= 0 || height <= 0 { return false; }
    let ready = if headless { gfx::open_headless(width, height) } else { gfx::open(title, width, height, if hidden { gfx::WINDOW_HIDDEN | gfx::WINDOW_RESIZABLE } else { gfx::WINDOW_RESIZABLE }) };
    if !ready { return false; }
    host.ctx = ui::create(14);
    if host.ctx.id == 0 { gfx::close(); return false; }
    host.cursor = CursorState { .. };
    host.visibility = kgpui::WindowVisibility { .. };
    host.generation++;
    host.transparent_background = false;
    host.opened = true;
    host.next_frame = false;
    host.dirty = true;
    host.viewport = kgpui::Rect { .. };
    host.pointer = Pointer { -1, -1 };
    host.state = kgpui::State { .. };
    true
}
// Only opt in when the window has a native surface behind its GPU layer.
// Both the UI window and the render pass normally supply an opaque backdrop.
fn enable_transparent_background(host: Host&) {
    if !host.opened || host.transparent_background { return; }
    var style = ui::style(host.ctx);
    style.window.background = ui::rgba(0,0,0,0);
    style.window.fixed_background = ui::style_item_hide();
    ui::set_style(host.ctx,style);
    host.transparent_background = true;
}
fn close(host: Host&, images: Images&) {
    if !host.opened { return; }
    images.evict(true);
    ui::destroy(host.ctx);
    gfx::close();
    host.active = false;
    host.opened = false;
    host.frames.clear();
    host.frame_events.clear();
    host.actions.clear();
}
fn set_visibility(host: Host&, sample: kgpui::WindowVisibility) {
    if !host.opened || !sample.known { return; }
    if host.visibility.suspended() != sample.suspended() { host.dirty = true; }
    host.visibility = sample;
    if sample.suspended() { host.state.capture = 0; host.state.hover = 0; }
}
fn begin_frame(host: Host&, tree: kgpui::Tree&, bindings: const kgpui::Binding[:]) -> bool {
    if !host.opened || host.active || tree.nodes.len == 0 || !gfx::frame() { return false; }
    host.route_frame(tree, bindings, gfx::events())
}
fn on_next_frame<F>(host: Host&, callback: F) -> i64 {
    if !host.opened { return 0; }
    host.frame_serial++;
    kgpui::queue_frame(host.frames, kgpui::Entity<kgpui::Window> { 0, host.generation }, host.frame_serial, callback)
}
fn cancel_frame(host: Host&, serial: i64) -> bool {
    if !kgpui::cancel_call(host.frames, serial) { return false; }
    kgpui::compact_frames(host.frames);
    true
}
fn needs_frame(host: Host&) -> bool {
    host.opened && !host.visibility.suspended() && (host.dirty || host.next_frame || host.frames.len > 0)
}
fn prepare_input(host: Host&, tree: kgpui::Tree&) -> bool {
    host.frame_events.clear();
    ui::input_from_gfx(host.ctx);
    let dim = gfx::screen_size();
    let sc = max(1.0, ui::scale(host.ctx))*host.pixel_scale;
    let vw = dim.x / sc;
    let vh = dim.y / sc;
    if vw != host.viewport.w || vh != host.viewport.h {
        host.viewport = kgpui::Rect { 0, 0, vw, vh };
        host.dirty = true;
    }
    if !host.visibility.suspended() {
        host.dirty = kgpui::prepare_layout(tree, host.viewport, host.dirty);
        if host.frames.len > 0 {
            let now = (gfx::time() * 1000) as! i64;
            for call in host.frames {
                let event = kgpui::deliver_frame(call, now, host.state.focus);
                let moved = kgpui::apply_frame_focus(tree, host.state, event.effect);
                if moved { host.refresh_focus(tree); }
                if event.effect.repaint { host.dirty = true; }
                host.frame_events.push(event);
            }
            host.frames.clear();
        }
    }
    gfx::focused() && !host.visibility.suspended()
}
fn route_frame(host: Host&, tree: kgpui::Tree&, bindings: const kgpui::Binding[:], events: const gfx::Event[:]) -> bool {
    let focused = host.prepare_input(tree);
    let changed = route_with_edits(tree, host.state, host.pointer, host.actions, bindings, events, focused, host.routes);
    host.finish_input(tree, events, focused, changed)
}
fn begin_keymap_frame<G>(host: Host&, tree: kgpui::Tree&, app: kgpui::App<G>&, owner: kgpui::Entity<kgpui::Window>, router: kgpui::KeyRouter&, map: kgpui::Keymap&, contexts: kgpui::KeyContexts&, replay: kgpui::Key[>..<]&, now_ms: i64, wake_action: i64, bindings: const kgpui::Binding[:] = []) -> bool {
    if !host.opened || host.active || tree.nodes.len == 0 || now_ms < 0 || wake_action <= 0 || !kgpui::valid(app.entries, owner) || !gfx::frame() { return false; }
    let events = gfx::events();
    let focused = host.prepare_input(tree);
    let changed = keymap_events(app, owner, router, map, contexts, tree, host.state, host.pointer, host.actions, events, focused, host.routes, replay, now_ms, wake_action, bindings);
    host.finish_input(tree, events, focused, changed)
}
fn begin_mapped_frame<G, F>(host: Host&, tree: kgpui::Tree&, app: kgpui::App<G>&, owner: kgpui::Entity<kgpui::Window>, router: kgpui::KeyRouter&, map: kgpui::Keymap&, contexts: kgpui::KeyContexts&, replay: kgpui::Key[>..<]&, now_ms: i64, wake_action: i64, bindings: const kgpui::Binding[:] = []) -> bool {
    if !host.opened || host.active || tree.nodes.len == 0 || now_ms < 0 || wake_action <= 0 || !kgpui::valid(app.entries, owner) || !gfx::frame() { return false; }
    let events = gfx::events();
    let focused = host.prepare_input(tree);
    let changed = keymap_listeners(app, owner, router, map, contexts, tree, host.state, host.pointer, host.actions, events, focused, host.routes, replay, now_ms, wake_action, bindings) { signal =>
        tree.dispatch_listeners(signal, host.actions) { listener, event => F(listener, event) }
    };
    host.finish_input(tree, events, focused, changed)
}
fn finish_input(host: Host&, tree: kgpui::Tree&, events: const gfx::Event[:], focused: bool, changed: bool) -> bool {
    let shape = host.cursor.cursor_frame(tree, host.pointer, events, host.routes, focused);
    let applied = host.update_cursor(shape);
    host.dirty = changed || host.dirty;
    host.frame_id++;
    host.active = true;
    true
}
// Coalesce requests during a frame and carry them across presentation.
fn request_animation_frame(host: Host&) -> bool {
    if !host.opened { return false; }
    if host.active { host.next_frame = true; } else { host.dirty = true; }
    true
}
fn prepaint_view<F>(host: Host&, tree: kgpui::Tree&, elements: kgpui::Elements&, pass: kgpui::Prepaint&) -> bool {
    if !host.active || host.visibility.suspended() { return false; }
    let ok = elements.prepaint_elements(tree, pass) { listener, parent, children => F(listener, parent, children) };
    if ok && pass.redraw { return host.request_animation_frame(); }
    ok
}
fn finish_frame(host: Host&, scene: kgpui::Scene&, images: Images&, seconds: f64 = 0, fonts: Fonts = Fonts { faces: [], .. }) -> bool {
    if !host.active { return false; }
    if !host.visibility.suspended() && host.viewport.w > 0 && host.viewport.h > 0 {
        let factor=host.pixel_scale;
        if factor==1 {
            present(host.ctx,scene,host.viewport,images,seconds,fonts,host.transparent_background);
        } else {
            // A 2x display can place a 28pt button at 726.5pt. Feeding
            // 1453 to the native UI preserves its actual pixel boundary.
            // Avoid scaling shaped text twice and restore the cached scene.
            var physical=fonts;
            physical.scale=1;
            physical.default_size*=factor;
            let viewport=kgpui::scale_about(host.viewport,0,0,factor);
            kgpui::scale_paint_group(scene,0,kgpui::Rect {..},factor);
            present(host.ctx,scene,viewport,images,seconds,physical,host.transparent_background);
            kgpui::scale_paint_group(scene,0,kgpui::Rect {..},1.0/factor);
        }
        host.dirty = host.next_frame;
        host.next_frame = false;
    }
    host.active = false;
    true
}

fn upload_asset(images: Images&, asset: kgpui::Asset, rgba: const u8[:]) -> bool {
    if asset.key <= 0 || asset.version < 0 || asset.width < 1 || asset.height < 1 ||
        asset.width > rgba.len / 4 / asset.height || asset.width * asset.height * 4 != rgba.len { return false; }
    let handle = gfx::texture2d(asset.width, asset.height);
    if handle.id == 0 { return false; }
    if !gfx::update_texture(handle, rgba) { gfx::release(handle); return false; }
    let entry: Texture& = images.assets.get_or_insert(asset.key, Texture { .. });
    if entry.handle.id != 0 { gfx::release(entry.handle); }
    entry = Texture { handle, asset.version, asset.width, asset.height, 0 };
    true
}

fn system_cursor(style: kgpui::CursorStyle) -> i64 {
    match style {
        Arrow => gfx::CURSOR_DEFAULT,
        IBeam => gfx::CURSOR_TEXT,
        Crosshair => gfx::CURSOR_CROSSHAIR,
        ClosedHand => gfx::CURSOR_MOVE,
        OpenHand => gfx::CURSOR_POINTER,
        PointingHand => gfx::CURSOR_POINTER,
        ResizeLeft => gfx::CURSOR_W_RESIZE,
        ResizeRight => gfx::CURSOR_E_RESIZE,
        ResizeLeftRight => gfx::CURSOR_EW_RESIZE,
        ResizeUp => gfx::CURSOR_N_RESIZE,
        ResizeDown => gfx::CURSOR_S_RESIZE,
        ResizeUpDown => gfx::CURSOR_NS_RESIZE,
        ResizeUpLeftDownRight => gfx::CURSOR_NWSE_RESIZE,
        ResizeUpRightDownLeft => gfx::CURSOR_NESW_RESIZE,
        ResizeColumn => gfx::CURSOR_EW_RESIZE,
        ResizeRow => gfx::CURSOR_NS_RESIZE,
        IBeamCursorForVerticalLayout => gfx::CURSOR_TEXT,
        OperationNotAllowed => gfx::CURSOR_NOT_ALLOWED,
        DragLink => gfx::CURSOR_POINTER,
        DragCopy => gfx::CURSOR_POINTER,
        ContextualMenu => gfx::CURSOR_POINTER,
        Wait => gfx::CURSOR_WAIT,
        Progress => gfx::CURSOR_PROGRESS,
        Move => gfx::CURSOR_MOVE,
        Inherit => gfx::CURSOR_DEFAULT,
    }
}

struct CursorState {
    policy:  kgpui::CursorPolicy,
    applied: i64 = -1,
    hidden:  bool,
}
fn cursor_frame(cursor: CursorState&, tree: kgpui::Tree&, pointer: Pointer, events: const gfx::Event[:], routes: const EditRoute[:], focused: bool) -> i64 {
    for i in events.len {
        let e = events[i];
        if e.kind == gfx::EVENT_FOCUS_LOST {
            // gfx restores visibility immediately, even if focus returns and
            // typing hides the cursor again within the same event batch.
            cursor.applied = -1;
            cursor.policy.observe_cursor(kgpui::CursorSignal.Blur);
        }
        else if e.kind == gfx::EVENT_MOUSE_MOTION || e.kind == gfx::EVENT_MOUSE_BUTTON { cursor.policy.observe_cursor(kgpui::CursorSignal.Motion); }
        else if e.kind == gfx::EVENT_TEXT { cursor.policy.observe_cursor(kgpui::CursorSignal.Typing); }
        else if i < routes.len && routes[i].keyboard_action { cursor.policy.observe_cursor(kgpui::CursorSignal.KeyboardAction); }
    }
    if !focused {
        cursor.policy.observe_cursor(kgpui::CursorSignal.Blur);
        return gfx::CURSOR_DEFAULT;
    }
    system_cursor(tree.cursor_at(pointer.x, pointer.y))
}
fn apply_cursor(shape: i64, hidden: bool) -> bool {
    if !gfx::set_cursor(shape) { return false; }
    if gfx::cursor_visible() == hidden && !gfx::set_cursor_visible(!hidden) { return false; }
    gfx::cursor_visible() != hidden
}
fn update_cursor(host: Host&, shape: i64) -> bool {
    if !host.opened { return false; }
    let hidden = host.cursor.policy.hidden;
    if host.cursor.applied == shape && gfx::cursor_visible() != hidden { return true; }
    if !apply_cursor(shape, hidden) { host.cursor.applied = -1; return false; }
    host.cursor.applied = shape;
    host.cursor.hidden = hidden;
    true
}
fn hide_cursor_until_mouse_moves(host: Host&) -> bool {
    if !host.opened || !gfx::focused() { return false; }
    host.cursor.policy.hidden = true;
    host.update_cursor(max(0, host.cursor.applied))
}
fn is_cursor_visible(host: Host&) -> bool { host.opened && gfx::cursor_visible() }

fn keymap_events<G>(app: kgpui::App<G>&, owner: kgpui::Entity<kgpui::Window>, router: kgpui::KeyRouter&, map: kgpui::Keymap&, contexts: kgpui::KeyContexts&,
    tree: kgpui::Tree&, state: kgpui::State&, pointer: Pointer&, actions: i64[>..<]&, events: const gfx::Event[:], focused: bool, routes: EditRoute[>..<]&,
    replay: kgpui::Key[>..<]&, now_ms: i64, wake_action: i64, bindings: const kgpui::Binding[:] = [], commands: const CommandAt[:] = []) -> bool {
    keymap_listeners(app, owner, router, map, contexts, tree, state, pointer, actions, events, focused, routes, replay, now_ms, wake_action, bindings, commands) { signal =>
        kgpui::EventReply { .. }
    }
}
fn keymap_listeners<G, F>(app: kgpui::App<G>&, owner: kgpui::Entity<kgpui::Window>, router: kgpui::KeyRouter&, map: kgpui::Keymap&, contexts: kgpui::KeyContexts&,
    tree: kgpui::Tree&, state: kgpui::State&, pointer: Pointer&, actions: i64[>..<]&, events: const gfx::Event[:], focused: bool, routes: EditRoute[>..<]&,
    replay: kgpui::Key[>..<]&, now_ms: i64, wake_action: i64, bindings: const kgpui::Binding[:] = [], commands: const CommandAt[:] = []) -> bool {
    replay.clear();
    let changed = route_stream(tree, state, pointer, actions, events, focused, routes, commands) { i, batch, current, output, step =>
        let stage: StreamStep = step; match stage {
            Before => {
                if i == events.len || (events[i].kind == gfx::EVENT_KEY && events[i].down) {
                    // Finish earlier strokes before marking the editor route for this key.
                    app.flush_expired_keys(router, owner, current.focus, map, contexts, now_ms, replay, output);
                } else {
                    let valid = app.check_keys(router, owner, current.focus, map, contexts);
                }
                if i == events.len {
                    batch.refresh_transitions(tree, current, output) { signal => F(signal) };
                }
                false
            },
            Deliver d => batch.route_mapped(tree, current, d.input, bindings, output, app, owner, router, map, contexts, replay, now_ms, wake_action) { signal => F(signal) },
        }
    };
    changed || replay.len > 0
}

// Measure with the same built-in font used by the default presenter.
fn render_view<F>(host: Host&, tree: kgpui::Tree&, elements: kgpui::Elements&, fonts: Fonts = Fonts { faces: [], .. }) -> bool {
    if !host.opened { return false; }
    let dim = gfx::screen_size();
    let sc = max(1.0, ui::scale(host.ctx))*host.pixel_scale;
    let viewport = kgpui::Rect { 0, 0, dim.x / sc, dim.y / sc };
    let font = ui::font(host.ctx);
    let ok = elements.render_elements(tree, host.state, viewport) { draft =>
        F(&draft);
        if fonts.faces.len > 0 {
            let measured = draft.measure_fonts(fonts.faces, fonts.default_size, fonts.scale);
        } else {
            let measured = draft.measure_elements() { text, size => kgpui::Size { ui::text_width(font, text), 20 } };
        }
    };
    if ok {
        host.dirty = true;
        let refresh = kgpui::dispatch(host.state, tree.targets, kgpui::Input { x: host.pointer.x, y: host.pointer.y, .. });
    }
    ok
}

// Programmatic keyboard focus can scroll the target under a stationary pointer.
fn refresh_focus(host: Host&, tree: kgpui::Tree&) {
    if !host.visibility.suspended() {
        let refresh = kgpui::dispatch(host.state, tree.targets, kgpui::Input { x: host.pointer.x, y: host.pointer.y, .. });
    }
    host.dirty = true;
}
fn focus(host: Host&, tree: kgpui::Tree&, handle: kgpui::FocusHandle, keyboard: bool = true) -> bool {
    if !host.opened || !handle.focus(tree, host.state, keyboard) { return false; }
    host.refresh_focus(tree);
    true
}
fn focus_next(host: Host&, tree: kgpui::Tree&) -> bool {
    if !host.opened || !tree.focus_next(host.state) { return false; }
    host.refresh_focus(tree);
    true
}
fn focus_prev(host: Host&, tree: kgpui::Tree&) -> bool {
    if !host.opened || !tree.focus_prev(host.state) { return false; }
    host.refresh_focus(tree);
    true
}

// Resolve declarative listener IDs using the same event stream as editors.
fn begin_element_frame<F>(host: Host&, tree: kgpui::Tree&, bindings: const kgpui::Binding[:] = []) -> bool {
    host.begin_event_frame(tree, bindings) { signal =>
        tree.dispatch_listeners(signal, host.actions) { listener, event => F(listener, event) }
    }
}
