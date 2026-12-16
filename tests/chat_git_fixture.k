namespace chat_git_fixture;
import kwrok;
import os;
import std;

fn require(ok:bool,why:const u8[:]) { if !ok { abort(why); } }

fn fixture_git(dir:const u8[:],args:const u8[:][:]) -> u8[>..] {
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    require(kwrok::run_cmd_sync(args,dir,out,err,3000)==0,"chat Git fixture setup or inspection");
    str(kwrok::trim_slice(out))
}

fn test_chat_git(store:const u8[:]) {
    let dir=str(store,"/chat-git");
    require(make_dir(dir),"chat Git fixture directory");
    let _=fixture_git(dir,["/usr/bin/git","init","-q","-b","main"]);
    let _=fixture_git(dir,["/usr/bin/git","config","user.name","Fixture"]);
    let _=fixture_git(dir,["/usr/bin/git","config","user.email","fixture@example.invalid"]);
    let _=fixture_git(dir,["/usr/bin/git","config","core.hooksPath","/dev/null"]);
    let _=fixture_git(dir,["/usr/bin/git","config","commit.gpgsign","false"]);
    let a=str(dir,"/a.txt");
    let b=str(dir,"/b.txt");
    require(write_file(a,"original") && write_file(b,"original"),"baseline files");
    let _=fixture_git(dir,["/usr/bin/git","add","--","a.txt","b.txt"]);
    let _=fixture_git(dir,["/usr/bin/git","commit","-qm","baseline"]);
    let base=kwrok::checkout_head(dir);
    require(write_file(a,"index") && write_file(b,"unstaged"),"working copy");
    let _=fixture_git(dir,["/usr/bin/git","add","--","a.txt"]);
    require(write_file(a,"partially staged"),"mixed change");
    var app=kwrok::AppState {..};
    defer kwrok::cancel_git_monitor(app);
    app.active_project_id=1;
    app.active_worktree_id=2;
    app.projects.push(kwrok::ProjectInfo {id:1,name:app.put_txt("fixture"),path:app.put_txt(dir),is_git:true,..});
    app.worktrees.push(kwrok::WorktreeInfo {id:2,project_id:1,name:app.put_txt("fixture"),branch:app.put_txt("main"),path:app.put_txt(dir),is_primary:true,..});
    app.sessions.push(kwrok::SessionInfo {id:3,worktree_id:2,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Chat",kwrok::ProviderKind.OpenAI,3,-1);
    app.composer_session=3;
    kwrok::editor_set(kwrok::ED_COMMIT,"fixture");
    kwrok::git_refresh_changes(app,dir);
    require(!kwrok::chat_git_enabled(app,1) && !kwrok::chat_git_enabled(app,3) && !kwrok::chat_git_enabled(app,5),"unavailable remote actions");
    app.sessions[0].planning=true;
    require(!kwrok::chat_git_prepare(app,0,1),"planning may not modify Git");
    app.sessions[0].planning=false;
    require(kwrok::chat_git_prepare(app,0,2) && app.active_editor_id==kwrok::ED_GIT_BRANCH &&
        kwrok::handle_action(app,kwrok::CHAT_GIT_CANCEL,3) && kwrok::ed_commit.text=="fixture" &&
        kwrok::chat_git_branch(dir)=="main" && kwrok::checkout_head(dir)==base,"cancel must preserve draft, branch and HEAD");
    require(kwrok::chat_git_prepare(app,4,4),"open commit form");
    app.active_worktree_id=7;
    require(kwrok::handle_action(app,kwrok::CHAT_GIT_CONFIRM,5) && app.chat_git.choice<0 &&
        kwrok::checkout_head(dir)==base,"stale worktree confirmation");
    app.active_worktree_id=2;
    require(kwrok::chat_git_prepare(app,0,6),"open branch and commit");
    kwrok::editor_set(kwrok::ED_GIT_BRANCH,"bad..name");
    require(kwrok::handle_action(app,kwrok::CHAT_GIT_CONFIRM,7) && app.chat_git.choice==0 &&
        kwrok::chat_git_branch(dir)=="main" && kwrok::checkout_head(dir)==base,"invalid branch must not commit");
    kwrok::editor_set(kwrok::ED_GIT_BRANCH,"feature/local");
    require(kwrok::handle_action(app,kwrok::CHAT_GIT_CONFIRM,8) && app.chat_git.choice<0 &&
        kwrok::chat_git_branch(dir)=="feature/local" && kwrok::checkout_head(dir)!=base &&
        fixture_git(dir,["/usr/bin/git","show","HEAD:a.txt"])=="index" &&
        fixture_git(dir,["/usr/bin/git","show","HEAD:b.txt"])=="original","commit only the staged content");
    let head=kwrok::checkout_head(dir);
    require(kwrok::chat_git_prepare(app,2,9),"open branch only");
    kwrok::editor_set(kwrok::ED_GIT_BRANCH,"feature/other");
    require(kwrok::handle_action(app,kwrok::CHAT_GIT_CONFIRM,10) && app.chat_git.choice<0 &&
        kwrok::chat_git_branch(dir)=="feature/other" && kwrok::checkout_head(dir)==head,"branch without commit");
    kwrok::out_line("PASS chat Git actions, staging, cancellation and worktree guard");
}
