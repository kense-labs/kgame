import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kgame from "..";

fn check(ok:bool,message:const u8[:]) {
    if !ok { abort(message); }
}
fn open_menu(app:kgame::AppState&,now:i64) {
    check(kgame::handle_action(app,kgame::ACT_COMPOSER_MENU,now),"open composer actions");
    check(kgame::composer_menu.open && app.active_editor_id==kgame::ED_SEARCH &&
        kgame::composer_menu.count==6 && kgame::ed_search.text.len==0,"fresh search owns focus");
}
fn shortcut(sc:const u8[:]) -> gfx::Event {
    gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode(sc) as i32,down:true,..}
}
fn layout(app:kgame::AppState&,els:kgpui::Elements&,tree:kgpui::Tree&,state:kgpui::State&) {
    kgame::paint_clear();
    kgame::reset_frame_uids();
    let vp=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    check(els.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        kgame::build_composer_menu(u,root,app,kgame::dark_theme());
        let _=u.measure_elements() { text,size => kgpui::Size { text.len*7,20 } };
    },"mount composer menu");
}
fn route(app:kgame::AppState&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64) {
    check(kgame::composer_menu_events(app,tree,events,now),"route menu events");
}
fn check_highlight(els:kgpui::Elements&,tree:kgpui::Tree&,id:i64,selected:bool) {
    let found=tree.ids.get(id);
    guard found else { abort("missing composer row"); }
    let row=els.records[found].element;
    check(!row.has_hover && (row.aria.selected==1)==selected && (row.background.first.alpha>0)==selected,
        "pointer and keyboard must use a single highlight");
}
fn check_mcp_switches(app:kgame::AppState&,els:kgpui::Elements&,tree:kgpui::Tree&,state:kgpui::State&) {
    let home=kgame::turn_private_dir();
    var previous:u8[>..]=[];
    check(home.len>0 && env("HOME",previous) && setenv("HOME",home),"isolated MCP preferences");
    let dir=str(home,"/.kwrok");
    let path=str(dir,"/mcp.json");
    let old_tree=app.integration_tree;
    defer {
        app.mcp_servers.clear();
        app.integration_tree=old_tree;
        let _=setenv("HOME",previous);
        let _=delete_file(str(dir,"/state.json"));
        let _=delete_file(path);
        let _=delete_dir(dir);
        let _=delete_dir(home);
    }
    let raw="{\"mcpServers\":{\"ready\":{\"command\":\"/never/run\",\"args\":[\"not-for-display\"]},\"locked\":{\"command\":\"/never/start\",\"disabled\":true},\"next\":{\"command\":\"/missing\"}}}";
    check(make_dir(dir) && write_file(path,raw),"MCP config fixture");
    app.integration_tree=app.active_worktree_id;
    kgame::load_mcp_configs(app,"");
    check(app.mcp_servers.len==3,"load local servers");
    app.mcp_servers[0].connected=true;
    app.mcp_servers[0].tool_count=1;
    app.mcp_tools.push(kgame::McpToolInfo {server_idx:0,server_name:app.mcp_servers[0].name,name:app.put_txt("read"),..});
    check(kgame::handle_action(app,kgame::ACT_COMPOSER_ITEM+9,438),"open MCP with local servers");
    layout(app,els,tree,state);
    let act=kgame::composer_results.base;
    let box=kgame::element_rect(tree,kgame::COMPOSER_MENU);
    let thumb=kgame::element_rect(tree,act);
    let target=tree.hit_target(kgpui::Point {thumb.x+13,thumb.y+8});
    check(thumb.w==26 && thumb.h==16 && thumb.x+thumb.w==box.x+box.w-14 &&
        els.element_action(tree,target)==act && !kgame::str_contains_ci(els.bytes,"not-for-display"),
        "right-aligned MCP switch and private arguments");
    check(kgame::element_rect(tree,act+1).w==0 && !kgame::handle_action(app,act+1,438),"configuration forbids enabling a server");
    let enter=shortcut("Return");
    let row=kgame::element_rect(tree,kgame::COMPOSER_SERVER+1);
    route(app,tree,[enter,gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:row.x+30,y:row.y+10,..}],438);
    check(kgame::composer_menu.cursor==1 && app.mcp_servers[0].enabled,"Enter before selection or hover toggled a server");
    route(app,tree,[shortcut("Up")],438);
    layout(app,els,tree,state);
    check_highlight(els,tree,kgame::COMPOSER_SERVER,true);
    check_highlight(els,tree,kgame::COMPOSER_SERVER+1,false);
    app.agent_loops.push(kgame::LiveAgentLoop {session_id:7,active:true,waiting_approval:true,..});
    check(kgame::handle_action(app,act,438) && app.mcp_servers[0].connected && app.mcp_tools.len==1,"preserve running tool bindings");
    app.agent_loops.clear();
    check(kgame::handle_action(app,act,438) && !app.mcp_servers[0].enabled && !app.mcp_servers[0].connected &&
        app.mcp_tools.len==0 && !kgame::handle_action(app,act,438),"disable tools once and reject the previous switch");
    var restored=kgame::AppState {..};
    check(kgame::load_default_state(restored),"restore MCP preferences");
    kgame::load_mcp_configs(restored,"");
    check(restored.mcp_servers.len==3 && !restored.mcp_servers[0].enabled && restored.mcp_servers[2].enabled,
        "only the chosen MCP server stays disabled");
    var repeated=enter;
    repeated.repeat=true;
    route(app,tree,[repeated],438);
    check(!app.mcp_servers[0].enabled,"held Enter must not toggle repeatedly");
    route(app,tree,[enter],438);
    var original:u8[>..]=[];
    check(app.mcp_servers[0].enabled && !app.mcp_servers[0].connected && app.mcp_tools.len==0 &&
        kgame::mcp_probe.index<0 && app.disabled_integrations.len==0 && read_file(path,original) && original==raw,
        "keyboard enable must not launch a server or rewrite mcp.json");
    let old=kgame::composer_results.base;
    kgame::editor_set(kgame::ED_SEARCH,"next");
    check(!kgame::handle_action(app,old,438),"filtered switch still active");
    let stale=kgame::composer_results.base+2;
    app.mcp_servers[2].preference=app.put_txt("replacement");
    check(!kgame::handle_action(app,stale,438) && app.mcp_servers[2].enabled,"stale switch changed a different server");
    route(app,tree,[shortcut("Escape")],438);
}
fn check_mcp_page(app:kgame::AppState&,els:kgpui::Elements&,tree:kgpui::Tree&,state:kgpui::State&) {
    let mcp=kgame::ACT_COMPOSER_ITEM+9;
    let enter=shortcut("Return");
    let before=app.customize_mcps;
    open_menu(app,437);
    check(kgame::handle_action(app,mcp,438) && kgame::composer_menu.mcp && kgame::composer_menu.open &&
        app.active_editor_id==kgame::ED_SEARCH && app.top_view==kgame::TopView.Workspace,"open nested MCP menu");
    layout(app,els,tree,state);
    check(kgame::composer_menu.count==0 && kgame::str_contains_ci(els.bytes,".kwrok/mcp.json") &&
        els.element_action(tree,9756)==kgame::ACT_COMPOSER_BACK &&
        els.element_action(tree,9757)==kgame::ACT_COMPOSER_MANAGE_MCP,"empty MCP menu controls and guidance");
    route(app,tree,[shortcut("Escape")],438);
    check(kgame::composer_menu.open && !kgame::composer_menu.mcp && kgame::composer_menu.cursor==5 && !kgame::composer_menu.highlight &&
        !kgame::handle_action(app,kgame::ACT_COMPOSER_MANAGE_MCP,438),"Escape or stale Manage action");
    check_mcp_switches(app,els,tree,state);
    for i in 0..4 {
        app.mcp_servers.push(kgame::McpServerCfg {name:app.put_txt(str("Local ",i)),enabled:i!=1,
            connected:i==0,tool_count:if i==0 { 2 } else { 0 },last_error:if i==2 { app.put_txt("sensitive error") } else { kgame::arena_empty() },..});
    }
    kgame::editor_set(kgame::ED_SEARCH,"MCP");
    let _=kgame::ed_search.select_range(1,2);
    let selection=kgame::ed_search.selection;
    route(app,tree,[enter],438);
    layout(app,els,tree,state);
    let box=kgame::element_rect(tree,kgame::COMPOSER_MENU);
    check(box.w==608 && box.h==186 && kgame::ed_search.text.len==0 && kgame::composer_menu.count==4 &&
        !kgame::str_contains_ci(els.bytes,"sensitive error") && kgame::str_contains_ci(els.bytes,"Local 3"),
        "MCP list geometry, names and redaction");
    check(els.element_action(tree,kgame::COMPOSER_SERVER)==0 &&
        !kgame::handle_action(app,kgame::ACT_COMPOSER_ITEM+6,438),"no server action or stale attachment action");
    kgame::editor_set(kgame::ED_SEARCH,"local 2");
    route(app,tree,[enter],438);
    check(kgame::composer_menu.mcp && kgame::composer_menu.count==1 && kgame::composer_menu.rows[0]==2 &&
        !app.mcp_servers[1].enabled && app.mcp_servers[0].tool_count==2 && app.customize_mcps==before,
        "MCP search must not run, enable or refresh a server");
    route(app,tree,[shortcut("Left")],438);
    check(kgame::composer_menu.mcp && kgame::ed_search.text=="local 2" && kgame::ed_search.selection.cursor==6,
        "Left in MCP search must edit the query");
    kgame::editor_set(kgame::ED_SEARCH,"");
    route(app,tree,[shortcut("Left")],438);
    check(!kgame::composer_menu.mcp && kgame::ed_search.text=="MCP" && kgame::ed_search.selection==selection &&
        app.active_editor_id==kgame::ED_SEARCH,"return to parent query and selection");
    route(app,tree,[enter],438);
    let anchor=kgame::composer_menu.anchor;
    let old_tree=app.integration_tree;
    app.integration_tree=app.active_worktree_id;
    app.mcp_servers[2].configured=true;
    app.mcp_servers[2].preference=app.put_txt("local-2");
    kgame::composer_menu.anchor=kgpui::Rect {8,164,260,44};
    app.viewport_w=276;
    app.viewport_h=360;
    route(app,tree,[shortcut("Up")],438);
    layout(app,els,tree,state);
    let small=kgame::element_rect(tree,kgame::COMPOSER_MENU);
    let manage=kgame::element_rect(tree,9757);
    check(small.x>=8 && small.x+small.w<=268 && manage.w>0 && manage.x+manage.w<=small.x+small.w &&
        kgame::element_rect(tree,kgame::COMPOSER_SERVER+3).h==32,"reachable final server and Manage on narrow window");
    let act=kgame::composer_results.base+2;
    let thumb=kgame::element_rect(tree,act);
    let point=kgpui::Point {thumb.x+13,thumb.y+8};
    check(els.element_action(tree,tree.hit_target(point))==act,"third server switch visible after scrolling");
    route(app,tree,[gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:point.x,y:point.y,..}],438);
    layout(app,els,tree,state);
    check(kgame::composer_menu.cursor==2 && els.element_action(tree,tree.hit_target(point))==act,
        "hover must keep the same MCP switch under the pointer");
    app.integration_tree=old_tree;
    app.viewport_w=1240;
    app.viewport_h=820;
    kgame::composer_menu.anchor=anchor;
    route(app,tree,[shortcut("Tab"),enter],438);
    check(app.top_view==kgame::TopView.Customize && app.customize_tab==1 && kgame::market.managing && !kgame::composer_menu.open &&
        kgame::ed_composer.text=="保留草稿","explicit keyboard Manage navigation");
    check(kgame::handle_action(app,kgame::ACT_NAV_WORKSPACE,439),"return from MCP management");
    open_menu(app,440);
    check(kgame::handle_action(app,mcp,441) && kgame::handle_action(app,kgame::ACT_COMPOSER_MANAGE_MCP,442) &&
        app.top_view==kgame::TopView.Customize && app.customize_tab==1 && kgame::market.managing &&
        kgame::ed_composer.text=="保留草稿","pointer Manage must have the same destination");
}
fn match_action(app:kgame::AppState&,query:const u8[:]) -> i64 {
    kgame::editor_set(kgame::ED_SEARCH,query);
    let _=kgame::composer_menu_tick(app,1500);
    check(kgame::composer_menu.count==1 && kgame::composer_match_action(kgame::composer_menu.rows[0]),query);
    kgame::composer_menu.rows[0]
}
fn search_workspace() {
    let root=kgame::turn_private_dir();
    check(root.len>0,"search fixture");
    let path=str(root,"/说明 orbit.k");
    defer { let _=delete_file(path); let _=delete_dir(root); }
    check(write_file(path,"not part of the menu"),"fixture file");
    var app=kgame::AppState {..};
    app.viewport_w=1000;
    app.viewport_h=820;
    app.active_worktree_id=71;
    app.active_editor_id=kgame::ED_COMPOSER;
    app.reduced_motion=true;
    app.worktrees.push(kgame::WorktreeInfo {id:71,path:app.put_txt(root),..});
    app.sessions.push(kgame::SessionInfo {id:81,worktree_id:71,title:app.put_txt("First thread"),..});
    app.sessions.push(kgame::SessionInfo {id:82,worktree_id:71,draft:app.put_txt("other draft"),title:app.put_txt("Atlas notes"),..});
    app.sessions.push(kgame::SessionInfo {id:83,worktree_id:72,title:app.put_txt("Atlas elsewhere"),..});
    app.sessions.push(kgame::SessionInfo {id:84,worktree_id:71,title:app.put_txt("Atlas old"),archived:true,..});
    app.skills.push(kgame::SkillEntry {name:app.put_txt("orbit-review"),path:app.put_txt(str(root,"/.agents/skills/review/SKILL.md")),..});
    app.skills.push(kgame::SkillEntry {name:app.put_txt("orbit-off"),scope:1,enabled:false,..});
    app.skills.push(kgame::SkillEntry {name:app.put_txt("orbit-foreign"),path:app.put_txt(str(root,"-other/.agents/skills/review/SKILL.md")),..});
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"First",kgame::ProviderKind.Anthropic,81,-1);
    kgame::editor_set(kgame::ED_COMPOSER,"前 后");
    let _=kgame::ed_composer.select_range(2,2);
    kgame::composer_menu.anchor=kgpui::Rect {120,100,608,108};
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    var els=kgpui::Elements {..};
    open_menu(app,1200);
    let old=match_action(app,"@说明");
    layout(app,els,tree,state);
    let box=kgame::element_rect(tree,old);
    check(box.h==32 && els.element_action(tree,tree.hit_target(kgpui::Point {box.x+12,box.y+16}))==old &&
        !kgame::str_contains_ci(els.bytes,"not part of the menu"),"file search row or file contents");
    let chat=match_action(app,"atlas");
    check(!kgame::handle_action(app,old,1500) && kgame::ed_composer.text=="前 后","stale file press");
    app.sessions[1].archived=true;
    check(!kgame::handle_action(app,chat,1500) && app.composer_session==81,"archived chat selected");
    app.sessions[1].archived=false;
    let file=match_action(app,"ORBIT.K");
    check(file!=old && kgame::handle_action(app,file,1500) && !kgame::composer_menu.open &&
        kgame::ed_composer.text=="前 @\"说明 orbit.k\" 后" && kgame::inline_runs.len==1 && app.attachments.len==0,
        "file reference did not insert at the original caret");
    let selection=kgame::ed_composer.selection;
    open_menu(app,1510);
    let _=match_action(app,"atlas");
    route(app,tree,[shortcut("Return")],1520);
    check(app.composer_session==82 && kgame::ed_composer.text=="other draft" && !kgame::composer_menu.open,"chat selection");
    open_menu(app,1530);
    let back=match_action(app,"first thread");
    check(kgame::handle_action(app,back,1540) && kgame::ed_composer.text=="前 @\"说明 orbit.k\" 后" &&
        kgame::ed_composer.selection==selection,"chat switch lost a draft or selection");
    open_menu(app,1550);
    let skill=match_action(app,"技能");
    app.skills[0].enabled=false;
    check(!kgame::handle_action(app,skill,1560),"disabled skill selected");
    app.skills[0].enabled=true;
    check(kgame::handle_action(app,skill,1570) && kgame::ed_composer.text=="前 @\"说明 orbit.k\" 后","skill overwrote an existing draft");
    kgame::editor_set(kgame::ED_COMPOSER,"");
    open_menu(app,1580);
    let _=match_action(app,"orbit-review");
    route(app,tree,[shortcut("Return")],1590);
    check(kgame::ed_composer.text=="/skill orbit-review" && app.active_editor_id==kgame::ED_COMPOSER &&
        app.streams.len==0 && app.messages.len==0 && !kgame::composer_menu.open,"skill must only prepare a command");
    open_menu(app,1600);
    let stale=match_action(app,"orbit.k");
    app.index_owner=72;
    check(!kgame::handle_action(app,stale,1610) && kgame::ed_composer.text=="/skill orbit-review","foreign index reference");
    kgame::close_popovers(app);
    check_slash_actions(app,tree,els,state);
}

fn check_slash_actions(app:kgame::AppState&,tree:kgpui::Tree&,els:kgpui::Elements&,state:kgpui::State&) {
    app.active_editor_id=kgame::ED_COMPOSER;
    kgame::slash_menu.anchor=kgpui::Rect {120,100,608,108};
    kgame::editor_set(kgame::ED_COMPOSER,"/ORBIT");
    check(kgame::slash_show(app,1700) && kgame::slash_menu.count==1 &&
        kgame::slash_menu.rows[0]==kgame::SLASH_TOTAL, "slash search must omit disabled and foreign skills");
    let _=kgame::slash_tick(app,1710);
    kgame::paint_clear();
    kgame::reset_frame_uids();
    check(els.render_elements(tree,state,kgpui::Rect {0,0,1000,820}) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        kgame::build_slash_menu(u,root,app,kgame::dark_theme());
        let _=u.measure_elements() { text,size => kgpui::Size {text.len*7,20} };
    },"render installed skill");
    let action=els.element_action(tree,kgame::SLASH_ROW+kgame::SLASH_TOTAL);
    check(action>=kgame::ACT_SLASH_SKILL && kgame::str_contains_ci(els.bytes,"orbit-review"),"installed skill label and action");
    app.skills[0].enabled=false;
    check(!kgame::handle_action(app,action,1711) && kgame::ed_composer.text=="/ORBIT","changed skill accepted");
    app.skills[0].enabled=true;
    check(kgame::slash_show(app,1712) && !kgame::handle_action(app,action,1713),"old accessibility action selected a new row");
    check(kgame::slash_events(app,tree,[shortcut("Return")],1714) && kgame::ed_composer.text=="/skill orbit-review" &&
        app.messages.len==0 && app.streams.len==0,"slash must prepare a local command without sending");
    kgame::editor_set(kgame::ED_COMPOSER,"/canvas");
    check(kgame::slash_show(app,1720),"canvas shortcut");
    kgame::editor_set(kgame::ED_COMPOSER,"保留正在输入的草稿");
    check(!kgame::handle_action(app,kgame::ACT_SLASH_ITEM+kgame::SLASH_CANVAS,1721) &&
        kgame::ed_composer.text=="保留正在输入的草稿","delayed shortcut replaced newer input");
    kgame::editor_set(kgame::ED_COMPOSER,"/画布");
    check(kgame::slash_show(app,1730) && kgame::slash_menu.count==1 &&
        kgame::slash_events(app,tree,[shortcut("Return")],1731) && app.sessions[0].canvas_pending &&
        kgame::ed_composer.text.len==0 && app.messages.len==0,"prepare canvas in this chat");
    app.sessions[0].canvas_pending=false;
    kgame::editor_set(kgame::ED_COMPOSER,"/create-rule");
    check(kgame::handle_action(app,kgame::ACT_SEND_CHAT,1740) && app.top_view==kgame::TopView.Customize &&
        app.customize_tab==4 && app.active_editor_id==kgame::ED_CUSTOMIZE_RULES && app.messages.len==0 &&
        app.customize_rules_worktree==71 && kgame::ed_composer.text.len==0,"open workspace rules without sending");
    kgame::editor_set(kgame::ED_CUSTOMIZE_RULES,"unsaved rule");
    check(kgame::handle_action(app,kgame::ACT_CUSTOMIZE_TAB_BASE+5,1741) &&
        kgame::handle_action(app,kgame::ACT_CUSTOMIZE_TRY_EXTRA_BASE+kgame::SLASH_RULE-11,1742) &&
        kgame::ed_customize_rules.text=="unsaved rule","Create Rule replaced existing rules");
    write_stdout("PASS slash skill scope, stale press protection, Canvas and Create Rule drafts\n");
}
fn main() {
    kgame::init_editors();
    var app=kgame::AppState {..};
    app.viewport_w=1240;
    app.viewport_h=820;
    app.active_worktree_id=1;
    app.active_editor_id=kgame::ED_COMPOSER;
    app.worktrees.push(kgame::WorktreeInfo {id:1,path:app.put_txt("/nonexistent-kgame-menu-test"),..});
    app.sessions.push(kgame::SessionInfo {id:7,worktree_id:1,permission:kgame::PermissionMode.AskBeforeEdits,..});
    app.sessions.push(kgame::SessionInfo {id:8,worktree_id:1,..});
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"One",kgame::ProviderKind.OpenAI,7,-1);
    kgame::editor_set(kgame::ED_COMPOSER,"保留草稿");
    kgame::composer_menu.anchor=kgpui::Rect {302,273,608,108};
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    var els=kgpui::Elements {..};
    let enter=shortcut("Return");
    let up=shortcut("Up");
    let down=shortcut("Down");
    let esc=shortcut("Escape");
    open_menu(app,0);
    check(kgame::composer_menu_tick(app,50) && kgame::composer_menu.motion.value>0 &&
        kgame::composer_menu.motion.value<1,"100 ms fade");
    let _=kgame::composer_menu_tick(app,120);
    check(kgame::composer_menu.motion.value==1 && !kgame::composer_menu_tick(app,130),"settle after 100 ms");
    layout(app,els,tree,state);
    let box=kgame::element_rect(tree,kgame::COMPOSER_MENU);
    check(box.x==302 && box.y==389 && box.w==608 && box.h==263,"home menu bounds");
    let bar=kgame::element_rect(tree,9752);
    check(bar.x==box.x+1 && bar.w==box.w-2 && bar.h==45,"edge-to-edge search separator");
    check(kgame::element_rect(tree,9200+kgame::ED_SEARCH).h>=30,"missing editor");
    let slots=[0,7,1,8,6,9];
    let icons=[kgame::ICON_PLAN_DRAFT,kgame::ICON_BUG,kgame::ICON_MULTI_DRAFT,kgame::ICON_ASK_DRAFT,kgame::ICON_ATTACH_FILE,kgame::ICON_MCP];
    for i in slots.len {
        check(kgame::composer_menu.rows[i]==slots[i],"mode order");
        let id=kgame::COMPOSER_ITEM+slots[i];
        let r=kgame::element_rect(tree,id);
        check(r.w==596 && r.h==32 && r.y>box.y && r.y+r.h<=box.y+box.h,"visible menu item");
        check(r.x==box.x+6 && r.y==box.y+52+32*i+(if i>=4 { 13 } else { 0 }),"row or separator offset");
        var found=false;
        for slot in kgame::paint_slots {
            if slot.kind!=kgame::PAINT_ICON || slot.a!=icons[i] { continue; }
            let icon=kgame::element_rect(tree,slot.node_id);
            if icon.x==r.x+8 && icon.y==r.y+8 && icon.w==16 && icon.h==16 { found=true; }
        }
        check(found,"missing or misplaced composer action icon");
        check(els.element_action(tree,id)==kgame::ACT_COMPOSER_ITEM+slots[i],"action binding");
        check_highlight(els,tree,id,false);
    }
    route(app,tree,[enter],160);
    check(kgame::composer_menu.open && !kgame::active_plan(app.sessions[0]),"Enter without selection launched Plan");
    route(app,tree,[down],170);
    check(kgame::composer_menu.highlight && kgame::composer_menu.cursor==0,"first Down skips Plan");
    let mcp=kgame::element_rect(tree,kgame::COMPOSER_ITEM+9);
    let hover=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:mcp.x+10,y:mcp.y+10,..};
    route(app,tree,[hover],180);
    check(kgame::composer_menu.cursor==5 && !kgame::composer_menu.mcp,"hover should only highlight MCP");
    state.hover=kgame::COMPOSER_ITEM+9;
    route(app,tree,[up,hover],190);
    layout(app,els,tree,state);
    check_highlight(els,tree,kgame::COMPOSER_ITEM+6,true);
    check_highlight(els,tree,kgame::COMPOSER_ITEM+9,false);
    state.hover=0;
    let item=kgame::element_rect(tree,kgame::COMPOSER_ITEM+8);
    route(app,tree,[gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:item.x+10,y:item.y+10,..}],215);
    check(kgame::composer_menu.cursor==3,"pointer follows displayed row");
    route(app,tree,[esc],220);
    check(!kgame::composer_menu.open && app.active_editor_id==kgame::ED_COMPOSER,"escape focus");
    let _=kgame::composer_menu_tick(app,245);
    layout(app,els,tree,state);
    check(els.element_action(tree,kgame::COMPOSER_ITEM+8)==0,"outgoing menu remains inert");
    let fading=kgame::composer_menu.motion.value;
    open_menu(app,245);
    check(kgame::composer_menu.motion.value==fading,"reverse from displayed opacity");
    route(app,tree,[up],270);
    check(kgame::composer_menu.cursor==5,"wrap up");
    route(app,tree,[down,down,down,enter],285);
    check(!kgame::composer_menu.open && app.sessions[0].multitask && app.streams.len==0,"multitask without launch");
    check(kgame::handle_action(app,kgame::ACT_COMPOSER_MENU,300) &&
        kgame::handle_action(app,kgame::ACT_COMPOSER_ITEM,340) && !app.sessions[0].multitask &&
        kgame::active_plan(app.sessions[0]) && kgame::local_permission(app.sessions[0])==kgame::PermissionMode.PlanOnly &&
        app.sessions[0].permission==kgame::PermissionMode.AskBeforeEdits,"plan applies without overwriting the saved policy");
    open_menu(app,365);
    kgame::editor_set(kgame::ED_SEARCH,"权限");
    let _=kgame::composer_menu_tick(app,390);
    check(kgame::composer_menu.count==1 && kgame::composer_menu.rows[0]==3,"AX search refresh");
    check(!kgame::handle_action(app,kgame::ACT_COMPOSER_ITEM,395),"reject stale filtered row");
    route(app,tree,[enter],400);
    check(app.permission_menu_open && app.permission_index==1 && !kgame::composer_menu.open &&
        kgame::local_permission(app.sessions[0])==kgame::PermissionMode.PlanOnly &&
        app.sessions[0].permission==kgame::PermissionMode.AskBeforeEdits,"permission opens without elevating");
    kgame::close_popovers(app);
    check(kgame::handle_action(app,kgame::ACT_PLAN_MODE,410) && !kgame::active_plan(app.sessions[0]) &&
        kgame::local_permission(app.sessions[0])==kgame::PermissionMode.AskBeforeEdits &&
        app.active_editor_id==kgame::ED_COMPOSER && kgame::ed_composer.text=="保留草稿","exit plan restores the draft and policy");
    open_menu(app,420);
    check(kgame::handle_action(app,kgame::ACT_COMPOSER_ITEM+8,423) &&
        app.sessions[0].draft_mode==kgame::DraftMode.Ask && kgame::local_permission(app.sessions[0])==kgame::PermissionMode.PlanOnly &&
        kgame::ed_composer.text=="保留草稿" && !app.sessions[0].planning,"ask is read only, with original draft");
    app.streams.push(kgame::LiveAiStream {session_id:7,..});
    check(kgame::handle_action(app,kgame::ACT_DEBUG_MODE,424) &&
        kgame::handle_action(app,kgame::ACT_MULTITASK,425) && kgame::handle_action(app,kgame::ACT_PLAN_MODE,426) &&
        app.sessions[0].draft_mode==kgame::DraftMode.Ask && !app.sessions[0].multitask && !app.sessions[0].planning,
        "do not relax permissions during a response");
    app.streams.clear();
    open_menu(app,430);
    kgame::editor_set(kgame::ED_SEARCH,"根本原因");
    route(app,tree,[enter],432);
    check(app.sessions[0].draft_mode==kgame::DraftMode.Debug &&
        kgame::local_permission(app.sessions[0])==kgame::PermissionMode.AskBeforeEdits &&
        app.sessions[1].draft_mode==kgame::DraftMode.Normal,"debug replaces ask without affecting other chats");
    check(kgame::handle_action(app,kgame::ACT_DEBUG_MODE,435) &&
        app.sessions[0].draft_mode==kgame::DraftMode.Normal && kgame::ed_composer.text=="保留草稿","exit debug");
    check_mcp_page(app,els,tree,state);
    app.top_view=kgame::TopView.Workspace;
    app.active_editor_id=kgame::ED_COMPOSER;
    // Resolve the real menu binding without showing a native dialog here.
    open_menu(app,439);
    check(!kgame::handle_action(app,kgame::ACT_COMPOSER_ITEM+10,440),"hidden project picker dispatched");
    check(kgame::composer_menu_dispatch(app,kgame::ACT_COMPOSER_ITEM+6,441)==kgame::ACT_FILE_LOCAL &&
        !kgame::composer_menu.open && !app.palette_open && app.active_editor_id==kgame::ED_COMPOSER &&
        kgame::ed_composer.text=="保留草稿","Attach must open the Mac picker directly");
    for i in 0..2 {
        let query=if i==0 { "project file" } else { "项目文件" };
        open_menu(app,443);
        kgame::editor_set(kgame::ED_SEARCH,query);
        let _=kgame::composer_menu_tick(app,444);
        check(kgame::composer_menu.count==1 && kgame::composer_menu.rows[0]==10 &&
            kgame::composer_menu_dispatch(app,kgame::ACT_COMPOSER_ITEM+6,445)<0,"stale native action after filtering");
        route(app,tree,[enter],446);
        check(app.palette_open && app.picker==kgame::Picker.Mention && app.file_picker &&
            app.file_pick_owner==7 && app.pick_editor==kgame::ED_COMPOSER,"project attachment search");
        kgame::picker_close(app);
        check(app.active_editor_id==kgame::ED_COMPOSER && kgame::ed_composer.text=="保留草稿","cancel project search");
    }
    open_menu(app,450);
    kgame::editor_set(kgame::ED_SEARCH,"none-matches");
    route(app,tree,[down,up,enter],460);
    check(kgame::composer_menu.open && kgame::composer_menu.count==0,"empty query result");
    layout(app,els,tree,state);
    check(kgame::handle_action(app,kgame::ACT_COMPOSER_CLEAR,466) && kgame::composer_menu.count==6,"clear filter");
    route(app,tree,[gfx::Event {kind:gfx::EVENT_TEXT,codepoint:64,..},enter],480);
    check(!kgame::composer_menu.open && app.palette_open && app.picker==kgame::Picker.Mention &&
        app.pick_editor==kgame::ED_COMPOSER && kgame::ed_search.text.len==0,"mention restores focus before handoff");
    kgame::picker_close(app);
    open_menu(app,600);
    kgame::editor_set(kgame::ED_SEARCH,"worktree");
    check(kgame::handle_action(app,kgame::ACT_COMPOSER_ITEM+4,615) &&
        app.palette_open && app.picker==kgame::Picker.Jump,"open worktree picker");
    kgame::picker_close(app);
    check(kgame::str_eq(kgame::ed_composer.text,"保留草稿"),"search changed draft");
    app.messages.push(kgame::ChatMsg {id:123,session_id:7,kind:kgame::MsgKind.UserPrompt,..});
    kgame::composer_menu.anchor=kgpui::Rect {300,710,350,44};
    open_menu(app,700);
    let _=kgame::composer_menu_tick(app,910);
    layout(app,els,tree,state);
    let follow=kgame::element_rect(tree,kgame::COMPOSER_MENU);
    check(follow.x==300 && follow.w==350 && follow.y+follow.h==702,"follow-up opens upward");
    app.viewport_h=360;
    app.viewport_w=330;
    kgame::composer_menu.anchor=kgpui::Rect {12,166,304,44};
    layout(app,els,tree,state);
    let small=kgame::element_rect(tree,kgame::COMPOSER_MENU);
    check(small.x>=8 && small.y>=8 && small.y+small.h<=158 && small.w==304,"small window containment");
    route(app,tree,[up],950);
    layout(app,els,tree,state);
    check(kgame::element_rect(tree,kgame::COMPOSER_ITEM+9).h==32,"scroll last item into view");
    kgame::editor_set(kgame::ED_SEARCH,"settings");
    let _=kgame::composer_menu_tick(app,965);
    layout(app,els,tree,state);
    check(kgame::element_rect(tree,kgame::COMPOSER_ITEM+5).h==32,"settings by search");
    route(app,tree,[enter],970);
    check(app.top_view==kgame::TopView.Settings && app.settings_section==kgame::SettingsSection.Chat &&
        !kgame::composer_menu.open && app.active_editor_id==kgame::ED_NONE,"chat settings");
    app.top_view=kgame::TopView.Workspace;
    app.active_editor_id=kgame::ED_COMPOSER;
    open_menu(app,1000);
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Two",kgame::ProviderKind.OpenAI,8,-1);
    let _=kgame::composer_menu_tick(app,1010);
    check(!kgame::composer_menu.open && !kgame::handle_action(app,kgame::ACT_COMPOSER_ITEM,1020) &&
        app.sessions[1].permission==kgame::PermissionMode.FullAccess,"stale action against another owner");
    open_menu(app,1100);
    route(app,tree,[gfx::Event {kind:gfx::EVENT_FOCUS_LOST,..}],1130);
    check(!kgame::composer_menu.open,"dismiss on focus loss");
    search_workspace();
    write_stdout("PASS composer menu placement, animation, AX filtering, pointer, keyboard, actions and ownership\n");
}
