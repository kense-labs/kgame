namespace project_store_fixture;
import kwrok;
import std;
import os;

fn require(ok:bool,reason:const u8[:]) { if !ok { abort(reason); } }

fn current_chat(app:kwrok::AppState&) -> const u8[:] {
    let si=kwrok::find_session_idx(app,app.composer_session);
    if si<0 { return ""; }
    app.txt(app.sessions[si].kar_chat_id)
}

fn test_project_store() -> bool {
    // Keep the project metadata, two checkouts and Kar history private to
    // this test, including when the parent suite has its own HOME.
    let root=str("/private/tmp/kwork-projects-",getpid(),"-",time_ns());
    let repo=str(root,"/工作区 A");
    let other=str(root,"/repo B");
    let store=str(root,"/kar");
    let config=str(root,"/.kwrok");
    let list=str(config,"/project_sets.json");
    require(stat_kind(root,false)==0 && make_dir(root) && chmod(root,448),"project fixture sandbox");
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    defer { let _=kwrok::run_cmd_sync(["/bin/rm","-rf","--",root],"/",out,err,3000); }
    var prior:u8[>..]=[];
    let had_home=env("HOME",prior);
    require(setenv("HOME",root),"isolated HOME");
    defer {
        if had_home { let _=setenv("HOME",prior); }
        else { let _=unsetenv("HOME"); }
    }
    require(make_dir(repo) && make_dir(other) && make_dir(store) &&
        kwrok::run_cmd_sync(["/usr/bin/git","init","-b","main"],repo,out,err,3000)==0 &&
        write_file(str(repo,"/file.txt"),"untouched") && symlink(repo,str(root,"/alias")),"project directories");
    kwrok::init_editors();
    defer kwrok::init_editors();
    var app=kwrok::AppState {..};
    app.kar_store_dir=app.put_txt(store);
    let first=app.put_txt(repo);
    let second=app.put_txt(other);
    let alias_path=app.put_txt(str(root,"/alias"));
    let missing=app.put_txt(str(root,"/missing"));
    var empty:kwrok::Span[>..<]=[];
    require(!kwrok::create_project_set(app,"  ",empty,1,false) &&
        !kwrok::create_project_set(app,"bad\nlabel",[first],2,false) &&
        !kwrok::create_project_set(app,"Duplicate",[first,alias_path],3,false) &&
        !kwrok::create_project_set(app,"Gone",[first,missing],4,false) &&
        app.project_sets.len==0 && app.sessions.len==0 && kwrok::count_kar_store_chats(store)==0 &&
        stat_kind(list,false)==0,"invalid submission created a project or chat");
    require(kwrok::create_project_set(app,"  两个仓库  ",[first,second],10,false),"create a named project");
    let group=app.project_sets[0];
    let cid=str(app.txt(group.chat));
    require(app.project_sets.len==1 && group.first==0 && group.count==2 && app.txt(group.name)=="两个仓库" &&
        app.txt(app.project_members[0])==repo && app.txt(app.project_members[1])==other &&
        app.worktrees.len==1 && app.projects.len==1 && app.sessions.len==1 && app.sessions[0].custom_title &&
        app.txt(app.sessions[0].title)=="两个仓库" && current_chat(app)==cid && kwrok::active_worktree_dir(app)==repo &&
        app.messages.len==0 && app.streams.len==0 && app.terminals.len==0 && kwrok::count_kar_store_chats(store)==1,
        "the first member must own one dedicated chat, with no execution or eager secondary load");
    require(!kwrok::create_project_set(app,"两个仓库",[first],11,false) &&
        !kwrok::open_project_member(app,0,2,11,false) && kwrok::count_kar_store_chats(store)==1,
        "duplicate title or stale member created a chat");
    kwrok::editor_set(kwrok::ED_COMPOSER,"only in first");
    kwrok::editor_set(kwrok::ED_COMMIT,"first commit");
    kwrok::editor_set(kwrok::ED_NOTE,"draft note");
    app.diff_annotating_line=1;
    require(!kwrok::open_project_member(app,0,1,12,false) &&
        !kwrok::create_project_set(app,"not yet",empty,12,false) && app.project_sets.len==1 &&
        current_chat(app)==cid && kwrok::ed_note.text=="draft note","navigation discarded a review draft");
    kwrok::close_review_note(app);
    require(kwrok::open_project_member(app,0,1,13,false) && kwrok::active_worktree_dir(app)==other &&
        current_chat(app)!=cid && kwrok::ed_composer.text.len==0 && kwrok::ed_commit.text.len==0 &&
        app.worktrees.len==2 && app.projects.len==2,"lazy local folder or draft isolation");
    kwrok::editor_set(kwrok::ED_COMPOSER,"only in second");
    require(kwrok::open_project_member(app,0,0,14,false) && kwrok::open_project_member(app,0,0,15,false) &&
        current_chat(app)==cid && kwrok::ed_composer.text=="only in first" && kwrok::ed_commit.text=="first commit" &&
        app.sessions.len==2 && app.worktrees.len==2,"reopening must reuse the chat and restore its draft");
    require(kwrok::create_project_set(app,"Other chat",[alias_path],16,false) && current_chat(app)!=cid &&
        app.worktrees.len==2 && app.sessions.len==3 && kwrok::ed_composer.text.len==0 &&
        !kwrok::create_project_set(app,"OTHER CHAT",[first],17,false),"reuse the checkout but never another project's chat");
    let folders=str(config,"/project-folders");
    require(symlink(other,folders) && !kwrok::create_project_set(app,"Escape",empty,18,false) &&
        delete_file(folders) && app.project_sets.len==2,"empty projects cannot follow a redirected storage folder");
    require(kwrok::create_project_set(app,"../outside",empty,19,false),"create independent empty project");
    let fresh=str(kwrok::active_worktree_dir(app));
    require(kwrok::path_dirname(fresh)==folders && is_dir(fresh) && stat_kind(str(config,"/outside"),false)==0 &&
        stat_kind(str(fresh,"/.git"),false)==0 && current_chat(app)==app.txt(app.project_sets[2].chat) &&
        (stat_mode(fresh,false)&63)==0 && (stat_mode(list,false)&63)==0,"unsafe empty project path or mode");
    var saved:u8[>..]=[];
    require(read_file(list,saved) && !kwrok::str_contains_ci(saved,"only in first") &&
        !kwrok::str_contains_ci(saved,"first commit") && stat_kind(str(config,"/projects.json"),false)==0,
        "private drafts or active workspace list overwritten");
    var file:u8[>..]=[];
    require(read_file(str(repo,"/file.txt"),file) && file=="untouched" &&
        stat_kind(str(repo,"/.kwrok"),false)==0 && stat_kind(str(other,"/.git"),false)==0,
        "project creation changed the checkout");

    // A fresh process restores the named chat, even with another chat at
    // the same path. An offline member is retained without touching it.
    let count=kwrok::count_kar_store_chats(store);
    let provider=kwrok::backend_name(0);
    let model=kwrok::backend_default_model(0);
    require(kwrok::kar_reserve_turn(store,cid,"old prompt",provider,"",repo,model,"")==1 &&
        kwrok::kar_complete_turn(store,cid,1,provider,"",repo,model,"","old prompt","old answer",""),
        "persist a local turn without running a provider");
    require(rename_file(other,str(root,"/offline")),"disconnect second directory");
    kwrok::init_editors();
    var cold=kwrok::AppState {..};
    cold.kar_store_dir=cold.put_txt(store);
    kwrok::load_project_sets(cold);
    kwrok::load_project_sets(cold);
    require(cold.project_sets.len==3 && cold.project_members.len==4 && cold.sessions.len==0 &&
        cold.worktrees.len==0 && cold.txt(cold.project_sets[0].chat)==cid,"cold list must not hydrate chats");
    require(kwrok::create_project_set(cold,"After restart",[cold.project_members[0]],20,false) &&
        current_chat(cold)!=cid && cold.worktrees.len==1,"another group at a previously unopened folder");
    require(kwrok::open_project_member(cold,0,0,20,false) && current_chat(cold)==cid &&
        cold.txt(cold.sessions[kwrok::find_session_idx(cold,cold.composer_session)].title)=="两个仓库" &&
        cold.messages.len==2 && cold.messages[1].session_id==cold.composer_session && cold.txt(cold.messages[1].body)=="old answer" &&
        !kwrok::open_project_member(cold,0,1,21,false) && current_chat(cold)==cid &&
        kwrok::count_kar_store_chats(store)==count+1,"cold restore or disconnected member created an unrelated chat");
    let original=cold.project_sets[0].chat;
    cold.project_sets[0].chat=cold.project_sets[2].chat;
    require(!kwrok::open_project_member(cold,0,0,22,false) && current_chat(cold)==cid,
        "a mismatched Kar cwd must not switch the current chat");
    cold.project_sets[0].chat=original;
    require(kwrok::open_project_member(cold,2,0,23,false) && kwrok::active_worktree_dir(cold)==fresh &&
        current_chat(cold)==cold.txt(cold.project_sets[2].chat),"empty project did not survive restart");
    require(kwrok::create_project_set(cold,"Concurrent save",empty,24,false) &&
        !kwrok::create_project_set(app,"Stale writer",empty,25,false) &&
        kwrok::count_kar_store_chats(store)==count+2,"stale project list replaced another window's save");
    require(write_file(list,"{broken") && !kwrok::create_project_set(cold,"Repair",empty,26,false) &&
        kwrok::count_kar_store_chats(store)==count+2,"corrupt metadata caused a partial chat");
    kwrok::out_line("PASS named local projects, ordered workspaces, isolated chats, drafts and cold reopen");
    true
}
