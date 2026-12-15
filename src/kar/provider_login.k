namespace kwrok;
import os;
import std;

// The CLIs own their browser redirects and credential storage. Kwork uses
// only the exit code of the separate status command, never its account data.
enum CliStatus { None, Pending, Checking, SignedOut, SigningIn, SignedIn, Failed }
let CLI_LOGIN:i64=5100;   // + backend 6 or 7
let CLI_CANCEL:i64=5110;
let CLI_CHECK:i64=5120;
let CLI_INSTALL:i64=5130;
let CLI_ACTION_END:i64=5138;

struct CliLoginJob {
    pid:i64= -1,
    deadline:i64=0,
    login:bool=false,
    notify:bool=false,
    authorized:bool=false,
    stdout_done:bool=false,
    stderr_done:bool=false,
}
var cli_jobs=[CliLoginJob {..};2];

fn provider_cli_name(b:i64) -> const u8[:] { if b==6 { "claude" } else { "codex" } }
fn provider_cli_valid(b:i64,bin:const u8[:]) -> bool {
    if (b!=6 && b!=7) || bin.len==0 || bin[0]!='/' || path_basename(bin)!=provider_cli_name(b) ||
       str_contains_ci(bin,"/../") || str_contains_ci(bin,"/./") { return false; }
    for c in bin { if c<32 || c==127 { return false; } }
    let mode=stat_mode(bin,true);
    stat_kind(bin,true)==1 && mode>=0 && (mode&73)!=0 && (mode&2)==0 && (stat_mode(path_dirname(bin),true)&2)==0
}
fn provider_cli_find(b:i64,bin:u8[>..]&) -> bool {
    bin.clear();
    let name=provider_cli_name(b);
    var home:u8[>..]=[];
    if env("HOME",home) && home.len>0 {
        let local=str(home,"/.local/bin/",name);
        if provider_cli_valid(b,local) { bin.append(local); return true; }
    }
    let paths=expanded_macos_path();
    var start=0;
    for i in 0..paths.len+1 {
        if i<paths.len && paths[i]!=':' { continue; }
        let dir=paths[start..i];
        start=i+1;
        if dir.len==0 || dir[0]!='/' { continue; }
        // Do not start a repository-local executable from a build tool's PATH.
        if str_contains_ci(dir,"/node_modules/") || str_contains_ci(dir,"/.venv/") { continue; }
        let candidate=str(dir,"/",name);
        if provider_cli_valid(b,candidate) { bin.append(candidate); return true; }
    }
    // Finder launches do not inherit the login shell's PATH.
    if b==7 {
        for candidate in ["/Applications/Codex.app/Contents/Resources/codex",
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"] {
            if provider_cli_valid(b,candidate) { bin.append(candidate); return true; }
        }
    }
    false
}

fn provider_login_busy() -> bool { cli_jobs[0].pid>=0 || cli_jobs[1].pid>=0 }
fn cli_stop(job:CliLoginJob&) {
    if job.pid>=0 {
        let _=proc_kill(job.pid,9);
        let _=proc_wait(job.pid);
        proc_close(job.pid);
    }
    job=CliLoginJob {..};
}
fn provider_login_stop() {
    for i in 0..2 { cli_stop(cli_jobs[i]); }
}

fn provider_cli_start(app:AppState&,i:i64,login:bool,notify:bool,now:i64,authorized:bool=false) -> bool {
    let rt=app.runtimes[i];
    let b=rt.backend_id;
    if (b!=6 && b!=7) || cli_jobs[b-6].pid>=0 { return false; }
    let bin=app.txt(rt.bin_path);
    app.runtimes[i].available=false;
    if !provider_cli_valid(b,bin) {
        app.runtimes[i].cli_status=CliStatus.None;
        app.runtimes[i].bin_path=arena_empty();
        return false;
    }
    var args:u8[>..]=[];
    argv_push(args,bin);
    if b==6 { argv_push(args,"auth"); argv_push(args,if login { "login" } else { "status" }); }
    else { argv_push(args,"login"); if !login { argv_push(args,"status"); } }
    argv_finish(args);
    // A narrowly scoped environment prevents an API key inherited by Kwork
    // from masquerading as an interactive CLI login. No shell or project cwd.
    var vars:u8[>..]=[];
    argv_push(vars,str("PATH=",path_dirname(bin),":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"));
    for key in ["HOME","USER","LOGNAME","LANG","TMPDIR","CODEX_HOME","CLAUDE_CONFIG_DIR"] {
        var value:u8[>..]=[];
        if env(key,value) && value.len>0 { argv_push(vars,str(key,"=",value)); }
    }
    argv_finish(vars);
    let pid=proc_spawn_ex(args,"/",vars,false,"",true,true);
    if pid<0 { app.runtimes[i].cli_status=CliStatus.Failed; return false; }
    cli_jobs[b-6]=CliLoginJob {pid:pid,deadline:now+(if login { 300000 } else { 12000 }),
        login:login,notify:notify,authorized:authorized,..};
    app.runtimes[i].cli_status=if login { CliStatus.SigningIn } else { CliStatus.Checking };
    true
}

fn provider_cli_poll(job:CliLoginJob&,now:i64) -> i32,bool {
    var discard:u8[>..]=[];
    for _ in 0..4 {
        let flags=proc_poll(job.pid,0);
        if flags<0 || now>=job.deadline { cli_stop(job); return -1,true; }
        if flags==0 { break; }
        if !job.stdout_done && (flags&1)!=0 { job.stdout_done=proc_read_out(job.pid,discard,8192)<=0; }
        discard.clear();
        if !job.stderr_done && (flags&2)!=0 { job.stderr_done=proc_read_err(job.pid,discard,8192)<=0; }
        discard.clear();
        if (flags&4)!=0 && job.stdout_done && job.stderr_done {
            let code=proc_wait(job.pid);
            proc_close(job.pid);
            job=CliLoginJob {..};
            return code,true;
        }
    }
    return 0,false;
}

fn provider_login_tick(app:AppState&,now:i64) -> bool {
    var changed=false;
    let settings=app.top_view==TopView.Settings && app.settings_section==SettingsSection.Providers;
    for i in app.runtimes.len {
        let rt=app.runtimes[i];
        let b=rt.backend_id;
        if b!=6 && b!=7 { continue; }
        let j=b-6;
        if rt.cli_status==CliStatus.Pending {
            // No background authorization. Check only configured providers
            // and installed CLIs on the provider settings page.
            app.runtimes[i].available=false;
            if settings || app.provider_cfg.models[b].len>0 || (app.provider_cfg.chosen && app.provider_cfg.active_backend==b) {
                let _=provider_cli_start(app,i,false,false,now);
                changed=true;
            }
            continue;
        }
        let job=cli_jobs[j];
        if job.pid<0 { continue; }
        let code,done=provider_cli_poll(cli_jobs[j],now);
        if !done { continue; }
        changed=true;
        if job.login && code==0 {
            let _=provider_cli_start(app,i,false,true,now,true);
            continue;
        }
        let ready=!job.login && code==0 && provider_cli_valid(b,app.txt(rt.bin_path));
        app.runtimes[i].available=ready;
        // Explicit authorization permits this model in the current session.
        // Never rewrite providers.json (including imported keys) on sign-in.
        if ready && job.authorized && app.provider_cfg.models[b].len==0 {
            let selected=default_model_span(app,b);
            app.provider_cfg.models[b]=if selected.len>0 { selected } else { app.put_txt(backend_default_model(b)) };
        }
        app.runtimes[i].cli_status=if ready { CliStatus.SignedIn }
            else if !job.login && code==1 { CliStatus.SignedOut } else { CliStatus.Failed };
        if job.notify {
            let message=if ready { tr(app.zh_locale,"已登录","Signed in") }
                else if code==1 && !job.login { tr(app.zh_locale,"未登录","Signed out") }
                else { tr(app.zh_locale,"未能完成验证，请检查 CLI 或在终端登录后刷新","Could not verify. Sign in from Terminal and refresh.") };
            show_toast(app,str(backend_name(b)," · ",message),!ready,now);
        }
    }
    changed
}

fn provider_login_action(app:AppState&,act:i64,now:i64) -> bool {
    if app.top_view!=TopView.Settings || app.settings_section!=SettingsSection.Providers ||
       app.palette_open || app.create_modal_open { return false; }
    for i in app.runtimes.len {
        let rt=app.runtimes[i];
        let b=rt.backend_id;
        if b!=6 && b!=7 { continue; }
        if act==CLI_CANCEL+b && rt.cli_status==CliStatus.SigningIn && cli_jobs[b-6].login {
            cli_stop(cli_jobs[b-6]);
            return provider_cli_start(app,i,false,false,now);
        }
        if cli_jobs[b-6].pid>=0 { continue; }
        if act==CLI_INSTALL+b && rt.bin_path.len==0 {
            let guide=if b==6 { "https://code.claude.com/docs/en/setup" } else { "https://developers.openai.com/codex/cli/" };
            if !terminal_system_url(guide) { show_toast(app,guide,true,now); }
            return true;
        }
        if rt.bin_path.len==0 { continue; }
        if act==CLI_CHECK+b && rt.cli_status==CliStatus.SignedIn { return provider_cli_start(app,i,false,true,now); }
        if act==CLI_LOGIN+b && (rt.cli_status==CliStatus.SignedOut || rt.cli_status==CliStatus.Failed) {
            let ok=provider_cli_start(app,i,true,true,now);
            show_toast(app,if ok { tr(app.zh_locale,"请在浏览器中完成授权","Finish signing in in your browser") }
                else { tr(app.zh_locale,"无法启动 CLI，请重新扫描或安装","Could not start the CLI. Rescan or reinstall.") },!ok,now);
            return true;
        }
    }
    false
}
