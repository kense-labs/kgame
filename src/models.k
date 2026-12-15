namespace kwrok;
import kgpui;
import gfx;
import json;
import os;
import std;
import math;

let MODEL_ROW:i64=870;
let MODEL_EDIT:i64=880;
let MODEL_APPLY:i64=889;
let MODEL_BACK:i64=890;
let MODEL_CLEAR:i64=891;
let MODEL_DEFAULT:i64=892;
let MODEL_FEWER:i64=893;
let MODEL_MORE:i64=894;
let MODEL_CONFIG:i64=895;
let MODEL_GUTTER:i64=72001000;

// The single active model editor reuses the filter field for its draft.
var model_saved_filter:u8[>..]=[];

struct ModelMenu {
    owner:i64= -1,
    editing:i64= -1,
    cursor:i64=0,
    first:i64=0,
    primary:i64=0,
    expanded:bool=false,
    side:i64=0,
    anchor_vh:f32=0.0,
    pointer_x:f32= -1,
    pointer_y:f32= -1,
    previous:i64=ED_NONE,
    query_revision:i64= -1,
    rows:i64[8]=[0;8],
    count:i64=0,
}

fn stored_backend(name:const u8[:]) -> i64 {
    for b in 0..8 {
        if str_eq(name,backend_name(b)) || str_eq(name,provider_name(backend_to_provider(b))) { return b; }
    }
    -1
}
fn model_id_ok(value:const u8[:]) -> bool {
    if value.len==0 || value.len>256 || value[0]=='-' || !kgpui::valid_utf8(value) { return false; }
    for c in value { if c<=32 || c==127 { return false; } }
    true
}

// Unlike the pending model override, these preferences survive new turns.
fn save_chat_preferences(app:AppState&,si:i64) -> bool {
    let s=app.sessions[si];
    let cid=app.txt(s.kar_chat_id);
    let store=app.txt(app.kar_store_dir);
    if cid.len==0 || store.len==0 { return true; }
    if !kar_valid_id(cid) { return false; }
    let dir=str(store,"/",cid);
    let lock=kar_lock_dir(dir);
    if lock<0 { return false; }
    defer kar_unlock_fd(lock);
    let mode=if s.permission==PermissionMode.PlanOnly { "plan" } else if s.permission==PermissionMode.AskBeforeEdits { "ask" } else { "full" };
    let title=if s.kar_turns==0 { app.txt(s.title) } else { "" };
    let record=str("{\"permission\":",kar_json_quote(mode),",\"emptyTitle\":",kar_json_quote(title[..utf8_limit(title,128)]),"}\n");
    write_file_atomic(str(dir,"/preferences.json"),record)
}

fn restore_chat_preferences(app:AppState&,si:i64,dir:const u8[:]) {
    let path=str(dir,"/preferences.json");
    if stat_kind(path,false)!=1 { return; }
    // A damaged preference must not silently elevate access.
    app.sessions[si].permission=PermissionMode.PlanOnly;
    var data:u8[>..]=[];
    if stat_size(path,false)>2048 || !read_file(path,data) { return; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(data,nodes,decoded);
    if err.len>0 { return; }
    let mode=kar_json_field(root,"permission");
    if str_eq(mode,"full") { app.sessions[si].permission=PermissionMode.FullAccess; }
    if str_eq(mode,"ask") { app.sessions[si].permission=PermissionMode.AskBeforeEdits; }
    let title=kar_json_field(root,"emptyTitle");
    if app.sessions[si].kar_turns==0 && title.len>0 { app.sessions[si].title=app.put_txt(title); }
}

// A pending selection belongs to the current head, never to a completed
// turn. Another writer advancing the chat supersedes this preference.
fn save_model_choice(app:AppState&,si:i64) -> bool {
    let s=app.sessions[si];
    let cid=app.txt(s.kar_chat_id);
    let store=app.txt(app.kar_store_dir);
    if cid.len==0 || store.len==0 { return true; }
    if !kar_valid_id(cid) { return false; }
    let dir=str(store,"/",cid);
    let lock=kar_lock_dir(dir);
    if lock<0 { return false; }
    defer kar_unlock_fd(lock);
    if kar_last_turn(dir)!=s.kar_turns { return false; }
    let value=str("{\"turn\":",s.kar_turns,",\"backend\":",provider_to_backend(s.provider),
        ",\"model\":",kar_json_quote(app.txt(s.model)),",\"resume\":",if s.kar_thread_id.len>0 { "true" } else { "false" },"}\n");
    write_file_atomic(str(dir,"/model.json"),value)
}
fn restore_model_choice(app:AppState&,si:i64,dir:const u8[:]) {
    let file=str(dir,"/model.json");
    var bytes:u8[>..]=[];
    if stat_kind(file,false)!=1 || stat_size(file,false)>2048 || !read_file(file,bytes) { return; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(bytes,nodes,decoded);
    if err.len>0 { return; }
    let turn,tok=json::as_i64(json::member(root,"turn"));
    let b,bok=json::as_i64(json::member(root,"backend"));
    let resume,rok=json::as_bool(json::member(root,"resume"));
    let id=kar_json_field(root,"model");
    if !tok || !bok || !rok || turn!=app.sessions[si].kar_turns || b<0 || b>7 || !model_id_ok(id) { return; }
    if !resume || app.sessions[si].provider!=backend_to_provider(b) { app.sessions[si].kar_thread_id=arena_empty(); }
    app.sessions[si].provider=backend_to_provider(b);
    app.sessions[si].model=app.put_txt(id);
}

fn configured_model(app:AppState&,b:i64) -> const u8[:] {
    let sp=default_model_span(app,b);
    if sp.len>0 { return app.txt(sp); }
    backend_default_model(b)
}
fn menu_model(app:AppState&,sid:i64,b:i64) -> const u8[:] {
    if chat_backend(app,sid)==b {
        let sp=chat_model_span(app,sid);
        if sp.len>0 { return app.txt(sp); }
    }
    configured_model(app,b)
}
fn model_owner(app:AppState&) -> i64 {
    if app.top_view!=TopView.Workspace || app.palette_open || app.create_modal_open || app.floating_terminal_open { return -1; }
    let ti=find_tab_idx(app,active_tab_id_for_group(app,app.focused_group));
    if ti<0 || app.tabs[ti].kind!=PaneKind.Chat || app.tabs[ti].worktree_id!=app.active_worktree_id { return -1; }
    app.tabs[ti].session_id
}
fn choose_model(app:AppState&,sid:i64,b:i64,value:const u8[:],now:i64) -> bool {
    let si=find_session_idx(app,sid);
    if si<0 || model_owner(app)!=sid || b<0 || b>=8 || !model_id_ok(value) { return false; }
    if session_running(app,sid) {
        show_toast(app,tr(app.zh_locale,"生成结束后可以切换模型","Wait for this response to finish"),false,now);
        return true;
    }
    let id=str(value);
    if !set_chat_backend(app,sid,b) { return false; }
    if !str_eq(app.txt(app.sessions[si].model),id) { app.sessions[si].model=app.put_txt(id); }
    close_popovers(app);
    if !save_model_choice(app,si) {
        show_toast(app,tr(app.zh_locale,"模型已切换，但未能保存到会话","Model changed for this run only"),true,now);
    } else if !backend_is_ready(app,b) {
        show_toast(app,tr(app.zh_locale,"发送前请先在设置中配置此服务","Configure this provider before sending"),false,now);
    }
    true
}
fn cycle_chat_model(app:AppState&,now:i64) -> bool {
    let sid=model_owner(app);
    if sid<0 { return false; }
    let b=chat_backend(app,sid);
    for i in 1..8 {
        let next=(b+i)%8;
        if backend_is_ready(app,next) { return choose_model(app,sid,next,configured_model(app,next),now); }
    }
    show_toast(app,tr(app.zh_locale,"没有其他可用模型","No other model is ready"),false,now);
    true
}

fn rebuild_model_rows(app:AppState&) {
    if app.model_menu.editing>=0 || app.model_menu.query_revision==ed_model_filter.revision { return; }
    app.model_menu.query_revision=ed_model_filter.revision;
    let sid=app.model_menu.owner;
    let b=chat_backend(app,sid);
    let q=trim_slice(ed_model_filter.text);
    app.model_menu.count=0;
    app.model_menu.cursor=0;
    app.model_menu.first=0;
    app.model_menu.primary=0;
    // Keep the current choice first, then configured runtimes, then offline ones.
    for phase in 0..3 {
        for i in 0..8 {
            if (if i==b { 0 } else if backend_is_ready(app,i) { 1 } else { 2 })!=phase { continue; }
            if q.len>0 && !str_contains_ci(backend_name(i),q) && !str_contains_ci(menu_model(app,sid,i),q) { continue; }
            app.model_menu.rows[app.model_menu.count]=i;
            app.model_menu.count++;
            if phase<2 || q.len>0 { app.model_menu.primary++; }
        }
    }
}
fn begin_model_menu(app:AppState&) {
    model_saved_filter.clear();
    app.model_menu=ModelMenu {owner:model_owner(app),previous:app.active_editor_id,..};
    app.model_menu_open=true;
    app.active_editor_id=ED_MODEL_FILTER;
    app.pty_focused=false;
    editor_set(ED_MODEL_FILTER,"");
    rebuild_model_rows(app);
}
fn menu_room(anchor:kgpui::Rect,height:f32) -> f32 {
    max(0.0,max(anchor.y,height-anchor.y-anchor.h)-20.0)
}
fn model_count(app:AppState&) -> i64 {
    if app.model_menu.expanded { app.model_menu.count } else { app.model_menu.primary }
}
fn model_place(app:AppState&) {
    let a=app.model_anchor;
    if a.w<=0 || a.h<=0 { return; }
    if app.model_menu.anchor_vh > 0.0 && abs(app.model_menu.anchor_vh - app.viewport_h) > 0.5 { return; }
    let above=a.y;
    let below=app.viewport_h-a.y-a.h;
    let side=app.model_menu.side;
    let room=if side<0 { above } else { below };
    let other=if side<0 { below } else { above };
    // Keep the same edge through filtering and expansion. Only reconsider
    // on resize if a row no longer fits or the other side gains three rows.
    if side==0 || room<169 || (room<388 && other>room+96) {
        app.model_menu.side=if above>below { -1 } else { 1 };
    }
}
fn model_footer_height(app:AppState&) -> f32 {
    // Insets and borders, search field, separator, provider settings, disclosure.
    10.0+34.0+9.0+32.0+(if app.model_menu.count>app.model_menu.primary { 32.0 } else { 0.0 })
}
fn model_capacity(app:AppState&) -> i64 {
    let a=app.model_anchor;
    let room=if app.model_menu.side<0 { a.y-16.0 } else { app.viewport_h-a.y-a.h-16.0 };
    clamp(((room-model_footer_height(app))/32.0) as! i64,1,8)
}
fn model_visible(app:AppState&,b:i64) -> bool {
    let start=app.model_menu.first;
    for i in start..min(model_count(app),start+model_capacity(app)) {
        if app.model_menu.rows[i]==b { return true; }
    }
    false
}
fn model_scroll_to_cursor(app:AppState&) {
    let m=app.model_menu;
    let cap=model_capacity(app);
    app.model_menu.first=clamp(m.first,max(0,m.cursor-cap+1),min(m.cursor,max(0,model_count(app)-cap)));
}
fn model_action(app:AppState&,act:i64,now:i64) -> bool {
    if !app.model_menu_open { return false; }
    let m=app.model_menu;
    if model_owner(app)!=m.owner { close_popovers(app); return true; }
    if act==MODEL_CONFIG && m.editing<0 {
        close_popovers(app);
        app.settings_section=SettingsSection.Providers;
        app.top_view=TopView.Settings;
        app.active_editor_id=ED_NONE;
        app.pty_focused=false;
        sync_provider_editors(app);
        return true;
    }
    if act==MODEL_BACK && m.editing>=0 {
        app.model_menu.editing= -1;
        editor_set(ED_MODEL_FILTER,model_saved_filter);
        model_saved_filter.clear();
        // The result list and cursor never changed while editing the ID.
        app.model_menu.query_revision=ed_model_filter.revision;
        return true;
    }
    if act==MODEL_CLEAR && m.editing<0 {
        editor_set(ED_MODEL_FILTER,"");
        rebuild_model_rows(app);
        return true;
    }
    if (act==MODEL_FEWER || act==MODEL_MORE) && m.editing<0 && m.primary<m.count {
        app.model_menu.expanded=act==MODEL_MORE;
        if !app.model_menu.expanded { app.model_menu.cursor=min(m.cursor,max(0,m.primary-1)); }
        model_scroll_to_cursor(app);
        return true;
    }
    if act>=MODEL_EDIT && act<MODEL_EDIT+8 && m.editing<0 {
        let b=act-MODEL_EDIT;
        if !model_visible(app,b) || m.rows[m.cursor]!=b { return false; }
        model_saved_filter.clear();
        model_saved_filter.append(ed_model_filter.text);
        app.model_menu.editing=b;
        editor_set(ED_MODEL_FILTER,menu_model(app,m.owner,b));
        let _=ed_model_filter.select_range(0,max(0,ed_model_filter.boundaries.len-1));
        return true;
    }
    if act==MODEL_DEFAULT && m.editing>=0 {
        editor_set(ED_MODEL_FILTER,configured_model(app,m.editing));
        return true;
    }
    if act==MODEL_APPLY && m.editing>=0 {
        return choose_model(app,m.owner,m.editing,trim_slice(ed_model_filter.text),now);
    }
    if act>=MODEL_ROW && act<MODEL_ROW+8 && m.editing<0 {
        let b=act-MODEL_ROW;
        if !model_visible(app,b) { return false; }
        return choose_model(app,m.owner,b,menu_model(app,m.owner,b),now);
    }
    false
}

fn menu_pointer(app:AppState&,tree:kgpui::Tree&,x:f32,y:f32) {
    // Repeated events at a stationary pointer must not steal keyboard focus.
    if x==app.model_menu.pointer_x && y==app.model_menu.pointer_y { return; }
    app.model_menu.pointer_x=x;
    app.model_menu.pointer_y=y;
    let target=tree.hit_target(kgpui::Point {x,y});
    if app.permission_menu_open {
        for i in 0..3 {
            if tree.contains_target(72000000+ACT_SET_PERM_BASE+i,target) { app.permission_index=i; break; }
        }
    } else if app.model_menu_open && app.model_menu.editing<0 {
        for i in 0..model_count(app) {
            let b=app.model_menu.rows[i];
            if tree.contains_target(72000000+MODEL_ROW+b,target) || target==MODEL_GUTTER+b {
                app.model_menu.cursor=i;
                break;
            }
        }
    }
}
fn menu_events(app:AppState&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64) -> bool {
    for e in events {
        if e.kind==gfx::EVENT_FOCUS_LOST { close_popovers(app); return true; }
        if e.kind==gfx::EVENT_MOUSE_BUTTON && e.button==gfx::MOUSE_LEFT && e.down && app.model_menu_open {
            let _=text_pointer(app,tree,ED_MODEL_FILTER,ed_model_filter,tl_model_filter,e.x,e.y,max(1,e.clicks),(e.mods & gfx::MOD_SHIFT)!=0);
        }
        if e.kind==gfx::EVENT_MOUSE_MOTION {
            if app.text_drag.id==ED_MODEL_FILTER { let _=drag_text(app,tree,e.x,e.y); }
            else { menu_pointer(app,tree,e.x,e.y); }
        }
        if e.kind==gfx::EVENT_MOUSE_BUTTON && !e.down { app.text_drag.id=ED_NONE; }
        let down=e.kind==gfx::EVENT_KEY && e.down;
        let sc=e.scancode;
        if down && app.model_menu_open && sc==gfx::scancode("/") && !ed_model_filter.composing &&
           (e.mods & (gfx::MOD_CTRL | gfx::MOD_GUI | gfx::MOD_ALT | gfx::MOD_SHIFT))==gfx::MOD_GUI {
            if !e.repeat { close_popovers(app); return true; }
            continue;
        }
        if down && sc==gfx::scancode("Escape") && !ed_model_filter.composing {
            if app.model_menu_open && app.model_menu.editing>=0 { return model_action(app,MODEL_BACK,now); }
            close_popovers(app);
            return true;
        }
        let wheel=e.kind==gfx::EVENT_MOUSE_WHEEL && e.y!=0;
        let arrow=down && (sc==gfx::scancode("Up") || sc==gfx::scancode("Down"));
        let enter=down && (sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter"));
        let step=if (wheel && e.y>0) || (arrow && sc==gfx::scancode("Up")) { -1 } else { 1 };
        if app.permission_menu_open {
            if arrow { app.permission_index=(app.permission_index+step+3)%3; }
            if enter { return handle_action(app,ACT_SET_PERM_BASE+app.permission_index,now); }
            continue;
        }
        if !ed_model_filter.composing {
            if (wheel || arrow) && app.model_menu.editing<0 {
                let count=model_count(app);
                let cap=model_capacity(app);
                if wheel && count>cap {
                    let first=clamp(app.model_menu.first+step,0,count-cap);
                    app.model_menu.cursor+=first-app.model_menu.first;
                    app.model_menu.first=first;
                } else if arrow && count>0 {
                    let next=app.model_menu.cursor+step;
                    app.model_menu.cursor=(next+count)%count;
                    model_scroll_to_cursor(app);
                }
                continue;
            }
            if down && ed_model_filter.text.len==0 && app.model_menu.editing<0 && app.model_menu.primary<app.model_menu.count &&
               (sc==gfx::scancode("Right") || sc==gfx::scancode("Left")) {
                return model_action(app,if sc==gfx::scancode("Right") { MODEL_MORE } else { MODEL_FEWER },now);
            }
            if enter && app.model_menu.editing<0 && (e.mods & gfx::MOD_GUI)!=0 {
                if model_count(app)>0 { return model_action(app,MODEL_EDIT+app.model_menu.rows[app.model_menu.cursor],now); }
                continue;
            }
            if enter {
                if app.model_menu.editing>=0 { return model_action(app,MODEL_APPLY,now); }
                if model_count(app)>0 { return model_action(app,MODEL_ROW+app.model_menu.rows[app.model_menu.cursor],now); }
                continue;
            }
        }
        if down || e.kind==gfx::EVENT_TEXT {
            let _=editor_edit_events(ED_MODEL_FILTER,[e]);
            rebuild_model_rows(app);
        }
    }
    events.len>0
}
