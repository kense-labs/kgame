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
fn git(dir:const u8[:],args:const u8[:][:]) {
    var out:u8[>..]=[]; var err:u8[>..]=[];
    check(kwrok::run_cmd_sync(args,dir,out,err)==0,str("fixture Git: ",err));
}
fn agent() {
    let argv=args();
    let line=argv[argv.len-1];
    check(argv[1]=="exec" && argv[3]=="offline-test" && (line=="alpha" || line=="beta"),"unexpected provider turn");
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
fn main() {
    let argv=args();
    if argv.len>1 { agent(); return; }
    kwrok::init_editors();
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
    app.runtimes.push(kwrok::DetectedRuntime {backend_id:7,available:true,bin_path:app.put_txt(exe),..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Parent",kwrok::ProviderKind.CodexCli,3,-1);
    check(kwrok::handle_action(app,kwrok::ACT_MULTITASK,1),"enable multitask");
    kwrok::editor_set(kwrok::ED_COMPOSER,"alpha\nbeta\ncancel me");
    check(kwrok::handle_action(app,kwrok::ACT_TASK_REVIEW,2) && app.task_preview.isolated && app.task_preview.count==3 &&
          app.task_preview.base.len==40 && app.worktrees.len==1 && app.checkouts.len==0,"review must not write worktrees");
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
        check(wi>0 && read_file(str(app.txt(app.worktrees[wi].path),"/answer.txt"),file) && file==line,"wrong child cwd");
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
    write_stdout("PASS Git base drift, real isolated checkouts, per-task cwd and Kar, cancellation, policy and draft recovery\n");
}
