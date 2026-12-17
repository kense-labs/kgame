namespace kgame;
import os;
import std;
import json;
import kgpui;
import kgpui.macos;

// One private mailbox per open game. Only the parent determines where a
// marker belongs. The game cannot provide a filename, session or command.
struct PlayLink {
    task:u64=0, tree:i64= -1, project:i64= -1, sid:i64= -1,
    folder:Span, path:Span, chat:Span, branch:Span, version:Span,
}
struct PlayMark {
    id:i64= -1, tree:i64= -1, project:i64= -1, sid:i64= -1,
    path:Span, chat:Span, branch:Span,
    mode:i64= -1, tick:i64, seconds:i64, x:i64, y:i64, score:i64, life:i64, target:i64, mask:i64, trace:Span, raw:Span, sent:bool=false,
}
let PLAY_MARK_LIMIT:i64=16;

fn play_mode(mode:const u8[:]) -> i64 {
    for i in game_template_ids.len { if mode==game_template_ids[i] { return i; } }
    let three=str_starts_with(mode,"3d-");
    if (!three && !str_starts_with(mode,"2d-")) || !genre_load() { return -1; }
    for i in game_genres.len {
        if mode[3..]==genre_text(genre_catalog.rows[i].slug) { return game_genre_mode(i,three,""); }
    }
    -1
}

fn play_mark_decode(app:AppState&,link:PlayLink,bytes:const u8[:]) -> PlayMark {
    let none=PlayMark {..};
    if bytes.len==0 || bytes.len>8192 || !kgpui::valid_utf8(bytes) { return none; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let r,error=json::parse(bytes,nodes,decoded);
    if error.len!=0 || !r { return none; }
    let mode=play_mode(kar_json_field(r,"mode"));
    let trace=kar_json_field(r,"trace");
    if mode<0 || trace.len>480 || !kgpui::valid_utf8(trace) { return none; }
    for c in trace { if c<32 || c==127 { return none; } }
    let tick,t=json::as_i64(json::member(r,"tick"));
    let seconds,d=json::as_i64(json::member(r,"seconds"));
    let score,s=json::as_i64(json::member(r,"score"));
    let life,l=json::as_i64(json::member(r,"life"));
    let x,a=json::as_i64(json::member(r,"x"));
    let y,b=json::as_i64(json::member(r,"y"));
    let mask,m=json::as_i64(json::member(r,"mask"));
    let g=game_mode_genre(mode);
    let pair=mask>=1024 && mask<=2047 && game_genre_lan(g);
    if !t || !d || !s || !m || seconds<10 || seconds>600 || tick<0 || tick>seconds*20 || mask<0 || (mask>31 && !pair) { return none; }
    var target=5;
    if game_mode_genre(mode)>=0 {
        // Slots 1, 2 and 6 belong to individual mechanics. They may be board
        // state, not coordinates or lives. The replay retains their raw values.
        let goal,has_goal=json::as_i64(json::member(r,"target"));
        target=if has_goal { goal } else { game_mode_spec(mode).target };
        if score<0 || score>1000000000 || target<1 || target>1000000000 { return none; }
    } else if !l || !a || !b || score<0 || score>100 || life<0 || life>100 ||
              x< -32768 || x>32768 || y< -32768 || y>32768 { return none; }
    app.play_serial++;
    PlayMark {id:app.play_serial,tree:link.tree,project:link.project,sid:link.sid,path:link.path,
        chat:link.chat,branch:link.branch,mode:mode,tick:tick,seconds:seconds,score:score,life:life,target:target,x:x,y:y,
        mask:mask,trace:app.put_txt(trace),raw:if json::member(r,"replay") { app.put_txt(bytes) } else { arena_empty() },..}
}

fn play_mark_idx(app:AppState&,id:i64) -> i64 {
    for i in app.play_marks.len { if app.play_marks[i].id==id { return i; } }
    -1
}
fn play_remove(app:AppState&,id:i64) -> bool {
    let i=play_mark_idx(app,id);
    if i<0 { return false; }
    for j in i+1..app.play_marks.len { app.play_marks[j-1]=app.play_marks[j]; }
    let _=app.play_marks.pop();
    if app.play_selected==id { app.play_selected=if app.play_marks.len>0 { app.play_marks[max(0,i-1)].id } else { -1 }; }
    true
}
fn play_queue(app:AppState&,mark:PlayMark) {
    if mark.id<0 { return; }
    if app.play_marks.len>=PLAY_MARK_LIMIT {
        // Preserve a marker currently being edited.
        let victim=if app.play_marks[0].id==app.studio_edit.mark { 1 } else { 0 };
        let _=play_remove(app,app.play_marks[victim].id);
    }
    app.play_marks.push(mark);
    app.play_selected=mark.id;
}

fn play_default_scope(app:AppState&,project:i64) -> i64 {
    var panels:CrewScope[>..<]=[];
    crew_panels(app,panels);
    let found=crew_scope_index(panels,project,-1);
    if found>=0 { return found; }
    if !crew_select(app,0,CrewScope {project:project,..}) { return -1; }
    app.studio_selected[0]= -1;
    app.studio_detail[0]= -1;
    0
}

// Re-entry from a game is explicit (M). Never discard a modal, another
// studio draft, or an IME composition just because the player got focus.
fn play_show_inbox(app:AppState&) {
    app.play_inbox=true;
    if app.studio_edit.slot>=0 || app.github_login_open || app.remove_target>=0 || app.create_modal_open || app.palette_open || app.diff_annotating_line>=0 ||
       ed_composer.composing || ed_studio.composing || app.permission_menu_open || app.model_menu_open ||
       (app.top_view!=TopView.Workspace && app.top_view!=TopView.Crew) { return; }
    if app.top_view==TopView.Workspace && app.active_editor_id!=ED_COMPOSER && app.active_editor_id!=ED_NONE { return; }
    app.top_view=TopView.Crew;
    app.crew_studio=true;
    app.studio_menu= -1;
    app.active_editor_id=ED_NONE;
    app.pty_focused=false;
    app.reset_changes_scroll=true;
}

fn play_release(app:AppState&,link:PlayLink) {
    if link.task!=0 { macos::notify0(macos::system.msg,link.task,macos::selector("release")); }
    let dir=app.txt(link.folder);
    if dir.len==0 { return; }
    let _=delete_file(str(dir,"/mark.json"));
    let _=delete_file(str(dir,"/mark.json.reload"));
    let _=delete_dir(dir);
}
fn play_poll(app:AppState&,now:i64) -> bool {
    if app.play_links.len==0 || now<app.play_poll_at { return false; }
    app.play_poll_at=now+250;
    var changed=false;
    var i=app.play_links.len;
    while i>0 {
        i--;
        let link=app.play_links[i];
        let done=macos::flag0(macos::system.msg,link.task,macos::selector("isRunning"))==0;
        let file=str(app.txt(link.folder),"/mark.json");
        if stat_kind(file,false)==1 {
            var data:u8[>..]=[];
            let valid=market_read_regular(file,8192,data);
            if delete_file(file) && valid {
                let marker=play_mark_decode(app,link,data);
                if marker.id>0 {
                    play_queue(app,marker);
                    play_show_inbox(app);
                    changed=true;
                }
            }
        }
        if done {
            play_release(app,link);
            let last=app.play_links.len-1;
            if i!=last { app.play_links[i]=app.play_links[last]; }
            let _=app.play_links.pop();
            changed=true;
        }
    }
    changed
}

fn play_signature(dir:const u8[:]) -> u8[>..] {
    var version:u8[>..]=[];
    // New projects import the three KX rules modules. Include them in
    // both the foreground reload and the stored playtest report identity.
    for name in ["game.json","game.k","genres/first.k","genres/middle.k","genres/last.k"] {
        let file=str(dir,"/",name);
        var raw:u8[>..]=[];
        if studio_tune_read(file,raw,8388608) {
            format(version,hash(raw));
        } else if name=="game.json" || name=="game.k" || stat_kind(file,false)!=0 {
            return str("");
        } else { version.push('-'); }
        version.push('/');
    }
    version
}
fn play_binding(app:AppState&,tree:i64,sid:i64) -> PlayLink {
    let wi=find_worktree_idx(app,tree);
    if wi<0 { return PlayLink {..}; }
    let w=app.worktrees[wi];
    var link=PlayLink {tree:tree,project:w.project_id,path:w.path,branch:w.branch,..};
    let si=find_session_idx(app,sid);
    if si>=0 && app.sessions[si].worktree_id==tree && !app.sessions[si].archived {
        link.sid=sid;
        link.chat=app.sessions[si].kar_chat_id;
    }
    link
}
