namespace kgame;
import kgpui;
import os;
import std;

// Checkout and provider execution have separate lifetimes. Never fall back
// to a shared cwd when a requested worktree cannot be created.
enum CheckoutPhase { Queued, Creating, SettingUp, Cancelled, Failed, Started, Recovered }
struct Checkout {
    id:i64, group:i64, parent:i64, source:i64, project:i64,
    base:Span, branch:Span, path:Span, prompt:Span,
    backend:i64, model:Span, endpoint:Span, permission:PermissionMode,
    phase:CheckoutPhase=CheckoutPhase.Queued,
    target:i64= -1, pid:i64= -1, started:i64=0,
    out_done:bool=false,err_done:bool=false,cancel:bool=false,reason:Span,
    setup:Span,setup_at:i64=0,setup_step:i64=0,
    project_owned:bool=false,
}

let ACT_ISOLATE_TASKS:i64=4500;
let ACT_SHARE_TASKS:i64=4501;
let ACT_CANCEL_CHECKOUT:i64=26000000;
let ACT_RECOVER_CHECKOUT:i64=27000000;
let ACT_END_CHECKOUT:i64=28000000;

fn checkout_head(dir:const u8[:]) -> u8[>..] {
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    if run_cmd_sync(["/usr/bin/git","rev-parse","--verify","HEAD^{commit}"],dir,out,err,1500)!=0 { return str(""); }
    let head=trim_slice(out);
    if (head.len!=40 && head.len!=64) || !tree_commit_id(head) { return str(""); }
    str(head)
}

fn prepare_task_scope(app:AppState&,p:TaskPreview&) {
    let wi=find_worktree_idx(app,p.worktree);
    if wi<0 { return; }
    let pi=find_project_idx(app,app.worktrees[wi].project_id);
    if pi<0 || !app.projects[pi].is_git { return; }
    p.project=app.projects[pi].id;
    p.isolated=true;
    let base=checkout_head(app.txt(app.worktrees[wi].path));
    if base.len>0 { p.base=app.put_txt(base); }
}

fn checkout_pending(job:Checkout) -> bool {
    job.phase==CheckoutPhase.Queued || job.phase==CheckoutPhase.Creating || job.phase==CheckoutPhase.SettingUp
}
fn checkout_count(app:AppState&) -> i64 {
    var count=0;
    for j in app.checkouts { if checkout_pending(j) { count++; } }
    count
}
fn queue_task_checkouts(app:AppState&,p:TaskPreview,now:i64) -> bool {
    let wi=find_worktree_idx(app,p.worktree);
    let pi=find_project_idx(app,p.project);
    if p.studio && (!p.isolated || p.count<=0 || p.count>TASK_BATCH_LIMIT || p.permission==PermissionMode.PlanOnly ||
        p.backend<0 || p.backend>=BACKEND_COUNT || checkout_count(app)+p.count>32) { return false; }
    if wi<0 || pi<0 || app.worktrees[wi].project_id!=p.project || p.base.len==0 ||
       !app.projects[pi].is_git || checkout_head(app.txt(app.worktrees[wi].path))!=app.txt(p.base) {
        if p.studio { return false; }
        app.task_preview=TaskPreview {..};
        app.active_editor_id=ED_COMPOSER;
        show_toast(app,tr(app.zh_locale,"起始提交已变更，请重新确认任务","Base commit changed. Review the tasks again."),true,now);
        return true;
    }
    let group=alloc_id(app);
    let stamp=time_ns();
    let root=str(app.txt(app.projects[pi].path));
    for i in p.count {
        // Do not publish prompt text in a Git ref, directory name or argv.
        let branch=str("kgame/task-",stamp,"-",i+1);
        let dest=tree_destination(root,branch);
        app.checkouts.push(Checkout {
            id:alloc_id(app),group:group,parent:p.owner,source:p.worktree,project:p.project,
            base:p.base,branch:app.put_txt(branch),path:app.put_txt(dest),prompt:app.put_txt(task_line(p,i)),
            backend:p.backend,model:p.model,endpoint:p.endpoint,permission:p.permission,project_owned:p.studio && p.owner== -1,..
        });
    }
    task_batch_note(app,p,group,now);
    if p.studio { return true; }
    app.task_preview=TaskPreview {..};
    app.active_editor_id=ED_COMPOSER;
    editor_set(ED_COMPOSER,"");
    true
}

fn checkout_current(app:AppState&,job:Checkout) -> bool {
    let wi=find_worktree_idx(app,job.source);
    let pi=find_project_idx(app,job.project);
    if wi<0 || pi<0 || !app.projects[pi].is_git || app.worktrees[wi].project_id!=job.project ||
       job.backend<0 || job.backend>=BACKEND_COUNT || job.permission==PermissionMode.PlanOnly ||
       !backend_is_ready(app,job.backend) || task_endpoint(app,job.backend)!=app.txt(job.endpoint) { return false; }
    // Only a reviewed project pin may run without a parent. Losing a chat
    // must never promote its pending checkout to a project-owned job.
    if job.project_owned {
        return job.parent== -1 && usable_model_id(app,job.backend,app.txt(job.model));
    }
    let si=find_session_idx(app,job.parent);
    if si<0 { return false; }
    let s=app.sessions[si];
    s.worktree_id==job.source && local_permission(s)==job.permission &&
        chat_backend(app,s.id)==job.backend && menu_model(app,s.id,job.backend)==app.txt(job.model)
}
fn checkout_clear_setup(app:AppState&,i:i64) {
    let script=app.checkouts[i].setup;
    for n in script.len { app.arena_bytes[script.start+n]=0; }
    app.checkouts[i].setup=Span {0,0};
}
fn checkout_failed(app:AppState&,i:i64,why:const u8[:]) {
    checkout_clear_setup(app,i);
    app.checkouts[i].phase=CheckoutPhase.Failed;
    app.checkouts[i].reason=app.put_txt(why);
}
fn begin_checkout(app:AppState&,i:i64,now:i64) {
    let j=app.checkouts[i];
    let pi=find_project_idx(app,j.project);
    let zh=app.zh_locale;
    if pi<0 || !checkout_current(app,j) {
        checkout_failed(app,i,tr(zh,"任务配置已变更，未启动","Task configuration changed. Not started."));
        return;
    }
    let path=app.txt(j.path);
    let parent=path_dirname(path);
    if stat_kind(path,false)!=0 || !make_dir(parent) || stat_kind(parent,false)!=2 {
        checkout_failed(app,i,tr(zh,"无法创建独立目录","Cannot create an isolated folder"));
        return;
    }
    var argv:u8[>..]=[];
    for arg in ["/usr/bin/git","worktree","add","--quiet","-b",app.txt(j.branch),"--",path,app.txt(j.base)] { argv_push(argv,arg); }
    argv_finish(argv);
    let pid=proc_spawn_ex(argv,app.txt(app.projects[pi].path),"",true,"",true,true);
    if pid<0 { checkout_failed(app,i,tr(zh,"无法启动 Git","Cannot start Git")); return; }
    app.checkouts[i].phase=CheckoutPhase.Creating;
    app.checkouts[i].pid=pid;
    app.checkouts[i].started=now;
}
fn finish_checkout(app:AppState&,i:i64,now:i64) {
    let job=app.checkouts[i];
    let zh=app.zh_locale;
    var dir:u8[>..]=[];
    var branch:u8[>..]=[];
    if stat_kind(app.txt(job.path),false)!=2 || !realpath(app.txt(job.path),dir) ||
       !git_branch_for_dir(dir,branch) || branch!=app.txt(job.branch) || checkout_head(dir)!=app.txt(job.base) {
        checkout_failed(app,i,tr(zh,"无法核对工作树和起始提交","Cannot verify the checkout and its base"));
        return;
    }
    let id=alloc_id(app);
    app.worktrees.push(WorktreeInfo {id:id,project_id:job.project,name:job.branch,branch:job.branch,path:app.put_txt(dir),..});
    app.checkouts[i].target=id;
    // Let Git finish an already-started checkout on cancellation. Never
    // remove a checkout behind the user's back, even after a launch error.
    if job.cancel { app.checkouts[i].phase=CheckoutPhase.Cancelled; return; }
    if !checkout_current(app,job) {
        checkout_failed(app,i,tr(zh,"任务配置已变更，未发送","Task settings changed. Not sent."));
        return;
    }
    // Copying files and running setup commands are part of starting the
    // task. A cancelled or stale checkout keeps only what Git created.
    let pi=find_project_idx(app,job.project);
    var setup_log:u8[>..]=[];
    var commands:u8[>..]=[];
    if pi<0 || !worktree_prepare_hooks(app.txt(app.projects[pi].path),dir,setup_log,commands,true) {
        checkout_failed(app,i,tr(zh,"工作树初始化失败，任务未发送","Worktree setup failed. Task not sent."));
        return;
    }
    app.checkouts[i].setup=app.put_txt(commands);
    checkout_next_setup(app,i,now);
}

fn checkout_next_setup(app:AppState&,i:i64,now:i64) {
    let job=app.checkouts[i];
    let zh=app.zh_locale;
    let wi=find_worktree_idx(app,job.target);
    if wi<0 || app.worktrees[wi].project_id!=job.project || !checkout_current(app,job) {
        checkout_failed(app,i,tr(zh,"任务配置已变更，未发送","Task settings changed. Not sent."));
        return;
    }
    let dir=str(app.txt(app.worktrees[wi].path));
    var actual:u8[>..]=[];
    if stat_kind(dir,false)!=2 || !realpath(app.txt(job.path),actual) || dir!=actual {
        checkout_failed(app,i,tr(zh,"工作树路径已变更，未发送","Worktree path changed. Task not sent."));
        return;
    }
    if job.setup_at<job.setup.len {
        let commands=app.txt(job.setup);
        var end=job.setup_at;
        while end<commands.len && commands[end]!=0 { end++; }
        var argv:u8[>..]=[];
        argv_push(argv,"/bin/sh");
        argv_push(argv,"-c");
        argv_push(argv,commands[job.setup_at..end]);
        argv_finish(argv);
        let pid=proc_spawn_ex(argv,dir,"",true,"",true,true);
        if pid<0 {
            checkout_failed(app,i,tr(zh,"无法启动初始化命令，任务未发送","Cannot start setup command. Task not sent."));
            return;
        }
        app.checkouts[i].phase=CheckoutPhase.SettingUp;
        app.checkouts[i].setup_at=end+1;
        app.checkouts[i].setup_step++;
        app.checkouts[i].pid=pid;
        app.checkouts[i].started=now;
        app.checkouts[i].out_done=false;
        app.checkouts[i].err_done=false;
        return;
    }
    checkout_clear_setup(app,i);
    let p=TaskPreview {owner:job.parent,worktree:job.target,backend:job.backend,model:job.model,endpoint:job.endpoint,permission:job.permission,studio:job.project_owned,..};
    let prompt=str(app.txt(job.prompt));
    if !launch_task(app,p,job.group,prompt,dir,now) {
        checkout_failed(app,i,tr(zh,"工作树已保留，任务未启动","Checkout kept. Task not started."));
        return;
    }
    app.checkouts[i].phase=CheckoutPhase.Started;
}

// A hook can close both streams before exiting. Only a process-exit event
// permits a blocking reap. Discard output so logs or tokens never enter chat.
fn poll_checkout_setup(app:AppState&,i:i64,now:i64) -> bool {
    let job=app.checkouts[i];
    let pid=job.pid;
    let timeout=now-job.started>=30000;
    if job.cancel || timeout { let _=proc_kill(pid,9); }
    var discard:u8[>..]=[];
    for _ in 0..4 {
        let flags=proc_poll(pid,0);
        if flags<0 {
            let _=proc_kill(pid,9);
            proc_close(pid);
            app.checkouts[i].pid= -1;
            checkout_failed(app,i,tr(app.zh_locale,"初始化进程异常，任务未发送","Setup process failed. Task not sent."));
            return true;
        }
        if (flags&4)!=0 {
            let code=proc_wait(pid);
            proc_close(pid);
            app.checkouts[i].pid= -1;
            if job.cancel {
                checkout_clear_setup(app,i);
                app.checkouts[i].phase=CheckoutPhase.Cancelled;
            } else if timeout {
                checkout_failed(app,i,tr(app.zh_locale,"初始化超时，任务未发送","Setup timed out. Task not sent."));
            } else if code!=0 {
                let why=if app.zh_locale { str("第 ",job.setup_step," 条初始化命令失败（",code,"），任务未发送") }
                    else { str("Setup command ",job.setup_step," failed (exit ",code,"). Task not sent.") };
                checkout_failed(app,i,why);
            } else { checkout_next_setup(app,i,now); }
            return true;
        }
        if flags==0 { break; }
        if !app.checkouts[i].out_done && (flags&1)!=0 {
            app.checkouts[i].out_done=proc_read_out(pid,discard,65536)<=0;
            discard.clear();
        }
        if !app.checkouts[i].err_done && (flags&2)!=0 {
            app.checkouts[i].err_done=proc_read_err(pid,discard,65536)<=0;
            discard.clear();
        }
    }
    false
}
fn poll_checkout(app:AppState&,i:i64,now:i64) -> bool {
    let pid=app.checkouts[i].pid;
    if pid<0 { return false; }
    if app.checkouts[i].phase==CheckoutPhase.SettingUp { return poll_checkout_setup(app,i,now); }
    let timeout=now-app.checkouts[i].started>120000;
    if timeout { let _=proc_kill(pid,15); }
    for _ in 0..4 {
        let flags=proc_poll(pid,0);
        if flags<=0 { break; }
        if !app.checkouts[i].out_done && (flags & 1)!=0 {
            var out:u8[>..]=[];
            if proc_read_out(pid,out,16384)<=0 { app.checkouts[i].out_done=true; }
        }
        if !app.checkouts[i].err_done && (flags & 2)!=0 {
            var err:u8[>..]=[];
            if proc_read_err(pid,err,16384)<=0 { app.checkouts[i].err_done=true; }
            else if app.checkouts[i].reason.len==0 && kgpui::valid_utf8(err) {
                let line=trim_slice(err);
                app.checkouts[i].reason=app.put_txt(line[..utf8_limit(line,240)]);
            }
        }
        if app.checkouts[i].out_done && app.checkouts[i].err_done { break; }
    }
    if !app.checkouts[i].out_done || !app.checkouts[i].err_done { return false; }
    let code=proc_wait(pid);
    proc_close(pid);
    app.checkouts[i].pid= -1;
    if code==0 && !timeout { finish_checkout(app,i,now); }
    else if app.checkouts[i].reason.len==0 {
        checkout_failed(app,i,tr(app.zh_locale,"Git 未能创建工作树","Git could not create the worktree"));
    } else { app.checkouts[i].phase=CheckoutPhase.Failed; }
    true
}

// Serialize Git writers and setup, including transitions between commands.
// Model execution does not occupy this queue.
fn poll_checkouts(app:AppState&,now:i64) -> bool {
    var changed=false;
    for i in app.checkouts.len {
        if app.checkouts[i].pid<0 { continue; }
        if !poll_checkout(app,i,now) { return false; }
        if app.checkouts[i].pid>=0 { return true; }
        changed=true;
    }
    for i in app.checkouts.len {
        if app.checkouts[i].phase!=CheckoutPhase.Queued { continue; }
        begin_checkout(app,i,now);
        return true;
    }
    changed
}
fn stop_checkouts(app:AppState&) {
    for i in app.checkouts.len {
        let j=app.checkouts[i];
        if j.pid>=0 {
            let _=proc_kill(j.pid,if j.phase==CheckoutPhase.SettingUp { 9 } else { 15 });
            let _=proc_wait(j.pid);
            proc_close(j.pid);
        }
        checkout_clear_setup(app,i);
    }
    app.checkouts.clear();
}
fn checkout_action(app:AppState&,act:i64,now:i64) -> bool {
    let cancel=act<ACT_RECOVER_CHECKOUT;
    let id=act-(if cancel { ACT_CANCEL_CHECKOUT } else { ACT_RECOVER_CHECKOUT });
    for i in app.checkouts.len {
        let j=app.checkouts[i];
        if j.id!=id { continue; }
        if !desktop_surface_open(app) || app.active_worktree_id!=j.source { return false; }
        if cancel {
            if !checkout_pending(j) || j.cancel { return false; }
            app.checkouts[i].cancel=true;
            if j.pid<0 { app.checkouts[i].phase=CheckoutPhase.Cancelled; }
            return true;
        }
        if (j.phase!=CheckoutPhase.Cancelled && j.phase!=CheckoutPhase.Failed) ||
           ed_composer.composing || task_review_open(app,j.parent) || talk_input_locked() { return false; }
        let si=find_session_idx(app,j.parent);
        if si<0 { return false; }
        if session_running(app,j.parent) {
            show_toast(app,tr(app.zh_locale,"请在当前回复结束后恢复任务","Wait for this turn to finish before restoring the task"),false,now);
            return true;
        }
        if attachment_count(app,j.parent)>0 {
            show_toast(app,tr(app.zh_locale,"请先发送或移除当前附件","Send or remove current attachments first"),false,now);
            return true;
        }
        if model_owner(app)!=j.parent {
            for tab in app.tabs {
                if tab.worktree_id==j.source && tab.kind==PaneKind.Chat && tab.session_id==j.parent &&
                   active_tab_id_for_group(app,tab.group)==tab.id {
                    let _=select_tab(app,tab.id,now);
                    break;
                }
            }
        }
        if model_owner(app)!=j.parent || app.composer_session!=j.parent { return false; }
        if ed_composer.text.len>0 && !app.sessions[si].multitask {
            show_toast(app,tr(app.zh_locale,"请先处理当前聊天草稿","Finish the current draft first"),false,now);
            return true;
        }
        let old=str(ed_composer.text);
        let pos=max(0,ed_composer.boundaries.len-1);
        let _=ed_composer.select_range(pos,pos);
        if !ed_composer.insert_text(str(if old.len>0 && old[old.len-1]!='\n' { "\n" } else { "" },app.txt(j.prompt))) { return false; }
        task_mode(app,si,true,now);
        app.checkouts[i].phase=CheckoutPhase.Recovered;
        return true;
    }
    false
}
