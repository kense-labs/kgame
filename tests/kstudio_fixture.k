namespace kstudio_fixture;
import kwrok;
import kgpui.macos;
import os;
import std;

fn require(ok:bool,reason:const u8[:]) { if !ok { abort(reason); } }

// No NSWorkspace launches. Construct the actual configuration and inspect
// exactly what Launch Services would receive, including test-only isolation.
fn check_config(dir:const u8[:],home:const u8[:],exe:const u8[:]) {
    for review in [false,true] {
        let cfg=kwrok::kstudio_configuration(dir,exe,home,review);
        require(cfg!=0 && macos::flag0(macos::system.msg,cfg,macos::selector("createsNewApplicationInstance"))!=0,
            "KStudio must receive new-instance arguments");
        let argv=macos::get(cfg,"arguments");
        require(macos::get(argv,"count")==1 && kwrok::kstudio_matches(macos::get(argv,"firstObject"),dir),
            "current worktree must be one literal directory argument");
        let vars=macos::get(cfg,"environment");
        if review {
            require(macos::get(vars,"count")==2 &&
                kwrok::kstudio_matches(macos::call(vars,"objectForKey:",macos::string("HOME")),home) &&
                kwrok::kstudio_matches(macos::call(vars,"objectForKey:",macos::string("CFFIXED_USER_HOME")),home),
                "review must isolate its home without copying private variables");
        } else { require(macos::get(vars,"count")==0,"production must not export Kwork's environment"); }
    }
    require(kwrok::kstudio_configuration(dir,exe,"/Users/example",true)==0 &&
        kwrok::kstudio_configuration(dir,exe,str(home,"/.."),true)==0 &&
        kwrok::kstudio_configuration(".",exe,home,false)==0,"reject unisolated review or implicit directory");
}

fn check_bundle(root:const u8[:]) {
    let bundle=str(root,"/KStudio.app");
    let contents=str(bundle,"/Contents");
    let mac=str(contents,"/MacOS");
    let executable=str(mac,"/KStudio");
    let info=str(contents,"/Info.plist");
    require(make_dir(bundle) && make_dir(contents) && make_dir(mac),"fixture app directory");
    defer delete_dir(bundle);
    defer delete_dir(contents);
    defer delete_dir(mac);
    let prefix="<plist version=\"1.0\"><dict><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleExecutable</key><string>KStudio</string><key>CFBundleIdentifier</key><string>";
    let suffix="</string></dict></plist>";
    require(write_file(info,str(prefix,"example.invalid",suffix)) && write_file(executable,"fixture") &&
        chmod(executable,448),"fixture metadata");
    defer delete_file(info);
    defer delete_file(executable);
    require(!kwrok::kstudio_bundle(bundle),"reject unrelated application");
    require(write_file(info,str(prefix,"com.kense.kstudio",suffix)) && kwrok::kstudio_bundle(bundle),
        "recognize KStudio bundle layout");
    require(chmod(executable,384) && !kwrok::kstudio_bundle(bundle),"reject unavailable executable");
    require(delete_file(executable) && symlink(info,executable) && chmod(info,448) &&
        !kwrok::kstudio_bundle(bundle),"reject replaced executable");
}

fn test_kstudio() {
    let root=str("/private/tmp/kwork-kstudio-",getpid(),"-",time_ns());
    let home=str(root,"/home");
    let project=str(root,"/main");
    let branch=str(root,"/--新分支 'quoted' $USER ; &");
    require(make_dir(root) && chmod(root,448) && make_dir(home) && make_dir(project) &&
        make_dir(branch),"KStudio fixture");
    defer delete_dir(root);
    defer delete_dir(home);
    defer delete_dir(project);
    defer delete_dir(branch);
    let home_link=str(root,"/linked-home");
    require(symlink(home,home_link),"home alias");
    defer delete_file(home_link);
    var app=kwrok::AppState {..};
    app.projects.push(kwrok::ProjectInfo {id:1,path:app.put_txt(project),..});
    app.worktrees.push(kwrok::WorktreeInfo {id:2,project_id:1,path:app.put_txt(project),is_primary:true,..});
    app.worktrees.push(kwrok::WorktreeInfo {id:3,project_id:1,path:app.put_txt(branch),..});
    app.active_project_id=1;
    require(kwrok::kstudio_worktree(app,home).len==0,"missing worktree must not fall back to primary");
    app.active_worktree_id=2;
    require(kwrok::kstudio_worktree(app,home)==project,"primary project");
    app.active_worktree_id=3;
    let dir=kwrok::kstudio_worktree(app,home);
    require(dir==branch,"linked worktree outside main checkout");
    app.worktrees.push(kwrok::WorktreeInfo {id:3,project_id:1,path:app.put_txt(project),..});
    require(kwrok::kstudio_worktree(app,home).len==0,"ambiguous worktree id");
    let _=app.worktrees.pop();
    app.worktrees[1].project_id=7;
    require(kwrok::kstudio_worktree(app,home).len==0,"stale project");
    app.worktrees[1].project_id=1;
    for bad in ["",".","../repo","/","/..",home,home_link,str(root,"/gone"),str(branch,"\0--smoke"),str(branch,"\n")] {
        app.worktrees[1].path=app.put_txt(bad);
        require(kwrok::kstudio_worktree(app,home).len==0,"implicit, missing, malformed or home path");
    }
    let exe="/build/Kwork/target/KworkReview.app/Contents/MacOS/Kwrok";
    require(kwrok::kstudio_candidate(exe,home,0)=="/build/Kwork/target/KworkReview.app/Contents/Helpers/KStudio.app" &&
        kwrok::kstudio_candidate(exe,home,1)=="/build/Kstudio/target/KStudio.app" &&
        kwrok::kstudio_candidate("/build/Kwork/target/kwrok",home,1)=="/build/Kstudio/target/KStudio.app" &&
        kwrok::kstudio_candidate("/Applications/Kwork.app/Contents/MacOS/Kwrok",home,1).len==0 &&
        kwrok::kstudio_candidate(exe,home,2)=="/Applications/KStudio.app" &&
        kwrok::kstudio_candidate(exe,home,3)==str(home,"/Applications/KStudio.app"),"bundled and installed search order");
    kwrok::kstudio_last_path.clear();
    kwrok::kstudio_last_path.append(branch);
    kwrok::kstudio_last_ms=100;
    require(kwrok::kstudio_repeated(branch,101) && !kwrok::kstudio_repeated(project,101) &&
        !kwrok::kstudio_repeated(branch,4100),"only suppress rapid launches of the same worktree");
    kwrok::kstudio_last_path.clear();
    kwrok::kstudio_last_ms= -1;
    require(macos::load_appkit(),"load native configuration types");
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    check_config(dir,home,exe);
    check_bundle(root);
    kwrok::out_line("PASS KStudio folder, application selection, literal arguments and isolated review environment");
}
