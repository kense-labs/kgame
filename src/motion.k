namespace kwrok;
import kgpui;
import math;

// Silky Codex-grade physics motion engine built directly on KGPUI v1.0.0 critically-damped
// analytic springs (`AnimatedValue`, `Transition`, `Slide`, `cubic_out`):
// - Preserves velocity across mid-flight retargets, snaps instantly during pointer drag
//   or when `reduced_motion` is enabled, and settles cleanly to 0% idle CPU.
// - Drives sidebars, splits, popovers, sheets, spring-gliding segmented pills,
//   sub-pixel sliding toggle switches, composer focus/send activation, and view transitions.

let OMEGA_SNAPPY: f32 = 24.5;    // 0.21s visual settle — tabs, switches, pills, micro-toggles
let OMEGA_PANEL: f32 = 19.5;     // 0.26s visual settle — sidebars, modals, drawers
let OMEGA_GENTLE: f32 = 15.0;    // 0.34s visual settle — toasts, folds, ambient transitions

// Switch timing is independent of the panel springs. The thumb and track
// reverse from their sampled values, including during rapid repeated clicks.
struct ToggleMotion {
    ready:bool=false, on:bool=false, since:i64=0,
    from_thumb:f32=0, from_track:f32=0, thumb:f32=0, track:f32=0,
}
fn cubic_position(t:f32,a:f32,b:f32) -> f32 {
    let inv=1.0-t;
    3.0*inv*inv*t*a+3.0*inv*t*t*b+t*t*t
}
fn cubic_progress(x:f32,x1:f32,y1:f32,x2:f32,y2:f32) -> f32 {
    if x<=0 || x>=1 { return clamp(x,0.0,1.0); }
    var lo:f32=0;
    var hi:f32=1;
    for i in 0..12 {
        let t=(lo+hi)*0.5;
        if cubic_position(t,x1,x2)<x { lo=t; } else { hi=t; }
    }
    cubic_position((lo+hi)*0.5,y1,y2)
}
fn toggle_step(s:ToggleMotion&,on:bool,now:i64,snap:bool) -> bool {
    let target:f32=if on { 1 } else { 0 };
    if !s.ready || snap {
        s=ToggleMotion {true,on,now-200,target,target,target,target};
        return false;
    }
    let dt:f32=now-s.since;
    let old:f32=if s.on { 1 } else { 0 };
    if dt>=200 { s.thumb=old; s.track=old; }
    else {
        s.thumb=s.from_thumb+(old-s.from_thumb)*cubic_progress(dt/200,0.645,0.045,0.355,1);
        s.track=s.from_track+(old-s.from_track)*cubic_progress(dt/100,0.25,0.1,0.25,1);
    }
    if s.on!=on {
        s.since=now;
        s.from_thumb=s.thumb;
        s.from_track=s.track;
        s.on=on;
    }
    now-s.since<200
}

// Grok Build floating menus use --cursor-duration-fast (.1s) with --ease-sharp.
struct MenuMotion {
    opened:bool=false, at:i64= -101, start:f32=0, value:f32=0,
}
fn menu_step(m:MenuMotion&,open:bool,now:i64,reduce:bool,duration:i64=100) -> bool {
    let dt:f32=now-m.at;
    let t=cubic_progress(dt/duration,0.165,0.84,0.44,1.0);
    m.value=m.start+((if m.opened { 1.0 } else { 0.0 })-m.start)*t;
    if m.opened!=open {
        m.start=m.value;
        m.at=now;
        m.opened=open;
    }
    if reduce { m.value=if open { 1.0 } else { 0.0 }; m.start=m.value; m.at=now-duration; }
    now-m.at<duration && m.start!=(if open { 1.0 } else { 0.0 })
}

struct MotionState {
    sidebar_w: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    right_w: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    split_ratio: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    right_split_ratio: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },

    // Grok Build micro-interaction springs
    dock_extra:f32=0,
    dock_session: i64 = -1,
    dock: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    cur_dock: f32 = 0,
    composer_height: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    cur_composer_height: f32 = 64.0,
    composer_focus: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    composer_ready: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    picture_mode: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    cur_picture_mode:f32=0,
    flow_pop:MenuMotion=MenuMotion {..}, cur_flow_pop:f32=0,
    cur_flow_kind:f32=0, cur_flow_cadence:f32=1,
    flow_kind:kgpui::AnimatedValue=kgpui::AnimatedValue {..},
    flow_cadence:kgpui::AnimatedValue=kgpui::AnimatedValue {..},
    flow_enabled:ToggleMotion,
    // A stable schedule ID keeps a deleted row from animating its successor.
    flow_switch_id:i64[64]=[0;64],
    flow_switch:ToggleMotion[64]=[ToggleMotion {..};64],
    create_from_pos: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    customize_tab_pos: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    cur_customize_tab_pos: f32 = 0.0,
    flow_filter_pos: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    cur_flow_filter_pos: f32 = 0.0,
    preferences:ToggleMotion[19]=[ToggleMotion {..};19],
    customize_switches:ToggleMotion[24]=[ToggleMotion {..};24],
    task_policy_pos: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    cur_task_policy_pos: f32 = 0.0,
    sw_create_more:ToggleMotion,
    view_fade: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    last_view_key: i64 = -1,
    press_id: i64 = 0,
    press_action: i64 = 0,
    press_at: i64 = -60,
    press_start: f32 = 0.0,
    press_val: f32 = 0.0,
    press_down: bool = false,

    tree_picker:kgpui::Transition=kgpui::Transition { .. },
    tree_prompt:kgpui::Transition=kgpui::Transition { .. },
    cur_tree_picker:f32=0,
    cur_tree_prompt:f32=0,
    create_modal: kgpui::Transition = kgpui::Transition { .. },
    github_modal: kgpui::Transition = kgpui::Transition { .. },
    palette_modal: kgpui::Transition = kgpui::Transition { .. },
    review_pop: kgpui::Transition = kgpui::Transition { .. },
    perm_pop: MenuMotion = MenuMotion { .. },
    model_detail: kgpui::Transition = kgpui::Transition { .. },
    cur_model_detail:f32 = 0,
    model_pop: MenuMotion = MenuMotion { .. },
    floating_drawer: kgpui::Transition = kgpui::Transition { .. },
    toast_vis: kgpui::Transition = kgpui::Transition { .. },

    cur_sidebar_w: f32 = 248.0,
    cur_right_w: f32 = 0.0,
    cur_split_ratio: f32 = 0.50,
    cur_right_split_ratio: f32 = 0.50,
    cur_composer_focus: f32 = 1.0,
    cur_composer_ready: f32 = 0.0,
    cur_create_from_pos: f32 = 0.0,
    cur_view_fade: f32 = 1.0,

    cur_create_modal: f32 = 0.0,
    cur_github_modal: f32 = 0.0,
    cur_palette_modal: f32 = 0.0,
    cur_review_pop: f32 = 0.0,
    cur_perm_pop: f32 = 0.0,
    cur_model_pop: f32 = 0.0,
    cur_floating_drawer: f32 = 0.0,
    cur_toast: f32 = 0.0,

    now_ms: i64 = 0,
    composer_blink:ComposerBlink=ComposerBlink {..},
    any_spring_active: bool = false,
    shortcuts_collapsed:bool=false,
    shortcut_fold:kgpui::AnimatedValue=kgpui::AnimatedValue {..},
    cur_shortcut_fold:f32=0,
}

fn init_motion(m: MotionState&, sidebar_open: bool, sidebar_target: f32, right_open: bool, right_target: f32) {
    let sw = if sidebar_open { sidebar_target } else { 0.0 };
    let rw = if right_open { right_target } else { 0.0 };
    let _ = m.sidebar_w.follow(sw, 0.0, 0, true);
    let _ = m.right_w.follow(rw, 0.0, 0, true);
    let _ = m.split_ratio.follow(0.50, 0.0, 0, true);
    let _ = m.right_split_ratio.follow(0.50, 0.0, 0, true);
    let _ = m.composer_focus.follow(1.0, 0.0, 0, true);
    let _ = m.composer_ready.follow(0.0, 0.0, 0, true);
    let _ = m.create_from_pos.follow(0.0, 0.0, 0, true);
    let _ = m.customize_tab_pos.follow(0.0, 0.0, 0, true);
    let _ = m.flow_filter_pos.follow(0.0, 0.0, 0, true);
    let _ = m.task_policy_pos.follow(0.0, 0.0, 0, true);
    let initial=[true,true,false,true,false,false,false,true,false,false,true,false,true,false,true,true,true,true,false];
    for i in initial.len { let _=toggle_step(m.preferences[i],initial[i],0,true); }
    let _=toggle_step(m.sw_create_more,false,0,true);
    let _ = m.view_fade.follow(1.0, 0.0, 0, true);
    m.last_view_key = -1;

    m.create_modal.retarget(false, OMEGA_PANEL, 0, true);
    m.github_modal.retarget(false, OMEGA_PANEL, 0, true);
    m.palette_modal.retarget(false, OMEGA_SNAPPY, 0, true);
    m.review_pop.retarget(false, OMEGA_SNAPPY, 0, true);
    m.perm_pop=MenuMotion {..};
    m.model_pop=MenuMotion {..};
    m.floating_drawer.retarget(false, OMEGA_PANEL, 0, true);
    m.toast_vis.retarget(false, OMEGA_GENTLE, 0, true);
    m.cur_sidebar_w = sw;
    m.cur_right_w = rw;
    m.cur_view_fade = 1.0;
}

struct MotionTargets {
    resizing:bool=false,
    task_policy_index:f32=0,
    picture_mode:f32=0,
    sidebar_open: bool,
    sidebar_target: f32,
    sidebar_dragging: bool,
    right_open: bool,
    right_target: f32,
    right_dragging: bool,
    split_target: f32,
    split_dragging: bool,
    right_split_target: f32,
    right_split_dragging: bool = false,
    create_modal_open: bool,
    github_login_open: bool = false,
    tree_picker:bool=false,
    tree_prompt:bool=false,
    palette_open: bool,
    review_pop_open: bool = false,
    perm_open: bool,
    model_open: bool,
    model_editing: bool = false,
    floating_open: bool,
    toast_open: bool,
    reduced_motion: bool,
    full_width_chat: bool = false,
    composer_height: f32 = 64.0,
    composer_focused: bool = true,
    composer_has_text: bool = false,
    flow_rows:i64=0, flow_ids:i64[64]=[0;64], flow_on:bool[64]=[false;64],
    flow_open:bool=false, flow_kind:f32=0, flow_cadence:f32=1, flow_enabled:bool=false,
    create_from_index: f32 = 0.0,
    dark_mode: bool = true,
    zh_locale: bool = true,
    create_more: bool = false,
    auto_save: bool = true,
    final_newline: bool = false,
    diff_wrap:bool=false,
    diff_side_by_side: bool = false,
    diff_numbers: bool = true,
    diff_spaces: bool = false,
    diff_collapse: bool = false,
    diff_tree: bool = true,
    submit_with_mod: bool = false,
    browser_links: BrowserLinks = BrowserLinks {..},
    restore_workspace: bool = true,
    check_updates: bool = true,
    auto_cli_updates: bool = true,
    flow_filter_index: f32 = 0.0,
    customize_tab_index: f32 = 0.0,
    customize_switches_mask: i64 = 0x1f,
    customize_mcps_mask: i64 = 0x07,
    customize_hooks_mask: i64 = 0x03,
    customize_rules_always: bool = true,
    view_key: i64 = 0,
}

// Only the first local prompt moves the composer from the center to the
// bottom. Opening an existing thread should never replay this transition.
fn dock_composer(app: AppState&, sid: i64, now: i64) {
    if app.reduced_motion || app.focused_group<0 || app.focused_group>=PANE_LIMIT { return; }
    for message in app.messages { if message.session_id==sid { return; } }
    let frame=app.plan.frames[app.focused_group];
    let extra=welcome_extra_height(app,sid,app.focused_group,frame.w);
    if !welcome_fits(frame.h,app.motion.cur_composer_height,extra) { return; }
    app.motion.dock_extra=extra;
    app.motion.dock_session=sid;
    app.motion.cur_dock=1.0;
    let _=app.motion.dock.follow(1.0,0,now,true);
}

fn step_motion(m: MotionState&, t: MotionTargets, now_ms: i64) -> bool {
    m.now_ms = now_ms;
    var active = false;
    let red = t.reduced_motion;

    let sw_target = if t.sidebar_open { t.sidebar_target } else { 0.0 };
    let sw = m.sidebar_w.follow(sw_target, 0.24, now_ms, red || t.sidebar_dragging);
    m.cur_sidebar_w = clamp(sw.value, 0.0, SIDEBAR_MAX_W);
    if sw.active { active = true; }

    let rw_target = if t.right_open { t.right_target } else { 0.0 };
    let rw = m.right_w.follow(rw_target, 0.24, now_ms, red || t.right_dragging);
    m.cur_right_w = clamp(rw.value, 0.0, 2400.0);
    if rw.active { active = true; }
    let fold=m.shortcut_fold.follow(if m.shortcuts_collapsed { 1.0 } else { 0.0 },0.18,now_ms,red);
    m.cur_shortcut_fold=clamp(fold.value,0.0,1.0);
    if fold.active { active=true; }

    let sp = m.split_ratio.follow(t.split_target, 0.22, now_ms, red || t.split_dragging);
    m.cur_split_ratio = clamp(sp.value, 0.28, 0.72);
    if sp.active { active = true; }

    let rsp = m.right_split_ratio.follow(t.right_split_target, 0.22, now_ms, red || t.right_split_dragging);
    m.cur_right_split_ratio = clamp(rsp.value, 0.28, 0.72);
    if rsp.active { active = true; }

    // Codex spring-gliding controls & micro-interactions
    if m.dock_session>0 {
        let dock=m.dock.follow(0,0.205,now_ms,red);
        m.cur_dock=clamp(dock.value,0.0,1.0);
        if dock.active { active=true; } else { m.dock_session= -1; }
    }
    let grow = m.composer_height.follow(t.composer_height, 0.16, now_ms, red || t.resizing);
    m.cur_composer_height = max(46.0, grow.value);
    if grow.active { active = true; }
    let cf = m.composer_focus.follow(if t.composer_focused { 1.0 } else { 0.0 }, 0.18, now_ms, red);
    m.cur_composer_focus = clamp(cf.value, 0.0, 1.0);
    if cf.active { active = true; }

    let cr = m.composer_ready.follow(if t.composer_has_text { 1.0 } else { 0.0 }, 0.16, now_ms, red);
    m.cur_composer_ready = clamp(cr.value, 0.0, 1.0);
    if cr.active { active = true; }

    let mode=m.picture_mode.follow(t.picture_mode,0.18,now_ms,red);
    m.cur_picture_mode=clamp(mode.value,0.0,2.0);
    if mode.active { active=true; }
    if menu_step(m.flow_pop,t.flow_open,now_ms,red) { active=true; }
    m.cur_flow_pop=m.flow_pop.value;
    let kind=m.flow_kind.follow(t.flow_kind,0.18,now_ms,red);
    let cadence=m.flow_cadence.follow(t.flow_cadence,0.18,now_ms,red);
    for i in t.flow_rows {
        let fresh=m.flow_switch_id[i]!=t.flow_ids[i];
        if toggle_step(m.flow_switch[i],t.flow_on[i],now_ms,fresh || red) { active=true; }
        m.flow_switch_id[i]=t.flow_ids[i];
    }
    if toggle_step(m.flow_enabled,t.flow_enabled,now_ms,red || t.view_key!=m.last_view_key) { active=true; }
    m.cur_flow_kind=kind.value;
    m.cur_flow_cadence=cadence.value;
    if kind.active || cadence.active { active=true; }
    let cfp = m.create_from_pos.follow(t.create_from_index, 0.18, now_ms, red);
    m.cur_create_from_pos = clamp(cfp.value, 0.0, 3.0);
    if cfp.active { active = true; }

    let ctp = m.customize_tab_pos.follow(t.customize_tab_index, 0.18, now_ms, red);
    m.cur_customize_tab_pos = clamp(ctp.value, 0.0, 6.0);
    if ctp.active { active = true; }

    let ffp = m.flow_filter_pos.follow(t.flow_filter_index, 0.18, now_ms, red);
    m.cur_flow_filter_pos = clamp(ffp.value, 0.0, 2.0);
    if ffp.active { active = true; }

    let tpp = m.task_policy_pos.follow(t.task_policy_index, 0.18, now_ms, red);
    m.cur_task_policy_pos = clamp(tpp.value, 0.0, 1.0);
    if tpp.active { active = true; }

    let prefs=[t.dark_mode,t.zh_locale,t.reduced_motion,t.auto_save,t.final_newline,t.diff_wrap,
        t.diff_side_by_side,t.diff_numbers,t.diff_spaces,t.diff_collapse,t.diff_tree,t.submit_with_mod,
        t.browser_links.local,t.browser_links.web,t.browser_links.pull_request,t.restore_workspace,t.check_updates,t.auto_cli_updates,
        t.full_width_chat];
    for i in prefs.len {
        if toggle_step(m.preferences[i],prefs[i],now_ms,red) { active=true; }
    }
    for i in 0..5 {
        let plugin_on = (t.customize_switches_mask & (1 << i)) != 0;
        if toggle_step(m.customize_switches[i], plugin_on, now_ms, red) { active = true; }
    }
    if toggle_step(m.customize_switches[5], t.customize_rules_always, now_ms, red) { active = true; }
    for i in 0..4 {
        let mcp_on = (t.customize_mcps_mask & (1 << i)) != 0;
        if toggle_step(m.customize_switches[6 + i], mcp_on, now_ms, red) { active = true; }
    }
    for i in 0..4 {
        let hook_on = (t.customize_hooks_mask & (1 << i)) != 0;
        if toggle_step(m.customize_switches[10 + i], hook_on, now_ms, red) { active = true; }
    }
    if toggle_step(m.sw_create_more,t.create_more,now_ms,red || !t.create_modal_open) { active=true; }

    // Automatic Codex page/section entrance micro-lift (0.0 -> 1.0) on view switch!
    if m.last_view_key < 0 {
        m.last_view_key = t.view_key;
        let _ = m.view_fade.follow(1.0, 0.0, now_ms, true);
        m.cur_view_fade = 1.0;
    } else if t.view_key != m.last_view_key {
        m.last_view_key = t.view_key;
        if !red {
            let _ = m.view_fade.follow(0.0, 0.0, now_ms, true);
        }
    }
    let vf = m.view_fade.follow(1.0, 0.20, now_ms, red);
    m.cur_view_fade = clamp(vf.value, 0.0, 1.0);
    if vf.active { active = true; }

    m.create_modal.retarget(t.create_modal_open, OMEGA_PANEL, now_ms, red);
    let cm = m.create_modal.transition_sample(OMEGA_PANEL, now_ms, red);
    m.cur_create_modal = clamp(cm.value, 0.0, 1.0);
    m.tree_picker.retarget(t.tree_picker,OMEGA_SNAPPY,now_ms,red || !t.create_modal_open);
    m.tree_prompt.retarget(t.tree_prompt,OMEGA_SNAPPY,now_ms,red || !t.create_modal_open);
    let ch=m.tree_picker.transition_sample(OMEGA_SNAPPY,now_ms,red);
    let prompt=m.tree_prompt.transition_sample(OMEGA_SNAPPY,now_ms,red);
    m.cur_tree_picker=clamp(ch.value,0.0,1.0);
    m.cur_tree_prompt=clamp(prompt.value,0.0,1.0);
    if cm.active || ch.active || prompt.active { active = true; }

    m.github_modal.retarget(t.github_login_open, OMEGA_PANEL, now_ms, red);
    let gm = m.github_modal.transition_sample(OMEGA_PANEL, now_ms, red);
    m.cur_github_modal = clamp(gm.value, 0.0, 1.0);
    if gm.active { active = true; }

    m.palette_modal.retarget(t.palette_open, OMEGA_SNAPPY, now_ms, red);
    let pm = m.palette_modal.transition_sample(OMEGA_SNAPPY, now_ms, red);
    m.cur_palette_modal = clamp(pm.value, 0.0, 1.0);
    if pm.active { active = true; }

    m.review_pop.retarget(t.review_pop_open, OMEGA_SNAPPY, now_ms, red);
    let cp = m.review_pop.transition_sample(OMEGA_SNAPPY, now_ms, red);
    m.cur_review_pop = clamp(cp.value, 0.0, 1.0);
    if cp.active { active = true; }

    if menu_step(m.perm_pop,t.perm_open,now_ms,red) { active=true; }
    if menu_step(m.model_pop,t.model_open,now_ms,red) { active=true; }
    m.cur_perm_pop=m.perm_pop.value;
    m.cur_model_pop=m.model_pop.value;
    m.model_detail.retarget(t.model_editing, OMEGA_SNAPPY, now_ms, red || !t.model_open);
    let detail=m.model_detail.transition_sample(OMEGA_SNAPPY,now_ms,red);
    m.cur_model_detail=clamp(detail.value,0.0,1.0);
    if detail.active { active = true; }

    m.floating_drawer.retarget(t.floating_open, OMEGA_PANEL, now_ms, red);
    let fd = m.floating_drawer.transition_sample(OMEGA_PANEL, now_ms, red);
    m.cur_floating_drawer = clamp(fd.value, 0.0, 1.0);
    if fd.active { active = true; }

    m.toast_vis.retarget(t.toast_open, OMEGA_GENTLE, now_ms, red);
    let tv = m.toast_vis.transition_sample(OMEGA_GENTLE, now_ms, red);
    m.cur_toast = clamp(tv.value, 0.0, 1.0);
    if tv.active { active = true; }

    m.any_spring_active = active;
    active
}

fn pulse_wave(now_ms: i64, reduced_motion: bool) -> f32 {
    if reduced_motion { return 0.5; }
    let ph_ms: f32 = now_ms % 1400;
    let ph = ph_ms / 1400.0;
    0.5 - 0.5 * cos(ph * 6.2831853)
}

fn caret_visible(now_ms: i64, reduced_motion: bool) -> bool {
    if reduced_motion { return true; }
    ((now_ms / 520) % 2) == 0
}

struct ComposerBlink {
    active:bool=false, session:i64= -1, group:i64= -1, since:i64=0,
    revision:i64= -1, cursor:i64= -1, anchor:i64= -1, composing:bool=false,
}

fn composer_keyboard_focus(app:AppState&) -> bool {
    if !app.window_focused || app.active_editor_id!=ED_COMPOSER || app.top_view!=TopView.Workspace ||
       app.pty_focused || app.web_edit_target || app.palette_open || app.create_modal_open ||
       app.floating_terminal_open || app.remove_target>=0 || talk_input_locked() { return false; }
    let choice=active_choice_menu(app);
    choice==0 || choice==MENTION_MENU || choice==SLASH_MENU
}

// Measure from an actual focus, selection or edit change. Rebuilding the tree
// for every incoming token must never prolong the lit phase.
fn composer_blink_sync(app:AppState&,now:i64) {
    if !composer_keyboard_focus(app) { app.motion.composer_blink.active=false; return; }
    let b=app.motion.composer_blink;
    let sel=ed_composer.selection;
    if !b.active || b.session!=app.composer_session || b.group!=app.focused_group ||
       b.revision!=ed_composer.revision || b.cursor!=sel.cursor || b.anchor!=sel.anchor ||
       b.composing!=ed_composer.composing || b.since>now {
        app.motion.composer_blink=ComposerBlink {true,app.composer_session,app.focused_group,now,
            ed_composer.revision,sel.cursor,sel.anchor,ed_composer.composing};
    }
}
fn composer_caret_on(app:AppState&) -> bool {
    if !composer_keyboard_focus(app) { return false; }
    let b=app.motion.composer_blink;
    // The insertion point keeps its blink even with movement reduced.
    // Stay lit during IME composition so the candidate anchor remains clear.
    !b.active || ed_composer.composing || (max(0,app.motion.now_ms-b.since)/500)%2==0
}

// Hover feedback is paint-only. Pointer targets keep their full bounds.
// Track both the outgoing and incoming element to handle quick reversals.
struct ButtonMotion {
    id: i64 = 0,
    action: i64 = 0,
    amount: MenuMotion = MenuMotion { .. },
    strength: f32 = 0,
    original: kgpui::Rgba,
    highlight: kgpui::Rgba,
}

fn button_sample(track: ButtonMotion&, hovered: bool, now: i64, reduced: bool) -> bool {
    let duration=if track.action>=FLOW_NEW && track.action<FLOW_DETAIL+FLOW_LIMIT { 150 } else { 100 };
    let running=menu_step(track.amount,hovered,now,reduced,duration);
    track.strength=track.amount.value;
    running
}

// Interpolate premultiplied color so an opaque selection fading to a
// translucent hover never flashes brighter than either endpoint.
fn button_hover_fill(base:kgpui::Rgba,highlight:kgpui::Rgba,strength:f32) -> kgpui::Rgba {
    let t=clamp(strength,0.0,1.0);
    let alpha=base.alpha*(1.0-t)+highlight.alpha*t;
    if alpha<=0 { return base.with_alpha(0); }
    lerp_rgba(base,highlight,highlight.alpha*t/alpha).with_alpha(alpha)
}

// Click handlers also route focus and selections. Scaling an editor or a
// terminal moves the text away from the (unscaled) pointer hit position.
fn press_feedback_target(e:kgpui::Element) -> bool {
    e.action>0 && e.has_pressed && kgpui::pressable(e.semantic_role) && !e.disabled && !e.busy
}

fn update_button_feedback(app: AppState&, tree: kgpui::Tree&, ui: kgpui::Elements&, state: kgpui::State, rebuilt: bool = true) -> bool {
    app.review.hover_action=ui.element_action(tree,state.hover);
    if app.reduced_motion || app.tab_drag.phase == kgpui::DragPhase.Active {
        if !rebuilt {
            for track in app.hover_tracks {
                let found=tree.ids.get(track.id);
                if found {
                    let idx:i64=found;
                    if ui.records[idx].element.action==track.action {
                        ui.records[idx].element.background.first=track.original;
                        ui.records[idx].element.hover_fill=track.highlight;
                    }
                }
            }
        }
        if app.motion.press_id>0 {
            let found=tree.ids.get(app.motion.press_id);
            if found { let idx:i64=found; ui.records[idx].element.visual_scale=1.0; }
            app.motion.press_id=0;
            app.motion.press_val=0;
            app.motion.press_down=false;
        }
        app.hover_tracks.clear();
        return false;
    }
    let now = app.motion.now_ms;
    let hovered = tree.ids.get(state.hover);
    if hovered {
        let index: i64 = hovered;
        let e = ui.records[index].element;
        if e.action > 0 && e.has_hover && !e.busy && !e.disabled && e.background.kind == kgpui::BackgroundKind.Solid {
            var present = false;
            for track in app.hover_tracks {
                if track.id == e.id && track.action == e.action { present = true; break; }
            }
            if !present { app.hover_tracks.push(ButtonMotion { id: e.id, action: e.action, original: e.background.first, highlight: e.hover_fill, .. }); }
        }
    }
    var active = false;
    // Grok Build tactile --ui-press-scale: 0.98 over 50ms --ease-sharp on active pointer capture
    var captured_id: i64 = 0;
    var captured_action:i64=0;
    if state.capture > 0 && tree.contains_target(state.capture, state.hover) {
        let cap_found = tree.ids.get(state.capture);
        if cap_found {
            let cidx: i64 = cap_found;
            let ce = ui.records[cidx].element;
            if press_feedback_target(ce) {
                captured_id = ce.id;
                captured_action = ce.action;
            }
        }
    }
    let want_down = captured_id > 0;
    if want_down && (app.motion.press_id != captured_id || app.motion.press_action != captured_action) {
        if app.motion.press_id > 0 {
            let old_p = tree.ids.get(app.motion.press_id);
            if old_p { let oidx: i64 = old_p; ui.records[oidx].element.visual_scale = 1.0; }
        }
        app.motion.press_id = captured_id;
        app.motion.press_action = captured_action;
        app.motion.press_start = 0.0;
        app.motion.press_val = 0.0;
        app.motion.press_at = now;
        app.motion.press_down = true;
    } else if app.motion.press_down != want_down {
        app.motion.press_start = app.motion.press_val;
        app.motion.press_at = now;
        app.motion.press_down = want_down;
    }
    if app.motion.press_id > 0 {
        let pdt: f32 = now - app.motion.press_at;
        let pt = cubic_progress(pdt / 50.0, 0.165, 0.84, 0.44, 1.0);
        let ptarget = if app.motion.press_down { 1.0 } else { 0.0 };
        app.motion.press_val = app.motion.press_start + (ptarget - app.motion.press_start) * pt;
        let pfound = tree.ids.get(app.motion.press_id);
        if pdt < 50.0 || app.motion.press_down {
            if pdt < 50.0 { active = true; }
            if pfound {
                let pidx: i64 = pfound;
                let pe = ui.records[pidx].element;
                if pe.action == app.motion.press_action && press_feedback_target(pe) {
                    ui.records[pidx].element.visual_scale = clamp(1.0 - 0.02 * app.motion.press_val, 0.98, 1.0);
                }
            }
        } else {
            if pfound { let pidx: i64 = pfound; ui.records[pidx].element.visual_scale = 1.0; }
            app.motion.press_id = 0;
            app.motion.press_val = 0.0;
        }
    }

    var i = app.hover_tracks.len;
    while i > 0 {
        i--;
        let track = app.hover_tracks[i];
        let found = tree.ids.get(track.id);
        var keep = false;
        if found {
            let idx: i64 = found;
            let e = ui.records[idx].element;
            if e.action == track.action && e.has_hover && !e.disabled && !e.busy {
                if rebuilt {
                    app.hover_tracks[i].original = e.background.first;
                    app.hover_tracks[i].highlight = e.hover_fill;
                }
                let base = app.hover_tracks[i].original;
                let highlight = app.hover_tracks[i].highlight;
                ui.records[idx].element.background.first = base;
                ui.records[idx].element.hover_fill = highlight;
                let over = state.hover == e.id || tree.contains_target(e.id, state.hover);
                let running = button_sample(app.hover_tracks[i],over,now,false);
                keep = running || over;
                if running {
                    active = true;
                    let fill=button_hover_fill(base,highlight,app.hover_tracks[i].strength);
                    if over { ui.records[idx].element.hover_fill = fill; }
                    else { ui.records[idx].element.background.first = fill; }
                }
            }
        }
        if !keep {
            let last = app.hover_tracks.len-1;
            if last != i { app.hover_tracks[i] = app.hover_tracks[last]; }
            let _ = app.hover_tracks.pop();
        }
    }
    active
}
