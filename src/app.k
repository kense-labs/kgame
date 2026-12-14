namespace kwrok;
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
    let ok = render_kwrok_frame(live_host, live_tree, live_ui_els, live_scene, live_images, live_book, live_app, now_ms / 1000.0, live_font_scale);
    live_host.active = false;
    live_resize_occurred=true;
    if ok && macos_present_live_resize_frame(sdl_win,pw,ph) {
        live_resize_last_ms=now_ms;
        live_resize_pending=false;
    }
}

export raw "kwrok_live_resize_watch" fn live_resize_watch(check: u64, event: u64) -> u8 {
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

fn right_tab_slot_index(rt: RightTab) -> f32 {
    match rt {
        Files => 0.0,
        Search => 1.0,
        Changes => 2.0,
        Ports => 3.0,
    }
}

fn current_view_key(app: AppState&) -> i64 {
    let tv: i64 = match app.top_view {
        Workspace => 0,
        Settings => 1,
        Tasks => 2,
        Automations => 3,
        Worktrees => 4,
        Mobile => 5,
    };
    let ss: i64 = match app.settings_section {
        Providers => 0,
        Appearance => 1,
        Worktrees => 2,
        Terminal => 3,
        Shortcuts => 4,
        Chat => 6,
        Mobile => 5,
    };
    tv * 16 + (if tv==1 { ss } else if tv==3 && app.flow.deleting>=0 { 2 } else if tv==3 && app.flow.editing { 1 } else { 0 })
}

fn build_motion_targets(app: AppState&, now_ms: i64) -> MotionTargets {
    var targets=MotionTargets {
        picture_mode:app.review.picture_mode,
        sidebar_open: app.sidebar_open,
        sidebar_target: app.sidebar_width,
        sidebar_dragging: app.drag_target == DragTarget.LeftSidebar,
        right_open: app.right_sidebar_open && app.top_view == TopView.Workspace,
        right_target: app.right_sidebar_width,
        right_dragging: app.drag_target == DragTarget.RightSidebar,
        split_target: app.split_ratio,
        split_dragging: app.drag_target == DragTarget.PaneCut,
        right_split_target: app.right_split_ratio,
        right_split_dragging: app.drag_target == DragTarget.PaneCut,
        create_modal_open: app.create_modal_open || app.remove_target>=0,
        tree_picker: tree_choice_open(app),
        tree_prompt: app.create_modal_open && app.create_advanced_open,
        palette_open: app.palette_open && app.picker!=Picker.NewTab,
        create_tab_open: app.create_tab_menu_open || app.context_tab>0 || app.review.options>=0,
        perm_open: app.permission_menu_open,
        model_open: app.model_menu_open,
        model_editing: app.model_menu_open && app.model_menu.editing>=0,
        floating_open: app.floating_terminal_open,
        toast_open: app.toast_text.len > 0 && now_ms < app.toast_until_ms,
        reduced_motion: app.reduced_motion,
        composer_height: composer_height_target(app),
        composer_focused: app.window_focused && app.active_editor_id == ED_COMPOSER && !app.pty_focused,
        composer_has_text: !session_running(app,app.composer_session) && trim_slice(ed_composer.text).len > 0,
        task_index: app.task_section,
        flow_open:app.flow.menu!=0, flow_kind:app.flow.draft.kind, flow_cadence:app.flow.draft.cadence, flow_enabled:app.flow.draft.enabled,
        right_tab_index: right_tab_slot_index(app.right_tab),
        create_from_index: create_from_slot_index(app.create_from_tab),
        dark_mode: app.dark_mode,
        zh_locale: app.zh_locale,
        show_status_bar: app.show_status_bar,
        tab_hidden: app.tab_hidden,
        create_more: app.create_more,
        auto_save: app.auto_save, final_newline: app.final_newline,diff_wrap:app.review.wrap,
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
    app.context_tab=-1;
    app.tab_hint=TabHint { .. };
    close_find(app);
    close_disk_review(app);
    app.dark_mode = true;
    app.zh_locale = false;
    app.top_view = TopView.Workspace;
    app.create_modal_open = false;
    app.palette_open = false;
    app.create_tab_menu_open = false;
    app.tab_customize=false;
    app.permission_menu_open = false;
    app.model_menu_open = false;
    app.floating_terminal_open = false;
    close_review_note(app);
    app.sidebar_open = true;
    app.right_sidebar_open = true;
    app.split_layout = SplitLayout.Single;
    app.pane_tree=PaneTree { .. };
    app.right_tab = RightTab.Changes;
    app.focused_group = 0;

    for tab in app.tabs {
        if tab.worktree_id == app.active_worktree_id && tab.kind == PaneKind.Chat && tab.group == 0 {
            app.active_tab_g0 = tab.id;
            break;
        }
    }
    app.pty_focused = false;
    app.active_editor_id = ED_COMPOSER;
    if str_eq(preset,"build_dark") || str_eq(preset,"build_light") {
        app.dark_mode=str_eq(preset,"build_dark");
        app.zh_locale=true;
        app.show_status_bar=false;
        app.right_sidebar_open=false;
    } else if str_eq(preset, "workspace_dark") {
        // Clean spacious single-pane default!
    } else if str_eq(preset, "workspace_light") {
        app.dark_mode = false;
    } else if str_eq(preset, "zh_dark") {
        app.zh_locale = true;
    } else if str_eq(preset,"new_tab") || str_eq(preset,"tab_search") || str_eq(preset,"tab_actions") {
        app.zh_locale=true;
        app.dark_mode=!str_eq(preset,"tab_search");
        app.right_sidebar_open=false;
        app.reduced_motion=true;
        app.create_tab_group=0;
        picker_open(app,Picker.NewTab);
        if str_eq(preset,"tab_search") {
            while index_step(app) {}
            editor_set(ED_SEARCH,"src/ui/");
            picker_refresh(app);
        }
        app.tab_customize=str_eq(preset,"tab_actions");
    } else if str_eq(preset,"chat_groups") {
        app.sidebar_open = false;
        app.right_sidebar_open = false;
        app.split_layout = SplitLayout.SplitHorizontal;
        let sid = alloc_id(app);
        app.sessions.push(SessionInfo { id: sid, worktree_id: app.active_worktree_id, title: app.put_txt("Review"), .. });
        let _ = set_chat_backend(app,sid,5);
        let _ = ensure_pane_tab(app,1,PaneKind.Chat,"Review",ProviderKind.Ollama,sid,-1);
        begin_model_menu(app);
        app.reduced_motion = true;
    } else if str_eq(preset,"browser") || str_eq(preset,"browser_split") || str_eq(preset,"browser_light") {
        app.zh_locale=true;
        app.dark_mode=!str_eq(preset,"browser_light");
        app.reduced_motion=true;
        app.right_sidebar_open=false;
        app.sidebar_open=app.viewport_w>=1050;
        let _=step_motion(app.motion,build_motion_targets(app,now_ms),now_ms);
        if str_eq(preset,"browser_split") { let _=web_action(app,ACT_BROWSER_RIGHT,now_ms); }
        else { let _=web_new(app,0,"",now_ms); }
    } else if str_eq(preset,"terminal_grid") || str_eq(preset,"terminal_grid_light") || str_eq(preset,"terminal_menu") || str_eq(preset,"terminal_idle") {
        let live=!str_eq(preset,"terminal_idle");
        app.zh_locale=true;
        app.dark_mode=!str_eq(preset,"terminal_grid_light");
        app.sidebar_open=app.viewport_w>=1050;
        app.right_sidebar_open=false;
        app.reduced_motion=true;
        let _=step_motion(app.motion,build_motion_targets(app,now_ms),now_ms);
        let _=new_terminal(app,0,now_ms);
        let tid=app.active_tab_g0;
        let _=shell_command(app,ACT_TERM_RIGHT,now_ms);
        let _=shell_command(app,ACT_TERM_DOWN,now_ms);
        let layout=terminal_layout(app,tid);
        if live {
            let cmds=["pwd; ls -1 src/*.k\r","cd src/kar && pwd && ls -1\r","pwd; git branch --show-current\r"];
            for i in 0..layout.tree.count+1 {
                let _=focus_shell(app,tid,i,now_ms);
                let _=start_terminal(app,layout.keys[i],now_ms);
            }
            for _ in 0..45 {
                let _=poll_terminals(app);
                var ready=true;
                for i in 0..layout.tree.count+1 {
                    let ti=terminal_index(app,layout.keys[i]);
                    if ti>=0 && app.terminals[ti].used==0 { ready=false; }
                }
                if ready { break; }
                sleep_ms(15);
            }
            for i in 0..layout.tree.count+1 {
                let _=focus_shell(app,tid,i,now_ms);
                let _=send_terminal(app,cmds[i]);
            }
            for _ in 0..55 { let _=poll_terminals(app); sleep_ms(15); }
        }
        if str_eq(preset,"terminal_menu") {
            app.context_tab=tid;
            app.context_point=kgpui::Point { if app.sidebar_open { 360 } else { 145 },31 };
        }
    } else if str_eq(preset,"terminal_pair") || str_eq(preset,"terminal_stack") {
        app.sidebar_open = false;
        app.right_sidebar_open = false;
        app.split_layout = if str_eq(preset,"terminal_stack") { SplitLayout.SplitVertical } else { SplitLayout.SplitHorizontal };
        app.active_editor_id = ED_NONE;
        app.reduced_motion = true;
        let sid = active_session_id(app);
        for g in 0..2 {
            let key = ensure_pane_tab(app,g,PaneKind.Terminal,"zsh",ProviderKind.Shell,sid,-1,true);
            let _ = start_terminal(app,key,now_ms);
        }
        for _ in 0..50 {
            let _ = poll_terminals(app);
            if app.terminals.len>=2 && app.terminals[0].used>0 && app.terminals[1].used>0 { break; }
            sleep_ms(15);
        }
        // This CLI screenshot preset runs only read-only inspection commands.
        for g in 0..2 {
            app.focused_group = g;
            let _ = send_terminal(app,if g == 0 { "pwd; git branch --show-current\r" } else { "cd src && pwd && ls -1 *.k\r" });
        }
        app.pty_focused = true;
    } else if str_eq(preset, "split_terminal") {
        app.split_layout = SplitLayout.SplitHorizontal;
        let sid = active_session_id(app);
        let _ = ensure_pane_tab(app, 1, PaneKind.Terminal, str("zsh · ", path_basename(active_worktree_dir(app))), ProviderKind.Shell, sid, -1);
        app.pty_focused = true;
    } else if str_eq(preset, "terminal_live") {
        app.split_layout = SplitLayout.Single;
        let sid = active_session_id(app);
        let _ = ensure_pane_tab(app, 0, PaneKind.Terminal, str("zsh · ", path_basename(active_worktree_dir(app))), ProviderKind.Shell, sid, -1);
        app.pty_focused = true;
        if app.run_shells && start_terminal(app,active_terminal_key(app),now_ms) {
            let _ = send_terminal(app, "echo 'Kwork Pure-K POSIX PTY Live!' && git status -sb\r");
        }
    } else if str_starts_with(preset,"photo_") {
        app.zh_locale=true;
        app.sidebar_open=false;
        app.right_sidebar_open=false;
        app.review.picture_mode=if str_eq(preset,"photo_swipe") { 1 } else if str_eq(preset,"photo_overlay") { 2 } else { 0 };
        let dir=str(active_worktree_dir(app));
        for i in app.diff_files.len {
            let path=str(app.txt(app.diff_files[i].path));
            if !picture_path(path) { continue; }
            if str_eq(preset,"photo_file") { let _=open_document(app,path,0,1,now_ms); }
            else {
                let _=git_load_diff_for_file(app,dir,i);
                let _=ensure_pane_tab(app,0,PaneKind.Diff,path_basename(path),ProviderKind.Anthropic,active_session_id(app),i);
            }
            break;
        }
    } else if str_eq(preset,"review_all") || str_eq(preset,"review_light") || str_eq(preset,"review_split") || str_eq(preset,"review_options") {
        app.zh_locale=true;
        app.dark_mode=!str_eq(preset,"review_light");
        app.sidebar_open=false;
        app.right_sidebar_open=!str_eq(preset,"review_split");
        app.diff_side_by_side=str_eq(preset,"review_split");
        app.review.wrap=true;
        let _=handle_action(app,REVIEW_ALL,now_ms);
        let _=ensure_pane_tab(app,0,PaneKind.Diff,"全部变更",ProviderKind.Anthropic,active_session_id(app),-1);
        let deadline=clock_ns()+5000000000;
        while app.review.owner>=0 && clock_ns()<deadline { let _=poll_review(app); sleep_ms(3); }
        stop_review(app);
        if str_eq(preset,"review_options") { app.review.options=0; }
    } else if str_eq(preset, "diff_notes") || str_eq(preset,"diff_wrap") || str_eq(preset,"review_send") {
        app.review.wrap=str_eq(preset,"diff_wrap");
        app.split_layout = SplitLayout.Single;
        let dir = str(active_worktree_dir(app));
        git_refresh_changes(app, dir);
        var pick_idx: i64 = 0;
        for fi in app.diff_files.len {
            if app.diff_files[fi].additions > 0 && app.diff_files[fi].deletions > 0 {
                pick_idx = fi;
                break;
            }
        }
        if app.diff_files.len > 0 { let _ = git_load_diff_for_file(app, dir, pick_idx); }
        let _ = ensure_pane_tab(app, 0, PaneKind.Diff, "Diff", ProviderKind.Anthropic, active_session_id(app), pick_idx);
        if app.diff_lines.len > 4 {
            var target_ln: i64 = 1;
            for dl in app.diff_lines {
                if dl.kind == DiffLineKind.Added && dl.new_line > 0 {
                    target_ln = dl.new_line;
                    break;
                }
            }
            app.diff_notes.push(DiffNote {
                staged:app.diff_files[pick_idx].staged,owner: app.active_worktree_id, path: app.diff_files[pick_idx].path,
                id: alloc_id(app), file_idx: pick_idx, line_num: target_ln,
                body: app.put_txt("Verify narrow viewport scaling below 900px preserves right-sidebar alignment."),
                sent: !str_eq(preset,"review_send"),
            });
            if str_eq(preset,"review_send") {
                app.zh_locale=true;
                let _=choose_review_recipient(app,-1,now_ms);
            }
        }
    } else if str_eq(preset, "create_modal") {
        app.create_modal_open = true;
        app.create_from_tab = CreateFromTab.Smart;
        editor_set(ED_CREATE_NAME, "Speed up checkout CI");
        editor_set(ED_CREATE_PROMPT, "Add Anthropic & Ollama streaming verification tests");
        app.active_editor_id = ED_CREATE_NAME;
    } else if str_eq(preset,"files_tree") {
        app.right_tab = RightTab.Files;
        toggle_folder(app,"src");
        toggle_folder(app,"src/ui");
        let _ = open_document(app,"src/ui/tab_bar.k",25,5,now_ms);
        app.reduced_motion = true;
    } else if str_eq(preset,"split_files") {
        app.sidebar_open = false;
        app.right_sidebar_open = false;
        app.split_layout = SplitLayout.SplitHorizontal;
        let _ = open_document(app,"src/actions.k",1,1,now_ms);
        let _ = open_document(app,"src/model.k",1,1,now_ms);
        app.focused_group = 1;
        let _ = open_document(app,"src/navigation.k",120,3,now_ms);
        app.reduced_motion = true;
    } else if str_eq(preset,"empty_split") || str_eq(preset,"pane_picker") {
        app.reduced_motion=true;
        app.sidebar_open=false;
        app.right_sidebar_open=false;
        app.split_layout=SplitLayout.SplitHorizontal;
        app.focused_group=1;
        set_active_tab_for_group(app,1,-1);
        app.active_editor_id=ED_NONE;
        if str_eq(preset,"pane_picker") { picker_open(app,Picker.Pane); }
    } else if str_eq(preset,"nested") || str_eq(preset,"nested_light") || str_eq(preset,"nested_menu") || str_eq(preset,"nested_files") {
        app.reduced_motion=true;
        app.sidebar_open=false;
        app.right_sidebar_open=false;
        app.dark_mode=!str_eq(preset,"nested_light");
        var panes=PaneTree { .. };
        let _=append_cut(panes,0,false,0.46);
        let _=append_cut(panes,0,true,0.56);
        let _=append_cut(panes,1,true,0.63);
        store_tree(app,panes);
        app.focused_group=1;
        let _=open_document(app,"src/pane_tree.k",13,1,now_ms);
        app.focused_group=2;
        let _=open_document(app,"src/ui/tab_bar.k",19,3,now_ms);
        app.focused_group=3;
        let _=open_document(app,"src/syntax.k",22,1,now_ms);
        if str_eq(preset,"nested_files") {
            let _=append_cut(panes,3,false,0.47);
            store_tree(app,panes);
            app.focused_group=0;
            let _=open_document(app,"src/preview.k",1,1,now_ms);
            app.focused_group=4;
            let _=open_document(app,"src/find.k",3,1,now_ms);
        }
        if str_eq(preset,"nested_menu") {
            app.create_tab_group=2;
            picker_open(app,Picker.NewTab);
        }
    } else if str_eq(preset,"tab_hint") || str_eq(preset,"tab_menu") {
        app.right_sidebar_open=false;
        app.reduced_motion=true;
        let _=open_document(app,"src/ui/diff_editor_view.k",1,1,now_ms);
        let _=open_document(app,"src/kar/git_workspace.k",1,1,now_ms);
    } else if str_eq(preset,"editor_find") {
        app.right_sidebar_open = false;
        let _ = open_document(app,"src/syntax.k",1,1,now_ms);
        let _ = find_action(app,ACT_FIND_REPLACE,now_ms);
        editor_set(ED_FIND,"Grammar");
        editor_set(ED_REPLACE,"Language");
        refresh_find(app,0);
    } else if str_eq(preset,"editor_settings") {
        app.top_view = TopView.Settings;
        app.settings_section = SettingsSection.Appearance;
    } else if str_eq(preset,"code_light") {
        app.dark_mode = false;
        app.right_tab = RightTab.Files;
        toggle_folder(app,"src");
        let _ = open_document(app,"src/syntax.k",22,1,now_ms);
    } else if str_eq(preset,"editor_jump") {
        let _ = open_document(app, "src/navigation.k", 120, 3, now_ms);
        app.reduced_motion = true;
    } else if str_eq(preset,"composer_long") {
        app.active_editor_id = ED_COMPOSER;
        editor_set(ED_COMPOSER,"请检查以下行为，并给出复现步骤。\n\n1. 通过快捷键切换工作树\n2. 搜索并打开 @src/navigation.k\n3. 保留未提交的编辑\n4. 检查中文输入和撤销\n5. 运行测试");
    } else if str_eq(preset, "quick_open") || str_eq(preset, "jump") {
        picker_open(app, if str_eq(preset, "jump") { Picker.Jump } else { Picker.Files });
        while index_step(app) {}
        if app.picker == Picker.Files { editor_set(ED_SEARCH,"src ui"); }
        picker_refresh(app);
    } else if str_eq(preset, "tasks_dark") {
        app.top_view = TopView.Tasks;
    } else if str_eq(preset, "orca_chat") {
        // Pure visual-verification preset mirroring Orca's readme-hero transcript anatomy (never shown on normal launch!)
        app.right_sidebar_open = false;
        let sid = active_session_id(app);
        app.messages.clear();
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: sid, kar_turn: 1, kind: MsgKind.UserPrompt, provider: ProviderKind.Anthropic,
            title: Span { 0, 0 },
            body: app.put_txt("Verify the pure-K Kar store and update the Metal viewport layout checks."),
            meta: Span { 0, 0 }, delta_add: 0, delta_del: 0, timestamp: app.put_txt("3:01 PM"), expanded: false, approval_cmd: Span { 0, 0 }, approval_state: 0,
        });
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: sid, kar_turn: 1, kind: MsgKind.ReasoningFold, provider: ProviderKind.Anthropic,
            title: app.put_txt("Worked for 4s"),
            body: app.put_txt("Checked src/kar/store.k atomic lock path and src/ui/shell.k card bounds."),
            meta: app.put_txt("4s"), delta_add: 0, delta_del: 0, timestamp: Span { 0, 0 }, expanded: false, approval_cmd: Span { 0, 0 }, approval_state: 0,
        });
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: sid, kar_turn: 1, kind: MsgKind.AssistantText, provider: ProviderKind.Anthropic,
            title: Span { 0, 0 },
            body: app.put_txt("Inspected the Kar store reservation path and shell card seam. Updating the layout tokens and running the pure-K test suites next."),
            meta: Span { 0, 0 }, delta_add: 0, delta_del: 0, timestamp: Span { 0, 0 }, expanded: false, approval_cmd: Span { 0, 0 }, approval_state: 0,
        });
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: sid, kar_turn: 1, kind: MsgKind.ToolRow, provider: ProviderKind.Anthropic,
            title: app.put_txt("Read"), body: app.put_txt("src/ui/shell.k"), meta: Span { 0, 0 },
            delta_add: 0, delta_del: 0, timestamp: Span { 0, 0 }, expanded: false, approval_cmd: Span { 0, 0 }, approval_state: 0,
        });
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: sid, kar_turn: 1, kind: MsgKind.ToolRow, provider: ProviderKind.Anthropic,
            title: app.put_txt("Edited"), body: app.put_txt("src/theme.k"), meta: app.put_txt("+14"),
            delta_add: 14, delta_del: 0, timestamp: Span { 0, 0 }, expanded: false, approval_cmd: Span { 0, 0 }, approval_state: 0,
        });
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: sid, kar_turn: 1, kind: MsgKind.SystemNote, provider: ProviderKind.OpenAI,
            title: app.put_txt("Update from check  motion_ui_gpu_test"),
            body: app.put_txt("The headless Metal checks cover keyboard navigation, split panes and responsive layouts."),
            meta: app.put_txt("3:02 PM"), delta_add: 0, delta_del: 0, timestamp: Span { 0, 0 }, expanded: false, approval_cmd: Span { 0, 0 }, approval_state: 0,
        });
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: sid, kar_turn: 1, kind: MsgKind.AssistantText, provider: ProviderKind.Anthropic,
            title: Span { 0, 0 },
            body: app.put_txt("Everything is verified and green. Ready to bundle and sign /Applications/Kwork.app?"),
            meta: Span { 0, 0 }, delta_add: 0, delta_del: 0, timestamp: app.put_txt("3:02 PM"), expanded: false, approval_cmd: Span { 0, 0 }, approval_state: 0,
        });
    } else if str_eq(preset, "settings_providers") {
        app.top_view = TopView.Settings;
        app.settings_section = SettingsSection.Providers;
        sync_provider_editors(app);
    } else if str_eq(preset, "mobile_dark") {
        app.top_view = TopView.Mobile;
        if !app.companion_running { companion_toggle(app, now_ms); }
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
    if mention_menu.open || composer_menu.open {
        let box=element_rect(tree,COMPOSER_BOX+app.focused_group);
        if box.w>0 && mention_menu.open && mention_menu.anchor!=box { mention_menu.anchor=box; moved=true; }
        if box.w>0 && composer_menu.open && composer_menu.anchor!=box { composer_menu.anchor=box; moved=true; }
    }
    if app.permission_menu_open {
        var r=element_rect(tree,COMPOSER_PLUS+app.focused_group);
        if app.permission_from_plan {
            let tag=element_rect(tree,9621);
            if tag.w>0 { r=tag; }
        }
        if r.w>0 && r!=app.permission_anchor { app.permission_anchor=r; moved=true; }
    }
    if app.model_menu_open {
        let r=element_rect(tree,MODEL_BUTTON+app.focused_group);
        if r.w>0 && r!=app.model_anchor { app.model_anchor=r; moved=true; }
    }
    if sync_grok_pop_anchor(app, tree) { moved=true; }
    moved
}

fn render_kwrok_frame(host: desktop::Host&, tree: kgpui::Tree&, ui_els: kgpui::Elements&,
                      scene: kgpui::Scene&, images: desktop::Images&, book: FontBook&,
                      app: AppState&, seconds: f64, font_scale: i64 = 1) -> bool {
    let fonts = ui_fonts(book, font_scale);
    if app.top_view == TopView.Workspace && !group_visible(compute_effective_layout(app), app.focused_group) {
        app.focused_group = 0;
        if !app.palette_open && !app.create_modal_open && !app.floating_terminal_open {
            let _ = handle_action(app,ACT_FOCUS_GROUP_BASE,app.motion.now_ms);
        }
    }
    if app.review.options>=0 {
        if !group_visible(compute_effective_layout(app),app.review.options) { app.review.options= -1; }
    }
    if app.review.options>=0 {
        let anchor=element_rect(tree,REVIEW_MENU_NODE+app.review.options);
        if anchor.w>0 { app.review.anchor=anchor; }
    }
    if app.create_tab_menu_open {
        let button = element_rect(tree,NEW_TAB_NODE+app.create_tab_group);
        if button.w > 0 { app.tab_menu_anchor = button; }
        if !group_visible(compute_effective_layout(app),app.create_tab_group) {
            picker_close(app);
            restore_workspace_focus(app,app.motion.now_ms);
        }
    }
    if app.model_menu_open && model_owner(app)!=app.model_menu.owner { close_popovers(app); }
    if app.permission_menu_open && model_owner(app)!=app.permission_owner { close_popovers(app); }
    if app.model_menu_open { rebuild_model_rows(app); }
    let _=sync_composer_anchors(app,tree);
    if app.flow.menu!=0 {
        let rect=element_rect(tree,9510+app.flow.menu-FLOW_TARGET);
        if rect.w>0 { app.flow.anchor=rect; }
    }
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
    if app.reset_changes_scroll {
        let _ = app.right_scroll.scroll_to_top(tree);
        let _ = app.page_scroll.scroll_to_top(tree);
        app.reset_changes_scroll = false;
    }
    let rendered=host.render_view(tree,ui_els,fonts) { draft => build_root_ui(draft,app); };
    if !rendered { return false; }
    // During a resize, the previous frame's anchors can be an entire pane
    // away. Only remount if this layout actually moved an open popover.
    if sync_composer_anchors(app,tree) {
        let anchored=host.render_view(tree,ui_els,fonts) { draft => build_root_ui(draft,app); };
        if !anchored { return false; }
    }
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
    reveal_sidebar_worktree(app,tree);
    workspace_reveal(tree);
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
    app.hover_active = update_button_feedback(app,tree,ui_els,host.state);
    let th = active_theme(app.dark_mode);
    let ok_paint = ui_els.paint_elements_with(tree, host.state, scene, host.pixel_scale) { canvas, idx, node =>
        paint_custom_node(app, book, th, canvas, node)
    };
    if !ok_paint { return false; }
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
    if act>=ACT_SET_PERM_BASE && act<ACT_SET_PERM_BASE+3 && !app.permission_menu_open { return false; }
    handle_action(app,act,now)
}
fn active_choice_menu(app:AppState&) -> i64 {
    if jump_active(app) { return JUMP_PANEL; }
    if term_menu.key!=0 { return TERM_MENU_NODE; }
    if grok_pop_open() { return GROK_POP_NODE; }
    if app.file_view.open { return FILE_OVERLAY; }
    if mention_menu.open { return MENTION_MENU; }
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
        !app.create_tab_menu_open && app.context_tab<=0 && app.review.options<0 && !app.floating_terminal_open &&
        app.drag_target==DragTarget.None && app.tab_drag.phase==kgpui::DragPhase.Idle
}
fn desktop_background(tree:kgpui::Tree&,x:f32,y:f32,divider:i64) -> bool {
    var i=tree.targets.len;
    while i>0 {
        i--;
        let t=tree.targets[i];
        if !kgpui::inside(t.bounds,x,y) { continue; }
        return t.enabled && (t.id==divider || t.id==SIDEBAR_ROOT || (t.id>=PANE_NODE && t.id<PANE_NODE+PANE_LIMIT));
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
    y<TABBAR_H || hit_element_bounds(tree,ID_TITLE_DRAG,x,y) ||
        (app.top_view==TopView.Workspace && blank_home(app,compute_effective_layout(app)))
}
fn sidebar_pointer(tree:kgpui::Tree&,hover:i64,x:f32,y:f32) -> bool {
    if tree.contains_target(SIDEBAR_ROOT,hover) { return true; }
    // Disabled history arrows suppress KGPUI hover on their parent.
    hover==0 && (kgpui::inside(element_rect(tree,9630),x,y) || kgpui::inside(element_rect(tree,9631),x,y))
}
fn transparent_sidebar_tool(tree:kgpui::Tree&,els:kgpui::Elements&,id:i64) -> bool {
    if id<SIDEBAR_TOOLS+10 || id>SIDEBAR_TOOLS+14 { return false; }
    let index=tree.ids.get(id);
    guard index else { return false; }
    els.records[index].element.alpha<=0.01
}
struct AxBinding { id:i64, action:i64 }
fn published_press(actions:const AxBinding[:],id:i64,action:i64) -> bool {
    for a in actions { if a.id==id { return a.action==action; } }
    false
}

fn handle_shortcuts_and_events(app: AppState&, host: desktop::Host&, tree: kgpui::Tree&,
                               events: const gfx::Event[:], had_action_click: bool, now_ms: i64) -> bool {
    if app.remove_target>=0 {
        for e in events {
            if e.kind==gfx::EVENT_KEY && e.down && e.scancode==gfx::scancode("Escape") { return handle_action(app,TREE_CANCEL_REMOVE,now_ms); }
        }
        return false;
    }
    if app.create_modal_open { return tree_dialog_events(app,tree,events,now_ms); }
    if jump_active(app) { return jump_events(app,tree,events,now_ms); }
    if grok_pop_open() { return workspace_menu_events(app,tree,events,now_ms); }
    if app.file_view.open { return attachment_events(app,tree,events,now_ms); }
    if mention_menu.open { return mention_events(app,tree,events,now_ms); }
    if composer_menu.open { return composer_menu_events(app,tree,events,now_ms); }
    if app.model_menu_open || app.permission_menu_open { return menu_events(app,tree,events,now_ms); }
    for e in events { if talk_key(app,e,now_ms) { return true; } }
    if talk.settings || talk_input_locked() { return false; }
    var dirty = false;
    if app.top_view==TopView.Automations && !app.palette_open {
        if app.flow.editing { return flow_events(app,tree,events,now_ms); }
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
        let send_to_pty = app.pty_focused && active_pane_is_terminal(app) && !app.create_modal_open && !app.palette_open;
        if app.palette_open && app.tab_customize && e.kind==gfx::EVENT_TEXT { continue; }
        if e.kind==gfx::EVENT_MOUSE_BUTTON && e.button==gfx::MOUSE_RIGHT && e.down {
            if chat_context(app,tree,e.x,e.y,now_ms) || attachment_context(app,tree,e.x,e.y,now_ms) ||
               open_tab_context(app,tree,e.x,e.y) { dirty=true; }
            continue;
        }
        if app.context_tab>0 || app.review.options>=0 {
            if e.kind==gfx::EVENT_FOCUS_LOST || (e.kind==gfx::EVENT_KEY && e.down) {
                close_popovers(app);
                dirty=true;
            }
            continue;
        }
        if e.kind==gfx::EVENT_TEXT && (e.codepoint==99 || e.codepoint==67) && app.active_editor_id==ED_NONE &&
           !app.create_modal_open && !app.palette_open && !app.floating_terminal_open && app.top_view==TopView.Workspace &&
           app.diff_annotating_line<0 && app.review.cursor>=0 && app.review.cursor<app.diff_lines.len {
            let ti=find_tab_idx(app,active_tab_id_for_group(app,app.focused_group));
            if ti>=0 && app.tabs[ti].kind==PaneKind.Diff {
                if start_review_note(app,app.diff_lines[app.review.cursor]) { dirty=true; }
                continue;
            }
        }
        if e.kind==gfx::EVENT_TEXT && e.codepoint==47 && app.top_view==TopView.Workspace &&
           !app.create_modal_open && !app.palette_open && !app.floating_terminal_open &&
           app.active_editor_id==ED_NONE && active_tab_id_for_group(app,app.focused_group)<0 {
            let _=handle_action(app,ACT_SEARCH_PANE+app.focused_group,now_ms);
            dirty=true;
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
        if app.palette_open && e.kind == gfx::EVENT_MOUSE_WHEEL && e.y != 0 {
            picker_move(app, if e.y > 0 { -1 } else { 1 });
            dirty = true;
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
                } else if divider_hit(app,tree,ID_DIV_LEFT,e.x,e.y) {
                    app.drag_target = DragTarget.LeftSidebar;
                    app.drag_start_x = e.x;
                    app.drag_start_val = app.sidebar_width;
                    dirty = true;
                } else if divider_hit(app,tree,ID_DIV_RIGHT,e.x,e.y) {
                    app.drag_target = DragTarget.RightSidebar;
                    app.drag_start_x = e.x;
                    app.drag_start_val = app.right_sidebar_width;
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
                if app.drag_target!=DragTarget.Picture { let _ = save_default_state(app); }
                app.drag_target = DragTarget.None;
                dirty = true;
            }
        } else if e.kind == gfx::EVENT_MOUSE_MOTION && app.drag_target != DragTarget.None {
            let dx = e.x - app.drag_start_x;
            let dy = e.y - app.drag_start_y;
            if app.drag_target == DragTarget.LeftSidebar {
                app.sidebar_width = clamp(app.drag_start_val + dx, 190.0, 400.0);
                dirty = true;
            } else if app.drag_target == DragTarget.RightSidebar {
                app.right_sidebar_width = clamp(app.drag_start_val - dx, 230.0, 460.0);
                dirty = true;
            } else if app.drag_target==DragTarget.Picture {
                scrub_picture(app,e.x);
                dirty=true;
            } else if app.drag_target==DragTarget.ReviewTree {
                app.review.tree_width=clamp(app.drag_start_val+dx,150.0,400.0);
                dirty=true;
            } else if app.drag_target==DragTarget.PaneCut {
                resize_cut(app,dx,dy); dirty=true;
            } else if app.drag_target==DragTarget.TerminalCut {
                resize_shell(app,dx,dy); dirty=true;
            }
        } else if e.kind == gfx::EVENT_KEY && e.down {
            let cmd = (e.mods & gfx::MOD_GUI) != 0;
            let ctrl = (e.mods & gfx::MOD_CTRL) != 0;
            let alt = (e.mods & gfx::MOD_ALT) != 0;
            let sc = e.scancode;

            if !app.palette_open && !app.create_modal_open && !app.floating_terminal_open && app.top_view==TopView.Workspace && !cmd && !ctrl && !alt {
                let ti=find_tab_idx(app,active_tab_id_for_group(app,app.focused_group));
                if ti>=0 && app.tabs[ti].kind==PaneKind.Chat && app.active_editor_id==ED_COMPOSER &&
                   !ed_composer.composing && !e.repeat && ed_composer.text.len==0 && text_events.len==0 &&
                   sc==gfx::scancode("Backspace") {
                    let si=find_session_idx(app,app.composer_session);
                    if si>=0 && app.sessions[si].multitask {
                        if handle_action(app,ACT_TASK_EXIT,now_ms) { dirty=true; }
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
                if ti>=0 && app.tabs[ti].kind==PaneKind.Diff {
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
            if ctrl && !cmd && !alt && (e.mods & gfx::MOD_SHIFT)==0 && !send_to_pty &&
               app.top_view==TopView.Workspace && !app.create_modal_open && !app.floating_terminal_open &&
               (!app.palette_open || app.picker==Picker.NewTab) {
                var slot:i64 = -1;
                for n in 0..5 {
                    if app.tab_keys[n]>0 && sc==gfx::scancode(str(app.tab_keys[n])) { slot=n; break; }
                }
                if slot>=0 {
                    if !app.palette_open { app.create_tab_group=app.focused_group; }
                    if handle_action(app,ACT_CREATE_TAB_KIND_BASE+slot,now_ms) { dirty=true; }
                    continue;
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
                if !app.palette_open && task_owner(app)>=0 && task_review_open(app,app.composer_session) {
                    if multitask_action(app,ACT_TASK_EDIT,now_ms) { dirty=true; }
                    continue;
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
            if cmd && !ctrl && sc==gfx::scancode("T") {
                let next=if alt { ACT_NEW_KAR_SESSION } else if (e.mods & gfx::MOD_SHIFT)!=0 { ACT_WEB_REOPEN } else { ACT_WEB_NEW_TAB };
                if handle_action(app,next,now_ms) { dirty=true; }
                continue;
            }
            if cmd && !alt && !ctrl && sc==gfx::scancode("W") {
                if handle_action(app,ACT_CLOSE_CURRENT_TAB,now_ms) { dirty=true; }
                continue;
            }
            if cmd && !alt && !ctrl && sc==gfx::scancode("D") && active_terminal_key(app)>0 {
                if handle_action(app,if (e.mods & gfx::MOD_SHIFT)!=0 { ACT_TERM_DOWN } else { ACT_TERM_RIGHT },now_ms) { dirty=true; }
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
            if cmd && sc == gfx::scancode("N") {
                if handle_action(app, ACT_OPEN_CREATE_MODAL, now_ms) { dirty = true; }
                continue;
            }
            if cmd && sc == gfx::scancode("S") && app.active_editor_id == ED_CODE {
                if handle_action(app, ACT_SAVE_CODE_FILE, now_ms) { dirty = true; }
                continue;
            }
            if cmd && !alt && !ctrl && (sc==gfx::scancode("L") || sc==gfx::scancode("R") || sc==gfx::scancode("[") || sc==gfx::scancode("]")) {
                let a=if sc==gfx::scancode("L") { ACT_WEB_LOCATION } else if sc==gfx::scancode("[") { ACT_WEB_BACK }
                    else if sc==gfx::scancode("]") { ACT_WEB_FORWARD } else if (e.mods & gfx::MOD_SHIFT)!=0 { ACT_WEB_HARD } else { ACT_WEB_RELOAD };
                if handle_action(app,a,now_ms) { dirty=true; }
                continue;
            }
            if cmd && sc == gfx::scancode("B") {
                let act = if alt { ACT_BROWSER_RIGHT } else if (e.mods & gfx::MOD_SHIFT)!=0 { ACT_TOGGLE_RIGHT } else { ACT_TOGGLE_SIDEBAR };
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
            if cmd && sc==gfx::scancode("5") { if handle_action(app,ACT_RESTORE_NESTED,now_ms) { dirty=true; } continue; }
            if cmd && sc == gfx::scancode("1") { if handle_action(app, ACT_SPLIT_SINGLE, now_ms) { dirty = true; } continue; }
            if cmd && sc == gfx::scancode("2") { if handle_action(app, ACT_SPLIT_H, now_ms) { dirty = true; } continue; }
            if cmd && sc == gfx::scancode("3") { if handle_action(app, ACT_SPLIT_V, now_ms) { dirty = true; } continue; }
            if cmd && sc == gfx::scancode("4") { if handle_action(app, ACT_SPLIT_TRIPLE, now_ms) { dirty = true; } continue; }

            if !send_to_pty && cmd && !alt && (e.mods & gfx::MOD_SHIFT)==0 && sc==gfx::scancode("V") &&
               app.active_editor_id==ED_COMPOSER && (e.repeat || file_paste(app,now_ms)) {
                dirty=true;
                continue;
            }
            // Direct interactive PTY keystroke forwarding!
            if send_to_pty && cmd && sc == gfx::scancode("V") {
                var pasted: u8[>..] = [];
                if desktop::exchange_clipboard(false,pasted) {
                    var single = true;
                    for b in pasted { if b < 32 || b == 127 { single = false; break; } }
                    if single { let _ = send_terminal(app,pasted); }
                    else { show_toast(app,tr(app.zh_locale,"请在命令栏中检查多行文本","Review multiline text in the command field"),true,now_ms); }
                    dirty = true;
                }
                continue;
            }
            if send_to_pty && !cmd {
                if ctrl && sc == gfx::scancode("C") { let _ = send_terminal(app, "\x03"); dirty = true; continue; }
                if ctrl && sc == gfx::scancode("D") { let _ = send_terminal(app, "\x04"); dirty = true; continue; }
                if ctrl && sc == gfx::scancode("L") { let _ = send_terminal(app, "\x0c"); dirty = true; continue; }
                if sc == gfx::scancode("Return") { let _ = send_terminal(app, "\r"); dirty = true; continue; }
                if sc == gfx::scancode("Backspace") { let _ = send_terminal(app, "\x7f"); dirty = true; continue; }
                if sc == gfx::scancode("Tab") { let _ = send_terminal(app, "\t"); dirty = true; continue; }
                if sc == gfx::scancode("Up") { let _ = send_terminal(app, "\x1b[A"); dirty = true; continue; }
                if sc == gfx::scancode("Down") { let _ = send_terminal(app, "\x1b[B"); dirty = true; continue; }
                if sc == gfx::scancode("Right") { let _ = send_terminal(app, "\x1b[C"); dirty = true; continue; }
                if sc == gfx::scancode("Left") { let _ = send_terminal(app, "\x1b[D"); dirty = true; continue; }
                continue;
            }

            // Command Palette Up/Down keyboard navigation
            if app.palette_open && app.tab_customize {
                if sc==gfx::scancode("Return") { let _=handle_action(app,ACT_TAB_CUSTOMIZE,now_ms); dirty=true; }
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
                if app.active_editor_id == ED_CODE && app.editor_doc >= 0 && !ed_code.composing && !cmd && !ctrl {
                    if text_events.len>0 {
                        if editor_edit_events(ED_CODE,text_events) { code_changed(app); }
                        text_events.clear();
                    }
                    if ed_code.insert_text(if app.documents[app.editor_doc].crlf { "\r\n" } else { "\n" }) { code_changed(app); dirty = true; }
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
                    if handle_action(app, ACT_RUN_TERM, now_ms) { dirty = true; }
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
                if app.active_editor_id == ED_COMMIT {
                    if handle_action(app, ACT_GIT_COMMIT, now_ms) { dirty = true; }
                    continue;
                }
            }
            text_events.push(e);
        } else if e.kind == gfx::EVENT_TEXT {
            if send_to_pty {
                let cp = e.codepoint;
                if cp > 0 && cp <= 0x10ffff && !(cp >= 0xd800 && cp <= 0xdfff) {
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
    if app.active_editor_id > 0 && text_events.len > 0 {
        if editor_edit_events(app.active_editor_id, text_events) {
            if app.active_editor_id == ED_CODE { code_changed(app); }
            if app.active_editor_id == ED_COMPOSER && !ed_composer.composing {
                for e in text_events {
                    if e.kind == gfx::EVENT_TEXT && e.codepoint == 64 {
                        let _=mention_show(app,now_ms);
                        break;
                    }
                }
            }
            if app.active_editor_id == ED_SEARCH && app.palette_open { picker_refresh(app); }
            dirty = true;
        }
    }
    dirty
}

fn run_headless_screenshot(preset: const u8[:], out_path: const u8[:], w: i64 = 1440, h: i64 = 900) -> i32 {
    var host = desktop::Host { .. };
    var images = desktop::Images { .. };
    if !host.open("Kwork Screenshot", w, h, true) {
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
    init_motion(app.motion, app.sidebar_open, app.sidebar_width, app.right_sidebar_open, app.right_sidebar_width);
    apply_scene_preset(app, preset, 1000);
    let deadline=clock_ns()+15000000000;
    let _=poll_pictures(app,images);
    while app.picture_job.key!=0 && clock_ns()<deadline { sleep_ms(4); let _=poll_pictures(app,images); }
    if str_eq(preset,"editor_conflict") {
        // Screenshot-only unsaved buffer, compared against the real file.
        app.auto_save = false;
        app.sidebar_open = false;
        app.right_sidebar_open = false;
        app.zh_locale = true;
        let _ = open_document(app,"src/syntax.k",10,1,1000);
        if app.editor_doc < 0 { return 1; }
        let _ = ed_code.insert_text("let SYN_LITERAL: u8 = 8;\n");
        code_changed(app);
        app.documents[app.editor_doc].state = DiskState.Conflict;
        replace_bytes(app.documents[app.editor_doc].disk,app.editor_original);
        let _ = disk_action(app,ACT_COMPARE_DISK,1000);
    }
    if str_eq(preset,"terminal_pair") || str_eq(preset,"terminal_stack") {
        for _ in 0..60 { let _ = poll_terminals(app); sleep_ms(15); }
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
        if !render_kwrok_frame(host, tree, ui_els, scene, images, book, app, 0.25 * f) {
            out_line("error: render_kwrok_frame failed");
            return 1;
        }
        let _ = reveal_document(app,tree);
        if str_eq(preset,"tab_hint") || str_eq(preset,"tab_menu") {
            for tab in app.tabs {
                if tab.kind==PaneKind.Editor && tab.id!=app.active_tab_g0 && tab.worktree_id==app.active_worktree_id {
                    let rect=element_rect(tree,TAB_NODE+tab.id);
                    if rect.w>0 {
                        if str_eq(preset,"tab_menu") { let _=open_tab_context(app,tree,rect.x+16,rect.y+22); }
                        else { let _=step_tab_hint(app,tree,rect.x+8,rect.y+8,1000+f*500,false); }
                        break;
                    }
                }
            }
        }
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
    if !host.open("Kwork Smoke", w, h, true) {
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
    init_motion(app.motion, app.sidebar_open, app.sidebar_width, app.right_sidebar_open, app.right_sidebar_width);

    var tree = kgpui::Tree { .. };
    var ui_els = kgpui::Elements { .. };
    var scene = kgpui::Scene { .. };
    let fonts = ui_fonts(book);
    let _ = host.render_view(tree, ui_els, fonts) { draft => build_root_ui(draft, app); };

    let scenes = ["workspace_dark", "split_terminal", "diff_notes", "create_modal", "settings_providers", "mobile_dark", "workspace_light", "zh_dark", "quick_open", "jump", "composer_long", "split_files", "files_tree", "code_light", "editor_find", "editor_settings", "nested", "nested_light", "nested_menu", "empty_split", "pane_picker", "terminal_idle", "browser", "browser_split", "new_tab", "tab_search", "tab_actions", "review_all", "review_split", "review_options", "review_send"];
    var dark_sum: i64 = 0;
    var light_sum: i64 = 0;
    var sem = kgpui::Semantics { .. };

    for s in scenes {
        apply_scene_preset(app, s, 2000);
        if !host.begin_frame(tree, []) { out_line(str("FAIL: begin_frame on ", s)); return 1; }
        if !render_kwrok_frame(host, tree, ui_els, scene, images, book, app, 0.5) {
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
        if str_eq(s, "workspace_dark") { dark_sum = sum; }
        if str_eq(s, "workspace_light") { light_sum = sum; }
        out_line(str("PASS smoke [", s, "]: ", ui_els.records.len, " elements, ", sem.nodes.len, " ax_nodes, luma_sample=", sum));
    }

    // Verify zero frame failures across RightTab.Files (with directories!), Search, Ports, Split Diff, Code Editor, Tasks, Automations, Worktrees, Popovers & Palette!
    apply_scene_preset(app, "workspace_dark", 3000);
    let extra_acts = [
        ACT_RIGHT_TAB_BASE + 1, // Files (tests directory rows!)
        ACT_RIGHT_TAB_BASE + 2, // Search
        ACT_RIGHT_TAB_BASE + 3, // Ports
        ACT_RIGHT_TAB_BASE + 0, // Changes
        ACT_CREATE_TAB_KIND_BASE + 2, // Diff
        ACT_DIFF_TOGGLE_MODE,   // Side-by-Side Split Diff!
        ACT_CREATE_TAB_KIND_BASE + 3, // file picker
        ACT_CLOSE_MODALS,
        ACT_SELECT_SESS_BASE+active_session_id(app),
        ACT_TOGGLE_PERM_MENU,   // Permission popover
        ACT_TOGGLE_MODEL_MENU,  // Model popover
        ACT_OPEN_PALETTE,       // Command palette
        ACT_CLOSE_MODALS,
        ACT_NAV_TASKS,
        ACT_TASK_SECTION,
        ACT_TASK_SECTION + 2,
        ACT_TASK_SECTION + 1,
        ACT_NAV_AUTOMATIONS,
        ACT_NAV_WORKTREES,
        ACT_NAV_WORKSPACE,
    ];
    for act in extra_acts {
        if !handle_action(app, act, 3100) { out_line(str("FAIL ignored action ",act)); return 1; }
        if (act == ACT_TOGGLE_PERM_MENU && !app.permission_menu_open) ||
           (act == ACT_TOGGLE_MODEL_MENU && !app.model_menu_open) ||
           (act == ACT_NAV_TASKS && app.top_view != TopView.Tasks) ||
           (act >= ACT_TASK_SECTION && act < ACT_TASK_SECTION+3 && app.task_section != act-ACT_TASK_SECTION) ||
           (act == ACT_NAV_AUTOMATIONS && app.top_view != TopView.Automations) ||
           (act == ACT_NAV_WORKTREES && app.top_view != TopView.Worktrees) ||
           (act == ACT_OPEN_PALETTE && !app.palette_open) {
            out_line(str("FAIL unexpected state after action ",act)); return 1;
        }
        var tgt = build_motion_targets(app, 3200);
        tgt.reduced_motion = true;
        let _ = step_motion(app.motion, tgt, 3200);
        if !host.begin_frame(tree, []) { out_line(str("FAIL: begin_frame on extra act ", act)); return 1; }
        if !render_kwrok_frame(host, tree, ui_els, scene, images, book, app, 0.75) {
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
        for _ in 0..3 {
            if !host.begin_frame(tree,[]) || !render_kwrok_frame(host,tree,ui_els,scene,images,book,app,0.85) { return 1; }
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
        if !host.begin_frame(tree,[]) || !render_kwrok_frame(host,tree,ui_els,scene,images,book,app,0.90) { return 1; }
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
    if !live_host.open("Kwork", init_w, init_h, false) {
        out_line("error: failed to open Kwork Metal window");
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
    if !load_default_state(live_app) {
        live_app.right_sidebar_open=false;
        live_app.show_status_bar=false;
        live_app.zh_locale=true;
    }

    // Configure true native macOS unified borderless titlebar + NSAppearance + minimum size!
    live_app.native_titlebar_active = macos_configure_native_window(live_app.dark_mode);
    if live_app.native_titlebar_active { align_window_buttons(); }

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
    var published_actions:AxBinding[>..<]=[];

    live_app.web_enabled=true;
    defer release_web(live_app);
    defer release_pictures(live_app);
    defer release_attachments(live_app);
    defer file_drop_release();
    live_app.run_shells = true;
    defer close_terminals(live_app);
    defer release_documents(live_app);
    defer stop_checkouts(live_app);
    defer cancel_git_monitor(live_app);
    defer stop_review(live_app);
    defer talk_release();
    hydrate_real_workspace(live_app, 0, true);
    if init_preset.len==0 { let _=load_automations(live_app,kwrok_projects_path_sibling("automations.json")); }
    if init_preset.len > 0 {
        apply_scene_preset(live_app, init_preset, 0);
        macos_sync_appearance(live_app.dark_mode);
    }
    init_motion(live_app.motion, live_app.sidebar_open, live_app.sidebar_width, live_app.right_sidebar_open, live_app.right_sidebar_width);
    var initial_motion = build_motion_targets(live_app,0);
    initial_motion.reduced_motion = true;
    let _ = step_motion(live_app.motion,initial_motion,0);

    let fonts0 = ui_fonts(live_book, live_font_scale);
    let _ = live_host.render_view(live_tree, live_ui_els, fonts0) { draft => build_root_ui(draft, live_app); };

    // Install SDL3 real-time live-resize watcher so window edge-dragging paints Metal at 60/120fps!
    let main_thread_sym = sdl::symbol("SDL_IsMainThread");
    live_resize_window=sdl::single_window();
    live_resize_cocoa=sdl::cocoa_window();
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
    var last_msg_count: i64 = live_app.messages.len;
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
        // Drain native macOS Menu Bar actions
        var native_paste=false;
        menu_acts.clear();
        if menu_host.drain(menu_acts) > 0 {
            for act in menu_acts {
                if act==ACT_MENU_PASTE { native_paste=true; continue; }
                if ui_action(live_app, act, now_ms) { need_rebuild = true; }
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
                let nid = req.target.id;
                match req.kind {
                    Press => {
                        let act = live_ui_els.element_action(live_tree, nid);
                        if act>0 && published_press(published_actions,nid,act) {
                            if ui_action(live_app,act,now_ms) { need_rebuild=true; }
                        }
                    },
                    Focus => {
                        if nid >= 9201 && nid <= 9200+ED_TERM_FIND {
                            if !tree_field_visible(live_app,nid-9200) || live_app.remove_target>=0 || live_app.permission_menu_open || (live_app.model_menu_open!=(nid==9217)) { continue; }
                            live_app.active_editor_id = nid - 9200;
                            live_app.pty_focused = false;
                        }
                        live_host.state.focus = nid;
                        need_rebuild = true;
                    },
                    Value => {
                        if nid >= 9201 && nid <= 9200+ED_TERM_FIND && req.start >= 0 && req.end >= req.start && req.end <= ax_bytes.len {
                            let ed_id = nid - 9200;
                            let val = ax_bytes[req.start..req.end];
                            if !tree_field_visible(live_app,ed_id) || live_app.remove_target>=0 || live_app.permission_menu_open || (live_app.model_menu_open!=(ed_id==ED_MODEL_FILTER)) { continue; }
                            editor_set(ed_id, val);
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
        if ime_ok && ime.collect(raw_events) {
            active_events.append(ime.events);
        } else {
            active_events.append(raw_events);
        }

        if native_paste && !live_app.file_view.open {
            for e in active_events {
                if e.kind==gfx::EVENT_KEY && e.down && e.scancode==gfx::scancode("V") && (e.mods & gfx::MOD_GUI)!=0 { native_paste=false; }
            }
            if native_paste { active_events.push(gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("V") as i32,mods:gfx::MOD_GUI,down:true,..}); }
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
        let choice=active_choice_menu(live_app);
        if choice!=0 {
            // The menu owns key navigation and wheel input. Do not also
            // activate the previously focused control or scroll the page.
            var pointer_events:gfx::Event[>..<]=[];
            for e in active_events {
                if e.kind!=gfx::EVENT_KEY && e.kind!=gfx::EVENT_TEXT && (e.kind!=gfx::EVENT_MOUSE_WHEEL || choice==FILE_OVERLAY) { pointer_events.push(e); }
            }
            let _=live_host.route_frame(live_tree,[],pointer_events);
        } else if inline_runs.len>0 && active_events.len>0 {
            var routed:gfx::Event[>..<]=[];
            for e in active_events { if !inline_route(live_app,e) { routed.push(e); } }
            let _=live_host.route_frame(live_tree,[],routed);
        } else { let _=live_host.route_frame(live_tree,[],active_events); }
        // A press on a still transparent tool must not activate on release
        // as the hover animation catches up. Keyboard and AX stay available.
        if transparent_sidebar_tool(live_tree,live_ui_els,live_host.state.capture) { live_host.state.capture=0; }
        if live_host.state.hover != prev_hover || live_host.state.capture != prev_cap { need_rebuild = true; }

        live_app.review.open_line=false;
        if review_range_events(live_app,live_tree,active_events,now_ms) { need_rebuild=true; }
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
            if !live_host.state.keyboard && transparent_sidebar_tool(live_tree,live_ui_els,id) { continue; }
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
        let focused=gfx::focused();
        if live_app.window_focused!=focused { live_app.window_focused=focused; need_rebuild=true; place_buttons=true; }
        var dismiss_hint=live_host.state.capture>0 || !focused;
        for event in active_events {
            if event.kind==gfx::EVENT_KEY || event.kind==gfx::EVENT_MOUSE_BUTTON || event.kind==gfx::EVENT_FOCUS_LOST { dismiss_hint=true; }
        }
        if step_tab_hint(live_app,live_tree,live_host.pointer.x,live_host.pointer.y,now_ms,dismiss_hint,live_host.state.hover,live_ui_els.element_action(live_tree,live_host.state.hover)) { need_rebuild=true; }
        if live_app.palette_open && (live_app.picker == Picker.NewTab || live_app.picker == Picker.Pane || live_app.picker == Picker.Files || live_app.picker == Picker.Mention || live_app.picker == Picker.All) && index_step(live_app) {
            picker_refresh(live_app, live_app.pick_moved);
            need_rebuild = true;
        }
        // Real non-blocking POSIX PTY + Streaming AI + Companion polling!
        if web_drain(live_app,live_images) { need_rebuild=true; }
        if poll_workspace(live_app,now_ms) { need_rebuild = true; }
        var lost_focus = false;
        for e in active_events { if e.kind == gfx::EVENT_FOCUS_LOST { lost_focus = true; } }
        if autosave_documents(live_app,now_ms,lost_focus) { need_rebuild = true; }
        if poll_git_refresh(live_app,now_ms) { need_rebuild=true; }
        if poll_review(live_app) { need_rebuild=true; }
        if poll_pictures(live_app,live_images) { need_rebuild=true; }
        if attachment_poll(live_app,live_images,now_ms) { need_rebuild=true; }
        if file_drop_tick(live_app,live_tree,now_ms) { need_rebuild=true; }
        if inline_hover(live_app,live_tree,live_host.pointer.x,live_host.pointer.y,now_ms) { need_rebuild=true; }
        if attachment_tick(live_app,live_tree,live_host.pointer.x,live_host.pointer.y,live_host.state.focus,now_ms) { need_rebuild=true; }
        if mention_tick(live_app,now_ms) { need_rebuild=true; }
        if poll_checkouts(live_app,now_ms) { need_rebuild=true; }
        let pty_dirty = poll_terminals(live_app);
        let ai_dirty = poll_ai_stream(live_app, now_ms);
        if poll_automations(live_app,now_ms,time_ns()/1000000000) { need_rebuild=true; }
        if pty_dirty || ai_dirty { need_rebuild = true; }
        companion_poll_once(live_app);

        // Only follow a stream in its own pane, and respect scrolling back.
        var follow_mask: i64 = 0;
        if ai_dirty || live_app.messages.len > last_msg_count {
            for g in 0..PANE_LIMIT {
                let ti = find_tab_idx(live_app,active_tab_id_for_group(live_app,g));
                if ti < 0 || live_app.tabs[ti].kind != PaneKind.Chat { continue; }
                let sid = live_app.tabs[ti].session_id;
                let si = find_session_idx(live_app,sid);
                let sc = scroll_handle_for_group(live_app,g);
                if si >= 0 && live_app.sessions[si].new_output && sc.is_scrolled_to_end(live_tree,4.0) { follow_mask |= 1 << g; }
                for mi in last_msg_count..live_app.messages.len {
                    let m = live_app.messages[mi];
                    if m.session_id == sid && m.kind != MsgKind.ReasoningFold { follow_mask |= 1 << g; }
                }
            }
            for si in live_app.sessions.len { live_app.sessions[si].new_output = false; }
        }
        last_msg_count = live_app.messages.len;

        let hot_chat=if focused && choice==0 { sidebar_session_at(live_tree,live_host.state.hover) } else { -1 };
        if live_app.sidebar_hover_session!=hot_chat { live_app.sidebar_hover_session=hot_chat; need_rebuild=true; }
        let tools=focused && (sidebar_pointer(live_tree,live_host.state.hover,live_host.pointer.x,live_host.pointer.y) ||
            (live_host.state.keyboard && (live_tree.contains_target(PROJECT_TOOLS,live_host.state.focus) ||
            live_tree.contains_target(SIDEBAR_FOOT_TOOLS,live_host.state.focus))));
        let old_tools=live_app.motion.project_tools.strength;
        if button_sample(live_app.motion.project_tools,tools,now_ms,live_app.reduced_motion) ||
            old_tools!=live_app.motion.project_tools.strength { need_rebuild=true; }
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
        if composer_menu_tick(live_app,now_ms) { need_rebuild=true; }
        if grok_pop_tick(live_app,now_ms) { need_rebuild=true; }
        if spring_active || was_moving { need_rebuild = true; }

        let fonts = ui_fonts(live_book, live_font_scale);
        let just_rebuilt = need_rebuild;
        var ok_frame = false;
        live_resize_drawing=true;
        if need_rebuild {
            let before_lines=composer_lines();
            ok_frame = render_kwrok_frame(live_host, live_tree, live_ui_els, live_scene, live_images, live_book, live_app, seconds, live_font_scale);
            need_rebuild = ok_frame && (before_lines!=composer_lines() || reveal_document(live_app,live_tree) || live_app.terminal_relayout || live_app.preview_relayout);
            if follow_mask != 0 && ok_frame {
                for g in 0..PANE_LIMIT {
                    let sc = scroll_handle_for_group(live_app,g);
                    if (follow_mask & (1 << g)) != 0 && sc.scroll_to_bottom(live_tree) { need_rebuild = true; }
                }
            }
            if ok_frame { ax_dirty = true; }
        } else {
            let th = active_theme(live_app.dark_mode);
            if live_app.hover_active { live_app.hover_active = update_button_feedback(live_app,live_tree,live_ui_els,live_host.state,false); }
            let ok_paint = live_ui_els.paint_elements_with(live_tree, live_host.state, live_scene, live_host.pixel_scale) { canvas, idx, node =>
                paint_custom_node(live_app, live_book, th, canvas, node)
            };
            if ok_paint { ok_frame = live_host.finish_frame(live_scene, live_images, seconds, fonts); }
        }
        if !ok_frame {
            let _ = live_host.finish_frame(live_scene, live_images, seconds, fonts);
        }

        live_resize_drawing=false;
        if ime_ok && just_rebuilt && live_app.active_editor_id==ED_COMPOSER && composer_ime_rect.h>0 &&
           element_rect(live_tree,9200+ED_COMPOSER).h>0 {
            let _=ime.position_area(live_host.viewport,composer_ime_rect);
        }
        // Publish crisp macOS Accessibility snapshot once layout settles (or immediately on non-animated changes)!
        if ax_dirty && ((!spring_active && (!live_app.file_view.open || live_app.file_view.motion.value>=0.99) &&
            (!grok_pop_open() || grok_pop.motion.value>=0.99) && (!mention_menu.open || mention_menu.motion.value>=0.99) &&
            (!composer_menu.open || composer_menu.motion.value>=0.99) && (!talk.settings || talk.options.value>=0.99)) || ax_host.root==0) {
            if live_app.active_editor_id > 0 { live_host.state.focus = 9200 + live_app.active_editor_id; }
            if live_ui_els.describe_elements(live_tree, live_host.state, ax_sem) {
                ax_dirty = !ax_host.install(ax_sem, kgpui::Rect { 0, 0, live_app.viewport_w, live_app.viewport_h });
                if !ax_dirty {
                    published_actions.clear();
                    for node in ax_sem.nodes {
                        let act=live_ui_els.element_action(live_tree,node.id);
                        if act>0 { published_actions.push(AxBinding {node.id,act}); }
                    }
                }
            } else { ax_dirty=false; }
        }

        if !just_rebuilt && !need_rebuild && !live_app.hover_active && !spring_active && !pty_dirty && !ai_dirty && !resized && !had_ax && active_events.len == 0 {
            macos_idle_pump_runloop(0.014);
        }
    }

    let _ = autosave_documents(live_app,live_app.motion.now_ms,true);
    while live_app.streams.len > 0 { stop_live_ai_stream(live_app,live_app.streams[0].session_id,(clock_ns()-live_t0)/1000000); }
    stop_automations(live_app);
    if init_preset.len == 0 { let _ = save_default_state(live_app); }
    if live_app.companion_running { companion_toggle(live_app, 0); }
    0
}
