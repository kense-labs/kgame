namespace kgame;
import os;
import std;

let SB_NEW_GAME:i64=89100000;
let SB_SKILLS:i64=89100001;
let SB_SCOPE:i64=89100002;
let SB_HISTORY:i64=89100003;
let SB_ASSIGN:i64=89100004;
let SB_PLAY:i64=89100005;
let SB_JOB:i64=89100006;
let SB_JOB_END:i64=SB_JOB+3;
let SB_OPEN_GAME:i64=171000000;
let SB_OPEN_END:i64=172000000;

fn game_creation_parent(dir:const u8[:]) -> const u8[:] {
    if game_is_project(dir) { return path_dirname(dir); }
    dir
}

// Only reuse the current chat. A draft, selected mode, worker or explicitly
// named chat is a separate piece of work even before it has a first turn.
fn sidebar_blank_available(app:AppState&,s:SessionInfo) -> bool {
    if s.worktree_id!=app.active_worktree_id || s.archived || s.pinned || s.custom_title || s.unread ||
        s.status!=AgentStatus.Ready || s.kar_turns>0 || s.kar_thread_id.len>0 || s.task_group>=0 ||
        s.planning || s.draft_mode!=DraftMode.Normal || chat_has_draft(app,s) || session_running(app,s.id) { return false; }
    for m in app.messages { if m.session_id==s.id { return false; } }
    true
}

fn sidebar_new_chat(app:AppState&,now:i64) -> bool {
    if ed_composer.composing || ed_studio.composing || protect_review_draft(app,now) { return true; }
    app.sidebar_history=true;
    let ti=find_tab_idx(app,active_tab_id_for_group(app,app.focused_group));
    if ti>=0 && app.tabs[ti].kind==PaneKind.Chat && app.tabs[ti].worktree_id==app.active_worktree_id {
        let sid=app.tabs[ti].session_id;
        let si=find_session_idx(app,sid);
        if si>=0 && sidebar_blank_available(app,app.sessions[si]) {
            close_popovers(app);
            app.top_view=TopView.Workspace;
            app.floating_terminal_open=false;
            app.apps_fullscreen=false;
            bind_composer(app,sid);
            app.active_editor_id=ED_COMPOSER;
            app.pty_focused=false;
            app.sidebar_all_games=false;
            app.sidebar_reveal=sid;
            app.sidebar_peek=sid;
            return true;
        }
    }
    let count=app.sessions.len;
    let handled=new_chat(app,now);
    if app.sessions.len>count {
        app.floating_terminal_open=false;
        app.sidebar_all_games=false;
        app.sidebar_reveal=app.sessions[app.sessions.len-1].id;
        app.sidebar_peek=app.sidebar_reveal;
    }
    handled
}

fn sidebar_studio_ready(app:AppState&,now:i64) -> bool {
    if app.studio_edit.slot>=0 || (studio_tune.slot>=0 && studio_tune.saved!=studio_tune.draft) {
        app.top_view=TopView.Crew;
        app.crew_studio=true;
        studio_reveal(app,if app.studio_edit.slot>=0 { app.studio_edit.slot } else { studio_tune.slot });
        show_toast(app,tr(app.zh_locale,"请先处理工作室里的草稿","Finish your studio draft first."),true,now);
        return false;
    }
    true
}

fn sidebar_open_game(app:AppState&,tree:i64,now:i64) -> bool {
    let wi=find_worktree_idx(app,tree);
    if wi<0 || app.create_modal_open || app.palette_open || ed_composer.composing || ed_studio.composing { return false; }
    let wt=app.worktrees[wi];
    if !is_dir(app.txt(wt.path)) {
        show_toast(app,tr(app.zh_locale,"找不到项目文件夹，请重新打开","Project folder missing. Open its new location."),true,now);
        return true;
    }
    if protect_review_draft(app,now) || !sidebar_studio_ready(app,now) { return true; }
    if tree!=app.active_worktree_id {
        switch_active_worktree(app,tree,now,true);
        if app.active_worktree_id!=tree { return false; }
    }
    close_popovers(app);
    app.apps_fullscreen=false;
    app.floating_terminal_open=false;
    app.sidebar_all_games=false;
    app.game_project=game_is_project(active_worktree_dir(app));
    app.top_view=TopView.Workspace;
    if !app.game_project { return true; }
    // A studio's project scope operates on its primary tree. Never direct
    // branch work to it silently. Branch rows continue to open the workspace.
    let scope=CrewScope {project:wt.project_id,..};
    if studio_tree(app,scope)!=tree { return true; }
    let slot=play_default_scope(app,wt.project_id);
    if slot<0 { return true; }
    studio_tune_close();
    app.sidebar_history=false;
    app.studio_selected[slot]= -1;
    app.studio_detail[slot]= -1;
    app.crew_studio=true;
    app.play_inbox=false;
    app.studio_menu= -1;
    app.scene_refresh=0;
    app.top_view=TopView.Crew;
    app.active_editor_id=ED_NONE;
    app.pty_focused=false;
    studio_reveal(app,slot);
    app.reset_changes_scroll=true;
    true
}

fn sidebar_game_action(app:AppState&,act:i64,now:i64) -> bool {
    if act>=SB_OPEN_GAME && act<SB_OPEN_END { return sidebar_open_game(app,act-SB_OPEN_GAME,now); }
    if act==SB_HISTORY {
        app.sidebar_history=!app.sidebar_history;
        return true;
    }
    if act>=SB_ASSIGN && act<=SB_JOB_END { return sidebar_production_action(app,act,now); }
    if act==SB_SCOPE {
        app.sidebar_history=true;
        app.sidebar_all_games=!app.sidebar_all_games;
        return true;
    }
    if act!=SB_NEW_GAME && act!=SB_SKILLS { return false; }
    if ed_composer.composing || ed_studio.composing || app.create_modal_open || app.palette_open ||
        protect_review_draft(app,now) { return false; }
    if act==SB_NEW_GAME && !sidebar_studio_ready(app,now) { return true; }
    close_popovers(app);
    app.floating_terminal_open=false;
    app.pty_focused=false;
    app.top_view=TopView.Customize;
    market_open(app,false);
    market.creating=act==SB_NEW_GAME;
    if market.creating { app.sidebar_history=false; }
    market.game_preview=GamePreview {..};
    app.customize_rules_discard= -1;
    true
}

// Restore project identity and drafts before routing. Explicitly choosing a
// transcript remains the only reason to open a conversation on a game home.
fn game_launch_home(app:AppState&,now:i64) {
    if app.game_project {
        let _=sidebar_open_game(app,app.active_worktree_id,now);
    } else {
        let _=sidebar_game_action(app,SB_NEW_GAME,now);
    }
}

// A click identifies a specific task, not the row now occupying its place.
fn sidebar_production_action(app:AppState&,act:i64,now:i64) -> bool {
    if !app.game_project || app.palette_open || app.create_modal_open || ed_studio.composing || ed_composer.composing { return false; }
    let tree=app.active_worktree_id;
    let scope=CrewScope {project:app.active_project_id,..};
    if act==SB_PLAY { return studio_play(app,tree,now); }
    if studio_tree(app,scope)!=tree { return false; }
    var key= -1;
    if act>=SB_JOB {
        let target=app.sidebar_jobs[act-SB_JOB];
        if target.act!=act || target.project!=scope.project || target.key<=0 { return false; }
        var items:CrewItem[>..<]=[];
        crew_collect_panel(app,items,scope);
        for item in items {
            if item.sid==target.sid && crew_item_key(item)==target.key { key=target.key; break; }
        }
        if key<0 { return false; }
    }
    if !sidebar_studio_ready(app,now) || protect_review_draft(app,now) { return true; }
    if !sidebar_open_game(app,tree,now) || app.top_view!=TopView.Crew { return false; }
    let slot=play_default_scope(app,scope.project);
    if slot<0 { return false; }
    if act==SB_ASSIGN {
        var panels:CrewScope[>..<]=[];
        crew_panels(app,panels);
        return studio_open(app,slot,panels[slot],tree,CrewItem {..},false);
    }
    app.studio_project[slot]=scope.project;
    app.studio_selected[slot]=key;
    true
}
