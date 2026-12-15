namespace kwrok;
import kgpui;
import os;
import std;
import math;

// Pure Grok Build Customize Cover Page (`max-w: 764px`):
// Exact 7 Manage Tabs: Plugins, MCPs, Skills, Subagents, Rules, Commands, Hooks.

let ACT_FOCUS_CUSTOMIZE_RULES: i64      = 4650;
let ACT_NAV_CUSTOMIZE: i64              = 4651;
let ACT_CUSTOMIZE_TAB_BASE: i64         = 4652; // + 0..6 (7 Grok Build tabs!)
let ACT_CUSTOMIZE_PLUGIN_BASE: i64      = 4660; // + 0..4
let ACT_CUSTOMIZE_RULES_ALWAYS: i64     = 4668;
let ACT_CUSTOMIZE_RULES_TEMPLATE: i64   = 4669;
let ACT_CUSTOMIZE_SAVE_RULES: i64       = 4670;
let ACT_CUSTOMIZE_TRY_SKILL_BASE: i64   = 4672; // + 0..10
let ACT_CUSTOMIZE_USE_BACKEND_BASE: i64 = 4685; // + 0..7
let ACT_CUSTOMIZE_MCP_BASE: i64         = 4695; // + 0..3
let ACT_CUSTOMIZE_HOOK_BASE: i64        = 4700; // + 0..3
let ACT_CUSTOMIZE_OPEN_PROVIDERS: i64   = 4705;
let ACT_CUSTOMIZE_END: i64              = 4710;

// Collision-free Kar capability actions (4900..4970)
let ACT_COMPANION_LAN: i64              = 4900;
let ACT_COMPANION_ROTATE: i64           = 4901;
let ACT_INBOX_JUMP_TOP: i64             = 4902;
let ACT_KAR_REFRESH: i64                = 4903;
let ACT_COPY_WEB_COMPANION_URL: i64     = 4904;
let ACT_CUSTOMIZE_TRY_EXTRA_BASE: i64   = 4910; // + 0..15 (slots 11..26 of slash menu)
let ACT_KAR_LOAD_SKILL_BASE: i64        = 4930; // + 0..31 (discovered SKILL.md entries)
let ACT_KAR_ACTIONS_END: i64            = 4970;

let CUSTOMIZE_SEG_NODE: i64             = 88400000;
let CUSTOMIZE_TAB_NODE: i64             = 88400010; // + 0..6
let CUSTOMIZE_PLUGIN_NODE: i64          = 88400020; // + 0..30

fn customize_rules_path(app: AppState&) -> u8[>..] {
    str(active_worktree_dir(app), "/.kwrok/rules.md")
}

fn customize_sync_rules(app: AppState&) {
    if app.customize_rules_worktree == app.active_worktree_id { return; }
    app.customize_rules_worktree = app.active_worktree_id;
    app.customize_rules_dirty = false;
    let path = customize_rules_path(app);
    var raw: u8[>..] = [];
    if file_exists(path) && read_file(path, raw) && kgpui::valid_utf8(raw) {
        editor_set(ED_CUSTOMIZE_RULES, raw);
    } else {
        editor_set(ED_CUSTOMIZE_RULES, "");
    }
}

fn customize_plugin_enabled(app: AppState&, idx: i64) -> bool {
    (app.customize_plugins & (1 << idx)) != 0
}

fn customize_mcp_enabled(app: AppState&, idx: i64) -> bool {
    (app.customize_mcps & (1 << idx)) != 0
}

fn customize_hook_enabled(app: AppState&, idx: i64) -> bool {
    (app.customize_hooks & (1 << idx)) != 0
}

fn customize_plugin_icon(idx: i64) -> i64 {
    if idx == 0 { return ICON_SHIELD_CHECK; }
    if idx == 1 { return ICON_BOOK; }
    if idx == 2 { return ICON_TERMINAL; }
    if idx == 3 { return ICON_BROWSER; }
    ICON_VOLUME
}

fn customize_plugin_title(idx: i64, zh: bool) -> const u8[:] {
    if idx == 0 { return tr(zh, "Git 安全守护", "Git Safety Guard"); }
    if idx == 1 { return tr(zh, "工作区规则注入", "Workspace Rules Context"); }
    if idx == 2 { return tr(zh, "终端与构建工具链", "Terminal & Build Toolchain"); }
    if idx == 3 { return tr(zh, "浏览器视觉设计批注", "Browser Design Review"); }
    tr(zh, "原生语音朗读与听写", "Native Voice & TTS")
}

fn customize_plugin_desc(idx: i64, zh: bool) -> const u8[:] {
    if idx == 0 { return tr(zh, "保护当前分支工作树，自动生成回合检查点并支持一键回滚。", "Protect worktrees with per-turn checkpoints and one-click rollback."); }
    if idx == 1 { return tr(zh, "读取当前工作树下的 .kwrok/rules.md 编码规范并持续同步。", "Load coding conventions from .kwrok/rules.md in the active worktree."); }
    if idx == 2 { return tr(zh, "启用 /check、/test、/sh、/git 等本地零开销纯 K 工具调用。", "Enable /check, /test, /sh, and /git local pure-K tool execution."); }
    if idx == 3 { return tr(zh, "在内置 WebKit 面板框选区域并将截图批注加入聊天草稿。", "Capture annotated WebKit regions and attach notes to chat drafts."); }
    tr(zh, "启用 macOS 原生语音合成消息朗读与麦克风实时听写。", "Enable macOS native voice read-aloud and live dictation.")
}

fn customize_mcp_title(idx: i64, zh: bool) -> const u8[:] {
    if idx == 0 { return tr(zh, "文件系统 MCP", "Filesystem MCP"); }
    if idx == 1 { return tr(zh, "Git 与工作树 MCP", "Git & Worktree MCP"); }
    if idx == 2 { return tr(zh, "本地终端 PTY MCP", "Local Terminal PTY MCP"); }
    tr(zh, "内置浏览器预览 MCP", "Web Preview MCP")
}

fn customize_mcp_desc(idx: i64, zh: bool) -> const u8[:] {
    if idx == 0 { return tr(zh, "只读索引与工作区源码检索，支持 @ 文件引用与行号跳转。", "Workspace file indexing, grep search, and @ line-range context."); }
    if idx == 1 { return tr(zh, "读取分支状态、暂存差异、隔离工作树与批注审查线程。", "Inspect branch status, staged diffs, worktrees, and review threads."); }
    if idx == 2 { return tr(zh, "在批准策略保护下执行本地构建、测试与 shell 工具命令。", "Run approved local builds, tests, and shell commands safely."); }
    tr(zh, "访问内置 WebKit 页面预览、端口检测与响应式视口检查。", "Inspect local dev ports, live WebKit previews, and device presets.")
}

fn customize_mcp_icon(idx: i64) -> i64 {
    if idx == 0 { return ICON_FOLDER; }
    if idx == 1 { return ICON_BRANCH; }
    if idx == 2 { return ICON_TERMINAL; }
    ICON_BROWSER
}

fn customize_hook_title(idx: i64, zh: bool) -> const u8[:] {
    if idx == 0 { return tr(zh, "回合前检查点快照", "Pre-Turn Checkpoint Snapshot"); }
    if idx == 1 { return tr(zh, "保存文件时自动检查", "On-Save Build Check"); }
    if idx == 2 { return tr(zh, "提交前差异安全审查", "Pre-Commit Diff Guard"); }
    tr(zh, "长任务完成提醒", "Completion Toast Notification")
}

fn customize_hook_desc(idx: i64, zh: bool) -> const u8[:] {
    if idx == 0 { return tr(zh, "每次发送修改请求前自动记录状态，便于一键回滚对话轮次。", "Snapshot turn state before edits for instant checkpoint restore."); }
    if idx == 1 { return tr(zh, "编辑器 ⌘S 存盘后自动刷新文件树与 Git 变更计数。", "Refresh workspace file index and Git diff counts after ⌘S save."); }
    if idx == 2 { return tr(zh, "在 Git 提交前校验暂存区变更并阻止误提交未追踪临时文件。", "Verify staged hunks before commit and guard untracked scratch files."); }
    tr(zh, "当自动化或后台智能体流式输出结束时显示原生提示气泡。", "Show a subtle completion toast when streaming or automations finish.")
}

fn customize_dispatch(app: AppState&, act: i64, now_ms: i64) -> i64 {
    if act == ACT_NAV_CUSTOMIZE {
        close_popovers(app);
        app.floating_terminal_open = false;
        app.pty_focused = false;
        app.top_view = TopView.Customize;
        app.reset_changes_scroll = true;
        customize_sync_rules(app);
        app.active_editor_id = if app.customize_tab == 4 { ED_CUSTOMIZE_RULES } else { ED_NONE };
        return 0;
    }
    if act == ACT_FOCUS_CUSTOMIZE_RULES {
        if app.top_view != TopView.Customize || app.customize_tab != 4 { return -1; }
        app.active_editor_id = ED_CUSTOMIZE_RULES;
        app.pty_focused = false;
        return 0;
    }
    if app.top_view != TopView.Customize { return -1; }
    if act >= ACT_CUSTOMIZE_TAB_BASE && act < ACT_CUSTOMIZE_TAB_BASE + 7 {
        app.customize_tab = act - ACT_CUSTOMIZE_TAB_BASE;
        app.reset_changes_scroll = true;
        if app.customize_tab == 4 {
            customize_sync_rules(app);
            app.active_editor_id = ED_CUSTOMIZE_RULES;
        } else {
            app.active_editor_id = ED_NONE;
        }
        app.pty_focused = false;
        return 0;
    }
    if act >= ACT_CUSTOMIZE_PLUGIN_BASE && act < ACT_CUSTOMIZE_PLUGIN_BASE + 5 {
        let idx = act - ACT_CUSTOMIZE_PLUGIN_BASE;
        app.customize_plugins = app.customize_plugins ^ (1 << idx);
        let _ = save_default_state(app);
        return 0;
    }
    if act >= ACT_CUSTOMIZE_MCP_BASE && act < ACT_CUSTOMIZE_MCP_BASE + 4 {
        let idx = act - ACT_CUSTOMIZE_MCP_BASE;
        app.customize_mcps = app.customize_mcps ^ (1 << idx);
        let _ = save_default_state(app);
        return 0;
    }
    if act >= ACT_CUSTOMIZE_HOOK_BASE && act < ACT_CUSTOMIZE_HOOK_BASE + 4 {
        let idx = act - ACT_CUSTOMIZE_HOOK_BASE;
        app.customize_hooks = app.customize_hooks ^ (1 << idx);
        let _ = save_default_state(app);
        return 0;
    }
    if act == ACT_CUSTOMIZE_RULES_ALWAYS {
        app.customize_rules_always = !app.customize_rules_always;
        let _ = save_default_state(app);
        return 0;
    }
    if act == ACT_CUSTOMIZE_OPEN_PROVIDERS {
        app.settings_section = SettingsSection.Providers;
        return ACT_NAV_SETTINGS;
    }
    if act == ACT_CUSTOMIZE_RULES_TEMPLATE {
        customize_sync_rules(app);
        let tpl = if app.zh_locale {
            "# 工作区规则\n- 保持代码简洁、类型安全，优先复用现有组件与主题令牌。\n- 提交修改前运行 `make check` 与相关单元/端到端测试。\n- 避免引入未使用的外部依赖或临时调试输出。\n"
        } else {
            "# Workspace Rules\n- Keep code concise, type-safe, and aligned with existing components and theme tokens.\n- Run `make check` and relevant unit/E2E tests before finishing changes.\n- Avoid unnecessary dependencies or leftover debug output.\n"
        };
        if ed_customize_rules.text.len == 0 {
            editor_set(ED_CUSTOMIZE_RULES, tpl);
        } else {
            let end = max(0, ed_customize_rules.boundaries.len - 1);
            let _ = ed_customize_rules.select_range(end, end);
            let _ = ed_customize_rules.insert_text(str("\n", tpl));
        }
        app.customize_rules_dirty = true;
        app.active_editor_id = ED_CUSTOMIZE_RULES;
        return 0;
    }
    if act == ACT_CUSTOMIZE_SAVE_RULES {
        let dir = str(active_worktree_dir(app));
        if !is_dir(dir) {
            show_toast(app, tr(app.zh_locale, "当前工作树目录不可用", "Active worktree directory unavailable"), true, now_ms);
            return 0;
        }
        let kdir = str(dir, "/.kwrok");
        if !is_dir(kdir) && !make_dir(kdir) {
            show_toast(app, tr(app.zh_locale, "无法创建 .kwrok 目录", "Could not create .kwrok directory"), true, now_ms);
            return 0;
        }
        let path = str(kdir, "/rules.md");
        if !write_file_atomic(path, ed_customize_rules.text) {
            show_toast(app, tr(app.zh_locale, "保存规则失败，请检查文件权限", "Failed to save rules; check permissions"), true, now_ms);
            return 0;
        }
        app.customize_rules_dirty = false;
        app.customize_rules_worktree = app.active_worktree_id;
        show_toast(app, tr(app.zh_locale, "已保存工作区规则 (.kwrok/rules.md)", "Saved workspace rules (.kwrok/rules.md)"), false, now_ms);
        return 0;
    }
    if act >= ACT_CUSTOMIZE_TRY_SKILL_BASE && act < ACT_CUSTOMIZE_TRY_SKILL_BASE + 11 {
        let slot = act - ACT_CUSTOMIZE_TRY_SKILL_BASE;
        app.top_view = TopView.Workspace;
        let sid = active_session_id(app);
        let si = find_session_idx(app, sid);
        if si >= 0 {
            let g = if group_visible(compute_effective_layout(app), app.focused_group) { app.focused_group } else { 0 };
            let tid = ensure_pane_tab(app, g, PaneKind.Chat, app.txt(app.sessions[si].title), app.sessions[si].provider, sid, -1);
            let _ = select_tab(app, tid, now_ms);
        }
        if slot == 0 { return ACT_PLAN_MODE; }
        if slot == 1 { return ACT_MULTITASK; }
        if slot == 2 { return REVIEW_ALL; }
        let cmd = slash_cmd_name(slot);
        let fill = if slash_needs_arg(slot) { str(cmd, " ") } else { str(cmd) };
        editor_set(ED_COMPOSER, fill);
        app.active_editor_id = ED_COMPOSER;
        app.pty_focused = false;
        return 0;
    }
    if act >= ACT_CUSTOMIZE_USE_BACKEND_BASE && act < ACT_CUSTOMIZE_USE_BACKEND_BASE + 8 {
        let b = act - ACT_CUSTOMIZE_USE_BACKEND_BASE;
        return ACT_SET_BACKEND_BASE + b;
    }
    -1
}

fn build_customize_tabs(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, compact: bool) {
    let zh = app.zh_locale;
    let labels = [
        tr(zh, "插件", "Plugins"),
        "MCPs",
        tr(zh, "技能", "Skills"),
        tr(zh, "子智能体", "Subagents"),
        tr(zh, "规则", "Rules"),
        tr(zh, "命令", "Commands"),
        tr(zh, "钩子", "Hooks"),
    ];
    let ax_names = [
        "Customize Plugins", "Customize MCPs", "Customize Skills",
        "Customize Subagents", "Customize Rules", "Customize Commands", "Customize Hooks",
    ];
    let _ = ui.container(parent, kgpui::div(CUSTOMIZE_SEG_NODE)
        .flex_row().flex_wrap().items_center().w_full().gap(4).pb(8)
        .border_b_1().border_color(th.border_subtle)
        .accessible(kgpui::Role.TabList), "Customize Sections") { u, bar =>
        for i in 0..7 {
            let active = app.customize_tab == i;
            let _ = u.container(bar, kgpui::div(CUSTOMIZE_TAB_NODE + i)
                .flex_row().items_center().justify_center().h(30).px(11).rounded(8).flex_shrink_0()
                .bg(if active { th.bg_active } else { rgba(0, 0, 0, 0) })
                .hover(if active { th.bg_active_hover } else { th.bg_hover }).pressed(th.bg_active)
                .accessible(kgpui::Role.Tab).aria_selected(active)
                .on_click(ACT_CUSTOMIZE_TAB_BASE + i), ax_names[i]) { v, tab =>
                let _ = el_nowrap(v, tab, labels[i], 13, if active { th.ink_primary } else { th.ink_muted }, if active { 500 } else { 400 });
            };
        }
    };
}

fn build_customize_plugins(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let zh = app.zh_locale;
    var active_count: i64 = 0;
    for i in 0..5 { if customize_plugin_enabled(app, i) { active_count++; } }
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().px(2)) { u, hdr =>
        let _ = el_label_grow(u, hdr, tr(zh, "已安装插件", "Installed Plugins"), 13, th.ink_secondary, 500);
        let _ = el_badge(u, hdr, str(active_count, " / 5 ", tr(zh, "已启用", "Active")), th.ready_bg, th.ready);
    };
    let _ = ui.container(parent, settings_card(th)) { u, card =>
        for i in 0..5 {
            if i > 0 { settings_divider(u, card, th); }
            let on = customize_plugin_enabled(app, i);
            let title = customize_plugin_title(i, zh);
            let desc = customize_plugin_desc(i, zh);
            let _ = u.container(card, kgpui::div(CUSTOMIZE_PLUGIN_NODE + i)
                .flex_row().items_center().w_full().min_w(0).px(14).py(12).gap(12)
                .hover(th.bg_hover).pressed(th.bg_active)
                .on_click(ACT_CUSTOMIZE_PLUGIN_BASE + i), str("Toggle ", customize_plugin_title(i, false))) { v, row =>
                let _ = v.container(row, kgpui::div(uid())
                    .flex_row().items_center().justify_center().w(28).h(28).rounded(6).flex_shrink_0()
                    .bg(if on { th.codex_accent_soft } else { th.bg_elevated })) { w, ic =>
                    let _ = el_icon(w, ic, customize_plugin_icon(i), 15, if on { th.codex_accent } else { th.ink_muted });
                };
                let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w, col =>
                    let _ = el_nowrap(w, col, title, 13, th.ink_primary, 500);
                    let _ = el_text(w, col, desc, 12, th.ink_muted, 400, false);
                };
                let _ = el_switch(v, row, on, th, ACT_CUSTOMIZE_PLUGIN_BASE + i,
                    str("Switch ", customize_plugin_title(i, false)), app.motion.customize_switches[i], CUSTOMIZE_PLUGIN_NODE + 20 + i);
            };
        }
    };
}

fn build_customize_mcps(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let zh = app.zh_locale;
    var active_count: i64 = 0;
    for i in 0..4 { if customize_mcp_enabled(app, i) { active_count++; } }
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().px(2)) { u, hdr =>
        let _ = el_label_grow(u, hdr, tr(zh, "MCP 工具服务器", "MCP Servers"), 13, th.ink_secondary, 500);
        let _ = el_badge(u, hdr, str(active_count, " / 4 ", tr(zh, "在线", "Connected")), th.ready_bg, th.ready);
    };
    let _ = ui.container(parent, settings_card(th)) { u, card =>
        for i in 0..4 {
            if i > 0 { settings_divider(u, card, th); }
            let on = customize_mcp_enabled(app, i);
            let _ = u.container(card, kgpui::div(uid())
                .flex_row().items_center().w_full().min_w(0).px(14).py(12).gap(12)
                .hover(th.bg_hover).pressed(th.bg_active)
                .on_click(ACT_CUSTOMIZE_MCP_BASE + i), str("Toggle ", customize_mcp_title(i, false))) { v, row =>
                let _ = v.container(row, kgpui::div(uid())
                    .flex_row().items_center().justify_center().w(28).h(28).rounded(6).flex_shrink_0()
                    .bg(th.bg_elevated)) { w, ic =>
                    let _ = el_icon(w, ic, customize_mcp_icon(i), 14, if on { th.ink_primary } else { th.ink_muted });
                };
                let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w, col =>
                    let _ = w.container(col, kgpui::div(uid()).flex_row().items_center().gap(6).w_full().min_w(0)) { x, r1 =>
                        let _ = el_nowrap(x, r1, customize_mcp_title(i, zh), 13, th.ink_primary, 500);
                        let _ = el_status_dot(x, r1, if on { AgentStatus.Ready } else { AgentStatus.Idle }, th);
                    };
                    let _ = el_text(w, col, customize_mcp_desc(i, zh), 12, th.ink_muted, 400, false);
                };
                let _ = el_switch(v, row, on, th, ACT_CUSTOMIZE_MCP_BASE + i,
                    str("Switch ", customize_mcp_title(i, false)), app.motion.customize_switches[6 + i]);
            };
        }
    };
    // External stdio / HTTP MCP Servers discovered from .kwrok/mcp.json & ~/.kwrok/mcp.json
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().px(2).pt(6)) { u, hdr =>
        let _ = el_label_grow(u, hdr, tr(zh, "已配置外部 MCP 服务器 (.kwrok/mcp.json)", "Configured External MCP Servers (.kwrok/mcp.json)"), 13, th.ink_secondary, 500);
        let _ = el_pill_btn(u, hdr, tr(zh, "刷新探测", "Refresh"), ICON_REFRESH, th, ACT_KAR_REFRESH, false, false, 24, "Refresh MCP servers");
    };
    let _ = ui.container(parent, settings_card(th)) { u, card =>
        if app.mcp_servers.len == 0 {
            let _ = u.container(card, kgpui::div(uid()).flex_col().w_full().px(14).py(12).gap(2)) { v, empty =>
                let _ = el_text(v, empty, tr(zh, "未发现外部 MCP 配置。在 .kwrok/mcp.json 或 ~/.kwrok/mcp.json 中添加 stdio/HTTP 服务器后点击刷新。",
                    "No external MCP servers configured. Add stdio/HTTP servers in .kwrok/mcp.json or ~/.kwrok/mcp.json and click Refresh."), 12, th.ink_muted, 400, false);
            };
        } else {
            for si in app.mcp_servers.len {
                if si > 0 { settings_divider(u, card, th); }
                let srv = app.mcp_servers[si];
                let _ = u.container(card, kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).px(14).py(11).gap(12)) { v, row =>
                    let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w, col =>
                        let _ = w.container(col, kgpui::div(uid()).flex_row().items_center().gap(6)) { x, r1 =>
                            let _ = el_nowrap(x, r1, app.txt(srv.name), 13, th.ink_primary, 500);
                            let _ = el_badge(x, r1, if srv.transport == 1 { "HTTP" } else { "stdio" }, th.pill_bg, th.ink_muted);
                            if srv.connected {
                                let _ = el_badge(x, r1, str(srv.tool_count, tr(zh, " 工具", " tools")), th.ready_bg, th.ready);
                            }
                        };
                        let target_s = if srv.transport == 1 { app.txt(srv.url) } else { app.txt(srv.command) };
                        let _ = el_text(w, col, if srv.last_error.len > 0 { app.txt(srv.last_error) } else { target_s }, 12,
                            if srv.last_error.len > 0 { th.danger } else { th.ink_muted }, 400, false);
                    };
                };
            }
        }
    };
}

fn build_customize_skills(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, compact: bool, commands_only: bool) {
    let zh = app.zh_locale;
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().px(2)) { u, hdr =>
        let caption = if commands_only {
            tr(zh, "在聊天输入框键入 / 执行快捷斜杠命令", "Type / in the composer to execute slash commands")
        } else {
            tr(zh, "在聊天输入框键入 / 唤起内置智能体技能", "Type / in the composer to invoke agent skills")
        };
        let _ = el_label_grow(u, hdr, caption, 13, th.ink_secondary, 420);
        let item_count = if commands_only { max(0, SLASH_TOTAL - 3) } else { SLASH_TOTAL };
        let _ = el_badge(u, hdr, str(item_count, tr(zh, " 项", " items")), th.pill_bg, th.ink_secondary);
    };
    let _ = ui.container(parent, settings_card(th)) { u, card =>
        var shown = 0;
        for i in 0..SLASH_TOTAL {
            if commands_only && i < 3 { continue; }
            if shown > 0 { settings_divider(u, card, th); }
            shown++;
            let cmd = slash_cmd_name(i);
            let hint = slash_cmd_arg_hint(i, zh);
            let desc = slash_cmd_desc(i, zh);
            let _ = u.container(card, kgpui::div(uid())
                .flex_row().items_center().w_full().min_w(0).px(14).py(11).gap(12)
                .hover(th.bg_hover)) { v, row =>
                let _ = v.container(row, kgpui::div(uid())
                    .flex_row().items_center().justify_center().w(28).h(28).rounded(6).flex_shrink_0()
                    .bg(th.bg_elevated)) { w, badge =>
                    let _ = el_nowrap(w, badge, "/", 13, th.ink_primary, 600);
                };
                let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w, col =>
                    let _ = w.container(col, kgpui::div(uid()).flex_row().items_center().gap(6).w_full().min_w(0)) { x, r1 =>
                        let _ = el_nowrap(x, r1, cmd, 13, th.ink_primary, 500);
                        if hint.len > 0 { let _ = el_badge(x, r1, hint, th.pill_bg, th.ink_muted); }
                    };
                    let _ = el_text(w, col, desc, 12, th.ink_muted, 400, compact);
                };
                let try_act = if i < 11 { ACT_CUSTOMIZE_TRY_SKILL_BASE + i } else { ACT_CUSTOMIZE_TRY_EXTRA_BASE + (i - 11) };
                let _ = el_pill_btn(v, row, tr(zh, "使用", "Use"), ICON_ARROW_RIGHT, th,
                    try_act, false, false, 26, str("Try skill ", cmd));
            };
        }
    };
    if !commands_only {
        let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().px(2).pt(6)) { u, hdr =>
            let _ = el_label_grow(u, hdr, tr(zh, "已发现的 SKILL.md 技能包", "Discovered SKILL.md Packages"), 13, th.ink_secondary, 500);
            let _ = el_pill_btn(u, hdr, tr(zh, "重新扫描", "Rescan"), ICON_REFRESH, th, ACT_KAR_REFRESH, false, false, 24, "Rescan SKILL.md skills");
        };
        let _ = ui.container(parent, settings_card(th)) { u, card =>
            if app.skills.len == 0 {
                let _ = u.container(card, kgpui::div(uid()).flex_col().w_full().px(14).py(12)) { v, emp =>
                    let _ = el_text(v, emp, tr(zh, "未发现外部技能包。可将 SKILL.md 放入 .kwrok/skills/、.agents/skills/ 或 ~/.kwrok/skills/。",
                        "No SKILL.md packages found yet. Place SKILL.md in .kwrok/skills/, .agents/skills/, or ~/.kwrok/skills/."), 12, th.ink_muted, 400, false);
                };
            } else {
                for si in 0..min(app.skills.len, 32) {
                    if si > 0 { settings_divider(u, card, th); }
                    let sk = app.skills[si];
                    let _ = u.container(card, kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).px(14).py(11).gap(12).hover(th.bg_hover)) { v, row =>
                        let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w, col =>
                            let _ = w.container(col, kgpui::div(uid()).flex_row().items_center().gap(6)) { x, r1 =>
                                let _ = el_nowrap(x, r1, app.txt(sk.name), 13, th.ink_primary, 500);
                                let _ = el_badge(x, r1, if sk.scope == 0 { tr(zh, "项目", "Project") } else { tr(zh, "全局", "Global") }, th.pill_bg, th.ink_muted);
                            };
                            let _ = el_text(w, col, app.txt(sk.desc), 12, th.ink_muted, 400, compact);
                        };
                        let _ = el_pill_btn(v, row, tr(zh, "加载", "Load"), ICON_ARROW_RIGHT, th,
                            ACT_KAR_LOAD_SKILL_BASE + si, false, false, 26, str("Load skill ", app.txt(sk.name)));
                    };
                }
            }
        };
    }
}

fn build_customize_rules(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, compact: bool) {
    let zh = app.zh_locale;
    customize_sync_rules(app);
    let wt_name = path_basename(active_worktree_dir(app));
    let rel_display = str(wt_name, "/.kwrok/rules.md");
    let _ = ui.container(parent, settings_card(th)) { u, card =>
        let _ = u.container(card, kgpui::div(uid())
            .flex_row().items_center().justify_between().w_full().min_w(0).px(14).py(11).gap(10)
            .border_b_1().border_color(th.border_subtle)) { v, top =>
            let _ = v.container(top, kgpui::div(uid()).flex_row().items_center().gap(7).flex_1().min_w(0)) { w, l =>
                let _ = el_icon(w, l, ICON_BOOK, 14, th.ink_secondary);
                let _ = el_label_grow(w, l, rel_display, 13, th.ink_primary, 500);
                if app.customize_rules_dirty {
                    let _ = el_badge(w, l, tr(zh, "未保存", "Unsaved"), th.amber_bg, th.amber);
                } else if ed_customize_rules.text.len > 0 {
                    let _ = el_badge(w, l, tr(zh, "已同步", "Saved"), th.ready_bg, th.ready);
                }
            };
            let _ = v.container(top, kgpui::div(uid()).flex_row().items_center().gap(8).flex_shrink_0()) { w, r =>
                if !compact {
                    let _ = el_nowrap(w, r, tr(zh, "始终应用", "Always apply"), 12, th.ink_secondary);
                    let _ = el_switch(w, r, app.customize_rules_always, th, ACT_CUSTOMIZE_RULES_ALWAYS,
                        "Always apply workspace rules", app.motion.customize_switches[5]);
                }
                let _ = el_pill_btn(w, r, tr(zh, "模板", "Template"), ICON_PLUS, th,
                    ACT_CUSTOMIZE_RULES_TEMPLATE, false, false, 26, "Insert rules template");
                let _ = el_pill_btn(w, r, tr(zh, "保存 ⌘S", "Save ⌘S"), ICON_CHECK, th,
                    ACT_CUSTOMIZE_SAVE_RULES, true, false, 26, "Save workspace rules");
            };
        };
        let _ = u.container(card, kgpui::div(uid()).flex_col().w_full().min_w(0).p(12).gap(8)) { v, body =>
            let _ = el_editor_box(v, body, ED_CUSTOMIZE_RULES, app, th,
                tr(zh, "编写当前工作树的编码规范、架构约束或构建测试指令（保存后写入 .kwrok/rules.md）…",
                   "Write coding conventions, architecture invariants, or test commands for this worktree (.kwrok/rules.md)…"),
                210, 13, th.bg_composer, true);
            let _ = el_text(v, body,
                tr(zh, "规则文件仅在点击“保存 ⌘S”后写入当前工作树目录。",
                   "Rules are written to disk only when you explicitly click Save ⌘S."),
                12, th.ink_muted, 400, false);
        };
    };
}

fn build_customize_subagents(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let zh = app.zh_locale;
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().gap(8).px(2)) { u, hdr =>
        let _ = el_label_grow(u, hdr, tr(zh, "智能体与本机模型引擎", "Subagents & Local Model Runtimes"), 13, th.ink_secondary, 500);
        let _ = u.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(8).flex_shrink_0()) { v, acts =>
            let _ = el_pill_btn(v, acts, tr(zh, "重新扫描", "Rescan"), ICON_REFRESH, th, ACT_REFRESH_PROVIDERS, false, false, 26, "Rescan local providers");
            let _ = el_pill_btn(v, acts, tr(zh, "模型设置", "Model Settings"), ICON_SETTINGS, th, ACT_CUSTOMIZE_OPEN_PROVIDERS, true, false, 26, "Configure provider keys");
        };
    };
    let _ = ui.container(parent, settings_card(th)) { u, card =>
        for b in 0..8 {
            if b > 0 { settings_divider(u, card, th); }
            let prov = backend_to_provider(b);
            let ready = backend_is_ready(app, b);
            let active = app.provider_cfg.active_backend == b;
            let model_str = configured_model(app, b);
            let _ = u.container(card, kgpui::div(uid())
                .flex_row().items_center().w_full().min_w(0).px(14).py(11).gap(12)
                .bg(if active { th.bg_hover } else { rgba(0, 0, 0, 0) })
                .hover(th.bg_hover)) { v, row =>
                let _ = v.container(row, kgpui::div(uid())
                    .flex_row().items_center().justify_center().w(28).h(28).rounded(6).flex_shrink_0()
                    .bg(th.bg_elevated)) { w, ic =>
                    let _ = el_icon(w, ic, provider_icon(prov), 15, if ready { th.ink_primary } else { th.ink_muted });
                };
                let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w, col =>
                    let _ = w.container(col, kgpui::div(uid()).flex_row().items_center().gap(6).w_full().min_w(0)) { x, r1 =>
                        let _ = el_nowrap(x, r1, backend_name(b), 13, th.ink_primary, 500);
                        if ready {
                            let _ = el_badge(x, r1, tr(zh, "已就绪", "Ready"), th.ready_bg, th.ready);
                        } else {
                            let _ = el_badge(x, r1, tr(zh, "待配置", "Setup needed"), th.pill_bg, th.ink_muted);
                        }
                    };
                    let _ = el_label_grow(w, col, model_str, 12, th.ink_muted, 400);
                };
                if active {
                    let _ = el_badge(v, row, tr(zh, "当前默认", "Default"), th.codex_accent_soft, th.codex_accent);
                } else {
                    let _ = el_pill_btn(v, row, tr(zh, "设为默认", "Set default"), 0, th,
                        ACT_CUSTOMIZE_USE_BACKEND_BASE + b, false, false, 26, str("Use provider ", backend_name(b)));
                }
            };
        }
    };
    // Generic CLI / ACP Adapter Registry & Multi-Agent Orchestration Summary
    if app.cli_adapters.len > 0 {
        let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().px(2).pt(6)) { u, hdr =>
            let _ = el_label_grow(u, hdr, tr(zh, "可扩展 CLI / ACP 引擎适配器", "Extensible CLI & ACP Adapters"), 13, th.ink_secondary, 500);
            let _ = el_badge(u, hdr, str(app.orch_runs.len, tr(zh, " 个编排任务", " orch runs")), th.pill_bg, th.ink_muted);
        };
        let _ = ui.container(parent, settings_card(th)) { u, card =>
            for ai in app.cli_adapters.len {
                if ai > 0 { settings_divider(u, card, th); }
                let ad = app.cli_adapters[ai];
                let _ = u.container(card, kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).px(14).py(10).gap(12)) { v, row =>
                    let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w, col =>
                        let _ = w.container(col, kgpui::div(uid()).flex_row().items_center().gap(6)) { x, r1 =>
                            let _ = el_nowrap(x, r1, app.txt(ad.name), 13, th.ink_primary, 500);
                            let _ = el_badge(x, r1, if ad.available { tr(zh, "可用", "Installed") } else { tr(zh, "未安装", "Not found") },
                                if ad.available { th.ready_bg } else { th.pill_bg }, if ad.available { th.ready } else { th.ink_muted });
                        };
                        let _ = el_text(w, col, str(app.txt(ad.binary), " ", app.txt(ad.args_template)), 12, th.ink_muted, 400, false);
                    };
                };
            }
        };
    }
}

fn build_customize_hooks(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let zh = app.zh_locale;
    var active_count: i64 = 0;
    for i in 0..4 { if customize_hook_enabled(app, i) { active_count++; } }
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().px(2)) { u, hdr =>
        let _ = el_label_grow(u, hdr, tr(zh, "生命周期钩子", "Lifecycle Hooks"), 13, th.ink_secondary, 500);
        let _ = el_badge(u, hdr, str(active_count, " / 4 ", tr(zh, "已启用", "Active")), th.ready_bg, th.ready);
    };
    let _ = ui.container(parent, settings_card(th)) { u, card =>
        for i in 0..4 {
            if i > 0 { settings_divider(u, card, th); }
            let on = customize_hook_enabled(app, i);
            let _ = u.container(card, kgpui::div(uid())
                .flex_row().items_center().w_full().min_w(0).px(14).py(12).gap(12)
                .hover(th.bg_hover).pressed(th.bg_active)
                .on_click(ACT_CUSTOMIZE_HOOK_BASE + i), str("Toggle ", customize_hook_title(i, false))) { v, row =>
                let _ = v.container(row, kgpui::div(uid())
                    .flex_row().items_center().justify_center().w(28).h(28).rounded(6).flex_shrink_0()
                    .bg(th.bg_elevated)) { w, ic =>
                    let _ = el_icon(w, ic, ICON_SHIELD, 14, if on { th.ink_primary } else { th.ink_muted });
                };
                let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w, col =>
                    let _ = el_nowrap(w, col, customize_hook_title(i, zh), 13, th.ink_primary, 500);
                    let _ = el_text(w, col, customize_hook_desc(i, zh), 12, th.ink_muted, 400, false);
                };
                let _ = el_switch(v, row, on, th, ACT_CUSTOMIZE_HOOK_BASE + i,
                    str("Switch ", customize_hook_title(i, false)), app.motion.customize_switches[10 + i]);
            };
        }
    };
    let wt_hooks_path = str(active_worktree_dir(app), "/.kwrok/worktree.json");
    let has_wt_hooks = stat_kind(wt_hooks_path, false) == 1;
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().px(2).pt(6)) { u, hdr =>
        let _ = el_label_grow(u, hdr, tr(zh, "工作树钩子与事件自动化规则", "Worktree Hooks & Event Rules"), 13, th.ink_secondary, 500);
        let _ = el_badge(u, hdr, if has_wt_hooks { tr(zh, "worktree.json 已生效", "worktree.json active") } else { tr(zh, "无 worktree.json", "No worktree.json") },
            if has_wt_hooks { th.ready_bg } else { th.pill_bg }, if has_wt_hooks { th.ready } else { th.ink_muted });
    };
    let _ = ui.container(parent, settings_card(th)) { u, card =>
        if app.event_rules.len == 0 {
            let _ = u.container(card, kgpui::div(uid()).flex_col().w_full().px(14).py(12)) { v, emp =>
                let _ = el_text(v, emp, tr(zh, "暂无事件触发规则。可在 ~/.kwrok/event_rules.json 配置 GitCommit / GitDirty / FileChange / CiFailure / PrReview 规则，或使用 --cli automation install-launchd 安装后台守护。",
                    "No event rules yet. Configure GitCommit / GitDirty / FileChange / CiFailure / PrReview rules in ~/.kwrok/event_rules.json or install a launchd agent via --cli automation install-launchd."), 12, th.ink_muted, 400, false);
            };
        } else {
            for ri in app.event_rules.len {
                if ri > 0 { settings_divider(u, card, th); }
                let er = app.event_rules[ri];
                let _ = u.container(card, kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).px(14).py(10).gap(12)) { v, row =>
                    let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w, col =>
                        let _ = w.container(col, kgpui::div(uid()).flex_row().items_center().gap(6)) { x, r1 =>
                            let _ = el_nowrap(x, r1, app.txt(er.name), 13, th.ink_primary, 500);
                            let _ = el_badge(x, r1, event_trigger_name(er.trigger), th.pill_bg, th.ink_muted);
                        };
                        let _ = el_text(w, col, str(tr(zh, "触发次数: ", "Fires: "), er.fire_count, " · ", app.txt(er.prompt)), 12, th.ink_muted, 400, false);
                    };
                };
            }
        }
    };
}

fn build_customize_page(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout) {
    let zh = app.zh_locale;
    let compact = eff.center_w < 600;
    let fade = clamp(app.motion.cur_view_fade, 0.0, 1.0);
    let _ = ui.container(parent, kgpui::div(uid())
        .flex_col().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden()
        .bg(th.bg_canvas)) { u, root =>
        build_page_header(u, root, app, th, eff, tr(zh, "自定义", "Customize"), "");
        let _ = u.container(root, kgpui::div(9006).track_scroll(app.page_scroll)
            .flex_col().items_center().flex_1().w_full().min_w(0).min_h(0)
            .px(if compact { 16 } else { 32 }).pt(28).pb(48).overflow_hidden()
            .opacity(0.45 + 0.55 * fade)) { v, sc =>
            let _ = v.container(sc, kgpui::div(uid())
                .flex_col().w_full().max_w(764).min_w(0).gap(16).flex_shrink_0()) { w, wrap =>
                let _ = w.container(wrap, kgpui::div(uid()).flex_col().w_full().min_w(0).gap(4)) { x, hero =>
                    let _ = el_nowrap(x, hero, tr(zh, "自定义", "Customize"), 22, th.ink_primary, 500);
                    let _ = el_text(x, hero,
                        tr(zh, "管理插件、MCP 服务器、斜杠技能、子智能体、工作区规则与生命周期钩子。",
                           "Manage plugins, MCP servers, skills, subagents, workspace rules, commands, and hooks."),
                        13, th.ink_muted, 400, false);
                };
                build_customize_tabs(w, wrap, app, th, compact);
                if app.customize_tab == 0 { build_customize_plugins(w, wrap, app, th); }
                else if app.customize_tab == 1 { build_customize_mcps(w, wrap, app, th); }
                else if app.customize_tab == 2 { build_customize_skills(w, wrap, app, th, compact, false); }
                else if app.customize_tab == 3 { build_customize_subagents(w, wrap, app, th); }
                else if app.customize_tab == 4 { build_customize_rules(w, wrap, app, th, compact); }
                else if app.customize_tab == 5 { build_customize_skills(w, wrap, app, th, compact, true); }
                else { build_customize_hooks(w, wrap, app, th); }
            };
        };
    };
}
