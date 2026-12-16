namespace kgame;
import kgpui;
import math;
import std;

// Pure Grok (Molten / Glass) 3-column workbench shell:
//   [ Left Sidebar (248px, 210..600px) | Center Main (Chat / Home / Cover Page) | Right Apps Panel (optional, 10..90%) ]
// Zero window-wide bottom status bar. Zero Orca empty pane or center tab strip.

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

let APPS_MIN_W: f32 = 220.0;
fn apps_max_width(viewport: f32, left: f32) -> f32 {
    let remaining = viewport - left - (if left >= 4.0 { 1.0 } else { 0.0 }) - 1.0;
    if remaining < 320.0 + APPS_MIN_W { return 0.0; }
    max(APPS_MIN_W, remaining - 360.0)
}

fn sidebar_max_width(app:AppState&) -> f32 {
    let split=app.top_view==TopView.Workspace && app.apps_panel_open && !app.apps_fullscreen;
    let reserve:f32=if split { 360.0+APPS_MIN_W+2.0 } else { 361.0 };
    clamp(app.viewport_w-reserve,SIDEBAR_MIN_W,SIDEBAR_MAX_W)
}

// Titlebar tools belong to the window. Reserve the portion of their fixed
// hit area that overlaps the content while the divider is moving.
fn title_tools_left(app:AppState&) -> f32 {
    if app.native_titlebar_active { 88.0 } else { 10.0 }
}
fn title_content_left(app:AppState&,eff:EffectiveLayout) -> f32 {
    title_tools_left(app)+66.0-eff.left_w-(if eff.left_w>=4.0 { 1.0 } else { 0.0 })
}

// During live resize the browser shares the space to the right of the
// sidebar with chat. Preserve a dragged split across window resizes, using
// the original ratio even when one pane temporarily hits its minimum.
fn apps_live_width(app:AppState&,room:f32,limit:f32) -> f32 {
    let width=app.apps_panel_width;
    let shown=app.motion.cur_right_w;
    // Once established, the same divider belongs to every tab, including
    // the launcher. Swapping the content must not move the divider.
    if width<=0 || room<=0 { return shown; }
    if app.apps_tab!=AppsTab.Browser && app.web_split_width==0 && width!=540 { return shown; }
    if app.web_split_width!=width {
        let initial=app.web_split_width==0 && width==540 && app.drag_target!=DragTarget.RightSidebar &&
            (app.apps_tab==AppsTab.Empty || app.apps_tab==AppsTab.Browser);
        // settle_viewport also measures once before the sidebar spring is
        // reset. Do not derive a saved width from that previous frame.
        let max_l=sidebar_max_width(app);
        let left=if app.sidebar_open && app.viewport_w>=680 { min(app.sidebar_width,max_l) } else { 0.0 };
        let baseline=if app.drag_target==DragTarget.RightSidebar { room } else { max(1.0,app.viewport_w-left) };
        app.web_split_ratio=if initial { 0.5 } else { width/baseline };
        app.web_split_width=width;
    }
    // Animate opening/closing, but never ease behind the live window bounds.
    let target=clamp(round(room*app.web_split_ratio*2.0)*0.5,APPS_MIN_W,limit);
    target*clamp(shown/width,0.0,1.0)
}

fn compute_effective_layout(app: AppState&) -> EffectiveLayout {
    let vw = max(320.0, app.viewport_w);
    let compact = vw < 980.0;

    var lw: f32 = 0.0;
    if app.motion.cur_sidebar_w >= 4.0 && vw >= 680.0 {
        let max_l = sidebar_max_width(app);
        lw = round(min(app.motion.cur_sidebar_w, max_l) * 2.0) / 2.0;
    }

    var rw: f32 = 0.0;
    if app.top_view == TopView.Workspace && app.motion.cur_right_w >= 4.0 && vw >= 760.0 {
        let avail = max(0.0, vw - lw - (if lw >= 4.0 { 1.0 } else { 0.0 }));
        if app.apps_fullscreen {
            rw = avail;
        } else {
            let max_r = apps_max_width(vw, lw);
            if max_r >= APPS_MIN_W {
                let live=apps_live_width(app,vw-lw,max_r);
                rw = round(clamp(live, 0.0, max_r) * 2.0) / 2.0;
            }
        }
    }

    let div_w: f32 = (if lw >= 4.0 { 1.0 } else { 0.0 }) + (if rw >= 4.0 && !app.apps_fullscreen { 1.0 } else { 0.0 });
    let cw = if app.apps_fullscreen && rw >= 4.0 { 0.0 } else { max(320.0, vw - lw - rw - div_w) };

    var split = app.split_layout;
    var panes = current_tree(app, true);
    if split != SplitLayout.Nested {
        if split == SplitLayout.SplitVertical {
            if app.viewport_h < 520 { split = SplitLayout.Single; }
        } else if cw < 720 {
            split = SplitLayout.Single;
        }
        if split == SplitLayout.Single { panes.count = 0; }
        else { panes.count = 1; }
    }
    plan_panes(panes, max(320.0, cw), center_height(app), app.plan);
    let groups = app.plan.count + 1;
    let traffic_in_sidebar = app.native_titlebar_active && lw >= 160.0;
    let traffic_in_center = app.native_titlebar_active && !traffic_in_sidebar;

    EffectiveLayout {
        left_w: lw,
        right_w: rw,
        center_w: cw,
        split: split,
        groups: groups,
        compact: compact,
        traffic_in_sidebar: traffic_in_sidebar,
        traffic_in_center: traffic_in_center,
    }
}

fn chat_session_for_group(app: AppState&, group: i64) -> i64 {
    let tid = active_tab_id_for_group(app, group);
    let tidx = find_tab_idx(app, tid);
    if tidx >= 0 && app.tabs[tidx].kind == PaneKind.Chat && find_session_idx(app, app.tabs[tidx].session_id) >= 0 {
        return app.tabs[tidx].session_id;
    }
    if group == app.focused_group && find_session_idx(app, app.composer_session) >= 0 {
        return app.composer_session;
    }
    for s in app.sessions {
        if s.worktree_id == app.active_worktree_id && !s.archived { return s.id; }
    }
    if app.sessions.len > 0 { return app.sessions[0].id; }
    -1
}

fn build_pane_group(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout,
                    group: i64, show_global_controls: bool, traffic_inset: bool, pane_w: f32) {
    let sid = chat_session_for_group(app, group);
    let home = is_home_empty(app,sid);
    var pane_theme = th;
    if th.dark && !home {
        pane_theme.bg_canvas = c_rgb(0x131313);
        paint_reg_chat_edge(PANE_NODE + group, pane_theme.bg_canvas, th.bg_app_canvas);
    }
    let box_el = kgpui::div(PANE_NODE + group)
        .flex_col().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden()
        .bg(pane_theme.bg_canvas);

    let _ = ui.container(parent, box_el) { u, box =>
        build_tab_bar(u, box, app, pane_theme, eff, group, show_global_controls, traffic_inset, pane_w, sid);
        build_chat_surface(u, box, app, pane_theme, eff, group, sid, pane_w, home);
    };
}

fn build_center_workbench(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout) {
    if app.top_view == TopView.Crew { build_crew_page(ui,parent,app,th,eff); return; }
    if app.top_view == TopView.Automations { build_automations_page(ui, parent, app, th, eff); return; }
    if app.top_view == TopView.Customize { build_customize_page(ui, parent, app, th, eff); return; }

    if eff.groups == 1 {
        build_pane_group(ui, parent, app, th, eff, 0, true, eff.traffic_in_center, app.plan.frames[0].w);
        return;
    }
    let canvas = kgpui::div(uid()).relative().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden().bg(th.border_subtle);
    let _ = ui.container(parent, canvas) { u, root =>
        for g in 0..eff.groups {
            let box = app.plan.frames[g];
            let leaf = kgpui::div(uid()).absolute().left(box.x).top(box.y).w(box.w).h(box.h).flex_col().min_w(0).min_h(0).overflow_hidden();
            let _ = u.container(root, leaf) { u2, area =>
                build_pane_group(u2, area, app, th, eff, g, g == app.plan.right, g == 0 && eff.traffic_in_center, box.w);
            };
        }
        for i in 1..eff.groups {
            let active = app.drag_target == DragTarget.PaneCut && app.drag_cut == i;
            build_seam(u, root, th, CUT_NODE + i, app.plan.seams[i], app.plan.down[i], active);
        }
    };
}

fn workspace_divider(id:i64,th:Theme) -> kgpui::Element {
    // The native material ends at the sidebar edge. Both dividers are
    // outside it, on a clear Metal layer. Composite the theme strokes
    // against the same opaque shell used with reduced transparency.
    let stroke=if id==ID_DIV_LEFT && th.dark { c_rgb(0x232323) } else { th.border_subtle };
    let normal=lerp_rgba(th.bg_shell,stroke.with_alpha(1),stroke.alpha);
    let hover=lerp_rgba(th.bg_shell,th.border_strong.with_alpha(1),th.border_strong.alpha);
    var el=kgpui::div(id).w(1).h_full().bg(normal).hover(hover).flex_shrink_0().track_pointer();
    el.cursor=kgpui::CursorStyle.ResizeColumn;
    el
}

fn build_root_ui(ui: kgpui::Elements&, app: AppState&) {
    reset_frame_uids();
    paint_clear();
    let th = active_theme(app.dark_mode);
    let eff = compute_effective_layout(app);

    let frosted=macos_sidebar_material(app.sidebar_material,if app.top_view==TopView.Settings { 0.0 } else { eff.left_w });
    let root_el = kgpui::div(1)
        .relative().flex_col().size_full().overflow_hidden()
        .bg(if frosted { rgba(0,0,0,0) } else { th.bg_shell }).text_color(th.ink_primary).text_size(FS_BODY)
        .accessible(kgpui::Role.Group);

    let _ = ui.container(-1, root_el, "Kgame") { u, root =>
        let settings=app.top_view==TopView.Settings;
        if !settings || app.viewport_w>=684 {
            let left_open = eff.left_w >= 4.0;
            let right_open = eff.right_w >= 4.0;

            var workspace=kgpui::div(uid()).relative().flex_row().flex_1().w_full().min_w(0).min_h(0).overflow_hidden();
            // Keep the original page visible but remove its input targets and AX tree.
            workspace.paint_only=settings;
            let _=u.container(root,workspace) { u2,body =>
                if left_open {
                    var sidebar_theme=th;
                    if frosted { sidebar_theme.bg_shell=th.bg_shell.with_alpha(if th.dark { 0.87 } else { 0.82 }); }
                    build_left_sidebar(u2, body, app, sidebar_theme, eff);
                    let _=u2.child(body,workspace_divider(ID_DIV_LEFT,th));
                }

                if !(app.apps_fullscreen && right_open) {
                    let center_el = kgpui::div(uid())
                        .flex_col().flex_1().h_full().min_w(0).min_h(0).overflow_hidden()
                        .bg(th.bg_canvas);
                    let _ = u2.container(body, center_el) { u3, center =>
                        if settings && app.settings_origin==TopView.Automations { build_automations_page(u3,center,app,th,eff); }
                        else if settings && app.settings_origin==TopView.Crew { build_crew_page(u3,center,app,th,eff); }
                        else if settings && app.settings_origin==TopView.Customize { build_customize_page(u3,center,app,th,eff); }
                        else { build_center_workbench(u3, center, app, th, eff); }
                    };
                }

                if right_open {
                    if !app.apps_fullscreen {
                        let _=u2.child(body,workspace_divider(ID_DIV_RIGHT,th));
                    }
                    build_apps_panel(u2, body, app, th, eff);
                }
                let _=u2.container(body,kgpui::div(uid()).absolute().left(title_tools_left(app)).top((HEADER_H-28)/2)
                    .w(60).h(28).flex_row().items_center().gap(4)) { bar,tools =>
                    let _=el_icon_btn(bar,tools,ICON_SIDEBAR_LEFT,th,ACT_TOGGLE_SIDEBAR,false,28,14,"Toggle Left Sidebar",SIDEBAR_TOOLS);
                    let _=el_icon_btn(bar,tools,ICON_SEARCH,th,ACT_OPEN_PALETTE,false,28,14,"Search",SIDEBAR_TOOLS+1);
                };
            };
        }

        // Absolute Floating Overlays (Zero Orca Status Bar!)
        if settings { build_settings_shell(u,root,app,th,eff); }
        if !settings || composer_hint.action==SET_UPDATE { build_composer_hint(u,root,app,th); }
        build_popovers(u, root, app, th);
        build_grok_popovers(u, root, app, th);
        web_options_menu(u,root,app,th,eff);
        flow_menu(u, root, app, th);
        installed_scope_menu(u,root,app,th);
        build_composer_menu(u, root, app, th);
        build_mentions(u, root, app, th);
        build_slash_menu(u, root, app, th);
        voice_options_menu(u, root, app, th);
        build_floating_terminal_drawer(u, root, app, th);
        build_create_worktree_modal(u, root, app, th);
        build_github_login_modal(u, root, app, th);
        build_command_palette(u, root, app, th);
        build_file_view(u, root, app, th);
        build_toast(u, root, app, th, eff);
    };
}

fn build_seam(ui: kgpui::Elements&, root: i64, th: Theme, id: i64, r: kgpui::Rect, down: bool, active: bool) {
    let rx = if down { 0.0 } else { 4.0 };
    let ry = if down { 4.0 } else { 0.0 };
    var seam = kgpui::div(id).absolute().left(r.x - rx).top(r.y - ry).w(r.w + rx * 2).h(r.h + ry * 2)
        .bg(if active { th.codex_accent.with_alpha(0.17) } else { rgba(0, 0, 0, 0) })
        .hover(th.codex_accent.with_alpha(0.10)).track_pointer();
    seam.cursor = if down { kgpui::CursorStyle.ResizeRow } else { kgpui::CursorStyle.ResizeColumn };
    let _ = ui.child(root, seam);
    let _ = ui.child(root, kgpui::div(uid()).absolute().left(r.x).top(r.y).w(r.w).h(r.h)
        .bg(if active { th.focus_ring } else { th.border_subtle }));
}
