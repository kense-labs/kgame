import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kgame from "..";

fn check(ok:bool,msg:const u8[:]) { if !ok { abort(msg); } }

fn disk(path:const u8[:],expected:const u8[:]) -> bool {
    var raw:u8[>..]=[];
    read_file(path,raw) && raw==expected
}

fn layout(app:kgame::AppState&,zh:bool) {
    app.zh_locale=zh;
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    var els=kgpui::Elements {..};
    kgame::paint_clear();
    kgame::reset_frame_uids();
    check(els.render_elements(tree,state,kgpui::Rect {0,0,300,400}) { u =>
        let root=u.child(-1,kgpui::div(1).flex_col().size_full());
        kgame::studio_tune_build(u,root,app,kgame::active_theme(zh),300);
        let _=u.measure_elements() { text,size => kgpui::Size {text.len*6,18} };
    },"render timer settings");
    check(kgame::str_contains_ci(els.bytes,"Collect") && kgame::str_contains_ci(els.bytes,"orbit") &&
        kgame::str_contains_ci(els.bytes,"Trial") && kgame::str_contains_ci(els.bytes,"stage"),"game info missing");
    for id in [kgame::STUDIO_TUNE_CLOSE,kgame::STUDIO_TUNE_UNDO,kgame::STUDIO_TUNE_SAVE,
        kgame::STUDIO_TUNE_STEP,kgame::STUDIO_TUNE_STEP+1,kgame::STUDIO_TUNE_STEP+2,kgame::STUDIO_TUNE_STEP+3,
        kgame::STUDIO_TUNE_PRESET,kgame::STUDIO_TUNE_PRESET+4] {
        let b=kgame::element_rect(tree,id);
        check(b.x>=0 && b.x+b.w<=300 && b.w>=24 && b.h>=24 &&
              els.element_action(tree,tree.hit_target(kgpui::Point {b.x+b.w/2,b.y+b.h/2}))==id,
              str("clipped or covered timer action ",id));
    }
}

fn main() {
    let tmp=str("/tmp/kgame-tuning-",getpid(),"-",time_ns());
    var dir:u8[>..]=[];
    check(make_dir(tmp) && realpath(tmp,dir) && chmod(dir,448),"temporary worktree");
    let cfg=str(dir,"/game.json");
    let game=str(dir,"/game.k");
    let link=str(dir,"/other.json");
    defer delete_dir(dir);
    defer delete_file(link);
    defer delete_file(game);
    defer delete_file(cfg);
    defer kgame::studio_tune_close();
    let prefix="{\r\n  \"extra\": [{\"seconds\":75},9007199254740997], \"mode\":\"orbit\",\r\n  \"title\": \"Trial\", \"tagline\":\"Collect 75 stars\",\r\n  \"sec\\u006fnds\" : \t";
    let suffix=" \r\n}\r\n";
    let raw=str(prefix,75,suffix);
    check(write_file(game,"// test") && write_file(cfg,raw) && chmod(cfg,416),"fixture");
    var app=kgame::AppState {..};
    app.top_view=kgame::TopView.Crew;
    app.crew_studio=true;
    app.run_shells=false;
    app.active_worktree_id=11;
    app.worktrees.push(kgame::WorktreeInfo {id:11,project_id:1,path:app.put_txt("/elsewhere"),..});
    app.worktrees.push(kgame::WorktreeInfo {id:12,project_id:2,branch:app.put_txt("stage"),path:app.put_txt(dir),..});
    app.studio_targets.push(kgame::StudioTarget {kgame::STUDIO_PLAY+1,2,22,12});
    check(kgame::studio_tune_open(app,1,12) && kgame::studio_tune_visible(1,12) &&
        !kgame::studio_tune_visible(0,12) && !kgame::studio_tune_visible(1,11) && kgame::studio_tune.sid==22,"worktree binding");
    let step=kgame::STUDIO_TUNE_STEP;
    let preset=kgame::STUDIO_TUNE_PRESET;
    let save=kgame::STUDIO_TUNE_SAVE;
    let undo=kgame::STUDIO_TUNE_UNDO;
    check(kgame::studio_tune_action(app,step+3,1) && kgame::studio_tune.draft==83 &&
        kgame::studio_tune_action(app,step+1,2) && kgame::studio_tune.draft==82,"relative and precise steps");
    layout(app,true);
    layout(app,false);
    check(kgame::studio_tune_action(app,undo,3) && kgame::studio_tune.draft==75 && disk(cfg,raw),"reset preview");
    for _ in 40 { let _=kgame::studio_tune_action(app,step,4); }
    check(kgame::studio_tune.draft==10,"minimum");
    for _ in 60 { let _=kgame::studio_tune_action(app,step+3,5); }
    check(kgame::studio_tune.draft==600 && disk(cfg,raw),"bounded draft only");
    check(kgame::studio_tune_action(app,preset+3,6) && kgame::studio_tune_action(app,save,7) &&
        disk(cfg,str(prefix,180,suffix)) && (stat_mode(cfg,false)&511)==416,"exact splice and permissions");
    check(kgame::studio_tune_action(app,undo,8) && disk(cfg,raw),"undo saved setting");
    check(kgame::studio_tune_action(app,preset,9),"draft");
    let stage=app.worktrees[1].branch;
    app.worktrees[1].branch=app.put_txt("renamed");
    check(!kgame::studio_tune_action(app,save,10) && disk(cfg,raw),"reject changed branch");
    app.worktrees[1].branch=stage;
    app.documents.push(kgame::Document {dir:app.put_txt(dir),path:app.put_txt("game.json"),dirty:true,loaded:true,..});
    check(kgame::studio_tune_action(app,save,11) && disk(cfg,raw),"preserve dirty editor");
    app.documents.clear();
    let lock=kgame::kar_lock_dir(dir);
    check(lock>=0 && kgame::studio_tune_action(app,save,12) && disk(cfg,raw),"busy worktree");
    kgame::kar_unlock_fd(lock);
    check(chmod(cfg,256) && kgame::studio_tune_action(app,save,12) && disk(cfg,raw) && chmod(cfg,416),"read-only config");
    let external=str(prefix,76,suffix);
    check(write_file(cfg,external) && kgame::studio_tune_action(app,save,12) && disk(cfg,external),"preserve independent edits");
    check(delete_file(cfg) && write_file(link,raw) && symlink(link,cfg) &&
        kgame::studio_tune_action(app,save,13) && disk(link,raw) && stat_kind(cfg,false)!=1,"reject substituted link");
    check(kgame::studio_tune_action(app,kgame::STUDIO_TUNE_CLOSE,14) && !kgame::studio_tune_open(app,1,12) &&
        delete_file(cfg),"reject link on open");
    let invalid=["9","601","75.0","true","75,\"seconds\":34","75,\"title\":\"two\""];
    for i in invalid.len {
        check(write_file(cfg,str(prefix,invalid[i],suffix)) && !kgame::studio_tune_open(app,1,12),"invalid or duplicate settings");
    }
    var huge=str(raw);
    huge.resize(65537,' ');
    check(write_file(cfg,huge) && !kgame::studio_tune_open(app,1,12),"reject oversized settings");
    for i in kgame::game_modes.len {
        check(write_file(cfg,kgame::game_modes[i]) && kgame::studio_tune_open(app,1,12),"stock template");
        kgame::studio_tune_close();
    }
    write_stdout("PASS studio tuning preview, narrow layout, save, undo and conflict checks\n");
}
