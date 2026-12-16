namespace kgame;
import std;
import os;
import json;
import kgpui;
import gfx;
import channel;

// Civil minutes deliberately ignore the repeated hour when daylight saving
// ends. A schedule only fires while the app is open, never as a catch-up.
extern fn flow_localtime(seconds:i64&, fields:i32&) -> u64 = "localtime_r";
struct FlowClock { stamp:i64, weekday:i64 }
fn flow_clock(seconds:i64) -> FlowClock {
    var t=seconds;
    var tm:i32[32]=[0;32];
    if flow_localtime(t,tm[0])==0 { return FlowClock {0,0}; }
    let year:i64=tm[5]+1900;
    let date=(year*100+tm[4]+1)*100+tm[3];
    FlowClock { (date*100+tm[2])*100+tm[1],tm[6] }
}
fn flow_now() -> FlowClock { flow_clock(time_ns()/1000000000) }
fn digits2(n:i64) -> u8[>..] { if n<10 { str("0",n) } else { str(n) } }
fn flow_time(hm:i64) -> u8[>..] { str(digits2(hm/100%100),":",digits2(hm%100)) }
fn flow_parse_time(t:const u8[:]) -> i64 {
    if t.len!=5 || t[2]!=':' { return -1; }
    for i in [0,1,3,4] { if t[i]<'0' || t[i]>'9' { return -1; } }
    let h=parse_i64_prefix(t[..2]);
    let m=parse_i64_prefix(t[3..]);
    if h>23 || m>59 { return -1; }
    h*100+m
}
fn flow_parse_schedule_time(t:const u8[:], hourly:bool) -> i64 {
    let exact=flow_parse_time(t);
    if exact>=0 || !hourly || t.len==0 { return exact; }
    let sub=if t[0]==':' { t[1..] } else { t };
    if sub.len==0 || sub.len>2 { return -1; }
    for c in sub { if c<'0' || c>'9' { return -1; } }
    let m=parse_i64_prefix(sub);
    if m<0 || m>59 { return -1; }
    m
}
let FLOW_STATUS:i64=0;
let FLOW_DIFF:i64=1;
let FLOW_AGENT:i64=2;
// Existing schedules persist their numeric action. Do not reinterpret existing
// Git checks as permission to run a game.
let FLOW_SMOKE:i64=3;
let FLOW_REGRESSION:i64=4;
fn flow_kind_slot(kind:i64) -> i64 {
    if kind>=FLOW_SMOKE { kind-FLOW_SMOKE } else { kind }
}
fn flow_slot_kind(app:AppState&,slot:i64) -> i64 {
    if app.flow.game_checks && slot<FLOW_AGENT { FLOW_SMOKE+slot } else { slot }
}
let FLOW_LIMIT:i64=64;
let FLOW_FILE_LIMIT:i64=4194304;

// Git workers can fork while a save holds a lock. O_CLOEXEC closes the
// child's copy at exec, but close alone leaves the flock held until then.
// Unlock our shared open file description at the end of the critical section.
fn flow_unlock(fd:i32) {
    if fd<0 { return; }
    let _=kar_c_flock(fd,8); // LOCK_UN
    kar_unlock_fd(fd);
}
struct Automation {
    id:i64, name:Span, dir:Span, kind:i64, prompt:Span, backend:i64, model:Span,
    cadence:i64=1, hm:i64=900, weekday:i64=1, enabled:bool=false, last:i64=0,
    memory:Span=Span {0,0}, memory_on:bool=true,
}
struct FlowRun {
    id:i64, stamp:i64, name:Span, dir:Span, chat:Span, detail:Span,
    pending:bool=false, ok:bool=false, sid:i64= -1,
    // A claimed schedule can wait for its own CLI without delaying others.
    // After a crash only the ordinary pending record survives, never a replay.
    check_until:i64=0, checking:Automation=Automation {..},
}
struct FlowJob { id:i64, worker:i64, pipe:channel::ByteChannel }
struct FlowState {
    file:Span, revision:i64=0, readonly:bool=false, checked:i64= -1,
    fingerprint:u64=0, write_pending:bool=false, retry_at:i64=0,
    locked:bool=false, claim_retry_at:i64=0,
    run_lock:i32= -1, observing:bool=false, observe_at:i64=0,
    failures:i64=0,
    menu:i64=0, last_menu:i64=0, cursor:i64=0, anchor:kgpui::Rect,
    menu_id:i64=0, menu_enabled:bool=false,
    pointer:kgpui::Point=kgpui::Point {-1,-1},
    menu_models:Span[BACKEND_COUNT]=[Span {0,-1};BACKEND_COUNT],
    explore:bool=false, filters:bool=false, template_visibility:i64=0,
    live_agent:bool=false, invalid:i64=0, editing:bool=false, deleting:i64= -1, detail:i64= -1,
    delete_focus:i64=0, history:bool=false, schedule_open:bool=true,
    game_checks:bool=false, draft:Automation=Automation {..},
    testing_id:i64=0, editing_memory:bool=false,
    tool_names:Span[64]=[Span {0,0};64], tool_count:i64=0,
}
fn flow_due(a:Automation,c:FlowClock) -> bool {
    if !a.enabled || c.stamp<=a.last || c.stamp%100!=a.hm%100 { return false; }
    if a.cadence==0 { return true; }
    if c.stamp%10000!=a.hm { return false; }
    a.cadence==1 || (a.cadence==2 && c.weekday>0 && c.weekday<6) || (a.cadence==3 && a.weekday==c.weekday)
}
fn flow_number(n:json::Node?,key:const u8[:]) -> i64 {
    let v,ok=json::as_i64(json::member(n,key));
    if ok { v } else { -1 }
}
fn flow_stamp_valid(stamp:i64) -> bool {
    if stamp<100001010000 || stamp>999912312359 || stamp%100>=60 || stamp/100%100>=24 { return false; }
    let year=stamp/100000000;
    let month=stamp/1000000%100;
    let day=stamp/10000%100;
    let leap=year%4==0 && (year%100!=0 || year%400==0);
    let days=[31,if leap { 29 } else { 28 },31,30,31,30,31,31,30,31,30,31];
    month>0 && month<=12 && day>0 && day<=days[month-1]
}
fn flow_identity_valid(name:const u8[:],dir:const u8[:]) -> bool {
    if name.len>192 || trim_slice(name).len==0 || !kgpui::valid_utf8(name) ||
       dir.len==0 || dir.len>4096 || dir[0]!='/' || !kgpui::valid_utf8(dir) { return false; }
    for b in name { if b<32 || b==127 { return false; } }
    for b in dir { if b==0 { return false; } }
    true
}
fn flow_valid(app:AppState&,a:Automation) -> bool {
    if a.id<=0 || !flow_identity_valid(app.txt(a.name),app.txt(a.dir)) || a.hm<0 || a.hm>2359 || a.hm%100>=60 ||
       a.weekday<0 || a.weekday>6 || a.cadence<0 || a.cadence>3 || a.kind<0 || a.kind>FLOW_REGRESSION ||
       (a.last!=0 && !flow_stamp_valid(a.last)) || a.backend<0 || a.backend>=BACKEND_COUNT || a.model.len>256 { return false; }
    if a.memory.len>4096 || !kgpui::valid_utf8(app.txt(a.memory)) { return false; }
    for b in app.txt(a.memory) { if b==0 { return false; } }
    if a.kind!=FLOW_AGENT { return a.prompt.len==0 && a.memory.len==0; }
    let p=trim_slice(app.txt(a.prompt));
    for b in p { if b==0 { return false; } }
    p.len>0 && a.prompt.len<=8192 && p[0]!='/' && kgpui::valid_utf8(p) && model_id_ok(app.txt(a.model))
}
// Reject ambiguous objects such as two conflicting "enabled" or "kind" keys.
fn flow_record(n:json::Node?) -> bool {
    guard n else { return false; }
    match n.val { Obj o => { if o.count>32 { return false; } }, _ => { return false; }, }
    var field=n.first;
    while field {
        var other=field.next;
        while other {
            if str_eq(field.key,other.key) { return false; }
            other .= other.next;
        }
        field .= field.next;
    }
    true
}
fn load_automations(app:AppState&,path:const u8[:]) -> bool {
    // Reload must never orphan a worker, overwrite an in-flight claim or
    // silently discard a result waiting for storage to become available.
    if app.flow_jobs.len>0 || app.flow.live_agent || app.flow.write_pending || app.flow.run_lock>=0 { return false; }
    let filename=str(path);
    app.flow=FlowState {file:app.put_txt(filename),readonly:true,..};
    app.flows.clear();
    app.flow_runs.clear();
    defer {
        if app.flow.readonly {
            app.flows.clear();
            app.flow_runs.clear();
        }
    }
    var raw:u8[>..]=[];
    if stat_kind(filename,false)!=0 {
        if stat_kind(filename,false)!=1 || stat_size(filename,false)>FLOW_FILE_LIMIT ||
           !read_file(filename,raw) || raw.len>FLOW_FILE_LIMIT || !kgpui::valid_utf8(raw) { return false; }
        var nodes:json::Node[>..]=[];
        var decoded:u8[>..]=[];
        let root,err=json::parse(raw,nodes,decoded);
        if err.len>0 || !flow_record(root) || flow_number(root,"version")!=1 { return false; }
        app.flow.revision=flow_number(root,"revision");
        if app.flow.revision<=0 || app.flow.revision>=9223372036854775807 { return false; }
        app.flow.fingerprint=hash(raw);
        let items=json::member(root,"items");
        guard items else { return false; }
        match items.val { Arr => {}, _ => { return false; }, }
        var n=items.first;
        while n {
            let enabled=flow_number(n,"enabled");
            if !flow_record(n) || (enabled!=0 && enabled!=1) { return false; }
            let a=Automation {
                id:flow_number(n,"id"), name:app.put_txt(kar_json_field(n,"name")), dir:app.put_txt(kar_json_field(n,"dir")),
                kind:flow_number(n,"kind"), prompt:app.put_txt(kar_json_field(n,"prompt")), backend:flow_number(n,"backend"),
                model:app.put_txt(kar_json_field(n,"model")), cadence:flow_number(n,"cadence"), hm:flow_number(n,"hm"),
                weekday:flow_number(n,"weekday"),enabled:enabled==1,last:flow_number(n,"last"),
                memory:app.put_txt(kar_json_field(n,"memory")),memory_on:flow_number(n,"memory_on")!=0,
            };
            if !flow_valid(app,a) || app.flows.len>=FLOW_LIMIT { return false; }
            for old in app.flows { if old.id==a.id { return false; } }
            app.flows.push(a);
            n .= n.next;
        }
        let history=json::member(root,"runs");
        guard history else { return false; }
        match history.val { Arr => {}, _ => { return false; }, }
        var r=history.first;
        var probed=false;
        while r {
            if app.flow_runs.len>=FLOW_LIMIT || !flow_record(r) { return false; }
            let state=flow_number(r,"state");
            let stamp=flow_number(r,"stamp");
            let name=kar_json_field(r,"name");
            let dir=kar_json_field(r,"dir");
            let chat=kar_json_field(r,"chat");
            let detail=kar_json_field(r,"detail");
            if flow_number(r,"id")<=0 || !flow_stamp_valid(stamp) || state<0 || state>2 ||
               !flow_identity_valid(name,dir) || (chat.len>0 && !kar_valid_id(chat)) || detail.len>4096 { return false; }
            // A pending record can be an active run in another window.
            // A process crash releases its file lock automatically.
            if state==2 && !probed {
                let fd=kar_lock_dir(filename);
                app.flow.observing=fd<0;
                flow_unlock(fd);
                probed=true;
            }
            app.flow_runs.push(FlowRun {id:flow_number(r,"id"),stamp:stamp,name:app.put_txt(name),dir:app.put_txt(dir),
                chat:app.put_txt(chat),detail:if state==2 && !app.flow.observing { app.put_txt(tr(app.zh_locale,"上次运行中断","Interrupted")) }
                else { app.put_txt(detail) },pending:state==2 && app.flow.observing,ok:state==1,..});
            r .= r.next;
        }
    }
    app.flow.readonly=false;
    true
}
fn save_automations(app:AppState&) -> bool {
    app.flow.locked=false;
    if app.flow.file.len==0 || app.flow.readonly || app.flow.observing || app.flow.revision>=9223372036854775806 { return false; }
    let path=app.txt(app.flow.file);
    let lock=kar_lock_dir(path_dirname(path));
    if lock<0 { app.flow.locked=true; return false; }
    defer flow_unlock(lock);
    // Compare the whole saved snapshot under the lock. An external edit
    // can change the target or turn a schedule off without bumping revision.
    if stat_kind(path,false)!=0 {
        var raw:u8[>..]=[];
        if app.flow.revision==0 || stat_kind(path,false)!=1 || stat_size(path,false)>FLOW_FILE_LIMIT ||
           !read_file(path,raw) || hash(raw)!=app.flow.fingerprint { return false; }
    } else if app.flow.revision!=0 { return false; }
    let rev=app.flow.revision+1;
    var out=str("{\"version\":1,\"revision\":",rev,",\"items\":[");
    for i in app.flows.len {
        if i>0 { out.push(','); }
        let a=app.flows[i];
        format(out,"{\"id\":",a.id,",\"name\":",kar_json_quote(app.txt(a.name)),",\"dir\":",kar_json_quote(app.txt(a.dir)),
            ",\"kind\":",a.kind,",\"prompt\":",kar_json_quote(app.txt(a.prompt)),",\"backend\":",a.backend,",\"model\":",kar_json_quote(app.txt(a.model)),
            ",\"memory\":",kar_json_quote(app.txt(a.memory)),",\"memory_on\":",if a.memory_on { 1 } else { 0 },
            ",\"cadence\":",a.cadence,",\"hm\":",a.hm,",\"weekday\":",a.weekday,",\"enabled\":",if a.enabled { 1 } else { 0 },",\"last\":",a.last,"}");
    }
    out.append("],\"runs\":[");
    var pending=false;
    for i in app.flow_runs.len {
        if i>0 { out.push(','); }
        let r=app.flow_runs[i];
        if r.pending { pending=true; }
        format(out,"{\"id\":",r.id,",\"stamp\":",r.stamp,",\"name\":",kar_json_quote(app.txt(r.name)),",\"dir\":",kar_json_quote(app.txt(r.dir)),
            ",\"chat\":",kar_json_quote(app.txt(r.chat)),",\"detail\":",kar_json_quote(app.txt(r.detail)),",\"state\":",if r.pending { 2 } else if r.ok { 1 } else { 0 },"}");
    }
    out.append("]}\n");
    if out.len>FLOW_FILE_LIMIT { return false; }
    let staging=str(path,".",getpid(),".tmp");
    if !write_file_atomic(staging,out) { return false; }
    // The atomic rename replaces the inode. Lock the replacement first so
    // no other window can mistake an active run for an interrupted one.
    let next=if pending { kar_lock_dir(staging) } else { -1 };
    if (pending && next<0) || !chmod(staging,384) || !rename_file(staging,path) {
        flow_unlock(next);
        let _=delete_file(staging);
        return false;
    }
    flow_unlock(app.flow.run_lock);
    app.flow.run_lock=next;
    app.flow.revision=rev;
    app.flow.fingerprint=hash(out);
    app.flow.write_pending=false;
    true
}
fn flow_workspace(app:AppState&,a:Automation) -> i64 {
    for i in app.worktrees.len { if str_eq(app.txt(app.worktrees[i].path),app.txt(a.dir)) { return i; } }
    -1
}
fn flow_busy(app:AppState&,id:i64) -> bool {
    for r in app.flow_runs { if r.id==id && r.pending { return true; } }
    false
}
fn flow_error(app:AppState&,now:i64) {
    show_toast(app,tr(app.zh_locale,"无法保存自动化，请检查文件权限或重新打开应用","Could not save automations. Check permissions or reopen the app."),true,now);
}
fn flow_finish(app:AppState&,id:i64,ok:bool,text:const u8[:],now:i64) {
    for i in app.flow_runs.len {
        if app.flow_runs[i].id!=id || !app.flow_runs[i].pending { continue; }
        app.flow_runs[i].pending=false;
        app.flow_runs[i].check_until=0;
        app.flow_runs[i].checking=Automation {..};
        app.flow_runs[i].ok=ok;
        if !ok { app.flow.failures++; }
        app.flow_runs[i].detail=app.put_txt(text[..utf8_limit(text,4096)]);
        if !save_automations(app) {
            if !app.flow.write_pending { flow_error(app,now); }
            app.flow.write_pending=true;
            app.flow.retry_at=now+1000;
        }
        return;
    }
}
// Only fixed read-only git operations run locally. Never interpret saved
// prompt text as a shell command, including slash commands.
// Keep draining both pipes after the preview fills. This bounds worker memory
// without blocking a large diff on a full stdout or stderr pipe.
fn flow_git_part(dir:const u8[:],kind:i64,staged:bool,out:u8[>..]&) -> bool {
    var argv:u8[>..]=[];
    for arg in ["/usr/bin/git","--no-optional-locks","--no-lazy-fetch","-c","core.fsmonitor=false","-c","color.ui=false"] { argv_push(argv,arg); }
    if kind==FLOW_STATUS {
        for arg in ["status","-sb"] { argv_push(argv,arg); }
    } else {
        argv_push(argv,"diff");
        if staged { argv_push(argv,"--cached"); }
        for arg in ["--no-ext-diff","--no-textconv","--stat"] { argv_push(argv,arg); }
    }
    argv_finish(argv);
    let pid=proc_spawn_ex(argv,dir,"",true,"",true,true);
    if pid<0 { return false; }
    defer proc_close(pid);
    let deadline=clock_ns()+3000000000;
    var stdout_done=false;
    var stderr_done=false;
    var err:u8[>..]=[];
    var chunk:u8[>..]=[];
    while !stdout_done || !stderr_done {
        let state=proc_poll(pid,20);
        if state<0 || clock_ns()>deadline {
            let _=proc_kill(pid,9);
            let _=proc_wait(pid);
            out.clear();
            return false;
        }
        if !stdout_done && (state&1)!=0 {
            chunk.clear();
            if proc_read_out(pid,chunk,65536)<=0 { stdout_done=true; }
            else { out.append(chunk[..min(chunk.len,4100-out.len)]); }
        }
        if !stderr_done && (state&2)!=0 {
            chunk.clear();
            if proc_read_err(pid,chunk,8192)<=0 { stderr_done=true; }
            else { err.append(chunk[..min(chunk.len,4100-err.len)]); }
        }
    }
    if proc_wait(pid)==0 { return true; }
    out.clear();
    out.append(err);
    false
}

// Branch names, paths and diagnostics can contain bytes that JSON and the
// native accessibility tree cannot represent. Truncate on a scalar boundary.
fn flow_preview(src:const u8[:],limit:i64,out:u8[>..]&) {
    var i=0;
    let room=limit-out.len;
    if room<4 { return; }
    while i<src.len {
        let cp,n=kgpui::utf8_decode(src,i);
        let invalid=(cp==0xfffd && n==1) || (cp<32 && cp!=9 && cp!=10);
        let len=if invalid { 3 } else { n };
        if out.len+len>limit {
            let end=utf8_limit(out,limit-4);
            let clipped=str(out[..end]);
            out.clear();
            out.append(clipped);
            out.append("…\n");
            return;
        }
        if invalid { out.append("�"); } else { out.append(src[i..i+n]); }
        i+=n;
    }
}
fn flow_git_report(dir:const u8[:],kind:i64,out:u8[>..]&) -> bool {
    out.clear();
    if kind!=FLOW_STATUS && kind!=FLOW_DIFF { return false; }
    var work:u8[>..]=[];
    var index:u8[>..]=[];
    if !flow_git_part(dir,kind,false,work) { flow_preview(work,4096,out); return false; }
    if kind==FLOW_DIFF && !flow_git_part(dir,kind,true,index) { flow_preview(index,4096,out); return false; }
    // Reserve room for the index even if the working copy alone fills the preview.
    flow_preview(work,if index.len>0 { 4088-min(2048,index.len+4) } else { 4096 },out);
    if index.len>0 { out.append("[index]\n"); flow_preview(index,4096,out); }
    true
}
// Run the bundled launcher, never a project's Python file. The project
// supplies only game data and KX sources. No shell or server is involved.
fn flow_game_report(dir:const u8[:],kind:i64,bundle:const u8[:],zh:bool,report:u8[>..]&) -> bool {
    report.clear();
    if !game_is_project(dir) || (kind!=FLOW_SMOKE && kind!=FLOW_REGRESSION) {
        report.append(tr(zh,"请在项目中选择含 game.json、game.k 和 run.py 的游戏目录","Select a game folder containing game.json, game.k and run.py"));
        return false;
    }
    let mode=if kind==FLOW_SMOKE { "--check" } else { "--regression" };
    let launcher=str("__file__='run.py'\n",game_sources[2]);
    var output:u8[>..]=[];
    var err:u8[>..]=[];
    let a=str("KRUN=",bundle,"/Helpers/krun");
    let b=str("KRUN_KNIX_BIN=",bundle,"/Helpers/knix");
    let code=if bundle.len>0 {
        run_cmd_sync(["/usr/bin/env","-i","PATH=/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin",a,b,"/usr/bin/python3","-I","-c",launcher,mode],dir,output,err,180000)
    } else {
        run_cmd_sync(["/usr/bin/python3","-I","-c",launcher,mode],dir,output,err,180000)
    };
    let ok=code==0 && str_contains_ci(output,"PASS KX / KRun");
    if ok || err.len==0 { flow_preview(output,4096,report); }
    else { flow_preview(err,4096,report); }
    if report.len==0 { report.append(tr(zh,"游戏测试未返回结果，请检查 KRun 和 Python 3","Game check returned no result. Check KRun and Python 3.")); }
    ok
}
thread_fn flow_local(var dir:u8[>..],kind:i64,var bundle:u8[>..],zh:bool,pipe:channel::ByteChannel) {
    defer channel::close(pipe);
    var report:u8[>..]=[];
    let ok=if kind>=FLOW_SMOKE { flow_game_report(dir,kind,bundle,zh,report) } else { flow_git_report(dir,kind,report) };
    var result:u8[>..]=[];
    result.push(if ok { 1 } else { 0 });
    result.append(report);
    let _=channel::try_send(pipe,result);
}
fn flow_cli_status(app:AppState&,b:i64) -> CliStatus {
    if !provider_login_backend(b) { return CliStatus.None; }
    for rt in app.runtimes {
        if rt.backend_id!=b { continue; }
        if rt.cli_status==CliStatus.SignedIn && cli_jobs[b-6].recheck { return CliStatus.Checking; }
        return rt.cli_status;
    }
    CliStatus.None
}
fn flow_checking_login(app:AppState&,a:Automation) -> bool {
    let b=a.backend;
    if a.kind!=FLOW_AGENT || !provider_login_backend(b) ||
       ((app.enabled_clis & (1<<(b-6)))==0 && provider_cli_needs_model(app,b)) { return false; }
    let status=flow_cli_status(app,b);
    status==CliStatus.Pending || status==CliStatus.Checking
}
fn flow_start(app:AppState&,index:i64,c:FlowClock,manual:bool,now:i64) -> bool {
    if index<0 || index>=app.flows.len { return false; }
    let a=app.flows[index];
    if !manual && !flow_due(a,c) { return false; }
    flow_claim(app,index,a,c,manual,now)
}

// Event rules have no schedule row (index -1). They still need the same
// bounded history, exclusive claim and durable chat association.
fn flow_claim(app:AppState&,index:i64,a:Automation,c:FlowClock,manual:bool,now:i64) -> bool {
    if app.flow.readonly || app.flow.observing || !flow_stamp_valid(c.stamp) ||
       !flow_valid(app,a) || flow_busy(app,a.id) { return false; }
    // Drop only a finished record. A slow first job must not prevent every
    // other scheduled task or manual run from starting.
    var evict= -1;
    var prior=FlowRun {..};
    if app.flow_runs.len>=FLOW_LIMIT {
        for i in app.flow_runs.len { if !app.flow_runs[i].pending { evict=i; break; } }
        if evict<0 { return false; }
        prior=app.flow_runs[evict];
        for i in evict+1..app.flow_runs.len { app.flow_runs[i-1]=app.flow_runs[i]; }
        let _=app.flow_runs.pop();
    }
    // A manual start in its scheduled minute also consumes that slot.
    if index>=0 && flow_due(a,c) { app.flows[index].last=c.stamp; }
    app.flow_runs.push(FlowRun {id:a.id,name:a.name,dir:a.dir,stamp:c.stamp,pending:true,..});
    let ri=app.flow_runs.len-1;
    let wait=index>=0 && !manual && flow_checking_login(app,a);
    if wait {
        app.flow_runs[ri].check_until=now+CLI_CHECK_MS;
        app.flow_runs[ri].checking=app.flows[index];
        app.flow_runs[ri].detail=app.put_txt(tr(app.zh_locale,"正在检查 CLI 登录状态","Checking CLI sign-in"));
    }
    if !save_automations(app) {
        if index>=0 { app.flows[index]=a; }
        let _=app.flow_runs.pop();
        if evict>=0 {
            app.flow_runs.push(prior);
            var j=app.flow_runs.len-1;
            while j>evict { app.flow_runs[j]=app.flow_runs[j-1]; j--; }
            app.flow_runs[evict]=prior;
        }
        if app.flow.locked && !manual && index>=0 { app.flow.claim_retry_at=now+1000; }
        else { flow_error(app,now); }
        return false;
    }
    if evict>=0 && app.flow.detail>=evict {
        app.flow.detail=if app.flow.detail==evict { -1 } else { app.flow.detail-1 };
    }
    if wait { app.flow.live_agent=true; return true; }
    if index<0 && !manual && a.kind<FLOW_AGENT {
        // Existing event callers expect the local report immediately.
        let dir=str(app.txt(a.dir));
        let git=str(dir,"/.git");
        var detail:u8[>..]=[];
        let ok=(is_dir(git) || file_exists(git)) && flow_git_report(dir,a.kind,detail);
        flow_finish(app,a.id,ok,if detail.len>0 { detail[..] } else if ok { tr(app.zh_locale,"没有变更","No changes") }
            else { tr(app.zh_locale,"Git 运行失败","Git check failed") },now);
        return true;
    }
    flow_launch(app,a,ri,now)
}
// Only notes the user explicitly entered for this automation travel with
// its prompt. Never borrow another task's history, files or hidden state.
fn flow_message(app:AppState&,a:Automation) -> Span {
    if !a.memory_on || a.memory.len==0 || a.kind!=FLOW_AGENT { return a.prompt; }
    let message=str(app.txt(a.prompt),"\n\n",tr(app.zh_locale,"自动化记忆","Automation memory"),"\n",app.txt(a.memory));
    app.put_txt(message)
}
fn flow_launch(app:AppState&,a:Automation,ri:i64,now:i64) -> bool {
    let wi=flow_workspace(app,a);
    let dir=str(app.txt(a.dir));
    let zh=app.zh_locale;
    let git=str(dir,"/.git");
    let pi=if wi>=0 { find_project_idx(app,app.worktrees[wi].project_id) } else { -1 };
    let expects_git=a.kind<FLOW_AGENT || (a.kind==FLOW_AGENT && pi>=0 && app.projects[pi].is_git);
    if wi<0 || !is_dir(dir) {
        flow_finish(app,a.id,false,tr(zh,"工作树不存在，请重新选择","Worktree unavailable. Choose a new target."),now);
    } else if expects_git && !is_dir(git) && !file_exists(git) {
        // If a linked worktree was removed, Git would otherwise walk up the
        // directory tree and silently inspect an unrelated parent repository.
        flow_finish(app,a.id,false,tr(zh,"目标目录不是 Git 工作树","Target is not a Git worktree"),now);
    } else if a.kind!=FLOW_AGENT {
        let pipe=channel::open_bytes(1,8192);
        let worker=thread_spawn(flow_local,str(dir),a.kind,provider_cli_bundle(),zh,pipe);
        app.flow_jobs.push(FlowJob {a.id,worker,pipe});
    } else {
        let model=str(app.txt(a.model));
        let store=str(app.txt(app.kar_store_dir));
        var cid:u8[>..]=[];
        let login=flow_cli_status(app,a.backend);
        if login==CliStatus.SignedOut || login==CliStatus.Failed {
            let reason=if login==CliStatus.SignedOut {
                tr(zh,"CLI 未登录或登录已过期，请在设置中重新登录","CLI signed out or login expired. Sign in again in Settings.")
            } else { tr(zh,"CLI 登录验证失败，请在设置中重试","CLI sign-in check failed. Retry in Settings.") };
            flow_finish(app,a.id,false,str(backend_name(a.backend)," · ",reason),now);
            return true;
        }
        if store.len==0 || !model_configured(app,a.backend) || !kar_create_chat(store,backend_name(a.backend),runtime_bin_for_backend(app,a.backend),dir,model,cid) {
            flow_finish(app,a.id,false,tr(zh,"模型不可用或无法创建对话","Model unavailable or chat creation failed"),now);
            return true;
        }
        let sid=alloc_id(app);
        let prov=backend_to_provider(a.backend);
        app.sessions.push(SessionInfo {id:sid,worktree_id:app.worktrees[wi].id,kar_chat_id:app.put_txt(cid),provider:prov,model:a.model,
            title:a.name,age:app.put_txt("new"),permission:PermissionMode.AskBeforeEdits,..});
        app.kar_total_chats=count_kar_store_chats(store);
        app.flow_runs[ri].sid=sid;
        app.flow_runs[ri].chat=app.sessions[app.sessions.len-1].kar_chat_id;
        // Store the run-to-chat association before launching the provider so
        // that interrupted tasks remain traceable on the next launch.
        if !save_chat_preferences(app,app.sessions.len-1) || !save_automations(app) {
            app.sessions[app.sessions.len-1].status=AgentStatus.Error;
            flow_finish(app,a.id,false,tr(zh,"未能保存会话，任务未发送","Could not save the chat. No task sent."),now);
            return true;
        }
        let message=flow_message(app,a);
        app.messages.push(ChatMsg {id:alloc_id(app),session_id:sid,kind:MsgKind.UserPrompt,provider:prov,
            title:app.put_txt("You"),body:message,timestamp:app.put_txt("now"),expanded:true,..});
        if !run_assistant_turn(app,sid,str(app.txt(message)),dir,now) {
            flow_finish(app,a.id,false,tr(zh,"未能发送任务","Could not start the task"),now);
        } else { app.flow.live_agent=true; }
    }
    true
}
fn poll_automations(app:AppState&,now:i64,seconds:i64) -> bool {
    if app.flow.observing {
        if now<app.flow.observe_at || app.flow.editing || seconds<0 { return false; }
        app.flow.observe_at=now+1000;
        let path=str(app.txt(app.flow.file));
        if stat_kind(path,false)==1 {
            let fd=kar_lock_dir(path);
            if fd<0 { return false; }
            flow_unlock(fd);
        }
        let _=load_automations(app,path);
        return true;
    }
    let retry=app.flow.claim_retry_at>0 && now>=app.flow.claim_retry_at;
    let schedule=seconds>=0 && !app.flow.readonly && app.flows.len>0 && (app.flow.checked!=seconds/60 || retry);
    if app.flow.write_pending && now>=app.flow.retry_at && !app.flow.readonly {
        if !save_automations(app) { app.flow.retry_at=now+5000; }
    }
    // The scheduler can be disabled while a process is still finishing.
    // Always reap its pipes and thread, including on shutdown.
    if app.flow_jobs.len==0 && !app.flow.live_agent && !schedule { return false; }
    var changed=false;
    var j=app.flow_jobs.len;
    while j>0 {
        j--;
        let job=app.flow_jobs[j];
        if !channel::is_closed(job.pipe) { continue; }
        let _=thread_wait(job.worker);
        var raw:u8[>..]=[];
        let ok=channel::try_recv(job.pipe,raw)==1 && raw.len>0 && raw[0]==1;
        channel::release(job.pipe);
        app.flow_jobs[j]=app.flow_jobs[app.flow_jobs.len-1];
        let _=app.flow_jobs.pop();
        let text=if raw.len>1 { trim_slice(raw[1..]) } else { "" };
        flow_finish(app,job.id,ok,if text.len>0 { text } else if ok { tr(app.zh_locale,"没有变更","No changes") } else { tr(app.zh_locale,"Git 运行失败","Git check failed") },now);
        changed=true;
    }
    app.flow.live_agent=false;
    for ri in app.flow_runs.len {
        let r=app.flow_runs[ri];
        if r.pending && r.check_until>0 {
            var current=false;
            for a in app.flows { if a==r.checking { current=true; break; } }
            if !current {
                flow_finish(app,r.id,false,tr(app.zh_locale,"任务已更改或暂停，未发送","Task changed or paused. Nothing sent."),now);
            } else if now>=r.check_until {
                flow_finish(app,r.id,false,tr(app.zh_locale,"CLI 登录检查超时，任务未发送","CLI sign-in check timed out. Nothing sent."),now);
            } else if flow_checking_login(app,r.checking) {
                app.flow.live_agent=true;
                continue;
            } else {
                app.flow_runs[ri].check_until=0;
                app.flow_runs[ri].checking=Automation {..};
                app.flow_runs[ri].detail=arena_empty();
                let _=flow_launch(app,r.checking,ri,now);
            }
            changed=true;
            continue;
        }
        if !r.pending || r.sid<0 { continue; }
        if session_running(app,r.sid) { app.flow.live_agent=true; continue; }
        let si=find_session_idx(app,r.sid);
        let ok=si>=0 && app.sessions[si].status==AgentStatus.Ready;
        flow_finish(app,r.id,ok,if ok { tr(app.zh_locale,"查看对话","View chat") } else { tr(app.zh_locale,"任务中断或失败","Task interrupted or failed") },now);
        changed=true;
    }
    if schedule {
        app.flow.checked=seconds/60;
        app.flow.claim_retry_at=0;
        let c=flow_clock(seconds);
        for i in app.flows.len {
            if flow_due(app.flows[i],c) && flow_start(app,i,c,false,now) { changed=true; }
        }
    }
    changed
}
fn stop_automations(app:AppState&) {
    for i in app.flow_runs.len {
        let r=app.flow_runs[i];
        if r.pending && r.check_until>0 {
            flow_finish(app,r.id,false,tr(app.zh_locale,"退出时仍在检查登录，任务未发送","Closed during sign-in check. Nothing sent."),0);
        }
    }
    while app.flow_jobs.len>0 {
        if !poll_automations(app,0,-1) { sleep_ms(8); }
    }
    let _=poll_automations(app,0,-1);
    if app.flow.write_pending { let _=save_automations(app); }
    flow_unlock(app.flow.run_lock);
    app.flow.run_lock= -1;
}

// A launchd tick has no desktop event loop. Only claim its starting minute,
// then drain the workers and CLI checks owned by this process. Never wait on
// or cancel another window's pending record.
fn flow_cli_tick(app:AppState&,seconds:i64,limit_ms:i64=600000) -> i64,bool {
    if app.flow.readonly || app.flow.file.len==0 || app.flow.live_agent || app.flow.editing || app.flow.run_lock>=0 ||
       app.flow_jobs.len>0 || app.streams.len>0 || app.flow.write_pending { return 0,false; }
    if app.flow.observing { return 0,true; }
    let start=clock_ns()/1000000;
    let before=app.flow.failures;
    let c=flow_clock(seconds);
    var login=false;
    for a in app.flows {
        if flow_due(a,c) && flow_checking_login(app,a) { login=true; }
    }
    for r in app.event_rules {
        if r.enabled && flow_checking_login(app,Automation {kind:r.kind,backend:r.backend,..}) { login=true; }
    }
    if login { let _=provider_login_tick(app,start); }
    let _=poll_automations(app,start,seconds);
    var fired:i64=0;
    var events=app.event_rules.len>0;
    var ok=true;
    var write_deadline:i64=0;
    while true {
        let now=clock_ns()/1000000;
        let expired=now-start>=limit_ms;
        if login && provider_login_busy() { let _=provider_login_tick(app,now); }
        if events && !expired && (!login || !provider_login_busy()) {
            fired=poll_event_rules(app,now);
            events=false;
        }
        let _=poll_ai_stream(app,now);
        for i in app.flow_runs.len {
            let r=app.flow_runs[i];
            if !r.pending || r.sid<0 || !session_running(app,r.sid) { continue; }
            let li=agent_loop_idx(app,r.sid);
            let approval=li>=0 && app.agent_loops[li].waiting_approval;
            if !approval && !expired { continue; }
            stop_live_ai_stream(app,r.sid,now);
            flow_finish(app,r.id,false,if approval {
                tr(app.zh_locale,"后台任务需要审批，已停止","Background task stopped because approval was required")
            } else { tr(app.zh_locale,"后台任务超时，已停止","Background task timed out") },now);
        }
        if expired { ok=false; break; }
        let retry=app.flow.claim_retry_at>0 && now-start<5000 && time_ns()/60000000000==seconds/60;
        let _=poll_automations(app,now,if retry { seconds } else { -1 });
        if !app.flow.write_pending { write_deadline=0; }
        else if write_deadline==0 { write_deadline=now+5000; }
        if !events && app.flow_jobs.len==0 && !app.flow.live_agent &&
           (!retry || app.flow.claim_retry_at==0) && (!app.flow.write_pending || now>=write_deadline) {
            break;
        }
        sleep_ms(12);
    }
    stop_automations(app);
    if login { provider_login_stop(); }
    for a in app.flows { if flow_due(a,c) { ok=false; } }
    return fired,ok && !app.flow.write_pending && app.flow.failures==before;
}

let FLOW_NEW:i64=2500;
let FLOW_BACK:i64=2501;
let FLOW_SAVE:i64=2502;
let FLOW_ENABLE:i64=2503;
let FLOW_DELETE:i64=2504;
let FLOW_CONFIRM:i64=2505;
let FLOW_CANCEL:i64=2506;
let FLOW_TARGET:i64=2507;
let FLOW_PROVIDER:i64=2508;
let FLOW_DAY:i64=2509;
let FLOW_KIND:i64=2510;
let FLOW_TRIGGER:i64=2513;
let FLOW_SETTINGS:i64=2514;
let FLOW_HISTORY:i64=2515;
let FLOW_TEST:i64=2516;
let FLOW_TOOLS:i64=2517;
let FLOW_MEMORY:i64=2518;
let FLOW_FORGET:i64=2519;
let FLOW_CADENCE:i64=2520;
let FLOW_FOCUS:i64=2530;
let FLOW_FILTER:i64=2560;
let FLOW_CLEAR:i64=2563;
let FLOW_MINE:i64=2564;
let FLOW_EXPLORE:i64=2565;
let FLOW_SHOW_FILTERS:i64=2566;
let FLOW_SHOW_HISTORY:i64=2567;
let FLOW_SHOW_TEMPLATES:i64=2568;
let FLOW_CLEAR_QUERY:i64=2569;
let FLOW_TEMPLATE:i64=2570;
let FLOW_TEST_PLAN:i64=3;
let FLOW_TEMPLATE_COUNT:i64=4;
let FLOW_EDIT:i64=2600;
let FLOW_RUN:i64=2700;
let FLOW_TOGGLE:i64=FLOW_RUN+FLOW_LIMIT;
let FLOW_MORE:i64=FLOW_TOGGLE+FLOW_LIMIT;
let FLOW_DETAIL:i64=2900;
fn flow_label(zh:bool,kind:i64) -> const u8[:] {
    if kind==FLOW_SMOKE { return tr(zh,"启动测试","Smoke test"); }
    if kind==FLOW_REGRESSION { return tr(zh,"玩法回归","Regression"); }
    if kind==FLOW_STATUS { return tr(zh,"Git 状态","Git status"); }
    if kind==FLOW_DIFF { return tr(zh,"变更摘要","Diff summary"); }
    tr(zh,"模型任务","Agent task")
}
fn flow_templates_visible(app:AppState&) -> bool {
    if app.flow.template_visibility!=0 { return app.flow.template_visibility>0; }
    app.viewport_h>=660 || (app.flows.len==0 && app.flow_runs.len==0)
}
fn flow_open_template(app:AppState&,i:i64) {
    let zh=app.zh_locale;
    flow_edit(app,-1);
    app.flow.game_checks=true;
    app.flow.draft.kind=if i<FLOW_AGENT { FLOW_SMOKE+i } else { FLOW_AGENT };
    app.flow.draft.cadence=if i==FLOW_STATUS { 1 } else if i==FLOW_DIFF { 3 } else { 2 };
    editor_set(ED_FLOW_NAME,flow_template_title(zh,i));
    if app.flow.draft.kind==FLOW_AGENT {
        let prompt=if i==FLOW_TEST_PLAN {
            tr(zh,"阅读游戏规则和最近的改动，重点检查碰撞边界、同时输入、暂停恢复和最后一帧的胜负判定。用 KRun 执行项目已有的回归测试，记录可复现的输入序列、实际结果和预期结果。未运行的项目请明确标注原因。请勿修改文件。",
                "Review collision boundaries, simultaneous inputs, pause/resume and last-frame outcomes. Run the existing KRun regression checks. List reproducible inputs, expected and actual behavior, and anything untested. Do not edit files.")
        } else {
            tr(zh,"读取游戏说明、最近变更和失败日志，针对最近的游戏 Bug 用 KRun 验证最短复现步骤。记录关卡、输入顺序、首次异常帧、预期结果和实际结果。无法复现时说明已尝试的操作和阻塞原因。请勿修改文件。",
                "Use the game brief, changes and logs to reproduce the most recent gameplay bug in KRun. Record level, shortest input sequence, first failing frame and expected versus actual results. Report blocked or unsuccessful attempts. Do not edit files.")
        };
        editor_set(ED_FLOW_PROMPT,prompt);
        app.active_editor_id=ED_FLOW_PROMPT;
    }
}
fn flow_reset(app:AppState&) {
    app.flow_reveal=0;
    app.flow.invalid=ED_NONE;
    app.flow.menu=0;
    app.flow.last_menu=0;
    app.flow.menu_id=0;
    app.flow.editing=false;
    app.flow.history=false;
    app.flow.schedule_open=true;
    app.flow.testing_id=0;
    app.flow.editing_memory=false;
    app.flow.tool_count=0;
    app.flow.deleting= -1;
    app.flow.delete_focus=ED_NONE;
    app.flow.detail= -1;
    app.active_editor_id=ED_NONE;
    app.text_drag.id=ED_NONE;
    app.reset_changes_scroll=true;
}
fn flow_edit(app:AppState&,index:i64) {
    flow_reset(app);
    var a=Automation {..};
    if index>=0 { a=app.flows[index]; }
    else {
        a.dir=app.put_txt(str(active_worktree_dir(app)));
        let b=app.provider_cfg.active_backend;
        if model_configured(app,b) {
            a.backend=b;
            a.model=app.put_txt(str(configured_model(app,b)));
        }
    }
    app.flow.draft=a;
    app.flow.game_checks=a.kind>=FLOW_SMOKE || ((index<0 || a.kind==FLOW_AGENT) && game_is_project(app.txt(a.dir)));
    app.flow.editing=true;
    editor_set(ED_FLOW_NAME,app.txt(a.name));
    editor_set(ED_FLOW_PROMPT,app.txt(a.prompt));
    editor_set(ED_FLOW_TIME,flow_time(a.hm));
    app.active_editor_id=ED_FLOW_NAME;
}
fn flow_memory_edit(app:AppState&,accept:bool) -> bool {
    if app.flow.editing_memory {
        if accept {
            let text=trim_slice(ed_flow_prompt.text);
            if text.len>4096 { app.flow.invalid=FLOW_MEMORY; return true; }
            app.flow.draft.memory=app.put_txt(text);
            app.flow.draft.memory_on=true;
        }
        editor_set(ED_FLOW_PROMPT,app.txt(app.flow.draft.prompt));
    } else {
        app.flow.draft.prompt=app.put_txt(ed_flow_prompt.text);
        editor_set(ED_FLOW_PROMPT,app.txt(app.flow.draft.memory));
    }
    app.flow.editing_memory=!app.flow.editing_memory;
    app.flow.invalid=ED_NONE;
    app.active_editor_id=ED_FLOW_PROMPT;
    app.text_drag.id=ED_NONE;
    app.flow_reveal=9200+ED_FLOW_PROMPT;
    return true;
}

// Tool choices insert explicit references into the editable instructions.
// CLI clients maintain their own tool registries, separate from Kar's.
let flow_builtin_tools=["read_file","list_files","grep_search","git_status","git_diff","load_skill","browser_inspect"];
fn flow_tool_names(app:AppState&,names:Span[64]&,populate:bool) -> i64 {
    let a=app.flow.draft;
    if !flow_model_ready(app,a) || a.backend>=6 || !app.agent_tools_enabled { return 0; }
    var count=flow_builtin_tools.len;
    if app.txt(a.dir)==active_worktree_dir(app) {
        for t in app.mcp_tools {
            if count>=names.len { break; }
            if t.server_idx<0 || t.server_idx>=app.mcp_servers.len { continue; }
            let server=app.mcp_servers[t.server_idx];
            if !server.enabled || !server.connected || app.txt(server.name)!=app.txt(t.server_name) ||
               !kar_valid_id(app.txt(t.name)) || !kar_valid_id(app.txt(t.server_name)) { continue; }
            let name=str("mcp__",app.txt(t.server_name),"__",app.txt(t.name));
            if populate { names[count]=app.put_txt(name); }
            else if app.txt(names[count])!=name { return -1; }
            count++;
        }
    }
    count
}
fn flow_tool_label(app:AppState&,index:i64) -> const u8[:] {
    if index<0 || index>=app.flow.tool_count { return ""; }
    if index<flow_builtin_tools.len { return flow_builtin_tools[index]; }
    app.txt(app.flow.tool_names[index])
}

fn flow_commit(app:AppState&,now:i64,test:bool=false) -> bool {
    if app.flow.editing_memory { return flow_memory_edit(app,true); }
    // A validation error must reveal the field even when Done was pressed
    // from the history tab. The editors retain their text across tabs.
    if test && flow_busy(app,max(app.flow.draft.id,app.flow.testing_id)) { return false; }
    app.flow.history=false;
    var a=app.flow.draft;
    let zh=app.zh_locale;
    let name=trim_slice(ed_flow_name.text);
    let prompt=trim_slice(ed_flow_prompt.text);
    if name.len==0 || name.len>192 || str_contains_ci(name,"\n") {
        app.active_editor_id=ED_FLOW_NAME;
        app.flow.invalid=ED_FLOW_NAME;
        app.flow_reveal=9200+app.active_editor_id;
        return true;
    }
    a.hm=flow_parse_schedule_time(trim_slice(ed_flow_time.text), a.cadence==0);
    if a.hm<0 {
        app.flow.schedule_open=true;
        app.active_editor_id=ED_FLOW_TIME;
        app.flow.invalid=ED_FLOW_TIME;
        app.flow_reveal=9200+app.active_editor_id;
        return true;
    }
    if a.kind==FLOW_AGENT && (prompt.len==0 || prompt.len>8192 || prompt[0]=='/') {
        app.active_editor_id=ED_FLOW_PROMPT;
        app.flow.invalid=ED_FLOW_PROMPT;
        app.flow_reveal=9200+app.active_editor_id;
        return true;
    }
    if a.kind==FLOW_AGENT && !flow_model_ready(app,a) {
        app.flow.invalid=FLOW_PROVIDER;
        app.flow_reveal=9511;
        show_toast(app,flow_model_error(app),true,now);
        return true;
    }
    if flow_workspace(app,a)<0 || !is_dir(app.txt(a.dir)) {
        app.flow_reveal=9510;
        show_toast(app,tr(zh,"请选择可用工作树","Choose an available worktree"),true,now);
        return true;
    }
    a.name=app.put_txt(name);
    if a.kind!=FLOW_AGENT || !a.memory_on { a.memory=arena_empty(); }
    a.prompt=if a.kind==FLOW_AGENT { app.put_txt(prompt) } else { arena_empty() };
    a.last=flow_now().stamp;
    let add=a.id==0;
    var index=app.flows.len;
    if add { a.id=if app.flow.testing_id>0 { app.flow.testing_id } else { time_ns() }; }
    if test {
        // A test owns a history row, but cannot publish edits, enable a
        // schedule or consume its next scheduled minute.
        if flow_busy(app,a.id) { return false; }
        if !flow_claim(app,-1,a,flow_now(),true,now) { return false; }
        app.flow.testing_id=a.id;
        app.flow.history=true;
        app.flow.detail=app.flow_runs.len-1;
        app.flow_reveal=70803000+app.flow.detail;
        app.active_editor_id=ED_NONE;
        app.text_drag.id=ED_NONE;
        return true;
    }
    else { for i in app.flows.len { if app.flows[i].id==a.id { index=i; break; } } }
    if !flow_valid(app,a) || index>=FLOW_LIMIT || (!add && index==app.flows.len) { flow_error(app,now); return true; }
    let old=if add { a } else { app.flows[index] };
    if add { app.flows.push(a); } else { app.flows[index]=a; }
    if !save_automations(app) {
        if add { let _=app.flows.pop(); } else { app.flows[index]=old; }
        flow_error(app,now);
        return true;
    }
    flow_reset(app);
    flow_clear_filter(app);
    return true;
}
fn flow_action(app:AppState&,act:i64,now:i64) -> bool {
    if app.top_view!=TopView.Automations { return false; }
    if app.flow.menu!=0 { return flow_pick(app,act); }
    flow_dispatch(app,act,now)
}
fn flow_run_visible(app:AppState&,r:FlowRun) -> bool {
    if !app.flow.editing { return !app.flow.explore; }
    app.flow.history && r.id>0 && (app.flow.draft.id==r.id || app.flow.testing_id==r.id)
}
fn flow_dispatch(app:AppState&,act:i64,now:i64) -> bool {
    if app.flow.editing_memory {
        if act==FLOW_BACK || act==FLOW_CANCEL { return flow_memory_edit(app,false); }
        if act==FLOW_MEMORY || act==FLOW_SAVE { return flow_memory_edit(app,true); }
        return false;
    }
    if act==FLOW_BACK { flow_reset(app); return true; }
    if (app.flow.readonly || app.flow.observing) && act<FLOW_DETAIL && act!=FLOW_FOCUS+3 &&
       (act<FLOW_FILTER || act>FLOW_CLEAR_QUERY) { return false; }
    if app.flow.deleting>=0 {
        let i=app.flow.deleting;
        if act==FLOW_CANCEL {
            app.flow.deleting= -1;
            let id=app.flow.delete_focus;
            app.flow.delete_focus=ED_NONE;
            app.active_editor_id=if id>=ED_FLOW_NAME && id<=ED_FLOW_TIME && tree_field_visible(app,id) { id } else { ED_FLOW_NAME };
            app.flow_reveal=9200+app.active_editor_id;
            return true;
        }
        if act!=FLOW_CONFIRM || i>=app.flows.len || app.flows[i].id!=app.flow.draft.id { return false; }
        if flow_busy(app,app.flows[i].id) {
            show_toast(app,tr(app.zh_locale,"任务正在运行，请在结束后重试","This task is running. Retry after it finishes."),false,now);
            return true;
        }
        let old=app.flows[i];
        for j in i..app.flows.len-1 { app.flows[j]=app.flows[j+1]; }
        let _=app.flows.pop();
        if !save_automations(app) {
            app.flows.push(old);
            var j=app.flows.len-1;
            while j>i { app.flows[j]=app.flows[j-1]; j--; }
            app.flows[i]=old;
            flow_error(app,now);
            return true;
        }
        flow_reset(app);
        if app.flows.len==0 { flow_clear_filter(app); }
        return true;
    }
    if act>=FLOW_DETAIL && act<FLOW_DETAIL+app.flow_runs.len {
        let i=act-FLOW_DETAIL;
        if !flow_run_visible(app,app.flow_runs[i]) { return false; }
        app.flow.detail=if app.flow.detail==i { -1 } else { i };
        app.flow_reveal=if app.flow.detail==i { 70805000+i } else { 0 };
        return true;
    }
    if app.flow.editing {
        if act==FLOW_SETTINGS || act==FLOW_HISTORY {
            app.flow.history=act==FLOW_HISTORY;
            app.flow.detail= -1;
            app.active_editor_id=ED_NONE;
            app.text_drag.id=ED_NONE;
            app.flow_reveal=0;
            app.reset_changes_scroll=true;
            return true;
        }
        if act==FLOW_TEST { return flow_commit(app,now,true); }
        if app.flow.history && act!=FLOW_SAVE && act!=FLOW_DELETE && act!=FLOW_FOCUS && act!=FLOW_ENABLE && act!=FLOW_TARGET { return false; }
        if act==FLOW_MEMORY || act==FLOW_FORGET {
            if app.flow.draft.kind!=FLOW_AGENT || !app.flow.draft.memory_on { return false; }
            if act==FLOW_MEMORY { return flow_memory_edit(app,false); }
            app.flow.draft.memory_on=false;
            app.flow.draft.memory=arena_empty();
            return true;
        }
        if act>=FLOW_FOCUS && act<=FLOW_FOCUS+2 {
            let id=ED_FLOW_NAME+act-FLOW_FOCUS;
            if !tree_field_visible(app,id) || (id==ED_FLOW_TIME && !app.flow.schedule_open) { return false; }
            app.active_editor_id=id;
        } else if act==FLOW_SAVE { return flow_commit(app,now); }
        else if act==FLOW_DELETE {
            for i in app.flows.len {
                if app.flows[i].id==app.flow.draft.id && !flow_busy(app,app.flows[i].id) {
                    app.flow.deleting=i;
                    app.flow.delete_focus=app.active_editor_id;
                    app.active_editor_id=ED_NONE;
                }
            }
        } else if act==FLOW_ENABLE {
            app.flow.draft.enabled=!app.flow.draft.enabled;
            if app.flow.draft.enabled && !app.flow.schedule_open {
                app.flow.history=false;
                app.flow.schedule_open=true;
                app.flow_reveal=9200+ED_FLOW_TIME;
            }
        }
        else if act>=FLOW_KIND && act<FLOW_KIND+3 {
            app.flow.draft.kind=flow_slot_kind(app,act-FLOW_KIND);
            if app.flow.invalid==ED_FLOW_PROMPT || app.flow.invalid==FLOW_PROVIDER { app.flow.invalid=ED_NONE; }
            if app.active_editor_id==ED_FLOW_PROMPT && app.flow.draft.kind!=FLOW_AGENT { app.active_editor_id=ED_FLOW_NAME; }
        } else if act>=FLOW_CADENCE && act<FLOW_CADENCE+4 { app.flow.draft.cadence=act-FLOW_CADENCE; }
        else if (act>=FLOW_TARGET && act<=FLOW_DAY) || act==FLOW_TRIGGER || act==FLOW_TOOLS {
            if act==FLOW_TOOLS {
                if app.flow.draft.kind!=FLOW_AGENT { return false; }
                var names:Span[64]=[Span {0,0};64];
                app.flow.tool_count=flow_tool_names(app,names,true);
                app.flow.tool_names=names;
            }
            if act==FLOW_TRIGGER && app.flow.schedule_open { return false; }
            if act==FLOW_PROVIDER {
                if app.flow.draft.kind!=FLOW_AGENT { return false; }
                // A rescan can change the compact row order while the menu is open.
                for b in 0..BACKEND_COUNT {
                    app.flow.menu_models[b]=if model_configured(app,b) { default_model_span(app,b) } else { Span {0,-1} };
                }
            }
            app.flow.last_menu=act;
            app.flow.menu=act;
            app.flow.pointer=kgpui::Point {-1,-1};
            app.flow.cursor=max(0,flow_selected(app));
        } else { return false; }
        return true;
    }
    if act==FLOW_MINE || act==FLOW_EXPLORE || act==FLOW_SHOW_HISTORY {
        app.flow.explore=act==FLOW_EXPLORE;
        app.active_editor_id=ED_NONE;
        app.text_drag.id=ED_NONE;
        app.flow_reveal=if act==FLOW_SHOW_HISTORY && app.flow_runs.len>0 { 9559 } else { 9557 };
        return true;
    }
    if act==FLOW_SHOW_TEMPLATES {
        app.flow.template_visibility=if flow_templates_visible(app) { -1 } else { 1 };
        return true;
    }
    if act>=FLOW_TEMPLATE && act<FLOW_TEMPLATE+FLOW_TEMPLATE_COUNT && app.flows.len<FLOW_LIMIT {
        flow_open_template(app,act-FLOW_TEMPLATE);
        return true;
    }
    if act==FLOW_NEW && app.flows.len<FLOW_LIMIT {
        flow_edit(app,-1);
        app.flow.draft.kind=FLOW_AGENT;
        app.flow.schedule_open=false;
        return true;
    }
    if app.flow.explore { return false; }
    if act==FLOW_SHOW_FILTERS && app.flows.len>0 {
        app.flow.filters=!app.flow.filters;
        app.active_editor_id=ED_NONE;
        app.text_drag.id=ED_NONE;
        return true;
    }
    if act==FLOW_FOCUS+3 && tree_field_visible(app,ED_FLOW_FILTER) {
        app.active_editor_id=ED_FLOW_FILTER;
        return true;
    }
    if (act==FLOW_CLEAR || act==FLOW_CLEAR_QUERY) && app.flows.len>0 {
        editor_set(ED_FLOW_FILTER,"");
        if act==FLOW_CLEAR { app.flow_filter=0; }
        app.active_editor_id=ED_FLOW_FILTER;
        app.flow_reveal=9557;
        return true;
    }
    if act>=FLOW_FILTER && act<FLOW_FILTER+3 && app.flow.filters {
        app.flow_filter=act-FLOW_FILTER;
        app.active_editor_id=ED_NONE;
        app.flow_reveal=9557;
        return true;
    }
    if act>=FLOW_MORE && act<FLOW_MORE+app.flows.len {
        let a=app.flows[act-FLOW_MORE];
        if !flow_matches(app,a) { return false; }
        app.active_editor_id=ED_NONE;
        app.text_drag.id=ED_NONE;
        app.flow.menu_id=a.id;
        app.flow.menu_enabled=a.enabled;
        app.flow.last_menu=act;
        app.flow.menu=act;
        app.flow.pointer=kgpui::Point {-1,-1};
        app.flow.cursor=0;
        return true;
    }
    if act>=FLOW_EDIT && act<FLOW_EDIT+app.flows.len { flow_edit(app,act-FLOW_EDIT); return true; }
    if act>=FLOW_RUN && act<FLOW_RUN+app.flows.len {
        let i=act-FLOW_RUN;
        if app.flows[i].kind==FLOW_AGENT && !flow_model_ready(app,app.flows[i]) {
            show_toast(app,flow_model_error(app),true,now);
            return true;
        }
        if flow_start(app,i,flow_now(),true,now) {
            app.flow_reveal=70803000+app.flow_runs.len-1;
        }
        return true;
    }
    if act>=FLOW_TOGGLE && act<FLOW_TOGGLE+app.flows.len {
        let i=act-FLOW_TOGGLE;
        let old=app.flows[i];
        if !old.enabled && old.kind==FLOW_AGENT && !flow_model_ready(app,old) {
            show_toast(app,flow_model_error(app),true,now);
            return true;
        }
        app.flows[i].enabled=!old.enabled;
        app.flows[i].last=flow_now().stamp;
        if !save_automations(app) { app.flows[i]=old; flow_error(app,now); }
        return true;
    }
    false
}
fn flow_events(app:AppState&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64,focus:i64=0) -> bool {
    for e in events {
        let id=app.active_editor_id;
        let composing=app.flow.editing && (ed_flow_name.composing || ed_flow_time.composing || ed_flow_prompt.composing);
        let down=e.kind==gfx::EVENT_KEY && e.down && !composing;
        let sc=e.scancode;
        if app.flow.menu!=0 {
            if e.kind==gfx::EVENT_FOCUS_LOST || (down && sc==gfx::scancode("Escape")) { return flow_pick(app,FLOW_DISMISS); }
            if e.kind==gfx::EVENT_MOUSE_MOTION && (app.flow.pointer.x!=e.x || app.flow.pointer.y!=e.y) {
                app.flow.pointer=kgpui::Point {e.x,e.y};
                let slot=tree.hit_target(kgpui::Point {e.x,e.y})-flow_option_id(app.flow.menu,0);
                let cap=flow_capacity(app);
                let start=app.flow.cursor/cap*cap;
                if app.flow.menu==FLOW_PROVIDER {
                    if slot>=0 && slot<BACKEND_COUNT && model_configured(app,slot) {
                        let i=flow_provider_index(app,slot);
                        if i>=start && i<start+cap { app.flow.cursor=i; }
                    }
                } else if slot>=start && slot<start+cap && slot<flow_options(app) { app.flow.cursor=slot; }
            }
            let wheel=e.kind==gfx::EVENT_MOUSE_WHEEL && e.y!=0;
            if wheel || (down && (sc==gfx::scancode("Up") || sc==gfx::scancode("Down"))) {
                let d=if (wheel && e.y>0) || (!wheel && sc==gfx::scancode("Up")) { -1 } else { 1 };
                app.flow.cursor=clamp(app.flow.cursor+d,0,max(0,flow_options(app)-1));
            }
            if down && (sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter")) {
                if app.flow.menu==FLOW_PROVIDER {
                    let b=flow_provider_at(app,app.flow.cursor);
                    return flow_pick(app,if b>=0 { FLOW_MODEL_CHOOSE+b } else { FLOW_MODEL_SETUP });
                }
                return flow_pick(app,FLOW_CHOOSE+app.flow.cursor%flow_capacity(app));
            }
            continue;
        }
        if down && sc==gfx::scancode("Escape") { return flow_action(app,if app.flow.deleting>=0 { FLOW_CANCEL } else { FLOW_BACK },now); }
        if app.flow.deleting>=0 { continue; }
        if e.kind==gfx::EVENT_MOUSE_BUTTON && e.button==gfx::MOUSE_LEFT && e.down {
            let n=max(1,e.clicks);
            let ext=(e.mods & gfx::MOD_SHIFT)!=0;
            if text_pointer(app,tree,ED_FLOW_NAME,ed_flow_name,tl_flow_name,e.x,e.y,n,ext) ||
               text_pointer(app,tree,ED_FLOW_TIME,ed_flow_time,tl_flow_time,e.x,e.y,n,ext) ||
               (app.flow.draft.kind==FLOW_AGENT && text_pointer(app,tree,ED_FLOW_PROMPT,ed_flow_prompt,tl_flow_prompt,e.x,e.y,n,ext)) {
                app.active_editor_id=app.text_drag.id;
            }
        }
        if e.kind==gfx::EVENT_MOUSE_MOTION && app.text_drag.id!=ED_NONE { let _=drag_text(app,tree,e.x,e.y); }
        if (e.kind==gfx::EVENT_MOUSE_BUTTON && !e.down) || e.kind==gfx::EVENT_FOCUS_LOST { app.text_drag.id=ED_NONE; }
        if down && sc==gfx::scancode("Tab") {
            // The desktop host has already traversed the rendered controls.
            // Let switches, tabs and buttons retain focus between text fields.
            if focus>0 {
                let field=focus-9200;
                app.active_editor_id=if field>=ED_FLOW_NAME && field<=ED_FLOW_TIME && tree_field_visible(app,field) { field } else { ED_NONE };
                if app.active_editor_id!=ED_NONE { app.flow_reveal=focus; }
                continue;
            }
            let d=if (e.mods & gfx::MOD_SHIFT)!=0 { 2 } else { 1 };
            var next=(max(0,id-ED_FLOW_NAME)+d)%3;
            for k in 0..3 {
                if tree_field_visible(app,ED_FLOW_NAME+next) { break; }
                next=(next+d)%3;
            }
            app.active_editor_id=ED_FLOW_NAME+next;
            app.flow_reveal=9200+app.active_editor_id;
            continue;
        }
        if down && (sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter")) && (e.mods & gfx::MOD_GUI)!=0 { return flow_commit(app,now); }
        if id>=ED_FLOW_NAME && id<=ED_FLOW_TIME && tree_field_visible(app,id) {
            if editor_edit_events(id,[e]) && app.flow.invalid==id { app.flow.invalid=ED_NONE; }
        }
    }
    events.len>0
}

let FLOW_CHOOSE:i64=2540;
let FLOW_PREV:i64=2550;
let FLOW_NEXT:i64=2551;
let FLOW_DISMISS:i64=2552;
let FLOW_MODEL_CHOOSE:i64=2580; // + backend, independent of sorting or pagination
let FLOW_MODEL_SETUP:i64=FLOW_MODEL_CHOOSE+BACKEND_COUNT;
fn flow_option_id(kind:i64,slot:i64) -> i64 {
    if kind>=FLOW_MORE { return 70806000+(kind-FLOW_MORE)*3+slot; }
    if kind==FLOW_TOOLS { return 70807100+slot; }
    if kind==FLOW_TRIGGER { return 70807000+slot; }
    71000000+(kind-FLOW_TARGET)*1000000+slot
}
fn flow_anchor_id(kind:i64) -> i64 {
    if kind==FLOW_TOOLS { return 9561; }
    if kind==FLOW_TRIGGER { return 9540; }
    if kind>=FLOW_MORE { 70801000+kind-FLOW_MORE } else { 9510+kind-FLOW_TARGET }
}
fn flow_row_current(app:AppState&,kind:i64) -> bool {
    let row=kind-FLOW_MORE;
    if app.flow.editing || app.flow.explore || app.flow.observing || app.flow.readonly || row<0 || row>=app.flows.len { return false; }
    let a=app.flows[row];
    a.id==app.flow.menu_id && a.enabled==app.flow.menu_enabled && flow_matches(app,a)
}
fn flow_model_ready(app:AppState&,a:Automation) -> bool {
    model_configured(app,a.backend) && model_id_ok(app.txt(a.model))
}
fn flow_model_error(app:AppState&) -> const u8[:] {
    if flow_provider_at(app,0)<0 { return tr(app.zh_locale,"请先在设置中配置模型","Configure a model in Settings first"); }
    tr(app.zh_locale,"请选择已配置的模型","Choose a configured model")
}
// The insertion index of backend b in the filtered list. BACKEND_COUNT is
// the end sentinel, so its index is the number of visible providers.
fn flow_provider_index(app:AppState&,b:i64) -> i64 {
    var n=0;
    for k in 0..b { if model_configured(app,k) { n++; } }
    n
}
fn flow_provider_at(app:AppState&,row:i64) -> i64 {
    var n=0;
    for b in 0..BACKEND_COUNT {
        if !model_configured(app,b) { continue; }
        if n==row { return b; }
        n++;
    }
    -1
}
fn flow_models_current(app:AppState&) -> bool {
    for b in 0..BACKEND_COUNT {
        let old=app.flow.menu_models[b];
        if (old.len>=0)!=model_configured(app,b) { return false; }
        if old.len<0 { continue; }
        let id=if old.len>0 { app.txt(old) } else { backend_default_model(b) };
        if id!=configured_model(app,b) { return false; }
    }
    true
}
fn flow_menu_kind(app:AppState&) -> i64 {
    if app.flow.menu!=0 { app.flow.menu } else { app.flow.last_menu }
}
fn flow_options(app:AppState&) -> i64 {
    if flow_menu_kind(app)>=FLOW_MORE { return 3; }
    if flow_menu_kind(app)==FLOW_TOOLS { return 1+app.flow.tool_count; }
    if flow_menu_kind(app)==FLOW_TRIGGER { return 4; }
    if flow_menu_kind(app)==FLOW_DAY { return 7; }
    if flow_menu_kind(app)==FLOW_PROVIDER { return flow_provider_index(app,BACKEND_COUNT); }
    app.worktrees.len
}
fn flow_selected(app:AppState&) -> i64 {
    if flow_menu_kind(app)==FLOW_TOOLS { return -1; }
    if flow_menu_kind(app)>=FLOW_MORE || flow_menu_kind(app)==FLOW_TRIGGER { return -1; }
    let a=app.flow.draft;
    if flow_menu_kind(app)==FLOW_DAY { return a.weekday; }
    if flow_menu_kind(app)==FLOW_PROVIDER {
        if !flow_model_ready(app,a) || app.txt(a.model)!=configured_model(app,a.backend) { return -1; }
        return flow_provider_index(app,a.backend);
    }
    flow_workspace(app,a)
}
fn flow_capacity(app:AppState&) -> i64 {
    let room=menu_room(app.flow.anchor,app.viewport_h);
    let row=flow_option_height(app);
    let count=flow_options(app);
    if room>=14+row*count && count<=8 { return max(1,count); }
    clamp(((room-48.0)/row) as! i64,2,8)
}
fn flow_pick(app:AppState&,act:i64) -> bool {
    if app.flow.menu==0 { return false; }
    if act==FLOW_DISMISS { app.flow.menu=0; return true; }
    if app.flow.menu==FLOW_PROVIDER && !flow_models_current(app) {
        app.flow.menu=0;
        show_toast(app,tr(app.zh_locale,"模型列表已更新，请重新选择","Models changed. Choose again."),true,app.motion.now_ms);
        return true;
    }
    let count=flow_options(app);
    let cap=flow_capacity(app);
    if act==FLOW_PREV || act==FLOW_NEXT {
        app.flow.cursor=clamp(app.flow.cursor+(if act==FLOW_PREV { -cap } else { cap }),0,max(0,count-1));
        return true;
    }
    if app.flow.menu==FLOW_PROVIDER {
        if app.flow.draft.kind!=FLOW_AGENT { return false; }
        if act==FLOW_MODEL_SETUP && count==0 { return settings_action(app,SET_MODELS,app.motion.now_ms); }
        if act<FLOW_MODEL_CHOOSE || act>=FLOW_MODEL_CHOOSE+BACKEND_COUNT { return false; }
        let b=act-FLOW_MODEL_CHOOSE;
        if !model_configured(app,b) || flow_provider_index(app,b)/cap!=app.flow.cursor/cap { return false; }
        app.flow.draft.backend=b;
        app.flow.draft.model=app.put_txt(str(configured_model(app,b)));
        if app.flow.invalid==FLOW_PROVIDER { app.flow.invalid=ED_NONE; }
        app.flow.menu=0;
        return true;
    }
    if act<FLOW_CHOOSE || act>=FLOW_CHOOSE+cap { return false; }
    let i=(app.flow.cursor/cap)*cap+act-FLOW_CHOOSE;
    if i>=count { return false; }
    if app.flow.menu>=FLOW_MORE {
        let kind=app.flow.menu;
        let row=kind-FLOW_MORE;
        app.flow.menu=0;
        // A refresh while the menu was open must never target a replacement
        // task, invert a newly changed schedule, or start the same job twice.
        if !flow_row_current(app,kind) || (i==1 && flow_busy(app,app.flows[row].id)) { return true; }
        let actions=[FLOW_EDIT,FLOW_RUN,FLOW_TOGGLE];
        return flow_dispatch(app,actions[i]+row,app.motion.now_ms);
    }
    if app.flow.menu==FLOW_TOOLS {
        app.flow.menu=0;
        if i==0 {
            return flow_memory_edit(app,false);
        }
        var names=app.flow.tool_names;
        if flow_tool_names(app,names,false)!=app.flow.tool_count { return true; }
        let text=str(trim_slice(ed_flow_prompt.text),if ed_flow_prompt.text.len>0 { " " } else { "" },"@",flow_tool_label(app,i-1)," ");
        editor_set(ED_FLOW_PROMPT,text);
        app.active_editor_id=ED_FLOW_PROMPT;
        app.flow_reveal=9200+ED_FLOW_PROMPT;
        return true;
    }
    if app.flow.menu==FLOW_TRIGGER {
        app.flow.draft.cadence=i;
        app.flow.schedule_open=true;
        app.active_editor_id=ED_FLOW_TIME;
        app.flow_reveal=9200+ED_FLOW_TIME;
    } else if app.flow.menu==FLOW_DAY { app.flow.draft.weekday=i; }
    else {
        app.flow.draft.dir=app.worktrees[i].path;
        if app.flow.draft.kind==FLOW_AGENT {
            app.flow.game_checks=game_is_project(app.txt(app.flow.draft.dir));
        }
    }
    app.flow.menu=0;
    return true;
}

fn flow_option_height(app:AppState&) -> f32 {
    if flow_menu_kind(app)==FLOW_TOOLS || flow_menu_kind(app)==FLOW_DAY || flow_menu_kind(app)==FLOW_TRIGGER || flow_menu_kind(app)>=FLOW_MORE { 32.0 } else { 52.0 }
}
fn flow_clear_filter(app:AppState&) {
    editor_set(ED_FLOW_FILTER,"");
    app.flow_filter=0;
    app.flow.explore=false;
    app.flow.filters=false;
}
fn flow_matches(app:AppState&,a:Automation) -> bool {
    if app.flow_filter==1 && !a.enabled || app.flow_filter==2 && a.enabled { return false; }
    let q=trim_slice(ed_flow_filter.text);
    q.len==0 || str_contains_ci(app.txt(a.name),q) || str_contains_ci(app.txt(a.dir),q) ||
        (a.kind==FLOW_AGENT && (str_contains_ci(app.txt(a.model),q) || str_contains_ci(model_label(app,a.backend,app.txt(a.model)),q)))
}
fn flow_filter_events(app:AppState&,tree:kgpui::Tree&,events:const gfx::Event[:]) -> bool {
    if app.flow.explore { return false; }
    for e in events {
        if e.kind==gfx::EVENT_KEY && e.down && !ed_flow_filter.composing && e.scancode==gfx::scancode("Escape") {
            if ed_flow_filter.text.len>0 { editor_set(ED_FLOW_FILTER,""); }
            else { app.active_editor_id=ED_NONE; }
            return true;
        }
        if e.kind==gfx::EVENT_MOUSE_BUTTON && e.button==gfx::MOUSE_LEFT && e.down {
            let _=text_pointer(app,tree,ED_FLOW_FILTER,ed_flow_filter,tl_flow_filter,e.x,e.y,max(1,e.clicks),(e.mods & gfx::MOD_SHIFT)!=0);
        }
        if e.kind==gfx::EVENT_MOUSE_MOTION && app.text_drag.id==ED_FLOW_FILTER { let _=drag_text(app,tree,e.x,e.y); }
        if (e.kind==gfx::EVENT_MOUSE_BUTTON && !e.down) || e.kind==gfx::EVENT_FOCUS_LOST { app.text_drag.id=ED_NONE; }
        if app.active_editor_id==ED_FLOW_FILTER && editor_edit_events(ED_FLOW_FILTER,[e]) { app.flow_reveal=9557; }
    }
    events.len>0
}
