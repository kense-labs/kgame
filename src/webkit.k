namespace kgame;
import kgpui;
import kgpui.desktop;
import kgpui.macos;
import ffi;
import std;
import math;

// WebKit is loaded only when a document is actually opened. All native
// views are owned by their tabs and attached on AppKit's main thread.
extern ptr fn web_init(fp:u64, obj:u64, sel:u64, rect:macos::AXRect, config:u64) -> u64;
extern ptr fn web_script_init(fp:u64, obj:u64, sel:u64, src:u64, time:i64, main_only:i8) -> u64;
extern ptr fn web_scale(fp:u64, obj:u64, sel:u64, value:f64);
extern ptr fn web_decision(fp:u64, handler:u64, policy:i64);
extern ptr fn web_hit_native(fp:u64, view:u64, sel:u64, point:macos::NativePoint) -> u64;
var web_library:u64=0;
var web_delegate:u64=0;
var web_class:u64=0;
var web_hit_parent:u64=0;

// AppKit passes hitTest: a point in the superview's coordinates. Keep the
// divider's grab margin in SDL even where it overlaps the native page.
struct WebDividerCapture {
    view:u64=0,
    dragging:bool=false,
    capturing:bool=false,
    frozen:bool=false,
    left:f64=0,
    right:f64=0,
    console_left:f64=0,
    console_right:f64=0,
}
var web_divider=WebDividerCapture {..};

export raw "kgame_web_hit_test" fn web_hit_test(view:u64, sel:u64, point:macos::NativePoint) -> u64 {
    if view==web_divider.view && (web_divider.dragging || web_divider.capturing || web_divider.frozen ||
       (point.x>=web_divider.left && point.x<web_divider.right) ||
       (point.x>=web_divider.console_left && point.x<web_divider.console_right)) { return 0; }
    web_hit_native(web_hit_parent,view,sel,point)
}

// Only kgame's own browser views override hitTest:. Ordinary clicks and
// scrolling go straight to WKWebView, including in full-screen mode.
fn web_view_class(lib:u64, alloc:u64, register:u64, add:u64) -> u64 {
    let base=macos::cls("WKWebView");
    let imp=ffi::dlsym(lib,"class_getMethodImplementation");
    let dispose=ffi::dlsym(lib,"objc_disposeClassPair");
    if imp==0 || dispose==0 { return base; }
    let hit=macos::selector("hitTest:");
    web_hit_parent=macos::send0(imp,base,hit);
    if web_hit_parent==0 { return base; }
    let t=macos::allocate_class(alloc,base,ffi::slice_ptr("KgameBrowserViewV1\0"),0);
    if t==0 { return base; }
    if macos::add_method(add,t,hit,c_fn_ptr(web_hit_test),ffi::slice_ptr("@@:{CGPoint=dd}\0"))==0 {
        macos::class_operation(dispose,t);
        return base;
    }
    macos::class_operation(register,t);
    t
}

struct WebGrant { view:u64, file:u64 }
var web_grants:WebGrant[>..<]=[];

fn web_revoke(view:u64) {
    for i in web_grants.len {
        if web_grants[i].view!=view { continue; }
        let _=macos::get(web_grants[i].file,"release");
        web_grants[i]=web_grants[web_grants.len-1];
        let _=web_grants.pop();
        return;
    }
}
struct WebEvent {
    view:u64,
    navigation:u64,
    code:i64,
}
var web_events:WebEvent[>..<]=[];
struct WebOpen { view:u64, url:u64 }
var web_opens:WebOpen[>..<]=[];

export raw "kgame_web_failure" fn web_failure(sender:u64, selector:u64, view:u64, nav:u64, error:u64) {
    let code=macos::get(error,"code") as! i64;
    if code != -999 { web_events.push(WebEvent {view,nav,code}); }
}

export raw "kgame_web_finish" fn web_finish(sender:u64, selector:u64, view:u64, nav:u64) {
    web_events.push(WebEvent {view,nav,0});
}

fn web_string(ns:u64) -> u8[>..] {
    var bytes:u8[>..]=[];
    if ns!=0 { copy_cstr_ptr(macos::get(ns,"UTF8String"),bytes); }
    if !kgpui::valid_utf8(bytes) { bytes.clear(); }
    bytes
}

// Only normal web pages and file previews explicitly loaded by kgame may
// navigate. Opening a link never invokes an external protocol handler.
export raw "kgame_web_policy" fn web_policy(sender:u64, selector:u64, view:u64, action:u64, handler:u64) {
    let request=macos::get(action,"request");
    let url=macos::get(request,"URL");
    let scheme=web_string(macos::get(url,"scheme"));
    let web=(str_eq(scheme,"http") || str_eq(scheme,"https")) && macos::get(url,"user")==0 && macos::get(url,"password")==0;
    var file=false;
    if str_eq(scheme,"file") {
        for grant in web_grants {
            if grant.view==view && macos::flag1(macos::system.msg,url,macos::selector("isEqual:"),grant.file)!=0 { file=true; break; }
        }
    }
    let target=macos::get(action,"targetFrame");
    let child=target!=0 && !web_flag(target,"isMainFrame");
    let allow=web || file || (child && (str_eq(scheme,"about") || str_eq(scheme,"blob")));
    let new_window=macos::get(action,"targetFrame")==0;
    let redirect=web && new_window && macos::get(action,"navigationType")==0;
    if redirect && web_opens.len<16 { web_opens.push(WebOpen {view,macos::get(url,"retain")}); }
    web_decision(ffi::load_u64(handler+16),handler,if allow && !new_window { 1 } else { 0 });

}

fn web_prepare() -> bool {
    if web_delegate!=0 { return true; }
    if !macos::load_appkit() { return false; }
    if web_library==0 { web_library=ffi::dlopen("/System/Library/Frameworks/WebKit.framework/WebKit"); }
    if web_library==0 || macos::cls("WKWebView")==0 { return false; }
    let lib=ffi::dlopen("/usr/lib/libobjc.A.dylib");
    if lib==0 { return false; }
    defer ffi::dlclose(lib);
    let alloc=ffi::dlsym(lib,"objc_allocateClassPair");
    let register=ffi::dlsym(lib,"objc_registerClassPair");
    let add=ffi::dlsym(lib,"class_addMethod");
    if alloc==0 || register==0 || add==0 { return false; }
    let t=macos::allocate_class(alloc,macos::cls("NSObject"),ffi::slice_ptr("KgameNavigationV1\0"),0);
    if t==0 { return false; }
    for name in ["webView:didFailNavigation:withError:","webView:didFailProvisionalNavigation:withError:"] {
        if macos::add_method(add,t,macos::selector(name),c_fn_ptr(web_failure),ffi::slice_ptr("v@:@@@\0"))==0 { return false; }
    }
    if macos::add_method(add,t,macos::selector("webView:didFinishNavigation:"),c_fn_ptr(web_finish),ffi::slice_ptr("v@:@@\0"))==0 ||
       macos::add_method(add,t,macos::selector("webView:decidePolicyForNavigationAction:decisionHandler:"),c_fn_ptr(web_policy),ffi::slice_ptr("v@:@@@?\0"))==0 { return false; }
    macos::class_operation(register,t);
    web_delegate=macos::get(t,"new");
    web_class=web_view_class(lib,alloc,register,add);
    web_delegate!=0
}

fn web_flag(view:u64, selector:const u8[:]) -> bool {
    macos::flag0(macos::system.msg,view,macos::selector(selector))!=0
}

fn web_create(app:AppState&, i:i64, content:u64) -> bool {
    if !web_prepare() || content==0 { return false; }
    let owner=app.web_tabs[i].owner;
    var store:u64=0;
    for profile in app.web_profiles { if profile.owner==owner { store=profile.store; break; } }
    if store==0 {
        store=macos::get(macos::get(macos::cls("WKWebsiteDataStore"),"nonPersistentDataStore"),"retain");
        if store==0 { return false; }
        app.web_profiles.push(WebProfile {owner,store});
    }
    let config=macos::get(macos::cls("WKWebViewConfiguration"),"new");
    defer macos::notify0(macos::system.msg,config,macos::selector("release"));
    macos::set_value(config,"setWebsiteDataStore:",store);
    // Inject zero-dependency DOM / Console / Network probe at document start
    let ucc=macos::get(config,"userContentController");
    let script_cls=macos::cls("WKUserScript");
    if ucc!=0 && script_cls!=0 {
        let alloc_sc=macos::get(script_cls,"alloc");
        let sc=web_script_init(macos::system.msg,alloc_sc,macos::selector("initWithSource:injectionTime:forMainFrameOnly:"),
            macos::string(web_probe_bootstrap_js()),0,1);
        if sc!=0 {
            macos::set_value(ucc,"addUserScript:",sc);
            let _=macos::get(sc,"release");
        }
    }
    let view=web_init(macos::system.msg,macos::get(web_class,"alloc"),macos::selector("initWithFrame:configuration:"),
        macos::AXRect {0,0,320,240},config);
    if view==0 { return false; }
    app.web_tabs[i].view=view;
    macos::set_value(view,"setNavigationDelegate:",web_delegate);
    macos::set_value(view,"setAllowsBackForwardNavigationGestures:",1);
    if macos::flag1(macos::system.msg,view,macos::selector("respondsToSelector:"),macos::selector("setInspectable:"))!=0 {
        macos::set_value(view,"setInspectable:",1);
    }
    macos::set_value(view,"setHidden:",1);
    macos::set_value(content,"addSubview:",view);
    true
}

fn web_dispose(view:u64) {
    if view==0 { return; }
    if web_divider.view==view { web_divider=WebDividerCapture {..}; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    web_revoke(view);
    for i in web_opens.len { if web_opens[i].view==view { web_opens[i].view=0; } }
    for i in web_events.len { if web_events[i].view==view { web_events[i].view=0; } }
    macos::set_value(view,"setNavigationDelegate:",0);
    let _=macos::get(view,"stopLoading");
    let _=macos::get(view,"removeFromSuperview");
    let _=macos::get(view,"release");
}

fn web_has_focus(view:u64, win:u64) -> bool {
    let first=macos::get(win,"firstResponder");
    if first==0 || view==0 { return false; }
    if first==view { return true; }
    macos::flag1(macos::system.msg,first,macos::selector("isKindOfClass:"),macos::cls("NSView"))!=0 &&
        macos::flag1(macos::system.msg,first,macos::selector("isDescendantOf:"),view)!=0
}

fn web_display_url(view:u64) -> u8[>..] {
    let url=macos::get(view,"URL");
    if macos::get(url,"user")!=0 || macos::get(url,"password")!=0 { return str(""); }
    if web_flag(url,"isFileURL") { return web_string(macos::get(url,"path")); }
    web_string(macos::get(url,"absoluteString"))
}

fn web_load(page:WebTab&, root:const u8[:], text:const u8[:]) {
    page.pending=false;
    page.failed=false;
    let view=page.view;

    var nav:u64=0;
    if web_http(text) {
        let url=macos::call(macos::cls("NSURL"),"URLWithString:",macos::string(text));
        if url!=0 && macos::get(url,"host")!=0 && macos::get(url,"user")==0 && macos::get(url,"password")==0 {
            let request=macos::call(macos::cls("NSURLRequest"),"requestWithURL:",url);
            if request!=0 { nav=macos::call(view,"loadRequest:",request); }
        }
    } else if web_html(text) && document_path_ok(root,text) {
        let url=macos::call(macos::cls("NSURL"),"fileURLWithPath:",macos::string(str(root,"/",text)));
        web_revoke(view);
        web_grants.push(WebGrant {view,macos::get(url,"retain")});
        nav=macos::pair(view,"loadFileURL:allowingReadAccessToURL:",url,url);
    }
    page.navigation=nav;
    page.loading=nav!=0;
    page.failed=nav==0;
}

fn web_divider_drag(app:AppState&) -> bool {
    let d=app.drag_target;
    d==DragTarget.LeftSidebar || d==DragTarget.RightSidebar || d==DragTarget.PaneCut ||
        d==DragTarget.TerminalCut || d==DragTarget.ReviewTree || d==DragTarget.WebConsole
}

fn web_blocked(app:AppState&) -> bool {
    active_choice_menu(app)!=0 || app.motion.cur_github_modal>0.02 || grok_pop.motion.value>0.001 ||
    app.top_view!=TopView.Workspace || app.create_modal_open || app.remove_target>=0 || app.palette_open ||
    app.review.options>=0 || app.floating_terminal_open ||
    app.tab_drag.phase==kgpui::DragPhase.Active || app.drag_target==DragTarget.Picture ||
    app.motion.cur_palette_modal>0.02 || app.motion.cur_floating_drawer>0.02 || app.motion.cur_create_modal>0.02 ||
    app.motion.cur_model_pop>0.02 || app.motion.cur_perm_pop>0.02
}

fn layout_web(app:AppState&, tree:kgpui::Tree&) {
    if !app.web_enabled || app.web_tabs.len==0 || !macos::load_appkit() { return; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let win=sdl::cocoa_window();
    let content=macos::get(win,"contentView");
    if content==0 { return; }
    let bounds=macos::ax_rect(macos::system.msg,content,macos::selector("bounds"));
    let flipped=web_flag(content,"isFlipped");
    let blocked=web_blocked(app);
    let dragging=web_divider_drag(app);
    let divider=element_rect(tree,ID_DIV_RIGHT);
    let history=element_rect(tree,WEB_HISTORY_POPUP);
    for i in app.web_tabs.len {
        let id=app.web_tabs[i].tab;
        let r=element_rect(tree,WEB_NODE+id);
        // Native views paint above KGPUI. Let the cached page show through
        // only when history suggestions actually overlap this web view.
        let overlap=kgpui::intersection(r,history);
        let covered=app.web_editing==id && overlap.w>0 && overlap.h>0;
        // Snapshot callbacks can arrive after the tree was built. Keep the
        // inert page in place until the matching image is in the layout,
        // including when animations are disabled.
        let d=app.web_tabs[i].design;
        let k=design_frame(d);
        let annotating=d.active && !d.interact && !blocked && !covered && current_web(app)==i &&
            app.web_tabs[i].owner==app.active_worktree_id && web_class!=macos::cls("WKWebView");
        let capturing=annotating && !d.queue && !dragging && app.web_tabs[i].visible &&
            k>=0 && r.w>1 && r.h>1 && abs(r.w-app.web_tabs[i].frame_w)<1 && abs(r.h-app.web_tabs[i].frame_h)<1 &&
            element_rect(tree,design_asset(d.frames[k].serial)).w<=0;
        let show= !blocked && !covered && (!app.web_tabs[i].design.active || app.web_tabs[i].design.interact || capturing) && app.web_tabs[i].owner==app.active_worktree_id &&
            r.w>1 && r.h>1 && app.web_tabs[i].url.len>0;
        if show && app.web_tabs[i].view==0 && !app.web_tabs[i].failed {
            if !web_create(app,i,content) { app.web_tabs[i].failed=true; app.web_dirty=true; continue; }
        }
        let view=app.web_tabs[i].view;
        if view==0 { continue; }
        // Refresh once before the overlay hides a scrolled or resized page.
        if covered && app.web_tabs[i].visible && app.web_tabs[i].shot_serial==0 {
            let _=web_snapshot(app.web_tabs[i]);
        }
        if show {
            web_divider=WebDividerCapture {view:view,dragging:dragging,capturing:capturing,..};
            if divider.w>0 && divider.h>0 {
                web_divider.left=divider.x-5.0;
                web_divider.right=divider.x+divider.w+5.0;
            }
            let split=element_rect(tree,ID_DIV_WEB_CONSOLE);
            if split.w>0 && split.h>0 {
                web_divider.console_left=split.x-5.0;
                web_divider.console_right=split.x+split.w+5.0;
            }
            let rp=app.web_tabs[i].responsive;
            let scale:f32=if rp.active { web_responsive_layout(app.web_tabs[i],rp.room_w,rp.room_h).scale } else { app.web_tabs[i].zoom/100.0 };
            let zoomed=scale>0 && scale!=app.web_tabs[i].applied_scale;
            if zoomed {
                web_scale(macos::system.msg,view,macos::selector("setPageZoom:"),scale);
                app.web_tabs[i].applied_scale=scale;
            }
            if zoomed || !app.web_tabs[i].visible || r.w!=app.web_tabs[i].frame_w || r.h!=app.web_tabs[i].frame_h {
                app.web_tabs[i].frame_w=r.w;
                app.web_tabs[i].frame_h=r.h;
                app.web_tabs[i].snapshot_due=app.motion.now_ms+200;
            }
            let y=if flipped { r.y as f64 } else { bounds.h-r.y-r.h };
            macos::ax_set_rect(macos::system.msg,view,macos::selector("setFrame:"),macos::AXRect { r.x,y,r.w,r.h });
            if app.web_tabs[i].pending {
                web_load(app.web_tabs[i],active_worktree_dir(app),app.txt(app.web_tabs[i].url));
                app.web_dirty=true;
            }
        }
        let visible=show && !app.web_tabs[i].failed;
        // Hiding WKWebView tells sites the page went into the background.
        // Switch only the native pixels and hit testing for annotation. Tab
        // switches and actual overlays still hide the view as usual.
        let mounted=app.web_tabs[i].visible || app.web_tabs[i].underlay;
        let underlay=annotating && !visible && mounted && !app.web_tabs[i].failed;
        if underlay {
            web_divider=WebDividerCapture {view:view,frozen:true,..};
        } else if !visible && web_divider.view==view { web_divider=WebDividerCapture {..}; }
        let apps_browser = app.apps_panel_open && app.apps_tab == AppsTab.Browser;
        if web_has_focus(view,win) && (!visible || capturing || app.active_editor_id!=ED_NONE || (active_tab_id_for_group(app,app.focused_group)!=id && !apps_browser)) {
            let _=macos::call(win,"makeFirstResponder:",content);
        }
        if !visible && (app.web_tabs[i].design.active || page_out_of_view(app,i,r)) {
            if app.web_tabs[i].snapshot>0 { app.web_retired.push(WEB_NODE+id); }
            app.web_tabs[i].snapshot=0;
            app.web_tabs[i].shot_serial=0;
        }
        if underlay!=app.web_tabs[i].underlay {
            web_scale(macos::system.msg,view,macos::selector("setAlphaValue:"),if underlay { 0.0 } else { 1.0 });
            app.web_tabs[i].underlay=underlay;
        }
        if (visible || underlay)!=mounted {
            macos::set_value(view,"setHidden:",if visible { 0 } else { 1 });
            if visible { macos::set_value(view,"setNeedsDisplay:",1); }
        }
        if visible!=app.web_tabs[i].visible {
            app.web_tabs[i].visible=visible;
            app.web_dirty=true;
        }
    }
}

fn web_native_action(page:WebTab&, act:i64, now:i64) {
    let view=page.view;
    if act==WEB_ZOOM_IN || act==WEB_ZOOM_OUT || act==WEB_RESET {
        if page.responsive.active { return; }
        page.zoom=if act==WEB_RESET { 100 } else { clamp(page.zoom+(if act==WEB_ZOOM_IN { 10 } else { -10 }),50,200) };
        let scale:f32=page.zoom/100.0;
        if view!=0 && page.applied_scale!=scale {
            web_scale(macos::system.msg,view,macos::selector("setPageZoom:"),scale);
            page.applied_scale=scale;
            // Page zoom changes the backing image without changing the
            // native frame. Coalesce repeated shortcuts with live resize.
            page.snapshot_due=now+200;
        }
        return;
    }
    if view==0 { return; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    if act==WEB_STOP { let _=macos::get(view,"stopLoading"); page.loading=false; return; }
    if act!=WEB_BACK && act!=WEB_FORWARD && act!=WEB_HARD && act!=WEB_RELOAD { return; }
    let command=if act==WEB_BACK { "goBack" } else if act==WEB_FORWARD { "goForward" }
        else if act==WEB_HARD { "reloadFromOrigin" } else { "reload" };
    let nav=macos::get(view,command);
    if nav!=0 { web_probe_reset(page); page.navigation=nav; page.loading=true; page.failed=false; }
}

fn poll_web(app:AppState&, now:i64) -> bool {
    if !app.web_enabled || !macos::load_appkit() { return false; }
    var changed=web_option_poll(app,now) || app.web_dirty;
    app.web_dirty=false;
    if app.web_tabs.len==0 && web_opens.len==0 { web_events.clear(); return changed; }
    if !changed && web_events.len==0 && web_opens.len==0 && now<app.web_check { return false; }
    app.web_check=now+70;
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    // Do not mutate the tab list while WebKit is inside a policy callback.
    for link in web_opens {
        var group:i64 = -1;
        for page in app.web_tabs {
            if link.view==0 || page.view!=link.view || page.owner!=app.active_worktree_id || !page.visible { continue; }
            let ti=find_tab_idx(app,page.tab);
            if ti>=0 { group=app.tabs[ti].group; }
        }
        let url=web_string(macos::get(link.url,"absoluteString"));
        let _=macos::get(link.url,"release");
        if group>=0 && web_http(url) && !web_blocked(app) { let _=web_new(app,group,url,now); changed=true; }
    }
    web_opens.clear();
    for i in app.web_tabs.len {
        let page=app.web_tabs[i];
        let view=page.view;
        if view==0 || page.pending { continue; }
        var finished=false;
        for event in web_events {
            if event.view!=view { continue; }
            if page.loading && event.navigation!=page.navigation && web_flag(view,"isLoading") { continue; }
            app.web_tabs[i].failed=event.code!=0;
            finished=event.code==0;
            changed=true;
        }
        let loading=web_flag(view,"isLoading");
        let back=web_flag(view,"canGoBack");
        let forward=web_flag(view,"canGoForward");
        if loading!=page.loading || back!=page.back || forward!=page.forward { changed=true; }
        if loading && !page.loading { web_probe_reset(app.web_tabs[i]); }
        app.web_tabs[i].loading=loading;
        app.web_tabs[i].back=back;
        app.web_tabs[i].forward=forward;
        if page.design.request>0 && (loading || finished || app.web_tabs[i].failed || now>=page.design.capture_deadline) {
            if loading || finished { web_design_redirect(app,i,now); }
            else { web_design_failed(app,i); }
            changed=true;
        }
        if loading || app.web_tabs[i].failed { continue; }
        let raw=web_display_url(view);
        let wi=find_worktree_idx(app,page.owner);
        if wi<0 { continue; }
        let base=str(app.txt(app.worktrees[wi].path),"/");
        let url=if str_starts_with(raw,base) { raw[base.len..] } else { raw[..] };
        if url.len>0 && (web_http(url) || web_html(url)) && !str_eq(app.txt(page.url),url) {
            if app.web_tabs[i].design.request>0 { web_design_redirect(app,i,now); }
            web_probe_reset(app.web_tabs[i]);
            app.web_tabs[i].url=app.put_txt(url);
            if app.web_editing!=page.tab || page.design.editing { app.web_tabs[i].draft=app.web_tabs[i].url; }
            changed=true;
            finished=true;
        }
        // Refresh only the backing image used while a popup covers WebKit.
        // Live resize itself always uses the native view.
        if page.visible && page.snapshot_due>0 && now>=page.snapshot_due && !web_divider_drag(app) &&
           !web_blocked(app) && page.shot_serial==0 && !finished {
            app.web_tabs[i].snapshot_due=0;
            let _=web_snapshot(app.web_tabs[i]);
        }
        if finished && page.responsive.active && page.responsive.xray { web_responsive_xray(app.web_tabs[i]); }
        web_console_tick(app.web_tabs[i],now);
        let title=web_string(macos::get(view,"title"));
        let ti=find_tab_idx(app,page.tab);
        if ti>=0 && title.len>0 && title.len<512 && !str_eq(title,app.txt(app.tabs[ti].title)) {
            app.tabs[ti].title=app.put_txt(title);
            changed=true;
        }
        if finished {
            web_visit(app,i);
            if app.web_tabs[i].visible {
                app.web_tabs[i].snapshot_due=0;
                let _=web_snapshot(app.web_tabs[i]);
            }
            let _=web_eval_js(app.web_tabs[i], WEB_PROBE_DIAG, web_probe_collect_diag_js());
        }
    }
    web_events.clear();
    for i in app.web_tabs.len {
        if app.web_tabs[i].design.active && web_design_poll(app,i,now) { changed=true; }
    }
    changed
}

// WebKit copies the stack block for asynchronous delivery.
// The captured fields are numeric IDs only. A late callback can never
// dereference an AppState, a tab slot or an already-released NSView.
extern ptr fn web_find_native(fp:u64, obj:u64, sel:u64, query:u64, config:u64, handler:u64);
var web_description:u64=0;
var web_stack_class:u64=0;
var web_serial:i64=0;
struct WebResponse { id:i64, serial:i64, found:bool, image:u64, js_str:u64 }
var web_results:WebResponse[>..<]=[];

fn web_handler(storage:u8[:], invoke:u64, id:i64, serial:i64) -> u64 {
    if web_description==0 {
        web_stack_class=sdl::symbol("_NSConcreteStackBlock");
        if web_stack_class==0 { return 0; }
        web_description=ffi::alloc(16);
        if web_description==0 { return 0; }
        ffi::store_u64(web_description,0);
        ffi::store_u64(web_description+8,48);
    }
    let p=ffi::slice_ptr(storage);
    ffi::store_u64(p,web_stack_class);
    ffi::store_u64(p+8,0);
    ffi::store_u64(p+16,invoke);
    ffi::store_u64(p+24,web_description);
    ffi::store_u64(p+32,id as u64);
    ffi::store_u64(p+40,serial as u64);
    p
}

export raw "kgame_web_found" fn web_found(callback:u64, result:u64) {
    web_results.push(WebResponse { ffi::load_u64(callback+32) as! i64,ffi::load_u64(callback+40) as! i64,web_flag(result,"matchFound"),0,0 });
}

export raw "kgame_web_bitmap" fn web_bitmap(callback:u64, image:u64, error:u64) {
    web_results.push(WebResponse { ffi::load_u64(callback+32) as! i64,ffi::load_u64(callback+40) as! i64,false,macos::get(image,"retain"),0 });
}

export raw "kgame_web_js_done" fn web_js_done(callback:u64, result:u64, error:u64) {
    var retained: u64 = 0;
    if error == 0 && result != 0 && macos::flag1(macos::system.msg, result, macos::selector("isKindOfClass:"), macos::cls("NSString")) != 0 {
        retained = macos::get(result, "retain");
    }
    web_results.push(WebResponse { ffi::load_u64(callback+32) as! i64, ffi::load_u64(callback+40) as! i64, false, 0, retained });
}

fn web_eval_js(page: WebTab&, kind: i64, js: const u8[:]) -> bool {
    if page.view == 0 || js.len == 0 { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    var storage: u8[48] = [0; 48];
    web_serial++;
    let handler = web_handler(storage, c_fn_ptr(web_js_done), page.tab, web_serial);
    if handler == 0 { return false; }
    if kind==DESIGN_DOM { page.design.lookup=web_serial; }
    else if kind == WEB_PROBE_DOM { page.probe.dom_serial = web_serial; }
    else if kind==WEB_PROBE_CONSOLE { page.probe.console_serial=web_serial; }
    else { page.probe.diag_serial = web_serial; }
    let _ = macos::pair(page.view, "evaluateJavaScript:completionHandler:", macos::string(js), handler);
    true
}

fn web_find_text(page:WebTab&, text:const u8[:], reverse:bool) -> bool {
    if page.view==0 || text.len==0 { return false; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    var storage:u8[48]=[0;48];
    web_serial++;
    let handler=web_handler(storage,c_fn_ptr(web_found),page.tab,web_serial);
    if handler==0 { return false; }
    let config=macos::get(macos::cls("WKFindConfiguration"),"new");
    macos::set_value(config,"setBackwards:",if reverse { 1 } else { 0 });
    macos::set_value(config,"setWraps:",1);
    page.find_serial=web_serial;
    page.found=0;
    web_find_native(macos::system.msg,page.view,macos::selector("findString:withConfiguration:completionHandler:"),macos::string(text),config,handler);
    let _=macos::get(config,"release");
    true
}

fn web_request_snapshot(page:WebTab,config:u64) -> i64 {
    if page.view==0 || page.loading || page.failed || page.pending || !page.visible || page.design.active { return 0; }
    var storage:u8[48]=[0;48];
    web_serial++;
    let handler=web_handler(storage,c_fn_ptr(web_bitmap),page.tab,web_serial);
    if handler==0 { return 0; }
    let _=macos::pair(page.view,"takeSnapshotWithConfiguration:completionHandler:",config,handler);
    web_serial
}

fn web_snapshot(page:WebTab&) -> bool {
    let serial=web_request_snapshot(page,0);
    if serial>0 { page.shot_serial=serial; }
    serial>0
}

fn web_same_document(app:AppState&,page:WebTab) -> bool {
    let wi=find_worktree_idx(app,page.owner);
    if wi<0 || page.view==0 || page.pending || page.loading || page.failed || web_flag(page.view,"isLoading") { return false; }
    let url=web_display_url(page.view);
    let value=app.txt(page.url);
    if web_http(value) { return str_eq(url,value); }
    web_html(value) && str_eq(url,str(app.txt(app.worktrees[wi].path),"/",value))
}

fn web_capture_zoom(page:WebTab) -> i64 {
    if page.responsive.active { return max(1,round(page.applied_scale*100) as! i64); }
    page.zoom
}

// Take a fresh snapshot before hiding the native view. A cached background
// image can predate scrolling, page zoom, or a change to the split size.
fn web_capture(app:AppState&,i:i64) -> DesignFrame {
    let page=app.web_tabs[i];
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    if !web_same_document(app,page) { return DesignFrame {..}; }
    let bounds=macos::ax_rect(macos::system.msg,page.view,macos::selector("bounds"));
    if bounds.w<12 || bounds.h<12 { return DesignFrame {..}; }
    let config=macos::get(macos::cls("WKSnapshotConfiguration"),"new");
    defer macos::notify0(macos::system.msg,config,macos::selector("release"));
    macos::set_value(config,"setAfterScreenUpdates:",1);
    let serial=web_request_snapshot(page,config);
    let rp=page.responsive;
    let layout=web_responsive_layout(page,rp.room_w,rp.room_h);
    DesignFrame {serial:serial,url:page.url,zoom:web_capture_zoom(page),viewport_w:round(bounds.w) as! i64,
        viewport_h:round(bounds.h) as! i64,device_w:if rp.active { layout.width } else { 0 },
        device_h:if rp.active { layout.height } else { 0 },..}
}

fn web_pixels(image:u64, rgba:u8[>..<]&) -> i64,i64,bool {
    let data=macos::get(image,"TIFFRepresentation");
    let rep=macos::call(macos::cls("NSBitmapImageRep"),"imageRepWithData:",data);
    let png=macos::pair(rep,"representationUsingType:properties:",4,macos::get(macos::cls("NSDictionary"),"dictionary"));
    let len=macos::get(png,"length");
    var bytes:u8[>..]=[];
    if len==0 || len>33554432 || !ffi::bytes(macos::get(png,"bytes"),len as! i64,bytes) { return 0,0,false; }
    kgpui::decode_png(rgba,bytes)
}

fn web_keep_capture(app:AppState&,images:desktop::Images&,i:i64,result:WebResponse) -> bool {
    let p=app.web_tabs[i];
    let k=p.design.latest;
    if result.image==0 || !p.design.active || k<0 || !web_same_document(app,p) { return false; }
    let f=p.design.frames[k];
    if f.serial!=result.serial || p.url!=f.url || web_capture_zoom(p)!=f.zoom { return false; }
    var rgba:u8[>..<]=[];
    let w,h,ok=web_pixels(result.image,rgba);
    if !ok || w<1 || h<1 || rgba.len!=w*h*4 { return false; }
    var bytes=rgba.len;
    for tab in app.web_tabs { for other in tab.design.frames { bytes+=other.rgba.len; } }
    if bytes>DESIGN_MEMORY { app.web_tabs[i].design.cache_full=true; return false; }
    if !images.upload_asset(kgpui::Asset {design_asset(result.serial),result.serial,w,h},rgba) { return false; }
    app.web_tabs[i].design.frames[k].w=w;
    app.web_tabs[i].design.frames[k].h=h;
    app.web_tabs[i].design.frames[k].rgba=design_pixels.alloc_copy(rgba);
    app.web_tabs[i].design.request=0;
    true
}

// Probe payloads can be larger than URLs. Reject oversize JSON instead
// of parsing a truncated UTF-8 string, and never retain the NSString.
fn web_js_string(ns:u64) -> u8[>..] {
    var bytes:u8[>..]=[];
    let ptr=macos::get(ns,"UTF8String");
    if ptr==0 { return bytes; }
    for i in 0..WEB_PROBE_MAX+1 {
        let c=ffi::load_u8(ptr+(i as u64));
        if c==0 { if !kgpui::valid_utf8(bytes) { bytes.clear(); } return bytes; }
        bytes.push(c);
    }
    bytes.clear();
    bytes
}

fn web_drain(app:AppState&, images:desktop::Images&) -> bool {
    if web_results.len==0 && app.web_retired.len==0 { return false; }
    for key in app.web_retired { let _=images.unload_asset(key); }
    app.web_retired.clear();
    if web_results.len==0 { return false; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    var changed=false;
    for result in web_results {
        let i=web_index(app,result.id);
        if i>=0 && result.serial==app.web_tabs[i].find_serial {
            app.web_tabs[i].found=if result.found { 1 } else { -1 };
            changed=true;
        }
        if i>=0 && result.serial>0 && result.serial==app.web_tabs[i].design.request {
            if current_web(app)!=i || app.web_tabs[i].owner!=app.active_worktree_id {
                let _=web_design_leave(app,i,app.motion.now_ms);
            } else if !web_same_document(app,app.web_tabs[i]) {
                web_design_redirect(app,i,app.motion.now_ms);
            } else if !web_keep_capture(app,images,i,result) { web_design_failed(app,i); }
            app.web_dirty=true;
            changed=true;
        }
        let console=i>=0 && result.serial>0 && result.serial==app.web_tabs[i].probe.console_serial;
        if console { app.web_tabs[i].probe.console_serial=0; }
        let design_hit=i>=0 && result.serial>0 && result.serial==app.web_tabs[i].design.lookup;
        if design_hit && app.web_tabs[i].design.hover_pending { app.web_check=0; }
        if design_hit && result.js_str==0 && design_apply_hit(app,i,result.serial,"") { changed=true; }
        if result.js_str != 0 {
            let js_bytes = web_js_string(result.js_str);
            let _ = macos::get(result.js_str, "release");
            if design_hit && design_apply_hit(app,i,result.serial,js_bytes) { changed=true; }
            if i >= 0 && js_bytes.len > 1 &&
               (console || result.serial == app.web_tabs[i].probe.diag_serial || result.serial == app.web_tabs[i].probe.dom_serial) {
                if web_probe_apply_json(app, i, js_bytes, app.motion.now_ms, console) { changed = true; }
            }
        }
        let captured=i>=0 && result.serial>0 && result.serial==app.web_tabs[i].shot_serial;
        if captured { app.web_tabs[i].shot_serial=0; }
        if result.image==0 { continue; }
        if captured {
            var rgba:u8[>..<]=[];
            let w,h,ok=web_pixels(result.image,rgba);
            let asset=kgpui::Asset {key:WEB_NODE+result.id,version:result.serial,width:w,height:h};
            if ok && images.upload_asset(asset,rgba) {
                app.web_tabs[i].snapshot=result.serial;
                changed=true;
            }
        }
        let _=macos::get(result.image,"release");
    }
    web_results.clear();
    changed
}

fn page_out_of_view(app:AppState&, i:i64, rect:kgpui::Rect) -> bool {
    app.web_tabs[i].owner!=app.active_worktree_id || rect.w<=1 || rect.h<=1
}

// Native clicks inside WKWebView do not necessarily produce SDL mouse
// events. Resolve the native responder before dispatching menu shortcuts.
fn web_responder(app:AppState&, menu:macos::MenuHost&, now:i64) -> bool {
    if !app.web_enabled || (app.web_tabs.len==0 && !app.web_edit_target) { return false; }
    let win=sdl::cocoa_window();
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    var focused:i64 = -1;
    if !web_blocked(app) && !web_divider_drag(app) {
        for page in app.web_tabs {
            if page.visible && web_has_focus(page.view,win) { focused=page.tab; break; }
        }
    }
    let active=focused>0;
    if app.web_edit_target!=active || app.web_menu_generation!=menu.generation {
        app.web_edit_target=active;
        app.web_menu_generation=menu.generation;
        // A nil target asks AppKit to use the first responder for standard
        // cut/copy/paste, select-all and undo while the page owns the focus.
        for item in menu.items {
            if macos_edit_action(item.action) {
                macos::set_value(item.item,"setTarget:",if active { 0 } else { macos::menu_target });
            }
        }
    }
    if !active || (app.active_editor_id==ED_NONE && current_web(app)==web_index(app,focused)) { return false; }
    if app.web_editing==focused { web_cancel_edit(app); }
    select_tab(app,focused,now)
}
