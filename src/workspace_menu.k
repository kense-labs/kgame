namespace kwrok;
import kgpui;
import gfx;
import std;

// Domain IDs, not display positions, survive filtering, scrolling and layout.
let ACT_GROK_WT_SELECT_BASE:i64=96000000;
let ACT_CHAT_OPTIONS:i64=97000000;
let CHAT_OPTIONS_NODE:i64=79000000;
let WORKSPACE_ROW:i64=98000000;
let GROK_POP_CHAT:i64=5;
let GROK_POP_RENAME:i64=6;
let GROK_POP_HEADER:i64=7;
let ACT_GROK_ARCHIVED:i64=4153;
let ACT_GROK_PIN:i64=4154;
let ACT_GROK_RENAME:i64=4155;
let ACT_GROK_READ:i64=4156;
let ACT_GROK_ARCHIVE:i64=4157;
let ACT_GROK_RENAME_SAVE:i64=4158;
let ACT_GROK_RENAME_BACK:i64=4159;
let ACT_GROK_CLEAR:i64=4160;
let ACT_GROK_PREVIOUS:i64=4161;
let ACT_GROK_NEXT:i64=4162;
let ACT_COMPOSER_PANE:i64=4200;
let ACT_PROJECT_PANE:i64=ACT_COMPOSER_PANE+PANE_LIMIT;
let ACT_ENV_PANE:i64=ACT_PROJECT_PANE+PANE_LIMIT;
let ACT_MIC_PANE:i64=ACT_ENV_PANE+PANE_LIMIT;
let ACT_VOICE_PANE:i64=ACT_MIC_PANE+PANE_LIMIT;
let ACT_SEND_PANE:i64=ACT_VOICE_PANE+PANE_LIMIT;
let ACT_TASK_REVIEW_PANE:i64=ACT_SEND_PANE+PANE_LIMIT;
let ACT_HEADER_PANE:i64=ACT_TASK_REVIEW_PANE+PANE_LIMIT;
let ACT_COMPOSER_PANE_END:i64=ACT_HEADER_PANE+PANE_LIMIT;

fn composer_pane_action(app:AppState&,act:i64,now:i64) -> i64 {
    let group=(act-ACT_COMPOSER_PANE)%PANE_LIMIT;
    if app.top_view!=TopView.Workspace || app.palette_open || app.floating_terminal_open ||
       app.file_view.open || talk_input_locked() || ed_composer.composing ||
       !group_visible(compute_effective_layout(app),group) { return -1; }
    let tid=active_tab_id_for_group(app,group);
    let ti=find_tab_idx(app,tid);
    if ti<0 || app.tabs[ti].kind!=PaneKind.Chat || app.tabs[ti].worktree_id!=app.active_worktree_id { return -1; }
    if group!=app.focused_group && !select_tab(app,tid,now) { return -1; }
    if model_owner(app)!=app.tabs[ti].session_id || app.composer_session!=app.tabs[ti].session_id { return -1; }
    let actions=[ACT_COMPOSER_MENU,ACT_GROK_PROJECT,ACT_GROK_ENV,DICTATE,VOICE_OPEN,ACT_SEND_CHAT,ACT_TASK_REVIEW,ACT_HEADER_CHAT_MENU];
    actions[(act-ACT_COMPOSER_PANE)/PANE_LIMIT]
}

fn workspace_field(kind:i64) -> bool {
    kind==GROK_POP_PROJECT || kind==GROK_POP_RENAME
}
fn workspace_menu_action(act:i64) -> bool {
    (act>=ACT_GROK_ACCOUNT && act<=ACT_GROK_NEXT) || act==ACT_HEADER_CHAT_MENU ||
    (act>=ACT_GROK_WT_SELECT_BASE && act<ACT_CHAT_OPTIONS+1000000)
}
fn workspace_session(app:AppState&,sid:i64) -> bool {
    let i=find_session_idx(app,sid);
    i>=0 && find_worktree_idx(app,app.sessions[i].worktree_id)>=0
}
fn workspace_menu_valid(app:AppState&) -> bool {
    let k=grok_pop.kind;
    if k==GROK_POP_NONE || app.file_view.open || app.palette_open || app.create_modal_open || app.github_login_open ||
       app.floating_terminal_open || app.top_view==TopView.Settings { return false; }
    if k==GROK_POP_PROJECT || k==GROK_POP_ENV {
        return grok_pop.group==app.focused_group && grok_pop.owner==model_owner(app) &&
            grok_pop.owner==app.composer_session && grok_pop.tree==app.active_worktree_id &&
            workspace_session(app,grok_pop.owner) && !task_review_open(app,grok_pop.owner);
    }
    if k==GROK_POP_HEADER {
        return app.top_view==TopView.Workspace && app.focused_group==grok_pop.group &&
            grok_pop.tree==app.active_worktree_id && grok_pop.owner==model_owner(app);
    }
    if k==GROK_POP_CHAT || k==GROK_POP_RENAME {
        return workspace_session(app,grok_pop.owner) && (app.sidebar_open || app.top_view==TopView.Workspace);
    }
    if !app.sidebar_open { return false; }
    true
}

// The same ordered list drives keys, pointer selection and validation of
// late AX presses. The workspace slice can contain any number of worktrees.
var workspace_rows:i64[>..<]=[];
fn workspace_choices(app:AppState&) {
    workspace_rows.clear();
    grok_pop.cursor= -1;
    grok_pop.first=0;
    grok_pop.revision=ed_search.revision;
    let k=grok_pop.kind;
    if k==GROK_POP_ACCOUNT {
        if app.github_account.signed_in {
            workspace_rows.append([ACT_GH_OPEN_PROFILE,ACT_GH_REFRESH,ACT_GROK_OPEN_SETTINGS,ACT_GROK_TOGGLE_THEME,ACT_GROK_TOGGLE_LANG,
                ACT_GROK_ARCHIVED,ACT_GROK_OPEN_SHORTCUTS,ACT_GROK_JUMP,ACT_GH_SIGN_OUT]);
        } else {
            workspace_rows.append([ACT_GH_OPEN_LOGIN,ACT_GROK_OPEN_SETTINGS,ACT_GROK_TOGGLE_THEME,ACT_GROK_TOGGLE_LANG,
                ACT_GROK_ARCHIVED,ACT_GROK_OPEN_SHORTCUTS,ACT_GROK_JUMP]);
        }
    } else if k==GROK_POP_SIDEBAR {
        workspace_rows.append([ACT_GROK_FILTER_ALL,ACT_GROK_FILTER_WT,ACT_GROK_FILTER_UNREAD,ACT_GROK_ARCHIVED,
            ACT_GROK_TOGGLE_PROJECTS,ACT_GROK_MARK_ALL_READ,ACT_GROK_OPEN_SETTINGS]);
    } else if k==GROK_POP_ENV {
        workspace_rows.append([ACT_GROK_ENV_PERM_BASE,ACT_GROK_ENV_PERM_BASE+1,ACT_GROK_ENV_PERM_BASE+2,
            ACT_GROK_CREATE_WT,ACT_GROK_FLOAT_TERM]);
    } else if k==GROK_POP_HEADER {
        workspace_rows.append([ACT_SPLIT_DOWN,ACT_SPLIT_RIGHT]);
        if app.split_layout!=SplitLayout.Single { workspace_rows.push(ACT_SPLIT_SINGLE); }
        workspace_rows.append([ACT_FORK_CHAT,ACT_APPS_TOGGLE,ACT_APPS_SELECT_BASE+1,ACT_APPS_SELECT_BASE+3,ACT_NEW_KAR_SESSION]);
    } else if k==GROK_POP_CHAT {
        workspace_rows.append([ACT_GROK_PIN,ACT_GROK_RENAME,ACT_GROK_READ,ACT_FORK_CHAT,ACT_GROK_ARCHIVE]);
    } else if k==GROK_POP_RENAME {
        workspace_rows.append([ACT_GROK_RENAME_SAVE,ACT_GROK_RENAME_BACK]);
    } else if k==GROK_POP_PROJECT {
        let q=trim_slice(ed_search.text);
        for wt in app.worktrees {
            if q.len>0 && pick_score(q,app.txt(wt.name),app.txt(wt.path))<0 && !str_contains_ci(app.txt(wt.branch),q) { continue; }
            if q.len==0 && wt.id==app.active_worktree_id { grok_pop.cursor=workspace_rows.len; }
            workspace_rows.push(ACT_GROK_WT_SELECT_BASE+wt.id);
        }
        if grok_pop.cursor<0 && workspace_rows.len>0 { grok_pop.cursor=0; }
        workspace_rows.append([ACT_GROK_OPEN_FOLDER,ACT_GROK_CREATE_WT,ACT_GROK_JUMP]);
    }
}
fn workspace_row_index(act:i64) -> i64 {
    for i in workspace_rows.len { if workspace_rows[i]==act { return i; } }
    -1
}
fn workspace_row_selected(act:i64) -> bool {
    grok_pop.cursor>=0 && grok_pop.cursor<workspace_rows.len && workspace_rows[grok_pop.cursor]==act
}
fn workspace_move(delta:i64,page:bool=false) {
    let n=workspace_rows.len;
    if n==0 { return; }
    let i=grok_pop.cursor;
    grok_pop.cursor=if page { clamp(i+delta,0,n-1) }
        else if i<0 { if delta<0 { n-1 } else { 0 } } else { (i+n+delta)%n };
    grok_pop.reveal=true;
}
fn workspace_reveal(tree:kgpui::Tree&) {
    if !grok_pop_open() || !grok_pop.reveal { return; }
    grok_pop.reveal=false;
    let i=grok_pop.cursor;
    if i<0 || i>=workspace_rows.len { return; }
    let idx=tree.ids.get(WORKSPACE_ROW+workspace_rows[i]);
    guard idx else { return; }
    let row=tree.nodes[idx].bounds;
    let scroll=kgpui::scroll_handle(GROK_POP_NODE);
    let box=scroll.bounds(tree);
    let dy=if row.y<box.y+6 { row.y-box.y-6 } else { max(0.0,row.y+row.h-box.y-box.h+6) };
    if dy!=0 { let _=scroll.set_offset(tree,kgpui::Point {0,scroll.offset(tree).y-dy}); }
}
fn workspace_rename(app:AppState&,back:bool) {
    let si=find_session_idx(app,grok_pop.owner);
    if si<0 { return; }
    grok_pop.kind=if back { GROK_POP_CHAT } else { GROK_POP_RENAME };
    grok_pop.last_kind=grok_pop.kind;
    if back { app.active_editor_id=ED_NONE; }
    else {
        app.active_editor_id=ED_SEARCH;
        editor_set(ED_SEARCH,app.txt(app.sessions[si].title));
        let _=ed_search.select_range(0,max(0,ed_search.boundaries.len-1));
    }
    workspace_choices(app);
}
fn chat_listing_action(app:AppState&,act:i64,now:i64) -> bool {
    let si=find_session_idx(app,grok_pop.owner);
    if si<0 { return false; }
    let s=app.sessions[si];
    if act==ACT_GROK_RENAME || act==ACT_GROK_RENAME_BACK {
        workspace_rename(app,act==ACT_GROK_RENAME_BACK);
        return true;
    }
    if act==ACT_GROK_PIN {
        app.sessions[si].pinned=!s.pinned;
        if !s.pinned { app.sessions[si].archived=false; }
    } else if act==ACT_GROK_READ {
        app.sessions[si].unread=!s.unread;
    } else if act==ACT_GROK_ARCHIVE {
        app.sessions[si].archived=!s.archived;
        if !s.archived { app.sessions[si].pinned=false; }
    } else if act==ACT_GROK_RENAME_SAVE {
        if ed_search.composing || !rename_chat(app,si,ed_search.text) { return false; }
    } else { return false; }
    grok_pop_hide(app,now);
    if !save_chat_listing(app,si) {
        show_toast(app,tr(app.zh_locale,"未能保存聊天列表更改，仅本次生效","Chat list change could not be saved for next launch"),true,now);
    }
    true
}

// The context action belongs to the row, not to the active composer. Opening
// the menu on an inactive chat never selects it or clears its unread flag.
fn sidebar_session_at(tree:kgpui::Tree&,target:i64) -> i64 {
    if target>=SIDEBAR_SESSION_NODE && target<SIDEBAR_SESSION_NODE+1000000 { return target-SIDEBAR_SESSION_NODE; }
    if target>=CHAT_OPTIONS_NODE && target<CHAT_OPTIONS_NODE+1000000 { return target-CHAT_OPTIONS_NODE; }
    -1
}
fn chat_context(app:AppState&,tree:kgpui::Tree&,x:f32,y:f32,now:i64) -> bool {
    if app.palette_open || app.floating_terminal_open || app.file_view.open { return false; }
    let sid=sidebar_session_at(tree,tree.hit_target(kgpui::Point {x,y}));
    sid>=0 && handle_action(app,ACT_CHAT_OPTIONS+sid,now)
}

fn workspace_menu_events(app:AppState&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64) -> bool {
    if !workspace_menu_valid(app) { grok_pop_hide(app,now); return true; }
    let field=workspace_field(grok_pop.kind);
    for e in events {
        if e.kind==gfx::EVENT_FOCUS_LOST { grok_pop_hide(app,now); return true; }
        if e.kind==gfx::EVENT_MOUSE_BUTTON && e.button==gfx::MOUSE_LEFT && field {
            if e.down {
                let _=text_pointer(app,tree,ED_SEARCH,ed_search,tl_search,e.x,e.y,max(1,e.clicks),(e.mods & gfx::MOD_SHIFT)!=0);
            } else { app.text_drag.id=ED_NONE; }
        }
        if e.kind==gfx::EVENT_MOUSE_MOTION {
            if field && app.text_drag.id==ED_SEARCH { let _=drag_text(app,tree,e.x,e.y); continue; }
            if e.x==grok_pop.pointer.x && e.y==grok_pop.pointer.y { continue; }
            grok_pop.pointer=kgpui::Point {e.x,e.y};
            let id=tree.hit_target(grok_pop.pointer);
            let index=workspace_row_index(id-WORKSPACE_ROW);
            if index>=0 { grok_pop.cursor=index; }
        }
        if e.kind==gfx::EVENT_MOUSE_WHEEL && e.y!=0 && grok_pop.kind!=GROK_POP_RENAME {
            workspace_move(if e.y>0 { -1 } else { 1 },true);
            continue;
        }
        let key=e.kind==gfx::EVENT_KEY && e.down;
        let sc=e.scancode;
        if key && (!field || !ed_search.composing) {
            if sc==gfx::scancode("Escape") {
                if grok_pop.kind==GROK_POP_RENAME { workspace_rename(app,true); }
                else { grok_pop_hide(app,now); }
                return true;
            }
            if sc==gfx::scancode("Up") || sc==gfx::scancode("Down") || sc==gfx::scancode("Tab") {
                let prev=sc==gfx::scancode("Up") || (sc==gfx::scancode("Tab") && (e.mods & gfx::MOD_SHIFT)!=0);
                workspace_move(if prev { -1 } else { 1 });
                continue;
            }
            if grok_pop.kind!=GROK_POP_RENAME {
                if sc==gfx::scancode("Home") || sc==gfx::scancode("End") {
                    workspace_move(if sc==gfx::scancode("Home") { -workspace_rows.len } else { workspace_rows.len },true);
                    continue;
                }
                if sc==gfx::scancode("PageUp") || sc==gfx::scancode("PageDown") {
                    workspace_move(if sc==gfx::scancode("PageUp") { -grok_pop.capacity } else { grok_pop.capacity },true);
                    continue;
                }
            }
            if sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter") || (!field && sc==gfx::scancode("Space")) {
                if e.repeat { continue; }
                if grok_pop.kind==GROK_POP_RENAME && grok_pop.cursor<0 {
                    return handle_action(app,ACT_GROK_RENAME_SAVE,now);
                }
                let i=grok_pop.cursor;
                if i>=0 && i<workspace_rows.len { return handle_action(app,workspace_rows[i],now); }
                continue;
            }
        }
        if field && (key || e.kind==gfx::EVENT_TEXT) {
            let _=editor_edit_events(ED_SEARCH,[e]);
            if grok_pop.kind==GROK_POP_PROJECT && grok_pop.revision!=ed_search.revision { workspace_choices(app); }
        }
    }
    events.len>0
}
