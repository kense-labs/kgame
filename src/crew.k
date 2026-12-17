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
    project:i64= -1, owner:i64= -1, agent:bool=false, empty:bool=false, followup:bool=false,
    turns:i64=0, tools:i64=0, elapsed_ms:i64= -1, tokens_in:i64=0, tokens_out:i64=0,
    chat_id:Span,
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

// Keep the source kind in an inspector selection. Numeric ids can overlap
// after a saved orchestration is restored alongside a new local session.
fn crew_item_key(item:CrewItem) -> i64 {
    if item.id<=0 || item.id>2305843009213693951 { return -1; }
    item.id*4+(if item.worker { 1 } else if item.checkout { 2 } else { 0 })
}

fn crew_status(item:CrewItem,zh:bool) -> const u8[:] {
    if item.empty { return tr(zh,"暂无活动","No activity"); }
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
       title=="run_shell" || title=="browser_navigate" || title=="browser_inspect" ||
       title=="orchestrate_task" { return m.title; }
    arena_empty()
}

struct CrewChat {
    wi:i64= -1, worker:i64= -1,
    started_ms:i64=0, worked_ms:i64= -1, turns:i64=0, tools:i64=0,
    tokens_in:i64=0, tokens_out:i64=0,
    followup:bool=false, busy:bool=false, approval:bool=false, failed:bool=false, stopped:bool=false,
    sent:bool=false, answer:Span, tool:Span, prompt:Span,
}

// A task board describes the original delegation. Studio panels also follow
// later turns of the same bound chat, including an unsaved live reservation.
// Retain its assignment and counts, never an old approval, error or clock.
fn crew_turn(chat:CrewChat&,turn:i64,task:bool,studio:bool) -> bool {
    if turn>1 && (task || chat.worker>=0) {
        if !studio { chat.turns=max(chat.turns,turn); return false; }
        if turn>chat.turns {
            chat=CrewChat {wi:chat.wi,worker:chat.worker,turns:turn,tools:chat.tools,
                followup:true,prompt:chat.prompt,..};
        }
    }
    chat.turns=max(chat.turns,turn);
    true
}

fn crew_message(app:AppState&,chat:CrewChat&,m:ChatMsg) {
    if m.kind==MsgKind.UserPrompt {
        // Keep attachment notes, shell input and canvas instructions out of
        // board summaries. The chat's public title remains available.
        let text=app.txt(m.body);
        chat.sent=text.len>0 || m.attachment_total>0;
        if !chat.followup {
            chat.prompt=if m.attachment_caption.len>0 { m.attachment_caption }
                else if m.attachment_total<=0 && text.len>0 && text[0]!='/' && canvas_end(text)<0 { m.body }
                else { arena_empty() };
        }
        chat.approval=false;
        chat.worked_ms= -1;
        chat.answer=arena_empty();
        chat.tool=arena_empty();
        chat.failed=app.txt(m.timestamp)=="error";
        chat.stopped=app.txt(m.timestamp)=="stopped";
    } else if m.kind==MsgKind.ToolApproval {
        chat.approval=m.approval_state==0;
    } else if m.kind==MsgKind.ToolRow {
        chat.tools++;
        let tool=crew_tool(app,m);
        if tool.len>0 { chat.tool=tool; }
    } else if m.kind==MsgKind.AssistantText {
        chat.worked_ms=m.worked_ms;
        let status=app.txt(m.timestamp);
        chat.stopped=status=="stopped";
        chat.failed=status=="error";
        if !chat.followup && !m.canvas && m.body.len>0 { chat.answer=m.body; }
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
    if !chat.followup && s.task_group>0 && s.task_finished { return crew_result(s.task_status); }
    if chat.approval { return CrewState.Approval; }
    if s.goal.status==GoalStatus.BudgetLimited { return CrewState.BudgetLimited; }
    if s.status==AgentStatus.NeedsYou { return CrewState.NeedsYou; }
    if chat.busy || s.status==AgentStatus.Working { return CrewState.Running; }
    if s.status!=AgentStatus.Ready { return crew_result(s.status); }
    if chat.stopped { return CrewState.Stopped; }
    if chat.failed { return CrewState.Failed; }
    if s.goal.status==GoalStatus.Paused { return CrewState.Paused; }
    if s.goal.status==GoalStatus.Active || (!chat.followup && s.goal.status!=GoalStatus.Complete &&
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

fn crew_active_project(app:AppState&) -> i64 {
    if app.active_project_id>0 { return app.active_project_id; }
    let wi=find_worktree_idx(app,app.active_worktree_id);
    if wi>=0 { app.worktrees[wi].project_id } else { -1 }
}

fn crew_owner(app:AppState&,sessions:dictionary<i64,i64>&,sid:i64,tree:i64) -> i64 {
    let si=sessions.get(sid);
    guard si else { return -1; }
    let s=app.sessions[si];
    if s.archived || (tree>0 && s.worktree_id!=tree) { return -1; }
    sid
}

fn crew_metrics(item:CrewItem&,s:SessionInfo,chat:CrewChat,now:i64) {
    item.chat_id=s.kar_chat_id;
    item.followup=chat.followup;
    item.tools=chat.tools;
    item.turns=max(s.kar_turns,chat.turns);
    // Session totals include follow-ups. Never charge a delegated turn for
    // subsequent manual activity in the worker's chat.
    let continued=item.agent && !item.followup && item.turns>1;
    if continued {
        item.turns=1;
    } else {
        item.tokens_in=max(0,s.tokens_in)+chat.tokens_in;
        item.tokens_out=max(0,s.tokens_out)+chat.tokens_out;
    }
    if item.elapsed_ms>=0 { return; }
    if chat.busy && chat.started_ms>0 && now>=chat.started_ms {
        item.elapsed_ms=now-chat.started_ms;
    } else if chat.worked_ms>=0 {
        item.elapsed_ms=chat.worked_ms;
    } else if !continued && !item.followup && s.worked_secs>0 && s.worked_secs<=9223372036854775 {
        item.elapsed_ms=s.worked_secs*1000;
    }
}

fn crew_collect(app:AppState&,out:CrewItem[>..<]&,project_override:i64= -1) {
    let project=if project_override== -1 { crew_active_project(app) } else { project_override };
    crew_rows(app,out,project,-1);
}

fn crew_rows(app:AppState&,out:CrewItem[>..<]&,project:i64,root:i64,studio:bool=false) {
    out.clear();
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
    var owners=dictionary<i64,i64> {..};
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
    if root>0 && crew_owner(app,sessions,root,-1)<0 { return; }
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
        let m=app.messages[i];
        if m.kind==MsgKind.SystemNote && m.task_group>0 {
            let _=owners.insert(m.task_group,m.session_id);
        }
        if !crew_turn(chats[found],m.kar_turn,app.sessions[found].task_group>0,studio) { continue; }
        crew_message(app,chats[found],m);
    }
    if studio {
        for i in chats.len {
            if chats[i].wi<0 || app.sessions[i].kar_turns<=chats[i].turns { continue; }
            let _=crew_turn(chats[i],app.sessions[i].kar_turns,app.sessions[i].task_group>0,true);
        }
    }
    for i in app.streams.len {
        let found=sessions.get(app.streams[i].session_id);
        guard found else { continue; }
        if app.streams[i].chat_id.len>0 && app.txt(app.streams[i].chat_id)!=app.txt(app.sessions[found].kar_chat_id) { continue; }
        if !crew_turn(chats[found],app.streams[i].kar_turn,app.sessions[found].task_group>0,studio) { continue; }
        chats[found].busy=true;
        chats[found].started_ms=app.streams[i].started_ms;
        chats[found].tokens_in=max(0,app.streams[i].in_tokens);
        chats[found].tokens_out=max(0,app.streams[i].out_tokens);
    }
    for agent in app.agent_loops {
        if !agent.active { continue; }
        let found=sessions.get(agent.session_id);
        guard found else { continue; }
        if agent.chat_id.len>0 && app.txt(agent.chat_id)!=app.txt(app.sessions[found].kar_chat_id) { continue; }
        if !crew_turn(chats[found],agent.kar_turn,app.sessions[found].task_group>0,studio) { continue; }
        chats[found].busy=true;
        if agent.started_ms>0 { chats[found].started_ms=agent.started_ms; }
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
        let state=if chat.followup { crew_chat_state(s,chat) } else { crew_worker_state(w.phase,s,chat) };
        let detail=if !chat.followup && state==CrewState.Done {
            if w.summary.len>0 { w.summary } else { chat.answer }
        } else { arena_empty() };
        let run=app.orch_runs[ri];
        let parent=if run.parent_session_id>0 { run.parent_session_id } else { w.parent_sid };
        let owner=if parent==s.id || (w.parent_sid>0 && w.parent_sid!=parent) { -1 }
            else { crew_owner(app,sessions,parent,run.parent_worktree_id) };
        let branch=if w.branch.len>0 || chat.wi<0 { w.branch } else { app.worktrees[chat.wi].branch };
        var item=CrewItem {id:w.id,sid:s.id,tree:s.worktree_id,group:w.run_id,worker:true,
            project:project,owner:owner,agent:true,state:state,title:w.prompt,role:w.role,model:w.model,objective:run.objective,
            detail:if detail.len>0 { detail } else { chat.tool },branch:branch,provider:backend_to_provider(w.backend),..};
        if chat.followup {
            item.provider=s.provider;
            item.model=s.model;
            item.branch=app.worktrees[chat.wi].branch;
        } else if w.started_ms>0 {
            if w.finished_ms>=w.started_ms { item.elapsed_ms=w.finished_ms-w.started_ms; }
            else if state==CrewState.Running && app.motion.now_ms>=w.started_ms {
                item.elapsed_ms=app.motion.now_ms-w.started_ms;
            }
        }
        if si>=0 { crew_metrics(item,s,chat,app.motion.now_ms); }
        crew_add(app,entries,item);
    }
    for job in app.checkouts {
        if job.project!=project || job.group<=0 { continue; }
        let owner=crew_owner(app,sessions,job.parent,job.source);
        if owner>0 { let _=owners.insert(job.group,owner); }
        let match_group=launched.get(job.target);
        if job.phase==CheckoutPhase.Started && match_group && match_group==job.group { continue; }
        crew_add(app,entries,CrewItem {id:job.id,tree:job.target,group:job.group,checkout:true,
            project:project,owner:owner,elapsed_ms:if checkout_pending(job) && job.started>0 && app.motion.now_ms>=job.started {
                app.motion.now_ms-job.started } else { -1 },
            state:crew_checkout_state(job),title:job.prompt,model:job.model,branch:job.branch,provider:backend_to_provider(job.backend),..});
    }
    // The production overview follows actual work, not every exchange. An
    // explicit conversation scope still has its own full inspection history.
    var production=app.game_project && app.active_project_id==project;
    if !production {
        for scene in app.studio_scenes {
            if scene.mode>=0 && trees.get(scene.tree) { production=true; break; }
        }
    }
    for j in chats.len {
        let i=chats.len-1-j;
        let chat=chats[i];
        if chat.wi<0 || chat.worker>=0 || app.sessions[i].archived { continue; }
        let s=app.sessions[i];
        let empty=s.task_group<=0 && !chat.busy && !chat.approval && !chat.sent && chat.answer.len==0 && chat.tools==0 &&
           s.kar_turns==0 && s.worked_secs==0 && s.goal.objective.len==0 && s.status!=AgentStatus.Working &&
           s.status!=AgentStatus.Error && s.status!=AgentStatus.NeedsYou;
        if empty && s.id!=root { continue; }
        let state=crew_chat_state(s,chat);
        if production && root<=0 && !s.production_task && s.task_group<=0 &&
           state==CrewState.Done && chat.tools==0 && s.goal.objective.len==0 { continue; }
        let detail=if state==CrewState.Done && chat.answer.len>0 { chat.answer } else { chat.tool };
        let owner=owners.get(s.task_group);
        var item=CrewItem {id:s.id,sid:s.id,tree:s.worktree_id,group:if s.task_group>0 { s.task_group } else { -1 },
            project:project,owner:if owner && owner!=s.id { owner } else { -1 },agent:s.task_group>0 || s.production_task,empty:empty,
            state:state,title:s.title,model:s.model,objective:if s.goal.objective.len>0 { s.goal.objective } else { chat.prompt },
            detail:detail,branch:app.worktrees[chat.wi].branch,provider:s.provider,..};
        crew_metrics(item,s,chat,app.motion.now_ms);
        crew_add(app,entries,item);
    }
    if root>0 { crew_family(entries,root); }
    // Put actionable approvals ahead of older terminal failures within the
    // attention column. Preserve source order inside each priority class.
    for item in entries { if item.lane==1 { out.push(item); } }
    for item in entries { if item.state==CrewState.Approval { out.push(item); } }
    for item in entries { if item.lane==0 && item.state!=CrewState.Approval { out.push(item); } }
    for item in entries { if item.lane==2 { out.push(item); } }
}

// Filter a chat panel to the selected conversation and its delegation tree.
// Follow real edges once, including nested workers and detached leaf records.
fn crew_family(rows:CrewItem[>..<]&,root:i64) {
    var heads=dictionary<i64,i64> {..};
    var next:i64[>..<]=[];
    next.resize(rows.len,-1);
    for i in rows.len {
        let owner=rows[i].owner;
        if owner<=0 { continue; }
        let first=heads.get(owner);
        if first { next[i]=first; }
        let _=heads.insert(owner,i);
    }
    var family=dictionary<i64,i64> {..};
    var pending:i64[>..<]=[];
    pending.push(root);
    while pending.len>0 {
        let sid=pending.pop();
        if family.get(sid) { continue; }
        let _=family.insert(sid,1);
        let first=heads.get(sid);
        guard first else { continue; }
        var i=first;
        while i>=0 {
            if rows[i].sid>0 { pending.push(rows[i].sid); }
            i=next[i];
        }
    }
    var count=0;
    for i in rows.len {
        if rows[i].sid!=root && !family.get(rows[i].owner) { continue; }
        if count!=i { rows[count]=rows[i]; }
        count++;
    }
    while rows.len>count { let _=rows.pop(); }
}

struct CrewScope {
    project:i64= -1, sid:i64= -1, name:Span, project_name:Span,
}

// Scopes are derived from navigation data. A brand new conversation can
// therefore be selected without inventing a worker or an assistant turn.
fn crew_scopes(app:AppState&,out:CrewScope[>..<]&) {
    out.clear();
    var projects=dictionary<i64,i64> {..};
    var trees=dictionary<i64,i64> {..};
    for p in app.projects {
        if p.id<=0 || projects.get(p.id) { continue; }
        let _=projects.insert(p.id,out.len);
        let name=crew_line(app,p.name);
        out.push(CrewScope {project:p.id,name:name,project_name:name,..});
    }
    for tree in app.worktrees {
        if tree.id<=0 || tree.project_id<=0 { continue; }
        if !projects.get(tree.project_id) {
            let _=projects.insert(tree.project_id,out.len);
            let name=crew_line(app,tree.name);
            out.push(CrewScope {project:tree.project_id,name:name,project_name:name,..});
        }
        let _=trees.insert(tree.id,tree.project_id);
    }
    // Recent conversations first, stable under streaming updates.
    for n in app.sessions.len {
        let s=app.sessions[app.sessions.len-1-n];
        if s.id<=0 || s.archived { continue; }
        let project=trees.get(s.worktree_id);
        guard project else { continue; }
        let pi=projects.get(project);
        guard pi else { continue; }
        out.push(CrewScope {project:project,sid:s.id,name:crew_line(app,s.title),project_name:out[pi].name});
    }
}

fn crew_scope_index(scopes:const CrewScope[:],project:i64,sid:i64) -> i64 {
    for i in scopes.len {
        if scopes[i].project==project && scopes[i].sid==sid { return i; }
    }
    -1
}

fn crew_panels(app:AppState&,out:CrewScope[>..<]&) {
    var choices:CrewScope[>..<]=[];
    crew_scopes(app,choices);
    out.clear();
    let count=if app.crew_split==4 || app.crew_split==2 { app.crew_split } else { 1 };
    out.resize(count,CrewScope {..});
    // Resolve all explicit selections before assigning the remaining slots.
    // This keeps one panel's automatic default from displacing another pin.
    for slot in count {
        let i=crew_scope_index(choices,app.crew_projects[slot],app.crew_sessions[slot]);
        if i<0 || crew_scope_index(out,choices[i].project,choices[i].sid)>=0 { continue; }
        out[slot]=choices[i];
    }
    let active=crew_active_project(app);
    let current=active_session_id(app);
    for slot in count {
        if out[slot].project>0 { continue; }
        var best:i64= -1;
        var rank:i64=10;
        for i in choices.len {
            let scope=choices[i];
            if crew_scope_index(out,scope.project,scope.sid)>=0 { continue; }
            let priority=if scope.sid<=0 { if scope.project==active { 0 } else { 1 } }
                else if scope.sid==current { 2 } else if scope.project==active { 3 } else { 4 };
            if priority<rank { best=i; rank=priority; }
            if rank==0 { break; }
        }
        if best>=0 { out[slot]=choices[best]; }
    }
}

fn crew_select(app:AppState&,slot:i64,scope:CrewScope) -> bool {
    if slot<0 || slot>=4 { return false; }
    var choices:CrewScope[>..<]=[];
    crew_scopes(app,choices);
    if crew_scope_index(choices,scope.project,scope.sid)<0 { return false; }
    var panels:CrewScope[>..<]=[];
    crew_panels(app,panels);
    if slot>=panels.len { return false; }
    // Changing one slot should leave every other populated panel in place.
    for i in panels.len {
        app.crew_projects[i]=panels[i].project;
        app.crew_sessions[i]=panels[i].sid;
    }
    let previous=crew_scope_index(panels,scope.project,scope.sid);
    if previous>=0 && previous!=slot {
        app.crew_projects[previous]=panels[slot].project;
        app.crew_sessions[previous]=panels[slot].sid;
    }
    app.crew_projects[slot]=scope.project;
    app.crew_sessions[slot]=scope.sid;
    true
}

fn crew_collect_panel(app:AppState&,out:CrewItem[>..<]&,scope:CrewScope) {
    crew_rows(app,out,scope.project,scope.sid,true);
}

struct CrewEvent {
    kind:MsgKind=MsgKind.ToolRow, turn:i64=0, label:Span, worked_ms:i64= -1,
    sent_at_s:i64=0, approval_state:i64= -1, failed:bool=false,
}

// The inspector has its own public projection. Never pass raw turn text,
// hidden reasoning, command arguments, paths or tool results to the view.
fn crew_history(app:AppState&,item:CrewItem,out:CrewEvent[>..<]&,limit:i64=8) {
    out.clear();
    if item.sid<=0 || item.checkout || limit<=0 { return; }
    let si=find_session_idx(app,item.sid);
    let wi=find_worktree_idx(app,item.tree);
    if si<0 || wi<0 || app.worktrees[wi].project_id!=item.project { return; }
    let s=app.sessions[si];
    if s.archived || s.worktree_id!=item.tree || app.txt(s.kar_chat_id)!=app.txt(item.chat_id) { return; }
    // A CLI stream fills its earlier placeholder after appending activity.
    // Restoring a saved turn also appends its structured tool rows last.
    // Defer only the final answer across that turn's activity, then take
    // the newest events. A long tool sequence cannot evict its own reply.
    let capacity=min(limit,64);
    var latest:i64[64]=[0;64];
    var count=0;
    var reply= -1;
    for i in app.messages.len {
        if app.messages[i].session_id!=item.sid { continue; }
        let m=app.messages[i];
        if item.agent && !item.followup && m.kar_turn>1 { continue; }
        if m.kind==MsgKind.AssistantText {
            if m.body.len==0 && m.worked_ms<0 { continue; }
        } else if m.kind!=MsgKind.ToolRow && m.kind!=MsgKind.ToolApproval && m.kind!=MsgKind.UserPrompt {
            continue;
        }
        if reply>=0 {
            let cli=provider_to_backend(app.messages[reply].provider)>=6;
            let activity=(m.kind==MsgKind.ToolRow && (cli || m.tool_item.len>0)) ||
                (m.kind==MsgKind.UserPrompt && m.tool_offset>=0) || (cli && m.kind==MsgKind.ToolApproval);
            if m.kar_turn!=app.messages[reply].kar_turn || !activity {
                latest[count%capacity]=reply;
                count++;
                reply= -1;
            }
        }
        if m.kind==MsgKind.AssistantText && m.worked_ms>=0 && m.kar_turn>0 {
            reply=i;
            continue;
        }
        latest[count%capacity]=i;
        count++;
    }
    if reply>=0 {
        latest[count%capacity]=reply;
        count++;
    }
    let start=max(0,count-capacity);
    for i in start..count {
        let m=app.messages[latest[i%capacity]];
        var event=CrewEvent {kind:m.kind,turn:m.kar_turn,sent_at_s:m.sent_at_s,..};
        if m.kind==MsgKind.ToolRow {
            event.label=crew_line(app,crew_tool(app,m));
            event.failed=app.txt(m.meta)=="error" || app.txt(m.timestamp)=="error";
        } else if m.kind==MsgKind.ToolApproval {
            event.approval_state=m.approval_state;
        } else if m.kind==MsgKind.AssistantText {
            event.worked_ms=m.worked_ms;
            event.failed=app.txt(m.timestamp)=="error";
        }
        out.push(event);
    }
}
