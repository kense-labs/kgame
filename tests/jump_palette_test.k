import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kgame from "..";

fn check(ok: bool, message: const u8[:]) {
    if !ok { abort(message); }
}
fn key(sc: const u8[:], mods: i32 = 0) -> gfx::Event {
    gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode(sc) as i32,mods:mods,down:true,..}
}
fn route(app: kgame::AppState&, tree: kgpui::Tree&, events: const gfx::Event[:], now: i64) {
    check(kgame::jump_events(app,tree,events,now), "jump events rejected");
}
fn settle(app: kgame::AppState&) {
    app.motion.cur_palette_modal=1.0;
}
fn open_jump(app: kgame::AppState&, now: i64) {
    check(kgame::handle_action(app,kgame::ACT_JUMP,now) && app.palette_open && app.picker==kgame::Picker.Jump,"open jump");
    check(app.active_editor_id==kgame::ED_SEARCH,"search focus");
    settle(app);
}
fn mount(app: kgame::AppState&, els: kgpui::Elements&, tree: kgpui::Tree&, state: kgpui::State&, book: kgame::FontBook&) {
    settle(app);
    kgame::paint_clear();
    kgame::reset_frame_uids();
    let vp=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    check(els.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        kgame::build_command_palette(u,root,app,kgame::dark_theme());
        let _=u.measure_fonts(book.ui_faces,14,2);
    },"mount jump palette");
}
fn click_node(app: kgame::AppState&, els: kgpui::Elements&, tree: kgpui::Tree&, id: i64, now: i64) {
    let r=kgame::element_rect(tree,id);
    check(r.w>0 && r.h>0,str("missing ",id));
    let action=els.element_action(tree,id);
    check(action>0 && kgame::ui_action(app,action,now),str("click ",id," action ",action));
}
fn has_action(app: kgame::AppState&, action: i64) -> bool {
    for row in app.pick_rows { if row.action==action { return true; } }
    false
}
fn row_index(app: kgame::AppState&, action: i64) -> i64 {
    for i in app.pick_rows.len { if app.pick_rows[i].action==action { return i; } }
    -1
}
fn choose_action(app: kgame::AppState&, action: i64, now: i64) -> bool {
    let i=row_index(app,action);
    i>=0 && kgame::jump_choose(app,i,now)
}
fn first_action(app: kgame::AppState&) -> i64 {
    check(app.pick_rows.len>0,"empty palette");
    app.pick_rows[0].action
}
fn recent_has(app: kgame::AppState&, action: i64) -> bool {
    for i in min(6,app.pick_rows.len) {
        if app.pick_rows[i].action==action { return true; }
    }
    false
}

fn fixture(app: kgame::AppState&) {
    app.viewport_w=1280;
    app.viewport_h=860;
    app.dark_mode=true;
    app.zh_locale=true;
    app.window_focused=true;
    app.reduced_motion=true;
    app.top_view=kgame::TopView.Workspace;
    app.next_id=1000;
    app.projects.push(kgame::ProjectInfo {id:1,name:app.put_txt("Alpha"),path:app.put_txt("/tmp/kgame-jump-a"),is_git:true,..});
    app.projects.push(kgame::ProjectInfo {id:2,name:app.put_txt("Beta"),path:app.put_txt("/tmp/kgame-jump-b"),is_git:true,..});
    app.worktrees.push(kgame::WorktreeInfo {id:10,project_id:1,name:app.put_txt("Alpha"),branch:app.put_txt("main"),path:app.put_txt("/tmp/kgame-jump-a"),is_primary:true,..});
    app.worktrees.push(kgame::WorktreeInfo {id:11,project_id:1,name:app.put_txt("feat-jump"),branch:app.put_txt("feat/jump"),path:app.put_txt("/tmp/kgame-jump-a-wt"),..});
    app.worktrees.push(kgame::WorktreeInfo {id:20,project_id:2,name:app.put_txt("Beta"),branch:app.put_txt("develop"),path:app.put_txt("/tmp/kgame-jump-b"),is_primary:true,..});
    app.active_project_id=1;
    app.active_worktree_id=10;
    app.sessions.push(kgame::SessionInfo {id:100,worktree_id:10,title:app.put_txt("Needs you"),status:kgame::AgentStatus.NeedsYou,unread:true,..});
    app.sessions.push(kgame::SessionInfo {id:101,worktree_id:10,title:app.put_txt("Working"),status:kgame::AgentStatus.Working,..});
    app.sessions.push(kgame::SessionInfo {id:102,worktree_id:10,title:app.put_txt("Idle current"),status:kgame::AgentStatus.Idle,..});
    app.sessions.push(kgame::SessionInfo {id:103,worktree_id:11,kar_turns:2,title:app.put_txt("Done elsewhere"),status:kgame::AgentStatus.Ready,worked_secs:12,..});
    app.sessions.push(kgame::SessionInfo {id:104,worktree_id:20,title:app.put_txt("Beta chat"),status:kgame::AgentStatus.Ready,unread:true,..});
    app.sessions.push(kgame::SessionInfo {id:105,worktree_id:10,title:app.put_txt("Archived"),unread:true,archived:true,..});
    let current=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Idle current",kgame::ProviderKind.OpenAI,102,-1);
    let term=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Terminal,"zsh · Alpha",kgame::ProviderKind.Shell,100,-1);
    let editor=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Editor,"navigation.k",kgame::ProviderKind.Anthropic,100,0);
    app.documents.push(kgame::Document {dir:app.put_txt("/tmp/kgame-jump-a"),path:app.put_txt("src/navigation.k"),..});
    let ei=kgame::find_tab_idx(app,editor);
    check(ei>=0,"editor tab");
    app.tabs[ei].file_idx=0;
    let needs=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Needs you",kgame::ProviderKind.OpenAI,100,-1);
    check(kgame::select_tab(app,current,10),"select idle current");
    app.terminals.push(kgame::LivePty {key:term,worktree_id:10,running:true,attempted:true,count:2,revision:3,..});
    // Seed wall-clock activity without writing personal files.
    kgame::jump_observe(app,1000);
    app.sessions[0].new_output=true;
    app.sessions[3].new_output=true;
    app.terminals[0].revision=4;
    kgame::jump_observe(app,5000);
    for si in app.sessions.len { app.sessions[si].new_output=false; }
    app.wt_back.push(11);
    app.wt_back.push(20);
    check(current>0 && needs>0 && term>0 && editor>0,"fixture tabs");
}

fn main() {
    kgame::init_editors();
    var book=kgame::FontBook {..};
    kgame::load_system_fonts(book);
    var app=kgame::AppState {..};
    fixture(app);
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    var state=kgpui::State {..};
    app.active_editor_id=kgame::ED_COMPOSER;
    kgame::editor_set(kgame::ED_COMPOSER,"preserve draft");
    open_jump(app,6000);
    check(app.pick_editor==kgame::ED_COMPOSER && !app.pty_focused,"saved focus");
    var needs_action=kgame::ACT_SELECT_SESS_BASE+100;
    for t in app.tabs {
        if t.session_id==100 && t.kind==kgame::PaneKind.Chat { needs_action=kgame::ACT_SELECT_TAB_BASE+t.id; break; }
    }
    check(app.pick_rows.len>0 && first_action(app)==needs_action,"needs-you ranks first");
    check(has_action(app,kgame::ACT_SELECT_SESS_BASE+101),"working session listed");
    check(!recent_has(app,kgame::ACT_SELECT_SESS_BASE+102),"idle current session omitted");
    check(!recent_has(app,kgame::ACT_SELECT_TAB_BASE+app.active_tab_g0),"idle current tab omitted");
    check(!has_action(app,kgame::ACT_SELECT_SESS_BASE+105),"archived chat hidden");
    check(kgame::jump.shortcuts>0 && kgame::jump.shortcuts<=6,"digit shortcuts capped");

    // Freeze: later activity must not reshuffle membership/order while open.
    let frozen=first_action(app);
    let count=app.pick_rows.len;
    app.sessions[2].status=kgame::AgentStatus.NeedsYou;
    app.sessions[2].unread=true;
    app.sessions[2].new_output=true;
    kgame::jump_observe(app,9000);
    kgame::picker_refresh(app,true);
    check(first_action(app)==frozen && app.pick_rows.len==count,"recent list reshuffled while open");

    check(has_action(app,kgame::ACT_SELECT_WT_BASE+11) || has_action(app,kgame::ACT_SELECT_WT_BASE+20),"recent worktrees");
    check(has_action(app,kgame::ACT_JUMP_PROJECT+0),"project rows");

    mount(app,els,tree,state,book);
    check(kgame::element_rect(tree,kgame::JUMP_PANEL).w>=500,"palette panel");
    check(kgame::element_rect(tree,9200+kgame::ED_SEARCH).h>=30,"search field");
    let first_row=kgame::jump_node(frozen);
    check(kgame::element_rect(tree,first_row).h>=30,"first destination row");
    check(els.element_action(tree,first_row)==kgame::jump_click(0),"stable click slot");

    // Typed query mixes tabs/worktrees and keeps create-worktree as a fallback.
    kgame::editor_set(kgame::ED_SEARCH,"feat/jump");
    kgame::picker_refresh(app);
    check(has_action(app,kgame::ACT_SELECT_WT_BASE+11),"typed worktree match");
    var editor_id= -1;
    for t in app.tabs { if t.kind==kgame::PaneKind.Editor { editor_id=t.id; break; } }
    kgame::editor_set(kgame::ED_SEARCH,"navigation");
    kgame::picker_refresh(app);
    check(editor_id>0 && has_action(app,kgame::ACT_SELECT_TAB_BASE+editor_id),"editor tab match");
    kgame::editor_set(kgame::ED_SEARCH,"brand-new-tree");
    kgame::picker_refresh(app);
    check(app.pick_rows.len>=1 && app.pick_rows[app.pick_rows.len-1].action==kgame::ACT_OPEN_CREATE_MODAL,"create worktree row");

    // Mixed preview + See more expansion. Close first so later fixture
    // mutation cannot rewrite the restored composer draft via bind_composer.
    kgame::picker_close(app);
    check(app.active_editor_id==kgame::ED_COMPOSER && kgame::str_eq(kgame::ed_composer.text,"preserve draft"),"restore focus/draft");
    for i in 0..8 {
        let sid=kgame::alloc_id(app);
        app.sessions.push(kgame::SessionInfo {id:sid,worktree_id:10,title:app.put_txt(str("alpha chat ",i)),..});
    }
    for i in 0..8 {
        app.worktrees.push(kgame::WorktreeInfo {id:30+i,project_id:1,name:app.put_txt(str("alpha-tree-",i)),branch:app.put_txt(str("alpha/",i)),path:app.put_txt(str("/tmp/kgame-jump-a-",i)),..});
    }
    open_jump(app,10000);
    kgame::editor_set(kgame::ED_SEARCH,"alpha");
    kgame::picker_refresh(app);
    check(has_action(app,kgame::ACT_JUMP_TABS) && has_action(app,kgame::ACT_JUMP_TREES),"mixed see-more rows");
    let before=app.pick_rows.len;
    check(choose_action(app,kgame::ACT_JUMP_TABS,10010) && app.pick_rows.len>before,"expand tabs");
    // Trimmed whitespace is not a query change; a real edit must reset expansion.
    kgame::editor_set(kgame::ED_SEARCH,"alph");
    kgame::picker_refresh(app);
    kgame::editor_set(kgame::ED_SEARCH,"alpha");
    kgame::picker_refresh(app);
    check(kgame::jump.more_tabs==0 && kgame::jump.more_trees==0,"query change resets expansion");

    // Tab filter menu + chips + remove. Closing discards temporary scope.
    route(app,tree,[key("Tab")],10100);
    check(kgame::jump.filter && has_action(app,kgame::ACT_JUMP_ALL),"filter menu");
    check(choose_action(app,kgame::ACT_JUMP_SCOPE+1,10110) && !kgame::jump.filter,"select Beta scope");
    check(kgame::jump.scope.len==1 && kgame::jump.scope[0]==2,"scope retained");
    mount(app,els,tree,state,book);
    check(kgame::element_rect(tree,kgame::jump_node(kgame::ACT_JUMP_REMOVE+1)).h>0,"scope chip");
    check(kgame::jump_action(app,kgame::ACT_JUMP_REMOVE+1,10120) && kgame::jump.scope.len==0,"remove chip");
    app.sidebar_chat_filter=1;
    kgame::picker_close(app);
    open_jump(app,10200);
    check(kgame::jump.scope.len==1 && kgame::jump.scope[0]==1,"sidebar scope seed");
    kgame::jump.scope.push(2);
    kgame::picker_close(app);
    open_jump(app,10210);
    check(kgame::jump.scope.len==1 && kgame::jump.scope[0]==1,"closing discards temporary chips");

    // Digits and Enter / click jump. Jumping into a chat reloads composer,
    // so re-seed the draft before the final Escape restore check.
    kgame::editor_set(kgame::ED_SEARCH,"");
    kgame::picker_refresh(app);
    check(kgame::jump_digit(app,1,10300) || kgame::jump_action(app,kgame::ACT_SPLIT_SINGLE,10300),"digit shortcut");
    check(!app.palette_open,"digit closed palette");
    open_jump(app,10400);
    kgame::editor_set(kgame::ED_SEARCH,"");
    kgame::picker_refresh(app);
    app.palette_selected=0;
    route(app,tree,[key("Return")],10410);
    check(!app.palette_open && app.active_editor_id!=kgame::ED_SEARCH,"enter closed palette");
    open_jump(app,10500);
    mount(app,els,tree,state,book);
    let row=kgame::jump_node(first_action(app));
    click_node(app,els,tree,row,10510);
    check(!app.palette_open,"click closed palette");
    app.active_editor_id=kgame::ED_COMPOSER;
    kgame::editor_set(kgame::ED_COMPOSER,"preserve draft");
    open_jump(app,10600);
    route(app,tree,[key("Escape")],10610);
    check(!app.palette_open && app.active_editor_id==kgame::ED_COMPOSER &&
        kgame::str_eq(kgame::ed_composer.text,"preserve draft"),"escape restores draft focus");

    let full="Alpha/feat/jump/src/navigation.k";
    let suffix=kgame::jump_suffix(full,120.0);
    check(kgame::str_contains_ci(suffix,"navigation.k") && suffix.len<full.len+4,"path suffix keeps end");
    check(kgame::jump_suffix(full,400.0).len==full.len,"path suffix fits");

    check(app.kar_store_dir.len==0 && app.streams.len==0,"no chat/provider side effects");
    kgame::out_line("PASS jump palette: freeze, omit idle, mixed sort, see more, Tab scope, digits, focus restore");
}
