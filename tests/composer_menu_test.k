import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kwrok from "..";

fn check(ok:bool,message:const u8[:]) {
    if !ok { abort(message); }
}
fn open_menu(app:kwrok::AppState&,now:i64) {
    check(kwrok::handle_action(app,kwrok::ACT_COMPOSER_MENU,now),"open composer actions");
    check(kwrok::composer_menu.open && app.active_editor_id==kwrok::ED_SEARCH &&
        kwrok::composer_menu.count==6 && kwrok::ed_search.text.len==0,"fresh search owns focus");
}
fn shortcut(sc:const u8[:]) -> gfx::Event {
    gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode(sc) as i32,down:true,..}
}
fn layout(app:kwrok::AppState&,els:kgpui::Elements&,tree:kgpui::Tree&,state:kgpui::State&) {
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    let vp=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    check(els.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        kwrok::build_composer_menu(u,root,app,kwrok::dark_theme());
        let _=u.measure_elements() { text,size => kgpui::Size { text.len*7,20 } };
    },"mount composer menu");
}
fn route(app:kwrok::AppState&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64) {
    check(kwrok::composer_menu_events(app,tree,events,now),"route menu events");
}
fn main() {
    kwrok::init_editors();
    var app=kwrok::AppState {..};
    app.viewport_w=1240;
    app.viewport_h=820;
    app.active_worktree_id=1;
    app.active_editor_id=kwrok::ED_COMPOSER;
    app.worktrees.push(kwrok::WorktreeInfo {id:1,path:app.put_txt("/nonexistent-kwork-menu-test"),..});
    app.sessions.push(kwrok::SessionInfo {id:7,worktree_id:1,permission:kwrok::PermissionMode.AskBeforeEdits,..});
    app.sessions.push(kwrok::SessionInfo {id:8,worktree_id:1,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"One",kwrok::ProviderKind.OpenAI,7,-1);
    kwrok::editor_set(kwrok::ED_COMPOSER,"保留草稿");
    kwrok::composer_menu.anchor=kgpui::Rect {302,273,608,108};
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    var els=kgpui::Elements {..};
    let enter=shortcut("Return");
    let up=shortcut("Up");
    let down=shortcut("Down");
    let esc=shortcut("Escape");
    open_menu(app,0);
    check(kwrok::composer_menu_tick(app,50) && kwrok::composer_menu.motion.value>0 &&
        kwrok::composer_menu.motion.value<1,"100 ms fade");
    let _=kwrok::composer_menu_tick(app,120);
    check(kwrok::composer_menu.motion.value==1 && !kwrok::composer_menu_tick(app,130),"settle after 100 ms");
    layout(app,els,tree,state);
    let box=kwrok::element_rect(tree,kwrok::COMPOSER_MENU);
    check(box.x==302 && box.y==389 && box.w==608 && box.h<=320,"home menu bounds");
    check(kwrok::element_rect(tree,9200+kwrok::ED_SEARCH).h>=30,"missing editor");
    let slots=[0,7,1,8,6,9];
    for i in slots.len {
        check(kwrok::composer_menu.rows[i]==slots[i],"mode order");
        let id=kwrok::COMPOSER_ITEM+slots[i];
        let r=kwrok::element_rect(tree,id);
        check(r.w>=590 && r.h==32 && r.y>box.y && r.y+r.h<=box.y+box.h,"visible menu item");
        check(els.element_action(tree,id)==kwrok::ACT_COMPOSER_ITEM+slots[i],"action binding");
    }
    let item=kwrok::element_rect(tree,kwrok::COMPOSER_ITEM+8);
    route(app,tree,[gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:item.x+10,y:item.y+10,..}],215);
    check(kwrok::composer_menu.cursor==3,"pointer follows displayed row");
    route(app,tree,[esc],220);
    check(!kwrok::composer_menu.open && app.active_editor_id==kwrok::ED_COMPOSER,"escape focus");
    let _=kwrok::composer_menu_tick(app,245);
    layout(app,els,tree,state);
    check(els.element_action(tree,kwrok::COMPOSER_ITEM+8)==0,"outgoing menu remains inert");
    let fading=kwrok::composer_menu.motion.value;
    open_menu(app,245);
    check(kwrok::composer_menu.motion.value==fading,"reverse from displayed opacity");
    route(app,tree,[up],270);
    check(kwrok::composer_menu.cursor==5,"wrap up");
    route(app,tree,[down,down,down,enter],285);
    check(!kwrok::composer_menu.open && app.sessions[0].multitask && app.streams.len==0,"multitask without launch");
    check(kwrok::handle_action(app,kwrok::ACT_COMPOSER_MENU,300) &&
        kwrok::handle_action(app,kwrok::ACT_COMPOSER_ITEM,340) && !app.sessions[0].multitask &&
        kwrok::active_plan(app.sessions[0]) && kwrok::local_permission(app.sessions[0])==kwrok::PermissionMode.PlanOnly &&
        app.sessions[0].permission==kwrok::PermissionMode.AskBeforeEdits,"plan applies without overwriting the saved policy");
    open_menu(app,365);
    kwrok::editor_set(kwrok::ED_SEARCH,"权限");
    let _=kwrok::composer_menu_tick(app,390);
    check(kwrok::composer_menu.count==1 && kwrok::composer_menu.rows[0]==3,"AX search refresh");
    check(!kwrok::handle_action(app,kwrok::ACT_COMPOSER_ITEM,395),"reject stale filtered row");
    route(app,tree,[enter],400);
    check(app.permission_menu_open && app.permission_index==1 && !kwrok::composer_menu.open &&
        kwrok::local_permission(app.sessions[0])==kwrok::PermissionMode.PlanOnly &&
        app.sessions[0].permission==kwrok::PermissionMode.AskBeforeEdits,"permission opens without elevating");
    kwrok::close_popovers(app);
    check(kwrok::handle_action(app,kwrok::ACT_PLAN_MODE,410) && !kwrok::active_plan(app.sessions[0]) &&
        kwrok::local_permission(app.sessions[0])==kwrok::PermissionMode.AskBeforeEdits &&
        app.active_editor_id==kwrok::ED_COMPOSER && kwrok::ed_composer.text=="保留草稿","exit plan restores the draft and policy");
    open_menu(app,420);
    check(kwrok::handle_action(app,kwrok::ACT_COMPOSER_ITEM+8,423) &&
        app.sessions[0].draft_mode==kwrok::DraftMode.Ask && kwrok::local_permission(app.sessions[0])==kwrok::PermissionMode.PlanOnly &&
        kwrok::ed_composer.text=="保留草稿" && !app.sessions[0].planning,"ask is read only, with original draft");
    app.streams.push(kwrok::LiveAiStream {session_id:7,..});
    check(kwrok::handle_action(app,kwrok::ACT_DEBUG_MODE,424) &&
        kwrok::handle_action(app,kwrok::ACT_MULTITASK,425) && kwrok::handle_action(app,kwrok::ACT_PLAN_MODE,426) &&
        app.sessions[0].draft_mode==kwrok::DraftMode.Ask && !app.sessions[0].multitask && !app.sessions[0].planning,
        "do not relax permissions during a response");
    app.streams.clear();
    open_menu(app,430);
    kwrok::editor_set(kwrok::ED_SEARCH,"根本原因");
    route(app,tree,[enter],432);
    check(app.sessions[0].draft_mode==kwrok::DraftMode.Debug &&
        kwrok::local_permission(app.sessions[0])==kwrok::PermissionMode.AskBeforeEdits &&
        app.sessions[1].draft_mode==kwrok::DraftMode.Normal,"debug replaces ask without affecting other chats");
    check(kwrok::handle_action(app,kwrok::ACT_DEBUG_MODE,435) &&
        app.sessions[0].draft_mode==kwrok::DraftMode.Normal && kwrok::ed_composer.text=="保留草稿","exit debug");
    open_menu(app,437);
    check(kwrok::handle_action(app,kwrok::ACT_COMPOSER_ITEM+9,438) &&
        app.top_view==kwrok::TopView.Customize && app.customize_tab==1 && !kwrok::composer_menu.open,"open MCPs");
    app.top_view=kwrok::TopView.Workspace;
    app.active_editor_id=kwrok::ED_COMPOSER;
    open_menu(app,450);
    kwrok::editor_set(kwrok::ED_SEARCH,"none-matches");
    route(app,tree,[down,up,enter],460);
    check(kwrok::composer_menu.open && kwrok::composer_menu.count==0,"empty query result");
    layout(app,els,tree,state);
    check(kwrok::handle_action(app,kwrok::ACT_COMPOSER_CLEAR,466) && kwrok::composer_menu.count==6,"clear filter");
    route(app,tree,[gfx::Event {kind:gfx::EVENT_TEXT,codepoint:64,..},enter],480);
    check(!kwrok::composer_menu.open && app.palette_open && app.picker==kwrok::Picker.Mention &&
        app.pick_editor==kwrok::ED_COMPOSER && kwrok::ed_search.text.len==0,"mention restores focus before handoff");
    kwrok::picker_close(app);
    open_menu(app,600);
    kwrok::editor_set(kwrok::ED_SEARCH,"worktree");
    check(kwrok::handle_action(app,kwrok::ACT_COMPOSER_ITEM+4,615) &&
        app.palette_open && app.picker==kwrok::Picker.Jump,"open worktree picker");
    kwrok::picker_close(app);
    check(kwrok::str_eq(kwrok::ed_composer.text,"保留草稿"),"search changed draft");
    app.messages.push(kwrok::ChatMsg {id:123,session_id:7,kind:kwrok::MsgKind.UserPrompt,..});
    kwrok::composer_menu.anchor=kgpui::Rect {300,710,350,44};
    open_menu(app,700);
    let _=kwrok::composer_menu_tick(app,910);
    layout(app,els,tree,state);
    let follow=kwrok::element_rect(tree,kwrok::COMPOSER_MENU);
    check(follow.x==300 && follow.w==350 && follow.y+follow.h==702,"follow-up opens upward");
    app.viewport_h=360;
    app.viewport_w=330;
    kwrok::composer_menu.anchor=kgpui::Rect {12,166,304,44};
    layout(app,els,tree,state);
    let small=kwrok::element_rect(tree,kwrok::COMPOSER_MENU);
    check(small.x>=8 && small.y>=8 && small.y+small.h<=158 && small.w==304,"small window containment");
    route(app,tree,[up],950);
    layout(app,els,tree,state);
    check(kwrok::element_rect(tree,kwrok::COMPOSER_ITEM+9).h==32,"scroll last item into view");
    kwrok::editor_set(kwrok::ED_SEARCH,"settings");
    let _=kwrok::composer_menu_tick(app,965);
    layout(app,els,tree,state);
    check(kwrok::element_rect(tree,kwrok::COMPOSER_ITEM+5).h==32,"settings by search");
    route(app,tree,[enter],970);
    check(app.top_view==kwrok::TopView.Settings && app.settings_section==kwrok::SettingsSection.Chat &&
        !kwrok::composer_menu.open && app.active_editor_id==kwrok::ED_NONE,"chat settings");
    app.top_view=kwrok::TopView.Workspace;
    app.active_editor_id=kwrok::ED_COMPOSER;
    open_menu(app,1000);
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Two",kwrok::ProviderKind.OpenAI,8,-1);
    let _=kwrok::composer_menu_tick(app,1010);
    check(!kwrok::composer_menu.open && !kwrok::handle_action(app,kwrok::ACT_COMPOSER_ITEM,1020) &&
        app.sessions[1].permission==kwrok::PermissionMode.FullAccess,"stale action against another owner");
    open_menu(app,1100);
    route(app,tree,[gfx::Event {kind:gfx::EVENT_FOCUS_LOST,..}],1130);
    check(!kwrok::composer_menu.open,"dismiss on focus loss");
    write_stdout("PASS composer menu placement, animation, AX filtering, pointer, keyboard, actions and ownership\n");
}
