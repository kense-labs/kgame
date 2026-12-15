namespace kwrok;
import os;
import std;

// The CLIs own their browser redirects and credential storage. Grok's
// status command can exit 0 when signed out, so also check its banner.
enum CliStatus { None, Pending, Checking, SignedOut, SigningIn, SignedIn, Failed }
let CLI_LOGIN:i64=5100;   // + CLI backend
let CLI_CANCEL:i64=5110;
let CLI_CHECK:i64=5120;
let CLI_INSTALL:i64=5130;
let CLI_ACTION_END:i64=CLI_INSTALL+BACKEND_COUNT;
let CLI_CHECK_MS:i64=12000;
let GROK_LOGIN_PREFIX="You are logged in with ";
let GROK_SIGNED_OUT="You are not authenticated.";

struct CliLoginJob {
    pid:i64= -1,
    deadline:i64=0,
    login:bool=false,
    notify:bool=false,
    authorized:bool=false,
    stdout_done:bool=false,
    stderr_done:bool=false,
    grok_check:bool=false,
    grok_positive:i64=0,
    grok_negative:i64=0,
    grok_period:bool=false,
    grok_done:bool=false,
    recheck:bool=false,
}
var cli_jobs=[CliLoginJob {..};3];

fn provider_login_backend(b:i64) -> bool { b==6 || b==7 || b==GROK_BACKEND }
fn provider_cli_needs_model(app:AppState&,b:i64) -> bool {
    app.provider_cfg.models[b].len==0 &&
        !(app.provider_cfg.chosen && app.provider_cfg.active_backend==b && app.provider_cfg.active_model.len>0)
}
fn provider_cli_path(bin:const u8[:]) -> u8[>..] {
    str("PATH=",path_dirname(bin),":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin")
}
fn provider_cli_name(b:i64) -> const u8[:] {
    if b==6 { "claude" } else if b==7 { "codex" } else if b==GROK_BACKEND { "grok" } else { "" }
}
fn provider_cli_executable(bin:const u8[:]) -> bool {
    if bin.len==0 || bin[0]!='/' || str_contains_ci(bin,"/../") || str_contains_ci(bin,"/./") { return false; }
    for c in bin { if c<32 || c==127 { return false; } }
    let mode=stat_mode(bin,true);
    stat_kind(bin,true)==1 && mode>=0 && (mode&73)!=0 && (mode&2)==0
}
fn provider_cli_valid(b:i64,bin:const u8[:]) -> bool {
    provider_login_backend(b) && provider_cli_executable(bin) && path_basename(bin)==provider_cli_name(b) &&
        (stat_mode(path_dirname(bin),true)&2)==0
}
fn provider_cli_missing(app:AppState&,i:i64) {
    app.runtimes[i].available=false;
    app.runtimes[i].cli_status=CliStatus.None;
    app.runtimes[i].bin_path=arena_empty();
}
// Check only at submission, never while laying out a model list. A passive
// sign-in detected in Settings is not consent to run a restored chat.
fn provider_turn_ready(app:AppState&,b:i64) -> bool {
    if !provider_login_backend(b) { return backend_is_ready(app,b); }
    if !model_configured(app,b) { return false; }
    for i in app.runtimes.len {
        if app.runtimes[i].backend_id!=b { continue; }
        if provider_cli_executable(app.txt(app.runtimes[i].bin_path)) { return true; }
        provider_cli_missing(app,i);
        return false;
    }
    false
}
fn provider_cli_find(b:i64,bin:u8[>..]&) -> bool {
    bin.clear();
    if !provider_login_backend(b) { return false; }
    let name=provider_cli_name(b);
    var home:u8[>..]=[];
    if env("HOME",home) && home.len>0 {
        if b==GROK_BACKEND {
            let grok=str(home,"/.grok/bin/grok");
            if provider_cli_valid(b,grok) { bin.append(grok); return true; }
        }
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

fn provider_login_busy() -> bool {
    for job in cli_jobs { if job.pid>=0 { return true; } }
    false
}
fn cli_stop(job:CliLoginJob&) {
    if job.pid>=0 {
        let _=proc_kill(job.pid,9);
        let _=proc_wait(job.pid);
        proc_close(job.pid);
    }
    job=CliLoginJob {..};
}
fn provider_login_stop() {
    for i in 0..cli_jobs.len { cli_stop(cli_jobs[i]); }
}

fn cli_auth_error(detail:const u8[:]) -> bool {
    for marker in ["not authenticated","not logged in","login required","please log in","please sign in",
        "please run /login","sign in again","401 unauthorized",
        "authentication required","session expired","session has expired","token expired","token has expired","invalid_grant"] {
        if str_contains_ci(detail,marker) { return true; }
    }
    false
}
// A turn failure is only a reason to inspect the same CLI. An unrelated
// model/network failure or an inconclusive probe must not change the login.
fn provider_login_recheck(app:AppState&,b:i64,bin:Span,now:i64) {
    if !provider_login_backend(b) || cli_jobs[b-6].pid>=0 { return; }
    for i in app.runtimes.len {
        let rt=app.runtimes[i];
        if rt.backend_id!=b || !rt.available || rt.cli_status!=CliStatus.SignedIn ||
           app.txt(rt.bin_path)!=app.txt(bin) { continue; }
        let _=provider_cli_start(app,i,false,false,now,false,true);
        return;
    }
}

fn provider_cli_start(app:AppState&,i:i64,login:bool,notify:bool,now:i64,authorized:bool=false,recheck:bool=false) -> bool {
    let rt=app.runtimes[i];
    let b=rt.backend_id;
    if !provider_login_backend(b) || cli_jobs[b-6].pid>=0 { return false; }
    let bin=app.txt(rt.bin_path);
    if !provider_cli_valid(b,bin) {
        provider_cli_missing(app,i);
        return false;
    }
    var args:u8[>..]=[];
    argv_push(args,bin);
    if b==6 { argv_push(args,"auth"); argv_push(args,if login { "login" } else { "status" }); }
    else if b==GROK_BACKEND {
        if login { argv_push(args,"login"); argv_push(args,"--oauth"); }
        else { argv_push(args,"models"); }
    }
    else { argv_push(args,"login"); if !login { argv_push(args,"status"); } }
    argv_finish(args);
    // A narrowly scoped environment prevents an API key inherited by Kwork
    // from masquerading as an interactive CLI login. No shell or project cwd.
    var vars:u8[>..]=[];
    argv_push(vars,provider_cli_path(bin));
    for key in ["HOME","USER","LOGNAME","LANG","TMPDIR","CODEX_HOME","CLAUDE_CONFIG_DIR"] {
        if b==GROK_BACKEND && (key=="CODEX_HOME" || key=="CLAUDE_CONFIG_DIR") { continue; }
        var value:u8[>..]=[];
        if env(key,value) && value.len>0 { argv_push(vars,str(key,"=",value)); }
    }
    argv_finish(vars);
    let pid=proc_spawn_ex(args,"/",vars,false,"",true,true);
    if !recheck { app.runtimes[i].available=false; }
    if pid<0 {
        if !recheck { app.runtimes[i].cli_status=CliStatus.Failed; }
        return false;
    }
    cli_jobs[b-6]=CliLoginJob {pid:pid,deadline:now+(if login { 300000 } else { CLI_CHECK_MS }),
        login:login,notify:notify,authorized:authorized,grok_check:b==GROK_BACKEND && !login,recheck:recheck,..};
    if !recheck { app.runtimes[i].cli_status=if login { CliStatus.SigningIn } else { CliStatus.Checking }; }
    true
}

// Match the first stdout line even when split across reads. Keep only
// match lengths, never the reported account, tokens or model list.
fn grok_status_bytes(job:CliLoginJob&,chunk:const u8[:]) {
    if job.grok_done { return; }
    for c in chunk {
        if c==10 || c==13 { job.grok_done=true; break; }
        let p=job.grok_positive;
        let n=job.grok_negative;
        if p>=0 && p<GROK_LOGIN_PREFIX.len {
            job.grok_positive=if c==GROK_LOGIN_PREFIX[p] { p+1 } else { -1 };
        } else if p==GROK_LOGIN_PREFIX.len {
            job.grok_positive=if c>32 && c!='.' { p+1 } else { -1 };
        } else if p>GROK_LOGIN_PREFIX.len {
            job.grok_period=c=='.';
        }
        if n>=0 && n<GROK_SIGNED_OUT.len {
            job.grok_negative=if c==GROK_SIGNED_OUT[n] { n+1 } else { -1 };
        }
        if job.grok_negative==GROK_SIGNED_OUT.len || (job.grok_positive<0 && job.grok_negative<0) {
            job.grok_done=true;
            break;
        }
    }
}
fn grok_status_code(job:CliLoginJob,code:i32) -> i32 {
    if job.grok_negative==GROK_SIGNED_OUT.len { return 1; }
    if code==0 && job.grok_positive>GROK_LOGIN_PREFIX.len && job.grok_period { return 0; }
    -1
}

fn provider_cli_poll(job:CliLoginJob&,now:i64) -> i32,bool {
    var discard:u8[>..]=[];
    for _ in 0..4 {
        let flags=proc_poll(job.pid,0);
        if flags<0 || now>=job.deadline { cli_stop(job); return -1,true; }
        if flags==0 { break; }
        if !job.stdout_done && (flags&1)!=0 {
            job.stdout_done=proc_read_out(job.pid,discard,8192)<=0;
            if job.grok_check { grok_status_bytes(job,discard); }
        }
        discard.clear();
        if !job.stderr_done && (flags&2)!=0 { job.stderr_done=proc_read_err(job.pid,discard,8192)<=0; }
        discard.clear();
        if (flags&4)!=0 && job.stdout_done && job.stderr_done {
            var code=proc_wait(job.pid);
            proc_close(job.pid);
            if job.grok_check { code=grok_status_code(job,code); }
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
        if !provider_login_backend(b) { continue; }
        let j=b-6;
        let bit=1<<j;
        let enabled=(app.enabled_clis & bit)!=0;
        if rt.cli_status==CliStatus.Pending {
            // No background authorization. Check only configured providers
            // and installed CLIs on the provider settings page.
            app.runtimes[i].available=false;
            if settings || enabled || app.provider_cfg.models[b].len>0 || (app.provider_cfg.chosen && app.provider_cfg.active_backend==b) {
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
        if job.recheck {
            if code==1 && rt.cli_status==CliStatus.SignedIn {
                app.runtimes[i].available=false;
                app.runtimes[i].cli_status=CliStatus.SignedOut;
            }
            continue;
        }
        if job.login && code==0 {
            let _=provider_cli_start(app,i,false,true,now,true);
            continue;
        }
        let ready=!job.login && code==0 && provider_cli_valid(b,app.txt(rt.bin_path));
        app.runtimes[i].available=ready;
        app.runtimes[i].cli_status=if ready { CliStatus.SignedIn }
            else if !job.login && code==1 { CliStatus.SignedOut } else { CliStatus.Failed };
        // A background status check must not opt a user into a detected CLI.
        if ready && job.authorized { app.enabled_clis |= bit; }
        let opted_in=enabled || job.authorized;
        if b==7 && ready && (opted_in || !provider_cli_needs_model(app,b)) {
            let replace_default=settings && app.provider_cfg.active_backend==7 &&
                trim_slice(ed_model.text)==configured_model(app,7);
            let _=refresh_codex_models(app);
            if replace_default { editor_set(ED_MODEL,configured_model(app,7)); }
        }
        // Restore only explicit opt-ins, and only after a new successful check.
        // Never rewrite providers.json (including imported keys) on sign-in.
        if ready && opted_in && provider_cli_needs_model(app,b) && !(b==7 && app.codex_models.present) {
            let selected=default_model_span(app,b);
            app.provider_cfg.models[b]=if selected.len>0 { selected } else { app.put_txt(backend_default_model(b)) };
        }
        if ready && (opted_in || app.provider_cfg.active_backend==b) { let _=adopt_blank_chat_default(app,b); }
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
        if !provider_login_backend(b) { continue; }
        if act==CLI_CANCEL+b && rt.cli_status==CliStatus.SigningIn && cli_jobs[b-6].login {
            cli_stop(cli_jobs[b-6]);
            return provider_cli_start(app,i,false,false,now);
        }
        if cli_jobs[b-6].pid>=0 { continue; }
        if act==CLI_INSTALL+b && rt.bin_path.len==0 {
            let guide=if b==6 { "https://code.claude.com/docs/en/setup" }
                else if b==GROK_BACKEND { "https://docs.grok.com/build/overview" }
                else { "https://developers.openai.com/codex/cli/" };
            if !terminal_system_url(guide) { show_toast(app,guide,true,now); }
            return true;
        }
        if rt.bin_path.len==0 { continue; }
        if act==CLI_CHECK+b && rt.cli_status==CliStatus.SignedIn {
            let enable=provider_cli_needs_model(app,b);
            return provider_cli_start(app,i,false,true,now,enable);
        }
        if act==CLI_LOGIN+b && (rt.cli_status==CliStatus.SignedOut || rt.cli_status==CliStatus.Failed) {
            let ok=provider_cli_start(app,i,true,true,now);
            show_toast(app,if ok { tr(app.zh_locale,"请在浏览器中完成授权","Finish signing in in your browser") }
                else { tr(app.zh_locale,"无法启动 CLI，请重新扫描或安装","Could not start the CLI. Rescan or reinstall.") },!ok,now);
            return true;
        }
    }
    false
}
