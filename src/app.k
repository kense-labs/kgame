namespace kgame;
import kgpui;
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui;
import ffi;
import os;
import std;
import math;

// The SDL watcher and the normal event loop draw the same native workspace.
// AppKit can synchronously call the watcher during a live edge drag.
var live_host: desktop::Host       = desktop::Host { .. };
var live_images: desktop::Images   = desktop::Images { .. };
var live_book: FontBook            = FontBook { .. };
var live_app: AppState             = AppState { .. };
var live_tree: kgpui::Tree         = kgpui::Tree { .. };
var live_ui_els: kgpui::Elements   = kgpui::Elements { .. };
var live_scene: kgpui::Scene       = kgpui::Scene { .. };
var live_dpr: f32                  = 1.0;
var render_pixel_scale: f32        = 1.0;
var live_font_scale: i64           = 1;
var live_t0: i64                   = 0;
var live_resize_armed: bool        = false;
var live_resize_busy: bool         = false;
var live_resize_occurred: bool     = false;
var live_resize_last_ms:i64= -1000;
var live_resize_window:u64=0;
var live_resize_cocoa:u64=0;
var live_resize_pending=false;
var live_resize_drawing=false;

fn handle_live_resize_event(event: u64) {
    if !live_resize_armed || live_resize_busy || live_resize_drawing || event==0 || live_resize_window==0 { return; }
    let etype=ffi::load_u32(event);
    // SDL 3 dispatches both a pixel-size event and a timer expose. A
    // stationary pointer must not cause another full draw and present.
    let expose=etype==0x204 && ffi::load_i32(event+20)==1;
    if !expose && etype!=0x207 { return; }
    if !expose && (live_resize_cocoa==0 || macos::get(live_resize_cocoa,"inLiveResize")==0) { return; }
    let sdl_win=live_resize_window;
    live_resize_busy=true;
    defer live_resize_busy=false;
    let pw,ph=macos_get_window_pixel_size(sdl_win);
    if pw<=0 || ph<=0 { return; }
    let cur_sz=gfx::screen_size();
    let size_changed=pw!=cur_sz.x || ph!=cur_sz.y;
    let now_ms=(clock_ns()-live_t0)/1000000;
    if !size_changed && !live_resize_pending { return; }
    if size_changed {
        // Keep the newest geometry when several notifications land in one
        // refresh interval. The timer expose and main loop flush the tail.
        live_resize_pending=true;
        if now_ms-live_resize_last_ms<7 { return; }
        if kw_gfx_submit()==0 || kw_gfx_create_screen(pw,ph)==0 { return; }
    }
    let cur_dpr = max(1.0, gfx::pixel_density());
    if abs(cur_dpr - live_dpr) > 0.05 {
        live_dpr = cur_dpr;
        live_host.pixel_scale=live_dpr;
        live_font_scale = max(1, round(live_dpr) as! i64);
        live_book.revision++;
    }

    live_app.viewport_w = max(320.0, pw / live_dpr);
    live_app.viewport_h = max(240.0, ph / live_dpr);

    settle_viewport(live_app,now_ms);
    align_window_buttons();

    ui::input_from_gfx(live_host.ctx);
    live_host.viewport = kgpui::Rect { 0, 0, live_app.viewport_w, live_app.viewport_h };
    live_host.active = true;
    let ok = render_kgame_frame(live_host, live_tree, live_ui_els, live_scene, live_images, live_book, live_app, now_ms / 1000.0, live_font_scale);
    live_host.active = false;
    live_resize_occurred=true;
    if ok && macos_present_live_resize_frame(sdl_win,pw,ph) {
        live_resize_last_ms=now_ms;
        live_resize_pending=false;
    }
}

export raw "kgame_live_resize_watch" fn live_resize_watch(check: u64, event: u64) -> u8 {
    if check == 0 || sdl::main_thread(check) != 0 {
        handle_live_resize_event(event);
    }
    return 1;
}

fn settle_viewport(app:AppState&,now:i64) {
    // Measure against the incoming pane, not the previous frame. A new
    // viewport never restarts a spring left over from a sidebar toggle.
    let _=compute_effective_layout(app);
    var t=build_motion_targets(app,now);
    t.sidebar_dragging=true;
    t.right_dragging=true;
    t.split_dragging=true;
    t.right_split_dragging=true;
    t.resizing=true;
    let _=step_motion(app.motion,t,now);
}

fn create_from_slot_index(tab: CreateFromTab) -> f32 {
    match tab {
        Smart => 0.0,
        GitHub => 1.0,
        Branch => 2.0,
        Name => 3.0,
    }
}

fn current_view_key(app: AppState&) -> i64 {
    let tv: i64 = match app.top_view {
        Workspace => 0,
        Settings => 1,
        Automations => 2,
        Customize => 3,
        Crew => 4,
    };
    let ss: i64 = match app.settings_section {
        General => 0,
        Appearance => 1,
        Chat => 2,
        Providers => 3,
        Voice => 4,
        Source => 5,
        Terminal => 6,
        Shortcuts => 7,
    };
    tv * 16 + (if tv==1 { ss } else if tv==3 { app.customize_tab } else if tv==2 && app.flow.deleting>=0 { 2 } else if tv==2 && app.flow.editing { 1 } else { 0 })
}

fn build_motion_targets(app: AppState&, now_ms: i64) -> MotionTargets {
    var targets=MotionTargets {
        task_policy_index: if app.task_preview.isolated { 0.0 } else { 1.0 },
        picture_mode:app.review.picture_mode,
        sidebar_open: app.sidebar_open,
        sidebar_target: app.sidebar_width,
        sidebar_dragging: app.drag_target == DragTarget.LeftSidebar,
        right_open: app.apps_panel_open && app.top_view == TopView.Workspace,
        right_target: app.apps_panel_width,
        right_dragging: app.drag_target == DragTarget.RightSidebar,
        split_target: app.split_ratio,
        split_dragging: app.drag_target == DragTarget.PaneCut,
        right_split_target: app.right_split_ratio,
        right_split_dragging: app.drag_target == DragTarget.PaneCut,
        create_modal_open: app.create_modal_open || app.remove_target>=0,
        github_login_open: app.github_login_open,
        tree_picker: tree_choice_open(app),
        tree_prompt: app.create_modal_open && app.create_advanced_open,
        palette_open: app.palette_open,
        review_pop_open: app.review.options>=0,
        perm_open: app.permission_menu_open,
        model_open: app.model_menu_open,
        model_editing: app.model_menu_open && app.model_menu.editing>=0,
        floating_open: app.floating_terminal_open,
        toast_open: app.toast_text.len > 0 && now_ms < app.toast_until_ms,
        reduced_motion: app.reduced_motion,
        full_width_chat: app.full_width_chat,
        composer_height: composer_height_target(app),
        composer_focused: app.window_focused && app.active_editor_id == ED_COMPOSER && !app.pty_focused,
        composer_has_text: !session_running(app,app.composer_session) && trim_slice(ed_composer.text).len > 0,
        flow_open:app.flow.menu!=0, flow_kind:flow_kind_slot(app.flow.draft.kind), flow_cadence:app.flow.draft.cadence, flow_enabled:app.flow.draft.enabled,
        create_from_index: create_from_slot_index(app.create_from_tab),
        dark_mode: app.dark_mode,
        zh_locale: app.zh_locale,
        create_more: app.create_more,
        auto_save: app.auto_save, final_newline: app.final_newline, diff_wrap: app.review.wrap,
        diff_side_by_side: app.diff_side_by_side,
        diff_numbers: app.review.numbers,
        diff_spaces: app.review.spaces,
        diff_collapse: app.review.collapse,
        diff_tree: app.review.tree,
        submit_with_mod: app.submit_with_mod,
        browser_links: app.browser_links,
        restore_workspace: app.restore_workspace,
        check_updates: app.check_updates, auto_cli_updates: app.auto_cli_updates,
        flow_filter_index: app.flow_filter,
        customize_tab_index: app.customize_tab,
        customize_switches_mask: app.customize_plugins,
        customize_mcps_mask: app.customize_mcps,
        customize_hooks_mask: app.customize_hooks,
        customize_rules_always: app.customize_rules_always,
        view_key: current_view_key(app),
    };
    if app.top_view==TopView.Automations && !app.flow.editing {
        targets.flow_rows=min(FLOW_LIMIT,app.flows.len);
        for i in targets.flow_rows {
            targets.flow_ids[i]=app.flows[i].id;
            targets.flow_on[i]=app.flows[i].enabled;
        }
    }
    targets
}

fn apply_scene_preset(app: AppState&, preset: const u8[:], now_ms: i64) {
    if preset.len == 0 { return; }
    app.review.options= -1;
    close_find(app);
    close_disk_review(app);
    close_popovers(app);
    app.dark_mode = true;
    app.zh_locale = true;
    app.top_view = TopView.Workspace;
    app.create_modal_open = false;
    app.github_login_open = false;
    app.github_account = GitHubAccount { .. };
    app.palette_open = false;
    app.palette_tab = 0;
    app.permission_menu_open = false;
    app.model_menu_open = false;
    app.floating_terminal_open = false;
    close_review_note(app);
    app.sidebar_open = true;
    app.sidebar_width = SIDEBAR_DEFAULT_W;
    app.apps_panel_open = false;
    app.apps_panel_width = 540.0;
    app.apps_fullscreen = false;
    app.apps_tab = AppsTab.Empty;
    app.apps_open_mask = 0;
    app.context_panel=ContextPanel {..};
    app.split_layout = SplitLayout.Single;
    app.pane_tree = PaneTree { .. };
    app.focused_group = 0;

    for tab in app.tabs {
        if tab.worktree_id == app.active_worktree_id && tab.kind == PaneKind.Chat && tab.group == 0 {
            app.active_tab_g0 = tab.id;
            bind_composer(app, tab.session_id);
            break;
        }
    }
    app.pty_focused = false;
    app.active_editor_id = ED_COMPOSER;
    if str_eq(preset, "build_dark") || str_eq(preset, "workspace_dark") {
        app.messages.clear();
        app.dark_mode = true;
        app.zh_locale = true;
    } else if str_eq(preset, "build_light") || str_eq(preset, "workspace_light") {
        app.messages.clear();
        app.dark_mode = false;
        app.zh_locale = true;
    } else if str_eq(preset, "build_en") {
        app.messages.clear();
        app.dark_mode = true;
        app.zh_locale = false;
    } else if str_eq(preset, "chat_active") || str_eq(preset, "grok_chat") || str_eq(preset,"context_usage") || str_eq(preset,"context_report") {
        let sid = active_session_id(app);
        app.messages.clear();
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: sid, kar_turn: 1, kind: MsgKind.UserPrompt, provider: ProviderKind.Anthropic,
            title: Span { 0, 0 },
            body: app.put_txt("检查关卡的触控操作，确保窄屏时仍能看到计分和暂停按钮。"),
            meta: Span { 0, 0 }, delta_add: 0, delta_del: 0, timestamp: app.put_txt("23:18"), expanded: false, approval_cmd: Span { 0, 0 }, approval_state: 0,
        });
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: sid, kar_turn: 1, kind: MsgKind.ReasoningFold, provider: ProviderKind.Anthropic,
            title: app.put_txt("已思考 3s"),
            body: app.put_txt("核对 src/ui/shell.k 三栏布局与 src/ui/apps_panel.k 面板尺寸。"),
            meta: app.put_txt("3s"), delta_add: 0, delta_del: 0, timestamp: Span { 0, 0 }, expanded: false, approval_cmd: Span { 0, 0 }, approval_state: 0,
        });
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: sid, kar_turn: 1, kind: MsgKind.ToolRow, provider: ProviderKind.Anthropic,
            title: app.put_txt("Read"), body: app.put_txt("src/ui/shell.k"), meta: Span { 0, 0 },
            delta_add: 0, delta_del: 0, timestamp: Span { 0, 0 }, expanded: false, approval_cmd: Span { 0, 0 }, approval_state: 0,
        });
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: sid, kar_turn: 1, kind: MsgKind.ToolRow, provider: ProviderKind.Anthropic,
            title: app.put_txt("Edited"), body: app.put_txt("src/ui/apps_panel.k"), meta: app.put_txt("+42"),
            delta_add: 42, delta_del: 6, timestamp: Span { 0, 0 }, expanded: false, approval_cmd: Span { 0, 0 }, approval_state: 0,
        });
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: sid, kar_turn: 1, kind: MsgKind.AssistantText, provider: ProviderKind.Anthropic,
            title: Span { 0, 0 },
            body: app.put_txt("工作台布局检查结果：\n\n1. **左侧栏** `248px`（`#1c1c1c`），仅保留原生图标、新建聊天/自动化/自定义导航与筛选按钮。\n2. **中央主画布** `#181818`，底部输入框圆角 `22px`，仅保留 `规划新想法 ⇧Tab` 与 `多任务`。\n3. **右侧 Apps 面板** 支持 `变更 / 文件 / 终端 / 浏览器` 与全屏切换。"),
            meta: Span { 0, 0 }, delta_add: 0, delta_del: 0, timestamp: app.put_txt("23:18"), expanded: false, approval_cmd: Span { 0, 0 }, approval_state: 0,
        });
        if str_eq(preset,"context_usage") {
            app.context_panel.data=context_usage(app,sid);
            app.context_panel.preview=sid;
        } else if str_eq(preset,"context_report") {
            context_open_report(app,sid,7,now_ms);
        }
    } else if str_eq(preset, "apps_empty") {
        app.apps_panel_open = true;
        app.apps_tab = AppsTab.Empty;
    } else if str_eq(preset, "apps_changes") || str_eq(preset, "diff_notes") || str_eq(preset, "review_all") {
        apps_open_tab(app, AppsTab.Changes, now_ms);
        if str_eq(preset, "review_all") {
            let _ = handle_action(app, REVIEW_ALL, now_ms);
            let deadline = clock_ns() + 5000000000;
            while app.review.owner >= 0 && clock_ns() < deadline { let _ = poll_review(app); sleep_ms(3); }
            stop_review(app);
        }
    } else if str_eq(preset, "apps_files") || str_eq(preset, "files_tree") || str_eq(preset, "code_light") {
        if str_eq(preset, "code_light") { app.dark_mode = false; }
        let _ = open_document(app, "src/ui/shell.k", 1, 1, now_ms);
        apps_open_tab(app, AppsTab.Files, now_ms);
        app.reduced_motion = true;
    } else if str_eq(preset, "apps_terminal") || str_eq(preset, "terminal_idle") {
        apps_open_tab(app, AppsTab.Terminal, now_ms);
    } else if str_eq(preset, "apps_browser") || str_eq(preset, "browser") {
        apps_open_tab(app, AppsTab.Browser, now_ms);
    } else if str_eq(preset, "apps_fullscreen") {
        apps_open_tab(app, AppsTab.Files, now_ms);
        let _ = open_document(app, "src/ui/apps_panel.k", 1, 1, now_ms);
        app.apps_fullscreen = true;
    } else if str_eq(preset, "split_chat") || str_eq(preset, "chat_groups") {
        app.split_layout = SplitLayout.SplitHorizontal;
        let sid = alloc_id(app);
        app.sessions.push(SessionInfo { id: sid, worktree_id: app.active_worktree_id, title: app.put_txt("Review"), .. });
        let _ = set_chat_backend(app, sid, 5);
        let _ = ensure_pane_tab(app, 1, PaneKind.Chat, "Review", ProviderKind.Ollama, sid, -1);
        app.reduced_motion = true;
    } else if str_eq(preset, "create_modal") {
        app.create_modal_open = true;
        app.create_from_tab = CreateFromTab.Smart;
        editor_set(ED_CREATE_NAME, "Speed up checkout CI");
        editor_set(ED_CREATE_PROMPT, "Add Anthropic & Ollama streaming verification tests");
        app.active_editor_id = ED_CREATE_NAME;
    } else if str_eq(preset, "github_login") {
        app.github_login_open = true;
        app.github_account.error = arena_empty();
        editor_set(ED_GITHUB_TOKEN, "ghp_example_token_123456");
        app.active_editor_id = ED_GITHUB_TOKEN;
    } else if str_eq(preset, "github_signed_in") {
        app.github_account = GitHubAccount {
            signed_in: true,
            login: app.put_txt("octocat"),
            name: app.put_txt("The Octocat"),
            email: app.put_txt("octocat@github.com"),
            avatar_url: arena_empty(),
            html_url: app.put_txt("https://github.com/octocat"),
            plan: app.put_txt("pro"),
            source: app.put_txt("token"),
            token: app.put_txt("ghp_demo_token_readonly"),
            public_repos: 42,
            verified_at: now_ms,
            error: arena_empty(),
            ..
        };
        enter_settings(app);
        app.settings_section = SettingsSection.General;
    } else if str_eq(preset, "editor_find") {
        let _ = open_document(app, "src/syntax.k", 1, 1, now_ms);
        let _ = find_action(app, ACT_FIND_REPLACE, now_ms);
        editor_set(ED_FIND, "Grammar");
        editor_set(ED_REPLACE, "Language");
        refresh_find(app, 0);
    } else if str_eq(preset, "composer_long") {
        app.active_editor_id = ED_COMPOSER;
        editor_set(ED_COMPOSER, "请检查以下行为，并给出复现步骤。\n\n1. 通过快捷键切换工作树\n2. 搜索并打开 @src/navigation.k\n3. 保留未提交的编辑\n4. 检查中文输入和撤销\n5. 运行测试");
    } else if str_eq(preset, "palette_all") || str_eq(preset, "quick_open") || str_eq(preset, "jump") {
        picker_open(app, if str_eq(preset, "jump") { Picker.Jump } else if str_eq(preset, "quick_open") { Picker.Files } else { Picker.All });
        while index_step(app) {}
        if app.picker == Picker.Files { editor_set(ED_SEARCH, "src ui"); }
        picker_refresh(app);
    } else if str_eq(preset, "customize") || str_eq(preset, "customize_mcps") || str_eq(preset, "customize_skills") || str_eq(preset, "customize_rules") {
        app.top_view = TopView.Customize;
        app.customize_tab = if str_eq(preset, "customize_mcps") { 1 } else if str_eq(preset, "customize_skills") { 2 } else if str_eq(preset, "customize_rules") { 4 } else { 0 };
        customize_sync_rules(app);
        app.active_editor_id = if app.customize_tab == 4 { ED_CUSTOMIZE_RULES } else { ED_NONE };
    } else if str_eq(preset, "automations") {
        app.top_view = TopView.Automations;
        app.active_editor_id = ED_NONE;
    } else if str_eq(preset, "settings") || str_eq(preset, "settings_providers") || str_eq(preset, "settings_appearance") {
        enter_settings(app);
        app.settings_section = if str_eq(preset, "settings_providers") { SettingsSection.Providers }
            else if str_eq(preset, "settings_appearance") { SettingsSection.Appearance } else { SettingsSection.General };
        sync_provider_editors(app);
    }

    var tgt = build_motion_targets(app, now_ms);
    tgt.reduced_motion = true;
    let _ = step_motion(app.motion, tgt, now_ms);
}

fn sync_composer_anchors(app:AppState&,tree:kgpui::Tree&) -> bool {
    var moved=false;
    if talk.settings || talk.options.value>0 {
        let r=element_rect(tree,VOICE_SETTINGS_BUTTON);
        if r.w>0 && r!=talk.option_anchor { talk.option_anchor=r; moved=true; }
    }
    if mention_menu.open || composer_menu.open || slash_menu.open {
        let box=element_rect(tree,COMPOSER_BOX+app.focused_group);
        if box.w>0 && mention_menu.open && mention_menu.anchor!=box { mention_menu.anchor=box; moved=true; }
        if box.w>0 && composer_menu.open && composer_menu.anchor!=box { composer_menu.anchor=box; moved=true; }
        if box.w>0 && slash_menu.open && slash_menu.anchor!=box { slash_menu.anchor=box; moved=true; }
    }
    if app.permission_menu_open {
        let r=element_rect(tree,COMPOSER_PLUS+app.focused_group);
        if r.w>0 && r!=app.permission_anchor { app.permission_anchor=r; moved=true; }
    }
    if app.model_menu_open {
        let r=element_rect(tree,MODEL_BUTTON+app.focused_group);
        if r.w>0 {
            if r!=app.model_anchor { app.model_anchor=r; moved=true; }
            app.model_menu.anchor_vh=app.viewport_h;
            let before_side=app.model_menu.side;
            model_place(app);
            if app.model_menu.side!=before_side { moved=true; }
        }
    }
    if sync_grok_pop_anchor(app, tree) { moved=true; }
    moved
}

// A chat pane reuses its scroll handle when switching tabs. Keep the reading
// position on the session, and apply the new tab's request before layout.
fn chat_scroll_mask(app:AppState&,tree:kgpui::Tree&) -> i64 {
    var mask:i64=0;
    if app.top_view!=TopView.Workspace { return 0; }
    for g in 0..app.plan.count+1 {
        let sc=scroll_handle_for_group(app,g);
        if sc.scroll_node(tree)>=0 && !sc.is_scrolled_to_end(tree,84.0) { mask|=1<<g; }
    }
    mask
}

// The transcript intentionally extends underneath the composer. Its visible
// reading area ends at the first floating control, not the scroll mask.
fn chat_reading_area(tree:kgpui::Tree&,sc:kgpui::ScrollHandle,g:i64) -> kgpui::Rect {
    var area=sc.bounds(tree);
    for id in [CHAT_DOCK_GUARD+g,CHAT_FLOAT_ROW+g] {
        let r=element_rect(tree,id);
        if r.h>0 { area.h=clamp(r.y-area.y,0.0,area.h); }
    }
    area
}

struct ChatTailLayout {
    owner:i64[PANE_LIMIT]=[-1;PANE_LIMIT],
    areas:kgpui::Rect[PANE_LIMIT]=[kgpui::Rect {..};PANE_LIMIT],
}

fn chat_tail_layout(app:AppState&,tree:kgpui::Tree&) -> ChatTailLayout {
    var old=ChatTailLayout {..};
    if app.top_view!=TopView.Workspace || app.apps_fullscreen { return old; }
    for g in 0..app.plan.count+1 {
        let sid=app.chat_scroll_owner[g];
        let sc=scroll_handle_for_group(app,g);
        if sid<0 || !sc.is_scrolled_to_end(tree,4) { continue; }
        old.owner[g]=sid;
        old.areas[g]=chat_reading_area(tree,sc,g);
        // A pending explicit scroll must win over an automatic layout fix.
        for request in tree.scroll_requests {
            if request.owner==sc.id { old.owner[g]= -1; break; }
        }
    }
    old
}

fn retain_chat_tail(app:AppState&,tree:kgpui::Tree&,old:ChatTailLayout&) -> bool {
    var moved=false;
    for g in 0..app.plan.count+1 {
        if old.owner[g]<0 || old.owner[g]!=app.chat_scroll_owner[g] { continue; }
        let sc=scroll_handle_for_group(app,g);
        if sc.scroll_node(tree)<0 || sc.is_scrolled_to_end(tree,0) { continue; }
        let area=chat_reading_area(tree,sc,g);
        if area.w==old.areas[g].w && area.h==old.areas[g].h { continue; }
        if sc.set_offset(tree,kgpui::Point {0,-sc.max_offset(tree).y}) { moved=true; }
    }
    moved
}

// KGPUI already reveals the focused control inside the physical scroller.
// Account for the dock only on keyboard focus changes, never on wheel input.
fn reveal_chat_focus(app:AppState&,tree:kgpui::Tree&,state:kgpui::State) -> bool {
    if !state.keyboard || state.focus<=0 || app.top_view!=TopView.Workspace || app.apps_fullscreen { return false; }
    for g in 0..app.plan.count+1 {
        let sc=scroll_handle_for_group(app,g);
        if state.focus==sc.id || !tree.contains_target(sc.id,state.focus) || sc.scroll_node(tree)<0 { continue; }
        let area=chat_reading_area(tree,sc,g);
        let target=element_rect(tree,state.focus);
        if area.h<32 || target.h<=0 { return false; }
        let top=area.y+12;
        let bottom=area.y+area.h-8;
        let delta=if target.y<top { target.y-top } else { max(0.0,target.y+min(target.h,bottom-top)-bottom) };
        let offset=sc.offset(tree).y;
        let next=clamp(offset-delta,-sc.max_offset(tree).y,0.0);
        return next!=offset && sc.set_offset(tree,kgpui::Point {0,next});
    }
    false
}

fn prepare_chat_scroll(app:AppState&,tree:kgpui::Tree&) {
    let layout=compute_effective_layout(app);
    for g in 0..PANE_LIMIT {
        let prev=app.chat_scroll_owner[g];
        let sc=scroll_handle_for_group(app,g);
        let shown=app.top_view==TopView.Workspace && !app.apps_fullscreen && group_visible(layout,g);
        let ti=if shown { find_tab_idx(app,active_tab_id_for_group(app,g)) } else { -1 };
        let sid=if ti>=0 && app.tabs[ti].kind==PaneKind.Chat { app.tabs[ti].session_id } else { -1 };
        let jump=(app.chat_scroll_to_end_mask & (1<<g))!=0;
        if prev==sid && !jump { continue; }
        if prev>=0 && prev!=sid && sc.scroll_node(tree)>=0 {
            let si=find_session_idx(app,prev);
            if si>=0 {
                app.sessions[si].reading_offset=if sc.is_scrolled_to_end(tree,4.0) { 1.0 } else { sc.offset(tree).y };
            }
        }
        app.chat_scroll_owner[g]=sid;
        let _=sc.cancel_scroll(tree);
        if sid<0 { continue; }
        let si=find_session_idx(app,sid);
        if jump || si<0 || app.sessions[si].reading_offset>0 {
            let _=sc.scroll_to_bottom(tree);
            app.chat_off_bottom_mask &= ~(1<<g);
        } else {
            let _=tree.queue_scroll(kgpui::ScrollRequest {sc.id,kgpui::ScrollIntent.Translation,0,0,0,app.sessions[si].reading_offset});
        }
    }
    app.chat_scroll_to_end_mask=0;
}

fn chat_follow_output(app:AppState&,tree:kgpui::Tree&,before:i64) -> i64 {
    var mask:i64=0;
    for g in 0..app.plan.count+1 {
        let ti=find_tab_idx(app,active_tab_id_for_group(app,g));
        if ti<0 || app.tabs[ti].kind!=PaneKind.Chat { continue; }
        let sid=app.tabs[ti].session_id;
        let si=find_session_idx(app,sid);
        let sc=scroll_handle_for_group(app,g);
        let at_end=sc.is_scrolled_to_end(tree,4.0);
        if at_end && si>=0 && app.sessions[si].new_output { mask|=1<<g; }
        for mi in min(before,app.messages.len)..app.messages.len {
            let m=app.messages[mi];
            if m.session_id==sid && (at_end || m.kind==MsgKind.UserPrompt) { mask|=1<<g; break; }
        }
    }
    mask
}

// Both layout and idle frames sample the same clock, even when the
// provider is quiet. Blink and progress highlights never require layout.
fn paint_kgame_scene(app:AppState&,book:FontBook&,tree:kgpui::Tree&,ui_els:kgpui::Elements&,
                     state:kgpui::State,scene:kgpui::Scene&,scale:f32) -> bool {
    field_ime_id=0;
    composer_blink_sync(app,app.motion.now_ms);
    let th=active_theme(app.dark_mode);
    ui_els.paint_elements_with(tree,state,scene,scale) { canvas, idx, node =>
        paint_custom_node(app,book,th,canvas,node)
    }
}

fn render_kgame_frame(host: desktop::Host&, tree: kgpui::Tree&, ui_els: kgpui::Elements&,
                      scene: kgpui::Scene&, images: desktop::Images&, book: FontBook&,
                      app: AppState&, seconds: f64, font_scale: i64 = 1) -> bool {
    render_pixel_scale = max(1.0, host.pixel_scale);
    if app.top_view==TopView.Customize { market_sync_search(app); }
    if app.context_panel.preview>=0 && (app.context_panel.preview!=app.composer_session || app.top_view!=TopView.Workspace) {
        app.context_panel.preview= -1;
    }
    let fonts = ui_fonts(book, font_scale);
    sync_visible_group(app);
    if app.review.options>=0 {
        if !group_visible(compute_effective_layout(app),app.review.options) { app.review.options= -1; }
    }
    if app.review.options>=0 {
        let anchor=element_rect(tree,REVIEW_MENU_NODE+app.review.options);
        if anchor.w>0 { app.review.anchor=anchor; }
    }
    if app.model_menu_open && model_owner(app)!=app.model_menu.owner { close_popovers(app); }
    if app.permission_menu_open && model_owner(app)!=app.permission_owner { close_popovers(app); }
    if app.model_menu_open { rebuild_model_rows(app); }
    let _=sync_composer_anchors(app,tree);
    if app.flow.menu!=0 {
        let rect=element_rect(tree,flow_anchor_id(app.flow.menu));
        if app.flow.menu>=FLOW_MORE && (rect.w<=0 || !flow_row_current(app,app.flow.menu)) { app.flow.menu=0; }
        else if rect.w>0 { app.flow.anchor=rect; }
    }
    var tail=chat_tail_layout(app,tree);
    prepare_chat_scroll(app,tree);
    prepare_terminals(app,tree);
    if tree_choice_open(app) { tree_refresh_rows(app); }
    if app.palette_open && app.pick_revision != ed_search.revision { picker_refresh(app); }
    if app.review.reset_tree {
        let _=kgpui::scroll_handle(REVIEW_TREE_NODE+app.focused_group).scroll_to_top(tree);
        app.review.reset_tree=false;
    }
    if app.reset_diff_scroll {
        let _ = app.diff_scroll.scroll_to_top(tree);
        for g in 1..PANE_LIMIT {
            let scroll=kgpui::scroll_handle(70000500+g);
            if scroll.scroll_node(tree)>=0 { let _=scroll.scroll_to_top(tree); }
        }
        app.reset_diff_scroll = false;
    }
    market_before_layout(app,tree);
    if app.top_view==TopView.Crew && app.studio_reset>=0 {
        let scroll=kgpui::scroll_handle(STUDIO_SCROLL+app.studio_reset);
        let _=scroll.scroll_to_top(tree);
        app.studio_reset= -1;
    }
    if app.reset_changes_scroll {
        let _ = app.right_scroll.scroll_to_top(tree);
        if app.top_view==TopView.Settings { let _=app.settings_scroll.scroll_to_top(tree); }
        else { let _=app.page_scroll.scroll_to_top(tree); }
        app.reset_changes_scroll = false;
    }
    if app.chat_git.choice>=0 && (app.chat_git.project!=app.active_project_id || app.chat_git.tree!=app.active_worktree_id ||
       active_session_id(app)!=app.chat_git.session || !app.apps_panel_open || app.apps_tab!=AppsTab.Changes) {
        chat_git_cancel(app);
    }
    let pressed=studio_target(app,host.state.capture);
    let rendered=host.render_view(tree,ui_els,fonts) { draft => build_root_ui(draft,app); };
    if !rendered { return false; }
    if pressed.act>0 && !studio_still_bound(app,pressed) { host.state.capture=0; }
    if app.active_editor_id==ED_STUDIO && !tree_field_visible(app,ED_STUDIO) { app.active_editor_id=ED_NONE; }
    if (app.active_editor_id==ED_COMMIT || app.active_editor_id==ED_GIT_BRANCH) &&
       element_rect(tree,9200+app.active_editor_id).w<=0 {
        app.active_editor_id=ED_NONE;
    }
    // During a resize, the previous frame's anchors can be an entire pane
    // away. Only remount if this layout actually moved an open popover.
    if sync_composer_anchors(app,tree) {
        let anchored=host.render_view(tree,ui_els,fonts) { draft => build_root_ui(draft,app); };
        if !anchored { return false; }
    }
    if retain_chat_tail(app,tree,tail) { host.refresh_focus(tree); }
    if app.file_reveal==app.composer_session && app.file_reveal>=0 {
        let _=kgpui::scroll_handle(ATTACHMENT_GRID+app.focused_group).scroll_to_bottom(tree);
        app.file_reveal= -1;
    }
    if app.file_view.open && app.file_view.scroll {
        let _=kgpui::scroll_handle(FILE_SCROLL).scroll_to_top(tree);
        app.file_view.scroll=false;
    }
    if talk.call {
        let panel=tree.ids.get(VOICE_PANEL);
        if panel { talk.panel_h=tree.nodes[panel].bounds.h; }
        if talk.reveal && talk.transcript {
            let _=kgpui::scroll_handle(VOICE_TRANSCRIPT_LIST).scroll_to_bottom(tree);
            talk.reveal=false;
        }
    }
    market_after_layout(app,tree);
    workspace_reveal(tree);
    project_reveal(app,tree);
    context_reveal(app,tree);
    reveal_settings_row(app,tree);
    reveal_flow_item(app,tree);
    reveal_review(app,tree);
    let _=web_drain(app,images);
    layout_web(app,tree);
    app.terminal_relayout = layout_terminals(app,tree);
    app.preview_relayout=false;
    for g in 0..PANE_LIMIT {
        if previews[g].serial>=0 && element_rect(tree,70000700+g).w<=0 { release_preview(previews[g]); }
    }
    app.chat_off_bottom_mask=chat_scroll_mask(app,tree);
    app.hover_active = update_button_feedback(app,tree,ui_els,host.state);
    if !paint_kgame_scene(app,book,tree,ui_els,host.state,scene,host.pixel_scale) { return false; }
    if app.top_view==TopView.Customize { upload_market_logos(scene,images); }
    host.finish_frame(scene, images, seconds, fonts)
}

fn hit_element_bounds(tree: kgpui::Tree&, id: i64, x: f32, y: f32, pad_x: f32 = 0.0, pad_y: f32 = 0.0) -> bool {
    let found = tree.ids.get(id);
    guard found else { return false; }
    let idx: i64 = found;
    if idx < 0 || idx >= tree.nodes.len { return false; }
    let b = tree.nodes[idx].bounds;
    x >= b.x - pad_x && x <= b.x + b.w + pad_x && y >= b.y - pad_y && y <= b.y + b.h + pad_y
}

// A mouse release or an accessibility press can arrive just after a menu
// closed. A stale permission item must never change another chat's access.
fn ui_action(app:AppState&,act:i64,now:i64) -> bool {
    if jump_active(app) { return jump_action(app,act,now); }
    if jump_action_id(act) { return false; }
    if act==ACT_EDIT_IN_IDE && grok_pop.kind!=GROK_POP_HEADER { return false; }
    if act>=ACT_SET_PERM_BASE && act<ACT_SET_PERM_BASE+3 && !app.permission_menu_open { return false; }
    handle_action(app,act,now)
}
fn open_popover_panel(app: AppState&) -> i64 {
    if app.palette_open || app.create_modal_open ||
       app.remove_target >= 0 || app.file_view.open { return 0; }
    if installed_active(app) && market.panel.menu { return INSTALLED_MENU; }
    if web_more_open(app) { return WEB_MORE_PANEL; }
    if grok_pop_open() { return GROK_POP_NODE; }
    if composer_menu.open { return COMPOSER_MENU; }
    if slash_menu.open { return SLASH_MENU; }
    if mention_menu.open { return MENTION_MENU; }
    if app.model_menu_open { return MODEL_POPOVER; }
    if app.permission_menu_open { return PERMISSION_POPOVER; }
    if app.review.options >= 0 { return REVIEW_OPTIONS_PANEL; }
    if talk.settings { return VOICE_OPTIONS; }
    if term_menu.key != 0 { return TERM_MENU_NODE; }
    0
}

fn open_popover_trigger(app: AppState&) -> i64 {
    if installed_active(app) && market.panel.menu { return INSTALLED_SCOPE; }
    if web_more_open(app) { return WEB_MORE_BTN; }
    if grok_pop_open() {
        let k = grok_pop.kind;
        if k == GROK_POP_ACCOUNT { return SIDEBAR_TOOLS + 3; }
        if k == GROK_POP_SIDEBAR { return SIDEBAR_TOOLS + 4; }
        if k == GROK_POP_PROJECT { return COMPOSER_PROJECT_BTN + grok_pop.group; }
        if k == GROK_POP_BRANCH { return COMPOSER_BRANCH_BTN + grok_pop.group; }
        if k == GROK_POP_ENV { return COMPOSER_ENV_BTN + grok_pop.group; }
        if k == GROK_POP_HEADER { return HEADER_MENU_NODE + grok_pop.group; }
        if k == GROK_POP_REACTION { return reaction_menu.trigger; }
        if k == GROK_POP_MARKDOWN { return MD_MORE_NODE; }
        if k == GROK_POP_PROMPT { return 0; }
        return CHAT_OPTIONS_NODE + grok_pop.owner;
    }
    if composer_menu.open { return COMPOSER_PLUS + app.focused_group; }
    if app.model_menu_open { return MODEL_BUTTON + app.focused_group; }
    if app.permission_menu_open { return COMPOSER_PLUS + app.focused_group; }
    if app.review.options >= 0 { return REVIEW_MENU_NODE + app.review.options; }
    if talk.settings { return VOICE_SETTINGS_BUTTON; }
    0
}

fn is_popover_backdrop_action(act: i64) -> bool {
    act == ACT_CLOSE_POPOVERS || act == ACT_GROK_DISMISS || act == ACT_COMPOSER_DISMISS ||
        act == VOICE_SETTINGS_CLOSE || act == FLOW_DISMISS || act==INSTALLED_DISMISS
}

// 1-click seamless popover handoff (Grok Glass behavior):
// Clicking outside an open popover directly onto another underlying interactive
// button, tab, sidebar row, or editor closes the popover and routes the click
// in one single frame, while clicking empty canvas or the popover's own trigger
// simply dismisses/toggles the popover closed.
fn route_popover_handoff(app: AppState&, host: desktop::Host&, tree: kgpui::Tree&,
                         ui_els: kgpui::Elements&, book: FontBook&, font_scale: i64,
                         events: const gfx::Event[:], now_ms: i64) -> bool {
    let panel = open_popover_panel(app);
    if panel <= 0 { return false; }
    for e in events {
        if e.kind!=gfx::EVENT_MOUSE_BUTTON || !e.down { continue; }
        let chat_context_press=panel==GROK_POP_NODE && (grok_pop.kind==GROK_POP_REACTION || grok_pop.kind==GROK_POP_PROMPT) &&
            (e.button==gfx::MOUSE_RIGHT || (e.button==gfx::MOUSE_LEFT && (e.mods&gfx::MOD_CTRL)!=0));
        if e.button!=gfx::MOUSE_LEFT && !chat_context_press { continue; }
        if hit_element_bounds(tree, panel, e.x, e.y) { return false; }
        if panel==MODEL_POPOVER && hit_element_bounds(tree,MODEL_CHOICES,e.x,e.y) { return false; }
        if panel==GROK_POP_NODE && grok_pop.kind==GROK_POP_SIDEBAR &&
           hit_element_bounds(tree,SIDEBAR_FLYOUT_NODE,e.x,e.y) { return false; }
        let trig = open_popover_trigger(app);
        if trig > 0 && hit_element_bounds(tree, trig, e.x, e.y) { return false; }
        var underlying_interactive = false;
        var i = tree.targets.len;
        while i > 0 {
            i--;
            let t = tree.targets[i];
            if !t.enabled || !kgpui::inside(t.bounds, e.x, e.y) { continue; }
            if tree.contains_target(panel, t.id) { continue; }
            let act = ui_els.element_action(tree, t.id);
            if is_popover_backdrop_action(act) { continue; }
            if act > 0 || (t.id >= 9201 && t.id <= 9200 + ED_CUSTOMIZE_RULES) {
                underlying_interactive = true;
            }
            break;
        }
        if !underlying_interactive && !chat_context_press { return false; }
        app.motion.now_ms = now_ms;
        if talk.settings { let _ = talk_menu_action(app, VOICE_SETTINGS_CLOSE, now_ms); }
        else { close_popovers(app); }
        let fonts = ui_fonts(book, font_scale);
        let _ = host.render_view(tree, ui_els, fonts) { draft => build_root_ui(draft, app); };
        return true;
    }
    false
}

fn active_choice_menu(app:AppState&) -> i64 {
    if app.github_login_open { return GITHUB_MODAL_NODE; }
    if jump_active(app) { return JUMP_PANEL; }
    if term_menu.key!=0 { return TERM_MENU_NODE; }
    if installed_active(app) && market.panel.menu { return INSTALLED_MENU; }
    if web_more_open(app) { return WEB_MORE_PANEL; }
    if grok_pop_open() { return GROK_POP_NODE; }
    if app.file_view.open { return FILE_OVERLAY; }
    if mention_menu.open { return MENTION_MENU; }
    if slash_menu.open { return SLASH_MENU; }
    if talk.settings { return VOICE_OPTIONS; }
    if composer_menu.open { return COMPOSER_MENU; }
    if app.permission_menu_open { return PERMISSION_POPOVER; }
    if app.model_menu_open { return MODEL_POPOVER; }
    app.flow.menu
}

// Drop zones and hover tracking capture background presses too. Inspect the
// topmost target, including disabled buttons, before starting a native drag.
fn desktop_surface_open(app:AppState&) -> bool {
    active_choice_menu(app)==0 && !app.create_modal_open && app.remove_target<0 && !app.palette_open &&
        app.review.options<0 && !app.floating_terminal_open &&
        app.drag_target==DragTarget.None && app.tab_drag.phase==kgpui::DragPhase.Idle
}
fn desktop_background(tree:kgpui::Tree&,x:f32,y:f32,divider:i64) -> bool {
    var i=tree.targets.len;
    while i>0 {
        i--;
        let t=tree.targets[i];
        if !kgpui::inside(t.bounds,x,y) { continue; }
        return t.enabled && (t.id==divider || t.id==SIDEBAR_ROOT || t.id==APPS_PANEL_NODE || (t.id>=PANE_NODE && t.id<PANE_NODE+PANE_LIMIT));
    }
    true
}
fn divider_hit(app:AppState&,tree:kgpui::Tree&,id:i64,x:f32,y:f32) -> bool {
    hit_element_bounds(tree,id,x,y,5.0,0.0) && desktop_surface_open(app) &&
        !(app.native_titlebar_active && y<HEADER_H && x<80) && desktop_background(tree,x,y,id)
}
fn desktop_title_hit(app:AppState&,tree:kgpui::Tree&,x:f32,y:f32) -> bool {
    if !app.native_titlebar_active || x<80 || x>=app.viewport_w || y<0 || y>=HEADER_H ||
        !desktop_surface_open(app) || !desktop_background(tree,x,y,0) { return false; }
    if hit_element_bounds(tree,ID_DIV_LEFT,x,y,5.0) || hit_element_bounds(tree,ID_DIV_RIGHT,x,y,5.0) { return false; }
    y<HEADER_H || hit_element_bounds(tree,ID_TITLE_DRAG,x,y) ||
        (app.top_view==TopView.Workspace && is_home_empty(app,active_session_id(app)))
}
struct AxBinding { id:i64, action:i64 }
// AppKit destroys all native element references when the root is replaced.
// A repaint or a new describe_elements generation alone is not a UI change.
root struct AxPublication {
    generation:i64, focus:i64, viewport:kgpui::Rect, scale:f32, session:i64,
    nodes:kgpui::SemanticNode[>..<], bytes:u8[>..<], actions:AxBinding[>..<],
}
fn same_ax_publication(last:AxPublication&, sem:kgpui::Semantics&, actions:const AxBinding[:],
                       viewport:kgpui::Rect, scale:f32, session:i64) -> bool {
    if last.generation<=0 || last.focus!=sem.focus || last.viewport!=viewport ||
       last.scale!=scale || last.session!=session || last.nodes.len!=sem.nodes.len ||
       last.actions.len!=actions.len || last.bytes[..]!=sem.bytes[..] { return false; }
    for i in actions.len { if last.actions[i]!=actions[i] { return false; } }
    for i in sem.nodes.len { if last.nodes[i]!=sem.nodes[i] { return false; } }
    true
}
fn remember_ax_publication(last:AxPublication&, sem:kgpui::Semantics&, actions:const AxBinding[:],
                           viewport:kgpui::Rect, scale:f32, session:i64) {
    last.generation=sem.generation;
    last.focus=sem.focus;
    last.viewport=viewport;
    last.scale=scale;
    last.session=session;
    last.nodes.clear(); last.nodes.append(sem.nodes);
    last.bytes.clear(); last.bytes.append(sem.bytes);
    last.actions.clear(); last.actions.append(actions);
}
fn published_press(actions:const AxBinding[:],id:i64,action:i64) -> bool {
    for a in actions { if a.id==id { return a.action==action; } }
    false
}

// Use the same absolute pointer coordinates for motion and release. AppKit
// may send only the final mouse-up location during a fast drag.
fn apply_drag_position(app:AppState&,tree:kgpui::Tree&,x:f32,y:f32) {
    let dx=x-app.drag_start_x;
    let dy=y-app.drag_start_y;
    if app.drag_target==DragTarget.LeftSidebar {
        let width=app.drag_start_val+dx;
        app.sidebar_open=width>=SIDEBAR_MIN_W*0.5;
        app.sidebar_width=if dx==0 { app.sidebar_restore_width }
            else if app.sidebar_open { clamp(width,SIDEBAR_MIN_W,sidebar_max_width(app)) }
            else { app.sidebar_restore_width };
    } else if app.drag_target==DragTarget.RightSidebar {
        if dx==0 {
            app.apps_panel_width=app.sidebar_restore_width;
            app.web_split_ratio=app.apps_restore_ratio;
            app.web_split_width=if app.apps_restore_ratio>0 { app.apps_panel_width } else { 0.0 };
            return;
        }
        let left=element_rect(tree,SIDEBAR_ROOT).w;
        let max_r=apps_max_width(app.viewport_w,left);
        app.apps_panel_width=clamp(app.drag_start_val-dx,APPS_MIN_W,max(APPS_MIN_W,max_r));
        // A coalesced release may land exactly on a cached width. Preserve
        // the split under the pointer even when no layout ran in between.
        app.web_split_width=app.apps_panel_width;
        app.web_split_ratio=app.apps_panel_width/max(1.0,app.viewport_w-left);
    } else if app.drag_target==DragTarget.CanvasList {
        let w=element_rect(tree,APPS_PANEL_NODE).w;
        app.canvas.width=canvas_rail_width(w,app.drag_start_val+app.drag_start_x-x);
    } else if app.drag_target==DragTarget.WebConsole {
        let i=current_web(app);
        let width=element_rect(tree,APPS_PANEL_NODE).w;
        if i>=0 && width>0 && element_rect(tree,WEB_CONSOLE_PANEL+app.web_tabs[i].tab).w>0 {
            app.web_tabs[i].console_width=web_console_width(width,app.drag_start_val-dx);
        }
    } else if app.drag_target==DragTarget.Picture {
        scrub_picture(app,x);
    } else if app.drag_target==DragTarget.ReviewTree {
        app.review.tree_width=clamp(app.drag_start_val+dx,150.0,400.0);
    } else if app.drag_target==DragTarget.PaneCut {
        resize_cut(app,dx,dy);
    } else if app.drag_target==DragTarget.TerminalCut {
        resize_shell(app,dx,dy);
    }
}

fn handle_shortcuts_and_events(app: AppState&, host: desktop::Host&, tree: kgpui::Tree&,
                               events: const gfx::Event[:], had_action_click: bool, now_ms: i64) -> bool {
    if app.github_login_open { return github_login_events(app, tree, events, now_ms); }
    if app.remove_target>=0 {
        for e in events {
            if e.kind==gfx::EVENT_KEY && e.down && e.scancode==gfx::scancode("Escape") { return handle_action(app,TREE_CANCEL_REMOVE,now_ms); }
        }
        return false;
    }
    if project_dialog_open(app) { return project_events(app,tree,events,now_ms); }
    if app.create_modal_open { return tree_dialog_events(app,tree,events,now_ms); }
    if jump_active(app) { return jump_events(app,tree,events,now_ms); }
    if installed_active(app) && market.panel.menu { return installed_events(app,tree,events,now_ms); }
    if web_more_open(app) { return web_more_events(app,tree,events,now_ms); }
    if grok_pop_open() { return workspace_menu_events(app,tree,events,now_ms); }
    if app.file_view.open { return attachment_events(app,tree,events,now_ms); }
    if mention_menu.open { return mention_events(app,tree,events,now_ms); }
    if slash_menu.open {
        // Tab/Return and the following text can arrive in the same AppKit
        // batch. Forward only the suffix once the selector releases focus.
        let used=slash_consume(app,tree,events,now_ms);
        if used>=events.len || slash_menu.open { return events.len>0; }
        let _=handle_workspace_events(app,host,tree,events[used..],had_action_click,now_ms);
        return true;
    }
    handle_workspace_events(app,host,tree,events,had_action_click,now_ms)
}

fn handle_workspace_events(app:AppState&,host:desktop::Host&,tree:kgpui::Tree&,
                           events:const gfx::Event[:],had_action_click:bool,now_ms:i64) -> bool {
    if composer_menu.open { return composer_menu_events(app,tree,events,now_ms); }
    if app.model_menu_open || app.permission_menu_open { return menu_events(app,tree,events,now_ms); }
    for e in events { if talk_key(app,e,now_ms) { return true; } }
    if talk.settings || talk_input_locked() { return false; }
    var dirty = false;
    if app.top_view==TopView.Automations && !app.palette_open {
        if app.flow.editing || app.flow.menu!=0 { return flow_events(app,tree,events,now_ms,host.state.focus); }
        for event in events {
            if event.kind==gfx::EVENT_MOUSE_BUTTON && event.button==gfx::MOUSE_LEFT && event.down {
                if hit_element_bounds(tree,9200+ED_FLOW_FILTER,event.x,event.y) {
                    app.active_editor_id=ED_FLOW_FILTER;
                    app.pty_focused=false;
                } else if app.active_editor_id==ED_FLOW_FILTER {
                    app.active_editor_id=ED_NONE;
                    app.text_drag.id=ED_NONE;
                }
                break;
            }
        }
        if app.active_editor_id==ED_FLOW_FILTER || app.text_drag.id==ED_FLOW_FILTER {
            return flow_filter_events(app,tree,events);
        }
    }
    var text_events: gfx::Event[>..<] = [];
    for e in events {
        if terminal_tool_event(app,tree,e,text_events,now_ms) { dirty=true; continue; }
        if web_design_event(app,tree,e,now_ms) { dirty=true; continue; }
        if inline_event(app,e,text_events.len==0,now_ms) { dirty=true; continue; }
        let send_to_pty=terminal_keyboard_focus(app);
        if e.kind==gfx::EVENT_MOUSE_BUTTON && e.button==gfx::MOUSE_RIGHT && e.down {
            if chat_context(app,tree,e.x,e.y,now_ms) || attachment_context(app,tree,e.x,e.y,now_ms) { dirty=true; }
            continue;
        }
        if app.review.options>=0 {
            if e.kind==gfx::EVENT_FOCUS_LOST || (e.kind==gfx::EVENT_KEY && e.down) {
                close_popovers(app);
                dirty=true;
            }
            continue;
        }
        if e.kind==gfx::EVENT_TEXT && (e.codepoint==99 || e.codepoint==67) && app.active_editor_id==ED_NONE &&
           !app.create_modal_open && !app.palette_open && !app.floating_terminal_open && app.top_view==TopView.Workspace &&
           app.diff_annotating_line<0 && app.review.cursor>=0 && app.review.cursor<app.diff_lines.len &&
           app.apps_panel_open && app.apps_tab==AppsTab.Changes {
            if start_review_note(app,app.diff_lines[app.review.cursor]) { dirty=true; }
            continue;
        }
        if e.kind==gfx::EVENT_FOCUS_LOST && app.drag_target!=DragTarget.None {
            app.drag_target=DragTarget.None;
            dirty=true;
        }
        if e.kind == gfx::EVENT_FOCUS_LOST || (e.kind == gfx::EVENT_KEY && e.down && e.scancode == gfx::scancode("Escape")) {
            if app.tab_drag.phase != kgpui::DragPhase.Idle {
                cancel_tab_drag(app);
                host.state.capture = 0;
                dirty = true;
                if e.kind == gfx::EVENT_KEY { continue; }
            }
        }
        if app.text_drag.id!=ED_NONE {
            if e.kind==gfx::EVENT_MOUSE_MOTION {
                if !drag_text(app,tree,e.x,e.y) { app.text_drag.id=ED_NONE; }
                dirty=true;
                continue;
            }
            if e.kind==gfx::EVENT_FOCUS_LOST || e.kind==gfx::EVENT_MOUSE_BUTTON || e.kind==gfx::EVENT_KEY || e.kind==gfx::EVENT_TEXT {
                app.text_drag.id=ED_NONE;
            }
        }
        if app.drag_target == DragTarget.None && (e.kind == gfx::EVENT_MOUSE_MOTION ||
            (e.kind == gfx::EVENT_MOUSE_BUTTON && e.button == gfx::MOUSE_LEFT)) {
            if tab_pointer(app,tree,e,now_ms) {
                if app.tab_drag.phase == kgpui::DragPhase.Active { host.state.capture = 0; }
                dirty = true;
                continue;
            }
        }
        if app.palette_open && e.kind == gfx::EVENT_MOUSE_WHEEL {
            if picker_pan(app,e.y) { dirty=true; }
            continue;
        }
        if app.palette_open && e.kind==gfx::EVENT_MOUSE_MOTION && hit_element_bounds(tree,9329,e.x,e.y) {
            let start=picker_start(app);
            for i in start..min(app.pick_rows.len,start+picker_capacity(app)+1) {
                if hit_element_bounds(tree,9330+i-start,e.x,e.y) && app.palette_selected!=i {
                    app.palette_selected=i;
                    app.pick_moved=true;
                    dirty=true;
                    break;
                }
            }
            continue;
        }
        if app.palette_open && e.kind == gfx::EVENT_MOUSE_BUTTON {
            if e.button==gfx::MOUSE_LEFT && e.down && app.active_editor_id==ED_SEARCH &&
               text_pointer(app,tree,ED_SEARCH,ed_search,tl_search,e.x,e.y,max(1,e.clicks),(e.mods & gfx::MOD_SHIFT)!=0) {
                dirty=true;
            }
            continue;
        }
        if e.kind==gfx::EVENT_MOUSE_WHEEL && !app.create_modal_open && !app.floating_terminal_open &&
           hit_element_bounds(tree,9200+ED_COMPOSER,host.pointer.x,host.pointer.y) {
            if scroll_composer(-e.y*32.0,now_ms) { dirty=true; }
            continue;
        }
        if e.kind == gfx::EVENT_MOUSE_WHEEL && !app.create_modal_open {
            for i in app.terminals.len {
                let h = kgpui::scroll_handle(terminal_scroll_id(app.terminals[i].key));
                if h.scroll_node(tree) >= 0 && hit_element_bounds(tree,h.id,host.pointer.x,host.pointer.y,0,0) {
                    app.terminals[i].follow = h.is_scrolled_to_end(tree,1.0);
                    dirty = true;
                }
            }
        }
        // Mouse drag on dividers OR empty unified native macOS titlebar!
        if e.kind == gfx::EVENT_MOUSE_BUTTON && e.button == gfx::MOUSE_LEFT {
            if e.down {
                if (e.mods & gfx::MOD_CTRL)!=0 && (chat_context(app,tree,e.x,e.y,now_ms) ||
                    attachment_context(app,tree,e.x,e.y,now_ms)) { return true; }
                if e.mods==0 && !app.palette_open && inline_pointer(app,tree,e.x,e.y,now_ms) { return true; }
                app.review.tree_focus=false;
                if start_picture_drag(app,tree,e.x,e.y,e.clicks) || start_review_resize(app,tree,e.x,e.y,e.clicks) {
                    dirty=true;
                } else if app.apps_panel_open && app.apps_tab==AppsTab.Canvas && app.canvas.library &&
                          divider_hit(app,tree,CANVAS_DIVIDER,e.x,e.y) {
                    app.drag_target=DragTarget.CanvasList;
                    app.drag_start_x=e.x;
                    app.drag_start_val=element_rect(tree,CANVAS_RAIL).w;
                    dirty=true;
                } else if divider_hit(app,tree,ID_DIV_WEB_CONSOLE,e.x,e.y) && current_web(app)>=0 {
                    let page=app.web_tabs[current_web(app)];
                    app.drag_target=DragTarget.WebConsole;
                    app.drag_start_x=e.x;
                    app.drag_start_val=element_rect(tree,WEB_CONSOLE_PANEL+page.tab).w;
                    dirty=true;
                } else if divider_hit(app,tree,ID_DIV_LEFT,e.x,e.y) {
                    app.drag_target = DragTarget.LeftSidebar;
                    app.drag_start_x = e.x;
                    app.drag_start_val = element_rect(tree,SIDEBAR_ROOT).w;
                    app.sidebar_restore_width=clamp(app.sidebar_width,SIDEBAR_MIN_W,SIDEBAR_MAX_W);
                    dirty = true;
                } else if divider_hit(app,tree,ID_DIV_RIGHT,e.x,e.y) {
                    app.drag_target = DragTarget.RightSidebar;
                    app.drag_start_x = e.x;
                    app.drag_start_val = element_rect(tree,APPS_PANEL_NODE).w;
                    app.sidebar_restore_width=app.apps_panel_width;
                    app.apps_restore_ratio=app.web_split_ratio;
                    dirty = true;
                } else if start_cut_resize(app,tree,e.x,e.y,e.clicks) || start_shell_resize(app,tree,e.x,e.y,e.clicks) {
                    dirty=true;
                } else if point_in_editor(app,tree,e.x,e.y,max(1,e.clicks),(e.mods & gfx::MOD_SHIFT)!=0) {
                    dirty=true;
                } else if !had_action_click && desktop_title_hit(app,tree,e.x,e.y) {
                    // Only drag/zoom empty titlebar regions (never intercept clicks on tabs or buttons!)
                    if e.clicks >= 2 {
                        macos_toggle_zoom();
                    } else {
                        macos_begin_window_drag();
                    }
                }
            } else if app.drag_target != DragTarget.None {
                apply_drag_position(app,tree,e.x,e.y);
                if app.drag_target==DragTarget.LeftSidebar {
                    let w=if app.sidebar_open { app.sidebar_width } else { 0.0 };
                    let _=app.motion.sidebar_w.follow(w,0,now_ms,true);
                    app.motion.cur_sidebar_w=w;
                } else if app.drag_target==DragTarget.RightSidebar {
                    let _=app.motion.right_w.follow(app.apps_panel_width,0,now_ms,true);
                    app.motion.cur_right_w=app.apps_panel_width;
                }
                if app.drag_target!=DragTarget.Picture { let _ = save_default_state(app); }
                app.drag_target = DragTarget.None;
                dirty = true;
            }
        } else if e.kind == gfx::EVENT_MOUSE_MOTION && app.drag_target != DragTarget.None {
            apply_drag_position(app,tree,e.x,e.y);
            dirty=true;
        } else if e.kind == gfx::EVENT_KEY && e.down {
            let cmd = (e.mods & gfx::MOD_GUI) != 0;
            let ctrl = (e.mods & gfx::MOD_CTRL) != 0;
            let alt = (e.mods & gfx::MOD_ALT) != 0;
            let sc = e.scancode;

            if app.top_view==TopView.Crew && app.studio_edit.slot>=0 && tree_field_visible(app,ED_STUDIO) {
                let escape=sc==gfx::scancode("Escape");
                let enter=sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter");
                if escape || (enter && app.active_editor_id==ED_STUDIO) {
                    // Commit this batch to the task editor before changing focus or submitting.
                    let composing=ed_studio.composing;
                    if app.active_editor_id==ED_STUDIO && text_events.len>0 {
                        if editor_edit_events(ED_STUDIO,text_events) { dirty=true; }
                        text_events.clear();
                    }
                    if composing || ed_studio.composing {
                        if escape { ed_studio.cancel_composition(); dirty=true; }
                    } else if escape || cmd {
                        if !e.repeat && handle_action(app,if escape { STUDIO_DISMISS } else { STUDIO_SUBMIT },now_ms) { dirty=true; }
                    } else if !ctrl && ed_studio.insert_text("\n") { dirty=true; }
                    continue;
                }
            }

            if send_to_pty && !cmd && term_preedit_key!=0 && term_preedit_key==active_terminal_key(app) {
                if sc==gfx::scancode("Escape") { terminal_mark(0,""); dirty=true; }
                continue;
            }
            if send_to_pty && !cmd && sc==gfx::scancode("Escape") && !app.floating_terminal_open {
                if terminal_key(app,e) { dirty=true; }
                continue;
            }
            if app.active_editor_id==ED_TERMINAL && !cmd && sc==gfx::scancode("Escape") {
                if ed_terminal.composing { ed_terminal.cancel_composition(); }
                else { let _=handle_action(app,ACT_FOCUS_PTY,now_ms); }
                dirty=true;
                continue;
            }

            if app.top_view==TopView.Settings && !app.palette_open && settings_location.models.popup!=0 &&
                !cmd && !ctrl && !alt {
                if sc==gfx::scancode("Up") || sc==gfx::scancode("Down") {
                    settings_model_move(app,if sc==gfx::scancode("Up") { -1 } else { 1 });
                    dirty=true;
                    continue;
                }
                if sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter") {
                    if !e.repeat && settings_model_action(app,MODEL_SETTINGS_PICK+1+settings_location.models.cursor,now_ms) { dirty=true; }
                    continue;
                }
            }

            if !app.palette_open && !app.create_modal_open && !app.github_login_open && !app.floating_terminal_open && app.top_view==TopView.Workspace && !cmd && !ctrl && !alt {
                let ti=find_tab_idx(app,active_tab_id_for_group(app,app.focused_group));
                if ti>=0 && app.tabs[ti].kind==PaneKind.Chat && app.active_editor_id==ED_COMPOSER &&
                   !ed_composer.composing && !e.repeat && ed_composer.text.len>0 && text_events.len==0 &&
                   sc==gfx::scancode("Backspace") && ed_composer.selection.anchor==0 && ed_composer.selection.cursor==0 {
                    let si=find_session_idx(app,app.composer_session);
                    if si>=0 && app.sessions[si].draft_mode==DraftMode.Goal {
                        if handle_action(app,ACT_GOAL_MODE,now_ms) { dirty=true; }
                        continue;
                    }
                }
                if ti>=0 && app.tabs[ti].kind==PaneKind.Chat && app.active_editor_id==ED_COMPOSER &&
                   !ed_composer.composing && !e.repeat && ed_composer.text.len==0 && text_events.len==0 &&
                   sc==gfx::scancode("Backspace") {
                    let si=find_session_idx(app,app.composer_session);
                    if si>=0 && app.sessions[si].canvas_pending {
                        if handle_action(app,CANVAS_REMOVE,now_ms) { dirty=true; }
                        continue;
                    }
                    if si>=0 && app.sessions[si].multitask {
                        if handle_action(app,ACT_TASK_EXIT,now_ms) { dirty=true; }
                        continue;
                    }
                    if si>=0 && app.sessions[si].draft_mode!=DraftMode.Normal {
                        let act=if app.sessions[si].draft_mode==DraftMode.Ask { ACT_ASK_MODE }
                            else if app.sessions[si].draft_mode==DraftMode.Goal { ACT_GOAL_MODE } else { ACT_DEBUG_MODE };
                        if handle_action(app,act,now_ms) { dirty=true; }
                        continue;
                    }
                    if si>=0 && active_plan(app.sessions[si]) {
                        if handle_action(app,ACT_PLAN_MODE,now_ms) { dirty=true; }
                        continue;
                    }
                }
                if ti>=0 && app.tabs[ti].kind==PaneKind.Chat && app.active_editor_id==ED_COMPOSER &&
                   !ed_composer.composing && sc==gfx::scancode("Tab") && (e.mods & gfx::MOD_SHIFT)!=0 {
                    if !e.repeat && handle_action(app,ACT_PLAN_MODE,now_ms) { dirty=true; }
                    continue;
                }
                if app.apps_panel_open && app.apps_tab==AppsTab.Changes {
                    let shift=(e.mods & gfx::MOD_SHIFT)!=0;
                    if sc==gfx::scancode("F7") && app.diff_annotating_line<0 {
                        if jump_change(app,if shift { -1 } else { 1 }) { dirty=true; }
                        continue;
                    }
                    if app.review.tree_focus && app.review.all && app.review.tree && app.active_editor_id==ED_NONE &&
                       (sc==gfx::scancode("Left") || sc==gfx::scancode("Right")) {
                        let step=if shift { 40.0 } else { 8.0 };
                        app.review.tree_width=clamp(app.review.tree_width+(if sc==gfx::scancode("Left") { -step } else { step }),150.0,400.0);
                        let _=save_default_state(app);
                        dirty=true;
                        continue;
                    }
                }
            }
            if app.review_doc>=0 && app.active_editor_id==ED_CODE && !cmd && !ctrl && sc!=gfx::scancode("Escape") { continue; }
            if !cmd && (sc == gfx::scancode("Up") || sc == gfx::scancode("Down")) && !app.palette_open && !send_to_pty {
                let dir: i64 = if sc == gfx::scancode("Up") { -1 } else { 1 };
                let extend = (e.mods & gfx::MOD_SHIFT) != 0;
                if app.active_editor_id == ED_CODE && move_visual_line(ed_code, tl_code, dir, extend) {
                    app.editor_reveal = true; dirty = true; continue;
                }
                if app.active_editor_id == ED_COMPOSER && move_visual_line(ed_composer, tl_composer, dir, extend) { dirty = true; continue; }
                if app.active_editor_id==ED_STUDIO && tree_field_visible(app,ED_STUDIO) && move_visual_line(ed_studio,tl_studio,dir,extend) { dirty=true; continue; }
                if app.active_editor_id == ED_CUSTOMIZE_RULES && move_visual_line(ed_customize_rules, tl_customize_rules, dir, extend) { dirty = true; continue; }
            }
            if ctrl && sc == gfx::scancode("Tab") && !app.palette_open {
                if cycle_tab(app,ACT_TAB_RECENT,now_ms) { dirty = true; }
                continue;
            }
            if cmd && (alt || (e.mods & gfx::MOD_SHIFT) != 0) && (sc == gfx::scancode("[") || sc == gfx::scancode("]")) {
                let a = if alt { ACT_TAB_KIND_NEXT } else { ACT_TAB_NEXT };
                if handle_action(app,if sc == gfx::scancode("[") { a+1 } else { a },now_ms) { dirty = true; }
                continue;
            }
            // Global macOS Command shortcuts
            if sc == gfx::scancode("Escape") {
                if (app.active_editor_id==ED_GIT_BRANCH || app.active_editor_id==ED_COMMIT) && chat_git_owner(app) {
                    if !ed_commit.composing && !ed_git_branch.composing {
                        chat_git_cancel(app);
                        dirty=true;
                    }
                    continue;
                }
                if app.active_editor_id==ED_CANVAS && app.top_view==TopView.Workspace && !app.palette_open && !app.create_modal_open {
                    if !ed_canvas.composing {
                        if ed_canvas.text.len>0 { editor_set(ED_CANVAS,""); }
                        else { app.active_editor_id=ED_NONE; }
                        dirty=true;
                    }
                    continue;
                }
                if app.top_view==TopView.Settings {
                    if handle_action(app,ACT_CLOSE_MODALS,now_ms) { dirty=true; }
                    continue;
                }
                if !app.palette_open && app.context_panel.preview>=0 && !ed_composer.composing && !app.file_view.open &&
                   app.active_editor_id==ED_COMPOSER && handle_action(app,CONTEXT_MINIMIZE,now_ms) { dirty=true; continue; }
                if !app.palette_open && task_owner(app)>=0 && task_review_open(app,app.composer_session) {
                    if multitask_action(app,ACT_TASK_EDIT,now_ms) { dirty=true; }
                    continue;
                }
                let wi=current_web(app);
                if wi>=0 && !app.palette_open && !app.create_modal_open {
                    if web_responsive_field(app.active_editor_id) || app.web_tabs[wi].responsive.menu!=0 {
                        dirty=web_responsive_action(app,WEB_RP_CANCEL,now_ms) || dirty;
                        continue;
                    }
                    if web_cancel_clipboard_shot() { dirty=true; continue; }
                }
                if app.web_find>0 && current_web(app)>=0 && !app.palette_open && !app.create_modal_open {
                    let _=handle_action(app,ACT_FIND_CLOSE,now_ms); dirty=true; continue;
                }
                if app.active_editor_id==ED_ADDRESS && !app.palette_open && !app.create_modal_open {
                    web_cancel_edit(app); dirty=true; continue;
                }
                if find_is_active(app) && !app.palette_open && !app.create_modal_open { close_find(app); dirty=true; continue; }
                if app.review_doc >= 0 && !app.palette_open && !app.create_modal_open { close_disk_review(app); dirty=true; continue; }
                if handle_action(app, ACT_CLOSE_MODALS, now_ms) { dirty = true; }
                continue;
            }
            if cmd && !ctrl && !alt && !app.palette_open && !app.create_modal_open &&
               (sc==gfx::scancode("=") || sc==gfx::scancode("-") || sc==gfx::scancode("0")) {
                let wi=current_web(app);
                if wi>=0 && !app.web_tabs[wi].design.active && !app.web_tabs[wi].responsive.active &&
                   (app.active_editor_id==ED_NONE || app.active_editor_id==ED_ADDRESS || app.web_edit_target) {
                    let act=if sc==gfx::scancode("=") { WEB_ZOOM_IN } else if sc==gfx::scancode("-") { WEB_ZOOM_OUT } else { WEB_RESET };
                    dirty=web_action(app,web_button(app.focused_group,act),now_ms) || dirty;
                    continue;
                }
            }
            if cmd && !ctrl && sc==gfx::scancode("T") {
                let next=if alt { ACT_NEW_KAR_SESSION } else if (e.mods & gfx::MOD_SHIFT)!=0 { ACT_WEB_REOPEN } else { ACT_WEB_NEW_TAB };
                if handle_action(app,next,now_ms) { dirty=true; }
                continue;
            }
            if cmd && !alt && !ctrl && sc==gfx::scancode("W") {
                if handle_action(app,ACT_CLOSE_CURRENT_TAB,now_ms) { dirty=true; }
                continue;
            }
            if cmd && !alt && !ctrl && sc==gfx::scancode("D") {
                if !e.repeat && handle_action(app,if (e.mods & gfx::MOD_SHIFT)!=0 { ACT_SPLIT_FOCUSED_DOWN } else { ACT_SPLIT_FOCUSED_RIGHT },now_ms) { dirty=true; }
                continue;
            }
            if cmd && sc==gfx::scancode("F") {
                if handle_action(app,if alt { ACT_FIND_REPLACE } else { ACT_FIND },now_ms) { dirty=true; }
                continue;
            }
            if cmd && sc==gfx::scancode("G") && (find_is_active(app) || app.web_find>0) {
                if handle_action(app,if (e.mods & gfx::MOD_SHIFT)!=0 { ACT_FIND_PREV } else { ACT_FIND_NEXT },now_ms) { dirty=true; }
                continue;
            }
            if cmd && sc == gfx::scancode("P") {
                if handle_action(app, ACT_QUICK_OPEN, now_ms) { dirty = true; }
                continue;
            }
            if cmd && sc == gfx::scancode("O") {
                if handle_action(app, ACT_OPEN_FOLDER, now_ms) { dirty = true; }
                continue;
            }
            if cmd && !alt && !ctrl && (e.mods & gfx::MOD_SHIFT)==0 && sc==gfx::scancode("/") && model_owner(app)>=0 {
                if !e.repeat && !ed_composer.composing && handle_action(app,ACT_TOGGLE_MODEL_MENU,now_ms) { dirty=true; }
                continue;
            }
            if cmd && sc == gfx::scancode("K") {
                if handle_action(app, ACT_OPEN_PALETTE, now_ms) { dirty = true; }
                continue;
            }
            if cmd && !ctrl && sc==gfx::scancode("N") {
                if e.repeat || (alt && (e.mods & gfx::MOD_SHIFT)!=0) { continue; }
                let next=if alt { ACT_OPEN_CREATE_MODAL } else if (e.mods & gfx::MOD_SHIFT)!=0 { ACT_EDIT_IN_IDE } else { ACT_NEW_KAR_SESSION };
                if handle_action(app, next, now_ms) { dirty = true; }
                continue;
            }
            if cmd && sc == gfx::scancode("S") && app.active_editor_id == ED_CODE {
                if handle_action(app, ACT_SAVE_CODE_FILE, now_ms) { dirty = true; }
                continue;
            }
            if cmd && sc == gfx::scancode("S") && app.active_editor_id == ED_CUSTOMIZE_RULES {
                if handle_action(app, ACT_CUSTOMIZE_SAVE_RULES, now_ms) { dirty = true; }
                continue;
            }
            if cmd && !alt && !ctrl && (sc==gfx::scancode("L") || sc==gfx::scancode("R") || sc==gfx::scancode("[") || sc==gfx::scancode("]")) {
                let a=if sc==gfx::scancode("L") { ACT_WEB_LOCATION } else if sc==gfx::scancode("[") { ACT_WEB_BACK }
                    else if sc==gfx::scancode("]") { ACT_WEB_FORWARD } else if (e.mods & gfx::MOD_SHIFT)!=0 { ACT_WEB_HARD } else { ACT_WEB_RELOAD };
                if handle_action(app,a,now_ms) { dirty=true; }
                continue;
            }
            if cmd && sc == gfx::scancode("B") {
                let act = if alt || (e.mods & gfx::MOD_SHIFT) != 0 { ACT_APPS_TOGGLE } else { ACT_TOGGLE_SIDEBAR };
                if handle_action(app, act, now_ms) { dirty = true; }
                continue;
            }
            if cmd && alt && sc==gfx::scancode("A") {
                if handle_action(app,ACT_TOGGLE_FLOATING_TERM,now_ms) { dirty=true; }
                continue;
            }
            if cmd && sc == gfx::scancode("J") {
                if handle_action(app, if alt { ACT_TOGGLE_FLOATING_TERM } else { ACT_JUMP }, now_ms) { dirty = true; }
                continue;
            }
            if cmd && sc == gfx::scancode("Comma") {
                if handle_action(app, ACT_NAV_SETTINGS, now_ms) { dirty = true; }
                continue;
            }
            if cmd && alt && sc==gfx::scancode("W") { if handle_action(app,ACT_CLOSE_EDITORS,now_ms) { dirty=true; } continue; }
            if cmd && sc == gfx::scancode("1") { if handle_action(app, ACT_SPLIT_SINGLE, now_ms) { dirty = true; } continue; }
            if cmd && sc == gfx::scancode("2") { if handle_action(app, ACT_SPLIT_H, now_ms) { dirty = true; } continue; }
            if cmd && sc == gfx::scancode("3") { if handle_action(app, ACT_SPLIT_V, now_ms) { dirty = true; } continue; }

            if !send_to_pty && cmd && !alt && (e.mods & gfx::MOD_SHIFT)==0 && sc==gfx::scancode("V") &&
               app.active_editor_id==ED_COMPOSER && (e.repeat || file_paste(app,now_ms)) {
                dirty=true;
                continue;
            }
            // Direct interactive PTY keystroke forwarding!
            if send_to_pty && cmd && sc == gfx::scancode("V") {
                var pasted: u8[>..] = [];
                if !e.repeat && desktop::exchange_clipboard(false,pasted) {
                    let _=paste_terminal(app,pasted,now_ms);
                    dirty = true;
                }
                continue;
            }
            if send_to_pty && !cmd {
                if terminal_key(app,e) { dirty=true; }
                continue;
            }

            // Command Palette Up/Down, Tab/Shift+Tab & Left/Right tab keyboard navigation
            if app.palette_open && app.picker == Picker.All && (sc == gfx::scancode("Tab") || (ed_search.text.len == 0 && (sc == gfx::scancode("Left") || sc == gfx::scancode("Right")))) {
                let back = sc == gfx::scancode("Left") || (sc == gfx::scancode("Tab") && (e.mods & gfx::MOD_SHIFT) != 0);
                let next_tab = (app.palette_tab + (if back { 2 } else { 1 })) % 3;
                let _ = handle_action(app, ACT_PALETTE_TAB_BASE + next_tab, now_ms);
                dirty = true;
                continue;
            }
            if app.palette_open && (sc == gfx::scancode("Up") || sc == gfx::scancode("Down")) {
                if ed_search.composing { continue; }
                if text_events.len>0 { let _=editor_edit_events(ED_SEARCH,text_events); text_events.clear(); }
                if app.pick_revision != ed_search.revision { picker_refresh(app); }
                picker_move(app, if sc == gfx::scancode("Up") { -1 } else { 1 });
                dirty = true;
                continue;
            }

            // Editor submit keys
            if sc == gfx::scancode("Return") || sc==gfx::scancode("KP Enter") {
                if app.palette_open {
                    if ed_search.composing { continue; }
                    if text_events.len > 0 {
                        let _ = editor_edit_events(ED_SEARCH, text_events);
                        text_events.clear();
                    }
                    if app.pick_revision != ed_search.revision { picker_refresh(app); }
                    if app.palette_selected >= 0 {
                        let _ = handle_action(app, ACT_PICK_ROW + app.palette_selected - picker_start(app), now_ms);
                    }
                    dirty = true;
                    continue;
                }
                if app.active_editor_id==ED_WEB_FIND {
                    if text_events.len>0 { let _=editor_edit_events(ED_WEB_FIND,text_events); text_events.clear(); }
                    let _=handle_action(app,if (e.mods & gfx::MOD_SHIFT)!=0 { ACT_FIND_PREV } else { ACT_FIND_NEXT },now_ms);
                    dirty=true;
                    continue;
                }
                if web_responsive_field(app.active_editor_id) {
                    if text_events.len>0 { let _=editor_edit_events(app.active_editor_id,text_events); text_events.clear(); }
                    dirty=web_responsive_action(app,WEB_RP_APPLY,now_ms) || dirty;
                    continue;
                }
                if app.active_editor_id==ED_ADDRESS {
                    if text_events.len>0 { let _=editor_edit_events(ED_ADDRESS,text_events); text_events.clear(); }
                    let _=web_action(app,web_button(app.focused_group,WEB_GO),now_ms);
                    dirty=true;
                    continue;
                }
                if app.active_editor_id==ED_FIND || app.active_editor_id==ED_REPLACE {
                    if text_events.len>0 {
                        let _ = editor_edit_events(app.active_editor_id,text_events);
                        text_events.clear();
                    }
                    let act = if app.active_editor_id==ED_REPLACE { ACT_REPLACE_ONE } else if (e.mods & gfx::MOD_SHIFT)!=0 { ACT_FIND_PREV } else { ACT_FIND_NEXT };
                    if handle_action(app,act,now_ms) { dirty=true; }
                    continue;
                }
                if app.active_editor_id==ED_CANVAS {
                    let composing=ed_canvas.composing;
                    if text_events.len>0 {
                        if editor_edit_events(ED_CANVAS,text_events) { dirty=true; }
                        text_events.clear();
                    }
                    if !composing && !e.repeat && canvas_first(app) { dirty=true; }
                    continue;
                }
                if app.active_editor_id == ED_CODE && app.editor_doc >= 0 && !ed_code.composing && !cmd && !ctrl {
                    if text_events.len>0 {
                        if editor_edit_events(ED_CODE,text_events) { code_changed(app); }
                        text_events.clear();
                    }
                    if ed_code.insert_text(if app.documents[app.editor_doc].crlf { "\r\n" } else { "\n" }) { code_changed(app); dirty = true; }
                    continue;
                }
                if app.active_editor_id == ED_CUSTOMIZE_RULES && !ed_customize_rules.composing && !cmd && !ctrl {
                    if text_events.len > 0 {
                        if editor_edit_events(ED_CUSTOMIZE_RULES, text_events) { app.customize_rules_dirty = true; }
                        text_events.clear();
                    }
                    if ed_customize_rules.insert_text("\n") { app.customize_rules_dirty = true; dirty = true; }
                    continue;
                }
                if app.active_editor_id==ED_COMPOSER && app.top_view==TopView.Workspace && !send_to_pty {
                    let composing=ed_composer.composing;
                    if text_events.len>0 {
                        if editor_edit_events(ED_COMPOSER,text_events) { dirty=true; }
                        text_events.clear();
                    }
                    if composing || ed_composer.composing || task_review_open(app,app.composer_session) { continue; }
                    let send=(cmd || ctrl) || (!app.submit_with_mod && !alt && (e.mods & gfx::MOD_SHIFT)==0 && !composer_in_fence());
                    if !send {
                        if ed_composer.insert_text("\n") { dirty=true; }
                    } else if !e.repeat && handle_action(app,ACT_SEND_CHAT,now_ms) { dirty=true; }
                    continue;
                }
                if app.active_editor_id == ED_TERMINAL {
                    let composing=ed_terminal.composing;
                    if text_events.len>0 {
                        if editor_edit_events(ED_TERMINAL,text_events) { dirty=true; }
                        text_events.clear();
                    }
                    if !e.repeat && !composing && !ed_terminal.composing && handle_action(app, ACT_RUN_TERM, now_ms) { dirty = true; }
                    continue;
                }
                if app.active_editor_id == ED_GREP {
                    if handle_action(app, ACT_RUN_GREP, now_ms) { dirty = true; }
                    continue;
                }
                if app.active_editor_id==ED_NOTE && !ed_note.composing {
                    if text_events.len>0 { let _=editor_edit_events(ED_NOTE,text_events); text_events.clear(); }
                    if (e.mods & gfx::MOD_SHIFT)!=0 { if ed_note.insert_text("\n") { dirty=true; } }
                    else if handle_action(app,ACT_DIFF_SAVE_NOTE,now_ms) { dirty=true; }
                    continue;
                }
                if app.active_editor_id==ED_GIT_BRANCH {
                    if !chat_git_owner(app) || element_rect(tree,9200+ED_GIT_BRANCH).w<=0 {
                        app.active_editor_id=ED_NONE;
                        text_events.clear();
                        dirty=true;
                        continue;
                    }
                    let composing=ed_git_branch.composing;
                    if text_events.len>0 {
                        if editor_edit_events(ED_GIT_BRANCH,text_events) { dirty=true; }
                        text_events.clear();
                    }
                    if !e.repeat && !composing && !ed_git_branch.composing {
                        if app.chat_git.choice==0 { app.active_editor_id=ED_COMMIT; dirty=true; }
                        else if handle_action(app,CHAT_GIT_CONFIRM,now_ms) { dirty=true; }
                    }
                    continue;
                }
                if app.active_editor_id == ED_COMMIT {
                    if element_rect(tree,9200+ED_COMMIT).w<=0 || !app.apps_panel_open || app.apps_tab!=AppsTab.Changes {
                        app.active_editor_id=ED_NONE;
                        text_events.clear();
                        dirty=true;
                        continue;
                    }
                    let composing=ed_commit.composing;
                    if text_events.len>0 {
                        if editor_edit_events(ED_COMMIT,text_events) { dirty=true; }
                        text_events.clear();
                    }
                    if !e.repeat && !composing && !ed_commit.composing && handle_action(app,ACT_GIT_COMMIT,now_ms) { dirty=true; }
                    continue;
                }
            }
            text_events.push(e);
        } else if e.kind == gfx::EVENT_TEXT {
            if send_to_pty {
                if term_preedit_key!=0 { terminal_mark(0,""); }
                let cp = e.codepoint;
                if cp >= 32 && cp!=127 && cp <= 0x10ffff && !(cp >= 0xd800 && cp <= 0xdfff) {
                    var utf8: u8[>..] = [];
                    if cp < 0x80 {
                        utf8.push(cp as u8);
                    } else if cp < 0x800 {
                        utf8.push((0xc0 | (cp >> 6)) as u8);
                        utf8.push((0x80 | (cp & 0x3f)) as u8);
                    } else if cp < 0x10000 {
                        utf8.push((0xe0 | (cp >> 12)) as u8);
                        utf8.push((0x80 | ((cp >> 6) & 0x3f)) as u8);
                        utf8.push((0x80 | (cp & 0x3f)) as u8);
                    } else {
                        utf8.push((0xf0 | (cp >> 18)) as u8);
                        utf8.push((0x80 | ((cp >> 12) & 0x3f)) as u8);
                        utf8.push((0x80 | ((cp >> 6) & 0x3f)) as u8);
                        utf8.push((0x80 | (cp & 0x3f)) as u8);
                    }
                    if utf8.len > 0 {
                        let _ = send_terminal(app, utf8);
                        dirty = true;
                    }
                }
            } else {
                text_events.push(e);
            }
        } else if e.kind == gfx::EVENT_FOCUS_LOST {
            text_events.push(e);
        }
    }

    if app.review_doc>=0 && app.active_editor_id == ED_CODE { text_events.clear(); }
    if app.active_editor_id==ED_STUDIO && !tree_field_visible(app,ED_STUDIO) { text_events.clear(); }
    if app.active_editor_id > 0 && text_events.len > 0 {
        if editor_edit_events(app.active_editor_id, text_events) {
            if app.active_editor_id == ED_CODE { code_changed(app); }
            if app.active_editor_id == ED_COMPOSER && !ed_composer.composing {
                for e in text_events {
                    if e.kind == gfx::EVENT_TEXT && e.codepoint == 64 {
                        let _=mention_show(app,now_ms);
                        break;
                    }
                    if e.kind == gfx::EVENT_TEXT && e.codepoint == 47 {
                        let _=slash_show(app,now_ms);
                        break;
                    }
                }
            }
            if app.active_editor_id == ED_SEARCH && app.palette_open { picker_refresh(app); }
            if app.active_editor_id == ED_CUSTOMIZE_RULES { app.customize_rules_dirty = true; }
            if app.active_editor_id == ED_WEB_FIND {
                let wi = current_web(app);
                if wi >= 0 {
                    if ed_web_find.text.len == 0 { app.web_tabs[wi].found = 0; }
                    else if !ed_web_find.composing { let _ = web_find_text(app.web_tabs[wi], ed_web_find.text, false); }
                }
            }
            dirty = true;
        }
    }
    dirty
}

fn run_headless_screenshot(preset: const u8[:], out_path: const u8[:], w: i64 = 1440, h: i64 = 900) -> i32 {
    var host = desktop::Host { .. };
    var images = desktop::Images { .. };
    if !host.open("kgame Screenshot", w, h, true) {
        out_line("error: failed to open headless Metal surface");
        return 1;
    }
    defer host.close(images);

    var book = FontBook { .. };
    load_system_fonts(book);
    let _ = upload_icon_atlas(images);

    var app = AppState { .. };
    defer release_web(app);
    defer release_pictures(app);
    defer close_terminals(app);
    defer release_documents(app);
    app.viewport_w = w;
    app.viewport_h = h;
    app.native_titlebar_active = true;
    init_editors();
    hydrate_real_workspace(app, 1000, false);
    init_motion(app.motion, app.sidebar_open, app.sidebar_width, app.apps_panel_open, app.apps_panel_width);
    apply_scene_preset(app, preset, 1000);
    let deadline=clock_ns()+15000000000;
    let _=poll_pictures(app,images);
    while app.picture_job.key!=0 && clock_ns()<deadline { sleep_ms(4); let _=poll_pictures(app,images); }
    if str_eq(preset,"editor_conflict") {
        app.auto_save = false;
        app.sidebar_open = false;
        app.zh_locale = true;
        let _ = open_document(app,"src/syntax.k",10,1,1000);
        if app.editor_doc < 0 { return 1; }
        let _ = ed_code.insert_text("let SYN_LITERAL: u8 = 8;\n");
        code_changed(app);
        app.documents[app.editor_doc].state = DiskState.Conflict;
        replace_bytes(app.documents[app.editor_doc].disk,app.editor_original);
        let _ = disk_action(app,ACT_COMPARE_DISK,1000);
    }

    var tree = kgpui::Tree { .. };
    var ui_els = kgpui::Elements { .. };
    var scene = kgpui::Scene { .. };

    let fonts = ui_fonts(book);
    let _ = host.render_view(tree, ui_els, fonts) { draft => build_root_ui(draft, app); };

    for f in 0..3 {
        if !host.begin_frame(tree, []) { out_line("error: begin_frame failed"); return 1; }
        var snap = build_motion_targets(app, 1000);
        snap.reduced_motion = true;
        let _ = step_motion(app.motion, snap, 1000);
        if !render_kgame_frame(host, tree, ui_els, scene, images, book, app, 0.25 * f) {
            out_line("error: render_kgame_frame failed");
            return 1;
        }
        let _ = reveal_document(app,tree);
    }

    let pixels = gfx::read_pixels(gfx::screen());
    if pixels.len < w * h * 4 {
        out_line(str("error: read_pixels returned ", pixels.len, " bytes"));
        return 1;
    }
    if !write_rgba_png(out_path, w, h, pixels) {
        out_line(str("error: failed writing PNG to ", out_path));
        return 1;
    }
    out_line(str("Saved Metal screenshot [", preset, "] -> ", out_path, " (", w, "x", h, ", ", ui_els.records.len, " elements)"));
    0
}

fn run_headless_smoke() -> i32 {
    let w: i64 = 1280;
    let h: i64 = 800;
    var host = desktop::Host { .. };
    var images = desktop::Images { .. };
    if !host.open("kgame Smoke", w, h, true) {
        out_line("FAIL: could not open headless Metal host");
        return 1;
    }
    defer host.close(images);

    var book = FontBook { .. };
    load_system_fonts(book);
    let _ = upload_icon_atlas(images);

    var app = AppState { .. };
    defer release_web(app);
    defer release_pictures(app);
    defer close_terminals(app);
    defer release_documents(app);
    app.viewport_w = w;
    app.viewport_h = h;
    app.native_titlebar_active = true;
    init_editors();
    hydrate_real_workspace(app, 1000, false);
    init_motion(app.motion, app.sidebar_open, app.sidebar_width, app.apps_panel_open, app.apps_panel_width);

    var tree = kgpui::Tree { .. };
    var ui_els = kgpui::Elements { .. };
    var scene = kgpui::Scene { .. };
    let fonts = ui_fonts(book);
    let _ = host.render_view(tree, ui_els, fonts) { draft => build_root_ui(draft, app); };

    let scenes = ["build_dark", "build_light", "build_en", "chat_active", "context_usage", "context_report", "apps_empty", "apps_changes", "apps_files", "apps_terminal", "apps_browser", "apps_fullscreen", "split_chat", "create_modal", "github_login", "github_signed_in", "settings", "settings_providers", "settings_appearance", "customize", "customize_mcps", "customize_skills", "customize_rules", "automations", "palette_all", "quick_open", "jump", "composer_long", "code_light", "editor_find", "review_all"];
    var dark_sum: i64 = 0;
    var light_sum: i64 = 0;
    var sem = kgpui::Semantics { .. };

    for s in scenes {
        apply_scene_preset(app, s, 2000);
        if !host.begin_frame(tree, []) { out_line(str("FAIL: begin_frame on ", s)); return 1; }
        if !render_kgame_frame(host, tree, ui_els, scene, images, book, app, 0.5) {
            out_line(str("FAIL: render failed on ", s));
            return 1;
        }
        if !ui_els.describe_elements(tree, host.state, sem) || sem.nodes.len < 8 {
            out_line(str("FAIL: semantics failed on ", s, " (nodes=", sem.nodes.len, ")"));
            return 1;
        }
        let px = gfx::read_pixels(gfx::screen());
        var sum: i64 = 0;
        var i: i64 = 0;
        while i < px.len { sum += px[i]; i += 64; }
        if sum <= 0 { out_line(str("FAIL: blank framebuffer on ", s)); return 1; }
        if str_eq(s, "build_dark") { dark_sum = sum; }
        if str_eq(s,"context_usage") {
            let card=element_rect(tree,CONTEXT_CARD);
            if card.w!=764 || card.h!=275 || element_rect(tree,CONTEXT_ROW+6).h!=26 {
                out_line(str("FAIL: context geometry ",card.w," x ",card.h," last row ",element_rect(tree,CONTEXT_ROW+6).h));
                return 1;
            }
        }
        if str_eq(s,"context_report") && element_rect(tree,CONTEXT_REFRESH).w<=0 {
            out_line("FAIL: missing context report controls");
            return 1;
        }
        if str_eq(s, "build_light") { light_sum = sum; }
        out_line(str("PASS smoke [", s, "]: ", ui_els.records.len, " elements, ", sem.nodes.len, " ax_nodes, luma_sample=", sum));
    }

    // Verify pure Grok interactive states: Right Apps Panel, Customize 7 tabs, Automations, Settings, Popovers, Palette 3 tabs!
    apply_scene_preset(app, "build_dark", 3000);
    let extra_acts = [
        ACT_APPS_TOGGLE,
        ACT_APPS_SELECT_BASE + 1,
        ACT_DIFF_TOGGLE_MODE,
        ACT_APPS_SELECT_BASE + 2,
        ACT_APPS_SELECT_BASE + 3,
        ACT_APPS_SELECT_BASE + 4,
        ACT_APPS_FULLSCREEN,
        ACT_APPS_FULLSCREEN,
        ACT_APPS_TOGGLE,
        ACT_TOGGLE_PERM_MENU,
        ACT_TOGGLE_MODEL_MENU,
        ACT_OPEN_PALETTE,
        ACT_PALETTE_TAB_BASE + 1,
        ACT_PALETTE_TAB_BASE + 2,
        ACT_PALETTE_TAB_BASE + 0,
        ACT_CLOSE_MODALS,
        ACT_NAV_CREW,
        CREW_TEAMS,
        CREW_LANES,
        ACT_NAV_AUTOMATIONS,
        ACT_NAV_CUSTOMIZE,
        ACT_CUSTOMIZE_TAB_BASE + 1,
        ACT_CUSTOMIZE_TAB_BASE + 2,
        ACT_CUSTOMIZE_TAB_BASE + 3,
        ACT_CUSTOMIZE_TAB_BASE + 4,
        ACT_CUSTOMIZE_TAB_BASE + 5,
        ACT_CUSTOMIZE_TAB_BASE + 6,
        ACT_CUSTOMIZE_TAB_BASE + 0,
        ACT_NAV_SETTINGS,
        ACT_GH_OPEN_LOGIN,
        ACT_GH_CLOSE_LOGIN,
        ACT_NAV_WORKSPACE,
    ];
    for act in extra_acts {
        if !handle_action(app, act, 3100) { out_line(str("FAIL ignored action ",act)); return 1; }
        if (act == ACT_TOGGLE_PERM_MENU && !app.permission_menu_open) ||
           (act == ACT_TOGGLE_MODEL_MENU && !app.model_menu_open) ||
           (act == ACT_NAV_CREW && app.top_view != TopView.Crew) ||
           (act == ACT_NAV_AUTOMATIONS && app.top_view != TopView.Automations) ||
           (act == ACT_NAV_CUSTOMIZE && app.top_view != TopView.Customize) ||
           (act == ACT_NAV_SETTINGS && app.top_view != TopView.Settings) ||
           (act == ACT_OPEN_PALETTE && !app.palette_open) {
            out_line(str("FAIL unexpected state after action ",act)); return 1;
        }
        var tgt = build_motion_targets(app, 3200);
        tgt.reduced_motion = true;
        let _ = step_motion(app.motion, tgt, 3200);
        if !host.begin_frame(tree, []) { out_line(str("FAIL: begin_frame on extra act ", act)); return 1; }
        if !render_kgame_frame(host, tree, ui_els, scene, images, book, app, 0.75) {
            out_line(str("FAIL: render failed on extra act ", act));
            return 1;
        }
        if !ui_els.describe_elements(tree, host.state, sem) || sem.nodes.len < 6 {
            out_line(str("FAIL: semantics failed on extra act ", act));
            return 1;
        }
    }
    out_line(str("PASS smoke [",extra_acts.len," extra interactive states]"));

    let shortcut = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("P") as i32, mods: gfx::MOD_GUI, down: true, .. };
    let down = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("Down") as i32, down: true, .. };
    let enter = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("Return") as i32, down: true, .. };
    if !handle_shortcuts_and_events(app,host,tree,[shortcut],false,3300) || !app.palette_open || app.picker != Picker.Files {
        out_line("FAIL Cmd+P routing"); return 1;
    }
    while index_step(app) {}
    picker_refresh(app);
    if app.pick_rows.len > 1 {
        let _ = handle_shortcuts_and_events(app,host,tree,[down],false,3310);
        if app.palette_selected != 1 { out_line("FAIL down key"); return 1; }
    }
    if document_path_ok(active_worktree_dir(app),"src/navigation.k") {
        editor_set(ED_SEARCH,"src/navigation.k:120:3");
        let _ = handle_shortcuts_and_events(app,host,tree,[enter],false,3320);
        if app.palette_open || app.active_editor_id != ED_CODE || !str_eq(app.txt(app.editor_file_path),"src/navigation.k") {
            out_line("FAIL open editor by location"); return 1;
        }
        var open_tgt = build_motion_targets(app, 3330);
        open_tgt.reduced_motion = true;
        let _ = step_motion(app.motion, open_tgt, 3330);
        for _ in 0..3 {
            if !host.begin_frame(tree,[]) || !render_kgame_frame(host,tree,ui_els,scene,images,book,app,0.85) { return 1; }
            let _ = reveal_document(app,tree);
        }
        let caret = tl_code.caret_rect(kgpui::Caret { ed_code.selection.cursor, ed_code.upstream });
        let y = caret.y + 14.0 + app.code_scroll.offset(tree).y;
        let row = (caret.y/tl_code.height) as! i64;
        if y < 0 || y+tl_code.height > app.code_scroll.bounds(tree).h || row >= code_numbers.len || code_numbers[row] != 120 {
            out_line(str("FAIL editor caret y=",y," row=",row)); return 1;
        }
        out_line("PASS Cmd+P, Down, Return and visible caret at line 120");
        let node = tree.ids.get(9200+ED_CODE);
        guard node else { return 1; }
        let box = editor_inset(ED_CODE,tree.nodes[node].bounds,tl_code.height);
        // Locate a word in a visible, unwrapped row. Source edits must not
        // make the pointer check depend on a particular line's indentation.
        var target=row;
        var begin=0;
        var end=0;
        while target+1<tl_code.lines.len && target<row+8 {
            let ln=tl_code.lines[target];
            begin=ln.start;
            while begin<ln.end && !syntax_word(ed_code.text[ed_code.boundaries[begin]]) { begin++; }
            end=begin;
            while end<ln.end {
                let b=ed_code.text[ed_code.boundaries[end]];
                if !syntax_word(b) && !digit_byte(b) { break; }
                end++;
            }
            if end>begin && code_numbers[target]>0 && code_numbers[target+1]>0 { break; }
            target++;
        }
        if target+1>=tl_code.lines.len || target>=row+8 { out_line("FAIL missing sample word"); return 1; }
        let line=tl_code.lines[target];
        let px=box.x+2.0;
        let py=box.y+(target+0.5)*tl_code.height;
        var press=gfx::Event { kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,clicks:2,x:box.x+tl_code.line_x(line,begin)+1,y:py, .. };
        let release=gfx::Event { kind:gfx::EVENT_MOUSE_BUTTON,down:false,button:gfx::MOUSE_LEFT,x:px,y:py, .. };
        if !handle_shortcuts_and_events(app,host,tree,[press,release],false,3322) || ed_code.selection.anchor!=begin ||
           ed_code.selection.cursor!=end { out_line("FAIL select keyword"); return 1; }
        press.x=box.x-16;
        press.clicks=1;
        if !handle_shortcuts_and_events(app,host,tree,[press,release],false,3323) || ed_code.selection.anchor!=line.start ||
           ed_code.selection.cursor!=tl_code.lines[target+1].start { out_line("FAIL gutter line selection"); return 1; }
        press.x=box.x+tl_code.line_x(line,end);
        var drag = gfx::Event { kind:gfx::EVENT_MOUSE_MOTION,x:px,y:py, .. };
        if !handle_shortcuts_and_events(app,host,tree,[press,drag],false,3324) || ed_code.selection.anchor!=end ||
           ed_code.selection.cursor!=line.start { out_line("FAIL reverse selection"); return 1; }
        drag.y=app.code_scroll.bounds(tree).y-10;
        let _=handle_shortcuts_and_events(app,host,tree,[drag],false,3325);
        let top_before=app.code_scroll.offset(tree).y;
        if !scroll_selection(app,tree,3326) || app.code_scroll.offset(tree).y<=top_before { out_line("FAIL drag auto-scroll"); return 1; }
        let _=handle_shortcuts_and_events(app,host,tree,[release],false,3327);
        if app.text_drag.id!=ED_NONE { out_line("FAIL selection release"); return 1; }
        let _=ed_code.select_range(line.start,line.start);
        out_line("PASS scrolled editor selects by word, gutter, reverse drag and auto-scroll");
        let find = gfx::Event {kind: gfx::EVENT_KEY,scancode: gfx::scancode("F") as i32,mods: gfx::MOD_GUI | gfx::MOD_ALT,down:true, .. };
        let esc = gfx::Event {kind: gfx::EVENT_KEY,scancode: gfx::scancode("Escape") as i32,down:true, .. };
        if !handle_shortcuts_and_events(app,host,tree,[find],false,3340) || !find_is_active(app) || !app.show_replace { return 1; }
        editor_set(ED_FIND,"fn");
        if !host.begin_frame(tree,[]) || !render_kgame_frame(host,tree,ui_els,scene,images,book,app,0.90) { return 1; }
        if app.matches.len<2 || element_rect(tree,9200+ED_FIND).w<50 || element_rect(tree,9200+ED_REPLACE).w<50 { return 1; }
        if !handle_shortcuts_and_events(app,host,tree,[enter],false,3350) || app.find_index!=1 { return 1; }
        if !handle_shortcuts_and_events(app,host,tree,[esc],false,3360) || app.active_editor_id!=ED_CODE || app.matches.len>0 { return 1; }
        out_line("PASS Cmd+Option+F, find next, Escape and editor focus");
    }

    if light_sum <= dark_sum {
        out_line("FAIL: light theme did not render brighter than dark theme");
        return 1;
    }
    if app.companion_running { companion_toggle(app, 0); }
    out_line(str("PASS ",scenes.len," Metal smoke scenes"));
    0
}

fn run_desktop_app(init_w: i64 = 1440, init_h: i64 = 900, init_preset: const u8[:] = "") -> i32 {
    if !live_host.open("kgame", init_w, init_h, false) {
        out_line("error: failed to open kgame Metal window");
        return 1;
    }
    defer live_host.close(live_images);

    live_dpr = max(1.0, gfx::pixel_density());
    live_host.pixel_scale=live_dpr;
    live_font_scale = max(1, round(live_dpr) as! i64);

    var ime = macos_ime::Input { .. };
    let ime_ok = ime.open(live_host);
    defer if ime_ok { ime.close(); }

    load_system_fonts(live_book);
    let _ = upload_icon_atlas(live_images);

    live_t0 = clock_ns();
    let dim0 = gfx::screen_size();
    live_app.viewport_w = max(320.0, dim0.x / live_dpr);
    live_app.viewport_h = max(480.0, dim0.y / live_dpr);
    init_editors();
    // Use the system choice until the user saves an explicit preference.
    let workspace=macos::get(macos::cls("NSWorkspace"),"sharedWorkspace");
    live_app.reduced_motion=macos::flag0(macos::system.msg,workspace,macos::selector("accessibilityDisplayShouldReduceMotion"))!=0;
    if !load_default_state(live_app) {
        live_app.apps_panel_open = false;
        live_app.sidebar_width = SIDEBAR_DEFAULT_W;
        live_app.zh_locale = true;
    }

    // Configure true native macOS unified borderless titlebar + NSAppearance + minimum size!
    live_app.native_titlebar_active = macos_configure_native_window(live_app.dark_mode);
    if live_app.native_titlebar_active {
        align_window_buttons();
        let _=macos_install_sidebar_material(live_host,live_app.sidebar_material);
    }

    // Install native macOS Application Menu Bar
    var menu_host = macos::MenuHost { .. };
    let _ = macos_install_app_menus(menu_host, live_app.zh_locale);
    defer menu_host.close();
    var last_menu_zh = live_app.zh_locale;

    // Install native macOS Accessibility bridge (enables VoiceOver + zero-mouse-steal AX automation!)
    var ax_host = macos::AccessibilityHost { .. };
    defer ax_host.close();
    var ax_sem = kgpui::Semantics { .. };
    var ax_reqs: kgpui::AccessibleRequest[>..<] = [];
    var ax_bytes: u8[>..<] = [];
    var ax_dirty = true;
    // Layout-dependent uids may move to a different control during a live
    // resize. Never dispatch a stale AX press to a newly occupying button.
    var published=AxPublication { .. };
    var candidate_actions:AxBinding[>..<]=[];

    live_app.web_enabled=true;
    defer release_web(live_app);
    defer release_pictures(live_app);
    defer release_attachments(live_app);
    defer file_drop_release();
    live_app.run_shells = true;
    defer close_terminals(live_app);
    defer release_documents(live_app);
    defer stop_checkouts(live_app);
    defer cancel_github_login(live_app);
    defer project_github_cancel();
    defer provider_login_stop();
    defer update_stop();
    defer stop_customize_market();
    defer stop_mcp_probe();
    defer cancel_git_monitor(live_app);
    defer stop_review(live_app);
    defer talk_release();
    hydrate_real_workspace(live_app, 0, true);
    if init_preset.len==0 {
        let _=load_automations(live_app,kgame_projects_path_sibling("automations.json"));
        game_launch_home(live_app,0);
    }
    if init_preset.len > 0 {
        apply_scene_preset(live_app, init_preset, 0);
        macos_sync_appearance(live_app.dark_mode);
    }
    init_motion(live_app.motion, live_app.sidebar_open, live_app.sidebar_width, live_app.apps_panel_open, live_app.apps_panel_width);
    var initial_motion = build_motion_targets(live_app,0);
    initial_motion.reduced_motion = true;
    let _ = step_motion(live_app.motion,initial_motion,0);

    let fonts0 = ui_fonts(live_book, live_font_scale);
    let _ = live_host.render_view(live_tree, live_ui_els, fonts0) { draft => build_root_ui(draft, live_app); };

    // Install SDL3 real-time live-resize watcher so window edge-dragging paints Metal at 60/120fps!
    let main_thread_sym = sdl::symbol("SDL_IsMainThread");
    live_resize_window=sdl::single_window();
    live_resize_cocoa=sdl::cocoa_window();
    let key_window_sel=macos::selector("isKeyWindow");
    live_resize_pending=false;
    live_resize_last_ms= -1000;
    let resize_watch_ok = macos_install_resize_watch(c_fn_ptr(live_resize_watch), main_thread_sym);
    live_resize_armed = resize_watch_ok;
    defer {
        live_resize_armed = false;
        live_resize_window=0;
        live_resize_cocoa=0;
        if resize_watch_ok { macos_remove_resize_watch(c_fn_ptr(live_resize_watch), main_thread_sym); }
    }

    // AppKit may run another titlebar layout after showing the window or
    // leaving live resize. Reapply after the next complete run loop pass.
    var place_buttons=true;
    var last_w: f32 = live_app.viewport_w;
    var last_h: f32 = live_app.viewport_h;
    var sidebar_minute=time_ns()/60000000000;
    var last_msg_count: i64 = live_app.messages.len;
    var last_ime_anchor=kgpui::Rect { .. };
    var need_rebuild = true;
    var menu_acts: i64[>..<] = [];

    while gfx::frame() {
        let now_ms = (clock_ns() - live_t0) / 1000000;
        let seconds = now_ms / 1000.0;

        let cur_dpr = max(1.0, gfx::pixel_density());
        if abs(cur_dpr - live_dpr) > 0.05 {
            live_dpr = cur_dpr;
            live_host.pixel_scale=live_dpr;
            live_font_scale = max(1, round(live_dpr) as! i64);
            live_book.revision++;
            need_rebuild = true;
        }

        let dim = gfx::screen_size();
        live_app.viewport_w = max(320.0, dim.x / live_dpr);
        live_app.viewport_h = max(240.0, dim.y / live_dpr);
        let resized = (live_app.viewport_w != last_w) || (live_app.viewport_h != last_h) || live_resize_occurred;
        if resized {
            place_buttons=true;
            live_resize_occurred = false;
            live_resize_pending=false;
            settle_viewport(live_app,now_ms);
            need_rebuild = true;
        }
        if place_buttons && live_app.native_titlebar_active {
            align_window_buttons();
            place_buttons=resized;
        }
        last_w = live_app.viewport_w;
        last_h = live_app.viewport_h;

        if web_responder(live_app,menu_host,now_ms) { need_rebuild=true; }
        if poll_web(live_app,now_ms) { need_rebuild=true; }
        // Keep the whole dispatch batch with the window that owned the
        // keyboard, even when Cmd-W closes the preview during this frame.
        let preview_keys=document_preview_focused();
        var native_edits = !preview_keys;
        menu_acts.clear();
        if menu_host.drain(menu_acts) > 0 {
            for act in menu_acts {
                if preview_keys {
                    if act==ACT_CLOSE_CURRENT_TAB { close_document_preview(); }
                    continue;
                }
                if macos_edit_action(act) { continue; }
                native_edits=false;
                if act==ACT_EDIT_IN_IDE {
                    if handle_action(live_app,act,now_ms) { need_rebuild=true; }
                } else if ui_action(live_app, act, now_ms) { need_rebuild = true; }
            }
        }
        if live_app.zh_locale != last_menu_zh {
            last_menu_zh = live_app.zh_locale;
            let _ = macos_install_app_menus(menu_host, live_app.zh_locale);
        }

        // Drain native macOS Accessibility (AXPress / AXFocus / AXValue) requests silently without touching pointer!
        var had_ax = false;
        ax_host.take_requests(ax_reqs, ax_bytes);
        if ax_reqs.len > 0 {
            had_ax = true;
            for req in ax_reqs {
                if req.target.generation!=published.generation { continue; }
                let nid = req.target.id;
                match req.kind {
                    Press => {
                        let act = live_ui_els.element_action(live_tree, nid);
                        if act>0 && published_press(published.actions,nid,act) {
                            if ui_action(live_app,act,now_ms) { need_rebuild=true; }
                        }
                    },
                    Focus => {
                        if live_app.github_login_open { continue; }
                        if ((nid >= 9201 && nid <= 9200+ED_CUSTOMIZE_RULES) || web_responsive_field(nid-9200) || nid==9200+ED_SETTINGS_MODEL || nid==9200+ED_STUDIO ||
                            (nid==9200+ED_GIT_BRANCH && chat_git_owner(live_app) && live_app.chat_git.choice!=4 && element_rect(live_tree,nid).w>0)) {
                            if !tree_field_visible(live_app,nid-9200) || live_app.remove_target>=0 || live_app.permission_menu_open || (live_app.model_menu_open!=(nid==9217)) { continue; }
                            if web_responsive_field(nid-9200) { web_rp_focus(live_app,current_web(live_app),nid-9200); }
                            live_app.active_editor_id = nid - 9200;
                            live_app.pty_focused = false;
                        }
                        live_host.state.focus = nid;
                        need_rebuild = true;
                    },
                    Value => {
                        if live_app.github_login_open { continue; }
                        if ((nid >= 9201 && nid <= 9200+ED_CUSTOMIZE_RULES) || web_responsive_field(nid-9200) || nid==9200+ED_SETTINGS_MODEL || nid==9200+ED_STUDIO ||
                            (nid==9200+ED_GIT_BRANCH && chat_git_owner(live_app) && live_app.chat_git.choice!=4 && element_rect(live_tree,nid).w>0)) && req.start >= 0 && req.end >= req.start && req.end <= ax_bytes.len {
                            let ed_id = nid - 9200;
                            let val = ax_bytes[req.start..req.end];
                            if !tree_field_visible(live_app,ed_id) || live_app.remove_target>=0 || live_app.permission_menu_open || (live_app.model_menu_open!=(ed_id==ED_MODEL_FILTER)) { continue; }
                            if web_responsive_field(ed_id) { web_rp_focus(live_app,current_web(live_app),ed_id); }
                            editor_set(ed_id, val);
                            if ed_id == ED_CUSTOMIZE_RULES { live_app.customize_rules_dirty = true; }
                            if live_app.flow.invalid==ed_id { live_app.flow.invalid=ED_NONE; }
                            if ed_id==ED_MODEL_FILTER { rebuild_model_rows(live_app); }
                            if ed_id==ED_SEARCH && tree_choice_open(live_app) { tree_refresh_rows(live_app); }
                            live_app.active_editor_id = ed_id;
                            live_app.pty_focused = false;
                            if ed_id == ED_COMPOSER && !mention_menu.open && str_contains_ci(val,"@") { let _=mention_show(live_app,now_ms); }
                            if ed_id == ED_CODE { code_changed(live_app); }
                            if ed_id == ED_SEARCH && live_app.palette_open { picker_refresh(live_app); }
                            need_rebuild = true;
                        }
                    },
                    _ => {},
                }
            }
        }

        let raw_events = gfx::events();
        var active_events: gfx::Event[>..<] = [];
        if preview_keys {
            for e in raw_events {
                if e.kind!=gfx::EVENT_KEY && e.kind!=gfx::EVENT_TEXT { active_events.push(e); }
            }
        } else if ime_ok && ime.collect(raw_events) {
            active_events.append(ime.events);
        } else {
            active_events.append(raw_events);
        }

        // A navigation command or AX press may have changed the active editor.
        if native_edits && !had_ax && menu_acts.len>0 {
            macos_forward_edits(live_app,live_tree,menu_acts,active_events);
        }
        if live_dpr > 1.01 {
            for i in active_events.len {
                let k = active_events[i].kind;
                if k == gfx::EVENT_MOUSE_MOTION || k == gfx::EVENT_MOUSE_BUTTON {
                    active_events[i].x /= live_dpr;
                    active_events[i].y /= live_dpr;
                }
            }
        }

        let prev_hover = live_host.state.hover;
        let prev_cap = live_host.state.capture;
        let prev_keyboard_focus=if live_host.state.keyboard { live_host.state.focus } else { 0 };
        if active_events.len > 0 {
            if route_popover_handoff(live_app, live_host, live_tree, live_ui_els, live_book, live_font_scale, active_events, now_ms) {
                need_rebuild = true;
            }
        }
        let choice=active_choice_menu(live_app);
        if choice!=0 {
            // The menu owns key navigation and wheel input. Do not also
            // activate the previously focused control or scroll the page.
            var pointer_events:gfx::Event[>..<]=[];
            for e in active_events {
                if e.kind!=gfx::EVENT_KEY && e.kind!=gfx::EVENT_TEXT && (e.kind!=gfx::EVENT_MOUSE_WHEEL || choice==FILE_OVERLAY) { pointer_events.push(e); }
            }
            let _=live_host.route_frame(live_tree,[],pointer_events);
        } else if live_app.palette_open && active_events.len>0 {
            var routed:gfx::Event[>..<]=[];
            for e in active_events { if e.kind!=gfx::EVENT_MOUSE_WHEEL { routed.push(e); } }
            let _=live_host.route_frame(live_tree,[],routed);
        } else if inline_runs.len>0 && active_events.len>0 {
            var routed:gfx::Event[>..<]=[];
            for e in active_events { if !inline_route(live_app,e) { routed.push(e); } }
            let _=live_host.route_frame(live_tree,[],routed);
        } else { let _=live_host.route_frame(live_tree,[],active_events); }
        if active_events.len>0 {
            if live_host.state.focus!=prev_keyboard_focus && reveal_chat_focus(live_app,live_tree,live_host.state) {
                live_host.refresh_focus(live_tree);
                need_rebuild=true;
            }
            let off=chat_scroll_mask(live_app,live_tree);
            if off!=live_app.chat_off_bottom_mask { live_app.chat_off_bottom_mask=off; need_rebuild=true; }
        }
        if live_host.state.hover != prev_hover || live_host.state.capture != prev_cap { need_rebuild = true; }

        live_app.review.open_line=false;
        if !live_app.github_login_open && review_range_events(live_app,live_tree,active_events,now_ms) { need_rebuild=true; }
        var had_action_click = false;
        var dragging_tab = live_app.tab_drag.phase == kgpui::DragPhase.Active;
        for event in active_events {
            if event.kind==gfx::EVENT_MOUSE_BUTTON && event.button==gfx::MOUSE_LEFT {
                if choice==0 && talk_button(live_app,event.down,live_host.state.capture,now_ms) { need_rebuild=true; }
                let plus=live_host.state.capture-COMPOSER_PLUS;
                if event.down && choice==0 && plus>=0 && plus<PANE_LIMIT {
                    if ui_action(live_app,ACT_COMPOSER_PANE+plus,now_ms) { need_rebuild=true; had_action_click=true; }
                }
                live_app.review.open_line=(event.mods & (gfx::MOD_GUI | gfx::MOD_CTRL))!=0;
            }
            if event.kind == gfx::EVENT_MOUSE_MOTION && live_app.tab_drag.phase == kgpui::DragPhase.Armed &&
                kgpui::drag_exceeds_threshold(live_app.tab_drag.origin,kgpui::Point {event.x,event.y},5.0) { dragging_tab = true; }
        }
        for id in live_host.actions {
            if dragging_tab || (id==COMPOSER_PLUS+live_app.focused_group && composer_menu.open) { continue; }
            let act = live_ui_els.element_action(live_tree, id);
            if act > 0 {
                had_action_click = true;
                if ui_action(live_app,act,now_ms) { need_rebuild=true; }
            }
        }

        if choice==active_choice_menu(live_app) &&
            dispatch_input(live_app,live_host,live_tree,active_events,ime.marks,ime.bytes,had_action_click,now_ms) {
            need_rebuild=true;
        }

        if scroll_selection(live_app,live_tree,now_ms) { need_rebuild=true; }
        // SDL can retain keyboard focus while a native panel or preview is key.
        let focused=if live_resize_cocoa!=0 { macos::flag0(macos::system.msg,live_resize_cocoa,key_window_sel)!=0 }
            else { gfx::focused() };
        if live_app.window_focused!=focused { live_app.window_focused=focused; need_rebuild=true; place_buttons=true; }
        if step_tab_hint(live_app, live_tree, live_ui_els, live_host.state, now_ms) { need_rebuild = true; }
        if live_app.palette_open && (live_app.picker == Picker.Files || live_app.picker == Picker.Mention || live_app.picker == Picker.All) && index_step(live_app) {
            picker_refresh(live_app, live_app.pick_moved);
            need_rebuild = true;
        }
        if live_app.top_view==TopView.Settings && settings_current_page(live_app).id==SET_INTELLIGENCE &&
           index_step(live_app) { need_rebuild=true; }
        // Real non-blocking POSIX PTY + Streaming AI + Companion polling!
        if web_drain(live_app,live_images) { need_rebuild=true; }
        if poll_workspace(live_app,now_ms) { need_rebuild = true; }
        var lost_focus = false;
        for e in active_events { if e.kind == gfx::EVENT_FOCUS_LOST { lost_focus = true; } }
        if autosave_documents(live_app,now_ms,lost_focus) { need_rebuild = true; }
        if studio_scene_tick(live_app,now_ms) { need_rebuild=true; }
        if play_poll(live_app,now_ms) { need_rebuild=true; }
        if audit_poll(live_app,now_ms) { need_rebuild=true; }
        if poll_github_login(live_app,now_ms) { need_rebuild=true; }
        if poll_project_dialog(live_app,now_ms) { need_rebuild=true; }
        let prior_clis=live_app.enabled_clis;
        if provider_login_tick(live_app,now_ms) { need_rebuild=true; }
        if update_tick(live_app,now_ms) { need_rebuild=true; }
        if updates.restart { break; }
        if prior_clis!=live_app.enabled_clis && init_preset.len==0 && !save_default_state(live_app) {
            show_toast(live_app,tr(live_app.zh_locale,"CLI 仅在本次运行中启用","CLI enabled for this session only"),true,now_ms);
        }
        if installed_tick(live_app,now_ms) { need_rebuild=true; }
        if poll_customize_market(live_app,now_ms) { need_rebuild=true; }
        if poll_mcp_probe(live_app,now_ms) { need_rebuild=true; }
        if poll_git_refresh(live_app,now_ms) { need_rebuild=true; }
        if poll_review(live_app) { need_rebuild=true; }
        if poll_pictures(live_app,live_images) { need_rebuild=true; }
        if attachment_poll(live_app,live_images,now_ms) { need_rebuild=true; }
        if file_drop_tick(live_app,live_tree,now_ms) { need_rebuild=true; }
        if inline_hover(live_app,live_tree,live_host.pointer.x,live_host.pointer.y,now_ms) { need_rebuild=true; }
        if attachment_tick(live_app,live_tree,live_host.pointer.x,live_host.pointer.y,live_host.state.focus,now_ms) { need_rebuild=true; }
        if mention_tick(live_app,now_ms) { need_rebuild=true; }
        if slash_tick(live_app,now_ms) { need_rebuild=true; }
        if chat_copied_until>0 && now_ms>=chat_copied_until {
            chat_copied_until=0;
            need_rebuild=true;
        }
        if poll_checkouts(live_app,now_ms) { need_rebuild=true; }
        if orch_sync_workers(live_app, now_ms) { need_rebuild = true; }
        let pty_dirty = poll_terminals(live_app);
        let streamed = poll_ai_stream(live_app, now_ms);
        let ai_dirty = chat_reveal_tick(live_app,now_ms,live_host.state.capture>0) || streamed;
        let minute=time_ns()/60000000000;
        if sidebar_minute!=minute {
            sidebar_minute=minute;
            if live_app.sidebar_open { need_rebuild=true; }
        }
        if poll_automations(live_app,now_ms,time_ns()/1000000000) { need_rebuild=true; }
        if now_ms - live_app.last_event_poll_ms >= 5000 {
            live_app.last_event_poll_ms = now_ms;
            if poll_event_rules(live_app, now_ms) > 0 { need_rebuild = true; }
        }
        if pty_dirty || ai_dirty { need_rebuild = true; }
        companion_poll_once(live_app);

        // Only follow a stream in its own pane, and respect scrolling back.
        if ai_dirty || live_app.messages.len > last_msg_count {
            live_app.chat_scroll_to_end_mask |= chat_follow_output(live_app,live_tree,last_msg_count);
            need_rebuild=true;
            for si in live_app.sessions.len { live_app.sessions[si].new_output = false; }
        }
        last_msg_count = live_app.messages.len;

        let hot_chat=if focused && choice==0 { sidebar_session_at(live_tree,live_host.state.hover) } else { -1 };
        if live_app.sidebar_hover_session!=hot_chat { live_app.sidebar_hover_session=hot_chat; need_rebuild=true; }
        if !focused {
            if talk.phase==SPEECH_PENDING && (talk.long_press || talk.push_key) {
                if talk_action(live_app,DICTATE_DISCARD,now_ms) { need_rebuild=true; }
            }
            talk.pressed= -1; talk.long_press=false; talk.push_key=false;
        }
        if talk_tick(live_app,now_ms) { need_rebuild=true; }
        let tgt = build_motion_targets(live_app, now_ms);
        let was_moving=live_app.motion.any_spring_active;
        let spring_active = step_motion(live_app.motion, tgt, now_ms) ||
            (!live_app.reduced_motion && now_ms-live_app.task_motion.since<=150);
        let toggle_was=live_app.chat.submit_motion.thumb;
        if toggle_step(live_app.chat.submit_motion,live_app.submit_with_mod,now_ms,live_app.reduced_motion) ||
            toggle_was!=live_app.chat.submit_motion.thumb { need_rebuild=true; }
        if web_more_tick(live_app,now_ms) { need_rebuild=true; }
        if web_design_tick(live_app,now_ms) { need_rebuild=true; }
        if composer_menu_tick(live_app,now_ms) { need_rebuild=true; }
        if model_menu_tick(live_app,now_ms) { need_rebuild=true; }
        if settings_model_tick(live_app,now_ms) { need_rebuild=true; }
        if grok_pop_tick(live_app,now_ms) { need_rebuild=true; }
        if spring_active || was_moving { need_rebuild = true; }
        // Flow highlights animate at paint time. Rebuild only for data changes
        // or the visible clocks, never on every animation frame.
        if live_app.top_view==TopView.Crew && live_app.window_focused &&
           live_app.studio_tick>=0 && now_ms-live_app.studio_tick>=1000 { need_rebuild=true; }
        if prev_cap!=live_host.state.capture && live_host.state.capture==9200+ED_COMPOSER {
            live_app.motion.composer_blink.active=false;
        }

        let fonts = ui_fonts(live_book, live_font_scale);
        let just_rebuilt = need_rebuild;
        var ok_frame = false;
        live_resize_drawing=true;
        if need_rebuild {
            let before_lines=composer_lines();
            let before_scroll=live_app.chat_off_bottom_mask;
            ok_frame = render_kgame_frame(live_host, live_tree, live_ui_els, live_scene, live_images, live_book, live_app, seconds, live_font_scale);
            need_rebuild = ok_frame && (before_lines!=composer_lines() || reveal_document(live_app,live_tree) || live_app.terminal_relayout || live_app.preview_relayout);
            if ok_frame && before_scroll!=live_app.chat_off_bottom_mask { need_rebuild=true; }
            if ok_frame { ax_dirty = true; }
        } else {
            if live_app.hover_active { live_app.hover_active = update_button_feedback(live_app,live_tree,live_ui_els,live_host.state,false); }
            let ok_paint=paint_kgame_scene(live_app,live_book,live_tree,live_ui_els,live_host.state,live_scene,live_host.pixel_scale);
            if ok_paint { ok_frame = live_host.finish_frame(live_scene, live_images, seconds, fonts); }
        }
        if !ok_frame {
            let _ = live_host.finish_frame(live_scene, live_images, seconds, fonts);
        }

        live_resize_drawing=false;
        if ime_ok && ok_frame {
            var anchor=kgpui::Rect { .. };
            if live_app.window_focused && !live_app.web_edit_target {
                anchor=editor_ime_anchor(live_app.active_editor_id);
                if terminal_keyboard_focus(live_app) { anchor=terminal_ime_rect; }
            }
            if anchor.w<=0 || anchor.h<=0 { last_ime_anchor=kgpui::Rect { .. }; }
            else if (resized || anchor!=last_ime_anchor) && ime.position_area(live_host.viewport,anchor) {
                last_ime_anchor=anchor;
            }
        }
        // Publish crisp macOS Accessibility snapshot once layout settles (or immediately on non-animated changes)!
        if ax_dirty && ((!web_divider_drag(live_app) && !spring_active && (!live_app.file_view.open || live_app.file_view.motion.value>=0.99) &&
            (!grok_pop_open() || grok_pop.motion.value>=0.99) && (!mention_menu.open || mention_menu.motion.value>=0.99) &&
            (!slash_menu.open || slash_menu.motion.value>=0.99) &&
            (!composer_menu.open || composer_menu.motion.value>=0.99) && (!talk.settings || talk.options.value>=0.99)) || ax_host.root==0) {
            if live_app.active_editor_id > 0 { live_host.state.focus = 9200 + live_app.active_editor_id; }
            else if live_app.github_login_open { live_host.state.focus = live_app.github_job.focus_node; }
            if live_ui_els.describe_elements(live_tree, live_host.state, ax_sem) {
                let viewport=kgpui::Rect { 0, 0, live_app.viewport_w, live_app.viewport_h };
                let session=active_session_id(live_app);
                candidate_actions.clear();
                for node in ax_sem.nodes {
                    let act=live_ui_els.element_action(live_tree,node.id);
                    if act>0 { candidate_actions.push(AxBinding {node.id,act}); }
                }
                if ax_host.generation==published.generation &&
                   same_ax_publication(published,ax_sem,candidate_actions,viewport,live_dpr,session) && ax_host.attached() {
                    ax_dirty=false;
                } else if ax_host.install(ax_sem,viewport) {
                    // A failed install may have a pending press on the old tree.
                    // Keep the old bindings until its replacement is installed.
                    remember_ax_publication(published,ax_sem,candidate_actions,viewport,live_dpr,session);
                    ax_dirty=false;
                }
            } else { ax_dirty=false; }
        }

        if !just_rebuilt && !need_rebuild && !live_app.hover_active && !spring_active && !pty_dirty && !ai_dirty && !resized && !had_ax && active_events.len == 0 {
            macos_idle_pump_runloop(0.014);
        }
    }

    let _ = autosave_documents(live_app,live_app.motion.now_ms,true);
    while live_app.streams.len > 0 { stop_live_ai_stream(live_app,live_app.streams[0].session_id,(clock_ns()-live_t0)/1000000); }
    cancel_pending_agent_loops(live_app,(clock_ns()-live_t0)/1000000);
    audit_reset();
    for link in live_app.play_links { play_release(live_app,link); }
    stop_automations(live_app);
    if init_preset.len == 0 && !updates.restart { let _ = save_default_state(live_app); }
    if live_app.companion_running { companion_toggle(live_app, 0); }
    0
}
