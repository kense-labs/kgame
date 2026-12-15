import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import kwrok from "..";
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
    let second=kwrok::str_starts_with(req,"GET /two");
    let html=str("<!doctype html><meta charset='utf-8'><title>",if second { "Second Page" } else { "Local Project" },
        "</title><style>body{font:15px -apple-system;margin:0;padding:36px;background:#f4f6f2;color:#202e28}nav{border-bottom:1px solid #cfd7ce;padding-bottom:16px}small{float:right;color:#497055}h1{font-size:34px;margin:48px 0 12px}p{color:#556759;line-height:1.6}a{display:inline-block;padding:10px 17px;background:#245e45;color:white;text-decoration:none;border-radius:20px}li{padding:17px 0;border-bottom:1px solid #d5ded4}ul{list-style:none;padding:0;margin-top:40px}</style>",
        "<nav><b>Kwork</b><small>Local preview</small></nav><h1>",if second { "Browser checks" } else { "Project overview" },
        "</h1><p>Local workspace · WebKit</p><a href='/two'>Open details →</a><ul><li>Navigation<small>Back / Forward</small></li><li>Workspace<small>Local</small></li><li>Preview<small>HTML</small></li></ul>");
    let _=net::write_all(client,str("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: ",html.len,"\r\nConnection: close\r\n\r\n",html));
}

fn wait_page(app:kwrok::AppState&, listener:i64, tid:i64, expected:const u8[:]) {
    let ti=kwrok::find_tab_idx(app,tid);
    let i=kwrok::web_index(app,tid);
    for n in 0..350 {
        kwrok::macos_idle_pump_runloop(0.015);
        page_server(listener);
        let _=kwrok::poll_web(app,clock_ns()/1000000);
        if app.web_tabs[i].failed { break; }
        if !app.web_tabs[i].loading && !app.web_tabs[i].pending && kwrok::str_eq(app.txt(app.tabs[ti].title),expected) { return; }
    }
    kwrok::out_line(str("loaded ",app.txt(app.tabs[ti].title)," url ",app.txt(app.web_tabs[i].url)," failed ",app.web_tabs[i].failed));
    abort(str("page not loaded ",expected));
}

fn main() {
    var host=desktop::Host { .. };
    var images=desktop::Images { .. };
    check(host.open("Kwork browser test",1180,720,false,true),"hidden native host");
    defer host.close(images);
    let dpr=max(1.0,gfx::pixel_density());
    let _=ui::set_scale(host.ctx,dpr);
    let scale=max(1,round(dpr) as! i64);
    var book=kwrok::FontBook { .. };
    kwrok::load_system_fonts(book);
    let _=kwrok::upload_icon_atlas(images);
    var app=kwrok::AppState { .. };
    var menu=macos::MenuHost { .. };
    defer menu.close();
    check(kwrok::macos_install_app_menus(menu,true),"native browser menu");
    defer kwrok::release_web(app);
    defer kwrok::close_terminals(app);
    defer kwrok::release_documents(app);
    let root=str("/private/tmp/kwork-browser-",time_ns());
    check(make_dir(root),"fixture directory");
    defer delete_dir(root);
    let file=str(root,"/home.html");
    check(write_file(file,"<!doctype html><title>HTML Preview</title><h1>local</h1>"),"fixture html");
    defer delete_file(file);
    kwrok::init_editors();
    app.viewport_w=1180;
    app.viewport_h=720;
    app.active_worktree_id=7;
    app.native_titlebar_active=true;
    app.zh_locale=true;
    app.worktrees.push(kwrok::WorktreeInfo {id:7,path:app.put_txt(root), ..});
    app.worktrees.push(kwrok::WorktreeInfo {id:8,path:app.put_txt("/private/tmp"), ..});
    app.sessions.push(kwrok::SessionInfo {id:9,worktree_id:7, ..});
    app.sessions.push(kwrok::SessionInfo {id:10,worktree_id:8, ..});
    app.sidebar_open=false;
    app.apps_panel_open=false;
    app.apps_panel_width=560;
    app.web_enabled=true;
    app.reduced_motion=true;
    kwrok::init_motion(app.motion,false,260,false,560);
    for j in 0..14 { kwrok::record_listener(app,"other",20000+j,j); }
    kwrok::record_listener(app,"ControlCe",5000,22);
    kwrok::record_listener(app,"node",5173,54);
    kwrok::record_listener(app,"node",5173,54);
    kwrok::record_listener(app,"python3",8000,77);
    check(app.ports.len==12 && app.ports[0].port==5173 && app.ports[1].port==8000 && app.ports[2].port==20000 &&
        kwrok::web_port_rank("ControlCe",5000)==0,"development server suggestions");
    app.ports.clear();
    let listener=net::listen_tcp("127.0.0.1",0);
    check(listener>0,"listen");
    defer net::close(listener);
    let port=net::local_port(listener);
    let base=str("http://127.0.0.1:",port);
    check(kwrok::str_eq(kwrok::web_target(root,"localhost:3131"),"http://localhost:3131") &&
        kwrok::str_eq(kwrok::web_target(root,"example.test"),"https://example.test") &&
        kwrok::str_eq(kwrok::web_target(root,"?中文 x"),"https://duckduckgo.com/?q=%E4%B8%AD%E6%96%87%20x"),"address parsing");
    for invalid in ["javascript:alert(1)","file:///etc/passwd","../secret.html","https://user:pw@example.test","localhost:99999","data:text/html,x"] {
        check(kwrok::web_target(root,invalid).len==0,str("bad address accepted ",invalid));
    }
    let chat=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Chat",kwrok::ProviderKind.OpenAI,9,-1);
    var tree=kgpui::Tree { .. };
    check(kwrok::handle_action(app,kwrok::ACT_BROWSER,1),"open browser in Right Apps Panel");
    let tid=app.web_tabs[0].tab;
    check(tid>0 && app.apps_panel_open && app.apps_tab==kwrok::AppsTab.Browser && app.active_editor_id==kwrok::ED_ADDRESS,"apps panel browser address");
    kwrok::editor_set(kwrok::ED_ADDRESS,str(base,"/one"));
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true, ..};
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[enter],false,2),"submit URL");
    var elements=kgpui::Elements { .. };
    let fonts=kwrok::ui_fonts(book,scale);
    for pass in 0..9 {
        let _=kwrok::step_motion(app.motion,kwrok::build_motion_targets(app,500+pass*100),500+pass*100);
        check(host.render_view(tree,elements,fonts) { draft => kwrok::build_root_ui(draft,app); },"layout");
        kwrok::layout_web(app,tree);
        let view=app.web_tabs[0].view;
        if pass==0 {
            check(view!=0 && app.web_tabs[0].visible,"WebKit attachment");
            wait_page(app,listener,tid,"Local Project");
            let frame=macos::ax_rect(macos::system.msg,view,macos::selector("frame"));
            let slot=kwrok::element_rect(tree,kwrok::WEB_NODE+tid);
            check(frame.x>480 && frame.w>380 && abs(frame.x-slot.x)<1 && abs(frame.h-slot.h)<1,"bad frame");
            kwrok::out_line("PASS native WebKit embedded at KGPUI split bounds and HTTP response title");
            let _=kwrok::web_navigate(app,0,str(base,"/two?private=omit#anchor"),10);
        } else if pass==1 {
            wait_page(app,listener,tid,"Second Page");
            check(app.web_tabs[0].back && app.web_history.len>=2,"missing history");
            check(kwrok::str_eq(app.txt(app.web_history[app.web_history.len-1].title),"Second Page"),"current history title");
            let saved=kwrok::serialize_state_json(app);
            check(kwrok::str_contains_ci(saved,"/two") && !kwrok::str_contains_ci(saved,"private=omit") && !kwrok::str_contains_ci(saved,"anchor"),"saved private query");
            var cold=kwrok::AppState { .. };
            cold.worktrees.push(kwrok::WorktreeInfo {id:14,path:cold.put_txt(root), ..});
            check(kwrok::apply_state_json(cold,saved) && kwrok::restore_layout_from_disk(cold,0,-1) && cold.web_tabs.len==1 &&
                cold.web_tabs[0].view==0 && cold.web_tabs[0].pending && kwrok::str_eq(cold.txt(cold.web_tabs[0].url),str(base,"/two")),"lazy restore");
            let _=kwrok::handle_action(app,kwrok::ACT_WEB_BACK,11);
            wait_page(app,listener,tid,"Local Project");
            check(app.web_tabs[0].forward,"no forward");
            let _=kwrok::handle_action(app,kwrok::ACT_WEB_FORWARD,12);
            wait_page(app,listener,tid,"Second Page");
            let _=kwrok::handle_action(app,kwrok::web_button(0,kwrok::WEB_ZOOM_IN),13);
            check(macos::ax_double_value(macos::system.msg,view,macos::selector("pageZoom"))>1.09,"page zoom");
            check(kwrok::handle_action(app,kwrok::ACT_FIND,15) && app.active_editor_id==kwrok::ED_WEB_FIND,"web find");
            kwrok::editor_set(kwrok::ED_WEB_FIND,"Kwork");
            check(kwrok::handle_shortcuts_and_events(app,host,tree,[enter],false,16),"submit page search");
            check(kwrok::web_snapshot(app.web_tabs[0]),"web snapshot request");
            for n in 0..240 {
                kwrok::macos_idle_pump_runloop(0.015);
                let _=kwrok::web_drain(app,images);
                if app.web_tabs[0].snapshot>0 && app.web_tabs[0].found!=0 { break; }
            }
            check(app.web_tabs[0].found==1,"missing page match");
            check(app.web_tabs[0].snapshot>0,"native page snapshot not uploaded");
            kwrok::out_line("PASS WebKit page search and native snapshot into KGPUI Metal asset");

            var shot:u8[>..]=[];
            if env("KWORK_WEB_TEST_PNG",shot) && shot.len>0 {
                var scene=kgpui::Scene { .. };
                for n in 0..3 {
                    check(host.begin_frame(tree,[]) && kwrok::render_kwrok_frame(host,tree,elements,scene,images,book,app,n*0.1,scale),"composite snapshot");
                }
                let size=gfx::screen_size();
                let pixels=gfx::read_pixels(gfx::screen());
                check(kwrok::write_rgba_png(shot,size.x,size.y,pixels),"web test screenshot");
            }
            check(kwrok::handle_action(app,kwrok::ACT_FIND_CLOSE,17),"close find");
            app.palette_open=true;
        } else if pass==2 {
            check(kwrok::web_flag(view,"isHidden"),"palette obscured");
            app.palette_open=false;
            app.apps_panel_width=680;
        } else if pass==3 {
            check(!kwrok::web_flag(view,"isHidden") && macos::ax_rect(macos::system.msg,view,macos::selector("frame")).w>620,"resize");
            let win=macos::get(view,"window");
            let _=macos::call(win,"makeFirstResponder:",view);
            let _=kwrok::web_responder(app,menu,30);
            check(kwrok::web_has_focus(view,win) && app.web_edit_target,"native page focus");
            check(app.active_tab_g0==chat && app.composer_session==9,"native web focus replaced center chat");
            let location=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("L") as i32,mods:gfx::MOD_GUI,down:true, ..};
            check(kwrok::handle_shortcuts_and_events(app,host,tree,[location],false,31) &&
                app.active_editor_id==kwrok::ED_ADDRESS && kwrok::ed_address.selection.anchor==0,"focus location");
            kwrok::layout_web(app,tree);
            let _=kwrok::web_responder(app,menu,31);
            check(!kwrok::web_has_focus(view,win) && !app.web_edit_target && app.active_editor_id==kwrok::ED_ADDRESS,"return focus to KGPUI");
            kwrok::out_line("PASS native web responder and Cmd+L focus transfer to KGPUI");
            kwrok::editor_set(kwrok::ED_ADDRESS,"unsent draft");
            let fresh=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("T") as i32,mods:gfx::MOD_GUI,down:true, ..};
            check(kwrok::handle_shortcuts_and_events(app,host,tree,[fresh],false,32) && app.web_tabs.len==2 &&
                kwrok::ed_address.text.len==0 && app.terminals.len==0 && kwrok::current_web(app)==1 &&
                app.active_tab_g0==chat,"contextual new browser without switching the chat");
            kwrok::editor_set(kwrok::ED_ADDRESS,"home.html");
            check(kwrok::handle_shortcuts_and_events(app,host,tree,[enter],false,33),"HTML");
        } else if pass==4 {
            check(kwrok::web_flag(view,"isHidden"),"inactive view");
            wait_page(app,listener,app.web_tabs[app.web_tabs.len-1].tab,"HTML Preview");
            check(app.web_profiles.len==1,"store shared in tree");
            check(kwrok::handle_action(app,kwrok::ACT_CLOSE_CURRENT_TAB,15) && app.web_tabs.len==1,"close browser tab");
            check(kwrok::handle_action(app,kwrok::ACT_WEB_REOPEN,16),"reopen");
        } else if pass==5 {
            wait_page(app,listener,app.web_tabs[app.web_tabs.len-1].tab,"HTML Preview");
            kwrok::switch_active_worktree(app,8,17,false);
            check(kwrok::web_new(app,0,str(base,"/one"),18),"second worktree");
        } else if pass==6 {
            let current=kwrok::current_web(app);
            check(current>=0 && app.web_tabs[current].owner==8 && app.active_tab_g0!=app.web_tabs[current].tab &&
                app.composer_session==10,"right panel replaced the second worktree's chat");
            wait_page(app,listener,app.web_tabs[current].tab,"Local Project");
            check(app.web_profiles.len==2 && app.web_profiles[0].store!=app.web_profiles[1].store && kwrok::web_flag(view,"isHidden"),"cross-project data");
            kwrok::switch_active_worktree(app,7,19,false);
            let _=kwrok::select_tab(app,tid,20);
        } else if pass==7 {
            check(!kwrok::web_flag(view,"isHidden") && app.web_tabs[0].back,"lost browser state");
            let _=kwrok::handle_action(app,kwrok::ACT_WEB_LOCATION,20);
            check(kwrok::str_eq(kwrok::ed_address.text,"unsent draft"),"failed to restore typed draft");
            let _=kwrok::handle_action(app,kwrok::ACT_CLOSE_CURRENT_TAB,21);
        }
    }
    let _=kwrok::web_drain(app,images);
    kwrok::release_web(app);
    check(app.web_tabs.len==0 && app.web_profiles.len==0 && app.web_history.len==0,"teardown");
    kwrok::out_line("PASS back, forward, zoom, resize, overlay, local HTML, reopening, worktree isolation and cold restore");
}
