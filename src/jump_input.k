namespace kwrok;
import std;
import gfx;
import kgpui;

let JUMP_PANEL:i64=9320;
let JUMP_ROW:i64=150000000;
fn jump_node(action:i64) -> i64 {
    JUMP_ROW+(if jump_action_id(action) { 6000000+action-ACT_JUMP_FILTER } else { action })
}

// Slot actions only live as long as the current list and viewport. The node
// itself is keyed by the destination, so pointer capture can't move to a
// replacement row between mouse-down and release.
fn jump_click(slot:i64) -> i64 { ACT_JUMP_CLICK+jump.generation*20+slot }
fn jump_start(app:AppState&) -> i64 {
    let cap=jump_capacity(app);
    let next=clamp(jump.first,max(0,app.palette_selected-cap+1),max(0,min(app.palette_selected,app.pick_rows.len-cap)));
    if next!=jump.first {
        jump.first=next;
        jump.generation=(jump.generation+1)%25000;
    }
    jump.first
}
fn jump_select_action(app:AppState&,action:i64) {
    for i in app.pick_rows.len {
        if app.pick_rows[i].action==action { app.palette_selected=i; return; }
    }
}
fn jump_toggle_filter(app:AppState&,changed:bool=false) {
    app.text_drag.id=ED_NONE;
    app.active_editor_id=ED_SEARCH;
    jump.first=0;
    if !jump.filter {
        jump.saved.clear();
        jump.saved.append(ed_search.text);
        jump.selection=ed_search.selection;
        let i=app.palette_selected;
        jump.restore=if i>=0 && i<app.pick_rows.len { app.pick_rows[i].action } else { -1 };
        jump.filter=true;
        editor_set(ED_SEARCH,"");
        picker_refresh(app);
        if app.pick_rows.len>1 { app.palette_selected=1; }
    } else {
        jump.filter=false;
        editor_set(ED_SEARCH,jump.saved);
        let _=ed_search.select_range(jump.selection.anchor,jump.selection.cursor);
        jump.saved.clear();
        if changed { jump_collapse(); }
        picker_refresh(app);
        if !changed { jump_select_action(app,jump.restore); }
    }
}
fn jump_drop_scope(i:i64) {
    for j in i..jump.scope.len-1 { jump.scope[j]=jump.scope[j+1]; }
    let _=jump.scope.pop();
}
fn jump_remove_scope(app:AppState&,i:i64) -> bool {
    if i<0 || i>=jump.scope.len { return false; }
    jump_drop_scope(i);
    jump_collapse();
    picker_refresh(app);
    true
}
fn jump_target_valid(app:AppState&,action:i64) -> bool {
    var owner= -1;
    if action>=ACT_SELECT_WT_BASE && action<ACT_REMOVE_WT_BASE {
        owner=action-ACT_SELECT_WT_BASE;
    } else if action>=ACT_SELECT_SESS_BASE && action<ACT_SELECT_TAB_BASE {
        let i=find_session_idx(app,action-ACT_SELECT_SESS_BASE);
        if i<0 || app.sessions[i].archived { return false; }
        owner=app.sessions[i].worktree_id;
    } else if action>=ACT_SELECT_TAB_BASE && action<ACT_CLOSE_TAB_BASE {
        let i=find_tab_idx(app,action-ACT_SELECT_TAB_BASE);
        if i<0 { return false; }
        let t=app.tabs[i];
        owner=t.worktree_id;
        if t.kind==PaneKind.Chat {
            let si=find_session_idx(app,t.session_id);
            if si<0 || app.sessions[si].archived || app.sessions[si].worktree_id!=owner { return false; }
        }
    }
    let i=find_worktree_idx(app,owner);
    i>=0 && jump_in_scope(app.worktrees[i].project_id)
}

fn jump_choose(app:AppState&,i:i64,now:i64) -> bool {
    if !jump_active(app) || ed_search.composing || app.pick_revision!=ed_search.revision ||
       i<0 || i>=app.pick_rows.len { return false; }
    let action=app.pick_rows[i].action;
    if jump.filter {
        if action==ACT_JUMP_ALL { jump.scope.clear(); }
        else {
            let slot=action-ACT_JUMP_SCOPE;
            if slot<0 || slot>=jump.projects.len { return false; }
            let pid=jump.projects[slot].id;
            if find_project_idx(app,pid)<0 { return false; }
            let was=jump_scope_index(pid);
            if was>=0 { jump_drop_scope(was); } else { jump.scope.push(pid); }
        }
        jump_toggle_filter(app,true);
        return true;
    }
    if action==ACT_JUMP_RECENT || action==ACT_JUMP_TABS || action==ACT_JUMP_TREES {
        jump.expanding=action;
        if action==ACT_JUMP_RECENT { jump.all_recent=true; }
        if action==ACT_JUMP_TABS { jump.more_tabs+=JUMP_PAGE; }
        if action==ACT_JUMP_TREES { jump.more_trees+=JUMP_PAGE; }
        picker_refresh(app);
        return true;
    }
    if action>=ACT_JUMP_PROJECT && action<ACT_JUMP_SCOPE {
        let slot=action-ACT_JUMP_PROJECT;
        if slot>=jump.projects.len { return false; }
        let pid=jump.projects[slot].id;
        let pi=find_project_idx(app,pid);
        if pi<0 || !jump_in_scope(pid) { return false; }
        for hit in jump.worktrees {
            let wt=jump.trees[hit.wi];
            if wt.project!=pid || find_worktree_idx(app,wt.id)<0 { continue; }
            picker_close(app);
            app.sidebar_open=true;
            app.projects[pi].collapsed=false;
            app.sidebar_reveal=wt.id;
            return handle_action(app,ACT_SELECT_WT_BASE+wt.id,now);
        }
        return false;
    }
    if action==ACT_OPEN_CREATE_MODAL {
        let name=str(trim_slice(ed_search.text));
        if name.len==0 { return false; }
        let pid=if jump.scope.len==0 || jump_in_scope(app.active_project_id) { app.active_project_id } else { jump.scope[0] };
        let pi=find_project_idx(app,pid);
        if jump.scope.len>0 && pi<0 { return false; }
        picker_close(app);
        if !handle_action(app,action,now) { return false; }
        if pi>=0 && pi!=app.create_project_idx { app.create_project_idx=pi; tree_load_refs(app); }
        editor_set(ED_CREATE_NAME,name);
        return true;
    }
    if !jump_target_valid(app,action) { return false; }
    picker_close(app);
    app.floating_terminal_open=false;
    handle_action(app,action,now)
}
fn jump_digit(app:AppState&,n:i64,now:i64) -> bool {
    if jump.filter || n<1 || n>jump.shortcuts || trim_slice(ed_search.text).len>0 { return false; }
    jump_choose(app,n-1,now)
}

// Called before general action dispatch. In particular the native macOS
// menu may consume Cmd-1..5 before the raw key event reaches the window.
fn jump_action(app:AppState&,act:i64,now:i64) -> bool {
    if !jump_active(app) { return false; }
    if act==ACT_JUMP || act==ACT_JUMP_DISMISS || act==ACT_CLOSE_MODALS {
        if act==ACT_CLOSE_MODALS && jump.filter && !ed_search.composing { jump_toggle_filter(app); }
        else { ed_search.cancel_composition(); picker_close(app); }
        return true;
    }
    if act==ACT_FOCUS_ED_BASE+ED_SEARCH {
        app.active_editor_id=ED_SEARCH;
        app.pty_focused=false;
        return true;
    }
    if ed_search.composing { return false; }
    if act==ACT_OPEN_PALETTE || act==ACT_QUICK_OPEN || act==ACT_MENTION {
        picker_close(app);
        return handle_action(app,act,now);
    }
    if app.pick_revision!=ed_search.revision { return false; }
    if act>=ACT_SPLIT_SINGLE && act<=ACT_SPLIT_TRIPLE { return jump_digit(app,act-ACT_SPLIT_SINGLE+1,now); }
    if act==ACT_RESTORE_NESTED { return jump_digit(app,5,now); }
    if act==ACT_JUMP_FILTER { jump_toggle_filter(app); return true; }
    if act==ACT_JUMP_CLEAR {
        editor_set(ED_SEARCH,"");
        picker_refresh(app);
        return true;
    }
    if act==ACT_PICK_PREV || act==ACT_PICK_NEXT {
        picker_move(app,if act==ACT_PICK_PREV { -1 } else { 1 });
        return true;
    }
    if act>=ACT_JUMP_REMOVE && act<ACT_JUMP_REMOVE+jump.projects.len {
        let pid=jump.projects[act-ACT_JUMP_REMOVE].id;
        return jump_remove_scope(app,jump_scope_index(pid));
    }
    let first=jump_start(app);
    if act>=ACT_JUMP_CLICK && act<100000000 {
        let slot=act-jump_click(0);
        if slot<0 || slot>=jump_capacity(app) { return false; }
        return jump_choose(app,first+slot,now);
    }
    if act>=ACT_PICK_ROW && act<ACT_PICK_ROW+jump_capacity(app) {
        return jump_choose(app,first+act-ACT_PICK_ROW,now);
    }
    false
}

fn jump_events(app:AppState&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64) -> bool {
    if !jump_active(app) { return false; }
    var dirty=false;
    var i=0;
    while i<events.len {
        let e=events[i];
        i++;
        if e.kind==gfx::EVENT_FOCUS_LOST { return jump_action(app,ACT_JUMP_DISMISS,now); }
        if e.kind==gfx::EVENT_MOUSE_BUTTON && e.button==gfx::MOUSE_LEFT {
            if e.down {
                if text_pointer(app,tree,ED_SEARCH,ed_search,tl_search,e.x,e.y,max(1,e.clicks),(e.mods & gfx::MOD_SHIFT)!=0) {
                    dirty=true;
                }
            } else { app.text_drag.id=ED_NONE; }
            continue;
        }
        if e.kind==gfx::EVENT_MOUSE_MOTION {
            if app.text_drag.id==ED_SEARCH {
                if drag_text(app,tree,e.x,e.y) { dirty=true; }
                continue;
            }
            let p=kgpui::Point {e.x,e.y};
            if p==jump.pointer { continue; }
            jump.pointer=p;
            let target=tree.hit_target(p);
            let first=jump_start(app);
            for j in first..min(first+jump_capacity(app),app.pick_rows.len) {
                if target==jump_node(app.pick_rows[j].action) && j!=app.palette_selected {
                    app.palette_selected=j;
                    dirty=true;
                    break;
                }
            }
            continue;
        }
        if e.kind==gfx::EVENT_MOUSE_WHEEL && e.y!=0 {
            app.palette_selected=clamp(app.palette_selected+(if e.y>0 { -1 } else { 1 }),0,max(0,app.pick_rows.len-1));
            if app.pick_rows.len==0 { app.palette_selected= -1; }
            dirty=true;
            continue;
        }
        if e.kind!=gfx::EVENT_TEXT && (e.kind!=gfx::EVENT_KEY || !e.down) { continue; }
        app.text_drag.id=ED_NONE;
        if e.kind==gfx::EVENT_KEY {
            let sc=e.scancode;
            if ed_search.composing {
                if sc==gfx::scancode("Escape") { ed_search.cancel_composition(); dirty=true; }
                continue;
            }
            if app.pick_revision!=ed_search.revision { picker_refresh(app); dirty=true; }
            let cmd=(e.mods & (gfx::MOD_GUI | gfx::MOD_CTRL))!=0;
            if cmd && (e.mods & (gfx::MOD_ALT | gfx::MOD_SHIFT))==0 {
                for n in 1..7 {
                    if sc==gfx::scancode(str(n)) {
                        if !e.repeat { let _=jump_digit(app,n,now); }
                        return true;
                    }
                }
                if sc==gfx::scancode("J") || sc==gfx::scancode("K") || sc==gfx::scancode("P") {
                    if e.repeat { continue; }
                    let act=if sc==gfx::scancode("J") { ACT_JUMP } else if sc==gfx::scancode("P") { ACT_QUICK_OPEN } else { ACT_OPEN_PALETTE };
                    return jump_action(app,act,now);
                }
            }
            if sc==gfx::scancode("Escape") {
                if !e.repeat { return jump_action(app,ACT_CLOSE_MODALS,now); }
                continue;
            }
            if sc==gfx::scancode("Tab") {
                if !e.repeat && !cmd { jump_toggle_filter(app); dirty=true; }
                continue;
            }
            if sc==gfx::scancode("Backspace") && !cmd && !jump.filter && ed_search.text.len==0 && jump.scope.len>0 {
                if !e.repeat { dirty=jump_remove_scope(app,jump.scope.len-1) || dirty; }
                continue;
            }
            if sc==gfx::scancode("Down") || sc==gfx::scancode("Up") {
                picker_move(app,if sc==gfx::scancode("Down") { 1 } else { -1 });
                dirty=true;
                continue;
            }
            if sc==gfx::scancode("PageDown") || sc==gfx::scancode("PageUp") {
                if app.pick_rows.len==0 { continue; }
                let delta=if sc==gfx::scancode("PageDown") { jump_capacity(app) } else { -jump_capacity(app) };
                app.palette_selected=clamp(app.palette_selected+delta,0,app.pick_rows.len-1);
                dirty=true;
                continue;
            }
            if sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter") {
                if !e.repeat { let _=jump_choose(app,app.palette_selected,now); }
                return true;
            }
        }
        // Preserve a committed IME run as one edit. Apply it before the next
        // key (notably Return or Escape), never to the restored editor.
        let first=i-1;
        if e.kind==gfx::EVENT_TEXT {
            while i<events.len && events[i].kind==gfx::EVENT_TEXT { i++; }
        }
        if editor_edit_events(ED_SEARCH,events[first..i]) { dirty=true; }
        if app.pick_revision!=ed_search.revision { picker_refresh(app); dirty=true; }
    }
    dirty
}
