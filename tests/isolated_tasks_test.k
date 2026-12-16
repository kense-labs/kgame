// This binary doubles as the offline agent. It can only write inside the
// disposable task checkout prepared below. No installed CLI is invoked.
import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kwrok from "..";

fn check(ok:bool,why:const u8[:]) { if !ok { abort(why); } }

fn task_control(els:kgpui::Elements&,tree:kgpui::Tree&,action:i64,width:f32) -> kgpui::Rect {
    for target in tree.targets {
        if !target.enabled || els.element_action(tree,target.id)!=action { continue; }
        let b=target.bounds;
        let hit=tree.hit_target(kgpui::Point {b.x+b.w/2,b.y+b.h/2});
        check(b.x>=0 && b.x+b.w<=width && b.h>=24 && els.element_action(tree,hit)==action,
            str("covered or clipped task action ",action," at ",width));
        return b;
    }
    abort(str("missing task action ",action));
}

fn task_review_layout(app:kwrok::AppState&,width:f32) {
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    var els=kgpui::Elements {..};
    let th=kwrok::dark_theme();
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    check(els.render_elements(tree,state,kgpui::Rect {0,0,width,720}) { u =>
        let root=u.child(-1,kgpui::div(1).flex_col().size_full());
        kwrok::task_review_panel(u,root,app,th,width,th.ink_secondary);
        let _=u.measure_fonts(kwrok::live_book.ui_faces,14,2);
    },"review panel layout");
    let isolated=task_control(els,tree,kwrok::ACT_ISOLATE_TASKS,width);
    let shared=task_control(els,tree,kwrok::ACT_SHARE_TASKS,width);
    let edit=task_control(els,tree,kwrok::ACT_TASK_EDIT,width);
    let start=task_control(els,tree,kwrok::ACT_TASK_START,width);
    check(isolated.x+isolated.w<=shared.x && isolated.y==shared.y && start.y>shared.y+shared.h &&
        edit.x+edit.w<=start.x && start.y+start.h<=720,"overlapping policy or launch controls");
    check(kwrok::str_contains_ci(els.bytes,"alpha") && kwrok::str_contains_ci(els.bytes,"beta") &&
        kwrok::str_contains_ci(els.bytes,"cancel me"),"review lost task text");
}

// A failed checkout stays before a later agent that requires approval.
// The open, stop, cancel and recovery targets must remain distinct.
fn task_group_layout(width:f32,zh:bool) {
    var app=kwrok::AppState {..};
    app.zh_locale=zh;
    app.active_worktree_id=1;
    app.worktrees.push(kwrok::WorktreeInfo {id:2,branch:app.put_txt("kwork/task-123456789012345-2"),..});
    app.checkouts.push(kwrok::Checkout {id:20,group:10,prompt:app.put_txt("first"),
        phase:kwrok::CheckoutPhase.Failed,reason:app.put_txt("The base commit changed before this worktree was created."),..});
    app.checkouts.push(kwrok::Checkout {id:21,group:10,phase:kwrok::CheckoutPhase.Started,target:2,..});
    app.checkouts.push(kwrok::Checkout {id:22,group:10,prompt:app.put_txt("third"),..});
    app.checkouts.push(kwrok::Checkout {id:23,group:10,prompt:app.put_txt("former worker"),
        phase:kwrok::CheckoutPhase.Started,target:99,..});
    app.sessions.push(kwrok::SessionInfo {id:30,worktree_id:2,title:app.put_txt("second task with a long title in a narrow conversation"),
        status:kwrok::AgentStatus.NeedsYou,task_group:10,..});
    app.streams.push(kwrok::LiveAiStream {session_id:30,kar_turn:1,..});
    let msg=kwrok::ChatMsg {title:app.put_txt("Parallel tasks"),meta:app.put_txt("offline-test"),task_group:10,..};
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    var els=kgpui::Elements {..};
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    check(els.render_elements(tree,state,kgpui::Rect {0,0,width,680}) { u =>
        let root=u.child(-1,kgpui::div(1).flex_col().size_full());
        kwrok::task_group_rows(u,root,app,kwrok::active_theme(zh),msg,width);
        let _=u.measure_fonts(kwrok::live_book.ui_faces,14,2);
    },"task card layout");
    check(kwrok::str_contains_ci(els.bytes,"former worker") && kwrok::str_contains_ci(els.bytes,kwrok::tr(zh,"已移除","Removed")) &&
        !kwrok::str_contains_ci(els.bytes,"Recover task: former worker"),"removed worker lost its row or offered a dead action");
    let recover=task_control(els,tree,kwrok::ACT_RECOVER_CHECKOUT+20,width);
    let open=task_control(els,tree,kwrok::ACT_SELECT_SESS_BASE+30,width);
    let stop=task_control(els,tree,kwrok::ACT_STOP_TASK_BASE+30,width);
    let cancel=task_control(els,tree,kwrok::ACT_CANCEL_CHECKOUT+22,width);
    check(recover.y+recover.h<=open.y && open.y+open.h<=cancel.y && open.x+open.w<=stop.x &&
        stop.y>=open.y && stop.y+stop.h<=open.y+open.h,"task status change reordered controls or covered stop");
    check(kwrok::str_contains_ci(els.bytes,kwrok::tr(zh,"等待确认","Needs approval")) &&
        kwrok::str_contains_ci(els.bytes,"Open task: second task") &&
        kwrok::str_contains_ci(els.bytes,"Stop task: second task"),"task controls lost status or accessibility labels");
}

fn git(dir:const u8[:],args:const u8[:][:]) {
    var out:u8[>..]=[]; var err:u8[>..]=[];
    check(kwrok::run_cmd_sync(args,dir,out,err)==0,str("fixture Git: ",err));
}
fn agent() {
    let argv=args();
    let line=argv[argv.len-1];
    // An unattended CLI cannot ask for edit approval. Enforce the complete
    // invocation, including sandbox placement and prompt separation.
    check(argv.len==9 && argv[1]=="exec" && argv[2]=="--sandbox" && argv[3]=="read-only" &&
        argv[4]=="--model" && argv[5]=="offline-test" && argv[6]=="--json" && argv[7]=="--" &&
        (line=="alpha" || line=="beta"),"unexpected background provider arguments");
    var dir:u8[>..]=[];
    var branch:u8[>..]=[];
    var data:u8[>..]=[];
    check(cwd(dir) && kwrok::str_contains_ci(dir,"/.kwrok-worktrees/") && kwrok::git_branch_for_dir(dir,branch) &&
        kwrok::str_starts_with(branch,"kwork/task-"),"agent running outside a task worktree");
    check(read_file("seed.txt",data) && data=="committed\n","uncommitted state reached the worker");
    check(write_file("answer.txt",line),"write task output");
    write_stdout(str("{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"",line," result\"}}\n"));
}
fn drain(app:kwrok::AppState&) {
    let start=clock_ns();
    while kwrok::checkout_count(app)>0 || app.streams.len>0 {
        let elapsed=(clock_ns()-start)/1000000;
        check(elapsed<15000,"background task deadline");
        let _=kwrok::poll_checkouts(app,100+elapsed);
        let _=kwrok::poll_ai_stream(app,100+elapsed);
        sleep_ms(4);
    }
}
fn interrupt_creating_checkout(app:kwrok::AppState&,cancel:bool) {
    let index=app.checkouts.len;
    app.sessions[0].permission=kwrok::PermissionMode.AskBeforeEdits;
    kwrok::editor_set(kwrok::ED_COMPOSER,"do not initialize");
    check(kwrok::handle_action(app,kwrok::ACT_TASK_REVIEW,205) && kwrok::handle_action(app,kwrok::ACT_TASK_START,206) &&
        app.checkouts.len==index+1,"queue isolated task");
    // The first poll starts Git. Do not collect its result until after the
    // user action, even on machines where checkout finishes immediately.
    check(kwrok::poll_checkouts(app,207) && app.checkouts[index].phase==kwrok::CheckoutPhase.Creating,"start checkout");
    if cancel {
        check(kwrok::handle_action(app,kwrok::ACT_CANCEL_CHECKOUT+app.checkouts[index].id,208),"cancel running checkout");
    } else {
        app.sessions[0].permission=kwrok::PermissionMode.PlanOnly;
    }
    drain(app);
    let job=app.checkouts[index];
    let dir=app.txt(job.path);
    check(job.phase==(if cancel { kwrok::CheckoutPhase.Cancelled } else { kwrok::CheckoutPhase.Failed }) &&
        kwrok::find_worktree_idx(app,job.target)>=0 && file_exists(str(dir,"/seed.txt")) && app.sessions.len==3,
        "retain Git checkout without starting agent");
    check(!file_exists(str(dir,"/initialized.txt")) && !file_exists(str(dir,"/local.txt")),"stale task ran setup hooks");
}

// The shell closes both streams early. Polling must still return control to
// the UI until it exits, including when a cancellation or timeout arrives.
fn check_setup(app:kwrok::AppState&,repo:const u8[:],mode:i64) {
    let fail=mode==0;
    let cancel=mode==1;
    let timeout=mode==2;
    let cfg=str(repo,"/.kwrok/worktree.json");
    let command=if fail { "echo private-marker >&2; exit 7" }
        else if cancel || timeout { "exec >/dev/null 2>&1; echo started > waiting; exec /bin/sleep 4" }
        else { "echo ready > waiting" };
    check(write_file(cfg,str("{\"setup_commands\":[\"echo first > first.txt\",\"",command,
        "\",\"echo unexpected > late.txt\"],\"teardown_commands\":[\"echo unexpected > teardown.txt\"]}")),"write setup fixture");
    app.sessions[0].permission=kwrok::PermissionMode.AskBeforeEdits;
    let index=app.checkouts.len;
    let chats=app.sessions.len;
    let turns=app.kar_total_chats;
    kwrok::editor_set(kwrok::ED_COMPOSER,"alpha");
    check(kwrok::handle_action(app,kwrok::ACT_TASK_REVIEW,301) &&
        kwrok::handle_action(app,kwrok::ACT_TASK_START,302) && app.checkouts.len==index+1,"queue setup fixture");
    let path=str(app.txt(app.checkouts[index].path));
    let start=clock_ns();
    while app.checkouts[index].setup_step<2 {
        check(clock_ns()-start<8000000000 && kwrok::checkout_pending(app.checkouts[index]),"setup did not advance");
        let _=kwrok::poll_checkouts(app,303);
        sleep_ms(3);
    }
    let job=app.checkouts[index];
    check(job.phase==kwrok::CheckoutPhase.SettingUp && job.pid>=0 && file_exists(str(path,"/first.txt")) &&
        app.sessions.len==chats && kwrok::checkout_count(app)==1,"setup commands ran out of order");
    kwrok::editor_set(kwrok::ED_COMPOSER,"keep this draft");
    if !fail {
        while !file_exists(str(path,"/waiting")) {
            check(clock_ns()-start<10000000000,"missing setup marker");
            sleep_ms(3);
        }
        if cancel || timeout {
            let before=clock_ns();
            let _=kwrok::poll_checkouts(app,304);
            check(clock_ns()-before<1000000000 && app.checkouts[index].setup_step==2,
                "closed pipes made the UI wait for setup");
            if cancel {
                check(!kwrok::git_remove_worktree_real(app,job.target,304) &&
                    !file_exists(str(path,"/teardown.txt")),"teardown ran during setup");
                check(kwrok::handle_action(app,kwrok::ACT_CANCEL_CHECKOUT+job.id,305) &&
                    !kwrok::handle_action(app,kwrok::ACT_CANCEL_CHECKOUT+job.id,306),"setup cancellation must be idempotent");
                check(!kwrok::git_remove_worktree_real(app,job.target,306) &&
                    !file_exists(str(path,"/teardown.txt")),"teardown ran before cancellation settled");
            }
        } else { app.sessions[0].permission=kwrok::PermissionMode.PlanOnly; }
    }
    let stop=clock_ns();
    while kwrok::checkout_count(app)>0 {
        check(clock_ns()-stop<3000000000,"setup did not stop promptly");
        let _=kwrok::poll_checkouts(app,if timeout { 30304 } else { 307 });
        sleep_ms(3);
    }
    let end=app.checkouts[index];
    check(end.phase==(if cancel { kwrok::CheckoutPhase.Cancelled } else { kwrok::CheckoutPhase.Failed }) &&
        end.pid<0 && end.setup.len==0 && kwrok::find_worktree_idx(app,end.target)>=0 &&
        app.sessions.len==chats && app.kar_total_chats==turns && app.streams.len==0 &&
        kwrok::ed_composer.text=="keep this draft" && !file_exists(str(path,"/late.txt")) &&
        !file_exists(str(path,"/answer.txt")),"failed or interrupted setup ran another command or provider");
    if fail {
        check(kwrok::str_contains_ci(app.txt(end.reason),"7") &&
            !kwrok::str_contains_ci(app.txt(end.reason),"private-marker"),"setup error omitted exit code or leaked output");
    }
}

fn check_busy_recovery(app:kwrok::AppState&,id:i64) {
    app.sessions[0].permission=kwrok::PermissionMode.AskBeforeEdits;
    for act in [kwrok::ACT_ASK_MODE,kwrok::ACT_PLAN_MODE] {
        check(kwrok::handle_action(app,act,210),"enter read-only mode");
        let original=app.sessions[0];
        let revision=kwrok::ed_composer.revision;
        app.streams.push(kwrok::LiveAiStream {session_id:original.id,..});
        check(kwrok::handle_action(app,kwrok::ACT_RECOVER_CHECKOUT+id,211) &&
            !app.sessions[0].multitask && app.sessions[0].draft_mode==original.draft_mode &&
            app.sessions[0].planning==original.planning && kwrok::local_permission(app.sessions[0])==kwrok::PermissionMode.PlanOnly &&
            kwrok::ed_composer.revision==revision && kwrok::ed_composer.text.len==0,"recovery changed a running turn");
        app.streams.clear();
    }
    check(kwrok::handle_action(app,kwrok::ACT_RECOVER_CHECKOUT+id,212) && app.sessions[0].multitask &&
        kwrok::ed_composer.text=="do not initialize" && !kwrok::handle_action(app,kwrok::ACT_RECOVER_CHECKOUT+id,213),
        "recovery was consumed while busy or duplicated after retry");
}

fn check_queued_source(app:kwrok::AppState&) {
    // Start a nested batch from a finished task's secondary worktree.
    let source=app.sessions[1].worktree_id;
    let path=str(app.txt(app.worktrees[kwrok::find_worktree_idx(app,source)].path));
    kwrok::switch_active_worktree(app,source,400,false);
    check(kwrok::handle_action(app,kwrok::ACT_MULTITASK,401),"enable nested multitask");
    kwrok::editor_set(kwrok::ED_COMPOSER,"nested task");
    let index=app.checkouts.len;
    check(kwrok::handle_action(app,kwrok::ACT_TASK_REVIEW,402) &&
        kwrok::handle_action(app,kwrok::ACT_TASK_START,403) && app.checkouts.len==index+1 &&
        app.checkouts[index].source==source,"queue nested task");
    let id=app.checkouts[index].id;
    kwrok::switch_active_worktree(app,2,404,false);
    check(!kwrok::git_remove_worktree_real(app,source,405) && !file_exists(str(path,"/teardown.txt")) &&
        !kwrok::handle_action(app,kwrok::ACT_CANCEL_CHECKOUT+id,406),"queued source lost after switching worktrees");
    kwrok::switch_active_worktree(app,source,407,false);
    check(kwrok::handle_action(app,kwrok::ACT_CANCEL_CHECKOUT+id,408) &&
        kwrok::handle_action(app,kwrok::ACT_RECOVER_CHECKOUT+id,409) && kwrok::ed_composer.text=="nested task",
        "nested task could not be restored in the source composer");
}

fn main() {
    let argv=args();
    if argv.len>1 { agent(); return; }
    kwrok::init_editors();
    kwrok::load_system_fonts(kwrok::live_book);
    task_group_layout(248,false);
    task_group_layout(608,true);
    var home:u8[>..]=[];
    var exe:u8[>..]=[];
    check(env("HOME",home) && realpath(argv[0],exe),"fixture environment");
    let root=str(home,"/isolated-",time_ns());
    let repo=str(root,"/Example");
    let store=str(root,"/kar");
    check(make_dir(root) && make_dir(repo) && make_dir(store),"fixture directories");
    git(repo,["/usr/bin/git","init","-q","-b","main"]);
    git(repo,["/usr/bin/git","config","core.hooksPath","/dev/null"]);
    check(write_file(str(repo,"/seed.txt"),"committed\n"),"seed");
    git(repo,["/usr/bin/git","add","seed.txt"]);
    git(repo,["/usr/bin/git","-c","user.name=Fixture","-c","user.email=fixture@example.invalid","commit","-qm","base"]);
    check(write_file(str(repo,"/seed.txt"),"unsaved\n"),"parent edit");
    check(make_dir(str(repo,"/.kwrok")) && write_file(str(repo,"/local.txt"),"local") &&
        write_file(str(repo,"/.kwrok/worktree.json"),
            "{\"copy_ignored\":[\"local.txt\"],\"setup_commands\":[\"echo ready > initialized.txt\"]}"),"setup marker fixture");

    var app=kwrok::AppState {..};
    defer kwrok::stop_checkouts(app);
    app.kar_store_dir=app.put_txt(store);
    app.active_project_id=1;
    app.active_worktree_id=2;
    app.projects.push(kwrok::ProjectInfo {id:1,name:app.put_txt("Example"),path:app.put_txt(repo),is_git:true,..});
    app.worktrees.push(kwrok::WorktreeInfo {id:2,project_id:1,name:app.put_txt("Example"),branch:app.put_txt("main"),
        path:app.put_txt(repo),is_primary:true,..});
    app.sessions.push(kwrok::SessionInfo {id:3,worktree_id:2,provider:kwrok::ProviderKind.CodexCli,
        model:app.put_txt("offline-test"),permission:kwrok::PermissionMode.AskBeforeEdits,..});
    app.provider_cfg.models[7]=app.sessions[0].model;
    app.runtimes.push(kwrok::DetectedRuntime {backend_id:7,available:true,bin_path:app.put_txt(exe),cli_status:kwrok::CliStatus.SignedIn,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Parent",kwrok::ProviderKind.CodexCli,3,-1);
    check(kwrok::handle_action(app,kwrok::ACT_MULTITASK,1),"enable multitask");
    kwrok::editor_set(kwrok::ED_COMPOSER,"alpha\nbeta\ncancel me");
    check(kwrok::handle_action(app,kwrok::ACT_TASK_REVIEW,2) && app.task_preview.isolated && app.task_preview.count==3 &&
          app.task_preview.base.len==40 && app.worktrees.len==1 && app.checkouts.len==0,"review must not write worktrees");
    task_review_layout(app,300);
    task_review_layout(app,760);
    check(kwrok::handle_action(app,kwrok::ACT_SHARE_TASKS,3) && !app.task_preview.isolated &&
          kwrok::handle_action(app,kwrok::ACT_ISOLATE_TASKS,4) && app.task_preview.isolated,"scope selector");
    git(repo,["/usr/bin/git","-c","user.name=Fixture","-c","user.email=fixture@example.invalid","commit","--allow-empty","-qm","moved"]);
    check(kwrok::handle_action(app,kwrok::ACT_TASK_START,5) && app.checkouts.len==0 &&
        kwrok::ed_composer.text=="alpha\nbeta\ncancel me" && app.task_preview.owner<0,"stale HEAD started a job");
    check(kwrok::handle_action(app,kwrok::ACT_TASK_REVIEW,6) && kwrok::handle_action(app,kwrok::ACT_TASK_START,7) &&
        app.checkouts.len==3 && kwrok::ed_composer.text.len==0 && app.messages.len==1,"queue reviewed tasks");
    let cancelled=app.checkouts[2].id;
    check(kwrok::handle_action(app,kwrok::ACT_CANCEL_CHECKOUT+cancelled,8) &&
        !kwrok::handle_action(app,kwrok::ACT_CANCEL_CHECKOUT+cancelled,9),"cancel once");
    kwrok::editor_set(kwrok::ED_COMPOSER,"new draft");
    drain(app);
    for j in app.checkouts {
        if j.phase==kwrok::CheckoutPhase.Failed { abort(str("checkout failed: ",app.txt(j.reason))); }
    }
    check(app.active_worktree_id==2 && app.composer_session==3 && kwrok::ed_composer.text=="new draft","completion stole focus");
    check(app.sessions.len==3 && app.worktrees.len==3 && app.sessions[1].worktree_id!=app.sessions[2].worktree_id &&
          app.sessions[1].kar_chat_id!=app.sessions[2].kar_chat_id,"tasks must own different trees and Kar chats");
    for i in 1..3 {
        let s=app.sessions[i];
        let wi=kwrok::find_worktree_idx(app,s.worktree_id);
        let line=if i==1 { "alpha" } else { "beta" };
        var file:u8[>..]=[];
        var log:u8[>..]=[];
        check(wi>0 && s.worktree_id==app.checkouts[i-1].target,"wrong child worktree binding");
        check(read_file(str(app.txt(app.worktrees[wi].path),"/answer.txt"),file),str("offline agent did not write the cwd marker for ",line));
        check(file==line,"task output reached the wrong worktree");
        check(file_exists(str(app.txt(app.worktrees[wi].path),"/initialized.txt")) &&
            file_exists(str(app.txt(app.worktrees[wi].path),"/local.txt")),"valid task skipped setup hooks");
        check(s.task_finished && s.task_status==kwrok::AgentStatus.Ready && s.kar_turns==1 &&
            s.permission==kwrok::PermissionMode.AskBeforeEdits && read_file(str(store,"/",app.txt(s.kar_chat_id),"/1"),log) &&
            kwrok::str_contains_ci(log,str(line," result")) && kwrok::str_contains_ci(log,app.txt(app.worktrees[wi].path)),"Kar result did not match the task");
    }
    var parent:u8[>..]=[];
    check(!file_exists(str(repo,"/answer.txt")) && read_file(str(repo,"/seed.txt"),parent) && parent=="unsaved\n" &&
        !is_dir(app.txt(app.checkouts[2].path)),"changed parent or materialized cancelled checkout");
    check(kwrok::handle_action(app,kwrok::ACT_RECOVER_CHECKOUT+cancelled,201) &&
        kwrok::ed_composer.text=="new draft\ncancel me" &&
        !kwrok::handle_action(app,kwrok::ACT_RECOVER_CHECKOUT+cancelled,202),"draft recovery duplicated or discarded text");
    kwrok::editor_set(kwrok::ED_COMPOSER,"do not send");
    check(kwrok::handle_action(app,kwrok::ACT_TASK_REVIEW,203) && kwrok::handle_action(app,kwrok::ACT_TASK_START,204),"queue before policy change");
    app.sessions[0].permission=kwrok::PermissionMode.PlanOnly;
    drain(app);
    check(app.checkouts[3].phase==kwrok::CheckoutPhase.Failed && app.sessions.len==3 &&
        app.worktrees.len==3 && !is_dir(app.txt(app.checkouts[3].path)),"tightened permission did not stop queued work");
    interrupt_creating_checkout(app,true);
    interrupt_creating_checkout(app,false);
    for mode in 0..4 { check_setup(app,repo,mode); }
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    check_busy_recovery(app,app.checkouts[4].id);
    check_queued_source(app);
    write_stdout("PASS Git base drift, real isolated checkouts, per-task cwd and Kar, cancellation, setup policy and busy draft recovery\n");
}
