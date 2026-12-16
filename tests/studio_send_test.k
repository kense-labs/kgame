import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kgame from "..";

fn verify(ok:bool,msg:const u8[:]) {
    if !ok { abort(msg); }
}

fn rejected(app:kgame::AppState&) {
    for body in ["", "  ", " /game", "/plan next", "a\0b", "\xff"] {
        verify(!kgame::studio_send(app,22,body,1),"invalid Studio prompt");
    }
    verify(!kgame::studio_send(app,90,"missing",1) && !kgame::studio_stop(app,22,1),"missing or idle target");
    app.sessions[1].archived=true;
    verify(!kgame::studio_send(app,22,"archived",1),"archived target");
    app.sessions[1].archived=false;
    app.sessions[1].worktree_id=11;
    verify(!kgame::studio_send(app,22,"moved",1),"chat binding must match stored cwd");
    app.sessions[1].worktree_id=12;
    app.sessions[1].goal.status=kgame::GoalStatus.BudgetLimited;
    verify(!kgame::studio_send(app,22,"budget",1),"budget");
    app.sessions[1].goal.status=kgame::GoalStatus.None;
    app.messages.push(kgame::ChatMsg {session_id:22,kind:kgame::MsgKind.ToolApproval,..});
    verify(!kgame::studio_send(app,22,"approval",1),"approval");
    let _=app.messages.pop();
    app.runtimes[0].available=false;
    verify(!kgame::studio_send(app,22,"offline",1),"unconfigured target");
    app.runtimes[0].available=true;
    verify(app.streams.len==0 && app.messages.len==0,"rejected command left a message or process");
}

fn main() {
    let root=str("/tmp/kgame-studio-send-",getpid(),"-",time_ns());
    let dir=str(root,"/worktree");
    let bin=str(root,"/codex");
    // Local transport only. Keep both the ordinary process and the RPC
    // process alive until Studio stops the selected session.
    let mock=str("#!/bin/sh\nset -eu\nif [ \"$1\" = exec ]; then exec /bin/sleep 10; fi\n",
        "read -r init\necho '{\"id\":1,\"result\":{}}'\nread -r ready\nread -r open\n",
        "echo '{\"id\":2,\"result\":{\"thread\":{\"id\":\"test\"}}}'\n",
        "read -r start\necho '{\"id\":3,\"result\":{\"turn\":{\"id\":\"live\"}}}'\n",
        "read -r steer\necho '{\"id\":4,\"result\":{\"turnId\":\"live\"}}'\nexec /bin/sleep 10\n");
    verify(make_dir(root) && chmod(root,448) && make_dir(dir) && write_file(bin,mock) && chmod(bin,448),"fixture");
    defer delete_dir(root);
    defer delete_dir(dir);
    defer delete_file(bin);
    var cid:u8[>..]=[];
    verify(kgame::kar_create_chat(root,"Codex CLI",bin,dir,"target-model",cid),"chat");
    let chat=str(root,"/",cid);
    defer {
        for file in ["0","1","2","3","sidebar.json","usage.json"] { let _=delete_file(str(chat,"/",file)); }
        let _=delete_dir(chat);
        let _=delete_file(str(root,"/latest"));
    }
    var app=kgame::AppState {..};
    app.top_view=kgame::TopView.Crew;
    app.composer_session=21;
    app.active_project_id=1;
    app.active_worktree_id=11;
    app.active_editor_id=kgame::ED_STUDIO;
    kgame::editor_set(kgame::ED_COMPOSER,"active draft");
    app.kar_store_dir=app.put_txt(root);
    app.provider_cfg.models[7]=app.put_txt("default-model");
    app.runtimes.push(kgame::DetectedRuntime {backend_id:7,available:true,bin_path:app.put_txt(bin),
        cli_status:kgame::CliStatus.SignedIn,..});
    app.projects.push(kgame::ProjectInfo {id:1,path:app.put_txt(root),..});
    app.projects.push(kgame::ProjectInfo {id:2,path:app.put_txt(dir),..});
    app.worktrees.push(kgame::WorktreeInfo {id:11,project_id:1,path:app.projects[0].path,..});
    app.worktrees.push(kgame::WorktreeInfo {id:12,project_id:2,path:app.projects[1].path,..});
    app.sessions.push(kgame::SessionInfo {id:21,worktree_id:11,..});
    app.sessions.push(kgame::SessionInfo {id:22,worktree_id:12,kar_chat_id:app.put_txt(cid),
        draft:app.put_txt("steer"),provider:kgame::ProviderKind.CodexCli,model:app.put_txt("target-model"),
        permission:kgame::PermissionMode.AskBeforeEdits,..});
    rejected(app);
    let scope=kgame::CrewScope {project:2,sid:22,..};
    let item=kgame::CrewItem {id:22,sid:22,tree:12,project:2,..};
    verify(kgame::studio_open(app,0,scope,12,kgame::CrewItem {..},false),"in-board delegation");
    kgame::editor_set(kgame::ED_STUDIO,"test first level\nfix camera");
    verify(kgame::handle_action(app,kgame::STUDIO_SUBMIT,5) && app.studio_edit.review &&
        app.studio_edit.draft.count==2 && kgame::task_line(app.studio_edit.draft,1)=="fix camera" &&
        app.streams.len==0 && kgame::ed_composer.text=="active draft","review before launching");
    verify(kgame::handle_action(app,kgame::STUDIO_DISMISS,6) && app.sessions.len==2,"cancel leaves no ghost");
    verify(kgame::studio_open(app,0,scope,12,item,false),"debug target");
    kgame::editor_set(kgame::ED_STUDIO,"  inspect  ");
    app.sessions[1].archived=true;
    verify(kgame::handle_action(app,kgame::STUDIO_SUBMIT,7) && app.streams.len==0 &&
        kgame::ed_studio.text=="  inspect  " && app.studio_edit.issue.len>0,"stale target keeps draft");
    app.sessions[1].archived=false;
    verify(kgame::handle_action(app,kgame::STUDIO_SUBMIT,10) && app.studio_edit.slot<0 &&
        app.streams.len==1 && app.messages.len==2 && app.top_view==kgame::TopView.Crew,
        "direct dispatch from board");
    app.active_editor_id=kgame::ED_STUDIO;
    let job=app.streams[0];
    verify(job.backend==7 && job.session_id==22 && app.txt(job.cwd_path)==dir &&
        app.txt(job.model_name)=="target-model" && job.policy.permission==kgame::PermissionMode.AskBeforeEdits &&
        app.txt(job.prompt_text)=="inspect" && app.messages[0].kar_turn==1,"target identity, model and permissions");
    verify(!kgame::studio_send(app,22,"duplicate",11) && !kgame::studio_stop(app,21,11) &&
        kgame::studio_stop(app,22,12) && app.streams.len==0 && app.sessions[1].kar_turns==1,"stop only target");
    let prompt=kgame::studio_retry_prompt(app,22);
    verify(app.txt(prompt)=="inspect","prepopulate stopped text");
    app.messages[0].attachment_total= -1;
    verify(kgame::studio_retry_prompt(app,22).len==0,"unknown attachments");
    app.messages[0].attachment_total=1;
    verify(kgame::studio_retry_prompt(app,22).len==0,"attachments");
    app.messages[0].attachment_total=0;
    app.codex_models.count=1;
    app.codex_models.entries[0].slug=app.sessions[1].model;
    verify(kgame::studio_send(app,22,app.txt(prompt),20),"reviewed retry");
    var sent=false;
    for tick in 0..400 {
        let now=30+tick*10;
        let _=kgame::poll_ai_stream(app,now);
        if !sent && kgame::codex_steer_ready(app,22) {
            verify(kgame::studio_send(app,22,"steer",now) && !kgame::studio_send(app,22,"duplicate",now) &&
                app.messages.len==4,"exactly one steer, no message before acknowledgement");
            sent=true;
        }
        if app.streams.len==0 || (sent && !kgame::codex_steer_pending(app,22)) { break; }
        sleep_ms(10);
    }
    verify(sent && app.messages.len==5 && app.messages[4].tool_offset==0 && app.messages[4].kar_turn==2 &&
        app.txt(app.messages[4].body)=="steer" && app.txt(app.sessions[1].draft)=="steer","steer owns no Chat draft");
    verify(kgame::studio_stop(app,22,4100) && kgame::studio_retry_prompt(app,22).len==0,"no partial retry after steer");
    verify(kgame::kar_reserve_turn(root,cid,"stale","Codex CLI",bin,dir,"target-model","","",0,1)<0 &&
        kgame::kar_last_turn(chat)==2,"compare saved revision under lock");
    app.sessions[1].kar_turns=1;
    verify(!kgame::studio_send(app,22,"stale",4200) && kgame::kar_last_turn(chat)==2,"stale session");
    app.sessions[1].kar_turns=2;
    verify(kgame::kar_reserve_turn(root,cid,"approve","OpenAI","",dir,"target-model","")==3,"pending HTTP turn");
    let approval=kgame::alloc_id(app);
    app.messages.push(kgame::ChatMsg {id:approval,session_id:22,kar_turn:3,kind:kgame::MsgKind.ToolApproval,..});
    app.agent_loops.push(kgame::LiveAgentLoop {session_id:22,active:true,waiting_approval:true,kar_turn:3,
        approval_msg_id:approval,chat_id:app.sessions[1].kar_chat_id,cwd_path:app.worktrees[1].path,..});
    verify(!kgame::studio_send(app,22,"blocked",4300) && kgame::studio_stop(app,22,4300) &&
        app.messages[5].approval_state==2 && app.agent_loops.len==0 && app.sessions[1].kar_turns==3,
        "stopping a waiting turn rejects its pending approval");
    verify(app.top_view==kgame::TopView.Crew && app.composer_session==21 && app.active_project_id==1 &&
        app.active_worktree_id==11 && app.active_editor_id==kgame::ED_STUDIO &&
        kgame::ed_composer.text=="active draft","Studio dispatch moved focus or modified Chat");
    kgame::out_line("PASS Studio cross-project dispatch, stop, retry, steering and stale-session rejection");
}
