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
import kwrok from "..";

fn check(ok:bool,msg:const u8[:]) { if !ok { abort(msg); } }
fn setup(app:kwrok::AppState&,dir:const u8[:]="") {
    app.active_worktree_id=20;
    app.active_project_id=10;
    app.worktrees.push(kwrok::WorktreeInfo {id:20,project_id:10,path:app.put_txt(dir),..});
    app.sessions.push(kwrok::SessionInfo {id:51,worktree_id:20,provider:kwrok::ProviderKind.CodexCli,
        model:app.put_txt("fixture"),title:app.put_txt("Offline Review"),..});
    app.sessions.push(kwrok::SessionInfo {id:52,worktree_id:21,title:app.put_txt("Other worktree"),..});
    app.sidebar_open=false;
    app.apps_panel_open=false;
    app.viewport_w=940;
    app.viewport_h=900;
    app.review.tree=false;
    app.reduced_motion=true;
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Diff,"Changes",kwrok::ProviderKind.CodexCli,51,0);
}
fn patch() -> const u8[:] {
    "@@ -10,5 +20,5 @@\n before\n-private-a\n-private-b\n+replacement\n+other\n after\n more\n@@ -40 +50 @@\n-later\n+last\n"
}
fn fake_files(app:kwrok::AppState&) {
    setup(app);
    app.review.all=true;
    app.diff_files.push(kwrok::DiffFile {20,app.put_txt("src/中文 file.k"),'M',2,2,true,true,'M'});
    app.diff_files.push(kwrok::DiffFile {20,app.put_txt("other.k"),'M',2,2,false,true,' '});
    kwrok::add_review_part(app,".",0,true,patch());
    kwrok::add_review_part(app,".",0,false,patch());
    kwrok::add_review_part(app,".",1,false,patch());
}
var tick:i64=600;
fn act(app:kwrok::AppState&,id:i64) -> bool {
    tick++;
    kwrok::handle_action(app,id,tick)
}
fn item(app:kwrok::AppState&,i:i64,op:i64) -> i64 { kwrok::review_thread_action(0,app.diff_notes[i],op) }
fn save(app:kwrok::AppState&,s:const u8[:]) {
    kwrok::editor_set(kwrok::ED_NOTE,s);
    check(act(app,kwrok::review_draft_action(app,true)) && app.diff_annotating_line<0,"could not save review draft");
}
fn create(app:kwrok::AppState&,a:i64,b:i64,old:bool,text:const u8[:]) {
    check(kwrok::select_review_row(app,0,a,old) && kwrok::select_review_row(app,0,b,old,true),"range selection");
    check(kwrok::start_review_note(app,app.diff_lines[b]),"C did not use the selected range");
    save(app,text);
}

var elements=kgpui::Elements {..};
var tree=kgpui::Tree {..};
var state=kgpui::State {..};
fn mount(app:kwrok::AppState&,w:f32) {
    app.viewport_w=w;
    let viewport=kgpui::Rect {0,0,w,app.viewport_h};
    kwrok::reset_frame_uids();
    kwrok::paint_clear();
    check(elements.render_elements(tree,state,viewport) { u =>
        let root=u.child(-1,kgpui::div(1).size_full().flex_col().accessible(kgpui::Role.Window));
        kwrok::build_review(u,root,app,if app.dark_mode { kwrok::dark_theme() } else { kwrok::light_theme() },w,0);
        let _=u.measure_fonts(kwrok::live_book.ui_faces,14,2);
    },"invalid KGPUI tree or duplicate review IDs");
}
fn point(id:i64) -> kgpui::Point {
    let r=kwrok::element_rect(tree,id);
    check(r.w>0 && r.h>0,str("missing click target ",id));
    let p=kgpui::Point {r.x+r.w/2,r.y+r.h/2};
    let hit=kgpui::hit_target(tree,p);
    check(hit==id && elements.element_action(tree,hit)==id,str("occluded action ",id," hit ",hit));
    p
}
fn drag(app:kwrok::AppState&,from:i64,to:i64,shift:bool=false) {
    let a=point(from);
    let b=point(to);
    let mods:i32=if shift { gfx::MOD_SHIFT } else { 0 };
    let down=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,mods:mods,down:true,button:gfx::MOUSE_LEFT,x:a.x,y:a.y,..};
    let up=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,mods:mods,button:gfx::MOUSE_LEFT,x:b.x,y:b.y,..};
    let _=kwrok::review_range_events(app,tree,[down],1);
    if from!=to {
        let motion=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:b.x,y:b.y,..};
        check(kwrok::review_range_events(app,tree,[motion],2),"motion did not extend");
    }
    let _=kwrok::review_range_events(app,tree,[up],3);
    if from==to { check(act(app,to),"routed click"); }
}
fn test_selection() {
    var app=kwrok::AppState {..};
    fake_files(app);
    app.diff_side_by_side=true;
    mount(app,940);
    let old=kwrok::review_row_action(app,0,1,1);
    let fresh=kwrok::review_row_action(app,0,1,0);
    check(point(old).x<point(fresh).x,"context cells share a side");
    drag(app,kwrok::review_row_action(app,0,6,1),old);
    let sel=app.review.selection.anchor;
    check(sel.removed && sel.staged && sel.line_num==10 && sel.end_line==13 &&
        kwrok::review_selected(app,0,3) && !kwrok::review_selected(app,0,4),"reverse replacement selected the wrong side");
    check(!kwrok::select_review_row(app,0,5,false,true) && !kwrok::select_review_row(app,0,9,true,true) &&
        !kwrok::select_review_row(app,0,app.parts[1].start+1,true,true) &&
        !kwrok::select_review_row(app,0,app.parts[2].start+1,true,true) &&
        !kwrok::select_review_row(app,0,0,true,true) && app.review.selection.anchor.line_num==10,"range crossed patch, file, side or hunk");
    mount(app,940);
    let plus=kwrok::review_row_action(app,0,3,1,true);
    drag(app,plus,plus);
    check(app.diff_annotating_line==13 && app.review.draft.line_num==10 && app.active_editor_id==kwrok::ED_NOTE,"gutter lost full selection");
    mount(app,940);
    check(kwrok::element_rect(tree,9200+kwrok::ED_NOTE).x<470,"old-side draft on new side");
    let cancelled=kwrok::review_draft_action(app,true);
    kwrok::editor_set(kwrok::ED_NOTE,"not saved");
    check(act(app,kwrok::review_draft_action(app,false)) && kwrok::ed_note.text.len==0 && app.diff_notes.len==0,"cancel leaked draft");
    drag(app,fresh,fresh);
    let last=kwrok::review_row_action(app,0,6,0);
    drag(app,last,last,true);
    check(app.review.selection.anchor.line_num==20 && app.review.selection.anchor.end_line==23,"Shift-click");
    let key=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Up") as i32,mods:gfx::MOD_SHIFT,down:true,..};
    check(kwrok::review_range_events(app,tree,[key],4) && app.review.selection.anchor.end_line==22,"Shift-up did not shrink range");
    check(act(app,kwrok::review_range_action(app,0,kwrok::RANGE_ADD)),"selection bar");
    kwrok::editor_set(kwrok::ED_NOTE,"new side");
    check(!act(app,cancelled) && app.diff_notes.len==0,"stale draft button saved another draft");
    mount(app,940);
    check(kwrok::element_rect(tree,9200+kwrok::ED_NOTE).x>470,"right-side draft on wrong side");
    let _=point(kwrok::review_draft_action(app,true));
    save(app,"new side");
    check(app.diff_notes[0].line_num==20 && app.diff_notes[0].end_line==22 && !app.diff_notes[0].removed,"saved anchor");
    app.diff_side_by_side=false;
    app.dark_mode=false;
    mount(app,316);
    let _=point(item(app,0,kwrok::NOTE_REPLY));
    let _=point(item(app,0,kwrok::NOTE_DELETE));
    let _=point(item(app,0,kwrok::NOTE_SEND));
    drag(app,old,kwrok::review_row_action(app,0,6,2));
    check(app.review.selection.anchor.removed && app.review.selection.anchor.end_line==13,"unified old numbers lost old context");
    kwrok::reset_review_rows(app);
    kwrok::add_review_part(app,".",0,true,patch());
    check(!act(app,fresh) && !act(app,plus) && app.diff_annotating_line<0,"old row token survived a reload");
    kwrok::out_line("PASS split/unified pointer hits, reverse drag, Shift-click/arrows, 316pt controls, side and hunk boundaries");
}

fn test_threads() {
    var app=kwrok::AppState {..};
    fake_files(app);
    create(app,2,3,true,"**bold** and `code`\n\n- item\n\n[link](https://example.invalid)");
    mount(app,940);
    check(app.diff_notes.len==1,"markdown note missing");
    // Inert Markdown must layout without binding chat link/code actions.
    check(kwrok::chat_bindings[0].count==0,"review markdown bound chat actions");
    let id=app.diff_notes[0].id;
    check(act(app,item(app,0,kwrok::NOTE_EDIT)) && kwrok::str_contains_ci(kwrok::ed_note.text,"**bold**"),"edit lost markdown source");
    save(app,"first note");
    let reply=item(app,0,kwrok::NOTE_REPLY);
    check(act(app,reply),"begin reply");
    save(app,"first reply");
    check(!act(app,reply) && app.diff_notes.len==2 && app.diff_notes[1].parent_id==id,"stale reply action or missing parent");
    check(act(app,item(app,1,kwrok::NOTE_EDIT)) && kwrok::ed_note.text=="first reply","edit reply");
    kwrok::editor_set(kwrok::ED_NOTE,"cancelled");
    check(act(app,kwrok::ACT_CLOSE_MODALS) && app.txt(app.diff_notes[1].body)=="first reply","Esc mutated a reply");
    check(act(app,item(app,1,kwrok::NOTE_EDIT)),"edit again");
    save(app,"follow-up\n代码");
    check(act(app,item(app,0,kwrok::NOTE_EDIT)),"edit root");
    kwrok::editor_set(kwrok::ED_NOTE,"different");
    app.active_worktree_id=21;
    check(!kwrok::save_review_note(app,8) && app.txt(app.diff_notes[0].body)=="first note","foreign save");
    app.active_worktree_id=20;
    let _=act(app,kwrok::review_action(0,kwrok::REVIEW_FILE,1));
    check(app.active_diff_file==0 && kwrok::ed_note.text=="different","nonempty draft was moved");
    save(app,"updated");
    check(app.diff_notes.len==2 && app.diff_notes[0].id==id && app.diff_notes[0].end_line==12,"edit replaced root");
    let close=item(app,0,kwrok::NOTE_RESOLVE);
    check(act(app,close) && app.diff_notes[0].resolved && !act(app,close) && !act(app,item(app,1,kwrok::NOTE_EDIT)),"resolved thread accepted changes");
    check(act(app,kwrok::ACT_DIFF_SEND_ALL_NOTES) && !app.palette_open && app.review_batch.len==0,"resolved reply escaped root");
    check(act(app,item(app,0,kwrok::NOTE_RESOLVE)) && !app.diff_notes[0].resolved,"reopen");
    let second=app.parts[1].start;
    create(app,second+4,second+5,false,"working note");
    let third=app.parts[2].start;
    create(app,third+4,third+4,false,"other file");
    app.diff_notes.push(kwrok::DiffNote {owner:21,path:app.diff_notes[0].path,parent_id:id,id:800,
        file_idx:0,body:app.put_txt("DO NOT INCLUDE"),..});
    check(act(app,kwrok::ACT_DIFF_SEND_ALL_NOTES) && app.review_batch.len==3 && app.streams.len==0 && app.messages.len==0,"thread count or automatic handoff");
    check(app.pick_rows.len==0,"offered an unconfigured review agent");
    var prompt:u8[>..]=[];
    check(kwrok::review_prompt(app,prompt) && kwrok::str_contains_ci(prompt,"src/中文 file.k (staged, original lines 11-12)") &&
        kwrok::str_contains_ci(prompt,"working tree, new lines 21-22") && kwrok::str_contains_ci(prompt,"updated\n  Reply: follow-up\n代码") &&
        kwrok::str_contains_ci(prompt,"other file") && !kwrok::str_contains_ci(prompt,"private-a") &&
        !kwrok::str_contains_ci(prompt,"DO NOT INCLUDE"),"incorrect batch or patch data leaked");
    app.diff_notes[1].body=app.put_txt("changed after picker");
    prompt.clear();
    check(!kwrok::review_prompt(app,prompt) && prompt.len==0,"stale reply produced a partial batch");
    check(act(app,kwrok::ACT_CLOSE_MODALS) && !act(app,kwrok::ACT_PICK_ROW) && app.streams.len==0,"cancel sent a prompt");
    app.review.all=false;
    app.active_diff_file=0;
    check(act(app,kwrok::ACT_DIFF_SEND_ALL_NOTES) && app.review_batch.len==2,"single-file scoping");
    app.active_diff_file=1;
    check(!kwrok::review_prompt(app,prompt) && prompt.len==0,"file scope changed under picker");
    let _=act(app,kwrok::ACT_CLOSE_MODALS);
    app.review.all=true;
    let delete=item(app,0,kwrok::NOTE_DELETE);
    check(act(app,delete) && app.diff_notes.len==3 && !act(app,delete) && app.diff_notes[2].owner==21,"unsafe index-based deletion");
    check(app.txt(app.diff_notes[0].body)=="working note" && app.messages.len==0 && app.streams.len==0,"deleted wrong target");
    kwrok::out_line("PASS reply/edit/cancel, versioned deletion, resolve/reopen, private and stale batch rejection");
}

fn test_draft_navigation() {
    var app=kwrok::AppState {..};
    fake_files(app);
    app.projects.push(kwrok::ProjectInfo {id:10,is_git:true,..});
    app.worktrees.push(kwrok::WorktreeInfo {id:21,project_id:10,..});
    app.wt_back.push(21);
    check(kwrok::start_review_note(app,app.diff_lines[2]),"start draft before navigation");
    kwrok::editor_set(kwrok::ED_NOTE,"未完成的批注");
    let token=app.review.draft_token;
    let row=app.diff_annotating_line;
    let total=app.diff_lines.len;
    let _=act(app,kwrok::ACT_SELECT_WT_BASE+20);
    let _=act(app,kwrok::ACT_SELECT_WT_BASE+21);
    let _=act(app,kwrok::ACT_SELECT_SESS_BASE+52);
    check(!kwrok::step_worktree_history(app,false,450) && app.wt_back.len==1 &&
        app.wt_forward.len==0,"pending note consumed worktree history");
    kwrok::git_refresh_changes(app,"");
    check(app.active_worktree_id==20 && app.diff_annotating_line==row &&
        app.review.draft_token==token && app.diff_lines.len==total && app.refresh_git_at>0 &&
        kwrok::ed_note.text=="未完成的批注","navigation or refresh erased a pending review note");
    check(act(app,kwrok::review_draft_action(app,true)) && app.diff_notes.len==1 &&
        app.diff_notes[0].owner==20 && app.txt(app.diff_notes[0].body)=="未完成的批注" &&
        !kwrok::review_draft_pending(app),"note did not save to its original worktree");
    kwrok::out_line("PASS review draft keeps its patch, worktree, history and editor through navigation and refresh");
}

fn test_relocation() {
    var app=kwrok::AppState {..};
    fake_files(app);
    create(app,2,3,true,"move with lines");
    let old=item(app,0,kwrok::NOTE_RESOLVE);
    kwrok::reset_review_rows(app);
    kwrok::add_review_part(app,".",0,true,"@@ -14,3 +16,1 @@\n before\n-private-a\n-private-b\n");
    check(!app.diff_notes[0].stale && app.diff_notes[0].line_num==15 && app.diff_notes[0].end_line==16 &&
        kwrok::review_anchor_row(app,app.diff_notes[0])==3 && !act(app,old),"unique relocation");
    kwrok::reset_review_rows(app);
    kwrok::add_review_part(app,".",0,true,"@@ -20,4 +20,0 @@\n-private-a\n-private-b\n-private-a\n-private-b\n");
    check(app.diff_notes[0].stale && !kwrok::review_candidate(app,app.diff_notes[0]) &&
        !act(app,item(app,0,kwrok::NOTE_EDIT)) && !act(app,item(app,0,kwrok::NOTE_RESOLVE)),"ambiguous anchor was silently moved");
    check(kwrok::select_review_row(app,0,3,true) && kwrok::select_review_row(app,0,4,true,true) &&
        act(app,item(app,0,kwrok::NOTE_REPIN)) && !app.diff_notes[0].stale && app.diff_notes[0].line_num==22,"explicit reattachment");
    kwrok::reset_review_rows(app);
    kwrok::add_review_part(app,".",0,true,"@@ -20,2 +20,0 @@\n-private-a\n-private-b\n");
    check(app.diff_notes[0].stale,"originally ambiguous selection followed the surviving copy");
    kwrok::reset_review_rows(app);
    kwrok::add_review_part(app,".",0,true,"@@ -22,2 +20,0 @@\n-private-a\n-another value\n");
    check(app.diff_notes[0].stale,"different text at same line");
    kwrok::reset_review_rows(app);
    var long_patch=str("@@ -0,0 +1,180 @@\n");
    for j in 0..180 { long_patch.append(str("+line ",j,"\n")); }
    kwrok::add_review_part(app,".",0,false,long_patch);
    check(kwrok::select_review_row(app,0,35,false) && kwrok::review_step_row(app,0,1,true) && app.parts[0].page==1 &&
        app.review.selection.anchor.end_line==36,"range stopped at a virtual page");
    check(kwrok::start_review_note(app,app.diff_lines[36]),"page-spanning note");
    save(app,"multi-page");
    app.diff_files[0].working=false;
    check(!kwrok::review_candidate(app,app.diff_notes[1]),"unstaged note followed staged file");
    kwrok::out_line("PASS unique reanchoring, duplicate and missing text, deliberate repinning, paging and staging changes");
}

fn offline_cli() {
    let a=args();
    check(a.len==7 && a[1]=="exec" && a[2]=="--model" && a[3]=="fixture" && a[4]=="--json" && a[5]=="--","offline arguments");
    check(kwrok::str_contains_ci(a[6],"index request") && kwrok::str_contains_ci(a[6],"Reply: detailed reply") &&
        !kwrok::str_contains_ci(a[6],"not-for-agent"),"unexpected offline review");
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
    defer { let _=kwrok::run_cmd_sync(["/bin/rm","-rf","--",root],"",out,err); }
    check(kwrok::run_cmd_sync(["/usr/bin/git","init","-b","main"],repo,out,err)==0,"init fixture");
    let file=str(repo,"/a file.k");
    let extra=str(repo,"/临时.txt");
    check(write_file(file,"index-1\nindex-2\nnot-for-agent\n") &&
        kwrok::run_cmd_sync(["/usr/bin/git","add","--","a file.k"],repo,out,err)==0,"fixture index");
    check(write_file(file,"new-1\nnew-2\nnot-for-agent\n") && write_file(extra,"一\n二\n"),"fixture files");
    var app=kwrok::AppState {..};
    setup(app,repo);
    app.kar_store_dir=app.put_txt(store);
    var exe:u8[>..]=[];
    let a=args();
    check(realpath(a[0],exe) && exe.len>1,"offline binary");
    app.runtimes.push(kwrok::DetectedRuntime {backend_id:7,available:true,bin_path:app.put_txt(exe),cli_status:kwrok::CliStatus.SignedIn,..});
    app.provider_cfg.models[7]=app.put_txt("fixture");
    kwrok::git_refresh_changes(app,repo);
    check(app.parts.len==2 && app.parts[0].staged && !app.parts[1].staged && app.diff_files.len==2,"real mixed patch");
    create(app,1,2,false,"index request");
    check(act(app,item(app,0,kwrok::NOTE_REPLY)),"offline reply");
    save(app,"detailed reply");
    let p=app.parts[1];
    create(app,p.start+1,p.start+2,true,"working request");
    app.review.all=true;
    kwrok::add_review_part(app,repo,1,false,"");
    let t=app.parts[2];
    create(app,t.start+1,t.start+2,false,"untracked");
    check(act(app,kwrok::ACT_DIFF_SEND_ALL_NOTES) && app.review_batch.len==3 && app.streams.len==0 && app.messages.len==0,"picker auto-sent");
    kwrok::picker_refresh(app);
    check(app.pick_rows.len==2,"expected configured session and new agent");
    for r in app.pick_rows { check(r.action==kwrok::ACT_SELECT_SESS_BASE+51 || r.action==kwrok::ACT_PANE_AGENT+7,"unavailable or other worktree recipient"); }
    var prompt:u8[>..]=[];
    check(kwrok::review_prompt(app,prompt) && kwrok::str_contains_ci(prompt,"临时.txt (working tree, new lines 1-2)") &&
        !kwrok::str_contains_ci(prompt,repo),"source or path leaked");
    check(write_file(extra,"shifted\n一\n二\n"),"change untracked file behind picker");
    prompt.clear();
    check(!kwrok::review_prompt(app,prompt) && prompt.len==0,"untracked stale data delivered");
    let _=act(app,kwrok::ACT_CLOSE_MODALS);
    check(act(app,item(app,2,kwrok::NOTE_EDIT)) && write_file(file,"changed again\n"),"change working file behind editor");
    kwrok::editor_set(kwrok::ED_NOTE,"unsafe");
    check(!kwrok::save_review_note(app,701) && app.txt(app.diff_notes[2].body)=="working request" && kwrok::ed_note.text=="unsafe","stale draft committed");
    let _=act(app,kwrok::ACT_DIFF_CANCEL_NOTE);
    check(act(app,item(app,0,kwrok::NOTE_SEND)) && app.review_batch.len==1 && app.streams.len==0,"send-single preview");
    kwrok::editor_set(kwrok::ED_SEARCH,"Offline Review");
    kwrok::picker_refresh(app);
    check(app.pick_rows.len==1 && app.pick_rows[0].action==kwrok::ACT_SELECT_SESS_BASE+51,"wrong receiver");
    check(kwrok::handle_action(app,kwrok::ACT_PICK_ROW,tick) && app.palette_open && app.streams.len==0,"same input opened and confirmed picker");
    let repeated=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,repeat:true,..};
    let _=kwrok::review_range_events(app,tree,[repeated],tick+1);
    check(act(app,kwrok::ACT_PICK_ROW) && app.palette_open && app.streams.len==0,"held Return auto-sent");
    check(act(app,kwrok::ACT_PICK_ROW) && app.streams.len==1 && app.review_batch.len==0,"explicit offline delivery");
    let deadline=clock_ns()+5000000000;
    while app.streams.len>0 && clock_ns()<deadline { let _=kwrok::poll_ai_stream(app,750); sleep_ms(3); }
    check(app.streams.len==0 && app.messages.len==2 && app.messages[0].kar_turn==1 && app.txt(app.messages[1].body)=="offline only" &&
        app.diff_notes[0].sent && !app.diff_notes[2].sent && !app.diff_notes[3].sent,"offline Kar handoff status");
    let msg=app.txt(app.messages[0].body);
    check(kwrok::str_contains_ci(msg,"a file.k (staged, new lines 1-2)") && kwrok::str_contains_ci(msg,"Reply: detailed reply") &&
        !kwrok::str_contains_ci(msg,"working request") && !kwrok::str_contains_ci(msg,"untracked") && !kwrok::str_contains_ci(msg,repo),"batch mixed scopes");
    let chat=str(store,"/",app.txt(app.sessions[0].kar_chat_id));
    check(kwrok::kar_last_turn(chat)==1 && !act(app,kwrok::ACT_PICK_ROW),"duplicate Kar turn");
    kwrok::out_line("PASS isolated Git, stale on-disk changes, one explicit Kar turn to a local K-only fixture, no remote model");
}
fn test_persist() {
    var home:u8[>..]=[];
    check(env("HOME",home) && home.len>1,"persist home");
    // Empty worktree path keeps review_source_current in the in-memory lane;
    // the on-disk key still isolates under $HOME/.kwrok/review-notes/.
    var app=kwrok::AppState {..};
    fake_files(app);
    create(app,2,3,true,"persist **me**");
    let path=kwrok::review_notes_path(app);
    check(path.len>0 && stat_kind(path,false)==1,"notes file missing after save");
    var restored=kwrok::AppState {..};
    setup(restored);
    restored.diff_files.push(kwrok::DiffFile {20,restored.put_txt("src/中文 file.k"),'M',2,2,true,true,'M'});
    restored.next_id=50;
    kwrok::restore_review_notes(restored);
    check(restored.diff_notes.len==1 && restored.diff_notes[0].line_num==app.diff_notes[0].line_num &&
        restored.diff_notes[0].end_line==app.diff_notes[0].end_line &&
        kwrok::str_eq(restored.txt(restored.diff_notes[0].body),"persist **me**") &&
        restored.diff_notes[0].removed && restored.next_id>restored.diff_notes[0].id,"restore lost note or id");
    restored.diff_notes.clear();
    check(kwrok::persist_review_notes(restored),"clear persisted notes");
    var raw:u8[>..]=[];
    check(read_file(path,raw) && kwrok::str_contains_ci(raw,"\"notes\":[]"),"empty notes not written");
    kwrok::out_line("PASS review note persistence across AppState and empty overwrite");
}
fn main() {
    if args().len>1 { offline_cli(); return; }
    kwrok::init_editors();
    kwrok::load_system_fonts(kwrok::live_book);
    kwrok::live_font_scale=2;
    test_selection();
    test_threads();
    test_draft_navigation();
    test_relocation();
    test_git();
    test_persist();
}
