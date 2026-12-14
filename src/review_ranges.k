namespace kwrok;
import gfx;
import kgpui;
import math;
import os;
import std;

// Row indices live only until the patch is replaced. The inclusive line
// numbers and content fingerprints in a note survive paging and reordering.
struct ReviewSelection {
    base:i64= -1, head:i64= -1, group:i64= -1,
    anchor:DiffNote=DiffNote {..},
}
struct ReviewGesture {
    action:i64=0, origin:kgpui::Point, shift:bool=false, dragging:bool=false,
}

fn review_last(note:DiffNote) -> i64 { if note.end_line>0 { note.end_line } else { note.line_num } }
fn review_number_on(dl:DiffLine,old:bool) -> i64 {
    if dl.kind==DiffLineKind.HunkHeader || dl.kind==DiffLineKind.Image { return 0; }
    if old { dl.old_line } else { dl.new_line }
}
fn review_has_file(app:AppState&,i:i64,staged:bool) -> bool {
    if i<0 || i>=app.diff_files.len || app.active_worktree_id<0 { return false; }
    let f=app.diff_files[i];
    f.worktree_id==app.active_worktree_id && (if staged { f.staged } else { f.working })
}
fn review_file_matches(app:AppState&,note:DiffNote) -> bool {
    note.owner==app.active_worktree_id && review_has_file(app,note.file_idx,note.staged) &&
        note.path.len>0 && str_eq(app.txt(note.path),app.txt(app.diff_files[note.file_idx].path))
}
fn review_note_covers(note:DiffNote,dl:DiffLine) -> bool {
    let line=review_number_on(dl,note.removed);
    !note.stale && note.parent_id<0 && note.file_idx==dl.file_idx && note.staged==dl.staged &&
        line>0 && line>=note.line_num && line<=review_last(note)
}
fn review_note_matches(note:DiffNote,dl:DiffLine) -> bool {
    review_note_covers(note,dl) && review_number_on(dl,note.removed)==review_last(note)
}
fn review_part_at(app:AppState&,row:i64) -> i64 {
    if row<0 || row>=app.diff_lines.len { return -1; }
    let dl=app.diff_lines[row];
    for j in app.parts.len {
        let p=app.parts[j];
        if p.start<=row && p.end>row && !p.failed && !p.image && p.file==dl.file_idx && p.staged==dl.staged { return j; }
    }
    -1
}
fn review_row_visible(app:AppState&,row:i64) -> bool {
    let j=review_part_at(app,row);
    if j<0 { return false; }
    let p=app.parts[j];
    if p.folded || !review_has_file(app,p.file,p.staged) { return false; }
    if app.review.all { (row-p.start)/REVIEW_LINES==p.page }
    else { p.file==app.active_diff_file && row/DIFF_PAGE_SIZE==app.diff_page }
}
fn reveal_review_row(app:AppState&,row:i64) {
    let j=review_part_at(app,row);
    if j<0 { return; }
    let p=app.parts[j];
    app.parts[j].folded=false;
    if app.review.all { app.parts[j].page=(row-p.start)/REVIEW_LINES; }
    else { app.diff_page=row/DIFF_PAGE_SIZE; }
    app.review.cursor=row;
    app.review.jump=true;
}

fn review_line_hash(app:AppState&,dl:DiffLine) -> u64 {
    let kind:u64=if dl.kind==DiffLineKind.Context { 1 } else if dl.kind==DiffLineKind.Added { 2 } else { 3 };
    hash_mix(hash(diff_text(app,dl.text)) ^ kind)
}

// A replacement has two physical runs. Walk just the requested side through
// them, including unchanged context, and never bridge a hunk header or gap.
fn review_anchor(app:AppState&,a:i64,b:i64,old:bool) -> DiffNote {
    let invalid=DiffNote {..};
    let lo=min(a,b);
    let hi=max(a,b);
    let pi=review_part_at(app,lo);
    if pi<0 || review_part_at(app,hi)!=pi { return invalid; }
    let p=app.parts[pi];
    if !review_has_file(app,p.file,p.staged) { return invalid; }
    let first=review_number_on(app.diff_lines[lo],old);
    let last=review_number_on(app.diff_lines[hi],old);
    if first<=0 || last<first || last-first>hi-lo { return invalid; }
    var n=first;
    var digest:u64=0;
    for j in lo..hi+1 {
        let dl=app.diff_lines[j];
        if dl.file_idx!=p.file || dl.staged!=p.staged || dl.kind==DiffLineKind.HunkHeader || dl.kind==DiffLineKind.Image { return invalid; }
        let line=review_number_on(dl,old);
        if line==0 { continue; }
        if line!=n { return invalid; }
        digest=hash_mix(digest ^ review_line_hash(app,dl));
        n++;
    }
    if n!=last+1 { return invalid; }
    DiffNote {staged:p.staged,removed:old,owner:app.active_worktree_id,path:app.diff_files[p.file].path,
        end_line:last,first_hash:review_line_hash(app,app.diff_lines[lo]),range_hash:digest,
        source_hash:p.source_hash,file_idx:p.file,line_num:first,..}
}

// An unchanged patch can use its old coordinates. Otherwise the *whole*
// selection, including change kinds and internal boundaries, must occur once.
// Bound retries on repetitive files: ambiguous is safer than a guessed line.
fn find_review_anchor(app:AppState&,p:ReviewPart,note:DiffNote,moved:bool) -> i64 {
    if p.image || p.failed || p.file!=note.file_idx || p.staged!=note.staged || note.line_num<=0 ||
       review_last(note)<note.line_num || !review_file_matches(app,note) { return -1; }
    let length=review_last(note)-note.line_num+1;
    var match_row:i64= -1;
    var budget=(p.end-p.start)*4;
    for j in p.start..p.end {
        let dl=app.diff_lines[j];
        let first=review_number_on(dl,note.removed);
        if first==0 || (!moved && first!=note.line_num) { continue; }
        // The screenshot presets also construct plain, single-line notes.
        if note.end_line==0 { return if moved { -1 } else { j }; }
        if review_line_hash(app,dl)!=note.first_hash { continue; }
        var count:i64=0;
        var digest:u64=0;
        for k in j..p.end {
            budget--;
            if budget<0 { return -1; }
            let row=app.diff_lines[k];
            if row.kind==DiffLineKind.HunkHeader || row.kind==DiffLineKind.Image || row.staged!=p.staged || row.file_idx!=p.file { break; }
            let line=review_number_on(row,note.removed);
            if line==0 { continue; }
            if line!=first+count { break; }
            digest=hash_mix(digest ^ review_line_hash(app,row));
            count++;
            if count<length { continue; }
            if digest==note.range_hash {
                if match_row>=0 { return -1; }
                match_row=k;
                if !moved { return k; }
            }
            break;
        }
    }
    match_row
}
fn review_anchor_row(app:AppState&,note:DiffNote) -> i64 {
    if note.stale || note.parent_id>=0 { return -1; }
    for p in app.parts {
        if p.file==note.file_idx && p.staged==note.staged && (note.end_line==0 || note.source_hash==p.source_hash) {
            return find_review_anchor(app,p,note,false);
        }
    }
    -1
}
fn unique_review_anchor(app:AppState&,note:DiffNote) -> bool {
    for p in app.parts {
        if p.file==note.file_idx && p.staged==note.staged && p.source_hash==note.source_hash {
            return find_review_anchor(app,p,note,true)>=0;
        }
    }
    false
}
fn refresh_review_anchors(app:AppState&,p:ReviewPart) {
    for i in app.diff_notes.len {
        let note=app.diff_notes[i];
        if note.parent_id>=0 || note.file_idx!=p.file || note.staged!=p.staged || !review_file_matches(app,note) { continue; }
        let moved=note.end_line>0 && note.source_hash!=p.source_hash;
        // The old patch must also have been unambiguous. If two identical
        // blocks existed and one disappeared, the survivor may be the other.
        let row=if moved && !note.unique_anchor { -1 } else { find_review_anchor(app,p,note,moved) };
        if row<0 {
            if !note.stale { stamp_review_thread(app,i); }
            app.diff_notes[i].stale=true;
            continue;
        }
        if note.end_line==0 {
            pin_review_thread(app,i,review_anchor(app,row,row,note.removed));
            continue;
        }
        if !moved && !note.stale { continue; }
        let last=review_number_on(app.diff_lines[row],note.removed);
        app.diff_notes[i].line_num=last-(review_last(note)-note.line_num);
        app.diff_notes[i].end_line=last;
        app.diff_notes[i].source_hash=p.source_hash;
        stamp_review_thread(app,i);
        app.diff_notes[i].stale=false;
    }
}

// Only hashes are retained. Never put patch text, file contents or absolute
// worktree paths into the review prompt or long-lived string arena.
fn review_untracked_source(app:AppState&,first:i64) -> u64 {
    if first>=app.diff_lines.len { return 0; }
    var bytes:u8[>..]=[];
    for j in first+1..app.diff_lines.len {
        if j>first+1 { bytes.push('\n'); }
        bytes.append(diff_text(app,app.diff_lines[j].text));
    }
    hash_mix(hash(bytes))
}
fn review_source_current(app:AppState&,note:DiffNote) -> bool {
    if !review_file_matches(app,note) || note.stale { return false; }
    let wi=find_worktree_idx(app,note.owner);
    // In-memory diff views have no disk backing. Delivery separately requires
    // a real worktree; never fall back to the process working directory.
    if wi<0 { return false; }
    if app.worktrees[wi].path.len==0 { return true; }
    let dir=app.txt(app.worktrees[wi].path);
    let path=app.txt(note.path);
    if !is_dir(dir) || path.len==0 || path[0]=='/' || str_contains_ci(str("/",path,"/"),"/../") { return false; }
    for c in path { if c==0 { return false; } }
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    if app.diff_files[note.file_idx].status_code=='?' {
        if note.staged || !document_path_ok(dir,path) || stat_size(str(dir,"/",path),false)>4194304 ||
            run_cmd_sync(["/usr/bin/git","--no-optional-locks","--literal-pathspecs","ls-files","--others","--exclude-standard","-z","--",path],dir,out,err,1500)!=0 ||
            out.len!=path.len+1 || !str_eq(out[..path.len],path) { return false; }
        out.clear();
        if !read_file(str(dir,"/",path),out) || out.len==0 { return false; }
        if out[out.len-1]=='\n' { let _=out.pop(); }
        return hash_mix(hash(out))==note.source_hash;
    }
    let code=if note.staged {
        run_cmd_sync(["/usr/bin/git","--no-optional-locks","--literal-pathspecs","diff","--cached","--no-color","--no-ext-diff","--no-textconv","--no-renames","-U3","--",path],dir,out,err,2000)
    } else {
        run_cmd_sync(["/usr/bin/git","--no-optional-locks","--literal-pathspecs","diff","--no-color","--no-ext-diff","--no-textconv","--no-renames","-U3","--",path],dir,out,err,2000)
    };
    code==0 && out.len>0 && hash(out)==note.source_hash
}

fn clear_review_selection(app:AppState&) {
    app.review.selection=ReviewSelection {..};
    app.review.gesture=ReviewGesture {..};
    app.review.consumed=0;
    app.review.cursor= -1;
}
fn review_group_current(app:AppState&,g:i64) -> bool {
    if app.top_view!=TopView.Workspace { return false; }
    if g==0 && app.apps_panel_open && app.apps_tab==AppsTab.Changes { return true; }
    if !group_visible(compute_effective_layout(app),g) { return false; }
    let ti=find_tab_idx(app,active_tab_id_for_group(app,g));
    ti>=0 && app.tabs[ti].kind==PaneKind.Diff && app.tabs[ti].worktree_id==app.active_worktree_id && app.tabs[ti].group==g
}
fn review_selection_current(app:AppState&,g:i64) -> bool {
    let s=app.review.selection;
    s.group==g && s.base>=0 && s.base<app.diff_lines.len && s.head>=0 && s.head<app.diff_lines.len &&
        s.head==app.review.cursor && s.anchor.file_idx==app.active_diff_file && review_file_matches(app,s.anchor)
}
fn review_selected(app:AppState&,g:i64,row:i64) -> bool {
    let s=app.review.selection;
    review_selection_current(app,g) && row>=min(s.base,s.head) && row<=max(s.base,s.head) &&
        review_note_covers(s.anchor,app.diff_lines[row])
}
fn select_review_row(app:AppState&,g:i64,row:i64,old:bool,extend:bool=false) -> bool {
    if app.diff_annotating_line>=0 || !review_group_current(app,g) { return false; }
    let current=app.review.selection;
    var base=row;
    if extend && current.base>=0 {
        if !review_selection_current(app,g) || old!=current.anchor.removed { return false; }
        base=current.base;
    } else if extend && app.review.cursor>=0 && app.focused_group==g { base=app.review.cursor; }
    let anchor=review_anchor(app,base,row,old);
    if anchor.owner<0 { return false; }
    app.focused_group=g;
    app.pty_focused=false;
    app.active_editor_id=ED_NONE;
    app.review.tree_focus=false;
    app.review.selection=ReviewSelection {base:base,head:row,group:g,anchor:anchor};
    app.review.cursor=row;
    app.active_diff_file=anchor.file_idx;
    app.review.tree_page=anchor.file_idx/CHANGE_PAGE_SIZE;
    app.changes_page=app.review.tree_page;
    app.review.index_jump=true;
    true
}
fn review_step_row(app:AppState&,g:i64,step:i64,extend:bool) -> bool {
    let pos=app.review.cursor;
    let pi=review_part_at(app,pos);
    if pi<0 || (step!=1 && step!= -1) || !review_row_visible(app,pos) { return false; }
    let p=app.parts[pi];
    let old=if review_selection_current(app,g) { app.review.selection.anchor.removed } else { app.diff_lines[pos].new_line==0 };
    var j=pos+step;
    while j>=p.start && j<p.end {
        let dl=app.diff_lines[j];
        if dl.kind==DiffLineKind.HunkHeader { break; }
        if review_number_on(dl,old)>0 {
            if !select_review_row(app,g,j,old,extend) { return false; }
            reveal_review_row(app,j);
            return true;
        }
        j+=step;
    }
    false
}

// Encode old/new explicitly, including the two copies of a context line.
// In unified mode the context body (2) inherits an extending selection's side.
fn review_row_action(app:AppState&,g:i64,row:i64,side:i64,plus:bool=false) -> i64 {
    if row<0 || row>=REVIEW_STRIDE/3 { return 0; }
    review_action(g,if plus { REVIEW_PLUS } else { REVIEW_ROW },(app.review.row_base+3*row+side)%REVIEW_STRIDE)
}
fn review_row_hit(app:AppState&,act:i64,extend:bool) -> i64,i64,bool {
    if act<REVIEW_ACTION || act>=REVIEW_ACTION+PANE_LIMIT*REVIEW_GROUP { return -1,-1,false; }
    let g=(act-REVIEW_ACTION)/REVIEW_GROUP;
    let cmd=((act-REVIEW_ACTION)%REVIEW_GROUP)/REVIEW_STRIDE;
    if cmd!=REVIEW_ROW && cmd!=REVIEW_PLUS { return -1,-1,false; }
    let token=((act-REVIEW_ACTION)%REVIEW_STRIDE+REVIEW_STRIDE-app.review.row_base)%REVIEW_STRIDE;
    let row=token/3;
    if !review_row_visible(app,row) || !review_group_current(app,g) { return -1,-1,false; }
    let old=token%3==1 || (token%3==2 && (extend || (cmd==REVIEW_PLUS && review_selected(app,g,row))) &&
        review_selection_current(app,g) && app.review.selection.anchor.removed);
    if review_number_on(app.diff_lines[row],old)<=0 { return -1,-1,false; }
    return g,row,old;
}
fn review_activate_row(app:AppState&,g:i64,row:i64,old:bool,plus:bool,now:i64) -> bool {
    if !review_row_visible(app,row) { return false; }
    if plus { return compose_review_range(app,g,row,old); }
    if !select_review_row(app,g,row,old) { return false; }
    let line=app.diff_lines[row];
    let file=app.diff_files[line.file_idx];
    if app.review.open_line && file.status_code!='D' {
        return open_document(app,app.txt(file.path),review_number_on(line,old),1,now);
    }
    true
}

// Reuse editor hit testing and grapheme selection without stealing the drag
// owned by a code editor or chat in another pane.
fn review_draft_pointer(app:AppState&,tree:kgpui::Tree&,events:const gfx::Event[:]) -> bool {
    if !review_group_current(app,app.review.draft_group) { return false; }
    var dirty=false;
    for e in events {
        let start=e.kind==gfx::EVENT_MOUSE_BUTTON && e.down && e.button==gfx::MOUSE_LEFT;
        if start {
            app.review.draft_drag=TextDrag {..};
            if kgpui::hit_target(tree,kgpui::Point {e.x,e.y})!=9200+ED_NOTE { continue; }
            app.focused_group=app.review.draft_group;
            app.active_editor_id=ED_NOTE;
            app.pty_focused=false;
            dirty=true;
        } else if e.kind!=gfx::EVENT_MOUSE_MOTION {
            if e.kind==gfx::EVENT_MOUSE_BUTTON || e.kind==gfx::EVENT_FOCUS_LOST || e.kind==gfx::EVENT_KEY {
                app.review.draft_drag=TextDrag {..};
            }
            continue;
        } else if app.review.draft_drag.id!=ED_NOTE { continue; }
        let previous=app.text_drag;
        app.text_drag=app.review.draft_drag;
        if text_pointer(app,tree,ED_NOTE,ed_note,tl_note,e.x,e.y,if start { max(1,e.clicks) } else { 0 },(e.mods & gfx::MOD_SHIFT)!=0) {
            app.review.draft_drag=app.text_drag;
            dirty=true;
        } else { app.review.draft_drag=TextDrag {..}; }
        app.text_drag=previous;
    }
    dirty
}

// Called before routed clicks. The physical hit, not the captured control,
// tracks the line under the pointer even while the gutter owns the press.
fn review_range_events(app:AppState&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64) -> bool {
    app.review.consumed=0;
    if app.review_batch.len>0 && (!app.palette_open || app.picker!=Picker.ReviewRecipient) { clear_review_batch(app); }
    if events.len==0 { return false; }
    if app.palette_open && app.picker==Picker.ReviewRecipient {
        for e in events {
            if e.kind==gfx::EVENT_KEY && e.down && e.repeat && (e.scancode==gfx::scancode("Return") || e.scancode==gfx::scancode("KP Enter")) {
                app.review.batch_opened=now;
            }
        }
    }
    if app.top_view!=TopView.Workspace || !desktop_surface_open(app) ||
       app.text_drag.id!=ED_NONE || app.diff_lines.len==0 {
        app.review.gesture=ReviewGesture {..};
        app.review.draft_drag=TextDrag {..};
        return false;
    }
    if app.diff_annotating_line>=0 { return review_draft_pointer(app,tree,events); }
    var dirty=false;
    for e in events {
        if e.kind==gfx::EVENT_FOCUS_LOST { app.review.gesture=ReviewGesture {..}; continue; }
        if e.kind==gfx::EVENT_KEY && e.down && app.active_editor_id==ED_NONE && !app.pty_focused &&
           (e.mods & (gfx::MOD_GUI | gfx::MOD_CTRL | gfx::MOD_ALT))==0 && review_group_current(app,app.focused_group) {
            if e.scancode==gfx::scancode("Escape") && app.review.selection.base>=0 { clear_review_selection(app); dirty=true; }
            if e.scancode==gfx::scancode("Up") || e.scancode==gfx::scancode("Down") {
                if review_step_row(app,app.focused_group,if e.scancode==gfx::scancode("Up") { -1 } else { 1 },(e.mods & gfx::MOD_SHIFT)!=0) { dirty=true; }
            }
            continue;
        }
        let button=e.kind==gfx::EVENT_MOUSE_BUTTON && e.button==gfx::MOUSE_LEFT;
        if !button && (e.kind!=gfx::EVENT_MOUSE_MOTION || app.review.gesture.action==0) { continue; }
        let point=kgpui::Point {e.x,e.y};
        let action=kgpui::hit_target(tree,point);
        if button && e.down {
            app.review.gesture=ReviewGesture {..};
            if (e.mods & (gfx::MOD_GUI | gfx::MOD_CTRL | gfx::MOD_ALT))!=0 { continue; }
            let shift=(e.mods & gfx::MOD_SHIFT)!=0;
            let _,row,_=review_row_hit(app,action,shift);
            if row>=0 { app.review.gesture=ReviewGesture {action:action,origin:point,shift:shift,..}; }
            continue;
        }
        let drag=app.review.gesture;
        if drag.action==0 { continue; }
        if button { app.review.gesture=ReviewGesture {..}; }
        let moved=drag.dragging || kgpui::drag_exceeds_threshold(drag.origin,point,4.0);
        if !moved && (!button || !drag.shift) { continue; }
        if button { app.review.consumed=drag.action; }
        let group,start,left=review_row_hit(app,drag.action,drag.shift);
        if start<0 { continue; }
        if !drag.dragging {
            if !select_review_row(app,group,start,left,drag.shift) {
                show_toast(app,tr(app.zh_locale,"仅可扩选同一差异块的同一侧","Select the same side of one hunk"),false,now);
                dirty=true;
                continue;
            }
            dirty=true;
            if !button { app.review.gesture.dragging=true; }
        }
        let g,row,old=review_row_hit(app,action,true);
        if g!=group || row<0 || left!=old { continue; }
        if row!=app.review.cursor && select_review_row(app,g,row,old,true) { dirty=true; }
        if button && !moved && action==drag.action && ((action-REVIEW_ACTION)%REVIEW_GROUP)/REVIEW_STRIDE==REVIEW_PLUS {
            if compose_review_range(app,g,row,old) { dirty=true; }
        }
    }
    dirty
}
