namespace kwrok;
import kgpui;
import math;
import std;

// Pane and divider geometry is shared by hit testing, painting and native views.
struct EffectiveLayout {
    left_w: f32,
    right_w: f32,
    center_w: f32,
    split: SplitLayout,
    groups: i64,
    compact: bool,
    traffic_in_sidebar: bool,
    traffic_in_center: bool,
}

fn compute_effective_layout(app: AppState&) -> EffectiveLayout {
    let vw = max(320.0, app.viewport_w);
    let compact = vw < 980.0;

    // Sidebar springs are controlled by explicit toggles. A window resize
    // only constrains their widths, so reversing direction is deterministic.
    var lw: f32 = 0.0;
    if app.top_view == TopView.Settings {
        lw = if vw >= 720.0 { 256.0 } else { 0.0 };
    } else if app.motion.cur_sidebar_w >= 4.0 && vw >= 720.0 {
        let max_l = clamp(vw * 0.26, 190.0, 400.0);
        lw = round(min(app.motion.cur_sidebar_w,max_l)*2.0)/2.0;
    }

    var rw: f32 = 0.0;
    if app.motion.cur_right_w >= 4.0 && app.top_view == TopView.Workspace && vw >= 820.0 {
        let max_r = min(vw-lw-366.0,clamp(vw*0.27,230.0,460.0));
        rw = round(min(app.motion.cur_right_w,max_r)*2.0)/2.0;
    }

    let div_w: f32 = (if lw >= 4.0 { 5.0 } else { 0.0 }) + (if rw >= 4.0 { 1.0 } else { 0.0 });
    let cw = max(320.0, vw - lw - rw - div_w);

    var split = app.split_layout;
    var panes=current_tree(app,true);
    if split!=SplitLayout.Nested {
        if split==SplitLayout.SplitVertical {
            if app.viewport_h<520 { split=SplitLayout.Single; }
        } else if cw<720 {
            split=SplitLayout.Single;
        } else if split==SplitLayout.TripleOrca && (cw<920 || app.viewport_h<520) {
            split=SplitLayout.SplitHorizontal;
        }
        if split==SplitLayout.Single { panes.count=0; }
        else if split!=SplitLayout.TripleOrca { panes.count=1; }
    }
    plan_panes(panes,cw-(if lw>0 { 1 } else { 0 }),center_height(app),app.plan);
    let groups=app.plan.count+1;
    let traffic_in_sidebar = app.native_titlebar_active && lw >= 160.0;
    let traffic_in_center = app.native_titlebar_active && !traffic_in_sidebar;

    EffectiveLayout {
        left_w: lw,
        right_w: rw,
        center_w: cw,
        split: split, groups: groups,
        compact: compact,
        traffic_in_sidebar: traffic_in_sidebar,
        traffic_in_center: traffic_in_center,
    }
}

fn build_pane_group(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout,
                    group: i64, show_global_controls: bool, traffic_inset: bool, pane_w: f32, round_bl: bool = false) {
    let tid = active_tab_id_for_group(app, group);
    let tidx = find_tab_idx(app, tid);

    var box_el = kgpui::div(PANE_NODE+group).on_drop(TAB_DRAG_KIND,group+1)
        .flex_col().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden()
        .bg(th.bg_canvas);
    if round_bl { box_el = box_el.rounded_bl(RADIUS_MD); }

    let _ = ui.container(parent, box_el) { u, box =>
        build_tab_bar(u, box, app, th, eff, group, show_global_controls, traffic_inset, pane_w);

        if tidx < 0 {
            let _ = u.container(box, kgpui::div(uid()).flex_col().items_center().justify_center().flex_1().min_w(0).min_h(0).gap(9).p(12).bg(th.bg_canvas).on_click(ACT_FOCUS_GROUP_BASE+group)) { u2, empty =>
                let _ = u2.container(empty, kgpui::div(uid()).flex_row().items_center().justify_center().w(48).h(48).rounded_full().bg(th.bg_elevated)) { u3, cir =>
                    let _ = el_icon(u3, cir, ICON_MSG_SQUARE, 22, th.ink_primary);
                };
                let _ = el_nowrap(u2, empty, tr(app.zh_locale, "打开标签页开始工作", "Open a tab to get started"), 14.0, th.ink_primary, 500);
                let _=el_pill_btn(u2,empty,tr(app.zh_locale,"搜索智能体或文件  /","Find agent or file  /"),ICON_SEARCH,th,ACT_SEARCH_PANE+group,false,false,28,"Search in empty pane");
                let _ = el_pill_btn(u2, empty, tr(app.zh_locale, "新建 Kar 对话", "New Kar Chat"), ICON_PLUS, th, ACT_EMPTY_CHAT+group, true, false, 28, "Empty New Chat");
            };
        } else {
            let tab = app.tabs[tidx];
            match tab.kind {
                Chat => build_chat_pane(u, box, app, th, group, tab.session_id, pane_w),
                Browser => build_web_pane(u,box,app,th,tab,pane_w),
                Terminal => build_terminal_pane(u, box, app, th, tab, pane_w),
                Diff => build_diff_or_editor_pane(u, box, app, th, false, pane_w, group),
                Editor => {
                    if is_photo(app,tab.file_idx) { photo_preview(u,box,app,th,tab.file_idx); }
                    else if tab.file_idx == app.editor_doc { build_diff_or_editor_pane(u, box, app, th, true, pane_w); }
                    else { build_parked_editor(u, box, app, th, tab); }
                },
            }
        }
    };
}

fn build_center_workbench(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout) {
    if app.top_view == TopView.Tasks { build_tasks_page(ui, parent, app, th, eff); return; }
    if app.top_view == TopView.Automations { build_automations_page(ui, parent, app, th, eff); return; }
    if app.top_view == TopView.Worktrees { build_worktrees_page(ui, parent, app, th, eff); return; }
    if app.top_view == TopView.Mobile { build_mobile_page(ui, parent, app, th, eff); return; }

    let round_bl = eff.left_w >= 4.0 && app.show_status_bar;

    if eff.groups==1 {
        build_pane_group(ui,parent,app,th,eff,0,true,eff.traffic_in_center,app.plan.frames[0].w,round_bl);
        return;
    }
    let canvas=kgpui::div(uid()).relative().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden().bg(th.border_subtle);
    let _=ui.container(parent,canvas) { u, root =>
        for g in 0..eff.groups {
            let box=app.plan.frames[g];
            let leaf=kgpui::div(uid()).absolute().left(box.x).top(box.y).w(box.w).h(box.h).flex_col().min_w(0).min_h(0).overflow_hidden();
            let _=u.container(root,leaf) { u2, area =>
                build_pane_group(u2,area,app,th,eff,g,g==app.plan.right,g==0 && eff.traffic_in_center,box.w,round_bl && g==app.plan.bottom);
            };
        }
        for i in 1..eff.groups {
            let active=app.drag_target==DragTarget.PaneCut && app.drag_cut==i;
            build_seam(u,root,th,CUT_NODE+i,app.plan.seams[i],app.plan.down[i],active);
        }
    };
}

fn build_root_ui(ui: kgpui::Elements&, app: AppState&) {
    reset_frame_uids();
    paint_clear();
    let th = active_theme(app.dark_mode);
    let eff = compute_effective_layout(app);

    let root_el = kgpui::div(1)
        .relative().flex_col().size_full().overflow_hidden()
        .bg(th.bg_shell).text_color(th.ink_primary).text_size(FS_BODY)
        .accessible(kgpui::Role.Group);

    let _ = ui.container(-1, root_el, "Kwork") { u, root =>
        if app.top_view == TopView.Settings {
            let _ = u.container(root, kgpui::div(uid())
                .flex_row().flex_1().w_full().min_w(0).min_h(0).overflow_hidden()) { u2, body =>
                build_settings_shell(u2, body, app, th, eff);
            };
        } else {
            let left_open = eff.left_w >= 4.0;
            let right_connected = eff.right_w >= 4.0;

            let _ = u.container(root, kgpui::div(uid())
                .flex_row().flex_1().w_full().min_w(0).min_h(0).overflow_hidden()) { u2, body =>
                if left_open {
                    build_left_sidebar(u2, body, app, th, eff);
                    let _ = el_divider_v(u2, body, ID_DIV_LEFT, th, app.drag_target == DragTarget.LeftSidebar);
                }

                var center_el = kgpui::div(uid())
                    .flex_col().flex_1().h_full().min_w(0).min_h(0).overflow_hidden()
                    .bg(th.bg_background)
                    .border_color(th.border_subtle);
                if left_open { center_el = center_el.border_l_1(); }
                if app.show_status_bar {
                    center_el = center_el.border_b_1();
                    if left_open { center_el = center_el.rounded_bl(RADIUS_MD); }
                }

                let _ = u2.container(body, center_el) { u3, center =>
                    build_center_workbench(u3, center, app, th, eff);
                };

                if right_connected {
                    var rdiv = kgpui::div(ID_DIV_RIGHT).w(1).h_full()
                        .bg(if app.drag_target == DragTarget.RightSidebar { th.focus_ring } else { th.border_subtle })
                        .hover(th.border_strong).flex_shrink_0().track_pointer();
                    rdiv.cursor = kgpui::CursorStyle.ResizeColumn;
                    let _ = u2.child(body, rdiv);
                    build_right_sidebar(u2, body, app, th, eff);
                }
            };
        }

        // 24px Orca Status Bar on `--shell-frame` (#2a2a2a)
        build_status_bar(u, root, app, th, eff);

        // Absolute Floating Overlays
        build_tab_hint(u,root,app,th);
        build_popovers(u, root, app, th);
        build_grok_popovers(u, root, app, th);
        flow_menu(u,root,app,th);
        build_composer_menu(u,root,app,th);
        build_mentions(u,root,app,th);
        voice_options_menu(u,root,app,th);
        build_floating_terminal_drawer(u, root, app, th);
        build_create_worktree_modal(u, root, app, th);
        build_command_palette(u, root, app, th);
        build_file_view(u,root,app,th);
        build_toast(u, root, app, th);
        draw_tab_drag(u,root,app,th);
    };
}

fn build_seam(ui: kgpui::Elements&, root: i64, th: Theme, id: i64, r: kgpui::Rect, down: bool, active: bool) {
    // Wide hit box with a hairline at rest. It never consumes layout space.
    let rx=if down { 0.0 } else { 4.0 };
    let ry=if down { 4.0 } else { 0.0 };
    var seam=kgpui::div(id).absolute().left(r.x-rx).top(r.y-ry).w(r.w+rx*2).h(r.h+ry*2)
        .bg(if active { th.codex_accent.with_alpha(0.17) } else { rgba(0,0,0,0) })
        .hover(th.codex_accent.with_alpha(0.10)).track_pointer();
    seam.cursor=if down { kgpui::CursorStyle.ResizeRow } else { kgpui::CursorStyle.ResizeColumn };
    let _=ui.child(root,seam);
    let _=ui.child(root,kgpui::div(uid()).absolute().left(r.x).top(r.y).w(r.w).h(r.h)
        .bg(if active { th.focus_ring } else { th.border_subtle }));
}
