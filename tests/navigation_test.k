import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import math;
import os;
import kwrok from "..";

fn check(ok: bool, message: const u8[:]) {
    if !ok { abort(message); }
}
fn pick(app: kwrok::AppState&, mode: kwrok::Picker, q: const u8[:]) {
    kwrok::picker_open(app, mode);
    while kwrok::index_step(app) {}
    kwrok::editor_set(kwrok::ED_SEARCH, q);
    kwrok::picker_refresh(app);
}
fn choose(app: kwrok::AppState&) {
    check(app.palette_selected >= 0, "no selection");
    check(kwrok::handle_action(app, kwrok::ACT_PICK_ROW + app.palette_selected - kwrok::picker_start(app), 100), "pick failed");
    check(!app.palette_open, "palette did not close");
}
fn restart_layout(root: const u8[:]) {
    var original = kwrok::AppState { .. };
    original.active_worktree_id = 320;
    original.worktrees.push(kwrok::WorktreeInfo { id: 320, path: original.put_txt(root), .. });
    original.sessions.push(kwrok::SessionInfo { id: 400, worktree_id: 320, kar_chat_id: original.put_txt("chat-abc"), draft: original.put_txt("draft-do-not-save"), .. });
    original.split_layout = kwrok::SplitLayout.TripleOrca;
    original.split_ratio = 0.6100;
    original.right_split_ratio = 0.4100;
    let _ = kwrok::ensure_pane_tab(original,0,kwrok::PaneKind.Chat,"dialog",kwrok::ProviderKind.OpenAI,400,-1);
    let _ = kwrok::ensure_pane_tab(original,0,kwrok::PaneKind.Terminal,"shell",kwrok::ProviderKind.Shell,400,-1);
    let _ = kwrok::ensure_pane_tab(original,2,kwrok::PaneKind.Diff,"Diff",kwrok::ProviderKind.Anthropic,400,0);
    original.focused_group = 1;
    check(kwrok::open_document(original,"B.k",1,1,1),"open before saving layout");
    kwrok::editor_set(kwrok::ED_CODE,"draft-do-not-save");
    original.editor_file_dirty = true;
    let state = kwrok::serialize_state_json(original);
    check(!kwrok::str_contains_ci(state,"draft-do-not-save"),"draft in layout");
    var restored = kwrok::AppState { .. };
    restored.next_id = 900;
    restored.viewport_w = 1500;
    check(kwrok::apply_state_json(restored,state) && kwrok::str_eq(restored.txt(restored.last_tree),root),"last worktree path");
    restored.worktrees.push(kwrok::WorktreeInfo { id: 821, path: restored.put_txt(root), .. });
    restored.sessions.push(kwrok::SessionInfo { id: 822,worktree_id: 821,kar_chat_id: restored.put_txt("chat-abc"), .. });
    let unopened = kwrok::serialize_state_json(restored);
    check(kwrok::str_contains_ci(unopened,"B.k"),"unvisited layout dropped");
    kwrok::switch_active_worktree(restored,821,10,false);
    check(restored.wt_history_prev<0 && restored.wt_history_next<0,"restoring panes created a worktree visit");
    check(restored.tabs.len==4 && restored.tabs[0].session_id==822 && restored.tabs[0].kind == kwrok::PaneKind.Chat,"chat not remapped");
    check(restored.split_layout == kwrok::SplitLayout.TripleOrca && restored.focused_group==1 && restored.active_tab_g0==restored.tabs[1].id && restored.active_tab_g2==restored.tabs[2].id,"layout and active tabs");
    check(restored.split_ratio > 0.609 && restored.split_ratio < 0.611 && restored.right_split_ratio > 0.409 && restored.right_split_ratio < 0.411,"split ratios");
    check(restored.active_editor_id==kwrok::ED_CODE && restored.editor_doc >= 0 && kwrok::str_eq(restored.txt(restored.editor_file_path),"B.k") && !restored.editor_file_dirty && !kwrok::str_contains_ci(kwrok::ed_code.text,"do-not-save"),"restore clean file");
    check(restored.terminals.len==0 && restored.streams.len==0,"layout restarted process");
    kwrok::out_line("PASS cold layout restore, tab order, 3 groups, fresh session ids, clean file and private drafts");
}

fn main() {
    kwrok::init_editors();
    var app = kwrok::AppState { .. };
    app.next_id = 5000;
    let root = str("/tmp/kwork-nav-", getpid());
    check(make_dir(root), "temporary folder");
    let dir = str(root,"/nested");
    check(make_dir(dir), "nested folder");
    let more = str(dir,"/deep");
    check(make_dir(more), "deep folder");
    let deep = str(more,"/中文");
    check(make_dir(deep), "unicode folder");
    let path = str(deep,"/hello world.k");
    var large: u8[>..] = [];
    for _ in 0..10000 { large.append("你好 world\n"); }
    large.append("tail\n");
    check(write_file(path,large), "write fixture");
    check(write_file(str(root,"/B.k"),"b"), "write b");
    check(write_file(str(root,"/invalid"),"a\x00b"), "write binary");
    check(symlink(root,str(dir,"/loop")), "symlink");
    app.projects.push(kwrok::ProjectInfo { id: 5001, name: app.put_txt("Project"), path: app.put_txt(root), .. });
    app.worktrees.push(kwrok::WorktreeInfo { id: 5002, project_id: 5001, name: app.put_txt("Desktop"), branch: app.put_txt("feature/quick"), path: app.put_txt(root), .. });
    app.active_worktree_id = 5002;
    app.active_project_id = 5001;
    app.sessions.push(kwrok::SessionInfo { id: 5801, worktree_id: 5002, title: app.put_txt("重构搜索"), .. });
    kwrok::scan_workspace_files(app,root);
    check(app.files.len == 3 && app.files[0].is_dir,"collapsed root");
    for level in 0..3 {
        check(kwrok::handle_action(app,kwrok::ACT_FILE_OPEN_BASE+level,0),"expand nested directory");
    }
    check(app.files.len == 6 && kwrok::str_eq(kwrok::tree_text(app,app.files[3].path),"nested/deep/中文/hello world.k"),"expanded tree or symlink");
    let _ = kwrok::handle_action(app,kwrok::ACT_FILE_OPEN_BASE,0);
    check(app.files.len == 3,"collapse folder");
    let _ = kwrok::handle_action(app,kwrok::ACT_FILE_OPEN_BASE,0);
    let _ = kwrok::handle_action(app,kwrok::ACT_FILES_REFRESH,0);
    check(app.files.len == 6,"restore expanded subtree");
    app.active_editor_id = kwrok::ED_COMPOSER;
    kwrok::editor_set(kwrok::ED_COMPOSER,"Review ");
    pick(app,kwrok::Picker.Mention,"中文 hello");
    check(app.index_files.len == 3 && app.pick_rows.len == 1,"deep search and symlink exclusion");
    choose(app);
    check(kwrok::str_eq(kwrok::ed_composer.text, "Review @\"nested/deep/中文/hello world.k\" "), "mention insertion");
    check(kwrok::ed_composer.undo() && kwrok::str_eq(kwrok::ed_composer.text,"Review "), "mention undo");
    pick(app,kwrok::Picker.Files,"hello:9000:2");
    choose(app);
    check(kwrok::ed_code.selection.cursor == 8999*9+1, "grapheme location");
    check(kwrok::str_eq(kwrok::ed_code.text,large), "file truncated");
    let first = app.active_tab_g0;
    check(kwrok::ed_code.insert_text("edited"),"edit");
    app.editor_file_dirty = true;
    app.viewport_w = 1520;
    app.split_layout = kwrok::SplitLayout.SplitHorizontal;
    app.focused_group = 1;
    pick(app,kwrok::Picker.Files,"b.k");
    choose(app);
    let second = app.active_tab_g1;
    check(second > 0 && app.active_tab_g0 == first && app.focused_group == 1,"split editor groups");
    check(kwrok::handle_action(app,kwrok::ACT_FOCUS_GROUP_BASE,101) && app.focused_group == 0 && app.editor_file_dirty,"focus first group");
    check(kwrok::handle_action(app,kwrok::ACT_FOCUS_GROUP_BASE+1,101) && app.focused_group == 1 && !app.editor_file_dirty,"focus second group");
    check(kwrok::handle_action(app,kwrok::ACT_SPLIT_SINGLE,101) && app.editor_file_dirty,"fold editor split");
    check(kwrok::handle_action(app,kwrok::ACT_SELECT_TAB_BASE+second,101) && app.focused_group == 0 && app.active_tab_g1 == -1,"reopen folded editor");
    check(app.active_tab_g0 != first && kwrok::str_eq(kwrok::ed_code.text,"b"),"independent tabs");
    check(!kwrok::load_file_into_code_editor(app,root,"invalid") && kwrok::str_eq(kwrok::ed_code.text,"b"), "binary replaced active document");
    check(kwrok::handle_action(app,kwrok::ACT_SELECT_TAB_BASE+first,101),"reselect editor");
    check(app.editor_file_dirty && kwrok::str_contains_ci(kwrok::ed_code.text,"edited"),"lost draft");
    check(!kwrok::save_active_code_file(app,dir,102), "cross-worktree write");
    check(kwrok::save_active_code_file(app,root,103),"save");
    var saved: u8[>..] = [];
    check(read_file(path,saved) && saved.len == large.len+6 && kwrok::str_eq(saved[saved.len-5..],"tail\n"), "saved tail");
    check(write_file(path,"external"),"external write");
    check(!kwrok::save_active_code_file(app,root,104),"overwrote external edit");
    pick(app,kwrok::Picker.Jump,"feature/quick");
    check(app.pick_rows.len >= 1,"branch search");
    let _ = kwrok::handle_action(app,kwrok::ACT_CLOSE_MODALS,105);
    check(app.active_editor_id == kwrok::ED_CODE,"restore focus");
    pick(app,kwrok::Picker.Jump,"重构搜索");
    choose(app);
    check(kwrok::active_session_id(app) == 5801 && app.active_editor_id == kwrok::ED_COMPOSER,"session routing");
    app.sessions.push(kwrok::SessionInfo { id: 5802, worktree_id: 5002, title: app.put_txt("Another chat"), .. });
    kwrok::editor_set(kwrok::ED_COMPOSER,"草稿 Draft A");
    let _ = kwrok::ed_composer.select_range(1,2);
    let _ = kwrok::handle_action(app,kwrok::ACT_SELECT_SESS_BASE+5802,106);
    check(kwrok::ed_composer.text.len == 0,"draft leaked to another chat");
    kwrok::editor_set(kwrok::ED_COMPOSER,"Draft B");
    app.streams.push(kwrok::LiveAiStream { session_id: 5802, .. });
    let _ = kwrok::handle_action(app,kwrok::ACT_SEND_CHAT,106);
    let _ = app.streams.pop();
    check(kwrok::str_eq(kwrok::ed_composer.text,"Draft B") && app.messages.len == 0,"draft lost during busy stream");
    let _ = kwrok::handle_action(app,kwrok::ACT_SELECT_SESS_BASE+5801,106);
    check(kwrok::str_eq(kwrok::ed_composer.text,"草稿 Draft A") && kwrok::ed_composer.selection.cursor == 2,"restore chat draft");
    pick(app,kwrok::Picker.All,"");
    kwrok::picker_move(app,-1);
    check(app.palette_selected == app.pick_rows.len-1 && kwrok::picker_start(app)>0, "reverse wrap");
    kwrok::picker_move(app,1);
    check(app.palette_selected == 0,"forward wrap");
    kwrok::editor_set(kwrok::ED_SEARCH,"no such command");
    kwrok::picker_refresh(app);
    check(app.palette_selected == -1 && !kwrok::handle_action(app,kwrok::ACT_PICK_ROW,106),"empty result executed");
    kwrok::picker_close(app);
    pick(app,kwrok::Picker.Settings,"appearance");
    choose(app);
    check(app.top_view == kwrok::TopView.Settings && app.settings_section == kwrok::SettingsSection.Appearance,"settings navigation");
    app.top_view = kwrok::TopView.Workspace;
    let _ = kwrok::handle_action(app,kwrok::ACT_SELECT_SESS_BASE+5801,111);
    kwrok::editor_set(kwrok::ED_COMPOSER,"unsent");
    let _ = kwrok::handle_action(app,kwrok::ACT_SEND_CHAT,112);
    let _ = kwrok::handle_action(app,kwrok::ACT_SEND_CHAT,113);
    check(kwrok::str_eq(kwrok::ed_composer.text,"unsent") && app.messages.len==1 && app.messages[0].kind==kwrok::MsgKind.SetupHint,"unsent prompt duplicated");
    restart_layout(root);
    nested_layout(root);
    restore_shells(root);
    layout_properties();
    new_tab_menu(root);
    palette_pointer();
    reveal_and_quick_actions(root);
    worktree_history();
    multitask_test(root);
    let _ = delete_file(path);
    let _ = delete_file(str(root,"/B.k"));
    let _ = delete_file(str(root,"/invalid"));
    let _ = delete_file(str(dir,"/loop"));
    let _ = delete_dir(deep);
    let _ = delete_dir(more);
    let _ = delete_dir(dir);
    let _ = delete_dir(root);
    kwrok::out_line("PASS navigation: search, jump, mention, focus, tabs, large UTF-8 file, draft and disk conflict");
}

fn worktree_history() {
    var app=kwrok::AppState {..};
    kwrok::init_editors();
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    let tmp=str("/tmp/kwork-history-",time_ns(),"-",getpid());
    check(!is_dir(tmp) && make_dir(tmp),"temporary history fixture");
    defer { let _=kwrok::run_cmd_sync(["/bin/rm","-rf",tmp],".",out,err); }
    defer kwrok::release_documents(app);
    defer kwrok::release_web(app);
    app.kar_store_dir=app.put_txt(str(tmp,"/chats"));
    let repo=str(tmp,"/repo");
    let side=str(tmp,"/side");
    check(make_dir(repo) && make_dir(side),"history projects");
    check(kwrok::run_cmd_sync(["/usr/bin/git","init","-q","-b","main"],repo,out,err)==0 &&
        kwrok::run_cmd_sync(["/usr/bin/git","config","core.hooksPath","/dev/null"],repo,out,err)==0 &&
        kwrok::run_cmd_sync(["/usr/bin/git","-c","user.name=fixture","-c","user.email=fixture@example.invalid",
            "commit","--no-gpg-sign","-qm","initial","--allow-empty"],repo,out,err)==0,"history Git fixture");

    // Startup walks every project before restoring the last active one.
    let project=kwrok::add_or_activate_project(app,repo,0,false,false);
    let a=app.active_worktree_id;
    let a_tab=app.active_tab_g0;
    let other=kwrok::add_or_activate_project(app,side,0,false,false);
    let b=app.active_worktree_id;
    let b_chat=kwrok::active_session_id(app);
    kwrok::switch_active_worktree(app,a,0,false,false);
    let back=kwrok::ACT_WT_BACK;
    let forward=kwrok::ACT_WT_FORWARD;
    check(project>0 && other>0 && a!=b && app.wt_history_prev<0 && app.wt_history_next<0 &&
        !kwrok::handle_action(app,back,1),"startup added synthetic visits");
    kwrok::editor_set(kwrok::ED_COMPOSER,"preserve this draft");
    check(kwrok::handle_action(app,kwrok::ACT_SELECT_SESS_BASE+b_chat,2) && app.wt_history_prev==a &&
        app.wt_history_next<0 && app.composer_session==b_chat,"cross-project chat visit");
    let c=kwrok::git_create_worktree_real(app,0,"history-one","",0,3);
    let d=kwrok::git_create_worktree_real(app,0,"history-two","",0,4);
    check(c>0 && d>0 && app.active_worktree_id==d && app.wt_history_prev==c,"new worktree history");
    app.projects[1].collapsed=true;
    check(kwrok::handle_action(app,back,5) && app.active_worktree_id==c && app.wt_history_prev==b && app.wt_history_next==d &&
        kwrok::handle_action(app,back,6) && app.active_worktree_id==b && app.active_project_id==other &&
        !app.projects[1].collapsed && app.sidebar_reveal==b,"multiple back steps restore sidebar and project");
    check(kwrok::handle_action(app,kwrok::ACT_SELECT_SESS_BASE+b_chat,7) &&
        kwrok::handle_action(app,kwrok::ACT_SELECT_WT_BASE+b,8) && app.wt_history_next==c && app.wt_history_prev==a &&
        !kwrok::handle_action(app,kwrok::ACT_SELECT_WT_BASE+9999,9) && app.wt_history_next==c,"repeat and invalid visits changed history");
    check(kwrok::handle_action(app,back,10) && app.active_worktree_id==a && app.wt_history_prev<0 &&
        kwrok::str_eq(kwrok::ed_composer.text,"preserve this draft") && !kwrok::handle_action(app,back,11),"back boundary and draft");
    check(kwrok::handle_action(app,forward,12) && app.active_worktree_id==b &&
        kwrok::handle_action(app,forward,13) && app.active_worktree_id==c &&
        kwrok::handle_action(app,forward,14) && app.active_worktree_id==d && !kwrok::handle_action(app,forward,15),"multiple forward steps");
    check(kwrok::handle_action(app,back,16) && kwrok::handle_action(app,kwrok::ACT_SELECT_TAB_BASE+a_tab,17) &&
        app.active_worktree_id==a && app.wt_history_prev==c && app.wt_history_next<0,"new tab visit clears forward");
    check(kwrok::add_or_activate_project(app,side,18,false)==other && app.wt_history_prev==a &&
        kwrok::handle_action(app,back,19) && kwrok::handle_action(app,back,20) && app.active_worktree_id==c &&
        app.wt_history_next==a && app.wt_history_prev==b,"open existing project and return");
    check(kwrok::git_remove_worktree_real(app,c,21) && app.active_worktree_id==a &&
        app.wt_history_prev==b && app.wt_history_next==b,"removing active tree retains valid navigation");
    check(kwrok::handle_action(app,forward,22) && app.active_worktree_id==b &&
        kwrok::handle_action(app,kwrok::ACT_SELECT_WT_BASE+d,23) &&
        kwrok::handle_action(app,kwrok::ACT_SELECT_WT_BASE+a,24) &&
        kwrok::handle_action(app,kwrok::ACT_SELECT_WT_BASE+d,25) && kwrok::handle_action(app,back,26) &&
        app.wt_history_prev==d && app.wt_history_next==d,"same destination on both stacks");
    check(kwrok::git_remove_worktree_real(app,d,27) && app.wt_history_prev==b && app.wt_history_next<0,
        "removing inactive tree left stale targets");
    check(delete_dir(side) && kwrok::handle_action(app,back,28)==false && app.wt_history_prev<0 &&
        app.active_worktree_id==a,"skip missing directories and repeated current targets");
    kwrok::out_line("PASS worktree history, multi-step navigation, draft restore, branching, removal and missing targets");
}

fn palette_pointer() {
    var app=kwrok::AppState {..};
    var host=desktop::Host {..};
    var tree=kgpui::Tree {..};
    var elements=kgpui::Elements {..};
    app.palette_open=true;
    app.active_editor_id=kwrok::ED_SEARCH;
    kwrok::editor_set(kwrok::ED_SEARCH,"first second");
    let measured=kwrok::tl_search.typeset(kwrok::ed_search,0,19) { cluster => 10.0 };
    check(measured,"search text layout");
    let _=elements.child(-1,kgpui::div(9200+kwrok::ED_SEARCH).size_full());
    check(elements.mount_elements(tree,host.state,kgpui::Rect {0,0,200,30}),"search field mount");
    // Route through the same event handler as the desktop without a system pointer.
    let click=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,clicks:1,x:22,y:15,..};
    let drag=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:52,y:15,..};
    let release=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:false,button:gfx::MOUSE_LEFT,x:52,y:15,..};
    let twice=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,clicks:2,x:82,y:15,..};
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[click],false,1) &&
        kwrok::ed_search.selection.cursor==2,"caret did not follow click in palette");
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[drag,release],false,2) &&
        kwrok::ed_search.selection.anchor==2 && kwrok::ed_search.selection.cursor==5 &&
        app.text_drag.id==kwrok::ED_NONE,"search drag selection");
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[twice,release],false,3) &&
        kwrok::ed_search.selection.anchor==6 && kwrok::ed_search.selection.cursor==12,"search word selection");
    kwrok::out_line("PASS palette click, drag and double-click selection");
}

fn reveal_and_quick_actions(root:const u8[:]) {
    var app=kwrok::AppState {..};
    app.viewport_w=1520;
    app.viewport_h=540;
    app.active_project_id=10;
    app.active_worktree_id=32;
    app.projects.push(kwrok::ProjectInfo {id:10,name:app.put_txt("Project"),path:app.put_txt(root),collapsed:true,..});
    for i in 11..33 {
        app.worktrees.push(kwrok::WorktreeInfo {id:i,project_id:10,name:app.put_txt(str("tree-",i)),path:app.put_txt(root),..});
    }
    app.sessions.push(kwrok::SessionInfo {id:40,worktree_id:32,title:app.put_txt("Chat"),..});
    let chat=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Chat",kwrok::ProviderKind.Anthropic,40,-1);
    app.top_view=kwrok::TopView.Automations;
    app.active_editor_id=kwrok::ED_FLOW_NAME;
    check(kwrok::handle_action(app,kwrok::ACT_REVEAL_CURRENT,1) && !app.projects[0].collapsed &&
        app.top_view==kwrok::TopView.Workspace && app.active_editor_id==kwrok::ED_COMPOSER,"restore workspace focus");
    var state=kgpui::State {..};
    var tree=kgpui::Tree {..};
    var elements=kgpui::Elements {..};
    kwrok::reset_frame_uids();
    kwrok::paint_clear();
    let parent=elements.child(-1,kgpui::div(1).flex_row().size_full());
    kwrok::build_left_sidebar(elements,parent,app,kwrok::active_theme(true),kwrok::compute_effective_layout(app));
    check(elements.mount_elements(tree,state,kgpui::Rect {0,0,1520,540}),"sidebar mount");
    let row=kwrok::SIDEBAR_WORKTREE_NODE+app.active_worktree_id;
    check(kwrok::element_rect(tree,row).h<1,"expected offscreen worktree");
    kwrok::reveal_sidebar_worktree(app,tree);
    check(kwrok::element_rect(tree,row).h>=29 && app.sidebar_reveal<0,"worktree reveal missed scrolled row");

    app.split_layout=kwrok::SplitLayout.SplitHorizontal;
    let other=kwrok::ensure_pane_tab(app,1,kwrok::PaneKind.Diff,"Diff",kwrok::ProviderKind.Anthropic,40,-1);
    let _=kwrok::handle_action(app,kwrok::ACT_NAV_AUTOMATIONS,2);
    app.streams.push(kwrok::LiveAiStream {session_id:40,..});
    check(kwrok::handle_action(app,kwrok::ACT_QUICK_SLASH_BASE+2,3) && app.toast_text.len>0 &&
        app.messages.len==0 && app.top_view==kwrok::TopView.Automations,"busy action feedback");
    let _=app.streams.pop();
    check(kwrok::handle_action(app,kwrok::ACT_QUICK_SLASH_BASE+2,4) && app.tabs.len==2 &&
        app.active_tab_g0==chat && app.active_tab_g1==other && app.focused_group==0 &&
        app.messages.len==2 && app.messages[1].kind==kwrok::MsgKind.SystemNote,"quick action duplicated split chat");
    check(kwrok::handle_action(app,kwrok::ACT_QUICK_SLASH_BASE+1,5) &&
        app.sessions[0].status==kwrok::AgentStatus.Error && app.messages.len==4 &&
        kwrok::str_contains_ci(app.txt(app.messages[3].body),"Git diff failed"),"non-repository reported clean");
    let count=app.messages.len;
    app.active_worktree_id=31;
    check(kwrok::handle_action(app,kwrok::ACT_QUICK_SLASH_BASE+2,6) && app.messages.len==count &&
        app.toast_is_warning,"command reached a chat in a different worktree");
    kwrok::out_line("PASS reveal scrolled worktree, restore focus, busy command, split chat, Git errors and worktree isolation");
}

fn nested_layout(root: const u8[:]) {
    var app=kwrok::AppState { .. };
    defer kwrok::release_documents(app);
    app.active_worktree_id=21;
    app.worktrees.push(kwrok::WorktreeInfo {id:21,path:app.put_txt(root), .. });
    app.viewport_w=1550;
    app.viewport_h=940;
    app.sessions.push(kwrok::SessionInfo {id:27,worktree_id:21,kar_chat_id:app.put_txt("agent"), .. });
    let chat=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Chat",kwrok::ProviderKind.OpenAI,27,-1);
    check(kwrok::split_leaf(app,0,false,10)==1,"first cut");
    app.split_ratio=0.46;
    let one=kwrok::ensure_pane_tab(app,1,kwrok::PaneKind.Terminal,"one",kwrok::ProviderKind.Shell,27,-1);
    check(kwrok::split_leaf(app,0,true,10)==2 && app.split_layout==kwrok::SplitLayout.Nested,"left subtree");
    let two=kwrok::ensure_pane_tab(app,2,kwrok::PaneKind.Terminal,"two",kwrok::ProviderKind.Shell,27,-1);
    check(kwrok::split_leaf(app,1,true,10)==3,"right subtree");
    app.pane_tree.cuts[2].ratio=0.39;
    app.pane_tree.cuts[3].ratio=0.61;
    app.focused_group=3;
    check(kwrok::open_document(app,"B.k",1,1,10),"fourth pane editor");
    let file=kwrok::active_tab_id_for_group(app,3);
    check(file>0 && file!=two && kwrok::active_tab_id_for_group(app,2)==two,"lost selected tab");
    check(kwrok::split_leaf(app,3,false,10)==4,"nested right split");
    let four=kwrok::ensure_pane_tab(app,4,kwrok::PaneKind.Terminal,"four",kwrok::ProviderKind.Shell,27,-1);
    let full=kwrok::compute_effective_layout(app);
    check(full.groups==5 && app.plan.frames[1].w>app.plan.frames[3].w && app.plan.frames[0].h<app.plan.frames[1].h,"five-pane geometry");
    app.viewport_w=655;
    app.viewport_h=465;
    let compact=kwrok::compute_effective_layout(app);
    check(compact.groups<5 && app.pane_tree.count==4 && kwrok::active_tab_id_for_group(app,4)==four,"resize mutated the tree");
    app.viewport_w=1550;
    app.viewport_h=940;
    check(kwrok::compute_effective_layout(app).groups==5,"lost expanded groups");
    let _=kwrok::select_tab(app,file,15);
    let fi=kwrok::find_tab_idx(app,file);
    let reference=kwrok::tab_copy_text(app,fi,kwrok::ACT_COPY_TAB);
    check(kwrok::str_eq(kwrok::tab_copy_text(app,fi,kwrok::ACT_COPY_RELATIVE),"B.k") &&
        kwrok::str_eq(kwrok::tab_copy_text(app,fi,kwrok::ACT_COPY_ABSOLUTE),str(root,"/B.k")),"file copy payload");
    app.context_tab=file;
    check(kwrok::handle_action(app,kwrok::ACT_PIN_TAB,16) && app.tabs[fi].pinned &&
        !kwrok::relocate_tab(app,file,1,-1,17),"pinned move");
    let raw=kwrok::serialize_state_json(app);
    var restored=kwrok::AppState { .. };
    defer kwrok::release_documents(restored);
    restored.viewport_w=1550;
    restored.viewport_h=940;
    restored.next_id=240;
    restored.worktrees.push(kwrok::WorktreeInfo {id:222,path:restored.put_txt(root), .. });
    restored.sessions.push(kwrok::SessionInfo {id:255,worktree_id:222,kar_chat_id:restored.put_txt("agent"), .. });
    check(kwrok::apply_state_json(restored,raw),"parse nested layout");
    let saved=kwrok::serialize_state_json(restored);
    check(kwrok::str_contains_ci(saved,"cuts") && kwrok::str_contains_ci(saved,"B.k"),"unopened tree lost");
    kwrok::switch_active_worktree(restored,222,100,false);
    check(restored.focused_group==3 && restored.tabs.len==5 && restored.active_editor_id==kwrok::ED_CODE,"focus after restore");
    check(kwrok::compute_effective_layout(restored).groups==5 && restored.pane_tree.cuts[4].target==3 &&
       restored.pane_tree.cuts[3].ratio>0.609 && restored.pane_tree.cuts[2].ratio<0.391 && restored.terminals.len==0,"restore geometry and no shell replay");
    let restored_file=kwrok::active_tab_id_for_group(restored,3);
    let rfi=kwrok::find_tab_idx(restored,restored_file);
    check(restored_file!=file && restored.tabs[rfi].pinned &&
        kwrok::str_eq(reference,kwrok::tab_copy_text(restored,rfi,kwrok::ACT_COPY_TAB)),"persistent tab reference");
    let _=kwrok::select_tab(restored,restored.active_tab_g0,104);
    pick(restored,kwrok::Picker.Jump,reference);
    check(restored.pick_rows.len==1 && restored.pick_rows[0].action==kwrok::ACT_SELECT_TAB_BASE+restored_file,"ID search");
    choose(restored);
    check(restored.focused_group==3 && restored.active_editor_id==kwrok::ED_CODE,"jump to copied ID");
    restored.context_tab=restored_file;
    let _=kwrok::handle_action(restored,kwrok::ACT_PIN_TAB,109);
    kwrok::out_line("PASS pinned tab restoration, ID lookup after relaunch and relative/absolute clipboard payloads");
    let _=kwrok::handle_action(restored,kwrok::ACT_SPLIT_SINGLE,110);
    let folded=kwrok::serialize_state_json(restored);
    var reopened=kwrok::AppState { .. };
    defer kwrok::release_documents(reopened);
    reopened.viewport_w=1550;
    reopened.viewport_h=940;
    reopened.worktrees.push(kwrok::WorktreeInfo {id:999,path:reopened.put_txt(root), .. });
    reopened.sessions.push(kwrok::SessionInfo {id:9999,worktree_id:999,kar_chat_id:reopened.put_txt("agent"), .. });
    check(kwrok::apply_state_json(reopened,folded),"cold preset parse");
    kwrok::switch_active_worktree(reopened,999,111,false);
    check(reopened.split_layout==kwrok::SplitLayout.Single && reopened.pane_tree.count==4,"preset lost tree");
    check(kwrok::handle_action(reopened,kwrok::ACT_RESTORE_NESTED,112) && reopened.focused_group==3 &&
        kwrok::compute_effective_layout(reopened).groups==5 && reopened.active_editor_id==kwrok::ED_CODE,"restore custom layout");
    reopened.auto_save=false;
    check(kwrok::ed_code.insert_text("unsaved"),"edit before closing files");
    kwrok::code_changed(reopened);
    reopened.focused_group=4;
    pick(reopened,kwrok::Picker.Pane,"hello world.k");
    choose(reopened);
    check(reopened.tabs.len==6 && reopened.focused_group==4 && kwrok::str_contains_ci(reopened.txt(reopened.editor_file_path),"hello world"),"pane picker routed elsewhere");
    let elsewhere=kwrok::alloc_id(reopened);
    reopened.tabs.push(kwrok::TabItem {id:elsewhere,group:0,worktree_id:1000,kind:kwrok::PaneKind.Editor,file_idx:1, .. });
    check(kwrok::handle_action(reopened,kwrok::ACT_CLOSE_EDITORS,120) && reopened.tabs.len==6 &&
        kwrok::find_tab_idx(reopened,elsewhere)>=0 && reopened.documents[0].dirty &&
        kwrok::str_contains_ci(reopened.documents[0].draft,"unsaved"),"close all crossed worktrees or lost edit");
    check(kwrok::handle_action(reopened,kwrok::ACT_FOCUS_GROUP_BASE+3,121) && kwrok::str_contains_ci(kwrok::ed_code.text,"unsaved"),"lost dirty tab");
    let _=kwrok::handle_action(reopened,kwrok::ACT_SPLIT_H,125);
    check(kwrok::handle_action(reopened,kwrok::ACT_RESTORE_NESTED,130) && reopened.focused_group==3 && reopened.pane_tree.cuts[3].ratio>0.609,"restore after two panes");
    kwrok::out_line("PASS restore custom layout across presets and relaunch, pane file search, scoped close with unsaved edits");
    check(kwrok::join_leaf(app,1,20) && app.pane_tree.count==3 && app.tabs.len==5 && app.active_tab_g1==one &&
       app.active_tab_g0==chat && app.active_tab_g2==two && kwrok::active_tab_id_for_group(app,3)==four,"join left sibling");
    check(kwrok::join_leaf(app,3,21) && app.active_tab_g1==four && app.active_tab_g2==two && app.tabs.len==5,"join nested sibling");
    check(kwrok::join_leaf(app,0,22) && app.active_tab_g0==chat && app.active_tab_g1==four && app.split_layout==kwrok::SplitLayout.SplitHorizontal,"join root branch");
    check(kwrok::join_leaf(app,1,23) && app.active_tab_g0==four && app.split_layout==kwrok::SplitLayout.Single && app.tabs.len==5,"merge all retained tabs");
    var invalid=kwrok::AppState { .. };
    check(kwrok::apply_state_json(invalid,"{\"layouts\":[{\"path\":\"/tmp\",\"mode\":\"nested\",\"x\":5000,\"y\":5000,\"focus\":0,\"cuts\":[{\"target\":1,\"ratio\":5000,\"down\":true}],\"tabs\":[]}]}") && invalid.saved_layouts.len==0,"malformed parent accepted");
    let v4="{\"version\":4,\"layouts\":[{\"path\":\"/tmp\",\"mode\":\"horizontal\",\"x\":5700,\"y\":5000,\"focus\":1,\"tabs\":[{\"kind\":\"terminal\",\"ref\":\"\",\"group\":1,\"selected\":true}]}]}";
    check(kwrok::apply_state_json(invalid,v4) && invalid.saved_layouts.len==1 && invalid.saved_layouts[0].mode==kwrok::SplitLayout.SplitHorizontal &&
        invalid.saved_tabs.len==1 && !invalid.saved_tabs[0].pinned && invalid.saved_tabs[0].reference.len==0,"legacy preset migration");
    let store=str(root,"/kar-fixtures");
    app.kar_store_dir=app.put_txt(store);
    let default_backend=app.provider_cfg.active_backend;
    let choice=if default_backend==7 { 6 } else { 7 };
    check(kwrok::handle_action(app,kwrok::ACT_SPLIT_DOWN,134) && app.focused_group==1 && app.active_tab_g1<0,"empty lower group");
    pick(app,kwrok::Picker.Pane,kwrok::backend_name(choice));
    choose(app);
    let sid=kwrok::active_session_id(app);
    let si=kwrok::find_session_idx(app,sid);
    check(si>=0 && sid!=27 && app.focused_group==1 && kwrok::chat_backend(app,sid)==choice &&
        app.provider_cfg.active_backend==default_backend && app.streams.len==0,"picker changed default provider or ran agent");
    let chat_dir=str(store,"/",app.txt(app.sessions[si].kar_chat_id));
    let _=delete_file(str(chat_dir,"/0"));
    let _=delete_file(str(store,"/latest"));
    let _=delete_dir(chat_dir);
    let _=delete_dir(store);
    kwrok::out_line("PASS legacy v4 split and offline agent selection in empty pane without changing defaults");
    kwrok::out_line("PASS five nested panes, independent cuts, folding, cold restore, four merges, invalid parent");
}

fn layout_properties() {
    var seed:i64=1341;
    var count=0;
    var deepest=0;
    var plan=kwrok::PanePlan { .. };
    for pass in 0..160 {
        var panes=kwrok::PaneTree { .. };
        for i in 1..kwrok::PANE_LIMIT {
            seed=(seed*48271)%2147483647;
            let parent=if pass==0 { i-1 } else { seed%i };
            if !kwrok::append_cut(panes,parent,(seed%2)==0,(100+seed%9801)/10000.0) { abort("reject valid split"); }
            for w in [820,1140,1440,2160,3840,12000] {
                let width:f32=w;
                let height:f32=if w==12000 { 10000 } else { w*0.6 };
                kwrok::plan_panes(panes,width,height,plan);
                if w==12000 && plan.count!=i { abort("full history missing"); }
                var area:f64=0;
                deepest=max(deepest,plan.count+1);
                for g in 0..plan.count+1 {
                    let r=plan.frames[g];
                    if r.w<kwrok::PANE_MIN_W || r.h<kwrok::PANE_MIN_H || r.x<0 || r.y<0 ||
                       r.x+r.w>width+0.1 || r.y+r.h>height+0.1 { abort("frame escaped bounds"); }
                    area+=(r.w as f64)*r.h;
                    for j in 0..g {
                        let overlap=kgpui::intersection(r,plan.frames[j]);
                        if overlap.w>0.1 && overlap.h>0.1 { abort("intersecting panes"); }
                    }
                    if g>0 { area+=plan.seams[g].w*plan.seams[g].h; }
                }
                let last=plan.frames[plan.right];
                let bottom=plan.frames[plan.bottom];
                if last.y!=0 || abs(last.x+last.w-width)>0.1 || bottom.x!=0 || abs(bottom.y+bottom.h-height)>0.1 { abort("chrome anchor"); }
                if abs(area-(width as f64)*height)>2 { abort("layout gaps"); }
                count++;
            }
        }
        if kwrok::append_cut(panes,0,true,0.5) { abort("overflow"); }
    }
    kwrok::out_line(str("PASS ",count," layouts up to ",deepest," groups, bounds, area, no overlap, corner placement"));
}

fn restore_shells(root: const u8[:]) {
    var app=kwrok::AppState { .. };
    defer kwrok::close_terminals(app);
    app.active_worktree_id=11;
    app.worktrees.push(kwrok::WorktreeInfo {id:11,path:app.put_txt(root), .. });
    app.viewport_w=1200;
    app.viewport_h=800;
    let _=kwrok::handle_action(app,kwrok::ACT_NEW_TERMINAL,1);
    let tab=app.active_tab_g0;
    kwrok::editor_set(kwrok::ED_TERMINAL,"private-input");
    check(kwrok::handle_action(app,kwrok::ACT_TERM_RIGHT,2) && kwrok::handle_action(app,kwrok::ACT_TERM_DOWN,3),"terminal splits");
    let layout=kwrok::terminal_layout(app,tab);
    check(layout.tree.count==2 && layout.focus==2,"terminal tree shape");
    app.terminal_layouts[0].tree.cuts[2].ratio=0.37;
    let raw=kwrok::serialize_state_json(app);
    check(!kwrok::str_contains_ci(raw,"private-input") && kwrok::str_contains_ci(raw,"shell_focus"),"saved shell contents");
    var cold=kwrok::AppState { .. };
    cold.worktrees.push(kwrok::WorktreeInfo {id:18,path:cold.put_txt(root), .. });
    check(kwrok::apply_state_json(cold,raw),"cold read");
    let copy=kwrok::serialize_state_json(cold);
    var restored=kwrok::AppState { .. };
    defer kwrok::close_terminals(restored);
    restored.next_id=900;
    restored.worktrees.push(kwrok::WorktreeInfo {id:42,path:restored.put_txt(root), .. });
    check(kwrok::apply_state_json(restored,copy) && kwrok::restore_layout_from_disk(restored,0,-1),"cold layout unavailable");
    check(restored.tabs.len==1 && restored.terminal_layouts.len==1 && restored.terminals.len==0,"eager shell launch");
    let saved=kwrok::terminal_layout(restored,restored.tabs[0].id);
    check(saved.tree.count==2 && saved.tree.cuts[2].target==1 && saved.tree.cuts[2].down && saved.tree.cuts[2].ratio==0.37 &&
        saved.focus==2 && saved.keys[0]==restored.tabs[0].id && saved.keys[2]>900 && saved.keys[2]!=saved.keys[1],"shell restore");
    let edge=kwrok::TabDrop {group:1,source_leaf:0,down:false, ..};
    check(kwrok::detach_shell(app,tab,edge,4),"detach to new workbench pane");
    let detached=app.active_tab_g1;
    check(kwrok::shell_tab(app,tab)==detached && kwrok::active_terminal_key(app)==tab && app.tabs.len==2,"edge detach duplicated shell");
    let moved=kwrok::serialize_state_json(app);
    var again=kwrok::AppState { .. };
    again.worktrees.push(kwrok::WorktreeInfo {id:52,path:again.put_txt(root), .. });
    check(kwrok::apply_state_json(again,moved) && kwrok::restore_layout_from_disk(again,0,-1) &&
        again.tabs.len==2 && again.terminal_layouts.len==1 && again.terminal_layouts[0].tree.count==1 &&
        again.tabs[1].group==1 && again.terminals.len==0,"reopened a duplicate detached pane");
    check(kwrok::select_tab(app,tab,4),"return to source");
    let _=kwrok::handle_action(app,kwrok::ACT_TERM_CLOSE,4);
    let _=kwrok::handle_action(app,kwrok::ACT_TERM_CLOSE,5);
    check(!kwrok::str_contains_ci(kwrok::serialize_state_json(app),"shell_focus"),"closed panes persisted");
    kwrok::out_line("PASS cold terminal splits, focus, ratios, fresh keys, no replay, edge detach without duplication, closed pane removal");
}

fn new_tab_menu(root:const u8[:]) {
    var state=kwrok::AppState { .. };
    defer kwrok::release_web(state);
    defer kwrok::release_documents(state);
    kwrok::init_editors();
    state.active_worktree_id=42;
    state.viewport_w=1450;
    state.viewport_h=860;
    state.auto_save=false;
    state.split_layout=kwrok::SplitLayout.SplitHorizontal;
    state.worktrees.push(kwrok::WorktreeInfo { id:42,path:state.put_txt(root), .. });
    state.sessions.push(kwrok::SessionInfo { id:43,worktree_id:42,title:state.put_txt("Main"), .. });
    let chat=kwrok::ensure_pane_tab(state,0,kwrok::PaneKind.Chat,"My Chat",kwrok::ProviderKind.OpenAI,43,-1);
    state.active_editor_id=kwrok::ED_COMPOSER;
    kwrok::editor_set(kwrok::ED_COMPOSER,"pending");
    check(kwrok::handle_action(state,kwrok::ACT_OPEN_TAB_MENU_BASE+1,2000) && state.create_tab_menu_open && state.active_editor_id==kwrok::ED_SEARCH,"new-tab focus");
    check(kwrok::handle_action(state,kwrok::ACT_CLOSE_POPOVERS,2001) && !state.palette_open && state.active_editor_id==kwrok::ED_COMPOSER &&
        state.focused_group==0 && kwrok::str_eq(kwrok::ed_composer.text,"pending"),"new tab dismissed into wrong pane");
    pick(state,kwrok::Picker.NewTab,"B.k");
    check(state.pick_rows.len>0 && state.pick_rows[0].action>=kwrok::ACT_INDEX_FILE,"file ranked under URL");
    choose(state);
    check(state.focused_group==1 && state.active_tab_g0==chat && state.tabs.len==2,"new file not in requested pane");
    let editor=state.active_tab_g1;
    check(kwrok::ed_code.insert_text("unsaved"),"dirty editor");
    kwrok::code_changed(state);
    state.create_tab_group=0;
    pick(state,kwrok::Picker.NewTab,"B.k:1:2");
    check(state.pick_rows.len>0 && state.pick_rows[0].action==kwrok::ACT_SELECT_TAB_BASE+editor,"did not prefer open document");
    for row in state.pick_rows { check(row.action<kwrok::ACT_INDEX_FILE,"duplicate file result"); }
    choose(state);
    check(state.focused_group==1 && state.tabs.len==2 && kwrok::ed_code.selection.cursor==1 && kwrok::str_contains_ci(kwrok::ed_code.text,"unsaved"),"open document lost changes");
    pick(state,kwrok::Picker.NewTab,"?hello world.k");
    check(state.pick_rows.len==1 && state.pick_rows[0].action==kwrok::ACT_TAB_TARGET,"forced search");
    choose(state);
    check(state.focused_group==0 && state.web_tabs.len==1 && kwrok::str_eq(state.txt(state.web_tabs[0].url),"https://duckduckgo.com/?q=hello%20world.k"),"wrong query or group");
    pick(state,kwrok::Picker.NewTab,"hello world");
    check(state.pick_rows[0].action==kwrok::ACT_TAB_TARGET,"phrase search");
    kwrok::picker_close(state);
    var long_input=str("?");
    for n in 0..500 { long_input.append("中"); }
    pick(state,kwrok::Picker.NewTab,long_input);
    check(state.pick_rows.len==0,"unusable oversized encoded search link");
    kwrok::picker_close(state);
    pick(state,kwrok::Picker.NewTab,"? ");
    check(state.pick_rows.len==0,"empty search submitted");
    kwrok::picker_close(state);
    state.web_history.push(kwrok::WebLink {title:state.put_txt("Vault notes"),owner:42,url:state.put_txt("https://example.test/k"), ..});
    state.web_history.push(kwrok::WebLink {title:state.put_txt("Vault notes"),owner:57,url:state.put_txt("https://other.test"), ..});
    pick(state,kwrok::Picker.NewTab,"Vault");
    check(state.pick_rows.len==2 && state.pick_rows[0].action==kwrok::ACT_TAB_HISTORY,"history not scoped");
    state.web_history[0]=state.web_history[1];
    kwrok::picker_refresh(state,true);
    choose(state);
    check(kwrok::str_eq(state.txt(state.web_tabs[1].url),"https://example.test/k"),"history changed under selection");
    pick(state,kwrok::Picker.NewTab,"https://example.test/k");
    check(state.pick_rows.len==1 && state.pick_rows[0].action==kwrok::ACT_SELECT_TAB_BASE+state.active_tab_g0,"open browser duplicated");
    kwrok::picker_close(state);
    pick(state,kwrok::Picker.NewTab,"");
    for act in [kwrok::ACT_TAB_CUSTOMIZE,kwrok::ACT_TAB_KEY+1,kwrok::ACT_TAB_KEY,kwrok::ACT_TAB_LOWER,kwrok::ACT_TAB_SHOW+4,kwrok::ACT_TAB_CUSTOMIZE] {
        check(kwrok::handle_action(state,act,2300),"configure new tab");
    }
    check(state.tab_hidden==16 && state.tab_order[0]==1 && state.tab_keys[0]==2 && state.tab_keys[1]==1,"key conflict");
    var cold=kwrok::AppState { .. };
    check(kwrok::apply_state_json(cold,kwrok::serialize_state_json(state)) && cold.tab_hidden==16 && cold.tab_order[1]==0 && cold.tab_keys[0]==2,"new tab settings not saved");
    check(kwrok::apply_state_json(cold,"{\"new_tab_order\":\"11111\",\"new_tab_keys\":\"55000\",\"new_tab_hidden\":80}") && cold.tab_order[1]==0 && cold.tab_keys[0]==2 && cold.tab_hidden==16,"bad preference accepted");
    kwrok::editor_set(kwrok::ED_SEARCH,"new browser");
    kwrok::picker_refresh(state);
    check(state.pick_rows.len>0 && state.pick_rows[0].action==kwrok::ACT_CREATE_TAB_KIND_BASE+4,"hidden action not searchable");
    choose(state);
    check(state.web_tabs.len==3 && state.active_editor_id==kwrok::ED_ADDRESS,"hidden browser did not open");
    kwrok::out_line("PASS new-tab menu focus, worktree history, search, no duplicate file, draft, keyboard preferences and cold restore");
}


// Simulate independent subprocess streams with a fixture that only emits
// local JSON. Keep it behind a release file to prove both tasks overlap.
fn multitask_test(root:const u8[:]) {
    var app=kwrok::AppState {..};
    app.viewport_w=1240;
    app.viewport_h=740;
    app.active_project_id=1;
    app.active_worktree_id=2;
    app.worktrees.push(kwrok::WorktreeInfo {id:2,project_id:1,path:app.put_txt(root),..});
    app.sessions.push(kwrok::SessionInfo {id:3,worktree_id:2,provider:kwrok::ProviderKind.CodexCli,
        model:app.put_txt("fake"),permission:kwrok::PermissionMode.AskBeforeEdits,..});
    app.sessions.push(kwrok::SessionInfo {id:4,worktree_id:2,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Parent",kwrok::ProviderKind.CodexCli,3,-1);
    let store=str(root,"/multitask");
    let exe=str(root,"/fake");
    let release=str(root,"/release");
    let source=str("#!/bin/sh\n",
        "[ \"$1\" = exec ] && [ \"$2\" = --model ] && [ \"$3\" = fake ] && [ \"$4\" = --json ] && [ \"$5\" = -- ] || exit 3\n",
        "i=0; while [ ! -e release ] && [ $i -lt 180 ]; do /bin/sleep 0.02; i=$((i+1)); done\n",
        "printf '{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"%s done\"}}\\n' \"$6\"\n");
    check(write_file(exe,source) && chmod(exe,448),"write local multitask fixture");
    app.kar_store_dir=app.put_txt(store);
    app.runtimes.push(kwrok::DetectedRuntime {backend_id:7,available:false,bin_path:app.put_txt(exe),..});
    kwrok::editor_set(kwrok::ED_COMPOSER,"alpha\nbeta");
    check(kwrok::handle_action(app,kwrok::ACT_MULTITASK,10) && app.sessions[0].multitask &&
        app.top_view==kwrok::TopView.Workspace && app.streams.len==0 && app.active_editor_id==kwrok::ED_COMPOSER,"multitask mode");
    let t=kwrok::task_mix(app,3,true,45);
    check(t>0 && t<1 && kwrok::task_mix(app,3,true,180)==1,"animated task mode");
    app.reduced_motion=true;
    check(kwrok::task_mix(app,3,true,45)==1,"reduced task motion");
    check(kwrok::handle_action(app,kwrok::ACT_TASK_REVIEW,15) && app.task_preview.count==2 &&
        kwrok::task_blocker(app,app.task_preview).len>0,"unconfigured model preview");
    kwrok::restore_workspace_focus(app,15);
    check(app.active_editor_id==kwrok::ED_NONE && !kwrok::tree_field_visible(app,kwrok::ED_COMPOSER) &&
        kwrok::task_review_open(app,3),"editor active behind task review");
    let _=kwrok::handle_action(app,kwrok::ACT_TASK_START,16);
    check(app.streams.len==0 && app.sessions.len==2 && kwrok::str_eq(kwrok::ed_composer.text,"alpha\nbeta"),"blocked launch lost draft");
    let _=kwrok::handle_action(app,kwrok::ACT_TASK_EDIT,20);
    let _=kwrok::handle_action(app,kwrok::ACT_SELECT_SESS_BASE+4,21);
    check(!app.sessions[1].multitask && kwrok::ed_composer.text.len==0,"mode leaked to another session");
    let _=kwrok::handle_action(app,kwrok::ACT_SELECT_SESS_BASE+3,22);
    check(app.sessions[0].multitask && kwrok::str_eq(kwrok::ed_composer.text,"alpha\nbeta"),"draft did not return");
    app.runtimes[0].available=true;
    app.sessions[0].permission=kwrok::PermissionMode.PlanOnly;
    let _=kwrok::handle_action(app,kwrok::ACT_SEND_CHAT,24);
    let _=kwrok::handle_action(app,kwrok::ACT_TASK_START,25);
    check(app.streams.len==0 && app.sessions.len==2 && kwrok::task_blocker(app,app.task_preview).len>0,"plan mode launched tasks");
    let _=kwrok::handle_action(app,kwrok::ACT_TASK_EDIT,26);
    let _=kwrok::handle_action(app,kwrok::ACT_TASK_EXIT,27);
    check(!app.sessions[0].multitask && app.sessions[0].permission==kwrok::PermissionMode.PlanOnly &&
        kwrok::str_eq(kwrok::ed_composer.text,"alpha\nbeta"),"exiting mode changed permissions or draft");
    app.sessions[0].permission=kwrok::PermissionMode.AskBeforeEdits;
    kwrok::editor_set(kwrok::ED_COMPOSER,"/multitask  alpha\n/sh test");
    let _=kwrok::handle_action(app,kwrok::ACT_SEND_CHAT,28);
    check(app.sessions[0].multitask && kwrok::str_eq(kwrok::ed_composer.text,"alpha\n/sh test"),"slash mode switch");
    let _=kwrok::handle_action(app,kwrok::ACT_TASK_REVIEW,29);
    check(app.streams.len==0 && app.task_preview.owner<0 && app.toast_is_warning,"slash command accepted as task");
    kwrok::editor_set(kwrok::ED_COMPOSER,"1\n2\n3\n4\n5\n6\n7\n8\n9");
    let _=kwrok::handle_action(app,kwrok::ACT_TASK_REVIEW,30);
    check(app.task_preview.owner<0 && app.sessions.len==2,"batch overflow partially launched");
    kwrok::editor_set(kwrok::ED_COMPOSER,"alpha");
    let _=kwrok::handle_action(app,kwrok::ACT_TASK_REVIEW,31);
    kwrok::editor_set(kwrok::ED_COMPOSER,"alpha\r\n\n beta ");
    check(!kwrok::handle_action(app,kwrok::ACT_TASK_START,32) && app.streams.len==0,"stale approval accepted");
    let _=kwrok::handle_action(app,kwrok::ACT_TASK_REVIEW,33);
    check(app.task_preview.count==2 && app.streams.len==0 && app.messages.len==0,"review sent tasks");
    app.sessions[0].model=app.put_txt("changed");
    let _=kwrok::handle_action(app,kwrok::ACT_TASK_START,34);
    check(app.streams.len==0 && app.task_preview.owner<0 && app.sessions.len==2,"changed model accepted");
    app.sessions[0].model=app.put_txt("fake");
    let _=kwrok::handle_action(app,kwrok::ACT_TASK_REVIEW,35);
    check(write_file(store,"occupied"),"fixture for storage error");
    let _=kwrok::handle_action(app,kwrok::ACT_TASK_START,36);
    check(app.streams.len==0 && app.sessions.len==2 && kwrok::str_eq(kwrok::ed_composer.text,"alpha\r\n\n beta "),"storage failure lost draft");
    check(delete_file(store),"clear test file");
    let latest=str(store,"/latest");
    check(make_dir(store) && write_file_atomic(latest,"chat-existing"),"seed current Kar chat");
    let draft="  尚未发送 \r\n\n\tprivate text  ";
    kwrok::editor_set(kwrok::ED_COMPOSER,draft);
    let _=kwrok::handle_action(app,kwrok::ACT_TASK_REVIEW,36);
    let preview=app.task_preview;
    check(chmod(exe,384),"disable local fixture");
    let _=kwrok::handle_action(app,kwrok::ACT_TASK_START,36);
    check(app.toast_is_warning && app.task_preview.owner<0 && app.active_editor_id==kwrok::ED_COMPOSER &&
        kwrok::str_eq(kwrok::ed_composer.text,draft),"unavailable executable lost the exact draft");
    check(chmod(exe,448),"enable local fixture");
    app.runtimes[0].available=false;
    check(!kwrok::launch_task(app,preview,70,"private text",root,36),"unavailable model started task");
    app.runtimes[0].available=true;
    var entries:u8[>..]=[];
    var pointer:u8[>..]=[];
    check(app.streams.len==0 && app.sessions.len==2 && app.messages.len==0 && app.kar_total_chats==0 &&
        list_dir(store,entries) && kwrok::str_eq(kwrok::trim_slice(entries),"latest") &&
        read_file(latest,pointer) && kwrok::str_eq(pointer,"chat-existing"),"failed launch left orphan chat or changed latest");
    kwrok::editor_set(kwrok::ED_COMPOSER,"alpha\r\n\n beta ");
    let _=kwrok::handle_action(app,kwrok::ACT_TASK_REVIEW,37);
    check(kwrok::handle_action(app,kwrok::ACT_TASK_START,38) && app.streams.len==2 && app.sessions.len==4 &&
        app.messages.len==5 && app.composer_session==3 && kwrok::ed_composer.text.len==0,"concurrent launches");
    check(!kwrok::handle_action(app,kwrok::ACT_TASK_START,39) && app.streams.len==2,"repeated approval launched duplicates");
    let a=app.sessions[2];
    let b=app.sessions[3];
    // A cwd too long for proc_spawn_ex fails after Kar has reserved the
    // first turn. No subprocess can start, and prior chats must survive.
    var bad_path:u8[>..]=[];
    for i in 0..8192 { bad_path.push('x'); }
    check(!kwrok::launch_task(app,preview,a.task_group,"private text",bad_path,39),"invalid process started a task");
    pointer.clear();
    check(app.streams.len==2 && app.sessions.len==4 && app.messages.len==5 && app.kar_total_chats==2 &&
        kwrok::str_eq(app.txt(a.title),"alpha") && kwrok::str_eq(app.txt(b.title),"beta") &&
        read_file(latest,pointer) && kwrok::str_eq(pointer,app.txt(b.kar_chat_id)),"failed launch displaced an active sibling");
    check(a.permission==kwrok::PermissionMode.AskBeforeEdits && b.permission==a.permission && a.task_group==b.task_group &&
        a.task_group==app.messages[4].task_group && !kwrok::str_eq(app.txt(a.kar_chat_id),app.txt(b.kar_chat_id)) &&
        kwrok::str_eq(app.txt(app.messages[0].body),"alpha") && kwrok::str_eq(app.txt(app.messages[2].body),"beta"),"child task identity");
    check(kwrok::handle_action(app,kwrok::ACT_STOP_TASK_BASE+a.id,40) && app.sessions[2].task_finished && app.sessions[2].task_status==kwrok::AgentStatus.Idle,"task stop did not preserve first outcome");
    check(app.streams.len==1 && kwrok::session_running(app,b.id) && app.sessions[2].status==kwrok::AgentStatus.Idle,"stopping one task stopped both");
    check(write_file(release,"ok"),"release local fixture");
    for i in 0..200 {
        let _=kwrok::poll_ai_stream(app,41+i);
        if app.streams.len==0 { break; }
        sleep_ms(10);
    }
    check(app.streams.len==0 && app.sessions[3].status==kwrok::AgentStatus.Ready &&
        kwrok::str_eq(app.txt(app.messages[3].body),"beta done"),"child response routing");
    check(app.sessions[3].task_finished && app.sessions[3].task_status==kwrok::AgentStatus.Ready,"task completion missing");
    app.streams.push(kwrok::LiveAiStream {session_id:b.id,kar_turn:2,..});
    check(!kwrok::handle_action(app,kwrok::ACT_STOP_TASK_BASE+b.id,249) && app.streams.len==1,"old task card stopped a follow-up");
    let _=app.streams.pop();
    check(kwrok::handle_action(app,kwrok::ACT_SELECT_SESS_BASE+b.id,251) && app.composer_session==b.id &&
        !app.sessions[3].multitask,"open independent task");
    for i in 2..4 {
        let dir=str(store,"/",app.txt(app.sessions[i].kar_chat_id));
        check(kwrok::kar_last_turn(dir)==1,"child turn not saved");
        var prefs:u8[>..]=[];
        check(read_file(str(dir,"/preferences.json"),prefs) &&
            !kwrok::str_contains_ci(prefs,app.txt(app.sessions[i].title)),"task text duplicated as empty title");
        var listing:u8[>..]=[];
        check(read_file(str(dir,"/sidebar.json"),listing) &&
            !kwrok::str_contains_ci(listing,app.txt(app.sessions[i].title)),"sidebar state duplicated task prompt");
        for file in ["0","1","preferences.json","sidebar.json"] { let _=delete_file(str(dir,"/",file)); }
        let _=delete_dir(dir);
    }
    let _=delete_file(str(store,"/latest"));
    check(delete_dir(store),"failed task left private data or an empty directory");
    let _=delete_file(release);
    let _=delete_file(exe);
    kwrok::out_line("PASS multitask review, guardrails, retries, private drafts, concurrent offline chats and targeted cancellation");
}
