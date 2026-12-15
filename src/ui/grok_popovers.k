namespace kwrok;
import kgpui;
import gfx;
import math;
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
let COMPOSER_PROJECT_BTN: i64 = 73000400;
let COMPOSER_ENV_BTN: i64 = 73000500;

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
let ACT_GROK_OPEN_FOLDER: i64 = 4145;
let ACT_GROK_CREATE_WT: i64 = 4146;
let ACT_GROK_JUMP: i64 = 4147;
let ACT_GROK_TOGGLE_THEME: i64 = 4148;
let ACT_GROK_TOGGLE_LANG: i64 = 4149;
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
    first:i64=0,
    capacity:i64=1,
    reveal:bool=false,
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
    grok_pop.anchor=kgpui::Rect {..};
    grok_pop.reveal=true;
    app.text_drag.id=ED_NONE;
    app.active_editor_id=if kind==GROK_POP_PROJECT { ED_SEARCH } else { ED_NONE };
    app.pty_focused=false;
    if kind==GROK_POP_PROJECT { editor_set(ED_SEARCH,""); }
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
    let changed=grok_pop.kind==GROK_POP_PROJECT && grok_pop.revision!=ed_search.revision;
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
        if grok_pop.kind==GROK_POP_PROJECT {
            if act==ACT_GROK_CLEAR { editor_set(ED_SEARCH,""); workspace_choices(app); return 0; }
            if act==ACT_GROK_PREVIOUS || act==ACT_GROK_NEXT {
                workspace_move(if act==ACT_GROK_PREVIOUS { -grok_pop.capacity } else { grok_pop.capacity },true);
                return 0;
            }
            if ed_search.composing || grok_pop.revision!=ed_search.revision { return -1; }
        }
        if workspace_row_index(act)<0 { return -1; }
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
    kgpui::div(WORKSPACE_ROW+act).flex_row().items_center().w_full().min_w(0).h(h).px(8).gap(9).rounded(8)
        .flex_shrink_0().bg(if workspace_row_selected(act) { th.bg_hover } else { rgba(0,0,0,0) })
        .hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.MenuItem).on_click(act)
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

fn workspace_search(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,count:i64) {
    let zh=app.zh_locale;
    let _=ui.container(parent,kgpui::div(uid()).w_full().h(38).px(8).gap(6).flex_row().items_center()
        .border_b_1().border_color(th.border_subtle).flex_shrink_0()) { u,row =>
        let _=el_icon(u,row,ICON_SEARCH,14,th.ink_muted);
        let _=u.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0).overflow_hidden()) { v,field =>
            let _=el_editor_box(v,field,ED_SEARCH,app,th,tr(zh,"搜索项目或工作树","Search workspaces"),32,14,rgba(0,0,0,0),false);
        };
        if ed_search.text.len>0 { let _=el_icon_btn(u,row,ICON_CLOSE,th,ACT_GROK_CLEAR,false,22,12,"Clear workspace search",9782); }
        if count>grok_pop.capacity {
            let _=el_icon_btn(u,row,ICON_ARROW_UP,th,if grok_pop.first>0 { ACT_GROK_PREVIOUS } else { 0 },false,22,12,"Previous workspaces",9783);
            let _=el_icon_btn(u,row,ICON_ARROW_DOWN,th,if grok_pop.first+grok_pop.capacity<count { ACT_GROK_NEXT } else { 0 },false,22,12,"Next workspaces",9784);
        }
    };
    let _=ui.child(parent,kgpui::div(uid()).h(6).flex_shrink_0());
    if count==0 {
        let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().justify_center().h(52).w_full()) { u,row =>
            let _=el_nowrap(u,row,tr(zh,"没有匹配的项目","No matching workspaces"),14,th.ink_muted);
        };
    }
}

fn build_grok_popovers(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let open = grok_pop.kind != GROK_POP_NONE;
    let p = grok_pop.motion.value;
    if !open && p <= 0.001 { return; }
    let kind = if open { grok_pop.kind } else { grok_pop.last_kind };
    if kind == GROK_POP_NONE { return; }
    // Never mount two copies of the shared KGPUI search editor in a handoff.
    if !open && workspace_field(kind) && (app.palette_open || app.create_modal_open || composer_menu.open) { return; }
    if open && kind==GROK_POP_PROJECT && grok_pop.revision!=ed_search.revision { workspace_choices(app); }

    let zh = app.zh_locale;
    let a = grok_pop.anchor;

    if open {
        var backdrop = kgpui::div(GROK_POP_BACKDROP).absolute().top(0).left(0).size_full()
            .accessible(kgpui::Role.Button).on_click(ACT_GROK_DISMISS, false);
        backdrop.cursor = kgpui::CursorStyle.Arrow;
        let _ = ui.child(parent, backdrop, "", "Dismiss Popover");
    }

    let count=if kind==GROK_POP_PROJECT { max(0,workspace_rows.len-3) } else { 0 };
    let max_w: f32 = if kind == GROK_POP_ACCOUNT { 234.0 }
        else if kind == GROK_POP_SIDEBAR { 240.0 }
        else if kind == GROK_POP_PROJECT { 286.0 }
        else if kind == GROK_POP_CHAT { 220.0 }
        else if kind == GROK_POP_HEADER { 228.0 }
        else { 276.0 };
    let width=min(max_w,app.viewport_w-16.0);
    let above=a.y-14.0;
    let below=app.viewport_h-a.y-a.h-14.0;
    let project_chrome:f32=12+38+6+13+3*32;
    grok_pop.capacity=clamp(((max(above,below)-project_chrome)/52.0) as! i64,1,7);
    if kind==GROK_POP_PROJECT {
        if grok_pop.cursor>=0 && grok_pop.cursor<count {
            grok_pop.first=clamp(grok_pop.first,grok_pop.cursor-grok_pop.capacity+1,grok_pop.cursor);
        }
        grok_pop.first=clamp(grok_pop.first,0,max(0,count-grok_pop.capacity));
    }
    let content_h:f32=if kind==GROK_POP_ACCOUNT {
            if app.github_account.signed_in { 12+52+9*32+4*13 } else { 12+52+7*32+3*13 }
        }
        else if kind==GROK_POP_SIDEBAR { 12+2*24+7*32+2*13 }
        else if kind==GROK_POP_PROJECT { project_chrome+max(1,min(count,grok_pop.capacity))*52 }
        else if kind==GROK_POP_CHAT { 12+5*32+13 }
        else if kind==GROK_POP_RENAME { 12+24+38+40 }
        else if kind==GROK_POP_HEADER { 12+7*32+13+(if app.split_layout!=SplitLayout.Single { 32 } else { 0 }) }
        else { 12+2*24+52+5*32+2*13 };
    let h=min(content_h,app.viewport_h-16);
    let footer=kind==GROK_POP_ACCOUNT || kind==GROK_POP_SIDEBAR;
    let context=kind==GROK_POP_CHAT || kind==GROK_POP_RENAME;
    let header_context = context && a.y < HEADER_H;
    let open_up=footer || (!context && kind!=GROK_POP_HEADER && below<h && above>below);
    let raw_x: f32 = if header_context { a.x }
        else if context { a.x+a.w+6 }
        else if kind == GROK_POP_SIDEBAR || kind == GROK_POP_HEADER { max(8.0, a.x + a.w - width) }
        else { a.x };
    let x = clamp(raw_x, 8.0, max(8.0, app.viewport_w - width - 8.0));
    let raw_y: f32 = if header_context { a.y+a.h+6 } else if context { a.y } else if open_up { a.y-h-6 } else { a.y+a.h+6 };
    let y = clamp(raw_y,8.0,max(8.0,app.viewport_h-h-8.0));

    let ax_name = if kind == GROK_POP_ACCOUNT { "Account Menu" }
        else if kind == GROK_POP_SIDEBAR { "Customize Sidebar Menu" }
        else if kind == GROK_POP_PROJECT { "Project Picker Menu" }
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
        } else if kind == GROK_POP_ACCOUNT {
            let gh_on = app.github_account.signed_in;
            var av_init: u8[>..] = [];
            github_avatar_initial(app, av_init);
            let _ = u.container(box, kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).h(52).px(8).gap(9).rounded(8).flex_shrink_0(), "Account Workspace Header") { v, hdr =>
                if gh_on {
                    let _ = v.container(hdr, kgpui::div(uid()).w(28).h(28).flex_shrink_0().rounded_full()
                        .bg(if th.dark { c_rgb(0x233830) } else { c_rgb(0xdcece5) }).items_center().justify_center()) { w, av =>
                        let _ = el_nowrap(w, av, av_init, 12, if th.dark { c_rgb(0x96d9be) } else { c_rgb(0x1f6b52) }, 600);
                    };
                    let _ = v.container(hdr, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(1)) { w, col =>
                        let _ = el_text(w, col, github_display_name(app), 13, th.ink_primary, 550);
                        let email = app.txt(app.github_account.email);
                        let sub: u8[>..] = if email.len > 0 { str("@", app.txt(app.github_account.login), " · ", email) }
                            else { str("@", app.txt(app.github_account.login), " · GitHub") };
                        let _ = el_text(w, col, sub, 11, th.ink_muted);
                    };
                } else {
                    let _ = v.container(hdr, kgpui::div(uid()).w(28).h(28).flex_shrink_0().rounded_full()
                        .bg(if th.dark { c_rgb(0x282828) } else { c_rgb(0xe8e8e8) }).items_center().justify_center()) { w, av =>
                        let _ = el_icon(w, av, ICON_GITHUB, 15, th.ink_primary);
                    };
                    let _ = v.container(hdr, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(1)) { w, col =>
                        let _ = el_text(w, col, tr(zh, "GitHub 账号", "GitHub Account"), 13, th.ink_primary, 550);
                        let _ = el_text(w, col, tr(zh, "未登录 · 仅本机模式", "Signed out · Local mode"), 11, th.ink_muted);
                    };
                }
            };
            grok_pop_divider(u, box, th);
            if gh_on {
                grok_pop_row(u, box, th, ICON_EXTERNAL_LINK, tr(zh, "打开 GitHub 主页", "Open GitHub Profile"), "", false, ACT_GH_OPEN_PROFILE, "Account Open GitHub Profile");
                grok_pop_row(u, box, th, ICON_REFRESH, tr(zh, "刷新 GitHub 资料", "Refresh GitHub Profile"), "", false, ACT_GH_REFRESH, "Account Refresh GitHub");
            } else {
                grok_pop_row(u, box, th, ICON_GITHUB, tr(zh, "使用 GitHub 登录", "Sign in with GitHub"), "", false, ACT_GH_OPEN_LOGIN, "Account Sign in with GitHub", true);
            }
            grok_pop_divider(u, box, th);
            grok_pop_row(u, box, th, ICON_SETTINGS, tr(zh, "设置", "Settings"), "⌘,", false, ACT_GROK_OPEN_SETTINGS, "Account Open Settings");
            grok_pop_row(u, box, th, if app.dark_mode { ICON_MOON } else { ICON_SUN },
                tr(zh, "外观主题", "Appearance"),
                if app.dark_mode { tr(zh, "深色", "Dark") } else { tr(zh, "浅色", "Light") },
                false, ACT_GROK_TOGGLE_THEME, "Quick Toggle Theme");
            grok_pop_row(u, box, th, ICON_GLOBE,
                tr(zh, "界面语言", "Language"),
                if zh { "中文" } else { "English" },
                false, ACT_GROK_TOGGLE_LANG, "Quick Toggle Language");
            grok_pop_divider(u, box, th);
            grok_pop_row(u, box, th, ICON_FOLDER, tr(zh, "已归档对话", "Archived chats"), "", app.sidebar_chat_filter == 3, ACT_GROK_ARCHIVED, "Account Toggle Archived");
            grok_pop_row(u, box, th, ICON_COMMAND, tr(zh, "快捷键", "Shortcuts"), "", false, ACT_GROK_OPEN_SHORTCUTS, "Account Open Shortcuts");
            grok_pop_row(u, box, th, ICON_SEARCH, tr(zh, "命令与帮助", "Commands & Search"), "⌘K", false, ACT_GROK_JUMP, "Account Open Search");
            if gh_on {
                grok_pop_divider(u, box, th);
                grok_pop_row(u, box, th, ICON_CLOSE, tr(zh, "退出 GitHub 登录", "Sign out of GitHub"), "", false, ACT_GH_SIGN_OUT, "Account Sign out of GitHub");
            }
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
        } else if kind == GROK_POP_PROJECT {
            workspace_search(u,box,app,th,count);
            for i in grok_pop.first..min(count,grok_pop.first+grok_pop.capacity) {
                let act=workspace_rows[i];
                let wi=find_worktree_idx(app,act-ACT_GROK_WT_SELECT_BASE);
                if wi<0 { continue; }
                let wt = app.worktrees[wi];
                let active = wt.id == app.active_worktree_id;
                let branch = app.txt(wt.branch);
                let name = app.txt(wt.name);
                let _ = u.container(box,workspace_line(th,act,52).aria_selected(active).aria_size_of_set(count).aria_position_in_set(i+1),
                    str("Pick workspace: ", name)) { v, row =>
                    let _ = el_icon(v, row, if wt.is_primary { ICON_FOLDER } else { ICON_BRANCH }, 14, if active { th.ink_primary } else { th.ink_muted });
                    let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w, col =>
                        let _=w.child(col,kgpui::div(uid()).w_full().text_size(14).line_height(20).font_weight(if active { 500 } else { 418 }).text_color(th.ink_primary).truncate(),name);
                        let _=w.child(col,kgpui::div(uid()).w_full().text_size(13).line_height(18).text_color(th.ink_muted).truncate(),
                            if branch.len>0 && branch!=name { branch } else { app.txt(wt.path) });
                    };
                    if wt.changed_files > 0 {
                        let _ = el_nowrap(v, row, str(wt.changed_files), FS_XS, th.ink_muted, 500);
                    }
                    if active { let _ = el_icon(v, row, ICON_CHECK, 14, th.ink_primary); }
                };
            }
            grok_pop_divider(u, box, th);
            grok_pop_row(u, box, th, ICON_FOLDER_PLUS, tr(zh, "打开本地文件夹…", "Open folder…"), "⌘O", false, ACT_GROK_OPEN_FOLDER, "Picker Open Folder");
            grok_pop_row(u, box, th, ICON_PLUS, tr(zh, "新建隔离工作树…", "New worktree…"), "⌘N", false, ACT_GROK_CREATE_WT, "Picker Create Worktree");
            grok_pop_row(u, box, th, ICON_SEARCH, tr(zh, "搜索全部工作区…", "Jump to workspace…"), "⌘J", false, ACT_GROK_JUMP, "Picker Jump Workspace");
        } else {
            let wi = find_worktree_idx(app, app.active_worktree_id);
            let branch = if wi >= 0 && app.worktrees[wi].branch.len > 0 { app.txt(app.worktrees[wi].branch) } else { "local" };
            let si = find_session_idx(app, active_session_id(app));
            let perm = if si >= 0 { app.sessions[si].permission } else { PermissionMode.FullAccess };

            grok_pop_section(u, box, tr(zh, "运行环境", "Run environment"), th);
            let _ = u.container(box, kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).h(52).px(8).gap(9).rounded(8).flex_shrink_0()
                .bg(th.bg_surface).border_1().border_color(th.border_subtle)) { v, row =>
                let _ = el_icon(v, row, ICON_LAPTOP, 15, th.ink_primary);
                let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(1)) { w, col =>
                    let _ = el_text(w, col, tr(zh, "这台 Mac", "This Mac"), 14, th.ink_primary, 500);
                    let _=w.child(col,kgpui::div(uid()).w_full().text_size(13).line_height(18).text_color(th.ink_muted).truncate(),str(branch, " · /bin/zsh"));
                };
                let _ = el_status_dot(v, row, AgentStatus.Ready, th);
                let _ = el_icon(v, row, ICON_CHECK, 14, th.ink_primary);
            };
            grok_pop_divider(u, box, th);
            grok_pop_section(u, box, tr(zh, "本地执行权限", "Local permissions"), th);
            grok_pop_row(u, box, th, ICON_TERMINAL, tr(zh, "完全权限", "Full access"), "", perm == PermissionMode.FullAccess, ACT_GROK_ENV_PERM_BASE + 0, "Env Permission Full");
            grok_pop_row(u, box, th, ICON_SHIELD, tr(zh, "执行前询问", "Ask before running"), "", perm == PermissionMode.AskBeforeEdits, ACT_GROK_ENV_PERM_BASE + 1, "Env Permission Ask");
            grok_pop_row(u, box, th, ICON_PLAN, tr(zh, "仅规划", "Plan only"), "", perm == PermissionMode.PlanOnly, ACT_GROK_ENV_PERM_BASE + 2, "Env Permission Plan");
            grok_pop_divider(u, box, th);
            grok_pop_row(u, box, th, ICON_PLUS, tr(zh, "新建隔离工作树", "New worktree"), "⇧⌘N", false, ACT_GROK_CREATE_WT, "Env Create Worktree");
            grok_pop_row(u, box, th, ICON_TERMINAL, tr(zh, "在应用面板打开终端", "Open terminal"), "", false, ACT_GROK_FLOAT_TERM, "Env Open Terminal");
        }
    };
}
