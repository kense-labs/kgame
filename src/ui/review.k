namespace kwrok;
import kgpui;
import kgpui.desktop;
import math;
import std;

let REVIEW_OPTIONS_PANEL: i64 = 9488;

fn review_options(ui:kgpui::Elements&, parent:i64, app:AppState&, th:Theme) {
    let zh=app.zh_locale;
    let p=app.motion.cur_review_pop;
    let anchor=app.review.anchor;
    let x=clamp(anchor.x+anchor.w-232,8.0,max(8.0,app.viewport_w-240.0));
    let y=clamp(anchor.y+anchor.h+6.0,8.0,max(8.0,app.viewport_h-229.0));
    let labels=[tr(zh,"并排比较","Side by side"),tr(zh,"显示行号","Line numbers"),tr(zh,"显示空白字符","Show whitespace"),
        tr(zh,"自动换行","Word wrap"),tr(zh,"折叠未更改的行","Collapse context"),tr(zh,"刷新变更","Refresh changes")];
    let acts=[ACT_DIFF_TOGGLE_MODE,REVIEW_LINES_OPTION,REVIEW_SPACES,REVIEW_WRAP,REVIEW_COLLAPSE,ACT_GIT_REFRESH];
    let enabled=[app.diff_side_by_side,app.review.numbers,app.review.spaces,app.review.wrap,app.review.collapse,false];
    let _=ui.container(parent,kgpui::div(REVIEW_OPTIONS_PANEL).absolute().left(x).top(y-3*(1-p)).w(232).flex_col().p(6)
        .bg(th.popover).border_1().border_color(th.border).rounded(12).shadow_lg().opacity(p)
        .centered_scale(if app.reduced_motion { 1.0 } else { 0.98 + 0.02 * p }).track_pointer(),"Diff options") { u,card =>
        for i in labels.len {
            if i==5 { let _=u.child(card,kgpui::div(uid()).h(1).w_full().my(4).bg(th.border_subtle)); }
            let _=u.container(card,kgpui::div(uid()).flex_row().items_center().gap(8).h(33).w_full().px(9).rounded(8)
                .hover(th.bg_hover).pressed(th.bg_active).on_click(review_action(app.review.options,REVIEW_OPTION,acts[i])),labels[i]) { v,row =>
                let _=el_label_grow(v,row,labels[i],FS_SMALL,th.ink_primary);
                if enabled[i] || i==5 { let _=el_icon(v,row,if i==5 { ICON_REFRESH } else { ICON_CHECK },14,th.ink_secondary); }
            };
        }
    };
}

fn review_tools(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32,g:i64) {
    let zh=app.zh_locale;
    let count=app.diff_files.len;
    let all=app.review.all;
    let fi=app.active_diff_file;
    let valid=fi>=0 && fi<count;
    let path=if valid { app.txt(app.diff_files[fi].path) } else { "" };
    let compact=width<510;
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().h(38).gap(3).px(9)
        .border_b_1().border_color(th.border_subtle).flex_shrink_0().overflow_hidden()) { u,row =>
        if all && width>=610 {
            let _=el_icon_btn(u,row,ICON_SIDEBAR_LEFT,th,review_action(g,REVIEW_OPTION,REVIEW_TREE),app.review.tree,26,15,tr(zh,"切换文件树","Toggle file tree"));
        }
        let title=if all { tr(zh,"全部变更","All changes") } else if valid { path_basename(path) } else { tr(zh,"没有变更","No changes") };
        let _=u.container(row,kgpui::div(uid()).flex_row().items_center().flex_1().min_w(0).gap(7).px(4).overflow_hidden()) { v,left =>
            if !compact && !all { let _=el_icon(v,left,ICON_FILE,15,th.ink_muted); }
            let _=el_label_grow(v,left,title,FS_SMALL,th.ink_primary,600);
        };
        var pending=0;
        var outdated=0;
        for note in app.diff_notes {
            if review_candidate(app,note) { pending++; }
            if review_outdated(app,note) { outdated++; }
        }
        if outdated>0 {
            let label=if compact { str("! ",outdated) } else { str(tr(zh,"已失效 ","Outdated "),outdated) };
            let action=if app.diff_annotating_line<0 { review_action(g,REVIEW_OPTION,REVIEW_STALE) } else { 0 };
            let _=el_pill_btn(u,row,label,0,th,action,false,app.review.show_stale,26,tr(zh,"查看未参与发送的失效批注","Show outdated threads excluded from sending"));
        }
        if pending>0 {
            let send_label=if compact { str(pending) } else { str(tr(zh,"发送批注 ","Send notes "),pending) };
            let send=if app.diff_annotating_line<0 { review_action(g,REVIEW_OPTION,ACT_DIFF_SEND_ALL_NOTES) } else { 0 };
            let _=el_pill_btn(u,row,send_label,ICON_PAPER_PLANE,th,send,false,false,26,
                str(tr(zh,"选择接收人 · 未解决批注 ","Choose recipient · Open threads "),pending));
        }
        if !all && valid {
            if !compact {
                let _=el_pill_btn(u,row,tr(zh,"查看全部","View all"),0,th,review_action(g,REVIEW_OPTION,REVIEW_ALL),false,false,26);
            } else { let _=el_icon_btn(u,row,ICON_DIFF,th,review_action(g,REVIEW_OPTION,REVIEW_ALL),false,24,14,"View all changes"); }
            if app.diff_files[fi].status_code!='D' {
                let _=el_icon_btn(u,row,ICON_EDIT,th,review_action(g,REVIEW_OPEN,fi),false,25,14,tr(zh,"在编辑器中打开","Open in editor"));
            }
        }
        if all && count>REVIEW_BATCH {
            let start=app.review.batch*REVIEW_BATCH;
            let end=review_end(app);
            let _=el_icon_btn(u,row,ICON_ARROW_LEFT,th,if start>0 { review_action(g,REVIEW_OPTION,REVIEW_BACK) } else { 0 },false,22,12,"Previous files");
            let _=el_nowrap(u,row,str(start+1,"–",end," / ",count),FS_XS,th.ink_muted);
            let _=el_icon_btn(u,row,ICON_ARROW_RIGHT,th,if end<count { review_action(g,REVIEW_OPTION,REVIEW_FORWARD) } else { 0 },false,22,12,"Next files");
        } else if all && count>0 { let _=el_badge(u,row,str(count),th.bg_surface,th.ink_muted); }
        if !compact {
            let _=u.child(row,kgpui::div(uid()).w(1).h(14).mx(4).bg(th.border_subtle));
            let _=el_icon_btn(u,row,ICON_BACK,th,review_action(g,REVIEW_OPTION,REVIEW_PREV),false,24,13,"Previous change · ⇧F7");
            let _=el_icon_btn(u,row,ICON_FORWARD,th,review_action(g,REVIEW_OPTION,REVIEW_NEXT),false,24,13,"Next change · F7");
            let _=el_icon_btn(u,row,ICON_SPLIT_H,th,review_action(g,REVIEW_OPTION,ACT_DIFF_TOGGLE_MODE),app.diff_side_by_side,26,15,"Side by side");
        }
        let _=el_icon_btn(u,row,ICON_MORE_H,th,review_action(g,REVIEW_OPTION,REVIEW_OPTIONS),app.review.options==g,26,16,tr(zh,"差异选项","Diff options"),REVIEW_MENU_NODE+g);
    };
    if !all && app.diff_lines.len>DIFF_PAGE_SIZE {
        let start=app.diff_page*DIFF_PAGE_SIZE;
        let end=min(app.diff_lines.len,start+DIFF_PAGE_SIZE);
        let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().justify_end().gap(6).px(8).h(28).w_full().flex_shrink_0()) { u,row =>
            let _=el_icon_btn(u,row,ICON_ARROW_UP,th,if start>0 { review_action(g,REVIEW_OPTION,ACT_DIFF_PREV) } else { 0 },false,22,12,"Previous page");
            let _=el_nowrap(u,row,str(start+1,"–",end," / ",app.diff_lines.len),11,th.ink_muted);
            let _=el_icon_btn(u,row,ICON_ARROW_DOWN,th,if end<app.diff_lines.len { review_action(g,REVIEW_OPTION,ACT_DIFF_NEXT) } else { 0 },false,22,12,"Next page");
        };
    }
}

fn review_index(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,w:f32,g:i64) {
    let first=app.review.tree_page*CHANGE_PAGE_SIZE;
    let last=min(first+CHANGE_PAGE_SIZE,app.diff_files.len);
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w(w).h_full().min_h(0).flex_shrink_0()
        .border_r_1().border_color(th.border_subtle).bg(th.bg_background)) { u,tree =>
        let _=u.container(tree,kgpui::div(uid()).flex_row().items_center().h(38).px(10).gap(5).w_full().flex_shrink_0()) { v,head =>
            let _=el_label_grow(v,head,tr(app.zh_locale,"文件","Files"),12,th.ink_muted,500);
            if first>0 { let _=el_icon_btn(v,head,ICON_ARROW_LEFT,th,review_action(g,REVIEW_OPTION,REVIEW_INDEX_BACK),false,20,11,"Previous files"); }
            let range=if app.diff_files.len>CHANGE_PAGE_SIZE { str(first+1,"–",last) } else { str(last) };
            let _=el_nowrap(v,head,range,11,th.ink_muted);
            if last<app.diff_files.len { let _=el_icon_btn(v,head,ICON_ARROW_RIGHT,th,review_action(g,REVIEW_OPTION,REVIEW_INDEX_NEXT),false,20,11,"Next files"); }
        };
        let _=u.container(tree,kgpui::div(REVIEW_TREE_NODE+g).track_scroll().flex_col().w_full().min_h(0).flex_1().px(6).pb(12).overflow_hidden()) { v,list =>
            var previous:i64 = -1;
            for i in first..last {
                let file=app.diff_files[i];
                let path=app.txt(file.path);
                let dir=path_dirname(path);
                let nested=!str_eq(dir,".");
                if nested && (previous<0 || !str_eq(dir,path_dirname(app.txt(app.diff_files[previous].path)))) {
                    let _=v.container(list,kgpui::div(uid()).flex_row().items_center().w_full().px(7).h(30).gap(6).flex_shrink_0()) { a,r =>
                        let _=el_icon(a,r,ICON_FOLDER,14,th.ink_muted);
                        let _=el_label_grow(a,r,dir,12,th.ink_muted,500);
                    };
                }
                previous=i;
                let active=i==app.active_diff_file;
                let id=if active { REVIEW_INDEX_ROW+g } else { uid() };
                let _=v.container(list,kgpui::div(id).flex_row().items_center().h(30).w_full().min_w(0).gap(6)
                    .pl(if nested { 18.0 } else { 8.0 }).pr(8).rounded(8).flex_shrink_0()
                    .bg(if active { th.bg_active } else { rgba(0,0,0,0) }).hover(th.bg_hover).pressed(th.bg_active)
                    .on_click(review_action(g,REVIEW_FILE,i)),path) { a,row =>
                    let _=el_icon(a,row,ICON_FILE,13,th.ink_secondary);
                    let _=el_label_grow(a,row,path_basename(path),12,th.ink_primary,if active { 500 } else { 400 });
                    let del=file.status_code=='D';
                    let add=file.status_code=='?' || file.status_code=='A';
                    let _=el_nowrap(a,row,if del { "D" } else if add { "A" } else { "M" },11,if del { th.git_deleted } else if add { th.git_added } else { th.ink_muted },500);
                };
            }
        };
    };
    let _=el_divider_v(ui,parent,REVIEW_DIVIDER+g,th,app.drag_target==DragTarget.ReviewTree || (app.review.tree_focus && app.focused_group==g));
}

fn part_title(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,w:f32,g:i64,n:i64) {
    let p=app.parts[n];
    let f=app.diff_files[p.file];
    let path=app.txt(f.path);
    let zh=app.zh_locale;
    let active=p.file==app.active_diff_file;
    let untracked=f.status_code=='?';
    let scope=if untracked { tr(zh,"未跟踪","Untracked") } else if p.staged { tr(zh,"已暂存","Staged") } else { tr(zh,"未暂存","Unstaged") };
    let target=(p.image && app.review.cursor==p.start) || active && app.review.cursor<0 && (if app.review.target_part>=0 { n==app.review.target_part } else { n==0 || app.parts[n-1].file!=p.file });
    let _=ui.container(parent,kgpui::div(if target { REVIEW_TARGET+g } else { uid() }).flex_row().items_center().w_full().min_w(0).h(36).px(7)
        .gap(4).flex_shrink_0().border_b_1().border_color(th.border_subtle).bg(th.bg_surface).hover(th.bg_hover).on_click(review_action(g,REVIEW_FOLD,n)).overflow_hidden(),str(tr(zh,"折叠或展开 ","Toggle "),path)) { u,head =>
        let _=el_icon_btn(u,head,if p.folded { ICON_CHEVRON_RIGHT } else { ICON_CHEVRON_DOWN },th,review_action(g,REVIEW_FOLD,n),false,22,12,tr(zh,"折叠或展开","Fold or expand"));
        let name=if w<425 { path_basename(path) } else { path };
        let open=if f.status_code=='D' { REVIEW_DETAIL } else { REVIEW_OPEN };
        let _=u.child(head,kgpui::div(uid()).max_w(max(65.0,w*0.54)).min_w(0).h(27).px(5).rounded(6)
            .text_size(FS_SMALL).font_weight(500).text_color(th.ink_primary).text_left().truncate()
            .hover(th.bg_active).pressed(th.bg_hover).on_click(review_action(g,open,p.file)),name);
        let _=u.child(head,kgpui::div(uid()).flex_1().min_w(0));
        if w>=430 || (f.staged && f.working) {
            let _=el_nowrap(u,head,scope,11,th.ink_muted,500);
        }
        if !p.image && w>=460 && !(f.staged && f.working) {
            if f.additions>0 || (untracked && p.end>p.start) {
                let _=el_nowrap(u,head,str("+",if untracked { p.end-p.start-1 } else { f.additions }),11,th.git_added,500);
            }
            if f.deletions>0 { let _=el_nowrap(u,head,str("−",f.deletions),11,th.git_deleted,500); }
        }
        if app.review.all && p.end-p.start>REVIEW_LINES {
            let _=el_icon_btn(u,head,ICON_ARROW_UP,th,if p.page>0 { review_action(g,REVIEW_UP,n) } else { 0 },false,20,11,"Previous lines");
            let _=el_nowrap(u,head,str(p.page+1,"/",(p.end-p.start+REVIEW_LINES-1)/REVIEW_LINES),11,th.ink_muted);
            let _=el_icon_btn(u,head,ICON_ARROW_DOWN,th,if p.start+(p.page+1)*REVIEW_LINES<p.end { review_action(g,REVIEW_DOWN,n) } else { 0 },false,20,11,"Next lines");
        }
        if f.status_code!='D' {
            if web_html(path) && document_path_ok(active_worktree_dir(app),path) {
                let _=el_icon_btn(u,head,ICON_BROWSER,th,review_action(g,REVIEW_PREVIEW,p.file),false,24,14,tr(zh,"在右侧预览网页","Preview HTML on right"));
            }
        }
        if app.review.all {
            let _=el_icon_btn(u,head,ICON_EXPAND,th,review_action(g,REVIEW_DETAIL,p.file),false,24,14,tr(zh,"单独查看差异","View file diff"));
        }
    };
}

// Build the displayed text without modifying patch bytes or line numbers.
// Tabs use four-column stops. Keep grapheme clusters intact across soft wraps.
fn review_text_rows(raw:const u8[:],spaces:bool,cols:i64,shown:u8[>..<]&,rows:i64[>..<]&) -> i64 {
    rows.push(0);
    var x:i64=0;
    var longest:i64=0;
    var boundary=0;
    var boundary_x=0;
    var at:i64=0;
    while at<raw.len {
        let start=at;
        let b=raw[at];
        at=if b<128 && (at+1==raw.len || raw[at+1]<128) { at+1 } else { kgpui::next_grapheme(raw,at) };
        let cells=if b=='\t' { 4-x%4 } else if b>=0xe0 { 2 } else { 1 };
        if x>0 && cols>0 && x+cells>cols {
            if boundary>rows[rows.len-1] && boundary_x>=cols/2 && x-boundary_x+cells<=cols {
                rows.push(boundary);
                x-=boundary_x;
            } else {
                rows.push(shown.len);
                x=0;
            }
            boundary=0;
        }
        if b=='\t' {
            shown.append(if spaces { "→" } else { " " });
            for j in 1..cells { shown.push(' '); }
        } else if b==' ' && spaces { shown.append("·"); }
        else if b=='\r' { if spaces { shown.append("␍"); } }
        else { shown.append(raw[start..at]); }
        x+=cells;
        if b==' ' || b=='\t' || b==',' || b=='/' { boundary=shown.len; boundary_x=x; }
        longest=max(longest,x);
    }
    rows.push(shown.len);
    longest
}

let PAINT_REVIEW:i64=14;
fn paint_review_text(app:AppState&,book:FontBook&,scene:kgpui::Scene&,mask:kgpui::Rect,box:kgpui::Rect,slot:PaintSlot) {
    let raw=paint_strings[slot.text_start..slot.text_start+slot.text_len];
    if raw.len==0 || slot.a<0 || slot.a>=app.diff_files.len { return; }
    let first=scene.commands.len;
    var colors:u8[>..<]=[];
    if !app.review.spaces && raw.len<=16384 { token_styles(raw,grammar_for(app.txt(app.diff_files[slot.a].path)),colors); }
    var at=0;
    var x=box.x;
    var shaped=kgpui::LabelLayout { .. };
    while at<raw.len && x<mask.x+mask.w {
        let start=at;
        let tone=if colors.len>at { colors[at] } else { 0 as u8 };
        while at<raw.len && at-start<1024 && (colors.len<=at || colors[at]==tone) {
            at=if raw[at]<128 && (at+1>=raw.len || raw[at+1]<128) { at+1 } else { kgpui::next_grapheme(raw,at) };
        }
        let part=raw[start..at];
        if !shaped.layout_weighted(book.mono_faces,part,12,0) { continue; }
        if x+shaped.width>=mask.x {
            scene.label(mask,kgpui::Rect {x,box.y,shaped.width+4,21},token_color(tone,app.dark_mode,slot.color.ink),part,12,true);
        }
        x+=shaped.width;
    }
    for i in first..scene.commands.len { scene.commands[i].monospace=true; }
}

fn review_number(ui:kgpui::Elements&,parent:i64,th:Theme,n:i64,active:bool,action:i64=0,old:bool=false) {
    var el=kgpui::div(if action>0 { action } else { uid() }).w(34).h(21).flex_row().justify_end().items_center().flex_shrink_0();
    if action>0 { el=el.rounded(4).hover(th.bg_hover).on_click(action); }
    let label:u8[>..]=if action>0 { str(if old { "Original " } else { "Line " },n) } else { "" };
    let _=ui.container(parent,el,label) { u,cell =>
        if n>0 { let _=el_nowrap(u,cell,str(n),11,if active { th.codex_accent } else { th.ink_muted },if active { 600 } else { 400 }); }
    };
}

fn review_cell_line(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,w:f32,g:i64,i:i64,side:i64) {
    let split=side!=0;
    if i<0 { let _=ui.child(parent,kgpui::div(uid()).min_w(0).flex_1().px(6).bg(th.bg_surface)); return; }
    let dl=app.diff_lines[i];
    let add=dl.kind==DiffLineKind.Added;
    let del=dl.kind==DiffLineKind.Removed;
    let both=!split && dl.kind==DiffLineKind.Context;
    let old=side<0 || del;
    let slot=if both { 2 } else if old { 1 } else { 0 };
    let action=review_row_action(app,g,i,slot);
    let note=review_row_action(app,g,i,slot,true);
    let chosen=review_selected(app,g,i) && (!split || app.review.selection.anchor.removed==old);
    let draft=app.diff_annotating_line>=0 && app.review.draft_group==g && review_note_covers(app.review.draft,dl) &&
        (!split || app.review.draft.removed==old);
    let selected=if app.diff_annotating_line>=0 { draft } else { chosen };
    let left=if draft { app.review.draft.removed } else { app.review.selection.anchor.removed };
    var pinned=false;
    for n in app.diff_notes {
        if !n.resolved && (!split || n.removed==old) && review_note_covers(n,dl) && review_file_matches(app,n) { pinned=true; break; }
    }
    let base=if add { th.diff_add_bg } else if del { th.diff_del_bg } else { th.editor_surface };
    let bg=if selected { lerp_rgba(base,th.codex_accent,if th.dark { 0.22 } else { 0.15 }) } else { base };
    let ink=if add { th.git_added } else if del { th.git_deleted } else { th.ink_muted };

    let gutter:f32=if app.review.numbers { if split { 39.0 } else { 78.0 } } else { 0.0 };
    let usable=max(38.0,w-43.0-gutter);
    let raw=diff_text(app,dl.text);
    // A minified multi-megabyte line must not allocate millions of nodes.
    let wrap=app.review.wrap && raw.len<=16384;
    let cols=if wrap { max(4,(usable/7.45) as! i64) } else { 0 };
    var shown:u8[>..<]=[];
    var rows:i64[>..<]=[];
    let longest=review_text_rows(raw,app.review.spaces,cols,shown,rows);
    let size=if wrap { usable } else { max(usable,longest*7.6+6) };
    let height:f32=(rows.len-1)*21;
    let label=str(if old || (both && selected && left) { "Original " } else { "Line " },review_number_on(dl,old || (both && selected && left)));
    var cell=kgpui::div(action).flex_row().items_start().min_w(0).flex_1().gap(5).px(6).overflow_hidden()
        .bg(bg).hover(lerp_rgba(bg,th.ink_primary,0.05)).pressed(lerp_rgba(bg,th.codex_accent,0.12)).on_click(action).aria_selected(selected);
    if selected || (i==app.review.cursor && !review_selection_current(app,g) && app.diff_annotating_line<0) {
        cell=cell.pl(4).border_l_2().border_color(th.codex_accent);
    } else if pinned {
        cell=cell.pl(4).border_l_2().border_color(th.codex_accent_border);
    } else if add {
        cell=cell.pl(4).border_l_2().border_color(c_rgba(0x41b45d, 0.65));
    } else if del {
        cell=cell.pl(4).border_l_2().border_color(c_rgba(0xdf4047, 0.65));
    }
    let _=ui.container(parent,cell,label) { u,box =>
        if app.review.numbers {
            if side<=0 { review_number(u,box,th,dl.old_line,selected && left,if both { review_row_action(app,g,i,1) } else { 0 },true); }
            if side>=0 { review_number(u,box,th,dl.new_line,selected && !left,if both { review_row_action(app,g,i,0) } else { 0 }); }
        }
        let button=u.child(box,kgpui::div(note).w(18).h(21).flex_shrink_0().on_click(note).accessible(kgpui::Role.Button));
        let multi_sel=chosen && review_last(app.review.selection.anchor)>app.review.selection.anchor.line_num;
        let target:u8[>..]=if multi_sel { review_range_label(app.review.selection.anchor) } else { str(label) };
        let _=u.aria_label(button,str(tr(app.zh_locale,"添加批注 · ","Add note · "),target));
        let _=paint_index.insert(note,paint_slots.len);
        paint_slots.push(PaintSlot {note,PAINT_GUTTER,note,action,if add { 1 } else if del { -1 } else { 0 },0,ink,th.codex_accent,0,0});
        var clip=kgpui::div(uid()).flex_row().flex_1().min_w(0).h(height).overflow_hidden();
        if !wrap && size>usable+1 { clip=clip.track_scroll(); }
        let _=u.container(box,clip) { v,viewport =>
            let _=v.container(viewport,kgpui::div(uid()).flex_col().w(size).h(height).flex_shrink_0()) { a,lines =>
                for r in 0..rows.len-1 {
                    let id=uid();
                    let _=a.child(lines,kgpui::div(id).w_full().h(21).flex_shrink_0());
                    let start,len=paint_push_str(shown[rows[r]..rows[r+1]]);
                    let _=paint_index.insert(id,paint_slots.len);
                    paint_slots.push(PaintSlot {node_id:id,kind:PAINT_REVIEW,a:dl.file_idx,b:0,val:0,val2:0,
                        color:if add || del { th.ink_primary } else { th.ink_secondary },color2:ink,text_start:start,text_len:len});
                }
            };
        };
    };
}

fn review_notes(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,w:f32,g:i64,i:i64) {
    if i<0 { return; }
    let dl=app.diff_lines[i];
    if review_draft_matches(app,dl,g) && app.review.edit_id<0 && app.review.reply_id<0 {
        build_diff_note_composer(ui,parent,app,th,w);
    }
    if app.diff_notes.len>0 { build_diff_note_cards(ui,parent,app,th,dl,g,w); }
}

fn review_pair(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,w:f32,g:i64,a:i64,b:i64,split:bool) {
    let target=app.review.cursor>=0 && (app.review.cursor==a || app.review.cursor==b);
    let _=ui.container(parent,kgpui::div(if target { REVIEW_TARGET+g } else { uid() }).flex_row().w_full().min_w(0).min_h(21).flex_shrink_0()) { u,row =>
        if split {
            review_cell_line(u,row,app,th,(w-1)*0.5,g,a,-1);
            let _=u.child(row,kgpui::div(uid()).w(1).bg(th.border_subtle).flex_shrink_0());
            review_cell_line(u,row,app,th,(w-1)*0.5,g,b,1);
        } else { review_cell_line(u,row,app,th,w,g,a,0); }
    };
    review_notes(ui,parent,app,th,w,g,a);
    if b!=a { review_notes(ui,parent,app,th,w,g,b); }
}

fn review_rows(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,w:f32,g:i64,first:i64,last:i64) {
    let split=app.diff_side_by_side && w>=540;
    var i=first;
    while i<last {
        let line=app.diff_lines[i];
        if line.kind==DiffLineKind.HunkHeader {
            let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().h(26).px(14).gap(8).flex_shrink_0()
                .bg(th.bg_background)) { u,row =>
                let _=el_label_grow(u,row,diff_text(app,line.text),11,th.ink_muted,500);
            };
            i++;
            continue;
        }
        if app.review.collapse && line.kind==DiffLineKind.Context {
            var end=i;
            while end<last && app.diff_lines[end].kind==DiffLineKind.Context { end++; }
            var pinned=false;
            for j in i..end {
                if review_selected(app,g,j) || review_draft_matches(app,app.diff_lines[j],g) { pinned=true; }
                for note in app.diff_notes {
                    if review_note_covers(note,app.diff_lines[j]) && review_file_matches(app,note) { pinned=true; break; }
                }
                if pinned { break; }
            }
            if end-i>=3 && (!pinned || app.review.expanded==i) {
                let expanded=app.review.expanded==i;
                let msg=if expanded { str(tr(app.zh_locale,"折叠上下文","Hide context")) } else { str(end-i,tr(app.zh_locale," 行未更改"," unchanged lines")) };
                let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().items_center().gap(8).h(24).px(15)
                    .flex_shrink_0().hover(th.bg_hover).pressed(th.bg_active).on_click(review_action(g,REVIEW_CONTEXT,i)),msg) { u,row =>
                    let _=el_icon(u,row,if expanded { ICON_COLLAPSE } else { ICON_EXPAND },12,th.ink_muted);
                    let _=el_nowrap(u,row,msg,11,th.ink_muted);
                };
                if !expanded { i=end; continue; }
            }
            for j in i..end { review_pair(ui,parent,app,th,w,g,j,j,split); }
            i=end;
            continue;
        }
        if split && (line.kind==DiffLineKind.Added || line.kind==DiffLineKind.Removed) {
            let top=i;
            while i<last && app.diff_lines[i].kind==DiffLineKind.Removed { i++; }
            let mid=i;
            while i<last && app.diff_lines[i].kind==DiffLineKind.Added { i++; }
            for j in 0..max(mid-top,i-mid) {
                review_pair(ui,parent,app,th,w,g,if top+j<mid { top+j } else { -1 },if mid+j<i { mid+j } else { -1 },true);
            }
        } else {
            review_pair(ui,parent,app,th,w,g,i,i,split);
            i++;
        }
    }
}

fn build_review(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,w:f32,g:i64) {
    let zh=app.zh_locale;
    let all=app.review.all;
    let tree=all && app.review.tree && w>=610;
    let tree_w=if tree { min(app.review.tree_width,w-350.0) } else { 0.0 };
    let body_w=w-(if tree { tree_w+5.0 } else { 0.0 });
    chat_begin(REVIEW_CHAT_LANE);
    let _=ui.container(parent,kgpui::div(uid()).flex_col().flex_1().w_full().min_w(0).min_h(0).overflow_hidden().bg(th.editor_surface)) { u,root =>
        review_tools(u,root,app,th,w,g);
        let _=u.container(root,kgpui::div(uid()).flex_row().flex_1().w_full().min_w(0).min_h(0).overflow_hidden()) { v,pane =>
            if tree { review_index(v,pane,app,th,tree_w,g); }
            let _=v.container(pane,kgpui::div(review_scroll(g)).track_scroll().flex_col().flex_1().h_full().min_w(0).min_h(0)
                .pb(32).overflow_hidden()) { a,body =>
                build_stale_review_cards(a,body,app,th,g,body_w);
                if app.parts.len==0 && app.review.owner<0 {
                    let _=a.container(body,kgpui::div(uid()).flex_col().w_full().py(56).gap(12).items_center()) { b,empty =>
                        let _=el_icon(b,empty,ICON_DIFF,22,th.ink_muted);
                        let _=el_nowrap(b,empty,if app.diff_files.len==0 { tr(zh,"当前工作树没有变更","Working tree is clean") } else { tr(zh,"没有文本差异","No text diff") },13,th.ink_muted);
                    };
                }
                for n in app.parts.len {
                    let part=app.parts[n];
                    let first=if all { part.start+part.page*REVIEW_LINES } else { max(part.start,app.diff_page*DIFF_PAGE_SIZE) };
                    let last=if all { min(part.end,first+REVIEW_LINES) } else { min(part.end,(app.diff_page+1)*DIFF_PAGE_SIZE) };
                    if !all && (first>last || (first==last && part.start!=part.end)) { continue; }
                    if all || app.parts.len>1 {
                        if n>0 { let _=a.child(body,kgpui::div(uid()).h(12).flex_shrink_0()); }
                        part_title(a,body,app,th,body_w,g,n);
                        if part.folded { continue; }
                    }
                    if part.image {
                        review_photo(a,body,app,th,body_w,g,n);
                    } else if first>=last {
                        let _=a.container(body,kgpui::div(uid()).h(48).px(18).w_full().justify_center().flex_shrink_0()) { b,row =>
                            let _=el_label_grow(b,row,if part.failed { tr(zh,"补丁读取失败或过大","Patch unavailable or too large") } else { tr(zh,"没有可预览的文本差异","No text changes to display") },12,th.ink_muted);
                        };
                    } else { review_rows(a,body,app,th,body_w,g,first,last); }
                }
                if app.review.owner>=0 {
                    let _=a.container(body,kgpui::div(uid()).h(42).px(16).flex_row().gap(9).w_full().items_center().flex_shrink_0()) { b,row =>
                        let _=el_spinner(b,row,14,th.ink_muted);
                        let _=el_nowrap(b,row,tr(zh,"正在读取变更…","Loading changes…"),12,th.ink_muted);
                    };
                }
            };
        };
        if app.diff_annotating_line<0 && review_selection_current(app,g) {
            build_review_selection_bar(u,root,app,th,w,g);
        }
    };
    chat_end(REVIEW_CHAT_LANE);
}
