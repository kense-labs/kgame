namespace kwrok;
import kgpui;
import gfx;
import math;
import std;

// Grok Build–aligned anchored popovers with exact 200ms --ease-sharp physics
// (cubic-bezier(0.165, 0.84, 0.44, 1)), 0.97 -> 1.0 scale, 4px directional lift,
// and triple-layered elevation shadows:
//   1. Account & Preferences Menu (Sidebar bottom-left `[K] Kwork`)
//   2. Customize Sidebar Menu (Sidebar bottom-right `[≡]`)
//   3. Inline Project & Worktree Picker (Composer top `[Project ⌄]`)
//   4. Inline Environment & Local Access Picker (Composer top `[💻 This Mac ⌄]`)

let GROK_POP_NONE: i64 = 0;
let GROK_POP_ACCOUNT: i64 = 1;
let GROK_POP_SIDEBAR: i64 = 2;
let GROK_POP_PROJECT: i64 = 3;
let GROK_POP_ENV: i64 = 4;

let GROK_POP_NODE: i64 = 9780;
let GROK_POP_BACKDROP: i64 = 9781;
let COMPOSER_PROJECT_BTN: i64 = 9784;
let COMPOSER_ENV_BTN: i64 = 9790;

let ACT_GROK_ACCOUNT: i64 = 4100;
let ACT_GROK_SIDEBAR: i64 = 4101;
let ACT_GROK_PROJECT: i64 = 4102;
let ACT_GROK_ENV: i64 = 4103;
let ACT_GROK_DISMISS: i64 = 4104;
let ACT_GROK_FILTER_ALL: i64 = 4105;
let ACT_GROK_FILTER_WT: i64 = 4106;
let ACT_GROK_FILTER_UNREAD: i64 = 4107;
let ACT_GROK_TOGGLE_PROJECTS: i64 = 4108;
let ACT_GROK_MARK_ALL_READ: i64 = 4109;
let ACT_GROK_ENV_PERM_BASE: i64 = 4110; // + 0..2
let ACT_GROK_WT_SELECT_BASE: i64 = 4120; // + 0..15
let ACT_GROK_OPEN_SETTINGS: i64 = 4140;
let ACT_GROK_OPEN_APPEARANCE: i64 = 4141;
let ACT_GROK_OPEN_SHORTCUTS: i64 = 4142;
let ACT_GROK_OPEN_TASKS: i64 = 4143;
let ACT_GROK_OPEN_WORKTREES: i64 = 4144;
let ACT_GROK_OPEN_FOLDER: i64 = 4145;
let ACT_GROK_CREATE_WT: i64 = 4146;
let ACT_GROK_JUMP: i64 = 4147;
let ACT_GROK_TOGGLE_THEME: i64 = 4148;
let ACT_GROK_TOGGLE_LANG: i64 = 4149;
let ACT_GROK_TOGGLE_STATUS: i64 = 4150;
let ACT_GROK_FLOAT_TERM: i64 = 4151;
let ACT_GROK_GO_HOME: i64 = 4152;

struct GrokPopoverState {
    kind: i64 = 0,
    last_kind: i64 = 0,
    group: i64 = 0,
    anchor: kgpui::Rect = kgpui::Rect { .. },
    motion: MenuMotion = MenuMotion { .. },
}

var grok_pop = GrokPopoverState { .. };

fn grok_pop_open() -> bool {
    grok_pop.kind != GROK_POP_NONE
}

fn grok_pop_hide(now: i64, reduced: bool = false) {
    if grok_pop.kind == GROK_POP_NONE { return; }
    grok_pop.last_kind = grok_pop.kind;
    grok_pop.kind = GROK_POP_NONE;
    let _ = menu_step(grok_pop.motion, false, now, reduced);
}

fn grok_pop_open_kind(app: AppState&, kind: i64, now: i64) {
    if grok_pop.kind == kind {
        grok_pop_hide(now, app.reduced_motion);
        return;
    }
    close_popovers(app);
    grok_pop.kind = kind;
    grok_pop.last_kind = kind;
    grok_pop.group = app.focused_group;
    let _ = menu_step(grok_pop.motion, true, now, app.reduced_motion);
}

fn grok_pop_tick(app: AppState&, now: i64) -> bool {
    let open = grok_pop.kind != GROK_POP_NONE;
    if !open && grok_pop.motion.value <= 0.001 && !grok_pop.motion.opened {
        grok_pop.last_kind = GROK_POP_NONE;
        return false;
    }
    if open && (app.palette_open || app.create_modal_open || app.floating_terminal_open) {
        grok_pop_hide(now, app.reduced_motion);
    }
    if open && (grok_pop.kind == GROK_POP_PROJECT || grok_pop.kind == GROK_POP_ENV) && app.top_view != TopView.Workspace {
        grok_pop_hide(now, app.reduced_motion);
    }
    let old = grok_pop.motion.value;
    let moving = menu_step(grok_pop.motion, grok_pop.kind != GROK_POP_NONE, now, app.reduced_motion);
    moving || old != grok_pop.motion.value
}

fn sync_grok_pop_anchor(app: AppState&, tree: kgpui::Tree&) -> bool {
    let k = if grok_pop.kind != GROK_POP_NONE { grok_pop.kind } else { grok_pop.last_kind };
    if k == GROK_POP_NONE { return false; }
    let node_id = if k == GROK_POP_ACCOUNT { SIDEBAR_TOOLS + 3 }
        else if k == GROK_POP_SIDEBAR { SIDEBAR_TOOLS + 4 }
        else if k == GROK_POP_PROJECT { COMPOSER_PROJECT_BTN + grok_pop.group }
        else { COMPOSER_ENV_BTN + grok_pop.group };
    let r = element_rect(tree, node_id);
    if r.w > 0 && r != grok_pop.anchor {
        grok_pop.anchor = r;
        return true;
    }
    false
}

fn grok_pop_events(app: AppState&, events: const gfx::Event[:], now: i64) -> bool {
    if grok_pop.kind == GROK_POP_NONE { return false; }
    for e in events {
        if e.kind == gfx::EVENT_FOCUS_LOST {
            grok_pop_hide(now, app.reduced_motion);
            return true;
        }
        if e.kind == gfx::EVENT_KEY && e.down && e.scancode == gfx::scancode("Escape") {
            grok_pop_hide(now, app.reduced_motion);
            return true;
        }
    }
    false
}

// Returns 0 when handled locally, -1 when ignored, or a positive action ID to forward cleanly inside handle_action.
fn grok_pop_dispatch(app: AppState&, act: i64, now: i64) -> i64 {
    if act == ACT_GROK_ACCOUNT {
        grok_pop_open_kind(app, GROK_POP_ACCOUNT, now);
        return 0;
    }
    if act == ACT_GROK_SIDEBAR {
        grok_pop_open_kind(app, GROK_POP_SIDEBAR, now);
        return 0;
    }
    if act == ACT_GROK_PROJECT {
        if app.worktrees.len == 0 { return ACT_OPEN_FOLDER; }
        grok_pop_open_kind(app, GROK_POP_PROJECT, now);
        return 0;
    }
    if act == ACT_GROK_ENV {
        grok_pop_open_kind(app, GROK_POP_ENV, now);
        return 0;
    }
    if act == ACT_GROK_DISMISS {
        grok_pop_hide(now, app.reduced_motion);
        return 0;
    }
    if act == ACT_GROK_FILTER_ALL || act == ACT_GROK_FILTER_WT || act == ACT_GROK_FILTER_UNREAD {
        app.sidebar_chat_filter = act - ACT_GROK_FILTER_ALL;
        grok_pop_hide(now, app.reduced_motion);
        return 0;
    }
    if act == ACT_GROK_TOGGLE_PROJECTS {
        app.sidebar_show_projects = !app.sidebar_show_projects;
        return 0;
    }
    if act == ACT_GROK_MARK_ALL_READ {
        var cleared = 0;
        for i in app.sessions.len {
            if app.sessions[i].unread {
                app.sessions[i].unread = false;
                cleared++;
            }
        }
        grok_pop_hide(now, app.reduced_motion);
        show_toast(app, if cleared > 0 { tr(app.zh_locale, "已将全部聊天标为已读", "Marked all chats as read") } else { tr(app.zh_locale, "暂无未读聊天", "All chats are already read") }, false, now);
        return 0;
    }
    if act >= ACT_GROK_ENV_PERM_BASE && act < ACT_GROK_ENV_PERM_BASE + 3 {
        let mode = act - ACT_GROK_ENV_PERM_BASE;
        let sid = active_session_id(app);
        let si = find_session_idx(app, sid);
        if si >= 0 {
            app.sessions[si].permission = if mode == 0 { PermissionMode.FullAccess } else if mode == 1 { PermissionMode.AskBeforeEdits } else { PermissionMode.PlanOnly };
            app.sessions[si].planning = mode == 2;
            if mode == 2 { app.sessions[si].multitask = false; }
            let _ = save_chat_preferences(app, si);
        }
        grok_pop_hide(now, app.reduced_motion);
        return 0;
    }
    if act >= ACT_GROK_WT_SELECT_BASE && act < ACT_GROK_WT_SELECT_BASE + 16 {
        let idx = act - ACT_GROK_WT_SELECT_BASE;
        grok_pop_hide(now, app.reduced_motion);
        if idx >= 0 && idx < app.worktrees.len {
            return ACT_SELECT_WT_BASE + app.worktrees[idx].id;
        }
        return 0;
    }
    if act == ACT_GROK_OPEN_SETTINGS {
        grok_pop_hide(now, app.reduced_motion);
        app.settings_section = SettingsSection.Providers;
        return ACT_NAV_SETTINGS;
    }
    if act == ACT_GROK_OPEN_APPEARANCE {
        grok_pop_hide(now, app.reduced_motion);
        app.settings_section = SettingsSection.Appearance;
        return ACT_NAV_SETTINGS;
    }
    if act == ACT_GROK_OPEN_SHORTCUTS {
        grok_pop_hide(now, app.reduced_motion);
        app.settings_section = SettingsSection.Shortcuts;
        return ACT_NAV_SETTINGS;
    }
    if act == ACT_GROK_OPEN_TASKS {
        grok_pop_hide(now, app.reduced_motion);
        return ACT_NAV_TASKS;
    }
    if act == ACT_GROK_OPEN_WORKTREES {
        grok_pop_hide(now, app.reduced_motion);
        return ACT_NAV_WORKTREES;
    }
    if act == ACT_GROK_OPEN_FOLDER {
        grok_pop_hide(now, app.reduced_motion);
        return ACT_OPEN_FOLDER;
    }
    if act == ACT_GROK_CREATE_WT {
        grok_pop_hide(now, app.reduced_motion);
        return ACT_OPEN_CREATE_MODAL;
    }
    if act == ACT_GROK_JUMP {
        grok_pop_hide(now, app.reduced_motion);
        return ACT_JUMP;
    }
    if act == ACT_GROK_TOGGLE_THEME { return ACT_TOGGLE_THEME; }
    if act == ACT_GROK_TOGGLE_LANG { return ACT_TOGGLE_LANG; }
    if act == ACT_GROK_TOGGLE_STATUS { return ACT_TOGGLE_STATUS_BAR; }
    if act == ACT_GROK_FLOAT_TERM {
        grok_pop_hide(now, app.reduced_motion);
        return ACT_TOGGLE_FLOATING_TERM;
    }
    if act == ACT_GROK_GO_HOME {
        grok_pop_hide(now, app.reduced_motion);
        return ACT_NAV_WORKSPACE;
    }
    -1
}

fn grok_pop_section(ui: kgpui::Elements&, parent: i64, label: const u8[:], th: Theme) {
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().w_full().h(24).px(8).flex_shrink_0()) { u, row =>
        let _ = el_nowrap(u, row, label, FS_XS, th.ink_faint, 500);
    };
}

fn grok_pop_divider(ui: kgpui::Elements&, parent: i64, th: Theme) {
    let _ = ui.child(parent, kgpui::div(uid()).w_full().h(1).my(4).bg(th.border_subtle).flex_shrink_0());
}

fn grok_pop_row(ui: kgpui::Elements&, parent: i64, th: Theme, icon: i64, label: const u8[:],
                detail: const u8[:], checked: bool, act: i64, ax: const u8[:], accent_icon: bool = false) {
    let ic_col = if accent_icon { th.codex_accent } else if checked { th.ink_primary } else { th.ink_muted };
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).h(32).px(8).gap(8).rounded(7)
        .hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.MenuItem).aria_selected(checked).on_click(act), ax) { u, row =>
        if icon > 0 { let _ = el_icon(u, row, icon, 14, ic_col); }
        let _ = el_label_grow(u, row, label, FS_SMALL, th.ink_primary, if checked { 500 } else { 400 });
        if detail.len > 0 { let _ = el_nowrap(u, row, detail, FS_XS, th.ink_muted, 400); }
        if checked { let _ = el_icon(u, row, ICON_CHECK, 14, th.ink_primary); }
    };
}

fn build_grok_popovers(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let open = grok_pop.kind != GROK_POP_NONE;
    let p = grok_pop.motion.value;
    if !open && p <= 0.001 { return; }
    let kind = if open { grok_pop.kind } else { grok_pop.last_kind };
    if kind == GROK_POP_NONE { return; }

    let zh = app.zh_locale;
    let a = grok_pop.anchor;

    if open {
        var backdrop = kgpui::div(GROK_POP_BACKDROP).absolute().top(0).left(0).size_full()
            .accessible(kgpui::Role.Button).on_click(ACT_GROK_DISMISS, false);
        backdrop.cursor = kgpui::CursorStyle.Arrow;
        let _ = ui.child(parent, backdrop, "", "Dismiss Popover");
    }

    let wt_shown = min(app.worktrees.len, 8);
    let width: f32 = if kind == GROK_POP_ACCOUNT { 234.0 }
        else if kind == GROK_POP_SIDEBAR { 240.0 }
        else if kind == GROK_POP_PROJECT { 286.0 }
        else { 276.0 };
    let est_h: f32 = if kind == GROK_POP_ACCOUNT { 318.0 }
        else if kind == GROK_POP_SIDEBAR { 306.0 }
        else if kind == GROK_POP_PROJECT { 150.0 + wt_shown * 40.0 }
        else { 318.0 };

    let open_up = kind == GROK_POP_ACCOUNT || kind == GROK_POP_SIDEBAR || (a.y + a.h + est_h + 12.0 > app.viewport_h && a.y - est_h >= 12.0);
    let raw_x: f32 = if kind == GROK_POP_ACCOUNT { max(8.0, a.x) }
        else if kind == GROK_POP_SIDEBAR { max(8.0, a.x + a.w - width) }
        else { a.x };
    let x = clamp(raw_x, 8.0, max(8.0, app.viewport_w - width - 8.0));
    let raw_y: f32 = if open_up { a.y - est_h - 6.0 } else { a.y + a.h + 6.0 };
    let y = clamp(raw_y, 8.0, max(8.0, app.viewport_h - est_h - 8.0));
    let dy = if app.reduced_motion { 0.0 } else { (1.0 - p) * (if open_up { 4.0 } else { -4.0 }) };

    let ax_name = if kind == GROK_POP_ACCOUNT { "Account Menu" }
        else if kind == GROK_POP_SIDEBAR { "Customize Sidebar Menu" }
        else if kind == GROK_POP_PROJECT { "Project Picker Menu" }
        else { "Environment Picker Menu" };

    var card = kgpui::div(GROK_POP_NODE).absolute().left(x).top(y + dy).w(width)
        .flex_col().p(5).rounded(12).bg(th.popover).border_1().border_color(th.border)
        .opacity(p).centered_scale(if app.reduced_motion { 1.0 } else { 0.97 + 0.03 * p })
        .track_pointer().accessible(kgpui::Role.Menu);
    card.paint_only = !open;

    let _ = ui.container(parent, card, ax_name) { u, box =>
        let sh_a: f32 = if th.dark { 0.22 } else { 0.10 };
        let _ = u.set_shadows(box, [kgpui::elevation(4, 12, 0, sh_a), kgpui::elevation(2, 5, 0, sh_a), kgpui::elevation(1, 1, 0, sh_a * 0.7)]);

        if kind == GROK_POP_ACCOUNT {
            let _ = u.container(box, kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).px(8).py(8).gap(9).rounded(8)
                .hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_GROK_GO_HOME), "Account Workspace Header") { v, hdr =>
                let _ = v.container(hdr, kgpui::div(uid()).w(28).h(28).flex_shrink_0().rounded_full()
                    .bg(if th.dark { c_rgb(0x20302f) } else { c_rgb(0xdcece9) }).items_center().justify_center()) { w, av =>
                    let _ = el_nowrap(w, av, "K", 12, if th.dark { c_rgb(0x8cd5c7) } else { c_rgb(0x24685c) }, 600);
                };
                let _ = v.container(hdr, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(1)) { w, col =>
                    let _ = el_text(w, col, "Kwork", FS_BODY, th.ink_primary, 550);
                    let _ = el_text(w, col, str("Kar Local · ", app.sessions.len, tr(zh, " 个对话", " chats")), FS_XS, th.ink_muted);
                };
            };
            grok_pop_divider(u, box, th);
            grok_pop_row(u, box, th, if app.dark_mode { ICON_MOON } else { ICON_SUN },
                tr(zh, "外观主题", "Appearance"),
                if app.dark_mode { tr(zh, "深色", "Dark") } else { tr(zh, "浅色", "Light") },
                false, ACT_GROK_TOGGLE_THEME, "Quick Toggle Theme");
            grok_pop_row(u, box, th, ICON_GLOBE,
                tr(zh, "界面语言", "Language"),
                if zh { "中文" } else { "English" },
                false, ACT_GROK_TOGGLE_LANG, "Quick Toggle Language");
            grok_pop_row(u, box, th, ICON_FLOATING_PANEL,
                tr(zh, "显示状态栏", "Status bar"),
                "", app.show_status_bar, ACT_GROK_TOGGLE_STATUS, "Quick Toggle Status Bar");
            grok_pop_divider(u, box, th);
            grok_pop_row(u, box, th, ICON_SETTINGS, tr(zh, "偏好设置", "Settings"), "⌘,", false, ACT_GROK_OPEN_SETTINGS, "Account Open Settings");
            grok_pop_row(u, box, th, ICON_COMMAND, tr(zh, "快捷键", "Shortcuts"), "", false, ACT_GROK_OPEN_SHORTCUTS, "Account Open Shortcuts");
            grok_pop_row(u, box, th, ICON_TASKS, tr(zh, "任务中心", "Tasks"), "", false, ACT_GROK_OPEN_TASKS, "Account Open Tasks");
            grok_pop_row(u, box, th, ICON_BRANCH, tr(zh, "本地工作树", "Worktrees"), "", false, ACT_GROK_OPEN_WORKTREES, "Account Open Worktrees");
        } else if kind == GROK_POP_SIDEBAR {
            grok_pop_section(u, box, tr(zh, "聊天筛选", "Sidebar filters"), th);
            grok_pop_row(u, box, th, ICON_MSG_SQUARE, tr(zh, "全部聊天", "All chats"), "", app.sidebar_chat_filter == 0, ACT_GROK_FILTER_ALL, "Sidebar Filter All");
            grok_pop_row(u, box, th, ICON_BRANCH, tr(zh, "仅当前工作树", "Current worktree"), "", app.sidebar_chat_filter == 1, ACT_GROK_FILTER_WT, "Sidebar Filter Worktree");
            grok_pop_row(u, box, th, ICON_SPARKLES, tr(zh, "未读与运行中", "Active & unread"), "", app.sidebar_chat_filter == 2, ACT_GROK_FILTER_UNREAD, "Sidebar Filter Active");
            grok_pop_divider(u, box, th);
            grok_pop_section(u, box, tr(zh, "显示选项", "Customize sidebar"), th);
            grok_pop_row(u, box, th, ICON_FOLDER, tr(zh, "显示项目列表", "Show projects"), "", app.sidebar_show_projects, ACT_GROK_TOGGLE_PROJECTS, "Sidebar Toggle Projects");
            grok_pop_row(u, box, th, ICON_CHECK, tr(zh, "全部标为已读", "Mark all as read"), "", false, ACT_GROK_MARK_ALL_READ, "Sidebar Mark All Read");
            grok_pop_row(u, box, th, ICON_FLOATING_PANEL, tr(zh, "显示状态栏", "Show status bar"), "", app.show_status_bar, ACT_GROK_TOGGLE_STATUS, "Sidebar Toggle Status Bar");
            grok_pop_divider(u, box, th);
            grok_pop_row(u, box, th, ICON_SETTINGS, tr(zh, "全部设置…", "All settings…"), "⌘,", false, ACT_GROK_OPEN_SETTINGS, "Sidebar Open Settings");
        } else if kind == GROK_POP_PROJECT {
            grok_pop_section(u, box, tr(zh, "选择项目或工作树", "Switch workspace"), th);
            for i in 0..wt_shown {
                let wt = app.worktrees[i];
                let active = wt.id == app.active_worktree_id;
                let branch = app.txt(wt.branch);
                let name = app.txt(wt.name);
                let _ = u.container(box, kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).h(40).px(8).gap(8).rounded(7)
                    .bg(if active { th.bg_hover } else { rgba(0, 0, 0, 0) }).hover(th.bg_hover).pressed(th.bg_active)
                    .accessible(kgpui::Role.MenuItem).aria_selected(active).on_click(ACT_GROK_WT_SELECT_BASE + i),
                    str("Pick workspace: ", name)) { v, row =>
                    let _ = el_icon(v, row, if wt.is_primary { ICON_FOLDER } else { ICON_BRANCH }, 14, if active { th.ink_primary } else { th.ink_muted });
                    let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(1)) { w, col =>
                        let _ = el_text(w, col, name, FS_SMALL, th.ink_primary, if active { 550 } else { 400 });
                        let _ = el_text(w, col, if branch.len > 0 { branch } else { app.txt(wt.path) }, FS_XS, th.ink_muted);
                    };
                    if wt.changed_files > 0 {
                        let _ = el_nowrap(v, row, str(wt.changed_files), FS_XS, th.ink_muted, 500);
                    }
                    if active { let _ = el_icon(v, row, ICON_CHECK, 14, th.ink_primary); }
                };
            }
            grok_pop_divider(u, box, th);
            grok_pop_row(u, box, th, ICON_FOLDER_PLUS, tr(zh, "打开本地文件夹…", "Open folder…"), "⌘O", false, ACT_GROK_OPEN_FOLDER, "Picker Open Folder");
            grok_pop_row(u, box, th, ICON_PLUS, tr(zh, "新建隔离工作树…", "New worktree…"), "⌘N", false, ACT_GROK_CREATE_WT, "Picker Create Worktree");
            grok_pop_row(u, box, th, ICON_SEARCH, tr(zh, "搜索全部工作区…", "Jump to workspace…"), "⌘J", false, ACT_GROK_JUMP, "Picker Jump Workspace");
        } else {
            let wi = find_worktree_idx(app, app.active_worktree_id);
            let branch = if wi >= 0 && app.worktrees[wi].branch.len > 0 { app.txt(app.worktrees[wi].branch) } else { "local" };
            let si = find_session_idx(app, active_session_id(app));
            let perm = if si >= 0 { app.sessions[si].permission } else { PermissionMode.FullAccess };

            grok_pop_section(u, box, tr(zh, "运行环境", "Run environment"), th);
            let _ = u.container(box, kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).h(42).px(8).gap(9).rounded(7)
                .bg(th.bg_hover)) { v, row =>
                let _ = el_icon(v, row, ICON_LAPTOP, 15, th.ink_primary);
                let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(1)) { w, col =>
                    let _ = el_text(w, col, tr(zh, "这台 Mac", "This Mac"), FS_SMALL, th.ink_primary, 550);
                    let _ = el_text(w, col, str(branch, " · /bin/zsh"), FS_XS, th.ink_muted);
                };
                let _ = el_status_dot(v, row, AgentStatus.Ready, th);
                let _ = el_icon(v, row, ICON_CHECK, 14, th.ink_primary);
            };
            grok_pop_divider(u, box, th);
            grok_pop_section(u, box, tr(zh, "本地执行权限", "Local permissions"), th);
            grok_pop_row(u, box, th, ICON_TERMINAL, tr(zh, "完全权限", "Full access"), "", perm == PermissionMode.FullAccess, ACT_GROK_ENV_PERM_BASE + 0, "Env Permission Full");
            grok_pop_row(u, box, th, ICON_SHIELD, tr(zh, "执行前询问", "Ask before running"), "", perm == PermissionMode.AskBeforeEdits, ACT_GROK_ENV_PERM_BASE + 1, "Env Permission Ask");
            grok_pop_row(u, box, th, ICON_PLAN, tr(zh, "仅规划", "Plan only"), "⇧Tab", perm == PermissionMode.PlanOnly, ACT_GROK_ENV_PERM_BASE + 2, "Env Permission Plan");
            grok_pop_divider(u, box, th);
            grok_pop_row(u, box, th, ICON_PLUS, tr(zh, "新建隔离工作树", "Create worktree"), "⌘N", false, ACT_GROK_CREATE_WT, "Env Create Worktree");
            grok_pop_row(u, box, th, ICON_TERMINAL, tr(zh, "悬浮 PTY 终端", "Floating terminal"), "⌘⌥A", false, ACT_GROK_FLOAT_TERM, "Env Floating Terminal");
            grok_pop_row(u, box, th, ICON_BRANCH, tr(zh, "管理本地工作树", "Manage worktrees"), "", false, ACT_GROK_OPEN_WORKTREES, "Env Manage Worktrees");
        }
    };
}
