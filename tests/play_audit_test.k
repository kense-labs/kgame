import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kgame from "..";

fn check(ok:bool,why:const u8[:]) { if !ok { abort(why); } }

fn reject(app:kgame::AppState&,bytes:const u8[:],status:i64,mark:i64= -1) {
    let prior=app.put_txt("waiting");
    var report=kgame::PlayReport {mark:mark,pending:true,passed:1,total:3,summary:prior,..};
    check(!kgame::audit_decode(app,bytes,status,report) && report.pending && report.mark==mark &&
        report.passed==1 && report.total==3 && report.summary==prior,"invalid response changed the pending report");
}

fn decode(app:kgame::AppState&) {
    let good="{\"kind\":\"audit\",\"passed\":12,\"total\":12,\"ok\":true,\"summary\":\"通过 12/12\",\"checks\":[],\"problems\":[]}\n";
    let failed="{\"kind\":\"audit\",\"passed\":2,\"total\":3,\"ok\":false,\"summary\":\"Lost a point.\"}";
    let replay="{\"kind\":\"replay\",\"passed\":0,\"total\":1,\"ok\":false,\"summary\":\"End state differs.\"}";
    var report=kgame::PlayReport {tree:8,sid:9,project:7,pending:true,..};
    check(kgame::audit_decode(app,good,0,report) && !report.pending && report.passed==12 && report.total==12 &&
        app.txt(report.summary)=="通过 12/12" && report.tree==8 && report.sid==9 && report.project==7,"complete audit");
    report.pending=true;
    check(kgame::audit_decode(app,failed,1,report) && !report.pending && report.passed==2 && report.total==3 &&
        app.txt(report.summary)=="Lost a point.","exit 1 with a valid finding");
    report.pending=true;
    report.mark=17;
    check(kgame::audit_decode(app,replay,1,report) && !report.pending && report.mark==17 && report.passed==0 &&
        report.total==1 && app.txt(report.summary)=="End state differs.","recorded replay finding");
    reject(app,replay,1);
    reject(app,good,0,17);
    reject(app,good,1);
    reject(app,failed,0);
    reject(app,failed,2);
    reject(app,failed,-2);
    reject(app,str(good,good),0);
    reject(app,good[..good.len-2],0);
    reject(app,"",0);
    let base="{\"kind\":\"audit\",\"summary\":\"summary\",";
    for fields in ["\"passed\":0,\"total\":0,\"ok\":true","\"passed\":129,\"total\":129,\"ok\":true",
                   "\"passed\":1.0,\"total\":1,\"ok\":true","\"passed\":1,\"total\":1,\"ok\":1",
                   "\"passed\":1,\"total\":2,\"ok\":true","\"passed\":1,\"ok\":true"] {
        reject(app,str(base,fields,"}"),0);
    }
    for fields in ["\"passed\":-1,\"total\":1","\"passed\":2,\"total\":1","\"passed\":1,\"total\":1"] {
        reject(app,str(base,fields,",\"ok\":false}"),1);
    }
    let head="{\"kind\":\"audit\",\"passed\":128,\"total\":128,\"ok\":true,\"summary\":\"";
    for bad in ["","\\n","x\\u0000","\\u007f","\xff"] { reject(app,str(head,bad,"\"}"),0); }
    var summary:u8[>..]=[];
    summary.resize(1024,'a');
    var full=str(head,summary,"\"}");
    full.resize(4096,' ');
    var limits=kgame::PlayReport {pending:true,..};
    check(kgame::audit_decode(app,full,0,limits) && limits.total==128 && app.txt(limits.summary)==summary,
        "inclusive limits on response bytes, summary length and check count");
    full.push(' ');
    reject(app,full,0);
    reject(app,str(head,summary,"b\"}"),0);
}

fn config(app:kgame::AppState&) {
    // Round-trip through the real stdio registry without installing or spawning.
    let player="/Applications/Studio \"Beta\".app/Contents/Helpers/kgame-player";
    let dir="/tmp/星轨 \\ \"demo\"\n\"],\"url\":\"https://invalid.example";
    let output=kgame::audit_config(player,dir);
    kgame::parse_mcp_file(app,output[..output.len-1],"clipboard",0);
    check(app.mcp_servers.len==0,"truncated export");
    kgame::parse_mcp_file(app,output,"clipboard",0);
    check(app.mcp_servers.len==1,"one exported server");
    let server=app.mcp_servers[0];
    check(app.txt(server.name)=="kgame" && server.transport==0 && !server.connected &&
        app.txt(server.command)==player && server.url.len==0 &&
        app.txt(server.args_json)==str("[\"--mcp\",",kgame::kar_json_quote(dir),"]"),
        "player and project must each remain a single literal path");
}

fn binding(app:kgame::AppState&) {
    let scope=kgame::CrewScope {project:7,sid:9,..};
    let report=kgame::PlayReport {tree:8,sid:9,project:7,path:app.put_txt("/game"),branch:app.put_txt("main"),..};
    check(!kgame::audit_bound(app,report,8,scope),"missing worktree");
    app.worktrees.push(kgame::WorktreeInfo {id:8,project_id:7,branch:app.put_txt("main"),path:app.put_txt("/game"),..});
    check(kgame::audit_bound(app,report,8,scope) && !kgame::audit_bound(app,report,10,scope) &&
        !kgame::audit_bound(app,report,8,kgame::CrewScope {project:7,sid:11,..}) &&
        !kgame::audit_bound(app,report,8,kgame::CrewScope {project:12,sid:9,..}),"selected worktree and conversation only");
    app.worktrees[0].project_id=12;
    check(!kgame::audit_bound(app,report,8,scope),"worktree reassigned");
    app.worktrees[0].project_id=7;
    app.worktrees[0].branch=app.put_txt("trial");
    check(!kgame::audit_bound(app,report,8,scope),"branch changed");
    app.worktrees[0].branch=report.branch;
    app.worktrees[0].path=app.put_txt("/other");
    check(!kgame::audit_bound(app,report,8,scope),"project moved");
}

fn audit_edits() {
    let dir=str("/private/tmp/kgame-audit-",getpid(),"-",time_ns());
    check(make_dir(dir) && chmod(dir,448),"private audit fixture");
    let cfg=str(dir,"/game.json");
    let game=str(dir,"/game.k");
    defer delete_dir(dir);
    defer delete_file(game);
    defer delete_file(cfg);
    check(write_file(cfg,kgame::game_modes[0]) && write_file(game,"// first"),"write game");
    let rules=str(dir,"/genres");
    let cards=str(rules,"/first.k");
    check(make_dir(rules) && write_file(cards,"// alpha"),"new genre module");
    defer delete_dir(rules);
    defer delete_file(cards);
    let signature=kgame::play_signature(dir);
    check(write_file(cards,"// bravo") && kgame::play_signature(dir)!=signature,"rule changes invalidate the native build and playtest result");
    var app=kgame::AppState {top_view:kgame::TopView.Crew,crew_studio:true,run_shells:false,..};
    let path=app.put_txt(dir);
    let scope=kgame::CrewScope {project:2,..};
    let branch=app.put_txt("gameplay");
    app.projects.push(kgame::ProjectInfo {id:2,path:path,..});
    app.worktrees.push(kgame::WorktreeInfo {id:12,project_id:2,path:path,branch:branch,..});
    app.studio_targets.push(kgame::StudioTarget {kgame::AUDIT_REPAIR,2,-1,12});
    var report=kgame::PlayReport {tree:12,project:2,path:path,branch:branch,
        version:app.put_txt(kgame::play_signature(dir)),passed:10,total:11,..};
    app.play_reports[0]=report;
    app.play_reports[1]=report;
    app.play_reports[1].pending=true;
    app.play_reports[4]=report;
    app.play_reports[4].mark=33;
    app.play_reports[4].passed=11;
    check(!kgame::audit_poll(app,100),"unchanged files retain their results");
    check(write_file(game,"// other") && !kgame::audit_poll(app,200),"throttle same-size source edit");
    check(kgame::audit_action(app,0,scope,kgame::AUDIT_REPAIR,201) &&
        app.studio_edit.slot<0 && app.play_reports[0].total==0,"immediate repair rechecks files before drafting");
    check(kgame::audit_poll(app,2000) && app.play_reports[4].total==0 &&
        app.play_reports[4].mark==33 && app.play_reports[1].pending,"stale replay hidden without losing marker or active run");
    report.version=app.put_txt(kgame::play_signature(dir));
    app.play_reports[0]=report;
    check(kgame::studio_tune_open(app,0,12),"open timer");
    defer kgame::studio_tune_close();
    let next=if kgame::studio_tune.saved==90 { 60 } else { 90 };
    check(kgame::studio_tune_commit(app,next,false,2010) && app.play_reports[0].total==0 &&
        app.play_reports[1].pending,"a successful timer edit invalidates only completed results");
    kgame::audit_process.slot=1;
    kgame::audit_process.reply.append("{\"kind\":\"audit\",\"passed\":1,\"total\":1,\"ok\":true,\"summary\":\"old\"}");
    kgame::audit_finish(app,0);
    check(!app.play_reports[1].pending && app.play_reports[1].total==0,"late result cannot revive a prior version");
}

fn main() {
    var app=kgame::AppState {..};
    decode(app);
    config(app);
    binding(app);
    audit_edits();
    write_stdout("PASS play audit decoding, MCP export, worktree binding and version invalidation\n");
}
