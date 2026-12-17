import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import math;
import os;
import kgame from "..";

fn check(ok: bool, message: const u8[:]) {
    if !ok { abort(message); }
}
fn pick(app: kgame::AppState&, mode: kgame::Picker, q: const u8[:]) {
    kgame::picker_open(app, mode);
    while kgame::index_step(app) {}
    kgame::editor_set(kgame::ED_SEARCH, q);
    kgame::picker_refresh(app);
}
fn choose(app: kgame::AppState&) {
    check(app.palette_selected >= 0, "no selection");
    check(kgame::handle_action(app, kgame::ACT_PICK_ROW + app.palette_selected - kgame::picker_start(app), 100), "pick failed");
    check(!app.palette_open, "palette did not close");
}
fn attach_after_resize(app:kgame::AppState&,root:const u8[:]) {
    let h=app.viewport_h;
    for i in 0..15 { check(write_file(str(root,"/attach-",i,".txt"),"fixture"),"attachment fixture"); }
    app.viewport_h=760;
    check(kgame::handle_action(app,kgame::ACT_FILE_ADD,106) && app.file_picker && app.palette_open,"open project attachment search");
    while kgame::index_step(app) {}
    kgame::editor_set(kgame::ED_SEARCH,"attach-");
    kgame::picker_refresh(app);
    check(app.pick_rows.len==15,"project attachment results");
    kgame::picker_move(app,-1);
    let selected=app.pick_rows[app.palette_selected];
    let name=str(kgame::picker_text(app,selected.label));
    app.viewport_h=440;
    check(kgame::picker_start(app)+kgame::picker_capacity(app)==app.pick_rows.len,"attachment hidden after resize");
    choose(app);
    check(app.attachments.len==1 && app.attachments[0].sid==5801 && app.txt(app.attachments[0].source)==str(root,"/",name) &&
        kgame::ed_composer.text=="草稿 Draft A" && app.active_editor_id==kgame::ED_COMPOSER,"wrong attachment or lost draft");
    kgame::release_attachments(app);
    app.viewport_h=h;
    for i in 0..15 { let _=delete_file(str(root,"/attach-",i,".txt")); }
    kgame::out_line("PASS project attachment selection and draft after palette resize");
}

fn restart_apps_split(viewport:f32,width:f32) {
    var original=kgame::AppState {..};
    original.viewport_w=viewport;
    original.sidebar_width=248.5;
    original.apps_panel_open=true;
    original.apps_tab=kgame::AppsTab.Browser;
    original.apps_panel_width=width;
    original.web_split_width=width;
    original.web_split_ratio=width/(viewport-original.sidebar_width);
    kgame::init_motion(original.motion,true,original.sidebar_width,true,width);
    check(kgame::compute_effective_layout(original).right_w==width,"initial divider");
    original.viewport_w=820;
    let narrow=kgame::compute_effective_layout(original).right_w;
    check(narrow<width,"expected a constrained split before saving");
    let state=kgame::serialize_state_json(original);
    var restored=kgame::AppState {..};
    check(kgame::apply_state_json(restored,state) && restored.sidebar_width==248.5 &&
        restored.apps_panel_width==width,"lost half-point or wide divider");
    kgame::init_motion(restored.motion,true,restored.sidebar_width,true,restored.apps_panel_width);
    restored.viewport_w=820;
    check(kgame::compute_effective_layout(restored).right_w==narrow,"cold narrow divider");
    restored.viewport_w=viewport;
    check(kgame::compute_effective_layout(restored).right_w==width,"restored launcher's divider moved");
    restored.apps_tab=kgame::AppsTab.Browser;
    check(kgame::compute_effective_layout(restored).right_w==width,"opening browser changed the restored width");
    restored.viewport_w=viewport+320;
    let expected=round((restored.viewport_w-restored.sidebar_width)*original.web_split_ratio*2)/2;
    check(kgame::compute_effective_layout(restored).right_w==expected,"lost proportional resize across restart");
}

fn restart_layout(root: const u8[:]) {
    restart_apps_split(1600,540);
    restart_apps_split(1600,540.5);
    restart_apps_split(2400,1700);
    var legacy=kgame::AppState {..};
    check(kgame::apply_state_json(legacy,"{\"sidebar_width\":248,\"apps_panel_width\":540,\"apps_panel_open\":true}") &&
        legacy.web_split_ratio==0,"invented split ratio for legacy state");
    legacy.viewport_w=1600;
    kgame::init_motion(legacy.motion,true,248,true,540);
    check(kgame::compute_effective_layout(legacy).right_w==676,"legacy default is no longer half the room");
    check(kgame::apply_state_json(legacy,"{\"apps_panel_width\":560,\"apps_panel_ratio_ppm\":1000001}") &&
        legacy.web_split_ratio==0 && legacy.web_split_width==0,"invalid split ratio survived reload");
    kgame::out_line("PASS retained 540 pt, Retina half-point and wide browser splits through narrow restart");
    var original = kgame::AppState { .. };
    original.active_worktree_id = 320;
    original.worktrees.push(kgame::WorktreeInfo { id: 320, path: original.put_txt(root), .. });
    original.sessions.push(kgame::SessionInfo { id: 400, worktree_id: 320, kar_chat_id: original.put_txt("chat-abc"), draft: original.put_txt("draft-do-not-save"), .. });
    original.split_layout = kgame::SplitLayout.SplitHorizontal;
    original.split_ratio = 0.6100;
    original.apps_panel_open = true;
    original.apps_panel_width = 520.0;
    let _ = kgame::ensure_pane_tab(original,0,kgame::PaneKind.Chat,"dialog",kgame::ProviderKind.OpenAI,400,-1);
    let _ = kgame::ensure_pane_tab(original,1,kgame::PaneKind.Terminal,"shell",kgame::ProviderKind.Shell,400,-1);
    original.focused_group = 1;
    check(kgame::open_document(original,"B.k",1,1,1),"open before saving layout");
    kgame::editor_set(kgame::ED_CODE,"draft-do-not-save");
    original.editor_file_dirty = true;
    let state = kgame::serialize_state_json(original);
    check(!kgame::str_contains_ci(state,"draft-do-not-save"),"draft in layout");
    var restored = kgame::AppState { .. };
    restored.next_id = 900;
    restored.viewport_w = 1500;
    check(kgame::apply_state_json(restored,state) && kgame::str_eq(restored.txt(restored.last_tree),root),"last worktree path");
    check(restored.apps_panel_open && abs(restored.apps_panel_width - 520.0) < 1.0, "apps panel state restored");
    restored.worktrees.push(kgame::WorktreeInfo { id: 821, path: restored.put_txt(root), .. });
    restored.sessions.push(kgame::SessionInfo { id: 822,worktree_id: 821,kar_chat_id: restored.put_txt("chat-abc"), .. });
    kgame::switch_active_worktree(restored,821,10,false);
    check(restored.wt_history_prev<0 && restored.wt_history_next<0,"restoring panes created a worktree visit");
    check(restored.tabs.len>=2 && restored.tabs[0].session_id==822 && restored.tabs[0].kind == kgame::PaneKind.Chat,"chat not remapped");
    check(restored.split_layout == kgame::SplitLayout.SplitHorizontal && restored.focused_group==1,"layout and focus");
    check(restored.split_ratio > 0.609 && restored.split_ratio < 0.611,"split ratio");
    check(kgame::live_terminal_count(restored)==0 && restored.streams.len==0,"layout restarted process");
    kgame::out_line("PASS cold layout restore, Apps Panel persistence, fresh session ids and private drafts");
}

fn main() {
    kgame::init_editors();
    var app = kgame::AppState { .. };
    app.next_id = 5000;
    let root = str("/tmp/kgame-nav-", getpid());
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
    app.projects.push(kgame::ProjectInfo { id: 5001, name: app.put_txt("Project"), path: app.put_txt(root), .. });
    app.worktrees.push(kgame::WorktreeInfo { id: 5002, project_id: 5001, name: app.put_txt("Desktop"), branch: app.put_txt("feature/quick"), path: app.put_txt(root), .. });
    app.active_worktree_id = 5002;
    app.active_project_id = 5001;
    app.sessions.push(kgame::SessionInfo { id: 5801, worktree_id: 5002, title: app.put_txt("重构搜索"), .. });
    kgame::scan_workspace_files(app,root);
    check(app.files.len == 3 && app.files[0].is_dir,"collapsed root");
    for level in 0..3 {
        check(kgame::handle_action(app,kgame::ACT_FILE_OPEN_BASE+level,0),"expand nested directory");
    }
    check(app.files.len == 6 && kgame::str_eq(kgame::tree_text(app,app.files[3].path),"nested/deep/中文/hello world.k"),"expanded tree or symlink");
    let _ = kgame::handle_action(app,kgame::ACT_FILE_OPEN_BASE,0);
    check(app.files.len == 3,"collapse folder");
    let _ = kgame::handle_action(app,kgame::ACT_FILE_OPEN_BASE,0);
    let _ = kgame::handle_action(app,kgame::ACT_FILES_REFRESH,0);
    check(app.files.len == 6,"restore expanded subtree");
    app.active_editor_id = kgame::ED_COMPOSER;
    kgame::editor_set(kgame::ED_COMPOSER,"Review ");
    pick(app,kgame::Picker.Mention,"中文 hello");
    check(app.index_files.len == 3 && app.pick_rows.len == 1,"deep search and symlink exclusion");
    choose(app);
    check(kgame::str_eq(kgame::ed_composer.text, "Review @\"nested/deep/中文/hello world.k\" "), "mention insertion");
    check(kgame::ed_composer.undo() && kgame::str_eq(kgame::ed_composer.text,"Review "), "mention undo");
    let similar = str(deep,"/game_hello world.k");
    check(write_file(similar,"other file"), "write similar name");
    pick(app,kgame::Picker.Files,"nested/deep/中文/hello world.k:9000:2");
    check(app.pick_rows.len == 2 && app.pick_rows[0].score > app.pick_rows[1].score &&
        kgame::str_eq(kgame::picker_text(app,app.pick_rows[0].label),"hello world.k"), "exact path must outrank suffix");
    choose(app);
    check(kgame::ed_code.selection.cursor == 8999*9+1, "exact path with line and column");
    let _ = delete_file(similar);
    pick(app,kgame::Picker.Files,"hello:9000:2");
    choose(app);
    check(app.apps_panel_open && app.apps_tab == kgame::AppsTab.Files, "files opened in Apps Panel");
    check(kgame::ed_code.selection.cursor == 8999*9+1, "grapheme location");
    check(kgame::str_eq(kgame::ed_code.text,large), "file truncated");
    let first_doc = app.editor_doc;
    check(kgame::ed_code.insert_text("edited"),"edit");
    app.editor_file_dirty = true;
    kgame::code_changed(app);
    pick(app,kgame::Picker.Files,"b.k");
    choose(app);
    check(app.editor_doc != first_doc && !app.editor_file_dirty && kgame::str_eq(kgame::ed_code.text,"b"),"independent documents in Apps Panel Files");
    check(!kgame::load_file_into_code_editor(app,root,"invalid") && kgame::str_eq(kgame::ed_code.text,"b"), "binary replaced active document");
    check(kgame::open_document(app,"nested/deep/中文/hello world.k",1,1,101),"reselect dirty document");
    check(app.editor_file_dirty && kgame::str_contains_ci(kgame::ed_code.text,"edited"),"lost draft");
    check(!kgame::save_active_code_file(app,dir,102), "cross-worktree write");
    check(kgame::save_active_code_file(app,root,103),"save");
    var saved: u8[>..] = [];
    check(read_file(path,saved) && saved.len == large.len+6 && kgame::str_eq(saved[saved.len-5..],"tail\n"), "saved tail");
    check(write_file(path,"external"),"external write");
    check(!kgame::save_active_code_file(app,root,104),"overwrote external edit");
    pick(app,kgame::Picker.Jump,"feature/quick");
    check(app.pick_rows.len >= 1,"branch search");
    let _ = kgame::handle_action(app,kgame::ACT_CLOSE_MODALS,105);
    check(app.active_editor_id == kgame::ED_CODE,"restore focus");
    pick(app,kgame::Picker.Jump,"重构搜索");
    choose(app);
    check(kgame::active_session_id(app) == 5801 && app.active_editor_id == kgame::ED_COMPOSER,"session routing");
    app.sessions.push(kgame::SessionInfo { id: 5802, worktree_id: 5002, title: app.put_txt("Another chat"), .. });
    kgame::editor_set(kgame::ED_COMPOSER,"草稿 Draft A");
    let _ = kgame::ed_composer.select_range(1,2);
    let _ = kgame::handle_action(app,kgame::ACT_SELECT_SESS_BASE+5802,106);
    check(kgame::ed_composer.text.len == 0,"draft leaked to another chat");
    kgame::editor_set(kgame::ED_COMPOSER,"Draft B");
    app.streams.push(kgame::LiveAiStream { session_id: 5802, .. });
    let _ = kgame::handle_action(app,kgame::ACT_SEND_CHAT,106);
    let _ = app.streams.pop();
    check(kgame::str_eq(kgame::ed_composer.text,"Draft B") && app.messages.len == 0,"draft lost during busy stream");
    let _ = kgame::handle_action(app,kgame::ACT_SELECT_SESS_BASE+5801,106);
    check(kgame::str_eq(kgame::ed_composer.text,"草稿 Draft A") && kgame::ed_composer.selection.cursor == 2,"restore chat draft");
    attach_after_resize(app,root);
    pick(app,kgame::Picker.All,"");
    kgame::picker_move(app,-1);
    check(app.palette_selected == app.pick_rows.len-1 && kgame::picker_start(app)>0, "reverse wrap");
    kgame::picker_move(app,1);
    check(app.palette_selected == 0,"forward wrap");
    check(!kgame::picker_pan(app,0.1) && kgame::picker_pan(app,-0.125) && app.pick_scroll==4.5 &&
        kgame::picker_start(app)==0,"fractional touchpad pan");
    for i in 0..7 { let _=kgame::picker_pan(app,-0.125); }
    check(kgame::picker_start(app)==1 && app.pick_scroll==36,"lost scroll remainder");
    let _=kgame::picker_pan(app,-200);
    let end=kgame::picker_start(app);
    check(end+kgame::picker_capacity(app)==app.pick_rows.len && !kgame::picker_pan(app,-0.01) &&
        kgame::picker_start(app)==end,"momentum wrapped at end");
    kgame::editor_set(kgame::ED_SEARCH,"no such command");
    kgame::picker_refresh(app);
    check(app.palette_selected == -1 && !kgame::handle_action(app,kgame::ACT_PICK_ROW,106),"empty result executed");
    kgame::picker_close(app);
    pick(app,kgame::Picker.Settings,"appearance");
    choose(app);
    check(app.top_view == kgame::TopView.Settings && app.settings_section == kgame::SettingsSection.Appearance,"settings navigation");
    app.top_view = kgame::TopView.Workspace;
    let _ = kgame::handle_action(app,kgame::ACT_SELECT_SESS_BASE+5801,111);
    kgame::editor_set(kgame::ED_COMPOSER,"unsent");
    let _ = kgame::handle_action(app,kgame::ACT_SEND_CHAT,112);
    let _ = kgame::handle_action(app,kgame::ACT_SEND_CHAT,113);
    check(kgame::str_eq(kgame::ed_composer.text,"unsent") && app.messages.len==1 && app.messages[0].kind==kgame::MsgKind.SetupHint,"unsent prompt duplicated");
    restart_layout(root);
    nested_layout(root);
    restore_shells(root);
    layout_properties();
    command_palette_and_apps_panel(root);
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
    kgame::out_line("PASS navigation: search, jump, mention, focus, tabs, large UTF-8 file, draft and disk conflict");
}

fn worktree_history() {
    var app=kgame::AppState {..};
    kgame::init_editors();
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    let tmp=str("/tmp/kgame-history-",time_ns(),"-",getpid());
    check(!is_dir(tmp) && make_dir(tmp),"temporary history fixture");
    defer { let _=kgame::run_cmd_sync(["/bin/rm","-rf",tmp],".",out,err); }
    defer kgame::release_documents(app);
    defer kgame::release_web(app);
    app.kar_store_dir=app.put_txt(str(tmp,"/chats"));
    let repo=str(tmp,"/repo");
    let side=str(tmp,"/side");
    check(make_dir(repo) && make_dir(side),"history projects");
    check(kgame::run_cmd_sync(["/usr/bin/git","init","-q","-b","main"],repo,out,err)==0 &&
        kgame::run_cmd_sync(["/usr/bin/git","config","core.hooksPath","/dev/null"],repo,out,err)==0 &&
        kgame::run_cmd_sync(["/usr/bin/git","-c","user.name=fixture","-c","user.email=fixture@example.invalid",
            "commit","--no-gpg-sign","-qm","initial","--allow-empty"],repo,out,err)==0,"history Git fixture");

    // Startup walks every project before restoring the last active one.
    let project=kgame::add_or_activate_project(app,repo,0,false,false);
    let a=app.active_worktree_id;
    let a_tab=app.active_tab_g0;
    let other=kgame::add_or_activate_project(app,side,0,false,false);
    let b=app.active_worktree_id;
    let b_chat=kgame::active_session_id(app);
    kgame::switch_active_worktree(app,a,0,false,false);
    let back=kgame::ACT_WT_BACK;
    let forward=kgame::ACT_WT_FORWARD;
    check(project>0 && other>0 && a!=b && app.wt_history_prev<0 && app.wt_history_next<0 &&
        !kgame::handle_action(app,back,1),"startup added synthetic visits");
    kgame::editor_set(kgame::ED_COMPOSER,"preserve this draft");
    check(kgame::handle_action(app,kgame::ACT_SELECT_SESS_BASE+b_chat,2) && app.wt_history_prev==a &&
        app.wt_history_next<0 && app.composer_session==b_chat,"cross-project chat visit");
    check(kgame::handle_action(app,kgame::ACT_WEB_BACK,2) && app.active_worktree_id==a &&
        kgame::handle_action(app,kgame::ACT_WEB_FORWARD,2) && app.active_worktree_id==b,
        "native bracket shortcuts should use worktree history when the browser is hidden");
    let c=kgame::git_create_worktree_real(app,0,"history-one","",0,3);
    let d=kgame::git_create_worktree_real(app,0,"history-two","",0,4);
    check(c>0 && d>0 && app.active_worktree_id==d && app.wt_history_prev==c,"new worktree history");
    app.projects[1].collapsed=true;
    check(kgame::handle_action(app,back,5) && app.active_worktree_id==c && app.wt_history_prev==b && app.wt_history_next==d &&
        kgame::handle_action(app,back,6) && app.active_worktree_id==b && app.active_project_id==other &&
        !app.projects[1].collapsed,"multiple back steps restore sidebar and project");
    check(kgame::handle_action(app,kgame::ACT_SELECT_SESS_BASE+b_chat,7) &&
        kgame::handle_action(app,kgame::ACT_SELECT_WT_BASE+b,8) && app.wt_history_next==c && app.wt_history_prev==a &&
        !kgame::handle_action(app,kgame::ACT_SELECT_WT_BASE+9999,9) && app.wt_history_next==c,"repeat and invalid visits changed history");
    check(kgame::handle_action(app,back,10) && app.active_worktree_id==a && app.wt_history_prev<0 &&
        kgame::str_eq(kgame::ed_composer.text,"preserve this draft") && !kgame::handle_action(app,back,11),"back boundary and draft");
    check(kgame::handle_action(app,forward,12) && app.active_worktree_id==b &&
        kgame::handle_action(app,forward,13) && app.active_worktree_id==c &&
        kgame::handle_action(app,forward,14) && app.active_worktree_id==d && !kgame::handle_action(app,forward,15),"multiple forward steps");
    check(kgame::handle_action(app,back,16) && kgame::handle_action(app,kgame::ACT_SELECT_TAB_BASE+a_tab,17) &&
        app.active_worktree_id==a && app.wt_history_prev==c && app.wt_history_next<0,"new tab visit clears forward");
    check(kgame::add_or_activate_project(app,side,18,false)==other && app.wt_history_prev==a &&
        kgame::handle_action(app,back,19) && kgame::handle_action(app,back,20) && app.active_worktree_id==c &&
        app.wt_history_next==a && app.wt_history_prev==b,"open existing project and return");
    check(kgame::git_remove_worktree_real(app,c,21) && app.active_worktree_id==a &&
        app.wt_history_prev==b && app.wt_history_next==b,"removing active tree retains valid navigation");
    check(kgame::handle_action(app,forward,22) && app.active_worktree_id==b &&
        kgame::handle_action(app,kgame::ACT_SELECT_WT_BASE+d,23) &&
        kgame::handle_action(app,kgame::ACT_SELECT_WT_BASE+a,24) &&
        kgame::handle_action(app,kgame::ACT_SELECT_WT_BASE+d,25) && kgame::handle_action(app,back,26) &&
        app.wt_history_prev==d && app.wt_history_next==d,"same destination on both stacks");
    check(kgame::git_remove_worktree_real(app,d,27) && app.wt_history_prev==b && app.wt_history_next<0,
        "removing inactive tree left stale targets");
    check(delete_dir(side) && kgame::handle_action(app,back,28)==false && app.wt_history_prev<0 &&
        app.active_worktree_id==a,"skip missing directories and repeated current targets");
    kgame::out_line("PASS worktree history, multi-step navigation, draft restore, branching, removal and missing targets");
}

fn palette_pointer() {
    var app=kgame::AppState {..};
    var host=desktop::Host {..};
    var tree=kgpui::Tree {..};
    var elements=kgpui::Elements {..};
    app.palette_open=true;
    app.active_editor_id=kgame::ED_SEARCH;
    kgame::editor_set(kgame::ED_SEARCH,"first second");
    let measured=kgame::tl_search.typeset(kgame::ed_search,0,19) { cluster => 10.0 };
    check(measured,"search text layout");
    let _=elements.child(-1,kgpui::div(9200+kgame::ED_SEARCH).size_full());
    check(elements.mount_elements(tree,host.state,kgpui::Rect {0,0,200,30}),"search field mount");
    // Route through the same event handler as the desktop without a system pointer.
    let click=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,clicks:1,x:22,y:15,..};
    let drag=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:52,y:15,..};
    let release=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:false,button:gfx::MOUSE_LEFT,x:52,y:15,..};
    let twice=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,clicks:2,x:82,y:15,..};
    check(kgame::handle_shortcuts_and_events(app,host,tree,[click],false,1) &&
        kgame::ed_search.selection.cursor==2,"caret did not follow click in palette");
    check(kgame::handle_shortcuts_and_events(app,host,tree,[drag,release],false,2) &&
        kgame::ed_search.selection.anchor==2 && kgame::ed_search.selection.cursor==5 &&
        app.text_drag.id==kgame::ED_NONE,"search drag selection");
    check(kgame::handle_shortcuts_and_events(app,host,tree,[twice,release],false,3) &&
        kgame::ed_search.selection.anchor==6 && kgame::ed_search.selection.cursor==12,"search word selection");
    kgame::out_line("PASS palette click, drag and double-click selection");
}

fn reveal_and_quick_actions(root:const u8[:]) {
    var app=kgame::AppState {..};
    app.viewport_w=1520;
    app.viewport_h=540;
    app.active_project_id=10;
    app.active_worktree_id=32;
    app.projects.push(kgame::ProjectInfo {id:10,name:app.put_txt("Project"),path:app.put_txt(root),collapsed:true,..});
    for i in 11..33 {
        app.worktrees.push(kgame::WorktreeInfo {id:i,project_id:10,name:app.put_txt(str("tree-",i)),path:app.put_txt(root),..});
    }
    app.sessions.push(kgame::SessionInfo {id:40,worktree_id:32,title:app.put_txt("Chat"),..});
    let chat=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Chat",kgame::ProviderKind.Anthropic,40,-1);
    app.top_view=kgame::TopView.Automations;
    app.active_editor_id=kgame::ED_FLOW_NAME;
    check(kgame::handle_action(app,kgame::ACT_SELECT_WT_BASE+32,1) &&
        app.top_view==kgame::TopView.Workspace && app.active_editor_id==kgame::ED_COMPOSER,"restore workspace focus");

    app.split_layout=kgame::SplitLayout.SplitHorizontal;
    let other=kgame::ensure_pane_tab(app,1,kgame::PaneKind.Chat,"Chat 2",kgame::ProviderKind.Anthropic,40,-1);
    let _=kgame::handle_action(app,kgame::ACT_NAV_AUTOMATIONS,2);
    app.streams.push(kgame::LiveAiStream {session_id:40,..});
    check(kgame::handle_action(app,kgame::ACT_QUICK_SLASH_BASE+2,3) && app.toast_text.len>0 &&
        app.messages.len==0 && app.top_view==kgame::TopView.Automations,"busy action feedback");
    let _=app.streams.pop();
    check(kgame::handle_action(app,kgame::ACT_QUICK_SLASH_BASE+2,4) && app.tabs.len==2 &&
        app.active_tab_g0==chat && app.active_tab_g1==other && app.focused_group==0 &&
        app.messages.len==2 && app.messages[1].kind==kgame::MsgKind.SystemNote,"quick action duplicated split chat");
    check(kgame::handle_action(app,kgame::ACT_QUICK_SLASH_BASE+1,5) &&
        app.sessions[0].status==kgame::AgentStatus.Error && app.messages.len==4 &&
        (kgame::str_contains_ci(app.txt(app.messages[3].body),"Git diff failed") ||
         kgame::str_contains_ci(app.txt(app.messages[3].body),"Git 差异检查失败")),"non-repository reported clean");
    let count=app.messages.len;
    app.active_worktree_id=31;
    check(kgame::handle_action(app,kgame::ACT_QUICK_SLASH_BASE+2,6) && app.messages.len==count &&
        app.toast_is_warning,"command reached a chat in a different worktree");
    kgame::out_line("PASS workspace focus, busy command, split chat, Git errors and worktree isolation");
}

fn nested_layout(root: const u8[:]) {
    var app=kgame::AppState { .. };
    defer kgame::release_documents(app);
    app.active_worktree_id=21;
    app.worktrees.push(kgame::WorktreeInfo {id:21,path:app.put_txt(root), .. });
    app.viewport_w=1550;
    app.viewport_h=940;
    app.sessions.push(kgame::SessionInfo {id:27,worktree_id:21,kar_chat_id:app.put_txt("agent"), .. });
    app.sessions.push(kgame::SessionInfo {id:28,worktree_id:21,kar_chat_id:app.put_txt("agent-2"), .. });
    let chat=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Chat",kgame::ProviderKind.OpenAI,27,-1);
    check(kgame::split_leaf(app,0,false,10)==1,"first cut");
    app.split_ratio=0.46;
    let one=kgame::ensure_pane_tab(app,1,kgame::PaneKind.Terminal,"one",kgame::ProviderKind.Shell,27,-1);
    check(kgame::split_leaf(app,0,true,10)==2 && app.split_layout==kgame::SplitLayout.Nested,"left subtree");
    let two=kgame::ensure_pane_tab(app,2,kgame::PaneKind.Terminal,"two",kgame::ProviderKind.Shell,27,-1);
    check(kgame::split_leaf(app,1,true,10)==3,"right subtree");
    app.pane_tree.cuts[2].ratio=0.39;
    app.pane_tree.cuts[3].ratio=0.61;
    let three=kgame::ensure_pane_tab(app,3,kgame::PaneKind.Chat,"three",kgame::ProviderKind.OpenAI,28,-1);
    app.focused_group=3;
    check(three>0 && kgame::active_tab_id_for_group(app,2)==two,"lost selected tab");
    check(kgame::split_leaf(app,3,false,10)==4,"nested right split");
    let four=kgame::ensure_pane_tab(app,4,kgame::PaneKind.Terminal,"four",kgame::ProviderKind.Shell,27,-1);
    let full=kgame::compute_effective_layout(app);
    check(full.groups==5 && app.plan.frames[1].w>app.plan.frames[3].w && app.plan.frames[0].h<app.plan.frames[1].h,"five-pane geometry");
    app.viewport_w=655;
    app.viewport_h=465;
    let compact=kgame::compute_effective_layout(app);
    check(compact.groups<5 && app.pane_tree.count==4 && kgame::active_tab_id_for_group(app,4)==four,"resize mutated the tree");
    app.viewport_w=1550;
    app.viewport_h=940;
    check(kgame::compute_effective_layout(app).groups==5,"lost expanded groups");
    let _=kgame::select_tab(app,three,15);
    let raw=kgame::serialize_state_json(app);
    var restored=kgame::AppState { .. };
    defer kgame::release_documents(restored);
    restored.viewport_w=1550;
    restored.viewport_h=940;
    restored.next_id=240;
    restored.worktrees.push(kgame::WorktreeInfo {id:222,path:restored.put_txt(root), .. });
    restored.sessions.push(kgame::SessionInfo {id:255,worktree_id:222,kar_chat_id:restored.put_txt("agent"), .. });
    restored.sessions.push(kgame::SessionInfo {id:256,worktree_id:222,kar_chat_id:restored.put_txt("agent-2"), .. });
    check(kgame::apply_state_json(restored,raw),"parse nested layout");
    let saved=kgame::serialize_state_json(restored);
    check(kgame::str_contains_ci(saved,"cuts"),"unopened tree lost");
    kgame::switch_active_worktree(restored,222,100,false);
    check(restored.focused_group==3 && restored.tabs.len==5,"focus after restore");
    check(kgame::compute_effective_layout(restored).groups==5 && restored.pane_tree.cuts[4].target==3 &&
       restored.pane_tree.cuts[3].ratio>0.609 && restored.pane_tree.cuts[2].ratio<0.391 && restored.terminals.len==0,"restore geometry and no shell replay");
    let _=kgame::handle_action(restored,kgame::ACT_SPLIT_SINGLE,110);
    let folded=kgame::serialize_state_json(restored);
    var reopened=kgame::AppState { .. };
    defer kgame::release_documents(reopened);
    reopened.viewport_w=1550;
    reopened.viewport_h=940;
    reopened.worktrees.push(kgame::WorktreeInfo {id:999,path:reopened.put_txt(root), .. });
    reopened.sessions.push(kgame::SessionInfo {id:9999,worktree_id:999,kar_chat_id:reopened.put_txt("agent"), .. });
    reopened.sessions.push(kgame::SessionInfo {id:9998,worktree_id:999,kar_chat_id:reopened.put_txt("agent-2"), .. });
    check(kgame::apply_state_json(reopened,folded),"cold preset parse");
    kgame::switch_active_worktree(reopened,999,111,false);
    check(reopened.split_layout==kgame::SplitLayout.Single && reopened.pane_tree.count==4,"preset lost tree");
    check(kgame::handle_action(reopened,kgame::ACT_RESTORE_NESTED,112) && reopened.focused_group==3 &&
        kgame::compute_effective_layout(reopened).groups==5,"restore custom layout");
    let _=kgame::handle_action(reopened,kgame::ACT_SPLIT_H,125);
    check(kgame::handle_action(reopened,kgame::ACT_RESTORE_NESTED,130) && reopened.focused_group==3 && reopened.pane_tree.cuts[3].ratio>0.609,"restore after two panes");
    check(kgame::join_leaf(app,1,20) && app.pane_tree.count==3 && app.tabs.len==5 && app.active_tab_g1==one &&
       app.active_tab_g0==chat && app.active_tab_g2==two && kgame::active_tab_id_for_group(app,3)==four,"join left sibling");
    check(kgame::join_leaf(app,3,21) && app.active_tab_g1==four && app.active_tab_g2==two && app.tabs.len==5,"join nested sibling");
    check(kgame::join_leaf(app,0,22) && app.active_tab_g0==chat && app.active_tab_g1==four && app.split_layout==kgame::SplitLayout.SplitHorizontal,"join root branch");
    check(kgame::join_leaf(app,1,23) && app.active_tab_g0==four && app.split_layout==kgame::SplitLayout.Single && app.tabs.len==5,"merge all retained tabs");
    var invalid=kgame::AppState { .. };
    check(kgame::apply_state_json(invalid,"{\"layouts\":[{\"path\":\"/tmp\",\"mode\":\"nested\",\"x\":5000,\"y\":5000,\"focus\":0,\"cuts\":[{\"target\":1,\"ratio\":5000,\"down\":true}],\"tabs\":[]}]}") && invalid.saved_layouts.len==0,"malformed parent accepted");
    let v4="{\"version\":4,\"layouts\":[{\"path\":\"/tmp\",\"mode\":\"horizontal\",\"x\":5700,\"y\":5000,\"focus\":1,\"tabs\":[{\"kind\":\"terminal\",\"ref\":\"\",\"group\":1,\"selected\":true}]}]}";
    check(kgame::apply_state_json(invalid,v4) && invalid.saved_layouts.len==1 && invalid.saved_layouts[0].mode==kgame::SplitLayout.SplitHorizontal &&
        invalid.saved_tabs.len==1 && !invalid.saved_tabs[0].pinned && invalid.saved_tabs[0].reference.len==0,"legacy preset migration");
    kgame::out_line("PASS five nested panes, independent cuts, folding, cold restore, four merges, legacy v4 and invalid parent");
}

fn layout_properties() {
    var seed:i64=1341;
    var count=0;
    var deepest=0;
    var plan=kgame::PanePlan { .. };
    for pass in 0..160 {
        var panes=kgame::PaneTree { .. };
        for i in 1..kgame::PANE_LIMIT {
            seed=(seed*48271)%2147483647;
            let parent=if pass==0 { i-1 } else { seed%i };
            if !kgame::append_cut(panes,parent,(seed%2)==0,(100+seed%9801)/10000.0) { abort("reject valid split"); }
            for w in [820,1140,1440,2160,3840,12000] {
                let width:f32=w;
                let height:f32=if w==12000 { 10000 } else { w*0.6 };
                kgame::plan_panes(panes,width,height,plan);
                if w==12000 && plan.count!=i { abort("full history missing"); }
                var area:f64=0;
                deepest=max(deepest,plan.count+1);
                for g in 0..plan.count+1 {
                    let r=plan.frames[g];
                    if r.w<kgame::PANE_MIN_W || r.h<kgame::PANE_MIN_H || r.x<0 || r.y<0 ||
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
        if kgame::append_cut(panes,0,true,0.5) { abort("overflow"); }
    }
    kgame::out_line(str("PASS ",count," layouts up to ",deepest," groups, bounds, area, no overlap, corner placement"));
}

fn restore_shells(root: const u8[:]) {
    var app=kgame::AppState { .. };
    defer kgame::close_terminals(app);
    app.active_worktree_id=11;
    app.worktrees.push(kgame::WorktreeInfo {id:11,path:app.put_txt(root), .. });
    app.viewport_w=1200;
    app.viewport_h=800;
    let _=kgame::new_terminal(app,0,1);
    let tab=app.active_tab_g0;
    kgame::editor_set(kgame::ED_TERMINAL,"private-input");
    check(kgame::handle_action(app,kgame::ACT_TERM_RIGHT,2) && kgame::handle_action(app,kgame::ACT_TERM_DOWN,3),"terminal splits");
    let layout=kgame::terminal_layout(app,tab);
    check(layout.tree.count==2 && layout.focus==2,"terminal tree shape");
    app.terminal_layouts[0].tree.cuts[2].ratio=0.37;
    let raw=kgame::serialize_state_json(app);
    check(!kgame::str_contains_ci(raw,"private-input") && kgame::str_contains_ci(raw,"shell_focus"),"saved shell contents");
    var cold=kgame::AppState { .. };
    cold.worktrees.push(kgame::WorktreeInfo {id:18,path:cold.put_txt(root), .. });
    check(kgame::apply_state_json(cold,raw),"cold read");
    let copy=kgame::serialize_state_json(cold);
    var restored=kgame::AppState { .. };
    defer kgame::close_terminals(restored);
    restored.next_id=900;
    restored.worktrees.push(kgame::WorktreeInfo {id:42,path:restored.put_txt(root), .. });
    check(kgame::apply_state_json(restored,copy) && restored.restore_workspace,"restore settings");
    restored.restore_workspace=false;
    check(!kgame::restore_layout_from_disk(restored,0,-1) && restored.tabs.len==0,"disabled layout restored tabs");
    restored.restore_workspace=true;
    check(kgame::restore_layout_from_disk(restored,0,-1),"cold layout unavailable");
    check(restored.tabs.len==1 && restored.terminal_layouts.len==1 && restored.terminals.len==0,"eager shell launch");
    let saved=kgame::terminal_layout(restored,restored.tabs[0].id);
    check(saved.tree.count==2 && saved.tree.cuts[2].target==1 && saved.tree.cuts[2].down && saved.tree.cuts[2].ratio==0.37 &&
        saved.focus==2 && saved.keys[0]==restored.tabs[0].id && saved.keys[2]>900 && saved.keys[2]!=saved.keys[1],"shell restore");
    let edge=kgame::TabDrop {group:1,source_leaf:0,down:false, ..};
    check(kgame::detach_shell(app,tab,edge,4),"detach to new workbench pane");
    let detached=app.active_tab_g1;
    check(kgame::shell_tab(app,tab)==detached && kgame::active_terminal_key(app)==tab && app.tabs.len==2,"edge detach duplicated shell");
    let moved=kgame::serialize_state_json(app);
    var again=kgame::AppState { .. };
    again.worktrees.push(kgame::WorktreeInfo {id:52,path:again.put_txt(root), .. });
    check(kgame::apply_state_json(again,moved) && kgame::restore_layout_from_disk(again,0,-1) &&
        again.tabs.len==2 && again.terminal_layouts.len==1 && again.terminal_layouts[0].tree.count==1 &&
        again.tabs[1].group==1 && again.terminals.len==0,"reopened a duplicate detached pane");
    check(kgame::select_tab(app,tab,4),"return to source");
    let _=kgame::handle_action(app,kgame::ACT_TERM_CLOSE,4);
    let _=kgame::handle_action(app,kgame::ACT_TERM_CLOSE,5);
    check(!kgame::str_contains_ci(kgame::serialize_state_json(app),"shell_focus"),"closed panes persisted");
    kgame::out_line("PASS cold terminal splits, focus, ratios, fresh keys, no replay, edge detach without duplication, closed pane removal");
}

fn game_command_routes(state:kgame::AppState&) {
    let queries=["/game","/automate","/回归测试"];
    let slots=[kgame::SLASH_GAME,kgame::SLASH_AUTOMATE,kgame::SLASH_AUTOMATE];
    let targets=[kgame::ACT_NAV_CUSTOMIZE,kgame::ACT_NAV_AUTOMATIONS,kgame::ACT_NAV_AUTOMATIONS];
    for i in queries.len {
        kgame::editor_set(kgame::ED_COMPOSER,queries[i]);
        check(kgame::slash_show(state,1900) && kgame::slash_menu.count>0 && kgame::slash_menu.rows[0]==slots[i],
            "game or QA command did not rank first");
        check(kgame::slash_dispatch(state,kgame::ACT_SLASH_ITEM+slots[i],1901)==targets[i] &&
            kgame::ed_composer.text.len==0 && state.messages.len==0 && !kgame::slash_menu.open,
            "game or QA command must navigate without sending a chat");
    }
}

fn command_palette_and_apps_panel(root:const u8[:]) {
    var state=kgame::AppState { .. };
    defer kgame::release_web(state);
    defer kgame::release_documents(state);
    kgame::init_editors();
    state.active_worktree_id=42;
    state.viewport_w=1450;
    state.viewport_h=860;
    state.auto_save=false;
    state.worktrees.push(kgame::WorktreeInfo { id:42,path:state.put_txt(root), .. });
    state.sessions.push(kgame::SessionInfo { id:43,worktree_id:42,title:state.put_txt("Main Chat"), .. });
    let _=kgame::ensure_pane_tab(state,0,kgame::PaneKind.Chat,"Main Chat",kgame::ProviderKind.OpenAI,43,-1);
    state.active_editor_id=kgame::ED_COMPOSER;
    game_command_routes(state);
    kgame::editor_set(kgame::ED_COMPOSER,"pending");

    // 3-tab Grok Command Palette (0=All, 1=Chats, 2=Files)
    check(kgame::handle_action(state,kgame::ACT_OPEN_PALETTE,2000) && state.palette_open && state.palette_tab==0 && state.active_editor_id==kgame::ED_SEARCH,"palette focus");
    kgame::editor_set(kgame::ED_SEARCH,"Bug");
    kgame::picker_refresh(state);
    check(state.pick_rows.len>0 && state.pick_rows[0].action==kgame::ACT_NAV_AUTOMATIONS,"Bug search must find test automation");
    kgame::editor_set(kgame::ED_SEARCH,"/game");
    kgame::picker_refresh(state);
    check(state.pick_rows.len>0 && state.pick_rows[0].action==kgame::ACT_NAV_CUSTOMIZE,"game creation shortcut");
    kgame::editor_set(kgame::ED_SEARCH,"");
    kgame::picker_refresh(state);
    check(kgame::handle_action(state,kgame::ACT_PALETTE_TAB_BASE+1,2005) && state.palette_tab==1 && state.pick_rows.len>=1,"chats tab results");
    check(kgame::handle_action(state,kgame::ACT_PALETTE_TAB_BASE+2,2010) && state.palette_tab==2,"files tab selected");
    while kgame::index_step(state) {}
    kgame::editor_set(kgame::ED_SEARCH,"B.k");
    kgame::picker_refresh(state);
    check(state.pick_rows.len>=1,"file search in Files tab");
    choose(state);
    check(state.apps_panel_open && state.apps_tab==kgame::AppsTab.Files && state.active_editor_id==kgame::ED_CODE,"opened file in Right Apps Panel");
    check(kgame::ed_code.insert_text("unsaved"),"dirty editor");
    kgame::code_changed(state);
    let draft=str(kgame::ed_code.text);
    let original=state.editor_doc;
    let preview=str(root,"/sample.ppm");
    check(write_file(preview,"P3\n1 1\n255\n255 200 0\n"),"preview fixture");
    defer delete_file(preview);
    check(kgame::open_document(state,"sample.ppm",0,1,2011) && kgame::is_photo(state,state.editor_doc) &&
        state.documents[original].dirty && kgame::str_eq(state.documents[original].draft,draft) &&
        kgame::ed_code.text.len==0 && !state.editor_file_dirty && state.editor_file_path.len==0,"image preview stole dirty buffer");
    check(kgame::open_document(state,"B.k",0,1,2012) && state.editor_file_dirty &&
        kgame::str_eq(kgame::ed_code.text,draft),"unsaved source lost on return from preview");

    // Switch through Apps Panel tabs & fullscreen without losing code draft
    check(kgame::handle_action(state,kgame::ACT_APPS_SELECT_BASE+1,2020) && state.apps_tab==kgame::AppsTab.Changes &&
        state.active_editor_id==kgame::ED_NONE,"hidden code editor kept focus in Changes");
    check(kgame::handle_action(state,kgame::ACT_APPS_SELECT_BASE+4,2030) && state.apps_tab==kgame::AppsTab.Browser && state.web_tabs.len==1,"browser tab");
    kgame::editor_set(kgame::ED_ADDRESS,"unsubmitted query");
    check(kgame::handle_action(state,kgame::ACT_APPS_FULLSCREEN,2040) && state.apps_fullscreen,"apps fullscreen on");
    check(kgame::handle_action(state,kgame::ACT_APPS_SELECT_BASE+2,2050) && state.apps_tab==kgame::AppsTab.Files &&
        state.active_editor_id==kgame::ED_CODE && state.web_editing<0 && kgame::current_web(state)<0,"return to files tab");
    check(kgame::str_contains_ci(kgame::ed_code.text,"unsaved"),"dirty draft preserved across Apps tabs");
    check(kgame::handle_action(state,kgame::ACT_APPS_TOGGLE,2060) && !state.apps_panel_open && !state.apps_fullscreen,"hide apps panel");
    check(state.active_editor_id==kgame::ED_COMPOSER && kgame::str_eq(kgame::ed_composer.text,"pending"),"hidden file kept keyboard");
    check(kgame::handle_action(state,kgame::ACT_APPS_TOGGLE,2061) && state.active_editor_id==kgame::ED_CODE,"reopen files focus");
    // Files was opened first. The visible neighbor is Changes, followed by Browser.
    check(state.apps_tab_order[0]==2 && state.apps_tab_order[1]==1 && state.apps_tab_order[2]==4,
        "switching app tabs silently reordered them");
    check(kgame::handle_action(state,kgame::ACT_CLOSE_CURRENT_TAB,2062) && state.apps_tab==kgame::AppsTab.Changes &&
        state.active_editor_id==kgame::ED_NONE && state.apps_tab_order[0]==1 && state.apps_tab_order[1]==4 &&
        kgame::active_session_id(state)==43,"Cmd+W must select the adjacent visible tab in open order");
    check(kgame::handle_action(state,kgame::ACT_APPS_SELECT_BASE+4,2062) && state.apps_tab==kgame::AppsTab.Browser &&
        state.active_editor_id==kgame::ED_ADDRESS && kgame::str_eq(kgame::ed_address.text,"unsubmitted query") &&
        kgame::active_session_id(state)==43,"browser draft or session lost on returning to its open tab");
    check(kgame::handle_action(state,kgame::ACT_APPS_SELECT_BASE+3,2063) && state.pty_focused,"open terminal");
    check(kgame::handle_action(state,kgame::ACT_APPS_CLOSE_BASE+1,2064) && state.pty_focused,"closing inactive tab lost terminal focus");
    check(kgame::handle_action(state,kgame::ACT_APPS_TOGGLE,2065) && !state.pty_focused &&
        state.active_editor_id==kgame::ED_COMPOSER,"hidden PTY consumed keys");
    check(kgame::handle_action(state,kgame::ACT_APPS_TOGGLE,2066) && state.pty_focused,"terminal not focused after re-opening");
    check(kgame::handle_action(state,kgame::ACT_APPS_FULLSCREEN,2066) &&
        kgame::handle_action(state,kgame::ACT_SWITCH_TERM_CHAT,2066) && !state.apps_fullscreen &&
        !state.pty_focused && state.active_editor_id==kgame::ED_COMPOSER,"terminal sent input to obscured chat");
    check(kgame::handle_action(state,kgame::ACT_APPS_FULLSCREEN,2067) &&
        kgame::handle_action(state,kgame::ACT_SELECT_SESS_BASE+43,2068) && !state.apps_fullscreen && !state.pty_focused &&
        state.active_editor_id==kgame::ED_COMPOSER,"selected chat hidden by fullscreen app");
    check(kgame::handle_action(state,kgame::ACT_NAV_SETTINGS,2069) &&
        kgame::handle_action(state,kgame::ACT_APPS_SELECT_BASE+2,2070) && state.top_view==kgame::TopView.Workspace &&
        kgame::str_eq(kgame::ed_code.text,draft),"opening Files from settings left the editor hidden");
    let html=str(root,"/sample.html");
    check(write_file(html,"<!doctype html><title>preview</title>"),"HTML fixture");
    defer delete_file(html);
    check(kgame::open_document(state,"sample.html",0,1,2071) && kgame::handle_action(state,kgame::ACT_WEB_PREVIEW,2072) &&
        state.apps_tab==kgame::AppsTab.Browser && state.split_layout==kgame::SplitLayout.Single &&
        kgame::current_web(state)>=0 && kgame::str_eq(state.txt(state.web_tabs[kgame::current_web(state)].url),"sample.html") &&
        kgame::active_session_id(state)==43,"HTML preview should not create a second chat pane");
    kgame::out_line("PASS Grok 3-tab command palette and Right Apps Panel lifecycle with draft preservation");
}


// Simulate independent subprocess streams with a fixture that only emits
// local JSON. Keep it behind a release file to prove both tasks overlap.
fn multitask_test(root:const u8[:]) {
    var app=kgame::AppState {..};
    app.viewport_w=1240;
    app.viewport_h=740;
    app.active_project_id=1;
    app.active_worktree_id=2;
    app.worktrees.push(kgame::WorktreeInfo {id:2,project_id:1,path:app.put_txt(root),..});
    app.sessions.push(kgame::SessionInfo {id:3,worktree_id:2,provider:kgame::ProviderKind.CodexCli,
        model:app.put_txt("fake"),permission:kgame::PermissionMode.AskBeforeEdits,..});
    app.sessions.push(kgame::SessionInfo {id:4,worktree_id:2,..});
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Parent",kgame::ProviderKind.CodexCli,3,-1);
    let store=str(root,"/multitask");
    let exe=str(root,"/fake");
    let release=str(root,"/release");
    // A background CLI cannot ask for edit approval. Check the read-only
    // sandbox and the entire argument list before accepting either prompt.
    let source=str("#!/bin/sh\n",
        "[ \"$#\" -eq 8 ] && [ \"$1\" = exec ] && [ \"$2\" = --sandbox ] && [ \"$3\" = read-only ] || exit 3\n",
        "[ \"$4\" = --model ] && [ \"$5\" = fake ] && [ \"$6\" = --json ] && [ \"$7\" = -- ] || exit 3\n",
        "[ \"$8\" = alpha ] || [ \"$8\" = beta ] || exit 3\n",
        "i=0; while [ ! -e release ] && [ $i -lt 180 ]; do /bin/sleep 0.02; i=$((i+1)); done\n",
        "printf '{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"%s done\"}}\\n' \"$8\"\n");
    check(write_file(exe,source) && chmod(exe,448),"write local multitask fixture");
    app.kar_store_dir=app.put_txt(store);
    app.runtimes.push(kgame::DetectedRuntime {backend_id:7,available:false,bin_path:app.put_txt(exe),..});
    kgame::editor_set(kgame::ED_COMPOSER,"alpha\nbeta");
    check(kgame::handle_action(app,kgame::ACT_MULTITASK,10) && app.sessions[0].multitask &&
        app.top_view==kgame::TopView.Workspace && app.streams.len==0 && app.active_editor_id==kgame::ED_COMPOSER,"multitask mode");
    let t=kgame::task_mix(app,3,true,45);
    check(t>0 && t<1 && kgame::task_mix(app,3,true,180)==1,"animated task mode");
    app.reduced_motion=true;
    check(kgame::task_mix(app,3,true,45)==1,"reduced task motion");
    check(kgame::handle_action(app,kgame::ACT_TASK_REVIEW,15) && app.task_preview.count==2 &&
        kgame::task_blocker(app,app.task_preview).len>0,"unconfigured model preview");
    kgame::restore_workspace_focus(app,15);
    check(app.active_editor_id==kgame::ED_NONE && !kgame::tree_field_visible(app,kgame::ED_COMPOSER) &&
        kgame::task_review_open(app,3),"editor active behind task review");
    let _=kgame::handle_action(app,kgame::ACT_TASK_START,16);
    check(app.streams.len==0 && app.sessions.len==2 && kgame::str_eq(kgame::ed_composer.text,"alpha\nbeta"),"blocked launch lost draft");
    let _=kgame::handle_action(app,kgame::ACT_TASK_EDIT,20);
    let _=kgame::handle_action(app,kgame::ACT_SELECT_SESS_BASE+4,21);
    check(!app.sessions[1].multitask && kgame::ed_composer.text.len==0,"mode leaked to another session");
    let _=kgame::handle_action(app,kgame::ACT_SELECT_SESS_BASE+3,22);
    check(app.sessions[0].multitask && kgame::str_eq(kgame::ed_composer.text,"alpha\nbeta"),"draft did not return");
    app.runtimes[0].available=true;
    app.runtimes[0].cli_status=kgame::CliStatus.SignedIn;
    app.provider_cfg.models[7]=app.sessions[0].model;
    app.sessions[0].permission=kgame::PermissionMode.PlanOnly;
    let _=kgame::handle_action(app,kgame::ACT_SEND_CHAT,24);
    let _=kgame::handle_action(app,kgame::ACT_TASK_START,25);
    check(app.streams.len==0 && app.sessions.len==2 && kgame::task_blocker(app,app.task_preview).len>0,"plan mode launched tasks");
    let _=kgame::handle_action(app,kgame::ACT_TASK_EDIT,26);
    let _=kgame::handle_action(app,kgame::ACT_TASK_EXIT,27);
    check(!app.sessions[0].multitask && app.sessions[0].permission==kgame::PermissionMode.PlanOnly &&
        kgame::str_eq(kgame::ed_composer.text,"alpha\nbeta"),"exiting mode changed permissions or draft");
    app.sessions[0].permission=kgame::PermissionMode.AskBeforeEdits;
    kgame::editor_set(kgame::ED_COMPOSER,"/multitask  alpha\n/sh test");
    let _=kgame::handle_action(app,kgame::ACT_SEND_CHAT,28);
    check(app.sessions[0].multitask && kgame::str_eq(kgame::ed_composer.text,"alpha\n/sh test"),"slash mode switch");
    let _=kgame::handle_action(app,kgame::ACT_TASK_REVIEW,29);
    check(app.streams.len==0 && app.task_preview.owner<0 && app.toast_is_warning,"slash command accepted as task");
    kgame::editor_set(kgame::ED_COMPOSER,"1\n2\n3\n4\n5\n6\n7\n8\n9");
    let _=kgame::handle_action(app,kgame::ACT_TASK_REVIEW,30);
    check(app.task_preview.owner<0 && app.sessions.len==2,"batch overflow partially launched");
    kgame::editor_set(kgame::ED_COMPOSER,"alpha");
    let _=kgame::handle_action(app,kgame::ACT_TASK_REVIEW,31);
    kgame::editor_set(kgame::ED_COMPOSER,"alpha\r\n\n beta ");
    check(!kgame::handle_action(app,kgame::ACT_TASK_START,32) && app.streams.len==0,"stale approval accepted");
    let _=kgame::handle_action(app,kgame::ACT_TASK_REVIEW,33);
    check(app.task_preview.count==2 && app.streams.len==0 && app.messages.len==0,"review sent tasks");
    app.sessions[0].model=app.put_txt("changed");
    let _=kgame::handle_action(app,kgame::ACT_TASK_START,34);
    check(app.streams.len==0 && app.task_preview.owner<0 && app.sessions.len==2,"changed model accepted");
    app.sessions[0].model=app.put_txt("fake");
    let _=kgame::handle_action(app,kgame::ACT_TASK_REVIEW,35);
    check(write_file(store,"occupied"),"fixture for storage error");
    let _=kgame::handle_action(app,kgame::ACT_TASK_START,36);
    check(app.streams.len==0 && app.sessions.len==2 && kgame::str_eq(kgame::ed_composer.text,"alpha\r\n\n beta "),"storage failure lost draft");
    check(delete_file(store),"clear test file");
    let latest=str(store,"/latest");
    check(make_dir(store) && write_file_atomic(latest,"chat-existing"),"seed current Kar chat");
    let draft="  尚未发送 \r\n\n\tprivate text  ";
    kgame::editor_set(kgame::ED_COMPOSER,draft);
    let _=kgame::handle_action(app,kgame::ACT_TASK_REVIEW,36);
    let preview=app.task_preview;
    check(chmod(exe,384),"disable local fixture");
    let _=kgame::handle_action(app,kgame::ACT_TASK_START,36);
    check(app.toast_is_warning && app.task_preview.owner<0 && app.active_editor_id==kgame::ED_COMPOSER &&
        kgame::str_eq(kgame::ed_composer.text,draft),"unavailable executable lost the exact draft");
    check(chmod(exe,448),"enable local fixture");
    app.runtimes[0].available=false;
    check(!kgame::launch_task(app,preview,70,"private text",root,36),"unavailable model started task");
    app.runtimes[0].available=true;
    var entries:u8[>..]=[];
    var pointer:u8[>..]=[];
    check(app.streams.len==0 && app.sessions.len==2 && app.messages.len==0 && app.kar_total_chats==0 &&
        list_dir(store,entries) && kgame::str_eq(kgame::trim_slice(entries),"latest") &&
        read_file(latest,pointer) && kgame::str_eq(pointer,"chat-existing"),"failed launch left orphan chat or changed latest");
    kgame::editor_set(kgame::ED_COMPOSER,"alpha\r\n\n beta ");
    let _=kgame::handle_action(app,kgame::ACT_TASK_REVIEW,37);
    check(kgame::handle_action(app,kgame::ACT_TASK_START,38) && app.streams.len==2 && app.sessions.len==4 &&
        app.messages.len==5 && app.composer_session==3 && kgame::ed_composer.text.len==0,"concurrent launches");
    check(!kgame::handle_action(app,kgame::ACT_TASK_START,39) && app.streams.len==2,"repeated approval launched duplicates");
    let a=app.sessions[2];
    let b=app.sessions[3];
    // A cwd too long for proc_spawn_ex fails after Kar has reserved the
    // first turn. No subprocess can start, and prior chats must survive.
    var bad_path:u8[>..]=[];
    for i in 0..8192 { bad_path.push('x'); }
    check(!kgame::launch_task(app,preview,a.task_group,"private text",bad_path,39),"invalid process started a task");
    pointer.clear();
    check(app.streams.len==2 && app.sessions.len==4 && app.messages.len==5 && app.kar_total_chats==2 &&
        kgame::str_eq(app.txt(a.title),"alpha") && kgame::str_eq(app.txt(b.title),"beta") &&
        read_file(latest,pointer) && kgame::str_eq(pointer,app.txt(b.kar_chat_id)),"failed launch displaced an active sibling");
    check(a.permission==kgame::PermissionMode.AskBeforeEdits && b.permission==a.permission && a.task_group==b.task_group &&
        a.task_group==app.messages[4].task_group && !kgame::str_eq(app.txt(a.kar_chat_id),app.txt(b.kar_chat_id)) &&
        kgame::str_eq(app.txt(app.messages[0].body),"alpha") && kgame::str_eq(app.txt(app.messages[2].body),"beta"),"child task identity");
    check(kgame::handle_action(app,kgame::ACT_STOP_TASK_BASE+a.id,40) && app.sessions[2].task_finished && app.sessions[2].task_status==kgame::AgentStatus.Idle,"task stop did not preserve first outcome");
    check(app.streams.len==1 && kgame::session_running(app,b.id) && app.sessions[2].status==kgame::AgentStatus.Idle,"stopping one task stopped both");
    check(write_file(release,"ok"),"release local fixture");
    for i in 0..200 {
        let _=kgame::poll_ai_stream(app,41+i);
        if app.streams.len==0 { break; }
        sleep_ms(10);
    }
    check(app.streams.len==0 && app.sessions[3].status==kgame::AgentStatus.Ready &&
        kgame::str_eq(app.txt(app.messages[3].body),"beta done"),"child response routing");
    check(app.sessions[3].task_finished && app.sessions[3].task_status==kgame::AgentStatus.Ready,"task completion missing");
    app.streams.push(kgame::LiveAiStream {session_id:b.id,kar_turn:2,..});
    check(!kgame::handle_action(app,kgame::ACT_STOP_TASK_BASE+b.id,249) && app.streams.len==1,"old task card stopped a follow-up");
    let _=app.streams.pop();
    check(kgame::handle_action(app,kgame::ACT_SELECT_SESS_BASE+b.id,251) && app.composer_session==b.id &&
        !app.sessions[3].multitask,"open independent task");
    for i in 2..4 {
        let dir=str(store,"/",app.txt(app.sessions[i].kar_chat_id));
        check(kgame::kar_last_turn(dir)==1,"child turn not saved");
        var prefs:u8[>..]=[];
        check(read_file(str(dir,"/preferences.json"),prefs) &&
            !kgame::str_contains_ci(prefs,app.txt(app.sessions[i].title)),"task text duplicated as empty title");
        var listing:u8[>..]=[];
        check(read_file(str(dir,"/sidebar.json"),listing) &&
            !kgame::str_contains_ci(listing,app.txt(app.sessions[i].title)),"sidebar state duplicated task prompt");
        for file in ["0","1","preferences.json","sidebar.json","usage.json"] { let _=delete_file(str(dir,"/",file)); }
        let _=delete_dir(dir);
    }
    let _=delete_file(str(store,"/latest"));
    check(delete_dir(store),"failed task left private data or an empty directory");
    let _=delete_file(release);
    let _=delete_file(exe);
    kgame::out_line("PASS multitask review, guardrails, retries, private drafts, concurrent offline chats and targeted cancellation");
}
