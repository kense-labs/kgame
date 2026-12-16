namespace desktop_suite;
import kgame;
import os;
import json;
import net;
import std;

// Set up a new HOME per scenario, including an explicit Kar directory. A
// saved user profile and a running Kgame window are never test fixtures.
fn require(ok:bool,why:const u8[:]) { if !ok { abort(why); } }
fn cmd(argv:const u8[:][:],dir:const u8[:],tool:bool=false) -> u8[>..] {
    var out:u8[>..]=[]; var err:u8[>..]=[];
    for _ in 0..3 {
        out.clear(); err.clear();
        let code=kgame::run_cmd_sync(argv,dir,out,err,45000);
        if code==0 && (!tool || kgame::str_contains_ci(out,"\"ok\":true")) { return out; }
        if !tool || (!kgame::str_contains_ci(out,"POLICY_DENIED") && !kgame::str_contains_ci(out,"global_window_inventory_unstable")) { break; }
        sleep_ms(200);
    }
    write_stdout(str(out[..min(800,out.len)],err,"\n"));
    abort(str("Fixture command failed: ",argv[1]));
}

fn picture(path:const u8[:],changed:bool) {
    var rgba:u8[>..]=[];
    for y in 0..795 {
        for x in 0..1220 {
            if (x>110 && x<1110 && y>90 && y<170) || (x>110 && x<720 && y>230 && y<690) {
                rgba.append(if changed { "\x44\x7a\xc8\xff" } else { "\x36\x8b\x63\xff" });
            } else { rgba.append("\xed\xf0\xf5\xff"); }
        }
    }
    require(kgame::write_rgba_png(path,1220,795,rgba),"fixture PNG");
}

fn prepare(dir:const u8[:],scene:const u8[:],port:i64) {
    let home=str(dir,"/home");
    let tree=scene=="worktree";
    let studio=scene=="studio";
    let project=str(dir,if tree { "/TreeFixture" } else if studio { "/Studio" } else { "/FlowFixture" });
    let config=str(home,"/.kwrok");
    require(make_dir(dir) && chmod(dir,448) && make_dir(home) && make_dir(config) &&
            make_dir(str(home,"/.kar-k")) && make_dir(project),"create fixture");
    // Model picker tests must not require an installed or logged-in CLI.
    // Allow only a status check. No turn or sign-in can run through this stub.
    if studio {
        let bin=str(home,"/.local/bin");
        let cli=str(bin,"/codex");
        require(make_dir(str(home,"/.local")) && make_dir(bin) && write_file(cli,"#!/bin/sh\nif [ \"$1 $2\" = 'login status' ]; then exit 0; fi\nexit 1\n") && chmod(cli,448),"fixture CLI");
    }
    let _=cmd(["/usr/bin/git","init","-q","-b","main"],project);
    let _=cmd(["/usr/bin/git","config","user.name","Local fixture"],project);
    let _=cmd(["/usr/bin/git","config","user.email","fixture@example.invalid"],project);
    let _=cmd(["/usr/bin/git","config","core.hooksPath","/dev/null"],project);
    let _=cmd(["/usr/bin/git","config","commit.gpgsign","false"],project);
    let side=str(dir,"/SideProject");
    if tree {
        require(make_dir(side) && write_file(str(project,"/start.txt"),"selected base\n"),"tree fixture");
    } else if studio {
        require(write_file(str(project,"/app.k"),"fn main() {\n    let value=1;\n}\n"),"studio fixture");
    } else { require(write_file(str(project,"/notes.txt"),"first\n"),"flow fixture"); }
    if studio || scene=="attachments" { picture(str(project,"/dashboard.png"),false); }
    let _=cmd(["/usr/bin/git","add","--all"],project);
    let _=cmd(["/usr/bin/git","commit","-qm","base"],project);
    if tree {
        let _=cmd(["/usr/bin/git","branch","review/source"],project);
        let _=cmd(["/usr/bin/git","update-ref","refs/pull/42/head","HEAD"],project);
        require(write_file(str(project,"/start.txt"),"latest head\n"),"tree head");
        let _=cmd(["/usr/bin/git","commit","-qam","latest"],project);
    } else if studio {
        require(write_file(str(project,"/app.k"),"fn main() {\n    let value=2;\n}\n"),"studio edit");
        picture(str(project,"/dashboard.png"),true);
    } else { require(write_file(str(project,"/notes.txt"),"first\nsecond\n"),"flow edit"); }
    var paths=str("[",kgame::kar_json_quote(project));
    if tree { paths.append(str(",",kgame::kar_json_quote(side))); }
    paths.append("]\n");
    require(write_file(str(config,"/projects.json"),paths),"isolated projects");
    // The only network-backed scenario uses a fresh loopback listener.
    // All others are limited to UI operations and built-in, local commands.
    let providers=if port>0 {
        str("{\"active_backend\":1,\"active_model\":\"kgame-offline-e2e\",\"openai_key\":\"fixture-only\",",
            "\"endpoint_1\":\"http://127.0.0.1:",port,"/offline\",\"ollama_url\":\"http://127.0.0.1:1\"}")
    } else if tree || scene=="automations" {
        // Isolated menus expose exactly two configured providers. No real model requests.
        str("{\"active_backend\":1,\"active_model\":\"gpt-4.1\",\"openai_key\":\"fixture-only\",",
            if tree { "\"gemini_key\":\"fixture-only\",\"endpoint_4\":\"http://127.0.0.1:1/\"," }
            else { "\"anthropic_key\":\"fixture-only\",\"endpoint_0\":\"http://127.0.0.1:1/\"," },
            "\"endpoint_1\":\"http://127.0.0.1:1/\",\"ollama_url\":\"http://127.0.0.1:1\"}")
    } else { str("{\"active_backend\":7,\"active_model\":\"gpt-5.2-codex\",\"ollama_url\":\"http://127.0.0.1:1\"}") };
    require(write_file(str(config,"/providers.json"),providers),"fixture model");
}

fn find_review_window(raw:const u8[:]) -> u8[>..] {
    var nodes:json::Node[>..]=[]; var decoded:u8[>..]=[];
    let root,err=json::parse(raw,nodes,decoded);
    if err.len>0 { return str(""); }
    let data=json::member(root,"data");
    guard data else { return str(""); }
    var item=data.first;
    while item {
        let win=kgame::kar_json_field(item,"id");
        let app_name=kgame::kar_json_field(item,"app_name");
        let acc,acc_ok=json::as_bool(json::member(item,"accessible"));
        let pid,pid_ok=json::as_i64(json::member(item,"pid"));
        if acc_ok && acc && pid_ok && pid>0 && app_name=="KgameReview" && kgame::str_starts_with(win,"w-") {
            return str(win);
        }
        item .= item.next;
    }
    str("")
}

fn probe_review_window(tool:const u8[:],dir:const u8[:],out:u8[>..]&) -> u8[>..] {
    out.clear();
    var err:u8[>..]=[];
    let code=kgame::run_cmd_sync([tool,"list-windows","--app","KgameReview"],dir,out,err,15000);
    if code!=0 || !kgame::str_contains_ci(out,"\"ok\":true") { return str(""); }
    find_review_window(out)
}

fn launch(tool:const u8[:],target:const u8[:],dir:const u8[:],studio:bool,w:i64,h:i64) -> u8[>..],i64 {
    let home=str(dir,"/home");
    var before:u8[>..]=[];
    require(probe_review_window(tool,dir,before).len==0,"Refusing to attach to an already-running KgameReview window");
    let bin=str(target,"/KgameReview.app/Contents/MacOS/Kgame");
    var argv:u8[>..]=[];
    for a in ["/usr/bin/env",str("HOME=",home),str("KAR_CHAT_DIR=",home,"/.kar-k"),str("ZDOTDIR=",home),
        str("CODEX_HOME=",home,"/.codex"),str("CLAUDE_CONFIG_DIR=",home,"/.claude"),"KGAME_MARKET_OFFLINE=1",
        "SDL_MAC_BACKGROUND_APP=1","GITHUB_TOKEN=","GH_TOKEN=","KGAME_GITHUB_CLIENT_ID=",
        "ANTHROPIC_API_KEY=","OPENAI_API_KEY=","OPENROUTER_API_KEY=","DEEPSEEK_API_KEY=","GEMINI_API_KEY=",
        "NO_PROXY=127.0.0.1,localhost",bin,"--size",str(w),str(h)] { kgame::argv_push(argv,a); }
    if studio { kgame::argv_push(argv,"--preset"); kgame::argv_push(argv,"build_dark"); }
    kgame::argv_finish(argv);
    let app_pid=proc_spawn_ex(argv,dir,"",true,"",true,true);
    require(app_pid>=0,"Failed to spawn KgameReview");
    var win=str("");
    var listed:u8[>..]=[];
    let deadline=clock_ns()+45000000000;
    while clock_ns()<deadline {
        sleep_ms(80);
        win=probe_review_window(tool,dir,listed);
        if win.len>0 { break; }
    }
    if win.len==0 {
        // SDL queues SIGTERM until the first event pump. A stalled AppKit
        // launch can otherwise block the entire suite in proc_wait forever.
        // This handle belongs only to the uninitialized disposable child.
        let _=proc_kill(app_pid,9);
        let _=proc_wait(app_pid);
        proc_close(app_pid);
        abort("Timed out waiting for KgameReview AX window");
    }
    require(write_file(str(dir,"/launch-",win,".json"),listed),"save launch metadata");
    let _=cmd([tool,"move-window","--window-id",win,"--app","KgameReview","--x","40","--y","40"],dir,true);
    let _=cmd([tool,"resize-window","--window-id",win,"--app","KgameReview","--width",str(w),"--height",str(h)],dir,true);
    return win,app_pid
}

fn respond(listener:i64,seen:i64&) -> bool {
    let client=net::accept(listener,0);
    if client<=0 { return true; }
    defer net::close(client);
    let _=net::set_timeout(client,1000,1000);
    var request:u8[>..]=[];
    var complete=false;
    while request.len<32768 {
        if net::read(client,request,16384)<=0 { break; }
        if request.len>0 && request[request.len-1]=='}' { complete=true; break; }
    }
    if !complete || !kgame::str_starts_with(request,"POST /offline HTTP/") ||
       !kgame::str_contains_ci(request,"kgame-offline-e2e") { return false; }
    let plan=kgame::str_contains_ci(request,kgame::plan_instructions());
    let first=kgame::str_contains_ci(request,"fixture-plan");
    let follow=kgame::str_contains_ci(request,"fixture-follow-up");
    let alpha=kgame::str_contains_ci(request,"fixture-alpha");
    let beta=kgame::str_contains_ci(request,"fixture-beta");
    let bit=if plan && first && !follow && !alpha && !beta { 1 }
        else if !plan && first && follow && !alpha && !beta { 2 }
        else if !plan && !first && !follow && alpha!=beta { if alpha { 4 } else { 8 } } else { 0 };
    if bit==0 || (seen & bit)!=0 { return false; }
    if bit>=4 && !kgame::str_contains_ci(request,".kwrok-worktrees/") { return false; }
    let text=if bit==1 { "## Offline plan\n\n- Inspect **context**\n- Check `notes.txt`\n\n```k\nlet ready = true;\n```" }
        else if bit==2 { "Offline follow-up complete\n\n```k\nlet ready = true;\n```" }
        else if bit==4 { "Alpha result" } else { "Beta result" };
    let body=str("data: {\"choices\":[{\"delta\":{\"content\":",kgame::kar_json_quote(text),"}}]}\n\ndata: [DONE]\n\n");
    let response=str("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nContent-Length: ",body.len,"\r\nConnection: close\r\n\r\n",body);
    if !net::write_all(client,response) { return false; }
    seen|=bit;
    true
}

// Run the scenario in its own process so a failed assertion still closes
// just the window whose identity the driver verified at launch.
fn scenario(exe:const u8[:],tool:const u8[:],target:const u8[:],dir:const u8[:],mode:const u8[:],w:i64,h:i64,listener:i64=0) -> bool {
    let win,app_pid=launch(tool,target,dir,mode=="studio",w,h);
    let output=str(dir,"/out-",mode);
    require(make_dir(output),"artifact directory");
    var argv:u8[>..]=[];
    for a in [exe,tool,win,if mode=="check-restart" { "--check-restart" } else { output[..] }] { kgame::argv_push(argv,a); }
    if mode!="studio" && mode!="check-restart" { kgame::argv_push(argv,str("--",mode)); }
    kgame::argv_finish(argv);
    let pid=proc_spawn_ex(argv,dir,"",true,"",true,true);
    var seen=0;
    var success=pid>=0;
    var log:u8[>..]=[];
    if pid>=0 {
        let deadline=clock_ns()+420000000000;
        var out_done=false; var err_done=false;
        while !out_done || !err_done {
            if listener>0 && !respond(listener,seen) { success=false; }
            let flags=proc_poll(pid,20);
            if flags<0 || clock_ns()>deadline || !success {
                let _=proc_kill(pid,15);
                success=false;
                break;
            }
            var text:u8[>..]=[];
            if !out_done && (flags & 1)!=0 && proc_read_out(pid,text,16384)<=0 { out_done=true; }
            if !err_done && (flags & 2)!=0 && proc_read_err(pid,text,16384)<=0 { err_done=true; }
            if text.len>0 { log.append(text); }
        }
        let status=proc_wait(pid);
        proc_close(pid);
        if status!=0 || (listener>0 && seen!=15) { success=false; }
    }
    let _=write_file(str(output,"/checks.log"),log);
    let _=proc_kill(app_pid,15);
    let _=proc_wait(app_pid);
    proc_close(app_pid);
    for _ in 0..25 {
        var rem:u8[>..]=[];
        if probe_review_window(tool,dir,rem).len==0 { break; }
        sleep_ms(60);
    }
    if !success {
        write_stdout(log);
        write_stdout(str("FAIL ",mode," ",w,"x",h,", offline request mask ",seen," ",output,"\n"));
        return false;
    }
    var checks=0;
    for c in log { if c=='\n' { checks++; } }
    write_stdout(str("PASS ",mode," ",w,"x",h," (",checks," checks) ",output,"\n"));
    true
}

fn run(tool:const u8[:],target:const u8[:],which:const u8[:]) {
    let args0=args();
    var exe:u8[>..]=[];
    require(realpath(args0[0],exe) && file_exists(tool) && is_dir(str(target,"/KgameReview.app")),"need desktop driver and KgameReview.app");
    let root=str(target,"/desktop-e2e-",time_ns());
    require(make_dir(root) && chmod(root,448),"fixture root");
    write_stdout(str("Desktop artifacts: ",root,"\n"));
    var ran=false;
    var failed=0;
    for name in ["workspace","turns","composer","attachments","multitask","worktree","automations","studio"] {
        let repeat=name=="workspace" || name=="composer" || name=="multitask" || name=="attachments";
        let count=if repeat { 2 } else { 1 };
        for k in count {
            let wide=repeat && k==1;
            if which!="all" && which!=name && (!repeat || which!=str(name,if wide { "-wide" } else { "-narrow" })) { continue; }
            ran=true;
            let dir=str(root,"/",name,if wide { "-wide" } else { "" });
            let medium=name=="studio" || name=="turns";
            let width=if wide { 1806 } else if medium { 1130 } else { 820 };
            let height=if wide { 1188 } else if medium { 764 } else { 540 };
            let listener=if name=="turns" { net::listen_tcp("127.0.0.1",0) } else { 0 };
            if name=="turns" { require(listener>0,"fixture listener"); }
            prepare(dir,name,if listener>0 { net::local_port(listener) } else { 0 });
            let ok=scenario(exe,tool,target,dir,name,width,height,listener);
            if listener>0 { net::close(listener); }
            if !ok { failed++; continue; }
            if name=="automations" { if !scenario(exe,tool,target,dir,"automations-restart",width,height) { failed++; } }
            if name=="workspace" { if !scenario(exe,tool,target,dir,"workspace-restart",width,height) { failed++; } }
            if name=="studio" {
                if !scenario(exe,tool,target,dir,"check-restart",width,height) { failed++; }
                if !scenario(exe,tool,target,dir,"check-approval",width,height) { failed++; }
            }
        }
    }
    require(ran,"unknown desktop scenario");
    require(failed==0,str(failed," desktop scenarios failed, see ",root));
}
