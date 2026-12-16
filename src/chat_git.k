namespace kwrok;
import std;
import os;
import kgpui;

// Only local actions are offered. Opening the form and changing its fields
// must leave the branch, index and working tree untouched.
let CHAT_GIT_CANCEL:i64=273;
let CHAT_GIT_CONFIRM:i64=274;
struct ChatGitForm {
    choice:i64= -1, project:i64= -1, tree:i64= -1, session:i64= -1,
    root:Span, branch:Span, head:Span,
}

fn chat_git_enabled(app:AppState&,choice:i64) -> bool {
    if choice!=0 && choice!=2 && choice!=4 { return false; }
    if app.top_view!=TopView.Workspace || app.palette_open || app.create_modal_open ||
       app.file_view.open || app.floating_terminal_open || app.github_login_open ||
       app.diff_annotating_line>=0 || review_draft_pending(app) { return false; }
    let tree=app.active_worktree_id;
    let wi=find_worktree_idx(app,tree);
    let pi=find_project_idx(app,app.active_project_id);
    let si=find_session_idx(app,model_owner(app));
    if wi<0 || pi<0 || si<0 || !app.projects[pi].is_git || app.worktrees[wi].project_id!=app.active_project_id ||
       app.worktrees[wi].path.len==0 || app.sessions[si].worktree_id!=tree ||
       local_permission(app.sessions[si])==PermissionMode.PlanOnly { return false; }
    for j in app.checkouts {
        if checkout_pending(j) && (j.source==tree || j.target==tree) { return false; }
    }
    if app.streams.len>0 || app.agent_loops.len>0 {
        for s in app.sessions {
            if s.worktree_id==tree && session_running(app,s.id) { return false; }
        }
    }
    true
}

fn chat_git_cancel(app:AppState&) {
    if app.chat_git.choice<0 { return; }
    app.chat_git=ChatGitForm {..};
    let _=ed_git_branch.load_text("");
    field_offsets[ED_GIT_BRANCH]=0;
    if app.text_drag.id==ED_GIT_BRANCH { app.text_drag.id=ED_NONE; }
    if app.active_editor_id==ED_GIT_BRANCH || app.active_editor_id==ED_COMMIT { app.active_editor_id=ED_NONE; }
}

fn chat_git_owner(app:AppState&) -> bool {
    let form=app.chat_git;
    form.choice>=0 && form.project==app.active_project_id && form.tree==app.active_worktree_id &&
        app.apps_panel_open && app.apps_tab==AppsTab.Changes && model_owner(app)==form.session
}

fn chat_git_problem(app:AppState&,now:i64,zh:const u8[:],en:const u8[:]) -> bool {
    show_toast(app,tr(app.zh_locale,zh,en),true,now);
    true
}

// Verify the actual repository root. Git also accepts subdirectories inside
// another checkout, which could otherwise commit outside this project.
fn chat_git_branch(dir:const u8[:]) -> u8[>..] {
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    if dir.len==0 || run_cmd_sync(["/usr/bin/git","rev-parse","--show-toplevel"],dir,out,err,1500)!=0 ||
       !same_directory(trim_slice(out),dir) { return str(""); }
    out.clear();
    if run_cmd_sync(["/usr/bin/git","symbolic-ref","--quiet","--short","HEAD"],dir,out,err,1500)!=0 { return str(""); }
    str(trim_slice(out))
}

fn chat_git_prepare(app:AppState&,choice:i64,now:i64) -> bool {
    if !chat_git_enabled(app,choice) || ed_commit.composing || ed_git_branch.composing { return false; }
    let dir=str(active_worktree_dir(app));
    let name=chat_git_branch(dir);
    let head=checkout_head(dir);
    if name.len==0 || (choice!=4 && head.len==0) {
        return chat_git_problem(app,now,"请先切换到有效的本地分支","Switch to a local branch first");
    }
    chat_git_cancel(app);
    close_popovers(app);
    apps_open_tab(app,AppsTab.Changes,now);
    app.apps_changes_list_open=true;
    app.apps_compact_list=true;
    app.chat_git=ChatGitForm {choice:choice,project:app.active_project_id,tree:app.active_worktree_id,
        session:model_owner(app),root:app.put_txt(dir),branch:app.put_txt(name),head:app.put_txt(head)};
    let wi=find_worktree_idx(app,app.active_worktree_id);
    if wi>=0 { app.worktrees[wi].branch=app.chat_git.branch; }
    app.active_editor_id=if choice==4 { ED_COMMIT } else { ED_GIT_BRANCH };
    app.pty_focused=false;
    true
}

fn chat_git_target_current(app:AppState&) -> bool {
    let form=app.chat_git;
    if !chat_git_owner(app) || !chat_git_enabled(app,form.choice) { return false; }
    let dir=str(active_worktree_dir(app));
    dir==app.txt(form.root) && chat_git_branch(dir)==app.txt(form.branch) && checkout_head(dir)==app.txt(form.head)
}

fn chat_git_confirm(app:AppState&,now:i64) -> bool {
    let form=app.chat_git;
    if form.choice<0 || ed_commit.composing || ed_git_branch.composing { return false; }
    if !chat_git_target_current(app) {
        chat_git_cancel(app);
        return chat_git_problem(app,now,"工作区、分支或权限已变化，请重新确认","Workspace, branch or permissions changed. Review again.");
    }
    let dir=str(active_worktree_dir(app));
    let base=str(app.txt(form.head));
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    let message=str(trim_slice(ed_commit.text));
    if form.choice!=2 {
        if message.len==0 { return chat_git_problem(app,now,"请输入提交说明","Enter a commit message"); }
        if run_cmd_sync(["/usr/bin/git","--no-optional-locks","diff","--cached","--quiet","--exit-code","--"],dir,out,err,2000)!=1 {
            return chat_git_problem(app,now,"请先检查并暂存需要提交的文件","Review and stage the files to commit first");
        }
    }
    if form.choice!=4 {
        let name=str(trim_slice(ed_git_branch.text));
        out.clear(); err.clear();
        if name.len==0 || name.len>255 || name[0]=='-' || name=="HEAD" || !kgpui::valid_utf8(name) ||
           run_cmd_sync(["/usr/bin/git","check-ref-format","--branch",name],dir,out,err,1500)!=0 || trim_slice(out)!=name {
            return chat_git_problem(app,now,"请输入有效的新分支名","Enter a valid new branch name");
        }
        out.clear(); err.clear();
        if run_cmd_sync(["/usr/bin/git","switch","--no-guess","-c",name,base],dir,out,err,4000)!=0 ||
           chat_git_branch(dir)!=name || checkout_head(dir)!=base {
            git_refresh_changes(app,dir);
            return chat_git_problem(app,now,"未确认新分支，请检查分支名和工作树。没有提交。","Check the branch name and worktree. Nothing was committed.");
        }
        let wi=find_worktree_idx(app,form.tree);
        app.worktrees[wi].branch=app.put_txt(name);
        // A failed commit must keep both the draft and the newly created
        // branch. Retrying only commits and never recreates the branch.
        app.chat_git.branch=app.worktrees[wi].branch;
        app.chat_git.choice=4;
        let _=ed_git_branch.load_text("");
        if form.choice==2 {
            chat_git_cancel(app);
            git_refresh_changes(app,dir);
            show_toast(app,str(tr(app.zh_locale,"已切换到分支 ","Switched to "),name),false,now);
            return true;
        }
        app.active_editor_id=ED_COMMIT;
    }
    if git_commit_staged(app,dir,message,now) {
        editor_set(ED_COMMIT,"");
        chat_git_cancel(app);
    }
    true
}
