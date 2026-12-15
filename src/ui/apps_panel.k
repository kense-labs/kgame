namespace kwrok;
import kgpui;
import math;
import std;

// Pure Grok Build (Molten / Glass) Right Apps Panel (`section[data-apps-panel]`):
// Hosts Changes (Git Diff + Stage/Commit + Review Notes), Files (Tree + Code Editor),
// Terminal (Interactive POSIX PTY zsh), and Browser (Embedded WebKit + Device Toolbar).
// Zero Orca chrome — toggled via `⌘⌥B` or the top-right Show Apps icon.

let ACT_APPS_TOGGLE: i64 = 4800;
let ACT_APPS_FULLSCREEN: i64 = 4801;
let ACT_APPS_LAUNCHER: i64 = 4802;
let ACT_APPS_SELECT_BASE: i64 = 4810;        // + 1=Changes, 2=Files, 3=Terminal, 4=Browser
let ACT_APPS_CLOSE_BASE: i64 = 4820;         // + 1..4
let ACT_APPS_TOGGLE_FILES_TREE: i64 = 4830;
let ACT_APPS_TOGGLE_CHANGES_LIST: i64 = 4831;
let ACT_HEADER_CHAT_MENU: i64 = 4835;
let ACT_FORK_CHAT: i64 = 4836;
let ACT_PALETTE_TAB_BASE: i64 = 4837;        // + 0=All, 1=Chats, 2=Files
let ACT_APPS_END: i64 = 4840;

let APPS_PANEL_NODE: i64 = 9640;
let APPS_TAB_NODE: i64 = 9645;               // + 1..4
let APPS_CLOSE_NODE: i64 = 9655;             // + 1..4

fn apps_tab_slot(tab: AppsTab) -> i64 {
    match tab {
        Empty => 0,
        Changes => 1,
        Files => 2,
        Terminal => 3,
        Browser => 4,
    }
}

fn apps_slot_tab(slot: i64) -> AppsTab {
    if slot == 1 { return AppsTab.Changes; }
    if slot == 2 { return AppsTab.Files; }
    if slot == 3 { return AppsTab.Terminal; }
    if slot == 4 { return AppsTab.Browser; }
    AppsTab.Empty
}

fn apps_find_tab_of_kind(app: AppState&, kind: PaneKind) -> i64 {
    for i in app.tabs.len {
        let t = app.tabs[i];
        if t.worktree_id == app.active_worktree_id && t.kind == kind { return i; }
    }
    -1
}

fn apps_ensure_terminal(app: AppState&, now: i64) -> i64 {
    let existing = apps_find_tab_of_kind(app, PaneKind.Terminal);
    if existing >= 0 { return existing; }
    if find_worktree_idx(app, app.active_worktree_id) < 0 { return -1; }
    let sid = active_session_id(app);
    let dir = str(active_worktree_dir(app));
    let tid = alloc_id(app);
    app.tabs.push(TabItem {
        id: tid, group: 0, worktree_id: app.active_worktree_id, kind: PaneKind.Terminal,
        provider: ProviderKind.Shell, status: AgentStatus.Ready,
        title: app.put_txt(str("zsh · ", path_basename(dir))),
        session_id: sid, file_idx: -1, pinned: false,
    });
    if app.run_shells { let _ = start_terminal(app, tid, now); }
    apps_find_tab_of_kind(app, PaneKind.Terminal)
}

fn apps_ensure_browser(app: AppState&, now: i64) -> i64 {
    let existing = apps_find_tab_of_kind(app, PaneKind.Browser);
    if existing >= 0 { return existing; }
    if find_worktree_idx(app, app.active_worktree_id) < 0 { return -1; }
    let sid = active_session_id(app);
    let tid = alloc_id(app);
    app.tabs.push(TabItem {
        id: tid, group: 0, worktree_id: app.active_worktree_id, kind: PaneKind.Browser,
        provider: ProviderKind.Shell, status: AgentStatus.Ready,
        title: app.put_txt(tr(app.zh_locale, "浏览器", "Browser")),
        session_id: sid, file_idx: -1, pinned: false,
    });
    app.web_tabs.push(WebTab { tab: tid, owner: app.active_worktree_id, .. });
    let _ = now;
    apps_find_tab_of_kind(app, PaneKind.Browser)
}

fn apps_open_tab(app: AppState&, tab: AppsTab, now: i64) {
    app.apps_panel_open = true;
    app.apps_tab = tab;
    let slot = apps_tab_slot(tab);
    if slot > 0 { app.apps_open_mask |= (1 << slot); }
    let dir = str(active_worktree_dir(app));
    if tab == AppsTab.Changes {
        if dir.len > 0 { git_refresh_changes(app, dir); }
        app.pty_focused = false;
    } else if tab == AppsTab.Files {
        if dir.len > 0 && app.files.len == 0 {
            scan_workspace_files(app, dir);
        }
        app.pty_focused = false;
    } else if tab == AppsTab.Terminal {
        let ti = apps_ensure_terminal(app, now);
        if ti >= 0 {
            let tid = app.tabs[ti].id;
            let key = selected_shell(app, tid);
            bind_terminal_input(app, key);
            if app.run_shells { let _ = start_terminal(app, key, now); }
            app.pty_focused = true;
            app.active_editor_id = ED_NONE;
        }
    } else if tab == AppsTab.Browser {
        let bi = apps_ensure_browser(app, now);
        app.pty_focused = false;
        if bi >= 0 {
            let wi = web_index(app, app.tabs[bi].id);
            if wi >= 0 && app.web_tabs[wi].url.len == 0 { web_address(app, wi); }
        }
    }
}

fn apps_close_tab(app: AppState&, slot: i64) {
    if slot < 1 || slot > 4 { return; }
    app.apps_open_mask &= ~(1 << slot);
    if apps_tab_slot(app.apps_tab) == slot {
        app.apps_tab = AppsTab.Empty;
        for s in 1..5 {
            if (app.apps_open_mask & (1 << s)) != 0 {
                app.apps_tab = apps_slot_tab(s);
                break;
            }
        }
    }
    if app.apps_tab != AppsTab.Terminal { app.pty_focused = false; }
}

fn apps_panel_dispatch(app: AppState&, act: i64, now: i64) -> bool {
    if act == ACT_APPS_TOGGLE {
        app.apps_panel_open = !app.apps_panel_open;
        if !app.apps_panel_open {
            app.apps_fullscreen = false;
            app.pty_focused = false;
        }
        let _ = save_default_state(app);
        return true;
    }
    if act == ACT_APPS_FULLSCREEN {
        if !app.apps_panel_open { app.apps_panel_open = true; }
        app.apps_fullscreen = !app.apps_fullscreen;
        return true;
    }
    if act == ACT_APPS_LAUNCHER {
        app.apps_panel_open = true;
        app.apps_tab = AppsTab.Empty;
        app.pty_focused = false;
        return true;
    }
    if act >= ACT_APPS_SELECT_BASE + 1 && act <= ACT_APPS_SELECT_BASE + 4 {
        let slot = act - ACT_APPS_SELECT_BASE;
        apps_open_tab(app, apps_slot_tab(slot), now);
        return true;
    }
    if act >= ACT_APPS_CLOSE_BASE + 1 && act <= ACT_APPS_CLOSE_BASE + 4 {
        apps_close_tab(app, act - ACT_APPS_CLOSE_BASE);
        return true;
    }
    if act == ACT_APPS_TOGGLE_FILES_TREE {
        app.apps_files_tree_open = !app.apps_files_tree_open;
        return true;
    }
    if act == ACT_APPS_TOGGLE_CHANGES_LIST {
        app.apps_changes_list_open = !app.apps_changes_list_open;
        return true;
    }
    if act == ACT_PALETTE_TAB_BASE || act == ACT_PALETTE_TAB_BASE + 1 || act == ACT_PALETTE_TAB_BASE + 2 {
        app.palette_tab = act - ACT_PALETTE_TAB_BASE;
        picker_refresh(app);
        return true;
    }
    false
}

fn apps_tab_title(app: AppState&, slot: i64) -> u8[>..] {
    let zh = app.zh_locale;
    if slot == 1 { return str(tr(zh, "变更", "Changes")); }
    if slot == 2 {
        if app.editor_doc >= 0 && app.editor_doc < app.documents.len {
            let rel = app.txt(app.documents[app.editor_doc].path);
            if rel.len > 0 { return str(path_basename(rel)); }
        }
        return str(tr(zh, "文件", "Files"));
    }
    if slot == 3 { return str(tr(zh, "终端", "Terminal")); }
    str(tr(zh, "浏览器", "Browser"))
}

fn apps_tab_icon(slot: i64) -> i64 {
    if slot == 1 { return ICON_DIFF; }
    if slot == 2 { return ICON_FILE; }
    if slot == 3 { return ICON_TERMINAL; }
    ICON_BROWSER
}

fn apps_launcher_tile(ui: kgpui::Elements&, parent: i64, th: Theme, icon: i64, title: const u8[:], sub: const u8[:], act: i64, ax: const u8[:]) {
    let card = kgpui::div(uid()).flex_col().items_start().justify_center().flex_1().min_w(136).h(86)
        .px(14).py(12).gap(6).rounded(12).bg(th.bg_surface).border_1().border_color(th.border_subtle)
        .hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring).on_click(act);
    let _ = ui.container(parent, card, ax) { u, box =>
        let _ = u.container(box, kgpui::div(uid()).w(28).h(28).rounded(7).bg(th.bg_elevated).items_center().justify_center().flex_shrink_0()) { v, ic =>
            let _ = el_icon(v, ic, icon, 15, th.ink_primary);
        };
        let _ = u.container(box, kgpui::div(uid()).flex_col().w_full().min_w(0).gap(1)) { v, txt =>
            let _ = el_text(v, txt, title, 13, th.ink_primary, 500);
            let _ = el_text(v, txt, sub, 11, th.ink_muted, 400);
        };
    };
}

fn apps_changes_sidebar(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, w: f32) {
    let zh = app.zh_locale;
    let wi = find_worktree_idx(app, app.active_worktree_id);
    let branch = if wi >= 0 && app.worktrees[wi].branch.len > 0 { app.txt(app.worktrees[wi].branch) } else { "local" };
    var staged_n = 0;
    var add_n = 0;
    var del_n = 0;
    for df in app.diff_files {
        if df.worktree_id != app.active_worktree_id { continue; }
        if df.staged { staged_n++; }
        add_n += df.additions;
        del_n += df.deletions;
    }

    let _ = ui.container(parent, kgpui::div(uid()).flex_col().w(w).h_full().min_h(0).flex_shrink_0()
        .bg(th.bg_app_canvas).border_r_1().border_color(th.border_subtle).overflow_hidden()) { u, side =>
        let _ = u.container(side, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().h(36).px(10).gap(6)
            .border_b_1().border_color(th.border_subtle).flex_shrink_0()) { v, top =>
            let _ = v.container(top, kgpui::div(uid()).flex_row().items_center().gap(6).flex_1().min_w(0)) { a, br =>
                let _ = el_icon(a, br, ICON_BRANCH, 13, th.ink_muted);
                let _ = el_label_grow(a, br, branch, 12, th.ink_primary, 500);
            };
            if add_n > 0 { let _ = el_nowrap(v, top, str("+", add_n), 11, th.git_added, 500); }
            if del_n > 0 { let _ = el_nowrap(v, top, str("-", del_n), 11, th.git_deleted, 500); }
            let _ = el_icon_btn(v, top, ICON_REFRESH, th, ACT_GIT_REFRESH, false, 22, 12, "Refresh Changes");
        };

        // Compact commit composer
        let _ = u.container(side, kgpui::div(uid()).flex_col().w_full().p(8).gap(6)
            .border_b_1().border_color(th.border_subtle).flex_shrink_0()) { v, commit =>
            let _ = el_editor_box(v, commit, ED_COMMIT, app, th, tr(zh, "填写提交说明…", "Commit message…"), 30, 12, th.bg_composer, true);
            let _ = v.container(commit, kgpui::div(uid()).flex_row().items_center().gap(6).w_full()) { a, row =>
                let _ = el_pill_btn(a, row, tr(zh, "暂存全部", "Stage all"), ICON_CHECKS, th, ACT_GIT_STAGE_ALL, false, false, 24, "Stage Tracked");
                let can_commit = staged_n > 0 && trim_slice(ed_commit.text).len > 0;
                let _ = el_pill_btn(a, row, tr(zh, "提交", "Commit"), 0, th, if can_commit { ACT_GIT_COMMIT } else { 0 }, can_commit, false, 24, "Commit Staged");
            };
        };

        // Changed files list
        let _ = u.container(side, kgpui::div(9005).track_scroll(app.right_scroll)
            .flex_col().flex_1().w_full().min_h(0).p(6).gap(1).overflow_hidden()) { v, list =>
            let all_active = app.review.all;
            let _ = v.container(list, kgpui::div(uid()).flex_row().items_center().gap(7).w_full().h(28).px(8).rounded(7)
                .bg(if all_active { th.bg_active } else { rgba(0, 0, 0, 0) })
                .hover(th.bg_hover).pressed(th.bg_active).on_click(REVIEW_ALL), "Review All Changes") { a, row =>
                let _ = el_icon(a, row, ICON_DIFF, 13, if all_active { th.ink_primary } else { th.ink_muted });
                let _ = el_label_grow(a, row, tr(zh, "查看全部差异", "All changes"), 12, if all_active { th.ink_primary } else { th.ink_secondary }, 500);
            };
            var shown = 0;
            for i in app.diff_files.len {
                let df = app.diff_files[i];
                if df.worktree_id != app.active_worktree_id { continue; }
                let sel = !all_active && app.active_diff_file == i;
                let rel = app.txt(df.path);
                let st_col = if df.status_code == 'A' || df.status_code == '?' { th.git_added }
                    else if df.status_code == 'D' { th.git_deleted } else { th.git_modified };
                let _ = v.container(list, kgpui::div(uid()).flex_row().items_center().gap(6).w_full().h(28).px(8).rounded(7)
                    .bg(if sel { th.bg_active } else { rgba(0, 0, 0, 0) })
                    .hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_DIFF_FILE_BASE + i), str("Diff: ", rel)) { a, row =>
                    let _ = el_icon(a, row, ICON_FILE, 12, if sel { th.ink_primary } else { th.ink_muted });
                    let _ = el_label_grow(a, row, path_basename(rel), 12, if sel { th.ink_primary } else { th.ink_secondary }, if sel { 500 } else { 400 });
                    if df.additions > 0 { let _ = el_nowrap(a, row, str("+", df.additions), 11, th.git_added, 500); }
                    if df.deletions > 0 { let _ = el_nowrap(a, row, str("-", df.deletions), 11, th.git_deleted, 500); }
                    let _ = el_nowrap(a, row, if df.status_code == '?' { "U" } else if df.status_code == 'A' { "A" } else if df.status_code == 'D' { "D" } else { "M" }, 11, st_col, 600);
                };
                shown++;
            }
            if shown == 0 {
                let _ = v.container(list, kgpui::div(uid()).flex_col().items_center().justify_center().w_full().py(24).gap(4)) { a, empty =>
                    let _ = el_nowrap(a, empty, tr(zh, "工作区干净", "Working tree clean"), 12, th.ink_muted, 500);
                };
            }
        };
    };
}

fn apps_files_sidebar(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, w: f32) {
    let zh = app.zh_locale;
    let _ = ui.container(parent, kgpui::div(uid()).flex_col().w(w).h_full().min_h(0).flex_shrink_0()
        .bg(th.bg_app_canvas).border_r_1().border_color(th.border_subtle).overflow_hidden()) { u, side =>
        let _ = u.container(side, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().h(36).px(10).gap(6)
            .border_b_1().border_color(th.border_subtle).flex_shrink_0()) { v, top =>
            let _ = el_label_grow(v, top, tr(zh, "文件", "Files"), 12, th.ink_secondary, 500);
            let _ = el_icon_btn(v, top, ICON_SEARCH, th, ACT_QUICK_OPEN, false, 22, 12, "Find File");
        };
        let _ = u.container(side, kgpui::div(9005).track_scroll(app.right_scroll)
            .flex_col().flex_1().w_full().min_h(0).p(6).gap(1).overflow_hidden()) { v, list =>
            let cur_path = if app.editor_doc >= 0 && app.editor_doc < app.documents.len { app.txt(app.documents[app.editor_doc].path) } else { "" };
            let limit = min(app.files.len, 120);
            for i in 0..limit {
                let f = app.files[i];
                let rel = tree_text(app, f.path);
                let name = tree_text(app, f.name);
                let sel = !f.is_dir && cur_path.len > 0 && str_eq(rel, cur_path);
                let indent: f32 = 8.0 + min(5, f.depth) * 12.0;
                let _ = v.container(list, kgpui::div(uid()).flex_row().items_center().gap(6).w_full().h(26).pl(indent).pr(8).rounded(6)
                    .bg(if sel { th.bg_active } else { rgba(0, 0, 0, 0) })
                    .hover(th.bg_hover).pressed(th.bg_active)
                    .on_click(ACT_FILE_OPEN_BASE + i),
                    str(if f.is_dir { "Folder: " } else { "File: " }, rel)) { a, row =>
                    let _ = el_icon(a, row, if f.is_dir { ICON_FOLDER } else { ICON_FILE }, 12, if sel { th.ink_primary } else { th.ink_muted });
                    let _ = el_label_grow(a, row, name, 12, if sel { th.ink_primary } else { th.ink_secondary }, if sel { 500 } else { 400 });
                };
            }
            if app.files.len == 0 {
                let _ = v.container(list, kgpui::div(uid()).flex_col().items_center().justify_center().w_full().py(24).gap(6)) { a, empty =>
                    let _ = el_nowrap(a, empty, tr(zh, "暂无文件", "No files loaded"), 12, th.ink_muted, 400);
                    let _ = el_pill_btn(a, empty, tr(zh, "打开文件夹", "Open folder"), ICON_FOLDER_PLUS, th, ACT_OPEN_FOLDER, false, false, 24, "Open Folder");
                };
            }
        };
    };
}

fn build_apps_panel(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout) {
    let rw = if app.apps_fullscreen { max(320.0, app.viewport_w - eff.left_w - (if eff.left_w >= 4.0 { 1.0 } else { 0.0 })) } else { eff.right_w };
    if rw < 4.0 { return; }
    let zh = app.zh_locale;

    let outer = kgpui::div(APPS_PANEL_NODE).flex_col().w(rw).h_full().min_w(0).min_h(0).flex_shrink_0().overflow_hidden()
        .bg(th.bg_app_canvas).accessible(kgpui::Role.Region);
    let _ = ui.container(parent, outer, "Apps Panel") { u, panel =>
        // 44px Grok Build Apps Panel Header (`apps-tab-strip`)
        let pl_inset: f32 = if app.apps_fullscreen && eff.traffic_in_center { 80.0 } else { 10.0 };
        let _ = u.container(panel, kgpui::div(if app.apps_fullscreen && eff.traffic_in_center { ID_TITLE_DRAG } else { uid() })
            .flex_row().items_center().justify_between().w_full().h(HEADER_H).pl(pl_inset).pr(10).gap(6).flex_shrink_0()
            .bg(th.bg_app_canvas).border_b_1().border_color(th.border_subtle)) { u2, hdr =>
            let _ = u2.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(3).flex_1().min_w(0).overflow_hidden()) { u3, strip =>
                if app.apps_fullscreen && eff.left_w < 4.0 {
                    let _ = el_icon_btn(u3, strip, ICON_SIDEBAR_LEFT, th, ACT_TOGGLE_SIDEBAR, false, 28, 14, "Toggle Left Sidebar");
                }
                let active_slot = apps_tab_slot(app.apps_tab);
                var open_cnt: i64 = 0;
                for s in 1..5 {
                    if (app.apps_open_mask & (1 << s)) != 0 || active_slot == s { open_cnt++; }
                }
                let has_side_toggle = (app.apps_tab == AppsTab.Changes || app.apps_tab == AppsTab.Files) && rw >= 520.0;
                let ctrls_w: f32 = if has_side_toggle { 92.0 } else { 60.0 };
                let left_btn_w: f32 = if app.apps_fullscreen && eff.left_w < 4.0 { 31.0 } else { 0.0 };
                let strip_avail = max(120.0, rw - pl_inset - 10.0 - ctrls_w - 6.0 - left_btn_w - 28.0 - 3.0 * max(1, open_cnt));
                let tab_max_w = clamp(floor(strip_avail / max(1, open_cnt)), 56.0, 168.0);
                let compact_tab = tab_max_w < 112.0;
                let tab_px: f32 = if compact_tab { 5.0 } else { 9.0 };
                let tab_gap: f32 = if compact_tab { 3.0 } else { 6.0 };
                let tab_ic: f32 = if compact_tab { 12.0 } else { 13.0 };
                let label_max_w = max(14.0, tab_max_w - tab_px * 2.0 - tab_gap * 2.0 - tab_ic - 16.0 - 2.0);
                for slot in 1..5 {
                    if (app.apps_open_mask & (1 << slot)) == 0 && active_slot != slot { continue; }
                    let on = active_slot == slot;
                    let title = apps_tab_title(app, slot);
                    let tab_el = kgpui::div(APPS_TAB_NODE + slot).flex_row().items_center()
                        .gap(tab_gap).h(28).px(tab_px).min_w(48).max_w(tab_max_w).rounded(8).flex_shrink_0()
                        .bg(if on { th.bg_active } else { rgba(0, 0, 0, 0) })
                        .hover(if on { th.bg_active_hover } else { th.bg_hover }).pressed(th.bg_active)
                        .accessible(kgpui::Role.Tab).aria_selected(on).on_click(ACT_APPS_SELECT_BASE + slot);
                    let _ = u3.container(strip, tab_el, str("App Tab: ", title)) { a, pill =>
                        let _ = el_icon(a, pill, apps_tab_icon(slot), tab_ic, if on { th.ink_primary } else { th.ink_muted });
                        let _ = a.child(pill, kgpui::div(uid()).min_w(0).max_w(label_max_w).text_size(13).font_weight(if on { 500 } else { 400 })
                            .text_color(if on { th.ink_primary } else { th.ink_secondary }).whitespace_nowrap().truncate(), title);
                        let _ = el_icon_btn(a, pill, ICON_CLOSE, th, ACT_APPS_CLOSE_BASE + slot, false, 16, 10, str("Close App Tab: ", title), APPS_CLOSE_NODE + slot);
                    };
                }
                let _ = el_icon_btn(u3, strip, ICON_PLUS, th, ACT_APPS_LAUNCHER, app.apps_tab == AppsTab.Empty, 28, 13, "App Launcher");
            };
            let _ = u2.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(4).flex_shrink_0()) { u3, ctrls =>
                if app.apps_tab == AppsTab.Changes && rw >= 520.0 {
                    let _ = el_icon_btn(u3, ctrls, ICON_SIDEBAR_LEFT, th, ACT_APPS_TOGGLE_CHANGES_LIST, app.apps_changes_list_open, 28, 13, "Toggle Changes List");
                } else if app.apps_tab == AppsTab.Files && rw >= 520.0 {
                    let _ = el_icon_btn(u3, ctrls, ICON_SIDEBAR_LEFT, th, ACT_APPS_TOGGLE_FILES_TREE, app.apps_files_tree_open, 28, 13, "Toggle Files Tree");
                }
                let _ = el_icon_btn(u3, ctrls, if app.apps_fullscreen { ICON_COLLAPSE } else { ICON_EXPAND }, th, ACT_APPS_FULLSCREEN, app.apps_fullscreen, 28, 13,
                    if app.apps_fullscreen { "Exit Full Screen" } else { "Enter Full Screen" });
                let _ = el_icon_btn(u3, ctrls, ICON_SIDEBAR_RIGHT, th, ACT_APPS_TOGGLE, false, 28, 14, "Hide Apps");
            };
        };

        // Main Apps Panel Content (`--cursor-pane`: #191919 dark / #FFFFFF light)
        let _ = u.container(panel, kgpui::div(uid()).flex_row().flex_1().w_full().min_w(0).min_h(0).overflow_hidden().bg(th.editor_surface)) { u2, body =>
            match app.apps_tab {
                Empty => {
                    let _ = u2.container(body, kgpui::div(uid()).flex_col().items_center().justify_center().flex_1().w_full().h_full().p(24).gap(16).bg(th.bg_app_canvas)) { v, center =>
                        let _ = el_nowrap(v, center, tr(zh, "工作区工具", "Workspace Apps"), 14, th.ink_secondary, 500);
                        let _ = v.container(center, kgpui::div(uid()).flex_col().w_full().max_w(360.0).gap(10)) { g, grid =>
                            let _ = g.container(grid, kgpui::div(uid()).flex_row().w_full().gap(10)) { r, row1 =>
                                apps_launcher_tile(r, row1, th, ICON_DIFF, tr(zh, "变更", "Changes"), tr(zh, "Git 差异与批注", "Diff & review"), ACT_APPS_SELECT_BASE + 1, "Launch Changes");
                                apps_launcher_tile(r, row1, th, ICON_FILE, tr(zh, "文件", "Files"), tr(zh, "代码浏览与编辑", "Browse & edit"), ACT_APPS_SELECT_BASE + 2, "Launch Files");
                            };
                            let _ = g.container(grid, kgpui::div(uid()).flex_row().w_full().gap(10)) { r, row2 =>
                                apps_launcher_tile(r, row2, th, ICON_TERMINAL, tr(zh, "终端", "Terminal"), tr(zh, "交互式本地 zsh", "Live local zsh"), ACT_APPS_SELECT_BASE + 3, "Launch Terminal");
                                apps_launcher_tile(r, row2, th, ICON_BROWSER, tr(zh, "浏览器", "Browser"), tr(zh, "预览与响应式检查", "Live preview"), ACT_APPS_SELECT_BASE + 4, "Launch Browser");
                            };
                        };
                    };
                },
                Changes => {
                    let show_side = app.apps_changes_list_open && rw >= 520.0;
                    let side_w: f32 = if show_side { clamp(rw * 0.30, 196.0, 240.0) } else { 0.0 };
                    if show_side { apps_changes_sidebar(u2, body, app, th, side_w); }
                    let diff_w = max(240.0, rw - side_w);
                    build_diff_or_editor_pane(u2, body, app, th, false, diff_w, 0);
                },
                Files => {
                    let show_tree = app.apps_files_tree_open && rw >= 520.0;
                    let tree_w: f32 = if show_tree { clamp(rw * 0.28, 184.0, 232.0) } else { 0.0 };
                    if show_tree { apps_files_sidebar(u2, body, app, th, tree_w); }
                    let ed_w = max(240.0, rw - tree_w);
                    if app.editor_doc >= 0 && app.editor_doc < app.documents.len {
                        if is_photo(app, app.editor_doc) { photo_preview(u2, body, app, th, app.editor_doc); }
                        else { build_diff_or_editor_pane(u2, body, app, th, true, ed_w, 0); }
                    } else {
                        let _ = u2.container(body, kgpui::div(uid()).flex_col().items_center().justify_center().flex_1().h_full().gap(10).p(20).bg(th.editor_surface)) { v, blank =>
                            let _ = el_icon(v, blank, ICON_FILE, 24, th.ink_faint);
                            let _ = el_nowrap(v, blank, tr(zh, "选择文件或按 ⌘P 快速打开", "Select a file or press ⌘P to open"), 13, th.ink_muted, 400);
                            let _ = el_pill_btn(v, blank, tr(zh, "快速打开文件", "Quick Open File"), ICON_SEARCH, th, ACT_QUICK_OPEN, false, false, 28, "Quick Open");
                        };
                    }
                },
                Terminal => {
                    let ti = apps_find_tab_of_kind(app, PaneKind.Terminal);
                    if ti >= 0 {
                        build_terminal_pane(u2, body, app, th, app.tabs[ti], rw);
                    } else {
                        let _ = u2.container(body, kgpui::div(uid()).flex_col().items_center().justify_center().flex_1().h_full().gap(10)) { v, empty =>
                            let _ = el_nowrap(v, empty, tr(zh, "打开文件夹以启动本地终端", "Open a workspace folder to start zsh"), 13, th.ink_muted);
                            let _ = el_pill_btn(v, empty, tr(zh, "打开文件夹", "Open Folder"), ICON_FOLDER_PLUS, th, ACT_OPEN_FOLDER, false, false, 28);
                        };
                    }
                },
                Browser => {
                    let cur_w = current_web(app);
                    let bi = if cur_w >= 0 { find_tab_idx(app, app.web_tabs[cur_w].tab) } else { apps_find_tab_of_kind(app, PaneKind.Browser) };
                    if bi >= 0 {
                        build_web_pane(u2, body, app, th, app.tabs[bi], rw);
                    } else {
                        let _ = u2.container(body, kgpui::div(uid()).flex_col().items_center().justify_center().flex_1().h_full().gap(10)) { v, empty =>
                            let _ = el_pill_btn(v, empty, tr(zh, "启动内置浏览器", "Launch Browser"), ICON_BROWSER, th, ACT_APPS_SELECT_BASE + 4, true, false, 28);
                        };
                    }
                },
            }
        };
    };
}
