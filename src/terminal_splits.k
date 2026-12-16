namespace kwrok;
import kgpui;
import math;
import std;

let ACT_TERM_RIGHT: i64 = 423;
let ACT_TERM_DOWN: i64 = 424;
let ACT_TERM_CLOSE: i64 = 425;
let ACT_TERM_NEXT: i64 = 426;
let ACT_TERM_ZOOM: i64 = 427;
let ACT_CLOSE_CURRENT_TAB: i64 = 428;
let ACT_SELECT_SHELL: i64 = 23000000;
// Each group reserves PANE_LIMIT positions. Keep these clear of the
// 72xxxxxx model menu rows even in a completely populated pane grid.
let TERM_CUT_NODE: i64 = 73100000;

// A tab survives closing its original shell. Keep process keys independent
// of both the workbench group and the position within the terminal tree.
struct TerminalLayout {
    tab: i64 = -1,
    tree: PaneTree = PaneTree { .. },
    keys: i64[PANE_LIMIT] = [0;PANE_LIMIT],
    focus: i64 = 0,
    zoom: bool = false,
}

fn terminal_layout_index(app: AppState&, tid: i64) -> i64 {
    for i in app.terminal_layouts.len { if app.terminal_layouts[i].tab==tid { return i; } }
    -1
}

fn terminal_layout(app: AppState&, tid: i64) -> TerminalLayout {
    let i=terminal_layout_index(app,tid);
    if i>=0 { return app.terminal_layouts[i]; }
    var layout=TerminalLayout { tab:tid, .. };
    layout.keys[0]=tid;
    layout
}

fn selected_shell(app: AppState&, tid: i64) -> i64 {
    let i=terminal_layout_index(app,tid);
    if i<0 { return tid; }
    app.terminal_layouts[i].keys[app.terminal_layouts[i].focus]
}

fn shell_tab(app: AppState&, key: i64) -> i64 {
    var owner=key;
    for layout in app.terminal_layouts {
        for i in 0..layout.tree.count+1 { if layout.keys[i]==key { return layout.tab; } }
        // The original key can now belong to a detached tab later in the list.
        if layout.tab==key { owner=-1; }
    }
    owner
}

fn focus_shell(app: AppState&, tid: i64, leaf: i64, now: i64) -> bool {
    let ti=find_tab_idx(app,tid);
    if ti<0 || app.tabs[ti].kind!=PaneKind.Terminal { return false; }
    let i=terminal_layout_index(app,tid);
    if leaf<0 || leaf>(if i<0 { 0 } else { app.terminal_layouts[i].tree.count }) { return false; }
    if i>=0 { app.terminal_layouts[i].focus=leaf; }
    if app.apps_panel_open && app.apps_tab==AppsTab.Terminal && app.tabs[ti].worktree_id==app.active_worktree_id &&
       tid!=active_tab_id_for_group(app,app.focused_group) {
        let key=selected_shell(app,tid);
        app.visit_order++;
        app.tabs[ti].visited=app.visit_order;
        bind_terminal_input(app,key);
        app.pty_focused=true;
        app.active_editor_id=ED_NONE;
        app.floating_terminal_open=false;
        return true;
    }
    select_tab(app,tid,now)
}

fn select_shell(app: AppState&, key: i64, now: i64) -> bool {
    // A restored tab can be selected from the list before it has a PTY.
    if key<=0 { return false; }
    let tid=shell_tab(app,key);
    let layout=terminal_layout(app,tid);
    for i in 0..layout.tree.count+1 {
        if layout.keys[i]==key { return focus_shell(app,tid,i,now); }
    }
    false
}

fn plan_shells(app: AppState&, g: i64, layout: TerminalLayout, plan: PanePlan&) {
    var w = app.plan.frames[g].w;
    var h = max(1.0, app.plan.frames[g].h - TABBAR_H);
    if app.apps_panel_open && app.apps_tab == AppsTab.Terminal {
        let eff = compute_effective_layout(app);
        let rw = if app.apps_fullscreen { max(320.0, app.viewport_w - eff.left_w - (if eff.left_w >= 4.0 { 1.0 } else { 0.0 })) } else { eff.right_w };
        if rw >= 4.0 {
            w = max(1.0, rw-terminal_list_width(app,rw));
            h = max(1.0, app.viewport_h-apps_header_height(rw,apps_tab_count(app))-TERMINAL_HEADER_HEIGHT);
        }
    }
    var tree=layout.tree;
    if layout.zoom { tree.count=0; }
    plan_panes(tree,w,h,plan,264,180);
}

// If a resize hides the selected shell, show it in the last available
// rectangle. Cycling focus always reaches every shell without changing cuts.
fn visible_shell(layout: TerminalLayout, count: i64, slot: i64) -> i64 {
    if slot==count && layout.focus>count { return layout.focus; }
    slot
}

fn split_shell(app: AppState&, down: bool, now: i64) -> bool {
    let key=active_terminal_key(app);
    if key<=0 { return false; }
    let tid=shell_tab(app,key);
    let in_apps=tid!=active_tab_id_for_group(app,app.focused_group);
    let li=terminal_layout_index(app,tid);
    var layout=terminal_layout(app,tid);
    layout.zoom=false;
    if !append_cut(layout.tree,layout.focus,down,0.5) {
        show_toast(app,tr(app.zh_locale,"终端数量已达上限","Terminal pane limit reached"),false,now);
        return true;
    }
    var plan=PanePlan { .. };
    plan_shells(app,app.focused_group,layout,plan);
    if plan.count!=layout.tree.count {
        show_toast(app,tr(app.zh_locale,"请扩大终端区域或收起侧栏","Enlarge the terminal or hide a sidebar"),false,now);
        return true;
    }
    let next=alloc_id(app);
    layout.focus=layout.tree.count;
    layout.keys[layout.focus]=next;
    if li<0 { app.terminal_layouts.push(layout); } else { app.terminal_layouts[li]=layout; }
    if app.run_shells {
        let parent=terminal_index(app,key);
        if parent>=0 && app.terminals[parent].running {
            let _=refresh_terminal_directory(app.terminals[parent]);
            let dir=str(app.terminals[parent].cwd_bytes);
            let _=start_terminal(app,next,now,false,dir);
        }
    }
    if in_apps {
        bind_terminal_input(app,next);
        app.pty_focused=true;
        app.active_editor_id=ED_NONE;
        return true;
    }
    select_tab(app,tid,now)
}

fn drop_terminal_layout(app: AppState&, index: i64) {
    let last=app.terminal_layouts.len-1;
    if index!=last { app.terminal_layouts[index]=app.terminal_layouts[last]; }
    let _=app.terminal_layouts.pop();
}

fn close_terminal_tab(app: AppState&, tid: i64) {
    let layout=terminal_layout(app,tid);
    for i in 0..layout.tree.count+1 { close_terminal(app,layout.keys[i]); }
    let li=terminal_layout_index(app,tid);
    if li>=0 { drop_terminal_layout(app,li); }
}

fn shell_command(app: AppState&, act: i64, now: i64) -> bool {
    let key=active_terminal_key(app);
    if app.top_view!=TopView.Workspace || app.create_modal_open || app.floating_terminal_open || key<=0 { return false; }
    close_popovers(app);
    if act==ACT_TERM_RIGHT || act==ACT_TERM_DOWN { return split_shell(app,act==ACT_TERM_DOWN,now); }
    let tid=shell_tab(app,key);
    let in_apps=tid!=active_tab_id_for_group(app,app.focused_group);
    let layout=terminal_layout(app,tid);
    if layout.tree.count==0 {
        if act!=ACT_TERM_CLOSE { return false; }
        return close_tab(app,tid,now);
    }
    let li=terminal_layout_index(app,tid);
    if act==ACT_TERM_NEXT {
        let next_leaf=(layout.focus+1)%(layout.tree.count+1);
        if in_apps {
            app.terminal_layouts[li].focus=next_leaf;
            bind_terminal_input(app,app.terminal_layouts[li].keys[next_leaf]);
            return true;
        }
        return focus_shell(app,tid,next_leaf,now);
    }
    if act==ACT_TERM_ZOOM { app.terminal_layouts[li].zoom=!layout.zoom; return true; }
    if act!=ACT_TERM_CLOSE || !unlink_shell(app,li,layout.focus) { return false; }
    close_terminal(app,layout.keys[layout.focus]);
    if in_apps {
        bind_terminal_input(app,selected_shell(app,tid));
        return true;
    }
    select_tab(app,tid,now)
}

// Removing a pane from the tree does not itself end its process. The caller
// either closes the PTY or moves its key intact to a new terminal tab.
fn unlink_shell(app: AppState&, index: i64, leaf: i64) -> bool {
    let layout=app.terminal_layouts[index];
    var result=PaneMerge { .. };
    if !merge_plan(layout.tree,leaf,result) { return false; }
    var next=TerminalLayout { tab:layout.tab, tree:result.tree, focus:result.remap[layout.focus], .. };
    for i in 0..layout.tree.count+1 {
        if i!=leaf { next.keys[result.remap[i]]=layout.keys[i]; }
    }
    app.terminal_layouts[index]=next;
    true
}

fn detach_shell(app: AppState&, key: i64, dst: TabDrop, now: i64) -> bool {
    let tid=shell_tab(app,key);
    let ti=find_tab_idx(app,tid);
    let li=terminal_layout_index(app,tid);
    if ti<0 || li<0 || dst.group<0 || dst.group>=PANE_LIMIT { return false; }
    let tab=app.tabs[ti];
    let layout=app.terminal_layouts[li];
    if layout.tree.count<1 || tab.worktree_id!=app.active_worktree_id || active_tab_id_for_group(app,tab.group)!=tid ||
        (!dst.insert && dst.group==tab.group) { return false; }
    var leaf: i64=-1;
    for i in 0..layout.tree.count+1 { if layout.keys[i]==key { leaf=i; break; } }
    if leaf<0 { return false; }
    if dst.before>0 {
        let before=find_tab_idx(app,dst.before);
        if before<0 || app.tabs[before].group!=dst.group || app.tabs[before].worktree_id!=tab.worktree_id { return false; }
    }
    if dst.source_leaf>=0 {
        if split_leaf(app,dst.source_leaf,dst.down,now)!=dst.group { return false; }
    } else if !group_visible(compute_effective_layout(app),dst.group) { return false; }
    if !unlink_shell(app,li,leaf) { return false; }
    let id=create_terminal_tab(app,dst.group,tab.session_id);
    var detached=TerminalLayout { tab:id, .. };
    detached.keys[0]=key;
    app.terminal_layouts.push(detached);
    relocate_tab(app,id,dst.group,dst.before,now)
}

fn start_shell_resize(app: AppState&, tree: kgpui::Tree&, x: f32, y: f32, clicks: i64) -> bool {
    if app.top_view!=TopView.Workspace || app.create_modal_open || app.model_menu_open || app.palette_open ||
       app.permission_menu_open || app.floating_terminal_open { return false; }
    if app.apps_panel_open && app.apps_tab == AppsTab.Terminal {
        let ti = apps_find_tab_of_kind(app, PaneKind.Terminal);
        if ti >= 0 {
            let tid = app.tabs[ti].id;
            let g = app.tabs[ti].group;
            let li = terminal_layout_index(app, tid);
            if li >= 0 {
                let layout = app.terminal_layouts[li];
                var plan = PanePlan { .. };
                plan_shells(app, g, layout, plan);
                var i = plan.count;
                while i > 0 {
                    if hit_element_bounds(tree, TERM_CUT_NODE + g * PANE_LIMIT + i, x, y) {
                        if clicks >= 2 { app.terminal_layouts[li].tree.cuts[i].ratio = 0.5; return true; }
                        app.drag_target = DragTarget.TerminalCut;
                        app.drag_terminal_tab = tid;
                        app.drag_cut = i;
                        app.drag_start_x = x;
                        app.drag_start_y = y;
                        app.drag_start_val = clamp(layout.tree.cuts[i].ratio, plan.minimum[i], plan.maximum[i]);
                        return true;
                    }
                    i--;
                }
            }
        }
    }
    for g in 0..app.plan.count+1 {
        let tid=active_tab_id_for_group(app,g);
        let li=terminal_layout_index(app,tid);
        if li<0 { continue; }
        let layout=app.terminal_layouts[li];
        var plan=PanePlan { .. };
        plan_shells(app,g,layout,plan);
        var i=plan.count;
        while i>0 {
            if hit_element_bounds(tree,TERM_CUT_NODE+g*PANE_LIMIT+i,x,y) {
                if clicks>=2 { app.terminal_layouts[li].tree.cuts[i].ratio=0.5; return true; }
                app.drag_target=DragTarget.TerminalCut;
                app.drag_terminal_tab=tid;
                app.drag_cut=i;
                app.drag_start_x=x;
                app.drag_start_y=y;
                app.drag_start_val=clamp(layout.tree.cuts[i].ratio,plan.minimum[i],plan.maximum[i]);
                return true;
            }
            i--;
        }
    }
    false
}

fn resize_shell(app: AppState&, dx: f32, dy: f32) {
    let li=terminal_layout_index(app,app.drag_terminal_tab);
    let ti=find_tab_idx(app,app.drag_terminal_tab);
    if li<0 || ti<0 { return; }
    let g=app.tabs[ti].group;
    let in_apps = app.apps_panel_open && app.apps_tab == AppsTab.Terminal && apps_find_tab_of_kind(app, PaneKind.Terminal) == ti;
    if !in_apps && (g<0 || g>app.plan.count || active_tab_id_for_group(app,g)!=app.drag_terminal_tab) { return; }
    var plan=PanePlan { .. };
    plan_shells(app,g,app.terminal_layouts[li],plan);
    let i=app.drag_cut;
    if i<1 || i>plan.count || plan.spans[i]<=0 { return; }
    let distance=if plan.down[i] { dy } else { dx };
    app.terminal_layouts[li].tree.cuts[i].ratio=clamp(app.drag_start_val+distance/plan.spans[i],plan.minimum[i],plan.maximum[i]);
}
