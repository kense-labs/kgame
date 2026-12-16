namespace kgame;
import kgpui;
import os;
import std;

// Studio acts on an existing conversation. Never infer a destination from
// the focused pane, the selected project or the default provider.
fn studio_command_tree(app:AppState&,si:i64) -> i64 {
    if si<0 { return -1; }
    let s=app.sessions[si];
    if s.id<=0 || s.archived || s.worktree_id<=0 || s.kar_turns<0 || s.kar_chat_id.len==0 { return -1; }
    let wi=find_worktree_idx(app,s.worktree_id);
    if wi<0 { return -1; }
    let w=app.worktrees[wi];
    if w.project_id<=0 || find_project_idx(app,w.project_id)<0 || !kstudio_absolute(app.txt(w.path)) { return -1; }
    for i in app.sessions.len {
        if i==si { continue; }
        let other=app.sessions[i];
        if other.id==s.id || app.txt(other.kar_chat_id)==app.txt(s.kar_chat_id) { return -1; }
    }
    wi
}

fn studio_command_text(text:const u8[:]) -> bool {
    if text.len==0 || text[0]=='/' || !kgpui::valid_utf8(text) || canvas_end(text)>0 { return false; }
    for c in text { if c==0 { return false; } }
    true
}

// Only offer plain text for review. A failed or stopped turn may be
// restored without a final answer, so inspect its original user message.
fn studio_retry_prompt(app:AppState&,sid:i64) -> Span {
    let si=find_session_idx(app,sid);
    if si<0 || app.sessions[si].archived || session_running(app,sid) { return arena_empty(); }
    let turn=app.sessions[si].kar_turns;
    if turn<=0 { return arena_empty(); }
    var i=app.messages.len;
    while i>0 {
        i--;
        let m=app.messages[i];
        if m.session_id!=sid { continue; }
        if m.kind==MsgKind.ToolApproval && m.approval_state==0 { return arena_empty(); }
        if m.kind!=MsgKind.UserPrompt { continue; }
        let stamp=app.txt(m.timestamp);
        if m.kar_turn!=turn || m.tool_offset>=0 || m.attachment_total!=0 || m.attachment_caption.len>0 ||
           m.goal_prompt || m.plan_prompt || m.canvas || (stamp!="error" && stamp!="stopped") ||
           !studio_command_text(trim_slice(app.txt(m.body))) { return arena_empty(); }
        return m.body;
    }
    arena_empty()
}

fn studio_send(app:AppState&,sid:i64,text:const u8[:],now:i64) -> bool {
    let si=find_session_idx(app,sid);
    let wi=studio_command_tree(app,si);
    if wi<0 || !studio_command_text(trim_slice(text)) { return false; }
    let s=app.sessions[si];
    if s.multitask || s.canvas_pending || s.draft_mode==DraftMode.Goal || s.model.len==0 ||
       s.provider==ProviderKind.Shell || goal_budget_exceeded(app,sid) || agent_loop_idx(app,sid)>=0 { return false; }
    for m in app.messages {
        if m.session_id==sid && m.kind==MsgKind.ToolApproval && m.approval_state==0 { return false; }
    }
    for job in app.checkouts {
        if job.target==s.worktree_id && checkout_pending(job) { return false; }
    }

    let b=chat_backend(app,sid);
    if b<0 || b>=BACKEND_COUNT || backend_to_provider(b)!=s.provider ||
       !model_configured(app,b) || !usable_model_id(app,b,app.txt(s.model)) { return false; }
    let dir=str(app.txt(app.worktrees[wi].path));
    let store=app.txt(app.kar_store_dir);
    let cid=app.txt(s.kar_chat_id);
    if store.len==0 || stat_kind(dir,true)!=2 || !project_store_chat_ok(store,cid,dir) { return false; }
    let latest=kar_last_turn(str(store,"/",cid));
    let ji=stream_index(app,sid);
    // Own the bytes before any app.put_txt can grow the arena.
    let body=str(trim_slice(text));
    if ji>=0 {
        let job=app.streams[ji];
        if latest!=s.kar_turns+1 || job.kar_turn!=latest || app.txt(job.chat_id)!=cid ||
           app.txt(job.cwd_path)!=dir || app.txt(job.model_name)!=app.txt(s.model) ||
           job.policy.permission!=local_permission(s) { return false; }
        // The existing Codex connection checks thread, active turn and
        // pending RPC. Its acknowledgement belongs to Studio, never Chat.
        return codex_steer(app,sid,body,now,false);
    }
    if latest!=s.kar_turns || s.status==AgentStatus.Working ||
       (b<5 && !settings_api_enabled(app,b)) || (b<6 && !turn_endpoint_ok(task_endpoint(app,b))) ||
       (b>=6 && s.kar_thread_id.len>0 && !model_id_ok(app.txt(s.kar_thread_id))) ||
       (b>=6 && !provider_cli_executable(runtime_bin_for_backend(app,b))) { return false; }
    let mid=alloc_id(app);
    app.messages.push(ChatMsg {id:mid,session_id:sid,kind:MsgKind.UserPrompt,sent_at_s:time_ns()/1000000000,
        provider:s.provider,title:app.put_txt("You"),body:app.put_txt(body),
        timestamp:app.put_txt("now"),expanded:true,..});
    if run_turn_direct(app,sid,body,dir,now,mid,[],"",arena_empty(),s.kar_turns) { return true; }
    discard_attached_prompt(app,sid,mid);
    false
}

// Stop only the stream or waiting HTTP approval bound to this conversation.
// No provider or filesystem access is required to identify the local job.
fn studio_stop(app:AppState&,sid:i64,now:i64) -> bool {
    let si=find_session_idx(app,sid);
    let wi=studio_command_tree(app,si);
    if wi<0 { return false; }
    let s=app.sessions[si];
    let cid=app.txt(s.kar_chat_id);
    let dir=app.txt(app.worktrees[wi].path);
    let ji=stream_index(app,sid);
    if ji>=0 {
        let job=app.streams[ji];
        if job.kar_turn!=s.kar_turns+1 || app.txt(job.chat_id)!=cid || app.txt(job.cwd_path)!=dir { return false; }
    } else {
        let li=agent_loop_idx(app,sid);
        if li<0 { return false; }
        let lp=app.agent_loops[li];
        if !lp.waiting_approval || lp.kar_turn!=s.kar_turns+1 ||
           app.txt(lp.chat_id)!=cid || app.txt(lp.cwd_path)!=dir { return false; }
    }
    stop_live_ai_stream(app,sid,now);
    !session_running(app,sid)
}
