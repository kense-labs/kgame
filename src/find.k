namespace kwrok;
import kgpui;
import std;
import math;

let ACT_FIND: i64 = 560;
let ACT_FIND_NEXT: i64 = 561;
let ACT_FIND_PREV: i64 = 562;
let ACT_FIND_CASE: i64 = 563;
let ACT_FIND_REPLACE: i64 = 564;
let ACT_REPLACE_ONE: i64 = 565;
let ACT_REPLACE_ALL: i64 = 566;
let ACT_FIND_CLOSE: i64 = 567;
let ACT_FIND_EXPAND: i64 = 568;

fn fold_byte(b: u8, exact: bool) -> u8 {
    if !exact && b >= 'A' && b <= 'Z' { return b+32; }
    b
}
fn find_is_active(app: AppState&) -> bool {
    app.find_doc >= 0 && app.editor_doc == app.find_doc && app.review_doc < 0
}
fn close_find(app: AppState&) {
    app.find_doc = -1;
    app.find_index = -1;
    app.matches.clear();
    if app.active_editor_id == ED_FIND || app.active_editor_id == ED_REPLACE { app.active_editor_id = ED_CODE; }
}
fn show_match(app: AppState&, index: i64) {
    let count = app.matches.len;
    if count == 0 { app.find_index = -1; return; }
    app.find_index = (index+count)%count;
    let m = app.matches[app.find_index];
    let _ = ed_code.select_range(m.start,m.start+m.len);
    app.editor_reveal = true;
}

// Search bytes in linear time, then accept only whole graphemes. Spans use
// KGPUI indices, so replacing a match cannot split an emoji or a combining mark.
fn refresh_find(app: AppState&, from: i64, select: bool = true) {
    app.matches.clear();
    app.find_index = -1;
    app.find_revision = ed_find.revision;
    app.find_content = ed_code.revision;
    if !find_is_active(app) || ed_find.composing || ed_code.composing { return; }
    let q = ed_find.text[..];
    if q.len==0 || q.len>ed_code.text.len { return; }
    let exact = app.find_exact;
    var prefix: i64[>..<] = [];
    prefix.resize(q.len,0);
    var n = 0;
    for i in 1..q.len {
        let b = fold_byte(q[i],exact);
        while n>0 && fold_byte(q[n],exact)!=b { n = prefix[n-1]; }
        if fold_byte(q[n],exact)==b { n++; }
        prefix[i] = n;
    }
    n=0;
    var first = 0;
    var pick = -1;
    for i in ed_code.text.len {
        let b = fold_byte(ed_code.text[i],exact);
        while n>0 && fold_byte(q[n],exact)!=b { n = prefix[n-1]; }
        if fold_byte(q[n],exact)==b { n++; }
        if n<q.len { continue; }
        let start = i+1-q.len;
        while first+1<ed_code.boundaries.len && ed_code.boundaries[first]<start { first++; }
        if ed_code.boundaries[first]==start {
            var last = first+1;
            while last<ed_code.boundaries.len && ed_code.boundaries[last]<i+1 { last++; }
            if last<ed_code.boundaries.len && ed_code.boundaries[last]==i+1 {
                if pick<0 && first>=from { pick=app.matches.len; }
                app.matches.push(Span { first,last-first });
                n=0;
                continue;
            }
        }
        n=prefix[n-1];
    }
    if select { show_match(app,max(0,pick)); }
}

// Changes in the document should refresh highlights without moving the
// insertion point. Only an explicit search or navigation selects a result.
fn sync_matches(app: AppState&) {
    if app.find_revision!=ed_find.revision { refresh_find(app,0); }
    else if app.find_content!=ed_code.revision { refresh_find(app,0,false); }
    if app.find_index>=0 {
        let m=app.matches[app.find_index];
        let s=ed_code.selection;
        if min(s.anchor,s.cursor)!=m.start || max(s.anchor,s.cursor)!=m.start+m.len { app.find_index=-1; }
    }
}

fn next_from_cursor(app: AppState&, reverse: bool) -> i64 {
    var lo=0;
    var hi=app.matches.len;
    while lo<hi {
        let mid=lo+(hi-lo)/2;
        if app.matches[mid].start<ed_code.selection.cursor { lo=mid+1; } else { hi=mid; }
    }
    if reverse { return lo-1; }
    lo
}

fn find_action(app: AppState&, act: i64, now: i64) -> bool {
    let ti = find_tab_idx(app,active_tab_id_for_group(app,app.focused_group));
    if app.top_view!=TopView.Workspace || app.create_modal_open || app.palette_open || app.floating_terminal_open { return false; }
    let apps_code = app.apps_panel_open && app.apps_tab == AppsTab.Files && app.editor_doc >= 0 && app.editor_doc < app.documents.len && !is_photo(app, app.editor_doc);
    if !apps_code && (ti<0 || app.tabs[ti].kind!=PaneKind.Editor || app.tabs[ti].file_idx!=app.editor_doc) {
        if act==ACT_FIND { picker_open(app,Picker.Files); return true; }
        return false;
    }
    if app.review_doc>=0 || ed_code.composing { return false; }
    if act == ACT_FIND || act == ACT_FIND_REPLACE {
        if apps_code { app.apps_compact_list = false; }
        if apps_code && markdown_current(app) { app.markdown.preview=false; }
        let left = min(ed_code.selection.anchor,ed_code.selection.cursor);
        let right = max(ed_code.selection.anchor,ed_code.selection.cursor);
        if right>left && right-left<=256 {
            let selection = ed_code.text[ed_code.boundaries[left]..ed_code.boundaries[right]];
            if !str_contains_ci(selection,"\n") { editor_set_one(ed_find,selection); }
        }
        app.find_doc=app.editor_doc;
        app.show_replace = act==ACT_FIND_REPLACE;
        app.active_editor_id = ED_FIND;
        let _ = ed_find.select_range(0,ed_find.boundaries.len-1);
        refresh_find(app,left);
        return true;
    }
    if !find_is_active(app) { return false; }
    if act == ACT_FIND_CLOSE { close_find(app); return true; }
    if act == ACT_FIND_EXPAND {
        app.show_replace = !app.show_replace;
        app.active_editor_id = if app.show_replace { ED_REPLACE } else { ED_FIND };
        return true;
    }
    if ed_find.composing || ed_replace.composing { return false; }
    if act == ACT_FIND_CASE { app.find_exact = !app.find_exact; refresh_find(app,0); return true; }
    sync_matches(app);
    if app.matches.len==0 { return true; }
    if act==ACT_FIND_NEXT || act==ACT_FIND_PREV {
        let reverse = act==ACT_FIND_PREV;
        if app.find_index<0 { show_match(app,next_from_cursor(app,reverse)); }
        else { show_match(app,app.find_index+(if reverse { -1 } else { 1 })); }
        return true;
    }
    if !app.show_replace { return false; }
    if act==ACT_REPLACE_ONE && app.find_index<0 {
        show_match(app,next_from_cursor(app,false));
        return true;
    }
    let start_at = if app.find_index>=0 { app.matches[app.find_index].start } else { ed_code.selection.cursor };
    let all = act==ACT_REPLACE_ALL;
    if !all && act!=ACT_REPLACE_ONE { return false; }
    let count = if all { app.matches.len } else { 1 };
    let size = ed_code.text.len + (ed_replace.text.len-ed_find.text.len)*count;
    if size>4194304 {
        show_toast(app,tr(app.zh_locale,"替换后的文件将超过 4 MiB","Replacement would exceed 4 MiB"),true,now);
        return true;
    }
    if all {
        var changed: u8[>..] = [];
        var start = 0;
        for m in app.matches {
            changed.append(ed_code.text[start..ed_code.boundaries[m.start]]);
            changed.append(ed_replace.text);
            start=ed_code.boundaries[m.start+m.len];
        }
        changed.append(ed_code.text[start..]);
        if !ed_code.replace_range(0,ed_code.boundaries.len-1,changed) { return false; }
        let caret = min(start_at,ed_code.boundaries.len-1);
        let _ = ed_code.select_range(caret,caret);
        show_toast(app,str(tr(app.zh_locale,"已替换 ","Replaced "),count,tr(app.zh_locale," 处匹配"," matches")),false,now);
    } else {
        let selected=app.matches[app.find_index];
        if !ed_code.replace_range(selected.start,selected.start+selected.len,ed_replace.text) { return false; }
    }
    code_changed(app);
    refresh_find(app,ed_code.selection.cursor);
    app.active_editor_id = ED_REPLACE;
    true
}

fn build_find_bar(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, pane_w: f32) {
    if !find_is_active(app) { return; }
    sync_matches(app);
    let has = app.matches.len>0;
    let _ = ui.container(parent,kgpui::div(9472).flex_col().w_full().min_w(0).px(9).py(6).gap(5).bg(th.bg_surface).border_b_1().border_color(th.border_subtle).flex_shrink_0()) { u, bar =>
        let _ = u.container(bar,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(4)) { u2, row =>
            let _ = el_icon_btn(u2,row,if app.show_replace { ICON_CHEVRON_DOWN } else { ICON_CHEVRON_RIGHT },th,ACT_FIND_EXPAND,false,22,12,"Toggle Replace");
            let _ = u2.container(row,kgpui::div(uid()).flex_1().min_w(0)) { u3, input =>
                let _ = el_editor_box(u3,input,ED_FIND,app,th,tr(app.zh_locale,"查找","Find"),28,FS_SMALL,th.bg_background);
            };
            let _ = u2.container(row,kgpui::div(uid()).flex_row().items_center().justify_center().w(26).h(24).rounded(6)
                .bg(if app.find_exact { th.bg_active } else { th.bg_surface }).hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_FIND_CASE),"Match Case") { u3, aa =>
                let _ = el_nowrap(u3,aa,"Aa",FS_SMALL,if app.find_exact { th.codex_accent } else { th.ink_muted },500);
            };
            if ed_find.text.len > 0 {
                let count_txt = if has { str(if app.find_index >= 0 { app.find_index + 1 } else { 0 }, "/", app.matches.len) } else { str(tr(app.zh_locale, "无结果", "No match")) };
                let _ = el_nowrap(u2,row,count_txt,FS_XS,if !has { th.danger } else { th.ink_muted });
            }
            let _ = el_icon_btn(u2,row,ICON_ARROW_UP,th,if has { ACT_FIND_PREV } else { 0 },false,22,12,"Previous Match");
            let _ = el_icon_btn(u2,row,ICON_ARROW_DOWN,th,if has { ACT_FIND_NEXT } else { 0 },false,22,12,"Next Match");
            let _ = el_icon_btn(u2,row,ICON_CLOSE,th,ACT_FIND_CLOSE,false,22,12,"Close Find");
        };
        if app.show_replace {
            let _ = u.container(bar,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(6).pl(26)) { u2, row =>
                let _ = u2.container(row,kgpui::div(uid()).flex_1().min_w(0)) { u3, input =>
                    let _ = el_editor_box(u3,input,ED_REPLACE,app,th,tr(app.zh_locale,"替换为","Replace with"),28,FS_SMALL,th.bg_background);
                };
                let _ = el_pill_btn(u2,row,tr(app.zh_locale,"替换","Replace"),0,th,if has { ACT_REPLACE_ONE } else { 0 },false,false,24);
                let _ = el_pill_btn(u2,row,tr(app.zh_locale,"全部","All"),0,th,if has { ACT_REPLACE_ALL } else { 0 },false,false,24,"Replace All");
            };
        }
    };
}

fn paint_matches(scene: kgpui::Scene&, mask: kgpui::Rect, box: kgpui::Rect, tl: kgpui::TextLayout&,
                 ln: kgpui::TextLine, matches: const Span[:], current: i64, color: kgpui::Color) {
    var lo=0;
    var hi=matches.len;
    while lo<hi {
        let mid=lo+(hi-lo)/2;
        if matches[mid].start+matches[mid].len<=ln.start { lo=mid+1; } else { hi=mid; }
    }
    while lo<matches.len && matches[lo].start<ln.end {
        let m=matches[lo];
        let x=tl.line_x(ln,m.start);
        let end=tl.line_x(ln,m.start+m.len);
        if end>x && mask.w>0 && mask.h>0 {
            scene.draw(mask,kgpui::Rect {box.x+x,box.y,end-x,box.h},color,kgpui::Paint.Fill { 3 });
            scene.commands[scene.commands.len-1].opacity = if lo==current { 0.30 } else { 0.18 };
        }
        lo++;
    }
}
