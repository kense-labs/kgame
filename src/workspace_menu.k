namespace kwrok;
import kgpui;
import kgpui.desktop;
import gfx;
import std;
import src.branch_picker;

// Domain IDs, not display positions, survive filtering, scrolling and layout.
let ACT_GROK_WT_SELECT_BASE:i64=96000000;
let ACT_CHAT_OPTIONS:i64=97000000;
let CHAT_OPTIONS_NODE:i64=79000000;
let WORKSPACE_ROW:i64=98000000;
let GROK_POP_CHAT:i64=5;
let GROK_POP_RENAME:i64=6;
let GROK_POP_HEADER:i64=7;
let GROK_POP_BRANCH:i64=8;
let GROK_POP_PROMPT:i64=9;
let PROMPT_COPY:i64=4163;
let PROMPT_REQUEST:i64=4164;
let PROMPT_AGENT:i64=4165;
let ACT_GROK_BRANCH:i64=4113;
let ACT_GROK_MORE_BRANCHES:i64=4114;
let ACT_PICK_START:i64=4115;
let ACT_PICK_LOCAL:i64=4116;
let ACT_PICK_EXISTING:i64=4118;
let ACT_PICK_BACK:i64=4119;
let ACT_PICK_LOCAL_PR:i64=4120;
let ACT_PICK_LOCAL_BRANCH:i64=4121;
let ACT_ENV_LOCAL:i64=4122;
let ACT_ENV_REMOTE:i64=4123;
let ACT_ENV_BACK:i64=4124;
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
let ACT_SB_GROUP:i64=4840;
let ACT_SB_SORT:i64=4841;
let ACT_SB_SHOW:i64=4842;
let ACT_SB_STATUS:i64=4843;
let ACT_SB_PULL:i64=4844;
let ACT_SB_ENV:i64=4845;
let ACT_SB_SOURCE:i64=4846;
let ACT_SB_BACK:i64=4847;
let ACT_SB_CLEAR:i64=4848;
let ACT_SB_GROUP_BY:i64=4850; // recent, project, worktree, flat
let ACT_SB_NEWEST:i64=4854;
let ACT_SB_OLDEST:i64=4855;
let ACT_SB_TIME:i64=4856;
let ACT_SB_STATE:i64=4860; // + 4..7 individual statuses
let ACT_SB_PR:i64=4870; // + 0..2
let ACT_SB_TREE:i64=4873; // + 0, 2, 3. Current worktree keeps its original action.
let ACT_SB_FROM:i64=4880; // + 0..3
let SIDEBAR_FLYOUT_NODE:i64=9788;
struct SidebarMenu {
    page:i64=0, pending:i64=0, hover_at:i64= -1, row_y:f32= -1, stacked:bool=false,
}
var sidebar_menu=SidebarMenu {..};
let ACT_COMPOSER_PANE:i64=4200;
let ACT_BRANCH_PANE:i64=ACT_COMPOSER_PANE-PANE_LIMIT;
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
    (kind==GROK_POP_PROJECT && grok_pop.project_page==0) || kind==GROK_POP_BRANCH || kind==GROK_POP_RENAME ||
        (kind==GROK_POP_REACTION && reaction_menu.more)
}
fn workspace_filter_changed() -> bool {
    let k=grok_pop.kind;
    (k==GROK_POP_PROJECT || k==GROK_POP_BRANCH || (k==GROK_POP_REACTION && reaction_menu.more)) && grok_pop.revision!=ed_search.revision
}
fn workspace_menu_action(act:i64) -> bool {
    (act>=ACT_CHAT_GIT_MENU && act<ACT_CHAT_GIT_MENU+PANE_LIMIT) ||
    (act>=ACT_CHAT_GIT_PRIMARY && act<ACT_CHAT_GIT_PRIMARY+PANE_LIMIT) ||
    (act>=ACT_GROK_ACCOUNT && act<=ACT_GROK_NEXT) || act==ACT_HEADER_CHAT_MENU ||
    (act>=ACT_SB_GROUP && act<ACT_SB_FROM+4) ||
    (act>=ACT_BRANCH_PANE && act<ACT_COMPOSER_PANE) || (act>=ACT_PICK_BRANCH && act<ACT_PICK_BRANCH_END) ||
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
    if k==GROK_POP_PROJECT || k==GROK_POP_ENV || k==GROK_POP_BRANCH {
        return grok_pop.group==app.focused_group && grok_pop.owner==model_owner(app) &&
            grok_pop.owner==app.composer_session && grok_pop.tree==app.active_worktree_id &&
            workspace_session(app,grok_pop.owner) && !task_review_open(app,grok_pop.owner);
    }
    if k==GROK_POP_GIT {
        return grok_pop.tree==app.active_worktree_id && grok_pop.owner==model_owner(app) &&
            chat_git_available(app,grok_pop.group);
    }
    if k==GROK_POP_REACTION { return reaction_message(app)>=0; }
    if k==GROK_POP_MARKDOWN {
        return markdown_active(app) && app.review_doc<0 && grok_pop.tree==app.active_worktree_id &&
            grok_pop.owner==app.editor_doc;
    }
    if k==GROK_POP_PROMPT {
        return prompt_menu_index(app)>=0;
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

fn account_main_action(app:AppState&,act:i64) -> bool {
    act==ACT_GROK_OPEN_SETTINGS || act==ACT_GROK_PROVIDERS || act==ACT_GROK_HELP ||
        (act==ACT_GH_SIGN_OUT && app.github_account.signed_in) ||
        (act==ACT_GH_OPEN_LOGIN && !app.github_account.signed_in)
}

// The same ordered list drives keys, pointer selection and validation of
// late AX presses. The workspace slice can contain any number of worktrees.
var workspace_rows:i64[>..<]=[];
fn sidebar_parent(act:i64) -> bool { act>=ACT_SB_GROUP && act<=ACT_SB_SOURCE }
fn sidebar_main_action(act:i64) -> bool {
    sidebar_parent(act) || act==ACT_SB_CLEAR || act==ACT_GROK_ARCHIVED || act==ACT_GROK_MARK_ALL_READ
}
fn sidebar_choices(app:AppState&) {
    let page=sidebar_menu.page;
    sidebar_menu.stacked=page!=0 && !sidebar_flyout_fits(app);
    if sidebar_menu.stacked { workspace_rows.push(ACT_SB_BACK); }
    if page==0 {
        workspace_rows.append([ACT_SB_GROUP,ACT_SB_SORT,ACT_SB_SHOW]);
        if sidebar_filtered(app) { workspace_rows.push(ACT_SB_CLEAR); }
        workspace_rows.append([ACT_SB_STATUS,ACT_SB_PULL,ACT_SB_ENV,ACT_SB_SOURCE,
            ACT_GROK_ARCHIVED,ACT_GROK_MARK_ALL_READ]);
    }
    else if page==ACT_SB_GROUP { for i in 0..4 { workspace_rows.push(ACT_SB_GROUP_BY+i); } }
    else if page==ACT_SB_SORT { workspace_rows.append([ACT_SB_NEWEST,ACT_SB_OLDEST]); }
    else if page==ACT_SB_SHOW { workspace_rows.append([ACT_GROK_TOGGLE_PROJECTS,ACT_SB_TIME]); }
    else if page==ACT_SB_STATUS {
        workspace_rows.append([ACT_GROK_FILTER_ALL,ACT_GROK_FILTER_UNREAD,ACT_SB_STATE+4,ACT_SB_STATE+5,ACT_SB_STATE+6,ACT_SB_STATE+7]);
    }
    else if page==ACT_SB_PULL { for i in 0..3 { workspace_rows.push(ACT_SB_PR+i); } }
    else if page==ACT_SB_ENV { workspace_rows.append([ACT_SB_TREE,ACT_GROK_FILTER_WT,ACT_SB_TREE+2,ACT_SB_TREE+3]); }
    else if page==ACT_SB_SOURCE { for i in 0..4 { workspace_rows.push(ACT_SB_FROM+i); } }
}
fn sidebar_page(app:AppState&,page:i64,keyboard:bool) {
    let old=sidebar_menu.page;
    sidebar_menu=SidebarMenu {page:page,..};
    workspace_choices(app);
    grok_pop.pointer_cursor=!keyboard;
    if page==0 { grok_pop.cursor=workspace_row_index(old); }
    else if keyboard { grok_pop.cursor=if sidebar_menu.stacked { 1 } else { 0 }; }
    grok_pop.reveal=keyboard;
}
fn sidebar_hover(app:AppState&,act:i64,now:i64) {
    if sidebar_menu.stacked { return; }
    let pending=if sidebar_parent(act) && act!=sidebar_menu.page { act } else { 0 };
    if pending!=sidebar_menu.pending {
        sidebar_menu.pending=pending;
        sidebar_menu.hover_at=if pending>0 { now+120 } else { -1 };
    }
    if sidebar_menu.page!=0 && sidebar_main_action(act) {
        if !sidebar_parent(act) {
            sidebar_page(app,0,false);
            grok_pop.cursor=workspace_row_index(act);
        } else { grok_pop.cursor= -1; }
    }
}
fn sidebar_set_status(app:AppState&,status:i64,env:i64) {
    // Keep the original current-tree value for jump history and older state files.
    app.sidebar_chat_filter=if env==1 && status==0 { 1 } else { status };
    app.sidebar_environment=if app.sidebar_chat_filter==1 { 0 } else { env };
}
fn sidebar_apply(app:AppState&,act:i64,now:i64) -> i64 {
    if act==ACT_GROK_ARCHIVED {
        sidebar_set_status(app,if app.sidebar_chat_filter==3 { 0 } else { 3 },sidebar_environment_filter(app));
    } else if act==ACT_GROK_FILTER_ALL || act==ACT_SB_CLEAR {
        if act==ACT_SB_CLEAR && !sidebar_filtered(app) { return -1; }
        if act==ACT_GROK_FILTER_ALL && grok_pop.kind==GROK_POP_SIDEBAR && sidebar_menu.page==ACT_SB_STATUS {
            sidebar_set_status(app,0,sidebar_environment_filter(app));
        } else {
            sidebar_set_status(app,0,0);
            app.sidebar_pull_filter=0;
            app.sidebar_source=0;
        }
    } else if act>=ACT_SB_GROUP_BY && act<ACT_SB_GROUP_BY+4 { app.sidebar_group=act-ACT_SB_GROUP_BY; }
    else if act==ACT_SB_NEWEST || act==ACT_SB_OLDEST { app.sidebar_oldest_first=act==ACT_SB_OLDEST; }
    else if act==ACT_GROK_TOGGLE_PROJECTS { app.sidebar_show_projects=!app.sidebar_show_projects; }
    else if act==ACT_SB_TIME { app.sidebar_show_time=!app.sidebar_show_time; }
    else if act==ACT_GROK_FILTER_UNREAD || (act>=ACT_SB_STATE+4 && act<=ACT_SB_STATE+7) {
        let status=if act==ACT_GROK_FILTER_UNREAD { 2 } else { act-ACT_SB_STATE };
        sidebar_set_status(app,if app.sidebar_chat_filter==status { 0 } else { status },sidebar_environment_filter(app));
    } else if act>=ACT_SB_PR && act<=ACT_SB_PR+2 { app.sidebar_pull_filter=act-ACT_SB_PR; }
    else if act==ACT_GROK_FILTER_WT || (act>=ACT_SB_TREE && act<=ACT_SB_TREE+3) {
        let env=if act==ACT_GROK_FILTER_WT { 1 } else { act-ACT_SB_TREE };
        sidebar_set_status(app,if app.sidebar_chat_filter==1 { 0 } else { app.sidebar_chat_filter },env);
    } else if act>=ACT_SB_FROM && act<=ACT_SB_FROM+3 { app.sidebar_source=act-ACT_SB_FROM; }
    else { return -1; }
    if act!=ACT_GROK_TOGGLE_PROJECTS && act!=ACT_SB_TIME { app.sidebar_scroll_reset=true; }
    let _=save_default_state(app);
    if grok_pop.kind==GROK_POP_SIDEBAR && (act==ACT_GROK_ARCHIVED || act==ACT_SB_CLEAR) {
        // Inserting or removing Clear changes the keyboard row indices.
        let pointer=grok_pop.pointer_cursor;
        workspace_choices(app);
        grok_pop.pointer_cursor=pointer;
        grok_pop.cursor=workspace_row_index(if act==ACT_SB_CLEAR { ACT_SB_STATUS } else { act });
        grok_pop.reveal=!pointer;
    } else if act!=ACT_GROK_TOGGLE_PROJECTS && act!=ACT_SB_TIME { grok_pop_hide(app,now); }
    0
}
fn project_page_action(act:i64) -> bool {
    act==ACT_PICK_LOCAL || act==ACT_PICK_EXISTING
}
fn project_page(app:AppState&,page:i64) {
    let previous=grok_pop.project_page;
    grok_pop.project_page=page;
    app.active_editor_id=if page==0 { ED_SEARCH } else { ED_NONE };
    app.text_drag.id=ED_NONE;
    workspace_choices(app);
    grok_pop.cursor=if page==0 { workspace_row_index(previous) } else { 1 };
    grok_pop.reveal=true;
}
fn project_offer(app:AppState&,wi:i64,q:const u8[:]) {
    if wi<0 { return; }
    let wt=app.worktrees[wi];
    if q.len>0 && pick_score(q,app.txt(wt.name),app.txt(wt.path))<0 && !str_contains_ci(app.txt(wt.branch),q) { return; }
    let act=ACT_GROK_WT_SELECT_BASE+wt.id;
    if workspace_row_index(act)<0 { workspace_rows.push(act); }
}
fn workspace_choices(app:AppState&) {
    workspace_rows.clear();
    grok_pop.cursor= -1;
    grok_pop.pointer_cursor=false;
    if grok_pop.kind==GROK_POP_BRANCH && grok_pop.revision!=ed_search.revision { branch_picker.limit=BRANCH_PAGE; }
    grok_pop.revision=ed_search.revision;
    let k=grok_pop.kind;
    if k==GROK_POP_ACCOUNT {
        if grok_pop.account_help {
            workspace_rows.append([ACT_GROK_JUMP,ACT_GROK_OPEN_SHORTCUTS,ACT_GROK_LOGIN_GUIDE,
                ACT_GROK_TOGGLE_THEME,ACT_GROK_TOGGLE_LANG,ACT_GROK_ARCHIVED]);
            if app.github_account.signed_in { workspace_rows.append([ACT_GH_OPEN_PROFILE,ACT_GH_REFRESH]); }
        } else {
            workspace_rows.append([ACT_GROK_OPEN_SETTINGS,ACT_GROK_PROVIDERS,ACT_GROK_HELP,
                if app.github_account.signed_in { ACT_GH_SIGN_OUT } else { ACT_GH_OPEN_LOGIN }]);
        }
    } else if k==GROK_POP_SIDEBAR {
        sidebar_choices(app);
    } else if k==GROK_POP_ENV {
        if grok_pop.local_options {
            workspace_rows.append([ACT_ENV_BACK,ACT_GROK_ENV_PERM_BASE,ACT_GROK_ENV_PERM_BASE+1,
                ACT_GROK_ENV_PERM_BASE+2,ACT_GROK_FLOAT_TERM]);
        } else { workspace_rows.append([ACT_ENV_LOCAL,ACT_ENV_REMOTE,ACT_GROK_CREATE_WT]); }
    } else if k==GROK_POP_REACTION {
        reaction_choices();
    } else if k==GROK_POP_GIT {
        chat_git_choices(app);
    } else if k==GROK_POP_MARKDOWN {
        markdown_menu_choices(app);
    } else if k==GROK_POP_PROMPT {
        workspace_rows.push(PROMPT_COPY);
        if kar_valid_id(app.txt(grok_pop.chat)) {
            if grok_pop.prompt.owner.turn>0 { workspace_rows.push(PROMPT_REQUEST); }
            workspace_rows.push(PROMPT_AGENT);
        }
    } else if k==GROK_POP_HEADER {
        workspace_rows.append([ACT_SPLIT_DOWN,ACT_SPLIT_RIGHT,ACT_EDIT_IN_IDE]);
    } else if k==GROK_POP_CHAT {
        workspace_rows.append([ACT_GROK_PIN,ACT_GROK_RENAME,ACT_GROK_READ,ACT_FORK_CHAT,ACT_GROK_ARCHIVE]);
    } else if k==GROK_POP_RENAME {
        workspace_rows.append([ACT_GROK_RENAME_SAVE,ACT_GROK_RENAME_BACK]);
    } else if k==GROK_POP_BRANCH {
        branch_choices(trim_slice(ed_search.text));
        grok_pop.reveal=true;
    } else if k==GROK_POP_PROJECT && grok_pop.project_page!=0 {
        workspace_rows.push(ACT_PICK_BACK);
        if grok_pop.project_page==ACT_PICK_LOCAL {
            workspace_rows.append([ACT_GROK_OPEN_FOLDER,ACT_GROK_CREATE_WT,ACT_GROK_JUMP]);
        } else {
            workspace_rows.append([ACT_GROK_OPEN_FOLDER,ACT_PICK_LOCAL_BRANCH,ACT_PICK_LOCAL_PR,ACT_GROK_JUMP]);
        }
    } else if k==GROK_POP_PROJECT {
        let q=trim_slice(ed_search.text);
        if q.len==0 { workspace_rows.push(ACT_PICK_START); }
        let first=workspace_rows.len;
        project_offer(app,find_worktree_idx(app,app.active_worktree_id),q);
        for i in app.wt_back.len {
            project_offer(app,find_worktree_idx(app,app.wt_back[app.wt_back.len-1-i]),q);
        }
        for i in app.worktrees.len { project_offer(app,i,q); }
        if q.len>0 && workspace_rows.len>first { grok_pop.cursor=first; }
        workspace_rows.append([ACT_PICK_LOCAL,ACT_PICK_EXISTING]);
        grok_pop.reveal=true;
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
    grok_pop.pointer_cursor=false;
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
    if grok_pop.kind==GROK_POP_REACTION { return; }
    let i=grok_pop.cursor;
    let picker=grok_pop.kind==GROK_POP_BRANCH || grok_pop.kind==GROK_POP_PROJECT;
    if picker && i<0 { let _=kgpui::scroll_handle(PICKER_LIST_NODE).scroll_to_top(tree); return; }
    if i<0 || i>=workspace_rows.len { return; }
    let idx=tree.ids.get(WORKSPACE_ROW+workspace_rows[i]);
    guard idx else { return; }
    let row=tree.nodes[idx].bounds;
    if picker && !tree.contains_target(PICKER_LIST_NODE,WORKSPACE_ROW+workspace_rows[i]) { return; }
    let scroll=kgpui::scroll_handle(if picker { PICKER_LIST_NODE }
        else if grok_pop.kind==GROK_POP_SIDEBAR && sidebar_menu.page!=0 && !sidebar_menu.stacked { SIDEBAR_FLYOUT_NODE }
        else if grok_pop.kind!=GROK_POP_ACCOUNT { GROK_POP_NODE }
        else if grok_pop.account_help { ACCOUNT_HELP_NODE } else { ACCOUNT_MENU_NODE });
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
// Resolve the original bubble again. A switched tab, edited prompt or
// rollback must not let a stale menu copy a different turn.
fn prompt_menu_index(app:AppState&) -> i64 {
    let o=grok_pop.prompt.owner;
    if app.top_view!=TopView.Workspace || o.kind!=MsgKind.UserPrompt || o.tree!=app.active_worktree_id ||
       active_tab_id_for_group(app,o.group)!=o.tab || !group_visible(compute_effective_layout(app),o.group) { return -1; }
    let si=find_session_idx(app,o.session);
    let ti=find_tab_idx(app,o.tab);
    if ti<0 || si<0 || app.tabs[ti].session_id!=o.session || app.sessions[si].worktree_id!=o.tree ||
       app.sessions[si].kar_chat_id!=grok_pop.chat { return -1; }
    for i in app.messages.len {
        let m=app.messages[i];
        if m.id==o.message && m.session_id==o.session && m.kind==o.kind && m.body==o.body && m.kar_turn==o.turn { return i; }
    }
    -1
}

fn copy_prompt_item<F>(app:AppState&,act:i64,now:i64) -> bool {
    if grok_pop.kind!=GROK_POP_PROMPT || workspace_row_index(act)<0 { return false; }
    let idx=prompt_menu_index(app);
    if idx<0 { grok_pop_hide(app,now); return false; }
    let chat=app.txt(grok_pop.chat);
    // Kar addresses an agent by its stable chat ID and each request by
    // the chat/turn pair. Never expose the absolute store or credentials.
    var text=if act==PROMPT_COPY { str(chat_body(app,app.messages[idx],-1)) }
        else if act==PROMPT_REQUEST { str(chat,"/",grok_pop.prompt.owner.turn) } else { str(chat) };
    let ok=text.len>0 && text.len<=desktop::CLIPBOARD_LIMIT && kgpui::clipboard_text_valid(text) && F(&text);
    grok_pop_hide(app,now);
    let zh=app.zh_locale;
    show_toast(app,if !ok { tr(zh,"复制失败","Copy failed") }
        else if act==PROMPT_REQUEST { tr(zh,"请求 ID 已复制","Request ID copied") }
        else if act==PROMPT_AGENT { tr(zh,"智能体 ID 已复制","Agent ID copied") }
        else { tr(zh,"提示词已复制","Prompt copied") },!ok,now);
    true
}

fn chat_context(app:AppState&,tree:kgpui::Tree&,x:f32,y:f32,now:i64) -> bool {
    if app.palette_open || app.floating_terminal_open || app.file_view.open { return false; }
    let hit=tree.hit_target(kgpui::Point {x,y});
    let sid=sidebar_session_at(tree,hit);
    if sid>=0 { return handle_action(app,ACT_CHAT_OPTIONS+sid,now); }
    if hit<=0 || app.top_view!=TopView.Workspace || grok_pop_open() { return false; }
    // The hit may be a thumbnail or link inside the prompt.
    let found=tree.ids.get(hit);
    guard found else { return false; }
    var at:i64=found;
    while at>=0 {
        let cmd=chat_command(tree.nodes[at].id-CHAT_PROMPT_NODE);
        if cmd.op==ChatOp.CopyMessage && cmd.owner.kind==MsgKind.UserPrompt {
            let si=find_session_idx(app,cmd.owner.session);
            if si<0 { return false; }
            grok_pop.prompt=cmd;
            grok_pop.chat=app.sessions[si].kar_chat_id;
            if prompt_menu_index(app)<0 { return false; }
            grok_pop_open_kind(app,GROK_POP_PROMPT,now,cmd.owner.session);
            grok_pop.anchor=kgpui::Rect {x,y,1,1};
            return true;
        }
        at=tree.nodes[at].parent;
    }
    false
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
            grok_pop.pointer_cursor=true;
            let id=tree.hit_target(grok_pop.pointer);
            let index=workspace_row_index(id-WORKSPACE_ROW);
            if index>=0 { grok_pop.cursor=index; }
            if grok_pop.kind==GROK_POP_SIDEBAR { sidebar_hover(app,id-WORKSPACE_ROW,now); }
            if grok_pop.kind==GROK_POP_ACCOUNT {
                let pending=id==WORKSPACE_ROW+ACT_GROK_HELP && !grok_pop.account_help && account_flyout_fits(app);
                if pending && grok_pop.help_hover_at<0 { grok_pop.help_hover_at=now+160; }
                if !pending { grok_pop.help_hover_at= -1; }
                if grok_pop.account_help && account_flyout_fits(app) && index<0 && account_main_action(app,id-WORKSPACE_ROW) {
                    grok_pop.cursor= -1;
                }
            }
        }
        if grok_pop.kind==GROK_POP_SIDEBAR && (e.kind==gfx::EVENT_KEY || e.kind==gfx::EVENT_MOUSE_BUTTON || e.kind==gfx::EVENT_MOUSE_WHEEL) {
            sidebar_menu.pending=0;
            sidebar_menu.hover_at= -1;
        }
        if e.kind==gfx::EVENT_MOUSE_WHEEL && e.y!=0 && grok_pop.kind!=GROK_POP_RENAME {
            if grok_pop.kind==GROK_POP_REACTION {
                if reaction_menu.more { reaction_pan(e.y); }
                continue;
            }
            workspace_move(if e.y>0 { -1 } else { 1 },true);
            continue;
        }
        let key=e.kind==gfx::EVENT_KEY && e.down;
        let sc=e.scancode;
        if grok_pop.kind==GROK_POP_ACCOUNT && (key || e.kind==gfx::EVENT_MOUSE_BUTTON || e.kind==gfx::EVENT_MOUSE_WHEEL) {
            grok_pop.help_hover_at= -1;
        }
        if key && (!field || !ed_search.composing) {
            if grok_pop.kind==GROK_POP_REACTION {
                if reaction_menu.more && (sc==gfx::scancode("Down") || sc==gfx::scancode("Up")) {
                    if grok_pop.cursor<0 { workspace_move(if sc==gfx::scancode("Down") { 1 } else { -1 }); }
                    else { workspace_move(if sc==gfx::scancode("Down") { 9 } else { -9 },true); }
                    continue;
                }
                if (!reaction_menu.more || ed_search.text.len==0) && (sc==gfx::scancode("Left") || sc==gfx::scancode("Right")) {
                    workspace_move(if sc==gfx::scancode("Left") { -1 } else { 1 });
                    continue;
                }
            }
            if grok_pop.kind==GROK_POP_HEADER && (e.mods & gfx::MOD_GUI)!=0 && !e.repeat && (e.mods & (gfx::MOD_ALT | gfx::MOD_CTRL))==0 {
                let shift=(e.mods & gfx::MOD_SHIFT)!=0;
                if shift && sc==gfx::scancode("N") { return handle_action(app,ACT_EDIT_IN_IDE,now); }
                if sc==gfx::scancode("D") { return handle_action(app,if shift { ACT_SPLIT_DOWN } else { ACT_SPLIT_RIGHT },now); }
            }
            if grok_pop.kind==GROK_POP_SIDEBAR {
                if sidebar_menu.page!=0 && (sc==gfx::scancode("Escape") || sc==gfx::scancode("Left")) {
                    sidebar_page(app,0,true);
                    continue;
                }
                if sidebar_menu.page==0 && grok_pop.cursor>=0 && grok_pop.cursor<workspace_rows.len &&
                   (sc==gfx::scancode("Right") || sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter") || sc==gfx::scancode("Space")) {
                    let act=workspace_rows[grok_pop.cursor];
                    if sidebar_parent(act) {
                        if !e.repeat { sidebar_page(app,act,true); }
                        continue;
                    }
                }
            }
            if grok_pop.kind==GROK_POP_PROJECT {
                if grok_pop.project_page!=0 && (sc==gfx::scancode("Left") || sc==gfx::scancode("Escape")) {
                    project_page(app,0);
                    return true;
                }
                if sc==gfx::scancode("Right") && grok_pop.cursor>=0 && grok_pop.cursor<workspace_rows.len {
                    let act=workspace_rows[grok_pop.cursor];
                    if project_page_action(act) {
                        project_page(app,act);
                        return true;
                    }
                }
            }
            if grok_pop.kind==GROK_POP_ENV {
                if grok_pop.local_options && (sc==gfx::scancode("Escape") || sc==gfx::scancode("Left")) {
                    return handle_action(app,ACT_ENV_BACK,now);
                }
                if !grok_pop.local_options && sc==gfx::scancode("Right") && workspace_row_selected(ACT_ENV_LOCAL) {
                    return handle_action(app,ACT_ENV_LOCAL,now);
                }
            }
            if grok_pop.kind==GROK_POP_ACCOUNT {
                let cmd=(e.mods & (gfx::MOD_GUI | gfx::MOD_CTRL | gfx::MOD_ALT | gfx::MOD_SHIFT))==gfx::MOD_GUI;
                if cmd && !e.repeat && sc==gfx::scancode("Comma") { return handle_action(app,ACT_NAV_SETTINGS,now); }
                if cmd && !e.repeat && sc==gfx::scancode("K") {
                    grok_pop_hide(app,now);
                    return handle_action(app,ACT_OPEN_PALETTE,now);
                }
                if grok_pop.account_help && (sc==gfx::scancode("Escape") || sc==gfx::scancode("Left")) {
                    account_help_show(app,false,true);
                    return true;
                }
                if !grok_pop.account_help && workspace_row_selected(ACT_GROK_HELP) &&
                   (sc==gfx::scancode("Right") || sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter") || sc==gfx::scancode("Space")) {
                    if e.repeat { continue; }
                    account_help_show(app,true,true);
                    return true;
                }
            }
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
            if workspace_filter_changed() { workspace_choices(app); }
        }
    }
    events.len>0
}
