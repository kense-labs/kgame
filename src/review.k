namespace kwrok;
import kgpui;
import os;
import std;
import math;
import src.review_ranges;
import src.review_threads;

// Bound the number of materialized file sections, independently of the
// repository size. The directory index stays available while patches load.
let REVIEW_BATCH:i64=8;
let REVIEW_LINES:i64=36;
let REVIEW_TREE_NODE:i64=71010000;
let REVIEW_DIVIDER:i64=71010100;
let REVIEW_MENU_NODE:i64=71010200;
let REVIEW_TARGET:i64=71010300;
let REVIEW_INDEX_ROW:i64=71010400;
let REVIEW_ALL:i64=850;
let REVIEW_TREE:i64=851;
let REVIEW_OPTIONS:i64=852;
let REVIEW_LINES_OPTION:i64=853;
let REVIEW_SPACES:i64=854;
let REVIEW_WRAP:i64=855;
let REVIEW_COLLAPSE:i64=856;
let REVIEW_BACK:i64=857;
let REVIEW_FORWARD:i64=858;
let REVIEW_PREV:i64=859;
let REVIEW_NEXT:i64=860;
let REVIEW_STALE:i64=861;
let REVIEW_RESOLVE:i64=12;
let REVIEW_INDEX_BACK:i64=862;
let REVIEW_INDEX_NEXT:i64=863;
let REVIEW_LAST:i64=863;
let REVIEW_ACTION:i64=200000000;
let REVIEW_STRIDE:i64=100000000;
let REVIEW_FILE:i64=1;
let REVIEW_OPEN:i64=2;
let REVIEW_PREVIEW:i64=3;
let REVIEW_FOLD:i64=4;
let REVIEW_UP:i64=5;
let REVIEW_DOWN:i64=6;
let REVIEW_LINE:i64=7;
let REVIEW_EDIT:i64=8;
let REVIEW_DETAIL:i64=9;
let REVIEW_OPTION:i64=10;
let REVIEW_CONTEXT:i64=11;
let REVIEW_SELECT:i64=13;
let REVIEW_MODE:i64=14;
// These commands fit the existing per-pane dispatch (0..19). Rendered row
// and thread actions carry snapshot tokens, not mutable array offsets.
let REVIEW_ROW:i64=15;
let REVIEW_PLUS:i64=16;
let REVIEW_THREAD:i64=17;
let REVIEW_RANGE:i64=18;
let REVIEW_DRAFT:i64=19;

let REVIEW_GROUP:i64=2000000000;

struct ReviewPart {
    image:bool=false,
    old:Picture=Picture { .. },
    fresh:Picture=Picture { .. },
    fraction:f32=0.5,
    file:i64,
    staged:bool,
    start:i64,
    end:i64,
    folded:bool=false,
    failed:bool=false,
    page:i64=0,
    source_hash:u64=0,
}
struct Review {
    picture_mode:i64=0,
    drag_part:i64= -1,
    drag_width:f32=0,
    hover_action:i64=0,
    open_line:bool=false,
    all:bool=false,
    tree:bool=true,
    tree_width:f32=205,
    tree_focus:bool=false,
    tree_page:i64=0,
    numbers:bool=true,
    spaces:bool=false,
    wrap:bool=false,
    collapse:bool=false,
    options:i64 = -1,
    anchor:kgpui::Rect=kgpui::Rect { .. },
    batch:i64=0,
    next:i64=0,
    staged:bool=true,
    owner:i64 = -1,
    pid:i64 = -1,
    started:i64=0,
    eof:bool=false,
    err:bool=false,
    cursor:i64 = -1,
    target_part:i64 = -1,
    jump:bool=false,
    index_jump:bool=false,
    reset_tree:bool=false,
    direction:i64=0,
    batch_owner:i64 = -1,
    batch_path:Span,
    batch_all:bool=false,
    batch_hash:u64=0,
    batch_opened:i64= -1,
    row_base:i64=0,
    show_stale:bool=false,
    selection:ReviewSelection=ReviewSelection {..},
    gesture:ReviewGesture=ReviewGesture {..},
    consumed:i64=0,
    draft:DiffNote=DiffNote {..},
    draft_group:i64= -1,
    draft_token:i64=0,
    draft_before:Span,
    draft_drag:TextDrag=TextDrag {..},
    reply_id:i64= -1,
    edit_id:i64 = -1,
    note_old:bool=false,
    note_staged:bool=false,
    expanded:i64 = -1,
}

fn review_scroll(group:i64) -> i64 { if group==0 { 9007 } else { 70000500+group } }
fn review_action(group:i64, command:i64, index:i64=0) -> i64 {
    REVIEW_ACTION+group*REVIEW_GROUP+command*REVIEW_STRIDE+index
}
fn stop_review(app:AppState&) {
    if app.review.pid>=0 {
        let _=proc_kill(app.review.pid,9);
        let _=proc_wait(app.review.pid);
        proc_close(app.review.pid);
    }
    app.review.pid= -1;
    app.review.owner= -1;
    app.review_patch.clear();
}

// A line draft belongs to the displayed patch. Never detach a live IME
// composition or let navigation silently retarget a reply or edit.
fn review_draft_pending(app:AppState&) -> bool {
    app.diff_annotating_line>=0 && (ed_note.composing || ed_note.text.len>0 || app.review.edit_id>=0)
}
fn protect_review_draft(app:AppState&,now:i64) -> bool {
    if !review_draft_pending(app) { return false; }
    show_toast(app,tr(app.zh_locale,"请先保存或取消当前批注","Save or cancel the current note first"),false,now);
    true
}

fn close_review_note(app:AppState&) {
    if app.diff_annotating_line>=0 {
        editor_set(ED_NOTE,"");
        clear_review_selection(app);
        app.review.jump=false;
    }
    app.diff_annotating_line= -1;
    app.review.draft=DiffNote {..};
    app.review.draft_group= -1;
    app.review.draft_token=0;
    app.review.draft_before=arena_empty();
    app.review.draft_drag=TextDrag {..};
    app.review.reply_id= -1;
    app.review.edit_id= -1;
    app.review.note_old=false;
    app.review.note_staged=false;
    if app.active_editor_id==ED_NOTE { app.active_editor_id=ED_NONE; }
    if app.text_drag.id==ED_NOTE { app.text_drag.id=ED_NONE; }
}

fn reset_review_rows(app:AppState&) {
    close_review_note(app);
    clear_review_selection(app);
    clear_review_batch(app);
    // Retire all three hit IDs of every row before its index is reused.
    app.review.row_base=(app.review.row_base+3*(app.diff_lines.len+1))%REVIEW_STRIDE;
    for p in app.parts { retire_picture(app,p.old); retire_picture(app,p.fresh); }
    if app.drag_target==DragTarget.Picture { app.drag_target=DragTarget.None; }
    app.parts.clear();
    app.diff_bytes.clear();
    app.diff_lines.clear();
    app.diff_page=0;
    app.review.show_stale=false;
    app.review.expanded= -1;
    app.review.target_part= -1;
    app.review.jump=false;
    app.review.index_jump=false;
    app.review.direction=0;
    app.reset_diff_scroll=true;
}

fn add_review_part(app:AppState&, dir:const u8[:], index:i64, staged:bool, patch:const u8[:], failed:bool=false) {
    let first=app.diff_lines.len;
    let f=app.diff_files[index];
    if picture_path(app.txt(f.path)) {
        var part=ReviewPart {image:true,file:index,staged:staged,start:first,end:first+1,..};
        if !(if staged { f.index_code=='A' } else { f.status_code=='?' }) { part.old=new_picture(app); }
        if (if staged { f.index_code } else { f.status_code })!='D' { part.fresh=new_picture(app); }
        app.diff_lines.push(DiffLine {file_idx:index,old_line:0,new_line:0,kind:DiffLineKind.Image,staged:staged,text:Span {0,0}});
        app.parts.push(part);
        return;
    }
    if !failed { let _=apply_git_patch(app,dir,index,patch); }
    for j in first..app.diff_lines.len { app.diff_lines[j].staged=staged; }
    let source=if f.status_code=='?' { review_untracked_source(app,first) } else { hash(patch) };
    let part=ReviewPart {file:index,staged:staged,start:first,end:app.diff_lines.len,failed:failed,source_hash:source, ..};
    app.parts.push(part);
    refresh_review_anchors(app,part);
}

fn begin_review(app:AppState&, index:i64, direction:i64=0) {
    stop_review(app);
    reset_review_rows(app);
    let target=clamp(index,0,max(0,app.diff_files.len-1));
    app.active_diff_file=target;
    app.review.all=true;
    app.review.batch=target/REVIEW_BATCH;
    app.review.next=app.review.batch*REVIEW_BATCH;
    app.review.staged=true;
    app.review.direction=direction;
    app.review.tree_page=target/CHANGE_PAGE_SIZE;
    app.changes_page=app.review.tree_page;
    app.review.index_jump=true;
    app.review.jump=true;
    if app.diff_files.len>0 { app.review.owner=app.active_worktree_id; }
    restore_review_notes(app);
}

fn review_end(app:AppState&) -> i64 { min(app.diff_files.len,(app.review.batch+1)*REVIEW_BATCH) }

fn advance_review(app:AppState&) {
    if !app.review.staged { app.review.next++; }
    app.review.staged=!app.review.staged;
    app.review_patch.clear();
}

// Read one Git stream at a time. A staged + edited path gets both patches,
// each with its own old/new line coordinates. Never run a configured textconv.
fn poll_review(app:AppState&) -> bool {
    if app.review.owner<0 { return false; }
    if app.review.owner!=app.active_worktree_id || !app.review.all { stop_review(app); return true; }
    let dir=str(active_worktree_dir(app));
    var changed=false;
    let deadline=clock_ns()+3000000;
    while app.review.next<review_end(app) {
        let i=app.review.next;
        let f=app.diff_files[i];
        let stage=app.review.staged;
        if !(if stage { f.staged } else { f.working }) { advance_review(app); continue; }
        if clock_ns()>deadline { return changed; }
        if f.status_code=='?' || picture_path(app.txt(f.path)) {
            add_review_part(app,dir,i,stage,"");
            advance_review(app);
            changed=true;
            continue;
        }
        if app.review.pid<0 {
            var args:u8[>..]=[];
            for arg in ["/usr/bin/git","--no-optional-locks","--literal-pathspecs","diff","--no-color","--no-ext-diff","--no-textconv","--no-renames","-U3"] { argv_push(args,arg); }
            if stage { argv_push(args,"--cached"); }
            argv_push(args,"--");
            argv_push(args,app.txt(f.path));
            argv_finish(args);
            app.review.pid=proc_spawn_ex(args,dir,"",true,"",true,true);
            app.review.started=clock_ns();
            app.review.eof=false;
            app.review.err=false;
            if app.review.pid>=0 { return changed; }
        }
        let pid=app.review.pid;
        var failed=pid<0 || clock_ns()-app.review.started>12000000000 || app.review_patch.len>16777216;
        if !failed {
            let flags=proc_poll(pid,0);
            if flags==0 { return changed; }
            if flags<0 { failed=true; }
            else {
                if !app.review.eof && (flags & 1)!=0 {
                    var chunk:u8[>..]=[];
                    if proc_read_out(pid,chunk,65536)<=0 { app.review.eof=true; }
                    else { app.review_patch.append(chunk); }
                }
                if !app.review.err && (flags & 2)!=0 {
                    var chunk:u8[>..]=[];
                    if proc_read_err(pid,chunk,8192)<=0 { app.review.err=true; }
                }
                if !app.review.eof || !app.review.err { continue; }
            }
        }
        if pid>=0 {
            if failed { let _=proc_kill(pid,9); }
            let code=proc_wait(pid);
            proc_close(pid);
            app.review.pid= -1;
            failed=failed || code!=0;
        }
        add_review_part(app,dir,i,stage,app.review_patch,failed);
        advance_review(app);
        changed=true;
    }
    stop_review(app);
    if app.review.direction!=0 {
        let step=app.review.direction;
        app.review.direction=0;
        let _=jump_change(app,step,false);
    }
    true
}

fn changed_line(dl:DiffLine) -> bool { dl.kind==DiffLineKind.Added || dl.kind==DiffLineKind.Removed || dl.kind==DiffLineKind.Image }
fn jump_change(app:AppState&, step:i64, cross:bool=true) -> bool {
    if app.diff_annotating_line>=0 { return false; }
    if app.review.owner>=0 {
        app.review.direction=step;
        return true;
    }
    let total=app.diff_lines.len;
    var origin=if app.review.cursor>=0 { app.review.cursor } else if step>0 { -1 } else { total };
    if app.review.all && app.review.cursor<0 && cross && app.active_diff_file!=app.review.batch*REVIEW_BATCH {
        for part in app.parts {
            if part.file!=app.active_diff_file { continue; }
            origin=if step>0 { part.start-1 } else { part.end };
            if step>0 { break; }
        }
    }
    let more=app.review.all && app.diff_files.len>REVIEW_BATCH && cross;
    for n in 1..total+1 {
        let raw=origin+n*step;
        if more && (raw<0 || raw>=total) { break; }
        let i=(raw+total)%total;
        let dl=app.diff_lines[i];
        if !changed_line(dl) || (i>0 && changed_line(app.diff_lines[i-1]) && app.diff_lines[i-1].file_idx==dl.file_idx &&
            app.diff_lines[i-1].staged==dl.staged) { continue; }
        clear_review_selection(app);
        app.review.cursor=i;
        app.review.jump=true;
        app.active_diff_file=dl.file_idx;
        app.review.index_jump=true;
        app.review.tree_page=dl.file_idx/CHANGE_PAGE_SIZE;
        app.changes_page=app.review.tree_page;
        if app.review.all {
            for j in app.parts.len {
                let part=app.parts[j];
                if i<part.start || i>=part.end { continue; }
                app.parts[j].page=(i-part.start)/REVIEW_LINES;
                app.parts[j].folded=false;
            }
        } else { app.diff_page=i/DIFF_PAGE_SIZE; }
        return true;
    }
    if more {
        let count=(app.diff_files.len+REVIEW_BATCH-1)/REVIEW_BATCH;
        begin_review(app,((app.review.batch+step+count)%count)*REVIEW_BATCH,step);
        return true;
    }
    false
}

fn start_review_resize(app:AppState&,tree:kgpui::Tree&,x:f32,y:f32,clicks:i64) -> bool {
    if !app.review.all || !app.review.tree || app.create_modal_open || app.floating_terminal_open { return false; }
    for g in 0..PANE_LIMIT {
        if !hit_element_bounds(tree,REVIEW_DIVIDER+g,x,y,2,0) { continue; }
        app.focused_group=g;
        app.active_editor_id=ED_NONE;
        app.pty_focused=false;
        app.review.tree_focus=true;
        if clicks>=2 { app.review.tree_width=205; let _=save_default_state(app); return true; }
        app.drag_target=DragTarget.ReviewTree;
        app.drag_start_val=element_rect(tree,REVIEW_DIVIDER+g).x-element_rect(tree,REVIEW_TREE_NODE+g).x;
        app.drag_start_x=x;
        return true;
    }
    false
}

// A clipped rectangle has no position for an off-screen target. Use
// layout coordinates here and clipped bounds only for pointer hits.
fn review_bounds(tree:kgpui::Tree&,id:i64) -> kgpui::Rect {
    let item=tree.ids.get(id);
    guard item else { return kgpui::Rect { .. }; }
    tree.nodes[item].bounds
}

fn reveal_review(app:AppState&,tree:kgpui::Tree&) {
    let group=app.focused_group;
    if app.review.index_jump {
        let h=kgpui::scroll_handle(REVIEW_TREE_NODE+group);
        let row=review_bounds(tree,REVIEW_INDEX_ROW+group);
        if h.scroll_node(tree)>=0 && row.w>0 {
            let rect=h.bounds(tree);
            if row.y<rect.y || row.y+row.h>rect.y+rect.h {
                let _=h.set_offset(tree,kgpui::Point {0,h.offset(tree).y-row.y+rect.y+30});
            }
            app.review.index_jump=false;
        }
    }
    if !app.review.jump { return; }
    let scroll=kgpui::scroll_handle(review_scroll(group));
    if scroll.scroll_node(tree)<0 { return; }
    let viewport=scroll.bounds(tree);
    // A reply can be many screens below the source line. Keep the actual
    // editor and its controls in view, preserving position when they fit.
    if app.review.draft_group==group && app.diff_annotating_line>0 {
        let editor=review_bounds(tree,9200+ED_NOTE);
        if editor.w<=0 { return; }
        let top=viewport.y+min(42.0,max(0.0,viewport.h-editor.h-50.0));
        let bottom=max(top,viewport.y+viewport.h-editor.h-50.0);
        let dy=clamp(editor.y,top,bottom)-editor.y;
        if dy!=0 { let _=scroll.set_offset(tree,kgpui::Point {0,scroll.offset(tree).y+dy}); }
        app.review.jump=false;
        return;
    }
    let row=review_bounds(tree,REVIEW_TARGET+group);
    if row.w<=0 { return; }
    let target=if review_selection_current(app,group) {
        clamp(row.y,viewport.y+6,max(viewport.y+6,viewport.y+viewport.h-row.h-6))
    } else { viewport.y+(if app.review.cursor>=0 { 48 } else { 5 }) };
    let _=scroll.set_offset(tree,kgpui::Point {0,scroll.offset(tree).y-row.y+target});
    app.review.jump=false;
}

fn focus_review_file(app:AppState&, i:i64) {
    clear_review_selection(app);
    app.review.target_part= -1;
    app.review.tree_page=i/CHANGE_PAGE_SIZE;
    app.review.index_jump=true;
    app.changes_page=i/CHANGE_PAGE_SIZE;
    app.active_diff_file=i;
    if i/REVIEW_BATCH!=app.review.batch { begin_review(app,i); return; }
    app.review.jump=true;
    for j in app.parts.len {
        if app.parts[j].file==i { app.parts[j].folded=false; }
    }
}

fn handle_review(app:AppState&, act:i64, now:i64) -> bool {
    let zh=app.zh_locale;
    var op=act;
    if act>=REVIEW_ACTION {
        let group=(act-REVIEW_ACTION)/REVIEW_GROUP;
        if !review_group_current(app,group) || app.palette_open || app.create_modal_open || app.floating_terminal_open { return false; }
        let cmd=((act-REVIEW_ACTION)%REVIEW_GROUP)/REVIEW_STRIDE;
        let i=(act-REVIEW_ACTION)%REVIEW_STRIDE;
        if app.review.consumed==act { app.review.consumed=0; return true; }
        if cmd==REVIEW_DRAFT {
            if act!=review_draft_action(app,i%2==1) || app.diff_annotating_line<0 { return false; }
            if i%2==0 { close_review_note(app); return true; }
            app.focused_group=group;
            return save_review_note(app,now);
        }
        // A single IME editor backs all panes. No action can re-target it or
        // mutate its parent while the user is typing, even for an empty draft.
        if app.diff_annotating_line>=0 && (group!=app.review.draft_group ||
            (cmd!=REVIEW_MODE && cmd!=REVIEW_OPTION && cmd!=REVIEW_CONTEXT)) {
            show_toast(app,tr(zh,"请先保存或取消当前批注","Save or cancel the current note first"),false,now);
            return true;
        }
        if cmd==REVIEW_ROW || cmd==REVIEW_PLUS {
            let g,row,old=review_row_hit(app,act,false);
            if g!=group || row<0 { return false; }
            return review_activate_row(app,g,row,old,cmd==REVIEW_PLUS,now);
        }
        if cmd==REVIEW_THREAD { return handle_review_thread(app,group,i,now); }
        if cmd==REVIEW_RANGE { return handle_review_range(app,group,act); }
        app.focused_group=group;
        app.pty_focused=false;
        if cmd==REVIEW_OPTION { op=i; }
        else if cmd==REVIEW_MODE {
            app.review.picture_mode=clamp(i,0,2);
            return true;
        }
        else if cmd==REVIEW_SELECT || cmd==REVIEW_LINE {
            if i>=app.diff_lines.len { return false; }
            if cmd==REVIEW_LINE { return start_review_note(app,app.diff_lines[i]); }
            return review_activate_row(app,group,i,app.diff_lines[i].new_line==0,false,now);
        }
        else if cmd==REVIEW_RESOLVE || cmd==REVIEW_EDIT {
            return manage_review_note(app,group,i,if cmd==REVIEW_RESOLVE { NOTE_RESOLVE } else { NOTE_EDIT },now);
        } else if cmd==REVIEW_CONTEXT {
            if i>=app.diff_lines.len { return false; }
            app.review.expanded=if app.review.expanded==i { -1 } else { i };
            return true;
        } else if cmd==REVIEW_UP || cmd==REVIEW_DOWN || cmd==REVIEW_FOLD {
            if i>=app.parts.len { return false; }
            let part=app.parts[i];
            clear_review_selection(app);
            if cmd==REVIEW_FOLD { app.parts[i].folded=!part.folded; }
            else {
                app.parts[i].page=clamp(part.page+(if cmd==REVIEW_DOWN { 1 } else { -1 }),0,max(0,part.end-part.start-1)/REVIEW_LINES);
            }
            app.active_diff_file=part.file;
            app.review.target_part=i;
            app.review.jump=cmd!=REVIEW_FOLD;
            return true;
        } else {
            if i>=app.diff_files.len || app.diff_files[i].worktree_id!=app.active_worktree_id { return false; }
            if cmd==REVIEW_FILE { focus_review_file(app,i); return true; }
            if cmd==REVIEW_DETAIL { return open_diff_file(app,i); }
            let path=str(app.txt(app.diff_files[i].path));
            if !document_path_ok(active_worktree_dir(app),path) { return false; }
            if cmd==REVIEW_OPEN { return open_document(app,path,0,1,now); }
            if cmd==REVIEW_PREVIEW && web_html(path) {
                return web_new(app,group,path,now);
            }
            return false;
        }
    }
    if app.diff_annotating_line>=0 && (op==REVIEW_ALL || op==REVIEW_BACK || op==REVIEW_FORWARD ||
        op==ACT_DIFF_PREV || op==ACT_DIFF_NEXT || op==ACT_GIT_REFRESH) {
        if protect_review_draft(app,now) { return true; }
        close_review_note(app);
    }
    if op==REVIEW_OPTIONS {
        let already=app.review.options==app.focused_group;
        close_popovers(app);
        if !already { app.review.options=app.focused_group; }
        return true;
    }
    app.review.options= -1;
    if op==REVIEW_ALL {
        if app.diff_files.len==0 { return false; }
        app.top_view=TopView.Workspace;
        app.pty_focused=false;
        app.active_editor_id=ED_NONE;
        app.apps_panel_open=true;
        app.apps_tab=AppsTab.Changes;
        app.apps_open_mask |= (1 << 1);
        begin_review(app,0);
        return true;
    }
    if op==REVIEW_BACK || op==REVIEW_FORWARD {
        let next=app.review.batch+(if op==REVIEW_FORWARD { 1 } else { -1 });
        if next<0 || next*REVIEW_BATCH>=app.diff_files.len { return false; }
        begin_review(app,next*REVIEW_BATCH);
        return true;
    }
    if op==REVIEW_INDEX_BACK || op==REVIEW_INDEX_NEXT {
        app.review.tree_page=clamp(app.review.tree_page+(if op==REVIEW_INDEX_NEXT { 1 } else { -1 }),0,max(0,app.diff_files.len-1)/CHANGE_PAGE_SIZE);
        app.review.index_jump=false;
        app.review.reset_tree=true;
        return true;
    }
    if op==REVIEW_PREV || op==REVIEW_NEXT { return jump_change(app,if op==REVIEW_NEXT { 1 } else { -1 }); }
    if op==REVIEW_STALE {
        if app.diff_annotating_line>=0 { return false; }
        app.review.show_stale=!app.review.show_stale;
        app.reset_diff_scroll=true;
        app.review.jump=false;
        return true;
    }
    if op==ACT_DIFF_SEND_ALL_NOTES { return choose_review_recipient(app,-1,now); }
    if op == ACT_DIFF_PREV || op == ACT_DIFF_NEXT {
        clear_review_selection(app);
        let step = if op == ACT_DIFF_PREV { -1 } else { 1 };
        app.diff_page = clamp(app.diff_page+step,0,max(0,app.diff_lines.len-1)/DIFF_PAGE_SIZE);
        app.reset_diff_scroll = true;
        if app.active_editor_id == ED_NOTE { app.active_editor_id = ED_NONE; }
        return true;
    }
    if op == ACT_GIT_REFRESH {
        let dir = str(active_worktree_dir(app));
        git_refresh_changes(app, dir);
        scan_workspace_files(app, dir);
        scan_listening_ports(app);
        show_toast(app, tr(app.zh_locale, "已刷新 Git 与工作区文件", "Refreshed Git & workspace state"), false, now);
        return true;
    }
    if op==ACT_DIFF_TOGGLE_MODE { app.diff_side_by_side=!app.diff_side_by_side; let _=save_default_state(app); return true; }
    if op==REVIEW_TREE { app.review.tree=!app.review.tree; app.review.index_jump=true; }
    else if op==REVIEW_SPACES { app.review.spaces=!app.review.spaces; }
    else if op==REVIEW_WRAP { app.review.wrap=!app.review.wrap; }
    else if op==REVIEW_COLLAPSE { app.review.collapse=!app.review.collapse; app.review.expanded= -1; }
    else if op==REVIEW_LINES_OPTION { app.review.numbers=!app.review.numbers; }
    else { return false; }
    let _=save_default_state(app);
    true
}

// Navigation from either the transcript or the file list must keep an
// unfinished note attached to its original line and file.
fn select_diff_file(app:AppState&,idx:i64,now:i64) -> bool {
    if protect_review_draft(app,now) { return true; }
    let ok=open_diff_file(app,idx);
    if ok { app.apps_compact_list=false; }
    ok
}
fn open_diff_file(app:AppState&,idx:i64) -> bool {
    if idx >= 0 && idx < app.diff_files.len && app.diff_files[idx].worktree_id==app.active_worktree_id {
        app.active_editor_id = ED_NONE;
        app.changes_page = idx/CHANGE_PAGE_SIZE;
        app.active_diff_file = idx;
        let dir = str(active_worktree_dir(app));
        let _ = git_load_diff_for_file(app, dir, idx);
        app.top_view = TopView.Workspace;
        app.apps_panel_open = true;
        app.apps_tab = AppsTab.Changes;
        app.apps_open_mask |= (1 << 1);
        app.pty_focused = false;
        return true;
    }
    return false;
}

// A batch counts threads, not replies. Unresolved threads (including ones
// already sent for a previous revision) are eligible for the next review.
fn review_candidate(app:AppState&,note:DiffNote) -> bool {
    note.parent_id<0 && note.id>0 && note.line_num>0 && !note.resolved && !note.stale &&
        (app.review.all || note.file_idx==app.active_diff_file) && review_file_matches(app,note) &&
        app.txt(note.body).len>0
}

fn choose_review_recipient(app:AppState&,only:i64,now:i64) -> bool {
    if app.diff_annotating_line>=0 || app.palette_open || app.create_modal_open || app.floating_terminal_open ||
       !review_group_current(app,app.focused_group) || only< -1 || only>=app.diff_notes.len { return false; }
    clear_review_batch(app);
    app.review.batch_owner=app.active_worktree_id;
    app.review.batch_all=app.review.all;
    app.review.batch_opened=now;
    if !app.review.all {
        if app.active_diff_file<0 || app.active_diff_file>=app.diff_files.len { return false; }
        app.review.batch_path=app.diff_files[app.active_diff_file].path;
    }
    for i in app.diff_notes.len {
        let note=app.diff_notes[i];
        if (only<0 || only==i) && review_candidate(app,note) && prepare_review_anchor(app,i) { app.review_batch.push(note.id); }
    }
    if app.review_batch.len==0 {
        clear_review_batch(app);
        show_toast(app,tr(app.zh_locale,"暂无待处理的批注","No open notes"),false,now);
        return true;
    }
    var preview:u8[>..]=[];
    app.review.batch_hash=pack_review(app,preview,false);
    if app.review.batch_hash==0 { clear_review_batch(app); return review_stale_notice(app,now); }
    picker_open(app,Picker.ReviewRecipient);
    true
}

fn review_recipients(app:AppState&,q:const u8[:]) {
    let zh=app.zh_locale;
    if app.active_worktree_id!=app.review.batch_owner || app.review_batch.len==0 { return; }
    for s in app.sessions {
        if s.worktree_id!=app.review.batch_owner || session_running(app,s.id) { continue; }
        let b=chat_backend(app,s.id);
        let detail=if backend_is_ready(app,b) { str(backend_name(b)) } else { str(backend_name(b),tr(zh," · 需配置"," · Setup needed")) };
        let title=app.txt(s.title);
        offer_pick(app,q,if title.len>0 { title } else { tr(zh,"当前会话","Current chat") },detail,provider_icon(backend_to_provider(b)),ACT_SELECT_SESS_BASE+s.id,if s.id==active_session_id(app) { 15 } else { 10 });
    }
    for b in 0..8 {
        let label=str(tr(zh,"新建 ","New "),backend_name(b));
        let detail=if backend_is_ready(app,b) { tr(zh,"新会话","New chat") } else { tr(zh,"需配置","Setup needed") };
        offer_pick(app,q,label,detail,provider_icon(backend_to_provider(b)),ACT_PANE_AGENT+b,if backend_is_ready(app,b) { 8 } else { 0 });
    }
}

fn batch_note(app:AppState&,note:DiffNote) -> bool {
    if note.owner!=app.review.batch_owner || !review_candidate(app,note) { return false; }
    for id in app.review_batch { if id==note.id { return true; } }
    false
}

// Bind the picker to the exact text, ranges and revisions that were offered.
// Validate each file/patch once at handoff, including non-materialized pages.
fn pack_review(app:AppState&,out:u8[>..]&,verify:bool) -> u64 {
    if app.active_worktree_id!=app.review.batch_owner || app.review_batch.len==0 || app.diff_annotating_line>=0 ||
       app.review.batch_all!=app.review.all || !review_group_current(app,app.focused_group) { return 0; }
    if !app.review.all && (app.active_diff_file<0 || app.active_diff_file>=app.diff_files.len ||
        !str_eq(app.txt(app.diff_files[app.active_diff_file].path),app.txt(app.review.batch_path))) { return 0; }
    out.append("Review the following code comments in this worktree.\n");
    var verified:DiffNote[>..<]=[];
    var stamp=hash(app.review.batch_owner);
    for id in app.review_batch {
        let i=review_item(app,id);
        if i<0 { return 0; }
        let note=app.diff_notes[i];
        if !review_candidate(app,note) || note.end_line<note.line_num { return 0; }
        if verify {
            var seen=false;
            for other in verified {
                if other.file_idx==note.file_idx && other.staged==note.staged {
                    if other.source_hash!=note.source_hash { return 0; }
                    seen=true;
                }
            }
            if !seen {
                if !review_source_current(app,note) { return 0; }
                verified.push(note);
            }
            for p in app.parts {
                if p.file==note.file_idx && p.staged==note.staged && review_anchor_row(app,note)<0 { return 0; }
            }
        }
        stamp=hash_mix(stamp ^ hash(id) ^ note.range_hash);
        stamp=hash_mix(stamp ^ hash(review_version(note)) ^ note.source_hash);
        out.append("\n");
        for c in app.txt(note.path) {
            if c=='\n' { out.append("\\n"); }
            else if c=='\r' { out.append("\\r"); }
            else if c=='\t' { out.append("\\t"); }
            else if c=='\\' { out.append("\\\\"); }
            else if c<32 { return 0; }
            else { out.push(c); }
        }
        out.append(if note.staged { " (staged, " } else { " (working tree, " });
        out.append(if note.removed { "original " } else { "new " });
        out.append(if note.end_line>note.line_num { "lines " } else { "line " });
        format(out,note.line_num);
        if note.end_line>note.line_num { out.push('-'); format(out,note.end_line); }
        out.append(")\n");
        out.append(app.txt(note.body));
        out.append("\n");
        for child in app.diff_notes {
            if !review_child(app,child,note) { continue; }
            stamp=hash_mix(stamp ^ hash(child.id));
            stamp=hash_mix(stamp ^ hash(review_version(child)));
            out.append("  Reply: ");
            out.append(app.txt(child.body));
            out.push('\n');
        }
    }
    hash_mix(stamp ^ hash(out)) | 1
}

fn review_prompt(app:AppState&,out:u8[>..]&,confirmed:bool=false) -> bool {
    if app.picker!=Picker.ReviewRecipient || (!app.palette_open && !confirmed) { return false; }
    var checked:u8[>..]=[];
    if app.review.batch_hash==0 || pack_review(app,checked,true)!=app.review.batch_hash { return false; }
    out.append(checked);
    true
}

fn deliver_review(app:AppState&,action:i64,now:i64) -> bool {
    // The picker dispatches only a confirmed row, after closing its overlay.
    // Preview, editing, saving, cancelling and resolving never launch a turn.
    if app.palette_open || app.picker!=Picker.ReviewRecipient || app.pick_revision!=ed_search.revision || app.review_batch.len==0 { return false; }
    // A toolbar activation and its Return key can arrive in the same frame.
    // Keep the picker open until a separate, non-repeating confirmation.
    if now==app.review.batch_opened {
        app.palette_open=true;
        app.active_editor_id=ED_SEARCH;
        app.pty_focused=false;
        return true;
    }
    defer clear_review_batch(app);
    var offered=false;
    for item in app.pick_rows { if item.action==action { offered=true; break; } }
    let wi=find_worktree_idx(app,app.active_worktree_id);
    if !offered || wi<0 || app.worktrees[wi].path.len==0 || !is_dir(app.txt(app.worktrees[wi].path)) { return false; }
    var prompt:u8[>..]=[];
    if !review_prompt(app,prompt,true) {
        show_toast(app,tr(app.zh_locale,"批注已变化，请重新选择","Review changed. Select notes again."),true,now);
        return true;
    }
    var sid=action-ACT_SELECT_SESS_BASE;
    let fresh=action>=ACT_PANE_AGENT && action<ACT_PANE_AGENT+8;
    if fresh {
        let b=action-ACT_PANE_AGENT;
        if !backend_is_ready(app,b) { show_toast(app,tr(app.zh_locale,"请先配置智能体","Set up this agent first"),true,now); return true; }
        let count=app.sessions.len;
        let _=new_chat(app,now,b);
        if app.sessions.len<=count { return true; }
        sid=app.sessions[count].id;
    }
    let si=find_session_idx(app,sid);
    if si<0 || app.sessions[si].worktree_id!=app.active_worktree_id { return false; }
    if session_running(app,sid) { show_toast(app,tr(app.zh_locale,"该会话正在生成回复","This chat is busy"),false,now); return true; }
    let backend=chat_backend(app,sid);
    if !backend_is_ready(app,backend) { show_toast(app,tr(app.zh_locale,"请先配置智能体","Set up this agent first"),true,now); return true; }
    let total=app.review_batch.len;
    app.messages.push(ChatMsg {
        id:alloc_id(app),session_id:sid,kind:MsgKind.UserPrompt,provider:backend_to_provider(backend),
        title:app.put_txt("You"),body:app.put_txt(prompt),meta:app.put_txt(str(total," notes")),
        timestamp:app.put_txt("now"), ..
    });
    if run_assistant_turn(app,sid,prompt,str(active_worktree_dir(app)),now) {
        for i in app.diff_notes.len {
            if batch_note(app,app.diff_notes[i]) { app.diff_notes[i].sent=true; }
        }
    }
    for t in app.tabs {
        if t.session_id==sid && t.worktree_id==app.active_worktree_id && t.kind==PaneKind.Chat { return select_tab(app,t.id,now); }
    }
    let tid=ensure_pane_tab(app,app.focused_group,PaneKind.Chat,app.txt(app.sessions[si].title),backend_to_provider(backend),sid,-1);
    select_tab(app,tid,now)
}
