namespace kwrok;
import kgpui;
import gfx;
import math;
import os;
import std;

// The anchor uses layout bounds, not the animated paint transform. Each
// composer owns a full PANE_LIMIT range, including nested split groups.

let GROK_POP_NONE: i64 = 0;
let GROK_POP_ACCOUNT: i64 = 1;
let GROK_POP_SIDEBAR: i64 = 2;
let GROK_POP_PROJECT: i64 = 3;
let GROK_POP_ENV: i64 = 4;

let GROK_POP_NODE: i64 = 9780;
let GROK_POP_BACKDROP: i64 = 9781;
let ACCOUNT_MENU_NODE:i64=9785;
let ACCOUNT_HELP_NODE:i64=9786;
let PICKER_LIST_NODE:i64=9787;
let ACCOUNT_MENU_WIDTH:f32=319;
let ACCOUNT_MENU_HEIGHT:f32=166;
let ACCOUNT_HELP_WIDTH:f32=234;
let COMPOSER_PROJECT_BTN: i64 = 73000400;
let COMPOSER_ENV_BTN: i64 = 73000500;
let COMPOSER_BRANCH_BTN:i64=73000700;

let ACT_GROK_ACCOUNT: i64 = 4100;
let ACT_GROK_SIDEBAR: i64 = 4101;
let ACT_GROK_PROJECT: i64 = 4102;
let ACT_GROK_ENV: i64 = 4103;
let ACT_GROK_DISMISS: i64 = 4104;
let ACT_GROK_FILTER_ALL: i64 = 4105;
let ACT_GROK_FILTER_WT: i64 = 4106;
let ACT_GROK_FILTER_UNREAD: i64 = 4107;
let ACT_GROK_TOGGLE_PROJECTS: i64 = 4108;
let ACT_GROK_MARK_ALL_READ: i64 = 4109;
let ACT_GROK_ENV_PERM_BASE: i64 = 4110; // + 0..2
let ACT_GROK_OPEN_SETTINGS: i64 = 4140;
let ACT_GROK_OPEN_APPEARANCE: i64 = 4141;
let ACT_GROK_OPEN_SHORTCUTS: i64 = 4142;
let ACT_GROK_PROVIDERS:i64=4143;
let ACT_GROK_HELP:i64=4144;
let ACT_GROK_OPEN_FOLDER: i64 = 4145;
let ACT_GROK_CREATE_WT: i64 = 4146;
let ACT_GROK_JUMP: i64 = 4147;
let ACT_GROK_TOGGLE_THEME: i64 = 4148;
let ACT_GROK_TOGGLE_LANG: i64 = 4149;
let ACT_GROK_LOGIN_GUIDE:i64=4150;
let ACT_GROK_FLOAT_TERM: i64 = 4151;
let ACT_GROK_GO_HOME: i64 = 4152;

struct GrokPopoverState {
    kind: i64 = 0,
    last_kind: i64 = 0,
    group: i64 = 0,
    owner:i64= -1,
    tree:i64= -1,
    previous:i64=ED_NONE,
    pty:bool=false,
    revision:i64= -1,
    cursor:i64= -1,
    pointer_cursor:bool=false,
    capacity:i64=1,
    reveal:bool=false,
    project_page:i64=0,
    local_options:bool=false,
    account_help:bool=false,
    help_hover_at:i64= -1,
    pointer:kgpui::Point=kgpui::Point {-1,-1},
    anchor: kgpui::Rect = kgpui::Rect { .. },
    motion: MenuMotion = MenuMotion { .. },
}

var grok_pop = GrokPopoverState { .. };

fn grok_pop_open() -> bool {
    grok_pop.kind != GROK_POP_NONE
}

fn grok_pop_hide(app:AppState&,now:i64) {
    if grok_pop.kind == GROK_POP_NONE { return; }
    grok_pop.last_kind = grok_pop.kind;
    grok_pop.kind = GROK_POP_NONE;
    if app.text_drag.id==ED_SEARCH { app.text_drag.id=ED_NONE; }
    if app.active_editor_id==ED_SEARCH || app.active_editor_id==ED_NONE {
        app.active_editor_id=grok_pop.previous;
        app.pty_focused=grok_pop.pty;
    }
    let _ = menu_step(grok_pop.motion, false, now, app.reduced_motion);
}

fn grok_pop_open_kind(app: AppState&, kind: i64, now: i64, session:i64= -1) {
    if grok_pop.kind==kind && (session<0 || grok_pop.owner==session) {
        grok_pop_hide(app,now);
        return;
    }
    close_popovers(app);
    if grok_pop.last_kind!=kind { grok_pop.motion=MenuMotion {..}; }
    grok_pop.kind = kind;
    grok_pop.last_kind = kind;
    grok_pop.group = app.focused_group;
    grok_pop.owner=if session>=0 { session } else { model_owner(app) };
    grok_pop.tree=app.active_worktree_id;
    grok_pop.previous=app.active_editor_id;
    grok_pop.pty=app.pty_focused;
    grok_pop.pointer=kgpui::Point {-1,-1};
    grok_pop.account_help=false;
    grok_pop.project_page=0;
    grok_pop.local_options=false;
    grok_pop.help_hover_at= -1;
    grok_pop.anchor=kgpui::Rect {..};
    grok_pop.reveal=true;
    app.text_drag.id=ED_NONE;
    let picker=kind==GROK_POP_PROJECT || kind==GROK_POP_BRANCH;
    app.active_editor_id=if picker { ED_SEARCH } else { ED_NONE };
    app.pty_focused=false;
    if picker { editor_set(ED_SEARCH,""); }
    if kind==GROK_POP_BRANCH { branch_picker_load(app); }
    workspace_choices(app);
    let _ = menu_step(grok_pop.motion, true, now, app.reduced_motion);
}

fn grok_pop_tick(app: AppState&, now: i64) -> bool {
    let open = grok_pop.kind != GROK_POP_NONE;
    if !open && grok_pop.motion.value <= 0.001 && !grok_pop.motion.opened {
        grok_pop.last_kind = GROK_POP_NONE;
        return false;
    }
    if open && !workspace_menu_valid(app) { grok_pop_hide(app,now); }
    if grok_pop.kind==GROK_POP_ACCOUNT && grok_pop.help_hover_at>=0 {
        if now>=grok_pop.help_hover_at && workspace_row_selected(ACT_GROK_HELP) && account_flyout_fits(app) {
            account_help_show(app,true,false);
            return true;
        }
    }
    let changed=(grok_pop.kind==GROK_POP_PROJECT || grok_pop.kind==GROK_POP_BRANCH) && grok_pop.revision!=ed_search.revision;
    if changed { workspace_choices(app); }
    let old = grok_pop.motion.value;
    let moving = menu_step(grok_pop.motion, grok_pop.kind != GROK_POP_NONE, now, app.reduced_motion);
    changed || moving || old != grok_pop.motion.value
}

fn sync_grok_pop_anchor(app: AppState&, tree: kgpui::Tree&) -> bool {
    let k = grok_pop.kind;
    if k == GROK_POP_NONE { return false; }
    let node_id = if k == GROK_POP_ACCOUNT { SIDEBAR_TOOLS + 3 }
        else if k == GROK_POP_SIDEBAR { SIDEBAR_TOOLS + 4 }
        else if k == GROK_POP_PROJECT { COMPOSER_PROJECT_BTN + grok_pop.group }
        else if k == GROK_POP_BRANCH { COMPOSER_BRANCH_BTN + grok_pop.group }
        else if k == GROK_POP_ENV { COMPOSER_ENV_BTN + grok_pop.group }
        else if k == GROK_POP_HEADER { HEADER_MENU_NODE + grok_pop.group }
        else { SIDEBAR_SESSION_NODE + grok_pop.owner };
    var r = element_rect(tree, node_id);
    if r.w <= 0 && (k == GROK_POP_CHAT || k == GROK_POP_RENAME) {
        r = element_rect(tree, HEADER_TITLE_NODE + grok_pop.group);
    }
    if r.w<=0 && grok_pop.anchor.w>0 {
        grok_pop_hide(app,app.motion.now_ms);
        grok_pop.motion=MenuMotion {..};
        return true;
    }
    if r.w > 0 && r != grok_pop.anchor {
        grok_pop.anchor = r;
        return true;
    }
    false
}

fn account_flyout_fits(app:AppState&) -> bool {
    max(8.0,grok_pop.anchor.x)+ACCOUNT_MENU_WIDTH+6+ACCOUNT_HELP_WIDTH+8<=app.viewport_w
}

fn account_help_show(app:AppState&,opened:bool,keyboard:bool) {
    grok_pop.account_help=opened;
    grok_pop.help_hover_at= -1;
    workspace_choices(app);
    if !opened { grok_pop.cursor=workspace_row_index(ACT_GROK_HELP); }
    else if keyboard { grok_pop.cursor=0; }
    grok_pop.reveal=true;
}

// Use only the packaged guide or the sibling resource in a development
// checkout. The active project must never supply the account instructions.
fn account_guide_path(executable:const u8[:],zh:bool) -> u8[>..] {
    let dir=path_dirname(executable);
    let parent=path_dirname(dir);
    if path_basename(dir)=="MacOS" && path_basename(parent)=="Contents" {
        return str(parent,"/Resources/",if zh { "GITHUB_LOGIN.zh.md" } else { "PRIVACY.md" });
    }
    if path_basename(dir)=="target" {
        return str(parent,"/",if zh { "GITHUB_LOGIN.zh.md" } else { "KWORK_DATA.md" });
    }
    str("")
}
fn account_open_guide(app:AppState&,now:i64) {
    var arg0:u8[>..]=[];
    var exe:u8[>..]=[];
    if arg_count()>0 { arg(0,arg0); }
    if arg0.len>0 && realpath(arg0,exe) {
        let path=account_guide_path(exe,app.zh_locale);
        var output:u8[>..]=[];
        var err:u8[>..]=[];
        if path.len>0 && file_exists(path) && run_cmd_sync(["/usr/bin/open","-t",path],"",output,err,2500)==0 { return; }
    }
    show_toast(app,tr(app.zh_locale,"无法打开本机登录说明，请在设置中查看 GitHub 账号","Cannot open the local guide. See GitHub in Settings."),true,now);
}

// Returns 0 when handled locally, -1 when ignored, or a positive action ID to forward cleanly inside handle_action.
fn grok_pop_dispatch(app: AppState&, act: i64, now: i64) -> i64 {
    if app.palette_open || app.file_view.open || app.create_modal_open || app.github_login_open || app.floating_terminal_open || talk.settings { return -1; }
    if act>=ACT_CHAT_OPTIONS && act<ACT_CHAT_OPTIONS+1000000 {
        let sid=act-ACT_CHAT_OPTIONS;
        if !workspace_session(app,sid) || (!app.sidebar_open && app.top_view!=TopView.Workspace) { return -1; }
        grok_pop_open_kind(app,GROK_POP_CHAT,now,sid);
        return 0;
    }
    if act == ACT_HEADER_CHAT_MENU {
        grok_pop_open_kind(app, GROK_POP_HEADER, now);
        return 0;
    }
    if act == ACT_GROK_ACCOUNT {
        grok_pop_open_kind(app, GROK_POP_ACCOUNT, now);
        return 0;
    }
    if act == ACT_GROK_SIDEBAR {
        grok_pop_open_kind(app, GROK_POP_SIDEBAR, now);
        return 0;
    }
    if act==ACT_GROK_BRANCH || (act>=ACT_BRANCH_PANE && act<ACT_COMPOSER_PANE) {
        if act!=ACT_GROK_BRANCH && (grok_pop_open() || composer_pane_action(app,ACT_PROJECT_PANE+(act-ACT_BRANCH_PANE),now)!=ACT_GROK_PROJECT) { return -1; }
        if model_owner(app)<0 || ed_composer.composing || branch_picker_project(app)<0 { return -1; }
        grok_pop_open_kind(app,GROK_POP_BRANCH,now);
        return 0;
    }
    if act == ACT_GROK_PROJECT {
        if model_owner(app)<0 || ed_composer.composing { return -1; }
        if app.worktrees.len == 0 { return ACT_OPEN_FOLDER; }
        grok_pop_open_kind(app, GROK_POP_PROJECT, now);
        return 0;
    }
    if act == ACT_GROK_ENV {
        if model_owner(app)<0 || ed_composer.composing { return -1; }
        grok_pop_open_kind(app, GROK_POP_ENV, now);
        return 0;
    }
    if act==ACT_GROK_DISMISS || act==ACT_CLOSE_MODALS || act==ACT_CLOSE_POPOVERS {
        if !grok_pop_open() { return -1; }
        grok_pop_hide(app,now);
        return 0;
    }
    let clear_filter=act==ACT_GROK_FILTER_ALL && !grok_pop_open() && app.sidebar_chat_filter!=0;
    if !clear_filter {
        if !workspace_menu_valid(app) { grok_pop_hide(app,now); return -1; }
        if act==ACT_FOCUS_ED_BASE+ED_SEARCH && workspace_field(grok_pop.kind) { app.active_editor_id=ED_SEARCH; return 0; }
        if (grok_pop.kind==GROK_POP_PROJECT && grok_pop.project_page==0) || grok_pop.kind==GROK_POP_BRANCH {
            if act==ACT_GROK_CLEAR { editor_set(ED_SEARCH,""); workspace_choices(app); return 0; }
            if act==ACT_GROK_PREVIOUS || act==ACT_GROK_NEXT {
                workspace_move(if act==ACT_GROK_PREVIOUS { -grok_pop.capacity } else { grok_pop.capacity },true);
                return 0;
            }
            if ed_search.composing || grok_pop.revision!=ed_search.revision { return -1; }
        }
        if grok_pop.kind==GROK_POP_ACCOUNT {
            if act==ACT_GROK_HELP {
                account_help_show(app,!grok_pop.account_help,false);
                return 0;
            }
            if act==ACT_NAV_SETTINGS {
                grok_pop_hide(app,now);
                app.settings_section=SettingsSection.General;
                return ACT_NAV_SETTINGS;
            }
            // While the flyout owns the arrow keys, its parent remains clickable.
            if grok_pop.account_help && account_flyout_fits(app) && account_main_action(app,act) {
                account_help_show(app,false,false);
            }
        }
        if workspace_row_index(act)<0 { return -1; }
    }
    if grok_pop.kind==GROK_POP_ENV {
        if act==ACT_ENV_LOCAL || act==ACT_ENV_BACK {
            grok_pop.local_options=act==ACT_ENV_LOCAL;
            workspace_choices(app);
            grok_pop.reveal=true;
            return 0;
        }
        if act==ACT_ENV_REMOTE { grok_pop_hide(app,now); return SET_REMOTE; }
    }
    if grok_pop.kind==GROK_POP_BRANCH {
        if act==ACT_GROK_MORE_BRANCHES {
            let old=workspace_rows.len-1;
            branch_picker.limit+=BRANCH_PAGE;
            workspace_choices(app);
            grok_pop.cursor=min(old,workspace_rows.len-1);
            grok_pop.reveal=true;
            return 0;
        }
        return branch_activate(app,act,now);
    }
    if grok_pop.kind==GROK_POP_PROJECT {
        if act>=ACT_PICK_LOCAL && act<=ACT_PICK_EXISTING { project_page(app,act); return 0; }
        if act==ACT_PICK_BACK { project_page(app,0); return 0; }
        if act==ACT_PICK_START { grok_pop_hide(app,now); return ACT_NEW_KAR_SESSION; }
        if act==ACT_PICK_LOCAL_BRANCH || act==ACT_PICK_LOCAL_PR {
            grok_pop_hide(app,now);
            if branch_picker_project(app)<0 {
                show_toast(app,tr(app.zh_locale,"请先打开一个本地 Git 仓库","Open a local Git repository first."),true,now);
                return 0;
            }
            open_worktree_form(app,"",if act==ACT_PICK_LOCAL_PR { CreateFromTab.GitHub } else { CreateFromTab.Branch });
            return 0;
        }
        if act==ACT_GROK_JUMP { grok_pop_hide(app,now); return ACT_JUMP; }
    }
    if grok_pop.kind == GROK_POP_HEADER {
        grok_pop_hide(app, now);
        return act;
    }
    if grok_pop.kind==GROK_POP_CHAT || grok_pop.kind==GROK_POP_RENAME {
        if act == ACT_FORK_CHAT {
            let source=grok_pop.owner;
            grok_pop_hide(app,now);
            return if fork_conversation(app,source,-1,-1,now) { 0 } else { -1 };
        }
        return if chat_listing_action(app,act,now) { 0 } else { -1 };
    }
    if (act>=ACT_GROK_FILTER_ALL && act<=ACT_GROK_FILTER_UNREAD) || act==ACT_GROK_ARCHIVED {
        app.sidebar_chat_filter = if act==ACT_GROK_ARCHIVED { if app.sidebar_chat_filter==3 { 0 } else { 3 } } else { act-ACT_GROK_FILTER_ALL };
        let _=save_default_state(app);
        grok_pop_hide(app,now);
        return 0;
    }
    if act == ACT_GROK_TOGGLE_PROJECTS {
        app.sidebar_show_projects = !app.sidebar_show_projects;
        let _=save_default_state(app);
        return 0;
    }
    if act == ACT_GROK_MARK_ALL_READ {
        var cleared = 0;
        var saved=true;
        for i in app.sessions.len {
            if app.sessions[i].unread {
                if !mark_chat_read(app,i) { saved=false; }
                cleared++;
            }
        }
        grok_pop_hide(app,now);
        show_toast(app,if !saved { tr(app.zh_locale,"部分已读状态仅本次生效","Some changes apply until you quit") }
            else if cleared>0 { tr(app.zh_locale,"已将全部聊天标为已读","Marked all chats as read") }
            else { tr(app.zh_locale,"暂无未读聊天","All chats are already read") },!saved,now);
        return 0;
    }
    if act == ACT_GROK_TOGGLE_THEME { return ACT_TOGGLE_THEME; }
    if act == ACT_GROK_TOGGLE_LANG { return ACT_TOGGLE_LANG; }
    grok_pop_hide(app,now);
    if act >= ACT_GROK_ENV_PERM_BASE && act < ACT_GROK_ENV_PERM_BASE + 3 {
        return ACT_SET_PERM_BASE+act-ACT_GROK_ENV_PERM_BASE;
    }
    if act>=ACT_GROK_WT_SELECT_BASE && act<ACT_CHAT_OPTIONS {
        let target=act-ACT_GROK_WT_SELECT_BASE;
        if find_worktree_idx(app,target)<0 { return -1; }
        return if target==app.active_worktree_id { 0 } else { ACT_SELECT_WT_BASE+target };
    }
    if act == ACT_GROK_OPEN_SETTINGS {
        app.settings_section = SettingsSection.General;
        return ACT_NAV_SETTINGS;
    }
    if act==ACT_GROK_PROVIDERS {
        app.settings_section=SettingsSection.Providers;
        return ACT_NAV_SETTINGS;
    }
    if act==ACT_GROK_LOGIN_GUIDE { account_open_guide(app,now); return 0; }
    if act == ACT_GROK_OPEN_APPEARANCE {
        app.settings_section = SettingsSection.Appearance;
        return ACT_NAV_SETTINGS;
    }
    if act == ACT_GROK_OPEN_SHORTCUTS {
        app.settings_section = SettingsSection.Shortcuts;
        return ACT_NAV_SETTINGS;
    }
    if act==ACT_GROK_OPEN_FOLDER { return ACT_OPEN_FOLDER; }
    if act==ACT_GROK_CREATE_WT { return ACT_OPEN_CREATE_MODAL; }
    if act==ACT_GROK_JUMP { return ACT_OPEN_PALETTE; }
    if act==ACT_GROK_FLOAT_TERM { return ACT_APPS_SELECT_BASE + 3; }
    if act==ACT_GROK_GO_HOME { return ACT_NAV_WORKSPACE; }
    if act >= ACT_GH_OPEN_LOGIN && act < ACT_GH_END { return act; }
    -1
}

fn grok_pop_section(ui: kgpui::Elements&, parent: i64, label: const u8[:], th: Theme) {
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().w_full().h(24).px(8).flex_shrink_0()) { u, row =>
        let _ = el_nowrap(u, row, label, 12, th.ink_muted, 500);
    };
}

fn grok_pop_divider(ui: kgpui::Elements&, parent: i64, th: Theme) {
    let _=ui.container(parent,kgpui::div(uid()).w_full().h(13).px(8).flex_col().justify_center().flex_shrink_0()) { u,sep =>
        let _=u.child(sep,kgpui::div(uid()).w_full().h(1).bg(th.border_subtle));
    };
}

fn workspace_line(th:Theme,act:i64,h:f32=32) -> kgpui::Element {
    // Pointer hover is animated by update_button_feedback. Only keyboard
    // navigation should paint a persistent highlight under the cursor.
    let keyboard=!grok_pop.pointer_cursor && grok_pop.cursor>=0;
    let row=kgpui::div(WORKSPACE_ROW+act).flex_row().items_center().w_full().min_w(0).h(h).px(8).gap(9).rounded(8)
        .flex_shrink_0().bg(if keyboard && workspace_row_selected(act) { th.bg_hover } else { rgba(0,0,0,0) })
        .pressed(th.bg_active).accessible(kgpui::Role.MenuItem).on_click(act);
    if keyboard { row } else { row.hover(th.bg_hover) }
}

fn grok_pop_row(ui: kgpui::Elements&, parent: i64, th: Theme, icon: i64, label: const u8[:],
                detail: const u8[:], checked: bool, act: i64, ax: const u8[:], accent_icon: bool = false) {
    let ic_col = if accent_icon { th.codex_accent } else if checked { th.ink_primary } else { th.ink_muted };
    let _ = ui.container(parent,workspace_line(th,act).aria_selected(checked),ax) { u, row =>
        if icon > 0 { let _ = el_icon(u, row, icon, 14, ic_col); }
        let _ = el_label_grow(u, row, label, 14, th.ink_primary, if checked { 500 } else { 418 });
        if detail.len > 0 { let _ = el_nowrap(u, row, detail, 13, th.ink_muted, 418); }
        if checked { let _ = el_icon(u, row, ICON_CHECK, 14, th.ink_primary); }
    };
}

fn chat_options_panel(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,rename:bool) {
    let si=find_session_idx(app,grok_pop.owner);
    if si<0 { return; }
    let s=app.sessions[si];
    let zh=app.zh_locale;
    if rename {
        grok_pop_section(ui,parent,tr(zh,"重命名聊天","Rename chat"),th);
        let _=ui.container(parent,kgpui::div(uid()).w_full().min_w(0).px(6).flex_col().h(38).justify_center()) { u,field =>
            let _=el_editor_box(u,field,ED_SEARCH,app,th,tr(zh,"聊天名称","Chat name"),32,14);
        };
        let valid=chat_title_valid(trim_slice(ed_search.text)) && !ed_search.composing;
        let _=ui.container(parent,kgpui::div(uid()).w_full().h(40).px(6).flex_row().gap(6).items_center().justify_end()) { u,buttons =>
            let _=el_pill_btn(u,buttons,tr(zh,"取消","Cancel"),0,th,ACT_GROK_RENAME_BACK,false,
                workspace_row_selected(ACT_GROK_RENAME_BACK),28,"Cancel rename",WORKSPACE_ROW+ACT_GROK_RENAME_BACK);
            let _=el_pill_btn(u,buttons,tr(zh,"保存","Save"),0,th,if valid { ACT_GROK_RENAME_SAVE } else { 0 },
                true,false,28,"Save chat name",WORKSPACE_ROW+ACT_GROK_RENAME_SAVE);
        };
        return;
    }
    grok_pop_row(ui,parent,th,ICON_PIN,if s.pinned { tr(zh,"取消置顶","Unpin") } else { tr(zh,"置顶","Pin") },
        "",false,ACT_GROK_PIN,if s.pinned { "Unpin chat" } else { "Pin chat" });
    grok_pop_row(ui,parent,th,ICON_EDIT,tr(zh,"重命名","Rename"),"",false,ACT_GROK_RENAME,"Rename chat");
    grok_pop_row(ui,parent,th,ICON_MSG_SQUARE,if s.unread { tr(zh,"标为已读","Mark as read") } else { tr(zh,"标为未读","Mark as unread") },
        "",false,ACT_GROK_READ,if s.unread { "Mark chat read" } else { "Mark chat unread" });
    grok_pop_row(ui,parent,th,ICON_FORK,tr(zh,"分支对话","Fork"),"",false,ACT_FORK_CHAT,"Fork chat");
    grok_pop_divider(ui,parent,th);
    grok_pop_row(ui,parent,th,ICON_FOLDER,if s.archived { tr(zh,"取消归档","Unarchive") } else { tr(zh,"归档","Archive") },
        "",false,ACT_GROK_ARCHIVE,if s.archived { "Unarchive chat" } else { "Archive chat" });
}

fn picker_search(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,branch:bool) {
    let zh=app.zh_locale;
    let placeholder=if branch { tr(zh,"搜索分支…","Search branches…") }
        else { tr(zh,"搜索仓库、工作树或分支…","Search repositories, worktrees, branches…") };
    let _=ui.container(parent,kgpui::div(uid()).w_full().h(44).px(13).gap(7).flex_row().items_center()
        .border_b_1().border_color(th.border_subtle).flex_shrink_0()) { u,row =>
        let _=el_icon(u,row,ICON_SEARCH,16,th.ink_muted);
        let _=u.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0).overflow_hidden()) { v,field =>
            let _=el_editor_box(v,field,ED_SEARCH,app,th,placeholder,32,14,rgba(0,0,0,0),false);
        };
        if ed_search.text.len>0 {
            let _=el_icon_btn(u,row,ICON_CLOSE,th,ACT_GROK_CLEAR,false,22,12,
                if branch { "Clear branch search" } else { "Clear workspace search" },9782);
        }
    };
}

fn picker_caption(ui:kgpui::Elements&,parent:i64,th:Theme,text:const u8[:],h:f32) {
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().h(h).px(8).flex_shrink_0()) { u,row =>
        let _=el_label_grow(u,row,text,13,th.ink_muted,418);
    };
}

fn picker_row(ui:kgpui::Elements&,parent:i64,th:Theme,act:i64,icon:i64,label:const u8[:],ax:const u8[:],
    checked:bool=false,detail:const u8[:] = "") {
    let nested=(act>=ACT_PICK_LOCAL && act<=ACT_PICK_EXISTING) || act==ACT_ENV_REMOTE;
    let _=ui.container(parent,workspace_line(th,act).aria_selected(checked),ax) { u,row =>
        if detail.len>0 { let _=u.aria_description(row,detail); }
        if icon>0 { let _=el_icon(u,row,icon,16,if th.dark { c_rgb(0xacacac) } else { th.ink_secondary }); }
        let _=el_label_grow(u,row,label,14,if act==ACT_GROK_MORE_BRANCHES { th.ink_muted } else { th.ink_primary },418);
        if checked { let _=el_icon(u,row,ICON_CHECK,14,th.ink_muted); }
        if nested { let _=el_icon(u,row,ICON_CHEVRON_RIGHT,16,th.ink_muted); }
    };
}

fn project_submenu(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let page=grok_pop.project_page;
    let title=if page==ACT_PICK_LOCAL { tr(zh,"这台 Mac","This Mac") }
        else if page==ACT_PICK_REMOTE { tr(zh,"远程","Remote") } else { tr(zh,"使用现有项","Use existing") };
    picker_row(ui,parent,th,ACT_PICK_BACK,ICON_ARROW_LEFT,title,"Back to Project Picker");
    grok_pop_divider(ui,parent,th);
    if page==ACT_PICK_REMOTE {
        picker_caption(ui,parent,th,tr(zh,"暂不支持云端执行，可使用本地副本","Cloud execution unavailable. Use a local copy."),32);
    }
    for i in 1..workspace_rows.len {
        let act=workspace_rows[i];
        if act==ACT_GROK_OPEN_FOLDER {
            grok_pop_row(ui,parent,th,ICON_FOLDER_PLUS,tr(zh,"打开本地文件夹…","Open folder…"),"⌘O",false,act,"Picker Open Folder");
        } else if act==ACT_GROK_CREATE_WT {
            picker_row(ui,parent,th,act,ICON_PLUS,tr(zh,"新建隔离工作树…","New worktree…"),"Picker Create Worktree");
        } else if act==ACT_GROK_JUMP {
            grok_pop_row(ui,parent,th,ICON_SEARCH,tr(zh,"搜索全部工作区…","Jump to workspace…"),"⌘J",false,act,"Picker Jump Workspace");
        } else if act==ACT_PICK_LOCAL_PR {
            picker_row(ui,parent,th,act,ICON_BRANCH,tr(zh,"使用本地 GitHub PR 引用…","Use local GitHub PR ref…"),"Picker Local PR");
        } else if act==ACT_PICK_LOCAL_BRANCH {
            picker_row(ui,parent,th,act,ICON_BRANCH,tr(zh,"使用本地分支…","Use local branch…"),"Picker Local Branch");
        }
    }
}

fn project_rows(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,count:i64) {
    let zh=app.zh_locale;
    picker_caption(ui,parent,th,tr(zh,"最近","Recent"),29);
    if count==0 { picker_caption(ui,parent,th,tr(zh,"没有匹配的项目","No matching workspaces"),32); }
    for i in count {
        let act=workspace_rows[i];
        if act==ACT_PICK_START {
            picker_row(ui,parent,th,act,ICON_PLUS,tr(zh,"从头开始","Start fresh"),"Picker Start Fresh");
            continue;
        }
        let wi=find_worktree_idx(app,act-ACT_GROK_WT_SELECT_BASE);
        if wi<0 { continue; }
        let wt=app.worktrees[wi];
        let name=app.txt(wt.name);
        picker_row(ui,parent,th,act,ICON_FOLDER,name,str("Pick workspace: ",name),wt.id==app.active_worktree_id,app.txt(wt.path));
    }
    grok_pop_divider(ui,parent,th);
    picker_caption(ui,parent,th,tr(zh,"工作区","Workspace"),28);
    picker_row(ui,parent,th,ACT_PICK_LOCAL,ICON_LAPTOP,tr(zh,"这台 Mac","This Mac"),"Picker This Mac");
    picker_row(ui,parent,th,ACT_PICK_REMOTE,ICON_CLOUD,tr(zh,"远程","Remote"),"Picker Remote");
}

fn branch_rows(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,count:i64) {
    let zh=app.zh_locale;
    if count==0 {
        let reason=if branch_picker.failed { tr(zh,"无法读取 Git 分支","Could not read Git branches") }
            else if branch_picker.refs.len==0 { tr(zh,"暂无本地分支","No local branches yet") }
            else { tr(zh,"没有匹配的分支","No matching branches") };
        picker_caption(ui,parent,th,reason,32);
    }
    for i in count {
        let act=workspace_rows[i];
        let idx=act-branch_picker.base;
        let name=picker_branch_name(idx);
        picker_row(ui,parent,th,act,0,name,str("Pick branch: ",name),idx==branch_picker.current);
    }
}

fn picker_popover(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,p:f32,open:bool,branch:bool) {
    let zh=app.zh_locale;
    let a=grok_pop.anchor;
    let page=if branch { 0 } else { grok_pop.project_page };
    let extra=if branch { if branch_picker.more { 1 } else { 0 } } else if page==0 { 3 } else { 0 };
    let count=max(0,workspace_rows.len-extra);
    let header=if page==0 { 44 } else { 0 };
    let footer=if extra>0 { 44 } else { 0 };
    let chrome=header+footer+14;
    let rows=max(1,count)*32;
    let natural=if branch { min(400,chrome+rows) } else if page==0 { min(460,chrome+rows+29+13+28+64) }
        else { chrome+rows+13+(if page==ACT_PICK_REMOTE { 32 } else { 0 }) };
    let width=min(if branch { 260.0 } else { 300.0 },app.viewport_w-16);
    let below=app.viewport_h-a.y-a.h-12.0;
    let above=a.y-12.0;
    let up=below<natural && above>below;
    let h=min(natural as! f32,min(max(above,below),app.viewport_h-16));
    grok_pop.capacity=max(1,((h-chrome)/32.0) as! i64);
    let x=clamp(a.x,8.0,max(8.0,app.viewport_w-width-8.0));
    let y=clamp(if up { a.y-h-4 } else { a.y+a.h+4 },8.0,max(8.0,app.viewport_h-h-8.0));
    let dy=if app.reduced_motion { 0.0 } else { (1.0-p)*(if up { 2.0 } else { -2.0 }) };
    var card=kgpui::div(GROK_POP_NODE).absolute().left(x).top(y+dy).w(width).h(h).flex_col().rounded(14)
        .bg(th.popover).border_1().border_color(if th.dark { c_rgb(0x393939) } else { th.border })
        .opacity(p).centered_scale(if app.reduced_motion { 1.0 } else { 0.98+0.02*p })
        .overflow_hidden().track_pointer().accessible(kgpui::Role.Menu);
    card.paint_only=!open;
    let _=ui.container(parent,card,if branch { "Branch Picker Menu" } else { "Project Picker Menu" }) { u,box =>
        let alpha:f32=if th.dark { 0.22 } else { 0.10 };
        let _=u.set_shadows(box,[kgpui::elevation(4,12,0,alpha),kgpui::elevation(2,5,0,alpha)]);
        if header>0 { picker_search(u,box,app,th,branch); }
        let _=u.container(box,kgpui::div(PICKER_LIST_NODE).flex_col().w_full().min_h(0).flex_1().pl(5)
            .pr(if branch && rows>h-chrome { 12 } else { 5 }).py(6)
            .track_scroll(kgpui::scroll_handle(PICKER_LIST_NODE)).overflow_hidden()) { v,list =>
            if branch { branch_rows(v,list,app,th,count); }
            else if page==0 { project_rows(v,list,app,th,count); }
            else { project_submenu(v,list,app,th); }
        };
        if footer>0 {
            let _=u.container(box,kgpui::div(uid()).flex_col().justify_center().h(44).w_full().px(5)
                .border_t_1().border_color(th.border_subtle).flex_shrink_0()) { v,row =>
                if branch {
                    picker_row(v,row,th,ACT_GROK_MORE_BRANCHES,0,tr(zh,"加载更多","Load more"),"Load more branches");
                } else {
                    picker_row(v,row,th,ACT_PICK_EXISTING,ICON_FOLDER_OPEN,tr(zh,"使用现有项…","Use existing…"),"Picker Use Existing");
                }
            };
        }
    };
}

fn account_divider(ui:kgpui::Elements&,parent:i64,th:Theme) {
    let _=ui.container(parent,kgpui::div(uid()).w_full().h(13).px(8).flex_col().justify_center().flex_shrink_0()) { u,sep =>
        let _=u.child(sep,kgpui::div(uid()).w_full().h(1).bg(if th.dark { c_rgb(0x313131) } else { th.border_subtle }));
    };
}

fn account_row(ui:kgpui::Elements&,parent:i64,th:Theme,act:i64,icon:i64,title:const u8[:],ax:const u8[:],detail:const u8[:] = "") {
    let ink=if th.dark { c_rgb(0xacacac) } else { th.ink_muted };
    var item=workspace_line(th,act);
    if act==ACT_GROK_HELP {
        item=item.aria_expanded(grok_pop.account_help);
        if grok_pop.account_help { item=item.bg(th.bg_hover); }
    }
    let _=ui.container(parent,item,ax) { u,row =>
        if act==ACT_GH_SIGN_OUT {
            let _=u.container(row,kgpui::div(uid()).relative().w(16).h(16).flex_row().items_center().flex_shrink_0()) { v,ic =>
                let _=el_icon(v,ic,ICON_ARROW_LEFT,12,ink);
                let _=v.child(ic,kgpui::div(uid()).absolute().right(1).top(1).w(6).h(14).border_y_1().border_r_1().border_color(ink).rounded(1));
            };
        } else { let _=el_icon(u,row,icon,16,ink); }
        let _=el_label_grow(u,row,title,14,th.ink_primary,500);
        if detail.len>0 { let _=el_nowrap(u,row,detail,14,th.ink_muted,418); }
        if act==ACT_GROK_HELP { let _=el_icon(u,row,ICON_CHEVRON_RIGHT,16,th.ink_muted); }
    };
}

fn account_main_rows(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    account_row(ui,parent,th,ACT_GROK_OPEN_SETTINGS,ICON_SETTINGS,tr(zh,"设置","Settings"),"Account Open Settings","⌘,");
    account_divider(ui,parent,th);
    account_row(ui,parent,th,ACT_GROK_PROVIDERS,ICON_BOT,tr(zh,"模型设置","Model settings"),"Account Model Settings");
    account_row(ui,parent,th,ACT_GROK_HELP,ICON_HELP,tr(zh,"帮助","Help"),"Account Help");
    account_divider(ui,parent,th);
    if app.github_account.signed_in {
        account_row(ui,parent,th,ACT_GH_SIGN_OUT,ICON_ARROW_LEFT,tr(zh,"退出登录","Sign out"),"Account Sign out of GitHub");
    } else {
        account_row(ui,parent,th,ACT_GH_OPEN_LOGIN,ICON_GITHUB,tr(zh,"使用 GitHub 登录","Sign in with GitHub"),"Account Sign in with GitHub");
    }
}

fn account_help_rows(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,stacked:bool) {
    let zh=app.zh_locale;
    if stacked {
        grok_pop_row(ui,parent,th,ICON_ARROW_LEFT,tr(zh,"返回账号菜单","Back to account"),"",false,ACT_GROK_HELP,"Back to Account Menu");
    }
    grok_pop_row(ui,parent,th,ICON_SEARCH,tr(zh,"命令搜索","Command search"),"⌘K",false,ACT_GROK_JUMP,"Account Open Search");
    grok_pop_row(ui,parent,th,ICON_COMMAND,tr(zh,"快捷键","Keyboard shortcuts"),"",false,ACT_GROK_OPEN_SHORTCUTS,"Account Open Shortcuts");
    grok_pop_row(ui,parent,th,ICON_BOOK,tr(zh,"GitHub 登录说明","GitHub sign-in guide"),"",false,ACT_GROK_LOGIN_GUIDE,"Account GitHub Guide");
    grok_pop_divider(ui,parent,th);
    grok_pop_row(ui,parent,th,if th.dark { ICON_MOON } else { ICON_SUN },tr(zh,"外观主题","Appearance"),
        if th.dark { tr(zh,"深色","Dark") } else { tr(zh,"浅色","Light") },false,ACT_GROK_TOGGLE_THEME,"Quick Toggle Theme");
    grok_pop_row(ui,parent,th,ICON_GLOBE,tr(zh,"界面语言","Language"),if zh { "中文" } else { "English" },false,ACT_GROK_TOGGLE_LANG,"Quick Toggle Language");
    grok_pop_row(ui,parent,th,ICON_FOLDER,tr(zh,"已归档对话","Archived chats"),"",app.sidebar_chat_filter==3,ACT_GROK_ARCHIVED,"Account Toggle Archived");
    if app.github_account.signed_in {
        grok_pop_divider(ui,parent,th);
        grok_pop_row(ui,parent,th,ICON_EXTERNAL_LINK,tr(zh,"打开 GitHub 主页","Open GitHub profile"),"",false,ACT_GH_OPEN_PROFILE,"Account Open GitHub Profile");
        grok_pop_row(ui,parent,th,ICON_REFRESH,tr(zh,"刷新 GitHub 资料","Refresh GitHub profile"),"",false,ACT_GH_REFRESH,"Account Refresh GitHub");
    }
}

fn account_card(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,r:kgpui::Rect,help:bool,stacked:bool) {
    let id=if help { ACCOUNT_HELP_NODE } else { ACCOUNT_MENU_NODE };
    let card=kgpui::div(id).absolute().left(r.x).top(r.y).w(r.w).h(r.h).flex_col().p(5).rounded(14)
        .bg(th.popover).border_1().border_color(if th.dark { c_rgb(0x393939) } else { th.border })
        .track_scroll(kgpui::scroll_handle(id)).overflow_hidden().track_pointer().accessible(kgpui::Role.Menu);
    let _=ui.container(parent,card,if help { "Account Help Menu" } else { "Account Menu" }) { u,box =>
        let alpha:f32=if th.dark { 0.22 } else { 0.10 };
        let _=u.set_shadows(box,[kgpui::elevation(4,12,0,alpha),kgpui::elevation(2,5,0,alpha)]);
        if help { account_help_rows(u,box,app,th,stacked); }
        else { account_main_rows(u,box,app,th); }
    };
}

fn account_popover(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,p:f32,open:bool) {
    let a=grok_pop.anchor;
    let width=min(ACCOUNT_MENU_WIDTH,app.viewport_w-16.0);
    let x=clamp(a.x,8.0,max(8.0,app.viewport_w-width-8.0));
    let bottom=clamp(a.y-14.0,8.0,app.viewport_h-8.0);
    let room=max(ACCOUNT_MENU_HEIGHT,bottom-8.0);
    let height=min(ACCOUNT_MENU_HEIGHT,app.viewport_h-16.0);
    let help=grok_pop.account_help;
    let side=help && account_flyout_fits(app);
    let stacked=help && !side;
    let help_h=min(room,12.0+6*32+13+(if app.github_account.signed_in { 77 } else { 0 })+(if stacked { 32 } else { 0 }));
    let h=if help { help_h } else { height };
    let w=if side { width+6+ACCOUNT_HELP_WIDTH } else { width };
    let dy=if app.reduced_motion { 0.0 } else { (1.0-p)*2.0 };
    // The common bounds keep one-click handoff outside both menus. Each
    // card has its own scroll position and a separate accessibility subtree.
    var layer=kgpui::div(GROK_POP_NODE).absolute().left(x).top(max(8.0,bottom-h)+dy).w(w).h(h)
        .opacity(p).centered_scale(if app.reduced_motion { 1.0 } else { 0.98+0.02*p });
    layer.paint_only=!open;
    let _=ui.container(parent,layer) { u,root =>
        if !stacked { account_card(u,root,app,th,kgpui::Rect {0,h-height,width,height},false,false); }
        if help {
            let r=if side { kgpui::Rect {width+6,0,ACCOUNT_HELP_WIDTH,h} } else { kgpui::Rect {0,0,width,h} };
            account_card(u,root,app,th,r,true,stacked);
        }
    };
}

fn build_grok_popovers(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let open = grok_pop.kind != GROK_POP_NONE;
    let p = grok_pop.motion.value;
    if !open && p <= 0.001 { return; }
    let kind = if open { grok_pop.kind } else { grok_pop.last_kind };
    if kind == GROK_POP_NONE { return; }
    // Never mount two copies of the shared KGPUI search editor in a handoff.
    if !open && workspace_field(kind) && (app.palette_open || app.create_modal_open || composer_menu.open) { return; }
    if open && (kind==GROK_POP_PROJECT || kind==GROK_POP_BRANCH) && grok_pop.revision!=ed_search.revision { workspace_choices(app); }

    let zh = app.zh_locale;
    let a = grok_pop.anchor;

    if open {
        var backdrop = kgpui::div(GROK_POP_BACKDROP).absolute().top(0).left(0).size_full()
            .accessible(kgpui::Role.Button).on_click(ACT_GROK_DISMISS, false);
        backdrop.cursor = kgpui::CursorStyle.Arrow;
        let _ = ui.child(parent, backdrop, "", "Dismiss Popover");
    }

    if kind==GROK_POP_ACCOUNT { account_popover(ui,parent,app,th,p,open); return; }
    if kind==GROK_POP_PROJECT || kind==GROK_POP_BRANCH {
        picker_popover(ui,parent,app,th,p,open,kind==GROK_POP_BRANCH);
        return;
    }
    let max_w: f32 = if kind == GROK_POP_SIDEBAR { 240.0 }
        else if kind == GROK_POP_CHAT { 220.0 }
        else if kind == GROK_POP_HEADER { 228.0 }
        else { 220.0 };
    let width=min(max_w,app.viewport_w-16.0);
    let above=a.y-14.0;
    let below=app.viewport_h-a.y-a.h-14.0;
    let content_h:f32=if kind==GROK_POP_SIDEBAR { 12+2*24+7*32+2*13 }
        else if kind==GROK_POP_CHAT { 12+5*32+13 }
        else if kind==GROK_POP_RENAME { 12+24+38+40 }
        else if kind==GROK_POP_HEADER { 12+7*32+13+(if app.split_layout!=SplitLayout.Single { 32 } else { 0 }) }
        else if grok_pop.local_options { 12+5*32+2*13 }
        else { 12+28+4*32+13 };
    let h=min(content_h,app.viewport_h-16);
    let footer=kind==GROK_POP_SIDEBAR;
    let context=kind==GROK_POP_CHAT || kind==GROK_POP_RENAME;
    let header_context = context && a.y < HEADER_H;
    let open_up=footer || (!context && kind!=GROK_POP_HEADER && below<h && above>below);
    let raw_x: f32 = if header_context { a.x }
        else if context { a.x+a.w+6 }
        else if kind == GROK_POP_SIDEBAR || kind == GROK_POP_HEADER { max(8.0, a.x + a.w - width) }
        else { a.x };
    let x = clamp(raw_x, 8.0, max(8.0, app.viewport_w - width - 8.0));
    let raw_y: f32 = if kind==GROK_POP_ENV { if open_up { a.y-h-4 } else { a.y+a.h+4 } } else if header_context { a.y+a.h+6 } else if context { a.y } else if open_up { a.y-h-6 } else { a.y+a.h+6 };
    let y = clamp(raw_y,8.0,max(8.0,app.viewport_h-h-8.0));

    let ax_name = if kind == GROK_POP_SIDEBAR { "Customize Sidebar Menu" }
        else if kind == GROK_POP_CHAT || kind == GROK_POP_HEADER { "Chat actions" }
        else if kind == GROK_POP_RENAME { "Rename chat panel" }
        else { "Environment Picker Menu" };

    let dy: f32 = if app.reduced_motion { 0.0 } else { (1.0 - p) * (if open_up { 2.0 } else { -2.0 }) };
    var card = kgpui::div(GROK_POP_NODE).absolute().left(x).top(y + dy).w(width).h(h)
        .flex_col().p(5).rounded(14).bg(th.popover).border_1().border_color(th.border)
        .track_scroll(kgpui::scroll_handle(GROK_POP_NODE)).overflow_hidden()
        .opacity(p).centered_scale(if app.reduced_motion { 1.0 } else { 0.98 + 0.02 * p })
        .track_pointer().accessible(kgpui::Role.Menu);
    card.paint_only = !open;

    let _ = ui.container(parent, card, ax_name) { u, box =>
        let sh_a: f32 = if th.dark { 0.22 } else { 0.10 };
        let _ = u.set_shadows(box, [kgpui::elevation(4, 12, 0, sh_a), kgpui::elevation(2, 5, 0, sh_a), kgpui::elevation(1, 1, 0, sh_a * 0.7)]);

        if context {
            chat_options_panel(u,box,app,th,kind==GROK_POP_RENAME);
        } else if kind == GROK_POP_HEADER {
            grok_pop_row(u, box, th, ICON_SPLIT_V, tr(zh, "向下分屏", "Split Down"), "", false, ACT_SPLIT_DOWN, "Split Down");
            grok_pop_row(u, box, th, ICON_SPLIT_H, tr(zh, "向右分屏", "Split Right"), "", false, ACT_SPLIT_RIGHT, "Split Right");
            if app.split_layout != SplitLayout.Single {
                grok_pop_row(u, box, th, ICON_CLOSE, tr(zh, "关闭分屏", "Single Pane"), "", false, ACT_SPLIT_SINGLE, "Single Pane");
            }
            grok_pop_divider(u, box, th);
            grok_pop_row(u, box, th, ICON_FORK, tr(zh, "分支此对话", "Fork chat"), "", false, ACT_FORK_CHAT, "Header Fork Chat");
            grok_pop_row(u, box, th, ICON_SIDEBAR_RIGHT, if app.apps_panel_open { tr(zh, "隐藏应用面板", "Hide Apps") } else { tr(zh, "显示应用面板", "Show Apps") }, "⌘⌥B", app.apps_panel_open, ACT_APPS_TOGGLE, "Header Toggle Apps");
            grok_pop_row(u, box, th, ICON_DIFF, tr(zh, "审查工作区变更", "Review Changes"), "", false, ACT_APPS_SELECT_BASE + 1, "Header Review Changes");
            grok_pop_row(u, box, th, ICON_TERMINAL, tr(zh, "打开终端", "Open Terminal"), "", false, ACT_APPS_SELECT_BASE + 3, "Header Open Terminal");
            grok_pop_row(u, box, th, ICON_NEW_CHAT, tr(zh, "新建聊天", "New Chat"), "⌘N", false, ACT_NEW_KAR_SESSION, "Header New Chat");
        } else if kind == GROK_POP_SIDEBAR {
            grok_pop_section(u, box, tr(zh, "筛选", "Filters"), th);
            grok_pop_row(u, box, th, ICON_MSG_SQUARE, tr(zh, "全部聊天", "All chats"), "", app.sidebar_chat_filter == 0, ACT_GROK_FILTER_ALL, "Sidebar Filter All");
            grok_pop_row(u, box, th, ICON_BRANCH, tr(zh, "仅当前工作区", "Current workspace"), "", app.sidebar_chat_filter == 1, ACT_GROK_FILTER_WT, "Sidebar Filter Worktree");
            grok_pop_row(u, box, th, ICON_SPARKLES, tr(zh, "未读与运行中", "Active & unread"), "", app.sidebar_chat_filter == 2, ACT_GROK_FILTER_UNREAD, "Sidebar Filter Active");
            grok_pop_row(u, box, th, ICON_FOLDER, tr(zh,"已归档","Archived"),"",app.sidebar_chat_filter==3,ACT_GROK_ARCHIVED,"Sidebar Filter Archived");
            grok_pop_divider(u, box, th);
            grok_pop_section(u, box, tr(zh, "显示", "Show"), th);
            grok_pop_row(u, box, th, ICON_FOLDER, tr(zh, "显示项目", "Show projects"), "", app.sidebar_show_projects, ACT_GROK_TOGGLE_PROJECTS, "Sidebar Toggle Projects");
            grok_pop_row(u, box, th, ICON_CHECK, tr(zh, "全部标为已读", "Mark all as read"), "", false, ACT_GROK_MARK_ALL_READ, "Sidebar Mark All Read");
            grok_pop_divider(u, box, th);
            grok_pop_row(u, box, th, ICON_SETTINGS, tr(zh, "设置…", "Settings…"), "⌘,", false, ACT_GROK_OPEN_SETTINGS, "Sidebar Open Settings");
        } else if !grok_pop.local_options {
            picker_caption(u,box,th,tr(zh,"运行位置","Run location"),28);
            let _=u.container(box,kgpui::div(uid()).flex_row().w_full().items_center().h(32).px(8).gap(9)
                .flex_shrink_0().accessible(kgpui::Role.Group),"Cloud execution unavailable") { v,row =>
                let _=el_icon(v,row,ICON_CLOUD,16,th.ink_muted);
                let _=el_label_grow(v,row,tr(zh,"云端","Cloud"),14,th.ink_muted);
                let _=el_nowrap(v,row,tr(zh,"不可用","Unavailable"),12,th.ink_faint);
            };
            picker_row(u,box,th,ACT_ENV_LOCAL,ICON_LAPTOP,tr(zh,"这台 Mac","This Mac"),"This Mac permissions",true,
                tr(zh,"查看本机执行权限","Review local execution permissions"));
            picker_row(u,box,th,ACT_ENV_REMOTE,ICON_SERVER,tr(zh,"远程控制","Remote control"),"Remote control settings");
            grok_pop_divider(u,box,th);
            picker_row(u,box,th,ACT_GROK_CREATE_WT,ICON_PLUS,tr(zh,"新建工作树","New worktree"),"Env Create Worktree");
        } else {
            let si=find_session_idx(app,grok_pop.owner);
            let perm=if si>=0 { app.sessions[si].permission } else { PermissionMode.FullAccess };
            picker_row(u,box,th,ACT_ENV_BACK,ICON_ARROW_LEFT,tr(zh,"本机权限","Local permissions"),"Back to run location");
            grok_pop_divider(u,box,th);
            grok_pop_row(u, box, th, ICON_TERMINAL, tr(zh, "完全权限", "Full access"), "", perm == PermissionMode.FullAccess, ACT_GROK_ENV_PERM_BASE + 0, "Env Permission Full");
            grok_pop_row(u, box, th, ICON_SHIELD, tr(zh, "执行前询问", "Ask before running"), "", perm == PermissionMode.AskBeforeEdits, ACT_GROK_ENV_PERM_BASE + 1, "Env Permission Ask");
            grok_pop_row(u, box, th, ICON_PLAN, tr(zh, "仅规划", "Plan only"), "", perm == PermissionMode.PlanOnly, ACT_GROK_ENV_PERM_BASE + 2, "Env Permission Plan");
            grok_pop_divider(u, box, th);
            grok_pop_row(u, box, th, ICON_TERMINAL, tr(zh, "在应用面板打开终端", "Open terminal"), "", false, ACT_GROK_FLOAT_TERM, "Env Open Terminal");
        }
    };
}
