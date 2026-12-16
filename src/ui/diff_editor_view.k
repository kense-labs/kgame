namespace kgame;
import kgpui;
import math;
import std;

fn review_range_label(note:DiffNote) -> u8[>..] {
    let mark=if note.removed { "−" } else { "+" };
    let end=review_last(note);
    if end>note.line_num { str(mark,note.line_num,"–",end) } else { str(mark,note.line_num) }
}
fn review_scope_label(app:AppState&,note:DiffNote) -> const u8[:] {
    if note.staged { return tr(app.zh_locale,"已暂存","Staged"); }
    if review_file_matches(app,note) && app.diff_files[note.file_idx].status_code=='?' { return tr(app.zh_locale,"未跟踪","Untracked"); }
    tr(app.zh_locale,"未暂存","Unstaged")
}
fn build_review_selection_bar(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,w:f32,g:i64) {
    let zh=app.zh_locale;
    let anchor=app.review.selection.anchor;
    let _=ui.container(parent,kgpui::div(uid()).w_full().h(34).px(9).gap(5).flex_row().items_center().flex_shrink_0()
        .bg(th.bg_surface).border_t_1().border_color(th.border_subtle).overflow_hidden()) { u,row =>
        let _=el_badge(u,row,review_range_label(anchor),th.codex_accent_soft,th.codex_accent);
        let desc=if w<490 { str(review_scope_label(app,anchor)) } else {
            str(review_scope_label(app,anchor)," · ",review_last(anchor)-anchor.line_num+1,tr(zh," 行  ·  ⇧ 扩选"," lines  ·  Shift to extend"))
        };
        let _=el_label_grow(u,row,desc,12,th.ink_muted);
        let _=el_pill_btn(u,row,"↑",0,th,review_range_action(app,g,RANGE_UP),false,false,23,tr(zh,"向上扩选 · ⇧↑","Extend up · ⇧↑"));
        let _=el_pill_btn(u,row,"↓",0,th,review_range_action(app,g,RANGE_DOWN),false,false,23,tr(zh,"向下扩选 · ⇧↓","Extend down · ⇧↓"));
        let _=el_pill_btn(u,row,tr(zh,"批注 C","Note C"),if w>400 { ICON_MSG_SQUARE } else { 0 },th,review_range_action(app,g,RANGE_ADD),false,false,24,tr(zh,"为选区添加批注","Comment on selection"));
        let _=el_icon_btn(u,row,ICON_CLOSE,th,review_range_action(app,g,RANGE_CLEAR),false,22,12,tr(zh,"清除选区","Clear selection"));
    };
}

// Align the card with the annotated side; use the full width when the diff
// itself falls back to unified mode. The action strip stays visible at 316pt.
fn review_card_geometry(app:AppState&,note:DiffNote,width:f32) -> f32,f32 {
    let split=app.diff_side_by_side && width>=540;
    let column=if split { (width-1)*0.5 } else { width };
    let inset:f32=if column<400 { 9 } else { 16 };
    let x=if split && !note.removed { column+1+inset } else { inset };
    return x,min(608.0,max(1.0,column-2*inset));
}
fn review_card_shell(x:f32,w:f32,th:Theme,active:bool) -> kgpui::Element {
    kgpui::div(uid()).flex_col().flex_shrink_0().min_w(0).w(w).ml(x).my(7).px(12).py(10).gap(7)
        .rounded(RADIUS_LG).bg(th.diff_note_bg).border_1().border_color(if active { th.border_strong } else { th.border }).overflow_hidden()
}
fn review_note_input(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,w:f32) {
    let zh=app.zh_locale;
    let editing=app.review.edit_id>=0;
    let reply=app.review.reply_id>=0;
    let valid=trim_slice(ed_note.text).len>0 && !ed_note.composing;
    let placeholder=if reply { tr(zh,"回复这条批注…","Reply to this thread…") } else { tr(zh,"说明需要修改的地方…","Describe the change you want…") };
    var lines=1;
    for c in ed_note.text { if c=='\n' { lines++; } }
    let h:f32=clamp(lines,2,6)*20+14;
    let _=el_editor_box(ui,parent,ED_NOTE,app,th,placeholder,h,15,th.bg_canvas,true);
    let _=ui.container(parent,kgpui::div(uid()).w_full().min_w(0).flex_row().items_center().justify_end().gap(6)) { u,row =>
        if w>=360 { let _=el_label_grow(u,row,tr(zh,"仅本地保存  ·  ⇧↵ 换行","Local only  ·  ⇧↵ New line"),11,th.ink_muted); }
        let cancel=review_draft_action(app,false);
        let save=if valid { review_draft_action(app,true) } else { 0 };
        let _=el_pill_btn(u,row,tr(zh,"取消","Cancel"),0,th,cancel,false,false,26,"Cancel Note",cancel);
        let label=if editing { tr(zh,"保存 ↵","Save ↵") } else if reply { tr(zh,"回复 ↵","Reply ↵") } else { tr(zh,"添加 ↵","Add ↵") };
        let _=el_pill_btn(u,row,label,0,th,save,valid,false,26,if reply { tr(zh,"保存回复","Save reply") } else { tr(zh,"保存批注","Save note") },save);
    };
}
fn build_diff_note_composer(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let note=app.review.draft;
    let x,w=review_card_geometry(app,note,width);
    let _=ui.container(parent,review_card_shell(x,w,th,true)) { u,box =>
        let _=u.container(box,kgpui::div(uid()).w_full().min_w(0).flex_row().items_center().gap(7)) { v,row =>
            let _=el_nowrap(v,row,tr(app.zh_locale,"添加批注","Add note"),13,th.ink_primary,500);
            let _=el_badge(v,row,review_range_label(note),th.codex_accent_soft,th.codex_accent);
            let _=el_label_grow(v,row,review_scope_label(app,note),12,th.ink_muted);
        };
        review_note_input(u,box,app,th,w);
    };
}
fn review_note_icon(ui:kgpui::Elements&,parent:i64,th:Theme,g:i64,n:DiffNote,op:i64,icon:i64,label:const u8[:]) {
    let act=review_thread_action(g,n,op);
    let _=el_icon_btn(ui,parent,icon,th,act,false,24,13,label,act);
}
fn review_note_body(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,g:i64,text:const u8[:],w:f32) {
    // Same Markdown as chat, but ChatOwner.message stays negative so links
    // and images never bind actions or load remote/local resources.
    let o=ChatOwner {group:REVIEW_CHAT_LANE,tab:active_tab_id_for_group(app,g),tree:app.active_worktree_id,
        session:-1,message:-1,kind:MsgKind.SystemNote,..};
    let _=ui.container(parent,kgpui::div(uid()).w_full().min_w(0).flex_col().flex_shrink_0()) { u,col =>
        chat_markdown(u,col,app,th,o,text,max(40.0,w-18));
    };
}
fn review_reply_body(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,g:i64,item:DiffNote,w:f32) {
    let editing=app.review.draft_group==g && app.review.edit_id==item.id;
    let _=ui.child(parent,kgpui::div(uid()).w_full().h(1).bg(th.border_subtle).flex_shrink_0());
    let _=ui.container(parent,kgpui::div(uid()).w_full().min_w(0).flex_row().items_center().gap(3)) { u,row =>
        let title=if editing { tr(app.zh_locale,"编辑回复","Edit reply") } else { tr(app.zh_locale,"回复","Reply") };
        let _=el_label_grow(u,row,title,12,th.ink_muted,500);
        if app.diff_annotating_line<0 {
            review_note_icon(u,row,th,g,item,NOTE_EDIT,ICON_EDIT,tr(app.zh_locale,"编辑回复","Edit reply"));
            review_note_icon(u,row,th,g,item,NOTE_DELETE,ICON_TRASH,tr(app.zh_locale,"删除回复","Delete reply"));
        }
    };
    if editing { review_note_input(ui,parent,app,th,w); }
    else { review_note_body(ui,parent,app,th,g,app.txt(item.body),w); }
}
fn build_diff_note_cards(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,dl:DiffLine,g:i64,width:f32) {
    let zh=app.zh_locale;
    let busy=app.diff_annotating_line>=0;
    for note in app.diff_notes {
        if !review_note_matches(note,dl) || !review_file_matches(app,note) { continue; }
        let x,w=review_card_geometry(app,note,width);
        if note.resolved {
            let act=if busy { 0 } else { review_thread_action(g,note,NOTE_RESOLVE) };
            let row=kgpui::div(if act>0 { act } else { uid() }).h(30).w(w).ml(x).px(9).my(3).gap(7).flex_row().items_center()
                .rounded(8).flex_shrink_0().hover(th.bg_hover).pressed(th.bg_active);
            let _=ui.container(parent,el_maybe_click(row,act),tr(zh,"重新打开批注","Reopen note")) { u,box =>
                let _=el_icon(u,box,ICON_CHECK,13,th.ready);
                let _=el_nowrap(u,box,review_range_label(note),12,th.ink_muted,500);
                let _=el_label_grow(u,box,tr(zh,"已解决 · 重新打开","Resolved · Reopen"),12,th.ink_muted);
            };
            continue;
        }
        let active=busy && app.review.draft_group==g && app.review.draft.id==note.id;
        let editing=active && app.review.edit_id==note.id;
        let replying=active && app.review.reply_id==note.id && app.review.edit_id<0;
        let _=ui.container(parent,review_card_shell(x,w,th,active)) { u,box =>
            let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(3)) { v,row =>
                let label=review_range_label(note);
                let locate=if busy { 0 } else { review_thread_action(g,note,NOTE_LOCATE) };
                let _=el_pill_btn(v,row,label,0,th,locate,false,true,22,str(tr(zh,"定位批注 ","Show lines "),label),locate);
                let _=el_label_grow(v,row,if editing { tr(zh,"编辑批注","Edit note") } else { review_scope_label(app,note) },12,th.ink_muted,500);
                if !busy {
                    review_note_icon(v,row,th,g,note,NOTE_RESOLVE,ICON_CHECK,tr(zh,"解决批注","Resolve note"));
                    review_note_icon(v,row,th,g,note,NOTE_EDIT,ICON_EDIT,tr(zh,"编辑批注","Edit note"));
                    review_note_icon(v,row,th,g,note,NOTE_DELETE,ICON_TRASH,tr(zh,"删除批注及回复","Delete thread"));
                }
            };
            if editing { review_note_input(u,box,app,th,w); }
            else { review_note_body(u,box,app,th,g,app.txt(note.body),w); }
            for child in app.diff_notes {
                if review_child(app,child,note) { review_reply_body(u,box,app,th,g,child,w); }
            }
            if replying {
                let _=u.child(box,kgpui::div(uid()).w_full().h(1).bg(th.border_subtle));
                review_note_input(u,box,app,th,w);
            } else if !busy {
                let _=u.container(box,kgpui::div(uid()).flex_row().items_center().gap(7).w_full().min_w(0).pt(2)) { v,row =>
                    let reply=review_thread_action(g,note,NOTE_REPLY);
                    let _=el_pill_btn(v,row,tr(zh,"回复","Reply"),ICON_MSG_SQUARE,th,reply,false,false,24,tr(zh,"回复批注","Reply to note"),reply);
                    let status=if note.sent { tr(zh,"已发送 · 待复核","Sent · Verify") } else { tr(zh,"未发送","Not sent") };
                    let _=el_label_grow(v,row,status,11,th.ink_muted);
                    review_note_icon(v,row,th,g,note,NOTE_SEND,ICON_PAPER_PLANE,tr(zh,"选择此批注的接收人","Choose recipient for thread"));
                };
            }
        };
    }
}

fn build_stale_review_cards(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,g:i64,width:f32) {
    if !app.review.show_stale { return; }
    let zh=app.zh_locale;
    for note in app.diff_notes {
        if !review_outdated(app,note) { continue; }
        let _=ui.container(parent,review_card_shell(9,min(608.0,width-18),th,false)) { u,box =>
            let _=u.container(box,kgpui::div(uid()).w_full().min_w(0).flex_row().items_center().gap(6)) { v,row =>
                let _=el_nowrap(v,row,tr(zh,"锚点失效","Outdated"),12,th.amber,500);
                let _=el_label_grow(v,row,str(app.txt(note.path)," · ",review_scope_label(app,note)," ",review_range_label(note)),12,th.ink_muted);
            };
            review_note_body(u,box,app,th,g,app.txt(note.body),width);
            for child in app.diff_notes {
                if review_child(app,child,note) {
                    review_note_body(u,box,app,th,g,str(tr(zh,"回复：","Reply: "),app.txt(child.body)),width);
                }
            }
            if app.diff_annotating_line<0 && review_repin_allowed(app,g,note) {
                let act=review_thread_action(g,note,NOTE_REPIN);
                let _=el_pill_btn(u,box,str(tr(zh,"移至所选行 ","Move to selection "),review_range_label(app.review.selection.anchor)),ICON_PIN,th,act,false,false,24,"",act);
            } else {
                let _=el_text(u,box,tr(zh,"未加入发送。可在原文件同侧重新选行。","Excluded from sending. Reselect on the same side to reattach."),12,th.ink_muted,400,false);
            }
        };
    }
}

fn build_diff_or_editor_pane(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, is_editor: bool,
                             pane_w: f32, group: i64 = 0, tree_visible:bool=false) {
    if is_editor {
        let rel = app.txt(app.editor_file_path);
        let di = app.editor_doc;
        let blocked = di>=0 && ((app.documents[di].state==DiskState.Conflict && !app.documents[di].kept) || app.documents[di].state==DiskState.Unavailable);
        let pending = di>=0 && app.auto_save && app.documents[di].due>0;
        let pane = kgpui::div(uid())
            .flex_col().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden()
            .bg(th.editor_surface);
        let _ = ui.container(parent, pane) { u, root =>
            let markdown=markdown_current(app) && app.review_doc<0;
            if markdown { markdown_toolbar(u,root,app,th,pane_w,tree_visible); }
            else {
                let _ = u.container(root, kgpui::div(uid())
                    .flex_row().items_center().justify_between().w_full().h(PANE_HEADER_H).px(12).gap(8).flex_shrink_0().overflow_hidden()
                    .bg(th.editor_surface).border_b_1().border_color(th.border_subtle)) { u2, hdr =>
                    let _ = u2.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(6).flex_1().min_w(0)) { u3, l =>
                        let _ = el_label_grow(u3, l, if rel.len > 0 { rel } else { tr(app.zh_locale, "选择文件打开", "Select a file to open") }, FS_SMALL, th.ink_muted, 400);
                        if app.editor_file_dirty && !pending && !blocked {
                            let _ = el_badge(u3, l, tr(app.zh_locale, "未保存", "Modified"), th.needs_you_bg, th.needs_you);
                        }
                    };
                    let _ = u2.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(8).flex_shrink_0()) { u3, r =>
                        if pane_w >= 440.0 && rel.len > 0 && app.editor_file_lines > 0 {
                            let _ = el_nowrap(u3, r, str(app.editor_file_lines,tr(app.zh_locale," 行 · "," lines · "),if di>=0 && app.documents[di].crlf { "CRLF" } else { "LF" }," · UTF-8"), FS_MICRO, th.ink_faint, 400);
                        }
                        if app.review_doc<0 && web_html(rel) { let _=el_icon_btn(u3,r,ICON_BROWSER,th,ACT_WEB_PREVIEW,false,23,14,"Preview saved HTML on right"); }
                        if app.review_doc<0 { let _ = el_icon_btn(u3,r,ICON_SEARCH,th,ACT_FIND,find_is_active(app),22,12,"Find in File"); }
                        let _ = el_pill_btn(u3, r, tr(app.zh_locale, "保存 ⌘S", "Save ⌘S"), ICON_CHECK, th, if app.editor_file_dirty && !blocked { ACT_SAVE_CODE_FILE } else { 0 }, app.editor_file_dirty && !blocked, false, 24, "Save File");
                    };
                };
            }
            build_disk_banner(u,root,app,th,pane_w);
            if markdown_previewing(app) {
                markdown_body(u,root,app,th,pane_w);
                return;
            }
            build_find_bar(u,root,app,th,pane_w);
            if di >= 0 && app.review_doc == di && app.documents[di].state == DiskState.Conflict {
                build_disk_comparison(u,root,app,th,pane_w);
            } else {
                let ed_h = max(420.0, (max(app.editor_file_lines, app.editor_visual_lines) as f32) * (FS_MONO + 5.0) + 48.0);
                let _ = u.container(root, kgpui::div(9008).track_scroll(app.code_scroll)
                    .flex_col().flex_1().w_full().min_w(0).min_h(0).p(10).overflow_hidden()) { u2, wrap =>
                    let _ = el_editor_box(u2, wrap, ED_CODE, app, th, tr(app.zh_locale, "点击左侧文件树中的任意源码文件即可直接编辑并 ⌘S 保存到磁盘...", "Click any source file in the file tree to edit live and press ⌘S to save to disk..."), ed_h, FS_MONO, th.editor_surface, false);
                };
            }
        };
        return;
    }

    build_review(ui,parent,app,th,pane_w,group);
}

// Only the active buffer handles IME and save actions. Each other pane has
// an independent text layout, document snapshot and scroll target.
fn build_parked_editor(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, tab: TabItem) {
    if tab.file_idx < 0 || tab.file_idx >= app.documents.len { return; }
    let doc = app.documents[tab.file_idx];
    let rows=previews[tab.group].rows.len;
    let act = ACT_SELECT_TAB_BASE + tab.id;
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().w_full().h(PANE_HEADER_H).px(12).gap(8)
        .bg(th.editor_surface).border_b_1().border_color(th.border_subtle).flex_shrink_0().on_click(act)) { u, header =>
        let _ = el_label_grow(u,header,app.txt(doc.path),FS_SMALL,th.ink_muted);
        if doc.state!=DiskState.Current { let _ = el_badge(u,header,tr(app.zh_locale,"检查磁盘","Check disk"),th.amber_bg,th.amber); }
        else if doc.dirty { let _ = el_badge(u,header,tr(app.zh_locale,"未保存","Modified"),th.needs_you_bg,th.needs_you); }
    };
    let scroll_id = 70000600 + tab.group;
    let _ = ui.container(parent,kgpui::div(scroll_id).track_scroll(kgpui::scroll_handle(scroll_id))
        .flex_col().flex_1().w_full().min_w(0).min_h(0).p(10).overflow_hidden().bg(th.editor_surface).on_click(act)) { u, wrap =>
        let id = 70000700 + tab.group;
        let _ = u.child(wrap,kgpui::div(id).w_full().min_h(max(420.0,rows*(FS_MONO+5.0)+48.0)).flex_shrink_0()
            .accessible(kgpui::Role.Button).on_click(act),"",app.txt(doc.path));
        paint_reg_editor(id,30+tab.group,FS_MONO,FS_MONO+5.0,th.ink_secondary,th.ink_faint,"",false);
    };
}
