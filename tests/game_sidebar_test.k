import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kgame from "..";

fn check(ok:bool,label:const u8[:]) {
    if !ok { abort(label); }
}

fn project_chats() {
    var app=kgame::AppState {active_project_id:1,active_worktree_id:11,..};
    app.projects.push(kgame::ProjectInfo {id:1,name:app.put_txt("Island"),..});
    app.projects.push(kgame::ProjectInfo {id:2,name:app.put_txt("Arena"),..});
    app.worktrees.push(kgame::WorktreeInfo {id:11,project_id:1,is_primary:true,..});
    app.worktrees.push(kgame::WorktreeInfo {id:12,project_id:1,is_primary:false,..});
    app.worktrees.push(kgame::WorktreeInfo {id:21,project_id:2,is_primary:true,..});
    app.sessions.push(kgame::SessionInfo {id:31,worktree_id:11,title:app.put_txt("Chat #1"),..});
    app.sessions.push(kgame::SessionInfo {id:32,worktree_id:12,unread:true,pinned:true,..});
    app.sessions.push(kgame::SessionInfo {id:33,worktree_id:21,unread:true,pinned:true,..});
    app.sessions.push(kgame::SessionInfo {id:34,worktree_id:12,archived:true,..});
    var rows:kgame::SidebarEntry[>..<]=[];
    check(kgame::sidebar_entries(app,31,rows) && rows.len==3,"default chat list spans projects");
    check(kgame::sidebar_entries(app,31,rows,1) && rows.len==2 && rows[0].index==1 && rows[1].index==0,
        "project includes linked worktree pins and the selected empty chat");
    check(!kgame::sidebar_entries(app,31,rows,2) && rows.len==1 && rows[0].index==2,
        "project filter excludes pins and selection from other projects");
    app.sidebar_chat_filter=4;
    check(!kgame::sidebar_entries(app,31,rows,1) && rows.len==1 && rows[0].index==1,
        "unread and project filters intersect");
    app.sidebar_chat_filter=3;
    check(kgame::sidebar_entries(app,34,rows,1) && rows.len==1 && rows[0].index==3,
        "archived linked chat remains reachable");
    check(!kgame::sidebar_entries(app,34,rows,2) && rows.len==0,"empty project result clears previous rows");
}

fn blank_chat() {
    var app=kgame::AppState {active_project_id:1,active_worktree_id:11,..};
    app.worktrees.push(kgame::WorktreeInfo {id:11,project_id:1,path:app.put_txt("/games/Island"),is_primary:true,..});
    app.worktrees.push(kgame::WorktreeInfo {id:12,project_id:1,..});
    let blank=kgame::SessionInfo {id:31,worktree_id:11,title:app.put_txt("Chat #1"),..};
    app.sessions.push(blank);
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Chat #1",blank.provider,31,-1);
    app.top_view=kgame::TopView.Crew;
    check(kgame::handle_action(app,kgame::SB_SCOPE,0) && app.sidebar_all_games,"show chats across games");
    check(kgame::sidebar_blank_available(app,blank) &&
        kgame::handle_action(app,kgame::ACT_NEW_KAR_SESSION,1) && app.sessions.len==1 &&
        app.top_view==kgame::TopView.Workspace && !app.sidebar_all_games && app.sidebar_reveal==31 &&
        app.composer_session==31 && app.active_editor_id==kgame::ED_COMPOSER,"reuse the active pristine chat");
    kgame::editor_set(kgame::ED_COMPOSER,"unsent idea");
    check(!kgame::sidebar_blank_available(app,blank),"live draft is newer than SessionInfo");
    kgame::editor_set(kgame::ED_COMPOSER,"");
    var other=blank;
    other.id=32;
    other.draft=app.put_txt("saved draft");
    check(!kgame::sidebar_blank_available(app,other),"inactive draft");
    other=blank;
    other.worktree_id=12;
    check(!kgame::sidebar_blank_available(app,other),"another worktree");
    other=blank;
    other.custom_title=true;
    check(!kgame::sidebar_blank_available(app,other),"explicitly named chat");
    other=blank;
    other.pinned=true;
    check(!kgame::sidebar_blank_available(app,other),"pinned chat");
    other=blank;
    other.archived=true;
    check(!kgame::sidebar_blank_available(app,other),"archived chat");
    other=blank;
    other.kar_turns=1;
    check(!kgame::sidebar_blank_available(app,other),"unloaded history");
    other=blank;
    other.canvas_pending=true;
    check(!kgame::sidebar_blank_available(app,other),"pending canvas");
    other=blank;
    other.planning=true;
    check(!kgame::sidebar_blank_available(app,other),"planning mode");
    other=blank;
    other.task_group=42;
    check(!kgame::sidebar_blank_available(app,other),"worker chat");
    app.attachments.push(kgame::Attachment {sid:31,worktree:11,..});
    check(!kgame::sidebar_blank_available(app,blank),"unsent attachment");
    app.attachments.clear();
    app.streams.push(kgame::LiveAiStream {session_id:31,..});
    check(!kgame::sidebar_blank_available(app,blank),"running chat before its first response");
    app.streams.clear();
    app.messages.push(kgame::ChatMsg {session_id:31,kind:kgame::MsgKind.UserPrompt,..});
    check(!kgame::sidebar_blank_available(app,blank),"in-memory message before turn persistence");
}

fn game_navigation() {
    let root=str("/private/tmp/kgame-sidebar-",getpid(),"-",time_ns());
    let dir=str(root,"/First game");
    check(make_dir(root) && chmod(root,448) && make_dir(dir),"temporary project");
    defer delete_dir(root);
    defer delete_dir(dir);
    let cfg=str(dir,"/game.json");
    let code=str(dir,"/game.k");
    defer delete_file(cfg);
    defer delete_file(code);
    check(write_file(cfg,kgame::game_modes[0]) && kgame::game_creation_parent(dir)==dir,
        "a game.json file alone does not redirect creation");
    check(write_file(code,"// fixture") && kgame::game_creation_parent(dir)==root &&
        kgame::game_creation_parent(root)==root,"create games side by side inside an ordinary folder");

    var app=kgame::AppState {crew_studio:false,active_project_id:1,active_worktree_id:11,run_shells:false,..};
    let folder=app.put_txt(root);
    let game=app.put_txt(dir);
    let title=app.put_txt("First game");
    app.kar_store_dir=folder;
    app.projects.push(kgame::ProjectInfo {id:1,name:app.put_txt("Library"),path:folder,..});
    app.projects.push(kgame::ProjectInfo {id:2,name:title,path:game,..});
    app.worktrees.push(kgame::WorktreeInfo {id:11,project_id:1,path:folder,is_primary:true,..});
    app.worktrees.push(kgame::WorktreeInfo {id:21,project_id:2,name:title,path:game,is_primary:true,..});
    app.sessions.push(kgame::SessionInfo {id:31,worktree_id:11,title:app.put_txt("Library notes"),..});
    app.sessions.push(kgame::SessionInfo {id:32,worktree_id:21,title:title,..});
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Library notes",app.sessions[0].provider,31,-1);
    check(kgame::crew_select(app,0,kgame::CrewScope {project:1,..}),"pin previous studio project");
    kgame::editor_set(kgame::ED_COMPOSER,"keep this draft");
    let _=kgame::ed_composer.select_range(2,5);
    check(kgame::handle_action(app,kgame::SB_OPEN_GAME+21,1) && app.top_view==kgame::TopView.Crew &&
        app.crew_studio && app.active_project_id==2 && app.active_worktree_id==21 && app.game_project,
        "open game switches worktree and enters studio");
    var panels:kgame::CrewScope[>..<]=[];
    kgame::crew_panels(app,panels);
    check(panels.len>0 && panels[0].project==2 && panels[0].sid<0 && kgame::studio_tree(app,panels[0])==21,
        "studio primary panel targets the requested game");
    app.top_view=kgame::TopView.Workspace;
    kgame::game_launch_home(app,10);
    check(app.top_view==kgame::TopView.Crew && !app.sidebar_history &&
        kgame::handle_action(app,kgame::SB_HISTORY,10) && app.sidebar_history,
        "restore directly to the playable game and keep discussion secondary");
    let jobs=app.sessions.len;
    check(kgame::handle_action(app,kgame::SB_ASSIGN,10) && app.studio_edit.slot==0 &&
        app.studio_edit.draft.worktree==21 && app.studio_edit.draft.owner<0 &&
        app.sessions.len==jobs && app.messages.len==0,
        "delegate into this game without entering chat, sending or making a new session");
    kgame::editor_set(kgame::ED_STUDIO,"unsent studio request");
    for act in [kgame::SB_NEW_GAME,kgame::SB_OPEN_GAME+11] {
        let _=kgame::handle_action(app,act,2);
        check(app.top_view==kgame::TopView.Crew && app.studio_edit.slot==0 && app.active_worktree_id==21 &&
            kgame::ed_studio.text=="unsent studio request","studio draft survives navigation attempts");
    }
    check(kgame::studio_dismiss(app),"dismiss studio draft");
    // A producer can discuss ideas without turning each message into a job.
    app.sessions[1].kar_turns=1;
    var activity:kgame::CrewItem[>..<]=[];
    kgame::crew_collect_panel(app,activity,kgame::CrewScope {project:2,..});
    check(activity.len==0,"completed discussion is not a production task");
    kgame::crew_collect_panel(app,activity,kgame::CrewScope {project:2,sid:32,..});
    check(activity.len==1 && activity[0].sid==32,"the discussion is still inspectable by explicit scope");
    app.sessions[1].production_task=true;
    app.sessions[1].kar_chat_id=app.put_txt("job-32");
    let history_dir=str(root,"/job-32");
    check(make_dir(history_dir) && kgame::save_chat_preferences(app,1),"persist job identity");
    defer delete_dir(history_dir);
    defer delete_file(str(history_dir,"/preferences.json"));
    app.sessions[1].production_task=false;
    kgame::restore_chat_preferences(app,1,history_dir);
    kgame::crew_collect_panel(app,activity,kgame::CrewScope {project:2,..});
    check(activity.len==1 && activity[0].agent && activity[0].group<=0,
        "production survives restart without reviving transient batch IDs");
    app.sessions[1].status=kgame::AgentStatus.NeedsYou;
    app.sidebar_jobs[0]=kgame::StudioTarget {kgame::SB_JOB,2,32,32*4};
    check(kgame::handle_action(app,kgame::SB_JOB,2) && app.studio_selected[0]==32*4 &&
        app.top_view==kgame::TopView.Crew && app.sessions.len==jobs,"production opens the inspector in place");
    var history:kgame::SidebarEntry[>..<]=[];
    check(!kgame::sidebar_entries(app,32,history,2) && history.len==0 &&
        kgame::sidebar_entries(app,32,history) && history.len==2,"worker stays under production, accessible in All");
    app.sidebar_jobs[0].project=1;
    check(!kgame::handle_action(app,kgame::SB_JOB,2),"a stale row cannot redirect to another project");
    check(kgame::handle_action(app,kgame::SB_NEW_GAME,2) && app.top_view==kgame::TopView.Customize &&
        app.customize_tab==0 && kgame::market.filter==kgame::GAME_MARKET_ONLY &&
        app.active_worktree_id==21 && app.projects.len==2 && app.sessions.len==2 && app.messages.len==0,
        "new game opens the chooser without creating a project or a chat");
    check(kgame::market.creating && kgame::handle_action(app,kgame::GAME_GENRE_SPATIAL,3) &&
        kgame::market.filter==kgame::GAME_GENRES_3D && kgame::handle_action(app,kgame::GAME_GENRE_CREATE+100,3) &&
        kgame::market.game_preview.choice==kgame::GAME_GENRE_CREATE+100 && app.projects.len==2 &&
        kgame::handle_action(app,kgame::GAME_GENRE_FLAT,3) && kgame::market.game_preview.choice==0 &&
        !kgame::handle_action(app,kgame::GAME_MARKET_CONFIRM,3),"switching dimension invalidates unconfirmed preview");
    check(kgame::handle_action(app,kgame::SB_SKILLS,3) && !kgame::market.creating && !kgame::market.managing &&
        app.customize_tab==0 && app.projects.len==2,"market independent of project chooser");
    check(kgame::handle_action(app,kgame::ACT_SELECT_SESS_BASE+31,3) && app.active_worktree_id==11 &&
        app.composer_session==31 && kgame::ed_composer.text=="keep this draft" &&
        kgame::ed_composer.selection.anchor==2 && kgame::ed_composer.selection.cursor==5,
        "returning from the game chooser restores the original draft and selection");

    let branch=str(root,"/branch");
    check(make_dir(branch) && write_file(str(branch,"/game.json"),kgame::game_modes[1]) &&
        write_file(str(branch,"/game.k"),"// linked fixture"),"linked game project");
    defer delete_dir(branch);
    defer delete_file(str(branch,"/game.json"));
    defer delete_file(str(branch,"/game.k"));
    app.worktrees.push(kgame::WorktreeInfo {id:22,project_id:2,path:app.put_txt(branch),is_primary:false,..});
    app.sessions.push(kgame::SessionInfo {id:33,worktree_id:22,title:app.put_txt("Branch ideas"),..});
    check(kgame::handle_action(app,kgame::SB_OPEN_GAME+22,4) && app.active_worktree_id==22 &&
        app.top_view==kgame::TopView.Workspace && app.composer_session==33,
        "linked game opens its branch workspace without redirecting work to the primary tree");
}

fn main() {
    kgame::init_editors();
    var fresh=kgame::AppState {..};
    kgame::game_launch_home(fresh,0);
    check(fresh.top_view==kgame::TopView.Customize && kgame::market.creating &&
        fresh.sessions.len==0 && fresh.messages.len==0,"an empty library opens the game chooser");
    project_chats();
    blank_chat();
    game_navigation();
    write_stdout("PASS game sidebar project chats, blank reuse, creation folder and studio navigation\n");
}
