namespace kgame;
import std;
import os;
import json;
import kgpui;
import math;

// The draft belongs to the parent chat. Only an explicit press on the
// reviewed batch can launch jobs. Every child gets a separate Kar history.
let ACT_MULTITASK:i64=865;
let ACT_TASK_EDIT:i64=866;
let ACT_TASK_START:i64=867;
let ACT_TASK_REVIEW:i64=868;
let ACT_TASK_EXIT:i64=869;
let TASK_BATCH_LIMIT:i64=8;
struct TaskPreview {
    owner:i64= -1, worktree:i64= -1, revision:i64= -1,
    backend:i64= -1, model:Span, endpoint:Span, permission:PermissionMode,
    count:i64=0, lines:Span[8]=[Span {0,0};8],
    project:i64= -1,base:Span,isolated:bool=false,studio:bool=false,
}
struct TaskMotion {
    owner:i64= -1, since:i64= -1000, from:f32=0, on:bool=false,
}
fn task_mix(app:AppState&,sid:i64,on:bool,now:i64) -> f32 {
    let m=app.task_motion;
    let target:f32=if on { 1 } else { 0 };
    if app.reduced_motion || m.owner!=sid || m.on!=on { return target; }
    let t=cubic_progress((now-m.since)/150.0,0.165,0.84,0.44,1);
    m.from+(target-m.from)*t
}
fn task_mode(app:AppState&,si:i64,on:bool,now:i64) {
    let s=app.sessions[si];
    let from=task_mix(app,s.id,s.multitask,now);
    app.task_motion=TaskMotion {s.id,now,from,on};
    if on {
        app.sessions[si].canvas_pending=false;
        app.sessions[si].planning=false;
        app.sessions[si].draft_mode=DraftMode.Normal;
    }
    app.sessions[si].multitask=on;
    app.task_preview=TaskPreview {..};
    app.pty_focused=false;
    app.active_editor_id=ED_COMPOSER;
}
fn task_owner(app:AppState&) -> i64 {
    let sid=model_owner(app);
    if sid<0 || sid!=app.composer_session || app.permission_menu_open || app.model_menu_open { return -1; }
    let si=find_session_idx(app,sid);
    if si<0 || app.sessions[si].worktree_id!=app.active_worktree_id { return -1; }
    si
}
fn task_command(text:const u8[:]) -> bool {
    let cmd="/multitask";
    str_starts_with(text,cmd) && (text.len==cmd.len || text[cmd.len]<=32)
}
fn task_review_open(app:AppState&,sid:i64) -> bool {
    sid>=0 && app.task_preview.owner==sid && app.task_preview.revision==ed_composer.revision &&
        app.task_preview.worktree==app.active_worktree_id && app.composer_session==sid
}
fn task_endpoint(app:AppState&,b:i64) -> const u8[:] {
    if b>=6 { return runtime_bin_for_backend(app,b); }
    if b==5 { return app.txt(app.provider_cfg.ollama_url); }
    app.txt(app.provider_cfg.endpoints[b])
}
fn task_blocker(app:AppState&,p:TaskPreview) -> const u8[:] {
    let zh=app.zh_locale;
    if p.permission==PermissionMode.PlanOnly {
        return tr(zh,"仅规划模式下无法启动并行任务，请返回编辑并检查权限。","Plan only is on. Return to the editor to review permissions.");
    }
    if p.isolated && p.base.len==0 {
        return tr(zh,"没有可用的起始提交。请先提交或明确选择共享目录。","No base commit. Create a commit or explicitly choose a shared directory.");
    }
    if p.isolated && checkout_count(app)+p.count>32 {
        return tr(zh,"请等候当前工作树创建完成。","Wait for the current worktrees to finish setting up.");
    }
    if !backend_is_ready(app,p.backend) || !usable_model_id(app,p.backend,app.txt(p.model)) {
        return tr(zh,"模型暂不可用，请返回编辑并选择可用模型。","Model unavailable. Return to the editor and choose a configured model.");
    }
    if app.kar_store_dir.len==0 { return tr(zh,"无法保存独立对话。","Chat storage is unavailable."); }
    ""
}
fn task_parse_lines(p:TaskPreview&,text:const u8[:],zh:bool) -> const u8[:] {
    p.count=0;
    var start=0;
    for i in 0..text.len+1 {
        if i<text.len && text[i]!='\n' && text[i]!='\r' { continue; }
        let line=trim_slice(text[start..i]);
        let offset=start;
        start=i+1;
        if line.len==0 { continue; }
        if line[0]=='/' {
            p.count=0;
            return tr(zh,"多任务仅接受任务描述，请移除斜杠命令","Remove slash commands before starting tasks");
        }
        if p.count>=TASK_BATCH_LIMIT {
            p.count=0;
            return tr(zh,"每次最多并行 8 项任务","Review up to 8 tasks at once");
        }
        p.lines[p.count]=Span {offset,i-offset};
        p.count++;
    }
    ""
}
fn task_review(app:AppState&,si:i64,now:i64) -> bool {
    let s=app.sessions[si];
    if !s.multitask || ed_composer.composing || session_running(app,s.id) { return false; }
    let b=chat_backend(app,s.id);
    if b<0 || b>=BACKEND_COUNT { return false; }
    var p=TaskPreview {owner:s.id,worktree:s.worktree_id,revision:ed_composer.revision,backend:b,permission:s.permission,..};
    let error=task_parse_lines(p,ed_composer.text,app.zh_locale);
    if error.len>0 { show_toast(app,error,true,now); return true; }
    if p.count==0 { return false; }
    p.model=app.put_txt(str(menu_model(app,s.id,b)));
    p.endpoint=app.put_txt(str(task_endpoint(app,b)));
    prepare_task_scope(app,p);
    app.task_preview=p;
    app.active_editor_id=ED_NONE;
    app.text_drag.id=ED_NONE;
    return true;
}
fn task_line(p:TaskPreview,i:i64) -> const u8[:] {
    let span=p.lines[i];
    if p.studio { return trim_slice(ed_studio.text[span.start..span.start+span.len]); }
    trim_slice(ed_composer.text[span.start..span.start+span.len])
}
// kar_create_chat advances latest. Keep that write private until a stream
// actually starts, so a failed retry cannot displace an earlier task.
fn prepare_task_chat(app:AppState&,p:TaskPreview,store:const u8[:],dir:const u8[:],cid:u8[>..]&) -> bool {
    let bin=runtime_bin_for_backend(app,p.backend);
    if p.backend>=6 && (!file_exists(bin) || (stat_mode(bin,true)&73)==0) { return false; }
    if store.len==0 || !make_dir(store) { return false; }
    let stage=str(store,"/.task-",getpid(),"-",time_ns());
    if stat_kind(stage,false)!=0 || !make_dir(stage) { return false; }
    defer {
        let _=delete_file(str(stage,"/latest"));
        let _=delete_dir(stage);
    }
    if !chmod(stage,448) { return false; }
    let created=kar_create_chat(stage,backend_name(p.backend),bin,dir,app.txt(p.model),cid);
    if !kar_valid_id(cid) { return false; }
    let chat=str(stage,"/",cid);
    let dest=str(store,"/",cid);
    if created && chmod(chat,448) && stat_kind(dest,false)==0 && rename_file(chat,dest) { return true; }
    let _=delete_file(str(chat,"/0"));
    let _=delete_dir(chat);
    false
}
// Discard only this launch's empty chat or its own unsent reservation.
// Never remove a turn another Kar writer has started or completed.
fn discard_task_chat(store:const u8[:],cid:const u8[:],prompt:const u8[:],reserved:bool) {
    let dir=str(store,"/",cid);
    let lock=kar_lock_dir(dir);
    if lock<0 { return; }
    defer kar_unlock_fd(lock);
    let n=kar_last_turn(dir);
    if n==1 && reserved {
        let file=str(dir,"/1");
        var data:u8[>..]=[];
        var nodes:json::Node[>..]=[];
        var decoded:u8[>..]=[];
        if !read_file(file,data) { return; }
        let rec,err=json::parse(data,nodes,decoded);
        if err.len>0 || !str_eq(kar_json_field(rec,"chat"),cid) || !str_eq(kar_json_field(rec,"prompt"),prompt) { return; }
        let status=kar_json_field(rec,"status");
        if status!="pending" && status!="acknowledged" { return; }
        if !delete_file(file) { return; }
    } else if n!=0 { return; }
    let _=delete_file(str(dir,"/preferences.json"));
    let _=delete_file(str(dir,"/0"));
    let _=delete_dir(dir);
}
fn launch_task(app:AppState&,p:TaskPreview,group:i64,prompt:const u8[:],dir:const u8[:],now:i64) -> bool {
    let store=str(app.txt(app.kar_store_dir));
    var cid:u8[>..]=[];
    if !prepare_task_chat(app,p,store,dir,cid) { return false; }
    let sid=alloc_id(app);
    let prov=backend_to_provider(p.backend);
    app.sessions.push(SessionInfo {
        id:sid,worktree_id:p.worktree,kar_chat_id:app.put_txt(cid),provider:prov,model:p.model,
        title:app.put_txt(tr(app.zh_locale,"任务","Task")),age:app.put_txt("new"),
        permission:p.permission,production_task:p.studio,task_group:group,..
    });
    let ci=app.sessions.len-1;
    let before=app.messages.len;
    var launched=false;
    if save_chat_preferences(app,ci) {
        app.messages.push(ChatMsg {id:alloc_id(app),session_id:sid,kind:MsgKind.UserPrompt,provider:prov,
            title:app.put_txt("You"),body:app.put_txt(prompt),timestamp:app.put_txt("now"),expanded:true,..});
        launched=run_assistant_turn(app,sid,prompt,dir,now);
    }
    if !launched {
        let reserved=app.messages.len>before && app.messages[before].kar_turn==1;
        while app.messages.len>before { let _=app.messages.pop(); }
        let _=app.sessions.pop();
        discard_task_chat(store,cid,prompt,reserved);
        return false;
    }
    app.sessions[ci].title=app.put_txt(prompt[..utf8_limit(prompt,64)]);
    app.kar_total_chats++;
    let _=write_file_atomic(str(store,"/latest"),cid);
    true
}
// A project pin owns its batch directly. Only chat pins have a parent transcript.
fn task_batch_note(app:AppState&,p:TaskPreview,group:i64,now:i64) {
    if p.owner<=0 { return; }
    if !p.studio { dock_composer(app,p.owner,now); }
    app.messages.push(ChatMsg {id:group,session_id:p.owner,kind:MsgKind.SystemNote,provider:backend_to_provider(p.backend),
        title:app.put_txt(tr(app.zh_locale,"并行任务","Parallel tasks")),meta:p.model,expanded:true,task_group:group,..});
}
fn launch_shared_tasks(app:AppState&,p:TaskPreview,dir:const u8[:],now:i64) -> i64 {
    let group=alloc_id(app);
    var sent=0;
    for i in p.count {
        let prompt=str(task_line(p,i));
        if !launch_task(app,p,group,prompt,dir,now) { break; }
        sent++;
    }
    if sent>0 { task_batch_note(app,p,group,now); }
    sent
}
fn studio_launch_batch(app:AppState&,p:TaskPreview,now:i64) -> i64 {
    if !p.studio || p.count<=0 || p.count>TASK_BATCH_LIMIT || ed_studio.composing { return 0; }
    let wi=find_worktree_idx(app,p.worktree);
    if wi<0 || app.worktrees[wi].project_id!=p.project { return 0; }
    if p.owner!= -1 {
        let si=find_session_idx(app,p.owner);
        if si<0 || app.sessions[si].archived || app.sessions[si].worktree_id!=p.worktree { return 0; }
    }
    if p.isolated { return if queue_task_checkouts(app,p,now) { p.count } else { 0 }; }
    // Launching a task can grow the app arena, so hold a private copy across the loop.
    let dir=str(app.txt(app.worktrees[wi].path));
    if !is_dir(dir) { return 0; }
    launch_shared_tasks(app,p,dir,now)
}
fn start_tasks(app:AppState&,si:i64,now:i64) -> bool {
    let p=app.task_preview;
    let s=app.sessions[si];
    let zh=app.zh_locale;
    if !s.multitask || !task_review_open(app,s.id) || ed_composer.composing || session_running(app,s.id) || p.count<=0 { return false; }
    let blocked=task_blocker(app,p);
    if blocked.len>0 { show_toast(app,blocked,true,now); return true; }
    let wi=find_worktree_idx(app,p.worktree);
    if wi<0 || !is_dir(app.txt(app.worktrees[wi].path)) || s.permission!=p.permission ||
       chat_backend(app,s.id)!=p.backend || !str_eq(menu_model(app,s.id,p.backend),app.txt(p.model)) ||
       !str_eq(task_endpoint(app,p.backend),app.txt(p.endpoint)) {
        app.task_preview=TaskPreview {..};
        app.active_editor_id=ED_COMPOSER;
        show_toast(app,tr(zh,"工作树或模型设置有变，请重新确认","Review the workspace and model again"),true,now);
        return true;
    }
    if p.isolated { return queue_task_checkouts(app,p,now); }
    let dir=str(app.txt(app.worktrees[wi].path));
    app.task_preview=TaskPreview {..};
    app.active_editor_id=ED_COMPOSER;
    let sent=launch_shared_tasks(app,p,dir,now);
    if sent==p.count { editor_set(ED_COMPOSER,""); }
    else {
        // Keep the failed line and every following line exactly as typed.
        // A retry must not re-send tasks that have already started.
        if sent>0 { editor_set(ED_COMPOSER,str(ed_composer.text[p.lines[sent].start..])); }
        show_toast(app,tr(zh,"部分任务未启动，未发送内容已保留","Could not start all tasks. Unsent text was kept."),true,now);
    }
    true
}
fn multitask_action(app:AppState&,act:i64,now:i64) -> bool {
    let si=task_owner(app);
    if si<0 || ed_composer.composing { return false; }
    let s=app.sessions[si];
    if act==ACT_MULTITASK || act==ACT_TASK_EXIT {
        task_mode(app,si,act==ACT_MULTITASK,now);
        return true;
    }
    if act==ACT_TASK_REVIEW { return task_review(app,si,now); }
    if act==ACT_ISOLATE_TASKS || act==ACT_SHARE_TASKS {
        if !task_review_open(app,s.id) || app.task_preview.project<0 { return false; }
        app.task_preview.isolated=act==ACT_ISOLATE_TASKS;
        return true;
    }
    if act==ACT_TASK_EDIT {
        app.task_preview=TaskPreview {..};
        app.active_editor_id=ED_COMPOSER;
        return true;
    }
    if act==ACT_TASK_START { return start_tasks(app,si,now); }
    false
}
