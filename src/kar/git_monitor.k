namespace kwrok;
import os;
import std;
import math;
import dictionary;

// Run read-only refreshes in small nonblocking batches. Keep the last complete
// inspector visible until status and both sets of counts belong to one scan.
struct GitMonitor {
    owner: i64 = -1,
    stage: i64 = 0,
    process: i64 = -1,
    start: i64 = 0,
    stdout_done: bool = false,
    stderr_done: bool = false,
    previous: Span,
}

fn cancel_git_monitor(app: AppState&) {
    if app.monitor.process>=0 {
        let _ = proc_kill(app.monitor.process,9);
        let _ = proc_wait(app.monitor.process);
        proc_close(app.monitor.process);
    }
    app.monitor = GitMonitor { .. };
    app.monitor_status.clear();
    app.monitor_work.clear();
    app.monitor_index.clear();
    app.monitor_patch.clear();
    app.refresh_git_at = 0;
}

fn schedule_git_refresh(app: AppState&, now: i64) {
    let pi = find_project_idx(app,app.active_project_id);
    if pi<0 || !app.projects[pi].is_git { return; }
    if app.refresh_git_at==0 { app.refresh_git_at=now+400; }
}

fn start_git_stage(app: AppState&, stage: i64, now: i64) -> bool {
    var args: u8[>..] = [];
    for arg in ["/usr/bin/git","--no-optional-locks","--literal-pathspecs"] { argv_push(args,arg); }
    if stage==0 {
        for arg in ["status","--porcelain=v1","-z","--no-renames","-uall","--","."] { argv_push(args,arg); }
    } else if stage<3 {
        argv_push(args,"diff");
        if stage==2 { argv_push(args,"--cached"); }
        for arg in ["--no-renames","--numstat","-z","--relative","--","."] { argv_push(args,arg); }
    } else {
        argv_push(args,"diff");
        if stage==3 { argv_push(args,"--cached"); }
        for arg in ["--no-color","--no-renames","--no-ext-diff","--no-textconv","-U3","--"] { argv_push(args,arg); }
        argv_push(args,app.txt(app.monitor.previous));
    }
    argv_finish(args);
    let pid = proc_spawn_ex(args,active_worktree_dir(app),"",true,"",true,true);
    if pid<0 { cancel_git_monitor(app); return false; }
    app.monitor.owner=app.active_worktree_id;
    app.monitor.process=pid;
    app.monitor.stage=stage;
    app.monitor.start=now;
    app.monitor.stdout_done=false;
    app.monitor.stderr_done=false;
    true
}

fn visible_diff(app: AppState&) -> bool {
    if app.top_view!=TopView.Workspace { return false; }
    if app.apps_panel_open && app.apps_tab==AppsTab.Changes { return true; }
    let split=compute_effective_layout(app);
    for g in 0..PANE_LIMIT {
        if !group_visible(split,g) { continue; }
        let idx=find_tab_idx(app,active_tab_id_for_group(app,g));
        if idx>=0 && app.tabs[idx].kind==PaneKind.Diff { return true; }
    }
    false
}

fn poll_git_refresh(app: AppState&, now: i64) -> bool {
    if app.monitor.process<0 {
        if app.refresh_git_at<=0 || now<app.refresh_git_at || app.diff_annotating_line>=0 { return false; }
        app.refresh_git_at=0;
        let _ = start_git_stage(app,0,now);
        return false;
    }
    if app.monitor.owner!=app.active_worktree_id || now-app.monitor.start>12000 {
        cancel_git_monitor(app);
        return false;
    }
    let pid=app.monitor.process;
    let stage=app.monitor.stage;
    for _ in 0..4 {
        let status = proc_poll(pid,0);
        if status<0 { break; }
        if status==0 { return false; }
        if !app.monitor.stdout_done && (status & 1)!=0 {
            var chunk: u8[>..] = [];
            let n = proc_read_out(pid,chunk,65536);
            if n<=0 { app.monitor.stdout_done=true; }
            else if stage==0 { app.monitor_status.append(chunk); }
            else if stage==1 { app.monitor_work.append(chunk); }
            else if stage==2 { app.monitor_index.append(chunk); }
            else { app.monitor_patch.append(chunk); }
        }
        if !app.monitor.stderr_done && (status & 2)!=0 {
            var err: u8[>..] = [];
            if proc_read_err(pid,err,8192)<=0 { app.monitor.stderr_done=true; }
        }
        if app.monitor.stdout_done && app.monitor.stderr_done { break; }
    }
    if !app.monitor.stdout_done || !app.monitor.stderr_done { return false; }
    let code=proc_wait(pid);
    proc_close(pid);
    app.monitor.process=-1;
    if code!=0 || app.diff_annotating_line>=0 {
        cancel_git_monitor(app);
        if app.diff_annotating_line>=0 { schedule_git_refresh(app,now); }
        return false;
    }
    if stage<2 { let _ = start_git_stage(app,stage+1,now); return false; }
    if stage==2 {
        let old_page=app.changes_page;
        let work = str(app.monitor_work);
        let staged = str(app.monitor_index);
        apply_git_status(app,app.monitor_status,work,staged);
        app.changes_page=clamp(old_page,0,max(0,app.diff_files.len-1)/CHANGE_PAGE_SIZE);
        if app.review.all {
            begin_review(app,app.active_diff_file);
        } else if app.diff_files.len>0 && visible_diff(app) {
            let f=app.diff_files[app.active_diff_file];
            app.monitor.previous=f.path;
            let _ = start_git_stage(app,if f.staged { 3 } else { 4 },now);
            return true;
        }
    } else if !app.review.all && app.active_diff_file>=0 && app.active_diff_file<app.diff_files.len &&
              str_eq(app.txt(app.diff_files[app.active_diff_file].path),app.txt(app.monitor.previous)) {
        let f=app.diff_files[app.active_diff_file];
        if stage==3 || !f.staged { reset_review_rows(app); }
        else if app.parts.len>1 { cancel_git_monitor(app); return false; }
        add_review_part(app,active_worktree_dir(app),app.active_diff_file,stage==3,app.monitor_patch);
        if stage==3 && f.working {
            app.monitor_patch.clear();
            let _=start_git_stage(app,4,now);
            return true;
        }
    }
    let pending = app.refresh_git_at;
    cancel_git_monitor(app);
    app.refresh_git_at=pending;
    true
}
