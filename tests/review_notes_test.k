// Pure K, no window or external provider. For the one confirmed handoff the
// test executable itself is the only installed "agent" in this AppState.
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
fn setup(app:kgame::AppState&,dir:const u8[:]="") {
    app.active_worktree_id=20;
    app.active_project_id=10;
    app.worktrees.push(kgame::WorktreeInfo {id:20,project_id:10,path:app.put_txt(dir),..});
    app.sessions.push(kgame::SessionInfo {id:51,worktree_id:20,provider:kgame::ProviderKind.CodexCli,
        model:app.put_txt("fixture"),title:app.put_txt("Offline Review"),..});
    app.sessions.push(kgame::SessionInfo {id:52,worktree_id:21,title:app.put_txt("Other worktree"),..});
    app.sidebar_open=false;
    app.apps_panel_open=false;
    app.viewport_w=940;
    app.viewport_h=900;
    app.review.tree=false;
    app.reduced_motion=true;
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Diff,"Changes",kgame::ProviderKind.CodexCli,51,0);
}
fn patch() -> const u8[:] {
    "@@ -10,5 +20,5 @@\n before\n-private-a\n-private-b\n+replacement\n+other\n after\n more\n@@ -40 +50 @@\n-later\n+last\n"
}
fn fake_files(app:kgame::AppState&) {
    setup(app);
    app.review.all=true;
    app.diff_files.push(kgame::DiffFile {20,app.put_txt("src/中文 file.k"),'M',2,2,true,true,'M'});
    app.diff_files.push(kgame::DiffFile {20,app.put_txt("other.k"),'M',2,2,false,true,' '});
    kgame::add_review_part(app,".",0,true,patch());
    kgame::add_review_part(app,".",0,false,patch());
    kgame::add_review_part(app,".",1,false,patch());
}
var tick:i64=600;
fn act(app:kgame::AppState&,id:i64) -> bool {
    tick++;
    kgame::handle_action(app,id,tick)
}
fn item(app:kgame::AppState&,i:i64,op:i64) -> i64 { kgame::review_thread_action(0,app.diff_notes[i],op) }
fn save(app:kgame::AppState&,s:const u8[:]) {
    kgame::editor_set(kgame::ED_NOTE,s);
    check(act(app,kgame::review_draft_action(app,true)) && app.diff_annotating_line<0,"could not save review draft");
}
fn create(app:kgame::AppState&,a:i64,b:i64,old:bool,text:const u8[:]) {
    check(kgame::select_review_row(app,0,a,old) && kgame::select_review_row(app,0,b,old,true),"range selection");
    check(kgame::start_review_note(app,app.diff_lines[b]),"C did not use the selected range");
    save(app,text);
}

var elements=kgpui::Elements {..};
var tree=kgpui::Tree {..};
var state=kgpui::State {..};
fn mount(app:kgame::AppState&,w:f32) {
    app.viewport_w=w;
    let viewport=kgpui::Rect {0,0,w,app.viewport_h};
    kgame::reset_frame_uids();
    kgame::paint_clear();
    check(elements.render_elements(tree,state,viewport) { u =>
        let root=u.child(-1,kgpui::div(1).size_full().flex_col().accessible(kgpui::Role.Window));
        kgame::build_review(u,root,app,if app.dark_mode { kgame::dark_theme() } else { kgame::light_theme() },w,0);
        let _=u.measure_fonts(kgame::live_book.ui_faces,14,2);
    },"invalid KGPUI tree or duplicate review IDs");
}
fn point(id:i64) -> kgpui::Point {
    let r=kgame::element_rect(tree,id);
    check(r.w>0 && r.h>0,str("missing click target ",id));
    let p=kgpui::Point {r.x+r.w/2,r.y+r.h/2};
    let hit=kgpui::hit_target(tree,p);
    check(hit==id && elements.element_action(tree,hit)==id,str("occluded action ",id," hit ",hit));
    p
}
fn drag(app:kgame::AppState&,from:i64,to:i64,shift:bool=false) {
    let a=point(from);
    let b=point(to);
    let mods:i32=if shift { gfx::MOD_SHIFT } else { 0 };
    let down=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,mods:mods,down:true,button:gfx::MOUSE_LEFT,x:a.x,y:a.y,..};
    let up=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,mods:mods,button:gfx::MOUSE_LEFT,x:b.x,y:b.y,..};
    let _=kgame::review_range_events(app,tree,[down],1);
    if from!=to {
        let motion=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:b.x,y:b.y,..};
        check(kgame::review_range_events(app,tree,[motion],2),"motion did not extend");
    }
    let _=kgame::review_range_events(app,tree,[up],3);
    if from==to { check(act(app,to),"routed click"); }
}
fn test_selection() {
    var app=kgame::AppState {..};
    fake_files(app);
    app.diff_side_by_side=true;
    mount(app,940);
    let old=kgame::review_row_action(app,0,1,1);
    let fresh=kgame::review_row_action(app,0,1,0);
    check(point(old).x<point(fresh).x,"context cells share a side");
    drag(app,kgame::review_row_action(app,0,6,1),old);
    let sel=app.review.selection.anchor;
    check(sel.removed && sel.staged && sel.line_num==10 && sel.end_line==13 &&
        kgame::review_selected(app,0,3) && !kgame::review_selected(app,0,4),"reverse replacement selected the wrong side");
    check(!kgame::select_review_row(app,0,5,false,true) && !kgame::select_review_row(app,0,9,true,true) &&
        !kgame::select_review_row(app,0,app.parts[1].start+1,true,true) &&
        !kgame::select_review_row(app,0,app.parts[2].start+1,true,true) &&
        !kgame::select_review_row(app,0,0,true,true) && app.review.selection.anchor.line_num==10,"range crossed patch, file, side or hunk");
    mount(app,940);
    let plus=kgame::review_row_action(app,0,3,1,true);
    drag(app,plus,plus);
    check(app.diff_annotating_line==13 && app.review.draft.line_num==10 && app.active_editor_id==kgame::ED_NOTE,"gutter lost full selection");
    mount(app,940);
    check(kgame::element_rect(tree,9200+kgame::ED_NOTE).x<470,"old-side draft on new side");
    let cancelled=kgame::review_draft_action(app,true);
    kgame::editor_set(kgame::ED_NOTE,"not saved");
    check(act(app,kgame::review_draft_action(app,false)) && kgame::ed_note.text.len==0 && app.diff_notes.len==0,"cancel leaked draft");
    drag(app,fresh,fresh);
    let last=kgame::review_row_action(app,0,6,0);
    drag(app,last,last,true);
    check(app.review.selection.anchor.line_num==20 && app.review.selection.anchor.end_line==23,"Shift-click");
    let key=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Up") as i32,mods:gfx::MOD_SHIFT,down:true,..};
    check(kgame::review_range_events(app,tree,[key],4) && app.review.selection.anchor.end_line==22,"Shift-up did not shrink range");
    check(act(app,kgame::review_range_action(app,0,kgame::RANGE_ADD)),"selection bar");
    kgame::editor_set(kgame::ED_NOTE,"new side");
    check(!act(app,cancelled) && app.diff_notes.len==0,"stale draft button saved another draft");
    mount(app,940);
    check(kgame::element_rect(tree,9200+kgame::ED_NOTE).x>470,"right-side draft on wrong side");
    let _=point(kgame::review_draft_action(app,true));
    save(app,"new side");
    check(app.diff_notes[0].line_num==20 && app.diff_notes[0].end_line==22 && !app.diff_notes[0].removed,"saved anchor");
    app.diff_side_by_side=false;
    app.dark_mode=false;
    mount(app,316);
    let _=point(item(app,0,kgame::NOTE_REPLY));
    let _=point(item(app,0,kgame::NOTE_DELETE));
    let _=point(item(app,0,kgame::NOTE_SEND));
    drag(app,old,kgame::review_row_action(app,0,6,2));
    check(app.review.selection.anchor.removed && app.review.selection.anchor.end_line==13,"unified old numbers lost old context");
    kgame::reset_review_rows(app);
    kgame::add_review_part(app,".",0,true,patch());
    check(!act(app,fresh) && !act(app,plus) && app.diff_annotating_line<0,"old row token survived a reload");
    kgame::out_line("PASS split/unified pointer hits, reverse drag, Shift-click/arrows, 316pt controls, side and hunk boundaries");
}

fn test_threads() {
    var app=kgame::AppState {..};
    fake_files(app);
    create(app,2,3,true,"**bold** and `code`\n\n- item\n\n[link](https://example.invalid)");
    mount(app,940);
    check(app.diff_notes.len==1,"markdown note missing");
    // Inert Markdown must layout without binding chat link/code actions.
    check(kgame::chat_bindings[0].count==0,"review markdown bound chat actions");
    let id=app.diff_notes[0].id;
    check(act(app,item(app,0,kgame::NOTE_EDIT)) && kgame::str_contains_ci(kgame::ed_note.text,"**bold**"),"edit lost markdown source");
    save(app,"first note");
    let reply=item(app,0,kgame::NOTE_REPLY);
    check(act(app,reply),"begin reply");
    save(app,"first reply");
    check(!act(app,reply) && app.diff_notes.len==2 && app.diff_notes[1].parent_id==id,"stale reply action or missing parent");
    check(act(app,item(app,1,kgame::NOTE_EDIT)) && kgame::ed_note.text=="first reply","edit reply");
    kgame::editor_set(kgame::ED_NOTE,"cancelled");
    check(act(app,kgame::ACT_CLOSE_MODALS) && app.txt(app.diff_notes[1].body)=="first reply","Esc mutated a reply");
    check(act(app,item(app,1,kgame::NOTE_EDIT)),"edit again");
    save(app,"follow-up\n代码");
    check(act(app,item(app,0,kgame::NOTE_EDIT)),"edit root");
    kgame::editor_set(kgame::ED_NOTE,"different");
    app.active_worktree_id=21;
    check(!kgame::save_review_note(app,8) && app.txt(app.diff_notes[0].body)=="first note","foreign save");
    app.active_worktree_id=20;
    let _=act(app,kgame::review_action(0,kgame::REVIEW_FILE,1));
    check(app.active_diff_file==0 && kgame::ed_note.text=="different","nonempty draft was moved");
    save(app,"updated");
    check(app.diff_notes.len==2 && app.diff_notes[0].id==id && app.diff_notes[0].end_line==12,"edit replaced root");
    let close=item(app,0,kgame::NOTE_RESOLVE);
    check(act(app,close) && app.diff_notes[0].resolved && !act(app,close) && !act(app,item(app,1,kgame::NOTE_EDIT)),"resolved thread accepted changes");
    check(act(app,kgame::ACT_DIFF_SEND_ALL_NOTES) && !app.palette_open && app.review_batch.len==0,"resolved reply escaped root");
    check(act(app,item(app,0,kgame::NOTE_RESOLVE)) && !app.diff_notes[0].resolved,"reopen");
    let second=app.parts[1].start;
    create(app,second+4,second+5,false,"working note");
    let third=app.parts[2].start;
    create(app,third+4,third+4,false,"other file");
    app.diff_notes.push(kgame::DiffNote {owner:21,path:app.diff_notes[0].path,parent_id:id,id:800,
        file_idx:0,body:app.put_txt("DO NOT INCLUDE"),..});
    check(act(app,kgame::ACT_DIFF_SEND_ALL_NOTES) && app.review_batch.len==3 && app.streams.len==0 && app.messages.len==0,"thread count or automatic handoff");
    check(app.pick_rows.len==0,"offered an unconfigured review agent");
    var prompt:u8[>..]=[];
    check(kgame::review_prompt(app,prompt) && kgame::str_contains_ci(prompt,"src/中文 file.k (staged, original lines 11-12)") &&
        kgame::str_contains_ci(prompt,"working tree, new lines 21-22") && kgame::str_contains_ci(prompt,"updated\n  Reply: follow-up\n代码") &&
        kgame::str_contains_ci(prompt,"other file") && !kgame::str_contains_ci(prompt,"private-a") &&
        !kgame::str_contains_ci(prompt,"DO NOT INCLUDE"),"incorrect batch or patch data leaked");
    app.diff_notes[1].body=app.put_txt("changed after picker");
    prompt.clear();
    check(!kgame::review_prompt(app,prompt) && prompt.len==0,"stale reply produced a partial batch");
    check(act(app,kgame::ACT_CLOSE_MODALS) && !act(app,kgame::ACT_PICK_ROW) && app.streams.len==0,"cancel sent a prompt");
    app.review.all=false;
    app.active_diff_file=0;
    check(act(app,kgame::ACT_DIFF_SEND_ALL_NOTES) && app.review_batch.len==2,"single-file scoping");
    app.active_diff_file=1;
    check(!kgame::review_prompt(app,prompt) && prompt.len==0,"file scope changed under picker");
    let _=act(app,kgame::ACT_CLOSE_MODALS);
    app.review.all=true;
    let delete=item(app,0,kgame::NOTE_DELETE);
    check(act(app,delete) && app.diff_notes.len==3 && !act(app,delete) && app.diff_notes[2].owner==21,"unsafe index-based deletion");
    check(app.txt(app.diff_notes[0].body)=="working note" && app.messages.len==0 && app.streams.len==0,"deleted wrong target");
    kgame::out_line("PASS reply/edit/cancel, versioned deletion, resolve/reopen, private and stale batch rejection");
}

fn test_draft_navigation() {
    var app=kgame::AppState {..};
    fake_files(app);
    app.projects.push(kgame::ProjectInfo {id:10,is_git:true,..});
    app.worktrees.push(kgame::WorktreeInfo {id:21,project_id:10,..});
    app.wt_back.push(21);
    check(kgame::start_review_note(app,app.diff_lines[2]),"start draft before navigation");
    kgame::editor_set(kgame::ED_NOTE,"未完成的批注");
    let token=app.review.draft_token;
    let row=app.diff_annotating_line;
    let total=app.diff_lines.len;
    let _=act(app,kgame::ACT_SELECT_WT_BASE+20);
    let _=act(app,kgame::ACT_SELECT_WT_BASE+21);
    let _=act(app,kgame::ACT_SELECT_SESS_BASE+52);
    check(!kgame::step_worktree_history(app,false,450) && app.wt_back.len==1 &&
        app.wt_forward.len==0,"pending note consumed worktree history");
    kgame::git_refresh_changes(app,"");
    check(app.active_worktree_id==20 && app.diff_annotating_line==row &&
        app.review.draft_token==token && app.diff_lines.len==total && app.refresh_git_at>0 &&
        kgame::ed_note.text=="未完成的批注","navigation or refresh erased a pending review note");
    check(act(app,kgame::review_draft_action(app,true)) && app.diff_notes.len==1 &&
        app.diff_notes[0].owner==20 && app.txt(app.diff_notes[0].body)=="未完成的批注" &&
        !kgame::review_draft_pending(app),"note did not save to its original worktree");
    kgame::out_line("PASS review draft keeps its patch, worktree, history and editor through navigation and refresh");
}

fn test_relocation() {
    var app=kgame::AppState {..};
    fake_files(app);
    create(app,2,3,true,"move with lines");
    let old=item(app,0,kgame::NOTE_RESOLVE);
    kgame::reset_review_rows(app);
    kgame::add_review_part(app,".",0,true,"@@ -14,3 +16,1 @@\n before\n-private-a\n-private-b\n");
    check(!app.diff_notes[0].stale && app.diff_notes[0].line_num==15 && app.diff_notes[0].end_line==16 &&
        kgame::review_anchor_row(app,app.diff_notes[0])==3 && !act(app,old),"unique relocation");
    kgame::reset_review_rows(app);
    kgame::add_review_part(app,".",0,true,"@@ -20,4 +20,0 @@\n-private-a\n-private-b\n-private-a\n-private-b\n");
    check(app.diff_notes[0].stale && !kgame::review_candidate(app,app.diff_notes[0]) &&
        !act(app,item(app,0,kgame::NOTE_EDIT)) && !act(app,item(app,0,kgame::NOTE_RESOLVE)),"ambiguous anchor was silently moved");
    check(kgame::select_review_row(app,0,3,true) && kgame::select_review_row(app,0,4,true,true) &&
        act(app,item(app,0,kgame::NOTE_REPIN)) && !app.diff_notes[0].stale && app.diff_notes[0].line_num==22,"explicit reattachment");
    kgame::reset_review_rows(app);
    kgame::add_review_part(app,".",0,true,"@@ -20,2 +20,0 @@\n-private-a\n-private-b\n");
    check(app.diff_notes[0].stale,"originally ambiguous selection followed the surviving copy");
    kgame::reset_review_rows(app);
    kgame::add_review_part(app,".",0,true,"@@ -22,2 +20,0 @@\n-private-a\n-another value\n");
    check(app.diff_notes[0].stale,"different text at same line");
    kgame::reset_review_rows(app);
    var long_patch=str("@@ -0,0 +1,180 @@\n");
    for j in 0..180 { long_patch.append(str("+line ",j,"\n")); }
    kgame::add_review_part(app,".",0,false,long_patch);
    check(kgame::select_review_row(app,0,35,false) && kgame::review_step_row(app,0,1,true) && app.parts[0].page==1 &&
        app.review.selection.anchor.end_line==36,"range stopped at a virtual page");
    check(kgame::start_review_note(app,app.diff_lines[36]),"page-spanning note");
    save(app,"multi-page");
    app.diff_files[0].working=false;
    check(!kgame::review_candidate(app,app.diff_notes[1]),"unstaged note followed staged file");
    kgame::out_line("PASS unique reanchoring, duplicate and missing text, deliberate repinning, paging and staging changes");
}

fn offline_cli() {
    let a=args();
    check(a.len==7 && a[1]=="exec" && a[2]=="--model" && a[3]=="fixture" && a[4]=="--json" && a[5]=="--","offline arguments");
    check(kgame::str_contains_ci(a[6],"index request") && kgame::str_contains_ci(a[6],"Reply: detailed reply") &&
        !kgame::str_contains_ci(a[6],"not-for-agent"),"unexpected offline review");
    write_stdout("{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"offline only\"}}\n");
}
fn test_git() {
    var home:u8[>..]=[];
    check(env("HOME",home) && home.len>1,"test home");
    let root=str(home,"/review-fixture-",getpid(),"-",time_ns());
    let repo=str(root,"/repo");
    let store=str(root,"/kar");
    check(make_dir(root) && make_dir(repo) && make_dir(store),"fixture directories");
    var out:u8[>..]=[]; var err:u8[>..]=[];
    defer { let _=kgame::run_cmd_sync(["/bin/rm","-rf","--",root],"",out,err); }
    check(kgame::run_cmd_sync(["/usr/bin/git","init","-b","main"],repo,out,err)==0,"init fixture");
    let file=str(repo,"/a file.k");
    let extra=str(repo,"/临时.txt");
    check(write_file(file,"index-1\nindex-2\nnot-for-agent\n") &&
        kgame::run_cmd_sync(["/usr/bin/git","add","--","a file.k"],repo,out,err)==0,"fixture index");
    check(write_file(file,"new-1\nnew-2\nnot-for-agent\n") && write_file(extra,"一\n二\n"),"fixture files");
    var app=kgame::AppState {..};
    setup(app,repo);
    app.kar_store_dir=app.put_txt(store);
    var exe:u8[>..]=[];
    let a=args();
    check(realpath(a[0],exe) && exe.len>1,"offline binary");
    app.runtimes.push(kgame::DetectedRuntime {backend_id:7,available:true,bin_path:app.put_txt(exe),cli_status:kgame::CliStatus.SignedIn,..});
    app.provider_cfg.models[7]=app.put_txt("fixture");
    kgame::git_refresh_changes(app,repo);
    check(app.parts.len==2 && app.parts[0].staged && !app.parts[1].staged && app.diff_files.len==2,"real mixed patch");
    create(app,1,2,false,"index request");
    check(act(app,item(app,0,kgame::NOTE_REPLY)),"offline reply");
    save(app,"detailed reply");
    let p=app.parts[1];
    create(app,p.start+1,p.start+2,true,"working request");
    app.review.all=true;
    kgame::add_review_part(app,repo,1,false,"");
    let t=app.parts[2];
    create(app,t.start+1,t.start+2,false,"untracked");
    check(act(app,kgame::ACT_DIFF_SEND_ALL_NOTES) && app.review_batch.len==3 && app.streams.len==0 && app.messages.len==0,"picker auto-sent");
    kgame::picker_refresh(app);
    check(app.pick_rows.len==2,"expected configured session and new agent");
    for r in app.pick_rows { check(r.action==kgame::ACT_SELECT_SESS_BASE+51 || r.action==kgame::ACT_PANE_AGENT+7,"unavailable or other worktree recipient"); }
    var prompt:u8[>..]=[];
    check(kgame::review_prompt(app,prompt) && kgame::str_contains_ci(prompt,"临时.txt (working tree, new lines 1-2)") &&
        !kgame::str_contains_ci(prompt,repo),"source or path leaked");
    check(write_file(extra,"shifted\n一\n二\n"),"change untracked file behind picker");
    prompt.clear();
    check(!kgame::review_prompt(app,prompt) && prompt.len==0,"untracked stale data delivered");
    let _=act(app,kgame::ACT_CLOSE_MODALS);
    check(act(app,item(app,2,kgame::NOTE_EDIT)) && write_file(file,"changed again\n"),"change working file behind editor");
    kgame::editor_set(kgame::ED_NOTE,"unsafe");
    check(!kgame::save_review_note(app,701) && app.txt(app.diff_notes[2].body)=="working request" && kgame::ed_note.text=="unsafe","stale draft committed");
    let _=act(app,kgame::ACT_DIFF_CANCEL_NOTE);
    check(act(app,item(app,0,kgame::NOTE_SEND)) && app.review_batch.len==1 && app.streams.len==0,"send-single preview");
    kgame::editor_set(kgame::ED_SEARCH,"Offline Review");
    kgame::picker_refresh(app);
    check(app.pick_rows.len==1 && app.pick_rows[0].action==kgame::ACT_SELECT_SESS_BASE+51,"wrong receiver");
    check(kgame::handle_action(app,kgame::ACT_PICK_ROW,tick) && app.palette_open && app.streams.len==0,"same input opened and confirmed picker");
    let repeated=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,repeat:true,..};
    let _=kgame::review_range_events(app,tree,[repeated],tick+1);
    check(act(app,kgame::ACT_PICK_ROW) && app.palette_open && app.streams.len==0,"held Return auto-sent");
    check(act(app,kgame::ACT_PICK_ROW) && app.streams.len==1 && app.review_batch.len==0,"explicit offline delivery");
    let deadline=clock_ns()+5000000000;
    while app.streams.len>0 && clock_ns()<deadline { let _=kgame::poll_ai_stream(app,750); sleep_ms(3); }
    check(app.streams.len==0 && app.messages.len==2 && app.messages[0].kar_turn==1 && app.txt(app.messages[1].body)=="offline only" &&
        app.diff_notes[0].sent && !app.diff_notes[2].sent && !app.diff_notes[3].sent,"offline Kar handoff status");
    let msg=app.txt(app.messages[0].body);
    check(kgame::str_contains_ci(msg,"a file.k (staged, new lines 1-2)") && kgame::str_contains_ci(msg,"Reply: detailed reply") &&
        !kgame::str_contains_ci(msg,"working request") && !kgame::str_contains_ci(msg,"untracked") && !kgame::str_contains_ci(msg,repo),"batch mixed scopes");
    let chat=str(store,"/",app.txt(app.sessions[0].kar_chat_id));
    check(kgame::kar_last_turn(chat)==1 && !act(app,kgame::ACT_PICK_ROW),"duplicate Kar turn");
    kgame::out_line("PASS isolated Git, stale on-disk changes, one explicit Kar turn to a local K-only fixture, no remote model");
}
fn test_persist() {
    var home:u8[>..]=[];
    check(env("HOME",home) && home.len>1,"persist home");
    // Empty worktree path keeps review_source_current in the in-memory lane;
    // the on-disk key still isolates under $HOME/.kwrok/review-notes/.
    var app=kgame::AppState {..};
    fake_files(app);
    create(app,2,3,true,"persist **me**");
    let path=kgame::review_notes_path(app);
    check(path.len>0 && stat_kind(path,false)==1,"notes file missing after save");
    var restored=kgame::AppState {..};
    setup(restored);
    restored.diff_files.push(kgame::DiffFile {20,restored.put_txt("src/中文 file.k"),'M',2,2,true,true,'M'});
    restored.next_id=50;
    kgame::restore_review_notes(restored);
    check(restored.diff_notes.len==1 && restored.diff_notes[0].line_num==app.diff_notes[0].line_num &&
        restored.diff_notes[0].end_line==app.diff_notes[0].end_line &&
        kgame::str_eq(restored.txt(restored.diff_notes[0].body),"persist **me**") &&
        restored.diff_notes[0].removed && restored.next_id>restored.diff_notes[0].id,"restore lost note or id");
    restored.diff_notes.clear();
    check(kgame::persist_review_notes(restored),"clear persisted notes");
    var raw:u8[>..]=[];
    check(read_file(path,raw) && kgame::str_contains_ci(raw,"\"notes\":[]"),"empty notes not written");
    kgame::out_line("PASS review note persistence across AppState and empty overwrite");
}
fn main() {
    if args().len>1 { offline_cli(); return; }
    kgame::init_editors();
    kgame::load_system_fonts(kgame::live_book);
    kgame::live_font_scale=2;
    test_selection();
    test_threads();
    test_draft_navigation();
    test_relocation();
    test_git();
    test_persist();
}
