namespace kwrok;
import kgpui;
import std;
import math;

// Never transfer pressed state to another tab or toolbar action after reflow.
let TAB_CLOSE_NODE:i64=87000000;
let TAB_TOOLS:i64=88000000;

fn pane_kind_icon(t: TabItem) -> i64 {
    match t.kind {
        Chat => ICON_MSG_SQUARE,
        Terminal => ICON_TERMINAL,
        Diff => ICON_DIFF,
        Editor => ICON_FILE,
        Browser => ICON_BROWSER,
    }
}

fn blank_home(app:AppState&,eff:EffectiveLayout) -> bool {
    if app.top_view!=TopView.Workspace || eff.groups!=1 || app.right_sidebar_open || app.show_status_bar { return false; }
    let ti=find_tab_idx(app,active_tab_id_for_group(app,0));
    if ti<0 || app.tabs[ti].kind!=PaneKind.Chat { return false; }
    for msg in app.messages { if msg.session_id==app.tabs[ti].session_id { return false; } }
    var consoles=0;
    for tab in app.tabs {
        if tab.worktree_id==app.active_worktree_id && tab.kind==PaneKind.Terminal { consoles++; if consoles>1 { return false; } }
        if tab.worktree_id==app.active_worktree_id && (tab.kind==PaneKind.Browser || tab.kind==PaneKind.Editor || tab.pinned) { return false; }
    }
    true
}

fn build_tab_bar(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout,
                 group: i64, show_global_controls: bool, traffic_inset: bool, pane_w: f32) {
    let active_tid = active_tab_id_for_group(app, group);
    let is_focused = app.focused_group == group;
    let pl_inset: f32 = if traffic_inset { 80.0 } else { 8.0 };

    if blank_home(app,eff) {
        let _=ui.container(parent,kgpui::div(if traffic_inset { ID_TITLE_DRAG } else { uid() })
            .flex_row().items_center().w_full().h(HEADER_H).pl(pl_inset).pr(13).gap(6).flex_shrink_0().bg(th.bg_canvas)) { u,bar =>
            if eff.left_w<4.0 { let _=el_icon_btn(u,bar,ICON_SIDEBAR_LEFT,th,ACT_TOGGLE_SIDEBAR,false,26,15,"Toggle Left Sidebar",TAB_TOOLS+0); }
            let _=u.child(bar,kgpui::div(uid()).flex_1().min_w(0));
            let _=el_icon_btn(u,bar,ICON_MORE_H,th,ACT_OPEN_TAB_MENU_BASE,app.create_tab_menu_open,26,15,"New Tab",NEW_TAB_NODE);
            if app.viewport_w>=820.0 { let _=el_icon_btn(u,bar,ICON_SIDEBAR_RIGHT,th,ACT_TOGGLE_RIGHT,false,26,15,"Toggle Right Sidebar",TAB_TOOLS+1); }
        };
        return;
    }
    // Keep the selected tab, overflow and new-tab controls inside this pane.
    var count = 0;
    var active = 0;
    for tab in app.tabs {
        if tab.group != group || tab.worktree_id != app.active_worktree_id { continue; }
        if tab.id == active_tid { active = count; }
        count++;
    }
    var free = pane_w - pl_inset - 54.0;
    if group == 0 && eff.left_w < 4.0 { free -= 29.0; }
    if show_global_controls {
        // Reserve the split button's space gradually before it appears.
        free -= clamp(eff.center_w-693.0,0.0,27.0);
        if app.viewport_h >= 520 { free -= 27.0; }
        if app.viewport_h >= 520 { free -= clamp(eff.center_w-893.0,0.0,27.0); }
        if eff.right_w < 4.0 && app.viewport_w >= 820.0 { free -= 27.0; }
    }
    let overflow = count > 1 && free < count * 112.0;
    // Below full size, narrow inactive titles before paging the strip. The
    // overflow button keeps its allocation until the adjacent tabs can grow.
    let reserve=if count>1 { clamp(27.0+count*112.0-free,0.0,27.0) } else { 0.0 };
    free -= reserve;
    let slots=max(1,min(count,1+(max(0.0,free-112.0)/60.0) as! i64));
    let first = clamp(active - slots/2,0,max(0,count-slots));
    let active_w=clamp(free/slots-11.0,if slots>1 { 101.0 } else { 48.0 },216.0);
    let inactive_w=clamp((free-active_w-11.0)/max(1,slots-1)-11.0,48.0,216.0);
    let bar = kgpui::div(if traffic_inset { ID_TITLE_DRAG } else { uid() })
        .flex_row().items_center().justify_between()
        .w_full().h(TABBAR_H).pl(pl_inset).pr(8).gap(6).flex_shrink_0().overflow_hidden()
        .bg(th.bg_background).border_b_1().border_color(th.strip_border);

    let _ = ui.container(parent, bar) { u, b =>
        // Left: sidebar reopen button (when collapsed) + Codex Floating Pill Tabs + `+` button
        let _ = u.container(b, kgpui::div(uid()).flex_row().items_center().gap(3).flex_1().min_w(0).overflow_hidden()) { u2, strip =>
            if group == 0 && eff.left_w < 4.0 {
                let _ = el_icon_btn(u2, strip, ICON_SIDEBAR_LEFT, th, ACT_TOGGLE_SIDEBAR, false, 24, 15, "Toggle Left Sidebar",TAB_TOOLS+0);
            }
            var prev_was_inactive = false;
            var tab_seen = 0;
            var ordinal = -1;
            for tab in app.tabs {
                if tab.group != group || tab.worktree_id != app.active_worktree_id { continue; }
                ordinal++;
                if ordinal < first || ordinal >= first + slots { continue; }
                let is_active = tab.id == active_tid;
                let pill_w=if is_active { active_w } else { inactive_w };

                if tab_seen > 0 && prev_was_inactive && !is_active {
                    let _ = u2.child(strip, kgpui::div(uid()).w(1).h(12).bg(th.tab_divider).flex_shrink_0());
                }

                let pill_bg = if is_active {
                    if is_focused { th.bg_tab_active } else { th.bg_tab_unfocused }
                } else {
                    rgba(0, 0, 0, 0)
                };
                let title_col = if is_active { th.ink_primary } else { th.ink_muted };
                let ic_col = if is_active { th.ink_primary } else { th.ink_muted };
                let tab_ax = str("Tab: ", app.txt(tab.title));
                let close_ax = str("Close Tab: ", app.txt(tab.title));

                var tab_el = kgpui::div(TAB_NODE+tab.id).relative()
                    .flex_row().items_center().gap(6).h(TAB_PILL_H).px(9).max_w(pill_w).rounded(R_SM).flex_shrink_0().overflow_hidden()
                    .bg(pill_bg).hover(th.bg_hover).pressed(th.bg_active)
                    .accessible(kgpui::Role.Tab).aria_selected(is_active)
                    .on_click(ACT_SELECT_TAB_BASE + tab.id);
                if !tab.pinned { tab_el = tab_el.on_drag(TAB_DRAG_KIND,tab.id); }
                if app.tab_drag.phase == kgpui::DragPhase.Active && app.tab_drag.payload == tab.id { tab_el = tab_el.opacity(0.42); }
                let _ = u2.container(strip, tab_el, tab_ax) { u3, pill =>

                    if tab.kind == PaneKind.Chat && pill_w >= 136.0 {
                        let idx = find_session_idx(app,tab.session_id);
                        let state = if idx >= 0 { app.sessions[idx].status } else { AgentStatus.Idle };
                        if state == AgentStatus.Working { let _ = el_spinner(u3, pill, 11, th.working); }
                        else if state == AgentStatus.Error || state == AgentStatus.NeedsYou { let _ = el_status_dot(u3,pill,state,th); }
                        else if idx >= 0 && app.sessions[idx].unread { let _ = el_status_dot(u3,pill,AgentStatus.Ready,th); }
                    }
                    if tab.kind == PaneKind.Terminal {
                        let i = terminal_index(app,selected_shell(app,tab.id));
                        if i >= 0 && app.terminals[i].attempted && !app.terminals[i].running {
                            let _ = el_status_dot(u3,pill,AgentStatus.Error,th);
                        }
                    }
                    if tab.kind == PaneKind.Editor && tab.file_idx >= 0 && tab.file_idx < app.documents.len {
                        let dirty = if tab.file_idx == app.editor_doc { app.editor_file_dirty } else { app.documents[tab.file_idx].dirty };
                        let doc = app.documents[tab.file_idx];
                        if doc.state!=DiskState.Current || (dirty && (!app.auto_save || doc.due<=0)) { let _ = u3.child(pill,kgpui::div(uid()).w(6).h(6).rounded_full().bg(th.needs_you).flex_shrink_0()); }
                    }
                    let _ = el_icon(u3, pill, if tab.pinned { ICON_PIN } else { pane_kind_icon(tab) }, 14, if tab.pinned { th.codex_accent } else { ic_col });
                    let _ = u3.child(pill, kgpui::div(uid()).min_w(0).max_w(min(144.0,max(12.0,pill_w - (if is_active { 68.0 } else { 41.0 })))).text_color(title_col).text_size(FS_SMALL).font_weight(if is_active { 600 } else { 400 }).whitespace_nowrap().truncate(), app.txt(tab.title));
                    if is_active && !tab.pinned && pill_w >= 94.0 {
                        let _ = el_icon_btn(u3, pill, ICON_CLOSE, th, ACT_CLOSE_TAB_BASE + tab.id, false, 16, 12, close_ax,TAB_CLOSE_NODE+tab.id);
                    }
                };
                prev_was_inactive = !is_active;
                tab_seen++;
            }
            if tab_seen > 0 {
                let _ = u2.child(strip, kgpui::div(uid()).w(1).h(12).mr(if overflow { 0.0 } else { reserve }).bg(th.tab_divider).flex_shrink_0());
            }
            if overflow {
                let _ = el_icon_btn(u2,strip,ICON_MORE_H,th,ACT_JUMP,false,24,14,"Show All Tabs",TAB_TOOLS+16+group);
            }
            let new_tab_ax: u8[>..] = if group == 0 { str("New Tab") } else { str("New Tab Group ", group) };
            let _ = el_icon_btn(u2, strip, ICON_PLUS, th, ACT_OPEN_TAB_MENU_BASE + group, app.create_tab_menu_open && app.create_tab_group == group, 26, 17, new_tab_ax,NEW_TAB_NODE+group);
        };

        // Right: Minimal Orca controls (`Split` / `Triple Split` when wide + `RightSidebarToggle` when closed)
        if show_global_controls {
            let _ = u.container(b, kgpui::div(uid()).flex_row().items_center().gap(3).flex_shrink_0()) { u2, ctrls =>
                if eff.center_w >= 720.0 {
                    let _ = el_icon_btn(u2, ctrls, ICON_SPLIT_H, th, if eff.split == SplitLayout.SplitHorizontal { ACT_SPLIT_SINGLE } else { ACT_SPLIT_H }, eff.split == SplitLayout.SplitHorizontal, 24, 13, "Split Horizontal",TAB_TOOLS+2);
                }
                if app.viewport_h >= 520 {
                    let _ = el_icon_btn(u2, ctrls, ICON_SPLIT_V, th, if eff.split == SplitLayout.SplitVertical { ACT_SPLIT_SINGLE } else { ACT_SPLIT_V }, eff.split == SplitLayout.SplitVertical, 24, 13, "Split Vertical",TAB_TOOLS+3);
                    if eff.center_w >= 920.0 {
                        let _ = el_icon_btn(u2, ctrls, ICON_KANBAN, th, if eff.split == SplitLayout.TripleOrca { ACT_SPLIT_SINGLE } else { ACT_SPLIT_TRIPLE }, eff.split == SplitLayout.TripleOrca, 24, 13, "Triple Split",TAB_TOOLS+4);
                    }
                }
                if eff.right_w < 4.0 && app.viewport_w >= 820.0 {
                    let _ = el_icon_btn(u2, ctrls, ICON_SIDEBAR_RIGHT, th, ACT_TOGGLE_RIGHT, false, 24, 15, "Toggle Right Sidebar",TAB_TOOLS+1);
                }
            };
        }
    };
}

let TAB_HINT_NODE: i64 = 9473;
// Composer hints have a different delay and placement from tab previews.
// Keep the dwell and exit timers local to the window, including while the
// pointer crosses the small gap between adjacent buttons.
struct ComposerHint {
    candidate:i64=0, since:i64=0, action:i64=0,
    anchor:kgpui::Rect, shown_at:i64=0, leave:i64= -1,
    warm_until:i64=0, opacity:f32=0,
}
fn composer_hint_action(action:i64) -> i64 {
    if action>=ACT_PANE_MODELS && action<ACT_PANE_MENTION { return ACT_TOGGLE_MODEL_MENU; }
    if action>=ACT_STOP_SESSION_BASE && action<ACT_STOP_SESSION_BASE+1000000 { return ACT_STOP_CHAT; }
    if action==ACT_COMPOSER_MENU || action==ACT_TOGGLE_MODEL_MENU || action==ACT_SEND_CHAT || action==ACT_STOP_CHAT ||
       action==ACT_MULTITASK || action==ACT_PLAN_MODE || action==ACT_REVIEW_PLAN_PERM || action==ACT_TASK_REVIEW || action==ACT_TASK_EXIT ||
       (action>=DICTATE && action<=VOICE_TRANSCRIPT) || action==VOICE_REPLAY || action==VOICE_CANCEL_REPLY { return action; }
    0
}
fn composer_hint_label(app:AppState&,action:i64) -> const u8[:] {
    let zh=app.zh_locale;
    if action==ACT_COMPOSER_MENU { return tr(zh,"模式、文件和设置","Modes, files and settings"); }
    if action==ACT_TOGGLE_MODEL_MENU { return tr(zh,"选择模型","Select model"); }
    if action==ACT_SEND_CHAT { return tr(zh,"发送","Send"); }
    if action==ACT_STOP_CHAT { return tr(zh,"停止生成","Stop generating"); }
    if action==ACT_MULTITASK { return tr(zh,"并行处理多个任务","Work on multiple tasks in parallel"); }
    if action==ACT_TASK_EXIT { return tr(zh,"退出多任务模式","Exit multitask mode"); }
    if action==ACT_TASK_REVIEW { return tr(zh,"检查任务列表","Review tasks"); }
    if action==ACT_REVIEW_PLAN_PERM { return tr(zh,"查看规划权限","Review plan permissions"); }
    if action==ACT_PLAN_MODE {
        let i=find_session_idx(app,app.composer_session);
        if i>=0 && active_plan(app.sessions[i]) { return tr(zh,"退出规划模式","Exit plan mode"); }
        return tr(zh,"切换到规划模式","Switch to plan mode");
    }
    if action==DICTATE { return tr(zh,"听写","Dictate"); }
    if action==DICTATE_DISCARD { return tr(zh,"取消录音","Cancel recording"); }
    if action==DICTATE_KEEP { return tr(zh,"停止录音并保留文字","Stop and keep dictation"); }
    if action==DICTATE_SEND { return tr(zh,"发送听写内容","Send dictation"); }
    if action==VOICE_OPEN { return tr(zh,"打开语音聊天","Open voice chat"); }
    if action==VOICE_START { return tr(zh,"开始语音聊天","Start voice chat"); }
    if action==VOICE_END { return tr(zh,"结束语音聊天","End voice chat"); }
    if action==VOICE_MUTE { return if talk.muted { tr(zh,"取消静音","Unmute") } else { tr(zh,"静音","Mute") }; }
    if action==VOICE_SETTINGS { return tr(zh,"语音聊天设置","Voice settings"); }
    if action==VOICE_TRANSCRIPT { return if talk.transcript { tr(zh,"关闭文字记录","Close transcript") } else { tr(zh,"查看文字记录","View transcript") }; }
    if action==VOICE_REPLAY { return if talk.reading { tr(zh,"停止朗读","Stop speaking") } else { tr(zh,"重新朗读","Replay response") }; }
    if action==VOICE_CANCEL_REPLY { return tr(zh,"停止回复","Stop response"); }
    ""
}
fn composer_hint_keys(app:AppState&,action:i64) -> const u8[:] {
    if action==ACT_COMPOSER_MENU { return "/"; }
    if action==ACT_TOGGLE_MODEL_MENU { return "⌘/"; }
    if action==DICTATE { return "⌘⇧Space"; }
    if action==ACT_PLAN_MODE { return "⇧Tab"; }
    if action==ACT_SEND_CHAT || action==ACT_TASK_REVIEW {
        return if app.submit_with_mod || composer_in_fence() { "⌘↵" } else { "Enter" };
    }
    if action==DICTATE_KEEP || (action==VOICE_END && !talk_listening()) { return "Esc"; }
    ""
}
fn step_composer_hint(h:ComposerHint&,target:i64,action:i64,r:kgpui::Rect,now:i64,reduce:bool) -> bool {
    let old=h;
    // Check elapsed time before changing target. A stalled frame can span
    // the entire close delay, fade and warm window.
    if h.leave>=0 && now>=h.leave+200 { h.action=0; h.opacity=0; }
    if target!=h.candidate {
        h.candidate=target;
        h.since=now;
    }
    if action!=0 {
        if h.action==0 && now>=h.warm_until && now-h.since<300 { return old.action!=0; }
        if h.action==0 { h.shown_at=now; }
        h.action=action;
        h.anchor=r;
        h.leave= -1;
    } else if h.action!=0 && h.leave<0 {
        h.leave=now;
        h.warm_until=now+100+200;
    }
    if h.action==0 { return old.action!=0; }
    let closing=h.leave>=0 && now>=h.leave+100;
    let t=if closing { now-h.leave-100 } else { now-h.shown_at };
    let p=if reduce { 1.0 } else { cubic_progress(t/100.0,0.165,0.84,0.44,1) };
    h.opacity=if closing { 1-p } else { p };
    if closing && p>=1 { h.action=0; }
    old.action!=h.action || old.opacity!=h.opacity || old.anchor!=h.anchor
}
fn composer_hint_span(text:const u8[:],size:f32) -> f32 {
    if text.len==0 { return 0; }
    var layout=kgpui::LabelLayout {..};
    let scale=max(1,live_font_scale);
    if live_book.ui_faces.len>0 && layout.layout_weighted(live_book.ui_faces,text,size*scale,400) {
        return ceil(layout.width/scale)+2.5;
    }
    // The headless renderer may not have loaded a font family.
    var width:f32=0;
    var i=0;
    while i<text.len {
        width+=if text[i]<128 { size*0.6 } else { size };
        i=kgpui::next_grapheme(text,i);
    }
    width+2.5
}
fn build_composer_hint(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let h=app.tab_hint.composer;
    if h.action==0 || h.opacity<0.001 { return; }
    let label=composer_hint_label(app,h.action);
    let keys=composer_hint_keys(app,h.action);
    let gap:f32=if h.action==ACT_SEND_CHAT || h.action==ACT_STOP_CHAT || h.action==ACT_TASK_REVIEW || h.action==DICTATE_SEND { 6 } else { 8 };
    let a=h.anchor;
    let w=min(min(app.viewport_w-16.0,300.0),20.0+composer_hint_span(label,14)+(if keys.len>0 { 12.0+composer_hint_span(keys,13) } else { 0.0 }));
    let x=clamp(a.x+(a.w-w)*0.5,8.0,max(8.0,app.viewport_w-w-8.0));
    let above=a.y>=8+32+gap;
    let dy=if app.reduced_motion { 0.0 } else { 2.0*(1-h.opacity) };
    let y=if above { a.y-gap-32+dy } else { a.y+a.h+gap-dy };
    var card=kgpui::div(TAB_HINT_NODE).absolute().left(x).top(clamp(y,8.0,max(8.0,app.viewport_h-40.0)))
        .w(w).h(32).flex_row().items_center().px(9).gap(12).rounded(8).bg(th.popover)
        .border_1().border_color(th.border).opacity(h.opacity).shadow_md()
        .centered_scale(if app.reduced_motion { 1.0 } else { 0.98+0.02*h.opacity });
    card.paint_only=true;
    let _=ui.container(parent,card) { u,row =>
        let _=el_label_grow(u,row,label,14,th.ink_primary);
        if keys.len>0 { let _=el_nowrap(u,row,keys,13,th.ink_muted); }
    };
}
struct TabHint {
    composer:ComposerHint=ComposerHint {..},
    shell_action: i64 = 0,
    shell_group: i64 = -1,
    candidate: i64 = -1,
    shown: i64 = -1,
    since: i64 = 0,
    warm_until: i64 = 0,
    slide: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    fade: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    top: f32 = 0,
    x: f32 = 0,
    opacity: f32 = 0,
}

fn tab_hint_width(app: AppState&) -> f32 { min(288.0,app.viewport_w-20.0) }

// The whole tab, including its close button, shares one dwell timer.
// A short grace period bridges the dividers when moving between tabs.
fn step_tab_hint(app: AppState&, tree: kgpui::Tree&, x: f32, y: f32, now: i64, blocked: bool, hover: i64=0, action: i64=0) -> bool {
    let old=app.tab_hint.shown;
    let old_composer=app.tab_hint.composer.action!=0;
    if blocked || app.context_tab>0 || app.top_view!=TopView.Workspace || app.tab_drag.phase!=kgpui::DragPhase.Idle ||
       app.drag_target!=DragTarget.None || app.text_drag.id!=ED_NONE || app.palette_open || app.create_modal_open ||
       app.model_menu_open || app.permission_menu_open || app.create_tab_menu_open || app.floating_terminal_open ||
       app.file_view.open || mention_menu.open || composer_menu.open || talk.settings || grok_pop_open() {
        app.tab_hint=TabHint { .. };
        return old>=0 || old_composer;
    }
    let code=if hover>0 { composer_hint_action(action) } else { 0 };
    if code!=0 {
        let button=element_rect(tree,hover);
        if button.w>0 && button.h>0 && kgpui::inside(button,x,y) {
            app.tab_hint.candidate= -1;
            app.tab_hint.shown= -1;
            let changed=step_composer_hint(app.tab_hint.composer,hover,code,button,now,app.reduced_motion);
            return changed || old>=0;
        }
    }
    let changed_hint=(old_composer || app.tab_hint.composer.candidate!=0) &&
        step_composer_hint(app.tab_hint.composer,0,0,kgpui::Rect {..},now,app.reduced_motion);
    var tid: i64 = -1;
    var r=kgpui::Rect { .. };
    for group in 0..PANE_LIMIT {
        let pane=element_rect(tree,PANE_NODE+group);
        if pane.w<=0 || y<pane.y || y>=pane.y+TABBAR_H || x<pane.x || x>=pane.x+pane.w { continue; }
        for tab in app.tabs {
            if tab.group!=group || tab.worktree_id!=app.active_worktree_id { continue; }
            let rect=element_rect(tree,TAB_NODE+tab.id);
            if rect.w>0 && kgpui::inside(rect,x,y) { tid=tab.id; r=rect; break; }
        }
        break;
    }
    var command=0;
    if tid<0 && hover>0 && is_shell_action(action) {
        let code=shell_action_code((action-ACT_TERM_PANE)%16);
        if shell_hint_label(app.zh_locale,code,false).len>0 {
            r=element_rect(tree,hover);
            if r.w>0 && kgpui::inside(r,x,y) {
                tid=TAB_NODE+action;
                command=code;
            }
        }
    }
    if tid!=app.tab_hint.candidate {
        app.tab_hint.candidate=tid;
        app.tab_hint.since=now;
    }
    if tid<0 {
        app.tab_hint.shown=-1;
        return old>=0 || changed_hint;
    }
    if old<0 && now>=app.tab_hint.warm_until && now-app.tab_hint.since<380 { return changed_hint; }
    let initial = old<0 && now>=app.tab_hint.warm_until;
    let width=if command>0 { shell_hint_width(app,command) } else { tab_hint_width(app) };
    let target=clamp(if command>0 { r.x+(r.w-width)*0.5 } else { r.x },10.0,app.viewport_w-width-10);
    if initial { let _=app.tab_hint.fade.follow(0,0,now,true); }
    let slide=app.tab_hint.slide.follow(target,0.135,now,initial || app.reduced_motion);
    let fade=app.tab_hint.fade.follow(1,0.105,now,app.reduced_motion);
    let top=if r.y+r.h+78<app.viewport_h { r.y+r.h+7 } else { max(6.0,r.y-72) };
    let changed=old!=tid || app.tab_hint.x!=slide.value || app.tab_hint.opacity!=fade.value || app.tab_hint.top!=top;
    app.tab_hint.shell_group=if command>0 { ((action-ACT_TERM_PANE)/16)%(PANE_LIMIT+1) } else { -1 };
    app.tab_hint.shell_action=command;
    app.tab_hint.shown=tid;
    app.tab_hint.warm_until=now+130;
    app.tab_hint.x=slide.value;
    app.tab_hint.top=top;
    app.tab_hint.opacity=fade.value;
    changed
}

fn shell_hint_width(app: AppState&, command: i64) -> f32 {
    let shortcut=command==ACT_TERM_RIGHT || command==ACT_TERM_DOWN;
    if app.zh_locale { return if shortcut { 142.0 } else { 108.0 }; }
    if shortcut { 188.0 } else { 166.0 }
}

fn build_tab_hint(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let hint=app.tab_hint;
    if hint.shown<0 || hint.opacity<0.01 { build_composer_hint(ui,parent,app,th); return; }
    if hint.shell_action>0 {
        let code=hint.shell_action;
        let layout=terminal_layout(app,active_tab_id_for_group(app,hint.shell_group));
        let label=shell_hint_label(app.zh_locale,code,layout.zoom);
        let card=kgpui::div(TAB_HINT_NODE).absolute().left(hint.x).top(hint.top-2*(1-hint.opacity))
            .w(shell_hint_width(app,code)).flex_row().items_center().justify_center().h(29).gap(8).rounded(8)
            .bg(th.popover).border_1().border_color(th.border_strong).opacity(hint.opacity).shadow_md();
        let _=ui.container(parent,card) { u, row =>
            let _=el_nowrap(u,row,label,FS_SMALL,th.ink_primary,500);
            if code==ACT_TERM_RIGHT || code==ACT_TERM_DOWN {
                let _=el_nowrap(u,row,if code==ACT_TERM_RIGHT { "⌘D" } else { "⇧⌘D" },FS_XS,th.ink_muted);
            }
        };
        return;
    }
    let idx=find_tab_idx(app,hint.shown);
    if idx<0 || app.tabs[idx].worktree_id!=app.active_worktree_id { return; }
    let tab=app.tabs[idx];
    let heading=app.txt(tab.title);
    let root=path_basename(active_worktree_dir(app));
    var detail=str(root);
    if tab.kind==PaneKind.Editor && tab.file_idx>=0 && tab.file_idx<app.documents.len {
        detail=str(app.txt(app.documents[tab.file_idx].path));
    } else if tab.kind==PaneKind.Chat {
        detail=str(provider_name(tab.provider)," · ",root);
    } else if tab.kind==PaneKind.Terminal {
        let layout=terminal_layout(app,tab.id);
        detail=if layout.tree.count>0 { str("zsh · ",layout.tree.count+1,tr(app.zh_locale," 个终端 · "," panes · "),root) } else { str("zsh · ",root) };
    }
    else if tab.kind==PaneKind.Browser {
        let i=web_index(app,tab.id);
        if i>=0 && app.web_tabs[i].url.len>0 { detail=str(app.txt(app.web_tabs[i].url)); }
    }
    else if tab.kind==PaneKind.Diff { detail=str("Git · ",root); }
    let card=kgpui::div(TAB_HINT_NODE).absolute().left(hint.x).top(hint.top-(1-hint.opacity)*3)
        .w(tab_hint_width(app)).flex_col().min_w(0).px(12).py(10).gap(5).rounded(11)
        .bg(th.popover).border_1().border_color(th.border_strong).opacity(hint.opacity).shadow_md();
    let _=ui.container(parent,card) { u, panel =>
        let _=u.child(panel,kgpui::div(uid()).text_size(FS_BODY).text_color(th.ink_primary).font_weight(600).w_full().text_left(),heading);
        let _=u.container(panel,kgpui::div(uid()).flex_row().items_center().gap(6).w_full().min_w(0)) { u2, row =>
            let _=el_icon(u2,row,pane_kind_icon(tab),12,th.ink_muted);
            let _=el_label_grow(u2,row,detail,FS_SMALL,th.ink_muted);
        };
    };
}
