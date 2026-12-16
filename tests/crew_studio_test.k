import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import kgame from "..";

fn verify(ok:bool,label:const u8[:]) {
    if !ok { abort(label); }
}

fn find(rows:const kgame::CrewItem[:],id:i64) -> kgame::CrewItem {
    for row in rows { if row.id==id { return row; } }
    abort("missing studio row");
}

fn inspector_history(app:kgame::AppState&,item:kgame::CrewItem,file:kgame::Span,secret:kgame::Span) {
    let sid=item.sid;
    let cli=kgame::ProviderKind.CodexCli;
    var events:kgame::CrewEvent[>..<]=[];
    app.messages.push(kgame::ChatMsg {session_id:sid,kar_turn:1,kind:kgame::MsgKind.UserPrompt,body:secret,..});
    app.messages.push(kgame::ChatMsg {session_id:sid,kar_turn:1,kind:kgame::MsgKind.AssistantText,
        provider:cli,body:secret,worked_ms:3800,..});
    for i in 70 {
        app.messages.push(kgame::ChatMsg {session_id:sid,kar_turn:1,kind:kgame::MsgKind.ToolRow,
            sent_at_s:100+i,provider:cli,title:secret,body:secret,tool_item:secret,
            tool_subject:if i==68 { file } else { secret },tool_path:secret,..});
    }
    app.messages.push(kgame::ChatMsg {session_id:11,kar_turn:1,kind:kgame::MsgKind.AssistantText,worked_ms:999,..});
    app.messages.push(kgame::ChatMsg {session_id:sid,kar_turn:1,kind:kgame::MsgKind.ReasoningFold,body:secret,..});
    kgame::crew_history(app,item,events,4);
    verify(events.len==4 && events[0].sent_at_s==167 && events[0].label.len==0 &&
        events[1].label==file && events[2].sent_at_s==169 && events[2].label.len==0 &&
        events[3].kind==kgame::MsgKind.AssistantText && events[3].worked_ms==3800 && events[3].label.len==0,
        "latest public tools and completed CLI reply survive truncation");
    kgame::crew_history(app,item,events,1);
    verify(events.len==1 && events[0].worked_ms==3800,"single-event inspector shows completion");
    kgame::crew_history(app,item,events,100);
    verify(events.len==64 && events[0].sent_at_s==107 && events[63].worked_ms==3800,"hard history cap");

    // A normal API tool after an answer keeps its source position. Restored
    // structured tool records belong before the corresponding final reply.
    app.messages.push(kgame::ChatMsg {session_id:sid,kar_turn:2,kind:kgame::MsgKind.UserPrompt,body:secret,..});
    app.messages.push(kgame::ChatMsg {session_id:sid,kar_turn:2,kind:kgame::MsgKind.AssistantText,worked_ms:300,..});
    app.messages.push(kgame::ChatMsg {session_id:sid,kar_turn:2,kind:kgame::MsgKind.ToolRow,tool_subject:file,..});
    app.messages.push(kgame::ChatMsg {session_id:sid,kar_turn:3,kind:kgame::MsgKind.AssistantText,worked_ms:200,..});
    app.messages.push(kgame::ChatMsg {session_id:sid,kar_turn:3,kind:kgame::MsgKind.ToolRow,body:secret,tool_item:secret,..});
    kgame::crew_history(app,item,events,7);
    verify(events.len==7 && events[0].sent_at_s==169 && events[1].worked_ms==3800 &&
        events[2].kind==kgame::MsgKind.UserPrompt && events[2].turn==2 && events[2].label.len==0 &&
        events[3].worked_ms==300 && events[4].label==file && events[5].kind==kgame::MsgKind.ToolRow &&
        events[5].turn==3 && events[5].label.len==0 && events[6].worked_ms==200,
        "deferred replies respect turn boundaries and ordinary tool order");
}

fn followup_history(app:kgame::AppState&,scope:kgame::CrewScope,file:kgame::Span,secret:kgame::Span) {
    var rows:kgame::CrewItem[>..<]=[];
    var events:kgame::CrewEvent[>..<]=[];
    let si=kgame::find_session_idx(app,23);
    let ti=kgame::find_session_idx(app,24);
    let cid=app.sessions[si].kar_chat_id;
    app.orch_workers[0].phase=kgame::OrchPhase.Failed;
    app.sessions[si].task_finished=true;
    app.sessions[si].task_status=kgame::AgentStatus.Error;
    app.sessions[si].worked_secs=13;
    app.sessions[ti].task_finished=true;
    app.sessions[ti].task_status=kgame::AgentStatus.Error;
    app.streams[0].kar_turn=2;
    app.streams.push(kgame::LiveAiStream {session_id:23,kar_turn:3,started_ms:7300,chat_id:cid,
        in_tokens:4,out_tokens:2,..});
    kgame::crew_collect_panel(app,rows,scope);
    let live=find(rows,51);
    verify(live.state==kgame::CrewState.Running && live.followup && live.turns==3 && live.elapsed_ms==700 &&
        live.tokens_in==104 && live.tokens_out==72 && live.detail.len==0 &&
        find(rows,24).state==kgame::CrewState.Running,"live worker and task retries override frozen outcomes in studio");

    app.messages.push(kgame::ChatMsg {session_id:23,kar_turn:3,kind:kgame::MsgKind.UserPrompt,body:secret,..});
    app.messages.push(kgame::ChatMsg {session_id:23,kar_turn:3,kind:kgame::MsgKind.ToolRow,body:secret,tool_subject:file,..});
    app.messages.push(kgame::ChatMsg {session_id:23,kar_turn:3,kind:kgame::MsgKind.ToolApproval,body:secret,approval_cmd:secret,..});
    let _=app.streams.pop();
    app.agent_loops.push(kgame::LiveAgentLoop {session_id:23,active:true,waiting_approval:true,
        kar_turn:3,started_ms:7300,chat_id:cid,..});
    kgame::crew_collect_panel(app,rows,kgame::CrewScope {project:2,..});
    let waiting=find(rows,51);
    kgame::crew_history(app,waiting,events,3);
    verify(waiting.state==kgame::CrewState.Approval && waiting.detail==file && waiting.elapsed_ms==700 &&
        events.len==3 && events[0].label.len==0 && events[1].label==file && events[2].approval_state==0 &&
        events[2].label.len==0,"project inspector sees retry approvals and safe tool labels");

    let _=app.agent_loops.pop();
    app.messages[app.messages.len-1].approval_state=1;
    app.messages.push(kgame::ChatMsg {session_id:23,kar_turn:3,kind:kgame::MsgKind.AssistantText,body:secret,worked_ms:910,..});
    app.sessions[si].kar_turns=3;
    app.streams.push(kgame::LiveAiStream {session_id:23,kar_turn:4,started_ms:7500,chat_id:secret,..});
    kgame::crew_collect_panel(app,rows,scope);
    let done=find(rows,51);
    kgame::crew_history(app,done,events,1);
    verify(done.state==kgame::CrewState.Done && done.elapsed_ms==910 && done.turns==3 &&
        done.objective==live.objective && done.detail==file && events.len==1 && events[0].turn==3 &&
        events[0].worked_ms==910 && events[0].label.len==0,"completed retry ignores stale stream and hides private response");
    kgame::crew_collect(app,rows,2);
    let original=find(rows,51);
    kgame::crew_history(app,original,events,1);
    verify(original.state==kgame::CrewState.Failed && original.turns==1 && original.elapsed_ms==1530 &&
        find(rows,24).state==kgame::CrewState.Failed && events.len==1 && events[0].turn==1,
        "task board and original history retain the initial failure");
}

fn main() {
    var app=kgame::AppState {active_project_id:2,active_worktree_id:20,..};
    app.motion.now_ms=8000;
    let name=app.put_txt("Island");
    let dev=app.put_txt("dev");
    let chat=app.put_txt("Travel");
    let public_file=app.put_txt("hero.k");
    let private_text=app.put_txt("/private/args");
    let cid=app.put_txt("saved-worker");
    app.projects.push(kgame::ProjectInfo {id:1,name:app.put_txt("Meadow"),..});
    app.projects.push(kgame::ProjectInfo {id:2,name:name,..});
    app.worktrees.push(kgame::WorktreeInfo {id:10,project_id:1,..});
    app.worktrees.push(kgame::WorktreeInfo {id:20,project_id:2,branch:dev,..});
    app.sessions.push(kgame::SessionInfo {id:11,worktree_id:10,title:chat,..});
    app.sessions.push(kgame::SessionInfo {id:21,worktree_id:20,title:chat,..});
    app.sessions.push(kgame::SessionInfo {id:22,worktree_id:20,title:chat,archived:true,..});
    var panels:kgame::CrewScope[>..<]=[];
    var rows:kgame::CrewItem[>..<]=[];
    kgame::crew_panels(app,panels);
    verify(panels.len==1 && panels[0].project==2 && panels[0].sid<0,"active project first");
    app.crew_split=4;
    kgame::crew_panels(app,panels);
    verify(panels.len==4 && panels[1].project==1 && panels[2].sid==21 && panels[3].sid==11,
        "four distinct projects and empty sessions");
    let scope=panels[2];
    verify(kgame::crew_select(app,0,scope) && !kgame::crew_select(app,4,scope),"valid panel indices");
    kgame::crew_panels(app,panels);
    verify(panels[0].sid==21 && panels[2].project==2 && panels[2].sid<0,"swap instead of duplicating scope");
    kgame::crew_collect_panel(app,rows,scope);
    verify(rows.len==1 && rows[0].empty && !rows[0].agent && rows[0].sid==21,"empty session without an agent");
    app.sessions.push(kgame::SessionInfo {id:23,worktree_id:20,kar_chat_id:cid,kar_turns:2,title:chat,
        task_group:40,tokens_in:100,tokens_out:70,..});
    app.sessions.push(kgame::SessionInfo {id:24,worktree_id:20,title:chat,task_group:40,tokens_in:12,tokens_out:7,..});
    app.sessions.push(kgame::SessionInfo {id:25,worktree_id:20,kar_turns:1,title:chat,..});
    app.sessions.push(kgame::SessionInfo {id:26,worktree_id:20,title:chat,task_group:41,..});
    app.orch_runs.push(kgame::OrchRun {id:40,project_id:2,parent_worktree_id:20,parent_session_id:21,objective:chat,..});
    app.orch_workers.push(kgame::OrchWorker {id:51,run_id:40,role:name,session_id:23,kar_chat_id:cid,
        phase:kgame::OrchPhase.Completed,started_ms:1000,finished_ms:2530,..});
    app.messages.push(kgame::ChatMsg {session_id:21,kind:kgame::MsgKind.SystemNote,task_group:40,..});
    app.messages.push(kgame::ChatMsg {session_id:24,kind:kgame::MsgKind.SystemNote,task_group:41,..});
    app.messages.push(kgame::ChatMsg {session_id:23,kar_turn:1,kind:kgame::MsgKind.UserPrompt,body:private_text,..});
    app.messages.push(kgame::ChatMsg {session_id:23,kar_turn:1,kind:kgame::MsgKind.ToolRow,body:private_text,tool_subject:public_file,..});
    app.messages.push(kgame::ChatMsg {session_id:23,kar_turn:1,kind:kgame::MsgKind.ReasoningFold,body:private_text,..});
    app.messages.push(kgame::ChatMsg {session_id:23,kar_turn:1,kind:kgame::MsgKind.AssistantText,body:chat,worked_ms:1200,..});
    app.messages.push(kgame::ChatMsg {session_id:23,kar_turn:2,kind:kgame::MsgKind.ToolRow,body:private_text,tool_subject:private_text,..});
    app.streams.push(kgame::LiveAiStream {session_id:24,kar_turn:1,started_ms:5000,..});
    app.checkouts.push(kgame::Checkout {id:52,group:77,parent:11,source:10,project:2,..});
    let size=app.arena_bytes.len;
    kgame::crew_collect_panel(app,rows,scope);
    let session=find(rows,51);
    let task=find(rows,24);
    verify(rows.len==4 && session.owner==21 && session.agent && session.followup && session.tools==2 &&
        session.turns==2 && session.tokens_in==100 && session.elapsed_ms<0 && session.branch==dev &&
        session.detail.len==0,"studio tracks the current turn without inheriting first-turn metadata");
    verify(task.agent && task.owner==21 && task.elapsed_ms==3000 && task.tokens_in==12 && task.tokens_out==7 &&
        find(rows,26).owner==24,"nested tasks and live usage");
    kgame::crew_collect(app,rows,2);
    let worker=find(rows,51);
    verify(worker.owner==21 && worker.agent && worker.tools==1 && worker.turns==1 &&
        worker.tokens_in==0 && worker.elapsed_ms==1530 && worker.branch==dev,"first delegated turn only");
    verify(kgame::crew_key(task)!=kgame::crew_key(worker) &&
        kgame::crew_item_key(worker)!=kgame::crew_item_key(kgame::CrewItem {id:51,..}),"separate identities");
    var history:kgame::CrewEvent[>..<]=[];
    kgame::crew_history(app,worker,history,2);
    verify(history.len==2 && history[0].label==public_file && history[1].worked_ms==1200 && history[1].label.len==0,
        "bounded public activity only");
    verify(find(rows,52).owner<0 && !find(rows,52).agent && !find(rows,25).agent,"ordinary chat and foreign parent");
    inspector_history(app,find(rows,25),public_file,private_text);
    followup_history(app,scope,public_file,private_text);
    kgame::crew_collect(app,rows,1);
    verify(rows.len==0 && app.active_project_id==2,"isolated project override");
    app.crew_split=2;
    kgame::crew_panels(app,panels);
    verify(panels.len==2 && panels[0].sid==21 && app.arena_bytes.len==size,"stable choice without arena growth");
    app.sessions[1].archived=true;
    kgame::crew_collect_panel(app,rows,scope);
    verify(rows.len==0 && !kgame::crew_select(app,0,scope),"stale scope rejected");
    write_stdout("PASS studio scopes, ownership, inspector privacy, usage and elapsed time\n");
}
