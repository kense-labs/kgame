namespace kwrok;
import kgpui;
import math;
import std;

// Pure Grok Build (Molten / Glass) Right Apps Panel (`section[data-apps-panel]`):
// Hosts Changes (Git Diff + Stage/Commit + Review Notes), Files (Tree + Code Editor),
// Terminal (Interactive POSIX PTY zsh), Browser, Context usage and Canvas.
// Zero Orca chrome — toggled via `⌘⌥B` or the top-right Show Apps icon.

let ACT_APPS_TOGGLE: i64 = 4800;
let ACT_APPS_FULLSCREEN: i64 = 4801;
let ACT_APPS_LAUNCHER: i64 = 4802;
let ACT_APPS_SELECT_BASE: i64 = 4810;        // + AppsTab slot
let ACT_APPS_CLOSE_BASE: i64 = 4820;         // + 1..6
let ACT_APPS_TOGGLE_FILES_TREE: i64 = 4830;
let ACT_APPS_TOGGLE_CHANGES_LIST: i64 = 4831;
let ACT_HEADER_CHAT_MENU: i64 = 4835;
let ACT_FORK_CHAT: i64 = 4836;
let ACT_PALETTE_TAB_BASE: i64 = 4837;        // + 0=All, 1=Chats, 2=Files
let ACT_APPS_END: i64 = 4840;

let APPS_LAST_SLOT:i64=6;
let APPS_PANEL_NODE: i64 = 9640;
let APPS_TAB_NODE: i64 = 9645;               // + 1..6
let APPS_CLOSE_NODE: i64 = 9655;             // + 1..6
let APPS_LAUNCH_NODE: i64 = 9670;            // + 1..6

fn apps_tab_slot(tab: AppsTab) -> i64 {
    match tab {
        Empty => 0,
        Changes => 1,
        Files => 2,
        Terminal => 3,
        Browser => 4,
        Context => 5,
        Canvas => 6,
    }
}

fn apps_slot_tab(slot: i64) -> AppsTab {
    if slot == 1 { return AppsTab.Changes; }
    if slot == 2 { return AppsTab.Files; }
    if slot == 3 { return AppsTab.Terminal; }
    if slot == 4 { return AppsTab.Browser; }
    if slot == 5 { return AppsTab.Context; }
    if slot == 6 { return AppsTab.Canvas; }
    AppsTab.Empty
}

fn apps_find_tab_of_kind(app: AppState&, kind: PaneKind) -> i64 {
    var best = -1;
    for i in app.tabs.len {
        let t = app.tabs[i];
        if t.worktree_id != app.active_worktree_id || t.kind != kind { continue; }
        if kind != PaneKind.Browser { return i; }
        if best < 0 || t.visited > app.tabs[best].visited { best = i; }
    }
    best
}

fn apps_ensure_terminal(app: AppState&) -> i64 {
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
    app.tabs.len - 1
}

fn apps_create_browser(app: AppState&, group: i64) -> i64 {
    if find_worktree_idx(app, app.active_worktree_id) < 0 { return -1; }
    let sid = active_session_id(app);
    let tid = alloc_id(app);
    app.tabs.push(TabItem {
        id: tid, group: group, worktree_id: app.active_worktree_id, kind: PaneKind.Browser,
        provider: ProviderKind.Shell, status: AgentStatus.Ready,
        title: app.put_txt(tr(app.zh_locale, "浏览器", "Browser")),
        session_id: sid, file_idx: -1, pinned: false,
    });
    app.web_tabs.push(WebTab { tab: tid, owner: app.active_worktree_id, .. });
    app.tabs.len - 1
}

// Never leave a hidden text field or PTY consuming keystrokes. Park drafts
// independently of the central conversation and its current selection.
fn apps_leave_input(app: AppState&) {
    if app.web_editing>0 || web_responsive_field(app.active_editor_id) { web_park(app); }
    app.web_find = -1;
    if app.active_editor_id == ED_TERM_FIND { bind_terminal_find(0); }
    app.pty_focused = false;
    app.active_editor_id = ED_NONE;
    app.text_drag.id = ED_NONE;
    app.apps_compact_list = false;
}

fn apps_focus_chat(app: AppState&) {
    if app.apps_fullscreen || app.top_view != TopView.Workspace || app.floating_terminal_open { return; }
    let ti = find_tab_idx(app, active_tab_id_for_group(app, app.focused_group));
    if ti >= 0 && app.tabs[ti].kind == PaneKind.Chat && app.tabs[ti].session_id == app.composer_session &&
       !task_review_open(app, app.composer_session) {
        app.active_editor_id = ED_COMPOSER;
    }
}

fn apps_open_tab(app: AppState&, tab: AppsTab, now: i64) {
    let switching = !app.apps_panel_open || app.apps_tab != tab || app.top_view != TopView.Workspace;
    if switching {
        apps_leave_input(app);
        app.reset_changes_scroll = true;
    }
    app.top_view = TopView.Workspace;
    app.floating_terminal_open = false;
    app.apps_panel_open = true;
    app.apps_tab = tab;
    // Explicitly selecting the current tab also returns from its compact
    // list to the editor or diff before restoring keyboard focus.
    app.apps_compact_list = false;
    let slot = apps_tab_slot(tab);
    if slot > 0 { app.apps_open_mask |= (1 << slot); }
    let dir = str(active_worktree_dir(app));
    if tab == AppsTab.Changes {
        // A sidebar selection has already loaded its diff. Rescanning here
        // blocked the window and discarded the user's in-progress note.
        if switching && dir.len > 0 && app.diff_annotating_line < 0 { schedule_git_refresh(app, now); }
        app.pty_focused = false;
        if app.diff_annotating_line >= 0 { app.active_editor_id = ED_NOTE; }
        else if app.active_editor_id != ED_COMMIT { app.active_editor_id = ED_NONE; }
    } else if tab == AppsTab.Files {
        if dir.len > 0 && app.files.len == 0 && find_worktree_idx(app, app.active_worktree_id) >= 0 {
            scan_workspace_files(app, dir);
        }
        app.pty_focused = false;
        if app.editor_doc >= 0 && app.editor_doc < app.documents.len && !is_photo(app, app.editor_doc) &&
           app.review_doc < 0 && app.active_editor_id != ED_FIND && app.active_editor_id != ED_REPLACE {
            app.active_editor_id = ED_CODE;
        }
    } else if tab == AppsTab.Terminal {
        let ti = apps_ensure_terminal(app);
        if ti >= 0 {
            let tid = app.tabs[ti].id;
            let key = selected_shell(app, tid);
            bind_terminal_input(app, key);
            if app.run_shells { let _ = start_terminal(app, key, now); }
            app.pty_focused = true;
            app.active_editor_id = ED_NONE;
        }
    } else if tab == AppsTab.Browser {
        var bi = apps_find_tab_of_kind(app, PaneKind.Browser);
        if bi < 0 { bi = apps_create_browser(app, app.focused_group); }
        app.pty_focused = false;
        if bi >= 0 {
            let wi = web_index(app, app.tabs[bi].id);
            if wi >= 0 && app.web_tabs[wi].url.len == 0 { web_address(app, wi); }
        }
    } else {
        apps_focus_chat(app);
    }
}

fn apps_close_tab(app: AppState&, slot: i64, now: i64) {
    if slot < 1 || slot > APPS_LAST_SLOT { return; }
    if slot==5 { app.context_panel.report= -1; }
    app.apps_open_mask &= ~(1 << slot);
    if apps_tab_slot(app.apps_tab) != slot { return; }
    // Prefer the next item in the strip, then the closest one on the left.
    var next = 0;
    for s in 1..APPS_LAST_SLOT+1 {
        if (app.apps_open_mask & (1 << s)) != 0 {
            next = s;
            if s > slot { break; }
        }
    }
    apps_open_tab(app, apps_slot_tab(next), now);
}

// Reopening a page restores its URL, not the in-progress address or the
// captured frames backing web annotations. Hiding the panel keeps both.
fn apps_browser_close_blocked(app: AppState&, tid: i64, now: i64) -> bool {
    let i = web_index(app, tid);
    if i < 0 { return false; }
    let page = app.web_tabs[i];
    if page.design.editing || page.design.count > 0 {
        show_toast(app, tr(app.zh_locale, "网页仍有批注，请先清除批注或隐藏面板", "Clear page notes before closing, or hide the panel"), true, now);
        return true;
    }
    let bound = app.web_editing == tid;
    let draft = if bound { ed_address.text[..] } else { app.txt(page.draft) };
    if (bound && ed_address.composing) || (draft.len > 0 && !str_eq(draft, app.txt(page.url))) {
        show_toast(app, tr(app.zh_locale, "请先打开输入的网址，或在地址栏按 Esc 取消", "Open the typed address or press Esc in the address bar to discard it"), true, now);
        return true;
    }
    false
}

fn apps_compact_list_visible(app: AppState&) -> bool {
    // A list-only panel can become a split view during a resize. If the user
    // then focuses the editor, shrinking it again must keep that field visible.
    if app.apps_tab == AppsTab.Files && (app.active_editor_id == ED_CODE ||
       app.active_editor_id == ED_FIND || app.active_editor_id == ED_REPLACE) { return false; }
    if app.apps_tab == AppsTab.Changes && app.active_editor_id == ED_NOTE { return false; }
    app.apps_compact_list
}

fn apps_panel_dispatch(app: AppState&, act: i64, now: i64) -> bool {
    if act == ACT_APPS_TOGGLE {
        if app.apps_panel_open && app.top_view == TopView.Workspace {
            apps_leave_input(app);
            app.apps_panel_open = false;
            app.apps_fullscreen = false;
            apps_focus_chat(app);
        } else { apps_open_tab(app, app.apps_tab, now); }
        let _ = save_default_state(app);
        return true;
    }
    if act == ACT_APPS_FULLSCREEN {
        if !app.apps_panel_open || app.active_editor_id == ED_COMPOSER { apps_open_tab(app, app.apps_tab, now); }
        app.apps_fullscreen = !app.apps_fullscreen;
        if app.apps_fullscreen && app.active_editor_id == ED_COMPOSER { app.active_editor_id = ED_NONE; }
        if !app.apps_fullscreen && app.apps_tab == AppsTab.Empty { apps_focus_chat(app); }
        return true;
    }
    if act == ACT_APPS_LAUNCHER {
        apps_open_tab(app, AppsTab.Empty, now);
        return true;
    }
    if act >= ACT_APPS_SELECT_BASE + 1 && act <= ACT_APPS_SELECT_BASE + APPS_LAST_SLOT {
        if act==ACT_APPS_SELECT_BASE+5 && !context_available(app,app.context_panel.report) { return false; }
        let slot = act - ACT_APPS_SELECT_BASE;
        apps_open_tab(app, apps_slot_tab(slot), now);
        return true;
    }
    if act >= ACT_APPS_CLOSE_BASE + 1 && act <= ACT_APPS_CLOSE_BASE + APPS_LAST_SLOT {
        let slot = act - ACT_APPS_CLOSE_BASE;
        if slot == apps_tab_slot(AppsTab.Browser) {
            let ti = apps_find_tab_of_kind(app, PaneKind.Browser);
            if ti >= 0 {
                let tid = app.tabs[ti].id;
                // Use the same page disposal and recently-closed history as
                // Cmd+W. Only the last background page needs its pill removed
                // here: close_tab handles the active page and its successor.
                if !close_tab(app, tid, now) { return false; }
                if apps_find_tab_of_kind(app, PaneKind.Browser) >= 0 || (app.apps_open_mask & (1 << slot)) == 0 {
                    return true;
                }
            }
        }
        apps_close_tab(app, slot, now);
        return true;
    }
    if act == ACT_APPS_TOGGLE_FILES_TREE || act == ACT_APPS_TOGGLE_CHANGES_LIST {
        if compute_effective_layout(app).right_w < 520.0 {
            app.apps_compact_list = !apps_compact_list_visible(app);
            if app.apps_compact_list { app.active_editor_id = ED_NONE; }
            else { apps_open_tab(app, app.apps_tab, now); }
        } else if act == ACT_APPS_TOGGLE_FILES_TREE {
            app.apps_files_tree_open = !app.apps_files_tree_open;
        } else {
            app.apps_changes_list_open = !app.apps_changes_list_open;
            if !app.apps_changes_list_open && app.active_editor_id == ED_COMMIT { app.active_editor_id = ED_NONE; }
        }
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
    if slot == 5 { return str(tr(zh,"上下文用量","Context usage")); }
    if slot == 6 { return str(tr(zh,"画布","Canvas")); }
    str(tr(zh, "浏览器", "Browser"))
}

fn apps_tab_icon(slot: i64) -> i64 {
    if slot == 1 { return ICON_DIFF; }
    if slot == 2 { return ICON_FILE; }
    if slot == 3 { return ICON_TERMINAL; }
    if slot == 5 { return ICON_MODEL_CUBE; }
    if slot == 6 { return ICON_CANVAS; }
    ICON_BROWSER
}

fn apps_launcher_tile(ui: kgpui::Elements&, parent: i64, th: Theme, slot: i64, title: const u8[:], ax: const u8[:], height: f32) {
    let card = kgpui::div(APPS_LAUNCH_NODE + slot).flex_col().items_center().justify_center().w(120).h(height).flex_shrink_0()
        .gap(8).rounded(12).bg(th.bg_canvas).border_1().border_color(th.border_subtle)
        .accessible(kgpui::Role.Button).on_click(ACT_APPS_SELECT_BASE + slot)
        .hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring);
    let _ = ui.container(parent, card, ax) { u, box =>
        let _ = el_icon(u, box, apps_tab_icon(slot), 18, th.ink_muted);
        let _ = u.child(box, kgpui::div(uid()).w_full().h(20).line_height(20).text_size(14).font_weight(500)
            .text_color(th.ink_primary).text_center().whitespace_nowrap(), title);
    };
}

fn apps_launcher(ui: kgpui::Elements&, parent: i64, th: Theme, zh: bool, width: f32, height: f32) {
    // Reserve a 12pt outer inset. The incomplete final row shares the first
    // row's left edge, and compact windows keep every launch action visible.
    let cols = if width >= 408 { 3 } else if width >= 276 { 2 } else { 1 };
    let slots = [2, 1, 3, 4, 6];
    let rows = (slots.len + cols - 1) / cols;
    let cell_h: f32 = clamp(floor((height - 24.0 - 12.0 * (rows - 1)) / rows), 48.0, 96.0);
    let grid_w: f32 = 132.0 * cols - 12.0;
    let titles = [tr(zh, "文件", "Files"), tr(zh, "更改", "Changes"), tr(zh, "终端", "Terminal"), tr(zh, "浏览器", "Browser"), tr(zh, "画布", "Canvas")];
    let labels = ["Launch Files", "Launch Changes", "Launch Terminal", "Launch Browser", "Launch Canvas"];
    let _ = ui.container(parent, kgpui::div(uid()).flex_col().items_center().justify_center().flex_1().h_full().gap(12).bg(th.bg_canvas)) { u, center =>
        for row in rows {
            let _ = u.container(center, kgpui::div(uid()).flex_row().w(grid_w).h(cell_h).gap(12).flex_shrink_0()) { v, strip =>
                for col in cols {
                    let index = row * cols + col;
                    if index < slots.len {
                        apps_launcher_tile(v, strip, th, slots[index], titles[index], labels[index], cell_h);
                    }
                }
            };
        }
    };
}

fn apps_list_pager(ui: kgpui::Elements&, parent: i64, th: Theme, files: bool, first: i64, count: i64) {
    if count <= CHANGE_PAGE_SIZE { return; }
    let end = min(count, first + CHANGE_PAGE_SIZE);
    let prev = if files { ACT_INSPECT_PREV } else { ACT_CHANGE_PREV };
    let next = if files { ACT_INSPECT_NEXT } else { ACT_CHANGE_NEXT };
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().h(32).px(6)
        .border_t_1().border_color(th.border_subtle).flex_shrink_0()) { u, row =>
        let _ = el_icon_btn(u, row, ICON_ARROW_LEFT, th, if first > 0 { prev } else { 0 }, false, 22, 12, "Previous files");
        let _ = el_nowrap(u, row, str(first + 1, "–", end, " / ", count), 11, th.ink_muted);
        let _ = el_icon_btn(u, row, ICON_ARROW_RIGHT, th, if end < count { next } else { 0 }, false, 22, 12, "Next files");
    };
}

fn apps_changes_sidebar(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, w: f32) {
    let zh = app.zh_locale;
    let wi = find_worktree_idx(app, app.active_worktree_id);
    let branch = if wi >= 0 && app.worktrees[wi].branch.len > 0 { app.txt(app.worktrees[wi].branch) } else { "local" };
    var staged_n = 0;
    var tracked_changes = false;
    var add_n = 0;
    var del_n = 0;
    for df in app.diff_files {
        if df.worktree_id != app.active_worktree_id { continue; }
        if df.staged { staged_n++; }
        if df.working && df.status_code != '?' { tracked_changes = true; }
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
                let _ = el_pill_btn(a, row, tr(zh, "暂存已跟踪", "Stage tracked"), 0, th, if tracked_changes { ACT_GIT_STAGE_ALL } else { 0 }, false, false, 24, "Stage Tracked");
                let can_commit = staged_n > 0 && !ed_commit.composing && trim_slice(ed_commit.text).len > 0;
                let _ = el_pill_btn(a, row, tr(zh, "提交", "Commit"), 0, th, if can_commit { ACT_GIT_COMMIT } else { 0 }, can_commit, false, 24, "Commit Staged");
            };
        };

        // Changed files list
        let first = app.changes_page * CHANGE_PAGE_SIZE;
        let _ = u.container(side, kgpui::div(9005).track_scroll(app.right_scroll)
            .flex_col().flex_1().w_full().min_h(0).p(6).gap(1).overflow_hidden()) { v, list =>
            let all_active = app.review.all;
            let _ = v.container(list, kgpui::div(uid()).flex_row().items_center().gap(7).w_full().h(28).px(8).rounded(7).flex_shrink_0()
                .bg(if all_active { th.bg_active } else { rgba(0, 0, 0, 0) })
                .hover(th.bg_hover).pressed(th.bg_active).on_click(REVIEW_ALL), "Review All Changes") { a, row =>
                let _ = el_icon(a, row, ICON_DIFF, 13, if all_active { th.ink_primary } else { th.ink_muted });
                let _ = el_label_grow(a, row, tr(zh, "查看全部差异", "All changes"), 12, if all_active { th.ink_primary } else { th.ink_secondary }, 500);
            };
            var shown = 0;
            for i in first..min(first + CHANGE_PAGE_SIZE, app.diff_files.len) {
                let df = app.diff_files[i];
                if df.worktree_id != app.active_worktree_id { continue; }
                let sel = !all_active && app.active_diff_file == i;
                let rel = app.txt(df.path);
                let st_col = if df.status_code == 'A' || df.status_code == '?' { th.git_added }
                    else if df.status_code == 'D' { th.git_deleted } else { th.git_modified };
                let _ = v.container(list, kgpui::div(uid()).flex_row().items_center().gap(5).w_full().h(28).pl(8).pr(3).rounded(7).flex_shrink_0()
                    .bg(if sel { th.bg_active } else { rgba(0, 0, 0, 0) })
                    .hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_DIFF_FILE_BASE + i), str("Diff: ", rel)) { a, row =>
                    let _ = el_label_grow(a, row, path_basename(rel), 12, if sel { th.ink_primary } else { th.ink_secondary }, if sel { 500 } else { 400 });
                    if df.additions > 0 { let _ = el_nowrap(a, row, str("+", df.additions), 11, th.git_added, 500); }
                    if df.deletions > 0 { let _ = el_nowrap(a, row, str("-", df.deletions), 11, th.git_deleted, 500); }
                    let _ = el_nowrap(a, row, if df.status_code == '?' { "U" } else if df.status_code == 'A' { "A" } else if df.status_code == 'D' { "D" } else { "M" }, 11, st_col, 600);
                    let _ = el_icon_btn(a, row, if df.staged { ICON_CHECK } else { ICON_PLUS }, th, ACT_DIFF_STAGE_BASE + i,
                        df.staged, 21, 12, str(if df.staged { "Unstage " } else { "Stage " }, rel));
                };
                shown++;
            }
            if shown == 0 {
                let _ = v.container(list, kgpui::div(uid()).flex_col().items_center().justify_center().w_full().py(24).gap(4)) { a, empty =>
                    let _ = el_nowrap(a, empty, tr(zh, "工作区干净", "Working tree clean"), 12, th.ink_muted, 500);
                };
            }
        };
        apps_list_pager(u, side, th, false, first, app.diff_files.len);
    };
}

fn apps_files_sidebar(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, w: f32) {
    let zh = app.zh_locale;
    let _ = ui.container(parent, kgpui::div(uid()).flex_col().w(w).h_full().min_h(0).flex_shrink_0()
        .bg(th.bg_app_canvas).border_r_1().border_color(th.border_subtle).overflow_hidden()) { u, side =>
        let _ = u.container(side, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().h(36).px(10).gap(6)
            .border_b_1().border_color(th.border_subtle).flex_shrink_0()) { v, top =>
            let _ = el_label_grow(v, top, tr(zh, "文件", "Files"), 12, th.ink_secondary, 500);
            let _ = el_icon_btn(v, top, ICON_REFRESH, th, ACT_FILES_REFRESH, false, 22, 12, "Refresh Files");
            let _ = el_icon_btn(v, top, ICON_SEARCH, th, ACT_QUICK_OPEN, false, 22, 12, "Find File");
        };
        let first = app.tree_page * CHANGE_PAGE_SIZE;
        let _ = u.container(side, kgpui::div(9005).track_scroll(app.right_scroll)
            .flex_col().flex_1().w_full().min_h(0).p(6).gap(1).overflow_hidden()) { v, list =>
            let cur_path = if app.editor_doc >= 0 && app.editor_doc < app.documents.len { app.txt(app.documents[app.editor_doc].path) } else { "" };
            for i in first..min(first + CHANGE_PAGE_SIZE, app.files.len) {
                let f = app.files[i];
                let rel = tree_text(app, f.path);
                let name = tree_text(app, f.name);
                let sel = !f.is_dir && cur_path.len > 0 && str_eq(rel, cur_path);
                let indent: f32 = 8.0 + min(5, f.depth) * 12.0;
                let _ = v.container(list, kgpui::div(uid()).flex_row().items_center().gap(6).w_full().h(26).pl(indent).pr(8).rounded(6).flex_shrink_0()
                    .bg(if sel { th.bg_active } else { rgba(0, 0, 0, 0) })
                    .hover(th.bg_hover).pressed(th.bg_active)
                    .on_click(ACT_FILE_OPEN_BASE + i),
                    str(if f.is_dir { "Folder: " } else { "File: " }, rel)) { a, row =>
                    let folder = if f.is_dir && open_folder_idx(app, rel) >= 0 { ICON_CHEVRON_DOWN } else { ICON_CHEVRON_RIGHT };
                    let _ = el_icon(a, row, if f.is_dir { folder } else { ICON_FILE }, 12, if sel { th.ink_primary } else { th.ink_muted });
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
        apps_list_pager(u, side, th, true, first, app.files.len);
    };
}

fn apps_tab_count(app: AppState&) -> i64 {
    var count: i64 = 0;
    let active = apps_tab_slot(app.apps_tab);
    for s in 1..APPS_LAST_SLOT+1 {
        if (app.apps_open_mask & (1 << s)) != 0 || active == s { count++; }
    }
    count
}

fn apps_header_height(width: f32, count: i64) -> f32 {
    if (width < 340.0 && count >= 2) || (width<380 && count>=5) || (width<520 && count>=6) { 68.0 } else { HEADER_H }
}

fn build_apps_panel(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout) {
    let rw = if app.apps_fullscreen { max(320.0, app.viewport_w - eff.left_w - (if eff.left_w >= 4.0 { 1.0 } else { 0.0 })) } else { eff.right_w };
    if rw < 4.0 { return; }
    let zh = app.zh_locale;

    let outer = kgpui::div(APPS_PANEL_NODE).flex_col().w(rw).h_full().min_w(0).min_h(0).flex_shrink_0().overflow_hidden()
        .bg(th.bg_app_canvas).accessible(kgpui::Role.Region);
    let _ = ui.container(parent, outer, "Apps Panel") { u, panel =>
        let compact = rw < 520.0;
        let has_doc = app.editor_doc >= 0 && app.editor_doc < app.documents.len;
        let has_side_toggle = app.apps_tab == AppsTab.Changes || (app.apps_tab == AppsTab.Files && (!compact || has_doc));
        let active_slot = apps_tab_slot(app.apps_tab);
        let open_cnt = apps_tab_count(app);
        // Keep the launcher and every close button reachable down to 220pt.
        // At the minimum window width put global controls on a second row.
        let header_h = apps_header_height(rw, open_cnt);
        let stacked = header_h > HEADER_H;
        let inset_px: f32 = if stacked { 6.0 } else { 10.0 };
        let title_inset: f32 = if app.apps_fullscreen { max(inset_px,title_content_left(app,eff)) } else { inset_px };
        let tabs_below=stacked && open_cnt>=6 && title_inset>inset_px;
        let pl_inset=if tabs_below { inset_px } else { title_inset };
        // Move the launcher beside the other controls when six pills
        // would otherwise clip it at the minimum panel width.
        let move_plus=stacked && open_cnt>=6 && rw-pl_inset-inset_px<238;
        var header = kgpui::div(if app.apps_fullscreen && eff.traffic_in_center { ID_TITLE_DRAG } else { uid() })
            .items_center().justify_between().w_full().pl(pl_inset).pr(inset_px).flex_shrink_0();
        header = if app.apps_tab == AppsTab.Empty { header.bg(th.bg_canvas) }
            else { header.bg(th.bg_app_canvas).border_b_1().border_color(th.border_subtle) };
        header = if stacked { header.flex_col().h(header_h).py(4).gap(4) } else { header.flex_row().h(header_h).gap(6) };
        if tabs_below { header=header.flex_col_reverse(); }
        let _ = u.container(panel, header) { u2, hdr =>
            var tabs = kgpui::div(uid()).flex_row().items_center().gap(3).min_w(0).overflow_hidden();
            tabs = if stacked { tabs.w_full().h(28) } else { tabs.flex_1() };
            let _ = u2.container(hdr, tabs) { u3, strip =>
                let ctrls_w: f32 = if stacked { 0.0 } else if has_side_toggle { 98.0 } else { 66.0 };
                let launcher_w:f32=if move_plus { 0.0 } else { 31.0 };
                let strip_avail = rw - pl_inset - inset_px - ctrls_w - launcher_w - 3.0 * max(0,open_cnt-1);
                let tight=open_cnt>=5 && strip_avail<40.0*open_cnt;
                let tab_max_w = clamp(floor(strip_avail / max(1, open_cnt)), if tight { 32.0 } else { 40.0 }, 168.0);
                let compact_tab = tab_max_w < 112.0;
                let icon_only = tab_max_w < 76.0;
                let tab_px: f32 = if tight { 1.0 } else if icon_only { 4.0 } else if compact_tab { 5.0 } else { 9.0 };
                let tab_gap: f32 = if tight { 1.0 } else if compact_tab { 3.0 } else { 6.0 };
                let tab_ic: f32 = if compact_tab { 12.0 } else { 13.0 };
                let label_max_w = max(14.0, tab_max_w - tab_px * 2.0 - tab_gap * 2.0 - tab_ic - 16.0 - 2.0);
                for slot in 1..APPS_LAST_SLOT+1 {
                    if (app.apps_open_mask & (1 << slot)) == 0 && active_slot != slot { continue; }
                    let on = active_slot == slot;
                    let title = apps_tab_title(app, slot);
                    let tab_el = kgpui::div(APPS_TAB_NODE + slot).flex_row().items_center().justify_center()
                        .gap(tab_gap).h(28).px(tab_px).min_w(min(48.0, tab_max_w)).max_w(tab_max_w).rounded(8).flex_shrink_0()
                        .bg(if on { th.bg_active } else { rgba(0, 0, 0, 0) })
                        .hover(if on { th.bg_active_hover } else { th.bg_hover }).pressed(th.bg_active)
                        .accessible(kgpui::Role.Tab).aria_selected(on).on_click(ACT_APPS_SELECT_BASE + slot);
                    let _ = u3.container(strip, tab_el, str("App Tab: ", title)) { a, pill =>
                        let _ = el_icon(a, pill, apps_tab_icon(slot), tab_ic, if on { th.ink_primary } else { th.ink_muted });
                        if !icon_only {
                            let _ = a.child(pill, kgpui::div(uid()).min_w(0).max_w(label_max_w).text_size(13).line_height(18).font_weight(if on { 500 } else { 418 })
                                .text_color(if on { th.ink_primary } else { th.ink_secondary }).whitespace_nowrap().truncate(), title);
                        }
                        let _ = el_icon_btn(a, pill, ICON_CLOSE, th, ACT_APPS_CLOSE_BASE + slot, false, 16, 10, str("Close App Tab: ", title), APPS_CLOSE_NODE + slot);
                    };
                }
                if !move_plus { let _ = el_icon_btn(u3, strip, ICON_PLUS, th, ACT_APPS_LAUNCHER, false, 28, 13, "App Launcher"); }
            };
            var tools = kgpui::div(uid()).flex_row().items_center().gap(4).flex_shrink_0();
            if stacked { tools = tools.w_full().pl(if tabs_below { title_inset-inset_px } else { 6.0 }); }
            let _ = u2.container(hdr, tools) { u3, ctrls =>
                if stacked {
                    let name = if active_slot > 0 { apps_tab_title(app, active_slot) } else { str(tr(zh, "应用", "Apps")) };
                    let _ = el_label_grow(u3, ctrls, name, 13, th.ink_secondary, 418);
                }
                if move_plus { let _=el_icon_btn(u3,ctrls,ICON_PLUS,th,ACT_APPS_LAUNCHER,false,28,13,"App Launcher"); }
                if app.apps_tab == AppsTab.Changes {
                    let visible = if compact { apps_compact_list_visible(app) } else { app.apps_changes_list_open };
                    let _ = el_icon_btn(u3, ctrls, ICON_SIDEBAR_LEFT, th, ACT_APPS_TOGGLE_CHANGES_LIST, visible, 28, 13, "Toggle Changes List");
                } else if app.apps_tab == AppsTab.Files && has_side_toggle {
                    let visible = if compact { apps_compact_list_visible(app) } else { app.apps_files_tree_open };
                    let _ = el_icon_btn(u3, ctrls, ICON_SIDEBAR_LEFT, th, ACT_APPS_TOGGLE_FILES_TREE, visible, 28, 13, "Toggle Files Tree");
                }
                let _ = el_icon_btn(u3, ctrls, if app.apps_fullscreen { ICON_COLLAPSE } else { ICON_EXPAND }, th, ACT_APPS_FULLSCREEN, app.apps_fullscreen, 28, 13,
                    if app.apps_fullscreen { "Exit Full Screen" } else { "Enter Full Screen" });
                let _ = el_icon_btn(u3, ctrls, ICON_SIDEBAR_RIGHT, th, ACT_APPS_TOGGLE, false, 28, 14, "Hide Apps");
            };
        };

        // Main Apps Panel Content (`--cursor-pane`: #191919 dark / #FFFFFF light)
        let _ = u.container(panel, kgpui::div(uid()).flex_row().flex_1().w_full().min_w(0).min_h(0).overflow_hidden().bg(th.editor_surface)) { u2, body =>
            match app.apps_tab {
                Context => context_report(u2,body,app,th,rw),
                Canvas => build_canvas(u2,body,app,th,rw),
                Empty => {
                    apps_launcher(u2, body, th, zh, rw, app.viewport_h - header_h);
                },
                Changes => {
                    let show_side = if compact { apps_compact_list_visible(app) } else { app.apps_changes_list_open };
                    let side_w: f32 = if !show_side { 0.0 } else if compact { rw } else { clamp(rw * 0.30, 196.0, 240.0) };
                    if show_side { apps_changes_sidebar(u2, body, app, th, side_w); }
                    if side_w < rw { build_diff_or_editor_pane(u2, body, app, th, false, rw - side_w, 0); }
                },
                Files => {
                    let show_tree = if compact { apps_compact_list_visible(app) || !has_doc } else { app.apps_files_tree_open };
                    let tree_w: f32 = if !show_tree { 0.0 } else if compact { rw } else { clamp(rw * 0.28, 184.0, 232.0) };
                    if show_tree { apps_files_sidebar(u2, body, app, th, tree_w); }
                    let ed_w = rw - tree_w;
                    if has_doc && ed_w > 0 {
                        if is_photo(app, app.editor_doc) { photo_preview(u2, body, app, th, app.editor_doc); }
                        else { build_diff_or_editor_pane(u2, body, app, th, true, ed_w, 0); }
                    } else if ed_w > 0 {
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
                    } else if find_worktree_idx(app, app.active_worktree_id) >= 0 {
                        let _ = u2.container(body, kgpui::div(uid()).flex_col().items_center().justify_center().flex_1().h_full()) { v, empty =>
                            let _ = el_pill_btn(v, empty, tr(zh, "启动终端", "Start terminal"), ICON_TERMINAL, th, ACT_NEW_TERMINAL, true, false, 28);
                        };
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
