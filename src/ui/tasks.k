namespace kwrok;
import kgpui;
import os;
import std;

let TASK_NEW_RUN:i64=95000904;
let TASK_BAR:i64=95000960;
let TASK_TABS:i64=95000961;
let TASK_LIST:i64=95000962;
let TASK_TAB:i64=95000963; // + 0..3

// Changes belong to one worktree. Chats and parallel runs can span multiple
// worktrees, but a detached session cannot be opened, so never count it.
struct TaskScope {
    active:i64= -1, git:bool=false, stale:bool=false,
    changes:i64=0, chats:i64=0, runs:i64=0,
}
fn task_checkout_visible(app:AppState&,job:Checkout) -> bool {
    // Once the first turn starts, its Kar session is the sole source of
    // truth. A checkout and its child must never appear as two tasks.
    if job.phase==CheckoutPhase.Started { return false; }
    let i=find_session_idx(app,job.parent);
    i>=0 && !app.sessions[i].archived && app.sessions[i].worktree_id==job.source && find_worktree_idx(app,job.source)>=0
}
fn task_page_scope(app:AppState&) -> TaskScope {
    var scope=TaskScope { active:find_worktree_idx(app,app.active_worktree_id), .. };
    if scope.active>=0 {
        let wt=app.worktrees[scope.active];
        let pi=find_project_idx(app,wt.project_id);
        scope.git=pi>=0 && app.projects[pi].is_git && wt.path.len>0;
    }
    if scope.git {
        for df in app.diff_files {
            if df.worktree_id!=app.active_worktree_id { scope.stale=true; break; }
        }
        if !scope.stale { scope.changes=app.diff_files.len; }
    }
    for s in app.sessions {
        if s.archived || find_worktree_idx(app,s.worktree_id)<0 { continue; }
        scope.chats++;
        if s.task_group>=0 { scope.runs++; }
    }
    for job in app.checkouts { if task_checkout_visible(app,job) { scope.runs++; } }
    scope
}

fn task_page_action(app:AppState&,act:i64,now:i64) -> bool {
    if app.top_view!=TopView.Tasks { return false; }
    if act==TASK_RUNS {
        app.task_section=3;
        app.reset_changes_scroll=true;
        return true;
    }
    let scope=task_page_scope(app);
    if scope.active<0 { return false; }
    let zh=app.zh_locale;
    if act==TASK_REFRESH && app.task_section==1 && scope.git {
        if app.diff_annotating_line>=0 {
            show_toast(app,tr(zh,"请先保存或取消当前批注","Save or cancel the current note first"),true,now);
            return true;
        }
        // Use the existing local, non-blocking status + staged/unstaged scan.
        // Keep the previous complete snapshot until the scan succeeds.
        if app.monitor.process>=0 { schedule_git_refresh(app,now); return true; }
        app.refresh_git_at=0;
        if !is_dir(active_worktree_dir(app)) || !start_git_stage(app,0,now) {
            show_toast(app,tr(zh,"无法读取工作树变更","Could not read worktree changes"),true,now);
        }
        return true;
    }
    if act==TASK_NEW_RUN && app.task_section==3 && app.kar_store_dir.len>0 {
        if !is_dir(active_worktree_dir(app)) {
            show_toast(app,tr(zh,"工作树不可用","Worktree unavailable"),true,now);
            return true;
        }
        // Prepare an empty, persisted Kar chat only. The composer still owns
        // review, permission checks and explicit launch of the first turn.
        let before=app.sessions.len;
        let _=new_chat(app,now);
        if app.sessions.len>before { let _=multitask_action(app,ACT_MULTITASK,now); }
        return true;
    }
    false
}

fn task_tabs(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,scope:TaskScope,width:f32) {
    let zh=app.zh_locale;
    let names=[tr(zh,"工作树","Worktrees"),tr(zh,"变更","Changes"),tr(zh,"对话","Chats"),tr(zh,"并行任务","Runs")];
    let counts=[app.worktrees.len,scope.changes,scope.chats,scope.runs];
    let _=ui.container(parent,kgpui::div(TASK_TABS).flex_row().w_full().max_w(460).h(32).p(3).rounded(9)
        .bg(th.bg_surface).accessible(kgpui::Role.TabList),"Task views") { u,bar =>
        for i in names.len {
            let selected=app.task_section==i;
            let action=if i==3 { TASK_RUNS } else { ACT_TASK_SECTION+i };
            let _=u.container(bar,kgpui::div(TASK_TAB+i).flex_row().items_center().justify_center().flex_1()
                .h_full().min_w(0).gap(5).rounded(6).overflow_hidden().hover(th.bg_hover).pressed(th.bg_active)
                .accessible(kgpui::Role.Tab).aria_selected(selected).on_click(action),names[i]) { v,item =>
                let _=v.aria_description(item,str(counts[i]));
                let _=el_nowrap(v,item,names[i],if width<450 { 12 } else { 13 },
                    if selected { th.ink_primary } else { th.ink_muted },if selected { 500 } else { 400 });
                if width>=450 && counts[i]<10000 {
                    let _=el_nowrap(v,item,str(counts[i]),12,th.ink_muted);
                }
            };
        }
    };
    // The shared three-way control clamps its display value at index two.
    // Sample its underlying spring for this four-way control.
    let spring=app.motion.task_pos;
    let pos:f32=if spring.ready && !app.reduced_motion {
        clamp(spring.slide.sample(spring.target,5.236/0.18,app.motion.now_ms).value,0.0,3.0)
    } else { app.task_section };
    paint_reg_segment_pill(TASK_TABS,4,pos,6,th.bg_tab_active,th.border_subtle);
}

fn task_toolbar(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,s:TaskScope,width:f32) {
    let zh=app.zh_locale;
    let sec=app.task_section;
    let _=ui.container(parent,kgpui::div(TASK_BAR).flex_row().w_full().min_w(0).h(34).items_center().gap(6)) { u,bar =>
        if sec==1 && s.active>=0 {
            let wt=app.worktrees[s.active];
            let _=el_icon(u,bar,if s.git { ICON_BRANCH } else { ICON_FOLDER },14,th.ink_muted);
            let name=app.txt(wt.name);
            let branch=app.txt(wt.branch);
            let label=if s.git && branch.len>0 && name!=branch { str(name," / ",branch) } else { str(name) };
            let _=el_label_grow(u,bar,label,13,th.ink_secondary);
            if s.git {
                if !s.stale { change_pager(u,bar,app,th); }
                if s.changes>0 { let _=el_icon_btn(u,bar,ICON_DIFF,th,REVIEW_ALL,false,28,15,"Review all changes"); }
                let _=el_icon_btn(u,bar,ICON_REFRESH,th,TASK_REFRESH,false,28,15,"Refresh Changes",TASK_REFRESH);
            }
            return;
        }
        let headings=[tr(zh,"本地工作树","Local worktrees"),tr(zh,"工作区","Workspace"),
            tr(zh,"已加载的对话","Loaded chats"),tr(zh,"并行任务","Parallel tasks")];
        let counts=[app.worktrees.len,s.changes,s.chats,s.runs];
        let _=el_label_grow(u,bar,str(headings[sec],"  ",counts[sec]),13,th.ink_secondary);
        if sec==0 || s.active<0 {
            let _=el_icon_btn(u,bar,ICON_FOLDER_PLUS,th,ACT_OPEN_FOLDER,false,28,15,"Open Folder");
            var can_create=false;
            for p in app.projects { if p.is_git { can_create=true; break; } }
            if sec==0 && can_create {
                let _=el_icon_btn(u,bar,ICON_PLUS,th,ACT_OPEN_CREATE_MODAL,false,28,15,"Create Worktree");
            }
        } else {
            let run=sec==3;
            let action=if app.kar_store_dir.len==0 { 0 } else if run { TASK_NEW_RUN } else { ACT_NEW_KAR_SESSION };
            let ax=if run { "New Parallel Task" } else { "New Chat" };
            if width<380 { let _=el_icon_btn(u,bar,ICON_PLUS,th,action,false,28,15,ax); }
            else {
                let label=if run { tr(zh,"新建任务","New task") } else { tr(zh,"新建对话","New chat") };
                let _=el_pill_btn(u,bar,label,ICON_PLUS,th,action,false,false,28,ax);
            }
        }
    };
}

fn task_empty(ui:kgpui::Elements&,parent:i64,th:Theme,icon:i64,title:const u8[:],detail:const u8[:]) {
    let _=ui.container(parent,kgpui::div(uid()).flex_col().items_center().w_full().min_w(0).px(12).py(32).gap(8)
        .accessible(kgpui::Role.Status),title) { u,box =>
        let _=el_icon(u,box,icon,22,th.ink_muted);
        let _=u.child(box,kgpui::div(uid()).w_full().text_size(15).font_weight(500).line_height(22)
            .text_color(th.ink_primary).text_center().whitespace_normal(),title);
        if detail.len>0 {
            let _=u.child(box,kgpui::div(uid()).w_full().max_w(390).text_size(13).line_height(18)
                .text_color(th.ink_muted).text_center().whitespace_normal(),detail);
        }
    };
}

fn task_list_row(el:kgpui::Element,th:Theme,act:i64) -> kgpui::Element {
    el.flex_row().items_center().w_full().min_w(0).px(10).py(9).gap(9).rounded(8).flex_shrink_0()
        .hover(th.bg_hover).pressed(th.bg_active).on_click(act)
}
fn task_text(ui:kgpui::Elements&,parent:i64,th:Theme,title:const u8[:],detail:const u8[:]) {
    let _=ui.container(parent,kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { u,body =>
        let _=u.child(body,kgpui::div(uid()).w_full().min_w(0).truncate().text_left().text_size(13)
            .line_height(18).font_weight(500).text_color(th.ink_primary),title);
        if detail.len>0 {
            let _=u.child(body,kgpui::div(uid()).w_full().min_w(0).truncate().text_left().text_size(12)
                .line_height(16).text_color(th.ink_muted),detail);
        }
    };
}

fn task_worktrees(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    if app.worktrees.len==0 {
        task_empty(ui,parent,th,ICON_FOLDER,tr(zh,"尚未打开项目","No projects open"),
            tr(zh,"打开本地文件夹或 Git 仓库以查看工作树。","Open a local folder or Git repository to see worktrees."));
        return;
    }
    for wt in app.worktrees {
        let pi=find_project_idx(app,wt.project_id);
        let git=pi>=0 && app.projects[pi].is_git;
        let current=wt.id==app.active_worktree_id;
        let name=app.txt(wt.name);
        let branch=app.txt(wt.branch);
        let title=if git && name!=branch && branch.len>0 { str(name," / ",branch) } else { str(name) };
        let el=task_list_row(ui.keyed(parent,"worktree",wt.id),th,ACT_SELECT_WT_BASE+wt.id);
        let _=ui.container(parent,el,str("Task worktree: ",name)) { u,row =>
            let _=u.aria_description(row,app.txt(wt.path));
            let _=el_icon(u,row,if git { ICON_BRANCH } else { ICON_FOLDER },15,th.ink_muted);
            task_text(u,row,th,title,app.txt(wt.path));
            if git && wt.changed_files>0 {
                let _=el_nowrap(u,row,str(wt.changed_files,tr(zh," 项变更"," changed")),12,th.git_modified);
            }
            if current { let _=el_icon(u,row,ICON_CHECK,14,th.ink_primary); }
            else { let _=el_icon(u,row,ICON_CHEVRON_RIGHT,13,th.ink_faint); }
        };
    }
}

fn task_run_busy(app:AppState&,s:SessionInfo) -> bool {
    if s.task_group<0 || s.task_finished { return false; }
    let i=stream_index(app,s.id);
    i>=0 && app.streams[i].kar_turn==1
}
fn task_run_label(zh:bool,s:SessionInfo,busy:bool) -> const u8[:] {
    if busy { return tr(zh,"运行中","Running"); }
    if !s.task_finished { return tr(zh,"暂无结果","No result"); }
    match s.task_status {
        Ready => tr(zh,"已完成","Done"),
        Idle => tr(zh,"已停止","Stopped"),
        Error => tr(zh,"失败","Failed"),
        NeedsYou => tr(zh,"需要处理","Needs attention"),
        Working => tr(zh,"暂无结果","No result"),
    }
}
fn task_checkout_row(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,job:Checkout) {
    let zh=app.zh_locale;
    let pending=checkout_pending(job);
    let title=app.txt(job.prompt);
    let state=if job.phase==CheckoutPhase.Failed { tr(zh,"工作树任务未启动","Task failed to start") }
        else if job.phase==CheckoutPhase.Cancelled { tr(zh,"已取消","Cancelled") }
        else if job.phase==CheckoutPhase.Recovered { tr(zh,"已放回草稿","Restored to draft") }
        else if job.cancel { tr(zh,"取消中","Cancelling") }
        else if job.phase==CheckoutPhase.Queued { tr(zh,"排队中","Queued") }
        else { tr(zh,"正在创建工作树","Creating worktree") };
    let detail=str(state," · ",app.txt(job.branch));
    let _=ui.container(parent,ui.keyed(parent,"checkout",job.id).flex_row().items_center().w_full().min_w(0).gap(4)) { u,line =>
        let el=task_list_row(u.keyed(line,"parent",job.parent),th,ACT_SELECT_SESS_BASE+job.parent).flex_1();
        let _=u.container(line,el,str("Open task parent: ",title)) { v,row =>
            let _=v.aria_description(row,detail);
            if pending { let _=el_spinner(v,row,14,th.working); }
            else { let _=el_icon(v,row,ICON_BRANCH,15,if job.phase==CheckoutPhase.Failed { th.danger } else { th.ink_muted }); }
            task_text(v,row,th,title,detail);
            let _=el_icon(v,row,ICON_CHEVRON_RIGHT,13,th.ink_faint);
        };
        if pending && !job.cancel && job.source==app.active_worktree_id {
            let _=el_icon_btn(u,line,ICON_STOP,th,ACT_CANCEL_CHECKOUT+job.id,false,28,14,
                str("Cancel checkout: ",title),ACT_CANCEL_CHECKOUT+job.id);
        }
    };
}
fn task_chats(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,scope:TaskScope) {
    let zh=app.zh_locale;
    let runs=app.task_section==3;
    if runs && scope.runs==0 {
        task_empty(ui,parent,th,ICON_TASKS,tr(zh,"暂无任务","No Tasks Yet"),
            tr(zh,"这里显示本次启动后创建的并行任务。在对话中使用 /multitask，确认后才会运行。",
                "This view shows parallel tasks created since launch. Use /multitask in a chat and review before running."));
        return;
    }
    if scope.chats==0 {
        task_empty(ui,parent,th,ICON_MSG_SQUARE,tr(zh,"暂无已加载的对话","No chats loaded"),
            tr(zh,"打开工作树或新建 Kar 对话。","Open a worktree or create a Kar chat."));
        return;
    }
    if runs {
        let _=el_text(ui,parent,tr(zh,"仅显示本次启动后的并行任务及其首次执行结果。",
            "Parallel tasks since launch, showing the first turn’s outcome."),12,th.ink_muted,400,false);
        for job in app.checkouts {
            if task_checkout_visible(app,job) { task_checkout_row(ui,parent,app,th,job); }
        }
    }
    for s in app.sessions {
        if s.archived || (runs && s.task_group<0) { continue; }
        let wi=find_worktree_idx(app,s.worktree_id);
        if wi<0 { continue; }
        let wt=app.worktrees[wi];
        let name=app.txt(s.title);
        let busy=runs && task_run_busy(app,s);
        let status=if !runs { s.status } else if busy { AgentStatus.Working }
            else if s.task_finished { s.task_status } else { AgentStatus.Idle };
        let state=if runs { task_run_label(zh,s,busy) } else if session_running(app,s.id) { tr(zh,"生成中","Generating") }
            else if s.status==AgentStatus.Error { tr(zh,"错误","Error") }
            else if s.status==AgentStatus.NeedsYou { tr(zh,"需要处理","Needs attention") }
            else if s.unread { tr(zh,"未读","Unread") } else { "" };
        let detail=str(app.txt(wt.name)," · ",provider_name(s.provider));
        let _=ui.container(parent,ui.keyed(parent,"session",s.id).flex_row().items_center().w_full().min_w(0).gap(4)) { u,line =>
            let el=task_list_row(u.keyed(line,"chat",s.id),th,ACT_SELECT_SESS_BASE+s.id).flex_1();
            let _=u.container(line,el,str(if runs { "Open task: " } else { "Task chat: " },name)) { v,row =>
                let _=v.aria_description(row,str(detail,"  ",state));
                if busy { let _=el_spinner(v,row,14,th.working); }
                else if state.len>0 { let _=el_status_dot(v,row,status,th); }
                else { let _=el_icon(v,row,if s.task_group>=0 { ICON_TASKS } else { ICON_MSG_SQUARE },15,th.ink_muted); }
                task_text(v,row,th,if name.len>0 { name } else { tr(zh,"新对话","New chat") },detail);
                if state.len>0 { let _=el_nowrap(v,row,state,12,th.ink_secondary); }
                let _=el_icon(v,row,ICON_CHEVRON_RIGHT,13,th.ink_faint);
            };
            if busy {
                let _=el_icon_btn(u,line,ICON_STOP,th,ACT_STOP_TASK_BASE+s.id,false,28,14,str("Stop task: ",name),ACT_STOP_TASK_BASE+s.id);
            }
        };
    }
}

fn task_diff_state(zh:bool,df:DiffFile) -> const u8[:] {
    if df.status_code=='U' || df.index_code=='U' || (df.index_code=='A' && df.status_code=='A' && df.working) ||
        (df.index_code=='D' && df.status_code=='D' && df.working) { return tr(zh,"冲突","Conflict"); }
    if df.status_code=='?' { return tr(zh,"未跟踪","Untracked"); }
    if df.staged && df.working { return tr(zh,"部分暂存","Partially staged"); }
    if df.staged { return tr(zh,"已暂存","Staged"); }
    if df.status_code=='D' { return tr(zh,"已删除","Deleted"); }
    if df.status_code=='A' { return tr(zh,"已添加","Added"); }
    tr(zh,"未暂存","Unstaged")
}
fn task_changes(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,scope:TaskScope) {
    let zh=app.zh_locale;
    if scope.active<0 || !scope.git {
        let title=if scope.active<0 { tr(zh,"尚未选择工作树","No worktree selected") }
            else { tr(zh,"此文件夹不是 Git 仓库","Not a Git repository") };
        task_empty(ui,parent,th,ICON_FOLDER,title,tr(zh,"打开 Git 仓库后可查看本地变更。","Open a Git repository to see local changes."));
        return;
    }
    if scope.changes==0 {
        let title=if scope.stale { tr(zh,"工作树已切换","Worktree changed") } else { tr(zh,"暂无可显示的变更","No changes to display") };
        task_empty(ui,parent,th,ICON_DIFF,title,tr(zh,"刷新以查看当前工作树的 Git 状态。","Refresh to check this worktree’s Git status."));
        return;
    }
    let start=clamp(app.changes_page,0,(scope.changes-1)/CHANGE_PAGE_SIZE)*CHANGE_PAGE_SIZE;
    for i in start..min(start+CHANGE_PAGE_SIZE,scope.changes) {
        let df=app.diff_files[i];
        let path=app.txt(df.path);
        let state=task_diff_state(zh,df);
        let ink=if df.status_code=='?' { th.git_untracked } else if df.status_code=='D' { th.git_deleted }
            else if df.status_code=='A' { th.git_added } else { th.git_modified };
        // A background status refresh may reorder rows between down and up.
        let el=task_list_row(ui.keyed(parent,path,df.worktree_id),th,ACT_DIFF_FILE_BASE+i);
        let _=ui.container(parent,el,str("Task diff: ",path)) { u,row =>
            let _=u.aria_description(row,state);
            let _=el_icon(u,row,ICON_DIFF,14,ink);
            task_text(u,row,th,path,state);
            if df.additions>0 { let _=el_nowrap(u,row,str("+",df.additions),12,th.git_added); }
            if df.deletions>0 { let _=el_nowrap(u,row,str("−",df.deletions),12,th.git_deleted); }
            let _=el_icon(u,row,ICON_CHEVRON_RIGHT,13,th.ink_faint);
        };
    }
}
