namespace kgame;
import kgpui;
import math;
import std;
import os;
import json;

let NOTE_EDIT:i64=0;
let NOTE_REPLY:i64=1;
let NOTE_RESOLVE:i64=2;
let NOTE_DELETE:i64=3;
let NOTE_SEND:i64=4;
let NOTE_REPIN:i64=5;
let NOTE_LOCATE:i64=6;
let RANGE_ADD:i64=0;
let RANGE_UP:i64=1;
let RANGE_DOWN:i64=2;
let RANGE_CLEAR:i64=3;

fn review_item(app:AppState&,id:i64) -> i64 {
    if id<=0 { return -1; }
    for i in app.diff_notes.len {
        let n=app.diff_notes[i];
        if n.id==id && n.owner==app.active_worktree_id { return i; }
    }
    -1
}
fn review_child(app:AppState&,child:DiffNote,root:DiffNote) -> bool {
    root.parent_id<0 && root.owner==app.active_worktree_id && child.parent_id==root.id && child.owner==root.owner &&
        child.file_idx==root.file_idx && child.staged==root.staged && child.removed==root.removed &&
        str_eq(app.txt(child.path),app.txt(root.path))
}
fn review_root(app:AppState&,i:i64) -> i64 {
    if i<0 || i>=app.diff_notes.len { return -1; }
    let item=app.diff_notes[i];
    if item.owner!=app.active_worktree_id || item.id<=0 { return -1; }
    if item.parent_id<0 { return i; }
    let root=review_item(app,item.parent_id);
    if root>=0 && review_child(app,item,app.diff_notes[root]) { root } else { -1 }
}
fn review_version(note:DiffNote) -> i64 { if note.version>0 { note.version } else { note.id } }
fn review_thread_action(g:i64,note:DiffNote,command:i64) -> i64 {
    let key=review_version(note);
    if key<=0 || key>=REVIEW_STRIDE/8 { return 0; }
    review_action(g,REVIEW_THREAD,key*8+command)
}
fn review_draft_action(app:AppState&,save:bool) -> i64 {
    let key=app.review.draft_token;
    if key<=0 || key>=REVIEW_STRIDE/2 { return 0; }
    review_action(app.review.draft_group,REVIEW_DRAFT,key*2+(if save { 1 } else { 0 }))
}
fn review_range_action(app:AppState&,g:i64,command:i64) -> i64 {
    if !review_selection_current(app,g) { return 0; }
    let s=app.review.selection;
    let token=(app.review.row_base+2*s.head+(if s.anchor.removed { 1 } else { 0 }))%(REVIEW_STRIDE/4);
    review_action(g,REVIEW_RANGE,token*4+command)
}
fn handle_review_range(app:AppState&,g:i64,act:i64) -> bool {
    let command=act%4;
    if review_range_action(app,g,command)!=act || app.diff_annotating_line>=0 { return false; }
    let s=app.review.selection;
    if command==RANGE_CLEAR { clear_review_selection(app); return true; }
    if command==RANGE_ADD { return compose_review_range(app,g,s.head,s.anchor.removed); }
    review_step_row(app,g,if command==RANGE_UP { -1 } else { 1 },true)
}
fn clear_review_batch(app:AppState&) {
    app.review_batch.clear();
    app.review.batch_hash=0;
    app.review.batch_opened= -1;
    app.review.batch_owner= -1;
    app.review.batch_path=arena_empty();
    // Close only the recipient picker. Do not call picker_close(): that function
    // can clear jump.query, and slash tools refresh Git through this path (§5.1).
    if app.palette_open && app.picker==Picker.ReviewRecipient {
        app.palette_open=false;
        app.active_editor_id=app.pick_editor;
        app.pty_focused=app.pick_pty;
    }
}
fn stamp_review_thread(app:AppState&,root:i64) {
    let note=app.diff_notes[root];
    app.diff_notes[root].version=alloc_id(app);
    for i in app.diff_notes.len {
        if review_child(app,app.diff_notes[i],note) { app.diff_notes[i].version=alloc_id(app); }
    }
}
fn touch_review_thread(app:AppState&,root:i64) {
    stamp_review_thread(app,root);
    app.diff_notes[root].sent=false;
    clear_review_batch(app);
    let _=persist_review_notes(app);
}
fn review_write_u64(out:u8[>..]&,v:u64) {
    if v==0 { out.push('0'); return; }
    var buf:u8[20]=[0;20];
    var n=0;
    var x=v;
    while x>0 {
        buf[n]=(48+(x%10)) as u8;
        n++;
        x=x/10;
    }
    while n>0 {
        n--;
        out.push(buf[n]);
    }
}
fn review_notes_key(path:const u8[:]) -> u8[>..] {
    var h:u64=14695981039346656037;
    for c in path { h=(h^c)*1099511628211; }
    var key:u8[>..]=[];
    key.append("review-");
    review_write_u64(key,h);
    key
}
fn review_notes_path(app:AppState&) -> u8[>..] {
    let wt=find_worktree_idx(app,app.active_worktree_id);
    if wt<0 { return ""; }
    let dir=kgame_projects_path_sibling("review-notes");
    let _=make_dir(dir);
    str(dir,"/",review_notes_key(app.txt(app.worktrees[wt].path)),".json")
}
fn persist_review_notes(app:AppState&) -> bool {
    let path=review_notes_path(app);
    if path.len==0 { return false; }
    let wt=find_worktree_idx(app,app.active_worktree_id);
    var out:u8[>..]=[];
    out.append("{\"worktree\":");
    json::format_string(out,app.txt(app.worktrees[wt].path));
    out.append(",\"notes\":[");
    var first=true;
    for n in app.diff_notes {
        if n.owner!=app.active_worktree_id || n.id<=0 { continue; }
        if !first { out.append(","); }
        first=false;
        out.append("{\"id\":"); json::format_int(out,n.id);
        out.append(",\"parent_id\":"); json::format_int(out,n.parent_id);
        out.append(",\"path\":"); json::format_string(out,app.txt(n.path));
        out.append(",\"line_num\":"); json::format_int(out,n.line_num);
        out.append(",\"end_line\":"); json::format_int(out,n.end_line);
        out.append(",\"removed\":"); out.append(if n.removed { "true" } else { "false" });
        out.append(",\"staged\":"); out.append(if n.staged { "true" } else { "false" });
        out.append(",\"resolved\":"); out.append(if n.resolved { "true" } else { "false" });
        out.append(",\"stale\":"); out.append(if n.stale { "true" } else { "false" });
        out.append(",\"sent\":"); out.append(if n.sent { "true" } else { "false" });
        out.append(",\"unique_anchor\":"); out.append(if n.unique_anchor { "true" } else { "false" });
        out.append(",\"version\":"); json::format_int(out,n.version);
        out.append(",\"first_hash\":\""); review_write_u64(out,n.first_hash); out.append("\"");
        out.append(",\"range_hash\":\""); review_write_u64(out,n.range_hash); out.append("\"");
        out.append(",\"source_hash\":\""); review_write_u64(out,n.source_hash); out.append("\"");
        out.append(",\"body\":"); json::format_string(out,app.txt(n.body));
        out.append("}");
    }
    out.append("]}\n");
    write_file_atomic(path,out) && chmod(path,384)
}
fn review_parse_u64(s:const u8[:],out:u64&) -> bool {
    if s.len==0 || s.len>20 { return false; }
    var v:u64=0;
    for c in s {
        if c<'0' || c>'9' { return false; }
        let d=(c-'0') as u64;
        if v>1844674407370955161 || (v==1844674407370955161 && d>5) { return false; }
        v=v*10+d;
    }
    out=v;
    true
}
fn review_file_idx(app:AppState&,rel:const u8[:]) -> i64 {
    for i in app.diff_files.len {
        if str_eq(app.txt(app.diff_files[i].path),rel) { return i; }
    }
    -1
}
fn restore_review_notes(app:AppState&) {
    let path=review_notes_path(app);
    if path.len==0 || stat_kind(path,false)!=1 { return; }
    var raw:u8[>..]=[];
    if !read_file(path,raw) || raw.len>1048576 { return; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(raw,nodes,decoded);
    if err.len>0 { return; }
    let wt=find_worktree_idx(app,app.active_worktree_id);
    if wt<0 { return; }
    let stored,has_wt=json::as_string(json::member(root,"worktree"));
    if !has_wt || !str_eq(stored,app.txt(app.worktrees[wt].path)) { return; }
    let list=json::member(root,"notes");
    guard list else { return; }
    match list.val { Arr => {}, _ => { return; }, }
    var item=list.first;
    while item {
        let id,ok_id=json::as_i64(json::member(item,"id"));
        let parent,ok_parent=json::as_i64(json::member(item,"parent_id"));
        let rel,ok_path=json::as_string(json::member(item,"path"));
        let line,ok_line=json::as_i64(json::member(item,"line_num"));
        let end,ok_end=json::as_i64(json::member(item,"end_line"));
        let removed,ok_rem=json::as_bool(json::member(item,"removed"));
        let staged,ok_st=json::as_bool(json::member(item,"staged"));
        let resolved,ok_res=json::as_bool(json::member(item,"resolved"));
        let stale,ok_stale=json::as_bool(json::member(item,"stale"));
        let sent,ok_sent=json::as_bool(json::member(item,"sent"));
        let unique,ok_unique=json::as_bool(json::member(item,"unique_anchor"));
        let version,ok_ver=json::as_i64(json::member(item,"version"));
        let first_s,ok_first=json::as_string(json::member(item,"first_hash"));
        let range_s,ok_range=json::as_string(json::member(item,"range_hash"));
        let source_s,ok_source=json::as_string(json::member(item,"source_hash"));
        let body,ok_body=json::as_string(json::member(item,"body"));
        item .= item.next;
        var first_h:u64=0; var range_h:u64=0; var source_h:u64=0;
        let ok_fh=review_parse_u64(first_s,first_h);
        let ok_rh=review_parse_u64(range_s,range_h);
        let ok_sh=review_parse_u64(source_s,source_h);
        if !ok_id || id<=0 || !ok_parent || !ok_path || rel.len==0 || !ok_line || line<=0 || !ok_end ||
           !ok_rem || !ok_st || !ok_res || !ok_stale || !ok_sent || !ok_unique || !ok_ver ||
           !ok_first || !ok_range || !ok_source || !ok_fh || !ok_rh || !ok_sh || !ok_body || body.len>16384 ||
           (body.len>0 && !kgpui::valid_utf8(body)) { continue; }
        if review_item(app,id)>=0 { continue; }
        let fi=review_file_idx(app,rel);
        if id>=app.next_id { app.next_id=id+1; }
        if version>=app.next_id { app.next_id=version+1; }
        app.diff_notes.push(DiffNote {
            resolved:resolved,staged:staged,removed:removed,owner:app.active_worktree_id,
            path:app.put_txt(rel),parent_id:parent,end_line:if end>0 { end } else { line },
            version:if version>0 { version } else { id },first_hash:first_h,range_hash:range_h,
            source_hash:source_h,unique_anchor:unique,stale:stale || fi<0,id:id,
            file_idx:if fi>=0 { fi } else { 0 },line_num:line,body:app.put_txt(body),sent:sent,
        });
    }
}
fn review_repin_allowed(app:AppState&,g:i64,note:DiffNote) -> bool {
    if !note.stale || !review_selection_current(app,g) || !review_file_matches(app,note) { return false; }
    let anchor=app.review.selection.anchor;
    anchor.file_idx==note.file_idx && anchor.staged==note.staged && anchor.removed==note.removed
}
fn review_outdated(app:AppState&,note:DiffNote) -> bool {
    note.parent_id<0 && note.owner==app.active_worktree_id && !note.resolved &&
        (app.review.all || note.file_idx==app.active_diff_file) && (note.stale || !review_file_matches(app,note))
}
fn pin_review_thread(app:AppState&,i:i64,anchor:DiffNote) {
    app.diff_notes[i].line_num=anchor.line_num;
    app.diff_notes[i].end_line=anchor.end_line;
    app.diff_notes[i].range_hash=anchor.range_hash;
    app.diff_notes[i].first_hash=anchor.first_hash;
    app.diff_notes[i].source_hash=anchor.source_hash;
    app.diff_notes[i].unique_anchor=unique_review_anchor(app,anchor);
    app.diff_notes[i].stale=false;
}
fn prepare_review_anchor(app:AppState&,i:i64) -> bool {
    let note=app.diff_notes[i];
    if note.end_line>0 { return true; }
    // Plain one-line notes may be supplied by an existing single-line caller.
    // Bind them once, only against an exact row in the currently loaded part.
    let row=review_anchor_row(app,note);
    if row<0 { return false; }
    let anchor=review_anchor(app,row,row,note.removed);
    if anchor.owner<0 { return false; }
    pin_review_thread(app,i,anchor);
    true
}

fn begin_note_draft(app:AppState&,g:i64,anchor:DiffNote,edit:i64,reply:i64) -> bool {
    if app.diff_annotating_line>=0 || !review_group_current(app,g) || !review_file_matches(app,anchor) ||
        app.palette_open || app.create_modal_open || app.floating_terminal_open { return false; }
    let row=review_anchor_row(app,anchor);
    if row<0 { return false; }
    app.focused_group=g;
    app.active_diff_file=anchor.file_idx;
    app.diff_annotating_line=review_last(anchor);
    app.review.draft=anchor;
    app.review.draft_group=g;
    app.review.draft_token=alloc_id(app);
    app.review.draft_before=if edit>=0 { app.diff_notes[edit].body } else { arena_empty() };
    app.review.note_old=anchor.removed;
    app.review.note_staged=anchor.staged;
    app.review.edit_id=if edit>=0 { app.diff_notes[edit].id } else { -1 };
    app.review.reply_id=reply;
    app.review.gesture=ReviewGesture {..};
    editor_set(ED_NOTE,app.txt(app.review.draft_before));
    app.active_editor_id=ED_NOTE;
    app.pty_focused=false;
    reveal_review_row(app,row);
    true
}
fn compose_review_range(app:AppState&,g:i64,row:i64,old:bool) -> bool {
    if !review_row_visible(app,row) { return false; }
    let use_range=review_selected(app,g,row) && app.review.selection.anchor.removed==old;
    let anchor=if use_range { app.review.selection.anchor } else { review_anchor(app,row,row,old) };
    if anchor.owner<0 { return false; }
    begin_note_draft(app,g,anchor,-1,-1)
}

// Preserve the C shortcut and existing single-line callers. A detached copy
// of a line is not sufficient: it must identify a row of this exact patch.
fn start_review_note(app:AppState&,dl:DiffLine,edit:i64= -1) -> bool {
    if !review_has_file(app,dl.file_idx,dl.staged) || app.diff_annotating_line>=0 { return false; }
    let g=app.focused_group;
    for row in app.diff_lines.len {
        let line=app.diff_lines[row];
        if dl.file_idx!=line.file_idx || dl.staged!=line.staged || dl.kind!=line.kind ||
           dl.new_line!=line.new_line || dl.old_line!=line.old_line || dl.text.start!=line.text.start || dl.text.len!=line.text.len { continue; }
        if edit>=0 {
            let root=review_root(app,edit);
            if root<0 || !review_note_matches(app.diff_notes[root],dl) { return false; }
            return manage_review_note(app,g,edit,NOTE_EDIT,0);
        }
        let old=if review_selected(app,g,row) { app.review.selection.anchor.removed } else { dl.new_line==0 };
        return compose_review_range(app,g,row,old);
    }
    false
}
fn review_draft_matches(app:AppState&,dl:DiffLine,g:i64) -> bool {
    let r=app.review;
    app.diff_annotating_line>0 && r.draft_group==g && r.draft.file_idx==app.active_diff_file &&
        app.diff_annotating_line==review_last(r.draft) && review_file_matches(app,r.draft) && review_note_matches(r.draft,dl)
}
fn review_stale_notice(app:AppState&,now:i64) -> bool {
    show_toast(app,tr(app.zh_locale,"差异或批注已变化，请刷新后复核","Diff or thread changed. Refresh and review it again."),true,now);
    false
}
fn save_review_note(app:AppState&,now:i64) -> bool {
    let body=trim_slice(ed_note.text);
    if app.diff_annotating_line<=0 || ed_note.composing || body.len==0 || !kgpui::valid_utf8(body) ||
       app.palette_open || app.create_modal_open || app.floating_terminal_open { return false; }
    for c in body { if c==0 { return false; } }
    var draft=app.review.draft;
    if draft.owner<0 && app.parts.len==1 && app.review.edit_id<0 && app.review.reply_id<0 {
        // Legacy single-file callers can set just the line number. There must
        // be a real, unique row on the requested side of the only patch.
        for row in app.diff_lines.len {
            if review_number_on(app.diff_lines[row],app.review.note_old)!=app.diff_annotating_line { continue; }
            if draft.owner>=0 { return false; }
            draft=review_anchor(app,row,row,app.review.note_old);
        }
    } else if app.review.draft_group!=app.focused_group || app.review.draft_token<=0 ||
              draft.staged!=app.review.note_staged || draft.removed!=app.review.note_old { return false; }
    if !review_group_current(app,app.focused_group) || app.active_diff_file!=draft.file_idx ||
       review_last(draft)!=app.diff_annotating_line || review_anchor_row(app,draft)<0 ||
       !review_source_current(app,draft) { return review_stale_notice(app,now); }
    let editing=app.review.edit_id>=0;
    let replying=app.review.reply_id>=0;
    if editing || replying {
        let root=review_item(app,draft.id);
        if root<0 { return false; }
        let current=app.diff_notes[root];
        if current.resolved || current.stale || current.parent_id>=0 || review_version(current)!=review_version(draft) ||
           current.body!=draft.body ||
           current.line_num!=draft.line_num || review_last(current)!=review_last(draft) || current.range_hash!=draft.range_hash ||
           current.source_hash!=draft.source_hash || current.removed!=draft.removed || current.staged!=draft.staged ||
           current.file_idx!=draft.file_idx || !review_file_matches(app,current) || (replying && app.review.reply_id!=current.id) { return false; }
        if editing {
            let target=review_item(app,app.review.edit_id);
            if target<0 || review_root(app,target)!=root || (target!=root)!=replying ||
                app.diff_notes[target].body!=app.review.draft_before { return false; }
            if !str_eq(app.txt(app.diff_notes[target].body),body) {
                app.diff_notes[target].body=app.put_txt(body);
                touch_review_thread(app,root);
            }
        } else {
            app.diff_notes.push(DiffNote {staged:current.staged,removed:current.removed,owner:current.owner,
                path:current.path,parent_id:current.id,id:alloc_id(app),file_idx:current.file_idx,body:app.put_txt(body),..});
            touch_review_thread(app,root);
        }
    } else {
        draft.id=alloc_id(app);
        draft.version=draft.id;
        draft.unique_anchor=unique_review_anchor(app,draft);
        draft.body=app.put_txt(body);
        app.diff_notes.push(draft);
        clear_review_batch(app);
    }
    close_review_note(app);
    let _=persist_review_notes(app);
    let label=if replying { tr(app.zh_locale,"已保存回复","Reply saved") } else { tr(app.zh_locale,"已保存批注","Note saved") };
    show_toast(app,label,false,now);
    true
}

fn manage_review_note(app:AppState&,g:i64,i:i64,command:i64,now:i64) -> bool {
    if !review_group_current(app,g) || app.diff_annotating_line>=0 || app.palette_open || app.create_modal_open || app.floating_terminal_open { return false; }
    let ri=review_root(app,i);
    if ri<0 || !prepare_review_anchor(app,ri) { return false; }
    let root=app.diff_notes[ri];
    if !review_file_matches(app,root) || (!app.review.all && root.file_idx!=app.active_diff_file) { return false; }
    if command==NOTE_REPIN {
        if ri!=i || !review_repin_allowed(app,g,root) { return false; }
        let anchor=app.review.selection.anchor;
        if review_anchor_row(app,anchor)<0 || !review_source_current(app,anchor) { return review_stale_notice(app,now); }
        pin_review_thread(app,ri,anchor);
        touch_review_thread(app,ri);
        return true; // touch persists
    }
    let row=review_anchor_row(app,root);
    if !review_row_visible(app,row) || (root.resolved && command!=NOTE_RESOLVE) { return false; }
    if command==NOTE_LOCATE && ri==i {
        var start=row;
        while start>0 && review_number_on(app.diff_lines[start],root.removed)!=root.line_num { start--; }
        if !select_review_row(app,g,start,root.removed) || !select_review_row(app,g,row,root.removed,true) { return false; }
        reveal_review_row(app,row);
        return true;
    }
    if command==NOTE_EDIT {
        return begin_note_draft(app,g,root,i,if ri==i { -1 } else { root.id });
    }
    if command==NOTE_REPLY && ri==i { return begin_note_draft(app,g,root,-1,root.id); }
    if command==NOTE_SEND && ri==i {
        app.focused_group=g;
        return choose_review_recipient(app,ri,now);
    }
    if !review_source_current(app,root) { return review_stale_notice(app,now); }
    if command==NOTE_RESOLVE && ri==i {
        app.diff_notes[ri].resolved=!root.resolved;
        touch_review_thread(app,ri);
        return true;
    }
    if command!=NOTE_DELETE { return false; }
    if ri!=i {
        touch_review_thread(app,ri);
        remove_note_at(app.diff_notes,i);
        let _=persist_review_notes(app);
    } else {
        // Remove the thread as a unit. Unrelated and foreign rows survive
        // even when another worktree contains the same path and line.
        var j=app.diff_notes.len;
        while j>0 {
            j--;
            if j==ri || review_child(app,app.diff_notes[j],root) { remove_note_at(app.diff_notes,j); }
        }
        clear_review_batch(app);
        let _=persist_review_notes(app);
    }
    true
}
fn handle_review_thread(app:AppState&,g:i64,token:i64,now:i64) -> bool {
    if token<8 { return false; }
    for i in app.diff_notes.len {
        let n=app.diff_notes[i];
        if n.owner==app.active_worktree_id && review_version(n)==token/8 { return manage_review_note(app,g,i,token%8,now); }
    }
    false
}
