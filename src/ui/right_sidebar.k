namespace kwrok;
import kgpui;
import std;


fn split_parent_dir(p: const u8[:]) -> const u8[:] {
    var last: i64 = -1;
    for i in 0..p.len {
        if p[i] == '/' { last = i; }
    }
    if last <= 0 { return ""; }
    p[0..last]
}

// The inspector shares the workbench tab baseline. The highlight, icon
// centres and pointer targets all use the same 28px cell and 4px gap.
let INSPECTOR_TAB:i64=86000000;
let INSPECTOR_PORT:i64=86100000;

fn inspector_hover(th:Theme) -> kgpui::Rgba {
    if th.dark { c_rgba(0xf5f5f5,20.0/255.0) } else { th.bg_hover }
}
fn inspector_pressed(th:Theme) -> kgpui::Rgba {
    if th.dark { c_rgba(0xf5f5f5,0.20) } else { c_rgba(0,0.10) }
}
fn inspector_button(th:Theme,index:i64,action:i64,side:f32) -> kgpui::Element {
    kgpui::div(INSPECTOR_TAB+index).flex_row().items_center().justify_center().w(side).h(side)
        .flex_shrink_0().rounded(6).bg(rgba(0,0,0,0)).hover(inspector_hover(th))
        .pressed(inspector_pressed(th)).focus_visible(th.focus_ring).on_click(action)
}
fn inspector_controls(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let bar=kgpui::div(uid()).flex_row().items_center().justify_between().w_full().h(TABBAR_H)
        .pl(8).pr(12).flex_shrink_0().overflow_hidden().bg(th.bg_background).border_b_1().border_color(th.strip_border);
    let _=ui.container(parent,bar) { u,tools =>
        let tabs=kgpui::div(uid()).relative().flex_row().items_center().w(124).h(TAB_PILL_H)
            .gap(4).flex_shrink_0().accessible(kgpui::Role.TabList);
        let _=u.container(tools,tabs,"Inspector tabs") { v,strip =>
            let icons=[ICON_FILES,ICON_SEARCH,ICON_BRANCH,ICON_PORTS];
            let slots=[1,2,0,3];
            let names=["Files Tab","Search Tab","Source Control Tab","Ports Tab"];
            let active=right_tab_slot_index(app.right_tab);
            let pos=if app.reduced_motion { active } else { app.motion.cur_right_tab_pos };
            let _=v.child(strip,kgpui::div(uid()).absolute().top(0).left(pos*32).w(28).h(28)
                .rounded(6).bg(th.bg_tab_active));
            for i in 0..4 {
                let current=active==i;
                let tab=inspector_button(th,i,ACT_RIGHT_TAB_BASE+slots[i],28)
                    .accessible(kgpui::Role.Tab).aria_selected(current).aria_size_of_set(4).aria_position_in_set(i+1);
                let _=v.container(strip,tab,names[i]) { w,button =>
                    let _=el_icon(w,button,icons[i],16,if current { th.accent_bg } else { th.ink_muted });
                };
            }
        };
        let _=u.container(tools,inspector_button(th,4,ACT_TOGGLE_RIGHT,28),"Toggle Right Sidebar") { v,button =>
            let _=el_icon(v,button,ICON_SIDEBAR_RIGHT,16,th.ink_muted);
        };
    };
}

// A refresh stays reachable when the listening-port list scrolls. The
// process name can truncate, while the port and PID remain identifiable.
fn inspector_ports(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,w:f32) {
    let zh=app.zh_locale;
    let pane=if th.dark { c_rgb(0x191919) } else { th.bg_sidebar_right };
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().h(36)
        .px(14).pt(4).gap(4).flex_shrink_0().bg(pane)) { u,header =>
        let _=el_nowrap(u,header,tr(zh,"监听端口","Listening ports"),FS_SM,th.ink_muted);
        let _=el_label_grow(u,header,str(app.ports.len),FS_SM,th.ink_faint);
        let _=u.container(header,inspector_button(th,5,ACT_WEB_REFRESH_PORTS,24),"Refresh Ports") { v,button =>
            let _=el_icon(v,button,ICON_REFRESH,14,th.ink_muted);
        };
    };
    let list=kgpui::div(9005).track_scroll(app.right_scroll).flex_col().flex_1().w_full().min_w(0).min_h(0)
        .px(6).pb(8).overflow_hidden().bg(pane).accessible(kgpui::Role.List);
    let _=ui.container(parent,list,"Listening ports") { u,body =>
        if app.ports.len==0 {
            let _=u.container(body,kgpui::div(uid()).flex_row().items_center().justify_center()
                .w_full().min_w(0).h(56).px(8).flex_shrink_0()) { v,empty =>
                let _=el_text(v,empty,tr(zh,"未检测到监听端口","No ports detected"),FS_SMALL,th.ink_muted);
            };
        }
        for p in app.ports {
            let proc=app.txt(p.process);
            let label=if w<260 { str(p.port) } else { str(tr(zh,"端口 ","Port "),p.port) };
            let row=kgpui::div(INSPECTOR_PORT+p.port).flex_row().items_center().w_full().min_w(0).h(32)
                .px(8).gap(10).rounded(8).flex_shrink_0().overflow_hidden().bg(rgba(0,0,0,0))
                .hover(inspector_hover(th)).pressed(inspector_pressed(th)).focus_visible(th.focus_ring)
                .on_click(ACT_WEB_PORT+p.port);
            let item=u.container(body,row,"Open localhost in browser") { v,line =>
                let _=v.container(line,kgpui::div(uid()).flex_row().items_center().justify_center().w(14).h(14).flex_shrink_0()) { a,slot =>
                    let _=a.child(slot,kgpui::div(uid()).w(8).h(8).rounded_full().bg(th.ink_secondary));
                };
                let _=v.container(line,kgpui::div(uid()).flex_row().items_center().gap(4).flex_1().min_w(0).overflow_hidden()) { a,text =>
                    let _=el_nowrap(a,text,label,FS_SMALL,th.ink_primary);
                    if proc.len>0 {
                        let _=a.child(text,kgpui::div(uid()).flex_initial().min_w(0).truncate()
                            .text_left().text_size(FS_SM).font_weight(400).text_color(th.ink_muted),proc);
                    }
                    if p.pid>0 {
                        let _=el_nowrap(a,text,str(if proc.len>0 { "· PID " } else { "PID " },p.pid),FS_SM,th.ink_muted);
                    }
                };
                // Align the globe with the refresh and sidebar controls.
                let _=v.container(line,kgpui::div(uid()).flex_row().items_center().justify_center().w(24).h(24).flex_shrink_0()) { a,slot =>
                    let _=el_icon(a,slot,ICON_BROWSER,14,th.ink_muted);
                };
            };
            var description=str("localhost:",p.port);
            if proc.len>0 { description.append(" · "); description.append(proc); }
            if p.pid>0 { description.append(str(" · PID ",p.pid)); }
            let _=u.aria_description(item,description);
        }
    };
}

fn build_right_sidebar(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout) {
    let rw = eff.right_w;
    if rw < 4.0 { return; }

    let outer = kgpui::div(uid())
        .flex_col().w(rw).h_full().flex_shrink_0().overflow_hidden()
        .bg(th.bg_shell);

    let _ = ui.container(parent, outer) { u, sb =>
        inspector_controls(u,sb,app,th);
        if app.right_tab==RightTab.Ports {
            inspector_ports(u,sb,app,th,rw);
            return;
        }
        let _ = u.container(sb, kgpui::div(9005).track_scroll(app.right_scroll)
            .flex_col().flex_1().w_full().min_w(0).min_h(0).px(12).pt(12).pb(18).gap(6).overflow_hidden()
            .bg(th.bg_sidebar_right)) { u2, body =>

            if app.right_tab == RightTab.Changes {
                var total_add: i64 = 0;
                var total_del: i64 = 0;
                var staged_count = 0;
                for df in app.diff_files {
                    if df.staged { staged_count++; }
                    total_add += df.additions;
                    total_del += df.deletions;
                }
                let widx = find_worktree_idx(app, app.active_worktree_id);
                let branch = if widx >= 0 { app.txt(app.worktrees[widx].branch) } else { "main" };

                let _ = u2.container(body, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().min_w(0).gap(6).flex_shrink_0()) { u3, top =>
                    let _ = el_pill_btn(u3, top, tr(app.zh_locale, "暂存已跟踪文件", "Stage tracked"), ICON_PR, th, ACT_GIT_STAGE_ALL, false, false, 26, "Stage tracked files");
                    let _ = u3.container(top, kgpui::div(uid()).flex_row().items_center().gap(2).flex_shrink_0()) { u4, acts =>
                        let _ = el_icon_btn(u4, acts, ICON_SEARCH, th, ACT_RIGHT_TAB_BASE + 2, false, 26, 14, "Open Search");
                        let _ = el_icon_btn(u4, acts, ICON_REFRESH, th, ACT_GIT_REFRESH, false, 26, 14, "Refresh Git");
                    };
                };

                let _ = u2.container(body, kgpui::div(uid()).flex_col().w_full().min_w(0).gap(4).pt(6).pb(12).border_b_1().border_color(th.border_subtle).flex_shrink_0()) { u3, brb =>
                    let _ = u3.container(brb, kgpui::div(uid()).flex_row().items_center().gap(6).w_full().min_w(0)) { u4, r1 =>
                        let _ = el_icon(u4,r1,ICON_BRANCH,15,th.ink_muted);
                        let _ = el_label_grow(u4,r1,branch,FS_SMALL,th.ink_primary,500);
                        if total_add > 0 { let _ = el_nowrap(u4,r1,str("+",total_add),FS_SMALL,th.git_added,500); }
                        if total_del > 0 { let _ = el_nowrap(u4,r1,str("−",total_del),FS_SMALL,th.git_deleted,500); }
                    };
                };

                let _ = u2.container(body, kgpui::div(uid()).flex_col().w_full().min_w(0).gap(7).pt(4).pb(11).border_b_1().border_color(th.border_subtle).flex_shrink_0()) { u3, cbox =>
                    let _ = u3.container(cbox, kgpui::div(uid()).flex_row().items_center().justify_between().w_full()) { u4, ch =>
                        let _ = u4.container(ch, kgpui::div(uid()).flex_row().items_center().gap(5)) { u5, l =>

                            let _ = el_nowrap(u5, l, tr(app.zh_locale, "提交变更", "Commit changes"), FS_SMALL, th.ink_primary, 600);
                        };
                        let _ = el_nowrap(u4, ch, str(staged_count, tr(app.zh_locale, " 已暂存", " staged")), FS_MICRO, th.ink_faint, 500);
                    };
                    let _ = el_editor_box(u3, cbox, ED_COMMIT, app, th, tr(app.zh_locale, "填写提交说明", "Commit message"), 36, FS_SMALL, th.bg_composer, true);
                    let has_msg = trim_slice(ed_commit.text).len > 0 && staged_count > 0;
                    let c_bg = if has_msg { th.accent_bg } else { th.pill_bg };
                    let c_hov = if has_msg { th.accent_hover } else { th.pill_hover };
                    let c_prs = if has_msg { th.accent_pressed } else { th.pill_pressed };
                    let c_ink = if has_msg { th.accent_fg } else { th.ink_muted };
                    var c_btn = kgpui::div(uid())
                        .flex_row().items_center().justify_center().gap(6).w_full().h(29).rounded(6)
                        .bg(c_bg);
                    if has_msg { c_btn = c_btn.hover(c_hov).pressed(c_prs).on_click(ACT_GIT_COMMIT); }
                    if !has_msg { c_btn.disabled=true; }
                    let _ = u3.container(cbox, c_btn, "Commit Staged") { u4, btn =>
                        let _ = el_nowrap(u4, btn, tr(app.zh_locale, "提交已暂存更改", "Commit Staged"), FS_SM, c_ink, 500);
                    };
                };

                let _ = u2.container(body, kgpui::div(uid()).flex_row().items_center().gap(5).w_full().flex_shrink_0()) { u3, sec =>
                    let _ = u3.container(sec,kgpui::div(uid()).flex_row().items_center().h(24).gap(4).rounded(R_SM).flex_1().min_w(0).hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_CHANGE_FOLD),"Toggle changes") { u4, header =>
                        let _ = el_icon(u4,header,if app.changes_folded { ICON_CHEVRON_RIGHT } else { ICON_CHEVRON_DOWN },12,th.ink_muted);
                        let _ = el_label_grow(u4,header,tr(app.zh_locale,"变更","Changes"),FS_SMALL,th.ink_secondary,500);
                    };
                    if app.diff_files.len>0 {
                        let _=el_icon_btn(u3,sec,ICON_DIFF,th,REVIEW_ALL,app.review.all,24,14,tr(app.zh_locale,"查看全部差异","View all changes"));
                    }
                    change_pager(u3,sec,app,th);
                };
                let start = app.changes_page * CHANGE_PAGE_SIZE;
                let end = min(app.diff_files.len, start+CHANGE_PAGE_SIZE);
                if app.diff_files.len == 0 {
                    let _ = el_text(u2, body, tr(app.zh_locale, "工作树干净", "Working tree is clean"), FS_SMALL, th.ink_muted);
                } else if !app.changes_folded {
                    for i in start..end {
                        let f = app.diff_files[i];
                        let selected = i == app.active_diff_file;
                        let fpath = app.txt(f.path);
                        let fname = path_basename(fpath);
                        let fdir = split_parent_dir(fpath);
                        let code_s = if f.status_code == 'A' { "A" } else if f.status_code == 'D' { "D" } else if f.status_code == '?' { "?" } else { "M" };
                        let code_col = if f.status_code == 'A' { th.git_added } else if f.status_code == 'D' { th.git_deleted } else if f.status_code == '?' { th.git_untracked } else { th.git_modified };

                        let diff_ax = str("Diff: ", fpath);
                        let stage_ax = str(if f.staged { "Unstage: " } else { "Stage: " }, fpath);
                        let frow = kgpui::div(uid())
                            .flex_row().items_center().justify_between().w_full().min_w(0).h(28).px(7).gap(5).rounded(R_SM).overflow_hidden()
                            .bg(if selected { th.bg_active } else { rgba(0, 0, 0, 0) })
                            .hover(th.bg_hover).pressed(th.bg_active)
                            .on_click(ACT_DIFF_FILE_BASE + i);
                        let _ = u2.container(body, frow, diff_ax) { u3, row =>
                            let _ = u3.container(row, kgpui::div(uid()).flex_row().items_center().gap(5).flex_1().h_full().min_w(0).overflow_hidden()) { u4, l =>
                                let _ = el_icon(u4, l, ICON_FILE, 14, if f.staged { th.ready } else if selected { th.ink_primary } else { th.ink_muted });
                                let _ = el_nowrap(u4, l, fname, FS_SMALL, if selected { th.ink_primary } else { th.ink_secondary }, 500);
                                if fdir.len > 0 {
                                    let _ = el_label_grow(u4, l, fdir, FS_MICRO, th.ink_faint, 400);
                                }
                            };
                            let _ = u3.container(row, kgpui::div(uid()).flex_row().items_center().gap(5).flex_shrink_0()) { u4, r =>
                                if f.additions > 0 { let _ = el_nowrap(u4, r, str("+", f.additions), FS_MICRO, th.git_added, 500); }
                                if f.deletions > 0 { let _ = el_nowrap(u4, r, str("-", f.deletions), FS_MICRO, th.git_deleted, 500); }
                                let _ = u4.container(r, kgpui::div(uid())
                                    .flex_row().items_center().justify_center().w(18).h(18).rounded_full().flex_shrink_0()
                                    .bg(if f.staged { th.ready_bg } else { rgba(0, 0, 0, 0) }).hover(th.pill_hover)
                                    .on_click(ACT_DIFF_STAGE_BASE + i), stage_ax) { u5, stg =>
                                    let _ = el_nowrap(u5, stg, if f.staged { "✓" } else { code_s }, FS_MICRO, if f.staged { th.ready } else { code_col }, 600);
                                };
                            };
                        };
                    }
                    if app.diff_files.len > CHANGE_PAGE_SIZE {
                        let _ = u2.container(body,kgpui::div(uid()).flex_row().items_center().justify_center().w_full().gap(6).flex_shrink_0()) { u3, footer =>
                            change_pager(u3,footer,app,th);
                        };
                    }
                }
            } else if app.right_tab == RightTab.Files {
                let _ = u2.container(body, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().min_w(0).gap(6).flex_shrink_0()) { u3, hdr =>
                    let _ = el_label_grow(u3, hdr, str(path_basename(active_worktree_dir(app)), " (", app.files.len, ")"), FS_SMALL, th.ink_primary, 600);
                    let _ = el_icon_btn(u3,hdr,ICON_SEARCH,th,ACT_QUICK_OPEN,false,24,14,"Find File");
                    let _ = el_icon_btn(u3,hdr,ICON_REFRESH,th,ACT_FILES_REFRESH,false,24,14,"Refresh Files");
                    let _ = el_icon_btn(u3, hdr, ICON_FOLDER_PLUS, th, ACT_OPEN_FOLDER, false, 24, 14, "Open Folder");
                };

                // The retained text buffer can belong to a background tab.
                let ti=find_tab_idx(app,active_tab_id_for_group(app,app.focused_group));
                let di=if ti>=0 && app.tabs[ti].kind==PaneKind.Editor { app.tabs[ti].file_idx } else { -1 };
                let active_ed=if di>=0 && di<app.documents.len { app.txt(app.documents[di].path) } else { "" };
                let start = app.tree_page * CHANGE_PAGE_SIZE;
                inspector_pager(u2,body,th,start,app.files.len);
                let _ = u2.container(body,kgpui::div(uid()).flex_col().gap(1).w_full().min_w(0).flex_shrink_0()) { entries, folder =>
                for i in start..min(start+CHANGE_PAGE_SIZE,app.files.len) {
                    let fe = app.files[i];
                    let fpath = tree_text(app,fe.path);
                    let is_open = !fe.is_dir && active_ed.len > 0 && str_eq(fpath, active_ed);
                    let indent: f32 = 6.0 + min(7.0,fe.depth as f32) * 12.0;
                    var row_el = kgpui::div(uid())
                        .flex_row().items_center().w_full().min_w(0).h(26).pl(indent).pr(7).gap(6).rounded(R_SM).overflow_hidden()
                        .bg(if is_open { th.bg_active } else { rgba(0, 0, 0, 0) });
                    row_el = row_el.flex_shrink_0().hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_FILE_OPEN_BASE + i);
                    let row_ax: u8[>..] = if fe.is_dir { str("Folder: ", fpath) } else { str("File: ", fpath) };
                    let _ = entries.container(folder,row_el,row_ax) { u3, row =>
                        if fe.is_dir {
                            let _ = el_icon(u3,row,if open_folder_idx(app,fpath) >= 0 { ICON_CHEVRON_DOWN } else { ICON_CHEVRON_RIGHT },10,th.ink_faint);
                        } else { let _ = u3.child(row,kgpui::div(uid()).w(10).flex_shrink_0()); }
                        let _ = el_icon(u3, row, if fe.is_dir { ICON_FOLDER } else { ICON_FILE }, 12, if is_open { th.codex_accent } else if fe.is_dir { th.ink_muted } else { th.ink_faint });
                        let color = if fe.git_code=='M' { th.amber } else if fe.git_code=='S' { th.codex_accent }
                            else if fe.git_code=='?' || fe.git_code=='A' { th.ready } else if fe.is_dir || is_open { th.ink_primary } else { th.ink_secondary };
                        let _ = el_label_grow(u3,row,tree_text(app,fe.name),FS_SMALL,color,if fe.is_dir || is_open { 600 } else { 400 });
                        if fe.git_code!=0 {
                            let letter: u8[1] = [fe.git_code];
                            let _ = el_nowrap(u3,row,if fe.git_code=='?' { "U" } else { letter[..] },FS_MICRO,color,500);
                        }
                    };
                }
                };
            } else if app.right_tab == RightTab.Search {
                let _ = u2.container(body, kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(6).flex_shrink_0()) { u3, sbar =>
                    let _ = u3.container(sbar, kgpui::div(uid()).flex_1().min_w(0)) { u4, ew =>
                        let _ = el_editor_box(u4, ew, ED_GREP, app, th, tr(app.zh_locale, "全局 grep 代码搜索...", "Search in repository..."), 28, FS_SMALL, th.bg_background, true);
                    };
                    let _ = el_icon_btn(u3, sbar, ICON_SEARCH, th, ACT_RUN_GREP, true, 28, 13, "Run Search");
                };

                if app.search_hits.len == 0 {
                    let msg = if app.grep_failed { tr(app.zh_locale,"搜索失败或超时","Search failed or timed out") }
                        else if app.searched { tr(app.zh_locale,"没有匹配结果","No matches") }
                        else { tr(app.zh_locale,"按回车搜索工作区文本","Press Return to search workspace text") };
                    let _ = el_text(u2,body,msg,FS_SMALL,th.ink_faint,400,false);
                } else {
                    let start = app.search_page * CHANGE_PAGE_SIZE;
                    inspector_pager(u2,body,th,start,app.search_hits.len);
                    if app.search_hits.len <= CHANGE_PAGE_SIZE {
                        let _ = el_nowrap(u2,body,str(app.search_hits.len,tr(app.zh_locale," 条匹配"," matches")),FS_MICRO,th.ink_faint,600);
                    }
                    for i in start..min(start+CHANGE_PAGE_SIZE,app.search_hits.len) {
                        let hit = app.search_hits[i];
                        let hit_ax = str("Hit: ", search_text(app,hit.path), ":", hit.line_num);
                        let _ = u2.container(body, kgpui::div(uid())
                            .flex_col().w_full().min_w(0).px(9).py(7).gap(2).rounded(R_MD).flex_shrink_0().overflow_hidden()
                            .bg(th.bg_surface).border_1().border_color(th.border_subtle).hover(th.bg_hover).pressed(th.bg_active)
                            .on_click(ACT_SEARCH_HIT_BASE + i), hit_ax) { u3, card =>
                            let _ = el_text(u3, card, str(search_text(app,hit.path), ":", hit.line_num), FS_MICRO, th.ink_primary, 600, true);
                            let _ = el_text(u3, card, search_text(app,hit.preview), FS_MICRO, th.ink_muted, 400, true);
                        };
                    }
                }
            }
        };
    };
}

fn change_pager(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let count = app.diff_files.len;
    let start = app.changes_page * CHANGE_PAGE_SIZE;
    if start > 0 { let _ = el_icon_btn(ui,parent,ICON_ARROW_LEFT,th,ACT_CHANGE_PREV,false,22,12,"Previous changes"); }
    let label = if count > CHANGE_PAGE_SIZE { str(start+1,"–",min(count,start+CHANGE_PAGE_SIZE)," / ",count) } else { str(count) };
    let _ = el_nowrap(ui,parent,label,FS_XS,th.ink_muted);
    if start + CHANGE_PAGE_SIZE < count { let _ = el_icon_btn(ui,parent,ICON_ARROW_RIGHT,th,ACT_CHANGE_NEXT,false,22,12,"Next changes"); }
}

fn inspector_pager(ui: kgpui::Elements&, parent: i64, th: Theme, start: i64, count: i64) {
    if count <= CHANGE_PAGE_SIZE { return; }
    let _ = ui.container(parent,kgpui::div(uid()).flex_row().items_center().justify_center().gap(8).w_full().flex_shrink_0()) { u, bar =>
        let _ = el_icon_btn(u,bar,ICON_ARROW_LEFT,th,if start>0 { ACT_INSPECT_PREV } else { 0 },false,22,12,"Previous page");
        let _ = el_nowrap(u,bar,str(start+1,"–",min(count,start+CHANGE_PAGE_SIZE)," / ",count),FS_XS,th.ink_muted);
        let _ = el_icon_btn(u,bar,ICON_ARROW_RIGHT,th,if start+CHANGE_PAGE_SIZE<count { ACT_INSPECT_NEXT } else { 0 },false,22,12,"Next page");
    };
}
