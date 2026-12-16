namespace kwrok;
import os;
import std;

let KWORK_VERSION="0.3.1";
let UPDATE_DAY:i64=86400000;
root struct Updates {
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
    if release_number(version)<=release_number(floor) { return str(""); }
    let dir=str(base,"/",version);
    let bin=str(dir,"/",name);
    if stat_kind(bin,false)!=1 || !provider_cli_valid(b,bin) { return str(""); }
    if b==7 && !provider_cli_executable(str(dir,"/codex-code-mode-host")) { return str(""); }
    bin
}
fn update_stop() {
    if updates.pid>=0 {
        let _=proc_kill(updates.pid,15);
        let _=proc_wait(updates.pid);
        proc_close(updates.pid);
        updates.pid= -1;
    }
}
fn update_start(b:i64,manual:bool,now:i64) -> bool {
    if updates.pid>=0 || market_offline() { return false; }
    let bundle=provider_cli_bundle();
    let path=str(bundle,"/Resources/kwork-update.sh");
    let home=project_store_home();
    if bundle.len==0 || !kstudio_absolute(home) || !provider_cli_executable(path) || stat_kind(path,false)!=1 { return false; }
    var args:u8[>..]=[];
    argv_push(args,"/bin/bash"); argv_push(args,path);
    argv_push(args,if b<0 { "app" } else { provider_cli_name(b) });
    argv_finish(args);
    var vars:u8[>..]=[];
    argv_push(vars,"PATH=/usr/bin:/bin:/usr/sbin:/sbin");
    argv_push(vars,str("HOME=",home)); argv_push(vars,"LANG=en_US.UTF-8"); argv_finish(vars);
    let pid=proc_spawn_ex(args,"/",vars,false,"",true,true);
    if pid<0 { return false; }
    updates.pid=pid;
    updates.deadline=now+(if b<0 { 60000 } else { 480000 });
    updates.manual=manual;
    updates.backend=b;
    updates.stdout_done=false;
    updates.stderr_done=false;
    updates.reply.clear();
    true
}
fn update_action(app:AppState&,now:i64) {
    if updates.available.len>0 {
        if !github_open_external_url(str("https://github.com/kense-labs/kwork/releases/tag/v",updates.available)) {
            show_toast(app,tr(app.zh_locale,"无法打开下载页","Could not open the release page"),true,now);
        }
        return;
    }
    if updates.pid>=0 {
        if updates.backend>=0 { show_toast(app,tr(app.zh_locale,"正在更新 CLI，请稍后重试","CLI update in progress. Try again shortly."),false,now); }
        return;
    }
    if update_start(-1,true,now) { updates.next_app=now+UPDATE_DAY; }
    else { show_toast(app,tr(app.zh_locale,"暂时无法检查更新","Unable to check for updates"),true,now); }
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
    if !success || n<0 {
        updates.next_app=now+3600000;
        if updates.manual { show_toast(app,tr(zh,"检查更新失败，请稍后重试","Update check failed. Try again later."),true,now); }
        return;
    }
    updates.available.clear();
    if n>release_number(KWORK_VERSION) {
        updates.available.append(version);
        show_toast(app,str(tr(zh,"发现 Kwork ","Kwork "),version,tr(zh,"，请在设置中更新"," available in Settings")),false,now);
    } else if updates.manual {
        show_toast(app,tr(zh,"已是最新版本","Kwork is up to date"),false,now);
    }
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
        if app.check_updates && now>=updates.next_app {
            updates.next_app=now+UPDATE_DAY;
            return update_start(-1,false,now);
        }
        if !app.auto_cli_updates { return false; }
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
            update_finish(app,false,now);
            return true;
        }
        if flags==0 { return false; }
        if !updates.stdout_done && (flags&1)!=0 && proc_read_out(pid,updates.reply,128)<=0 { updates.stdout_done=true; }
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
