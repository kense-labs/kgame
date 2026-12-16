namespace kwrok;
import kgpui;
import gfx;
import std;
import math;
import os;

let INSTALLED_SCOPE:i64=88500400;
let INSTALLED_DISMISS:i64=88500401;
let INSTALLED_EDIT:i64=88500402;
let INSTALLED_CHOOSE:i64=88500410;
let INSTALLED_OPEN:i64=88500500;
let INSTALLED_TOGGLE:i64=88500600;
let INSTALLED_REMOVE:i64=88500700;
let INSTALLED_CANCEL:i64=88500800;
let INSTALLED_CONFIRM:i64=88500900;
let INSTALLED_CAP:i64=SKILL_MAX_COUNT+MCP_MAX_SERVERS;
let INSTALLED_MENU:i64=88513500;
let INSTALLED_DETAIL:i64=88513600;

// Row identities are source paths for skills and source/name pairs for
// servers. Neither credentials nor server commands are copied to state.json.
struct InstalledPanel {
    scope:i64=0, menu:bool=false, cursor:i64=0,
    anchor:kgpui::Rect=kgpui::Rect {..},
    motion:MenuMotion=MenuMotion {..},
    editing:bool=false, tree:i64= -1, reveal:i64= -1,
    removing:Span,
    keys:Span[INSTALLED_CAP]=[Span {0,0};INSTALLED_CAP],
    toggles:ToggleMotion[INSTALLED_CAP]=[ToggleMotion {..};INSTALLED_CAP],
}

fn installed_active(app:AppState&) -> bool {
    app.top_view==TopView.Customize && market.managing && app.customize_tab<=2
}
fn installed_matches(scope:i64) -> bool {
    market.panel.scope==0 || (if scope==1 { 1 } else { 2 })==market.panel.scope
}

// A local skill or a custom MCP can use any name. Show the marketplace
// logo only for a matching receipt and component, or a known endpoint.
fn installed_package(app:AppState&,s:SkillEntry) -> i64 {
    if !s.from_market || s.market_origin.len==0 { return -1; }
    let name=app.txt(s.name);
    for i in market.packages {
        let item=market.items[i];
        if !str_contains_ci(market_text(item.skills),name) || market_source(item)!=app.txt(s.market_origin) { continue; }
        for j in 100 {
            let component=market_skill(item,j);
            if component.len==0 { break; }
            if component==name { return i; }
        }
    }
    -1
}
fn installed_preset(app:AppState&,srv:McpServerCfg) -> i64 {
    for i in mcp_presets.len {
        let p=mcp_presets[i];
        if p.slug==app.txt(srv.name) && p.url==app.txt(srv.url) { return i; }
    }
    -1
}
fn installed_visible(app:AppState&,slot:i64) -> bool {
    if slot<0 { return false; }
    if slot<SKILL_MAX_COUNT {
        if slot>=app.skills.len { return false; }
        let s=app.skills[slot];
        if !installed_matches(s.scope) { return false; }
        if customize_matches(app.txt(s.name),app.txt(s.desc)) { return true; }
        let package=installed_package(app,s);
        return package>=0 && customize_matches(market_title(market.items[package]),"");
    }
    let mi=slot-SKILL_MAX_COUNT;
    if mi>=app.mcp_servers.len || !installed_matches(app.mcp_servers[mi].scope) { return false; }
    let srv=app.mcp_servers[mi];
    if customize_matches(app.txt(srv.name),"MCP") { return true; }
    let preset=installed_preset(app,srv);
    preset>=0 && customize_matches(mcp_presets[preset].title,"")
}
fn installed_label(app:AppState&,i:i64) -> const u8[:] {
    if i==0 { return tr(app.zh_locale,"全部","All"); }
    if i==1 { return tr(app.zh_locale,"全局","Global"); }
    tr(app.zh_locale,"当前项目","Current project")
}

fn installed_server_state(s:McpServerCfg&,enabled:bool) {
    s.enabled=s.configured && enabled;
    if !s.enabled {
        s.connected=false;
        s.tool_count=0;
        s.last_error=arena_empty();
    }
}

// Drop only the disabled server's tools, including those cached in other
// worktrees. Enabling it does not execute any process or contact its endpoint.
fn installed_apply(app:AppState&,key:Span,skill:bool,enabled:bool) {
    let path=app.txt(key);
    if skill {
        for i in app.skills.len {
            if app.txt(app.skills[i].path)==path { app.skills[i].enabled=enabled; }
        }
        for i in app.parked_skills.len {
            if app.txt(app.parked_skills[i].item.path)==path { app.parked_skills[i].item.enabled=enabled; }
        }
        return;
    }
    for i in app.mcp_servers.len {
        if app.txt(app.mcp_servers[i].preference)==path { installed_server_state(app.mcp_servers[i],enabled); }
    }
    for i in app.parked_servers.len {
        if app.txt(app.parked_servers[i].item.preference)==path { installed_server_state(app.parked_servers[i].item,enabled); }
    }
    if enabled { return; }
    var n=0;
    for i in app.mcp_tools.len {
        let si=app.mcp_tools[i].server_idx;
        if si>=0 && si<app.mcp_servers.len && app.txt(app.mcp_servers[si].preference)==path { continue; }
        if n!=i { app.mcp_tools[n]=app.mcp_tools[i]; }
        n++;
    }
    while app.mcp_tools.len>n { let _=app.mcp_tools.pop(); }
    n=0;
    for i in app.parked_tools.len {
        let tool=app.parked_tools[i];
        var index=0;
        var remove=false;
        for srv in app.parked_servers {
            if srv.tree!=tool.tree { continue; }
            if index==tool.item.server_idx {
                remove=app.txt(srv.item.preference)==path;
                break;
            }
            index++;
        }
        if remove { continue; }
        if n!=i { app.parked_tools[n]=tool; }
        n++;
    }
    while app.parked_tools.len>n { let _=app.parked_tools.pop(); }
}

fn installed_change(app:AppState&,slot:i64,key:Span,now:i64) -> bool {
    let skill=slot<SKILL_MAX_COUNT;
    let mi=slot-SKILL_MAX_COUNT;
    if key.len==0 || (!skill && !app.mcp_servers[mi].configured) { return false; }
    let scope=if skill { app.skills[slot].scope } else { app.mcp_servers[mi].scope };
    for s in app.sessions {
        if (scope==1 || s.worktree_id==app.active_worktree_id) && session_running(app,s.id) {
            show_toast(app,tr(app.zh_locale,"任务结束后再修改插件","Wait for running tasks to finish"),false,now);
            return true;
        }
    }
    let disabled=integration_disabled(app,app.txt(key));
    if disabled<0 { app.disabled_integrations.push(key); }
    else {
        let last=app.disabled_integrations[app.disabled_integrations.len-1];
        let _=app.disabled_integrations.pop();
        if disabled<app.disabled_integrations.len { app.disabled_integrations[disabled]=last; }
    }
    if !save_default_state(app) {
        if disabled<0 { let _=app.disabled_integrations.pop(); }
        else { app.disabled_integrations.push(key); }
        show_toast(app,tr(app.zh_locale,"无法保存插件偏好","Could not save plugin preferences"),true,now);
        return true;
    }
    installed_apply(app,key,skill,disabled>=0);
    if !skill && disabled>=0 {
        show_toast(app,tr(app.zh_locale,"已启用，前往 MCP 刷新工具","Enabled. Refresh tools in MCP."),false,now);
    }
    true
}

// Revalidate the document and receipt at confirmation. Move the complete,
// unmodified installation out of discovery without deleting user files.
fn market_archive_document(home:const u8[:],name:const u8[:],path:const u8[:],
                           expected:const u8[:] = "",source:const u8[:] = "") -> bool {
    if !market_slug(name) || home.len<=1 || home[0]!='/' ||
       path!=str(home,"/.kwrok/skills/",name,"/SKILL.md") { return false; }
    var root:u8[>..]=[];
    if !realpath(home,root) || root.len<=1 { return false; }
    let base=str(root,"/.kwrok/skills");
    let dir=str(base,"/",name);
    var bytes:u8[>..]=[];
    var entries:u8[>..]=[];
    if !market_directory_ok(dir) || !market_read_regular(str(dir,"/SKILL.md"),SKILL_MAX_BYTES,bytes) ||
       (expected.len>0 && bytes!=expected) || !list_dir(dir,entries) { return false; }
    let origin=market_receipt_origin(dir,name,bytes);
    if origin.len==0 || (source.len>0 && source!=origin) { return false; }
    var start=0;
    for i in 0..entries.len+1 {
        if i<entries.len && entries[i]!='\n' { continue; }
        let entry=entries[start..i];
        if entry.len>0 && entry!="SKILL.md" && entry!=".kwork-market" { return false; }
        start=i+1;
    }
    market_move(dir,str(base,"/.removed-",name,"-",time_ns()))
}

fn installed_uninstall(app:AppState&,act:i64,now:i64) -> bool {
    if !market.panel.editing || app.customize_tab!=0 || app.active_worktree_id!=market.panel.tree { return false; }
    let action=if act>=INSTALLED_CONFIRM { INSTALLED_CONFIRM } else if act>=INSTALLED_CANCEL { INSTALLED_CANCEL } else { INSTALLED_REMOVE };
    let slot=act-action;
    if slot<0 || slot>=app.skills.len || !installed_visible(app,slot) { return false; }
    let s=app.skills[slot];
    if s.scope!=1 || !s.from_market || s.path.len==0 || s.path!=market.panel.keys[slot] { return false; }
    if action==INSTALLED_REMOVE {
        market.panel.removing=s.path;
        return true;
    }
    if market.panel.removing!=s.path { return false; }
    market.panel.removing=arena_empty();
    if action==INSTALLED_CANCEL { return true; }
    for session in app.sessions {
        if session_running(app,session.id) {
            show_toast(app,tr(app.zh_locale,"任务结束后再卸载技能","Wait for running tasks to finish"),true,now);
            return true;
        }
    }
    var home:u8[>..]=[];
    if !env("HOME",home) || !market_archive_document(home,app.txt(s.name),app.txt(s.path)) {
        show_toast(app,tr(app.zh_locale,"技能已变更或不可移动，已保留原文件","Skill changed or could not be moved. Files kept."),true,now);
    } else {
        let disabled=integration_disabled(app,app.txt(s.path));
        if disabled>=0 {
            let last=app.disabled_integrations[app.disabled_integrations.len-1];
            let _=app.disabled_integrations.pop();
            if disabled<app.disabled_integrations.len { app.disabled_integrations[disabled]=last; }
            let _=save_default_state(app);
        }
        var i=app.parked_skills.len;
        while i>0 {
            i--;
            if app.txt(app.parked_skills[i].item.path)!=app.txt(s.path) { continue; }
            app.parked_skills[i]=app.parked_skills[app.parked_skills.len-1];
            let _=app.parked_skills.pop();
        }
        show_toast(app,tr(app.zh_locale,"已卸载技能","Skill uninstalled"),false,now);
    }
    discover_skills(app,str(active_worktree_dir(app)));
    true
}
fn installed_action(app:AppState&,act:i64,now:i64) -> bool {
    if !installed_active(app) { return false; }
    if act==INSTALLED_SCOPE {
        market.panel.removing=arena_empty();
        let open=!market.panel.menu;
        close_popovers(app);
        market.panel.menu=open;
        market.panel.cursor=market.panel.scope;
        app.active_editor_id=ED_NONE;
        let _=menu_step(market.panel.motion,open,now,app.reduced_motion);
        return true;
    }
    if market.panel.menu {
        if act==INSTALLED_DISMISS { market.panel.menu=false; return true; }
        if act<INSTALLED_CHOOSE || act>=INSTALLED_CHOOSE+3 { return false; }
        market.panel.scope=act-INSTALLED_CHOOSE;
        market.panel.menu=false;
        app.reset_changes_scroll=true;
        return true;
    }
    if app.customize_tab!=0 { return false; }
    if act>=INSTALLED_REMOVE { return installed_uninstall(app,act,now); }
    if act==INSTALLED_EDIT {
        market.panel.removing=arena_empty();
        market.panel.editing=!market.panel.editing;
        app.active_editor_id=ED_NONE;
        return true;
    }
    let slot=act-(if market.panel.editing { INSTALLED_TOGGLE } else { INSTALLED_OPEN });
    if slot<0 || slot>=INSTALLED_CAP || !installed_visible(app,slot) || market.panel.tree!=app.active_worktree_id { return false; }
    let skill=slot<SKILL_MAX_COUNT;
    let key=if skill { app.skills[slot].path } else { app.mcp_servers[slot-SKILL_MAX_COUNT].preference };
    if key!=market.panel.keys[slot] { return false; }
    if market.panel.editing { return installed_change(app,slot,key,now); }
    customize_select_tab(app,if skill { 2 } else { 1 });
    market.panel.reveal=slot;
    true
}

fn installed_events(app:AppState&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64) -> bool {
    var dirty=false;
    for e in events {
        if e.kind==gfx::EVENT_FOCUS_LOST { market.panel.menu=false; return true; }
        if e.kind==gfx::EVENT_MOUSE_MOTION {
            let row=tree.hit_target(kgpui::Point {e.x,e.y})-INSTALLED_CHOOSE;
            if row>=0 && row<3 && row!=market.panel.cursor { market.panel.cursor=row; dirty=true; }
        }
        if e.kind!=gfx::EVENT_KEY || !e.down { continue; }
        if e.scancode==gfx::scancode("Escape") { market.panel.menu=false; return true; }
        if e.scancode==gfx::scancode("Return") || e.scancode==gfx::scancode("KP Enter") {
            return installed_action(app,INSTALLED_CHOOSE+market.panel.cursor,now);
        }
        if e.scancode==gfx::scancode("Down") || e.scancode==gfx::scancode("Up") {
            market.panel.cursor=(market.panel.cursor+(if e.scancode==gfx::scancode("Down") { 1 } else { 2 }))%3;
            dirty=true;
        }
    }
    dirty
}

fn installed_tick(app:AppState&,now:i64) -> bool {
    if !installed_active(app) { market.panel.menu=false; return false; }
    let old=market.panel.motion.value;
    var dirty=menu_step(market.panel.motion,market.panel.menu,now,app.reduced_motion) || old!=market.panel.motion.value;
    if market.panel.editing {
        for i in app.skills.len {
            if toggle_step(market.panel.toggles[i],app.skills[i].enabled,now,app.reduced_motion) { dirty=true; }
        }
        for i in app.mcp_servers.len {
            if toggle_step(market.panel.toggles[SKILL_MAX_COUNT+i],app.mcp_servers[i].enabled,now,app.reduced_motion) { dirty=true; }
        }
    }
    dirty
}

fn installed_scope_chip(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let scope=market.panel.scope;
    let project=find_worktree_idx(app,app.active_worktree_id)>=0;
    let who=if app.github_account.signed_in { github_display_name(app) } else { installed_label(app,1) };
    let label=if scope==0 && project { str(who," +1") } else { str(installed_label(app,scope)) };
    let _=ui.container(parent,market_chip(INSTALLED_SCOPE,th,market.panel.menu,INSTALLED_SCOPE).px(8).max_w(166).min_w(0)
        .accessible(kgpui::Role.Button).aria_expanded(market.panel.menu),str("Filter installations: ",installed_label(app,scope))) { u,chip =>
        let _=el_icon(u,chip,if scope==2 { ICON_FOLDER } else { ICON_GLOBE },14,th.ink_muted);
        let _=el_text(u,chip,label,14,th.ink_secondary,418);
        let _=el_icon(u,chip,ICON_CHEVRON_DOWN,12,th.ink_muted);
    };
    let _=ui.child(parent,kgpui::div(uid()).w(1).h(18).bg(th.border));
}
fn installed_scope_menu(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let open=market.panel.menu;
    if !installed_active(app) || (!open && market.panel.motion.value<=0.001) { return; }
    if open {
        let _=ui.child(parent,kgpui::div(uid()).absolute().top(0).left(0).size_full().on_click(INSTALLED_DISMISS),"","Close installation filter");
    }
    var a=market.panel.anchor;
    a.w=192;
    let pop=chat_popup(INSTALLED_MENU,a,110,app,th,market.panel.motion.value,192,open);
    let _=ui.container(parent,pop,"Filter installations") { u,box =>
        for i in 0..3 {
            let label=installed_label(app,i);
            let row=kgpui::div(INSTALLED_CHOOSE+i).flex_row().items_center().w_full().min_w(0).h(32).gap(8).px(8).rounded(8)
                .bg(if market.panel.cursor==i { th.bg_hover } else { rgba(0,0,0,0) }).hover(th.bg_hover).pressed(th.bg_active)
                .accessible(kgpui::Role.MenuItem).aria_selected(i==market.panel.scope).on_click(INSTALLED_CHOOSE+i);
            let _=u.container(box,row,label) { v,r =>
                let _=el_icon(v,r,if i==2 { ICON_FOLDER } else if i==1 { ICON_GLOBE } else { ICON_PLUG },15,th.ink_muted);
                let _=el_label_grow(v,r,label,14,th.ink_primary,418);
                if market.panel.scope==i { let _=el_icon(v,r,ICON_CHECK,14,th.ink_muted); }
            };
        }
    };
}
