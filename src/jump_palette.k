namespace kgame;
import std;
import kgpui;
import dictionary;
import src.jump_activity;
import src.jump_input;
import src.ui.jump_palette;

// All new commands are local to the jump dialog. Project slots refer to the
// immutable snapshot below, never to a row number or a mutable project index.
let ACT_JUMP_FILTER:i64=99000000;
let ACT_JUMP_CLEAR:i64=99000001;
let ACT_JUMP_ALL:i64=99000002;
let ACT_JUMP_RECENT:i64=99000003;
let ACT_JUMP_TABS:i64=99000004;
let ACT_JUMP_TREES:i64=99000005;
let ACT_JUMP_DISMISS:i64=99000006;
let ACT_JUMP_PROJECT:i64=99100000;
let ACT_JUMP_SCOPE:i64=99200000;
let ACT_JUMP_REMOVE:i64=99300000;
let ACT_JUMP_CLICK:i64=99500000;
let JUMP_RECENT_LIMIT:i64=6;
let JUMP_PREVIEW:i64=3;
let JUMP_PAGE:i64=20;
let JUMP_LIMIT:i64=200;

fn jump_active(app:AppState&) -> bool { app.palette_open && app.picker==Picker.Jump }
fn jump_action_id(act:i64) -> bool { act>=ACT_JUMP_FILTER && act<100000000 }

struct JumpTree {
    id:i64, project:i64, name:Span, branch:Span, repo:Span,
}
struct JumpHit {
    action:i64, wi:i64, name:Span, icon:i64,
    extra:Span=Span {0,0}, reference:Span=Span {0,0},
    session:i64= -1, doc:i64= -1,
    at:i64= -1, visited:i64=0, score:i64=0, order:i64=0,
}
root struct JumpPalette {
    projects:ProjectInfo[>..<], scope:i64[>..<],
    trees:JumpTree[>..<], worktrees:JumpHit[>..<],
    tabs:JumpHit[>..<], recent:JumpHit[>..<],
    query:u8[>..], saved:u8[>..],
    selection:kgpui::Selection=kgpui::Selection {0,0}, restore:i64= -1,
    filter:bool=false, shortcuts:i64=0,
    all_recent:bool=false, more_tabs:i64=0, more_trees:i64=0,
    expanding:i64=0, first:i64=0, generation:i64=0,
    pointer:kgpui::Point=kgpui::Point {-1,-1},
}
var jump=JumpPalette {..};

fn jump_collapse() {
    jump.all_recent=false;
    jump.more_tabs=0;
    jump.more_trees=0;
    jump.expanding=0;
    jump.first=0;
}
fn jump_reset(app:AppState&) {
    jump.projects.clear();
    jump.scope.clear();
    jump.trees.clear();
    jump.worktrees.clear();
    jump.tabs.clear();
    jump.recent.clear();
    jump.query.clear();
    jump.saved.clear();
    jump.restore= -1;
    jump.filter=false;
    jump.shortcuts=0;
    jump.pointer=kgpui::Point {-1,-1};
    jump_collapse();
    app.text_drag.id=ED_NONE;
}
fn jump_scope_index(pid:i64) -> i64 {
    for i in jump.scope.len { if jump.scope[i]==pid { return i; } }
    -1
}
fn jump_in_scope(pid:i64) -> bool { jump.scope.len==0 || jump_scope_index(pid)>=0 }

fn jump_before(a:JumpHit,b:JumpHit) -> bool {
    if a.score!=b.score { return a.score>b.score; }
    if a.at!=b.at { return a.at>b.at; }
    if a.visited!=b.visited { return a.visited>b.visited; }
    a.order<b.order
}
fn jump_recent(hit:JumpHit, badge:JumpBadge, current:bool) {
    if current && (badge==JumpBadge.Idle || badge==JumpBadge.Done) { return; }
    var row=hit;
    row.score=jump_priority(badge);
    row.order=jump.recent.len;
    jump.recent.push(row);
}

// Snapshot stable targets, attention rank and focus times across *all* repos.
// Tab, clearing a query, and expanding a list must not resample the order.
// The row renderer still reads the current live badge from the session/PTY.
fn jump_snapshot(app:AppState&) {
    jump_reset(app);
    for p in app.projects {
        if jump.projects.len>=ACT_JUMP_SCOPE-ACT_JUMP_PROJECT { break; }
        jump.projects.push(p);
    }
    // "Current worktree" is the only local sidebar filter with repo scope.
    // Collapsed, unread and archived views are visibility toggles, not scope.
    let active=find_worktree_idx(app,app.active_worktree_id);
    if app.sidebar_chat_filter==1 && active>=0 {
        let pid=app.worktrees[active].project_id;
        if find_project_idx(app,pid)>=0 { jump.scope.push(pid); }
    }
    var tree_index=dictionary<i64,i64> {..};
    var history=dictionary<i64,i64> {..};
    for i in app.wt_back.len { let _=history.insert(app.wt_back[i],i+1); }
    for i in app.wt_forward.len { let _=history.insert(app.wt_forward[i],app.wt_back.len+i+1); }
    let _=history.insert(app.active_worktree_id,app.wt_back.len+app.wt_forward.len+1);
    for wt in app.worktrees {
        let pi=find_project_idx(app,wt.project_id);
        let repo=if pi>=0 { app.projects[pi].name } else { arena_empty() };
        let i=jump.trees.len;
        let _=tree_index.insert(wt.id,i);
        jump.trees.push(JumpTree {wt.id,wt.project_id,wt.name,wt.branch,repo});
        let action=ACT_SELECT_WT_BASE+wt.id;
        let h=history.get(wt.id);
        jump.worktrees.push(JumpHit {action:action,wi:i,name:wt.name,icon:ICON_BRANCH,
            at:jump_record(action).at,visited:if h { h } else { 0 },order:i,..});
    }
    let current=if app.top_view==TopView.Workspace && !app.floating_terminal_open {
        active_tab_id_for_group(app,app.focused_group)
    } else { -1 };
    var sessions=dictionary<i64,i64> {..};
    var open=dictionary<i64,i64> {..};
    for i in app.sessions.len { let _=sessions.insert(app.sessions[i].id,i); }
    for t in app.tabs {
        let wi=tree_index.get(t.worktree_id);
        guard wi else { continue; }
        let action=ACT_SELECT_TAB_BASE+t.id;
        var hit=JumpHit {action:action,wi:wi,name:t.title,icon:pane_kind_icon(t),reference:t.reference,
            at:jump_record(action).at,visited:t.visited,order:jump.tabs.len,..};
        if !history.get(t.worktree_id) { jump.worktrees[wi].visited=max(jump.worktrees[wi].visited,t.visited); }
        if t.kind==PaneKind.Chat {
            let si=sessions.get(t.session_id);
            guard si else { continue; }
            let s=app.sessions[si];
            if s.archived || s.worktree_id!=t.worktree_id { continue; }
            hit.session=s.id;
            hit.extra=s.title;
            if hit.name.len==0 { hit.name=s.title; }
            let prior=open.get(s.id);
            if !prior || t.id==current || (jump.tabs[prior].action!=ACT_SELECT_TAB_BASE+current && t.visited>jump.tabs[prior].visited) {
                let _=open.insert(s.id,jump.tabs.len);
            }
        } else if t.kind==PaneKind.Terminal {
            var recent=hit;
            recent.at=max(hit.at,jump_record(ACT_SELECT_SHELL+selected_shell(app,t.id)).at);
            jump_recent(recent,jump_terminal_badge(app,t),t.id==current);
        } else if t.kind==PaneKind.Editor && t.file_idx>=0 && t.file_idx<app.documents.len {
            hit.extra=app.documents[t.file_idx].path;
            hit.doc=t.file_idx;
        } else if t.kind==PaneKind.Browser {
            let i=web_index(app,t.id);
            if i>=0 { hit.extra=app.web_tabs[i].url; }
        }
        jump.tabs.push(hit);
    }
    // A conversation can be open in multiple panes. Keep every real tab for
    // title/ID searches, but only one destination in the recent-session list.
    for s in app.sessions {
        let wi=tree_index.get(s.worktree_id);
        guard wi else { continue; }
        if s.archived { continue; }
        let action=ACT_SELECT_SESS_BASE+s.id;
        let tab=open.get(s.id);
        var hit=if tab { jump.tabs[tab] } else {
            JumpHit {action:action,wi:wi,name:s.title,icon:ICON_MSG_SQUARE,session:s.id,order:jump.tabs.len,..}
        };
        if s.title.len>0 { hit.name=s.title; }
        hit.at=max(hit.at,jump_record(action).at);
        if !tab { jump.tabs.push(hit); }
        jump_recent(hit,jump_chat_badge(app,s),hit.action==ACT_SELECT_TAB_BASE+current);
    }
    sort(jump.recent) { a,b=>jump_before(a,b) };
    sort(jump.worktrees) { a,b=>jump_before(a,b) };
}

fn jump_repo_path(app:AppState&,tree:JumpTree) -> u8[>..] {
    let repo=app.txt(tree.repo);
    let name=app.txt(tree.name);
    let branch=app.txt(tree.branch);
    let part=if (name.len==0 || name==repo) && branch.len>0 { branch } else { name };
    if repo.len==0 || repo==part { return str(part); }
    if part.len==0 { return str(repo); }
    str(repo,"/",part)
}
fn jump_offer(app:AppState&,hit:JumpHit) {
    let tree=jump.trees[hit.wi];
    var location=jump_repo_path(app,tree);
    let name=app.txt(hit.name);
    if hit.icon==ICON_BRANCH {
        let branch=app.txt(tree.branch);
        let repo=app.txt(tree.repo);
        location.clear();
        if repo!=name { location.append(repo); }
        if branch.len>0 && branch!=name {
            if location.len>0 { location.push('/'); }
            location.append(branch);
        }
    } else if hit.doc>=0 && hit.extra.len>0 {
        let parent=path_dirname(app.txt(hit.extra));
        if parent.len>0 && parent!="." {
            if location.len>0 { location.append(" · "); }
            location.append(parent);
        }
    }
    let title=if name.len>0 { name } else if hit.session>0 { tr(app.zh_locale,"新对话","New chat") }
        else if hit.icon==ICON_TERMINAL { tr(app.zh_locale,"终端","Terminal") } else { app.txt(tree.branch) };
    offer_pick(app,"",title,location,hit.icon,hit.action,hit.score);
}
fn jump_projects(app:AppState&,q:const u8[:]) {
    let zh=app.zh_locale;
    if jump.filter && q.len==0 {
        offer_pick(app,"",tr(zh,"所有项目","All projects"),"",ICON_FILES,ACT_JUMP_ALL);
    }
    for i in jump.projects.len {
        let p=jump.projects[i];
        if !jump.filter && !jump_in_scope(p.id) { continue; }
        let title=app.txt(p.name);
        if pick_score(q,title,"")<0 { continue; }
        let prefix=if jump.filter { ACT_JUMP_SCOPE } else { ACT_JUMP_PROJECT };
        offer_pick(app,"",title,if jump.filter { "" } else { tr(zh,"项目","Project") },ICON_FOLDER,prefix+i);
    }
}
fn jump_recent_results(app:AppState&) -> i64 {
    var count=0;
    var reveal= -1;
    for hit in jump.recent {
        if !jump_in_scope(jump.trees[hit.wi].project) { continue; }
        if count<JUMP_RECENT_LIMIT || jump.all_recent {
            jump_offer(app,hit);
            if count==JUMP_RECENT_LIMIT && jump.expanding==ACT_JUMP_RECENT { reveal=hit.action; }
        }
        count++;
    }
    jump.shortcuts=min(count,JUMP_RECENT_LIMIT);
    if count>JUMP_RECENT_LIMIT && !jump.all_recent { jump_more(app,ACT_JUMP_RECENT,count-JUMP_RECENT_LIMIT); }
    var trees=0;
    for hit in jump.worktrees {
        if !jump_in_scope(jump.trees[hit.wi].project) || (hit.at<0 && hit.visited<=0) { continue; }
        jump_offer(app,hit);
        trees++;
        if trees>=5 { break; }
    }
    jump_projects(app,"");
    reveal
}

fn jump_more(app:AppState&,act:i64,n:i64) {
    let zh=app.zh_locale;
    let label=if act==ACT_JUMP_TABS { tr(zh,"查看更多标签页","See more tabs") }
        else if act==ACT_JUMP_TREES { tr(zh,"查看更多工作树","See more worktrees") }
        else { tr(zh,"查看更多","See more") };
    let detail=if zh { str("还有 ",n," 项") } else { str(n," more") };
    offer_pick(app,"",label,detail,ICON_CHEVRON_DOWN,act);
}
fn jump_aliases(icon:i64) -> const u8[:] {
    if icon==ICON_TERMINAL { return "terminal shell 终端"; }
    if icon==ICON_BROWSER { return "browser web 浏览器 网页"; }
    if icon==ICON_FILE { return "editor file 编辑器 文件"; }
    if icon==ICON_DIFF { return "diff changes 变更 差异"; }
    "chat agent session 聊天 对话 会话 智能体"
}

// Match cached content only. A jump search never visits a path, starts a PTY,
// loads a web page, or copies matched lines into the result/AX strings.
fn jump_buffer_match(app:AppState&,doc:i64,q:const u8[:]) -> bool {
    if doc<0 || doc>=app.documents.len || q.len<2 { return false; }
    let d=app.documents[doc];
    let text=if doc==app.editor_doc { ed_code.text[..] } else if d.dirty { d.draft } else { d.original };
    str_contains_ci(text[..min(text.len,262144)],q)
}
fn jump_tab_score(app:AppState&,hit:JumpHit,q:const u8[:],body:bool) -> i64 {
    let title=app.txt(hit.name);
    let extra=app.txt(hit.extra);
    let direct=pick_score(q,title,"");
    if direct>=0 { return direct+30; }
    if hit.session>0 && hit.extra.len>0 {
        let chat=pick_score(q,extra,"");
        if chat>=0 { return chat+30; }
    }
    if str_contains_ci(extra,q) || body || jump_buffer_match(app,hit.doc,q) { return 64; }
    let aliases=jump_aliases(hit.icon);
    if str_contains_ci(aliases,q) { return 55; }
    let tree=jump.trees[hit.wi];
    let place=str(app.txt(tree.repo),"/",app.txt(tree.name)," ",app.txt(tree.branch));
    if pick_score(q,place,"")>=0 { return 15; }
    if pick_score(q,title,str(extra," ",aliases," ",place))>=0 { return 44; }
    -1
}
fn jump_tree_score(app:AppState&,tree:JumpTree,q:const u8[:]) -> i64 {
    let repo=app.txt(tree.repo);
    let name=app.txt(tree.name);
    let branch=app.txt(tree.branch);
    let path=jump_repo_path(app,tree);
    let score=max(pick_score(q,name,""),max(pick_score(q,branch,""),pick_score(q,path,"")));
    if score>=0 { return score+30; }
    if pick_score(q,repo,"")>=0 { return 50; }
    if pick_score(q,name,str(repo," ",branch))>=0 { return 65; }
    -1
}

fn jump_typed_results(app:AppState&,q:const u8[:]) -> i64 {
    if str_starts_with(q,"kgameTabId:") {
        let ref=trim_slice(q[11..]);
        for hit in jump.tabs {
            if hit.reference.len>0 && app.txt(hit.reference)==ref && jump_in_scope(jump.trees[hit.wi].project) {
                jump_offer(app,hit);
                break;
            }
        }
        return -1;
    }
    var tabs:JumpHit[>..<]=[];
    var trees:JumpHit[>..<]=[];
    var chat_hits=dictionary<i64,i64> {..};
    if q.len>=2 {
        for hit in jump.tabs {
            if hit.session>0 && hit.action>=ACT_SELECT_TAB_BASE && jump_in_scope(jump.trees[hit.wi].project) {
                let _=chat_hits.insert(hit.session,0);
            }
        }
        var budget=2097152;
        var i=app.messages.len;
        while i>0 && budget>0 {
            i--;
            let m=app.messages[i];
            if m.kind!=MsgKind.UserPrompt && m.kind!=MsgKind.AssistantText { continue; }
            let found=chat_hits.get(m.session_id);
            if !found || found!=0 { continue; }
            let body=app.txt(m.body);
            let size=min(body.len,budget);
            budget-=size;
            if str_contains_ci(body[..size],q) { let _=chat_hits.insert(m.session_id,1); }
        }
    }
    for item in jump.tabs {
        let wt=jump.trees[item.wi];
        if !jump_in_scope(wt.project) { continue; }
        let body=chat_hits.get(item.session);
        let score=jump_tab_score(app,item,q,body && body==1);
        if score<0 { continue; }
        var hit=item;
        hit.score=score+(if wt.id==app.active_worktree_id { 1 } else { 0 });
        tabs.push(hit);
    }
    for item in jump.worktrees {
        let wt=jump.trees[item.wi];
        if !jump_in_scope(wt.project) { continue; }
        let score=jump_tree_score(app,wt,q);
        if score<0 { continue; }
        var hit=item;
        hit.score=score+(if wt.id==app.active_worktree_id { 1 } else { 0 });
        trees.push(hit);
    }
    sort(tabs) { a,b=>jump_before(a,b) };
    sort(trees) { a,b=>jump_before(a,b) };
    // Limit each source independently before merging. A large repo can't
    // push all of the other result type below hundreds of location matches.
    let mixed=tabs.len>0 && trees.len>0;
    let nt=min(tabs.len,if mixed { JUMP_PREVIEW+jump.more_tabs } else { JUMP_LIMIT });
    let nw=min(trees.len,if mixed { JUMP_PREVIEW+jump.more_trees } else { JUMP_LIMIT });
    var reveal= -1;
    if jump.expanding==ACT_JUMP_TABS && nt>jump.more_tabs-JUMP_PAGE+JUMP_PREVIEW {
        reveal=tabs[jump.more_tabs-JUMP_PAGE+JUMP_PREVIEW].action;
    }
    if jump.expanding==ACT_JUMP_TREES && nw>jump.more_trees-JUMP_PAGE+JUMP_PREVIEW {
        reveal=trees[jump.more_trees-JUMP_PAGE+JUMP_PREVIEW].action;
    }
    var t=0;
    var w=0;
    while t<nt || w<nw {
        if w==nw || (t<nt && jump_before(tabs[t],trees[w])) { jump_offer(app,tabs[t]); t++; }
        else { jump_offer(app,trees[w]); w++; }
    }
    if mixed && nt<tabs.len { jump_more(app,ACT_JUMP_TABS,tabs.len-nt); }
    if mixed && nw<trees.len { jump_more(app,ACT_JUMP_TREES,trees.len-nw); }
    jump_projects(app,q);
    if trees.len==0 {
        offer_pick(app,"",q,tr(app.zh_locale,"新建工作树…","Create worktree…"),ICON_PLUS,ACT_OPEN_CREATE_MODAL);
    }
    reveal
}

fn jump_results(app:AppState&,q:const u8[:],old:i64) {
    jump.shortcuts=0;
    var selected=old;
    if jump.filter {
        jump_projects(app,q);
    } else {
        if jump.query!=q {
            jump.query.clear();
            jump.query.append(q);
            jump_collapse();
        }
        let reveal=if q.len==0 { jump_recent_results(app) } else { jump_typed_results(app,q) };
        if reveal>0 { selected=reveal; }
    }
    jump.expanding=0;
    app.palette_selected=if app.pick_rows.len>0 { 0 } else { -1 };
    if selected>=0 {
        for i in app.pick_rows.len {
            if app.pick_rows[i].action==selected { app.palette_selected=i; break; }
        }
    }
    jump.generation=(jump.generation+1)%25000;
}
