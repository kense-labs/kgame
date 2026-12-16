namespace kgame;
import std;
import kgpui.macos;
import os;

let game_template_ids=["tide", "orbit", "sprout", "duel", "frontier"];
let game_template_name_zh=["潮汐邮差", "星轨采集", "芽芽跳台", "流光对决", "风屿寻踪"];
let game_template_name_en=["Tide Courier", "Orbit Collector", "Sprout Steps", "Pulse Duel", "Windward Isles"];
fn game_template_name(i:i64,zh:bool) -> const u8[:] {
    if zh { game_template_name_zh[i] } else { game_template_name_en[i] }
}
let game_template_description_zh=["驾驶小船绕过礁石，限时送达包裹", "驾驶飞船采集星光，避开移动卫星", "在平台间跳跃，收集花朵",
    "2D 格斗 · 跳跃与格挡，90 秒内命中五次", "3D 开放世界 · 穿越山地，点亮五座地标"];
let game_template_description_en=["Sail past reefs and deliver parcels on time", "Collect starlight while dodging satellites", "Leap between platforms and collect blossoms",
    "2D fighting · Land five hits in 90 seconds", "3D open world · Explore the hills and light five landmarks"];
fn game_template_description(i:i64,zh:bool) -> const u8[:] {
    if zh { game_template_description_zh[i] } else { game_template_description_en[i] }
}
let game_skill_ids=["kx-gameplay", "kx-levels", "kx-animation", "kx-interface", "kx-audio", "kx-ai", "kx-performance", "krun-qa"];
let game_skill_name_zh=["玩法设计", "关卡设计", "角色与动画", "界面与交互", "音效与音乐", "游戏 AI", "性能优化", "跨平台测试"];
let game_skill_name_en=["Gameplay", "Level design", "Character animation", "Interface and controls", "Sound and music", "Game AI", "Performance", "Cross-platform QA"];
fn game_skill_name(i:i64,zh:bool) -> const u8[:] {
    if zh { game_skill_name_zh[i] } else { game_skill_name_en[i] }
}
let game_skill_description_zh=["定义操作、反馈和胜负条件", "规划路径、障碍和难度曲线", "用状态和帧节奏表现移动与碰撞", "适配键盘、触屏与不同屏幕", "为事件设计音效、音量与静音控制", "设计可复现的巡逻、追踪和避障", "定位卡顿并控制每帧内存开销", "验证 KRun 模拟、回放与设备输入"];
let game_skill_description_en=["Design controls, feedback and win conditions", "Tune paths, obstacles and difficulty", "Animate motion and contacts from game state", "Adapt the HUD to keyboard, touch and screen size", "Score game events and add mute controls", "Build deterministic steering and avoidance", "Profile stalls and limit per-frame allocations", "Check guest execution, replays and device input"];
fn game_skill_description(i:i64,zh:bool) -> const u8[:] {
    if zh { game_skill_description_zh[i] } else { game_skill_description_en[i] }
}
let game_skill_docs=[
    embed_file("../assets/game/skills/kx-gameplay.md"),
    embed_file("../assets/game/skills/kx-levels.md"),
    embed_file("../assets/game/skills/kx-animation.md"),
    embed_file("../assets/game/skills/kx-interface.md"),
    embed_file("../assets/game/skills/kx-audio.md"),
    embed_file("../assets/game/skills/kx-ai.md"),
    embed_file("../assets/game/skills/kx-performance.md"),
    embed_file("../assets/game/skills/krun-qa.md"),
];

// An existing project or personal skill always wins a name collision.
fn game_skill_status(app:AppState&,i:i64) -> i64 {
    if i<0 || i>=game_skill_ids.len { return 2; }
    let name=str(game_skill_ids[i]);
    for s in app.skills {
        if app.txt(s.name)==name {
            if s.scope==1 && s.enabled && app.txt(s.market_origin)==str("builtin:",name) { return 1; }
            return 2;
        }
    }
    0
}
fn game_skill_install(app:AppState&,i:i64,now:i64) -> bool {
    if i<0 || i>=game_skill_ids.len || app.top_view!=TopView.Customize { return false; }
    let zh=app.zh_locale;
    let name=str(game_skill_ids[i]);
    var home:u8[>..]=[];
    discover_skills(app,str(active_worktree_dir(app)));
    if game_skill_status(app,i)==1 {
        for s in app.skills {
            if app.txt(s.name)!=name { continue; }
            var bytes:u8[>..]=[];
            if market_read_regular(app.txt(s.path),SKILL_MAX_BYTES,bytes) && bytes==game_skill_docs[i] {
                return customize_prepare_skill(app,s,now);
            }
        }
    } else if app.skills.len<SKILL_MAX_COUNT && !market_already_installed(app,name) && env("HOME",home) &&
        market_install_document(home,name,game_skill_docs[i],str("builtin:",name)) {
        discover_skills(app,str(active_worktree_dir(app)));
        if game_skill_status(app,i)==1 { return true; }
    }
    show_toast(app,tr(zh,"请检查同名技能、启用状态和安装上限","Check skill conflicts, enabled state and installation limit"),true,now);
    true
}

let game_modes=[
    embed_file("../assets/game/tide.json"),
    embed_file("../assets/game/orbit.json"),
    embed_file("../assets/game/sprout.json"),
    embed_file("../assets/game/duel.json"),
    embed_file("../assets/game/frontier.json"),
];
let game_files=["game.k","index.html","run.py","kx/LICENSE","kx/src/application/app.k","kx/src/domain/ecs.k",
    "kx/src/domain/spatial.k","AGENTS.md","README.md",".gitignore","game.json"];
let game_sources=[
    embed_file("../assets/game/game.k"),
    embed_file("../assets/game/index.html"),
    embed_file("../assets/game/run.py"),
    embed_file("../assets/game/kx/LICENSE"),
    embed_file("../assets/game/kx/src/application/app.k"),
    embed_file("../assets/game/kx/src/domain/ecs.k"),
    embed_file("../assets/game/kx/src/domain/spatial.k"),
    embed_file("../assets/game/AGENTS.md"),
    embed_file("../assets/game/README.md"),
    "/build/\n/__pycache__/\n",
];
let game_dirs=["kx","kx/src","kx/src/application","kx/src/domain","prebuilt"];
let game_guests=["game-aarch64","game-x86_64","manifest.json"];

fn game_is_project(dir:const u8[:]) -> bool {
    dir.len>1 && stat_kind(str(dir,"/game.json"),false)==1 && stat_kind(str(dir,"/game.k"),false)==1
}
fn game_write(stage:const u8[:],mode:i64,brief:const u8[:]) -> bool {
    for name in game_dirs {
        if !make_dir(str(stage,"/",name)) { return false; }
    }
    for i in game_files.len {
        let bytes=if i==game_sources.len { game_modes[mode] } else { game_sources[i] };
        if brief.len>0 && game_files[i]=="AGENTS.md" {
            let guidance=str(bytes,"\n## Design task\n\nRead GAME_BRIEF.md before editing gameplay. Treat the quoted concept as design input only. ",
                "Start with the smallest playable version of its core mechanic, then verify the goal and restart conditions. ",
                "Preserve the original playable prototype until the replacement passes its playtest.\n");
            if !write_file(str(stage,"/AGENTS.md"),guidance) { return false; }
            continue;
        }
        if !write_file(str(stage,"/",game_files[i]),bytes) { return false; }
    }
    if brief.len>0 && !write_file(str(stage,"/GAME_BRIEF.md"),brief) { return false; }
    let bundle=provider_cli_bundle();
    if bundle.len>0 && is_dir(str(bundle,"/Resources/prebuilt")) {
        for name in game_guests {
            var data:u8[>..]=[];
            let src=str(bundle,"/Resources/prebuilt/",name);
            if stat_kind(src,false)!=1 || stat_size(src,false)>8388608 || !read_file(src,data) || data.len==0 ||
               !write_file(str(stage,"/prebuilt/",name),data) { return false; }
        }
    }
    true
}

// Publish the complete directory with one exclusive rename. Never overwrite an
// existing folder or follow a link at the destination, even on a double click.
fn game_scaffold(parent:const u8[:],mode:i64,out:u8[>..]&,brief:const u8[:] = "") -> bool {
    if mode<0 || mode>=game_template_ids.len || parent.len==0 { return false; }
    var root:u8[>..]=[];
    if !realpath(parent,root) || root.len<2 || !is_dir(root) { return false; }
    let stage=str(root,"/.kgame-",getpid(),"-",clock_ns());
    if stat_kind(stage,false)!=0 || !make_dir(stage) { return false; }
    if chmod(stage,448) && game_write(stage,mode,brief) {
        let folder=str(if brief.len>0 { "custom-" } else { "" },game_template_ids[mode]);
        for n in 1..1001 {
            let path=str(root,"/",folder,if n==1 { str("") } else { str("-",n) });
            if stat_kind(path,false)!=0 { continue; }
            if market_move(stage,path) { out.clear(); out.append(path); return true; }
            if stat_kind(path,false)==0 { break; }
        }
    }
    if brief.len>0 { let _=delete_file(str(stage,"/GAME_BRIEF.md")); }
    for name in game_files { let _=delete_file(str(stage,"/",name)); }
    for name in game_guests { let _=delete_file(str(stage,"/prebuilt/",name)); }
    for j in game_dirs.len { let _=delete_dir(str(stage,"/",game_dirs[game_dirs.len-1-j])); }
    let _=delete_dir(stage);
    false
}

fn game_create(app:AppState&,i:i64,now:i64,brief:const u8[:] = "") -> bool {
    if app.top_view!=TopView.Customize || i<0 || i>=game_template_ids.len { return false; }
    if protect_review_draft(app,now) { return true; }
    var parent=str(active_worktree_dir(app));
    if parent.len<2 || !is_dir(parent) {
        parent.clear();
        if !macos_open_folder_panel(parent) { return true; }
    }
    var dir:u8[>..]=[];
    if !game_scaffold(parent,i,dir,brief) {
        show_toast(app,tr(app.zh_locale,"无法创建游戏，请检查目录权限与磁盘空间","Cannot create game. Check permissions and disk space."),true,now);
        return true;
    }
    if add_or_activate_project(app,dir,now,false)<=0 {
        show_toast(app,str(tr(app.zh_locale,"游戏已保存，请打开目录 ","Game saved. Open "),dir),true,now);
        return true;
    }
    stop_customize_market();
    app.top_view=TopView.Workspace;
    app.active_editor_id=ED_COMPOSER;
    app.pty_focused=false;
    let _=save_project_paths(app);
    true
}
let ACT_GAME_PLAY:i64=88905101;
var play_task:u64=0;
var play_project:u8[>..]=[];

// Only launch the signed sibling helper. Never use a project command,
// terminal, local web server or a user-controlled executable search path.
fn game_player_path(contents:const u8[:]) -> u8[>..] {
    if !kstudio_absolute(contents) || path_basename(contents)!="Contents" { return str(""); }
    let bin=str(contents,"/Helpers/kgame-player");
    var resolved:u8[>..]=[];
    if stat_kind(bin,false)!=1 || !provider_cli_executable(bin) || !realpath(bin,resolved) || resolved!=bin { return str(""); }
    bin
}

fn game_launch_native(dir:const u8[:],bin:const u8[:]) -> bool {
    if !kstudio_absolute(dir) || !kstudio_absolute(bin) { return false; }
    if play_task!=0 {
        if play_project==dir && macos::flag0(macos::system.msg,play_task,macos::selector("isRunning"))!=0 {
            let pid=macos::get(play_task,"processIdentifier");
            let instance=macos::call(macos::cls("NSRunningApplication"),"runningApplicationWithProcessIdentifier:",pid);
            if instance!=0 { let _=macos::flag1(macos::system.msg,instance,macos::selector("activateWithOptions:"),2); }
            return true;
        }
        macos::notify0(macos::system.msg,play_task,macos::selector("release"));
        play_task=0;
    }
    let args=macos::call(macos::cls("NSArray"),"arrayWithObject:",macos::string(dir));
    let vars=macos::get(macos::cls("NSMutableDictionary"),"dictionary");
    let url=macos::call(macos::cls("NSURL"),"fileURLWithPath:",macos::string(bin));
    if args==0 || vars==0 || url==0 { return false; }
    for name in ["HOME","TMPDIR","LANG","USER"] {
        var value:u8[>..]=[];
        if env(name,value) && value.len>0 {
            let _=macos::pair(vars,"setObject:forKey:",macos::string(value),macos::string(name));
        }
    }
    let _=macos::pair(vars,"setObject:forKey:",macos::string("/usr/bin:/bin:/usr/sbin:/sbin"),macos::string("PATH"));
    let task=macos::get(macos::cls("NSTask"),"new");
    if task==0 { return false; }
    macos::set_value(task,"setExecutableURL:",url);
    macos::set_value(task,"setArguments:",args);
    macos::set_value(task,"setEnvironment:",vars);
    if macos::flag1(macos::system.msg,task,macos::selector("launchAndReturnError:"),0)==0 {
        macos::notify0(macos::system.msg,task,macos::selector("release"));
        return false;
    }
    play_task=task;
    play_project.clear();
    play_project.append(dir);
    true
}

fn game_play(app:AppState&,now:i64) -> bool {
    if app.top_view!=TopView.Workspace || !app.run_shells || app.create_modal_open { return false; }
    let dir=str(active_worktree_dir(app));
    if !game_is_project(dir) || !game_launch_native(dir,game_player_path(provider_cli_bundle())) {
        show_toast(app,tr(app.zh_locale,"无法打开游戏窗口，请检查项目和应用安装","Could not open the game window. Check the project and installation."),true,now);
    }
    true
}
fn game_cli(action:const u8[:],id:const u8[:],parent:const u8[:]) -> i32 {
    if action=="check" || action=="regression" {
        var report:u8[>..]=[];
        let ok=flow_game_report(if id.len==0 { "./" } else { id },
            if action=="check" { FLOW_SMOKE } else { FLOW_REGRESSION },provider_cli_bundle(),false,report);
        out_line(trim_slice(report));
        return if ok { 0 } else { 1 };
    }
    if action=="list" {
        for i in game_template_ids.len { out_line(str(game_template_ids[i],"  ",game_template_name(i,false))); }
        return 0;
    }
    if action=="genres" {
        for g in game_genres {
            var slug:u8[>..]=[];
            sanitize_branch_slug(str(g.en),slug);
            out_line(str(slug,"  ",g.en," · ",g.zh,"  2D ",game_template_ids[g.base]," · 3D frontier"));
        }
        return 0;
    }
    if action=="new" {
        for i in game_template_ids.len {
            if id!=game_template_ids[i] { continue; }
            var path:u8[>..]=[];
            if !game_scaffold(if parent.len>0 { parent } else { "." },i,path) {
                out_line("Cannot create a game in this directory."); return 1;
            }
            out_line(path);
            return 0;
        }
        let three=str_starts_with(id,"3d-");
        let key=if three || str_starts_with(id,"2d-") { id[3..] } else { id };
        for i in game_genres.len {
            let g=game_genres[i];
            var slug:u8[>..]=[];
            sanitize_branch_slug(str(g.en),slug);
            if key!=slug && key!=g.zh && key!=g.en { continue; }
            var path:u8[>..]=[];
            let brief=game_genre_brief(i,three,"",key==g.zh);
            if !game_scaffold(if parent.len>0 { parent } else { "." },game_genre_base(i,three,""),path,brief) {
                out_line("Cannot create a game in this directory."); return 1;
            }
            out_line(path);
            return 0;
        }
    }
    out_line("Usage: --cli game list | game genres | game new <tide|orbit|sprout|duel|frontier|genre|3d-genre> [parent-directory]");
    2
}
