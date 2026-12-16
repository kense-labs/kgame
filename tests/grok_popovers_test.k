import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import math;
import kwrok from "..";

fn check(ok: bool, msg: const u8[:]) {
    if !ok { abort(msg); }
}

fn sample_loader(app:kwrok::AppState&,book:kwrok::FontBook&,node:kgpui::Node,dots:kgpui::Scene&,now:i64) -> i64 {
    let _=kwrok::step_motion(app.motion,kwrok::build_motion_targets(app,now),now);
    dots.reset();
    check(kwrok::paint_custom_node(app,book,kwrok::dark_theme(),dots,node) && dots.commands.len==9,"spinner should contain nine dots");
    var mask=0;
    for i in dots.commands.len {
        let dot=dots.commands[i];
        match dot.paint { Ellipse=>{}, _=>abort("loader contains a non-circular mark"), }
        if dot.opacity>0.5 { mask|=1<<(8-i); }
    }
    mask
}

fn check_loader(app:kwrok::AppState&,tree:kgpui::Tree&,book:kwrok::FontBook&) {
    var loader=0;
    for slot in kwrok::paint_slots {
        if slot.kind==kwrok::PAINT_SPINNER { loader=slot.node_id; break; }
    }
    let idx=tree.ids.get(loader);
    guard idx else { abort("missing working indicator"); }
    let node=tree.nodes[idx];
    let row=kwrok::element_rect(tree,kwrok::SIDEBAR_SESSION_NODE+20);
    check(kgpui::inside(row,node.bounds.x,node.bounds.y),"spinner not attached to working chat");
    // Keep the same laid-out row through an entire quiet provider wait.
    let saved=app.motion;
    var dots=kgpui::Scene {..};
    let masks=[480,456,201,75,15,39,294,420,480];
    for j in masks.len {
        check(sample_loader(app,book,node,dots,j*180)==masks[j],"spinner did not sweep clockwise");
    }
    let _=sample_loader(app,book,node,dots,1540);
    let rising=dots.commands[5].opacity;
    let _=sample_loader(app,book,node,dots,1600);
    check(dots.commands[5].opacity>rising+0.2,"spinner froze during the second half of a step");

    app.reduced_motion=true;
    check(sample_loader(app,book,node,dots,2800)==480,"reduced motion moved dots");
    let bright=dots.commands[0];
    check(sample_loader(app,book,node,dots,3500)==480 && dots.commands[0].rect==bright.rect &&
        dots.commands[0].opacity<bright.opacity-0.25,"running chat lost stationary brightness feedback");
    app.window_focused=false;
    for reduced in [true,false] {
        app.reduced_motion=reduced;
        check(sample_loader(app,book,node,dots,4200)==480 && sample_loader(app,book,node,dots,4900)==480 &&
            dots.commands[0].opacity==bright.opacity,"background spinner should rest");
    }
    app.window_focused=true;
    app.motion=saved;
}

fn mount(app: kwrok::AppState&, tree: kgpui::Tree&, els: kgpui::Elements&, state: kgpui::State&, scene: kgpui::Scene&, book: kwrok::FontBook&) {
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    let vp = kgpui::Rect { 0, 0, app.viewport_w, app.viewport_h };
    check(els.render_elements(tree, state, vp) { u =>
        kwrok::build_root_ui(u, app);
        let _ = u.measure_fonts(book.ui_faces,14,2);
    }, "render_elements failed");
    let _ = kwrok::sync_grok_pop_anchor(app, tree);
    kwrok::workspace_reveal(tree);
    // Re-render with synced anchor and paint custom GPU nodes (including 3x3 DotGridLoader!)
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    check(els.render_elements(tree, state, vp) { u =>
        kwrok::build_root_ui(u, app);
        let _ = u.measure_fonts(book.ui_faces,14,2);
    }, "render_elements pass 2 failed");
    let th = kwrok::active_theme(app.dark_mode);
    check(els.paint_elements_with(tree, state, scene, 2.0) { canvas, idx, node =>
        kwrok::paint_custom_node(app, book, th, canvas, node)
    },"paint elements");
}

fn click(app:kwrok::AppState&,tree:kgpui::Tree&,els:kgpui::Elements&,state:kgpui::State&,id:i64,now:i64) {
    let r=kwrok::element_rect(tree,id);
    let pt=kgpui::Point {r.x+r.w/2,r.y+r.h/2};
    check(r.w>0 && r.h>0 && tree.hit_target(pt)==id,str("unreachable target ",id," at ",r.x,",",r.y));
    let _=kgpui::dispatch(state,tree.targets,kgpui::Input {x:pt.x,y:pt.y,down:true,..});
    let hit=kgpui::dispatch(state,tree.targets,kgpui::Input {x:pt.x,y:pt.y,up:true,..});
    let action=els.element_action(tree,hit);
    check(hit==id && action>0 && kwrok::ui_action(app,action,now),str("press failed ",id," action ",action));
}
fn check_rows(tree:kgpui::Tree&,els:kgpui::Elements&) {
    let panel=kwrok::element_rect(tree,kwrok::GROK_POP_NODE);
    for act in kwrok::workspace_rows {
        let id=kwrok::WORKSPACE_ROW+act;
        let r=kwrok::element_rect(tree,id);
        let valid_height=if act==kwrok::ACT_SB_CLEAR { r.h==20 } else { r.h>=28 };
        check(r.w>0 && valid_height && r.x>=panel.x && r.y>=panel.y && r.x+r.w<=panel.x+panel.w &&
            r.y+r.h<=panel.y+panel.h,str("clipped or missing popover row ",act," y ",r.y," h ",r.h," end ",panel.y+panel.h));
        check(els.element_action(tree,tree.hit_target(kgpui::Point {r.x+r.w/2,r.y+r.h/2}))==act,str("wrong handler ",act));
    }
}

fn fixture_git(repo:const u8[:],argv:const u8[:][:]) {
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    check(kwrok::run_cmd_sync(argv,repo,out,err)==0,str("branch fixture: ",err));
}

fn pick_branch(app:kwrok::AppState&,name:const u8[:],now:i64) {
    check(kwrok::handle_action(app,kwrok::ACT_GROK_BRANCH,now),"open branch menu");
    kwrok::editor_set(kwrok::ED_SEARCH,name);
    let _=kwrok::grok_pop_tick(app,now+10);
    check(kwrok::workspace_rows.len==1 && kwrok::ui_action(app,kwrok::workspace_rows[0],now+20),
        str("select branch ",name));
}

fn check_footer_control(tree:kgpui::Tree&,els:kgpui::Elements&,state:kgpui::State&,id:i64,label:const u8[:],detail:const u8[:]) {
    var ax=kgpui::Semantics {..};
    check(els.describe_elements(tree,state,ax),"follow-up semantics");
    for n in ax.nodes {
        if n.id!=id { continue; }
        check(ax.bytes[n.name..n.value]==label && ax.bytes[n.end..n.help_end]==detail,"wrong follow-up picker label");
        return;
    }
    abort("missing follow-up picker");
}

fn check_branch_picker(book:kwrok::FontBook&) {
    var home:u8[>..]=[];
    check(env("HOME",home) && home.len>0,"missing test HOME");
    let root=str(home,"/branch-picker-",time_ns());
    let repo=str(root,"/Demo");
    let store=str(root,"/kar");
    check(make_dir(root) && make_dir(repo) && make_dir(store),"branch fixture directories");
    fixture_git(repo,["/usr/bin/git","init","-q","-b","main"]);
    fixture_git(repo,["/usr/bin/git","config","core.hooksPath","/dev/null"]);
    check(write_file(str(repo,"/notes.txt"),"committed"),"branch fixture seed");
    fixture_git(repo,["/usr/bin/git","add","notes.txt"]);
    fixture_git(repo,["/usr/bin/git","-c","user.name=Fixture","-c","user.email=fixture@example.invalid",
        "-c","commit.gpgSign=false","commit","-qm","base"]);
    check(write_file(str(repo,"/notes.txt"),"pending edit"),"branch fixture dirty source");
    for i in 0..11 { fixture_git(repo,["/usr/bin/git","branch",str("feature/",i)]); }
    fixture_git(repo,["/usr/bin/git","branch","review/source"]);

    var app=kwrok::AppState {..};
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    var state=kgpui::State {..};
    var scene=kgpui::Scene {..};
    app.viewport_w=600;
    app.viewport_h=900;
    app.apps_panel_open=false;
    app.sidebar_open=false;
    app.reduced_motion=true;
    kwrok::init_motion(app.motion,false,233.0,false,296.0);
    app.kar_store_dir=app.put_txt(store);
    app.active_project_id=1;
    app.active_worktree_id=2;
    let name=app.put_txt("A very long project name that must never hide the branch and environment controls");
    app.projects.push(kwrok::ProjectInfo {id:1,name:name,path:app.put_txt(repo),is_git:true,..});
    app.worktrees.push(kwrok::WorktreeInfo {id:2,project_id:1,name:name,branch:app.put_txt("main"),path:app.put_txt(repo),is_primary:true,..});
    app.sessions.push(kwrok::SessionInfo {id:3,worktree_id:2,provider:kwrok::ProviderKind.CodexCli,
        model:app.put_txt("offline-test"),permission:kwrok::PermissionMode.AskBeforeEdits,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Parent",kwrok::ProviderKind.CodexCli,3,-1);
    app.active_editor_id=kwrok::ED_COMPOSER;
    kwrok::editor_set(kwrok::ED_COMPOSER,"keep this draft");
    mount(app,tree,els,state,scene,book);
    let project=kwrok::element_rect(tree,kwrok::COMPOSER_PROJECT_BTN);
    let branch=kwrok::element_rect(tree,kwrok::COMPOSER_BRANCH_BTN);
    let device=kwrok::element_rect(tree,kwrok::COMPOSER_ENV_BTN);
    check(project.w>0 && branch.w>0 && device.w>0 && branch.x>=project.x+project.w &&
        device.x>=branch.x+branch.w && device.x+device.w<=app.viewport_w,"long project hid branch or Mac");
    click(app,tree,els,state,kwrok::COMPOSER_BRANCH_BTN,3000);
    let _=kwrok::grok_pop_tick(app,3130);
    mount(app,tree,els,state,scene,book);
    let popup=kwrok::element_rect(tree,kwrok::GROK_POP_NODE);
    check(popup.w==260 && popup.h<=400 && kwrok::branch_picker.more && kwrok::workspace_rows.len==11 &&
        kwrok::picker_branch_name(kwrok::workspace_rows[0]-kwrok::branch_picker.base)=="main","branch menu dimensions/order");
    let current=kwrok::workspace_rows[0];
    let first_row=kwrok::element_rect(tree,kwrok::WORKSPACE_ROW+current);
    check(abs(first_row.w-241)<0.001 && abs(first_row.x-popup.x-6)<0.001 &&
        abs(first_row.h-32)<0.001 && abs(first_row.y-popup.y-51)<0.001,
        str("unexpected branch row inset ",first_row.x-popup.x,",",first_row.y-popup.y,
            " size ",first_row.w,"x",first_row.h," in ",popup.w,"x",popup.h));
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_GROK_MORE_BRANCHES,3140);
    check(!kwrok::branch_picker.more && kwrok::workspace_rows.len==13 && kwrok::grok_pop.cursor==10,"branch pagination");
    kwrok::editor_set(kwrok::ED_SEARCH,"review/source");
    check(!kwrok::ui_action(app,current,3150),"accepted stale branch selection");
    let _=kwrok::grok_pop_tick(app,3160);
    mount(app,tree,els,state,scene,book);
    check(kwrok::workspace_rows.len==1 && !kwrok::ui_action(app,current,3170),"branch filter allowed hidden selection");
    let review=kwrok::workspace_rows[0];
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+review,3180);
    check(app.worktrees.len==2 && app.active_worktree_id==app.worktrees[1].id && app.txt(app.worktrees[1].branch)=="review/source" &&
        app.sessions[1].permission==kwrok::PermissionMode.AskBeforeEdits && kwrok::ed_composer.text.len==0,"isolated branch session");
    var data:u8[>..]=[];
    check(read_file(str(kwrok::active_worktree_dir(app),"/notes.txt"),data) && data=="committed","dirty content reached branch");
    data.clear();
    check(read_file(str(repo,"/notes.txt"),data) && data=="pending edit","source edit lost");
    data.clear();
    check(kwrok::git_branch_for_dir(repo,data) && data=="main","changed source checkout");
    check(kwrok::handle_action(app,kwrok::ACT_GROK_BRANCH,3190) && !kwrok::ui_action(app,review,3191),"reused stale branch action");
    kwrok::editor_set(kwrok::ED_SEARCH,"main");
    let _=kwrok::grok_pop_tick(app,3200);
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,..};
    check(kwrok::workspace_menu_events(app,tree,[enter],3210) && app.active_worktree_id==2 &&
        app.worktrees.len==2 && kwrok::ed_composer.text=="keep this draft","switch back lost the draft or duplicated a checkout");
    app.messages.push(kwrok::ChatMsg {id:31,session_id:3,kind:kwrok::MsgKind.UserPrompt,body:app.put_txt("Earlier turn"),..});
    mount(app,tree,els,state,scene,book);
    check_footer_control(tree,els,state,kwrok::COMPOSER_BRANCH_BTN,"Choose branch","main");
    click(app,tree,els,state,kwrok::COMPOSER_BRANCH_BTN,3220);
    let _=kwrok::grok_pop_tick(app,3225);
    mount(app,tree,els,state,scene,book);
    check(kwrok::grok_pop.kind==kwrok::GROK_POP_BRANCH &&
        kwrok::grok_pop.anchor==kwrok::element_rect(tree,kwrok::COMPOSER_BRANCH_BTN) &&
        kwrok::picker_branch_name(kwrok::workspace_rows[0]-kwrok::branch_picker.base)=="main","follow-up opened the wrong picker");
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::workspace_rows[0],3230);
    check(!kwrok::grok_pop_open() && app.active_worktree_id==2 && app.composer_session==3 &&
        kwrok::ed_composer.text=="keep this draft","reselecting current branch reset the follow-up draft");

    app.projects[0].is_git=false;
    mount(app,tree,els,state,scene,book);
    check(kwrok::element_rect(tree,kwrok::COMPOSER_BRANCH_BTN).w==0,"plain folder exposed branch actions");
    check_footer_control(tree,els,state,kwrok::COMPOSER_PROJECT_BTN,"Choose workspace",app.txt(name));
    click(app,tree,els,state,kwrok::COMPOSER_PROJECT_BTN,3235);
    check(kwrok::grok_pop.kind==kwrok::GROK_POP_PROJECT && kwrok::ed_composer.text=="keep this draft",
        "plain folder did not open the workspace picker");
    kwrok::grok_pop_hide(app,3236);
    app.projects[0].is_git=true;
    check(kwrok::handle_action(app,kwrok::ACT_GROK_BRANCH,3240),"open branch before deletion");
    kwrok::editor_set(kwrok::ED_SEARCH,"feature/9");
    let _=kwrok::grok_pop_tick(app,3250);
    fixture_git(repo,["/usr/bin/git","branch","-d","feature/9"]);
    check(kwrok::workspace_rows.len==1 && kwrok::ui_action(app,kwrok::workspace_rows[0],3260) &&
        app.active_worktree_id==2 && app.worktrees.len==2 && kwrok::ed_composer.text=="keep this draft",
        "deleted branch was recreated or lost draft");
    let old_path=str(app.txt(app.worktrees[1].path));
    let old_session=app.sessions[1].id;
    fixture_git(repo,["/usr/bin/git","worktree","remove",old_path]);
    pick_branch(app,"review/source",3270);
    check(app.active_worktree_id==2 && app.worktrees.len==2 && app.sessions.len==2 &&
        app.sessions[1].id==old_session && app.sessions[1].worktree_id==app.worktrees[1].id &&
        stat_kind(old_path,false)==0 && kwrok::ed_composer.text=="keep this draft",
        "a removed checkout was recreated under an existing session");

    check(make_dir(str(repo,"/.kwrok")) && write_file(str(repo,"/setup-marker"),"approved") &&
        write_file(str(repo,"/.kwrok/worktree.json"),"{\"copy_ignored\":[\"setup-marker\"]}"),"setup configuration");
    pick_branch(app,"feature/8",3300);
    check(app.create_modal_open && app.create_from_tab==kwrok::CreateFromTab.Branch && kwrok::ed_create_name.text=="feature/8" &&
        app.create_backend_id==kwrok::provider_to_backend(kwrok::ProviderKind.CodexCli) &&
        app.active_worktree_id==2 && app.worktrees.len==2 && kwrok::ed_composer.text=="keep this draft",
        "configured setup skipped confirmation or lost draft");
    fixture_git(repo,["/usr/bin/git","branch","-d","feature/8"]);
    var err:u8[>..]=[];
    check(kwrok::handle_action(app,kwrok::ACT_CREATE_SUBMIT,3330) && app.create_modal_open &&
        app.active_worktree_id==2 && app.worktrees.len==2 && kwrok::ed_composer.text=="keep this draft" &&
        kwrok::run_cmd_sync(["/usr/bin/git","for-each-ref","refs/heads/feature/8"],repo,data,err)==0 && data.len==0,
        "confirmation recreated a branch that vanished while the form was open");
    check(kwrok::handle_action(app,kwrok::ACT_CLOSE_MODALS,3340) &&
        kwrok::handle_action(app,kwrok::ACT_OPEN_CREATE_MODAL,3350) && app.create_selection.session_id<0 &&
        app.create_backend_id==app.provider_cfg.active_backend && kwrok::handle_action(app,kwrok::ACT_CLOSE_MODALS,3360),
        "cancelled selection leaked into a manual worktree");

    pick_branch(app,"feature/7",3370);
    check(kwrok::handle_action(app,kwrok::ACT_CREATE_SUBMIT,3400) && !app.create_modal_open &&
        app.worktrees.len==3 && app.sessions.len==3 && app.sessions[2].permission==kwrok::PermissionMode.AskBeforeEdits &&
        app.sessions[2].provider==kwrok::ProviderKind.CodexCli,"confirmation changed the chat backend or permissions");
    data.clear();
    check(read_file(str(kwrok::active_worktree_dir(app),"/setup-marker"),data) && data=="approved",
        "confirmation skipped the reviewed setup");
    data.clear();
    check(read_file(str(store,"/",app.txt(app.sessions[2].kar_chat_id),"/preferences.json"),data) &&
        kwrok::str_contains_ci(data,"\"permission\":\"ask\""),"picker permission was not persisted");
    pick_branch(app,"feature/6",3410);
    kwrok::editor_set(kwrok::ED_CREATE_NAME,"review/renamed");
    check(kwrok::handle_action(app,kwrok::ACT_CREATE_SUBMIT,3440) && !app.create_modal_open &&
        app.worktrees.len==4 && app.txt(app.worktrees[3].branch)=="review/renamed" &&
        app.sessions[3].permission==kwrok::PermissionMode.AskBeforeEdits && app.create_selection.session_id<0,
        "renamed selection could not create a new branch or widened chat permissions");
}

fn check_blank_selection(book:kwrok::FontBook&) {
    var home:u8[>..]=[];
    check(env("HOME",home) && home.len>0,"sidebar test home");
    let store=str(home,"/sidebar-",time_ns());
    check(make_dir(store),"sidebar store");
    var app=kwrok::AppState {..};
    app.viewport_w=1280;
    app.viewport_h=850;
    app.apps_panel_open=false;
    app.zh_locale=true;
    app.sidebar_open=true;
    kwrok::init_motion(app.motion,true,248,false,296);
    app.active_worktree_id=10;
    app.kar_store_dir=app.put_txt(store);
    app.worktrees.push(kwrok::WorktreeInfo {id:10,name:app.put_txt("Starter"),path:app.put_txt(store),is_primary:true,..});
    let blank=kwrok::load_kar_chats_for_worktree(app,10,store);
    let empty_id=str(app.txt(app.sessions[0].kar_chat_id));
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Starter",app.sessions[0].provider,blank,-1);
    var rows:kwrok::SidebarEntry[>..<]=[];
    check(!kwrok::sidebar_entries(app,blank,rows) && rows.len==0,"fresh home leaked its automatic starter");
    check(kwrok::new_chat(app,4000) && app.sessions.len==2,"second chat");
    let other=app.sessions[1].id;
    let id=str(app.txt(app.sessions[1].kar_chat_id));
    check(kwrok::kar_reserve_turn(store,id,"你好","test","",store,"local","")==1 &&
        kwrok::kar_complete_turn(store,id,1,"test","",store,"local","","你好","Hello",""),"sidebar history fixture");
    app.sessions[1].kar_turns=1;
    app.sessions[1].title=app.put_txt("你好");
    app.messages.push(kwrok::ChatMsg {id:kwrok::alloc_id(app),session_id:other,kind:kwrok::MsgKind.UserPrompt,body:app.put_txt("你好"),..});
    kwrok::editor_set(kwrok::ED_COMPOSER,"next question");
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    var state=kgpui::State {..};
    var scene=kgpui::Scene {..};
    mount(app,tree,els,state,scene,book);
    let row=kwrok::SIDEBAR_SESSION_NODE+blank;
    let before=kwrok::element_rect(tree,row);
    for pass in 0..2 {
        click(app,tree,els,state,row,4010+pass*10);
        mount(app,tree,els,state,scene,book);
        var selected=false;
        for rec in els.records {
            if rec.element.id==row { selected=rec.element.aria.selected==1; }
        }
        check(selected && kwrok::element_rect(tree,row)==before && kwrok::str_contains_ci(els.bytes,"新聊天") &&
            app.composer_session==blank && kwrok::ed_composer.text.len==0 && app.sessions.len==2,
            "opening an empty conversation removed, moved or replaced its row");
    }
    click(app,tree,els,state,kwrok::SIDEBAR_SESSION_NODE+other,4030);
    check(app.composer_session==other && kwrok::ed_composer.text=="next question","draft lost after selecting the starter");
    mount(app,tree,els,state,scene,book);
    click(app,tree,els,state,row,4040);

    var cold=kwrok::AppState {..};
    check(kwrok::apply_state_json(cold,kwrok::serialize_state_json(app)),"restore sidebar layout");
    cold.active_worktree_id=10;
    cold.kar_store_dir=cold.put_txt(store);
    cold.worktrees.push(kwrok::WorktreeInfo {id:10,name:cold.put_txt("Starter"),path:cold.put_txt(store),is_primary:true,..});
    let fallback=kwrok::load_kar_chats_for_worktree(cold,10,store);
    check(kwrok::restore_layout_from_disk(cold,0,fallback),"restore selected empty tab");
    kwrok::restore_groups(cold,0);
    let idx=kwrok::find_session_idx(cold,cold.composer_session);
    check(idx>=0 && cold.txt(cold.sessions[idx].kar_chat_id)==empty_id &&
        kwrok::sidebar_entries(cold,cold.composer_session,rows) && rows.len==2,
        "empty selection or adjacent history vanished on restart");
}

fn check_sidebar_facets() {
    var app=kwrok::AppState {..};
    app.active_worktree_id=1;
    app.projects.push(kwrok::ProjectInfo {id:1,name:app.put_txt("Project"),..});
    app.worktrees.push(kwrok::WorktreeInfo {id:1,project_id:1,name:app.put_txt("Primary"),branch:app.put_txt("main"),is_primary:true,..});
    app.worktrees.push(kwrok::WorktreeInfo {id:2,project_id:1,name:app.put_txt("Review"),branch:app.put_txt("review/pr-42"),..});
    let chat=app.put_txt("run-chat");
    app.sessions.push(kwrok::SessionInfo {id:1,worktree_id:1,last_activity_s:100,..});
    app.sessions.push(kwrok::SessionInfo {id:2,worktree_id:2,kar_chat_id:chat,last_activity_s:400,status:kwrok::AgentStatus.Error,..});
    app.sessions.push(kwrok::SessionInfo {id:3,worktree_id:2,last_activity_s:200,task_group:77,..});
    app.flow_runs.push(kwrok::FlowRun {id:4,chat:chat,..});
    var rows:kwrok::SidebarEntry[>..<]=[];
    app.sidebar_chat_filter=5;
    app.streams.push(kwrok::LiveAiStream {session_id:1,..});
    let _=kwrok::sidebar_entries(app,1,rows);
    check(rows.len==1 && rows[0].index==0,"running chat vanished before its first output");
    app.streams.clear();
    let _=kwrok::sidebar_entries(app,1,rows);
    check(rows.len==0,"completed chat retained its working badge");
    app.sidebar_chat_filter=0;
    app.sidebar_group=1;
    let _=kwrok::sidebar_entries(app,-1,rows);
    check(rows.len==3 && rows[0].index==1 && kwrok::sidebar_section(app,rows[0],true)=="Project",
        "group by project should merge worktrees");
    app.sidebar_group=2;
    app.sidebar_oldest_first=true;
    let _=kwrok::sidebar_entries(app,-1,rows);
    check(rows.len==3 && rows[0].index==0 && rows[1].index==2 && rows[2].index==1 &&
        kwrok::sidebar_section(app,rows[1],true)=="Review","oldest first within worktree groups");
    app.sidebar_pull_filter=1;
    app.sidebar_environment=3;
    app.sidebar_source=1;
    app.sidebar_chat_filter=7;
    app.sidebar_show_time=false;
    var prefs=kwrok::AppState {..};
    check(kwrok::apply_state_json(prefs,kwrok::serialize_state_json(app)) && prefs.sidebar_group==2 && prefs.sidebar_oldest_first &&
        !prefs.sidebar_show_time && prefs.sidebar_chat_filter==7 && prefs.sidebar_pull_filter==1 &&
        prefs.sidebar_environment==3 && prefs.sidebar_source==1,"lost sidebar preferences");
    let _=kwrok::sidebar_entries(app,-1,rows);
    check(rows.len==1 && rows[0].index==1 && !kwrok::sidebar_local_pr("review/pr-12-notes") &&
        !kwrok::sidebar_local_pr("pr-42"),"filter real local PR branch and automation record");
    app.sidebar_chat_filter=0;
    app.sidebar_source=2;
    let _=kwrok::sidebar_entries(app,-1,rows);
    check(rows.len==1 && rows[0].index==2,"multitask provenance");
    app.sidebar_environment=2;
    let _=kwrok::sidebar_entries(app,-1,rows);
    check(rows.len==0,"filters must intersect");
    app.sidebar_environment=0;
    app.sidebar_pull_filter=0;
    app.sidebar_source=0;
    app.sidebar_group=kwrok::SB_GROUP_RECENT;
    app.sessions[1].pinned=true;
    let _=kwrok::sidebar_entries(app,-1,rows);
    check(rows.len==3 && rows[0].index==1 && rows[1].index==0,"pinned conversations remain first");
    app.sessions[1].pinned=false;
    app.sidebar_oldest_first=false;
    app.sidebar_group=kwrok::SB_GROUP_ENV;
    let _=kwrok::sidebar_entries(app,-1,rows);
    check(rows.len==3 && kwrok::sidebar_section(app,rows[0],true)=="主工作树" &&
        kwrok::sidebar_section(app,rows[1],true)=="关联工作树" && rows[1].group_id==rows[2].group_id,
        "environment groups must use the worktree type");
    app.sidebar_group=kwrok::SB_GROUP_SOURCE;
    let _=kwrok::sidebar_entries(app,-1,rows);
    check(rows.len==3 && kwrok::sidebar_section(app,rows[0],true)=="自动化" &&
        kwrok::sidebar_section(app,rows[1],true)=="多任务" && kwrok::sidebar_section(app,rows[2],true)=="其他聊天",
        "source groups must use a matching run or task");
    app.sidebar_details=63;
    app.zh_locale=true;
    let details=kwrok::sidebar_chat_details(app,app.sessions[1],app.worktrees[1]);
    check(details=="关联工作树 · PR #42 · Review · review/pr-42 · 这台 Mac · 自动化","missing or invented chat metadata");
    app.sidebar_details=0;
    check(kwrok::sidebar_chat_details(app,app.sessions[1],app.worktrees[1]).len==0,"hidden metadata leaked");
    app.sessions[0].kar_turns=1;
    app.sessions[2].draft=app.put_txt("unsent");
    app.sessions.push(kwrok::SessionInfo {id:4,worktree_id:1,last_activity_s:40,status:kwrok::AgentStatus.NeedsYou,..});
    app.sessions.push(kwrok::SessionInfo {id:5,worktree_id:1,last_activity_s:45,unread:true,..});
    app.sessions.push(kwrok::SessionInfo {id:6,worktree_id:1,last_activity_s:50,status:kwrok::AgentStatus.Working,..});
    app.sidebar_group=kwrok::SB_GROUP_STATUS;
    let _=kwrok::sidebar_entries(app,-1,rows);
    let priority=[3,1,4,5,2,0];
    let statuses=["需要关注","出错","未读","运行中","草稿","已完成"];
    check(rows.len==6,"status groups lost a chat");
    for i in priority.len {
        check(rows[i].index==priority[i] && kwrok::sidebar_section(app,rows[i],true)==statuses[i],"status group mismatch");
    }
    app.sidebar_group=kwrok::SB_GROUP_REPO;
    app.sidebar_sort_status=true;
    let _=kwrok::sidebar_entries(app,-1,rows);
    for i in priority.len { check(rows[i].index==priority[i],"status ordering did not override activity"); }
    app.sidebar_statuses=5;
    let _=kwrok::sidebar_entries(app,-1,rows);
    check(rows.len==2 && rows[0].index==3 && rows[1].index==4,"status selection must include both checked states");
    app.sidebar_group=kwrok::SB_GROUP_SOURCE;
    check(kwrok::apply_state_json(prefs,kwrok::serialize_state_json(app)) && prefs.sidebar_group==kwrok::SB_GROUP_SOURCE &&
        prefs.sidebar_sort_status && prefs.sidebar_statuses==5 && prefs.sidebar_details==0,"new sidebar preferences lost");
    var legacy=kwrok::AppState {..};
    check(kwrok::apply_state_json(legacy,"{\"sidebar_group\":3,\"sidebar_oldest_first\":true,\"sidebar_show_time\":false}") &&
        legacy.sidebar_group==kwrok::SB_GROUP_RECENT && legacy.sidebar_oldest_first && !legacy.sidebar_show_time &&
        !legacy.sidebar_sort_status && legacy.sidebar_details==3 && legacy.sidebar_statuses==63,"legacy grouping migration");
    check(kwrok::apply_state_json(legacy,"{\"sidebar_group\":99,\"sidebar_details\":-1,\"sidebar_statuses\":64}") &&
        legacy.sidebar_group==kwrok::SB_GROUP_RECENT && legacy.sidebar_details==3 && legacy.sidebar_statuses==63,
        "invalid sidebar preferences were not rejected");
}

fn main() {
    kwrok::init_editors();
    var app = kwrok::AppState { .. };
    var tree = kgpui::Tree { .. };
    var els = kgpui::Elements { .. };
    var state = kgpui::State { .. };
    var scene = kgpui::Scene { .. };
    var book = kwrok::FontBook { .. };
    kwrok::load_system_fonts(book);

    app.viewport_w = 1440;
    app.viewport_h = 900;
    app.dark_mode = true;
    app.zh_locale = true;
    app.apps_panel_open = false;
    app.sidebar_open = true;
    kwrok::init_motion(app.motion, true, 233.0, false, 296.0);

    app.projects.push(kwrok::ProjectInfo { id: 1, name: app.put_txt("Kwork"), path: app.put_txt("/tmp/kwork-test"), is_git: true, collapsed: false });
    app.worktrees.push(kwrok::WorktreeInfo { id: 10, project_id: 1, name: app.put_txt("Kwork"), branch: app.put_txt("main"), path: app.put_txt("/tmp/kwork-test"), is_primary: true, changed_files: 2, collapsed: false });
    app.worktrees.push(kwrok::WorktreeInfo { id: 11, project_id: 1, name: app.put_txt("feat-grok"), branch: app.put_txt("feat/grok-ui"), path: app.put_txt("/tmp/kwork-test-wt"), is_primary: false, changed_files: 0, collapsed: false });
    app.active_project_id = 1;
    app.active_worktree_id = 10;

    app.sessions.push(kwrok::SessionInfo { id: 20, worktree_id: 10, model: app.put_txt("gpt-5.2-codex"), title: app.put_txt("Chat #1"), status: kwrok::AgentStatus.Working, unread: true, .. });
    app.sessions.push(kwrok::SessionInfo { id: 21, worktree_id: 11, model: app.put_txt("gpt-5.2-codex"), title: app.put_txt("Chat #2"), status: kwrok::AgentStatus.Ready, unread: false, .. });
    let _ = kwrok::ensure_pane_tab(app, 0, kwrok::PaneKind.Chat, "Chat #1", kwrok::ProviderKind.OpenAI, 20, -1);
    app.active_editor_id=kwrok::ED_COMPOSER;
    kwrok::editor_set(kwrok::ED_COMPOSER,"untouched");
    mount(app,tree,els,state,scene,book);
    check_loader(app,tree,book);

    // 1. Account Menu opens with 100ms --ease-sharp motion & quick toggles work live
    click(app,tree,els,state,kwrok::SIDEBAR_TOOLS+3,100);
    check(kwrok::grok_pop.kind == kwrok::GROK_POP_ACCOUNT, "account kind active");
    check(kwrok::grok_pop_tick(app, 150) && kwrok::grok_pop.motion.value > 0.0 && kwrok::grok_pop.motion.value < 1.0, "100ms ease-sharp fade");
    let _ = kwrok::grok_pop_tick(app, 220);
    check(kwrok::grok_pop.motion.value == 1.0, "account menu settled");
    mount(app, tree, els, state, scene, book);
    let acc_r = kwrok::element_rect(tree, kwrok::GROK_POP_NODE);
    check(acc_r.w==kwrok::element_rect(tree,kwrok::SIDEBAR_ROOT).w-24 && acc_r.h==166 && acc_r.x==12 && acc_r.y>=8 && acc_r.y+acc_r.h==app.viewport_h-56,
        "account menu bounds");
    check_rows(tree,els);
    check(acc_r.y+acc_r.h+14==kwrok::grok_pop.anchor.y,"account menu detached");
    for width in [343,227,210,400,233] {
        app.motion.cur_sidebar_w=width;
        mount(app,tree,els,state,scene,book);
        let resize=kwrok::element_rect(tree,kwrok::ACCOUNT_MENU_NODE);
        check(resize.w==width-24 && resize.x==12 && resize.h==166,"account popover crossed sidebar boundary");
        check_rows(tree,els);
    }
    let root_actions=[kwrok::ACT_GROK_OPEN_SETTINGS,kwrok::ACT_GROK_PROVIDERS,kwrok::ACT_GROK_HELP,kwrok::ACT_GH_OPEN_LOGIN];
    let row_top=[6,51,83,128];
    check(kwrok::workspace_rows.len==root_actions.len,"unexpected main account entries");
    for i in root_actions.len {
        let row=kwrok::element_rect(tree,kwrok::WORKSPACE_ROW+root_actions[i]);
        check(kwrok::workspace_rows[i]==root_actions[i] && row.h==32 && row.y==acc_r.y+row_top[i],"account row position or key order");
    }
    check(kwrok::account_guide_path("/Applications/Kwork.app/Contents/MacOS/Kwrok",true)==
          "/Applications/Kwork.app/Contents/Resources/GITHUB_LOGIN.zh.md" &&
          kwrok::account_guide_path("/dev/Kwork/target/kwrok",false)=="/dev/Kwork/KWORK_DATA.md" &&
          kwrok::account_guide_path("/tmp/unrelated/kwrok",true).len==0,"account guide resolved outside Kwork");
    var host=desktop::Host {..};
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,..};
    let letter=gfx::Event {kind:gfx::EVENT_TEXT,codepoint:65,..};
    let _=kwrok::dispatch_input(app,host,tree,[letter,enter],[],"",false,325);
    check(kwrok::ed_composer.text=="untouched" && app.messages.len==0 && kwrok::grok_pop_open(),
        "menu keys passed through to the draft");

    // The flyout owns keyboard selection without changing the draft or
    // detaching the account controls it is anchored to.
    let next_row=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Down") as i32,down:true,..};
    let open_help=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Right") as i32,down:true,..};
    let close_help=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Left") as i32,down:true,..};
    check(kwrok::workspace_menu_events(app,tree,[next_row,next_row,next_row,open_help],326) &&
        kwrok::grok_pop.account_help && kwrok::workspace_row_selected(kwrok::ACT_GROK_JUMP),"help keyboard navigation");
    mount(app,tree,els,state,scene,book);
    check_rows(tree,els);
    let help_r=kwrok::element_rect(tree,kwrok::ACCOUNT_HELP_NODE);
    check(kwrok::element_rect(tree,kwrok::ACCOUNT_MENU_NODE)==acc_r && help_r.x==acc_r.x+acc_r.w+6 &&
        help_r.y+help_r.h==acc_r.y+acc_r.h,"help flyout misplaced");
    check(kwrok::workspace_menu_events(app,tree,[close_help],327) && !kwrok::grok_pop.account_help &&
        kwrok::workspace_row_selected(kwrok::ACT_GROK_HELP),"left arrow did not return to Help");
    mount(app,tree,els,state,scene,book);
    check(!kwrok::ui_action(app,kwrok::ACT_GROK_LOGIN_GUIDE,328),"closed help action remained active");
    // Moving the pointer must release the previous keyboard highlight. In
    // particular a transparent resting fill is required for the outgoing fade.
    let hover_id=kwrok::WORKSPACE_ROW+kwrok::ACT_GROK_OPEN_SETTINGS;
    let hover_rect=kwrok::element_rect(tree,hover_id);
    let hover_event=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:hover_rect.x+10,y:hover_rect.y+16,..};
    check(kwrok::workspace_menu_events(app,tree,[hover_event],328) &&
        kwrok::workspace_row_selected(kwrok::ACT_GROK_OPEN_SETTINGS),"pointer skipped the settings row");
    mount(app,tree,els,state,scene,book);
    let hovered=tree.ids.get(hover_id);
    guard hovered else { abort("missing hovered row"); }
    let row_style=els.records[hovered].element;
    check(row_style.has_hover && row_style.background.first.alpha==0 &&
        row_style.hover_fill==kwrok::dark_theme().bg_hover && kwrok::element_rect(tree,hover_id)==hover_rect,
        "pointer movement left a solid keyboard highlight or shifted the hit target");
    check(kwrok::workspace_menu_events(app,tree,[next_row],328) && !kwrok::grok_pop.pointer_cursor &&
        kwrok::workspace_row_selected(kwrok::ACT_GROK_PROVIDERS),"keyboard did not retake focus from pointer");
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_GROK_HELP,329);
    mount(app,tree,els,state,scene,book);
    // Quick theme toggle works live without crashing or losing popover
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_GROK_TOGGLE_THEME,330);
    check(!app.dark_mode, "switched to light mode");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_TOGGLE_THEME, 340) && app.dark_mode, "switched back to dark");
    let settings_key=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Comma") as i32,mods:gfx::MOD_GUI,down:true,..};
    app.settings_section=kwrok::SettingsSection.Shortcuts;
    check(kwrok::workspace_menu_events(app,tree,[settings_key],350) && !kwrok::grok_pop_open() &&
        app.top_view==kwrok::TopView.Settings && app.settings_section==kwrok::SettingsSection.General,"account settings shortcut");
    check(kwrok::handle_action(app,kwrok::ACT_NAV_WORKSPACE,360) && kwrok::ed_composer.text=="untouched","settings lost the draft");

    // 2. Customize Sidebar menu and project disclosure
    check_sidebar_facets();
    mount(app,tree,els,state,scene,book);
    click(app,tree,els,state,kwrok::SIDEBAR_TOOLS+9,390);
    var restored=kwrok::AppState {..};
    check(!app.sidebar_show_projects && kwrok::apply_state_json(restored,kwrok::serialize_state_json(app)) &&
        !restored.sidebar_show_projects,"project visibility lost");
    mount(app,tree,els,state,scene,book);
    click(app,tree,els,state,kwrok::SIDEBAR_TOOLS+9,395);
    check(app.sidebar_show_projects,"project disclosure did not restore hidden projects");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_SIDEBAR, 400), "open customize sidebar");
    check(kwrok::grok_pop.kind == kwrok::GROK_POP_SIDEBAR, "sidebar menu active");
    let _ = kwrok::grok_pop_tick(app, 500);
    mount(app, tree, els, state, scene, book);
    let sb_r = kwrok::element_rect(tree, kwrok::GROK_POP_NODE);
    check(sb_r.w==220 && sb_r.h==354 && sb_r.x>=8 && sb_r.y>=8 && kwrok::workspace_rows.len==9,"sidebar menu bounds");
    check_rows(tree,els);
    check(sb_r.y+sb_r.h+4==kwrok::grok_pop.anchor.y,"sidebar popup detached");
    let sb_group=kwrok::element_rect(tree,kwrok::WORKSPACE_ROW+kwrok::ACT_SB_GROUP);
    let sb_show=kwrok::element_rect(tree,kwrok::WORKSPACE_ROW+kwrok::ACT_SB_SHOW);
    let sb_status=kwrok::element_rect(tree,kwrok::WORKSPACE_ROW+kwrok::ACT_SB_STATUS);
    check(sb_group.x==sb_r.x+6 && sb_group.y==sb_r.y+6 && sb_group.w==208 && sb_group.h==32 &&
        sb_status.y==sb_r.y+143,"sidebar row inset or filter section height");
    check(kwrok::workspace_menu_events(app,tree,[next_row,open_help],500) &&
        kwrok::sidebar_menu.page==kwrok::ACT_SB_GROUP,"open grouping by keyboard");
    mount(app,tree,els,state,scene,book);
    let groups=kwrok::element_rect(tree,kwrok::SIDEBAR_FLYOUT_NODE);
    check(groups.x==sb_r.x+216 && groups.y==sb_r.y && groups.w==200 && groups.h==204 &&
        kwrok::workspace_rows.len==6,"group flyout geometry");
    let group_order=[kwrok::SB_GROUP_REPO,kwrok::SB_GROUP_WORKSPACE,kwrok::SB_GROUP_RECENT,
        kwrok::SB_GROUP_STATUS,kwrok::SB_GROUP_ENV,kwrok::SB_GROUP_SOURCE];
    for i in group_order.len {
        let act=kwrok::ACT_SB_GROUP_BY+group_order[i];
        let id=kwrok::WORKSPACE_ROW+act;
        let r=kwrok::element_rect(tree,id);
        check(kwrok::workspace_rows[i]==act && r.y==groups.y+6+32*i && r.x==groups.x+6 && r.w==188 && r.h==32 &&
            tree.hit_target(kgpui::Point {r.x+32,r.y+16})==id,"group order, padding or hit target");
        let idx=tree.ids.get(id);
        guard idx else { abort("missing group row"); }
        check((els.records[idx].element.aria.selected==1)==(i==2),"wrong default grouping checkmark");
    }
    let sb_move=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:sb_show.x+16,y:sb_show.y+12,..};
    check(kwrok::workspace_menu_events(app,tree,[sb_move],501) && kwrok::sidebar_menu.page==kwrok::ACT_SB_GROUP &&
        !kwrok::ui_action(app,kwrok::ACT_GROK_TOGGLE_PROJECTS,502),"stale submenu action before hover");
    let _=kwrok::grok_pop_tick(app,622);
    mount(app,tree,els,state,scene,book);
    let sb_child=kwrok::element_rect(tree,kwrok::SIDEBAR_FLYOUT_NODE);
    check(kwrok::sidebar_menu.page==kwrok::ACT_SB_SHOW && sb_child.x==sb_r.x+sb_r.w-4 &&
        sb_child.y==sb_show.y-6 && sb_child.w==200 && sb_child.h==249 && sb_child.x+sb_child.w<=app.viewport_w-8 &&
        kwrok::workspace_rows.len==7 && kwrok::element_rect(tree,kwrok::WORKSPACE_ROW+kwrok::ACT_SB_TIME+3).y==sb_child.y+115,
        "show flyout placement");
    let sb_right=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Right") as i32,down:true,..};
    check(kwrok::workspace_menu_events(app,tree,[close_help],623) && kwrok::workspace_row_selected(kwrok::ACT_SB_SHOW) &&
        !kwrok::ui_action(app,kwrok::ACT_SB_TIME,624),"left arrow or stale child action");
    check(kwrok::workspace_menu_events(app,tree,[sb_right,enter],625) && !app.sidebar_show_time &&
        kwrok::sidebar_menu.page==kwrok::ACT_SB_SHOW,"keyboard child selection");
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_SB_TIME,626);
    check(app.sidebar_show_time && app.sidebar_details==3,"toggle sidebar time by mouse");
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_SB_TIME+4,627);
    check(app.sidebar_details==11 && kwrok::sidebar_menu.page==kwrok::ACT_SB_SHOW,"branch display toggle");
    check(kwrok::handle_action(app,kwrok::ACT_SB_TIME+4,628) && app.sidebar_details==3,"disable branch display");
    check(kwrok::handle_action(app,kwrok::ACT_SB_SORT,629) && kwrok::workspace_rows.len==2 &&
        kwrok::workspace_rows[0]==kwrok::ACT_SB_NEWEST && kwrok::workspace_rows[1]==kwrok::ACT_SB_SORT_STATUS,
        "sort menu choices");
    check(kwrok::handle_action(app,kwrok::ACT_SB_ENV,645) && !kwrok::ui_action(app,kwrok::ACT_SB_SORT_STATUS,646),
        "switch from an open flyout and reject its old controls");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_FILTER_WT, 650) && app.sidebar_chat_filter == 1 && !kwrok::grok_pop_open(), "filter current worktree");
    check(kwrok::apply_state_json(restored,kwrok::serialize_state_json(app)) && restored.sidebar_chat_filter==1,"filter lost");
    app.sessions[0].unread=true;
    check(kwrok::handle_action(app, kwrok::ACT_GROK_SIDEBAR, 660), "reopen sidebar menu");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_MARK_ALL_READ, 670) && !app.sessions[0].unread, "mark all read cleared unread");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_FILTER_ALL, 680) && app.sidebar_chat_filter == 0, "clear filter");
    app.sessions[0].unread=true;
    app.sessions[1].archived=true;
    check(kwrok::handle_action(app, kwrok::ACT_GROK_SIDEBAR, 685), "reopen for unread filter");
    let _=kwrok::grok_pop_tick(app, 689);
    check(kwrok::handle_action(app,kwrok::ACT_SB_STATUS,689),"open status submenu");
    check(kwrok::handle_action(app,kwrok::ACT_SB_STATE+4,690) && kwrok::handle_action(app,kwrok::ACT_SB_STATE+1,690) &&
        app.sidebar_statuses==45 && kwrok::grok_pop_open(),"toggle multiple statuses without dismissing the menu");
    check(kwrok::handle_action(app,kwrok::ACT_GROK_DISMISS,691),"close status filter");
    mount(app, tree, els, state, scene, book);
    check(kwrok::element_rect(tree, kwrok::SIDEBAR_SESSION_NODE+20).h > 0 &&
        kwrok::element_rect(tree, kwrok::SIDEBAR_SESSION_NODE+21).h == 0, "unread filter hid idle archived chat");
    // Make both lists scrollable. A clamped short list would mask a missing reset.
    let old_motion=app.reduced_motion;
    app.reduced_motion=true;
    for j in 0..68 {
        app.sessions.push(kwrok::SessionInfo {id:1000+j,worktree_id:10,title:app.put_txt("filter fixture"),
            unread:true,archived:j%2==0,..});
    }
    mount(app,tree,els,state,scene,book);
    check(app.sidebar_scroll.set_offset(tree,kgpui::Point {0,-96}) && app.sidebar_scroll.offset(tree).y<0,
        "sidebar scroll fixture");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_SIDEBAR, 692), "reopen for archived filter");
    let _=kwrok::grok_pop_tick(app, 694);
    mount(app,tree,els,state,scene,book);
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_GROK_ARCHIVED,695);
    mount(app,tree,els,state,scene,book);
    check(kwrok::grok_pop.kind==kwrok::GROK_POP_SIDEBAR && app.sidebar_chat_filter==3 &&
        app.sidebar_scroll.max_offset(tree).y>0 && app.sidebar_scroll.offset(tree).y==0,
        "archive dismissed the menu or retained a previous list offset");
    for _ in 0..68 { let _=app.sessions.pop(); }
    mount(app, tree, els, state, scene, book);
    check(kwrok::element_rect(tree, kwrok::SIDEBAR_SESSION_NODE+20).h == 0 &&
        kwrok::element_rect(tree, kwrok::SIDEBAR_SESSION_NODE+21).h > 0, "archived filter hid live chats");
    let clear_id=kwrok::WORKSPACE_ROW+kwrok::ACT_SB_CLEAR;
    let clear=kwrok::element_rect(tree,clear_id);
    let panel=kwrok::element_rect(tree,kwrok::GROK_POP_NODE);
    let status_row=kwrok::element_rect(tree,kwrok::WORKSPACE_ROW+kwrok::ACT_SB_STATUS);
    check(clear.w==30 && clear.h==20 && clear.x+clear.w==panel.x+panel.w-14 &&
        clear.y+clear.h==status_row.y-4 && kwrok::workspace_rows.len==10,
        "clear control displaced sidebar rows");
    check_rows(tree,els);
    app.sidebar_environment=1;
    mount(app,tree,els,state,scene,book);
    check(kwrok::str_contains_ci(els.bytes,"没有匹配的对话") && !kwrok::str_contains_ci(els.bytes,"暂无已归档对话"),
        "combined filters incorrectly reported an empty archive");
    click(app,tree,els,state,clear_id,696);
    mount(app,tree,els,state,scene,book);
    check(!kwrok::sidebar_filtered(app) && kwrok::grok_pop_open() && kwrok::workspace_rows.len==9 &&
        kwrok::element_rect(tree,clear_id).w==0 && !kwrok::ui_action(app,kwrok::ACT_SB_CLEAR,697),
        "clear filters left a stale action or closed the menu");
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_SB_GROUP,697);
    mount(app,tree,els,state,scene,book);
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_SB_GROUP_BY+kwrok::SB_GROUP_SOURCE,698);
    check(!kwrok::grok_pop_open() && app.sidebar_group==kwrok::SB_GROUP_SOURCE,"group choice did not apply by mouse");
    check(kwrok::handle_action(app,kwrok::ACT_GROK_SIDEBAR,699) &&
        kwrok::workspace_menu_events(app,tree,[next_row,next_row,open_help,next_row,enter],699) &&
        app.sidebar_sort_status && !kwrok::grok_pop_open(),"status sort via keyboard");
    app.sidebar_group=kwrok::SB_GROUP_RECENT;
    app.sidebar_sort_status=false;
    app.reduced_motion=old_motion;
    app.sessions[1].archived=false;
    mount(app, tree, els, state, scene, book);

    // 3. Inline Project/Worktree Picker anchored to [Project v]
    check(kwrok::handle_action(app, kwrok::ACT_GROK_PROJECT, 700) && kwrok::grok_pop.kind == kwrok::GROK_POP_PROJECT, "open project picker");
    let _ = kwrok::grok_pop_tick(app, 920);
    mount(app, tree, els, state, scene, book);
    let pr_r = kwrok::element_rect(tree, kwrok::GROK_POP_NODE);
    check(pr_r.w == 300 && pr_r.h==300 && pr_r.x >= 8 && pr_r.y >= 8, "project picker bounds");
    check_rows(tree,els);
    check(kwrok::workspace_rows.len==5 && kwrok::workspace_rows[3]==kwrok::ACT_PICK_LOCAL &&
        kwrok::workspace_rows[4]==kwrok::ACT_PICK_EXISTING,"unexpected project locations");
    for page in [kwrok::ACT_PICK_LOCAL,kwrok::ACT_PICK_EXISTING] {
        click(app,tree,els,state,kwrok::WORKSPACE_ROW+page,923);
        mount(app,tree,els,state,scene,book);
        check(kwrok::grok_pop.project_page==page && app.active_editor_id==kwrok::ED_NONE,"missing project submenu");
        check_rows(tree,els);
        click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_PICK_BACK,924);
        mount(app,tree,els,state,scene,book);
        check(app.active_editor_id==kwrok::ED_SEARCH && kwrok::workspace_row_selected(page),"return to project search");
    }
    kwrok::editor_set(kwrok::ED_SEARCH,"feat-grok");
    check(!kwrok::ui_action(app,kwrok::ACT_GROK_WT_SELECT_BASE+10,932),"accepted stale search action");
    let _=kwrok::grok_pop_tick(app,949);
    check(kwrok::workspace_rows.len==3 && kwrok::workspace_rows[0]==kwrok::ACT_GROK_WT_SELECT_BASE+11,"worktree search");
    check(!kwrok::ui_action(app,kwrok::ACT_GROK_WT_SELECT_BASE+10,951),"accepted hidden worktree");
    kwrok::editor_set(kwrok::ED_SEARCH,"no-worktree-matches-this");
    let _=kwrok::grok_pop_tick(app,953);
    mount(app,tree,els,state,scene,book);
    check(els.element_action(tree,9782)==kwrok::ACT_GROK_CLEAR &&
        kwrok::ui_action(app,kwrok::ACT_GROK_CLEAR,954),"missing clear workspace search button");
    let _=kwrok::grok_pop_tick(app,956);
    mount(app,tree,els,state,scene,book);
    check(kwrok::grok_pop.kind==kwrok::GROK_POP_PROJECT && kwrok::ed_search.text.len==0 &&
        app.active_editor_id==kwrok::ED_SEARCH && kwrok::workspace_rows.len>=2 &&
        kwrok::workspace_row_index(kwrok::ACT_GROK_WT_SELECT_BASE+10)>=0 &&
        kwrok::workspace_row_index(kwrok::ACT_GROK_WT_SELECT_BASE+11)>=0 &&
        kwrok::ed_composer.text=="untouched","clearing search lost picker, choices, focus or draft");
    kwrok::close_popovers(app);
    check(app.active_editor_id==kwrok::ED_COMPOSER && kwrok::ed_composer.text=="untouched","lost editor after search");

    // 4. Inline Environment / This Mac Picker + local permission change + Escape dismiss
    check(kwrok::handle_action(app, kwrok::ACT_GROK_ENV, 1000) && kwrok::grok_pop.kind == kwrok::GROK_POP_ENV, "open env picker");
    let _ = kwrok::grok_pop_tick(app, 1220);
    mount(app, tree, els, state, scene, book);
    let env_r = kwrok::element_rect(tree, kwrok::GROK_POP_NODE);
    check(env_r.w==220 && env_r.h==149 && env_r.x >= 8.0 && env_r.y >= 8.0, "env picker bounds");
    check(kwrok::workspace_rows.len==3 && kwrok::workspace_rows[0]==kwrok::ACT_ENV_LOCAL &&
        kwrok::workspace_rows[1]==kwrok::ACT_ENV_REMOTE && kwrok::workspace_rows[2]==kwrok::ACT_GROK_CREATE_WT,"run location actions");
    check_rows(tree,els);
    check(!kwrok::ui_action(app,kwrok::ACT_GROK_ENV_PERM_BASE,1221),"permissions active on run location page");
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_ENV_LOCAL,1222);
    mount(app,tree,els,state,scene,book);
    check_rows(tree,els);
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_GROK_ENV_PERM_BASE+2,1230);
    check(app.sessions[0].permission == kwrok::PermissionMode.PlanOnly && !app.sessions[0].planning && !kwrok::grok_pop_open(), "env menu changed the draft mode");
    check(!kwrok::ui_action(app,kwrok::ACT_GROK_ENV_PERM_BASE,1235) && app.sessions[0].permission==kwrok::PermissionMode.PlanOnly,"late click elevated access");

    // Escape key dismisses active popover cleanly
    check(kwrok::handle_action(app, kwrok::ACT_GROK_ACCOUNT, 1300) && kwrok::grok_pop_open(), "reopen for escape");
    let esc = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("Escape") as i32, down: true, .. };
    check(kwrok::workspace_menu_events(app,tree,[esc],1310) && !kwrok::grok_pop_open(), "escape dismissed grok popover");

    // Chat options: pin, archive, rename persist through sidebar.json
    var home:u8[>..]=[];
    check(env("HOME",home) && home.len>1,"test home");
    let store=str(home,"/kar-chats");
    check(make_dir(store),"chat listing store");
    let chat_id="chat-options-20";
    let chat_dir=str(store,"/",chat_id);
    check(make_dir(chat_dir) && write_file(str(chat_dir,"/sidebar.json"),
        "{\"revision\":1,\"title\":\"\",\"pinned\":false,\"archived\":false,\"unread\":false,\"turn\":0}\n"),
        "seed listing");
    app.kar_store_dir=app.put_txt(store);
    app.sessions[0].kar_chat_id=app.put_txt(chat_id);
    app.sessions[0].listing_revision=1;
    app.sessions[0].unread=false;
    check(kwrok::handle_action(app, kwrok::ACT_CHAT_OPTIONS+20, 1400) && kwrok::grok_pop.kind==kwrok::GROK_POP_CHAT, "open chat options");
    let _=kwrok::grok_pop_tick(app, 1500);
    mount(app, tree, els, state, scene, book);
    check_rows(tree,els);
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_GROK_PIN,1510);
    check(app.sessions[0].pinned && !app.sessions[0].archived && !kwrok::grok_pop_open(),"pin failed");
    var listing:u8[>..]=[];
    check(read_file(str(chat_dir,"/sidebar.json"),listing) && kwrok::str_contains_ci(listing,"\"pinned\":true"),"pin not saved");
    check(kwrok::handle_action(app, kwrok::ACT_CHAT_OPTIONS+20, 1520), "reopen for archive");
    let _=kwrok::grok_pop_tick(app, 1620);
    check(kwrok::handle_action(app, kwrok::ACT_GROK_ARCHIVE, 1630) && app.sessions[0].archived && !app.sessions[0].pinned,"archive clears pin");
    listing.clear();
    check(read_file(str(chat_dir,"/sidebar.json"),listing) && kwrok::str_contains_ci(listing,"\"archived\":true"),"archive not saved");
    check(kwrok::handle_action(app, kwrok::ACT_CHAT_OPTIONS+20, 1640) &&
        kwrok::handle_action(app, kwrok::ACT_GROK_RENAME, 1650) && kwrok::grok_pop.kind==kwrok::GROK_POP_RENAME,"rename panel");
    kwrok::editor_set(kwrok::ED_SEARCH,"Pinned rename");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_RENAME_SAVE, 1660) &&
        kwrok::str_eq(app.txt(app.sessions[0].title),"Pinned rename") && app.sessions[0].custom_title,"rename failed");
    listing.clear();
    check(read_file(str(chat_dir,"/sidebar.json"),listing) && kwrok::str_contains_ci(listing,"Pinned rename"),"rename not saved");
    app.sessions[0].archived=false;
    app.sessions[0].pinned=false;
    let _=kwrok::save_chat_listing(app,0);

    // Clicking the label focuses the draft. Only × removes it, even under a saved restriction.
    app.sessions[0].planning=true;
    app.sessions[0].permission=kwrok::PermissionMode.AskBeforeEdits;
    app.active_editor_id=kwrok::ED_NONE;
    mount(app, tree, els, state, scene, book);
    click(app,tree,els,state,9621,1700);
    check(!app.permission_menu_open && app.active_editor_id==kwrok::ED_COMPOSER && app.sessions[0].planning &&
        app.sessions[0].permission==kwrok::PermissionMode.AskBeforeEdits,"plan label must only focus the editor");
    app.sessions[0].permission=kwrok::PermissionMode.PlanOnly;
    mount(app, tree, els, state, scene, book);
    click(app,tree,els,state,9622,1710);
    check(!app.sessions[0].planning && !app.permission_menu_open &&
        kwrok::local_permission(app.sessions[0])==kwrok::PermissionMode.PlanOnly,"dismiss changed the saved restriction");
    mount(app, tree, els, state, scene, book);
    check(kwrok::element_rect(tree,9621).h==0,"plan chip lingered after exit");
    app.sessions[0].permission=kwrok::PermissionMode.AskBeforeEdits;

    let _=kwrok::grok_pop_tick(app,1600);
    app.sessions.push(kwrok::SessionInfo {id:22,worktree_id:10,title:app.put_txt("Other"),..});
    app.split_layout=kwrok::SplitLayout.SplitHorizontal;
    let _=kwrok::ensure_pane_tab(app,1,kwrok::PaneKind.Chat,"Other",kwrok::ProviderKind.OpenAI,22,-1);
    kwrok::editor_set(kwrok::ED_COMPOSER,"right");
    mount(app,tree,els,state,scene,book);
    click(app,tree,els,state,kwrok::COMPOSER_ENV_BTN,1610);
    check(app.focused_group==0 && kwrok::grok_pop.owner==20 && kwrok::ed_composer.text=="untouched","wrong split owner");
    let _=kwrok::grok_pop_tick(app,1860);
    mount(app,tree,els,state,scene,book);
    check(kwrok::grok_pop.anchor==kwrok::element_rect(tree,kwrok::COMPOSER_ENV_BTN),"wrong split anchor");
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_ENV_LOCAL,1862);
    mount(app,tree,els,state,scene,book);
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_GROK_ENV_PERM_BASE+1,1870);
    check(app.sessions[0].permission==kwrok::PermissionMode.AskBeforeEdits &&
        app.sessions[2].permission==kwrok::PermissionMode.FullAccess,"policy leaked to sibling pane");
    for i in 0..18 {
        app.worktrees.push(kwrok::WorktreeInfo {id:300+i,project_id:1,name:app.put_txt(str("tree-",i)),..});
    }
    let _=kwrok::grok_pop_tick(app,2100);
    mount(app,tree,els,state,scene,book);
    click(app,tree,els,state,kwrok::COMPOSER_PROJECT_BTN+1,2110);
    let _=kwrok::grok_pop_tick(app,2350);
    mount(app,tree,els,state,scene,book);
    check(app.focused_group==1 && kwrok::grok_pop.owner==22 && kwrok::ed_composer.text=="right","project picker used sibling chat");
    let down=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Down") as i32,down:true,..};
    for i in 0..21 { let _=kwrok::dispatch_input(app,host,tree,[down],[],"",false,2360+i); }
    mount(app,tree,els,state,scene,book);
    let id=kwrok::WORKSPACE_ROW+kwrok::ACT_GROK_WT_SELECT_BASE+317;
    let last_row=kwrok::element_rect(tree,id);
    let list=kwrok::element_rect(tree,kwrok::PICKER_LIST_NODE);
    check(last_row.h==32 && last_row.y>=list.y && last_row.y+last_row.h<=list.y+list.h &&
        kwrok::workspace_row_selected(kwrok::ACT_GROK_WT_SELECT_BASE+317),"last worktree inaccessible");
    let _=kwrok::dispatch_input(app,host,tree,[esc],[],"",false,2400);
    let _=kwrok::grok_pop_tick(app,2430);
    mount(app,tree,els,state,scene,book);
    check(els.element_action(tree,id)==0 && kwrok::ed_composer.text=="right","fading workspace row remained interactive");

    check_branch_picker(book);
    check_blank_selection(book);
    write_stdout("PASS workspace popup geometry, 100ms motion, chat controls, permissions, split ownership, branch isolation and draft restoration\n");
}
