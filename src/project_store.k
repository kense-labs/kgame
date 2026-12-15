namespace kwrok;
import kgpui;
import json;
import os;
import std;

// A named project is an ordered list of local directories. Its first member
// owns one Kar conversation. Other checkouts keep their own chats and drafts.
struct ProjectSet { name:Span, first:i64, count:i64, chat:Span }
let PROJECT_MEMBER_LIMIT:i64=64;
let PROJECT_STORE_LIMIT:i64=2097152;

fn project_store_error(app:AppState&,now:i64,zh:const u8[:],en:const u8[:]) -> bool {
    show_toast(app,tr(app.zh_locale,zh,en),true,now);
    false
}

fn project_store_ready(app:AppState&,now:i64) -> bool {
    if protect_review_draft(app,now) { return false; }
    if talk_input_locked() || ed_composer.composing || ed_commit.composing || ed_code.composing {
        return project_store_error(app,now,"请先完成当前输入","Finish the current input first");
    }
    true
}

fn project_store_path(path:const u8[:]) -> bool {
    if path.len<2 || path.len>4096 || path[0]!='/' || !kgpui::valid_utf8(path) { return false; }
    for c in path { if c<32 || c==127 { return false; } }
    true
}

fn project_store_home() -> u8[>..] {
    var value:u8[>..]=[];
    var home:u8[>..]=[];
    if !env("HOME",value) || !project_store_path(value) || !realpath(value,home) ||
       !project_store_path(home) || !is_dir(home) { return str(""); }
    home
}

fn project_store_private_dir(dir:const u8[:]) -> bool {
    if stat_kind(dir,false)==2 { return true; }
    stat_kind(dir,false)==0 && make_dir(dir) && stat_kind(dir,false)==2 && chmod(dir,448)
}

fn project_store_duplicate(app:AppState&,sets:const ProjectSet[:],name:const u8[:],cid:const u8[:]) -> bool {
    for item in sets {
        let old=app.txt(item.name);
        if (old.len==name.len && str_contains_ci(old,name)) || (cid.len>0 && app.txt(item.chat)==cid) { return true; }
    }
    false
}

fn project_store_record(app:AppState&,out:u8[>..]&,name:const u8[:],cid:const u8[:],paths:const Span[:]) {
    out.append("{\"name\":");
    json::format_string(out,name);
    out.append(",\"chat\":");
    json::format_string(out,cid);
    out.append(",\"paths\":[");
    for i in paths.len {
        if i>0 { out.push(','); }
        json::format_string(out,app.txt(paths[i]));
    }
    out.append("]}");
}

fn project_store_snapshot(app:AppState&,extra:const u8[:]="") -> u8[>..] {
    var out=str("{\"version\":1,\"sets\":[");
    for i in app.project_sets.len {
        let item=app.project_sets[i];
        if i>0 { out.push(','); }
        project_store_record(app,out,app.txt(item.name),app.txt(item.chat),
            app.project_members[item.first..item.first+item.count]);
    }
    if extra.len>0 {
        if app.project_sets.len>0 { out.push(','); }
        out.append(extra);
    }
    out.append("]}\n");
    out
}

fn project_store_read(file:const u8[:],raw:u8[>..]&) -> bool {
    stat_kind(file,false)==1 && stat_size(file,false)<=PROJECT_STORE_LIMIT &&
        read_file(file,raw) && raw.len<=PROJECT_STORE_LIMIT && kgpui::valid_utf8(raw)
}

// Loading a list does not open directories or start sessions. A disconnected
// volume must not prevent users from reopening other members of the group.
fn load_project_sets(app:AppState&) {
    let home=project_store_home();
    let base=str(home,"/.kwrok");
    if home.len==0 || stat_kind(base,false)!=2 { return; }
    var raw:u8[>..]=[];
    if !project_store_read(str(base,"/project_sets.json"),raw) { return; }
    if app.project_sets.len>0 && raw==project_store_snapshot(app) { return; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(raw,nodes,decoded);
    if err.len>0 { return; }
    let version,ok=json::as_i64(json::member(root,"version"));
    if !ok || version!=1 { return; }
    let entries=json::member(root,"sets");
    guard entries else { return; }
    match entries.val { Arr => {}, _ => { return; }, }
    var sets:ProjectSet[>..<]=[];
    var paths:Span[>..<]=[];
    var entry=entries.first;
    while entry {
        let name=kar_json_field(entry,"name");
        let cid=kar_json_field(entry,"chat");
        if !chat_title_valid(name) || trim_slice(name)!=name || !str_starts_with(cid,"chat-") ||
           !kar_valid_id(cid) || project_store_duplicate(app,sets,name,cid) { return; }
        let members=json::member(entry,"paths");
        guard members else { return; }
        match members.val { Arr => {}, _ => { return; }, }
        let first=paths.len;
        var c=members.first;
        while c {
            let path,valid=json::as_string(c);
            if !valid || !project_store_path(path) || paths.len-first>=PROJECT_MEMBER_LIMIT { return; }
            for i in first..paths.len { if app.txt(paths[i])==path { return; } }
            paths.push(app.put_txt(path));
            c .= c.next;
        }
        if paths.len==first { return; }
        sets.push(ProjectSet {app.put_txt(name),first,paths.len-first,app.put_txt(cid)});
        entry .= entry.next;
    }
    app.project_members.clear();
    app.project_members.append(paths);
    app.project_sets.clear();
    app.project_sets.append(sets);
}

fn project_store_directory(app:AppState&,home:const u8[:],path:const u8[:]) -> u8[>..] {
    var dir:u8[>..]=[];
    if home.len==0 || !project_store_path(path) || !realpath(path,dir) || !project_store_path(dir) ||
       !is_dir(dir) || dir==home || str_starts_with(home,str(dir,"/")) || dir==str(home,"/.kwrok") ||
       !ckpt_store_outside(dir,app.txt(app.kar_store_dir)) { return str(""); }
    dir
}

fn project_store_worktree(app:AppState&,dir:const u8[:]) -> i64 {
    let active=find_worktree_idx(app,app.active_worktree_id);
    if active>=0 && same_directory(app.txt(app.worktrees[active].path),dir) { return active; }
    for i in app.worktrees.len { if app.txt(app.worktrees[i].path)==dir { return i; } }
    for i in app.worktrees.len { if same_directory(app.txt(app.worktrees[i].path),dir) { return i; } }
    -1
}

// Register just the requested folder. No repository creation, checkout,
// setup hooks, project-list rewrite or automatic request to a provider.
fn project_store_register(app:AppState&,dir:const u8[:],name:const u8[:]) -> i64 {
    var wi=project_store_worktree(app,dir);
    if wi>=0 { return wi; }
    var pid:i64= -1;
    for p in app.projects {
        if same_directory(app.txt(p.path),dir) { pid=p.id; break; }
    }
    let git=stat_kind(str(dir,"/.git"),false)!=0;
    let label=app.put_txt(name);
    let path=app.put_txt(dir);
    if pid<0 {
        pid=alloc_id(app);
        app.projects.push(ProjectInfo {id:pid,name:label,path:path,is_git:git,member_only:true,..});
    }
    var branch:u8[>..]=[];
    if !git || !git_branch_for_dir(dir,branch) { branch.clear(); branch.append("local"); }
    wi=app.worktrees.len;
    app.worktrees.push(WorktreeInfo {id:alloc_id(app),project_id:pid,name:label,
        branch:app.put_txt(branch),path:path,is_primary:true,..});
    wi
}

// Bind by both immutable Kar id and working directory. Do not replace a
// missing, moved or damaged conversation with another chat from this repo.
fn project_store_chat_ok(store:const u8[:],cid:const u8[:],dir:const u8[:]) -> bool {
    if !kar_valid_id(cid) || !str_starts_with(cid,"chat-") { return false; }
    let chat=str(store,"/",cid);
    let zero=str(chat,"/0");
    var raw:u8[>..]=[];
    if stat_kind(chat,false)!=2 || stat_kind(zero,false)!=1 ||
       stat_size(zero,false)>65536 || !read_file(zero,raw) { return false; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(raw,nodes,decoded);
    if err.len>0 { return false; }
    let turn,ok=json::as_i64(json::member(root,"turn"));
    ok && turn==0 && kar_json_field(root,"chat")==cid && kar_json_field(root,"status")=="ready" &&
        kar_json_field(root,"cwd")==dir
}

fn project_store_activate(app:AppState&,wi:i64,cid:const u8[:],now:i64,spawn:bool,created:SessionInfo) -> bool {
    let wid=app.worktrees[wi].id;
    var loaded=false;
    for s in app.sessions { if s.worktree_id==wid { loaded=true; break; } }
    // On first opening this checkout, load all its existing histories together
    // with the new (already listed) chat. Otherwise append only the new one.
    if !loaded {
        let _=load_kar_chats_for_worktree(app,wid,str(app.txt(app.worktrees[wi].path)));
        app.kar_total_chats=count_kar_store_chats(app.txt(app.kar_store_dir));
    } else if created.id>0 { app.sessions.push(created); }
    var sid:i64= -1;
    if cid.len>0 {
        for s in app.sessions {
            if s.worktree_id==wid && app.txt(s.kar_chat_id)==cid { sid=s.id; break; }
        }
        if sid<0 { return project_store_error(app,now,"找不到项目对话","The project chat is unavailable"); }
    }
    close_popovers(app);
    if app.active_worktree_id!=wid { switch_active_worktree(app,wid,now,spawn); }
    if app.active_worktree_id!=wid { return false; }
    app.top_view=TopView.Workspace;
    app.apps_fullscreen=false;
    if sid<0 { return true; }
    for tab in app.tabs {
        if tab.kind==PaneKind.Chat && tab.session_id==sid && tab.worktree_id==wid { return select_tab(app,tab.id,now); }
    }
    let s=app.sessions[find_session_idx(app,sid)];
    let tid=ensure_pane_tab(app,app.focused_group,PaneKind.Chat,str(app.txt(s.title)),s.provider,s.id,-1);
    select_tab(app,tid,now)
}

fn open_project_member(app:AppState&,index:i64,member:i64,now:i64,spawn:bool=true) -> bool {
    if index<0 || index>=app.project_sets.len || !project_store_ready(app,now) { return false; }
    let item=app.project_sets[index];
    if member<0 || member>=item.count || item.first<0 || item.first+member>=app.project_members.len { return false; }
    let path=app.txt(app.project_members[item.first+member]);
    let home=project_store_home();
    let dir=project_store_directory(app,home,path);
    let store=app.txt(app.kar_store_dir);
    if dir.len==0 || dir!=path || !project_store_path(store) || !is_dir(store) {
        return project_store_error(app,now,"项目目录不可用，请检查本地路径","Project folder unavailable. Check the local path.");
    }
    let cid=if member==0 { str(app.txt(item.chat)) } else { str("") };
    if member==0 && !project_store_chat_ok(store,cid,dir) {
        return project_store_error(app,now,"项目对话已丢失或与目录不匹配","The project chat is missing or belongs to a different folder");
    }
    let empty=str_starts_with(dir,str(home,"/.kwrok/project-folders/"));
    let label=if empty { app.txt(item.name) } else { path_basename(dir) };
    let wi=project_store_register(app,dir,str(label));
    project_store_activate(app,wi,cid,now,spawn,SessionInfo {..})
}

// The caller holds the project directory lock. Stage both records before
// publishing either. Until the list rename succeeds the new conversation
// stays locked and can be rolled back without touching any existing chat.
fn project_store_publish(app:AppState&,file:const u8[:],store:const u8[:],title:const u8[:],
                         members:const Span[:],chat:SessionInfo&) -> bool {
    let b=app.provider_cfg.active_backend;
    if b<0 || b>=BACKEND_COUNT { return false; }
    let preference=default_model_span(app,b);
    let model=if preference.len>0 { str(app.txt(preference)) } else { str(backend_default_model(b)) };
    let stage=str(store,"/.project-",getpid(),"-",time_ns());
    if stat_kind(stage,false)!=0 || !make_dir(stage) { return false; }
    var cid:u8[>..]=[];
    defer kar_discard_clone_stage(stage,cid);
    if !chmod(stage,448) || !kar_create_chat(stage,backend_name(b),runtime_bin_for_backend(app,b),
            app.txt(members[0]),model,cid) { return false; }
    let sid=alloc_id(app);
    app.sessions.push(SessionInfo {id:sid,worktree_id: -1,kar_chat_id:app.put_txt(cid),
        provider:backend_to_provider(b),model:app.put_txt(model),title:app.put_txt(title),
        age:app.put_txt("new"),last_activity_s:time_ns()/1000000000,custom_title:true,..});
    let prepared=kar_stage_fork_preferences(app,app.sessions.len-1,stage);
    chat=app.sessions[app.sessions.len-1];
    let _=app.sessions.pop();
    if !prepared { return false; }
    var record:u8[>..]=[];
    project_store_record(app,record,title,cid,members);
    let next=project_store_snapshot(app,record);
    let pending=str(file,".",cid);
    if next.len>PROJECT_STORE_LIMIT || stat_kind(pending,false)!=0 || !write_file_atomic(pending,next) { return false; }
    defer { let _=delete_file(pending); }
    let source=str(stage,"/",cid);
    let destination=str(store,"/",cid);
    let lock=kar_lock_dir(source);
    if lock<0 { return false; }
    defer kar_unlock_fd(lock);
    if !chmod(pending,384) || stat_kind(destination,false)!=0 || !rename_file(source,destination) { return false; }
    if !rename_file(pending,file) {
        let _=rename_file(destination,source);
        return false;
    }
    let _=write_file_atomic(str(store,"/latest"),cid);
    true
}

fn create_project_set(app:AppState&,name:const u8[:],paths:const Span[:],now:i64,spawn:bool=true) -> bool {
    if !project_store_ready(app,now) { return false; }
    let title=str(trim_slice(name));
    if !chat_title_valid(title) {
        return project_store_error(app,now,"请输入有效的项目名称","Enter a valid project name");
    }
    if project_store_duplicate(app,app.project_sets,title,"") {
        return project_store_error(app,now,"已有同名项目，请更换名称","A project with that name already exists");
    }
    if paths.len>PROJECT_MEMBER_LIMIT {
        return project_store_error(app,now,"一个项目最多选择 64 个目录","Choose up to 64 folders per project");
    }
    let home=project_store_home();
    let base=str(home,"/.kwrok");
    let store=str(app.txt(app.kar_store_dir));
    if home.len==0 || !project_store_path(store) || !is_dir(store) {
        return project_store_error(app,now,"项目或聊天存储目录不可用","Project or chat storage is unavailable");
    }
    var members:Span[>..<]=[];
    for path in paths {
        let dir=project_store_directory(app,home,app.txt(path));
        if dir.len==0 {
            return project_store_error(app,now,"所选目录不可用，请重新选择","A selected folder is unavailable. Select it again.");
        }
        for old in members {
            if app.txt(old)==dir {
                return project_store_error(app,now,"请勿重复选择同一目录","The same folder was selected more than once");
            }
        }
        members.push(if app.txt(path)==dir { path } else { app.put_txt(dir) });
    }
    if !project_store_private_dir(base) {
        return project_store_error(app,now,"无法访问项目配置目录","Cannot access project settings");
    }
    let lock=kar_lock_dir(base);
    if lock<0 { return project_store_error(app,now,"项目正在保存，请稍后重试","Projects are being saved. Try again shortly."); }
    defer kar_unlock_fd(lock);
    let file=str(base,"/project_sets.json");
    var raw:u8[>..]=[];
    if (stat_kind(file,false)==0 && app.project_sets.len!=0) ||
       (stat_kind(file,false)!=0 && (!project_store_read(file,raw) || raw!=project_store_snapshot(app))) {
        return project_store_error(app,now,"项目列表已更改或无法读取，请重新加载","The project list changed or could not be read. Reload before saving.");
    }
    var empty:u8[>..]=[];
    var saved=false;
    defer if !saved && empty.len>0 { let _=delete_dir(empty); }
    if paths.len==0 {
        // A title is a display label, never a path component.
        let folders=str(base,"/project-folders");
        let dir=str(folders,"/p-",time_ns(),"-",getpid());
        if !project_store_private_dir(folders) || stat_kind(dir,false)!=0 || !make_dir(dir) {
            return project_store_error(app,now,"无法创建项目文件夹","Cannot create the project folder");
        }
        empty.append(dir);
        if stat_kind(dir,false)!=2 || !chmod(dir,448) {
            return project_store_error(app,now,"无法保护项目文件夹","Cannot secure the project folder");
        }
        members.push(app.put_txt(dir));
    }
    var chat=SessionInfo {..};
    if !project_store_publish(app,file,store,title,members,chat) {
        return project_store_error(app,now,"无法保存项目和对话","Could not save the project and its chat");
    }
    saved=true;
    app.project_sets.push(ProjectSet {chat.title,app.project_members.len,members.len,chat.kar_chat_id});
    app.project_members.append(members);
    app.kar_total_chats++;
    let dir=str(app.txt(members[0]));
    let wi=project_store_register(app,dir,if paths.len==0 { title[..] } else { path_basename(dir) });
    chat.worktree_id=app.worktrees[wi].id;
    project_store_activate(app,wi,str(app.txt(chat.kar_chat_id)),now,spawn,chat)
}
