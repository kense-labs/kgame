import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import kwrok from "..";
import os;
import std;

// No window, native pointer, provider probing or real model request. Exercise
// the rendered KGPUI hit targets, keyboard handler and production dispatcher.
var host=desktop::Host {..};
var tree=kgpui::Tree {..};
var els=kgpui::Elements {..};
var ax=kgpui::Semantics {..};
var now:i64=100;
var clicks:i64=0;

fn check(ok:bool,why:const u8[:]) {
    if !ok { abort(why); }
}
fn mount(app:kwrok::AppState&) {
    now+=300;
    kwrok::settle_viewport(app,now);
    if app.reset_changes_scroll {
        let _=app.page_scroll.scroll_to_top(tree);
        app.reset_changes_scroll=false;
    }
    let box=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    check(els.render_elements(tree,host.state,box) { u =>
        kwrok::build_root_ui(u,app);
        let _=u.measure_fonts(kwrok::live_book.ui_faces,14,2);
    },"KGPUI layout");
    kwrok::reveal_settings_row(app,tree);
    check(els.describe_elements(tree,host.state,ax),"KGPUI accessibility");
}
fn node(name:const u8[:]) -> kgpui::SemanticNode {
    var found=kgpui::SemanticNode {..};
    for n in ax.nodes {
        if ax.bytes[n.name..n.value]!=name { continue; }
        if els.element_action(tree,n.id)>0 { return n; }
        found=n;
    }
    found
}
fn target(app:kwrok::AppState&,name:const u8[:]) -> kgpui::SemanticNode {
    let n=node(name);
    let r=n.bounds;
    check(n.id>0 && n.enabled && r.w>=15 && r.h>=15 && r.x>=0 && r.x+r.w<=app.viewport_w+0.1 &&
        r.y>=0 && r.y+r.h<=app.viewport_h+0.1,str("missing/clipped ",name," width ",app.viewport_w," at ",r.x,",",r.y," ",r.w,"×",r.h));
    check(tree.hit_target(kgpui::Point {r.x+r.w/2,r.y+r.h/2})==n.id,str("obscured ",name));
    n
}
fn click(app:kwrok::AppState&,name:const u8[:],fraction:f32=0.5) {
    let n=target(app,name);
    let r=n.bounds;
    let x=r.x+r.w*fraction;
    let y=r.y+r.h/2;
    let _=kgpui::dispatch(host.state,tree.targets,kgpui::Input {x:x,y:y,down:true,..});
    check(host.state.capture==n.id,str("press ",name));
    let id=kgpui::dispatch(host.state,tree.targets,kgpui::Input {x:x,y:y,up:true,..});
    let act=els.element_action(tree,id);
    check(id==n.id && act>0 && kwrok::ui_action(app,act,now),str("unhandled click ",name," action ",act));
    clicks++;
    mount(app);
}
fn key(app:kwrok::AppState&,name:const u8[:],command:bool=false) {
    let event=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode(name) as i32,
        mods:if command { gfx::MOD_GUI } else { 0 },down:true,..};
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[event],false,now),str("key ",name));
    mount(app);
}
fn search(app:kwrok::AppState&,q:const u8[:],expected:i64) {
    check(app.palette_open && app.active_editor_id==kwrok::ED_SEARCH,"search not focused");
    kwrok::editor_set(kwrok::ED_SEARCH,q);
    kwrok::picker_refresh(app);
    mount(app);
    if expected<0 {
        check(app.pick_rows.len==0 && app.palette_selected<0,str("unexpected results: ",q));
        return;
    }
    check(app.pick_rows.len>0 && app.palette_selected==0,str("no match: ",q));
    let actual=app.pick_rows[0].action;
    check(actual==expected,str("wrong best result for ",q," expected ",expected," got ",actual));
    if app.picker==kwrok::Picker.Settings {
        for r in app.pick_rows {
            check(kwrok::settings_valid_target(app,r.action),"settings result would mutate state or open a hidden control");
        }
    }
}
fn choose_first(app:kwrok::AppState&) {
    let row=app.pick_rows[0];
    let name=str(kwrok::picker_text(app,row.label),"  ",kwrok::picker_text(app,row.detail));
    click(app,name);
    check(!app.palette_open,"picker stayed open");
}

fn layout_sweep(app:kwrok::AppState&) {
    app.native_titlebar_active=true;
    app.viewport_h=940;
    check(kwrok::handle_action(app,kwrok::SET_APPEARANCE,now),"settings page");
    for zh in [true,false] {
        app.zh_locale=zh;
        app.dark_mode=zh;
        for width in [320,400,635,636,720,768,900,1000,1280,1600] {
            app.viewport_w=width;
            mount(app);
            let back=target(app,"Back to App");
            let search=target(app,"Search Settings");
            let col=kwrok::element_rect(tree,kwrok::SETTINGS_COLUMN);
            let panel=kwrok::element_rect(tree,kwrok::SETTINGS_FRAME);
            let sw=target(app,"Dark Theme");
            check(sw.role==kgpui::Role.Switch && sw.checked==(if zh { 1 } else { 0 }) && sw.bounds.w>=244,"switch state/width");
            check(col.w<=680.1 && col.w>=256 && search.bounds.h==32 && panel.w<=1200.1,"settings scale");
            if width<636 {
                check(back.bounds.x>=80 && node("Settings: Chat").id==0,"compact title bar");
                click(app,"Settings categories");
                check(target(app,"Settings: Appearance").aria.selected==1,"compact selected section");
                for page in kwrok::settings_pages { let _=target(app,page.ax); }
                click(app,"Settings: Appearance");
            } else {
                let nav=target(app,"Settings: Appearance");
                check(nav.aria.selected==1 && nav.bounds.h==30 && nav.bounds.w>=160,"sidebar selection and density");
                for page in kwrok::settings_pages { let _=target(app,page.ax); }
            }
            if width==1280 { check(panel.w==960 && panel.h==752,"desktop panel dimensions"); }
        }
    }
    kwrok::out_line("PASS settings frames: 20 bilingual layouts, 320–1600px, 636px breakpoint, 960×752 panel, 680px content cap");
}

fn settings_search(app:kwrok::AppState&) {
    app.viewport_w=320;
    app.viewport_h=440;
    mount(app);
    click(app,"Back to App");
    key(app,"K",true);
    check(app.picker==kwrok::Picker.All,"workbench ⌘K");
    search(app,"settings chat",kwrok::SET_CHAT);
    key(app,"Return");
    check(app.top_view==kwrok::TopView.Settings && app.settings_section==kwrok::SettingsSection.Chat &&
        !app.palette_open && !app.pty_focused && app.active_editor_id==kwrok::ED_NONE,"global chat link");
    click(app,"Search Settings");
    check(app.picker==kwrok::Picker.Settings,"scoped search");
    search(app,"no-such-setting-000",-1);
    check(!kwrok::ui_action(app,kwrok::ACT_PICK_ROW,now),"empty results executed");
    search(app,"聊天  speech-rate",kwrok::SET_CHAT+3);
    let speed=app.chat.speed;
    choose_first(app);
    check(app.chat.speed==speed && node("Speech rate 1.5×").id>0,"search changed speed instead of revealing");
    click(app,"Speech rate 1.5×");
    check(app.chat.speed==3 && node("Speech rate 1.5×").checked==1,"radio selection");
    key(app,"K",true);
    search(app,"回车",kwrok::SET_CHAT+1);
    key(app,"Return");
    check(!app.submit_with_mod,"search triggered a toggle");
    click(app,"Use Command Enter to submit",0.12);
    check(app.submit_with_mod,"switch label not clickable");
    key(app,"K",true);
    search(app,"keyboard shortcuts toggle model menu",kwrok::SET_KEYS+kwrok::settings_keys.len);
    choose_first(app);
    check(app.page_scroll.offset(tree).y< -200 && node("Toggle Model Menu").id>0,"last shortcut not revealed");
    let _=app.page_scroll.set_offset(tree,kgpui::Point {0,0});
    mount(app);
    check(app.page_scroll.offset(tree).y==0,"search continually forced scroll");
    key(app,"K",true);
    search(app,"file after a pause",kwrok::SET_EDITOR+1);
    search(app,"after a pause",kwrok::SET_EDITOR+1);
    key(app,"Return");
    check(app.auto_save && app.page_scroll.offset(tree).y==0,"settings page reset");
    click(app,"Autosave",0.94);
    check(!app.auto_save,"autosave toggle");
    click(app,"Search Settings");
    search(app,"DIFF   word_wrap",kwrok::SET_SOURCE+1);
    choose_first(app);
    check(!app.review.wrap,"read-only search");
    click(app,"Diff word wrap");
    check(app.review.wrap,"diff action");
    key(app,"K",true);
    search(app,"appearance",kwrok::SET_APPEARANCE);
    kwrok::editor_set(kwrok::ED_SEARCH,"聊天");
    check(!kwrok::ui_action(app,kwrok::ACT_PICK_ROW,now) && app.palette_open,"stale result opened");
    search(app,"中文界面",kwrok::SET_APPEARANCE+2);
    choose_first(app);
    click(app,"Chinese UI");
    check(app.zh_locale,"language switch");
    key(app,"K",true);
    search(app,"reduce-motion",kwrok::SET_APPEARANCE+3);
    search(app,"快捷键",kwrok::SET_KEYS);
    search(app,"⌘K",kwrok::SET_KEYS+2);
    key(app,"Escape");
    check(!app.palette_open && app.active_editor_id==kwrok::ED_NONE,"restore after Escape");
    var saved=kwrok::AppState {..};
    check(kwrok::load_default_state(saved) && saved.zh_locale && saved.chat.speed==3 && saved.submit_with_mod &&
        !saved.auto_save && saved.review.wrap,"preferences did not survive reload");
    kwrok::out_line("PASS global/scoped ⌘K, Enter and pointer results, aliases, one-shot reveal, stale/empty guards and persisted switches");
}

fn models_and_projects(app:kwrok::AppState&,repo:const u8[:]) {
    app.viewport_w=1280;
    app.viewport_h=940;
    app.zh_locale=false;
    for b in 0..8 {
        app.runtimes.push(kwrok::DetectedRuntime {backend_id:b,name:app.put_txt(kwrok::backend_name(b)),..});
    }
    mount(app);
    click(app,"Settings: AI Providers");
    click(app,"Search Settings");
    search(app,"api key",kwrok::SET_MODELS+1);
    choose_first(app);
    click(app,"API Key");
    kwrok::editor_set(kwrok::ED_API_KEY,"never-index-this-fixture");
    mount(app);
    check(!node("Rescan Providers").enabled && !node("Select Provider: OpenAI").enabled,"unsaved form may be discarded");
    key(app,"K",true);
    search(app,"never-index-this-fixture",-1);
    search(app,"openai",kwrok::SET_MODELS+11);
    choose_first(app);
    check(app.provider_cfg.active_backend==0 && kwrok::ed_api_key.text=="never-index-this-fixture","search selected a provider or erased edits");
    click(app,"Select Provider: Anthropic");
    check(kwrok::ed_api_key.text=="never-index-this-fixture","active provider click erased draft");
    click(app,"Settings: Terminal");
    check(app.active_editor_id==kwrok::ED_NONE && target(app,"New terminal").id>0,"hidden editor retained focus");
    click(app,"Settings: AI Providers");
    check(kwrok::ed_api_key.text=="never-index-this-fixture","provider form lost on tab switch");
    key(app,"K",true);
    search(app,"model id",kwrok::SET_MODELS+2);
    key(app,"Return");
    click(app,"Discard changes");
    check(kwrok::ed_api_key.text.len==0 && !node("Test Live Stream").enabled,"test enabled without configuration");
    click(app,"Settings: Mobile");
    let _=target(app,"Open Mobile Companion");
    let original=app.active_worktree_id;
    click(app,"Settings Project: Other");
    check(app.active_worktree_id==original && node(str("Open worktree: ",repo)).id==0,"project row opened global board");
    key(app,"K",true);
    search(app,"Fixture",kwrok::SET_PROJECT+app.projects[0].id);
    choose_first(app);
    click(app,str("Open worktree: ",repo));
    check(app.top_view==kwrok::TopView.Workspace && app.active_worktree_id==original,"project worktree click");
    check(app.streams.len==0 && app.terminals.len==0,"settings launched a process");
    kwrok::out_line("PASS provider form isolation, hidden editor focus, named project routing and inactive controls");
}

fn tasks(app:kwrok::AppState&,repo:const u8[:]) {
    app.viewport_w=320;
    app.viewport_h=530;
    check(kwrok::handle_action(app,kwrok::ACT_NAV_TASKS,now),"open task view");
    mount(app);
    check(node("Partially staged").id>0 && node("Untracked").id>0,"git status labels");
    let item=target(app,"Task diff: notes.txt");
    check(write_file(str(repo,"/aaa.txt"),"local change\n"),"extra file");
    click(app,"Refresh Changes");
    let until=clock_ns()+5000000000;
    while app.monitor.process>=0 && clock_ns()<until {
        let _=proc_poll(app.monitor.process,10);
        let _=kwrok::poll_git_refresh(app,now);
    }
    mount(app);
    check(app.monitor.process<0 && app.diff_files.len==3 && node("Task diff: notes.txt").id==item.id,"real local status refresh / stable identity");
    click(app,"Task diff: notes.txt");
    check(app.top_view==kwrok::TopView.Workspace && app.diff_lines.len>0 &&
        app.txt(app.diff_files[app.active_diff_file].path)=="notes.txt","wrong diff after refresh");
    check(kwrok::handle_action(app,kwrok::ACT_NAV_TASKS,now),"reopen task page");
    let wi=app.active_worktree_id;
    app.diff_files[0].worktree_id= -1;
    mount(app);
    check(node("Worktree changed").id>0 && node("Task diff: notes.txt").id==0,"mixed worktrees exposed");
    app.diff_files[0].worktree_id=wi;
    app.projects[0].is_git=false;
    mount(app);
    check(node("Not a Git repository").id>0 && node("Refresh Changes").id==0,"non-Git reported clean");
    app.projects[0].is_git=true;
    click(app,"Worktrees");
    let _=target(app,"Task worktree: Fixture");
    app.sessions.push(kwrok::SessionInfo {id:88888,worktree_id:99999,title:app.put_txt("orphan"),..});
    click(app,"Chats");
    check(kwrok::task_page_scope(app).chats==app.sessions.len-1 && node("Task chat: orphan").id==0,"orphan session count");
    let _=app.sessions.pop();
    let _=target(app,"New Chat");
    click(app,"Runs");
    check(node("No Tasks Yet").id>0 && kwrok::task_page_scope(app).runs==0,"ordinary chats are not parallel runs");
    let before=app.sessions.len;
    click(app,"New Parallel Task");
    check(app.sessions.len==before+1 && app.top_view==kwrok::TopView.Workspace &&
        app.sessions[before].multitask && app.streams.len==0 && app.checkouts.len==0 &&
        kwrok::kar_last_turn(str(app.txt(app.kar_store_dir),"/",app.txt(app.sessions[before].kar_chat_id)))==0,
        "task button did not prepare an empty Kar draft");
    kwrok::out_line("PASS real staged/unstaged/untracked Git changes, refresh, diff, detached chat filtering and Kar task draft");
}

fn run_rows(app:kwrok::AppState&,repo:const u8[:]) {
    let worktree=app.active_worktree_id;
    let parent=app.composer_session;
    let group=kwrok::alloc_id(app);
    let checkout=kwrok::alloc_id(app);
    // The queued fixture is never polled, so no checkout or provider can start.
    app.checkouts.push(kwrok::Checkout {id:checkout,group:group,parent:parent,source:worktree,
        project:app.active_project_id,branch:app.put_txt("local/queued"),prompt:app.put_txt("queued"),..});
    check(kwrok::handle_action(app,kwrok::ACT_NAV_TASKS,now),"return to tasks");
    mount(app);
    click(app,"Runs");
    click(app,"Cancel checkout: queued");
    check(app.checkouts[0].phase==kwrok::CheckoutPhase.Cancelled && node("Cancel checkout: queued").id==0,
        "queued checkout still cancellable");
    click(app,"Open task parent: queued");
    check(app.composer_session==parent && app.top_view==kwrok::TopView.Workspace,"checkout parent route");

    // Reserve an actual Kar first turn and use an in-memory job with no
    // process attached. Stop goes through the normal completion path.
    check(kwrok::new_chat(app,now),"create local task chat");
    let i=kwrok::find_session_idx(app,app.composer_session);
    check(i>=0 && app.sessions[i].id!=parent,"child chat");
    app.sessions[i].task_group=group;
    app.sessions[i].title=app.put_txt("local child");
    let child=app.sessions[i];
    let store=app.txt(app.kar_store_dir);
    let cid=app.txt(child.kar_chat_id);
    let turn=kwrok::kar_reserve_turn(store,cid,"local child","fixture","",repo,"fixture","");
    check(turn==1,"local pending turn");
    app.streams.push(kwrok::LiveAiStream {session_id:child.id,kar_turn:turn,chat_id:child.kar_chat_id,..});
    check(kwrok::handle_action(app,kwrok::ACT_NAV_TASKS,now),"open task statuses");
    mount(app);
    click(app,"Runs");
    check(kwrok::task_page_scope(app).runs==2 && node("Running").id>0,"live child not shown");
    click(app,"Stop task: local child");
    check(app.streams.len==0 && app.sessions[i].task_finished && app.sessions[i].task_status==kwrok::AgentStatus.Idle &&
        node("Stopped").id>0,"task cancellation result");
    app.streams.push(kwrok::LiveAiStream {session_id:child.id,kar_turn:2,..});
    mount(app);
    check(node("Stopped").id>0 && node("Stop task: local child").id==0,"follow-up mistaken for first turn");
    let _=app.streams.pop();
    click(app,"Open task: local child");
    check(app.top_view==kwrok::TopView.Workspace && app.composer_session==child.id,"child route");
    kwrok::out_line("PASS checkout cancellation, task stop, first-turn result isolation and parent/child routing");
}

fn main() {
    let base="target/settings-navigation";
    check(make_dir("target") && make_dir(base),"test target");
    let home=str(base,"/home-",getpid(),"-",time_ns());
    var root:u8[>..]=[];
    check(!is_dir(home) && make_dir(home) && realpath(home,root) && setenv("HOME",root) &&
        setenv("GIT_CONFIG_NOSYSTEM","1") && setenv("GIT_CONFIG_GLOBAL","/dev/null") &&
        setenv("GIT_TEMPLATE_DIR",""),"isolate HOME");
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    defer { let _=kwrok::run_cmd_sync(["/bin/rm","-rf",root],".",out,err); }
    let repo=str(root,"/Fixture");
    let other=str(root,"/Other");
    let file=str(repo,"/notes.txt");
    // Empty template avoids hook copies; local identity keeps add/status offline.
    check(make_dir(repo) && make_dir(other) &&
        kwrok::run_cmd_sync(["/usr/bin/git","init","-q","-b","main","--template="],repo,out,err)==0 &&
        kwrok::run_cmd_sync(["/usr/bin/git","config","user.name","Settings Fixture"],repo,out,err)==0 &&
        kwrok::run_cmd_sync(["/usr/bin/git","config","user.email","settings-fixture@example.invalid"],repo,out,err)==0 &&
        write_file(file,"first\n") && kwrok::run_cmd_sync(["/usr/bin/git","add","--","notes.txt"],repo,out,err)==0 &&
        write_file(file,"first\nsecond\n") && write_file(str(repo,"/new.txt"),"untracked\n"),
        str("local Git fixture: ",err));
    kwrok::init_editors();
    kwrok::live_font_scale=2;
    kwrok::live_dpr=2;
    kwrok::load_system_fonts(kwrok::live_book);
    var app=kwrok::AppState {..};
    defer kwrok::cancel_git_monitor(app);
    app.kar_store_dir=app.put_txt(str(root,"/kar"));
    app.reduced_motion=true;
    app.sidebar_open=false;
    app.right_sidebar_open=false;
    check(kwrok::add_or_activate_project(app,repo,now,false,false)>0 && app.sessions.len>0 && app.worktrees.len==1,"load real project");
    app.projects.push(kwrok::ProjectInfo {id:7771,name:app.put_txt("Other"),path:app.put_txt(other),..});
    app.worktrees.push(kwrok::WorktreeInfo {id:7772,project_id:7771,name:app.put_txt("Other"),path:app.put_txt(other),..});
    layout_sweep(app);
    settings_search(app);
    models_and_projects(app,repo);
    tasks(app,repo);
    run_rows(app,repo);
    kwrok::out_line(str("PASS ",clicks," real KGPUI pointer press/release actions, no live network or desktop control"));
}
