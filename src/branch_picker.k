namespace kwrok;
import kgpui;
import os;
import std;

// Keep the immutable output and its offsets together. Filtering does not
// change a branch's action ID, and reopening the menu invalidates old IDs.
let ACT_PICK_BRANCH:i64=110000000;
let ACT_PICK_BRANCH_END:i64=120000000;
let BRANCH_PAGE:i64=10;
root struct BranchPicker {
    data:u8[>..], refs:Span[>..<],
    current:i64= -1, base:i64=ACT_PICK_BRANCH, limit:i64=BRANCH_PAGE,
    more:bool=false, failed:bool=false,
}
var branch_picker=BranchPicker {..};

fn branch_picker_project(app:AppState&) -> i64 {
    let wi=find_worktree_idx(app,app.active_worktree_id);
    if wi<0 { return -1; }
    let pi=find_project_idx(app,app.worktrees[wi].project_id);
    if pi<0 || !app.projects[pi].is_git { return -1; }
    pi
}
fn picker_branch_name(i:i64) -> const u8[:] {
    if i<0 || i>=branch_picker.refs.len { return ""; }
    let span=branch_picker.refs[i];
    branch_picker.data[span.start..span.start+span.len]
}
fn branch_picker_load(app:AppState&) {
    let dir=active_worktree_dir(app);
    branch_picker.base+=branch_picker.refs.len+1;
    branch_picker.refs.clear();
    branch_picker.data.clear();
    branch_picker.current= -1;
    branch_picker.limit=BRANCH_PAGE;
    branch_picker.failed=true;
    if branch_picker_project(app)<0 || stat_kind(str(dir,"/.git"),false)==0 { return; }
    var err:u8[>..]=[];
    if run_cmd_sync(["/usr/bin/git","for-each-ref","--sort=refname","--format=%(HEAD)%09%(refname)","refs/heads/"],
        dir,branch_picker.data,err,2000)!=0 { return; }
    branch_picker.failed=false;
    var start=0;
    for i in branch_picker.data.len {
        if branch_picker.data[i]!='\n' { continue; }
        let row=branch_picker.data[start..i];
        if row.len>13 && row[1]=='\t' && str_starts_with(row[2..],"refs/heads/") && kgpui::valid_utf8(row) {
            if row[0]=='*' { branch_picker.current=branch_picker.refs.len; }
            branch_picker.refs.push(Span {start+13,row.len-13});
        }
        start=i+1;
    }
    if branch_picker.base+branch_picker.refs.len>=ACT_PICK_BRANCH_END { branch_picker.base=ACT_PICK_BRANCH; }
    let wi=find_worktree_idx(app,app.active_worktree_id);
    let actual=picker_branch_name(branch_picker.current);
    if wi>=0 && actual.len>0 && app.txt(app.worktrees[wi].branch)!=actual {
        app.worktrees[wi].branch=app.put_txt(actual);
    }
}
fn branch_choices(q:const u8[:]) {
    branch_picker.more=false;
    let active=branch_picker.current;
    if active>=0 && pick_score(q,picker_branch_name(active),"")>=0 { workspace_rows.push(branch_picker.base+active); }
    for i in branch_picker.refs.len {
        if i==active || pick_score(q,picker_branch_name(i),"")<0 { continue; }
        if workspace_rows.len>=branch_picker.limit {
            branch_picker.more=true;
            workspace_rows.push(ACT_GROK_MORE_BRANCHES);
            break;
        }
        workspace_rows.push(branch_picker.base+i);
    }
    if workspace_rows.len>0 { grok_pop.cursor=0; }
}
fn branch_unavailable(app:AppState&,now:i64) -> i64 {
    show_toast(app,tr(app.zh_locale,"该分支或工作树已不可用，请重新选择","Branch or worktree unavailable. Choose again."),true,now);
    0
}
fn open_worktree_form(app:AppState&,initial_name:const u8[:],tab:CreateFromTab,project_idx:i64= -1) {
    cancel_tab_drag(app);
    close_popovers(app);
    app.palette_open=false;
    app.project_draft.active=false;
    app.create_modal_open=true;
    app.create_selection=BranchSelection {..};
    app.create_advanced_open=false;
    app.create_more=false;
    app.tree_choice=TreeChoice.Closed;
    app.create_pr_draft.clear();
    app.create_branch_draft.clear();
    app.create_base.clear();
    app.text_drag.id=ED_NONE;
    editor_set(ED_CREATE_NAME,initial_name);
    editor_set(ED_CREATE_PROMPT,"");
    app.create_project_idx=if project_idx>=0 { project_idx } else { max(0,find_project_idx(app,app.active_project_id)) };
    app.create_from_tab=tab;
    app.create_backend_id=app.provider_cfg.active_backend;
    tree_load_refs(app);
    app.active_editor_id=ED_CREATE_NAME;
    app.pty_focused=false;
}

// No checkout, reset, stash or forced switch in the current directory.
// Resolve occupancy again when a row is activated, including worktrees
// created by another Git client after this project was opened.
fn branch_activate(app:AppState&,act:i64,now:i64) -> i64 {
    let pi=branch_picker_project(app);
    let name=str(picker_branch_name(act-branch_picker.base));
    if pi<0 || name.len==0 || ed_composer.composing || app.active_worktree_id!=grok_pop.tree { return -1; }
    let owner=grok_pop.owner;
    let si=find_session_idx(app,owner);
    if si<0 || app.composer_session!=owner { return -1; }
    let project=app.projects[pi];
    let root=str(app.txt(project.path));
    grok_pop_hide(app,now);
    if protect_review_draft(app,now) { return 0; }
    let ref=str("refs/heads/",name);
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    if stat_kind(str(root,"/.git"),false)==0 ||
       run_cmd_sync(["/usr/bin/git","for-each-ref","--format=%(refname)%00%(worktreepath)",ref],root,out,err,2000)!=0 ||
       out.len<ref.len+2 || out[..ref.len]!=ref || out[ref.len]!=0 || out[out.len-1]!='\n' {
        return branch_unavailable(app,now);
    }
    let path=str(out[ref.len+1..out.len-1]);
    if path.len>0 {
        var actual:u8[>..]=[];
        if !kgpui::valid_utf8(path) || stat_kind(str(path,"/.git"),false)==0 ||
           !git_branch_for_dir(path,actual) || actual!=name { return branch_unavailable(app,now); }
        for i in app.worktrees.len {
            let wt=app.worktrees[i];
            if wt.project_id!=project.id || !same_directory(app.txt(wt.path),path) { continue; }
            if app.txt(wt.branch)!=name { app.worktrees[i].branch=app.put_txt(name); }
            return if wt.id==app.active_worktree_id { 0 } else { ACT_SELECT_WT_BASE+wt.id };
        }
        let id=alloc_id(app);
        app.worktrees.push(WorktreeInfo {id:id,project_id:project.id,name:app.put_txt(name),
            branch:app.put_txt(name),path:app.put_txt(path),status:AgentStatus.Ready,..});
        app.projects[pi].collapsed=false;
        return ACT_SELECT_WT_BASE+id;
    }
    let issue=tree_name_problem(app.zh_locale,CreateFromTab.Branch,name);
    if issue.len>0 { show_toast(app,issue,true,now); return 0; }
    let dest=tree_destination(root,name);
    if worktree_path_registered(app,dest,now) { return 0; }
    if stat_kind(dest,false)!=0 {
        show_toast(app,tr(app.zh_locale,"目标文件夹已存在，请先检查工作树路径","Worktree folder already exists. Check its path."),true,now);
        return 0;
    }
    // A configured setup may run project commands. Let the user review the
    // existing-branch form before invoking those hooks.
    if stat_kind(str(root,"/.kwrok/worktree.json"),false)!=0 {
        open_worktree_form(app,name,CreateFromTab.Branch,pi);
        app.create_selection=BranchSelection {project_id:project.id,name:app.put_txt(name),session_id:owner};
        app.create_backend_id=chat_backend(app,owner);
        show_toast(app,tr(app.zh_locale,"此项目配置了工作树初始化，请确认创建","This project configures worktree setup. Review before creating."),false,now);
        return 0;
    }
    var sid= -1;
    var target:u8[>..]=[];
    var branch:u8[>..]=[];
    let wt=git_create_worktree_core(app,pi,name,"",chat_backend(app,owner),CreateFromTab.Branch,now,sid,target,branch,"",true,owner);
    if wt>0 {
        show_toast(app,str(tr(app.zh_locale,"已在独立工作树中打开  ","Opened in isolated worktree  "),branch),false,now);
    }
    0
}
