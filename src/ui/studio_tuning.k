namespace kgame;
import ffi;
import json;
import kgpui;
import os;
import std;

// The native player and run.py both read integer seconds from game.json.
// Keep the original buffer so changing the timer never reformats the project.
let STUDIO_TUNE_CLOSE:i64=89007000;
let STUDIO_TUNE_SAVE:i64=89007001;
let STUDIO_TUNE_UNDO:i64=89007002;
let STUDIO_TUNE_STEP:i64=89007003;
let STUDIO_TUNE_PRESET:i64=89007010;
let TUNE_PRESETS=[30,60,90,180,300];
let TUNE_LIMIT:i64=65536;
root struct StudioTune {
    slot:i64= -1, tree:i64= -1, project:i64= -1, sid:i64= -1,
    dir:u8[>..], branch:u8[>..], source:u8[>..],
    title:u8[>..], mode:u8[>..], goal:u8[>..],
    start:i64, end:i64, saved:i64, draft:i64, previous:i64,
}
var studio_tune=StudioTune {..};

fn studio_tune_close() {
    studio_tune.slot= -1;
    studio_tune.tree= -1;
    studio_tune.project= -1;
    studio_tune.sid= -1;
    studio_tune.dir.clear();
    studio_tune.branch.clear();
    studio_tune.source.clear();
    studio_tune.title.clear();
    studio_tune.mode.clear();
    studio_tune.goal.clear();
    studio_tune.previous=0;
}
fn studio_tune_visible(slot:i64,tree:i64) -> bool {
    slot>=0 && tree>0 && studio_tune.slot==slot && studio_tune.tree==tree
}

// each_member returns raw keys. Decode them too so an escaped duplicate
// cannot make a player and the editor disagree about the active setting.
fn studio_tune_parse(raw:const u8[:]) -> bool {
    if raw.len==0 || raw.len>TUNE_LIMIT || !kgpui::valid_utf8(raw) { return false; }
    var r=json::reader(raw);
    var scratch:u8[>..]=[];
    var seen=0;
    var valid=true;
    json::each_member(r) { key =>
        let field,ok=json::decode_string(key,0,key.len,scratch);
        let bit=if field=="seconds" { 1 } else if field=="mode" { 2 }
            else if field=="title" { 4 } else if field=="tagline" { 8 } else { 0 };
        if !ok || (seen&bit)!=0 { valid=false; }
        seen|=bit;
        if bit==0 { json::skip(r); }
        else if bit==1 {
            let _=json::peek(r);
            studio_tune.start=r.pos;
            studio_tune.saved=json::read_int(r);
            studio_tune.end=r.pos;
        } else {
            let value=json::read_string(r,scratch);
            if trim_slice(value).len==0 || !kgpui::valid_utf8(value) { valid=false; }
            if bit==2 { studio_tune.mode.append(value); }
            else if bit==4 { studio_tune.title.append(value); }
            else { studio_tune.goal.append(value); }
        }
    }
    if !valid || seen!=15 || !json::finish(r) || studio_tune.saved<10 || studio_tune.saved>600 { return false; }
    play_mode(studio_tune.mode)>=0
}

// O_NOFOLLOW_ANY also checks intermediate path components. Nonblocking
// open and a bounded read protect the window thread if the file changes.
fn studio_tune_read(path:const u8[:],out:u8[>..]&,limit:i64=TUNE_LIMIT) -> bool {
    if stat_kind(path,false)!=1 { return false; }
    let size=stat_size(path,false);
    if size<=0 || size>limit { return false; }
    var name=str(path,"\0");
    let fd=kar_c_open(name[0],0x21000004);
    if fd<0 { return false; }
    defer kar_c_close(fd);
    out.resize(size+1,0);
    var n=0;
    while n<=size {
        let count=pty_read(fd,ffi::slice_ptr(out)+(n as u64),(size+1-n) as u64);
        if count<0 { return false; }
        if count==0 { break; }
        n+=count;
    }
    out.resize(n,0);
    n==size
}

fn studio_tune_open(app:AppState&,slot:i64,tree:i64) -> bool {
    if slot<0 || slot>=4 || tree<=0 || studio_tune.slot>=0 || app.studio_edit.slot>=0 { return false; }
    let wi=find_worktree_idx(app,tree);
    if wi<0 { return false; }
    let w=app.worktrees[wi];
    let dir=app.txt(w.path);
    studio_tune_close();
    if !kstudio_absolute(dir) || !market_directory_ok(dir) || !game_is_project(dir) ||
       !studio_tune_read(str(dir,"/game.json"),studio_tune.source) || !studio_tune_parse(studio_tune.source) {
        studio_tune_close();
        return false;
    }
    studio_tune.slot=slot;
    studio_tune.tree=tree;
    studio_tune.project=w.project_id;
    let target=studio_target(app,STUDIO_PLAY+slot);
    if target.project==w.project_id && target.key==tree { studio_tune.sid=target.sid; }
    studio_tune.dir.append(dir);
    studio_tune.branch.append(app.txt(w.branch));
    studio_tune.draft=studio_tune.saved;
    app.studio_menu= -1;
    studio_reveal(app,slot);
    true
}

// System headers use char * for pathnames, whereas K byte references are
// unsigned char *. Use the same dynamic binding as market_move.
extern ptr fn tune_mkstemp(fp:u64,dir:i32,name:u64,suffix:i32,flags:i32) -> i32;
extern fn tune_fchmod(fd:i32,mode:u16) -> i32 = "fchmod";
extern fn tune_fsync(fd:i32) -> i32 = "fsync";
extern ptr fn tune_renameat(fp:u64,dir:i32,from:u64,to_dir:i32,to:u64) -> i32;
extern ptr fn tune_unlinkat(fp:u64,dir:i32,name:u64,flags:i32) -> i32;

// Use a sibling created exclusively, flush it before publishing, and
// resolve both names against the locked worktree directory on rename.
fn studio_tune_replace(next:const u8[:]) -> bool {
    let lib=ffi::dlopen("/usr/lib/libSystem.B.dylib");
    if lib==0 { return false; }
    defer ffi::dlclose(lib);
    let create=ffi::dlsym(lib,"mkostempsat_np");
    let publish=ffi::dlsym(lib,"renameat");
    let discard=ffi::dlsym(lib,"unlinkat");
    if create==0 || publish==0 || discard==0 { return false; }
    let dir=studio_tune.dir[..];
    var folder=str(dir,"\0");
    let lock=kar_c_open(folder[0],0x21100004); // O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK
    if lock<0 { return false; }
    defer kar_c_close(lock);
    if kar_c_flock(lock,6)!=0 || !game_is_project(dir) { return false; }
    let path=str(dir,"/game.json");
    let mode=stat_mode(path,false);
    if mode<0 || (mode&146)==0 || next.len>TUNE_LIMIT { return false; }
    var current:u8[>..]=[];
    if !studio_tune_read(path,current) || current!=studio_tune.source { return false; }
    var tmp=str(".kgame-timer-XXXXXX\0");
    let fd=tune_mkstemp(create,lock,ffi::slice_ptr(tmp),0,0x01000000); // O_CLOEXEC
    if fd<0 { return false; }
    defer kar_c_close(fd);
    let staged=str(dir,"/",tmp[..tmp.len-1]);
    var dest=str("game.json\0");
    let saved=pty_write(fd,ffi::slice_ptr(next),next.len as u64)==next.len &&
        tune_fchmod(fd,(mode&511) as u16)==0 && tune_fsync(fd)==0 &&
        studio_tune_read(staged,current) && current==next &&
        stat_mode(path,false)==mode && studio_tune_read(path,current) && current==studio_tune.source &&
        tune_renameat(publish,lock,ffi::slice_ptr(tmp),lock,ffi::slice_ptr(dest))==0;
    if !saved { let _=tune_unlinkat(discard,lock,ffi::slice_ptr(tmp),0); }
    saved
}

fn studio_tune_commit(app:AppState&,value:i64,undo:bool,now:i64) -> bool {
    let zh=app.zh_locale;
    let dir=studio_tune.dir[..];
    if value<10 || value>600 || value==studio_tune.saved { return false; }
    for i in app.documents.len {
        let doc=app.documents[i];
        if !doc.loaded || app.txt(doc.path)!="game.json" || !same_directory(app.txt(doc.dir),dir) { continue; }
        if doc.dirty || doc.state!=DiskState.Current || (app.editor_doc==i && (ed_code.composing || app.editor_file_dirty)) {
            show_toast(app,tr(zh,"请先处理编辑器中的 game.json 更改","Resolve the game.json edits in the editor first."),true,now);
            return true;
        }
    }
    let seconds=str(value);
    let next=str(studio_tune.source[..studio_tune.start],seconds,studio_tune.source[studio_tune.end..]);
    if !studio_tune_replace(next) {
        show_toast(app,tr(zh,"未能保存。请检查权限或重新打开已更改的 game.json。","Could not save. Check permissions or reopen the changed game.json."),true,now);
        return true;
    }
    studio_tune.previous=if undo { 0 } else { studio_tune.saved };
    studio_tune.source.clear();
    studio_tune.source.append(next);
    studio_tune.end=studio_tune.start+seconds.len;
    studio_tune.saved=value;
    studio_tune.draft=value;
    for i in app.play_reports.len {
        if app.play_reports[i].tree==studio_tune.tree { audit_expire(app,i); }
    }
    for i in app.documents.len {
        let doc=app.documents[i];
        if doc.loaded && app.txt(doc.path)=="game.json" && same_directory(app.txt(doc.dir),dir) {
            apply_disk_text(app,i,next);
        }
    }
    app.watch_reset=true;
    if app.active_worktree_id==studio_tune.tree { schedule_git_refresh(app,now); }
    if !undo { let _=studio_play(app,studio_tune.tree,now,studio_tune.sid,true); }
    true
}

fn studio_tune_action(app:AppState&,act:i64,now:i64) -> bool {
    if studio_tune.slot<0 || !app.crew_studio || app.top_view!=TopView.Crew || app.palette_open || app.create_modal_open { return false; }
    if act==STUDIO_TUNE_CLOSE { studio_tune_close(); return true; }
    let wi=find_worktree_idx(app,studio_tune.tree);
    if wi<0 || app.worktrees[wi].project_id!=studio_tune.project ||
       app.txt(app.worktrees[wi].path)!=studio_tune.dir || app.txt(app.worktrees[wi].branch)!=studio_tune.branch { return false; }
    let value=studio_tune.draft;
    if act==STUDIO_TUNE_SAVE { return studio_tune_commit(app,value,false,now); }
    if act==STUDIO_TUNE_UNDO {
        if value==studio_tune.saved { return studio_tune_commit(app,studio_tune.previous,true,now); }
        studio_tune.draft=studio_tune.saved;
        return true;
    }
    if act>=STUDIO_TUNE_PRESET && act<STUDIO_TUNE_PRESET+TUNE_PRESETS.len {
        studio_tune.draft=TUNE_PRESETS[act-STUDIO_TUNE_PRESET];
        return true;
    }
    if act>=STUDIO_TUNE_STEP && act<STUDIO_TUNE_STEP+4 {
        let tenth=(value+5)/10;
        let steps=[-tenth,-1,1,tenth];
        studio_tune.draft=clamp(value+steps[act-STUDIO_TUNE_STEP],10,600);
        return true;
    }
    false
}

fn studio_tune_label(text:const u8[:]) -> u8[>..] {
    let body=trim_slice(text);
    let n=utf8_limit(body,192);
    var label=str(body[..n]);
    for i in label.len { if label[i]<32 { label[i]=' '; } }
    if n<body.len { label.append("…"); }
    label
}

// KUI NumberField and SegmentedControl use a bounded stepper and a
// single selected preset. Keep both on the same integer draft.
fn studio_tune_timer(ui:kgpui::Elements&,parent:i64,th:Theme,zh:bool,width:f32) {
    let value=studio_tune.draft;
    let unit=tr(zh," 秒"," s");
    let label=tr(zh,"每局时长","Round time");
    let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().h(20).min_w(0).gap(6).items_center()) { v,row =>
        let _=el_label_grow(v,row,label,13,th.ink_primary,540);
        let help=if value==studio_tune.saved { str("10–600",unit) }
            else { str(tr(zh,"已保存 ","Saved "),studio_tune.saved,unit) };
        let _=el_nowrap(v,row,help,12,th.ink_muted);
    };
    let _=ui.container(parent,kgpui::div(uid()).w_full().h(38).min_w(0).items_center().flex_row().gap(3)
        .p(3).rounded(10).bg(th.bg_canvas).border_1().border_color(th.border_subtle).accessible(kgpui::Role.Group),
        str(label," · ",value,unit)) { v,row =>
        let labels=["−10%","−","+","+10%"];
        let names=[tr(zh,"减少 10%","Reduce by 10%"),tr(zh,"减少 1 秒","Subtract one second"),
            tr(zh,"增加 1 秒","Add one second"),tr(zh,"增加 10%","Increase by 10%")];
        for i in 4 {
            if i==2 {
                let _=v.child(row,kgpui::div(uid()).flex_1().min_w(0).text_center().font_weight(590).text_size(17)
                    .text_color(if value==studio_tune.saved { th.ink_primary } else { th.codex_accent }).whitespace_nowrap(),str(value,unit));
            }
            let coarse=i==0 || i==3;
            if width<245 && coarse { continue; }
            let act=STUDIO_TUNE_STEP+i;
            let enabled=if i<2 { value>10 } else { value<600 };
            let cell=kgpui::div(act).w(if coarse { 46 } else { 30 }).h(30).flex_shrink_0().flex_row().items_center()
                .justify_center().rounded(7).bg(th.bg_surface).hover(th.bg_active_hover).pressed(th.pill_pressed).focus_visible(th.focus_ring);
            let _=v.container(row,el_maybe_click(cell,if enabled { act } else { 0 }),names[i]) { w,button =>
                let _=el_nowrap(w,button,labels[i],if coarse { 12 } else { 17 },if coarse { th.ink_secondary } else { th.ink_primary },510);
            };
        }
    };
    let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().min_w(0).gap(2).p(3).h(32).rounded(9)
        .items_center().bg(th.bg_canvas).accessible(kgpui::Role.Group),tr(zh,"常用时长","Time presets")) { v,row =>
        for i in TUNE_PRESETS.len {
            let seconds=TUNE_PRESETS[i];
            let active=seconds==value;
            let act=STUDIO_TUNE_PRESET+i;
            let _=v.container(row,kgpui::div(act).flex_row().flex_1().min_w(0).h(26).rounded(7).items_center().justify_center()
                .bg(if active { th.codex_accent_soft } else { rgba(0,0,0,0) }).hover(th.bg_active_hover)
                .pressed(th.pill_pressed).aria_selected(active).focus_visible(th.focus_ring).on_click(act),
                str(seconds,tr(zh," 秒"," seconds"))) { w,button =>
                let _=el_nowrap(w,button,str(seconds,if width<245 { "" } else { unit }),12,
                    if active { th.codex_accent } else { th.ink_secondary },if active { 580 } else { 460 });
            };
        }
    };
}

fn studio_tune_build(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let dirty=studio_tune.saved!=studio_tune.draft;
    let title=studio_tune_label(studio_tune.title);
    let branch=if studio_tune.branch.len>0 { studio_tune.branch[..] } else { path_basename(studio_tune.dir) };
    // Cancel a captured press if its panel disappears or changes identity.
    for act in STUDIO_TUNE_CLOSE..STUDIO_TUNE_PRESET+TUNE_PRESETS.len {
        if act<STUDIO_TUNE_STEP+4 || act>=STUDIO_TUNE_PRESET {
            app.studio_targets.push(StudioTarget {act,studio_tune.project,studio_tune.sid,studio_tune.tree});
        }
    }
    let _=ui.container(parent,kgpui::div(uid()).w_full().max_w(540).min_w(0).flex_col().gap(8).p(11)
        .bg(th.bg_surface).border_1().border_color(th.border).rounded(12).flex_shrink_0().overflow_hidden()
        .accessible(kgpui::Role.Group),tr(zh,"游戏参数","Game settings")) { u,box =>
        let _=u.container(box,kgpui::div(uid()).flex_row().h(26).w_full().min_w(0).items_center().gap(7)) { v,row =>
            let _=el_icon(v,row,ICON_SLIDERS,16,th.ink_secondary);
            let _=el_label_grow(v,row,title,15,th.ink_primary,570);
            let _=el_badge(v,row,studio_tune.mode,th.bg_active,th.ink_secondary);
            let _=el_icon_btn(v,row,ICON_CLOSE,th,STUDIO_TUNE_CLOSE,false,26,14,
                tr(zh,"关闭参数面板并放弃未保存的更改","Close settings and discard unsaved changes"),STUDIO_TUNE_CLOSE);
        };
        let _=u.container(box,kgpui::div(uid()).flex_row().h(17).w_full().min_w(0).items_center().gap(5)) { v,row =>
            let _=el_icon(v,row,if studio_tune.branch.len>0 { ICON_BRANCH } else { ICON_FOLDER },13,th.ink_muted);
            let _=el_label_grow(v,row,branch,12,th.ink_secondary);
            let _=el_nowrap(v,row,"game.json",12,th.ink_muted);
        };
        let _=el_text(u,box,studio_tune_label(studio_tune.goal),13,th.ink_secondary,400,false);
        let _=u.child(box,kgpui::div(uid()).h(1).w_full().bg(th.border_subtle));
        studio_tune_timer(u,box,th,zh,width);
        let _=u.container(box,kgpui::div(uid()).flex_row().h(30).w_full().min_w(0).items_center().gap(6)) { v,row =>
            let undo=if dirty || studio_tune.previous==0 { tr(zh,"重置","Reset") } else { tr(zh,"撤销保存","Undo save") };
            let available=dirty || studio_tune.previous>0;
            let _=el_pill_btn(v,row,undo,0,th,if available { STUDIO_TUNE_UNDO } else { 0 },false,false,28,undo,STUDIO_TUNE_UNDO);
            let _=v.child(row,kgpui::div(uid()).flex_1().min_w(0));
            let save=tr(zh,"保存并试玩","Save & play");
            let _=el_pill_btn(v,row,save,if width>=260 { ICON_PLAY } else { 0 },th,if dirty { STUDIO_TUNE_SAVE } else { 0 },
                true,false,28,save,STUDIO_TUNE_SAVE);
        };
    };
}
