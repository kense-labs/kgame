import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kgame from "..";

fn check_flow(ok:bool,msg:const u8[:]) {
    if !ok { abort(msg); }
}
extern fn duplicate_flow_fd(fd:i32) -> i32 = "dup";
fn main() {
    let argv=args();
    if argv.len==4 && argv[1]=="--cli" && argv[2]=="automation" && argv[3]=="tick" {
        exit(kgame::run_cli(2));
    }
    kgame::init_editors();
    test_form();
    test_provider_choices();
    test_flow_library();
    let root=str("/tmp/kgame_flow_",time_ns(),"_",getpid());
    let repo=str(root,"/repo");
    let file=str(root,"/automations.json");
    check_flow(make_dir(root) && make_dir(repo),"fixture");
    test_flow_editor(root,repo);
    test_game_flows(root,repo);
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    check_flow(kgame::run_cmd_sync(["/usr/bin/git","init","-b","main"],repo,out,err)==0 && write_file(str(repo,"/report.txt"),"data\n"),"git fixture");
    test_flow_draft(root,repo);
    var app=kgame::AppState {..};
    app.worktrees.push(kgame::WorktreeInfo {id:1,path:app.put_txt(repo),..});
    app.active_worktree_id=1;
    app.active_editor_id=kgame::ED_COMPOSER;
    app.pty_focused=true;
    check_flow(kgame::load_automations(app,file),"new file");
    check_flow(kgame::handle_action(app,kgame::ACT_NAV_AUTOMATIONS,0) && app.active_editor_id==kgame::ED_NONE && !app.pty_focused,"clear hidden focus");
    check_flow(kgame::flow_parse_time("23:59")==2359 && kgame::flow_parse_time("00:02")==2 &&
        kgame::flow_parse_time("09:60")<0 && kgame::flow_parse_time("12:0x")<0,"clock inputs");
    let c=kgame::flow_clock(1770000000);
    check_flow(c.stamp>202601010000 && c.stamp<202603010000 && c.weekday>=0 && c.weekday<7,"civil time");
    var a=kgame::Automation {id:17,name:app.put_txt("日报"),dir:app.worktrees[0].path,hm:913,enabled:true,..};
    let mon=kgame::FlowClock {202612140913,1};
    let sat=kgame::FlowClock {202612190913,6};
    check_flow(kgame::flow_due(a,mon) && kgame::flow_due(a,sat),"daily");
    var midnight=a;
    midnight.hm=0;
    midnight.last=202612312359;
    let next_day=kgame::FlowClock {202701010000,5};
    check_flow(kgame::flow_due(midnight,next_day) && !kgame::flow_due(midnight,kgame::FlowClock {202701010001,5}),
        "midnight year rollover must not catch up a missed minute");
    midnight.last=next_day.stamp;
    check_flow(!kgame::flow_due(midnight,next_day) && kgame::flow_due(midnight,kgame::FlowClock {202701020000,6}),
        "midnight deduplication suppressed the next day");
    a.cadence=2;
    check_flow(kgame::flow_due(a,mon) && !kgame::flow_due(a,sat),"weekdays");
    a.cadence=3;
    a.weekday=6;
    check_flow(!kgame::flow_due(a,mon) && kgame::flow_due(a,sat),"weekly");
    a.cadence=0;
    a.hm=c.stamp%100;
    a.enabled=false;
    app.flows.push(a);
    check_flow(!kgame::poll_automations(app,0,1770000000) && app.flow_runs.len==0,"paused");
    app.flows[0].enabled=true;
    app.flow.checked= -1;
    check_flow(kgame::poll_automations(app,0,1770000000),"scheduled local job");
    check_flow(!kgame::flow_start(app,0,c,true,0),"no overlap");
    kgame::stop_automations(app);
    check_flow(app.flow_runs.len==1 && app.flow_runs[0].ok && kgame::str_contains_ci(app.txt(app.flow_runs[0].detail),"report.txt"),"real Git result");
    check_flow(kgame::load_automations(app,file) && app.flow_runs.len==1 && app.flows.len==1 &&
        !kgame::poll_automations(app,1,1770000000) && app.flow_runs.len==1,"no restart double run");
    var other=kgame::AppState {..};
    check_flow(kgame::load_automations(other,file),"second window");
    check_flow(kgame::handle_action(app,kgame::FLOW_MORE,2) && kgame::handle_action(app,kgame::FLOW_CHOOSE+2,2) &&
        !app.flows[0].enabled && app.flow.menu==0 && kgame::load_automations(app,file) && !app.flows[0].enabled,
        "pause from row menu survives reload");
    check_flow(kgame::handle_action(app,kgame::FLOW_MORE,2) && kgame::handle_action(app,kgame::FLOW_CHOOSE+2,2) &&
        app.flows[0].enabled && app.flow.menu==0 && app.flow_runs.len==1,"resume does not start a job");
    check_flow(kgame::handle_action(app,kgame::FLOW_MORE,2) && kgame::handle_action(app,kgame::FLOW_CHOOSE+1,2) &&
        app.flow.menu==0 && app.flow_runs.len==2,"manual run from row menu");
    kgame::stop_automations(app);
    check_flow(!kgame::save_automations(other),"reject stale writer");
    write_stdout("PASS local clock, schedules, pause, Git, overlap, cold restart and stale windows\n");
    test_claims(root,repo);
    test_storage(root,repo);
    test_git_preview(root,repo);

    app.kar_store_dir=app.put_txt(str(root,"/store"));
    let exe=str(root,"/codex");
    // Unattended runs must not prompt for or silently grant edit access.
    let mock=str("#!/bin/sh\n",
        "[ \"$#\" -eq 8 ] && [ \"$1\" = exec ] && [ \"$2\" = --sandbox ] && [ \"$3\" = read-only ] || exit 2\n",
        "[ \"$4\" = --model ] && [ \"$5\" = fake ] && [ \"$6\" = --json ] && [ \"$7\" = -- ] && [ \"$8\" = summary ] || exit 3\n",
        "printf '%s\\n' '{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"offline-result\"}}'\n");
    check_flow(write_file(exe,mock) && chmod(exe,448),"offline fixture");
    test_scheduled_login(root,repo,exe);
    test_cli_tick(root,repo,argv[0]);
    test_cli_timeout(root,repo);
    app.runtimes.push(kgame::DetectedRuntime {backend_id:7,available:true,bin_path:app.put_txt(exe),cli_status:kgame::CliStatus.SignedIn,..});
    app.provider_cfg.models[7]=app.put_txt("fake");
    app.flows[0].kind=kgame::FLOW_AGENT;
    app.flows[0].backend=7;
    app.flows[0].model=app.put_txt("fake");
    app.flows[0].prompt=app.put_txt("  /sh test");
    check_flow(!kgame::flow_start(app,0,c,true,3) && app.sessions.len==0,"reject slash command");
    app.flows[0].prompt=app.put_txt("summary");
    check_flow(kgame::flow_start(app,0,c,true,4) && app.streams.len==1,"start offline agent");
    check_flow(kgame::load_automations(other,file) && other.flow.observing && other.flow_runs[2].pending &&
        other.flow_runs[2].chat.len>0 && !kgame::save_automations(other),"do not interrupt another instance's agent run");
    for i in 0..150 {
        let _=kgame::poll_ai_stream(app,5+i);
        let _=kgame::poll_automations(app,5+i,-1);
        if app.streams.len==0 { break; }
        sleep_ms(10);
    }
    check_flow(app.flow_runs.len==3 && app.flow_runs[2].ok && app.flow_runs[2].chat.len>0 &&
        kgame::str_eq(app.txt(app.messages[app.messages.len-1].body),"offline-result") && app.top_view==kgame::TopView.Automations,"isolated run chat");
    check_flow(kgame::poll_automations(other,6000,1770000000) && !other.flow.observing && other.flow_runs[2].ok,"observer sees completion");
    app.flows[0].dir=app.put_txt(str(root,"/missing"));
    check_flow(kgame::flow_start(app,0,c,true,7) && !app.flow_runs[3].ok && app.sessions.len==1,"missing target never falls back");
    check_flow(write_file(file,"{invalid") && !kgame::load_automations(app,file) && !kgame::save_automations(app),"preserve corrupt file");
    write_stdout("PASS offline model, slash rejection, missing target and invalid storage\n");
}

fn test_cli_tick(root:const u8[:],repo:const u8[:],binary:const u8[:]) {
    var exe:u8[>..]=[];
    var dir:u8[>..]=[];
    check_flow(realpath(binary,exe) && realpath(repo,dir),"absolute tick fixture paths");
    let home=str(root,"/tick-home");
    let config=str(home,"/.kwrok");
    let store=str(home,"/Kar");
    let file=str(config,"/automations.json");
    let cli=str(home,"/.local/bin/codex");
    check_flow(make_dir(home) && make_dir(config) && make_dir(str(home,"/.local")) &&
        make_dir(str(home,"/.local/bin")) && chmod(str(home,"/.local/bin"),448),"isolated CLI home");
    let reply=str("#!/bin/sh\n",
        "if [ \"$1\" = login ] && [ \"$2\" = status ]; then exit 0; fi\n",
        "[ \"$#\" -eq 8 ] && [ \"$1\" = exec ] && [ \"$2\" = --sandbox ] && [ \"$3\" = read-only ] || exit 2\n",
        "[ \"$4\" = --model ] && [ \"$5\" = fake ] && [ \"$6\" = --json ] && [ \"$7\" = -- ] || exit 3\n",
        "[ \"$8\" = summary ] || [ \"$8\" = '[Event file_change] summary' ] || exit 4\n",
        "printf '%s\\n' '{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"background-result\"}}'\n");
    check_flow(write_file(cli,reply) && chmod(cli,448) &&
        write_file(str(config,"/projects.json"),str("[\"",dir,"\"]")) &&
        write_file(str(config,"/providers.json"),str("{\"active_backend\":7,\"active_model\":\"fake\",\"ollama_url\":\"file://",home,"/offline\"}")) &&
        write_file(str(config,"/event_rules.json"),str("{\"version\":1,\"rules\":[{\"id\":31,\"name\":\"Watch\",",
            "\"dir\":\"",dir,"\",\"trigger\":2,\"target_path\":\"report.txt\",\"kind\":2,\"backend\":7,",
            "\"model\":\"fake\",\"enabled\":true,\"prompt\":\"summary\",\"last_marker\":\"before\"}]}")),
        "offline CLI and event settings");
    var app=kgame::AppState {..};
    check_flow(kgame::load_automations(app,file),"headless schedule store");
    let path=app.put_txt(dir);
    let name=app.put_txt("Background");
    let c=kgame::flow_now();
    // The subprocess may enter the following minute during startup. Each
    // pair must run at most once, even across two separate tick processes.
    for j in 0..2 {
        let minute=(c.stamp%100+j)%60;
        app.flows.push(kgame::Automation {id:10+j,name:name,dir:path,cadence:0,hm:minute,enabled:true,..});
        app.flows.push(kgame::Automation {id:20+j,name:name,dir:path,kind:kgame::FLOW_AGENT,
            prompt:app.put_txt("summary"),backend:7,model:app.put_txt("fake"),cadence:0,hm:minute,enabled:true,..});
    }
    for i in kgame::FLOW_LIMIT {
        app.flow_runs.push(kgame::FlowRun {id:100+i,stamp:c.stamp,name:name,dir:path,ok:true,..});
    }
    check_flow(kgame::save_automations(app),"seed a full history");
    for _ in 0..2 {
        var out:u8[>..]=[];
        var err:u8[>..]=[];
        let code=kgame::run_cmd_sync(["/usr/bin/env","-i","PATH=/usr/bin:/bin:/usr/sbin:/sbin",str("HOME=",home),
            str("KAR_CHAT_DIR=",store),str("TMPDIR=",home),"GIT_CONFIG_GLOBAL=/dev/null","GIT_CONFIG_NOSYSTEM=1",
            "GIT_TERMINAL_PROMPT=0",exe,"--cli","automation","tick"],dir,out,err,20000);
        check_flow(code==0 && kgame::str_contains_ci(out,"tick complete") && kgame::load_automations(app,file) &&
            app.flow_runs.len==kgame::FLOW_LIMIT && !app.flow.observing,str("headless tick completion: ",out," ",err));
        var git=0;
        var agents=0;
        var events=0;
        for i in app.flow_runs.len {
            let r=app.flow_runs[i];
            check_flow(!r.pending && r.ok,str("unfinished tick result: ",app.txt(r.detail)));
            if r.id>=100 && r.id<100+kgame::FLOW_LIMIT { continue; }
            for j in 0..i { check_flow(app.flow_runs[j].id!=r.id,"tick replayed a scheduled minute"); }
            if r.id==10 || r.id==11 {
                git++;
                check_flow(kgame::str_contains_ci(app.txt(r.detail),"report.txt"),"Git job exited before result");
            } else {
                if r.id==20 || r.id==21 { agents++; } else { events++; }
                var turn:u8[>..]=[];
                check_flow(r.chat.len>0 && read_file(str(store,"/k-v1/",app.txt(r.chat),"/1"),turn) &&
                    kgame::str_contains_ci(turn,"background-result"),"headless model result missing");
            }
        }
        check_flow(git>0 && agents==git && events==1,"lost or replayed scheduled/event job");
    }
    write_stdout("PASS separate offline CLI ticks, Git and agent completion, event deduplication and bounded history\n");
}

fn test_cli_timeout(root:const u8[:],repo:const u8[:]) {
    let file=str(root,"/timeout.json");
    let exe=str(root,"/slow/codex");
    var app=kgame::AppState {..};
    app.zh_locale=false;
    check_flow(make_dir(str(root,"/slow")) && write_file(exe,"#!/bin/sh\nexec /bin/sleep 2\n") &&
        chmod(exe,448) && kgame::load_automations(app,file),"bounded headless job");
    app.kar_store_dir=app.put_txt(str(root,"/timeout-store"));
    let dir=app.put_txt(repo);
    app.worktrees.push(kgame::WorktreeInfo {id:1,path:dir,..});
    app.runtimes.push(kgame::DetectedRuntime {backend_id:7,available:true,bin_path:app.put_txt(exe),
        cli_status:kgame::CliStatus.SignedIn,..});
    app.provider_cfg.models[7]=app.put_txt("fake");
    let seconds=1770000000;
    let c=kgame::flow_clock(seconds);
    app.flows.push(kgame::Automation {id:11,name:app.put_txt("Slow"),dir:dir,kind:kgame::FLOW_AGENT,
        prompt:app.put_txt("summary"),backend:7,model:app.provider_cfg.models[7],cadence:0,hm:c.stamp%100,enabled:true,..});
    let _,ok=kgame::flow_cli_tick(app,seconds,0);
    check_flow(!ok && app.streams.len==0 && app.flow.run_lock<0 && kgame::load_automations(app,file) &&
        app.flow_runs.len==1 && !app.flow_runs[0].pending && !app.flow_runs[0].ok &&
        kgame::str_contains_ci(app.txt(app.flow_runs[0].detail),"timed out") && !kgame::flow_due(app.flows[0],c),
        "headless timeout left a worker or replayable claim");
    write_stdout("PASS headless deadline stops its own task and persists failure\n");
}

fn test_scheduled_login(root:const u8[:],repo:const u8[:],exe:const u8[:]) {
    let seconds=1770000059;
    let c=kgame::flow_clock(seconds);
    for mode in 0..6 {
        var a=kgame::AppState {..};
        a.zh_locale=false;
        let path=str(root,"/checking-",mode,".json");
        check_flow(kgame::load_automations(a,path),"CLI schedule store");
        a.kar_store_dir=a.put_txt(str(root,"/scheduled-store"));
        let dir=a.put_txt(repo);
        a.worktrees.push(kgame::WorktreeInfo {id:1,path:dir,..});
        a.runtimes.push(kgame::DetectedRuntime {backend_id:7,bin_path:a.put_txt(exe),cli_status:kgame::CliStatus.Checking,..});
        a.provider_cfg.models[7]=a.put_txt("fake");
        a.flows.push(kgame::Automation {id:31,name:a.put_txt("Scheduled"),dir:dir,kind:kgame::FLOW_AGENT,
            prompt:a.put_txt("summary"),backend:7,model:a.provider_cfg.models[7],cadence:0,hm:c.stamp%100,enabled:true,..});
        if mode==0 {
            a.runtimes.push(kgame::DetectedRuntime {backend_id:6,cli_status:kgame::CliStatus.SignedOut,..});
            a.flows.push(kgame::Automation {id:32,name:a.put_txt("Expired"),dir:dir,kind:kgame::FLOW_AGENT,
                prompt:a.put_txt("summary"),backend:6,model:a.put_txt("other"),cadence:0,hm:c.stamp%100,enabled:true,..});
        }
        check_flow(kgame::poll_automations(a,100,seconds) && a.flow_runs[0].pending &&
            a.flow_runs[0].check_until>100 && a.flows[0].last==c.stamp && a.sessions.len==0 &&
            !kgame::flow_start(a,0,c,true,101),"cold-start CLI did not reserve just one scheduled slot");
        if mode==0 {
            check_flow(a.flow_runs.len==2 && !a.flow_runs[1].pending && !a.flow_runs[1].ok &&
                kgame::str_contains_ci(a.txt(a.flow_runs[1].detail),"expired"),"different CLI blocked or missing expiry reason");
            a.runtimes[0].cli_status=kgame::CliStatus.SignedIn;
            a.runtimes[0].available=true;
            check_flow(kgame::poll_automations(a,1500,seconds+2) && a.streams.len==1 &&
                a.flow_runs[0].sid==a.sessions[0].id && a.flow_runs[1].sid<0 &&
                a.streams[0].backend==7 && a.txt(a.streams[0].model_name)=="fake",
                "delayed CLI run crossed providers or lost its original slot at the minute boundary");
            for i in 0..200 {
                let _=kgame::poll_ai_stream(a,1600+i);
                let _=kgame::poll_automations(a,1600+i,-1);
                if a.streams.len==0 { break; }
                sleep_ms(5);
            }
            check_flow(a.flow_runs[0].ok && !a.flow_runs[0].pending && a.flow_runs[0].check_until==0 &&
                !a.flow.live_agent && a.sessions.len==1,"deferred CLI failed to finish once");
        } else if mode==5 {
            // Simulate losing the process before a status result. The saved
            // claim must survive without launching on another app instance.
            kgame::flow_unlock(a.flow.run_lock);
            a.flow.run_lock= -1;
            var reopened=kgame::AppState {..};
            check_flow(kgame::load_automations(reopened,path) && !reopened.flow_runs[0].pending &&
                !kgame::poll_automations(reopened,500,seconds) && reopened.flow_runs.len==1 &&
                reopened.sessions.len==0,"crash replayed a waiting CLI turn");
            continue;
        } else {
            if mode==1 { a.runtimes[0].cli_status=kgame::CliStatus.Failed; }
            if mode==2 { a.flows[0].enabled=false; }
            if mode==3 { kgame::stop_automations(a); }
            else { let _=kgame::poll_automations(a,if mode==4 { 100+kgame::CLI_CHECK_MS } else { 102 },seconds); }
            let reason=if mode==1 { "check failed" } else if mode==2 { "paused" }
                else if mode==3 { "Closed" } else { "timed out" };
            check_flow(!a.flow_runs[0].ok && !a.flow_runs[0].pending && a.flow_runs[0].check_until==0 &&
                kgame::str_contains_ci(a.txt(a.flow_runs[0].detail),reason) &&
                a.sessions.len==0 && a.flow.run_lock<0,"unavailable CLI ran or lost its failure reason");
        }
        kgame::stop_automations(a);
    }
    write_stdout("PASS scheduled CLI cold start, expiry, bounded wait, cancellation and crash deduplication\n");
}
fn test_claims(root:const u8[:],repo:const u8[:]) {
    let file=str(root,"/claims.json");
    var app=kgame::AppState {..};
    check_flow(kgame::load_automations(app,file),"new claim store");
    let c=kgame::flow_clock(1770000000);
    let dir=app.put_txt(repo);
    let name=app.put_txt("Test");
    app.worktrees.push(kgame::WorktreeInfo {id:1,path:dir,..});
    app.flows.push(kgame::Automation {id:1,name:name,dir:dir,cadence:0,hm:c.stamp%100,enabled:true,..});
    app.flows.push(kgame::Automation {id:2,name:name,dir:dir,..});
    check_flow(kgame::save_automations(app) && (stat_mode(file,false)&511)==384,"private storage");
    let lock=kgame::kar_lock_dir(root);
    check_flow(lock>=0 && !kgame::poll_automations(app,100,1770000000) && app.flow_runs.len==0 && app.flows[0].last==0,"failed claim rollback");
    kgame::flow_unlock(lock);
    check_flow(kgame::poll_automations(app,1100,1770000001) && app.flow_runs.len==1 && app.flow_runs[0].pending,"retry within minute");
    check_flow(!kgame::load_automations(app,file),"do not drop live jobs on reload");
    for i in 1..kgame::FLOW_LIMIT {
        app.flow_runs.push(kgame::FlowRun {id:100+i,stamp:c.stamp,name:name,dir:dir,ok:true,..});
    }
    app.flow.detail=1;
    let held=kgame::kar_lock_dir(root);
    // Like the Git worker between fork and exec, keep a reference to the
    // same open file description until the next claim has been persisted.
    let inherited=duplicate_flow_fd(held);
    check_flow(inherited>=0,"duplicate directory lock");
    check_flow(held>=0 && !kgame::flow_start(app,1,c,true,1200) && app.flow_runs.len==kgame::FLOW_LIMIT &&
        app.flow_runs[0].pending && app.flow_runs[1].id==101 && app.flow.detail==1,"full history rollback");
    kgame::flow_unlock(held);
    check_flow(kgame::flow_start(app,1,c,true,1300) && app.flow_runs.len==kgame::FLOW_LIMIT && app.flow_runs[0].pending &&
        app.flow_runs[1].id==102 && app.flow.detail<0,"evict completed rows only");
    let _=kgame::kar_c_close(inherited);
    let held_result=kgame::kar_lock_dir(root);
    check_flow(held_result>=0,"hold storage during completion");
    for i in 0..200 {
        let _=kgame::poll_automations(app,1400+i,-1);
        if app.flow_jobs.len==0 { break; }
        sleep_ms(10);
    }
    check_flow(app.flow_jobs.len==0 && app.flow.write_pending && app.flow_runs[0].ok &&
        app.flow_runs[kgame::FLOW_LIMIT-1].ok,"keep both results during contention");
    kgame::flow_unlock(held_result);
    let _=kgame::poll_automations(app,4000,-1);
    check_flow(!app.flow.write_pending && app.flow.run_lock<0 && kgame::load_automations(app,file) &&
        app.flow_runs[0].ok && app.flow_runs[kgame::FLOW_LIMIT-1].ok,"retry completed results");
    let next=kgame::flow_clock(1770003600);
    check_flow(kgame::flow_start(app,0,next,true,5000),"manual same-minute claim");
    kgame::stop_automations(app);
    check_flow(kgame::load_automations(app,file) && !kgame::poll_automations(app,6000,1770003600),"manual slot not repeated after restart");
    let child=str(repo,"/removed-tree");
    check_flow(make_dir(child),"empty subdirectory");
    app.worktrees[0].path=app.put_txt(child);
    app.flows[0].dir=app.worktrees[0].path;
    check_flow(kgame::flow_start(app,0,next,true,7000) && app.flow_jobs.len==0 &&
        !app.flow_runs[kgame::FLOW_LIMIT-1].ok,"missing repository must not inspect its parent");
    write_stdout("PASS concurrent jobs, bounded history, retrying locked claims and results, manual slot deduplication\n");
}

fn test_storage(root:const u8[:],repo:const u8[:]) {
    var app=kgame::AppState {..};
    let path=str(root,"/storage.json");
    let record=str("{\"id\":1,\"name\":\"test\",\"dir\":\"",repo,"\",\"kind\":0,\"backend\":0,\"cadence\":1,\"weekday\":1,\"hm\":915,\"last\":0,\"enabled\":1}");
    let prefix=str("{\"version\":1,\"revision\":1,\"items\":[",record);
    let data=str(prefix,"],\"runs\":[]}");
    check_flow(write_file(path,data) && kgame::load_automations(app,path),"valid fixture");
    check_flow(write_file(path,str(data,"\n")) && !kgame::save_automations(app),"same revision external change");
    check_flow(write_file(path,str(prefix,",",record,"],\"runs\":[]}")) && !kgame::load_automations(app,path) &&
        app.flow.readonly && app.flows.len==0 && !kgame::poll_automations(app,0,1770000000),"discard partial loads");
    check_flow(write_file(path,str(prefix,"],\"runs\":[],\"items\":[]}")) && !kgame::load_automations(app,path),"duplicate JSON key");
    check_flow(write_file(path,"{\"version\":1,\"revision\":9223372036854775807,\"items\":[],\"runs\":[]}") &&
        !kgame::load_automations(app,path) && !kgame::save_automations(app),"no revision overflow");
    check_flow(!kgame::flow_stamp_valid(202602290915) && kgame::flow_stamp_valid(202402290915) &&
        !kgame::flow_stamp_valid(202612142405),"invalid local time");
    write_stdout("PASS stale file, duplicate keys, partial config, revision overflow and date validation\n");
}

fn test_git_preview(root:const u8[:],repo:const u8[:]) {
    var report:u8[>..]=[];
    var err:u8[>..]=[];
    check_flow(!kgame::flow_git_report(root,kgame::FLOW_DIFF,report),"not a repository");
    check_flow(kgame::run_cmd_sync(["/usr/bin/git","add","report.txt"],repo,report,err)==0 &&
        write_file(str(repo,"/report.txt"),"new text\n"),"staged plus working edits");
    check_flow(kgame::flow_git_report(repo,kgame::FLOW_DIFF,report) && kgame::str_contains_ci(report,"[index]") &&
        kgame::str_contains_ci(report,"+-") && kgame::str_contains_ci(report,"1 +"),"staged and unstaged stats");
    for i in 0..90 {
        let name=str(repo,"/automation-utf8-长文件名-git-output-preview-test-case-",i,".txt");
        check_flow(write_file(name,"large\n"),"large status fixture");
    }
    check_flow(kgame::flow_git_report(repo,kgame::FLOW_STATUS,report) && report.len<=4096 &&
        kgpui::valid_utf8(report) && kgame::str_contains_ci(report,"…"),"bounded Git process output");
    var raw:u8[>..]=[];
    raw.push(255);
    for _ in 0..2000 { raw.append("测试"); }
    report.clear();
    kgame::flow_preview(raw,4096,report);
    check_flow(kgpui::valid_utf8(report) && report.len<=4096 && kgame::str_contains_ci(report,"…"),"bounded UTF-8 result");
    write_stdout("PASS real staged and working changes, invalid repository, UTF-8 preview truncation\n");
}

fn test_form() {
    var app=kgame::AppState {top_view:kgame::TopView.Automations,..};
    var tree=kgpui::Tree {..};
    app.worktrees.push(kgame::WorktreeInfo {id:1,path:app.put_txt("/a"),..});
    app.worktrees.push(kgame::WorktreeInfo {id:2,path:app.put_txt("/b"),..});
    app.active_worktree_id=1;
    kgame::flow_edit(app,-1);
    let tab=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Tab") as i32,down:true,..};
    let back=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Tab") as i32,mods:gfx::MOD_SHIFT,down:true,..};
    let esc=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Escape") as i32,down:true,..};
    let down=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Down") as i32,down:true,..};
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,..};
    check_flow(kgame::flow_events(app,tree,[tab],0) && app.active_editor_id==kgame::ED_FLOW_TIME,"skip hidden prompt");
    check_flow(kgame::flow_events(app,tree,[back],0) && app.active_editor_id==kgame::ED_FLOW_NAME,"reverse tab");
    let _=kgame::flow_action(app,kgame::FLOW_KIND+2,0);
    check_flow(kgame::flow_events(app,tree,[tab],0) && app.active_editor_id==kgame::ED_FLOW_PROMPT,"focus prompt");
    let _=kgame::flow_action(app,kgame::FLOW_TARGET,0);
    check_flow(kgame::flow_events(app,tree,[down,enter],0) && kgame::flow_workspace(app,app.flow.draft)==1 && app.active_worktree_id==1,"change target without switching workbench");
    let _=kgame::flow_action(app,kgame::FLOW_DAY,0);
    check_flow(kgame::flow_events(app,tree,[down,esc],0) && app.flow.draft.weekday==1 && app.flow.menu==0 && app.flow.editing,"dismiss menu");
    check_flow(kgame::flow_events(app,tree,[esc],0) && !app.flow.editing && app.active_editor_id==kgame::ED_NONE,"escape editor");
    app.flows.push(kgame::Automation {id:9,name:app.put_txt("Saved"),dir:app.worktrees[0].path,..});
    kgame::flow_edit(app,0);
    check_flow(kgame::flow_events(app,tree,[tab],1) && kgame::ed_flow_time.select_range(5,0) &&
        kgame::ed_flow_time.insert_text("10:15") && kgame::ed_flow_time.select_range(5,3) &&
        kgame::flow_action(app,kgame::FLOW_DELETE,2) && app.flow.deleting==0 && app.active_editor_id==kgame::ED_NONE,
        "prepare pending deletion with an unsaved time");
    app.flow_runs.push(kgame::FlowRun {id:9,pending:true,..});
    check_flow(kgame::flow_action(app,kgame::FLOW_CONFIRM,3) && app.flow.deleting==0 && app.flows.len==1,
        "a schedule started while confirmation was open, deletion must be blocked");
    check_flow(kgame::flow_events(app,tree,[esc],4) && app.flow.deleting<0 && app.flow.editing &&
        app.active_editor_id==kgame::ED_FLOW_TIME && app.flow_reveal==9200+kgame::ED_FLOW_TIME &&
        kgame::ed_flow_time.text=="10:15" && kgame::ed_flow_time.selection.anchor==5 &&
        kgame::ed_flow_time.selection.cursor==3 && app.flows[0].hm==900,
        "cancel deletion must restore the focused field, selection and unsaved draft");
    check_flow(kgame::flow_events(app,tree,[esc],5) && !app.flow.editing && app.flows[0].hm==900,
        "cancel editing changed the stored schedule");
    write_stdout("PASS form focus, keyboard navigation, menu dismissal and worktree selection\n");
}

fn test_provider_choices() {
    var app=kgame::AppState {reduced_motion:true,top_view:kgame::TopView.Automations,viewport_w:820,viewport_h:720,..};
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    var state=kgpui::State {..};
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,..};
    let up=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Up") as i32,down:true,..};
    let down=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Down") as i32,down:true,..};
    let choose=kgame::FLOW_MODEL_CHOOSE;
    let menu=kgame::FLOW_PROVIDER;
    app.runtimes.push(kgame::DetectedRuntime {backend_id:0,available:false,..});
    app.runtimes.push(kgame::DetectedRuntime {backend_id:1,available:false,..});
    app.runtimes.push(kgame::DetectedRuntime {backend_id:3,available:false,..});
    app.runtimes.push(kgame::DetectedRuntime {backend_id:7,available:true,cli_status:kgame::CliStatus.SignedIn,..});
    check_flow(kgame::flow_action(app,kgame::FLOW_TEMPLATE+kgame::FLOW_AGENT,0) && app.flow.draft.model.len==0,
        "unconfigured default or inferred CLI model");
    check_flow(kgame::flow_action(app,kgame::FLOW_SAVE,1) && app.flow.invalid==menu && app.flow_reveal==9511 &&
        app.flow.editing && app.flows.len==0,"missing model must block confirmation");
    check_flow(kgame::flow_action(app,menu,2) && kgame::flow_options(app)==0 && kgame::flow_selected(app)== -1 &&
        kgame::flow_events(app,tree,[enter],3) && app.top_view==kgame::TopView.Settings &&
        app.settings_section==kgame::SettingsSection.Providers,"empty list sends Enter to model settings");
    check_flow(kgame::settings_action(app,kgame::SET_CLOSE,4) && app.top_view==kgame::TopView.Automations &&
        app.flow.editing && kgame::ed_flow_prompt.text.len>0,"setup lost automation draft");

    app.runtimes[1].available=true;
    app.runtimes[2].available=true;
    app.flow.anchor=kgpui::Rect {100,200,350,36};
    app.motion.cur_flow_pop=1;
    check_flow(kgame::flow_action(app,menu,5) && kgame::flow_options(app)==2 && kgame::flow_selected(app)== -1 &&
        !kgame::handle_action(app,choose+7,5) && !kgame::handle_action(app,kgame::FLOW_CHOOSE,5),
        "sparse provider list accepted a hidden backend or positional action");
    kgame::paint_clear();
    kgame::reset_frame_uids();
    let vp=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    check_flow(els.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        kgame::flow_menu(u,root,app,kgame::dark_theme());
        let _=u.measure_elements() { text,size => kgpui::Size { text.len*7,20 } };
    },"mount automation providers");
    var highlights=0;
    for rec in els.records {
        let el=rec.element;
        if el.action!=choose+1 && el.action!=choose+3 { continue; }
        check_flow(el.aria.selected==0 && !el.has_hover,"duplicate highlights or false checkmark");
        if el.background.first.alpha>0 { highlights++; }
    }
    check_flow(highlights==1 && kgame::str_contains_ci(els.bytes,"DeepSeek Chat") &&
        !kgame::str_contains_ci(els.bytes,"deepseek-chat") && !kgame::str_contains_ci(els.bytes,"Anthropic") &&
        !kgame::str_contains_ci(els.bytes,"Codex CLI"),"provider labels or menu highlight");
    let row=kgame::element_rect(tree,kgame::flow_option_id(menu,3));
    let move=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:row.x+12,y:row.y+16,..};
    let click=els.element_action(tree,tree.hit_target(kgpui::Point {move.x,move.y}));
    check_flow(row.h==52 && click==choose+3 && kgame::flow_events(app,tree,[move],6) && app.flow.cursor==1,
        "pointer should target actual backend");
    check_flow(kgame::flow_events(app,tree,[up,move,enter],7) && app.flow.draft.backend==1 &&
        app.txt(app.flow.draft.model)=="gpt-4.1" && app.flow.invalid==kgame::ED_NONE,
        "stationary pointer overrode keyboard or display label replaced ID");
    check_flow(kgame::flow_action(app,menu,8) && kgame::flow_selected(app)==0 && kgame::handle_action(app,click,8) &&
        app.flow.draft.backend==3 && app.txt(app.flow.draft.model)=="deepseek-chat","select sparse provider by click");
    kgame::editor_set(kgame::ED_FLOW_FILTER,"DeepSeek Chat");
    check_flow(kgame::flow_matches(app,app.flow.draft),"find automation by model label");
    kgame::flow_clear_filter(app);

    check_flow(kgame::flow_action(app,menu,9) && app.flow.cursor==1,"reopen selected provider");
    app.runtimes[2].available=false;
    app.provider_cfg.models[7]=app.put_txt("local-model");
    let _=kgame::handle_action(app,click,10);
    check_flow(app.flow.menu==0 && app.flow.draft.backend==3 && app.txt(app.flow.draft.model)=="deepseek-chat" &&
        kgame::flow_action(app,kgame::FLOW_SAVE,11) && app.flow.invalid==menu,"removed provider rerouted or saved");
    check_flow(kgame::flow_action(app,menu,12) && kgame::flow_selected(app)== -1 &&
        kgame::flow_events(app,tree,[down,enter],12) && app.flow.draft.backend==7 && app.txt(app.flow.draft.model)=="local-model",
        "explicit CLI choice lost original ID");
    let _=kgame::flow_action(app,menu,13);
    app.provider_cfg.models[7]=app.put_txt("different-model");
    let _=kgame::flow_events(app,tree,[enter],14);
    check_flow(app.flow.menu==0 && app.txt(app.flow.draft.model)=="local-model" && kgame::flow_selected(app)== -1,
        "provider model changed while choosing");
    let _=kgame::flow_action(app,kgame::FLOW_BACK,15);
    app.top_view=kgame::TopView.Customize;
    app.customize_tab=3;
    kgame::paint_clear();
    kgame::reset_frame_uids();
    check_flow(els.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).flex_col().size_full());
        kgame::build_customize_subagents(u,root,app,kgame::dark_theme());
        let _=u.measure_elements() { text,size => kgpui::Size { text.len*7,20 } };
    },"mount provider management");
    var setup=0;
    for rec in els.records {
        if rec.element.action==kgame::SET_MODELS+13 { setup=rec.element.action; }
    }
    let use_backend=kgame::ACT_CUSTOMIZE_USE_BACKEND_BASE;
    check_flow(kgame::customize_dispatch(app,use_backend+1,16)==kgame::ACT_SET_BACKEND_BASE+1 &&
        kgame::customize_dispatch(app,use_backend+3,16)<0 && !kgame::str_contains_ci(els.bytes,"claude-sonnet-4-5") &&
        setup!=0 && kgame::handle_action(app,setup,16) && kgame::settings_location.target==setup &&
        app.top_view==kgame::TopView.Settings && app.provider_cfg.active_backend==0,
        "configure unready provider without changing default");
    let _=kgame::settings_action(app,kgame::SET_CLOSE,17);
    write_stdout("PASS filtered automation models, selection, stale actions and provider setup\n");
}

fn layout_flow_list(app:kgame::AppState&,tree:kgpui::Tree&,els:kgpui::Elements&,state:kgpui::State&,width:f32) {
    let vp=kgpui::Rect {0,0,width,app.viewport_h};
    let eff=kgame::EffectiveLayout {center_w:width,..};
    kgame::paint_clear();
    kgame::reset_frame_uids();
    check_flow(els.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).flex_col().size_full());
        kgame::build_automations_page(u,root,app,kgame::dark_theme(),eff);
        kgame::flow_menu(u,root,app,kgame::dark_theme());
        let _=u.measure_elements() { text,size => kgpui::Size { text.len*4,20 } };
    },"automation library layout");
}
fn flow_control_action(tree:kgpui::Tree&,els:kgpui::Elements&,id:i64) -> i64 {
    let box=kgame::element_rect(tree,id);
    if box.w<=0 || box.h<24 { return 0; }
    els.element_action(tree,tree.hit_target(kgpui::Point {box.x+box.w/2,box.y+box.h/2}))
}
fn test_flow_editor(root:const u8[:],repo:const u8[:]) {
    var app=kgame::AppState {zh_locale:true,reduced_motion:true,top_view:kgame::TopView.Automations,viewport_w:1600,viewport_h:900,..};
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    var state=kgpui::State {..};
    let file=str(root,"/editor.json");
    app.worktrees.push(kgame::WorktreeInfo {id:1,name:app.put_txt("Project"),path:app.put_txt(repo),..});
    app.active_worktree_id=1;
    check_flow(kgame::load_automations(app,file) && kgame::handle_action(app,kgame::FLOW_NEW,1) &&
        app.flow.draft.kind==kgame::FLOW_AGENT && !app.flow.draft.enabled && !app.flow.schedule_open,"new paused agent draft");
    layout_flow_list(app,tree,els,state,1600);
    let body=kgame::element_rect(tree,9555);
    let add=kgame::flow_anchor_id(kgame::FLOW_TRIGGER);
    let trigger=kgame::element_rect(tree,add);
    let prompt=kgame::element_rect(tree,9544);
    check_flow(body.w==1056 && body.y==108 && trigger.x==body.x && trigger.w==body.w && trigger.h==48 &&
        prompt.w==body.w && prompt.y>trigger.y+trigger.h+60 && prompt.h>=140 &&
        kgame::element_rect(tree,9514).y<44 && els.element_action(tree,9514)==kgame::FLOW_SAVE &&
        els.element_action(tree,9541)==kgame::FLOW_BACK && els.element_action(tree,add)==kgame::FLOW_TRIGGER,
        "breadcrumb, fixed Done button and full-width instructions");
    let tab=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Tab") as i32,down:true,..};
    let down=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Down") as i32,down:true,..};
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,..};
    check_flow(kgame::flow_events(app,tree,[tab],2,add) && app.active_editor_id==kgame::ED_NONE &&
        !kgame::flow_action(app,kgame::FLOW_FOCUS+2,2),"trigger focus must not route to a hidden time input");
    app.flow.anchor=trigger;
    app.motion.cur_flow_pop=1;
    check_flow(kgame::handle_action(app,kgame::FLOW_TRIGGER,3) && kgame::flow_options(app)==4,"local schedule choices");
    layout_flow_list(app,tree,els,state,1600);
    let menu=kgame::element_rect(tree,9515);
    check_flow(menu.x==trigger.x && menu.y>=trigger.y+trigger.h &&
        kgame::flow_events(app,tree,[down,down,down,enter],4) && app.flow.schedule_open &&
        app.flow.draft.cadence==3 && !app.flow.draft.enabled && app.active_editor_id==kgame::ED_FLOW_TIME,
        "weekly trigger chosen from the keyboard without enabling");
    app.motion.cur_flow_pop=0;
    app.viewport_w=820;
    app.viewport_h=540;
    kgame::editor_set(kgame::ED_FLOW_NAME,"巡检");
    kgame::editor_set(kgame::ED_FLOW_TIME,"10:25");
    kgame::editor_set(kgame::ED_FLOW_PROMPT,"检查项目");
    layout_flow_list(app,tree,els,state,606);
    check_flow(flow_control_action(tree,els,9512)==kgame::FLOW_DAY &&
        flow_control_action(tree,els,9511)==kgame::FLOW_PROVIDER &&
        flow_control_action(tree,els,9514)==kgame::FLOW_SAVE,"compact schedule, model and save controls");
    // The tools section pushes the task type below the fold on short windows.
    check_flow(app.page_scroll.scroll_to_bottom(tree),"scroll to the task type");
    layout_flow_list(app,tree,els,state,606);
    check_flow(app.page_scroll.offset(tree).y<0 && flow_control_action(tree,els,9520)==kgame::FLOW_KIND &&
        flow_control_action(tree,els,kgame::flow_anchor_id(kgame::FLOW_TOOLS))==kgame::FLOW_TOOLS &&
        flow_control_action(tree,els,9514)==kgame::FLOW_SAVE,"compact tools, task type and fixed save button");
    check_flow(app.page_scroll.scroll_to_top(tree),"return to the history tab");
    layout_flow_list(app,tree,els,state,606);
    let history=flow_control_action(tree,els,9543);
    check_flow(app.page_scroll.offset(tree).y==0 && history==kgame::FLOW_HISTORY &&
        kgame::handle_action(app,history,5),"compact history tab");
    layout_flow_list(app,tree,els,state,606);
    check_flow(kgame::str_contains_ci(els.bytes,"暂无运行记录") && kgame::element_rect(tree,9544).w==0 &&
        !kgame::flow_action(app,kgame::FLOW_TRIGGER,6) && !kgame::flow_action(app,kgame::FLOW_PROVIDER,6) &&
        kgame::handle_action(app,flow_control_action(tree,els,9542),6) && kgame::ed_flow_prompt.text=="检查项目" &&
        kgame::ed_flow_time.text=="10:25","empty run history leaves the draft intact");
    check_flow(app.page_scroll.scroll_to_bottom(tree),"return to task type in settings");
    layout_flow_list(app,tree,els,state,606);
    let diff=flow_control_action(tree,els,9520+kgame::FLOW_DIFF);
    check_flow(diff==kgame::FLOW_KIND+kgame::FLOW_DIFF && kgame::handle_action(app,diff,7) &&
        kgame::handle_action(app,flow_control_action(tree,els,9514),8) && !app.flow.editing && kgame::load_automations(app,file) &&
        app.flows.len==1 && app.flows[0].kind==kgame::FLOW_DIFF && app.flows[0].prompt.len==0 &&
        app.flows[0].cadence==3 && app.flows[0].hm==1025 && !app.flows[0].enabled,"Done writes a paused schedule to disk");
    let a=app.flows[0];
    app.flow_runs.push(kgame::FlowRun {id:a.id,stamp:202612150905,name:a.name,dir:a.dir,ok:true,..});
    app.flow_runs.push(kgame::FlowRun {id:a.id+1,stamp:202612151005,name:a.name,dir:a.dir,ok:true,..});
    check_flow(kgame::handle_action(app,kgame::FLOW_EDIT,9) && kgame::handle_action(app,kgame::FLOW_HISTORY,10),"existing task history");
    layout_flow_list(app,tree,els,state,606);
    check_flow(kgame::element_rect(tree,70803000).w>0 && kgame::element_rect(tree,70803001).w==0 &&
        !kgame::handle_action(app,kgame::FLOW_DETAIL+1,11) && kgame::handle_action(app,kgame::FLOW_DETAIL,11) &&
        app.flow.detail==0,"same name must not expose another automation's runs");
    write_stdout("PASS automation editor, keyboard trigger, compact layout, saved settings and per-task history\n");
}
fn test_flow_library() {
    var app=kgame::AppState {..};
    app.top_view=kgame::TopView.Automations;
    app.viewport_w=1600;
    app.viewport_h=800;
    app.reduced_motion=true;
    app.zh_locale=true;
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    var state=kgpui::State {..};
    let name=app.put_txt("每日巡检");
    let dir=app.put_txt("/fixture");
    app.flows.push(kgame::Automation {id:11,name:name,dir:dir,..});
    app.flow_runs.push(kgame::FlowRun {id:11,stamp:202612150905,name:name,dir:dir,ok:true,..});
    layout_flow_list(app,tree,els,state,1600);
    let body=kgame::element_rect(tree,9555);
    let create=kgame::element_rect(tree,9554);
    let first=kgame::element_rect(tree,70820000);
    let third=kgame::element_rect(tree,70820002);
    let fourth=kgame::element_rect(tree,70820003);
    let toolbar=kgame::element_rect(tree,9557);
    check_flow(body.w==1056 && body.x==272 && body.y==108 && create.w==92 && create.h==28 &&
        create.x+create.w==body.x+body.w-8,"automation title margins and primary action");
    check_flow(first.w==346 && first.x==body.x-1 && first.y==219 && first.h==120 && first.y==third.y &&
        third.x==first.x+712 && fourth.x==first.x && fourth.y==349 &&
        toolbar.y==524 && toolbar.h==28 && kgame::element_rect(tree,9558).w==160,
        "desktop three-column grid, tabs and search");
    let daily=els.element_action(tree,tree.hit_target(kgpui::Point {first.x+first.w-36,first.y+24}));
    check_flow(daily==kgame::FLOW_TEMPLATE && kgame::handle_action(app,daily,1) &&
        app.flow.editing && app.flow.game_checks && !app.flow.draft.enabled && app.flow.draft.cadence==1 &&
        app.flow.draft.kind==kgame::FLOW_SMOKE && kgame::ed_flow_name.text=="游戏启动测试","game smoke test opens a paused daily draft");
    var schedule=app.flow.draft;
    schedule.enabled=true;
    check_flow(kgame::flow_due(schedule,kgame::FlowClock {202612190900,6}) &&
        kgame::flow_due(schedule,kgame::FlowClock {202612200900,0}) &&
        !kgame::flow_due(schedule,kgame::FlowClock {202612200901,0}),"daily template includes both weekend mornings");
    let _=kgame::handle_action(app,kgame::FLOW_BACK,1);
    let weekly=flow_control_action(tree,els,70820001);
    check_flow(weekly==kgame::FLOW_TEMPLATE+1 && kgame::handle_action(app,weekly,1) &&
        app.flow.editing && app.flow.game_checks && !app.flow.draft.enabled && app.flow.schedule_open &&
        app.flow.draft.kind==kgame::FLOW_REGRESSION && app.flow.draft.cadence==3 &&
        kgame::ed_flow_name.text=="玩法回归测试" && kgame::ed_flow_prompt.text.len==0,
        "second card opens a paused weekly KRun regression draft without agent instructions");
    schedule=app.flow.draft;
    schedule.enabled=true;
    check_flow(kgame::flow_due(schedule,kgame::FlowClock {202612140900,1}) &&
        !kgame::flow_due(schedule,kgame::FlowClock {202612150900,2}) &&
        !kgame::flow_due(schedule,kgame::FlowClock {202612140901,1}) &&
        kgame::handle_action(app,kgame::FLOW_BACK,1),"weekly regression runs on Mondays at nine");
    let bug=flow_control_action(tree,els,70820002);
    check_flow(bug==kgame::FLOW_TEMPLATE+2 && kgame::handle_action(app,bug,1) &&
        app.flow.draft.kind==kgame::FLOW_AGENT && !app.flow.draft.enabled &&
        kgame::ed_flow_name.text=="复现游戏 Bug" && kgame::str_contains_ci(kgame::ed_flow_prompt.text,"KRun") &&
        kgame::str_contains_ci(kgame::ed_flow_prompt.text,"请勿修改文件") &&
        app.sessions.len==0 && kgame::handle_action(app,kgame::FLOW_BACK,1),"bug reproduction opens a read-only agent prompt");
    let click=els.element_action(tree,tree.hit_target(kgpui::Point {fourth.x+fourth.w-36,fourth.y+24}));
    check_flow(click==kgame::FLOW_TEMPLATE+kgame::FLOW_TEST_PLAN && kgame::handle_action(app,click,1) &&
        app.flow.editing && app.flow.draft.kind==kgame::FLOW_AGENT && !app.flow.draft.enabled &&
        kgame::ed_flow_name.text=="排查玩法边界" && kgame::str_contains_ci(kgame::ed_flow_prompt.text,"请勿修改文件") &&
        app.flows.len==1 && app.flow_runs.len==1 && app.sessions.len==0,"template opens a paused draft without executing");
    let _=kgame::handle_action(app,kgame::FLOW_BACK,2);
    app.viewport_w=1130;
    layout_flow_list(app,tree,els,state,1130);
    let more=kgame::FLOW_MORE;
    let anchor=kgame::element_rect(tree,kgame::flow_anchor_id(more));
    let row=kgame::element_rect(tree,70800000);
    let trigger=els.element_action(tree,tree.hit_target(kgpui::Point {anchor.x+16,anchor.y+16}));
    check_flow(kgame::element_rect(tree,9555).x==37 && kgame::element_rect(tree,70820000).x==36 &&
        row.y==612 && row.h==62 && anchor.x==1046 && anchor.y==627 && anchor.w==32 &&
        trigger==more && els.element_action(tree,70800000)==kgame::FLOW_EDIT && !kgame::str_contains_ci(els.bytes,"Run: 每日巡检"),
        "reference panel width, compact trailing actions, whole row still edits");
    app.flow.anchor=anchor;
    app.motion.cur_flow_pop=1;
    check_flow(kgame::handle_action(app,trigger,2) && !app.flow.editing,"open actions without opening editor");
    layout_flow_list(app,tree,els,state,1130);
    let run_row=kgame::element_rect(tree,kgame::flow_option_id(more,1));
    let move=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:run_row.x+12,y:run_row.y+16,..};
    let esc=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Escape") as i32,down:true,..};
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,..};
    check_flow(run_row.h==32 && els.element_action(tree,tree.hit_target(kgpui::Point {move.x,move.y}))==kgame::FLOW_CHOOSE+1 &&
        kgame::flow_events(app,tree,[move],2) && app.flow.cursor==1 &&
        kgame::flow_events(app,tree,[esc],2) && app.flow.menu==0 && app.flow_runs.len==1,"hover and Escape never start a job");
    check_flow(kgame::handle_action(app,more,2) && kgame::flow_events(app,tree,[enter],2) &&
        app.flow.editing && app.flow.draft.id==11 && kgame::handle_action(app,kgame::FLOW_BACK,2),"Enter edits the selected task");
    let _=kgame::handle_action(app,more,2);
    app.flows[0].id=12;
    check_flow(kgame::handle_action(app,kgame::FLOW_CHOOSE,2) && app.flow.menu==0 && !app.flow.editing,
        "a refreshed row must not redirect actions");
    app.flows[0].id=11;
    let _=kgame::handle_action(app,more,2);
    app.flow_runs[0].pending=true;
    check_flow(kgame::handle_action(app,kgame::FLOW_CHOOSE+1,2) && app.flow.menu==0 && app.flow_runs.len==1,
        "a job started while the menu was open cannot run twice");
    app.flow_runs[0].pending=false;
    app.motion.cur_flow_pop=0;
    app.viewport_w=820;
    app.viewport_h=540;
    layout_flow_list(app,tree,els,state,606);
    let run=kgame::element_rect(tree,70801000);
    check_flow(kgame::element_rect(tree,70820000).h==0 && run.h>0 && run.y+run.h<540 &&
        els.element_action(tree,70803000)==kgame::FLOW_DETAIL && els.element_action(tree,9562)==kgame::FLOW_SHOW_FILTERS,
        "compact task, recent result and filter controls");
    check_flow(kgame::handle_action(app,kgame::FLOW_SHOW_FILTERS,3) && kgame::handle_action(app,kgame::FLOW_FILTER+1,4) &&
        !kgame::flow_matches(app,app.flows[0]),"active status filter");
    kgame::editor_set(kgame::ED_FLOW_FILTER,"not present");
    check_flow(kgame::handle_action(app,kgame::FLOW_CLEAR_QUERY,5) && app.flow_filter==1 && kgame::ed_flow_filter.text.len==0,
        "clearing search should preserve a status filter");
    check_flow(kgame::handle_action(app,kgame::FLOW_EXPLORE,6) && app.active_editor_id==kgame::ED_NONE &&
        !kgame::handle_action(app,kgame::FLOW_RUN,7) && !kgame::handle_action(app,kgame::FLOW_TOGGLE,7) &&
        !kgame::handle_action(app,kgame::FLOW_MORE,7),
        "explore rejects hidden task actions");
    layout_flow_list(app,tree,els,state,606);
    check_flow(els.element_action(tree,70804002)==kgame::ACT_QUICK_SLASH_BASE+2 &&
        els.element_action(tree,70820001)==kgame::FLOW_TEMPLATE+1 && els.element_action(tree,70801000)==0,
        "explore has local commands and templates");
    app.game_project=true;
    layout_flow_list(app,tree,els,state,606);
    for i in 3 {
        check_flow(els.element_action(tree,70804000+i)==kgame::FLOW_TEMPLATE+i,"game quick actions open the three game templates");
    }
    check_flow(kgame::handle_action(app,els.element_action(tree,70804001),8) && app.flow.editing &&
        app.flow.draft.kind==kgame::FLOW_REGRESSION && !app.flow.draft.enabled &&
        app.flows.len==1 && app.flow_runs.len==1 && app.flow_jobs.len==0 && app.sessions.len==0 &&
        kgame::handle_action(app,kgame::FLOW_BACK,8),"quick regression only opens a draft");
    app.game_project=false;
    check_flow(kgame::handle_action(app,kgame::FLOW_SHOW_HISTORY,8) && !app.flow.explore && app.flow_reveal==9559 &&
        app.flow_filter==1 && kgame::handle_action(app,kgame::FLOW_CLEAR,9) && kgame::flow_matches(app,app.flows[0]),
        "history returns to My automations and filters can be reset");
    app.flow.readonly=true;
    check_flow(!kgame::handle_action(app,kgame::FLOW_TEMPLATE+kgame::FLOW_TEST_PLAN,10) &&
        kgame::handle_action(app,kgame::FLOW_SHOW_TEMPLATES,11) && kgame::flow_templates_visible(app),"read-only template guards");
    kgame::flow_clear_filter(app);
    write_stdout("PASS automation library, draft-only templates, compact controls, search and history\n");
}

fn test_game_flows(root:const u8[:],repo:const u8[:]) {
    let game=str(root,"/game");
    let path=str(root,"/game-flows.json");
    check_flow(make_dir(game) && write_file(str(game,"/game.json"),kgame::game_modes[0]) &&
        write_file(str(game,"/game.k"),kgame::game_sources[0]) && write_file(str(game,"/run.py"),kgame::game_sources[2]),
        "game automation fixture");
    var app=kgame::AppState {zh_locale:true,top_view:kgame::TopView.Automations,..};
    app.worktrees.push(kgame::WorktreeInfo {id:1,path:app.put_txt(game),..});
    app.worktrees.push(kgame::WorktreeInfo {id:2,path:app.put_txt(repo),..});
    app.active_worktree_id=1;
    app.game_project=true;
    check_flow(kgame::load_automations(app,path) && kgame::flow_action(app,kgame::FLOW_NEW,1) &&
        app.flow.game_checks && kgame::flow_slot_kind(app,0)==kgame::FLOW_SMOKE &&
        kgame::flow_slot_kind(app,1)==kgame::FLOW_REGRESSION,"game project offers native checks");
    check_flow(kgame::flow_action(app,kgame::FLOW_TARGET,1) && kgame::flow_action(app,kgame::FLOW_CHOOSE+1,1) &&
        !app.flow.game_checks && kgame::flow_slot_kind(app,1)==kgame::FLOW_DIFF &&
        kgame::flow_action(app,kgame::FLOW_TARGET,1) && kgame::flow_action(app,kgame::FLOW_CHOOSE,1) &&
        app.flow.game_checks && kgame::flow_action(app,kgame::FLOW_BACK,1),"agent draft follows the selected worktree");
    for i in 2 {
        check_flow(kgame::flow_action(app,kgame::FLOW_TEMPLATE+i,2) && !app.flow.draft.enabled &&
            app.flow.draft.kind==kgame::FLOW_SMOKE+i && kgame::flow_kind_slot(app.flow.draft.kind)==i,
            "native game template maps to the correct selector slot");
        check_flow(kgame::flow_action(app,kgame::FLOW_KIND+2,2) && app.flow.draft.kind==kgame::FLOW_AGENT,
            "agent stays available for games");
        kgame::editor_set(kgame::ED_FLOW_PROMPT,"Agent-only instructions");
        check_flow(kgame::flow_action(app,kgame::FLOW_KIND+i,2) && app.flow.draft.kind==kgame::FLOW_SMOKE+i,
            "return to local game check");
        if i==1 { check_flow(kgame::flow_action(app,kgame::FLOW_ENABLE,2),"enable weekly checks"); }
        kgame::editor_set(kgame::ED_FLOW_TIME,if i==0 { "08:15" } else { "11:23" });
        check_flow(kgame::flow_action(app,kgame::FLOW_SAVE,3) && !app.flow.editing && app.flows.len==i+1 &&
            app.flow_jobs.len==0 && app.flow_runs.len==0 && app.sessions.len==0,"save game schedule without a model or run");
    }
    app.flows.push(kgame::Automation {id:77,name:app.put_txt("Existing Git task"),dir:app.worktrees[0].path,kind:kgame::FLOW_DIFF,..});
    check_flow(kgame::save_automations(app),"save mixed game and legacy schedules");
    var cold=kgame::AppState {top_view:kgame::TopView.Automations,..};
    cold.worktrees.push(kgame::WorktreeInfo {id:1,path:cold.put_txt(game),..});
    cold.active_worktree_id=1;
    cold.game_project=true;
    check_flow(kgame::load_automations(cold,path) && cold.flows.len==3 && cold.flow_runs.len==0,"reload game schedules");
    for i in 2 {
        let a=cold.flows[i];
        check_flow(a.id==app.flows[i].id && a.kind==kgame::FLOW_SMOKE+i && a.enabled==(i==1) &&
            a.hm==(if i==0 { 815 } else { 1123 }) && a.cadence==(if i==0 { 1 } else { 3 }) && a.weekday==1 &&
            a.prompt.len==0 && a.memory.len==0 && cold.txt(a.dir)==game &&
            cold.txt(a.name)==kgame::flow_template_title(true,i),"persist local game settings without agent instructions");
        check_flow(kgame::flow_action(cold,kgame::FLOW_EDIT+i,4) && cold.flow.game_checks &&
            kgame::flow_slot_kind(cold,i)==a.kind && kgame::flow_action(cold,kgame::FLOW_BACK,4),
            "reopen saved game check with its native selector");
    }
    check_flow(kgame::flow_action(cold,kgame::FLOW_EDIT+2,4) && !cold.flow.game_checks &&
        cold.flow.draft.kind==kgame::FLOW_DIFF && kgame::flow_slot_kind(cold,1)==kgame::FLOW_DIFF,
        "legacy Git schedule in a game directory keeps its original action");
    var invalid=cold.flows[1];
    invalid.kind=kgame::FLOW_REGRESSION+1;
    check_flow(!kgame::flow_valid(cold,invalid),"unknown automation kinds stay invalid");
    var report:u8[>..]=[];
    check_flow(!kgame::flow_game_report(repo,kgame::FLOW_REGRESSION,"",false,report) &&
        kgame::str_contains_ci(report,"game.json"),"non-game target reports a missing game project");
    write_stdout("PASS game checks, worktree selection, schedule persistence and legacy Git actions\n");
}

fn test_flow_draft(root:const u8[:],repo:const u8[:]) {
    var app=kgame::AppState {zh_locale:true,top_view:kgame::TopView.Automations,..};
    let path=str(root,"/draft.json");
    app.worktrees.push(kgame::WorktreeInfo {id:1,path:app.put_txt(repo),..});
    app.active_worktree_id=1;
    check_flow(kgame::load_automations(app,path) && kgame::flow_action(app,kgame::FLOW_NEW,1),"new test draft");
    kgame::editor_set(kgame::ED_FLOW_NAME,"巡检");
    kgame::editor_set(kgame::ED_FLOW_PROMPT,"检查游戏");
    check_flow(kgame::flow_action(app,kgame::FLOW_MEMORY,2),"open memory");
    kgame::editor_set(kgame::ED_FLOW_PROMPT,"先检查帧数");
    check_flow(kgame::flow_action(app,kgame::FLOW_SAVE,3) && kgame::ed_flow_prompt.text=="检查游戏","retained instructions");
    let message=kgame::flow_message(app,app.flow.draft);
    check_flow(kgame::str_contains_ci(app.txt(message),"先检查帧数") &&
        kgame::flow_action(app,kgame::FLOW_FORGET,4) && app.flow.draft.memory.len==0 &&
        kgame::flow_action(app,kgame::FLOW_TOOLS,5) && kgame::flow_action(app,kgame::FLOW_CHOOSE,6) &&
        kgame::flow_action(app,kgame::FLOW_BACK,7) && !app.flow.draft.memory_on,"memory deletion and cancel");
    check_flow(kgame::flow_action(app,kgame::FLOW_KIND,8) && kgame::flow_action(app,kgame::FLOW_TEST,9) &&
        app.flows.len==0 && app.flow_runs.len==1 && app.flow.history &&
        kgame::flow_run_visible(app,app.flow_runs[0]),"test must not schedule a new automation");
    let id=app.flow_runs[0].id;
    kgame::stop_automations(app);
    check_flow(app.flow_runs[0].ok && kgame::flow_action(app,kgame::FLOW_SAVE,10) &&
        kgame::load_automations(app,path) && app.flows.len==1 && !app.flows[0].enabled &&
        app.flows[0].id==id && app.flow_runs.len==1 && app.flow_runs[0].id==id,"test history after saving");
    check_flow(kgame::flow_action(app,kgame::FLOW_EDIT,11),"edit saved automation");
    kgame::editor_set(kgame::ED_FLOW_NAME,"临时草稿");
    check_flow(kgame::flow_action(app,kgame::FLOW_TEST,12),"run modified draft");
    kgame::stop_automations(app);
    check_flow(kgame::load_automations(app,path) && app.txt(app.flows[0].name)=="巡检" &&
        app.txt(app.flow_runs[1].name)=="临时草稿","draft run overwrote saved settings");
    write_stdout("PASS isolated automation draft run, memory and history\n");
}
