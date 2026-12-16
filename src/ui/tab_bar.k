namespace kgame;
import kgpui;
import std;
import math;

// Pure Grok (Molten / Glass) 44px Center Top Header Bar + Composer Tooltips.
// - On Home / New Chat: empty left + draggable titlebar + ONLY `...` (Chat actions) & `[|]` (Show Apps, ⌘⌥B)
// - On Active Conversation: inline title + worktree/branch badge + optional `Changes +N -M` pill + `...` & `[|]`
// - ZERO Orca tab strip, ZERO `TripleOrca` button, ZERO Orca TabHint preview cards!

let TAB_TOOLS: i64 = 88000000;
let HEADER_MENU_NODE: i64 = 88000030;
let HEADER_TITLE_NODE: i64 = 88000040;
let HEADER_CLOSE_SIDE_NODE: i64 = CUT_NODE+PANE_LIMIT;

fn pane_kind_icon(t: TabItem) -> i64 {
    match t.kind {
        Chat => ICON_MSG_SQUARE,
        Terminal => ICON_TERMINAL,
        Diff => ICON_DIFF,
        Editor => ICON_FILE,
        Browser => ICON_BROWSER,
    }
}

fn is_home_empty(app: AppState&, sid: i64) -> bool {
    if app.top_view != TopView.Workspace { return false; }
    if sid < 0 { return true; }
    for msg in app.messages {
        if msg.session_id == sid { return false; }
    }
    true
}

fn build_tab_bar(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout,
                 group: i64, show_global_controls: bool, traffic_inset: bool, pane_w: f32, sid: i64) {
    let zh = app.zh_locale;
    let home = eff.groups == 1 && is_home_empty(app, sid);
    // The title button contributes the remaining 6pt to the 16pt text inset.
    let pl_inset: f32 = max(if group==0 { title_content_left(app,eff) } else { 0.0 },if home { 12.0 } else { 10.0 });
    let menu_action=if group==app.focused_group { ACT_HEADER_CHAT_MENU } else { ACT_HEADER_PANE+group };
    let menu_open = grok_pop.kind == GROK_POP_HEADER && grok_pop.group == group;

    let bar = kgpui::div(if traffic_inset { ID_TITLE_DRAG } else { uid() })
        .flex_row().items_center().justify_between()
        .w_full().h(HEADER_H).pl(pl_inset).pr(12).gap(6).flex_shrink_0().overflow_hidden();

    let _ = ui.container(parent, bar) { u, b =>
        // Left: sidebar reopen (when collapsed) + Active Chat title & environment badge (empty on Home!)
        let _ = u.container(b, kgpui::div(uid()).flex_row().items_center().gap(6).flex_1().min_w(0).overflow_hidden()) { u2, left =>
            if !home {
                let si = find_session_idx(app, sid);
                let wi = if si >= 0 { find_worktree_idx(app, app.sessions[si].worktree_id) } else { find_worktree_idx(app, app.active_worktree_id) };
                let title: u8[>..] = if si >= 0 {
                    let t = app.txt(app.sessions[si].title);
                    if t.len > 0 { str(t) } else { str(tr(zh, "新聊天", "New chat")) }
                } else { str(tr(zh, "新聊天", "New chat")) };
                let _ = u2.container(left, kgpui::div(HEADER_TITLE_NODE + group).flex_row().items_center().gap(6).h(28).px(6).rounded(7).min_w(0)
                    .hover(th.bg_hover).pressed(th.bg_active)
                    .on_click(if si >= 0 { ACT_CHAT_OPTIONS + sid } else { menu_action }), str("Chat Title: ", title)) { a, btn =>
                    if si >= 0 && jump_chat_badge(app,app.sessions[si])==JumpBadge.Busy {
                        let _ = el_spinner(a, btn, 12, th.working, SPINNER_CHAT);
                    }
                    let _ = a.child(btn, kgpui::div(uid()).min_w(0).max_w(min(280.0, max(80.0, pane_w * 0.42)))
                        .text_size(14).line_height(20).font_weight(418).text_color(th.ink_primary).whitespace_nowrap().truncate(), title);
                };
                if wi >= 0 && pane_w >= 460.0 {
                    let wt = app.worktrees[wi];
                    let env_lbl = if wt.branch.len > 0 { app.txt(wt.branch) } else { app.txt(wt.name) };
                    let _ = u2.container(left, kgpui::div(uid()).flex_row().items_center().gap(4).h(22).px(6).rounded(6).flex_shrink_0()) { a, suf =>
                        let _ = el_icon(a, suf, if wt.is_primary { ICON_LAPTOP } else { ICON_BRANCH }, 12, th.ink_faint);
                        let _ = a.child(suf, kgpui::div(uid()).max_w(132).text_size(12).text_color(th.ink_muted).whitespace_nowrap().truncate(), env_lbl);
                    };
                }
            }
        };

        // Right: optional `Changes +N -M` pill (active chat only) + `...` (Chat actions) + `[|]` (Show Apps)
        let _ = u.container(b, kgpui::div(uid()).flex_row().items_center().gap(4).flex_shrink_0()) { u2, ctrls =>
            if show_global_controls && app.game_project && app.run_shells {
                let _=el_pill_btn(u2,ctrls,tr(zh,"运行游戏","Play"),ICON_PLAY,th,ACT_GAME_PLAY,true,false,26,"Play game with KRun",ACT_GAME_PLAY);
            }
            if !home && show_global_controls && pane_w >= 420.0 {
                var add_n = 0;
                var del_n = 0;
                var cnt = 0;
                for df in app.diff_files {
                    if df.worktree_id == app.active_worktree_id {
                        cnt++;
                        add_n += df.additions;
                        del_n += df.deletions;
                    }
                }
                if cnt > 0 {
                    let pill = kgpui::div(uid()).flex_row().items_center().gap(5).h(26).px(9).rounded_full().flex_shrink_0()
                        .bg(th.bg_surface).border_1().border_color(th.border_subtle)
                        .hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_APPS_SELECT_BASE + 1);
                    let _ = u2.container(ctrls, pill, "Review Changes") { a, p =>
                        let _ = el_nowrap(a, p, tr(zh, "变更", "Changes"), 12, th.ink_secondary, 500);
                        if add_n > 0 { let _ = el_nowrap(a, p, str("+", add_n), 11, th.git_added, 500); }
                        if del_n > 0 { let _ = el_nowrap(a, p, str("-", del_n), 11, th.git_deleted, 500); }
                    };
                }
            }
            let _ = el_icon_btn(u2, ctrls, ICON_MORE_H, th, menu_action, menu_open, 28, 14, "Chat actions", HEADER_MENU_NODE + group);
            if group>0 && sid>0 {
                let _ = el_icon_btn(u2, ctrls, ICON_CLOSE, th, ACT_CLOSE_SIDE_CHAT+group, false, 28, 14,
                    tr(zh,"关闭侧边对话","Close side chat"), HEADER_CLOSE_SIDE_NODE+group);
            }
            // The panel owns the single toggle in the open layout.
            if show_global_controls && !app.apps_panel_open && app.viewport_w >= 760.0 {
                let _ = el_icon_btn(u2, ctrls, ICON_SIDEBAR_RIGHT, th, ACT_APPS_TOGGLE, false, 28, 14,
                    "Show Apps", TAB_TOOLS + 1);
            }
        };
    };
}

let TAB_HINT_NODE: i64 = 9473;
struct ComposerHint {
    candidate: i64 = 0, since: i64 = 0, action: i64 = 0,
    anchor: kgpui::Rect, shown_at: i64 = 0, leave: i64 = -1,
    warm_until: i64 = 0, opacity: f32 = 0,
}

var composer_hint = ComposerHint { .. };

fn composer_hint_action(action: i64) -> i64 {
    if action==SET_UPDATE && updates.stage==UpdateStage.Current { return SET_UPDATE; }
    if action>=ACT_HEADER_PANE && action<ACT_COMPOSER_PANE_END { return ACT_HEADER_CHAT_MENU; }
    if action >= ACT_PANE_MODELS && action < ACT_PANE_MENTION { return ACT_TOGGLE_MODEL_MENU; }
    if action >= ACT_STOP_SESSION_BASE && action < ACT_STOP_SESSION_BASE + 1000000 { return ACT_STOP_CHAT; }
    if action == ACT_COMPOSER_MENU || action == ACT_TOGGLE_MODEL_MENU || action == ACT_SEND_CHAT || action == ACT_STOP_CHAT ||
       action == ACT_MULTITASK || action == ACT_PLAN_MODE || action == ACT_TASK_REVIEW || action == ACT_TASK_EXIT ||
       action == ACT_TOGGLE_SIDEBAR || action == ACT_OPEN_PALETTE || action == ACT_WT_BACK || action == ACT_WT_FORWARD ||
       (action >= ACT_APPS_TOGGLE && action <= ACT_APPS_TOGGLE_TERMINALS) || action == ACT_HEADER_CHAT_MENU || action == ACT_OPEN_FOLDER ||
       action == ACT_GROK_PROJECT || action == ACT_GROK_ENV || action == ACT_GROK_SIDEBAR ||
       (action >= DICTATE && action <= VOICE_TRANSCRIPT) || action == VOICE_REPLAY || action == VOICE_CANCEL_REPLY { return action; }
    0
}

fn composer_hint_label(app: AppState&, action: i64) -> const u8[:] {
    let zh = app.zh_locale;
    if action==SET_UPDATE { return tr(zh,"没有可用的更新","No updates available"); }
    if action == ACT_COMPOSER_MENU { return tr(zh, "模式、技能、MCP 与附件", "Modes, skills, MCPs and more"); }
    if action == ACT_TOGGLE_MODEL_MENU { return tr(zh, "选择模型", "Select model"); }
    if action == ACT_SEND_CHAT { return tr(zh, "发送", "Send"); }
    if action == ACT_STOP_CHAT { return tr(zh, "停止生成", "Stop generating"); }
    if action == ACT_MULTITASK { return tr(zh, "并行处理多个任务", "Run and coordinate multiple tasks"); }
    if action == ACT_TASK_EXIT { return tr(zh, "退出多任务模式", "Exit multitask mode"); }
    if action == ACT_TASK_REVIEW { return tr(zh, "检查任务列表", "Review tasks"); }
    if action == ACT_TOGGLE_SIDEBAR { return if app.sidebar_open { tr(zh, "隐藏侧边栏", "Hide Sidebar") } else { tr(zh, "显示侧边栏", "Show Sidebar") }; }
    if action == ACT_OPEN_PALETTE { return tr(zh, "搜索", "Search"); }
    if action == ACT_OPEN_FOLDER { return tr(zh, "打开工作区", "Open Workspace"); }
    if action == ACT_WT_BACK { return tr(zh, "返回", "Go Back"); }
    if action == ACT_WT_FORWARD { return tr(zh, "前进", "Go Forward"); }
    if action == ACT_APPS_TOGGLE { return if app.apps_panel_open { tr(zh, "隐藏应用", "Hide Apps") } else { tr(zh, "显示应用", "Show Apps") }; }
    if action == ACT_APPS_FULLSCREEN { return if app.apps_fullscreen { tr(zh,"退出全屏","Exit Full Screen") } else { tr(zh,"全屏显示","Enter Full Screen") }; }
    if action == ACT_APPS_LAUNCHER { return tr(zh,"打开应用","Open App"); }
    if action == ACT_APPS_TOGGLE_FILES_TREE { return tr(zh,"切换文件树","Toggle File Tree"); }
    if action==ACT_APPS_TOGGLE_TERMINALS {
        return if app.apps_terminal_list_open { tr(zh,"隐藏终端列表","Hide terminal list") } else { tr(zh,"显示终端列表","Show terminal list") };
    }
    if action == ACT_APPS_TOGGLE_CHANGES_LIST { return tr(zh,"切换变更列表","Toggle Changes List"); }
    if action > ACT_APPS_CLOSE_BASE && action <= ACT_APPS_CLOSE_BASE + 5 { return tr(zh,"关闭标签页","Close Tab"); }
    if action == ACT_APPS_SELECT_BASE + 1 { return tr(zh,"变更","Changes"); }
    if action == ACT_APPS_SELECT_BASE + 2 { return tr(zh,"文件","Files"); }
    if action == ACT_APPS_SELECT_BASE + 3 { return tr(zh,"终端","Terminal"); }
    if action == ACT_APPS_SELECT_BASE + 4 { return tr(zh,"浏览器","Browser"); }
    if action == ACT_APPS_SELECT_BASE+6 { return tr(zh,"画布","Canvas"); }
    if action == ACT_APPS_SELECT_BASE+5 || (action>=CONTEXT_TOGGLE && action<CONTEXT_TOGGLE+PANE_LIMIT) { return tr(zh,"上下文用量","Context usage"); }
    if action == ACT_HEADER_CHAT_MENU { return tr(zh, "聊天操作", "Chat actions"); }
    if action == ACT_GROK_PROJECT { return tr(zh, "选择项目或工作区", "Choose workspace"); }
    if action == ACT_GROK_ENV { return tr(zh, "运行环境", "Run environment"); }
    if action == ACT_GROK_SIDEBAR { return tr(zh, "自定义侧边栏", "Customize Sidebar"); }
    if action == ACT_PLAN_MODE {
        let i = find_session_idx(app, app.composer_session);
        if i >= 0 && active_plan(app.sessions[i]) { return tr(zh, "退出规划模式", "Exit plan mode"); }
        return tr(zh, "切换到规划模式", "Switch to plan mode");
    }
    if action == DICTATE { return tr(zh, "听写", "Dictate"); }
    if action == DICTATE_DISCARD { return tr(zh, "取消录音", "Cancel recording"); }
    if action == DICTATE_KEEP { return tr(zh, "停止录音并保留文字", "Stop and keep dictation"); }
    if action == DICTATE_SEND { return tr(zh, "发送听写内容", "Send dictation"); }
    if action == VOICE_OPEN { return tr(zh, "开始语音聊天", "Start voice chat"); }
    if action == VOICE_START { return tr(zh, "开始语音聊天", "Start voice chat"); }
    if action == VOICE_END { return tr(zh, "结束语音聊天", "End voice chat"); }
    if action == VOICE_MUTE { return if talk.muted { tr(zh, "取消静音", "Unmute") } else { tr(zh, "静音", "Mute") }; }
    if action == VOICE_SETTINGS { return tr(zh, "语音设置", "Voice settings"); }
    if action == VOICE_TRANSCRIPT { return if talk.transcript { tr(zh, "关闭文字记录", "Close transcript") } else { tr(zh, "查看文字记录", "View transcript") }; }
    if action == VOICE_REPLAY { return if talk.reading { tr(zh, "停止朗读", "Stop speaking") } else { tr(zh, "重新朗读", "Replay response") }; }
    if action == VOICE_CANCEL_REPLY { return tr(zh, "停止回复", "Stop response"); }
    ""
}

fn composer_hint_keys(app: AppState&, action: i64) -> const u8[:] {
    if action == ACT_COMPOSER_MENU { return "/"; }
    if action == ACT_TOGGLE_MODEL_MENU { return "⌘/"; }
    if action == ACT_TOGGLE_SIDEBAR { return "⌘B"; }
    if action == ACT_OPEN_PALETTE { return "⌘K"; }
    if action == ACT_APPS_TOGGLE { return "⌘⌥B"; }
    if action == ACT_GROK_SIDEBAR { return "⌘⌥F"; }
    if action == ACT_WT_BACK { return "⌘["; }
    if action == ACT_WT_FORWARD { return "⌘]"; }
    if action == DICTATE { return "⌘⇧Space"; }
    if action == ACT_PLAN_MODE { return "⇧Tab"; }
    if action == ACT_SEND_CHAT || action == ACT_TASK_REVIEW {
        return if app.submit_with_mod || composer_in_fence() { "⌘↵" } else { "Enter" };
    }
    if action == DICTATE_KEEP || (action == VOICE_END && !talk_listening()) { return "Esc"; }
    ""
}

fn step_composer_hint(h: ComposerHint&, target: i64, action: i64, r: kgpui::Rect, now: i64, reduce: bool) -> bool {
    let old = h;
    if h.leave >= 0 && now >= h.leave + 200 { h.action = 0; h.opacity = 0; }
    if target != h.candidate {
        h.candidate = target;
        h.since = now;
        if target == 0 && h.action != 0 && h.leave < 0 { h.leave = now; }
    }
    if target != 0 {
        let dwell = if h.action != 0 || now < h.warm_until { 0 } else if action == ACT_TOGGLE_SIDEBAR || action == ACT_OPEN_PALETTE ||
            action == ACT_WT_BACK || action == ACT_WT_FORWARD || action == ACT_APPS_TOGGLE ||
            action == ACT_HEADER_CHAT_MENU || action == ACT_OPEN_FOLDER || action == ACT_GROK_SIDEBAR { 100 } else { 300 };
        if h.action == action && h.leave < 0 {
            h.anchor = r;
        } else if now - h.since >= dwell {
            h.shown_at = if h.action != 0 && h.opacity >= 0.99 { now - 101 } else { now };
            h.action = action;
            h.anchor = r;
            h.leave = -1;
            h.warm_until = now + 700;
        }
    }
    if h.action != 0 {
        if h.leave >= 0 {
            let dt = now - h.leave;
            let fade:f32=if dt < 100 { 1.0 } else if reduce || dt >= 200 { 0.0 } else { 1.0 - (dt - 100) / 100.0 };
            if fade<h.opacity { h.opacity=fade; }
            if h.opacity <= 0.001 { h.action = 0; h.opacity = 0; h.leave = -1; }
        } else {
            let dt = now - h.shown_at;
            h.opacity = if reduce || dt >= 100 { 1.0 } else { clamp(dt / 100.0, 0.0, 1.0) };
            h.warm_until = now + 700;
        }
    }
    let waiting = (target != 0 && h.action == 0) || (h.action != 0 && (h.opacity < 0.999 || h.leave >= 0));
    waiting || h.action != old.action || abs(h.opacity - old.opacity) > 0.001 || h.anchor != old.anchor
}

// App launchers and tabs share their command IDs with icon buttons.
// Only the unlabeled controls need the generic app-name hint.
fn hint_for_control(id:i64,action:i64,width:f32) -> i64 {
    let slot=action-ACT_APPS_SELECT_BASE;
    if slot>=1 && slot<=6 {
        if id!=APPS_TAB_NODE+slot || width>=APPS_TAB_LABEL_WIDTH { return 0; }
    }
    if action==VOICE_START || (action==ACT_OPEN_FOLDER && id!=SIDEBAR_TOOLS+15) { return 0; }
    composer_hint_action(action)
}

fn step_tab_hint(app: AppState&, tree: kgpui::Tree&, ui: kgpui::Elements&, state: kgpui::State, now: i64) -> bool {
    let blocked = !app.window_focused || app.palette_open || app.create_modal_open ||
        app.model_menu_open || app.permission_menu_open || app.floating_terminal_open ||
        app.file_view.open || composer_menu.open || grok_pop_open() || mention_menu.open ||
        slash_menu.open || talk.settings || app.drag_target != DragTarget.None || state.capture != 0;
    if blocked {
        let repaint=composer_hint.action!=0;
        composer_hint=ComposerHint { .. };
        return repaint;
    }
    var ct = 0;
    var ca = 0;
    var cr = kgpui::Rect { .. };
    if state.hover != 0 {
        cr=element_rect(tree,state.hover);
        let a=hint_for_control(state.hover,ui.element_action(tree,state.hover),cr.w);
        if a!=0 && cr.w>0 && cr.h>0 { ct=state.hover; ca=a; }
    }
    step_composer_hint(composer_hint, ct, ca, cr, now, app.reduced_motion)
}

fn build_composer_hint(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let h = composer_hint;
    if h.action == 0 || h.opacity <= 0.001 || h.anchor.w <= 0 { return; }
    let label = composer_hint_label(app, h.action);
    if label.len == 0 { return; }
    if h.action==SET_UPDATE {
        if updates.stage!=UpdateStage.Current || app.top_view!=TopView.Settings { return; }
        let w:f32=if app.zh_locale { 117 } else { 165 };
        let left=clamp(h.anchor.x+(h.anchor.w-w)/2,8.0,max(8.0,app.viewport_w-w-8));
        let top=if h.anchor.y>=40 { h.anchor.y-40 } else { h.anchor.y+h.anchor.h+8 };
        var hint=kgpui::div(TAB_HINT_NODE).absolute().left(left).top(top).h(32).w(w).rounded(8)
            .flex_row().items_center().justify_center().bg(th.popover).border_1().border_color(th.border).opacity(h.opacity).shadow_md();
        hint.paint_only=true;
        let _=ui.container(parent,hint) { u,tip => let _=el_nowrap(u,tip,label,14,th.ink_primary,450); };
        return;
    }
    let keys = composer_hint_keys(app, h.action);
    var width: f32 = 22 + label.len * 6.5;
    if keys.len > 0 { width += 10 + keys.len * 6.0; }
    width = clamp(width, 48.0, min(320.0, app.viewport_w - 16.0));
    let x = clamp(h.anchor.x + (h.anchor.w - width) / 2, 8.0, max(8.0, app.viewport_w - width - 8.0));
    let above = h.anchor.y >= 46.0;
    let y = if above { h.anchor.y - 34.0 } else { min(app.viewport_h - 36.0, h.anchor.y + h.anchor.h + 8.0) };
    var box = kgpui::div(TAB_HINT_NODE).absolute().left(x).top(y).h(28).px(9).gap(7).rounded(7)
        .flex_row().items_center().bg(th.popover)
        .border_1().border_color(th.border).opacity(h.opacity).shadow_md();
    box.paint_only = true;
    let _ = ui.container(parent, box) { u, tip =>
        let _ = el_nowrap(u, tip, label, 12, th.ink_primary, 420);
        if keys.len > 0 { let _ = el_nowrap(u, tip, keys, 11, th.ink_muted, 500); }
    };
}
