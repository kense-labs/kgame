namespace macos;
import ffi;

// Resolve against the SDL instance which owns the active gfx window.
fn window_geometry() -> kgpui::WindowGeometry {
    let empty = kgpui::WindowGeometry { .. };
    let w = sdl::single_window();
    if w == 0 { return empty; }
    let display = sdl::symbol("SDL_GetDisplayForWindow");
    let position = sdl::symbol("SDL_GetWindowPosition");
    let size = sdl::symbol("SDL_GetWindowSize");
    let pixels = sdl::symbol("SDL_GetWindowSizeInPixels");
    let flags = sdl::symbol("SDL_GetWindowFlags");
    if display == 0 || position == 0 || size == 0 || pixels == 0 || flags == 0 { return empty; }
    let p = ffi::alloc(24);
    if p == 0 { return empty; }
    defer ffi::free(p);
    if sdl::window_pair(position, w, p, p + 4) == 0 || sdl::window_pair(size, w, p + 8, p + 12) == 0 ||
        sdl::window_pair(pixels, w, p + 16, p + 20) == 0 { return empty; }
    let f = sdl::window_flags(flags, w);
    let g = kgpui::WindowGeometry { sdl::window_display(display, w), desktop_rect(p),
        kgpui::Point { ffi::load_i32(p + 16), ffi::load_i32(p + 20) }, (f & 64) != 0, (f & 128) != 0, (f & 1) != 0 };
    if g.valid_geometry() { g } else { empty }
}
fn desktop_rect(p: u64) -> kgpui::Rect {
    kgpui::Rect { ffi::load_i32(p), ffi::load_i32(p + 4), ffi::load_i32(p + 8), ffi::load_i32(p + 12) }
}
fn list_displays(out: kgpui::DisplayInfo[>..<]&) -> bool {
    let check = sdl::symbol("SDL_IsMainThread");
    let list = sdl::symbol("SDL_GetDisplays");
    let release = sdl::symbol("SDL_free");
    let main = sdl::symbol("SDL_GetPrimaryDisplay");
    let bounds = sdl::symbol("SDL_GetDisplayBounds");
    let usable = sdl::symbol("SDL_GetDisplayUsableBounds");
    let scale = sdl::symbol("SDL_GetDisplayContentScale");
    if check == 0 || list == 0 || release == 0 || main == 0 || bounds == 0 || usable == 0 || scale == 0 || sdl::main_thread(check) == 0 { return false; }
    let p = ffi::alloc(32);
    if p == 0 { return false; }
    defer ffi::free(p);
    let ids = sdl::windows_list(list, p);
    if ids == 0 { return false; }
    defer sdl::free_list(release, ids);
    let count = ffi::load_i32(p);
    if count <= 0 || count > 256 { return false; }
    let primary = sdl::primary_display(main);
    var found = false;
    var draft: kgpui::DisplayInfo[>..<] = [];
    for i in count {
        let id = ffi::load_u32(ids + (i as u64) * 4);
        if sdl::display_bounds(bounds, id, p) == 0 || sdl::display_bounds(usable, id, p + 16) == 0 { return false; }
        let d = kgpui::DisplayInfo { id, desktop_rect(p), desktop_rect(p + 16), sdl::display_scale(scale, id), id == primary };
        if !d.valid_display() { return false; }
        found = found || d.primary;
        draft.push(d);
    }
    if !found { return false; }
    out.clear();
    out.append(draft);
    true
}
fn request_window(r: kgpui::WindowRequest) -> bool {
    if !r.valid_request() { return false; }
    let w = sdl::single_window();
    if w == 0 { return false; }
    // Cocoa implements maximization through zoom:, which toggles on
    // repeated calls. An already maximized window satisfies the request.
    if r.op == kgpui::WindowOp.Maximize {
        let flags = sdl::symbol("SDL_GetWindowFlags");
        if flags == 0 { return false; }
        let state = sdl::window_flags(flags, w);
        if (state & 128) != 0 && (state & 64) == 0 { return true; }
    }
    let name = match r.op {
        Resize => "SDL_SetWindowSize", Move => "SDL_SetWindowPosition",
        Minimize => "SDL_MinimizeWindow", Maximize => "SDL_MaximizeWindow",
        Restore => "SDL_RestoreWindow", Raise => "SDL_RaiseWindow",
        _ => "SDL_SetWindowFullscreen",
    };
    let f = sdl::symbol(name);
    if f == 0 { return false; }
    if r.op == kgpui::WindowOp.Resize || r.op == kgpui::WindowOp.Move {
        return sdl::configure_pair(f, w, r.x as i32, r.y as i32) != 0;
    }
    if r.op == kgpui::WindowOp.EnterFullscreen || r.op == kgpui::WindowOp.ExitFullscreen {
        return sdl::configure_flag(f, w, if r.op == kgpui::WindowOp.EnterFullscreen { 1 } else { 0 }) != 0;
    }
    sdl::window_action(f, w) != 0
}
