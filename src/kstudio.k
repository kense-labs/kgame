namespace kgame;
import kgpui;
import kgpui.macos;
import os;
import std;

extern ptr fn kstudio_request(fp:u64,workspace:u64,sel:u64,url:u64,configuration:u64,completion:u64);
var kstudio_last_path:u8[>..]=[];
var kstudio_last_ms:i64= -1;

fn kstudio_absolute(path:const u8[:]) -> bool {
    if path.len<2 || path[0]!='/' || !kgpui::valid_utf8(path) { return false; }
    for c in path { if c<32 || c==127 { return false; } }
    true
}

// Startup can create a placeholder project rooted at HOME. Never use that
// or active_worktree_dir's first-project / current-directory fallback.
fn kstudio_worktree(app:AppState&,home:const u8[:]) -> u8[>..] {
    if app.active_worktree_id<=0 || app.active_project_id<=0 || !kstudio_absolute(home) ||
       find_project_idx(app,app.active_project_id)<0 { return str(""); }
    var found:i64= -1;
    for i in app.worktrees.len {
        let w=app.worktrees[i];
        if w.id!=app.active_worktree_id { continue; }
        if found>=0 || w.project_id!=app.active_project_id { return str(""); }
        found=i;
    }
    if found<0 { return str(""); }
    let path=app.txt(app.worktrees[found].path);
    var dir:u8[>..]=[];
    if !kstudio_absolute(path) || !realpath(path,dir) || !kstudio_absolute(dir) ||
       !is_dir(dir) || same_directory(dir,home) { return str(""); }
    dir
}

fn kstudio_contents(exe:const u8[:]) -> const u8[:] {
    let dir=path_dirname(exe);
    let parent=path_dirname(dir);
    if path_basename(dir)=="MacOS" && path_basename(parent)=="Contents" { return parent; }
    ""
}

fn kstudio_target(exe:const u8[:]) -> const u8[:] {
    let contents=kstudio_contents(exe);
    let dir=if contents.len>0 { path_dirname(path_dirname(contents)) } else { path_dirname(exe) };
    if path_basename(dir)=="target" { return dir; }
    ""
}

// All candidates originate from kgame's own executable or a fixed
// Applications directory. The selected project's files and PATH are ignored.
fn kstudio_candidate(exe:const u8[:],home:const u8[:],index:i64) -> u8[>..] {
    if index==0 && kstudio_absolute(exe) {
        let contents=kstudio_contents(exe);
        if contents.len>0 { return str(contents,"/Helpers/KStudio.app"); }
    }
    if index==1 && kstudio_absolute(exe) {
        let target=kstudio_target(exe);
        if target.len>0 { return str(path_dirname(path_dirname(target)),"/Kstudio/target/KStudio.app"); }
    }
    if index==2 { return str("/Applications/KStudio.app"); }
    if index==3 && kstudio_absolute(home) { return str(home,"/Applications/KStudio.app"); }
    str("")
}

fn kstudio_matches(value:u64,expected:const u8[:]) -> bool {
    value!=0 && macos::flag1(macos::system.msg,macos::string(expected),macos::selector("isEqual:"),value)!=0
}

fn kstudio_bundle(path:const u8[:]) -> bool {
    if !kstudio_absolute(path) || stat_kind(path,false)!=2 { return false; }
    let plist=str(path,"/Contents/Info.plist");
    let bin=str(path,"/Contents/MacOS/KStudio");
    var resolved:u8[>..]=[];
    if stat_kind(plist,false)!=1 || stat_size(plist,false)>1048576 || stat_kind(bin,false)!=1 ||
       !realpath(bin,resolved) || resolved!=bin { return false; }
    let mode=stat_mode(bin,false);
    if mode<0 || (mode&73)==0 || (mode&2)!=0 { return false; }
    let info=macos::call(macos::cls("NSDictionary"),"dictionaryWithContentsOfFile:",macos::string(plist));
    info!=0 &&
        kstudio_matches(macos::call(info,"objectForKey:",macos::string("CFBundleIdentifier")),"com.kense.kstudio") &&
        kstudio_matches(macos::call(info,"objectForKey:",macos::string("CFBundleExecutable")),"KStudio") &&
        kstudio_matches(macos::call(info,"objectForKey:",macos::string("CFBundlePackageType")),"APPL")
}

fn kstudio_review_home(exe:const u8[:],home:const u8[:]) -> bool {
    let target=kstudio_target(exe);
    let temporary=str_starts_with(home,"/private/tmp/") ||
        (str_starts_with(home,"/private/var/folders/") && str_contains_ci(home,"/T/")) ||
        (target.len>0 && str_starts_with(home,str(target,"/")));
    var resolved:u8[>..]=[];
    temporary && kstudio_absolute(home) && realpath(home,resolved) && resolved==home && is_dir(home)
}

// NSWorkspace only delivers command-line arguments to a *new* instance.
// KStudio can change projects internally, so a running PID is not proof of
// which directory its window currently shows.
fn kstudio_configuration(dir:const u8[:],exe:const u8[:],home:const u8[:],review:bool) -> u64 {
    if !kstudio_absolute(dir) || (review && !kstudio_review_home(exe,home)) { return 0; }
    let config=macos::get(macos::cls("NSWorkspaceOpenConfiguration"),"configuration");
    let folder=macos::string(dir);
    if config==0 || folder==0 { return 0; }
    let argv=macos::call(macos::cls("NSArray"),"arrayWithObject:",folder);
    if argv==0 { return 0; }
    macos::set_value(config,"setCreatesNewApplicationInstance:",1);
    macos::set_value(config,"setArguments:",argv);
    // Launch Services provides its own environment. Never copy kgame's
    // process environment, provider keys or authentication settings.
    if review {
        let vars=macos::get(macos::cls("NSMutableDictionary"),"dictionary");
        let isolated=macos::string(home);
        if vars==0 || isolated==0 { return 0; }
        for name in ["HOME","CFFIXED_USER_HOME"] {
            let _=macos::pair(vars,"setObject:forKey:",isolated,macos::string(name));
        }
        macos::set_value(config,"setEnvironment:",vars);
        macos::set_value(config,"setAddsToRecentItems:",0);
    }
    config
}

fn kstudio_repeated(dir:const u8[:],now:i64) -> bool {
    kstudio_last_ms>=0 && now>=kstudio_last_ms && now-kstudio_last_ms<4000 && kstudio_last_path==dir
}

fn kstudio_open(app:AppState&,now:i64) -> bool {
    var raw:u8[>..]=[];
    var home:u8[>..]=[];
    if env("HOME",raw) && kstudio_absolute(raw) { let _=realpath(raw,home); }
    let dir=kstudio_worktree(app,home);
    if dir.len==0 {
        show_toast(app,tr(app.zh_locale,"请先打开有效的项目文件夹","Open a valid project folder first"),true,now);
        return false;
    }
    if kstudio_repeated(dir,now) { return true; }
    if !macos::load_appkit() {
        show_toast(app,tr(app.zh_locale,"无法启动 KStudio","Cannot launch KStudio"),true,now);
        return false;
    }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let bundle=macos::get(macos::cls("NSBundle"),"mainBundle");
    copy_cstr_ptr(macos::get(macos::get(bundle,"executablePath"),"UTF8String"),raw);
    var exe:u8[>..]=[];
    let _=realpath(raw,exe);
    let review=kstudio_matches(macos::get(bundle,"bundleIdentifier"),"ai.kense.kgame.review");
    let config=kstudio_configuration(dir,exe,home,review);
    let workspace=macos::get(macos::cls("NSWorkspace"),"sharedWorkspace");
    if config==0 || workspace==0 {
        show_toast(app,tr(app.zh_locale,"无法为当前项目启动 KStudio","Cannot launch KStudio for this project"),true,now);
        return false;
    }
    for i in 0..4 {
        let path=kstudio_candidate(exe,home,i);
        if !kstudio_bundle(path) { continue; }
        let url=macos::call(macos::cls("NSURL"),"fileURLWithPath:",macos::string(path));
        if url==0 { continue; }
        kstudio_request(macos::system.msg,workspace,macos::selector("openApplicationAtURL:configuration:completionHandler:"),url,config,0);
        kstudio_last_path.clear();
        kstudio_last_path.append(dir);
        kstudio_last_ms=now;
        return true;
    }
    show_toast(app,tr(app.zh_locale,"未找到可用的 KStudio，请检查安装","No usable KStudio app found. Check your installation."),true,now);
    false
}
