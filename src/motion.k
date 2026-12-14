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
fn menu_step(m:MenuMotion&,open:bool,now:i64,reduce:bool) -> bool {
    let dt:f32=now-m.at;
    let t=cubic_progress(dt/100,0.165,0.84,0.44,1.0);
    m.value=m.start+((if m.opened { 1.0 } else { 0.0 })-m.start)*t;
    if m.opened!=open {
        m.start=m.value;
        m.at=now;
        m.opened=open;
    }
    if reduce { m.value=if open { 1.0 } else { 0.0 }; m.start=m.value; m.at=now-101; }
    now-m.at<100
}

struct MotionState {
    project_tools: ButtonMotion=ButtonMotion {..},
    sidebar_w: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    right_w: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    split_ratio: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    right_split_ratio: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },

    // Codex micro-interaction springs
    dock_header:f32=36,
    dock_session: i64 = -1,
    dock: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    cur_dock: f32 = 0,
    composer_height: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    cur_composer_height: f32 = 46.0,
    composer_focus: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    composer_ready: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    picture_mode: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    cur_picture_mode:f32=0,
    task_pos: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    cur_task_pos: f32 = 1.0,
    flow_pop:MenuMotion=MenuMotion {..}, cur_flow_pop:f32=0,
    cur_flow_kind:f32=0, cur_flow_cadence:f32=1,
    flow_kind:kgpui::AnimatedValue=kgpui::AnimatedValue {..},
    flow_cadence:kgpui::AnimatedValue=kgpui::AnimatedValue {..},
    flow_enabled:ToggleMotion,
    // A stable schedule ID keeps a deleted row from animating its successor.
    flow_switch_id:i64[64]=[0;64],
    flow_switch:ToggleMotion[64]=[ToggleMotion {..};64],
    right_tab_pos: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    create_from_pos: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    preferences:ToggleMotion[7]=[ToggleMotion {..};7],
    tab_switches:ToggleMotion[5]=[ToggleMotion {..};5],
    sw_create_more:ToggleMotion,
    view_fade: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    last_view_key: i64 = -1,

    tree_picker:kgpui::Transition=kgpui::Transition { .. },
    tree_prompt:kgpui::Transition=kgpui::Transition { .. },
    cur_tree_picker:f32=0,
    cur_tree_prompt:f32=0,
    create_modal: kgpui::Transition = kgpui::Transition { .. },
    palette_modal: kgpui::Transition = kgpui::Transition { .. },
    create_tab_pop: kgpui::Transition = kgpui::Transition { .. },
    perm_pop: MenuMotion = MenuMotion { .. },
    model_detail: kgpui::Transition = kgpui::Transition { .. },
    cur_model_detail:f32 = 0,
    model_pop: MenuMotion = MenuMotion { .. },
    floating_drawer: kgpui::Transition = kgpui::Transition { .. },
    toast_vis: kgpui::Transition = kgpui::Transition { .. },

    cur_sidebar_w: f32 = 233.0,
    cur_right_w: f32 = 296.0,
    cur_split_ratio: f32 = 0.54,
    cur_right_split_ratio: f32 = 0.50,
    cur_composer_focus: f32 = 1.0,
    cur_composer_ready: f32 = 0.0,
    cur_right_tab_pos: f32 = 2.0,
    cur_create_from_pos: f32 = 0.0,
    cur_view_fade: f32 = 1.0,

    cur_create_modal: f32 = 0.0,
    cur_palette_modal: f32 = 0.0,
    cur_create_tab_pop: f32 = 0.0,
    cur_perm_pop: f32 = 0.0,
    cur_model_pop: f32 = 0.0,
    cur_floating_drawer: f32 = 0.0,
    cur_toast: f32 = 0.0,

    now_ms: i64 = 0,
    any_spring_active: bool = false,
}

fn init_motion(m: MotionState&, sidebar_open: bool, sidebar_target: f32, right_open: bool, right_target: f32) {
    let sw = if sidebar_open { sidebar_target } else { 0.0 };
    let rw = if right_open { right_target } else { 0.0 };
    let _ = m.sidebar_w.follow(sw, 0.0, 0, true);
    let _ = m.right_w.follow(rw, 0.0, 0, true);
    let _ = m.split_ratio.follow(0.54, 0.0, 0, true);
    let _ = m.right_split_ratio.follow(0.50, 0.0, 0, true);
    let _ = m.composer_focus.follow(1.0, 0.0, 0, true);
    let _ = m.composer_ready.follow(0.0, 0.0, 0, true);
    let _ = m.task_pos.follow(1.0,0.0,0,true);
    let _ = m.right_tab_pos.follow(2.0, 0.0, 0, true);
    let _ = m.create_from_pos.follow(0.0, 0.0, 0, true);
    let initial=[true,false,false,true,true,false,false];
    for i in initial.len { let _=toggle_step(m.preferences[i],initial[i],0,true); }
    let _=toggle_step(m.sw_create_more,false,0,true);
    let _ = m.view_fade.follow(1.0, 0.0, 0, true);
    m.last_view_key = -1;

    m.create_modal.retarget(false, OMEGA_PANEL, 0, true);
    m.palette_modal.retarget(false, OMEGA_SNAPPY, 0, true);
    m.create_tab_pop.retarget(false, OMEGA_SNAPPY, 0, true);
    m.perm_pop=MenuMotion {..};
    m.model_pop=MenuMotion {..};
    m.floating_drawer.retarget(false, OMEGA_PANEL, 0, true);
    m.toast_vis.retarget(false, OMEGA_GENTLE, 0, true);
    m.cur_sidebar_w = sw;
    m.cur_right_w = rw;
    m.cur_right_tab_pos = 2.0;
    m.cur_view_fade = 1.0;
}

struct MotionTargets {
    resizing:bool=false,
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
    tree_picker:bool=false,
    tree_prompt:bool=false,
    palette_open: bool,
    create_tab_open: bool,
    perm_open: bool,
    model_open: bool,
    model_editing: bool = false,
    floating_open: bool,
    toast_open: bool,
    reduced_motion: bool,
    // Codex micro-interaction targets (with defaults for backward compatibility)
    composer_height: f32 = 46.0,
    composer_focused: bool = true,
    composer_has_text: bool = false,
    task_index: f32 = 1.0,
    flow_rows:i64=0, flow_ids:i64[64]=[0;64], flow_on:bool[64]=[false;64],
    flow_open:bool=false, flow_kind:f32=0, flow_cadence:f32=1, flow_enabled:bool=false,
    right_tab_index: f32 = 2.0,
    create_from_index: f32 = 0.0,
    dark_mode: bool = true,
    zh_locale: bool = false,
    show_status_bar: bool = true,
    tab_hidden: i64 = 0,
    create_more: bool = false,
    auto_save: bool = true,
    final_newline: bool = false,
    diff_wrap:bool=false,
    view_key: i64 = 0,
}

// Only the first local prompt moves the composer from the center to the
// bottom. Opening an existing thread should never replay this transition.
fn dock_composer(app: AppState&, sid: i64, now: i64) {
    if app.reduced_motion || app.focused_group<0 || app.focused_group>=PANE_LIMIT { return; }
    let h=app.plan.frames[app.focused_group].h;
    if h<480 || h-TABBAR_H-app.motion.cur_composer_height<306 { return; }
    for message in app.messages { if message.session_id==sid { return; } }
    let eff=compute_effective_layout(app);
    app.motion.dock_header=if blank_home(app,eff) { HEADER_H } else { TABBAR_H };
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
    m.cur_sidebar_w = clamp(sw.value, 0.0, 440.0);
    if sw.active { active = true; }

    let rw_target = if t.right_open { t.right_target } else { 0.0 };
    let rw = m.right_w.follow(rw_target, 0.24, now_ms, red || t.right_dragging);
    m.cur_right_w = clamp(rw.value, 0.0, 480.0);
    if rw.active { active = true; }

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
    let task = m.task_pos.follow(t.task_index,0.18,now_ms,red);
    m.cur_task_pos = clamp(task.value,0.0,2.0);
    if task.active { active = true; }
    let rtp = m.right_tab_pos.follow(t.right_tab_index, 0.19, now_ms, red);
    m.cur_right_tab_pos = clamp(rtp.value, 0.0, 3.0);
    if rtp.active { active = true; }

    let cfp = m.create_from_pos.follow(t.create_from_index, 0.18, now_ms, red);
    m.cur_create_from_pos = clamp(cfp.value, 0.0, 3.0);
    if cfp.active { active = true; }

    let prefs=[t.dark_mode,t.zh_locale,t.reduced_motion,t.show_status_bar,t.auto_save,t.final_newline,t.diff_wrap];
    for i in prefs.len {
        if toggle_step(m.preferences[i],prefs[i],now_ms,red) { active=true; }
    }
    for i in 0..5 {
        let visible=(t.tab_hidden & (1 << i))==0;
        if toggle_step(m.tab_switches[i],visible,now_ms,red || !t.create_tab_open) { active=true; }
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

    m.palette_modal.retarget(t.palette_open, OMEGA_SNAPPY, now_ms, red);
    let pm = m.palette_modal.transition_sample(OMEGA_SNAPPY, now_ms, red);
    m.cur_palette_modal = clamp(pm.value, 0.0, 1.0);
    if pm.active { active = true; }

    m.create_tab_pop.retarget(t.create_tab_open, OMEGA_SNAPPY, now_ms, red);
    let cp = m.create_tab_pop.transition_sample(OMEGA_SNAPPY, now_ms, red);
    m.cur_create_tab_pop = clamp(cp.value, 0.0, 1.0);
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

// Hover feedback is paint-only. Pointer targets keep their full bounds.
// Track both the outgoing and incoming element to handle quick reversals.
struct ButtonMotion {
    id: i64 = 0,
    action: i64 = 0,
    amount: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    strength: f32 = 0,
    original: kgpui::Rgba,
    highlight: kgpui::Rgba,
}

fn button_sample(track: ButtonMotion&, hovered: bool, now: i64, reduced: bool) -> bool {
    if !track.amount.ready { let _ = track.amount.follow(0,0,now,true); }
    let duration:f32=if track.action>=FLOW_NEW && track.action<FLOW_DETAIL+FLOW_LIMIT { 0.15 } else { 0.105 };
    let sample = track.amount.follow(if hovered { 1 } else { 0 },duration,now,reduced);
    track.strength = clamp(sample.value,0.0,1.0);
    sample.active
}

fn update_button_feedback(app: AppState&, tree: kgpui::Tree&, ui: kgpui::Elements&, state: kgpui::State, rebuilt: bool = true) -> bool {
    app.review.hover_action=ui.element_action(tree,state.hover);
    if app.reduced_motion || app.tab_drag.phase == kgpui::DragPhase.Active {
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
                let over = state.hover == e.id;
                let running = button_sample(app.hover_tracks[i],over,now,false);
                keep = running || over;
                if running {
                    active = true;
                    let start = if base.alpha <= 0 { highlight.with_alpha(0.0) } else { base };
                    let fill = lerp_rgba(start,highlight,app.hover_tracks[i].strength);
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
