namespace kwrok;
import kgpui;
import os;
import std;
import math;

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

fn close_review_note(app:AppState&) {
    app.diff_annotating_line= -1;
    app.review.edit_id= -1;
    app.review.note_old=false;
    app.review.note_staged=false;
    if app.active_editor_id==ED_NOTE { app.active_editor_id=ED_NONE; }
}

fn reset_review_rows(app:AppState&) {
    close_review_note(app);
    for p in app.parts { retire_picture(app,p.old); retire_picture(app,p.fresh); }
    if app.drag_target==DragTarget.Picture { app.drag_target=DragTarget.None; }
    app.parts.clear();
    app.diff_bytes.clear();
    app.diff_lines.clear();
    app.diff_page=0;
    app.review.expanded= -1;
    app.review.cursor= -1;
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
    app.parts.push(ReviewPart {file:index,staged:staged,start:first,end:app.diff_lines.len,failed:failed, ..});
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
        if !changed_line(dl) || (i>0 && changed_line(app.diff_lines[i-1])) { continue; }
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

fn review_note_matches(note:DiffNote, dl:DiffLine) -> bool {
    note.file_idx==dl.file_idx && note.staged==dl.staged && note.removed==(dl.new_line==0) &&
    note.line_num==(if dl.new_line>0 { dl.new_line } else { dl.old_line })
}

fn start_review_note(app:AppState&, dl:DiffLine, edit:i64= -1) -> bool {
    if dl.file_idx<0 || dl.file_idx>=app.diff_files.len || dl.kind==DiffLineKind.HunkHeader { return false; }
    let ln=if dl.new_line>0 { dl.new_line } else { dl.old_line };
    if ln<=0 { return false; }
    app.active_diff_file=dl.file_idx;
    app.diff_annotating_line=ln;
    app.review.note_old=dl.new_line==0;
    app.review.note_staged=dl.staged;
    app.review.edit_id=if edit>=0 { app.diff_notes[edit].id } else { -1 };
    editor_set(ED_NOTE,if edit>=0 { app.txt(app.diff_notes[edit].body) } else { "" });
    app.active_editor_id=ED_NOTE;
    app.pty_focused=false;
    true
}

fn save_review_note(app:AppState&, now:i64) -> bool {
    let body=trim_slice(ed_note.text);
    let i=app.active_diff_file;
    if body.len==0 || app.diff_annotating_line<=0 || i<0 || i>=app.diff_files.len { return false; }
    if app.review.edit_id>=0 {
        var found=false;
        for n in app.diff_notes.len {
            let note=app.diff_notes[n];
            if note.id!=app.review.edit_id || note.owner!=app.active_worktree_id || note.file_idx!=i { continue; }
            if !str_eq(app.txt(note.body),body) {
                app.diff_notes[n].body=app.put_txt(body);
                app.diff_notes[n].sent=false;
                app.diff_notes[n].resolved=false;
            }
            found=true;
            break;
        }
        if !found { return false; }
    } else {
        app.diff_notes.push(DiffNote {
            staged:app.review.note_staged,removed:app.review.note_old,
            owner:app.active_worktree_id,path:app.diff_files[i].path,id:alloc_id(app),file_idx:i,
            line_num:app.diff_annotating_line,body:app.put_txt(body),sent:false,
        });
    }
    close_review_note(app);
    editor_set(ED_NOTE,"");
    show_toast(app,tr(app.zh_locale,"已保存批注","Note saved"),false,now);
    true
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
    let row=review_bounds(tree,REVIEW_TARGET+group);
    if row.w<=0 { return; }
    let top=scroll.bounds(tree).y;
    let _=scroll.set_offset(tree,kgpui::Point {0,scroll.offset(tree).y-row.y+top+(if app.review.cursor>=0 { 48 } else { 5 })});
    app.review.jump=false;
}

fn focus_review_file(app:AppState&, i:i64) {
    app.review.target_part= -1;
    app.review.tree_page=i/CHANGE_PAGE_SIZE;
    app.review.index_jump=true;
    app.changes_page=i/CHANGE_PAGE_SIZE;
    app.active_diff_file=i;
    if i/REVIEW_BATCH!=app.review.batch { begin_review(app,i); return; }
    app.review.cursor= -1;
    app.review.jump=true;
    for j in app.parts.len {
        if app.parts[j].file==i { app.parts[j].folded=false; }
    }
}

fn handle_review(app:AppState&, act:i64, now:i64) -> bool {
    let zh=app.zh_locale;
    var op=act;
    // A single IME editor backs the inline composer. Do not retarget a
    // draft to a different file when navigating sections or switching sides.
    if app.diff_annotating_line>=0 && act>=REVIEW_ACTION {
        let kind=((act-REVIEW_ACTION)%REVIEW_GROUP)/REVIEW_STRIDE;
        if kind!=REVIEW_MODE && kind!=REVIEW_OPTION && kind!=REVIEW_RESOLVE && kind!=REVIEW_CONTEXT {
            if trim_slice(ed_note.text).len>0 {
                show_toast(app,tr(zh,"请先保存或取消当前批注","Save or cancel the current note first"),false,now);
                return true;
            }
            close_review_note(app);
        }
    }
    if act>=REVIEW_ACTION {
        let group=(act-REVIEW_ACTION)/REVIEW_GROUP;
        let ti=find_tab_idx(app,active_tab_id_for_group(app,group));
        if ti<0 || app.tabs[ti].kind!=PaneKind.Diff || !group_visible(compute_effective_layout(app),group) { return false; }
        app.focused_group=group;
        app.pty_focused=false;
        let cmd=((act-REVIEW_ACTION)%REVIEW_GROUP)/REVIEW_STRIDE;
        let i=(act-REVIEW_ACTION)%REVIEW_STRIDE;
        if cmd==REVIEW_OPTION { op=i; }
        else if cmd==REVIEW_MODE {
            app.review.picture_mode=clamp(i,0,2);
            return true;
        }
        else if cmd==REVIEW_SELECT && i<app.diff_lines.len {
            let line=app.diff_lines[i];
            app.review.cursor=i;
            app.active_diff_file=line.file_idx;
            app.active_editor_id=ED_NONE;
            let file=app.diff_files[line.file_idx];
            if app.review.open_line && file.status_code!='D' {
                return open_document(app,app.txt(file.path),if line.new_line>0 { line.new_line } else { line.old_line },1,now);
            }
            return true;
        }
        else if cmd==REVIEW_RESOLVE {
            if i>=app.diff_notes.len || app.diff_notes[i].owner!=app.active_worktree_id { return false; }
            app.diff_notes[i].resolved=!app.diff_notes[i].resolved;
            return true;
        }
        else if cmd==REVIEW_LINE || cmd==REVIEW_EDIT {
            if cmd==REVIEW_LINE && i<app.diff_lines.len { return start_review_note(app,app.diff_lines[i]); }
            if cmd==REVIEW_EDIT && i<app.diff_notes.len {
                let note=app.diff_notes[i];
                if note.owner!=app.active_worktree_id { return false; }
                for dl in app.diff_lines { if review_note_matches(note,dl) { return start_review_note(app,dl,i); } }
            }
            return false;
        } else if cmd==REVIEW_CONTEXT {
            if i>=app.diff_lines.len { return false; }
            app.review.expanded=if app.review.expanded==i { -1 } else { i };
            return true;
        } else if cmd==REVIEW_UP || cmd==REVIEW_DOWN || cmd==REVIEW_FOLD {
            if i>=app.parts.len { return false; }
            let part=app.parts[i];
            if cmd==REVIEW_FOLD { app.parts[i].folded=!part.folded; }
            else {
                app.parts[i].page=clamp(part.page+(if cmd==REVIEW_DOWN { 1 } else { -1 }),0,max(0,part.end-part.start-1)/REVIEW_LINES);
            }
            app.active_diff_file=part.file;
            app.review.cursor= -1;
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
                let dst=split_leaf(app,group,false,now);
                if dst<0 { return true; }
                return web_new(app,dst,path,now);
            }
            return false;
        }
    }
    if app.diff_annotating_line>=0 && (op==REVIEW_ALL || op==REVIEW_BACK || op==REVIEW_FORWARD ||
        op==ACT_DIFF_PREV || op==ACT_DIFF_NEXT || op==ACT_GIT_REFRESH) {
        if trim_slice(ed_note.text).len>0 {
            show_toast(app,tr(zh,"请先保存或取消当前批注","Save or cancel the current note first"),false,now);
            return true;
        }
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
        let _=ensure_pane_tab(app,app.focused_group,PaneKind.Diff,tr(zh,"全部变更","All changes"),ProviderKind.Anthropic,active_session_id(app),-1);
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
    if op==ACT_DIFF_SEND_ALL_NOTES { return choose_review_recipient(app,-1,now); }
    if op == ACT_DIFF_PREV || op == ACT_DIFF_NEXT {
        app.review.cursor= -1;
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

fn open_diff_file(app:AppState&,idx:i64) -> bool {
    if idx >= 0 && idx < app.diff_files.len {
        app.active_editor_id = ED_NONE;
        app.changes_page = idx/CHANGE_PAGE_SIZE;
        app.active_diff_file = idx;
        let dir = str(active_worktree_dir(app));
        let _ = git_load_diff_for_file(app, dir, idx);
        app.top_view = TopView.Workspace;
        let _ = ensure_pane_tab(app, app.focused_group, PaneKind.Diff, str("Diff · ", path_basename(app.txt(app.diff_files[idx].path))), ProviderKind.Anthropic, active_session_id(app), idx);
        app.pty_focused = false;
        return true;
    }
    return false;
}

// Snapshot note IDs when the picker opens. Neither a refreshed file index
// nor a provider finishing in the background should add another note.
fn review_candidate(app:AppState&,note:DiffNote) -> bool {
    note.owner==app.active_worktree_id && note.file_idx>=0 && !note.resolved &&
        (app.review.all || note.file_idx==app.active_diff_file)
}

fn choose_review_recipient(app:AppState&,only:i64,now:i64) -> bool {
    app.review_batch.clear();
    app.review.batch_owner=app.active_worktree_id;
    for i in app.diff_notes.len {
        let note=app.diff_notes[i];
        if (only<0 || only==i) && review_candidate(app,note) { app.review_batch.push(note.id); }
    }
    if app.review_batch.len==0 { show_toast(app,tr(app.zh_locale,"暂无待处理的批注","No open notes"),false,now); return true; }
    picker_open(app,Picker.ReviewRecipient);
    true
}

fn review_recipients(app:AppState&,q:const u8[:]) {
    let zh=app.zh_locale;
    for s in app.sessions {
        if app.active_worktree_id!=app.review.batch_owner || s.worktree_id!=app.review.batch_owner || session_running(app,s.id) { continue; }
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
    if note.owner!=app.review.batch_owner || note.file_idx<0 || note.resolved { return false; }
    for id in app.review_batch { if id==note.id { return true; } }
    false
}

fn review_prompt(app:AppState&,out:u8[>..]&) -> bool {
    if app.active_worktree_id!=app.review.batch_owner || app.review_batch.len==0 { return false; }
    out.append("Review the following code comments in this worktree.\n");
    var count=0;
    for note in app.diff_notes {
        if !batch_note(app,note) { continue; }
        out.append("\n");
        out.append(app.txt(note.path));
        out.append(if note.staged { " (staged, " } else { " (working tree, " });
        out.append(if note.removed { "original line " } else { "new line " });
        format(out,note.line_num);
        out.append(")\n");
        out.append(app.txt(note.body));
        out.append("\n");
        count++;
    }
    count==app.review_batch.len
}

fn deliver_review(app:AppState&,action:i64,now:i64) -> bool {
    var prompt:u8[>..]=[];
    if !review_prompt(app,prompt) {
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
    app.review_batch.clear();
    for t in app.tabs {
        if t.session_id==sid && t.worktree_id==app.active_worktree_id && t.kind==PaneKind.Chat { return select_tab(app,t.id,now); }
    }
    let tid=ensure_pane_tab(app,app.focused_group,PaneKind.Chat,app.txt(app.sessions[si].title),backend_to_provider(backend),sid,-1);
    select_tab(app,tid,now)
}
