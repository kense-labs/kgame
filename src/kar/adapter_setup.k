namespace kgame;
import os;
import std;

// Only built-in IDs in this list may start an installer. A user-supplied
// adapter can override a command but cannot change an install target.
let ADAPTER_INSTALL:i64=5140;
let ADAPTER_OPEN:i64=5160;
let ADAPTER_CANCEL:i64=5180;
let ADAPTER_END:i64=5190;
let adapter_ids=["gemini","opencode","copilot","qwen","pi","kilo","aider","cursor"];
var adapter_active:i64= -1;

fn adapter_guide(id:const u8[:]) -> const u8[:] {
    if id=="aider" { return "https://aider.chat/docs/install.html"; }
    if id=="cursor" { return "https://cursor.com/docs/cli/installation"; }
    ""
}
fn adapter_managed(name:const u8[:]) -> bool {
    for id in adapter_ids { if id==name { return adapter_guide(id).len==0; } }
    false
}
fn adapter_index(app:AppState&,id:const u8[:]) -> i64 {
    for i in app.cli_adapters.len {
        let ad=app.cli_adapters[i];
        if !ad.custom && app.txt(ad.id)==id { return i; }
    }
    -1
}
fn adapter_find(name:const u8[:],found:u8[>..]&) -> bool {
    found.clear();
    if adapter_managed(name) {
        let home=project_store_home();
        let installed=str(home,"/.kwrok/cli/",name,"/bin/",name);
        if home.len>0 && provider_cli_executable(installed) {
            found.append(installed);
            return true;
        }
    }
    let paths=expanded_macos_path();
    var start=0;
    for i in 0..paths.len+1 {
        if i<paths.len && paths[i]!=':' { continue; }
        let dir=paths[start..i];
        start=i+1;
        if dir.len==0 || dir[0]!='/' || str_contains_ci(dir,"/node_modules/") || str_contains_ci(dir,"/.venv/") { continue; }
        let bin=str(dir,"/",name);
        if provider_cli_executable(bin) { found.append(bin); return true; }
    }
    false
}

fn adapter_install_start(id:const u8[:],now:i64) -> bool {
    let root=provider_cli_bundle();
    let helper=str(root,"/Resources/kgame-adapter-install.sh");
    let home=project_store_home();
    if !adapter_managed(id) || root.len==0 || home.len==0 || !provider_cli_executable(helper) ||
        stat_kind(helper,false)!=1 || adapter_job.pid>=0 { return false; }
    var args:u8[>..]=[];
    argv_push(args,"/bin/bash"); argv_push(args,helper); argv_push(args,id); argv_finish(args);
    var vars:u8[>..]=[];
    argv_push(vars,"PATH=/usr/bin:/bin:/usr/sbin:/sbin");
    argv_push(vars,str("HOME=",home)); argv_push(vars,"LANG=en_US.UTF-8"); argv_finish(vars);
    let pid=proc_spawn_ex(args,"/",vars,false,"",true,true);
    if pid<0 { return false; }
    adapter_job=CliLoginJob {pid:pid,deadline:now+600000,installing:true,..};
    true
}

fn adapter_install_tick(app:AppState&,now:i64) -> bool {
    if adapter_job.pid<0 { return false; }
    let code,done=provider_cli_poll(app,-1,adapter_job,now);
    if !done { return false; }
    let active=adapter_active;
    adapter_active= -1;
    if active<0 || active>=adapter_ids.len { return true; }
    let id=str(adapter_ids[active]);
    load_cli_adapters(app);
    let i=adapter_index(app,id);
    if code!=0 || i<0 || !app.cli_adapters[i].available {
        show_toast(app,str(id,tr(app.zh_locale," 安装失败，请检查网络及磁盘空间"," installation failed. Check network and storage.")),true,now);
    }
    true
}

fn adapter_open(app:AppState&,ad:CliAdapter,now:i64) -> bool {
    let bin=str(app.txt(ad.resolved_path));
    let dir=str(active_worktree_dir(app));
    if !app.run_shells || app.active_worktree_id<=0 || !is_dir(dir) || app.tree_in_settings ||
        app.settings_origin!=TopView.Workspace || !provider_cli_executable(bin) || settings_dirty(app) {
        show_toast(app,tr(app.zh_locale,"请先保存设置，再从工作区打开 CLI","Save settings and open the CLI from a workspace"),true,now);
        return true;
    }
    if !settings_action(app,SET_CLOSE,now) { return false; }
    let tid=ensure_pane_tab(app,app.focused_group,PaneKind.Terminal,app.txt(ad.name),ProviderKind.Shell,active_session_id(app),-1,true);
    let ti=terminal_slot(app,tid);
    if ti<0 || !pty_spawn_zsh(app.terminals[ti],dir,28,100,bin) {
        show_toast(app,tr(app.zh_locale,"无法启动 CLI","Could not launch CLI"),true,now);
    }
    return select_tab(app,tid,now);
}

fn adapter_action(app:AppState&,act:i64,now:i64) -> bool {
    if app.top_view!=TopView.Settings || app.settings_section!=SettingsSection.Providers ||
        app.palette_open || app.create_modal_open || settings_location.menu || settings_location.models.popup!=0 { return false; }
    let base=if act>=ADAPTER_CANCEL { ADAPTER_CANCEL } else if act>=ADAPTER_OPEN { ADAPTER_OPEN } else { ADAPTER_INSTALL };
    let slot=act-base;
    if slot<0 || slot>=adapter_ids.len { return false; }
    if base==ADAPTER_CANCEL {
        if slot!=adapter_active || adapter_job.pid<0 { return false; }
        cli_stop(adapter_job);
        adapter_active= -1;
        return true;
    }
    let id=str(adapter_ids[slot]);
    let i=adapter_index(app,id);
    if i<0 { return false; }
    let ad=app.cli_adapters[i];
    if base==ADAPTER_OPEN { return ad.available && adapter_open(app,ad,now); }
    if ad.available || adapter_job.pid>=0 || cli_retiring.len>0 { return false; }
    let guide=adapter_guide(id);
    if guide.len>0 { return terminal_system_url(guide); }
    var found:u8[>..]=[];
    if adapter_find(id,found) { load_cli_adapters(app); return true; }
    if adapter_install_start(id,now) { adapter_active=slot; }
    else { show_toast(app,tr(app.zh_locale,"无法启动安装程序","Could not start the installer"),true,now); }
    true
}
