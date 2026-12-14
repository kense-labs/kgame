namespace kwrok;
import kgpui;
import std;
import math;

let REVIEW_ROWS: i64 = 20;
struct ReviewPair { disk: i64, local: i64, changed: bool }

// Keep a common suffix even after a long insertion. In the middle, look
// for the next nearby anchor on either side. The search window bounds the
// cost of edits in generated files with very long runs of identical lines.
fn align_review(app: AppState&, disk: const u8[:], local: const u8[:]) {
    review_lines(local,app.review_local);
    review_lines(disk,app.review_disk);
    app.review_rows.clear();
    let nd = app.review_disk.len-1;
    let nl = app.review_local.len-1;
    var last_d = nd;
    var last_l = nl;
    while last_d>0 && last_l>0 && str_eq(review_text(disk,app.review_disk,last_d-1),review_text(local,app.review_local,last_l-1)) {
        last_d--; last_l--;
    }
    var a = 0;
    var b = 0;
    var first_change = -1;
    while a<last_d || b<last_l {
        let lhs = review_text(disk,app.review_disk,a);
        let rhs = review_text(local,app.review_local,b);
        if a<last_d && b<last_l && str_eq(lhs,rhs) {
            app.review_rows.push(ReviewPair { a,b,false });
            a++; b++;
            continue;
        }
        if first_change<0 { first_change=app.review_rows.len; }
        var da = if a<last_d { 1 } else { 0 };
        var db = if b<last_l { 1 } else { 0 };
        if a<last_d && b<last_l {
            for n in 1..33 {
                if b+n<last_l && str_eq(lhs,review_text(local,app.review_local,b+n)) { db=n; da=0; break; }
                if a+n<last_d && str_eq(rhs,review_text(disk,app.review_disk,a+n)) { da=n; db=0; break; }
                if a+n<last_d && b+n<last_l && str_eq(review_text(disk,app.review_disk,a+n),review_text(local,app.review_local,b+n)) {
                    da=n; db=n; break;
                }
            }
        }
        for k in 0..max(da,db) {
            app.review_rows.push(ReviewPair { if k<da { a+k } else { -1 },if k<db { b+k } else { -1 },true });
        }
        a+=da; b+=db;
    }
    while a<nd && b<nl {
        app.review_rows.push(ReviewPair { a,b,false });
        a++; b++;
    }
    app.review_page=max(0,first_change)/REVIEW_ROWS;
}



fn review_lines(text: const u8[:], starts: i64[>..<]&) {
    starts.clear();
    starts.push(0);
    for i in text.len { if text[i]=='\n' && i+1<text.len { starts.push(i+1); } }
    starts.push(text.len);
}

fn review_text(text: const u8[:], starts: const i64[:], row: i64) -> const u8[:] {
    if row<0 || row+1>=starts.len { return ""; }
    text[starts[row]..starts[row+1]]
}

fn review_cell(ui: kgpui::Elements&, parent: i64, th: Theme, raw: const u8[:], number: i64, changed: bool, mine: bool) {
    let bg = if !changed { th.editor_surface } else if mine { th.diff_add_bg } else { th.diff_del_bg };
    let color = if !changed { th.ink_secondary } else if mine { th.diff_add_ink } else { th.diff_del_ink };
    let _ = ui.container(parent,kgpui::div(uid()).flex_row().w_full().h(23).items_center().min_w(0).gap(7).px(9).bg(bg).overflow_hidden().flex_shrink_0()) { u, row =>
        let label = if number>0 { str(number) } else { str("") };
        let _ = u.child(row,kgpui::div(uid()).w(34).text_size(FS_MICRO).text_color(th.ink_faint).whitespace_nowrap().flex_shrink_0(),label);
        var end = raw.len;
        while end>0 && (raw[end-1]=='\n' || raw[end-1]=='\r') { end--; }
        let _ = el_label_grow(u,row,raw[..end],FS_MONO,color);
    };
}

fn review_column(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, mine: bool, first: i64, count: i64) {
    let di = app.editor_doc;
    let _ = ui.container(parent,kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(0).overflow_hidden()) { u, column =>
        let _ = u.container(column,kgpui::div(uid()).flex_row().items_center().gap(6).h(30).px(10).bg(th.bg_surface).flex_shrink_0()) { u2, head =>
            let label = if mine { tr(app.zh_locale,"当前编辑","Your edits") } else { tr(app.zh_locale,"磁盘版本","On disk") };
            let _ = el_nowrap(u2,head,label,FS_SMALL,th.ink_primary,600);
            let _ = el_nowrap(u2,head,str(if mine { app.review_local.len-1 } else { app.review_disk.len-1 },tr(app.zh_locale," 行"," lines")),FS_XS,th.ink_muted);
        };
        for row in first..first+count {
            let pair = app.review_rows[row];
            let line = if mine { pair.local } else { pair.disk };
            let raw = if mine { review_text(ed_code.text,app.review_local,line) }
                else { review_text(app.documents[di].disk,app.review_disk,line) };
            review_cell(u,column,th,raw,line+1,pair.changed && line>=0,mine);
        }
    };
}

fn build_disk_comparison(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, pane_w: f32) {
    let di = app.editor_doc;
    if app.review_page < 0 || app.review_revision != ed_code.revision {
        align_review(app,app.documents[di].disk,ed_code.text);
        app.review_revision = ed_code.revision;
    }
    let n = app.review_rows.len;
    let pages = max(1,(n+REVIEW_ROWS-1)/REVIEW_ROWS);
    app.review_page = clamp(app.review_page,0,pages-1);
    let first = app.review_page*REVIEW_ROWS;
    let count = min(n-first,REVIEW_ROWS);
    let narrow = pane_w < 620;
    let buttons = kgpui::div(uid()).flex_row().items_center().justify_between().w_full().h(31).px(8).gap(4).flex_shrink_0();
    let _ = ui.container(parent,buttons) { u, header =>
        let _ = el_icon_btn(u,header,ICON_ARROW_UP,th,if first>0 { ACT_DISK_PREV } else { 0 },false,22,12,"Previous lines");
        let _ = el_label_grow(u,header,str(first+1,"–",first+count," / ",n),FS_XS,th.ink_muted);
        let _ = el_icon_btn(u,header,ICON_ARROW_DOWN,th,if first+count<n { ACT_DISK_NEXT } else { 0 },false,22,12,"Next lines");
        let _ = el_icon_btn(u,header,ICON_CLOSE,th,ACT_DISK_CANCEL,false,22,12,"Back to editor");
    };
    let sid = 9471;
    let _ = ui.container(parent,kgpui::div(sid).track_scroll(kgpui::scroll_handle(sid)).flex_col().flex_1().min_h(0).w_full().overflow_hidden()) { u, scroll =>
        let layout = if narrow { kgpui::div(uid()).flex_col() } else { kgpui::div(uid()).flex_row() };
        let _ = u.container(scroll,layout.w_full().gap(1).bg(th.border_subtle).flex_shrink_0().h((if narrow { 2 } else { 1 })*(30+count*23)+1)) { u2, row =>
            review_column(u2,row,app,th,false,first,count);
            review_column(u2,row,app,th,true,first,count);
        };
    };
}

fn disk_choices(ui: kgpui::Elements&, row: i64, app: AppState&, th: Theme, narrow: bool) {
    let confirm = app.review_action==ACT_RELOAD_DISK || app.review_action==ACT_OVERWRITE_DISK;
    if confirm {
        let _ = el_pill_btn(ui,row,tr(app.zh_locale,"取消","Cancel"),0,th,ACT_DISK_CANCEL,false,false,24);
        let _ = el_pill_btn(ui,row,if app.review_action==ACT_RELOAD_DISK { tr(app.zh_locale,"放弃编辑","Discard edits") }
            else { tr(app.zh_locale,"确认覆盖","Overwrite file") },0,th,ACT_DISK_ACCEPT,true,false,24);
    } else if app.documents[app.editor_doc].kept {
        let _ = el_pill_btn(ui,row,tr(app.zh_locale,"查看","Review"),0,th,ACT_COMPARE_DISK,false,false,24);
    } else {
        if app.review_doc != app.editor_doc {
            let _ = el_pill_btn(ui,row,tr(app.zh_locale,"比较","Compare"),0,th,ACT_COMPARE_DISK,true,false,24);
        } else {
            let _ = el_pill_btn(ui,row,tr(app.zh_locale,"重新载入","Reload"),0,th,ACT_RELOAD_DISK,false,false,24);
            let _ = el_pill_btn(ui,row,tr(app.zh_locale,"覆盖","Overwrite"),0,th,ACT_OVERWRITE_DISK,false,false,24);
        }
        if !narrow || app.review_doc != app.editor_doc {
            let _ = el_pill_btn(ui,row,tr(app.zh_locale,"保留编辑","Keep edits"),0,th,ACT_KEEP_EDITS,false,false,24);
        }
    }
}

fn build_disk_banner(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, pane_w: f32) {
    let di = app.editor_doc;
    if di<0 { return; }
    let doc = app.documents[di];
    if doc.state == DiskState.Current { return; }
    let narrow = pane_w < 575;
    var note = tr(app.zh_locale,"磁盘文件已更改，保存已暂停","File changed on disk. Saving paused.");
    if doc.state == DiskState.Unavailable { note = tr(app.zh_locale,"原文件已移走或不可读","File missing or unreadable"); }
    else if doc.state == DiskState.WriteError { note = tr(app.zh_locale,"保存失败，请检查权限和文件大小","Save failed. Check permissions and size."); }
    else if doc.kept { note = tr(app.zh_locale,"已保留本地编辑，可按 ⌘S 覆盖保存","Edits kept. Press ⌘S to overwrite."); }
    else if app.review_action == ACT_RELOAD_DISK { note = tr(app.zh_locale,"重新载入会丢弃本地编辑","Reloading will discard your edits."); }
    else if app.review_action == ACT_OVERWRITE_DISK { note = tr(app.zh_locale,"将用本地编辑替换磁盘版本","Your edits will replace the disk version."); }
    var strip = kgpui::div(9470).w_full().min_w(0).px(12).py(7).gap(7).bg(th.amber_bg).flex_shrink_0().overflow_hidden();
    if narrow { strip = strip.flex_col(); } else { strip = strip.flex_row().items_center(); }
    let _ = ui.container(parent,strip) { u, bar =>
        if narrow { let _ = el_nowrap(u,bar,note,FS_SMALL,th.amber,500); }
        else { let _ = el_label_grow(u,bar,note,FS_SMALL,th.amber,500); }
        let _ = u.container(bar,kgpui::div(uid()).flex_row().items_center().gap(6).flex_shrink_0()) { u2, row =>
            if doc.state == DiskState.Conflict { disk_choices(u2,row,app,th,narrow); }
            else if doc.state == DiskState.Unavailable { let _ = el_pill_btn(u2,row,tr(app.zh_locale,"重新检查","Check again"),0,th,ACT_DISK_RECHECK,false,false,24); }
            else if doc.state == DiskState.WriteError { let _ = el_pill_btn(u2,row,tr(app.zh_locale,"重试保存","Retry"),ICON_REFRESH,th,if app.editor_file_dirty { ACT_SAVE_CODE_FILE } else { 0 },false,false,24); }
        };
    };
}
