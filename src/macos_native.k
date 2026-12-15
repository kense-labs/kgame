namespace kwrok;
import kgpui;
import kgpui.macos;
import kgpui.desktop;
import gfx;
import ffi;
import std;

// Native AppKit window, application menus and SDL 3 Metal presentation.
extern ptr fn kw_objc_send4_f64(fp: u64, obj: u64, sel: u64, a: f64, b: f64, c: f64, d: f64) -> u64;
extern ptr fn kw_cf_runloop_in_mode(fp: u64, mode: u64, seconds: f64, ret_after: u8) -> i32;
extern ptr fn kw_sdl_add_watch(fp: u64, filter: u64, userdata: u64) -> u8;
extern ptr fn kw_sdl_rem_watch(fp: u64, filter: u64, userdata: u64);
extern ptr fn kw_sdl_get_size(fp: u64, win: u64, w_out: u64, h_out: u64) -> u8;
extern ptr fn kw_sdl_acquire_swap(fp: u64, cb: u64, win: u64, tex_out: u64, w_out: u64, h_out: u64) -> u8;
extern ptr fn kw_sdl_blit_tex(fp: u64, cb: u64, info: u64);

// Direct bindings to K gfx runtime screen/command-buffer lifecycle for real-time macOS live resize!
extern fn kw_gfx_create_screen(w: i32, h: i32) -> u8 = "gfx_create_screen";
extern fn kw_gfx_cmd() -> u64 = "gfx_cmd";
extern fn kw_gfx_submit() -> u8 = "gfx_submit";
extern fn kw_gfx_texture_slot_of(id: u32) -> u64 = "gfx_texture_slot_of";

var cf_lib: u64 = 0;
var cf_runloop_fn: u64 = 0;
var cf_default_mode: u64 = 0;

var sdl_get_px_fn: u64 = 0;
var sdl_acquire_swap_fn: u64 = 0;
var sdl_blit_tex_fn: u64 = 0;

// Idle sleep that keeps macOS Main CFRunLoop live so Cocoa events and
// Accessibility (VoiceOver / agent-desktop AX IPC) respond in microseconds!
fn macos_idle_pump_runloop(seconds: f64) {
    if cf_runloop_fn == 0 {
        cf_lib = ffi::dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation");
        if cf_lib != 0 {
            cf_runloop_fn = ffi::dlsym(cf_lib, "CFRunLoopRunInMode");
            let mode_sym = ffi::dlsym(cf_lib, "kCFRunLoopDefaultMode");
            if mode_sym != 0 { cf_default_mode = ffi::load_u64(mode_sym); }
        }
    }
    if cf_runloop_fn != 0 && cf_default_mode != 0 {
        let _ = kw_cf_runloop_in_mode(cf_runloop_fn, cf_default_mode, seconds, 0);
    } else {
        sleep_ms((seconds * 1000.0) as! i64);
    }
}

fn macos_window_in_live_resize() -> bool {
    if !macos::load_appkit() { return false; }
    let win = sdl::cocoa_window();
    if win == 0 { return false; }
    macos::get(win, "inLiveResize") != 0
}

fn macos_toggle_zoom() {
    if !macos::load_appkit() { return; }
    let win = sdl::cocoa_window();
    if win == 0 { return; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    macos::set_value(win, "performZoom:", 0);
}

fn macos_install_resize_watch(cb_ptr: u64, userdata: u64) -> bool {
    let add = sdl::symbol("SDL_AddEventWatch");
    if add == 0 || cb_ptr == 0 { return false; }
    kw_sdl_add_watch(add, cb_ptr, userdata) != 0
}

fn macos_remove_resize_watch(cb_ptr: u64, userdata: u64) {
    let rem = sdl::symbol("SDL_RemoveEventWatch");
    if rem != 0 && cb_ptr != 0 {
        kw_sdl_rem_watch(rem, cb_ptr, userdata);
    }
}

fn macos_get_window_pixel_size(sdl_win: u64) -> i32, i32 {
    if sdl_win == 0 { return 0, 0; }
    if sdl_get_px_fn == 0 { sdl_get_px_fn = sdl::symbol("SDL_GetWindowSizeInPixels"); }
    if sdl_get_px_fn == 0 { return 0, 0; }
    var dims:u8[8]=[0;8];
    let mem=ffi::slice_ptr(dims);
    if kw_sdl_get_size(sdl_get_px_fn, sdl_win, mem, mem + 4) == 0 { return 0, 0; }
    return ffi::load_i32(mem), ffi::load_i32(mem + 4);
}

// Blits `gfx.screen` straight into the macOS Metal swapchain inside a live-resize event.
fn macos_present_live_resize_frame(sdl_win: u64, src_w: i32, src_h: i32) -> bool {
    if sdl_win == 0 || src_w <= 0 || src_h <= 0 { return false; }
    if sdl_acquire_swap_fn == 0 { sdl_acquire_swap_fn = sdl::symbol("SDL_WaitAndAcquireGPUSwapchainTexture"); }
    if sdl_blit_tex_fn == 0 { sdl_blit_tex_fn = sdl::symbol("SDL_BlitGPUTexture"); }
    if sdl_acquire_swap_fn == 0 || sdl_blit_tex_fn == 0 { return false; }

    let scr = gfx::screen();
    let slot = kw_gfx_texture_slot_of(scr.id);
    if slot == 0 { return false; }
    let src_tex = ffi::load_u64(slot); // offset 0 of gfx_texture_slot is SDL_GPUTexture*
    if src_tex == 0 { return false; }

    let cb = kw_gfx_cmd();
    if cb == 0 { return false; }

    var info:u8[128]=[0;128];
    let scratch=ffi::slice_ptr(info);

    let swap_ptr_addr = scratch + 96;
    let sw_addr = scratch + 104;
    let sh_addr = scratch + 108;
    if kw_sdl_acquire_swap(sdl_acquire_swap_fn, cb, sdl_win, swap_ptr_addr, sw_addr, sh_addr) == 0 {
        let _ = kw_gfx_submit();
        return false;
    }
    let swap_tex = ffi::load_u64(swap_ptr_addr);
    let sw = ffi::load_u32(sw_addr);
    let sh = ffi::load_u32(sh_addr);
    if swap_tex == 0 || sw == 0 || sh == 0 {
        let _ = kw_gfx_submit();
        return false;
    }

    // Exact arm64 SDL_GPUBlitInfo layout (96 bytes, verified against SDL3/SDL_gpu.h):
    // source (offset 0): texture@0, w@24, h@28
    ffi::store_u64(scratch + 0, src_tex);
    // A drawable may lag the new window by a frame. Anchor the previous
    // pixels at the top left and clear only the uncovered strips. Never
    // rescale text, icons or separators to an unrelated aspect ratio.
    let w=min(sw,src_w as u32);
    let h=min(sh,src_h as u32);
    ffi::store_u32(scratch + 24,w);
    ffi::store_u32(scratch + 28,h);
    // destination (offset 32): texture@32, w@56, h@60
    ffi::store_u64(scratch + 32, swap_tex);
    ffi::store_u32(scratch + 56,w);
    ffi::store_u32(scratch + 60,h);
    if sw>w || sh>h {
        ffi::store_u32(scratch+64,1);
        let bg:f32=if live_app.dark_mode { 24.0/255.0 } else { 1.0 };
        let color:f32[4]=[bg,bg,bg,1.0];
        for i in 0..4 { ffi::store_f32(scratch+68+(4*i) as u64,color[i]); }
    } else { ffi::store_u32(scratch+64,2); }

    kw_sdl_blit_tex(sdl_blit_tex_fn, cb, scratch);
    kw_gfx_submit() != 0
}

fn copy_cstr_ptr(ptr: u64, out: u8[>..]&) {
    out.clear();
    if ptr == 0 { return; }
    var i: u64 = 0;
    while i < 4096 {
        let b = ffi::load_u8(ptr + i);
        if b == 0 { break; }
        out.push(b);
        i++;
    }
}

fn macos_sync_appearance(dark: bool) {
    if !macos::load_appkit() { return; }
    let win = sdl::cocoa_window();
    if win == 0 { return; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);

    // Sync macOS NSAppearance so traffic lights, resize edge, and native dialogs match our theme!
    let app_name = if dark { "NSAppearanceNameDarkAqua" } else { "NSAppearanceNameAqua" };
    let appearance = macos::call(macos::cls("NSAppearance"), "appearanceNamed:", macos::string(app_name));
    if appearance != 0 {
        macos::set_value(win, "setAppearance:", appearance);
    }

    // An effect view behind Metal owns the background of a translucent window.
    if macos::flag0(macos::system.msg,win,macos::selector("isOpaque"))==0 { return; }
    // Keep the colour behind the full-size content view in sync with the sidebar.
    let sel_color = macos::selector("colorWithSRGBRed:green:blue:alpha:");
    let r: f64 = if dark { 28.0 / 255.0 } else { 245.0 / 255.0 };
    let g: f64 = if dark { 28.0 / 255.0 } else { 245.0 / 255.0 };
    let b: f64 = if dark { 28.0 / 255.0 } else { 245.0 / 255.0 };
    let ns_col = kw_objc_send4_f64(macos::system.msg, macos::cls("NSColor"), sel_color, r, g, b, 1.0);
    if ns_col != 0 {
        macos::set_value(win, "setBackgroundColor:", ns_col);
    }
}

struct SidebarMaterial {
    view:u64=0,
    workspace:u64=0,
    reduce_transparency:u64=0,
    high_contrast:u64=0,
    width:f32=0,
}

extern ptr fn kw_insert_below(fp:u64, parent:u64, sel:u64, view:u64, order:i64, sibling:u64);

// AppKit can deliver hits to the background behind an SDL Metal view.
// Leave pointer, wheel and drag input with SDL and the native browser.
export raw "kwork_material_hit" fn material_hit(view:u64, sel:u64, point:macos::NativePoint) -> u64 { 0 }

fn sidebar_material_class() -> u64 {
    let registered=macos::cls("KworkSidebarMaterial");
    if registered!=0 { return registered; }
    let base=macos::cls("NSVisualEffectView");
    let lib=ffi::dlopen("/usr/lib/libobjc.A.dylib");
    if lib==0 { return 0; }
    defer ffi::dlclose(lib);
    let alloc=ffi::dlsym(lib,"objc_allocateClassPair");
    let register=ffi::dlsym(lib,"objc_registerClassPair");
    let add=ffi::dlsym(lib,"class_addMethod");
    let dispose=ffi::dlsym(lib,"objc_disposeClassPair");
    if base==0 || alloc==0 || register==0 || add==0 || dispose==0 { return 0; }
    let t=macos::allocate_class(alloc,base,ffi::slice_ptr("KworkSidebarMaterial\0"),0);
    if t==0 { return 0; }
    if macos::add_method(add,t,macos::selector("hitTest:"),c_fn_ptr(material_hit),ffi::slice_ptr("@@:{CGPoint=dd}\0"))==0 {
        macos::class_operation(dispose,t);
        return 0;
    }
    macos::class_operation(register,t);
    t
}

fn macos_install_sidebar_material(host:desktop::Host&,surface:SidebarMaterial&) -> bool {
    if !host.opened || !macos::load_appkit() { return false; }
    if surface.view!=0 && host.transparent_background { return true; }
    // A reopened host no longer owns the previous native view.
    surface=SidebarMaterial {..};
    let win=sdl::cocoa_window();
    if win==0 { return false; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let content=macos::get(win,"contentView");
    let views=macos::get(content,"subviews");
    let metal=macos::cls("CAMetalLayer");
    if views==0 || metal==0 { return false; }
    for i in (macos::get(views,"count") as i64) {
        let sibling=macos::call(views,"objectAtIndex:",i as u64);
        let layer=macos::get(sibling,"layer");
        if layer==0 || macos::call(layer,"isKindOfClass:",metal)==0 { continue; }
        let t=sidebar_material_class();
        if t==0 { return false; }
        let view=macos::get(t,"new");
        if view==0 { return false; }
        defer macos::notify0(macos::system.msg,view,macos::selector("release"));
        macos::set_value(view,"setHidden:",1);
        macos::set_value(view,"setAccessibilityElement:",0);
        macos::set_value(view,"setMaterial:",7); // NSVisualEffectMaterialSidebar
        macos::set_value(view,"setBlendingMode:",0); // BehindWindow
        macos::set_value(view,"setAutoresizingMask:",16); // height follows content
        kw_insert_below(macos::system.msg,content,macos::selector("addSubview:positioned:relativeTo:"),view,-1,sibling);
        if macos::get(view,"superview")!=content { return false; }
        macos::set_value(win,"setOpaque:",0);
        macos::set_value(win,"setBackgroundColor:",macos::get(macos::cls("NSColor"),"clearColor"));
        macos::set_value(layer,"setOpaque:",0);
        host.enable_transparent_background();
        // The window owns the view for the lifetime of this host.
        surface.view=view;
        surface.workspace=macos::get(macos::cls("NSWorkspace"),"sharedWorkspace");
        surface.reduce_transparency=macos::selector("accessibilityDisplayShouldReduceTransparency");
        surface.high_contrast=macos::selector("accessibilityDisplayShouldIncreaseContrast");
        return true;
    }
    false
}

// Query the current accessibility settings on each redraw without allocating
// selectors in the hot path of a drag.
fn sidebar_reduce_transparency(surface:SidebarMaterial) -> bool {
    let msg=macos::system.msg;
    surface.workspace==0 || macos::flag0(msg,surface.workspace,surface.reduce_transparency)!=0 ||
        macos::flag0(msg,surface.workspace,surface.high_contrast)!=0
}

fn macos_sidebar_material(surface:SidebarMaterial&,width:f32) -> bool {
    if surface.view==0 { return false; }
    let msg=macos::system.msg;
    let w=if width<4 || sidebar_reduce_transparency(surface) { 0.0 } else { width };
    if w==surface.width { return w>0; }
    if w>0 {
        let content=macos::get(surface.view,"superview");
        let bounds=macos::ax_rect(msg,content,macos::selector("bounds"));
        macos::ax_set_rect(msg,surface.view,macos::selector("setFrame:"),macos::AXRect {0,0,w,bounds.h});
    }
    if w==0 || surface.width==0 { macos::set_value(surface.view,"setHidden:",if w==0 { 1 } else { 0 }); }
    surface.width=w;
    w>0
}

fn macos_configure_native_window(dark: bool) -> bool {
    if !macos::load_appkit() { return false; }
    let sdl_win = sdl::single_window();
    if sdl_win != 0 {
        let set_min = sdl::symbol("SDL_SetWindowMinimumSize");
        if set_min != 0 {
            let _ = sdl::configure_pair(set_min, sdl_win, 820, 540);
        }
    }

    let win = sdl::cocoa_window();
    if win == 0 { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);

    // NSWindowStyleMaskFullSizeContentView = 1 << 15 = 32768
    let mask = macos::get(win, "styleMask");
    macos::set_value(win, "setStyleMask:", mask | 32768);
    macos::set_value(win, "setTitlebarAppearsTransparent:", 1);
    macos::set_value(win, "setTitleVisibility:", 1); // NSWindowTitleHidden
    macos::set_value(win, "setMovableByWindowBackground:", 0);

    // Do not let Core Animation stretch the previous drawable while a
    // replacement frame is being composed. Leave sibling WebKit views alone.
    let views=macos::get(macos::get(win,"contentView"),"subviews");
    let metal=macos::cls("CAMetalLayer");
    if metal!=0 {
        for i in (macos::get(views,"count") as i64) {
            let layer=macos::get(macos::call(views,"objectAtIndex:",i as u64),"layer");
            if layer!=0 && macos::call(layer,"isKindOfClass:",metal)!=0 {
                macos::set_value(layer,"setContentsGravity:",macos::string("topLeft"));
            }
        }
    }
    macos_sync_appearance(dark);
    true
}

// Align the actual NSWindow buttons with the sidebar toolbar. AppKit
// relays out these views on resize, and owns their placement in fullscreen.
fn align_window_buttons() {
    let win=sdl::cocoa_window();
    if win==0 || (macos::get(win,"styleMask") & 16384)!=0 { return; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let msg=macos::system.msg;
    for i in 0..3 {
        let button=macos::call(win,"standardWindowButton:",i as u64);
        if button==0 { continue; }
        let parent=macos::get(button,"superview");
        if parent==0 { continue; }
        let region=macos::ax_rect(msg,parent,macos::selector("bounds"));
        let r=macos::ax_rect(msg,button,macos::selector("frame"));
        let cy=if macos::get(parent,"isFlipped")!=0 { 22.0 } else { region.h-22.0 };
        let x=23.0+23.0*i-r.w/2;
        let y=cy-r.h/2;
        if r.w<=0 || r.h<=0 || x<0 || y<0 || region.w<80 || x+r.w>region.w || y+r.h>region.h { continue; }
        if r.x!=x || r.y!=y {
            macos::ax_set_rect(msg,button,macos::selector("setFrame:"),macos::AXRect {x,y,r.w,r.h});
        }
    }
}
fn macos_begin_window_drag() {
    if !macos::load_appkit() { return; }
    let win = sdl::cocoa_window();
    if win == 0 { return; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let ns_app = macos::get(macos::cls("NSApplication"), "sharedApplication");
    if ns_app == 0 { return; }
    let ev = macos::get(ns_app, "currentEvent");
    if ev != 0 {
        macos::set_value(win, "performWindowDragWithEvent:", ev);
    }
}

// Native macOS NSOpenPanel directory picker (`⌘O`)
fn macos_open_folder_panel(out_path: u8[>..]&, title:const u8[:]="Open Repository or Folder", prompt:const u8[:]="Open") -> bool {
    out_path.clear();
    if !macos::load_appkit() { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);

    let panel = macos::get(macos::cls("NSOpenPanel"), "openPanel");
    if panel == 0 { return false; }
    macos::set_value(panel, "setCanChooseFiles:", 0);
    macos::set_value(panel, "setCanChooseDirectories:", 1);
    macos::set_value(panel, "setAllowsMultipleSelection:", 0);
    macos::set_value(panel, "setCanCreateDirectories:", 1);
    macos::set_value(panel, "setTitle:", macos::string(title));
    macos::set_value(panel, "setPrompt:", macos::string(prompt));

    let res = macos::get(panel, "runModal");
    if res != 1 { return false; } // NSModalResponseOK == 1
    let url = macos::get(panel, "URL");
    if url == 0 { return false; }
    let ns_path = macos::get(url, "path");
    if ns_path == 0 { return false; }
    let cstr = macos::get(ns_path, "UTF8String");
    copy_cstr_ptr(cstr, out_path);
    out_path.len > 0
}

let ACT_MENU_UNDO:i64=1981;
let ACT_MENU_REDO:i64=1982;
let ACT_MENU_CUT:i64=1983;
let ACT_MENU_COPY:i64=1984;
let ACT_MENU_SELECT_ALL:i64=1985;

fn macos_edit_action(act:i64) -> bool {
    act>=ACT_MENU_PASTE && act<=ACT_MENU_SELECT_ALL
}

// AppKit and SDL can deliver the same key equivalent. Only synthesize the
// missing presses, in menu order, for the currently visible editor.
fn macos_forward_edits(app:AppState&,tree:kgpui::Tree&,actions:const i64[:],events:gfx::Event[>..<]&) {
    if actions.len==0 || !app.window_focused || app.web_edit_target || app.file_view.open ||
       app.remove_target>=0 || app.permission_menu_open { return; }
    let id=app.active_editor_id;
    let terminal=app.pty_focused && !app.create_modal_open && !app.palette_open &&
        (app.floating_terminal_open || (app.apps_panel_open && app.apps_tab==AppsTab.Terminal));
    if !terminal {
        if id<=ED_NONE || !tree_field_visible(app,id) || app.github_login_open!=(id==ED_GITHUB_TOKEN) ||
           app.model_menu_open!=(id==ED_MODEL_FILTER) || (app.palette_open && id!=ED_SEARCH) { return; }
        let box=element_rect(tree,9200+id);
        if box.w<=0 || box.h<=0 { return; }
    }
    let physical=events.len;
    for i in physical {
        let e=events[i];
        if e.kind==gfx::EVENT_FOCUS_LOST || (e.kind==gfx::EVENT_MOUSE_BUTTON && e.down) { return; }
    }
    for act in actions {
        if !macos_edit_action(act) || (terminal && act!=ACT_MENU_PASTE) { continue; }
        if (id==ED_GITHUB_TOKEN || id==ED_API_KEY) && (act==ACT_MENU_COPY || act==ACT_MENU_CUT) { continue; }
        let key=if act==ACT_MENU_PASTE { "V" } else if act==ACT_MENU_CUT { "X" } else if act==ACT_MENU_COPY { "C" }
            else if act==ACT_MENU_SELECT_ALL { "A" } else { "Z" };
        let sc=gfx::scancode(key) as i32;
        let mods=if act==ACT_MENU_REDO { gfx::MOD_GUI | gfx::MOD_SHIFT } else { gfx::MOD_GUI };
        var duplicate=false;
        for i in physical {
            let e=events[i];
            if e.kind==gfx::EVENT_KEY && e.down && e.scancode==sc &&
               (e.mods & (gfx::MOD_GUI | gfx::MOD_SHIFT | gfx::MOD_CTRL | gfx::MOD_ALT))==mods { duplicate=true; break; }
        }
        if !duplicate { events.push(gfx::Event {kind:gfx::EVENT_KEY,scancode:sc,mods:mods,down:true,..}); }
    }
}

fn macos_install_app_menus(menu_host: macos::MenuHost&, zh: bool) -> bool {
    var bar = kgpui::MenuBar { .. };
    let cmd = kgpui::MenuOptions { modifiers: kgpui::MENU_COMMAND, .. };
    let cmd_shift = kgpui::MenuOptions { modifiers: kgpui::MENU_COMMAND | kgpui::MENU_SHIFT, .. };
    let cmd_alt = kgpui::MenuOptions { modifiers: kgpui::MENU_COMMAND | kgpui::MENU_ALT, .. };

    // App Menu (Kwork)
    let m_app = bar.add_menu(-1, "Kwork");
    let _ = bar.add_menu_action(m_app, tr(zh, "偏好设置与 Provider...", "Settings & Providers..."), ACT_NAV_SETTINGS, ",", cmd);
    let _ = bar.add_separator(m_app);
    let _ = bar.add_services(m_app, tr(zh, "服务", "Services"));

    // File Menu
    let m_file = bar.add_menu(-1, tr(zh, "文件", "File"));
    let _ = bar.add_menu_action(m_file, tr(zh, "打开本地文件夹...", "Open Folder..."), ACT_OPEN_FOLDER, "o", cmd);
    let _ = bar.add_menu_action(m_file, tr(zh, "新建聊天", "New Chat"), ACT_NEW_KAR_SESSION, "n", cmd);
    let _ = bar.add_menu_action(m_file, tr(zh, "新建 Git Worktree...", "New Worktree..."), ACT_OPEN_CREATE_MODAL, "n", cmd_alt);
    let _ = bar.add_menu_action(m_file, tr(zh, "在 IDE 中编辑", "Edit in IDE"), ACT_EDIT_IN_IDE, "n", cmd_shift);
    let _ = bar.add_menu_action(m_file, tr(zh, "新建网页或打开终端", "New Browser Tab or Open Terminal"), ACT_WEB_NEW_TAB, "t", cmd);
    let _ = bar.add_menu_action(m_file, tr(zh, "关闭当前标签", "Close Current Tab"), ACT_CLOSE_CURRENT_TAB, "w", cmd);
    let _ = bar.add_separator(m_file);
    let _ = bar.add_menu_action(m_file, tr(zh, "保存当前代码文件", "Save Code File"), ACT_SAVE_CODE_FILE, "s", cmd);
    let _ = bar.add_menu_action(m_file,tr(zh,"关闭工作树内的文件标签","Close All File Tabs in Worktree"),ACT_CLOSE_EDITORS,"w",cmd_alt);
    let _ = bar.add_menu_action(m_file, tr(zh, "刷新 Git 与工作区", "Refresh Git & Workspace"), ACT_GIT_REFRESH, "", kgpui::MenuOptions { .. });

    // Edit Menu (standard Cocoa responder roles)
    let m_edit = bar.add_menu(-1, tr(zh, "编辑", "Edit"));
    let _ = bar.add_menu_action(m_edit, tr(zh, "撤销", "Undo"), ACT_MENU_UNDO, "z", kgpui::MenuOptions { role: kgpui::MenuRole.Undo, modifiers: kgpui::MENU_COMMAND, .. });
    let _ = bar.add_menu_action(m_edit, tr(zh, "重做", "Redo"), ACT_MENU_REDO, "Z", kgpui::MenuOptions { role: kgpui::MenuRole.Redo, modifiers: kgpui::MENU_COMMAND | kgpui::MENU_SHIFT, .. });
    let _ = bar.add_separator(m_edit);
    let _ = bar.add_menu_action(m_edit, tr(zh, "剪切", "Cut"), ACT_MENU_CUT, "x", kgpui::MenuOptions { role: kgpui::MenuRole.Cut, modifiers: kgpui::MENU_COMMAND, .. });
    let _ = bar.add_menu_action(m_edit, tr(zh, "拷贝", "Copy"), ACT_MENU_COPY, "c", kgpui::MenuOptions { role: kgpui::MenuRole.Copy, modifiers: kgpui::MENU_COMMAND, .. });
    let _ = bar.add_menu_action(m_edit, tr(zh, "粘贴", "Paste"), ACT_MENU_PASTE, "v", kgpui::MenuOptions { role: kgpui::MenuRole.Paste, modifiers: kgpui::MENU_COMMAND, .. });
    let _ = bar.add_menu_action(m_edit, tr(zh, "全选", "Select All"), ACT_MENU_SELECT_ALL, "a", kgpui::MenuOptions { role: kgpui::MenuRole.SelectAll, modifiers: kgpui::MENU_COMMAND, .. });

    let _ = bar.add_separator(m_edit);
    let _ = bar.add_menu_action(m_edit,tr(zh,"查找","Find"),ACT_FIND,"f",cmd);
    let _ = bar.add_menu_action(m_edit,tr(zh,"查找与替换","Find and Replace"),ACT_FIND_REPLACE,"f",cmd_alt);
    let _ = bar.add_menu_action(m_edit,tr(zh,"查找下一个","Find Next"),ACT_FIND_NEXT,"g",cmd);
    let _ = bar.add_menu_action(m_edit,tr(zh,"查找上一个","Find Previous"),ACT_FIND_PREV,"g",cmd_shift);

    // View Menu
    let m_view = bar.add_menu(-1, tr(zh, "视图", "View"));
    let _ = bar.add_menu_action(m_view, tr(zh, "快速打开文件…", "Quick Open…"), ACT_QUICK_OPEN, "p", cmd);
    let _ = bar.add_menu_action(m_view, tr(zh, "跳转工作区…", "Jump to Workspace…"), ACT_JUMP, "j", cmd);
    let _ = bar.add_menu_action(m_view, tr(zh, "命令面板...", "Command Palette..."), ACT_OPEN_PALETTE, "k", cmd);
    let _ = bar.add_separator(m_view);
    let _ = bar.add_menu_action(m_view, tr(zh, "显示 / 隐藏侧边栏", "Show / Hide Sidebar"), ACT_TOGGLE_SIDEBAR, "b", cmd);
    let _ = bar.add_menu_action(m_view, tr(zh, "显示 / 隐藏应用面板", "Show / Hide Apps"), ACT_APPS_TOGGLE, "b", cmd_alt);
    let _ = bar.add_separator(m_view);
    let _ = bar.add_menu_action(m_view, tr(zh, "向右拆分", "Split Right"), ACT_SPLIT_FOCUSED_RIGHT, "d", cmd);
    let _ = bar.add_menu_action(m_view, tr(zh, "向下拆分", "Split Down"), ACT_SPLIT_FOCUSED_DOWN, "d", cmd_shift);
    let _ = bar.add_menu_action(m_view, tr(zh, "合并到相邻面板", "Merge into Adjacent Pane"), ACT_JOIN_PANE, "", kgpui::MenuOptions { .. });
    let _ = bar.add_separator(m_view);
    let _ = bar.add_menu_action(m_view, tr(zh, "单栏聚焦视图", "Single Pane"), ACT_SPLIT_SINGLE, "1", cmd);
    let _ = bar.add_menu_action(m_view, tr(zh, "左右双栏分屏", "Split Horizontal"), ACT_SPLIT_H, "2", cmd);
    let _ = bar.add_menu_action(m_view, tr(zh, "上下双栏分屏", "Split Vertical"), ACT_SPLIT_V, "3", cmd);
    let _ = bar.add_separator(m_view);
    let _ = bar.add_menu_action(m_view, tr(zh, "切换深色 / 浅色主题", "Toggle Dark / Light Theme"), ACT_TOGGLE_THEME, "", kgpui::MenuOptions { .. });
    let _ = bar.add_menu_action(m_view, tr(zh, "切换中文 / English", "Switch English / 中文"), ACT_TOGGLE_LANG, "", kgpui::MenuOptions { .. });

    let browser=bar.add_menu(-1,tr(zh,"浏览器","Browser"));
    let _=bar.add_menu_action(browser,tr(zh,"打开内置浏览器","Open Browser App"),ACT_APPS_SELECT_BASE + 4,"",kgpui::MenuOptions { .. });
    let _=bar.add_menu_action(browser,tr(zh,"重新打开关闭的网页","Reopen Closed Browser Tab"),ACT_WEB_REOPEN,"t",cmd_shift);
    let _=bar.add_separator(browser);
    let _=bar.add_menu_action(browser,tr(zh,"选中地址栏","Focus Address Bar"),ACT_WEB_LOCATION,"l",cmd);
    let _=bar.add_menu_action(browser,tr(zh,"后退","Back"),ACT_WEB_BACK,"[",cmd);
    let _=bar.add_menu_action(browser,tr(zh,"前进","Forward"),ACT_WEB_FORWARD,"]",cmd);
    let _=bar.add_menu_action(browser,tr(zh,"刷新网页或工作区","Reload Page or Workspace"),ACT_WEB_RELOAD,"r",cmd);
    let _=bar.add_menu_action(browser,tr(zh,"强制刷新","Reload from Origin"),ACT_WEB_HARD,"r",cmd_shift);
    let _=bar.add_separator(browser);
    let _=bar.add_menu_action(browser,tr(zh,"放大网页","Zoom In"),web_button(0,WEB_ZOOM_IN),"=",cmd);
    let _=bar.add_menu_action(browser,tr(zh,"缩小网页","Zoom Out"),web_button(0,WEB_ZOOM_OUT),"-",cmd);
    let _=bar.add_menu_action(browser,tr(zh,"实际大小","Actual Size"),web_button(0,WEB_RESET),"0",cmd);
    // Terminal Menu
    let m_term = bar.add_menu(-1, tr(zh, "终端", "Terminal"));
    let _ = bar.add_menu_action(m_term,tr(zh,"新建终端标签页","New Terminal Tab"),ACT_NEW_TERMINAL,"",kgpui::MenuOptions { .. });
    let _ = bar.add_menu_action(m_term,tr(zh,"终端向右分屏","Split Terminal Right"),ACT_TERM_RIGHT,"",kgpui::MenuOptions {..});
    let _ = bar.add_menu_action(m_term,tr(zh,"终端向下分屏","Split Terminal Down"),ACT_TERM_DOWN,"",kgpui::MenuOptions {..});
    let _ = bar.add_menu_action(m_term, tr(zh, "切换底部悬浮 PTY 终端", "Toggle Floating PTY Drawer"), ACT_TOGGLE_FLOATING_TERM, "a", cmd_alt);
    let _ = bar.add_menu_action(m_term, tr(zh, "清空终端屏幕", "Clear Terminal"), ACT_CLEAR_TERM, "", kgpui::MenuOptions { .. });
    let _ = bar.add_menu_action(m_term, tr(zh, "重启交互式 zsh 会话", "Restart Interactive zsh"), ACT_RESTART_PTY, "", kgpui::MenuOptions { .. });

    menu_host.install(bar)
}
