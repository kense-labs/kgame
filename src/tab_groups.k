namespace kgame;
import kgpui;
import gfx;
import math;
import std;

// Positive payloads move tabs. Negative payloads detach one shell by key.
let TAB_DRAG_KIND: i64 = 1;
let PANE_NODE: i64 = 70000000;
let TAB_NODE: i64 = 60000000;
let ACT_TAB_NEXT: i64 = 510;
let ACT_TAB_PREVIOUS: i64 = 511;
let ACT_TAB_KIND_NEXT: i64 = 512;
let ACT_TAB_KIND_PREVIOUS: i64 = 513;
let ACT_TAB_RECENT: i64 = 514;

struct PaneMemory {
    saved: bool = false,
    active: i64[PANE_LIMIT] = [-1;PANE_LIMIT],
    nested_focus: i64 = 0,
    tree: PaneTree = PaneTree { .. },
    focus: i64 = 0,
    mode: SplitLayout = SplitLayout.Single,
    horizontal: f32 = 0.54,
    vertical: f32 = 0.50,
}

fn remember_groups(app: AppState&) {
    let wi = find_worktree_idx(app,app.active_worktree_id);
    if wi < 0 { return; }
    var selected: i64[PANE_LIMIT] = [-1;PANE_LIMIT];
    for g in 0..PANE_LIMIT { selected[g]=active_tab_id_for_group(app,g); }
    app.worktrees[wi].panes = PaneMemory {
        saved: true, active: selected, nested_focus: app.nested_focus, tree: app.pane_tree,
        focus: app.focused_group, mode: app.split_layout,
        horizontal: app.split_ratio, vertical: app.right_split_ratio,
    };
}

fn restore_groups(app: AppState&, wi: i64) {
    let memory = app.worktrees[wi].panes;
    if !memory.saved { return; }
    app.split_layout = memory.mode;
    app.pane_tree = memory.tree;
    app.nested_focus=memory.nested_focus;
    app.split_ratio = memory.horizontal;
    app.right_split_ratio = memory.vertical;
    for g in 0..PANE_LIMIT {
        let id = memory.active[g];
        let idx = find_tab_idx(app,id);
        if id < 0 || (idx>=0 && app.tabs[idx].group == g && app.tabs[idx].worktree_id == app.active_worktree_id) {
            set_active_tab_for_group(app,g,id);
        }
    }
    app.focused_group = if group_visible(compute_effective_layout(app),memory.focus) { memory.focus } else { 0 };
    app.active_editor_id = ED_NONE;
    let idx = find_tab_idx(app,active_tab_id_for_group(app,app.focused_group));
    if idx < 0 { return; }
    let tab = app.tabs[idx];
    if tab.kind == PaneKind.Editor && tab.file_idx >= 0 && tab.file_idx < app.documents.len && !is_photo(app,tab.file_idx) {
        let path = str(app.txt(app.documents[tab.file_idx].path));
        if load_file_into_code_editor(app,str(active_worktree_dir(app)),path) { app.active_editor_id = ED_CODE; }
    } else if tab.kind == PaneKind.Terminal {
        bind_terminal_input(app,selected_shell(app,tab.id));
        app.pty_focused = true;
    } else if tab.kind == PaneKind.Chat {
        bind_composer(app,tab.session_id);
        app.active_editor_id = ED_COMPOSER;
    }
}

// Collapsing a split must rebind the visible chat without taking input away
// from a terminal, file or browser that just opened beside it.
fn sync_visible_group(app: AppState&) {
    if app.top_view != TopView.Workspace || app.apps_fullscreen || app.focused_group == 0 ||
       group_visible(compute_effective_layout(app), app.focused_group) { return; }
    app.focused_group = 0;
    if app.apps_panel_open && (app.pty_focused || app.active_editor_id != ED_COMPOSER) ||
       app.palette_open || app.create_modal_open || app.github_login_open || app.floating_terminal_open {
        let ti = find_tab_idx(app, app.active_tab_g0);
        if ti >= 0 && app.tabs[ti].kind == PaneKind.Chat { bind_composer(app, app.tabs[ti].session_id); }
    } else {
        let _ = handle_action(app, ACT_FOCUS_GROUP_BASE, app.motion.now_ms);
    }
}

fn cycle_tab(app: AppState&, act: i64, now: i64) -> bool {
    if app.create_modal_open || app.top_view != TopView.Workspace { return false; }
    let g = app.focused_group;
    let web = current_web(app);
    let browser = web >= 0 && app.active_editor_id != ED_COMPOSER;
    let current = if browser { app.web_tabs[web].tab } else { active_tab_id_for_group(app,g) };
    let idx = find_tab_idx(app,current);
    if idx < 0 { return false; }
    let same = act == ACT_TAB_KIND_NEXT || act == ACT_TAB_KIND_PREVIOUS;
    let step = if act == ACT_TAB_PREVIOUS || act == ACT_TAB_KIND_PREVIOUS { -1 } else { 1 };
    var recent = -1;
    var latest = -1;
    for d in 1..app.tabs.len {
        let i = (idx+app.tabs.len+step*d)%app.tabs.len;
        let tab = app.tabs[i];
        if tab.worktree_id != app.active_worktree_id { continue; }
        // Apps live in the same backing store but not in the chat tab order.
        if browser && tab.kind != PaneKind.Browser { continue; }
        if app.tabs[idx].kind == PaneKind.Chat && tab.kind != PaneKind.Chat { continue; }
        if act == ACT_TAB_RECENT {
            if (browser || group_visible(compute_effective_layout(app),tab.group)) && tab.visited > latest {
                latest = tab.visited;
                recent = tab.id;
            }
        } else if (browser || tab.group == g) && (!same || tab.kind == app.tabs[idx].kind) {
            return select_tab(app,tab.id,now);
        }
    }
    recent > 0 && select_tab(app,recent,now)
}

// Insert immediately before a tab, or after the group's last tab. Move the
// tab record itself, preserving its terminal, document and conversation ids.
fn relocate_tab(app: AppState&, tid: i64, group: i64, before: i64, now: i64) -> bool {
    let idx = find_tab_idx(app,tid);
    if idx < 0 || group < 0 || group >= PANE_LIMIT || app.tabs[idx].pinned || app.tabs[idx].worktree_id != app.active_worktree_id { return false; }
    if before == tid { return select_tab(app,tid,now); }
    var moved = app.tabs[idx];
    let old = moved.group;
    var replacement = -1;
    var last = -1;
    var dest = -1;
    for i in app.tabs.len {
        let t = app.tabs[i];
        if t.worktree_id != moved.worktree_id || i == idx { continue; }
        if t.group == group {
            last = i;
            if t.id == before { dest = i; }
        }
        if t.group == old && (replacement < 0 || i < idx) { replacement = t.id; }
    }
    if before > 0 && dest < 0 { return false; }
    if dest < 0 { dest = if last >= 0 { last+1 } else { app.tabs.len }; }
    if idx < dest { dest--; }
    if old != group && active_tab_id_for_group(app,old)==tid { set_active_tab_for_group(app,old,replacement); }
    moved.group = group;
    var cursor = idx;
    while cursor < dest { app.tabs[cursor] = app.tabs[cursor+1]; cursor++; }
    while cursor > dest { app.tabs[cursor] = app.tabs[cursor-1]; cursor--; }
    app.tabs[dest] = moved;
    let _ = select_tab(app,tid,now);
    remember_groups(app);
    true
}

struct TabDrop {
    group: i64 = -1,
    before: i64 = -1,
    source_leaf: i64 = -1,
    down: bool = false,
    split: SplitLayout = SplitLayout.Single,
    preview: kgpui::Rect = kgpui::Rect { .. },
    insert: bool = false,
}

fn drop_position(app: AppState&, tree: kgpui::Tree&, pos: kgpui::Point) -> TabDrop {
    let eff = compute_effective_layout(app);
    for g in 0..PANE_LIMIT {
        if !group_visible(eff,g) { continue; }
        let pane = element_rect(tree,PANE_NODE+g);
        if !kgpui::inside(pane,pos.x,pos.y) { continue; }
        if pos.y < pane.y+TABBAR_H {
            var x = pane.x+8.0;
            var before = -1;
            for tab in app.tabs {
                if tab.group != g || tab.worktree_id != app.active_worktree_id { continue; }
                let rect = element_rect(tree,TAB_NODE+tab.id);
                if rect.w < 1 { continue; }
                if pos.x < rect.x+rect.w*0.5 && !tab.pinned {
                    before = tab.id;
                    x = rect.x-3.0;
                    break;
                }
                x = rect.x+rect.w+2.0;
            }
            return TabDrop { group: g, before: before, insert: true,
                preview: kgpui::Rect { x,pane.y+6,2.5,TABBAR_H-12 }, .. };
        }
        let dx = pane.x+pane.w-pos.x;
        let dy = pane.y+pane.h-pos.y;
        let right = dx < min(100.0,pane.w*0.22);
        let bottom = dy < min(100.0,pane.h*0.25);
        var region = kgpui::Rect { pane.x+5,pane.y+TABBAR_H+4,pane.w-10,max(1.0,pane.h-TABBAR_H-9) };
        if right || bottom {
            let down=bottom && (!right || dy<dx);
            var panes=current_tree(app);
            if append_cut(panes,g,down,0.5) && tree_fits(app,panes) {
                let mode=if panes.count==1 { if down { SplitLayout.SplitVertical } else { SplitLayout.SplitHorizontal } }
                    else { SplitLayout.Nested };
                var plan=PanePlan { .. };
                plan_panes(panes,eff.center_w-(if eff.left_w>0 { 1 } else { 0 }),center_height(app),plan);
                let frame=plan.frames[panes.count];
                let origin=element_rect(tree,PANE_NODE);
                region=kgpui::Rect { origin.x+frame.x+4,origin.y+frame.y+4,frame.w-8,frame.h-8 };
                return TabDrop { group: panes.count,source_leaf:g,down:down,split:mode,preview:region, .. };
            }
        }
        if app.tab_drag.payload<0 && shell_tab(app,-app.tab_drag.payload)==active_tab_id_for_group(app,g) { return TabDrop { .. }; }
        return TabDrop { group: g,preview: region, .. };
    }
    TabDrop { .. }
}

fn cancel_tab_drag(app: AppState&) {
    let _ = app.tab_drag.cancel_drag();
    app.tab_drop = TabDrop { .. };
}

fn tab_pointer(app: AppState&, tree: kgpui::Tree&, e: gfx::Event, now: i64) -> bool {
    let pressed = e.kind == gfx::EVENT_MOUSE_BUTTON && e.down;
    let released = e.kind == gfx::EVENT_MOUSE_BUTTON && !e.down;
    let prior = app.tab_drag.phase;
    if prior == kgpui::DragPhase.Idle && !pressed { return false; }
    if app.top_view != TopView.Workspace || app.palette_open || app.create_modal_open ||
        app.permission_menu_open || app.model_menu_open || app.floating_terminal_open {
        cancel_tab_drag(app);
        return false;
    }
    let input = kgpui::WindowInput.Pointer { e.x,e.y,pressed,released,max(1,e.clicks),e.mods };
    let result = app.tab_drag.step_drag(tree,input,5.0) { id, session =>
        id >= PANE_NODE && id < PANE_NODE+PANE_LIMIT
    };
    match result {
        Dropped d => {
            let dst = drop_position(app,tree,d.position);
            app.tab_drop = TabDrop { .. };
            if dst.group < 0 { return true; }
            if d.payload<0 { let _=detach_shell(app,-d.payload,dst,now); return true; }
            let idx = find_tab_idx(app,d.payload);
            if idx < 0 || app.tabs[idx].worktree_id != app.active_worktree_id { return true; }
            if dst.source_leaf>=0 && split_leaf(app,dst.source_leaf,dst.down,now)!=dst.group { return true; }
            if dst.insert || dst.group != app.tabs[idx].group { let _ = relocate_tab(app,d.payload,dst.group,dst.before,now); }
            return true;
        },
        Cancelled => { app.tab_drop = TabDrop { .. }; return true; },
        _ => {},
    }
    if app.tab_drag.phase == kgpui::DragPhase.Active {
        app.tab_drop = drop_position(app,tree,app.tab_drag.position);
        return true;
    }
    app.tab_drag.phase == kgpui::DragPhase.Armed
}

fn draw_tab_drag(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    if app.tab_drag.phase != kgpui::DragPhase.Active { return; }
    let shell=app.tab_drag.payload<0;
    let index=find_tab_idx(app,if shell { shell_tab(app,-app.tab_drag.payload) } else { app.tab_drag.payload });
    if index < 0 { return; }
    let tab = app.tabs[index];
    let drop = app.tab_drop;
    if drop.group >= 0 {
        let r = drop.preview;
        let _ = ui.child(parent,kgpui::div(uid()).absolute().left(r.x).top(r.y).w(r.w).h(r.h)
            .rounded(if drop.insert { 1.0 } else { 10.0 })
            .bg(if drop.insert { th.codex_accent } else { th.codex_accent.with_alpha(0.12) })
            .border_1().border_color(th.codex_accent.with_alpha(0.65)));
    }
    let pt = app.tab_drag.position;
    let left = clamp(pt.x+12,6.0,app.viewport_w-182.0);
    let top = clamp(pt.y+14,4.0,app.viewport_h-42.0);
    let _ = ui.container(parent,kgpui::div(uid()).absolute().left(left).top(top).h(32).w(174).px(11).gap(7)
        .flex_row().items_center().rounded(9).bg(th.popover).border_1().border_color(th.border_strong).shadow_lg()) { u, chip =>
        let _ = el_icon(u,chip,pane_kind_icon(tab),13,th.ink_secondary);
        let _=el_label_grow(u,chip,if shell { tr(app.zh_locale,"移到新终端标签","Move to new tab") } else { app.txt(tab.title) },FS_SMALL,th.ink_primary,500);
    };
}
