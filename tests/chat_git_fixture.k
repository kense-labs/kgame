namespace chat_git_fixture;
import kgame;
import os;
import std;

fn require(ok:bool,why:const u8[:]) { if !ok { abort(why); } }

fn fixture_git(dir:const u8[:],args:const u8[:][:]) -> u8[>..] {
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    require(kgame::run_cmd_sync(args,dir,out,err,3000)==0,"chat Git fixture setup or inspection");
    str(kgame::trim_slice(out))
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
    let base=kgame::checkout_head(dir);
    require(write_file(a,"index") && write_file(b,"unstaged"),"working copy");
    let _=fixture_git(dir,["/usr/bin/git","add","--","a.txt"]);
    require(write_file(a,"partially staged"),"mixed change");
    var app=kgame::AppState {..};
    defer kgame::cancel_git_monitor(app);
    app.active_project_id=1;
    app.active_worktree_id=2;
    app.projects.push(kgame::ProjectInfo {id:1,name:app.put_txt("fixture"),path:app.put_txt(dir),is_git:true,..});
    app.worktrees.push(kgame::WorktreeInfo {id:2,project_id:1,name:app.put_txt("fixture"),branch:app.put_txt("main"),path:app.put_txt(dir),is_primary:true,..});
    app.sessions.push(kgame::SessionInfo {id:3,worktree_id:2,..});
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Chat",kgame::ProviderKind.OpenAI,3,-1);
    app.composer_session=3;
    kgame::editor_set(kgame::ED_COMMIT,"fixture");
    kgame::git_refresh_changes(app,dir);
    require(!kgame::chat_git_enabled(app,1) && !kgame::chat_git_enabled(app,3) && !kgame::chat_git_enabled(app,5),"unavailable remote actions");
    app.sessions[0].planning=true;
    require(!kgame::chat_git_prepare(app,0,1),"planning may not modify Git");
    app.sessions[0].planning=false;
    require(kgame::chat_git_prepare(app,0,2) && app.active_editor_id==kgame::ED_GIT_BRANCH &&
        kgame::handle_action(app,kgame::CHAT_GIT_CANCEL,3) && kgame::ed_commit.text=="fixture" &&
        kgame::chat_git_branch(dir)=="main" && kgame::checkout_head(dir)==base,"cancel must preserve draft, branch and HEAD");
    require(kgame::chat_git_prepare(app,4,4),"open commit form");
    app.active_worktree_id=7;
    require(kgame::handle_action(app,kgame::CHAT_GIT_CONFIRM,5) && app.chat_git.choice<0 &&
        kgame::checkout_head(dir)==base,"stale worktree confirmation");
    app.active_worktree_id=2;
    require(kgame::chat_git_prepare(app,0,6),"open branch and commit");
    kgame::editor_set(kgame::ED_GIT_BRANCH,"bad..name");
    require(kgame::handle_action(app,kgame::CHAT_GIT_CONFIRM,7) && app.chat_git.choice==0 &&
        kgame::chat_git_branch(dir)=="main" && kgame::checkout_head(dir)==base,"invalid branch must not commit");
    kgame::editor_set(kgame::ED_GIT_BRANCH,"feature/local");
    require(kgame::handle_action(app,kgame::CHAT_GIT_CONFIRM,8) && app.chat_git.choice<0 &&
        kgame::chat_git_branch(dir)=="feature/local" && kgame::checkout_head(dir)!=base &&
        fixture_git(dir,["/usr/bin/git","show","HEAD:a.txt"])=="index" &&
        fixture_git(dir,["/usr/bin/git","show","HEAD:b.txt"])=="original","commit only the staged content");
    let head=kgame::checkout_head(dir);
    require(kgame::chat_git_prepare(app,2,9),"open branch only");
    kgame::editor_set(kgame::ED_GIT_BRANCH,"feature/other");
    require(kgame::handle_action(app,kgame::CHAT_GIT_CONFIRM,10) && app.chat_git.choice<0 &&
        kgame::chat_git_branch(dir)=="feature/other" && kgame::checkout_head(dir)==head,"branch without commit");
    kgame::out_line("PASS chat Git actions, staging, cancellation and worktree guard");
}
