namespace kgame;
import os;
import std;
import math;
import kgpui;
import ffi;
import slice_pool;
import dictionary;

// Directory subscriptions catch renames and atomic saves. File subscriptions
// also report writes through an existing descriptor. All reads of the queue
// use a zero timeout on the UI thread.
extern fn disk_queue() -> i32 = "kqueue";
extern fn disk_events(queue: i32, changes: u64, n: i32, events: u64, cap: i32, flags: u32, timeout: u64) -> i32 = "kevent64";
let DEFAULT_SAVE_DELAY: i64 = 1200;
let ACT_AUTO_SAVE: i64 = 540;
let ACT_FINAL_NEWLINE: i64 = 541;
let ACT_COMPARE_DISK: i64 = 542;
let ACT_RELOAD_DISK: i64 = 543;
let ACT_OVERWRITE_DISK: i64 = 544;
let ACT_KEEP_EDITS: i64 = 545;
let ACT_DISK_CANCEL: i64 = 546;
let ACT_DISK_ACCEPT: i64 = 547;
let ACT_DISK_PREV: i64 = 548;
let ACT_DISK_NEXT: i64 = 549;
let ACT_DISK_RECHECK: i64 = 550;
enum DiskState { Current, Conflict, Unavailable, WriteError }

var draft_serial: i64 = 0;
var document_bytes = slice_pool<u8> { .. };
struct Document {
    photo: Picture = Picture { .. },
    dir: Span, path: Span, selection: kgpui::Selection,
    dirty: bool,
    loaded: bool = false,
    crlf: bool = false,
    ending_known: bool = false,
    draft_serial: i64 = 0,
    draft: u8[:] = document_bytes.items[..0],
    original: u8[:] = document_bytes.items[..0],
    disk: u8[:] = document_bytes.items[..0],
    state: DiskState = DiskState.Current,
    kept: bool = false,
    due: i64 = 0,
}

fn replace_bytes(buffer: u8[:]& , text: const u8[:]) {
    if str_eq(buffer,text) { return; }
    document_bytes.free_slice(buffer);
    buffer = document_bytes.alloc_copy(text);
}

fn park_bytes(doc: Document&, text: const u8[:]) {
    replace_bytes(doc.draft,text);
    draft_serial++;
    doc.draft_serial=draft_serial;
}

fn close_watches(app: AppState&) {
    for fd in app.watch_fds { let _ = kar_c_close(fd); }
    app.watch_fds.clear();
    if app.watch_queue >= 0 { let _ = kar_c_close(app.watch_queue); }
    app.watch_queue = -1;
}
fn release_documents(app: AppState&) {
    close_document_preview();
    close_watches(app);
    for doc in app.documents {
        document_bytes.free_slice(doc.original);
        document_bytes.free_slice(doc.draft);
        document_bytes.free_slice(doc.disk);
    }
    app.documents.clear();
}
fn add_watch(app: AppState&, path: const u8[:], token: i64) -> bool {
    if app.watch_queue < 0 || app.watch_fds.len >= 192 { return false; }
    var name = str(path);
    name.push(0);
    let fd = kar_c_open(name[0],0x01008100); // O_CLOEXEC | O_EVTONLY | O_NOFOLLOW
    if fd < 0 { return false; }
    var event: u8[48] = [0;48];
    let p = ffi::slice_ptr(event);
    ffi::store_u64(p,fd as u64);
    ffi::store_u32(p+8,0x0021fffc); // EV_ADD | EV_CLEAR, EVFILT_VNODE
    ffi::store_u32(p+12,0x6f); // delete, write, extend, attrib, rename, revoke
    ffi::store_i64(p+24,token);
    if disk_events(app.watch_queue,p,1,0,0,0,0) < 0 {
        let _ = kar_c_close(fd);
        return false;
    }
    app.watch_fds.push(fd);
    true
}

fn document_open(app: AppState&, di: i64) -> bool {
    if di >= 0 && di < app.documents.len && app.documents[di].loaded &&
       str_eq(app.txt(app.documents[di].dir), active_worktree_dir(app)) { return true; }
    for tab in app.tabs {
        if tab.kind == PaneKind.Editor && tab.file_idx == di && tab.worktree_id == app.active_worktree_id { return true; }
    }
    false
}

fn refresh_watches(app: AppState&) {
    close_watches(app);
    app.watch_reset = false;
    app.watch_fallback = false;
    if app.active_worktree_id < 0 { return; }
    app.watch_queue = disk_queue();
    let dir = str(active_worktree_dir(app));
    if !add_watch(app,dir,0) { app.watch_fallback = true; }
    for di in app.documents.len {
        let doc = app.documents[di];
        if !doc.loaded || !document_open(app,di) || !str_eq(app.txt(doc.dir),dir) { continue; }
        let rel = app.txt(doc.path);
        if !document_path_ok(dir,rel) || !add_watch(app,str(dir,"/",rel),di+1) { app.watch_fallback = true; }
    }
    for folder in app.tree_open {
        let path = str(dir,"/",app.txt(folder));
        if stat_kind(path,false) == 2 && !add_watch(app,path,0) { app.watch_fallback = true; }
    }
}

fn clear_conflict(app: AppState&, di: i64) {
    app.documents[di].state = DiskState.Current;
    app.documents[di].kept = false;
    replace_bytes(app.documents[di].disk,"");
    if app.review_doc == di { close_disk_review(app); }
}

fn close_disk_review(app: AppState&) {
    app.review_doc = -1;
    app.review_action = 0;
    app.review_page = 0;
    app.review_rows.clear();
    app.review_local.clear();
    app.review_disk.clear();
}

fn line_ending(doc: Document&, bytes: const u8[:]) {
    for i in bytes.len {
        if bytes[i] == '\n' {
            doc.ending_known = true;
            doc.crlf = i > 0 && bytes[i-1] == '\r';
            return;
        }
    }
}

fn read_document(dir: const u8[:], path: const u8[:], bytes: u8[>..]&) -> bool {
    if !document_path_ok(dir,path) { return false; }
    let full = str(dir,"/",path);
    if stat_size(full,false) > 4194304 || !read_file(full,bytes) || !kgpui::valid_utf8(bytes) { return false; }
    for b in bytes { if b == 0 { return false; } }
    true
}

fn apply_disk_text(app: AppState&, di: i64, bytes: const u8[:]) {
    let active = di == app.editor_doc;
    if active {
        let sel = ed_code.selection;
        let _ = ed_code.load_text(bytes);
        let end = max(0,ed_code.boundaries.len-1);
        let _ = ed_code.select_range(min(sel.anchor,end),min(sel.cursor,end));
        app.editor_original.clear();
        app.editor_original.append(bytes);
        app.editor_file_dirty = false;
        app.editor_file_lines = 1;
        for c in bytes { if c=='\n' { app.editor_file_lines++; } }
        app.editor_visual_lines = 0;
        app.documents[di].selection = ed_code.selection;
    } else {
        park_bytes(app.documents[di],bytes);
    }
    app.documents[di].dirty = false;
    app.documents[di].due = 0;
    app.documents[di].loaded = true;
    line_ending(app.documents[di],bytes);
    replace_bytes(app.documents[di].original,"");
    clear_conflict(app,di);
}

fn mark_unavailable(app: AppState&, di: i64) -> bool {
    if app.documents[di].state == DiskState.Unavailable { return false; }
    clear_conflict(app,di);
    app.documents[di].state = DiskState.Unavailable;
    app.documents[di].due = 0;
    app.watch_reset = true;
    true
}

fn inspect_document(app: AppState&, di: i64) -> bool {
    if di < 0 || di >= app.documents.len { return false; }
    let doc = app.documents[di];
    let active = di == app.editor_doc;
    if !doc.loaded || doc.photo.key!=0 { return false; }
    if active && ed_code.composing { app.watch_check = true; return false; }
    var bytes: u8[>..] = [];
    if !read_document(app.txt(doc.dir),app.txt(doc.path),bytes) { return mark_unavailable(app,di); }
    let dirty = if active { app.editor_file_dirty } else { doc.dirty };
    let original = if active { app.editor_original[..] } else if dirty { doc.original } else { doc.draft };
    let local = if active { ed_code.text[..] } else { doc.draft };
    if str_eq(original,bytes) {
        if doc.state == DiskState.Current || doc.state == DiskState.WriteError { return false; }
        clear_conflict(app,di);
        if dirty && app.auto_save { app.documents[di].due = app.motion.now_ms+DEFAULT_SAVE_DELAY; }
        return true;
    }
    if !dirty || str_eq(bytes,local) {
        apply_disk_text(app,di,bytes);
        return true;
    }
    if doc.state == DiskState.Conflict && str_eq(doc.disk,bytes) { return false; }
    if app.review_doc == di { close_disk_review(app); }
    app.documents[di].state = DiskState.Conflict;
    app.documents[di].kept = false;
    app.documents[di].due = 0;
    replace_bytes(app.documents[di].disk,bytes);
    true
}

fn poll_workspace(app: AppState&, now: i64) -> bool {
    if preview_window!=0 && preview_owner!=app.active_worktree_id { close_document_preview(); }
    if app.watch_reset { refresh_watches(app); app.watch_check = true; }
    if now < app.watch_next { return false; }
    app.watch_next = now + 150;
    var tree = false;
    var check = app.watch_check;
    app.watch_check = false;
    if app.watch_queue >= 0 {
        var events: u8[1536] = [0;1536];
        var timeout: u8[16] = [0;16];
        let p = ffi::slice_ptr(events);
        let n = disk_events(app.watch_queue,0,0,p,32,0,ffi::slice_ptr(timeout));
        if n < 0 { app.watch_fallback = true; }
        if n > 0 { schedule_git_refresh(app,now); }
        for j in 0..max(0,n) {
            let offset = p+((j*48) as u64);
            let note = ffi::load_u32(offset+12);
            let di=ffi::load_i64(offset+24)-1;
            if di<0 { tree=true; }
            else if is_photo(app,di) { refresh_photo(app,di); }
            if (note & 0x61) != 0 { app.watch_reset = true; }
            check = true;
        }
    }
    if app.watch_fallback && now >= app.watch_retry {
        app.watch_retry = now+2000;
        tree = true;
        check = true;
    }
    if !check { return false; }
    if tree {
        scan_workspace_files(app,str(active_worktree_dir(app)));
        if app.palette_open && (app.picker == Picker.Files || app.picker == Picker.Mention || app.picker == Picker.All) {
            index_reset(app);
            picker_refresh(app);
        }
    }
    var changed = tree;
    for di in app.documents.len {
        if document_open(app,di) && inspect_document(app,di) { changed = true; }
    }
    changed
}

fn park_document(app: AppState&) {
    let i = app.editor_doc;
    if i < 0 || i >= app.documents.len { return; }
    app.documents[i].selection = ed_code.selection;
    app.documents[i].dirty = app.editor_file_dirty;
    park_bytes(app.documents[i],ed_code.text);
    if app.editor_file_dirty { replace_bytes(app.documents[i].original,app.editor_original); }
    if app.review_doc == i { close_disk_review(app); }
    close_find(app);
    app.editor_doc = -1;
    app.editor_file_path = arena_empty();
    app.editor_dir = arena_empty();
    app.editor_file_dirty = false;
    app.editor_visual_lines = 0;
    app.editor_file_lines = 0;
    app.editor_original.clear();
    editor_set(ED_CODE, "");
}

fn load_file_into_code_editor(app: AppState&, dir: const u8[:], rel: const u8[:]) -> bool {
    if picture_path(rel) || native_preview_format(rel) { return false; }
    let folder = str(dir);
    let name = str(rel);
    var idx = -1;
    for i in app.documents.len {
        let d = app.documents[i];
        if str_eq(app.txt(d.dir),folder) && str_eq(app.txt(d.path),name) { idx = i; break; }
    }
    if idx >= 0 && idx == app.editor_doc { return true; }
    var raw: u8[>..] = [];
    let draft = idx >= 0 && app.documents[idx].dirty;
    if draft { raw.append(app.documents[idx].draft); }
    else if !read_document(folder,name,raw) {
        if idx < 0 || !app.documents[idx].loaded { return false; }
        let _ = mark_unavailable(app,idx);
        raw.append(app.documents[idx].draft);
    } else if idx >= 0 { clear_conflict(app,idx); }
    park_document(app);
    if idx < 0 {
        idx = app.documents.len;
        app.documents.push(Document { dir: app.put_txt(folder), path: app.put_txt(name), .. });
    }
    app.documents[idx].loaded = true;
    app.watch_reset = true;
    let doc = app.documents[idx];
    app.editor_doc = idx;
    app.editor_file_path = doc.path;
    app.editor_dir = doc.dir;
    app.editor_original.clear();
    if draft { app.editor_original.append(doc.original); }
    else { app.editor_original.append(raw); }
    let _ = ed_code.load_text(raw);
    let end = max(0,ed_code.boundaries.len-1);
    let _ = ed_code.select_range(min(doc.selection.anchor,end),min(doc.selection.cursor,end));
    app.editor_file_dirty = draft;
    app.editor_file_lines = 1;
    for c in raw { if c=='\n' { app.editor_file_lines++; } }
    line_ending(app.documents[idx],raw);
    app.editor_reveal = true;
    true
}

fn same_directory(a: const u8[:], b: const u8[:]) -> bool {
    if str_eq(a,b) { return true; }
    var one: u8[>..] = [];
    var two: u8[>..] = [];
    realpath(a,one) && realpath(b,two) && str_eq(one,two)
}

fn save_document(app: AppState&, di: i64, now: i64, manual: bool, overwrite: bool = false) -> bool {
    if di < 0 || di >= app.documents.len { return false; }
    let active = di == app.editor_doc;
    if active && ed_code.composing { return false; }
    let doc = app.documents[di];
    if !doc.loaded || (!manual && doc.state!=DiskState.Current) { return false; }
    app.documents[di].due = 0;
    let folder = str(app.txt(doc.dir));
    let name = str(app.txt(doc.path));
    let full = str(folder,"/",name);
    let original = if active { app.editor_original[..] } else { doc.original };
    let local = if active { ed_code.text[..] } else { doc.draft };
    var output = str(local);
    let append_eol = app.final_newline && output.len>0 && output[output.len-1]!='\n';
    if append_eol { output.append(if doc.crlf { "\r\n" } else { "\n" }); }
    var bytes: u8[>..] = [];
    if !read_document(folder,name,bytes) {
        let _ = mark_unavailable(app,di);
        show_toast(app,tr(app.zh_locale,"原文件已移走或无法读取，编辑仍保留在此标签","Cannot read the original file. Your edits are still open."),true,now);
        return false;
    }
    if (overwrite && (doc.state!=DiskState.Conflict || !str_eq(doc.disk,bytes))) ||
       (!overwrite && !str_eq(original,bytes)) {
        let _ = inspect_document(app,di);
        show_toast(app,tr(app.zh_locale,"磁盘上的文件已更改，保存已暂停","File changed on disk. Saving paused."),true,now);
        return false;
    }
    let mode = stat_mode(full,false);
    if output.len>4194304 || mode<0 || (mode&146)==0 || !write_file_atomic(full,output) {
        app.documents[di].state = DiskState.WriteError;
        show_toast(app,tr(app.zh_locale,"保存失败，请检查文件大小和权限","Save failed. Check file size and permissions."),true,now);
        return false;
    }
    let permissions = chmod(full,mode&511);
    if active {
        if append_eol {
            let sel = ed_code.selection;
            let last = ed_code.boundaries.len-1;
            let _ = ed_code.replace_range(last,last,if doc.crlf { "\r\n" } else { "\n" });
            let _ = ed_code.select_range(sel.anchor,sel.cursor);
            app.editor_file_lines++;
        }
        app.editor_original.clear();
        app.editor_original.append(output);
        app.editor_file_dirty = false;
    } else { park_bytes(app.documents[di],output); }
    app.documents[di].dirty = false;
    replace_bytes(app.documents[di].original,"");
    clear_conflict(app,di);
    app.watch_reset = true;
    if same_directory(folder,active_worktree_dir(app)) {
        if manual { git_refresh_changes(app,folder); }
        else { schedule_git_refresh(app,now); }
    }
    if !permissions {
        show_toast(app,tr(app.zh_locale,"内容已保存，但未能恢复文件权限","Saved content but could not restore permissions"),true,now);
    } else if manual {
        show_toast(app,str(tr(app.zh_locale,"已保存 ","Saved "),name),false,now);
    }
    true
}

fn save_active_code_file(app: AppState&, dir: const u8[:], now_ms: i64) -> bool {
    if app.editor_doc < 0 || !str_eq(dir,app.txt(app.editor_dir)) { return false; }
    let overwrite = app.documents[app.editor_doc].state == DiskState.Conflict && app.documents[app.editor_doc].kept;
    save_document(app,app.editor_doc,now_ms,true,overwrite)
}

fn autosave_documents(app: AppState&, now: i64, flush: bool) -> bool {
    if !app.auto_save { return false; }
    var changed = false;
    for di in app.documents.len {
        let doc = app.documents[di];
        if doc.due <= 0 || doc.state!=DiskState.Current { continue; }
        let active = di == app.editor_doc;
        if active && ed_code.composing { continue; }
        if !flush && active && (app.active_editor_id == ED_CODE || app.active_editor_id==ED_FIND || app.active_editor_id==ED_REPLACE) && now<doc.due { continue; }
        app.documents[di].due = 0;
        if !(if active { app.editor_file_dirty } else { doc.dirty }) { continue; }
        let _ = save_document(app,di,now,false);
        changed = true;
    }
    changed
}

fn disk_action(app: AppState&, act: i64, now: i64) -> bool {
    if act == ACT_AUTO_SAVE || act == ACT_FINAL_NEWLINE {
        if act == ACT_AUTO_SAVE {
            app.auto_save = !app.auto_save;
            for di in app.documents.len {
                if app.documents[di].dirty { app.documents[di].due = if app.auto_save { now+DEFAULT_SAVE_DELAY } else { 0 }; }
            }
        } else { app.final_newline = !app.final_newline; }
        let _ = save_default_state(app);
        return true;
    }
    let di = app.editor_doc;
    if app.top_view!=TopView.Workspace || ed_code.composing || di<0 { return false; }
    let doc = app.documents[di];
    if act == ACT_DISK_RECHECK {
        let _ = inspect_document(app,di);
        app.watch_reset = true;
        return true;
    }
    if doc.state != DiskState.Conflict { return false; }
    for g in 0..PANE_LIMIT {
        let ti = find_tab_idx(app,active_tab_id_for_group(app,g));
        if ti>=0 && app.tabs[ti].kind==PaneKind.Editor && app.tabs[ti].file_idx==di {
            app.focused_group = g;
            app.pty_focused = false;
            app.active_editor_id = ED_CODE;
            break;
        }
    }
    if act == ACT_KEEP_EDITS || act == ACT_DISK_CANCEL {
        app.documents[di].kept = act == ACT_KEEP_EDITS;
        close_disk_review(app);
        return true;
    }
    if act == ACT_COMPARE_DISK || act == ACT_RELOAD_DISK || act == ACT_OVERWRITE_DISK {
        close_find(app);
        app.documents[di].kept = false;
        if app.review_doc != di { app.review_page = -1; }
        app.review_doc = di;
        app.review_action = act;
        return true;
    }
    if app.review_doc != di { return false; }
    if act == ACT_DISK_PREV || act == ACT_DISK_NEXT {
        app.review_page = max(0,app.review_page+(if act==ACT_DISK_PREV { -1 } else { 1 }));
        return true;
    }
    if act != ACT_DISK_ACCEPT { return false; }
    if app.review_action == ACT_OVERWRITE_DISK { let _ = save_document(app,di,now,true,true); return true; }
    if app.review_action != ACT_RELOAD_DISK { return false; }
    var latest: u8[>..] = [];
    if !read_document(app.txt(doc.dir),app.txt(doc.path),latest) || !str_eq(latest,doc.disk) {
        let _ = inspect_document(app,di);
        show_toast(app,tr(app.zh_locale,"文件又有变化，请重新比较","File changed again. Review the latest version."),true,now);
        return true;
    }
    apply_disk_text(app,di,latest);
    app.editor_reveal = true;
    true
}

// Compare numeric runs by significant length and then by digits. No integer
// conversion, so arbitrarily long generated names retain a stable ordering.
fn natural_before(a: const u8[:], b: const u8[:]) -> bool {
    var i = 0;
    var j = 0;
    var tie = 0;
    while i<a.len && j<b.len {
        if digit_byte(a[i]) && digit_byte(b[j]) {
            let ai = i;
            let bj = j;
            while i<a.len && a[i]=='0' { i++; }
            while j<b.len && b[j]=='0' { j++; }
            let x = i;
            let y = j;
            while i<a.len && digit_byte(a[i]) { i++; }
            while j<b.len && digit_byte(b[j]) { j++; }
            if i-x != j-y { return i-x < j-y; }
            for k in 0..i-x { if a[x+k]!=b[y+k] { return a[x+k]<b[y+k]; } }
            if tie==0 { tie = (i-ai)-(j-bj); }
            continue;
        }
        let ac = if a[i]>='A' && a[i]<='Z' { a[i]+32 } else { a[i] };
        let bc = if b[j]>='A' && b[j]<='Z' { b[j]+32 } else { b[j] };
        if ac!=bc { return ac<bc; }
        if tie==0 && a[i]!=b[j] { tie = if a[i]<b[j] { -1 } else { 1 }; }
        i++; j++;
    }
    if i==a.len && j==b.len { return tie<0; }
    i==a.len
}

fn order_files(app: AppState&, rows: FileEntry[>..<]&) {
    if rows.len<2 { return; }
    var tmp: FileEntry[>..<] = [];
    var width = 1;
    while width<rows.len {
        tmp.clear();
        var base = 0;
        while base<rows.len {
            let mid = min(base+width,rows.len);
            let end = min(base+2*width,rows.len);
            var left = base;
            var right = mid;
            while left<mid || right<end {
                if left>=mid || (right<end && natural_before(tree_text(app,rows[right].name),tree_text(app,rows[left].name))) {
                    tmp.push(rows[right]); right++;
                } else { tmp.push(rows[left]); left++; }
            }
            base = end;
        }
        for i in rows.len { rows[i] = tmp[i]; }
        width *= 2;
    }
}

fn update_file_marks(app: AppState&) {
    var marks = dictionary<const u8[:],u8> { .. };
    for file in app.diff_files {
        if file.worktree_id!=app.active_worktree_id { continue; }
        let code: u8 = if file.staged { 'S' } else { file.status_code };
        let _ = marks.insert(app.txt(file.path),code);
    }
    for i in app.files.len {
        let found = marks.get(tree_text(app,app.files[i].path));
        app.files[i].git_code = if found { found } else { 0 };
    }
}
