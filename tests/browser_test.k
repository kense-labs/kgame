import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import kgame from "..";
import browser_options_fixture;
import browser_console_fixture;
import browser_responsive_fixture;
import net;
import std;
import os;
import math;

fn check(ok:bool,why:const u8[:]) {
    if !ok { abort(why); }
}

fn page_server(listener:i64) {
    let client=net::accept(listener,0);
    if client<=0 { return; }
    defer net::close(client);
    var req:u8[>..]=[];
    let _=net::read_some(client,req,2048);
    let second=kgame::str_starts_with(req,"GET /two");
    let html=str("<!doctype html><meta charset='utf-8'><title>",if second { "Second Page" } else { "Local Project" },
        "</title><script>console.log('browser-local-log');console.warn('browser-warning');</script><style>body{font:15px -apple-system;margin:0;padding:36px;background:#f4f6f2;color:#202e28}nav{border-bottom:1px solid #cfd7ce;padding-bottom:16px}small{float:right;color:#497055}h1{font-size:34px;margin:48px 0 12px}p{color:#556759;line-height:1.6}a{display:inline-block;padding:10px 17px;background:#245e45;color:white;text-decoration:none;border-radius:20px}li{padding:17px 0;border-bottom:1px solid #d5ded4}ul{list-style:none;padding:0;margin-top:40px}</style>",
        "<nav><b>Kgame</b><small>Local preview</small></nav><h1>",if second { "Browser checks" } else { "Project overview" },
        "</h1><p>Local workspace · WebKit</p><a href='/two'>Open details →</a><ul><li>Navigation<small>Back / Forward</small></li><li>Workspace<small>Local</small></li><li>Preview<small>HTML</small></li></ul>");
    let _=net::write_all(client,str("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: ",html.len,"\r\nConnection: close\r\n\r\n",html));
}

fn wait_page(app:kgame::AppState&, listener:i64, tid:i64, expected:const u8[:]) {
    let ti=kgame::find_tab_idx(app,tid);
    let i=kgame::web_index(app,tid);
    for n in 0..350 {
        kgame::macos_idle_pump_runloop(0.015);
        page_server(listener);
        let _=kgame::poll_web(app,clock_ns()/1000000);
        if app.web_tabs[i].failed { break; }
        if !app.web_tabs[i].loading && !app.web_tabs[i].pending && kgame::str_eq(app.txt(app.tabs[ti].title),expected) { return; }
    }
    kgame::out_line(str("loaded ",app.txt(app.tabs[ti].title)," url ",app.txt(app.web_tabs[i].url)," failed ",app.web_tabs[i].failed));
    abort(str("page not loaded ",expected));
}

fn main() {
    browser_options_fixture::test_web_options();
    var host=desktop::Host { .. };
    var images=desktop::Images { .. };
    check(host.open("Kgame browser test",1180,720,false,true),"hidden native host");
    defer host.close(images);
    // Use the native SDL bridge, including a half-point origin and an
    // insertion caret narrower than one pixel after viewport scaling.
    var ime=macos_ime::Input { .. };
    check(ime.open(host),"native input method");
    check(ime.position_area(kgpui::Rect {0,0,1180,720},kgpui::Rect {400.5,21.5,1.5,17.5}) &&
        ime.position_area(kgpui::Rect {0,0,2360,1440},kgpui::Rect {801,43,1.5,35}),
        "fractional input method caret");
    ime.close();
    kgame::out_line("PASS native input method anchor at half points and Retina viewport scale");
    let dpr=max(1.0,gfx::pixel_density());
    let _=ui::set_scale(host.ctx,dpr);
    let scale=max(1,round(dpr) as! i64);
    var book=kgame::FontBook { .. };
    kgame::load_system_fonts(book);
    let _=kgame::upload_icon_atlas(images);
    var app=kgame::AppState { .. };
    var menu=macos::MenuHost { .. };
    defer menu.close();
    check(kgame::macos_install_app_menus(menu,true),"native browser menu");
    defer kgame::release_web(app);
    defer kgame::close_terminals(app);
    defer kgame::release_documents(app);
    let root=str("/private/tmp/kgame-browser-",time_ns());
    check(make_dir(root),"fixture directory");
    defer delete_dir(root);
    let file=str(root,"/home.html");
    check(write_file(file,"<!doctype html><title>HTML Preview</title><h1>local</h1>"),"fixture html");
    defer delete_file(file);
    kgame::init_editors();
    browser_console_fixture::test_web_console();
    browser_responsive_fixture::test_web_responsive();
    app.viewport_w=1180;
    app.viewport_h=720;
    app.active_worktree_id=7;
    app.native_titlebar_active=true;
    app.zh_locale=true;
    app.worktrees.push(kgame::WorktreeInfo {id:7,path:app.put_txt(root), ..});
    app.worktrees.push(kgame::WorktreeInfo {id:8,path:app.put_txt("/private/tmp"), ..});
    app.sessions.push(kgame::SessionInfo {id:9,worktree_id:7, ..});
    app.sessions.push(kgame::SessionInfo {id:10,worktree_id:8, ..});
    app.sidebar_open=false;
    app.apps_panel_open=false;
    app.apps_panel_width=560;
    app.web_enabled=true;
    app.reduced_motion=true;
    kgame::init_motion(app.motion,false,260,false,560);
    for j in 0..14 { kgame::record_listener(app,"other",20000+j,j); }
    kgame::record_listener(app,"ControlCe",5000,22);
    kgame::record_listener(app,"node",5173,54);
    kgame::record_listener(app,"node",5173,54);
    kgame::record_listener(app,"python3",8000,77);
    check(app.ports.len==12 && app.ports[0].port==5173 && app.ports[1].port==8000 && app.ports[2].port==20000 &&
        kgame::web_port_rank("ControlCe",5000)==0,"development server suggestions");
    app.ports.clear();
    let listener=net::listen_tcp("127.0.0.1",0);
    check(listener>0,"listen");
    defer net::close(listener);
    let port=net::local_port(listener);
    let base=str("http://127.0.0.1:",port);
    check(kgame::str_eq(kgame::web_target(root,"localhost:3131"),"http://localhost:3131") &&
        kgame::str_eq(kgame::web_target(root,"example.test"),"https://example.test") &&
        kgame::str_eq(kgame::web_target(root,"?中文 x"),"https://duckduckgo.com/?q=%E4%B8%AD%E6%96%87%20x"),"address parsing");
    for invalid in ["javascript:alert(1)","file:///etc/passwd","../secret.html","https://user:pw@example.test","localhost:99999","data:text/html,x"] {
        check(kgame::web_target(root,invalid).len==0,str("bad address accepted ",invalid));
    }
    let chat=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Chat",kgame::ProviderKind.OpenAI,9,-1);
    var tree=kgpui::Tree { .. };
    check(kgame::handle_action(app,kgame::ACT_BROWSER,1),"open browser in Right Apps Panel");
    let tid=app.web_tabs[0].tab;
    check(tid>0 && app.apps_panel_open && app.apps_tab==kgame::AppsTab.Browser && app.active_editor_id==kgame::ED_ADDRESS,"apps panel browser address");
    // Reference browser toolbar and proportional split at two window widths.
    // Render between each resize event, before any navigation or web load.
    var elements=kgpui::Elements { .. };
    let fonts=kgame::ui_fonts(book,scale);
    app.sidebar_open=true;
    app.sidebar_width=343;
    app.apps_panel_width=540;
    for w in [1879,1720,1600,1490,1540,1680,1879] {
        app.viewport_w=w;
        kgame::settle_viewport(app,200);
        let vp=kgpui::Rect {0,0,app.viewport_w,720};
        check(elements.render_elements(tree,host.state,vp) { u =>
            kgame::build_root_ui(u,app);
            let _=u.measure_fonts(fonts.faces,fonts.default_size,fonts.scale);
        },"browser responsive layout");
        let pane=kgame::element_rect(tree,kgame::APPS_PANEL_NODE);
        let address=kgame::element_rect(tree,9200+kgame::ED_ADDRESS);
        check(abs(pane.w-(app.viewport_w-343.0)*0.5)<1 && abs(address.w-pane.w+148)<0.6 &&
            abs(address.x-pane.x-104)<0.6 && address.h==32,
            str("browser toolbar at ",w," pane=",pane.w," address=",address.x-pane.x,",",address.w,"x",address.h));
    }
    app.apps_panel_width=260;
    kgame::settle_viewport(app,230);
    app.viewport_w=900;
    kgame::settle_viewport(app,240);
    check(kgame::compute_effective_layout(app).right_w==kgame::APPS_MIN_W,"shrink put address bar below minimum");
    app.viewport_w=1879;
    kgame::settle_viewport(app,250);
    check(kgame::compute_effective_layout(app).right_w==260,"lost browser split after hitting minimum");
    kgame::out_line("PASS browser toolbar and split during seven intermediate window sizes and minimum-width recovery");
    app.viewport_w=1180;
    app.sidebar_open=false;
    app.apps_panel_width=560;
    kgame::settle_viewport(app,300);
    kgame::editor_set(kgame::ED_ADDRESS,str(base,"/one"));
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true, ..};
    check(kgame::handle_shortcuts_and_events(app,host,tree,[enter],false,2),"submit URL");
    for pass in 0..9 {
        let _=kgame::step_motion(app.motion,kgame::build_motion_targets(app,500+pass*100),500+pass*100);
        check(host.render_view(tree,elements,fonts) { draft => kgame::build_root_ui(draft,app); },"layout");
        kgame::layout_web(app,tree);
        let view=app.web_tabs[0].view;
        if pass==0 {
            check(view!=0 && app.web_tabs[0].visible,"WebKit attachment");
            wait_page(app,listener,tid,"Local Project");
            let frame=macos::ax_rect(macos::system.msg,view,macos::selector("frame"));
            let slot=kgame::element_rect(tree,kgame::WEB_NODE+tid);
            check(frame.x>480 && frame.w>380 && abs(frame.x-slot.x)<1 && abs(frame.h-slot.h)<1,str("bad frame ",frame.x," ",frame.w," ",frame.h," vs ",slot.x," ",slot.w," ",slot.h));
            kgame::show_toast(app,"Saved",false,510);
            app.motion.cur_toast=1;
            kgame::layout_web(app,tree);
            check(app.web_tabs[0].visible && !kgame::web_flag(view,"isHidden"),"toast suspended native web input");
            app.motion.cur_toast=0;
            app.toast_until_ms=0;
            kgame::out_line("PASS native WebKit embedded at KGPUI split bounds, live through notifications");
            let divider=kgame::element_rect(tree,kgame::ID_DIV_RIGHT);
            let x=divider.x+divider.w+2;
            let y=slot.y+slot.h/2;
            let hit=macos::selector("hitTest:");
            let msg=macos::system.msg;
            let center=macos::NativePoint {frame.x+frame.w/2,frame.y+frame.h/2};
            check(kgame::divider_hit(app,tree,kgame::ID_DIV_RIGHT,x,y) &&
                kgame::web_hit_native(msg,view,hit,macos::NativePoint {x,center.y})==0 &&
                kgame::web_hit_native(msg,view,hit,center)!=0,"web page intercepted divider margin");
            let down=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,clicks:1,x:x,y:y,..};
            check(kgame::handle_shortcuts_and_events(app,host,tree,[down],false,510) &&
                app.drag_target==kgame::DragTarget.RightSidebar,"begin native web split resize");
            app.reduced_motion=false;
            var now=510;
            for dx in [18,44,86,120,72,17,-20,-64,-108,-60,-20,0] {
                now+=12;
                let move=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:x+dx,y:y,..};
                check(kgame::handle_shortcuts_and_events(app,host,tree,[move],false,now),"drag");
                let _=kgame::step_motion(app.motion,kgame::build_motion_targets(app,now),now);
                check(host.render_view(tree,elements,fonts) { u => kgame::build_root_ui(u,app); },"mid-drag layout");
                kgame::layout_web(app,tree);
                let f=macos::ax_rect(msg,view,macos::selector("frame"));
                let area=kgame::element_rect(tree,kgame::WEB_NODE+tid);
                check(!kgame::web_flag(view,"isHidden") && app.web_tabs[0].view==view && app.web_tabs[0].visible &&
                    abs(f.x-area.x)<1 && abs(f.w-area.w)<1 && abs(f.w-frame.w+dx)<1 &&
                    kgame::web_hit_native(msg,view,hit,macos::NativePoint {f.x+f.w/2,f.y+f.h/2})==0,
                    str("web resize lag or snapshot dx=",dx," frame=",f.w," pane=",area.w," hidden=",kgame::web_flag(view,"isHidden")));
            }
            let up=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:false,button:gfx::MOUSE_LEFT,x:x,y:y,..};
            check(kgame::handle_shortcuts_and_events(app,host,tree,[up],false,now+1) &&
                app.drag_target==kgame::DragTarget.None,"end native drag");
            kgame::layout_web(app,tree);
            check(kgame::web_hit_native(msg,view,hit,center)!=0 && !kgame::web_flag(view,"isHidden"),"web click not restored");
            app.reduced_motion=true;
            kgame::out_line("PASS 12 live WKWebView divider frames, mouse capture and release");
            let hostname,tail=kgame::web_address_parts("https://cursor.com/cn/changelog");
            check(hostname=="cursor.com" && tail=="/cn/changelog","address host and path");
            let local_host,query=kgame::web_address_parts("http://[::1]:3000?query=1");
            check(local_host=="[::1]:3000" && query=="?query=1","IPv6, port, search");
            let unsafe_host,unsafe_path=kgame::web_address_parts("https://example.org@other.example/x");
            check(unsafe_host.len==0 && unsafe_path.len==0,"reject ambiguous URL");
            let chrome=kgame::element_rect(tree,kgame::WEB_TOOLBAR);
            let hostname_box=kgame::element_rect(tree,kgame::WEB_HOST_LABEL);
            let suffix_box=kgame::element_rect(tree,kgame::WEB_PATH_LABEL);
            let annot=kgame::element_rect(tree,kgame::WEB_ANNOTATE_BTN);
            let phone=kgame::element_rect(tree,kgame::WEB_RESPONSIVE_BTN);
            let console=kgame::element_rect(tree,kgame::WEB_CONSOLE_BTN);
            let more=kgame::element_rect(tree,kgame::WEB_MORE_BTN);
            check(chrome.h==46 && abs(hostname_box.x-chrome.x-112)<1 && hostname_box.w>50 &&
                abs(suffix_box.x-hostname_box.x-hostname_box.w+2)<1 &&
                annot.w==62 && annot.h==24 && phone.w==28 && console.w==28 &&
                abs(more.x-chrome.x-chrome.w+40)<1 && abs(phone.x-console.x+32)<1 &&
                abs(console.x-more.x+32)<1 && abs(annot.x-phone.x+75)<0.6,
                str("toolbar positions ",chrome.w," ",hostname_box.x-chrome.x," ",hostname_box.w," ",suffix_box.x-hostname_box.x," ",annot.w," ",phone.x-annot.x," ",more.x-chrome.x));
            let history_len=app.web_history.len;
            check(kgame::handle_action(app,kgame::web_button(0,kgame::WEB_MORE),now),"more options");
            check(host.render_view(tree,elements,fonts) { u => kgame::build_root_ui(u,app); },"options menu");
            kgame::layout_web(app,tree);
            let options=kgame::element_rect(tree,kgame::WEB_MORE_PANEL);
            check(options.w==220 && options.h==230 && !app.web_tabs[0].visible &&
                kgame::element_rect(tree,kgame::WEB_NODE+tid).h==slot.h,"options should overlay, never displace the page");
            let down_key=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Down") as i32,down:true,..};
            let esc=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Escape") as i32,down:true,..};
            check(kgame::handle_shortcuts_and_events(app,host,tree,[down_key,down_key,down_key,down_key,enter],false,now) &&
                app.web_tabs[0].clear_choice==kgame::WEB_CLEAR_HISTORY && app.web_history.len==history_len,
                "history requires confirmation");
            check(kgame::handle_shortcuts_and_events(app,host,tree,[esc],false,now) &&
                !kgame::web_more_open(app) && app.web_history.len==history_len &&
                !kgame::handle_action(app,kgame::web_button(0,kgame::WEB_CONFIRM),now),"cancel clear and ignore stale action");
            kgame::layout_web(app,tree);
            check(kgame::handle_action(app,kgame::web_button(0,kgame::WEB_RESPONSIVE),now) &&
                kgame::handle_action(app,kgame::WEB_RP_PHONE,now),"enable phone preview");
            check(host.render_view(tree,elements,fonts) { u => kgame::build_root_ui(u,app); },"phone layout");
            kgame::layout_web(app,tree);
            let scaled=macos::ax_rect(msg,view,macos::selector("frame"));
            let scale_now=macos::ax_double_value(msg,view,macos::selector("pageZoom"));
            check(app.web_tabs[0].visible && abs(scaled.w/scale_now-390)<2 && abs(scaled.h/scale_now-844)<2 &&
                kgame::element_rect(tree,kgame::WEB_RP_BAR).h==44,str("phone dimensions ",scaled.w," ",scaled.h," ",scale_now));
            check(kgame::handle_action(app,kgame::web_button(0,kgame::WEB_RESPONSIVE),now),"leave phone preview");
            check(kgame::handle_action(app,kgame::web_button(0,kgame::WEB_CONSOLE),now),"show console");
            check(host.render_view(tree,elements,fonts) { u => kgame::build_root_ui(u,app); },"stacked console");
            kgame::layout_web(app,tree);
            check(kgame::element_rect(tree,kgame::WEB_CONSOLE_PANEL+tid).h==160 &&
                abs(macos::ax_double_value(msg,view,macos::selector("pageZoom"))-1)<0.01,"console height or zoom not restored");
            for k in 0..150 {
                kgame::macos_idle_pump_runloop(0.015);
                let _=kgame::poll_web(app,clock_ns()/1000000);
                let _=kgame::web_drain(app,images);
                // Warnings from diagnostics can arrive before the complete console.
                if app.web_tabs[0].probe.console_rev>0 { break; }
            }
            check(kgame::str_contains_ci(app.txt(app.web_tabs[0].probe.console_text),"browser-local-log") &&
                kgame::str_contains_ci(app.txt(app.web_tabs[0].probe.console_text),"browser-warning"),str("live page console rev=",app.web_tabs[0].probe.console_rev,
                " rows=",app.txt(app.web_tabs[0].probe.console_text)));
            check(kgame::handle_action(app,kgame::web_button(0,kgame::WEB_CONSOLE_CLEAR),now) &&
                app.web_tabs[0].probe.console_text.len==0,"clear live console");
            app.apps_panel_width=730;
            kgame::settle_viewport(app,now);
            check(host.render_view(tree,elements,fonts) { u => kgame::build_root_ui(u,app); },"side console");
            kgame::layout_web(app,tree);
            let sep=kgame::element_rect(tree,kgame::ID_DIV_WEB_CONSOLE);
            let prior=kgame::element_rect(tree,kgame::WEB_NODE+tid);
            check(sep.h>200 && kgame::web_hit_native(msg,view,hit,macos::NativePoint {sep.x-2,center.y})==0,"console margin");
            let grab=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,clicks:1,x:sep.x-2,y:y,..};
            let shift=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:sep.x+38,y:y,..};
            check(kgame::handle_shortcuts_and_events(app,host,tree,[grab,shift],false,now) &&
                app.drag_target==kgame::DragTarget.WebConsole,"drag console");
            check(host.render_view(tree,elements,fonts) { u => kgame::build_root_ui(u,app); },"console resized");
            kgame::layout_web(app,tree);
            check(abs(macos::ax_rect(msg,view,macos::selector("frame")).w-prior.w-40)<1 && app.web_tabs[0].visible,"live console drag");
            var release=grab;
            release.down=false;
            release.x=shift.x+12;
            check(kgame::handle_shortcuts_and_events(app,host,tree,[release],false,now) &&
                app.drag_target==kgame::DragTarget.None,"console release");
            check(host.render_view(tree,elements,fonts) { u => kgame::build_root_ui(u,app); },"last console movement");
            kgame::layout_web(app,tree);
            check(abs(macos::ax_rect(msg,view,macos::selector("frame")).w-prior.w-52)<1,"coalesced console release lost final 12pt");
            var press=grab;
            press.x=kgame::element_rect(tree,kgame::ID_DIV_WEB_CONSOLE).x;
            release.x=press.x-24;
            check(kgame::handle_shortcuts_and_events(app,host,tree,[press,release],false,now) &&
                app.drag_target==kgame::DragTarget.None,"console drag with no motion event");
            check(host.render_view(tree,elements,fonts) { u => kgame::build_root_ui(u,app); },"coalesced console layout");
            kgame::layout_web(app,tree);
            check(abs(macos::ax_rect(msg,view,macos::selector("frame")).w-prior.w-28)<1,"console release-only drag");
            check(kgame::handle_action(app,kgame::web_button(0,kgame::WEB_CONSOLE),now),"hide console");
            app.apps_panel_width=560;
            kgame::settle_viewport(app,now);
            kgame::out_line("PASS loaded toolbar geometry, menu confirmation/cancel, 390x844 preview, live console output and divider");
            let _=kgame::web_navigate(app,0,str(base,"/two?private=omit#anchor"),10);
        } else if pass==1 {
            wait_page(app,listener,tid,"Second Page");
            check(app.web_tabs[0].back && app.web_history.len>=2,"missing history");
            check(kgame::str_eq(app.txt(app.web_history[app.web_history.len-1].title),"Second Page"),"current history title");
            let saved=kgame::serialize_state_json(app);
            check(kgame::str_contains_ci(saved,"/two") && !kgame::str_contains_ci(saved,"private=omit") && !kgame::str_contains_ci(saved,"anchor"),"saved private query");
            var cold=kgame::AppState { .. };
            cold.worktrees.push(kgame::WorktreeInfo {id:14,path:cold.put_txt(root), ..});
            check(kgame::apply_state_json(cold,saved) && kgame::restore_layout_from_disk(cold,0,-1) && cold.web_tabs.len==1 &&
                cold.web_tabs[0].view==0 && cold.web_tabs[0].pending && kgame::str_eq(cold.txt(cold.web_tabs[0].url),str(base,"/two")),"lazy restore");
            let _=kgame::handle_action(app,kgame::ACT_WEB_BACK,11);
            wait_page(app,listener,tid,"Local Project");
            check(app.web_tabs[0].forward,"no forward");
            let _=kgame::handle_action(app,kgame::ACT_WEB_FORWARD,12);
            wait_page(app,listener,tid,"Second Page");
            let _=kgame::handle_action(app,kgame::web_button(0,kgame::WEB_ZOOM_IN),13);
            check(macos::ax_double_value(macos::system.msg,view,macos::selector("pageZoom"))>1.09,"page zoom");
            check(kgame::handle_action(app,kgame::ACT_FIND,15) && app.active_editor_id==kgame::ED_WEB_FIND,"web find");
            kgame::editor_set(kgame::ED_WEB_FIND,"Kgame");
            check(kgame::handle_shortcuts_and_events(app,host,tree,[enter],false,16),"submit page search");
            check(kgame::web_snapshot(app.web_tabs[0]),"web snapshot request");
            for n in 0..240 {
                kgame::macos_idle_pump_runloop(0.015);
                let _=kgame::web_drain(app,images);
                if app.web_tabs[0].snapshot>0 && app.web_tabs[0].found!=0 { break; }
            }
            check(app.web_tabs[0].found==1,"missing page match");
            check(app.web_tabs[0].snapshot>0,"native page snapshot not uploaded");
            kgame::out_line("PASS WebKit page search and native snapshot into KGPUI Metal asset");

            var shot:u8[>..]=[];
            if env("KGAME_WEB_TEST_PNG",shot) && shot.len>0 {
                var scene=kgpui::Scene { .. };
                for n in 0..3 {
                    check(host.begin_frame(tree,[]) && kgame::render_kgame_frame(host,tree,elements,scene,images,book,app,n*0.1,scale),"composite snapshot");
                }
                let size=gfx::screen_size();
                let pixels=gfx::read_pixels(gfx::screen());
                check(kgame::write_rgba_png(shot,size.x,size.y,pixels),"web test screenshot");
            }
            check(kgame::handle_action(app,kgame::ACT_FIND_CLOSE,17),"close find");
            app.palette_open=true;
        } else if pass==2 {
            check(kgame::web_flag(view,"isHidden"),"palette obscured");
            app.palette_open=false;
            app.apps_panel_width=680;
        } else if pass==3 {
            check(!kgame::web_flag(view,"isHidden") && macos::ax_rect(macos::system.msg,view,macos::selector("frame")).w>620,"resize");
            let win=macos::get(view,"window");
            let _=macos::call(win,"makeFirstResponder:",view);
            let _=kgame::web_responder(app,menu,30);
            check(kgame::web_has_focus(view,win) && app.web_edit_target,"native page focus");
            check(app.active_tab_g0==chat && app.composer_session==9,"native web focus replaced center chat");
            let location=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("L") as i32,mods:gfx::MOD_GUI,down:true, ..};
            check(kgame::handle_shortcuts_and_events(app,host,tree,[location],false,31) &&
                app.active_editor_id==kgame::ED_ADDRESS && kgame::ed_address.selection.anchor==0,"focus location");
            kgame::layout_web(app,tree);
            let _=kgame::web_responder(app,menu,31);
            check(!kgame::web_has_focus(view,win) && !app.web_edit_target && app.active_editor_id==kgame::ED_ADDRESS,"return focus to KGPUI");
            kgame::out_line("PASS native web responder and Cmd+L focus transfer to KGPUI");
            kgame::editor_set(kgame::ED_ADDRESS,"unsent draft");
            let fresh=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("T") as i32,mods:gfx::MOD_GUI,down:true, ..};
            check(kgame::handle_shortcuts_and_events(app,host,tree,[fresh],false,32) && app.web_tabs.len==2 &&
                kgame::ed_address.text.len==0 && app.terminals.len==0 && kgame::current_web(app)==1 &&
                app.active_tab_g0==chat,"contextual new browser without switching the chat");
            kgame::editor_set(kgame::ED_ADDRESS,"home.html");
            check(kgame::handle_shortcuts_and_events(app,host,tree,[enter],false,33),"HTML");
        } else if pass==4 {
            check(kgame::web_flag(view,"isHidden"),"inactive view");
            wait_page(app,listener,app.web_tabs[app.web_tabs.len-1].tab,"HTML Preview");
            check(app.web_profiles.len==1,"store shared in tree");
            check(kgame::handle_action(app,kgame::ACT_CLOSE_CURRENT_TAB,15) && app.web_tabs.len==1,"close browser tab");
            check(kgame::handle_action(app,kgame::ACT_WEB_REOPEN,16),"reopen");
        } else if pass==5 {
            wait_page(app,listener,app.web_tabs[app.web_tabs.len-1].tab,"HTML Preview");
            kgame::switch_active_worktree(app,8,17,false);
            let url=str(base,"/one");
            let internal=kgame::link_in_app(app.browser_links,url);
            check(internal && kgame::open_user_url(app,0,url,!internal,18),"local link in second worktree");
        } else if pass==6 {
            let current=kgame::current_web(app);
            check(current>=0 && app.web_tabs[current].owner==8 && app.active_tab_g0!=app.web_tabs[current].tab &&
                app.composer_session==10,"right panel replaced the second worktree's chat");
            wait_page(app,listener,app.web_tabs[current].tab,"Local Project");
            check(app.web_profiles.len==2 && app.web_profiles[0].store!=app.web_profiles[1].store && kgame::web_flag(view,"isHidden"),"cross-project data");
            kgame::switch_active_worktree(app,7,19,false);
            let _=kgame::select_tab(app,tid,20);
        } else if pass==7 {
            check(!kgame::web_flag(view,"isHidden") && app.web_tabs[0].back,"lost browser state");
            let _=kgame::handle_action(app,kgame::ACT_WEB_LOCATION,20);
            check(kgame::str_eq(kgame::ed_address.text,"unsent draft"),"failed to restore typed draft");
            let _=kgame::handle_action(app,kgame::ACT_CLOSE_CURRENT_TAB,21);
        }
    }
    let _=kgame::web_drain(app,images);
    kgame::release_web(app);
    check(app.web_tabs.len==0 && app.web_profiles.len==0 && app.web_history.len==0,"teardown");
    kgame::out_line("PASS back, forward, zoom, resize, overlay, local HTML, reopening, worktree isolation and cold restore");
}
