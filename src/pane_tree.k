namespace kgame;
import kgpui;
import math;
import std;

// A split replaces one leaf with a pair. The original group remains on
// the left or top. The other child has the ordinal of the new cut.
// Thus a valid history cannot contain cycles, missing parents or aliases.
let PANE_LIMIT: i64 = 32;
let PANE_MIN_W: f32 = 316;
let PANE_MIN_H: f32 = 238;
let CUT_NODE: i64 = 71000000;
let ACT_SPLIT_RIGHT: i64 = 600;
let ACT_SPLIT_DOWN: i64 = 601;
let ACT_JOIN_PANE: i64 = 602;
let ACT_RESTORE_NESTED: i64 = 603;
let ACT_CLOSE_EDITORS: i64 = 604;
let ACT_CLOSE_SIDE_CHAT: i64 = 4520; // + group

struct PaneCut {
    target: i64 = 0,
    down: bool = false,
    ratio: f32 = 0.5,
}
struct PaneTree {
    count: i64 = 0,
    cuts: PaneCut[PANE_LIMIT] = [PaneCut { .. };PANE_LIMIT],
}
struct PanePlan {
    count: i64 = 0,
    frames: kgpui::Rect[PANE_LIMIT] = [kgpui::Rect { .. };PANE_LIMIT],
    seams: kgpui::Rect[PANE_LIMIT] = [kgpui::Rect { .. };PANE_LIMIT],
    down: bool[PANE_LIMIT] = [false;PANE_LIMIT],
    spans: f32[PANE_LIMIT] = [0;PANE_LIMIT],
    minimum: f32[PANE_LIMIT] = [0;PANE_LIMIT],
    maximum: f32[PANE_LIMIT] = [0;PANE_LIMIT],
    right: i64 = 0,
    bottom: i64 = 0,
}

fn append_cut(panes: PaneTree&, target: i64, down: bool, ratio: f32) -> bool {
    if target<0 || target>panes.count || panes.count+1>=PANE_LIMIT || ratio<0.01 || ratio>0.99 { return false; }
    panes.count++;
    panes.cuts[panes.count]=PaneCut { target,down,ratio };
    true
}

fn current_tree(app: AppState&, animated: bool = false) -> PaneTree {
    if app.split_layout==SplitLayout.Nested { return app.pane_tree; }
    var panes=PaneTree { .. };
    let x=if animated { app.motion.cur_split_ratio } else { app.split_ratio };
    let y=if animated { app.motion.cur_right_split_ratio } else { app.right_split_ratio };
    if app.split_layout==SplitLayout.SplitVertical { let _=append_cut(panes,0,true,y); }
    if app.split_layout==SplitLayout.SplitHorizontal {
        let _=append_cut(panes,0,false,x);
    }
    panes
}

fn store_tree(app: AppState&, panes: PaneTree) {
    if app.split_layout==SplitLayout.Nested { app.pane_tree=PaneTree { .. }; }
    if panes.count==0 { app.split_layout=SplitLayout.Single; return; }
    let first=panes.cuts[1];
    let eff=compute_effective_layout(app);
    let compact=(!first.down && eff.center_w<720) || (first.down && app.viewport_h<520);
    if !compact && panes.count==1 && first.ratio>=0.28 && first.ratio<=0.72 {
        if first.down { app.right_split_ratio=first.ratio; app.split_layout=SplitLayout.SplitVertical; }
        else { app.split_ratio=first.ratio; app.split_layout=SplitLayout.SplitHorizontal; }
    } else { app.pane_tree=panes; app.split_layout=SplitLayout.Nested; }
}

// Fold newest cuts only while space is constrained. No saved divider
// position, group membership or tab selection is rewritten by resizing.
fn plan_panes(panes: PaneTree&, width: f32, height: f32, plan: PanePlan&, min_width: f32=PANE_MIN_W, min_height: f32=PANE_MIN_H) {
    var min_w: f32[PANE_LIMIT] = [PANE_MIN_W;PANE_LIMIT];
    var min_h: f32[PANE_LIMIT] = [PANE_MIN_H;PANE_LIMIT];
    var count=panes.count;
    while count>0 {
        for i in 0..count+1 { min_w[i]=min_width; min_h[i]=min_height; }
        var i=count;
        while i>0 {
            let cut=panes.cuts[i];
            let g=cut.target;
            if cut.down {
                plan.minimum[i]=min_h[g]; plan.maximum[i]=min_h[i];
                min_h[g]+=1+min_h[i]; min_w[g]=max(min_w[g],min_w[i]);
            } else {
                plan.minimum[i]=min_w[g]; plan.maximum[i]=min_w[i];
                min_w[g]+=1+min_w[i]; min_h[g]=max(min_h[g],min_h[i]);
            }
            i--;
        }
        if width>=min_w[0] && height>=min_h[0] { break; }
        count--;
    }
    plan.count=count;
    plan.right=0;
    plan.bottom=0;
    plan.frames[0]=kgpui::Rect { 0,0,width,height };
    for i in 1..count+1 {
        let cut=panes.cuts[i];
        let g=cut.target;
        let box=plan.frames[g];
        let span=(if cut.down { box.h } else { box.w })-1;
        let a=clamp(round(span*cut.ratio),plan.minimum[i],span-plan.maximum[i]);
        plan.down[i]=cut.down;
        plan.spans[i]=span;
        plan.minimum[i]/=span;
        plan.maximum[i]=1-plan.maximum[i]/span;
        if cut.down {
            plan.frames[g].h=a;
            plan.seams[i]=kgpui::Rect { box.x,box.y+a,box.w,1 };
            plan.frames[i]=kgpui::Rect { box.x,box.y+a+1,box.w,span-a };
            if g==plan.bottom { plan.bottom=i; }
        } else {
            plan.frames[g].w=a;
            plan.seams[i]=kgpui::Rect { box.x+a,box.y,1,box.h };
            plan.frames[i]=kgpui::Rect { box.x+a+1,box.y,span-a,box.h };
            if g==plan.right { plan.right=i; }
        }
    }
}

fn center_height(app: AppState&) -> f32 {
    max(1.0,app.viewport_h)
}

fn tree_fits(app: AppState&, panes: PaneTree&) -> bool {
    let eff=compute_effective_layout(app);
    var plan=PanePlan { .. };
    plan_panes(panes,eff.center_w-(if eff.left_w>0 { 1 } else { 0 }),center_height(app),plan);
    plan.count==panes.count
}

fn split_leaf(app: AppState&, group: i64, down: bool, now: i64) -> i64 {
    var panes=current_tree(app);
    if !append_cut(panes,group,down,0.50) || !tree_fits(app,panes) {
        show_toast(app,tr(app.zh_locale,"当前空间不足，请扩大窗口或收起侧栏","Make room by enlarging the window or hiding a sidebar"),false,now);
        return -1;
    }
    store_tree(app,panes);
    panes.count
}

fn start_cut_resize(app: AppState&, tree: kgpui::Tree&, x: f32, y: f32, clicks: i64) -> bool {
    if app.top_view!=TopView.Workspace || app.create_modal_open || app.model_menu_open ||
       app.permission_menu_open || app.floating_terminal_open { return false; }
    var i=app.plan.count;
    while i>0 {
        let down=app.plan.down[i];
        if hit_element_bounds(tree,CUT_NODE+i,x,y) {
            if clicks>=2 {
                if app.split_layout==SplitLayout.Nested { app.pane_tree.cuts[i].ratio=0.5; }
                else if down { app.right_split_ratio=0.5; }
                else { app.split_ratio=0.5; }
                return true;
            }
            app.drag_target=DragTarget.PaneCut;
            app.drag_cut=i;
            app.drag_start_x=x;
            app.drag_start_y=y;
            let ratio=if app.split_layout==SplitLayout.Nested { app.pane_tree.cuts[i].ratio }
                else if down { app.motion.cur_right_split_ratio } else { app.motion.cur_split_ratio };
            app.drag_start_val=clamp(ratio,app.plan.minimum[i],app.plan.maximum[i]);
            return true;
        }
        i--;
    }
    false
}

fn resize_cut(app: AppState&, dx: f32, dy: f32) {
    let i=app.drag_cut;
    if i<1 || i>app.plan.count || app.plan.spans[i]<=0 { return; }
    let distance=if app.plan.down[i] { dy } else { dx };
    let ratio=clamp(app.drag_start_val+distance/app.plan.spans[i],app.plan.minimum[i],app.plan.maximum[i]);
    if app.split_layout==SplitLayout.Nested { app.pane_tree.cuts[i].ratio=ratio; }
    else if app.plan.down[i] { app.right_split_ratio=clamp(ratio,0.28,0.72); }
    else { app.split_ratio=clamp(ratio,0.28,0.72); }
}

// Remove a leaf by splicing its sibling into its parent. Replaying the
// remaining cuts in order also produces the remapping for surviving tabs.
struct PaneMerge {
    tree: PaneTree = PaneTree { .. },
    remap: i64[PANE_LIMIT] = [0;PANE_LIMIT],
    neighbor: i64 = 0,
}

fn merge_plan(old: PaneTree, group: i64, result: PaneMerge&) -> bool {
    if old.count==0 || group<0 || group>old.count { return false; }
    var removed=old.count;
    while removed>group && old.cuts[removed].target!=group { removed--; }
    let parent=old.cuts[removed].target;
    let neighbor=if removed==group { parent } else { removed };
    var remap: i64[PANE_LIMIT] = [0;PANE_LIMIT];
    for i in 0..PANE_LIMIT { remap[i]=i; }
    var panes=PaneTree { .. };
    for i in 1..old.count+1 {
        let cut=old.cuts[i];
        if i==removed { remap[i]=parent; continue; }
        if !append_cut(panes,remap[cut.target],cut.down,cut.ratio) { return false; }
        remap[i]=panes.count;
    }
    result=PaneMerge { panes,remap,neighbor };
    true
}

fn join_leaf(app: AppState&, group: i64, now: i64, closing:bool=false) -> bool {
    let old=current_tree(app);
    var result=PaneMerge { .. };
    if !merge_plan(old,group,result) { return false; }
    let remap=result.remap;
    let neighbor=result.neighbor;
    let panes=result.tree;
    let focused=active_tab_id_for_group(app,group);
    let other=active_tab_id_for_group(app,neighbor);
    var tabs: i64[PANE_LIMIT] = [-1;PANE_LIMIT];
    for i in 0..old.count+1 {
        if i!=group { tabs[remap[i]]=active_tab_id_for_group(app,i); }
    }
    let dst=remap[group];
    tabs[dst]=if focused>0 && (!closing || other<1) { focused } else { other };
    let focus=if closing && app.focused_group!=group { remap[app.focused_group] } else { dst };
    for i in app.tabs.len {
        let t=app.tabs[i];
        if t.worktree_id==app.active_worktree_id && t.group>=0 && t.group<=old.count {
            app.tabs[i].group=remap[t.group];
        }
    }
    for g in 0..old.count+1 { set_active_tab_for_group(app,g,tabs[g]); }
    store_tree(app,panes);
    app.focused_group=focus;
    restore_workspace_focus(app,now);
    remember_groups(app);
    true
}

// Closing a split differs from merging it: keep the adjacent conversation
// visible. restore_workspace_focus parks the old draft before rebinding.
// The chat remains in the session list, including any live provider job.
fn close_side_chat(app:AppState&,group:i64,now:i64) -> bool {
    if group<=0 || app.top_view!=TopView.Workspace || app.create_modal_open || app.floating_terminal_open ||
       ed_composer.composing || talk_input_locked() || !group_visible(compute_effective_layout(app),group) { return false; }
    let tid=active_tab_id_for_group(app,group);
    let idx=find_tab_idx(app,tid);
    if idx<0 || app.tabs[idx].group!=group || app.tabs[idx].worktree_id!=app.active_worktree_id ||
       app.tabs[idx].kind!=PaneKind.Chat { return false; }
    close_popovers(app);
    if !join_leaf(app,group,now,true) { return false; }
    let after=find_tab_idx(app,tid);
    if after>=0 && !app.tabs[after].pinned && active_tab_id_for_group(app,app.tabs[after].group)!=tid {
        remove_tab_at(app.tabs,after);
    }
    return true;
}

fn pane_command(app: AppState&, group: i64, act: i64, now: i64) -> bool {
    close_popovers(app);
    if app.top_view!=TopView.Workspace || !group_visible(compute_effective_layout(app),group) { return false; }
    if act==ACT_JOIN_PANE { return join_leaf(app,group,now); }
    if ed_composer.composing || talk_input_locked() { return false; }
    let previous_layout=app.split_layout;
    let previous_tree=app.pane_tree;
    let previous_focus=app.focused_group;
    let next=split_leaf(app,group,act==ACT_SPLIT_DOWN,now);
    if next<0 { return true; }
    let tab=find_tab_idx(app,active_tab_id_for_group(app,next));
    app.focused_group=next;
    if tab<0 || app.tabs[tab].kind!=PaneKind.Chat || app.tabs[tab].worktree_id!=app.active_worktree_id {
        // A painted fallback chat has no input owner. Create a real independent
        // session or undo the split when the Kar store is unavailable.
        let before=app.sessions.len;
        let _=new_chat(app,now);
        if app.sessions.len==before {
            app.split_layout=previous_layout;
            app.pane_tree=previous_tree;
            app.focused_group=previous_focus;
            return true;
        }
    }
    restore_workspace_focus(app,now);
    remember_groups(app);
    true
}

fn restore_nested(app: AppState&, now: i64) -> bool {
    if app.top_view!=TopView.Workspace || app.pane_tree.count<1 { return false; }
    close_popovers(app);
    app.split_layout=SplitLayout.Nested;
    let layout=compute_effective_layout(app);
    let focus=clamp(app.nested_focus,0,app.pane_tree.count);
    app.focused_group=if group_visible(layout,focus) { focus } else { 0 };
    restore_workspace_focus(app,now);
    remember_groups(app);
    true
}

// Closing editors must not change which worktree owns a draft. Keep
// unsaved tabs (including disk conflicts) even if other files can close.
fn close_worktree_editors(app: AppState&, now: i64) -> bool {
    if app.top_view!=TopView.Workspace || app.create_modal_open || app.palette_open { return false; }
    var left=0;
    var closed=0;
    let focus=app.focused_group;
    let current=active_tab_id_for_group(app,focus);
    var i=app.tabs.len;
    while i>0 {
        i--;
        let tab=app.tabs[i];
        if tab.worktree_id!=app.active_worktree_id || tab.kind!=PaneKind.Editor || tab.file_idx<0 { continue; }
        let di=tab.file_idx;
        if app.auto_save && app.documents[di].due>0 { let _=save_document(app,di,now,false); }
        if app.documents[di].dirty || (di==app.editor_doc && (app.editor_file_dirty || ed_code.composing)) {
            left++;
            continue;
        }
        if di==app.editor_doc { park_document(app); }
        if active_tab_id_for_group(app,tab.group)==tab.id { set_active_tab_for_group(app,tab.group,-1); }
        remove_tab_at(app.tabs,i);
        closed++;
    }
    if closed>0 {
        app.watch_reset=true;
        for t in app.tabs {
            if t.worktree_id==app.active_worktree_id && active_tab_id_for_group(app,t.group)<0 {
                set_active_tab_for_group(app,t.group,t.id);
            }
        }
        if current!=active_tab_id_for_group(app,focus) { restore_workspace_focus(app,now); }
        remember_groups(app);
    }
    if left>0 { show_toast(app,str(left,tr(app.zh_locale," 个文件尚未保存，已保留"," unsaved file tabs kept open")),false,now); }
    true
}
