namespace kgame;
import os;
import std;

let KGAME_VERSION="0.4.3";
let UPDATE_DAY:i64=86400000;
let UPDATE_CHECK:i64= -1;
let UPDATE_PREPARE:i64= -2;
let UPDATE_INSTALL:i64= -3;
enum UpdateStage { Idle, Checking, Current, Available, Downloading, Verifying, Ready, Installing }
enum UpdateError { None, Network, Timeout, Missing, ReadOnly, Invalid, Busy, Work, Terminal, Draft, Save, Failed }
root struct Updates {
    stage:UpdateStage=UpdateStage.Idle, error:UpdateError=UpdateError.None, restart:bool=false,
    pid:i64= -1, deadline:i64=0, backend:i64= -1,
    stdout_done:bool=false, stderr_done:bool=false, manual:bool=false,
    next_app:i64=5000, next_cli:i64=15000, pending:i64=0,
    reply:u8[>..], available:u8[>..],
}
var updates=Updates {..};

// Strict three-part versions only. Never use a URL or path from a manifest.
fn release_number(v:const u8[:]) -> i64 {
    var n:i64=0;
    var start=0;
    var count=0;
    for i in 0..v.len+1 {
        if i<v.len && v[i]!='.' {
            if v[i]<'0' || v[i]>'9' { return -1; }
            continue;
        }
        if count>=3 || i==start || i-start>6 || (i-start>1 && v[start]=='0') { return -1; }
        n=n*1000000+parse_i64_prefix(v[start..i]);
        start=i+1;
        count++;
    }
    if count==3 { n } else { -1 }
}
fn updated_cli(home:const u8[:],b:i64) -> u8[>..] {
    let name=provider_cli_name(b);
    let base=str(home,"/.kwrok/updates/",name);
    let file=str(base,"/current");
    var data:u8[>..]=[];
    if !provider_login_backend(b) || stat_kind(file,false)!=1 || stat_size(file,false)>24 ||
        !read_file(file,data) { return str(""); }
    let version=trim_slice(data);
    let floor=if b==6 { "2.1.348" } else if b==7 { "0.178.0" } else { "2.0.21" };
    if release_number(version)<release_number(floor) { return str(""); }
    let dir=str(base,"/",version);
    let bin=str(dir,"/",name);
    if stat_kind(bin,false)!=1 || !provider_cli_valid(b,bin) { return str(""); }
    if b==7 && !provider_cli_executable(str(dir,"/codex-code-mode-host")) { return str(""); }
    bin
}
fn update_running() -> bool {
    updates.pid>=0 && updates.backend<0
}
fn update_stop() {
    if updates.pid<0 { return; }
    let _=proc_kill(updates.pid,15);
    let _=proc_wait(updates.pid);
    proc_close(updates.pid);
    updates.pid= -1;
}
fn update_start(b:i64,manual:bool,now:i64) -> bool {
    if updates.pid>=0 || market_offline() { return false; }
    let deploy=b==UPDATE_PREPARE || b==UPDATE_INSTALL;
    if deploy && release_number(updates.available)<=release_number(KGAME_VERSION) { return false; }
    let bundle=provider_cli_bundle();
    let path=str(bundle,if deploy { "/Resources/kgame-app-update.sh" } else { "/Resources/kgame-update.sh" });
    let home=project_store_home();
    if bundle.len==0 || !kstudio_absolute(home) || !provider_cli_executable(path) || stat_kind(path,false)!=1 { return false; }
    var args:u8[>..]=[];
    argv_push(args,"/bin/bash"); argv_push(args,path);
    if deploy {
        argv_push(args,if b==UPDATE_INSTALL { "install" } else { "prepare" });
        argv_push(args,updates.available);
    } else { argv_push(args,if b<0 { "app" } else { provider_cli_name(b) }); }
    argv_finish(args);
    var vars:u8[>..]=[];
    argv_push(vars,"PATH=/usr/bin:/bin:/usr/sbin:/sbin");
    argv_push(vars,str("HOME=",home)); argv_push(vars,"LANG=en_US.UTF-8");
    var custom:u8[>..]=[];
    if b==UPDATE_INSTALL && env("KAR_CHAT_DIR",custom) && custom.len>0 {
        if !kstudio_absolute(custom) { return false; }
        argv_push(vars,str("KAR_CHAT_DIR=",custom));
    }
    argv_finish(vars);
    let pid=proc_spawn_ex(args,"/",vars,false,"",true,true);
    if pid<0 { return false; }
    updates.pid=pid;
    updates.deadline=now+(if b==UPDATE_CHECK { 60000 } else if b==UPDATE_INSTALL { 90000 } else { 480000 });
    updates.manual=manual;
    updates.backend=b;
    updates.stdout_done=false;
    updates.stderr_done=false;
    updates.reply.clear();
    if b<0 {
        updates.error=UpdateError.None;
        updates.stage=if b==UPDATE_CHECK { UpdateStage.Checking } else if b==UPDATE_PREPARE { UpdateStage.Downloading } else { UpdateStage.Installing };
    }
    true
}

// A download may finish while an agent is writing or a new draft is being
// composed. Check once on click and again at the final handoff.
fn update_blocker(app:AppState&) -> UpdateError {
    if app.streams.len>0 || app.agent_loops.len>0 || provider_login_busy() || talk_listening() || talk.call {
        return UpdateError.Work;
    }
    for job in app.checkouts { if checkout_pending(job) { return UpdateError.Work; } }
    for run in app.flow_runs { if run.pending { return UpdateError.Work; } }
    if live_terminal_count(app)>0 { return UpdateError.Terminal; }
    for t in app.terminals {
        if t.key==app.terminal_editor_key {
            if ed_terminal.text.len>0 || ed_terminal.composing { return UpdateError.Draft; }
        } else if t.draft.len>0 { return UpdateError.Draft; }
    }
    if app.editor_file_dirty || ed_code.composing || review_draft_pending(app) ||
        (settings_location.editing_backend>=0 && app.top_view==TopView.Settings && settings_dirty(app)) { return UpdateError.Draft; }
    for doc in app.documents { if doc.dirty { return UpdateError.Draft; } }
    for s in app.sessions {
        let dirty=if app.composer_session==s.id { ed_composer.composing || ed_composer.text.len>0 } else { s.draft.len>0 };
        if dirty || attachment_count(app,s.id)>0 { return UpdateError.Draft; }
    }
    for i in app.worktrees.len {
        let w=app.worktrees[i];
        if rules_pending(app,i) { return UpdateError.Draft; }
        if w.id==app.active_worktree_id {
            if ed_commit.composing || trim_slice(ed_commit.text).len>0 { return UpdateError.Draft; }
        } else if trim_slice(app.txt(w.commit_draft)).len>0 { return UpdateError.Draft; }
    }
    UpdateError.None
}

fn update_action(app:AppState&,now:i64,check_only:bool=false) {
    if update_running() || updates.restart { return; }
    if updates.pid>=0 {
        updates.error=UpdateError.Busy;
        return;
    }
    let ready=updates.stage==UpdateStage.Ready;
    if check_only && ready { return; }
    let b=if ready { UPDATE_INSTALL } else if check_only || updates.available.len==0 { UPDATE_CHECK } else { UPDATE_PREPARE };
    if ready {
        updates.error=update_blocker(app);
        if updates.error!=UpdateError.None { return; }
    }
    if !update_start(b,true,now) { updates.error=UpdateError.Failed; return; }
    if b==UPDATE_CHECK { updates.next_app=now+UPDATE_DAY; }
}
fn update_problem(msg:const u8[:]) -> UpdateError {
    if msg=="network" { return UpdateError.Network; }
    if msg=="timeout" { return UpdateError.Timeout; }
    if msg=="missing" { return UpdateError.Missing; }
    if msg=="readonly" { return UpdateError.ReadOnly; }
    if msg=="invalid" { return UpdateError.Invalid; }
    if msg=="busy" { return UpdateError.Busy; }
    UpdateError.Failed
}
fn update_finish(app:AppState&,success:bool,now:i64) {
    let version=trim_slice(updates.reply);
    let n=release_number(version);
    let zh=app.zh_locale;
    if updates.backend>=0 {
        if success && n>=0 {
            show_toast(app,str(provider_cli_name(updates.backend)," ",version,tr(zh," 已安装，重启后生效"," installed. Restart to use it.")),false,now);
        }
        return;
    }
    updates.error=UpdateError.None;
    if updates.backend==UPDATE_PREPARE || updates.backend==UPDATE_INSTALL {
        if updates.backend==UPDATE_PREPARE && success && version=="ready" {
            updates.stage=UpdateStage.Ready;
        } else {
            updates.error=update_problem(version);
            // Don't retry a removed release indefinitely. The next click
            // checks for a new version before attempting another download.
            if updates.error==UpdateError.Missing {
                updates.available.clear();
                updates.stage=UpdateStage.Idle;
            } else { updates.stage=UpdateStage.Available; }
        }
        return;
    }
    if !success || n<0 {
        updates.next_app=now+3600000;
        let problem=if success { UpdateError.Invalid } else { update_problem(version) };
        if problem==UpdateError.Missing { updates.available.clear(); }
        updates.stage=if updates.available.len==0 { UpdateStage.Idle } else { UpdateStage.Available };
        if updates.manual { updates.error=problem; }
        return;
    }
    updates.available.clear();
    if n>release_number(KGAME_VERSION) {
        updates.available.append(version);
        updates.stage=UpdateStage.Available;
        if app.top_view!=TopView.Settings {
            show_toast(app,str(tr(zh,"发现 kgame ","kgame "),version,tr(zh,"，请在设置中更新"," available in Settings")),false,now);
        }
    } else {
        updates.stage=UpdateStage.Current;
    }
}

// Pipes can split a line between polls. An armed installer must outlive the
// parent; proc_close would synchronously wait for that very same parent.
fn update_output(app:AppState&) -> bool {
    if updates.backend==UPDATE_PREPARE && str_starts_with(updates.reply,"verifying\n") {
        let rest=str(updates.reply[10..]);
        updates.reply.clear();
        updates.reply.append(rest);
        updates.stage=UpdateStage.Verifying;
        return true;
    }
    if updates.backend!=UPDATE_INSTALL || updates.reply!="armed\n" { return false; }
    updates.error=update_blocker(app);
    if updates.error==UpdateError.None && !save_default_state(app) { updates.error=UpdateError.Save; }
    if updates.error!=UpdateError.None {
        update_stop();
        updates.stage=UpdateStage.Ready;
        return true;
    }
    updates.pid= -1;
    updates.restart=true;
    true
}
fn update_managed(app:AppState&,b:i64) -> bool {
    if !provider_login_backend(b) || (app.enabled_clis & (1<<(b-6)))==0 { return false; }
    for rt in app.runtimes {
        if rt.backend_id!=b || !rt.available || rt.cli_status!=CliStatus.SignedIn { continue; }
        let bin=app.txt(rt.bin_path);
        let home=project_store_home();
        let name=provider_cli_name(b);
        let root=provider_cli_bundle();
        return root.len>0 && (bin==str(root,"/Helpers/",name) || bin==str(home,"/.kwrok/bin/",name) ||
            str_starts_with(bin,str(home,"/.kwrok/updates/",name,"/")));
    }
    false
}
fn update_tick(app:AppState&,now:i64) -> bool {
    if updates.pid<0 {
        if app.streams.len!=0 { return false; }
        if app.check_updates && updates.stage!=UpdateStage.Ready && now>=updates.next_app {
            updates.next_app=now+UPDATE_DAY;
            return update_start(UPDATE_CHECK,false,now);
        }
        if !app.auto_cli_updates || (updates.stage==UpdateStage.Ready && app.top_view==TopView.Settings) { return false; }
        if now>=updates.next_cli {
            updates.next_cli=now+UPDATE_DAY;
            updates.pending=app.enabled_clis;
        }
        for j in 0..3 {
            let bit=1<<j;
            if (updates.pending&bit)==0 { continue; }
            if cli_jobs[j].pid>=0 { continue; }
            updates.pending-=bit;
            if update_managed(app,6+j) { return update_start(6+j,false,now); }
        }
        return false;
    }
    let pid=updates.pid;
    for _ in 0..4 {
        let flags=proc_poll(pid,0);
        if flags<0 || now>=updates.deadline || updates.reply.len>64 {
            update_stop();
            if now>=updates.deadline && updates.backend<0 {
                updates.reply.clear();
                updates.reply.append("timeout");
            }
            update_finish(app,false,now);
            return true;
        }
        if flags==0 { return false; }
        if !updates.stdout_done && (flags&1)!=0 {
            if proc_read_out(pid,updates.reply,128)<=0 { updates.stdout_done=true; }
            else if (updates.backend!=UPDATE_INSTALL || (flags&4)==0) && update_output(app) { return true; }
        }
        if !updates.stderr_done && (flags&2)!=0 {
            var discard:u8[>..]=[];
            if proc_read_err(pid,discard,4096)<=0 { updates.stderr_done=true; }
        }
        if updates.stdout_done && updates.stderr_done && (flags&4)!=0 {
            let code=proc_wait(pid);
            proc_close(pid);
            updates.pid= -1;
            update_finish(app,code==0,now);
            return true;
        }
    }
    false
}
