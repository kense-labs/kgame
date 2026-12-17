namespace kgame;
import kgpui;
import kgpui.desktop;
import std;
import os;

// Complete action dispatch table wiring every button, native macOS menu command,
// sidebar item, Kar turn rollback, tool approval, PTY control, provider setting,
// diff annotation, code editor save, workspace grep, and keyboard shortcut.

let ACT_EDIT_IN_IDE:i64=451;
let ACT_SPLIT_FOCUSED_RIGHT:i64=452;
let ACT_SPLIT_FOCUSED_DOWN:i64=453;

let ACT_MENU_NOOP: i64             = 99;
let ACT_NAV_WORKSPACE: i64         = 100;
let ACT_NAV_CREW:i64 = 102;
let ACT_NAV_AUTOMATIONS: i64       = 103;
let ACT_NAV_SETTINGS: i64          = 105;
let ACT_NAV_HELP: i64              = 106;
let ACT_WT_BACK: i64               = 107;
let ACT_WT_FORWARD: i64            = 108;

let ACT_TOGGLE_SIDEBAR: i64        = 110;
let ACT_TOGGLE_RIGHT: i64          = 111;
let ACT_TOGGLE_THEME: i64          = 113;
let ACT_TOGGLE_LANG: i64           = 114;
let ACT_TOGGLE_REDUCED_MOTION: i64 = 115;

let ACT_OPEN_FOLDER: i64           = 118;
let ACT_OPEN_CREATE_MODAL: i64     = 120;
let ACT_CLOSE_MODALS: i64          = 121;
let ACT_OPEN_PALETTE: i64          = 122;
let ACT_TOGGLE_FLOATING_TERM: i64  = 123;
let ACT_NEW_KAR_SESSION: i64       = 124;
let ACT_CLOSE_POPOVERS: i64        = 125;

let ACT_SPLIT_SINGLE: i64          = 130;
let ACT_SPLIT_H: i64               = 131;
let ACT_SPLIT_V: i64               = 132;

let ACT_FOCUS_ED_BASE: i64         = 200; // + ED_*

let ACT_PLAN_MODE:i64=864;
let ACT_ASK_MODE:i64=4051;
let ACT_DEBUG_MODE:i64=4052;
let ACT_GOAL_MODE:i64=4053;
let ACT_PAUSE_GOAL:i64=4054;
let ACT_PLAN_DETAIL_BUILD:i64=4055;
let ACT_PLAN_DETAIL_BACK:i64=4056;
let ACT_SEND_CHAT: i64             = 220;
let ACT_STOP_CHAT: i64             = 221;
let ACT_TOGGLE_PERM_MENU: i64      = 224;
let ACT_PANE_PERMISSIONS: i64 = 1000;
let ACT_PANE_MODELS: i64 = 1000+PANE_LIMIT;
let ACT_PANE_MENTION: i64 = 1000+PANE_LIMIT*2;
let ACT_PANE_HELP: i64 = 1000+PANE_LIMIT*3;
let ACT_TOGGLE_MODEL_MENU: i64     = 225;
let ACT_SET_PERM_BASE: i64         = 230; // + 0..2
let ACT_SET_BACKEND_BASE: i64      = 160; // + backend ID

let ACT_RUN_TERM: i64              = 240;
let ACT_CLEAR_TERM: i64            = 241;
let ACT_SWITCH_TERM_CHAT: i64      = 242;
let ACT_RESTART_PTY: i64           = 243;
let ACT_PTY_CTRL_C: i64            = 244;
let ACT_QUICK_CMD_BASE: i64        = 245; // + 0..3
let ACT_FOCUS_PTY: i64             = 249;

let ACT_DIFF_TOGGLE_MODE: i64      = 250;
let ACT_DIFF_SEND_ALL_NOTES: i64   = 251;
let ACT_DIFF_SAVE_NOTE: i64        = 252;
let ACT_DIFF_CANCEL_NOTE: i64      = 253;
let ACT_SAVE_CODE_FILE: i64        = 254;
let ACT_RUN_GREP: i64              = 255;
let ACT_QUICK_SLASH_BASE: i64      = 260; // + 0..2

let DIFF_PAGE_SIZE: i64 = 160;
let ACT_COPY_STATUS_URL: i64 = 393;
let ACT_INSPECT_PREV: i64 = 390;
let ACT_INSPECT_NEXT: i64 = 391;
let ACT_FILES_REFRESH: i64 = 392;
let ACT_DIFF_PREV: i64 = 388;
let ACT_DIFF_NEXT: i64 = 389;
let CHANGE_PAGE_SIZE: i64 = 48;
let ACT_CHANGE_PREV: i64 = 385;
let ACT_CHANGE_NEXT: i64 = 386;
let ACT_CHANGE_FOLD: i64 = 387;
let ACT_GIT_COMMIT: i64            = 270;
let ACT_GIT_REFRESH: i64           = 271;
let ACT_GIT_STAGE_ALL: i64         = 272;
let ACT_COMPANION_TOGGLE: i64      = 275;
let ACT_REFRESH_PROVIDERS: i64     = 276;
let ACT_SAVE_PROVIDER_CFG: i64     = 277;
let ACT_TEST_PROVIDER: i64         = 278;

let ACT_CREATE_FROM_BASE: i64      = 280; // + 0..3 (Smart, GitHub, Branch, Name)
let ACT_CREATE_BACKEND_BASE: i64   = 130000000; // Snapshot + provider ID
let ACT_CREATE_BACKEND_END: i64    = 140000000;
let ACT_CREATE_SUBMIT: i64         = 295;
let ACT_CREATE_CYCLE_PROJ: i64     = 296;
let ACT_CREATE_TOGGLE_ADV: i64     = 297;
let ACT_CREATE_TOGGLE_MORE: i64    = 298;
let ACT_CREATE_CYCLE_AGENT: i64    = 299;

let ACT_SETTINGS_SEC_BASE: i64     = 320; // + 0..7
let ACT_FOCUS_GROUP_BASE: i64      = 2200;

// Domain IDs are shared and monotonic. Reserve disjoint ranges even after long chats.
let ACT_SELECT_WT_BASE: i64 = 1000000;
let ACT_REMOVE_WT_BASE: i64 = 2000000;
let ACT_TOGGLE_PROJ_BASE: i64 = 3000000;
let ACT_SELECT_SESS_BASE: i64 = 4000000;
let ACT_SELECT_TAB_BASE: i64 = 5000000;
let ACT_CLOSE_TAB_BASE: i64 = 6000000;
let ACT_TOGGLE_MSG_BASE: i64 = 7000000;
let ACT_ROLLBACK_MSG_BASE: i64 = 8000000;
let ACT_APPROVE_MSG_BASE: i64 = 9000000;
let ACT_REJECT_MSG_BASE: i64 = 10000000;
let ACT_DIFF_FILE_BASE: i64 = 11000000;
let ACT_DIFF_STAGE_BASE: i64 = 12000000;
let ACT_DIFF_NOTE_SEND_BASE: i64 = 13000000;
let ACT_DIFF_NOTE_DEL_BASE: i64 = 14000000;
let ACT_FILE_OPEN_BASE: i64 = 15000000;
let ACT_SEARCH_HIT_BASE: i64 = 16000000;
let ACT_PALETTE_EXEC_BASE: i64 = 17000000;
let ACT_STOP_SESSION_BASE: i64 = 21000000;
let ACT_STOP_TASK_BASE:i64=22000000;
let ACT_APPROVE_ALWAYS_BASE:i64=18000000;
let ACT_CHAT_SCROLL_END:i64=4456; // + group, outside every per-pane menu range

fn active_worktree_dir(app: AppState&) -> const u8[:] {
    let widx = find_worktree_idx(app, app.active_worktree_id);
    if widx >= 0 {
        let p = app.txt(app.worktrees[widx].path);
        if p.len > 0 { return p; }
    }
    if app.projects.len > 0 { return app.txt(app.projects[0].path); }
    "."
}

// A draft belongs to the chat even when the user visits a file or another
// worktree. Switch the editable copy only when a different chat is activated.
fn bind_composer(app: AppState&, sid: i64) {
    let idx = find_session_idx(app,sid);
    if idx < 0 { return; }
    if sid == app.composer_session { let _=mark_chat_read(app,idx); return; }
    app.task_preview=TaskPreview {..};
    inline_sync(app);
    let previous = find_session_idx(app,app.composer_session);
    if previous >= 0 {
        if !str_eq(app.txt(app.sessions[previous].draft),ed_composer.text) {
            app.sessions[previous].draft = app.put_txt(ed_composer.text);
        }
        app.sessions[previous].cursor = ed_composer.selection;
    }
    app.composer_session = sid;
    reset_composer_scroll();
    let s = app.sessions[idx];
    let _ = ed_composer.load_text(app.txt(s.draft));
    let _ = ed_composer.select_range(s.cursor.anchor,s.cursor.cursor);
    inline_sync(app);
    let _=mark_chat_read(app,idx);
}

fn ensure_pane_tab(app: AppState&, group: i64, kind: PaneKind, title: const u8[:], provider: ProviderKind, session_id: i64, file_idx: i64, create_new: bool = false) -> i64 {
    if kind == PaneKind.Chat { bind_composer(app,session_id); }
    for i in app.tabs.len {
        let t = app.tabs[i];
        if !create_new && t.group == group && t.worktree_id == app.active_worktree_id && t.kind == kind && (kind != PaneKind.Chat || t.session_id == session_id) && (kind != PaneKind.Editor || t.file_idx == file_idx) {
            if kind == PaneKind.Editor || kind == PaneKind.Diff {
                if title.len > 0 && !str_eq(title, app.txt(t.title)) { app.tabs[i].title = app.put_txt(title); }
                app.tabs[i].file_idx = file_idx;
            }
            app.visit_order++;
            app.tabs[i].visited = app.visit_order;
            set_active_tab_for_group(app, group, t.id);
            app.focused_group = group;
            return t.id;
        }
    }
    let tid = alloc_id(app);
    app.visit_order++;
    app.tabs.push(TabItem {
        visited: app.visit_order,
        id: tid, group: group, worktree_id: app.active_worktree_id, kind: kind,
        provider: provider, status: AgentStatus.Ready, title: app.put_txt(title),
        session_id: session_id, file_idx: file_idx, pinned: false,
    });
    set_active_tab_for_group(app, group, tid);
    app.focused_group = group;
    tid
}

fn close_popovers(app: AppState&) {
    for i in app.web_tabs.len { if app.web_tabs[i].more { web_more_close(app.web_tabs[i]); } }
    if term_menu.key!=0 { close_terminal_menu(); }
    if grok_pop_open() { grok_pop_hide(app,app.motion.now_ms); }
    if mention_menu.open { mention_close(app,app.motion.now_ms); }
    if slash_menu.open { slash_close(app,app.motion.now_ms); }
    if composer_menu.open { composer_menu_close(app); }
    app.flow.menu=0;
    market.panel.menu=false;
    if app.model_menu_open {
        if app.active_editor_id==ED_MODEL_FILTER { app.active_editor_id=app.model_menu.previous; }
        if app.text_drag.id==ED_MODEL_FILTER { app.text_drag.id=ED_NONE; }
    }
    app.review.options= -1;
    app.permission_menu_open = false;
    app.model_menu_open = false;
}

fn remove_tab_at(tabs: TabItem[>..<]&, idx: i64) {
    if idx < 0 || idx >= tabs.len { return; }
    for i in idx..tabs.len - 1 { tabs[i] = tabs[i + 1]; }
    let _ = tabs.pop();
}

fn remove_note_at(notes: DiffNote[>..<]&, idx: i64) {
    if idx < 0 || idx >= notes.len { return; }
    for i in idx..notes.len - 1 { notes[i] = notes[i + 1]; }
    let _ = notes.pop();
}

fn new_chat(app: AppState&, now_ms: i64, backend: i64 = -1) -> bool {
    let dir = str(active_worktree_dir(app));
    let store = str(app.txt(app.kar_store_dir));
    let b = if backend<0 { new_chat_backend(app) } else { backend };
    let model_s = if backend<0 { str(new_chat_model(app,b)) } else { str(available_model_id(app,b)) };
    var cid: u8[>..] = [];
    if !kar_create_chat(store, backend_name(b), runtime_bin_for_backend(app, b), dir, model_s, cid) {
        show_toast(app,tr(app.zh_locale,"无法保存新会话","Could not save the new chat"),true,now_ms);
        return true;
    }
    app.kar_total_chats = count_kar_store_chats(store);
    let sid = alloc_id(app);
    let prov = backend_to_provider(b);
    app.sessions.push(SessionInfo {
        id: sid, worktree_id: app.active_worktree_id,
        kar_chat_id: app.put_txt(cid), kar_thread_id: arena_empty(), kar_turns: 0,
        provider: prov, model: app.put_txt(model_s), model_mode:if backend<0 { 0 } else { 2 },
        title: app.put_txt(str("Chat #", app.kar_total_chats)),
        age: app.put_txt("new"), last_activity_s: time_ns()/1000000000, status: AgentStatus.Ready, permission: PermissionMode.FullAccess,
        worked_secs: 0, unread: false,
    });
    let _=save_chat_preferences(app,app.sessions.len-1);
    if backend>=0 { let _=save_model_choice(app,app.sessions.len-1); }
    let _ = ensure_pane_tab(app, app.focused_group, PaneKind.Chat, str("Chat #", app.kar_total_chats), prov, sid, -1);
    app.top_view = TopView.Workspace;
    app.apps_fullscreen = false;
    app.active_editor_id = ED_COMPOSER;
    app.pty_focused = false;
    return true;
}

fn group_visible(layout: EffectiveLayout, group: i64) -> bool {
    group>=0 && group<layout.groups
}

fn move_hidden_tab(app: AppState&, index: i64) {
    let tab = app.tabs[index];
    if active_tab_id_for_group(app,tab.group) == tab.id {
        var next = -1;
        for t in app.tabs {
            if t.worktree_id == tab.worktree_id && t.group == tab.group && t.id != tab.id { next = t.id; break; }
        }
        set_active_tab_for_group(app,tab.group,next);
    }
    app.tabs[index].group = 0;
    app.focused_group = 0;
}

fn select_tab(app: AppState&, tid: i64, now_ms: i64) -> bool {
    let idx = find_tab_idx(app, tid);
    if idx >= 0 {
        if app.model_menu_open || app.permission_menu_open || grok_pop_open() { close_popovers(app); }
        let t = app.tabs[idx];
        if t.worktree_id != app.active_worktree_id {
            if find_worktree_idx(app, t.worktree_id) < 0 { return false; }
            switch_active_worktree(app, t.worktree_id, now_ms, true);
            if app.active_worktree_id!=t.worktree_id { return false; }
        }
        app.top_view = TopView.Workspace;
        if t.kind == PaneKind.Browser {
            if web_index(app, tid) < 0 { return false; }
            // WebKit owns the right-hand panel. Selecting a page must not
            // replace the chat binding that handles send, paste and models.
            apps_leave_input(app);
            app.visit_order++;
            app.tabs[idx].visited = app.visit_order;
            apps_open_tab(app, AppsTab.Browser, now_ms);
            return true;
        }
        if t.kind != PaneKind.Editor || is_photo(app,t.file_idx) { close_find(app); close_disk_review(app); }
        if t.kind==PaneKind.Diff && !app.review.all && app.parts.len==0 && app.diff_files.len>0 {
            let _ = git_load_diff_for_file(app,str(active_worktree_dir(app)),app.active_diff_file);
        }
        if t.kind == PaneKind.Editor && !is_photo(app,t.file_idx) {
            if t.file_idx < 0 || t.file_idx >= app.documents.len || !load_file_into_code_editor(app, str(active_worktree_dir(app)), str(app.txt(app.documents[t.file_idx].path))) {
                show_toast(app,tr(app.zh_locale,"文件无法重新打开","Cannot reopen this file"),true,now_ms);
                return true;
            }
        }
        if !group_visible(compute_effective_layout(app),t.group) {
            move_hidden_tab(app,idx);
        }
        if app.web_editing>0 || web_responsive_field(app.active_editor_id) { web_park(app); }
        if app.web_find!=tid { app.web_find= -1; }
        app.focused_group = app.tabs[idx].group;
        app.visit_order++;
        app.tabs[idx].visited = app.visit_order;
        set_active_tab_for_group(app, app.focused_group, tid);
        app.floating_terminal_open = false;
        if t.kind == PaneKind.Terminal {
            let key=selected_shell(app,tid);
            bind_terminal_input(app,key);
            if app.run_shells { let _ = start_terminal(app,key,now_ms); }
            app.pty_focused = true;
            app.active_editor_id = ED_NONE;
        }
        else if t.kind == PaneKind.Chat {
            app.apps_fullscreen = false;
            bind_composer(app,t.session_id);
            app.pty_focused=false;
            app.active_editor_id=if task_review_open(app,t.session_id) { ED_NONE } else { ED_COMPOSER };
        }
        else if t.kind == PaneKind.Editor { app.pty_focused = false; app.active_editor_id = if is_photo(app,t.file_idx) { ED_NONE } else { ED_CODE }; }
        else { app.pty_focused = false; app.active_editor_id = ED_NONE; }
        return true;
    }
    return false;
}

fn restore_workspace_focus(app: AppState&, now_ms: i64) {
    app.active_editor_id = ED_NONE;
    app.pty_focused = app.floating_terminal_open;
    if !app.pty_focused && app.top_view == TopView.Workspace {
        let _ = select_tab(app,active_tab_id_for_group(app,app.focused_group),now_ms);
    }
}

// Menu actions follow the selected row. Transcript actions additionally
// carry a validated message id, so a fork cannot include later replies.
fn fork_conversation(app:AppState&,sid:i64,turn:i64,message:i64,now:i64) -> bool {
    let si=find_session_idx(app,sid);
    if si<0 || talk_input_locked() || ed_composer.composing { return false; }
    let s=app.sessions[si];
    if session_running(app,sid) {
        show_toast(app,tr(app.zh_locale,"请等待当前回复结束后再分支","Wait for the current reply before forking"),false,now);
        return true;
    }
    let through=if message<0 { s.kar_turns } else { turn };
    let backend=chat_backend(app,sid);
    if s.kar_turns>0 {
        var dst:i64= -1;
        if through<=0 || through>s.kar_turns || !kar_valid_id(app.txt(s.kar_chat_id)) ||
           !kar_fork_chat_to_worktree(app,sid,through,backend,"",now,dst) {
            show_toast(app,tr(app.zh_locale,"无法从这一轮创建分支","Could not fork this turn"),true,now);
        }
        return true;
    }
    // Unsaved local output has no Kar history to clone. Keep it in the
    // original workspace, and never duplicate live command approvals.
    if find_worktree_idx(app,s.worktree_id)<0 { return false; }
    if s.worktree_id!=app.active_worktree_id { switch_active_worktree(app,s.worktree_id,now,true); }
    if s.worktree_id!=app.active_worktree_id { return false; }
    let before=app.sessions.len;
    let _=new_chat(app,now,backend);
    if app.sessions.len==before { return true; }
    let dst=app.sessions[before].id;
    let title=app.put_txt(str(app.txt(s.title),tr(app.zh_locale," (分支)"," (Fork)")));
    app.sessions[before].title=title;
    app.sessions[before].custom_title=true;
    app.sessions[before].permission=s.permission;
    for ti in app.tabs.len {
        if app.tabs[ti].kind==PaneKind.Chat && app.tabs[ti].session_id==dst { app.tabs[ti].title=title; }
    }
    let n=app.messages.len;
    for mi in n {
        let m=app.messages[mi];
        if m.session_id!=sid { continue; }
        if m.kind==MsgKind.UserPrompt || m.kind==MsgKind.AssistantText || m.kind==MsgKind.ReasoningFold || m.kind==MsgKind.ToolRow {
            var copy=m;
            copy.id=alloc_id(app);
            copy.session_id=dst;
            copy.kar_turn=0;
            app.messages.push(copy);
        }
        if m.id==message { break; }
    }
    let saved=save_chat_preferences(app,before) && save_chat_listing(app,before);
    show_toast(app,if saved { tr(app.zh_locale,"已创建分支对话","Forked chat") }
        else { tr(app.zh_locale,"无法保存分支设置","Could not save fork preferences") },!saved,now);
    true
}

let CANVAS_REMOVE:i64=5204;
fn canvas_begin(app:AppState&,now:i64) -> bool {
    let sid=model_owner(app);
    let si=find_session_idx(app,sid);
    if si<0 || sid!=app.composer_session || app.sessions[si].worktree_id!=app.active_worktree_id {
        show_toast(app,tr(app.zh_locale,"请先打开对话","Open a chat first"),false,now);
        return false;
    }
    if ed_composer.composing || ed_canvas.composing || talk_input_locked() { return false; }
    if app.sessions[si].multitask {
        show_toast(app,tr(app.zh_locale,"请先退出多任务模式","Exit multitask mode first"),false,now);
        return false;
    }
    close_popovers(app);
    app.apps_fullscreen=false;
    app.sessions[si].canvas_pending=true;
    if app.sessions[si].draft_mode==DraftMode.Goal { app.sessions[si].draft_mode=DraftMode.Normal; }
    app.pty_focused=false;
    app.active_editor_id=ED_COMPOSER;
    editor_set(ED_CANVAS,"");
    true
}

fn select_chat_session(app:AppState&,sid:i64,now_ms:i64) -> bool {
    let idx = find_session_idx(app, sid);
    if idx >= 0 {
        let s = app.sessions[idx];
        if s.worktree_id != app.active_worktree_id {
            if find_worktree_idx(app,s.worktree_id)<0 { return false; }
            switch_active_worktree(app, s.worktree_id, now_ms, true);
            if app.active_worktree_id!=s.worktree_id { return false; }
        }
        let _=mark_chat_read(app,idx);
        app.top_view = TopView.Workspace;
        app.apps_fullscreen = false;
        for t in app.tabs {
            if t.worktree_id == s.worktree_id && t.kind == PaneKind.Chat && t.session_id == sid { return select_tab(app,t.id,now_ms); }
        }
        let _ = ensure_pane_tab(app, app.focused_group, PaneKind.Chat, app.txt(s.title), s.provider, sid, -1);
        app.active_editor_id = ED_COMPOSER;
        app.pty_focused = false;
        return true;
    }
    return false;
}

// A steer is an extra user message in the existing turn. Do not clear a
// newer draft, or take focus back from another tab, on a late acknowledgement.
fn accept_chat_steer(app:AppState&,job:LiveAiStream&,body:Span,now:i64) {
    let sid=job.session_id;
    let si=find_session_idx(app,sid);
    if si<0 || body.len==0 { return; }
    if job.codex.steer_owns_draft {
        let text=app.txt(body);
        if sid==app.composer_session {
            if !ed_composer.composing && trim_slice(ed_composer.text)==text { editor_set(ED_COMPOSER,""); }
        } else if trim_slice(app.txt(app.sessions[si].draft))==text {
            app.sessions[si].draft=arena_empty();
        }
    }
    let offset=max(job.tool_boundary,chat_live_prefix(job.answer.data[..job.answer.len]).len);
    job.tool_boundary=offset;
    app.messages.push(ChatMsg {id:alloc_id(app),session_id:sid,kar_turn:job.kar_turn,kind:MsgKind.UserPrompt,
        sent_at_s:time_ns()/1000000000,provider:app.sessions[si].provider,title:app.put_txt("You"),
        body:body,timestamp:app.put_txt("now"),expanded:true,tool_offset:offset,..});
    if job.codex.steer_owns_draft && sid==app.composer_session { dock_composer(app,sid,now); }
}

fn can_steer(app:AppState&,sid:i64) -> bool {
    if sid!=app.composer_session || ed_composer.composing || attachment_count(app,sid)>0 ||
        !codex_steer_ready(app,sid) { return false; }
    let text=trim_slice(ed_composer.text);
    text.len>0 && text[0]!='/' && text.len<=8192
}

fn latest_plan(app:AppState&,sid:i64) -> i64 {
    if sid<0 || session_running(app,sid) { return -1; }
    var i=app.messages.len;
    while i>0 {
        i--;
        let m=app.messages[i];
        if m.session_id!=sid || m.kar_turn<=0 { continue; }
        if m.kind==MsgKind.UserPrompt && m.tool_offset<0 { return -1; }
        if m.kind==MsgKind.AssistantText { return if m.plan_result && m.body.len>0 { i } else { -1 }; }
    }
    -1
}

// The button approves exactly the plan that was displayed. Do not send an
// unrelated composer draft, attachments or a plan from another worktree.
fn build_local_plan(app:AppState&,mi:i64,now:i64) -> bool {
    let si=task_owner(app);
    if si<0 || !local_plan_available(app,mi) || ed_composer.composing ||
       talk_input_locked() || app.top_view!=TopView.Workspace || file_sheet.panel!=0 { return false; }
    let s=app.sessions[si];
    let m=app.messages[mi];
    if task_review_open(app,s.id) { return false; }
    let request=tr(app.zh_locale,"在本地实施上面的计划并验证结果。","Implement the plan above locally and verify the result.");
    let cwd=str(active_worktree_dir(app));
    let mid=alloc_id(app);
    app.messages.push(ChatMsg {id:mid,session_id:s.id,kind:MsgKind.UserPrompt,sent_at_s:time_ns()/1000000000,
        provider:s.provider,title:app.put_txt("You"),body:app.put_txt(request),
        timestamp:app.put_txt("now"),expanded:true,..});
    app.sessions[si].planning=false;
    if !run_turn_direct(app,s.id,request,cwd,now,mid,[],"",m.body) {
        app.sessions[si].planning=s.planning;
        return true;
    }
    app.active_editor_id=ED_COMPOSER;
    app.pty_focused=false;
    true
}

fn open_automation_library(app:AppState&) {
    app.top_view=TopView.Automations;
    flow_reset(app);
    flow_clear_filter(app);
    close_popovers(app);
}
fn handle_action(app: AppState&, raw_act: i64, now_ms: i64) -> bool {
    var act = raw_act;
    var initial_name:u8[>..]=[];
    if app.flow.menu!=0 && app.top_view==TopView.Automations {
        if act==ACT_CLOSE_POPOVERS || act==ACT_CLOSE_MODALS { return flow_pick(app,FLOW_DISMISS); }
        return flow_pick(app,act);
    }
    if app.github_login_open {
        if act == ACT_CLOSE_MODALS || act == ACT_GH_CLOSE_LOGIN {
            return github_auth_dispatch(app, ACT_GH_CLOSE_LOGIN, now_ms);
        }
        if act == ACT_FOCUS_ED_BASE + ED_GITHUB_TOKEN {
            app.active_editor_id = ED_GITHUB_TOKEN;
            app.pty_focused = false;
            return true;
        }
        if act >= ACT_GH_OPEN_LOGIN && act < ACT_GH_END {
            return github_auth_dispatch(app, act, now_ms);
        }
        return false;
    }
    if app.remove_target>=0 {
        let target=app.remove_target;
        if act==TREE_CONFIRM_REMOVE {
            if git_remove_worktree_real(app,target,now_ms) { app.remove_target= -1; }
            return true;
        }
        if act==TREE_CANCEL_REMOVE || act==ACT_CLOSE_MODALS {
            app.remove_target= -1;
            return true;
        }
        return false;
    }
    if project_dialog_open(app) { return project_dialog_action(app,act,now_ms); }
    if app.tree_in_settings && app.top_view!=TopView.Settings { app.tree_in_settings=false; }
    if tree_choice_open(app) {
        if act==ACT_OPEN_FOLDER && app.tree_choice==TreeChoice.Project { tree_close_choice(app); }
        else if act==TREE_SETTINGS && app.tree_choice==TreeChoice.Agent {
            tree_close_choice(app);
            app.create_modal_open=false;
            app.tree_in_settings=true;
            return settings_action(app,SET_MODELS,now_ms);
        } else { return tree_choice_action(app,act); }
    }
    if act>=ACT_CREATE_BACKEND_BASE && act<ACT_CREATE_BACKEND_END { return false; }
    if app.create_modal_open && act!=ACT_CLOSE_MODALS && act!=ACT_OPEN_FOLDER && act!=TREE_BASE && act!=TREE_BRANCH &&
       act!=ACT_FOCUS_ED_BASE+ED_CREATE_NAME && act!=ACT_FOCUS_ED_BASE+ED_CREATE_PROMPT &&
       (act<ACT_CREATE_FROM_BASE || act>ACT_CREATE_CYCLE_AGENT) { return false; }
    if !app.create_modal_open && ((act>=ACT_CREATE_FROM_BASE && act<=ACT_CREATE_CYCLE_AGENT) || act==TREE_BRANCH || act==TREE_BASE ||
       act==ACT_FOCUS_ED_BASE+ED_CREATE_NAME || act==ACT_FOCUS_ED_BASE+ED_CREATE_PROMPT) { return false; }
    if act==ACT_FOCUS_ED_BASE+ED_CREATE_PROMPT && !app.create_advanced_open { return false; }
    if act==TREE_BASE || act==TREE_BRANCH {
        tree_open_choice(app,if act==TREE_BASE { TreeChoice.Base } else { TreeChoice.Branch });
        return true;
    }
    if act>=ACT_COMPOSER_PANE && act<ACT_COMPOSER_PANE_END {
        if grok_pop_open() { return false; }
        act=composer_pane_action(app,act,now_ms);
        if act<=0 { return false; }
    }
    if act==ACT_SPLIT_FOCUSED_RIGHT || act==ACT_SPLIT_FOCUSED_DOWN {
        if app.top_view!=TopView.Workspace || app.palette_open || app.file_view.open || web_more_open(app) { return false; }
        let down=act==ACT_SPLIT_FOCUSED_DOWN;
        if !grok_pop_open() && (app.pty_focused || app.floating_terminal_open) && active_terminal_key(app)>0 {
            act=if down { ACT_TERM_DOWN } else { ACT_TERM_RIGHT };
        } else { act=if down { ACT_SPLIT_DOWN } else { ACT_SPLIT_RIGHT }; }
    }
    if workspace_menu_action(act) || grok_pop_open() {
        let next = grok_pop_dispatch(app, act, now_ms);
        if next <= 0 { return next == 0; }
        act = next;
    }
    if act>=1940 && act<1970 { return mention_action(app,act,now_ms); }
    if (act>=ACT_SLASH_ITEM && act<ACT_SLASH_ITEM+SLASH_TOTAL) ||
        (act>=ACT_SLASH_SKILL && act<ACT_SLASH_SKILL_END) {
        let next=slash_dispatch(app,act,now_ms);
        if next<=0 { return next==0; }
        act=next;
    }
    if app.file_view.open { return attachment_view_action(app,act,now_ms); }
    if mention_menu.open && act!=ACT_FOCUS_ED_BASE+ED_COMPOSER { mention_close(app,now_ms); }
    if slash_menu.open && act!=ACT_FOCUS_ED_BASE+ED_COMPOSER { slash_close(app,now_ms); }
    if talk.settings {
        return talk_menu_action(app,act,now_ms);
    }
    if (act>=DICTATE && act<=VOICE_SETTINGS_CLOSE) || act==DICTATE_MORE {
        if act==DICTATE || act==VOICE_START || act==VOICE_RESUME || (act==VOICE_MUTE && !talk_listening()) {
            if !app.window_focused { return false; }
        }
        return talk_action(app,act,now_ms);
    }
    if talk_input_locked() && (act==ACT_FOCUS_ED_BASE+ED_COMPOSER || act==ACT_SEND_CHAT ||
       act==ACT_PLAN_MODE || act==ACT_COMPOSER_MENU || act==ACT_MENTION || act==ACT_MULTITASK) { return false; }
    if (act>=ACT_COMPOSER_MENU && act<ACT_CHAT_SETTINGS) || composer_match_action(act) || (composer_menu.open &&
        (act==ACT_CLOSE_MODALS || act==ACT_CLOSE_POPOVERS || act==ACT_FOCUS_ED_BASE+ED_SEARCH)) {
        let next=composer_menu_dispatch(app,act,now_ms);
        if next<=0 { return next==0; }
        act=next;
    }
    if act==ACT_PLAN_MODE || act==ACT_ASK_MODE || act==ACT_DEBUG_MODE || act==ACT_GOAL_MODE ||
       act==ACT_PAUSE_GOAL || act==ACT_MULTITASK || act==ACT_TASK_EXIT {
        if talk_input_locked() { return false; }
        if session_running(app,app.composer_session) {
            show_toast(app,tr(app.zh_locale,"请在当前回复结束后切换模式","Wait for this turn to finish before switching modes"),false,now_ms);
            return true;
        }
    }
    if act==ACT_FILE_ADD || act==ACT_FILE_LOCAL {
        let sid=attachment_owner(app);
        if sid<0 {
            show_toast(app,tr(app.zh_locale,"请先退出多任务或结束语聊","Leave multitask or voice chat first"),false,now_ms);
            return true;
        }
        if act==ACT_FILE_LOCAL {
            let _=file_browse(app,now_ms);
            return true;
        }
        picker_open(app,Picker.Mention);
        app.file_picker=true;
        return true;
    }
    if act==ACT_FILE_BROWSE {
        if !app.palette_open || !app.file_picker || app.picker!=Picker.Mention || app.file_pick_owner!=app.composer_session { return false; }
        picker_close(app);
        let _=file_browse(app,now_ms);
        return true;
    }
    if act>=ATTACHMENT_ACTION && act<ATTACHMENT_REMOVE+1000000 { return attachment_action(app,act,now_ms); }
    if act==ACT_MULTITASK && file_sheet.panel!=0 && file_sheet.sid==app.composer_session { return true; }
    if act==ACT_MULTITASK && attachment_count(app,app.composer_session)>0 {
        show_toast(app,tr(app.zh_locale,"请先发送或移除当前附件","Send or remove the current attachments first"),false,now_ms);
        return true;
    }
    if act==ACT_CHAT_SETTINGS { return settings_action(app,SET_CONVERSATIONS,now_ms); }
    if act>=ACT_MOD_SUBMIT && act<1900 {
        if app.top_view!=TopView.Settings || (app.settings_section!=SettingsSection.Chat && app.settings_section!=SettingsSection.Voice) { return false; }
        return chat_preference_action(app,act,now_ms);
    }
    if act>=MODEL_ROW && act<=MODEL_TUNE_END { return model_action(app,act,now_ms); }
    if act==ACT_FOCUS_ED_BASE+ED_MODEL_FILTER { return app.model_menu_open; }
    if act==ACT_CLOSE_MODALS && (app.model_menu_open || app.permission_menu_open) {
        close_popovers(app);
        return true;
    }
    if app.palette_open && act >= ACT_PALETTE_TAB_BASE && act < ACT_PALETTE_TAB_BASE + 3 {
        return apps_panel_dispatch(app, act, now_ms);
    }
    if act >= ACT_PICK_ROW && act < ACT_PICK_ROW + 20 {
        let idx = picker_start(app) + act - ACT_PICK_ROW;
        if !app.palette_open || idx < 0 || idx >= app.pick_rows.len || app.pick_revision != ed_search.revision { return false; }
        act = app.pick_rows[idx].action;
        picker_close(app);
        if app.picker==Picker.ReviewRecipient { return deliver_review(app,act,now_ms); }
        if act == ACT_OPEN_CREATE_MODAL && app.picker == Picker.Jump { initial_name.append(trim_slice(ed_search.text)); }
        if act >= ACT_SETTINGS_SEC_BASE && act < ACT_SETTINGS_SEC_BASE + 8 {
            enter_settings(app);
            app.active_editor_id = ED_NONE;
            app.pty_focused = false;
        }
        if act >= ACT_SPLIT_SINGLE && act <= ACT_SPLIT_V { app.top_view = TopView.Workspace; }
        if act>=ACT_INDEX_FILE && act<ACT_STOP_SESSION_BASE {
            let fi = act - ACT_INDEX_FILE;
            if fi >= app.index_files.len || app.index_owner != app.active_worktree_id { return true; }
            let path = str(index_path(app, app.index_files[fi]));
            if app.picker == Picker.Mention {
                if app.file_pick_owner!=app.composer_session { return true; }
                if app.file_picker {
                    let dir=active_worktree_dir(app);
                    if !document_path_ok(dir,path) {
                        show_toast(app,tr(app.zh_locale,"文件已移走或不可读取","File moved or unavailable"),true,now_ms);
                        return true;
                    }
                    let _=attachment_path(app,app.file_pick_owner,str(dir,"/",path),now_ms);
                    return true;
                }
                let first=min(ed_composer.selection.anchor,ed_composer.selection.cursor);
                let last=max(ed_composer.selection.anchor,ed_composer.selection.cursor);
                let start=if app.pick_replace_at && mention_trigger() { max(0,last-1) } else { first };
                let _=insert_file_reference(app,path,start,last,now_ms);
                return true;
            }
            return open_document(app, path, app.pick_line, app.pick_column, now_ms);
        }
    }
    if act>=CONTEXT_TOGGLE && act<CONTEXT_CARD { return context_action(app,act,now_ms); }
    if act >= ACT_PANE_PERMISSIONS && act < ACT_PANE_HELP+PANE_LIMIT {
        let g = (act-ACT_PANE_PERMISSIONS)%PANE_LIMIT;
        let tid = active_tab_id_for_group(app,g);
        let ti = find_tab_idx(app,tid);
        if app.create_modal_open || app.palette_open || app.top_view != TopView.Workspace ||
           ti < 0 || app.tabs[ti].kind != PaneKind.Chat || !group_visible(compute_effective_layout(app),g) { return false; }
        if app.focused_group != g { let _ = select_tab(app,tid,now_ms); }
        act = if act < ACT_PANE_MODELS { ACT_TOGGLE_PERM_MENU }
            else if act < ACT_PANE_MENTION { ACT_TOGGLE_MODEL_MENU }
            else if act < ACT_PANE_HELP { ACT_MENTION } else { ACT_QUICK_SLASH_BASE+2 };
    }
    if act == ACT_PICK_PREV || act == ACT_PICK_NEXT {
        if !app.palette_open { return false; }
        picker_move(app, if act == ACT_PICK_NEXT { 1 } else { -1 });
        return true;
    }
    if act == ACT_QUICK_OPEN || act == ACT_OPEN_PALETTE || act == ACT_JUMP || act == ACT_MENTION {
        let mode = if act == ACT_QUICK_OPEN { Picker.Files } else if act == ACT_JUMP { Picker.Jump }
            else if act == ACT_MENTION { Picker.Mention } else if app.top_view == TopView.Settings { Picker.Settings } else { Picker.All };
        picker_open(app, mode);
        return true;
    }
    if act == ACT_CLOSE_MODALS && app.palette_open { picker_close(app); return true; }
    if act==ACT_CLOSE_MODALS && app.top_view==TopView.Customize && !app.create_modal_open &&
       !app.floating_terminal_open && !app.file_view.open && !shared_search_busy(app) {
        if market.adding && !market.managing { return market_action(app,MARKET_BACK,now_ms); }
        if market.detail>=0 { return market_action(app,if market.skill>=0 { MARKET_CANCEL } else { MARKET_BACK },now_ms); }
        if market.game_preview.choice!=0 && !ed_search.composing { return market_action(app,GAME_MARKET_DISMISS,now_ms); }
        if app.active_editor_id==ED_SEARCH && !ed_search.composing {
            if ed_search.text.len>0 { return market_action(app,MARKET_CLEAR,now_ms); }
            app.active_editor_id=ED_NONE;
            return true;
        }
    }
    if act==ACT_CLOSE_MODALS && app.top_view==TopView.Settings && !app.create_modal_open {
        if settings_location.models.popup!=0 { settings_location.models.popup=0; return true; }
        if app.active_editor_id==ED_SETTINGS_MODEL {
            if ed_settings_model.text.len>0 { editor_set(ED_SETTINGS_MODEL,""); }
            else { app.active_editor_id=ED_NONE; }
            return true;
        }
        if app.chat.picker { app.chat.picker=false; return true; }
        if settings_location.menu { return settings_action(app,SET_CATEGORIES,now_ms); }
        act=SET_CLOSE;
    }
    if act==SET_CLOSE && app.tree_in_settings {
        if !settings_action(app,SET_CLOSE,now_ms) { return false; }
        app.tree_in_settings=false;
        app.create_modal_open=true;
        app.active_editor_id=app.create_return_field;
        tree_open_choice(app,TreeChoice.Agent);
        return true;
    }
    if app.palette_open && act != ACT_FOCUS_ED_BASE + ED_SEARCH && act != ACT_MENU_NOOP { return false; }
    if act <= 0 || act == ACT_MENU_NOOP { return false; }
    if act==ACT_CHAT_SHORTCUTS_TOGGLE {
        if model_owner(app)<0 { return false; }
        app.motion.shortcuts_collapsed=!app.motion.shortcuts_collapsed;
        return true;
    }
    if act==CANVAS_REMOVE {
        let sid=model_owner(app);
        let si=find_session_idx(app,sid);
        if si<0 || sid!=app.composer_session || !app.sessions[si].canvas_pending || ed_composer.composing || talk_input_locked() { return false; }
        app.sessions[si].canvas_pending=false;
        app.active_editor_id=ED_COMPOSER;
        app.pty_focused=false;
        return true;
    }
    if (act>=CANVAS_NEW && act<=CANVAS_HOME) || (act>=CANVAS_OPEN && act<CANVAS_END) ||
       (act>=CANVAS_SIDE_OPEN && act<CANVAS_ACTION_END) {
        return canvas_action(app,act,now_ms);
    }
    if (act>=MD_PREVIEW && act<=MD_FORWARD) || act==MD_PAGE_PREV || act==MD_PAGE_NEXT {
        return markdown_action(app,act,now_ms);
    }
    if act >= ACT_APPS_TOGGLE && act < ACT_APPS_END {
        if act == ACT_FORK_CHAT { return fork_conversation(app,active_session_id(app),-1,-1,now_ms); }
        return apps_panel_dispatch(app, act, now_ms);
    }
    if act==ACT_SAVE_CODE_FILE && app.active_editor_id==ED_CUSTOMIZE_RULES && tree_field_visible(app,ED_CUSTOMIZE_RULES) {
        if ed_customize_rules.composing { return false; }
        act=ACT_CUSTOMIZE_SAVE_RULES;
    }
    if act>=MCP_OPEN && act<MCP_INSTALL_END { return mcp_install_action(app,act,now_ms); }
    if act>=MARKET_MANAGE && act<MARKET_END { return market_action(app,act,now_ms); }
    if (act>=ACT_FOCUS_CUSTOMIZE_RULES && act<ACT_CUSTOMIZE_END) ||
       (act>=ACT_CUSTOMIZE_TRY_EXTRA_BASE && act<ACT_CUSTOMIZE_TRY_EXTRA_BASE+16) {
        let next = customize_dispatch(app, act, now_ms);
        if next==0 && act==ACT_NAV_CUSTOMIZE && raw_act==ACT_COMPOSER_MANAGE_MCP {
            return customize_dispatch(app,ACT_CUSTOMIZE_TAB_BASE+1,now_ms)==0;
        }
        if next <= 0 { return next == 0; }
        act = next;
    }
    if act >= ACT_COMPANION_LAN && act < ACT_KAR_ACTIONS_END {
        if act == ACT_COMPANION_LAN {
            app.companion_lan_mode = !app.companion_lan_mode;
            if app.companion_running {
                companion_toggle(app, now_ms);
                companion_toggle(app, now_ms);
            }
            return true;
        }
        if act == ACT_COMPANION_ROTATE {
            companion_rotate_token(app, now_ms);
            return true;
        }
        if act == ACT_COPY_WEB_COMPANION_URL && app.companion_running {
            var url = str(app.txt(app.companion_web_url));
            let ok = desktop::exchange_clipboard(true, url);
            if !ok { show_toast(app,tr(app.zh_locale,"复制失败","Could not copy URL"),true,now_ms); }
            return true;
        }
        if act == ACT_INBOX_JUMP_TOP {
            var items: InboxItem[>..<] = [];
            collect_attention_inbox(app, items);
            if items.len > 0 {
                if items[0].kind == InboxKind.AutomationFail {
                    app.top_view = TopView.Automations;
                    return true;
                }
                return inbox_jump_to(app, items[0].session_id, now_ms);
            }
            return false;
        }
        if act == ACT_KAR_REFRESH {
            let dir = str(active_worktree_dir(app));
            discover_skills(app, dir);
            load_mcp_configs(app, dir);
            // Reload configuration only. Connect runs one reviewed server at a time.
            load_cli_adapters(app);
            load_event_rules(app);
            show_toast(app, tr(app.zh_locale, "已刷新技能、MCP 配置与适配器", "Refreshed skills, MCP configuration, and adapters"), false, now_ms);
            return true;
        }
        if act >= ACT_KAR_LOAD_SKILL_BASE && act < ACT_KAR_LOAD_SKILL_BASE + 32 {
            return customize_load_skill(app,act-ACT_KAR_LOAD_SKILL_BASE,now_ms);
        }
        return false;
    }
    if act >= ACT_GH_OPEN_LOGIN && act < ACT_GH_END {
        return github_auth_dispatch(app, act, now_ms);
    }
    if act>=ADAPTER_INSTALL && act<ADAPTER_END { return adapter_action(app,act,now_ms); }
    if act>=CLI_LOGIN && act<CLI_ACTION_END { return provider_login_action(app,act,now_ms); }
    if act>=MODEL_SETTINGS_BASE && act<MODEL_SETTINGS_END { return settings_model_action(app,act,now_ms); }
    if act==ACT_PLAN_DETAIL_BUILD || act==ACT_PLAN_DETAIL_BACK {
        if app.top_view!=TopView.Workspace || !app.apps_panel_open || app.apps_tab!=AppsTab.Canvas { return false; }
        let mi=canvas_plan_index(app);
        if mi<0 { return false; }
        if act==ACT_PLAN_DETAIL_BACK { app.canvas.plan_message= -1; return true; }
        return build_local_plan(app,mi,now_ms);
    }
    if act>=SET_GENERAL && act<SET_LIMIT { return settings_action(app,act,now_ms); }
    if act>=CHAT_CONTENT_BASE && act<CHAT_CONTENT_END {
        chat_retry_pending_send=false;
        let ok=chat_content_action(app,act,now_ms);
        if ok && chat_retry_pending_send {
            chat_retry_pending_send=false;
            act=ACT_SEND_CHAT;
        } else {
            return ok;
        }
    }
    if terminal_tool_handles(app,act) { return terminal_tool_action(app,act,now_ms); }
    if act>=FLOW_NEW && act<FLOW_DETAIL+FLOW_LIMIT { return flow_action(app,act,now_ms); }

    if current_web(app)>=0 && (act==ACT_FIND || act==ACT_FIND_NEXT || act==ACT_FIND_PREV || act==ACT_FIND_CLOSE) {
        let cmd=if act==ACT_FIND { WEB_FIND } else if act==ACT_FIND_CLOSE { WEB_DISMISS } else if act==ACT_FIND_NEXT { WEB_NEXT } else { WEB_PREVIOUS };
        return web_action(app,web_button(app.focused_group,cmd),now_ms);
    }
    if act==ACT_WEB_NEW_TAB && current_web(app)<0 { act=ACT_NEW_TERMINAL; }
    if act==ACT_WEB_RELOAD && current_web(app)<0 { act=ACT_GIT_REFRESH; }
    if (act==ACT_WEB_BACK || act==ACT_WEB_FORWARD) && current_web(app)<0 {
        act=if act==ACT_WEB_BACK { ACT_WT_BACK } else { ACT_WT_FORWARD };
    }
    if act==ACT_BROWSER || act==ACT_BROWSER_RIGHT {
        app.top_view = TopView.Workspace;
        apps_open_tab(app, AppsTab.Browser, now_ms);
        return true;
    }
    if act==ACT_EDIT_IN_IDE {
        if app.top_view!=TopView.Workspace || app.palette_open || app.create_modal_open || app.floating_terminal_open ||
           app.model_menu_open || app.permission_menu_open || web_more_open(app) { return false; }
        let _=kstudio_open(app,now_ms);
        return true;
    }
    if act>=WEB_RP_DEVICE && act<WEB_RP_END { return web_responsive_action(app,act,now_ms); }
    if (act>=ACT_WEB_DESIGN && act<ACT_WEB_DESIGN+PANE_LIMIT*100) ||
       (act>=ACT_BROWSER && act<=ACT_WEB_REFRESH_PORTS) || (act>=ACT_WEB_CONTROLS && act<ACT_WEB_CONTROLS+176*PANE_LIMIT) ||
       (act>=ACT_WEB_PORT && act<ACT_WEB_PORT+65536) { return web_action(app,act,now_ms); }
    if act==ACT_CLOSE_EDITORS { return close_worktree_editors(app,now_ms); }
    if act==ACT_RESTORE_NESTED { return restore_nested(app,now_ms); }
    if act>=ACT_PANE_AGENT && act<ACT_PANE_AGENT+BACKEND_COUNT { return new_chat(app,now_ms,act-ACT_PANE_AGENT); }
    if (act>=REVIEW_ALL && act<=REVIEW_LAST) || (act>=REVIEW_ACTION && act<REVIEW_ACTION+REVIEW_GROUP*PANE_LIMIT) {
        let ok = handle_review(app,act,now_ms);
        if ok && act == REVIEW_ALL && app.diff_annotating_line < 0 { app.apps_compact_list = false; }
        return ok;
    }
    if act>=ACT_SPLIT_RIGHT && act<=ACT_JOIN_PANE {
        return pane_command(app, app.focused_group, act, now_ms);
    }
    if act>ACT_CLOSE_SIDE_CHAT && act<ACT_CLOSE_SIDE_CHAT+PANE_LIMIT {
        return close_side_chat(app,act-ACT_CLOSE_SIDE_CHAT,now_ms);
    }
    if act >= ACT_FIND && act<=ACT_FIND_EXPAND { return find_action(app,act,now_ms); }
    if act >= ACT_AUTO_SAVE && act <= ACT_DISK_RECHECK { return disk_action(app,act,now_ms); }
    if act >= ACT_TAB_NEXT && act <= ACT_TAB_RECENT { return cycle_tab(app,act,now_ms); }
    if act>=ACT_SELECT_SHELL && act<ACT_SELECT_SHELL+1000000 { return select_shell(app,act-ACT_SELECT_SHELL,now_ms); }
    if act==ACT_CLOSE_CURRENT_TAB {
        if app.top_view!=TopView.Workspace || app.create_modal_open || app.floating_terminal_open { return false; }
        if app.apps_panel_open && app.apps_tab == AppsTab.Browser {
            let wi = current_web(app);
            if wi >= 0 { act = ACT_CLOSE_TAB_BASE + app.web_tabs[wi].tab; }
        }
        if act == ACT_CLOSE_CURRENT_TAB && app.apps_panel_open && app.apps_tab != AppsTab.Empty &&
           (app.apps_fullscreen || app.active_editor_id != ED_COMPOSER) {
            if app.apps_tab == AppsTab.Terminal {
                return apps_panel_dispatch(app,ACT_APPS_CLOSE_BASE+apps_tab_slot(app.apps_tab),now_ms);
            }
            apps_close_tab(app, apps_tab_slot(app.apps_tab), now_ms);
            return true;
        }
        if act == ACT_CLOSE_CURRENT_TAB {
            let tid=active_tab_id_for_group(app,app.focused_group);
            if tid<1 { return false; }
            act=ACT_CLOSE_TAB_BASE+tid;
        }
    }
    if is_shell_action(act) {
        let g = ((act-ACT_TERM_PANE)/16)%(PANE_LIMIT+1);
        let leaf = (act-ACT_TERM_PANE)/16/(PANE_LIMIT+1);
        let sub = (act-ACT_TERM_PANE)%16;
        let command=shell_action_code(sub);
        if command<=0 || app.create_modal_open || app.top_view!=TopView.Workspace { return false; }
        if g == PANE_LIMIT {
            if !app.floating_terminal_open { return false; }
        } else {
            var tid = active_tab_id_for_group(app, g);
            var ti = find_tab_idx(app, tid);
            if app.apps_panel_open && app.apps_tab == AppsTab.Terminal {
                ti = apps_find_tab_of_kind(app, PaneKind.Terminal);
                tid = if ti >= 0 { app.tabs[ti].id } else { -1 };
            }
            if ti < 0 || tid <= 0 || app.tabs[ti].kind != PaneKind.Terminal ||
               app.tabs[ti].worktree_id != app.active_worktree_id { return false; }
            let layout=terminal_layout(app,tid);
            if leaf>layout.tree.count { return false; }
            if app.floating_terminal_open || app.focused_group != g || app.terminal_editor_key!=layout.keys[leaf] || leaf!=layout.focus {
                if !focus_shell(app,tid,leaf,now_ms) { return false; }
            }
        }
        act = command;
    }
    if act>=ACT_TERM_RIGHT && act<=ACT_TERM_ZOOM {
        return shell_command(app,act,now_ms);
    }
    if act == ACT_GAME_PLAY { return game_play(app,now_ms); }
    if act>=GAME_GENRE_CREATE && act<GAME_GENRE_END { return market_action(app,act,now_ms); }
    if act == ACT_NEW_TERMINAL {
        if app.create_modal_open { return false; }
        app.top_view = TopView.Workspace;
        let _ = apps_ensure_terminal(app,true);
        apps_open_tab(app, AppsTab.Terminal, now_ms);
        return true;
    }

    // Top-level navigation
    if act >= ACT_NAV_WORKSPACE && act <= ACT_NAV_HELP {
        app.active_editor_id = ED_NONE;
        app.pty_focused = false;
        app.floating_terminal_open = false;
        close_popovers(app);
    }
    if act == ACT_NAV_WORKSPACE {
        app.top_view = TopView.Workspace;
        let _ = select_tab(app,active_tab_id_for_group(app,app.focused_group),now_ms);
        return true;
    }
    if act == ACT_NAV_CREW {
        // A single studio follows the game the creator is editing. An explicit
        // split or a pending task remains exactly where it was left.
        if app.game_project && app.crew_split==1 && app.studio_edit.slot<0 && studio_tune.slot<0 &&
            app.crew_projects[0]!=app.active_project_id {
            let _=play_default_scope(app,app.active_project_id);
        }
        if app.play_inbox && app.play_marks.len>0 { app.crew_studio=true; }
        app.scene_refresh=0;
        app.top_view=TopView.Crew;
        app.crew_limit=18;
        app.studio_menu= -1;
        app.reset_changes_scroll=true;
        return true;
    }
    if act>=STUDIO_BASE && act<STUDIO_END { return studio_action(app,act,now_ms); }
    if act>=CREW_LANES && act<=CREW_MORE { return crew_action(app,act,now_ms); }
    if act == ACT_NAV_AUTOMATIONS { open_automation_library(app); return true; }
    if act == ACT_NAV_SETTINGS {
        enter_settings(app);
        sync_provider_editors(app);
        close_popovers(app);
        return true;
    }
    if act == ACT_NAV_HELP {
        enter_settings(app);
        app.settings_section = SettingsSection.Shortcuts;
        close_popovers(app);
        return true;
    }
    if act == ACT_WT_BACK || act == ACT_WT_FORWARD {
        if !sidebar_studio_ready(app,now_ms) { return true; }
        if !step_worktree_history(app,act==ACT_WT_FORWARD,now_ms) { return false; }
        if app.game_project { return sidebar_open_game(app,app.active_worktree_id,now_ms); }
        return true;
    }

    // Shell toggles
    if act == ACT_TOGGLE_SIDEBAR { app.sidebar_open = !app.sidebar_open; let _ = save_default_state(app); return true; }
    if act == ACT_TOGGLE_RIGHT { return apps_panel_dispatch(app, ACT_APPS_TOGGLE, now_ms); }
    if act == ACT_TOGGLE_THEME {
        app.dark_mode = !app.dark_mode;
        macos_sync_appearance(app.dark_mode);
        let _ = save_default_state(app);
        return true;
    }
    if act == ACT_TOGGLE_LANG {
        app.zh_locale = !app.zh_locale;
        if app.chat.language==0 { reset_chat_voice(app); }
        let _ = save_default_state(app);
        return true;
    }
    if act == ACT_TOGGLE_REDUCED_MOTION { app.reduced_motion = !app.reduced_motion; let _ = save_default_state(app); return true; }

    // Native macOS NSOpenPanel (`⌘O`)
    if act == ACT_OPEN_FOLDER {
        if !app.create_modal_open && !sidebar_studio_ready(app,now_ms) { return true; }
        var picked: u8[>..] = [];
        if macos_open_folder_panel(picked) && picked.len > 0 {
            let pid = add_or_activate_project(app, picked, now_ms, true);
            if pid > 0 {
                let _ = save_project_paths(app);
                if app.create_modal_open {
                    app.create_project_idx = max(0,find_project_idx(app,pid));
                    app.create_base.clear();
                    tree_load_refs(app);
                    app.active_editor_id = ED_CREATE_NAME;
                } else if app.game_project {
                    return sidebar_open_game(app,app.active_worktree_id,now_ms);
                }
                app.top_view = TopView.Workspace;
            }
        }
        return true;
    }

    if act == ACT_NEW_KAR_SESSION { return sidebar_new_chat(app,now_ms); }
    if (act>=SB_NEW_GAME && act<=SB_JOB_END) || (act>=SB_OPEN_GAME && act<SB_OPEN_END) {
        return sidebar_game_action(app,act,now_ms);
    }

    // Overlays & modals
    if act>=PROJECT_NEW && act<PROJECT_DIALOG_NODE { return project_sidebar_action(app,act,now_ms); }
    if act == ACT_OPEN_CREATE_MODAL {
        open_worktree_form(app,initial_name,CreateFromTab.Smart);
        return true;
    }
    if act == ACT_CLOSE_POPOVERS {
        let had = web_more_open(app) || app.review.options>=0 || app.permission_menu_open || app.model_menu_open;
        close_popovers(app);
        return had;
    }
    if act == ACT_CLOSE_MODALS {
        if web_more_open(app) || app.review.options>=0 { close_popovers(app); return true; }
        let overlay = app.create_modal_open || app.diff_annotating_line >= 0;
        let had = overlay || app.permission_menu_open || app.model_menu_open;
        if !had && app.top_view==TopView.Crew {
            if app.studio_menu>=0 { app.studio_menu= -1; return true; }
            if app.studio_edit.slot>=0 { return studio_dismiss(app); }
            if app.play_inbox && app.play_marks.len>0 { app.play_inbox=false; return true; }
            if app.crew_studio && studio_tune.slot>=0 { studio_tune_close(); return true; }
            app.top_view=TopView.Workspace;
            close_popovers(app);
            let _=select_tab(app,active_tab_id_for_group(app,app.focused_group),now_ms);
            return true;
        }
        if !had && app.floating_terminal_open {
            app.floating_terminal_open = false;
            restore_workspace_focus(app,now_ms);
            return true;
        }
        if app.create_modal_open {
            app.create_branch_draft.clear();
            app.create_pr_draft.clear();
            app.create_modal_open=false;
            app.create_selection=BranchSelection {..};
            app.text_drag.id=ED_NONE;
            app.create_base.clear();
            app.create_refs.clear();
            app.create_ref_list.clear();
            editor_set(ED_CREATE_PROMPT,"");
            editor_set(ED_CREATE_NAME,"");
            restore_workspace_focus(app,now_ms);
            return true;
        }
        if overlay { restore_workspace_focus(app,now_ms); }
        app.create_modal_open = false;
        app.palette_open = false;
        close_popovers(app);
        close_review_note(app);
        return had;
    }
    if act == ACT_TOGGLE_FLOATING_TERM {
        app.floating_terminal_open = !app.floating_terminal_open;
        if app.floating_terminal_open {
            app.pty_focused = true;
            app.active_editor_id = ED_NONE;
            app.top_view = TopView.Workspace;
            let _ = start_terminal(app,-app.active_worktree_id,now_ms);
        } else { restore_workspace_focus(app,now_ms); }
        return true;
    }

    // Keep the custom split tree while trying one of the presets.
    if act>=ACT_SPLIT_SINGLE && act<=ACT_SPLIT_V && app.split_layout==SplitLayout.Nested {
        app.nested_focus=app.focused_group;
    }
    if act == ACT_SPLIT_SINGLE {
        app.split_layout = SplitLayout.Single;
        app.focused_group = 0;
        app.active_editor_id = ED_NONE;
        app.pty_focused = false;
        let _ = select_tab(app,app.active_tab_g0,now_ms);
        return true;
    }
    if act == ACT_SPLIT_H || act == ACT_SPLIT_V {
        app.split_layout = if act == ACT_SPLIT_H { SplitLayout.SplitHorizontal } else { SplitLayout.SplitVertical };
        if find_tab_idx(app, active_tab_id_for_group(app, 1)) < 0 {
            let sid = active_session_id(app);
            let si = find_session_idx(app, sid);
            let prov = if si >= 0 { app.sessions[si].provider } else { ProviderKind.Anthropic };
            let title = if si >= 0 { str(app.txt(app.sessions[si].title)) } else { str("Chat") };
            let _ = ensure_pane_tab(app, 1, PaneKind.Chat, title, prov, sid, -1);
            app.focused_group = 0;
        }
        if app.focused_group>1 { app.focused_group=0; }
        restore_workspace_focus(app,now_ms);
        return true;
    }

    // Focus editors / PTY
    if act == ACT_TERM_INPUT {
        let key = active_terminal_key(app);
        if key <= 0 { return false; }
        bind_terminal_input(app,key);
        app.active_editor_id = ED_TERMINAL;
        app.pty_focused = false;
        return true;
    }
    if act == ACT_FOCUS_PTY {
        app.pty_focused = true;
        app.active_editor_id = ED_NONE;
        close_popovers(app);
        return true;
    }
    if act==ACT_FOCUS_ED_BASE+ED_GIT_BRANCH {
        if !chat_git_owner(app) || app.chat_git.choice==4 { return false; }
        app.active_editor_id=ED_GIT_BRANCH;
        app.pty_focused=false;
        close_popovers(app);
        return true;
    }
    if act==ACT_FOCUS_ED_BASE+ED_SETTINGS_MODEL && !tree_field_visible(app,ED_SETTINGS_MODEL) { return false; }
    if act==ACT_FOCUS_ED_BASE+ED_STUDIO && !tree_field_visible(app,ED_STUDIO) { return false; }
    if (act >= ACT_FOCUS_ED_BASE && act < ACT_FOCUS_ED_BASE + 20) || act==ACT_FOCUS_ED_BASE+ED_CANVAS ||
       act==ACT_FOCUS_ED_BASE+ED_SETTINGS_MODEL || act==ACT_FOCUS_ED_BASE+ED_STUDIO {
        if act==ACT_FOCUS_ED_BASE+ED_CANVAS && (!app.apps_panel_open || app.apps_tab!=AppsTab.Canvas ||
           app.top_view!=TopView.Workspace || app.canvas.message>=0) { return false; }
        if act == ACT_FOCUS_ED_BASE + ED_TERMINAL {
            if active_terminal_key(app) <= 0 { return false; }
            bind_terminal_input(app,active_terminal_key(app));
        }
        if act == ACT_FOCUS_ED_BASE + ED_CODE || act==ACT_FOCUS_ED_BASE+ED_FIND || act==ACT_FOCUS_ED_BASE+ED_REPLACE {
            for t in app.tabs {
                if t.kind == PaneKind.Editor && t.file_idx == app.editor_doc && t.id == active_tab_id_for_group(app,t.group) { app.focused_group = t.group; break; }
            }
        }
        app.active_editor_id = act - ACT_FOCUS_ED_BASE;
        app.pty_focused = false;
        close_popovers(app);
        return true;
    }

    // Chat composer send / stop / permission / backend menus
    if (act>=ACT_MULTITASK && act<=ACT_TASK_EXIT) || act==ACT_ISOLATE_TASKS || act==ACT_SHARE_TASKS {
        return multitask_action(app,act,now_ms);
    }
    if act>=ACT_CANCEL_CHECKOUT && act<ACT_END_CHECKOUT { return checkout_action(app,act,now_ms); }
    if act == ACT_SEND_CHAT {
        let idx = find_tab_idx(app,active_tab_id_for_group(app,app.focused_group));
        if app.top_view != TopView.Workspace || idx < 0 || app.tabs[idx].kind != PaneKind.Chat ||
           app.tabs[idx].session_id != app.composer_session || ed_composer.composing { return false; }
        // AppKit completion and Return/AXPress can arrive in the same frame.
        // Consume the sheet's confirmation before the draft can be sent.
        if file_sheet.panel!=0 && file_sheet.sid==app.composer_session { return true; }
        if session_running(app,app.composer_session) {
            if codex_steer_pending(app,app.composer_session) { return true; }
            if can_steer(app,app.composer_session) &&
               codex_steer(app,app.composer_session,trim_slice(ed_composer.text),now_ms) { return true; }
            show_toast(app,tr(app.zh_locale,"回复生成中，草稿已保留","A response is in progress. Your draft is still here."),false,now_ms);
            return true;
        }
        var text: u8[>..] = [];
        editor_text_copy(ED_COMPOSER, text);
        let sid=active_session_id(app);
        if sid<0 { return false; }
        let attached=attachment_count(app,sid)>0;
        if attached && trim_slice(text).len==0 { text=str(tr(app.zh_locale,"请查看附件。","Please review the attached files.")); }
        let subject=trim_slice(text);
        if subject.len==0 { return false; }
        if attachment_missing_crop(app,sid,subject,now_ms) { return true; }
        let sidx=find_session_idx(app,sid);
        // Pasting a local navigation command or dismissing the list before
        // Return must not forward the command to a remote model.
        if subject=="/game" || subject=="/automate" {
            if subject=="/game" {
                if customize_dispatch(app,ACT_NAV_CUSTOMIZE,now_ms)!=0 { return false; }
            } else { open_automation_library(app); }
            editor_set(ED_COMPOSER,"");
            return true;
        }
        if subject=="/canvas" || subject=="/create-rule" {
            if !slash_open_local(app,if subject=="/canvas" { SLASH_CANVAS } else { SLASH_RULE },now_ms) { return false; }
            editor_set(ED_COMPOSER,"");
            return true;
        }
        let canvas=sidx>=0 && app.sessions[sidx].canvas_pending;
        if canvas && subject[0]=='/' {
            show_toast(app,tr(app.zh_locale,"移除画布后再运行命令","Remove Canvas before running a command"),false,now_ms);
            return true;
        }
        var request:u8[>..]=[];
        if canvas {
            request=canvas_request(subject,app.zh_locale);
        } else if sidx>=0 && app.sessions[sidx].draft_mode==DraftMode.Goal &&
                  !command_token(subject,"/goal") && !command_token(subject,"/plan") {
            request=str("/goal ",subject);
        }
        let clean=if request.len>0 { request[..] } else { subject };
        let cmd=turn_command(clean);
        let mode=cmd.kind==TurnPrefix.Goal || cmd.kind==TurnPrefix.Plan;
        let body=if mode { clean[cmd.start..cmd.end] } else { subject };
        if cmd.kind==TurnPrefix.Plan && body.len==0 && sidx>=0 {
            if app.sessions[sidx].multitask { task_mode(app,sidx,false,now_ms); }
            app.sessions[sidx].planning=true;
            app.sessions[sidx].draft_mode=DraftMode.Normal;
            editor_set(ED_COMPOSER,"");
            return true;
        }
        var files:TurnFile[>..<]=[];
        var data:u8[>..]=[];
        if attached && !attachment_prepare(app,sid,body,files,data,now_ms) { return true; }
        if sidx>=0 && task_command(clean) {
            let cmd="/multitask";
            task_mode(app,sidx,true,now_ms);
            editor_set(ED_COMPOSER,trim_slice(clean[cmd.len..]));
            return true;
        }
        if sidx>=0 && app.sessions[sidx].multitask { return multitask_action(app,ACT_TASK_REVIEW,now_ms); }
        let prov = if sidx >= 0 { app.sessions[sidx].provider } else { ProviderKind.Anthropic };
        dock_composer(app,sid,now_ms);
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: sid, kar_turn: 0, kind: MsgKind.UserPrompt, sent_at_s:time_ns()/1000000000,
            provider: prov, title: app.put_txt("You"), body: app.put_txt(clean),
            meta: arena_empty(), delta_add: 0, delta_del: 0, timestamp: app.put_txt("now"),
            expanded: true, approval_cmd: arena_empty(), approval_state: 0,
        });
        let first_turn=sidx>=0 && app.sessions[sidx].kar_turns==0;
        let dir = str(active_worktree_dir(app));
        let mid=app.messages[app.messages.len-1].id;
        if run_attached_turn(app,sid,clean,dir,now_ms,mid,files,data) {
            if canvas { app.sessions[sidx].canvas_pending=false; }
            if sidx>=0 && cmd.kind==TurnPrefix.GoalControl && app.sessions[sidx].draft_mode==DraftMode.Goal {
                app.sessions[sidx].draft_mode=DraftMode.Normal;
            }
            if first_turn && !app.sessions[sidx].custom_title && body.len>0 && body[0]!='/' {
                let lim = utf8_limit(body, 38);
                let title_sp = app.put_txt(body[..lim]);
                app.sessions[sidx].title = title_sp;
                for ti in app.tabs.len {
                    if app.tabs[ti].kind == PaneKind.Chat && app.tabs[ti].session_id == sid {
                        app.tabs[ti].title = title_sp;
                    }
                }
            }
            if attached { attachment_sent(app,sid,mid); }
            editor_set(ED_COMPOSER,"");
            if talk.call { talk_sent(app); }
        }
        return true;
    }
    if act>=ACT_STOP_TASK_BASE && act<ACT_STOP_TASK_BASE+1000000 {
        let sid=act-ACT_STOP_TASK_BASE;
        let si=find_session_idx(app,sid);
        if si<0 || !first_task_turn_active(app,app.sessions[si]) { return false; }
        stop_live_ai_stream(app,sid,now_ms);
        return true;
    }
    if act == ACT_STOP_CHAT || (act >= ACT_STOP_SESSION_BASE && act < ACT_STOP_SESSION_BASE+1000000) {
        let sid = if act == ACT_STOP_CHAT { active_session_id(app) } else { act - ACT_STOP_SESSION_BASE };
        stop_live_ai_stream(app,sid,now_ms);
        return true;
    }
    if act == ACT_TOGGLE_PERM_MENU {
        let owner=model_owner(app);
        let i=find_session_idx(app,owner);
        if i<0 || owner!=app.composer_session { return false; }
        let next = !app.permission_menu_open;
        close_popovers(app);
        app.permission_menu_open = next;
        if next {
            let perm=app.sessions[i].permission;
            app.permission_owner=owner;
            app.permission_index=if perm==PermissionMode.FullAccess { 0 } else if perm==PermissionMode.AskBeforeEdits { 1 } else { 2 };
        }
        return true;
    }
    if act == ACT_TOGGLE_MODEL_MENU {
        let next = !app.model_menu_open;
        close_popovers(app);
        if next { begin_model_menu(app); }
        return true;
    }
    if act==ACT_PAUSE_GOAL {
        let i=task_owner(app);
        if i<0 || ed_composer.composing || app.sessions[i].goal.status!=GoalStatus.Active { return false; }
        app.sessions[i].goal.status=GoalStatus.Paused;
        if !save_session_goal(app,i) {
            app.sessions[i].goal.status=GoalStatus.Active;
            show_toast(app,tr(app.zh_locale,"无法暂停目标","Could not pause the goal"),true,now_ms);
        }
        app.active_editor_id=ED_COMPOSER;
        return true;
    }
    if act==ACT_PLAN_MODE || act==ACT_ASK_MODE || act==ACT_DEBUG_MODE || act==ACT_GOAL_MODE {
        let i=task_owner(app);
        if i<0 || ed_composer.composing || task_review_open(app,app.composer_session) { return false; }
        let next=act==ACT_PLAN_MODE && !active_plan(app.sessions[i]);
        let mode=if act==ACT_ASK_MODE { DraftMode.Ask } else if act==ACT_DEBUG_MODE { DraftMode.Debug }
            else if act==ACT_GOAL_MODE { DraftMode.Goal } else { DraftMode.Normal };
        close_popovers(app);
        if app.sessions[i].multitask { task_mode(app,i,false,now_ms); }
        // A draft mode affects the provider turn and local tools, never the
        // saved access policy. Leaving Plan cannot undo a manual restriction.
        app.sessions[i].planning=next;
        app.sessions[i].draft_mode=if mode==app.sessions[i].draft_mode { DraftMode.Normal } else { mode };
        app.pty_focused=false;
        app.active_editor_id=ED_COMPOSER;
        return true;
    }
    if act >= ACT_SET_PERM_BASE && act < ACT_SET_PERM_BASE + 3 {
        let sid = active_session_id(app);
        if app.permission_menu_open && (sid!=app.permission_owner || model_owner(app)!=sid) {
            close_popovers(app);
            return false;
        }
        let sidx = find_session_idx(app, sid);
        if sidx<0 { return false; }
        let idx = act - ACT_SET_PERM_BASE;
        if idx == 0 { app.sessions[sidx].permission = PermissionMode.FullAccess; }
        else if idx == 1 { app.sessions[sidx].permission = PermissionMode.AskBeforeEdits; }
        else { app.sessions[sidx].permission = PermissionMode.PlanOnly; }
        if !save_chat_preferences(app,sidx) {
            show_toast(app,tr(app.zh_locale,"权限仅本次生效，无法写入会话","Could not save permissions for the next launch"),true,now_ms);
        }
        close_popovers(app);
        return true;
    }
    if act >= ACT_SET_BACKEND_BASE && act < ACT_SET_BACKEND_BASE + BACKEND_COUNT {
        let b = act - ACT_SET_BACKEND_BASE;
        if app.top_view==TopView.Settings { return settings_browse_provider(app,b); }
        if app.top_view == TopView.Workspace {
            let sid = active_session_id(app);
            if !set_chat_backend(app,sid,b) {
                show_toast(app,tr(app.zh_locale,"请等此会话完成后切换模型","Wait until this chat finishes to switch models"),false,now_ms);
            } else {
                let si=find_session_idx(app,sid);
                app.sessions[si].model_mode=2;
                if !save_model_choice(app,si) {
                    show_toast(app,tr(app.zh_locale,"模型已切换，但未能保存到会话","Model changed for this run only"),true,now_ms);
                }
            }
            close_popovers(app);
            return true;
        }
        if b==7 && backend_is_ready(app,b) { let _=refresh_codex_models(app); }
        let model = default_model_span(app,b);
        // Switching away from an auto-detected CLI must not save it as a user choice.
        if app.provider_cfg.chosen || app.provider_cfg.active_backend<5 {
            app.provider_cfg.models[app.provider_cfg.active_backend] = app.provider_cfg.active_model;
        }
        app.provider_cfg.active_backend = b;
        app.provider_cfg.chosen = true;
        app.provider_cfg.active_model = if model.len > 0 { model } else { app.put_txt(backend_default_model(b)) };
        sync_provider_editors(app);
        let _ = save_provider_config(app, app.provider_cfg);
        close_popovers(app);
        return true;
    }

    if (act >= ACT_RUN_TERM && act <= ACT_PTY_CTRL_C) || act == ACT_TERM_END ||
       (act >= ACT_QUICK_CMD_BASE && act < ACT_QUICK_CMD_BASE+4) {
        return terminal_control(app,act,now_ms);
    }

    if review_draft_pending(app) &&
       ((act>=ACT_DIFF_STAGE_BASE && act<ACT_DIFF_NOTE_SEND_BASE) || act==ACT_GIT_STAGE_ALL || act==ACT_GIT_COMMIT) {
        show_toast(app,tr(app.zh_locale,"请先保存或取消当前批注","Save or cancel the current note first"),false,now_ms);
        return true;
    }
    if app.chat_git.choice>=0 && ((act>=ACT_DIFF_STAGE_BASE && act<ACT_DIFF_NOTE_SEND_BASE) || act==ACT_GIT_STAGE_ALL) &&
       !chat_git_target_current(app) {
        chat_git_cancel(app);
        return chat_git_problem(app,now_ms,"工作区、分支或权限已变化，请重新确认","Workspace, branch or permissions changed. Review again.");
    }
    // Diff & Editable Code Editor actions
    if act==ACT_DIFF_TOGGLE_MODE || act==ACT_DIFF_PREV || act==ACT_DIFF_NEXT || act==ACT_GIT_REFRESH { return handle_review(app,act,now_ms); }
    if act == ACT_DIFF_CANCEL_NOTE { close_review_note(app); return true; }
    if act == ACT_DIFF_SAVE_NOTE { return save_review_note(app,now_ms); }
    if act==ACT_DIFF_SEND_ALL_NOTES { return choose_review_recipient(app,-1,now_ms); }
    if act == ACT_SAVE_CODE_FILE {
        if app.top_view != TopView.Workspace || app.editor_doc < 0 || !app.editor_file_dirty { return false; }
        let dir = str(active_worktree_dir(app));
        return save_active_code_file(app, dir, now_ms);
    }
    if act == ACT_RUN_GREP {
        var q: u8[>..] = [];
        editor_text_copy(ED_GREP, q);
        let dir = str(active_worktree_dir(app));
        workspace_grep(app, dir, q);
        return true;
    }

    if act >= ACT_QUICK_SLASH_BASE && act < ACT_QUICK_SLASH_BASE + 3 {
        let q = act - ACT_QUICK_SLASH_BASE;
        let cmds = ["/sh git status -sb", "/diff", "/help"];
        let sid = active_session_id(app);
        let sidx = find_session_idx(app, sid);
        if sidx<0 || app.sessions[sidx].worktree_id!=app.active_worktree_id {
            show_toast(app,tr(app.zh_locale,"请先在当前工作树新建对话","Start a chat in this worktree first"),true,now_ms);
            return true;
        }
        if session_running(app,sid) {
            show_toast(app,tr(app.zh_locale,"对话正在生成回复，请稍后再试","Wait for this chat to finish before running a command"),false,now_ms);
            return true;
        }
        let prov = app.sessions[sidx].provider;
        app.top_view = TopView.Workspace;
        close_popovers(app);
        var target= -1;
        for t in app.tabs {
            if t.worktree_id==app.active_worktree_id && t.kind==PaneKind.Chat && t.session_id==sid {
                target=t.id;
                break;
            }
        }
        if target<0 {
            target=ensure_pane_tab(app, app.focused_group, PaneKind.Chat, str(app.txt(app.sessions[sidx].title)), prov, sid, -1);
        }
        if !select_tab(app,target,now_ms) { return false; }
        dock_composer(app,sid,now_ms);
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: sid, kar_turn: 0, kind: MsgKind.UserPrompt, sent_at_s:time_ns()/1000000000,
            provider: prov, title: app.put_txt("You"), body: app.put_txt(cmds[q]),
            meta: arena_empty(), delta_add: 0, delta_del: 0, timestamp: app.put_txt("now"),
            expanded: true, approval_cmd: arena_empty(), approval_state: 0,
        });
        let _ = run_assistant_turn(app, sid, cmds[q], str(active_worktree_dir(app)), now_ms);
        app.active_editor_id = ED_COMPOSER;
        app.pty_focused = false;
        // The tool owns its outcome, including approval and permission errors.
        return true;
    }

    if act == ACT_FILES_REFRESH {
        scan_workspace_files(app,str(active_worktree_dir(app)));
        return true;
    }
    if act == ACT_INSPECT_PREV || act == ACT_INSPECT_NEXT {
        let step = if act == ACT_INSPECT_PREV { -1 } else { 1 };
        app.tree_page = clamp(app.tree_page+step,0,max(0,app.files.len-1)/CHANGE_PAGE_SIZE);
        app.reset_changes_scroll = true;
        return true;
    }
    if act == ACT_CHANGE_FOLD { app.changes_folded = !app.changes_folded; return true; }
    if act == ACT_CHANGE_PREV || act == ACT_CHANGE_NEXT {
        let step = if act == ACT_CHANGE_PREV { -1 } else { 1 };
        app.changes_page = clamp(app.changes_page + step,0,max(0,app.diff_files.len-1)/CHANGE_PAGE_SIZE);
        app.reset_changes_scroll = true;
        return true;
    }
    // Git & Provider Configuration
    if act == ACT_GIT_STAGE_ALL {
        let dir = str(active_worktree_dir(app));
        var out: u8[>..] = [];
        var err: u8[>..] = [];
        let code = run_cmd_sync(["/usr/bin/git", "add", "-u"], dir, out, err, 2500);
        if code == 0 {
            git_refresh_changes(app, dir);
            show_toast(app, tr(app.zh_locale, "已暂存所有已跟踪修改", "Staged all tracked modifications"), false, now_ms);
        }
        return true;
    }
    if act==CHAT_GIT_CANCEL {
        if app.chat_git.choice<0 { return false; }
        chat_git_cancel(app);
        return true;
    }
    if act==CHAT_GIT_CONFIRM { return chat_git_confirm(app,now_ms); }
    if act == ACT_GIT_COMMIT {
        if app.chat_git.choice==2 { return false; }
        if app.chat_git.choice>=0 { return chat_git_confirm(app,now_ms); }
        if ed_commit.composing || app.top_view!=TopView.Workspace || !app.apps_panel_open ||
           app.apps_tab!=AppsTab.Changes || trim_slice(ed_commit.text).len==0 { return false; }
        var msg: u8[>..] = [];
        editor_text_copy(ED_COMMIT, msg);
        let dir = str(active_worktree_dir(app));
        if git_commit_staged(app, dir, msg, now_ms) { editor_set(ED_COMMIT, ""); }
        return true;
    }
    if act == ACT_COPY_STATUS_URL && app.companion_running {
        var url = str(app.txt(app.companion_url));
        let ok = desktop::exchange_clipboard(true,url);
        if !ok { show_toast(app,tr(app.zh_locale,"复制失败","Could not copy URL"),true,now_ms); }
        return true;
    }
    if act == ACT_COMPANION_TOGGLE { companion_toggle(app, now_ms); return true; }
    if act == ACT_REFRESH_PROVIDERS {
        if provider_login_busy() || (app.top_view==TopView.Settings && settings_dirty(app)) { return false; }
        detect_real_providers(app);
        load_cli_adapters(app);
        sync_provider_editors(app);
        show_toast(app, tr(app.zh_locale, "已重新扫描本机 CLI 与 Ollama", "Re-scanned local CLIs & Ollama"), false, now_ms);
        return true;
    }
    if act == ACT_SAVE_PROVIDER_CFG {
        if provider_login_busy() || (app.top_view==TopView.Settings &&
           (app.settings_section!=SettingsSection.Providers || settings_location.menu)) { return false; }
        let b=settings_backend(app);
        let previous=app.provider_cfg;
        if !settings_provider_valid(b) { return false; }
        if previous.active_backend!=b && (previous.chosen || previous.active_backend<5) {
            app.provider_cfg.models[previous.active_backend]=previous.active_model;
        }
        app.provider_cfg.active_backend=b;
        var key_b: u8[>..] = []; editor_text_copy(ED_API_KEY, key_b);
        var mod_b: u8[>..] = []; editor_text_copy(ED_MODEL, mod_b);
        var url_b: u8[>..] = []; editor_text_copy(ED_BASE_URL, url_b);
        if b <= 4 { set_provider_key_for_backend(app, b, key_b); }
        if trim_slice(mod_b).len > 0 { app.provider_cfg.active_model = app.put_txt(trim_slice(mod_b)); }
        if b == 5 {
            if trim_slice(url_b).len > 0 { app.provider_cfg.ollama_url = app.put_txt(trim_slice(url_b)); }
        } else if b <= 4 {
            app.provider_cfg.endpoints[b] = app.put_txt(trim_slice(url_b));
        }
        app.provider_cfg.models[b] = app.provider_cfg.active_model;
        app.provider_cfg.chosen = true;
        let ok = save_provider_config(app, app.provider_cfg);
        if ok {
            settings_location.draft_backend= -1;
            // Saving a CLI model does not change any installation or login.
            // Preserve the verified status and avoid probing unrelated services.
            if !provider_login_backend(b) { detect_real_providers(app); }
            else if b==7 && backend_is_ready(app,b) {
                let _=refresh_codex_models(app);
                sync_provider_editors(app);
            }
            let _=adopt_blank_chat_default(app,b);
        } else { app.provider_cfg=previous; }
        show_toast(app, if ok { tr(app.zh_locale, "Provider 配置已保存到 ~/.kwrok/providers.json", "Saved provider config to ~/.kwrok/providers.json") } else { "Failed to save provider config" }, !ok, now_ms);
        return true;
    }
    if act == ACT_TEST_PROVIDER {
        let b = app.provider_cfg.active_backend;
        if app.top_view==TopView.Settings && (app.settings_section!=SettingsSection.Providers ||
           settings_backend(app)!=b || settings_dirty(app)) { return false; }
        if !backend_is_ready(app, b) {
            show_toast(app, if b>=6 { tr(app.zh_locale,"请先安装并登录 CLI","Install and sign in to the CLI first") }
                else { tr(app.zh_locale, "请先保存有效的 API Key 或启动 Ollama", "Save a valid API key or start Ollama first") }, true, now_ms);
            return true;
        }
        if b>=6 && !usable_model_id(app,b,configured_model(app,b)) {
            show_toast(app,tr(app.zh_locale,"当前模型不可用，请先选择模型","Choose an available model first"),true,now_ms);
            return true;
        }
        // Connection tests never send the history of an existing chat.
        let before = app.sessions.len;
        let _ = new_chat(app,now_ms,b);
        if app.sessions.len <= before { return true; }
        let sid = active_session_id(app);
        if sid > 0 {
            let prompt = "Reply with exactly one concise line confirming the model name and that streaming works.";
            app.messages.push(ChatMsg {
                id: alloc_id(app), session_id: sid, kar_turn: 0, kind: MsgKind.UserPrompt, sent_at_s:time_ns()/1000000000,
                provider: backend_to_provider(b), title: app.put_txt("You (Connection Test)"),
                body: app.put_txt(prompt), meta: arena_empty(), delta_add: 0, delta_del: 0,
                timestamp: app.put_txt("now"), expanded: true, approval_cmd: arena_empty(), approval_state: 0,
            });
            let _ = run_assistant_turn(app, sid, prompt, str(active_worktree_dir(app)), now_ms);
        }
        return true;
    }

    // Create Worktree Modal
    if act >= ACT_CREATE_FROM_BASE && act < ACT_CREATE_FROM_BASE + 4 {
        let idx = act - ACT_CREATE_FROM_BASE;
        if ed_create_name.composing || ed_create_prompt.composing { return false; }
        let was_pr=app.create_from_tab==CreateFromTab.GitHub;
        if was_pr && idx!=1 {
            app.create_pr_draft.clear();
            app.create_pr_draft.append(ed_create_name.text);
            editor_set(ED_CREATE_NAME,app.create_branch_draft);
        } else if !was_pr && idx==1 {
            app.create_branch_draft.clear();
            app.create_branch_draft.append(ed_create_name.text);
            editor_set(ED_CREATE_NAME,app.create_pr_draft);
        }
        app.active_editor_id=ED_CREATE_NAME;
        if idx == 0 { app.create_from_tab = CreateFromTab.Smart; }
        else if idx == 1 { app.create_from_tab = CreateFromTab.GitHub; }
        else if idx == 2 { app.create_from_tab = CreateFromTab.Branch; }
        else { app.create_from_tab = CreateFromTab.Name; }
        return true;
    }
    if act == ACT_CREATE_CYCLE_PROJ {
        tree_open_choice(app,TreeChoice.Project);
        return true;
    }
    if act == ACT_CREATE_CYCLE_AGENT {
        tree_open_choice(app,TreeChoice.Agent);
        return true;
    }
    if act == ACT_CREATE_TOGGLE_ADV {
        app.create_advanced_open = !app.create_advanced_open;
        if !app.create_advanced_open && app.active_editor_id == ED_CREATE_PROMPT { app.active_editor_id = ED_CREATE_NAME; }
        return true;
    }
    if act == ACT_CREATE_TOGGLE_MORE {
        app.create_more = !app.create_more;
        return true;
    }
    if act == ACT_CREATE_SUBMIT {
        var prompt_b: u8[>..] = []; editor_text_copy(ED_CREATE_PROMPT, prompt_b);
        var name_b: u8[>..] = []; editor_text_copy(ED_CREATE_NAME, name_b);
        if !app.create_modal_open || ed_create_name.composing || ed_create_prompt.composing { return false; }
        if !app.create_advanced_open { prompt_b.clear(); }
        var branch:u8[>..]=[];
        var path:u8[>..]=[];
        if tree_preview(app,branch,path).len>0 { return true; }
        let wt = git_create_worktree_real(app, app.create_project_idx, name_b, prompt_b, app.create_backend_id, now_ms);
        if wt > 0 {
            if !app.create_advanced_open { tree_keep_draft(app,wt); }
            app.create_selection=BranchSelection {..};
            app.create_branch_draft.clear();
            app.create_pr_draft.clear();
            if !app.create_more { app.create_modal_open = false; app.active_editor_id = ED_COMPOSER; }
            else { app.active_editor_id = ED_CREATE_NAME; tree_load_refs(app); }
            if !app.create_more { app.create_base.clear(); }
            editor_set(ED_CREATE_PROMPT, "");
            editor_set(ED_CREATE_NAME, "");
        }
        return true;
    }

    // Settings sections
    if act >= ACT_SETTINGS_SEC_BASE && act < ACT_SETTINGS_SEC_BASE + 8 {
        let idx = act - ACT_SETTINGS_SEC_BASE;
        if idx == 0 { app.settings_section = SettingsSection.General; }
        else if idx == 1 { app.settings_section = SettingsSection.Appearance; }
        else if idx == 2 { app.settings_section = SettingsSection.Chat; }
        else if idx == 3 { app.settings_section = SettingsSection.Providers; sync_provider_editors(app); }
        else if idx == 4 { app.settings_section = SettingsSection.Voice; }
        else if idx == 5 { app.settings_section = SettingsSection.Source; }
        else if idx == 6 { app.settings_section = SettingsSection.Terminal; }
        else { app.settings_section = SettingsSection.Shortcuts; }
        return true;
    }
    if act >= ACT_FOCUS_GROUP_BASE && act < ACT_FOCUS_GROUP_BASE + PANE_LIMIT {
        let g = act - ACT_FOCUS_GROUP_BASE;
        app.focused_group = g;
        close_popovers(app);
        let tid = active_tab_id_for_group(app, g);
        if tid >= 0 { return select_tab(app, tid, now_ms); }
        app.active_editor_id = ED_NONE;
        app.pty_focused = false;
        return true;
    }

    // Dynamic ID ranges
    if act >= ACT_SELECT_WT_BASE && act < ACT_REMOVE_WT_BASE {
        let wt_id = act - ACT_SELECT_WT_BASE;
        if find_worktree_idx(app,wt_id)<0 { return false; }
        switch_active_worktree(app, wt_id, now_ms, true);
        if app.active_worktree_id!=wt_id { return false; }
        app.top_view = TopView.Workspace;
        return true;
    }
    if act >= ACT_REMOVE_WT_BASE && act < ACT_TOGGLE_PROJ_BASE {
        let wt_id = act - ACT_REMOVE_WT_BASE;
        let idx=find_worktree_idx(app,wt_id);
        if idx<0 || app.worktrees[idx].is_primary { return false; }
        app.remove_target=wt_id;
        app.active_editor_id=ED_NONE;
        app.pty_focused=false;
        return true;
    }
    if act >= ACT_TOGGLE_PROJ_BASE && act < ACT_SELECT_SESS_BASE {
        let pid = act - ACT_TOGGLE_PROJ_BASE;
        let idx = find_project_idx(app, pid);
        if idx >= 0 { app.projects[idx].collapsed = !app.projects[idx].collapsed; return true; }
        return false;
    }
    if act >= ACT_SELECT_SESS_BASE && act < ACT_SELECT_TAB_BASE {
        let sid = act - ACT_SELECT_SESS_BASE;
        return select_chat_session(app,sid,now_ms);
    }
    if act >= ACT_SELECT_TAB_BASE && act < ACT_CLOSE_TAB_BASE {
        return select_tab(app, act - ACT_SELECT_TAB_BASE, now_ms);
    }
    if act >= ACT_CLOSE_TAB_BASE && act < ACT_TOGGLE_MSG_BASE {
        return close_tab(app,act-ACT_CLOSE_TAB_BASE,now_ms);
    }
    if act >= ACT_TOGGLE_MSG_BASE && act < ACT_ROLLBACK_MSG_BASE {
        let mid = act - ACT_TOGGLE_MSG_BASE;
        for i in app.messages.len {
            if app.messages[i].id == mid { app.messages[i].expanded = !app.messages[i].expanded; return true; }
        }
        return false;
    }
    if act >= ACT_ROLLBACK_MSG_BASE && act < ACT_APPROVE_MSG_BASE {
        let mid = act - ACT_ROLLBACK_MSG_BASE;
        for m in app.messages {
            if m.id == mid && m.kar_turn > 0 {
                return rollback_session_to_turn(app, m.session_id, max(0, m.kar_turn - 1), now_ms, false);
            }
        }
        return false;
    }
    if act >= ACT_CHAT_SCROLL_END && act < ACT_CHAT_SCROLL_END + PANE_LIMIT {
        let g = act - ACT_CHAT_SCROLL_END;
        app.chat_scroll_to_end_mask |= 1 << g;
        app.chat_off_bottom_mask &= ~(1 << g);
        return true;
    }
    if act >= ACT_APPROVE_ALWAYS_BASE && act < ACT_APPROVE_ALWAYS_BASE + 1000000 {
        let mid = act - ACT_APPROVE_ALWAYS_BASE;
        if agent_loop_handle_approval(app, mid, true, true, now_ms) { return true; }
        for i in app.messages.len {
            if app.messages[i].id == mid && app.messages[i].kind == MsgKind.ToolApproval && app.messages[i].approval_state == 0 {
                let si = find_session_idx(app, app.messages[i].session_id);
                if si < 0 || app.sessions[si].worktree_id != app.active_worktree_id { return false; }
                if local_permission(app.sessions[si]) == PermissionMode.PlanOnly {
                    show_toast(app, tr(app.zh_locale, "仅规划模式下无法执行命令", "Cannot run commands in plan mode"), false, now_ms);
                    return true;
                }
                app.sessions[si].permission = PermissionMode.FullAccess;
                let _ = save_chat_preferences(app, si);
                app.messages[i].approval_state = 1;
                let cmd = str(app.txt(app.messages[i].approval_cmd));
                let sid = app.messages[i].session_id;
                let prov = app.messages[i].provider;
                execute_shell_tool_now(app, sid, prov, cmd, str(active_worktree_dir(app)), now_ms);
                return true;
            }
        }
        return false;
    }
    if act >= ACT_APPROVE_MSG_BASE && act < ACT_REJECT_MSG_BASE {
        let mid = act - ACT_APPROVE_MSG_BASE;
        if agent_loop_handle_approval(app, mid, true, false, now_ms) { return true; }
        for i in app.messages.len {
            if app.messages[i].id == mid && app.messages[i].kind==MsgKind.ToolApproval && app.messages[i].approval_state == 0 {
                let si=find_session_idx(app,app.messages[i].session_id);
                if si<0 || app.sessions[si].worktree_id!=app.active_worktree_id { return false; }
                if local_permission(app.sessions[si])==PermissionMode.PlanOnly {
                    show_toast(app,tr(app.zh_locale,"仅规划模式下无法执行命令","Cannot run commands in plan mode"),false,now_ms);
                    return true;
                }
                app.messages[i].approval_state = 1;
                let cmd = str(app.txt(app.messages[i].approval_cmd));
                let sid = app.messages[i].session_id;
                let prov = app.messages[i].provider;
                execute_shell_tool_now(app, sid, prov, cmd, str(active_worktree_dir(app)), now_ms);
                return true;
            }
        }
        return false;
    }
    if act >= ACT_REJECT_MSG_BASE && act < ACT_DIFF_FILE_BASE {
        let mid = act - ACT_REJECT_MSG_BASE;
        if agent_loop_handle_approval(app, mid, false, false, now_ms) { return true; }
        for i in app.messages.len {
            if app.messages[i].id == mid && app.messages[i].kind==MsgKind.ToolApproval && app.messages[i].approval_state == 0 {
                app.messages[i].approval_state = 2;
                let sidx = find_session_idx(app, app.messages[i].session_id);
                if sidx >= 0 { app.sessions[sidx].status = AgentStatus.Ready; }
                // The approval card now displays its final state in place.
                return true;
            }
        }
        return false;
    }
    if act >= ACT_DIFF_FILE_BASE && act < ACT_DIFF_STAGE_BASE {
        return select_diff_file(app,act-ACT_DIFF_FILE_BASE,now_ms);
    }
    if act >= ACT_DIFF_STAGE_BASE && act < ACT_DIFF_NOTE_SEND_BASE {
        let idx = act - ACT_DIFF_STAGE_BASE;
        git_stage_toggle_file(app, str(active_worktree_dir(app)), idx, now_ms);
        return true;
    }
    if act >= ACT_DIFF_NOTE_SEND_BASE && act < ACT_DIFF_NOTE_DEL_BASE {
        let idx = act - ACT_DIFF_NOTE_SEND_BASE;
        return choose_review_recipient(app,idx,now_ms);
    }
    if act >= ACT_DIFF_NOTE_DEL_BASE && act < ACT_FILE_OPEN_BASE {
        let idx = act - ACT_DIFF_NOTE_DEL_BASE;
        remove_note_at(app.diff_notes, idx);
        let _ = persist_review_notes(app);
        return true;
    }
    if act >= ACT_FILE_OPEN_BASE && act < ACT_SEARCH_HIT_BASE {
        let idx = act - ACT_FILE_OPEN_BASE;
        if idx < app.files.len && app.files[idx].worktree_id == app.active_worktree_id {
            let path = str(tree_text(app,app.files[idx].path));
            if app.files[idx].is_dir { toggle_folder(app,path); return true; }
            return open_document(app,path,0,1,now_ms);
        }
    }
    if act >= ACT_SEARCH_HIT_BASE && act < ACT_PALETTE_EXEC_BASE {
        let idx = act - ACT_SEARCH_HIT_BASE;
        if idx < app.search_hits.len {
            let hit = app.search_hits[idx];
            return open_document(app, str(search_text(app,hit.path)), hit.line_num, 1, now_ms);
        }
    }
    false
}

fn close_tab(app: AppState&, tid: i64, now_ms: i64) -> bool {
    let idx = find_tab_idx(app, tid);
    if idx >= 0 {
        let g = app.tabs[idx].group;
        let wt = app.tabs[idx].worktree_id;
        let tab = app.tabs[idx];
        if tab.pinned { return true; }
        // Background Apps share the tab store, but cannot own the chat editor.
        var chat_replacement:i64= -1;
        if tab.kind==PaneKind.Chat && active_tab_id_for_group(app,g)==tid {
            if ed_composer.composing || talk_input_locked() { return false; }
            var latest:i64= -1;
            for candidate in app.tabs {
                if candidate.id==tid || candidate.group!=g || candidate.worktree_id!=wt ||
                   candidate.kind!=PaneKind.Chat || candidate.visited<=latest { continue; }
                let si=find_session_idx(app,candidate.session_id);
                if si<0 || app.sessions[si].archived { continue; }
                chat_replacement=candidate.id;
                latest=candidate.visited;
            }
            if chat_replacement<0 {
                if g>0 && wt==app.active_worktree_id { return close_side_chat(app,g,now_ms); }
                return true;
            }
        }
        if tab.kind == PaneKind.Editor && app.auto_save && tab.file_idx>=0 && app.documents[tab.file_idx].due>0 {
            let _ = save_document(app,tab.file_idx,now_ms,false);
        }
        if tab.kind == PaneKind.Editor && tab.file_idx >= 0 && (app.documents[tab.file_idx].dirty || (tab.file_idx == app.editor_doc && app.editor_file_dirty)) {
            show_toast(app,tr(app.zh_locale,"请先保存文件再关闭","Save the file before closing"),true,now_ms);
            return true;
        }
        if tab.kind==PaneKind.Browser && apps_browser_close_blocked(app,tid,now_ms) { return true; }
        if tab.kind==PaneKind.Browser { web_close(app,tid,true); }
        if tab.kind == PaneKind.Terminal { close_terminal_tab(app,tid); }
        if tab.kind == PaneKind.Editor {
            app.watch_reset = true;
            if is_photo(app,tab.file_idx) { refresh_photo(app,tab.file_idx); }
            if tab.file_idx == app.editor_doc { park_document(app); }
        }
        remove_tab_at(app.tabs, idx);
        if wt == app.active_worktree_id && app.apps_panel_open &&
           ((tab.kind == PaneKind.Browser && app.apps_tab == AppsTab.Browser) ||
            (tab.kind == PaneKind.Terminal && app.apps_tab == AppsTab.Terminal)) {
            if apps_find_tab_of_kind(app, tab.kind) < 0 { apps_close_tab(app, apps_tab_slot(app.apps_tab), now_ms); }
            else { apps_open_tab(app, app.apps_tab, now_ms); }
        }
        if active_tab_id_for_group(app, g) == tid {
            var repl=chat_replacement;
            if repl<0 {
                for t in app.tabs { if t.group==g && t.worktree_id==wt { repl=t.id; break; } }
            }
            set_active_tab_for_group(app, g, repl);
            if g!=app.focused_group { return true; }
            if repl > 0 { return select_tab(app, repl, now_ms); }
            app.active_editor_id = ED_NONE;
            app.pty_focused = false;
        }
        return true;
    }
    return false;
}
