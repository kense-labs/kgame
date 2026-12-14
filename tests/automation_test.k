import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kwrok from "..";

fn check_flow(ok:bool,msg:const u8[:]) {
    if !ok { abort(msg); }
}
extern fn duplicate_flow_fd(fd:i32) -> i32 = "dup";
fn main() {
    kwrok::init_editors();
    test_form();
    let root=str("/tmp/kwrok_flow_",time_ns(),"_",getpid());
    let repo=str(root,"/repo");
    let file=str(root,"/automations.json");
    check_flow(make_dir(root) && make_dir(repo),"fixture");
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    check_flow(kwrok::run_cmd_sync(["/usr/bin/git","init","-b","main"],repo,out,err)==0 && write_file(str(repo,"/report.txt"),"data\n"),"git fixture");
    var app=kwrok::AppState {..};
    app.worktrees.push(kwrok::WorktreeInfo {id:1,path:app.put_txt(repo),..});
    app.active_worktree_id=1;
    app.active_editor_id=kwrok::ED_COMPOSER;
    app.pty_focused=true;
    check_flow(kwrok::load_automations(app,file),"new file");
    check_flow(kwrok::handle_action(app,kwrok::ACT_NAV_AUTOMATIONS,0) && app.active_editor_id==kwrok::ED_NONE && !app.pty_focused,"clear hidden focus");
    check_flow(kwrok::flow_parse_time("23:59")==2359 && kwrok::flow_parse_time("00:02")==2 &&
        kwrok::flow_parse_time("09:60")<0 && kwrok::flow_parse_time("12:0x")<0,"clock inputs");
    let c=kwrok::flow_clock(1770000000);
    check_flow(c.stamp>202601010000 && c.stamp<202603010000 && c.weekday>=0 && c.weekday<7,"civil time");
    var a=kwrok::Automation {id:17,name:app.put_txt("日报"),dir:app.worktrees[0].path,hm:913,enabled:true,..};
    let mon=kwrok::FlowClock {202612140913,1};
    let sat=kwrok::FlowClock {202612190913,6};
    check_flow(kwrok::flow_due(a,mon) && kwrok::flow_due(a,sat),"daily");
    a.cadence=2;
    check_flow(kwrok::flow_due(a,mon) && !kwrok::flow_due(a,sat),"weekdays");
    a.cadence=3;
    a.weekday=6;
    check_flow(!kwrok::flow_due(a,mon) && kwrok::flow_due(a,sat),"weekly");
    a.cadence=0;
    a.hm=c.stamp%100;
    a.enabled=false;
    app.flows.push(a);
    check_flow(!kwrok::poll_automations(app,0,1770000000) && app.flow_runs.len==0,"paused");
    app.flows[0].enabled=true;
    app.flow.checked= -1;
    check_flow(kwrok::poll_automations(app,0,1770000000),"scheduled local job");
    check_flow(!kwrok::flow_start(app,0,c,true,0),"no overlap");
    kwrok::stop_automations(app);
    check_flow(app.flow_runs.len==1 && app.flow_runs[0].ok && kwrok::str_contains_ci(app.txt(app.flow_runs[0].detail),"report.txt"),"real Git result");
    check_flow(kwrok::load_automations(app,file) && app.flow_runs.len==1 && app.flows.len==1 &&
        !kwrok::poll_automations(app,1,1770000000) && app.flow_runs.len==1,"no restart double run");
    var other=kwrok::AppState {..};
    check_flow(kwrok::load_automations(other,file),"second window");
    check_flow(kwrok::flow_start(app,0,c,true,2),"manual run");
    kwrok::stop_automations(app);
    check_flow(!kwrok::save_automations(other),"reject stale writer");
    write_stdout("PASS local clock, schedules, pause, Git, overlap, cold restart and stale windows\n");
    test_claims(root,repo);
    test_storage(root,repo);
    test_git_preview(root,repo);

    app.kar_store_dir=app.put_txt(str(root,"/store"));
    let exe=str(root,"/fixture");
    check_flow(write_file(exe,"#!/bin/sh\n[ \"$3\" = fake ] && [ \"$6\" = summary ] || exit 2\nprintf '%s\\n' '{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"offline-result\"}}'\n") && chmod(exe,448),"offline fixture");
    app.runtimes.push(kwrok::DetectedRuntime {backend_id:7,available:true,bin_path:app.put_txt(exe),..});
    app.flows[0].kind=kwrok::FLOW_AGENT;
    app.flows[0].backend=7;
    app.flows[0].model=app.put_txt("fake");
    app.flows[0].prompt=app.put_txt("  /sh test");
    check_flow(!kwrok::flow_start(app,0,c,true,3) && app.sessions.len==0,"reject slash command");
    app.flows[0].prompt=app.put_txt("summary");
    check_flow(kwrok::flow_start(app,0,c,true,4) && app.streams.len==1,"start offline agent");
    check_flow(kwrok::load_automations(other,file) && other.flow.observing && other.flow_runs[2].pending &&
        other.flow_runs[2].chat.len>0 && !kwrok::save_automations(other),"do not interrupt another instance's agent run");
    for i in 0..150 {
        let _=kwrok::poll_ai_stream(app,5+i);
        let _=kwrok::poll_automations(app,5+i,-1);
        if app.streams.len==0 { break; }
        sleep_ms(10);
    }
    check_flow(app.flow_runs.len==3 && app.flow_runs[2].ok && app.flow_runs[2].chat.len>0 &&
        kwrok::str_eq(app.txt(app.messages[app.messages.len-1].body),"offline-result") && app.top_view==kwrok::TopView.Automations,"isolated run chat");
    check_flow(kwrok::poll_automations(other,6000,1770000000) && !other.flow.observing && other.flow_runs[2].ok,"observer sees completion");
    app.flows[0].dir=app.put_txt(str(root,"/missing"));
    check_flow(kwrok::flow_start(app,0,c,true,7) && !app.flow_runs[3].ok && app.sessions.len==1,"missing target never falls back");
    check_flow(write_file(file,"{invalid") && !kwrok::load_automations(app,file) && !kwrok::save_automations(app),"preserve corrupt file");
    write_stdout("PASS offline model, slash rejection, missing target and invalid storage\n");
}

fn test_claims(root:const u8[:],repo:const u8[:]) {
    let file=str(root,"/claims.json");
    var app=kwrok::AppState {..};
    check_flow(kwrok::load_automations(app,file),"new claim store");
    let c=kwrok::flow_clock(1770000000);
    let dir=app.put_txt(repo);
    let name=app.put_txt("Test");
    app.worktrees.push(kwrok::WorktreeInfo {id:1,path:dir,..});
    app.flows.push(kwrok::Automation {id:1,name:name,dir:dir,cadence:0,hm:c.stamp%100,enabled:true,..});
    app.flows.push(kwrok::Automation {id:2,name:name,dir:dir,..});
    check_flow(kwrok::save_automations(app) && (stat_mode(file,false)&511)==384,"private storage");
    let lock=kwrok::kar_lock_dir(root);
    check_flow(lock>=0 && !kwrok::poll_automations(app,100,1770000000) && app.flow_runs.len==0 && app.flows[0].last==0,"failed claim rollback");
    kwrok::flow_unlock(lock);
    check_flow(kwrok::poll_automations(app,1100,1770000001) && app.flow_runs.len==1 && app.flow_runs[0].pending,"retry within minute");
    check_flow(!kwrok::load_automations(app,file),"do not drop live jobs on reload");
    for i in 1..kwrok::FLOW_LIMIT {
        app.flow_runs.push(kwrok::FlowRun {id:100+i,stamp:c.stamp,name:name,dir:dir,ok:true,..});
    }
    app.flow.detail=1;
    let held=kwrok::kar_lock_dir(root);
    // Like the Git worker between fork and exec, keep a reference to the
    // same open file description until the next claim has been persisted.
    let inherited=duplicate_flow_fd(held);
    check_flow(inherited>=0,"duplicate directory lock");
    check_flow(held>=0 && !kwrok::flow_start(app,1,c,true,1200) && app.flow_runs.len==kwrok::FLOW_LIMIT &&
        app.flow_runs[0].pending && app.flow_runs[1].id==101 && app.flow.detail==1,"full history rollback");
    kwrok::flow_unlock(held);
    check_flow(kwrok::flow_start(app,1,c,true,1300) && app.flow_runs.len==kwrok::FLOW_LIMIT && app.flow_runs[0].pending &&
        app.flow_runs[1].id==102 && app.flow.detail<0,"evict completed rows only");
    let _=kwrok::kar_c_close(inherited);
    let held_result=kwrok::kar_lock_dir(root);
    check_flow(held_result>=0,"hold storage during completion");
    for i in 0..200 {
        let _=kwrok::poll_automations(app,1400+i,-1);
        if app.flow_jobs.len==0 { break; }
        sleep_ms(10);
    }
    check_flow(app.flow_jobs.len==0 && app.flow.write_pending && app.flow_runs[0].ok &&
        app.flow_runs[kwrok::FLOW_LIMIT-1].ok,"keep both results during contention");
    kwrok::flow_unlock(held_result);
    let _=kwrok::poll_automations(app,4000,-1);
    check_flow(!app.flow.write_pending && app.flow.run_lock<0 && kwrok::load_automations(app,file) &&
        app.flow_runs[0].ok && app.flow_runs[kwrok::FLOW_LIMIT-1].ok,"retry completed results");
    let next=kwrok::flow_clock(1770003600);
    check_flow(kwrok::flow_start(app,0,next,true,5000),"manual same-minute claim");
    kwrok::stop_automations(app);
    check_flow(kwrok::load_automations(app,file) && !kwrok::poll_automations(app,6000,1770003600),"manual slot not repeated after restart");
    let child=str(repo,"/removed-tree");
    check_flow(make_dir(child),"empty subdirectory");
    app.worktrees[0].path=app.put_txt(child);
    app.flows[0].dir=app.worktrees[0].path;
    check_flow(kwrok::flow_start(app,0,next,true,7000) && app.flow_jobs.len==0 &&
        !app.flow_runs[kwrok::FLOW_LIMIT-1].ok,"missing repository must not inspect its parent");
    write_stdout("PASS concurrent jobs, bounded history, retrying locked claims and results, manual slot deduplication\n");
}

fn test_storage(root:const u8[:],repo:const u8[:]) {
    var app=kwrok::AppState {..};
    let path=str(root,"/storage.json");
    let record=str("{\"id\":1,\"name\":\"test\",\"dir\":\"",repo,"\",\"kind\":0,\"backend\":0,\"cadence\":1,\"weekday\":1,\"hm\":915,\"last\":0,\"enabled\":1}");
    let prefix=str("{\"version\":1,\"revision\":1,\"items\":[",record);
    let data=str(prefix,"],\"runs\":[]}");
    check_flow(write_file(path,data) && kwrok::load_automations(app,path),"valid fixture");
    check_flow(write_file(path,str(data,"\n")) && !kwrok::save_automations(app),"same revision external change");
    check_flow(write_file(path,str(prefix,",",record,"],\"runs\":[]}")) && !kwrok::load_automations(app,path) &&
        app.flow.readonly && app.flows.len==0 && !kwrok::poll_automations(app,0,1770000000),"discard partial loads");
    check_flow(write_file(path,str(prefix,"],\"runs\":[],\"items\":[]}")) && !kwrok::load_automations(app,path),"duplicate JSON key");
    check_flow(write_file(path,"{\"version\":1,\"revision\":9223372036854775807,\"items\":[],\"runs\":[]}") &&
        !kwrok::load_automations(app,path) && !kwrok::save_automations(app),"no revision overflow");
    check_flow(!kwrok::flow_stamp_valid(202602290915) && kwrok::flow_stamp_valid(202402290915) &&
        !kwrok::flow_stamp_valid(202612142405),"invalid local time");
    write_stdout("PASS stale file, duplicate keys, partial config, revision overflow and date validation\n");
}

fn test_git_preview(root:const u8[:],repo:const u8[:]) {
    var report:u8[>..]=[];
    var err:u8[>..]=[];
    check_flow(!kwrok::flow_git_report(root,kwrok::FLOW_DIFF,report),"not a repository");
    check_flow(kwrok::run_cmd_sync(["/usr/bin/git","add","report.txt"],repo,report,err)==0 &&
        write_file(str(repo,"/report.txt"),"new text\n"),"staged plus working edits");
    check_flow(kwrok::flow_git_report(repo,kwrok::FLOW_DIFF,report) && kwrok::str_contains_ci(report,"[index]") &&
        kwrok::str_contains_ci(report,"+-") && kwrok::str_contains_ci(report,"1 +"),"staged and unstaged stats");
    for i in 0..90 {
        let name=str(repo,"/automation-utf8-长文件名-git-output-preview-test-case-",i,".txt");
        check_flow(write_file(name,"large\n"),"large status fixture");
    }
    check_flow(kwrok::flow_git_report(repo,kwrok::FLOW_STATUS,report) && report.len<=4096 &&
        kgpui::valid_utf8(report) && kwrok::str_contains_ci(report,"…"),"bounded Git process output");
    var raw:u8[>..]=[];
    raw.push(255);
    for _ in 0..2000 { raw.append("测试"); }
    report.clear();
    kwrok::flow_preview(raw,4096,report);
    check_flow(kgpui::valid_utf8(report) && report.len<=4096 && kwrok::str_contains_ci(report,"…"),"bounded UTF-8 result");
    write_stdout("PASS real staged and working changes, invalid repository, UTF-8 preview truncation\n");
}

fn test_form() {
    var app=kwrok::AppState {top_view:kwrok::TopView.Automations,..};
    var tree=kgpui::Tree {..};
    app.worktrees.push(kwrok::WorktreeInfo {id:1,path:app.put_txt("/a"),..});
    app.worktrees.push(kwrok::WorktreeInfo {id:2,path:app.put_txt("/b"),..});
    app.active_worktree_id=1;
    kwrok::flow_edit(app,-1);
    let tab=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Tab") as i32,down:true,..};
    let back=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Tab") as i32,mods:gfx::MOD_SHIFT,down:true,..};
    let esc=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Escape") as i32,down:true,..};
    let down=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Down") as i32,down:true,..};
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,..};
    check_flow(kwrok::flow_events(app,tree,[tab],0) && app.active_editor_id==kwrok::ED_FLOW_TIME,"skip hidden prompt");
    check_flow(kwrok::flow_events(app,tree,[back],0) && app.active_editor_id==kwrok::ED_FLOW_NAME,"reverse tab");
    let _=kwrok::flow_action(app,kwrok::FLOW_KIND+2,0);
    check_flow(kwrok::flow_events(app,tree,[tab],0) && app.active_editor_id==kwrok::ED_FLOW_PROMPT,"focus prompt");
    let _=kwrok::flow_action(app,kwrok::FLOW_TARGET,0);
    check_flow(kwrok::flow_events(app,tree,[down,enter],0) && kwrok::flow_workspace(app,app.flow.draft)==1 && app.active_worktree_id==1,"change target without switching workbench");
    let _=kwrok::flow_action(app,kwrok::FLOW_DAY,0);
    check_flow(kwrok::flow_events(app,tree,[down,esc],0) && app.flow.draft.weekday==1 && app.flow.menu==0 && app.flow.editing,"dismiss menu");
    check_flow(kwrok::flow_events(app,tree,[esc],0) && !app.flow.editing && app.active_editor_id==kwrok::ED_NONE,"escape editor");
    write_stdout("PASS form focus, keyboard navigation, menu dismissal and worktree selection\n");
}
