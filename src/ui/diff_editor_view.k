namespace kwrok;
import kgpui;
import math;
import std;

fn build_diff_note_composer(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, ln_num: i64, width:f32) {
    let editing=app.review.edit_id>=0;
    let zh=app.zh_locale;
    let _ = ui.container(parent, kgpui::div(uid())
        .flex_col().w(min(504.0,max(196.0,width-44))).ml(20).my(9).px(13).py(11).gap(9).rounded(R_LG).overflow_hidden()
        .bg(th.diff_note_bg).border_1().border_color(th.border).shadow_sm()) { u, nc =>
        let _ = u.container(nc, kgpui::div(uid()).flex_row().items_center().gap(6)) { u2, nh =>
            let _ = el_nowrap(u2, nh, if editing { tr(zh,"编辑批注","Edit note") } else { tr(zh,"添加批注","Add note") }, FS_SMALL, th.ink_primary, 500);
            let _ = el_badge(u2, nh, str(if app.review.note_old { "−" } else { "+" },ln_num), th.bg_search_pill, th.ink_muted);
        };
        let _ = el_editor_box(u, nc, ED_NOTE, app, th, tr(app.zh_locale, "描述希望 Agent 修改的问题...", "Describe what the agent should change on this line..."), 54, FS_SMALL, th.bg_canvas, true);
        let _ = u.container(nc, kgpui::div(uid()).flex_row().items_center().justify_end().w_full().gap(6)) { u2, nb =>
            if width>=410 { let _=el_label_grow(u2,nb,tr(zh,"⇧↵ 换行","⇧↵ New line"),11,th.ink_muted); }
            let _ = el_pill_btn(u2, nb, tr(app.zh_locale, "取消", "Cancel"), 0, th, ACT_DIFF_CANCEL_NOTE, false, false, 26, "Cancel Note");
            let _ = el_pill_btn(u2, nb, if editing { tr(zh,"保存更改 ↵","Save changes ↵") } else { tr(zh,"添加 ↵","Add ↵") }, 0, th, ACT_DIFF_SAVE_NOTE, true, false, 26, "Add Note");
        };
    };
}

fn build_diff_note_cards(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, dl:DiffLine, group:i64,width:f32) {
    let zh=app.zh_locale;
    for ni in app.diff_notes.len {
        let note = app.diff_notes[ni];
        if note.owner==app.active_worktree_id && note.id!=app.review.edit_id && review_note_matches(note,dl) {
            if note.resolved {
                let _=ui.container(parent,kgpui::div(uid()).h(30).ml(20).px(9).my(4).rounded(8).gap(7).flex_row().items_center()
                    .hover(th.bg_hover).pressed(th.bg_active).on_click(review_action(group,REVIEW_RESOLVE,ni)),tr(zh,"重新打开批注","Reopen note")) { u,row =>
                    let _=el_icon(u,row,ICON_CHECK,13,th.ready);
                    let _=el_nowrap(u,row,tr(zh,"已解决 · 重新打开","Resolved · Reopen"),12,th.ink_muted);
                };
                continue;
            }
            let _ = ui.container(parent, kgpui::div(uid())
                .flex_col().w(min(504.0,max(196.0,width-44))).ml(20).my(9).px(13).py(11).gap(7).rounded(R_LG).overflow_hidden()
                .bg(th.diff_note_bg).border_1().border_color(th.border).shadow_sm()) { u, ncard =>
                let _ = u.container(ncard, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().min_w(0).gap(8)) { u2, nh =>
                    let _ = u2.container(nh, kgpui::div(uid()).flex_row().items_center().gap(6).flex_1().min_w(0)) { u3, l =>
                        let _ = el_nowrap(u3, l, tr(zh,"批注","Note"), FS_SMALL, th.ink_primary, 600);
                        let _ = el_badge(u3, l, str(if note.removed { "−" } else { "+" },note.line_num), th.bg_search_pill, th.ink_muted);
                        if note.sent && width>320 {
                            let _ = el_badge(u3, l, tr(zh,"已发送","Sent"), th.ready_bg, th.ready);
                        }
                    };
                    let _ = u2.container(nh, kgpui::div(uid())
                        .flex_row().items_center().h(26).px(2).rounded_full().flex_shrink_0()
                        .bg(th.bg_canvas).border_1().border_color(th.border)) { u3, seg =>
                        if !note.sent {
                            let _ = el_icon_btn(u3, seg, ICON_PAPER_PLANE, th, ACT_DIFF_NOTE_SEND_BASE + ni, false, 22, 12, "Send Note");
                            let _ = u3.child(seg, kgpui::div(uid()).w(1).h(12).bg(th.border_subtle).flex_shrink_0());
                        }
                        let _=el_icon_btn(u3,seg,ICON_CHECK,th,review_action(group,REVIEW_RESOLVE,ni),false,22,12,tr(zh,"解决批注","Resolve note"));
                        let _ = el_icon_btn(u3, seg, ICON_EDIT, th, review_action(group,REVIEW_EDIT,ni), false, 22, 12, "Edit Note");
                        let _ = u3.child(seg, kgpui::div(uid()).w(1).h(12).bg(th.border_subtle).flex_shrink_0());
                        let _ = el_icon_btn(u3, seg, ICON_TRASH, th, ACT_DIFF_NOTE_DEL_BASE + ni, false, 22, 12, "Delete Note");
                    };
                };
                let _ = el_text(u, ncard, app.txt(note.body), FS_BODY, th.ink_primary, 400, false);
            };
        }
    }
}

fn build_diff_or_editor_pane(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, is_editor: bool, pane_w: f32, group: i64 = 0) {


    if is_editor {
        let rel = app.txt(app.editor_file_path);
        let di = app.editor_doc;
        let blocked = di>=0 && (app.documents[di].state==DiskState.Conflict || app.documents[di].state==DiskState.Unavailable);
        let pending = di>=0 && app.auto_save && app.documents[di].due>0;
        let pane = kgpui::div(uid())
            .flex_col().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden()
            .bg(th.editor_surface);
        let _ = ui.container(parent, pane) { u, root =>
            let _ = u.container(root, kgpui::div(uid())
                .flex_row().items_center().justify_between().w_full().h(PANE_HEADER_H).px(12).gap(8).flex_shrink_0().overflow_hidden()
                .bg(th.editor_surface).border_b_1().border_color(th.border_subtle)) { u2, hdr =>
                let _ = u2.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(6).flex_1().min_w(0)) { u3, l =>
                    let _ = el_label_grow(u3, l, if rel.len > 0 { rel } else { tr(app.zh_locale, "在右侧 Files 选择文件打开", "Select a file from Files inspector") }, FS_SMALL, th.ink_muted, 400);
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

            build_disk_banner(u,root,app,th,pane_w);
            build_find_bar(u,root,app,th,pane_w);
            if di >= 0 && app.review_doc == di && app.documents[di].state == DiskState.Conflict {
                build_disk_comparison(u,root,app,th,pane_w);
            } else {
                let ed_h = max(420.0, (max(app.editor_file_lines, app.editor_visual_lines) as f32) * (FS_MONO + 5.0) + 48.0);
                let _ = u.container(root, kgpui::div(9008).track_scroll(app.code_scroll)
                    .flex_col().flex_1().w_full().min_w(0).min_h(0).p(10).overflow_hidden()) { u2, wrap =>
                    let _ = el_editor_box(u2, wrap, ED_CODE, app, th, tr(app.zh_locale, "点击右侧 Files 中的任意源码文件即可直接编辑并 ⌘S 保存到磁盘...", "Click any source file in the right Files panel to edit live and press ⌘S to save to disk..."), ed_h, FS_MONO, th.editor_surface, false);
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
