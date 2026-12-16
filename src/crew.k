namespace kgame;
import std;
import dictionary;

// The board borrows arena spans. A missing sid disables navigation, even
// for a persisted worker whose original numeric session id has been reused.
enum CrewState {
    Queued, Running, Approval, NeedsYou, Failed, Cancelled, Stopped, Done,
    Creating, SettingUp, Cancelling, Restored, Removed, Paused, BudgetLimited
}
struct CrewItem {
    id:i64= -1, sid:i64= -1, tree:i64= -1, group:i64= -1,
    worker:bool=false, checkout:bool=false,
    lane:i64=0, state:CrewState=CrewState.Queued,
    title:Span, role:Span, model:Span, objective:Span, detail:Span, branch:Span,
    provider:ProviderKind=ProviderKind.Anthropic,
}

fn crew_key(item:CrewItem) -> i64 {
    if item.group<=0 { return -1; }
    // A restored orchestration and an in-memory task batch have separate
    // identities even when their source ids happen to be equal.
    if item.group>4611686018427387903 { return item.group; }
    item.group*2+(if item.worker { 1 } else { 0 })
}

fn crew_status(item:CrewItem,zh:bool) -> const u8[:] {
    match item.state {
        Queued => tr(zh,"排队中","Queued"),
        Running => tr(zh,"进行中","Running"),
        Approval => tr(zh,"等待审批","Awaiting approval"),
        NeedsYou => tr(zh,"需要处理","Needs attention"),
        Failed => tr(zh,"失败","Failed"),
        Cancelled => tr(zh,"已取消","Cancelled"),
        Stopped => tr(zh,"已停止","Stopped"),
        Done => tr(zh,"已完成","Completed"),
        Creating => tr(zh,"正在创建工作树","Creating worktree"),
        SettingUp => tr(zh,"正在初始化工作树","Setting up worktree"),
        Cancelling => tr(zh,"正在取消","Cancelling"),
        Restored => tr(zh,"已放回草稿","Restored to draft"),
        Removed => tr(zh,"已移除","Removed"),
        Paused => tr(zh,"已暂停","Paused"),
        BudgetLimited => tr(zh,"已达预算上限","Budget reached"),
    }
}

// Examine only a bounded prefix of a visible label or answer. Returning a
// subslice also avoids retaining a second copy of a long conversation.
fn crew_line(app:AppState&,span:Span) -> Span {
    let text=app.txt(span);
    let limit=utf8_limit(text,168);
    var start=0;
    while start<limit && text[start]<=32 { start++; }
    var end=start;
    while end<limit && text[end]>=32 && text[end]!=127 { end++; }
    while end>start && text[end-1]==32 { end--; }
    if start==end { return arena_empty(); }
    Span {span.start+start,end-start}
}

fn crew_tool(app:AppState&,m:ChatMsg) -> Span {
    // Only the collapsed public filename or a known tool identifier is safe.
    // Never copy arguments, private paths, command output or provider events.
    let name=app.txt(m.tool_subject);
    if name.len>0 && name.len<=255 && name!="." && name!=".." {
        var safe=true;
        for c in name {
            if c>=128 || (c>='0' && c<='9') || (c>='a' && c<='z') || (c>='A' && c<='Z') ||
               c=='_' || c=='-' || c=='.' || c==' ' || c=='(' || c==')' { continue; }
            safe=false;
            break;
        }
        if safe { return m.tool_subject; }
    }
    let title=app.txt(m.title);
    if title=="read_file" || title=="create_file" || title=="write_file" || title=="edit_file" ||
       title=="search" || title=="list_files" || title=="command" || title=="git_status" ||
       title=="git_diff" || title=="grep_search" || title=="load_skill" || title=="mcp" ||
       title=="browser_inspect" || title=="orchestrate_task" { return m.title; }
    arena_empty()
}

struct CrewChat {
    wi:i64= -1, worker:i64= -1,
    busy:bool=false, approval:bool=false, failed:bool=false, stopped:bool=false,
    sent:bool=false, answer:Span, tool:Span, prompt:Span,
}

fn crew_message(app:AppState&,chat:CrewChat&,m:ChatMsg) {
    if m.kind==MsgKind.UserPrompt {
        // Keep attachment notes, shell input and canvas instructions out of
        // board summaries. The chat's public title remains available.
        let text=app.txt(m.body);
        chat.sent=text.len>0 || m.attachment_total>0;
        chat.prompt=if m.attachment_caption.len>0 { m.attachment_caption }
            else if m.attachment_total<=0 && text.len>0 && text[0]!='/' && canvas_end(text)<0 { m.body }
            else { arena_empty() };
        chat.approval=false;
        chat.answer=arena_empty();
        chat.tool=arena_empty();
        chat.failed=app.txt(m.timestamp)=="error";
        chat.stopped=app.txt(m.timestamp)=="stopped";
    } else if m.kind==MsgKind.ToolApproval {
        chat.approval=m.approval_state==0;
    } else if m.kind==MsgKind.ToolRow {
        let tool=crew_tool(app,m);
        if tool.len>0 { chat.tool=tool; }
    } else if m.kind==MsgKind.AssistantText {
        let status=app.txt(m.timestamp);
        chat.stopped=status=="stopped";
        chat.failed=status=="error";
        if !m.canvas && m.body.len>0 { chat.answer=m.body; }
    }
}

fn crew_result(st:AgentStatus) -> CrewState {
    match st {
        Working => CrewState.Running,
        NeedsYou => CrewState.NeedsYou,
        Idle => CrewState.Stopped,
        Error => CrewState.Failed,
        Ready => CrewState.Done,
    }
}

fn crew_chat_state(s:SessionInfo,chat:CrewChat) -> CrewState {
    if s.task_group>0 && s.task_finished { return crew_result(s.task_status); }
    if chat.approval { return CrewState.Approval; }
    if s.goal.status==GoalStatus.BudgetLimited { return CrewState.BudgetLimited; }
    if s.status==AgentStatus.NeedsYou { return CrewState.NeedsYou; }
    if chat.busy || s.status==AgentStatus.Working { return CrewState.Running; }
    if s.status!=AgentStatus.Ready { return crew_result(s.status); }
    if chat.stopped { return CrewState.Stopped; }
    if chat.failed { return CrewState.Failed; }
    if s.goal.status==GoalStatus.Paused { return CrewState.Paused; }
    if s.goal.status==GoalStatus.Active || (s.goal.status!=GoalStatus.Complete &&
       s.kar_turns==0 && s.worked_secs==0 && chat.answer.len==0) { return CrewState.Queued; }
    CrewState.Done
}

fn crew_worker_state(phase:OrchPhase,s:SessionInfo,chat:CrewChat) -> CrewState {
    // The recorded worker outcome belongs to the original delegated turn.
    // A later conversation in its chat must not reopen or rewrite the task.
    if phase==OrchPhase.Completed { return CrewState.Done; }
    if phase==OrchPhase.Failed { return CrewState.Failed; }
    if phase==OrchPhase.Cancelled { return CrewState.Cancelled; }
    if s.task_finished {
        if s.task_status==AgentStatus.Idle { return CrewState.Cancelled; }
        return crew_result(s.task_status);
    }
    if chat.approval { return CrewState.Approval; }
    if s.status==AgentStatus.NeedsYou { return CrewState.NeedsYou; }
    if chat.busy || s.status==AgentStatus.Working || phase==OrchPhase.Running { return CrewState.Running; }
    CrewState.Queued
}

fn crew_checkout_state(job:Checkout) -> CrewState {
    if job.cancel && checkout_pending(job) { return CrewState.Cancelling; }
    match job.phase {
        Queued => CrewState.Queued,
        Creating => CrewState.Creating,
        SettingUp => CrewState.SettingUp,
        Cancelled => CrewState.Cancelled,
        Failed => CrewState.Failed,
        Recovered => CrewState.Restored,
        Started => CrewState.Removed,
    }
}

fn crew_add(app:AppState&,out:CrewItem[>..<]&,entry:CrewItem) {
    var item=entry;
    let state=item.state;
    item.lane=if state==CrewState.Done { 2 }
        else if state==CrewState.Running || state==CrewState.Creating || state==CrewState.SettingUp { 1 } else { 0 };
    item.title=crew_line(app,item.title);
    item.role=crew_line(app,item.role);
    item.model=crew_line(app,item.model);
    item.branch=crew_line(app,item.branch);
    item.detail=crew_line(app,item.detail);
    item.objective=crew_line(app,item.objective);
    if item.title.len==0 { item.title=if item.objective.len>0 { item.objective } else { item.role }; }
    out.push(item);
}

fn crew_collect(app:AppState&,out:CrewItem[>..<]&) {
    out.clear();
    var project=app.active_project_id;
    if project<=0 {
        let wi=find_worktree_idx(app,app.active_worktree_id);
        if wi<0 { return; }
        project=app.worktrees[wi].project_id;
    }
    if project<=0 { return; }
    var trees=dictionary<i64,i64> {..};
    var runs=dictionary<i64,i64> {..};
    for i in app.worktrees.len {
        if app.worktrees[i].project_id==project { let _=trees.insert(app.worktrees[i].id,i); }
    }
    for i in app.orch_runs.len {
        let run=app.orch_runs[i];
        if run.id>0 && run.project_id==project { let _=runs.insert(run.id,i); }
    }
    var chats:CrewChat[>..<]=[];
    chats.resize(app.sessions.len,CrewChat {..});
    var sessions=dictionary<i64,i64> {..};
    var identities=dictionary<const u8[:],i64> {..};
    var launched=dictionary<i64,i64> {..};
    for i in app.sessions.len {
        let s=app.sessions[i];
        let wi=trees.get(s.worktree_id);
        guard wi else { continue; }
        if s.id<=0 { continue; }
        chats[i].wi=wi;
        let _=sessions.insert(s.id,i);
        let cid=app.txt(s.kar_chat_id);
        if cid.len>0 { let _=identities.insert(cid,i); }
        if s.task_group>0 { let _=launched.insert(s.worktree_id,s.task_group); }
    }
    // Resolve saved identities before looking at activity, since restored
    // chats may have a different numeric id and no in-memory task_group.
    var bindings:i64[>..<]=[];
    bindings.resize(app.orch_workers.len,-1);
    var seen=dictionary<i64,i64> {..};
    for i in app.orch_workers.len {
        let w=app.orch_workers[i];
        if !runs.get(w.run_id) || (w.id>0 && seen.get(w.id)) { continue; }
        if w.id>0 { let _=seen.insert(w.id,i); }
        bindings[i]= -2; // Detached worker. The summary is still valid.
        let cid=app.txt(w.kar_chat_id);
        let found=if cid.len>0 { identities.get(cid) } else { sessions.get(w.session_id) };
        guard found else { continue; }
        let s=app.sessions[found];
        let tree=app.worktrees[chats[found].wi];
        if cid.len==0 && (s.task_group!=w.run_id || w.worktree_id!=tree.id) { continue; }
        if s.task_group>0 && s.task_group!=w.run_id { continue; }
        if w.worktree_path.len>0 && app.txt(w.worktree_path)!=app.txt(tree.path) { continue; }
        if s.archived || chats[found].worker>=0 { bindings[i]= -1; continue; }
        bindings[i]=found;
        chats[found].worker=i;
    }
    for i in app.messages.len {
        let found=sessions.get(app.messages[i].session_id);
        guard found else { continue; }
        if app.sessions[found].archived { continue; }
        if (app.sessions[found].task_group>0 || chats[found].worker>=0) && app.messages[i].kar_turn>1 { continue; }
        crew_message(app,chats[found],app.messages[i]);
    }
    for i in app.streams.len {
        let found=sessions.get(app.streams[i].session_id);
        guard found else { continue; }
        if app.streams[i].chat_id.len>0 && app.txt(app.streams[i].chat_id)!=app.txt(app.sessions[found].kar_chat_id) { continue; }
        chats[found].busy=true;
    }
    for agent in app.agent_loops {
        if !agent.active { continue; }
        let found=sessions.get(agent.session_id);
        guard found else { continue; }
        if agent.chat_id.len>0 && app.txt(agent.chat_id)!=app.txt(app.sessions[found].kar_chat_id) { continue; }
        chats[found].busy=true;
        if agent.waiting_approval { chats[found].approval=true; }
    }

    var entries:CrewItem[>..<]=[];
    for i in app.orch_workers.len {
        let si=bindings[i];
        if si== -1 { continue; }
        let w=app.orch_workers[i];
        let ri=runs.get(w.run_id);
        guard ri else { continue; }
        let s=if si>=0 { app.sessions[si] } else { SessionInfo {id: -1,worktree_id: -1,..} };
        let chat=if si>=0 { chats[si] } else { CrewChat {..} };
        let state=crew_worker_state(w.phase,s,chat);
        let detail=if state==CrewState.Done { if w.summary.len>0 { w.summary } else { chat.answer } } else { arena_empty() };
        crew_add(app,entries,CrewItem {id:w.id,sid:s.id,tree:s.worktree_id,group:w.run_id,worker:true,state:state,
            title:w.prompt,role:w.role,model:w.model,objective:app.orch_runs[ri].objective,
            detail:if detail.len>0 { detail } else { chat.tool },branch:w.branch,provider:backend_to_provider(w.backend),..});
    }
    for job in app.checkouts {
        if job.project!=project || job.group<=0 { continue; }
        let match_group=launched.get(job.target);
        if job.phase==CheckoutPhase.Started && match_group && match_group==job.group { continue; }
        crew_add(app,entries,CrewItem {id:job.id,tree:job.target,group:job.group,checkout:true,
            state:crew_checkout_state(job),title:job.prompt,model:job.model,branch:job.branch,provider:backend_to_provider(job.backend),..});
    }
    for j in chats.len {
        let i=chats.len-1-j;
        let chat=chats[i];
        if chat.wi<0 || chat.worker>=0 || app.sessions[i].archived { continue; }
        let s=app.sessions[i];
        if s.task_group<=0 && !chat.busy && !chat.approval && !chat.sent && chat.answer.len==0 &&
           s.kar_turns==0 && s.worked_secs==0 && s.goal.objective.len==0 && s.status!=AgentStatus.Working &&
           s.status!=AgentStatus.Error && s.status!=AgentStatus.NeedsYou { continue; }
        let state=crew_chat_state(s,chat);
        let detail=if state==CrewState.Done && chat.answer.len>0 { chat.answer } else { chat.tool };
        crew_add(app,entries,CrewItem {id:s.id,sid:s.id,tree:s.worktree_id,group:if s.task_group>0 { s.task_group } else { -1 },
            state:state,title:s.title,model:s.model,objective:if s.goal.objective.len>0 { s.goal.objective } else { chat.prompt },
            detail:detail,branch:app.worktrees[chat.wi].branch,provider:s.provider,..});
    }
    // Put actionable approvals ahead of older terminal failures within the
    // attention column. Preserve source order inside each priority class.
    for item in entries { if item.lane==1 { out.push(item); } }
    for item in entries { if item.state==CrewState.Approval { out.push(item); } }
    for item in entries { if item.lane==0 && item.state!=CrewState.Approval { out.push(item); } }
    for item in entries { if item.lane==2 { out.push(item); } }
}
