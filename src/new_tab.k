namespace kwrok;
import kgpui;
import dictionary;
import std;
import math;

fn tab_choice(zh:bool, kind:i64) -> const u8[:] {
    if kind==0 { return tr(zh,"对话","Chat"); }
    if kind==1 { return tr(zh,"终端","Terminal"); }
    if kind==2 { return tr(zh,"变更","Diff"); }
    if kind==3 { return tr(zh,"文件","File"); }
    tr(zh,"浏览器","Browser")
}

fn tab_symbol(kind:i64) -> i64 {
    let symbols=[ICON_MSG_SQUARE,ICON_TERMINAL,ICON_DIFF,ICON_FILE,ICON_BROWSER];
    symbols[kind]
}

fn tab_web_result(app:AppState&, url:const u8[:], label:const u8[:], note:const u8[:], score:i64, action:i64=ACT_TAB_TARGET) {
    let icon=if action==ACT_TAB_TARGET && str_starts_with(url,"https://duckduckgo.com/?q=") { ICON_SEARCH } else { ICON_BROWSER };
    offer_pick(app,"",label,note,icon,action,score);
}

fn new_tab_results(app:AppState&, q:const u8[:]) {
    let zh=app.zh_locale;
    let owner=app.active_worktree_id;
    let force=q.len>0 && q[0]=='?';
    let term=if force { trim_slice(q[1..]) } else { q };
    let root=str(active_worktree_dir(app));
    let target=if term.len>0 { web_target(root,q) } else { str("") };
    let is_query=!web_http(q) && str_starts_with(target,"https://duckduckgo.com/?q=");
    if force {
        if is_query { tab_web_result(app,target,term,tr(zh,"搜索 DuckDuckGo","Search DuckDuckGo"),120); }
        return;
    }

    var docs=dictionary<const u8[:],i64> { .. };
    var urls=dictionary<const u8[:],i64> { .. };
    let name,line,column=file_location(q);
    app.pick_line=line;
    app.pick_column=column;
    for t in app.tabs {
        if t.worktree_id!=owner { continue; }
        let act=ACT_SELECT_TAB_BASE+t.id;
        let recent=clamp(8-(app.visit_order-t.visited),0,8);
        let title=app.txt(t.title);
        if t.kind==PaneKind.Editor && t.file_idx>=0 && t.file_idx<app.documents.len {
            let path=app.txt(app.documents[t.file_idx].path);
            let _=docs.insert(path,t.id);
            let parent=path_dirname(path);
            offer_pick(app,name,path_basename(path),str(tr(zh,"已打开","Open"),if parent.len>0 && !str_eq(parent,".") { str(" · ",parent) } else { str("") }),ICON_FILE,act,16+recent);
        } else if t.kind==PaneKind.Browser {
            let i=web_index(app,t.id);
            if i<0 { continue; }
            let url=app.txt(app.web_tabs[i].url);
            if url.len>0 { let _=urls.insert(url,t.id); }
            let score=max(pick_score(q,title,url),pick_score(q,url,title));
            if score>=0 { offer_pick(app,"",title,if url.len>0 { url } else { tab_choice(zh,4) },ICON_BROWSER,act,score+15+recent); }
        } else {
            let kind=if t.kind==PaneKind.Chat { 0 } else if t.kind==PaneKind.Terminal { 1 } else { 2 };
            offer_pick(app,q,title,tab_choice(zh,kind),tab_symbol(kind),act,12+recent);
        }
    }
    for k in 0..5 {
        if (app.tab_hidden & (1 << k))!=0 && q.len==0 { continue; }
        let verb=if zh { if k==3 { "打开" } else { "新建" } } else if k==3 { "Open " } else { "New " };
        let key=app.tab_keys[k];
        let detail=if key>0 { str("⌃",key) } else { str(tr(zh,"当前面板","This pane")) };
        offer_pick(app,q,str(verb,tab_choice(zh,k)),detail,tab_symbol(k),ACT_CREATE_TAB_KIND_BASE+k,if q.len==0 { 5-k } else { 10 });
    }
    for b in 0..8 {
        let ready=backend_is_ready(app,b);
        let detail=if ready { tr(zh,"新建对话","New chat") } else { tr(zh,"需配置","Setup needed") };
        offer_pick(app,q,backend_name(b),detail,provider_icon(backend_to_provider(b)),ACT_PANE_AGENT+b,if ready { 9 } else { 0 });
    }
    var j=app.pick_history.len;
    while j>0 {
        j--;
        let link=app.pick_history[j];
        if link.owner!=owner { continue; }
        let url=app.txt(link.url);
        if urls.get(url) || (target.len>0 && str_eq(url,target)) { continue; }
        let title=app.txt(link.title);
        let match_score=max(pick_score(q,title,url),pick_score(q,url,title));
        if match_score<0 { continue; }
        tab_web_result(app,url,if title.len>0 { title } else { url },if title.len>0 { url } else { tr(zh,"最近访问","History") },
            match_score+max(0,10-(app.pick_history.len-j)),ACT_TAB_HISTORY+j);
    }
    if q.len==0 { return; }
    var exact=false;
    for i in app.index_files.len {
        let path=index_path(app,app.index_files[i]);
        if str_eq(path,name) { exact=true; }
        if docs.get(path) { continue; }
        offer_pick(app,name,path_basename(path),path_dirname(path),ICON_FILE,ACT_INDEX_FILE+i,if str_eq(path,name) { 15 } else { 0 });
    }
    if target.len==0 || urls.get(target) { return; }
    if is_query {
        let words=str_contains_ci(q," ") && !str_contains_ci(q,".");
        tab_web_result(app,target,q,tr(zh,"搜索 DuckDuckGo","Search DuckDuckGo"),if words && !exact { 105 } else { 1 });
    } else {
        let note=if web_http(target) { tr(zh,"打开网址","Open URL") } else { tr(zh,"预览 HTML","Preview HTML") };
        tab_web_result(app,target,q,note,if exact || docs.get(name) { 2 } else if web_http(q) || str_contains_ci(q,":") { 118 } else { 30 });
    }
}

fn change_tab_choice(app:AppState&, act:i64) -> bool {
    if act==ACT_TAB_CUSTOMIZE {
        app.tab_customize=!app.tab_customize;
        app.active_editor_id=if app.tab_customize { ED_NONE } else { ED_SEARCH };
        return true;
    }
    if !app.tab_customize { return false; }
    if act==ACT_TAB_DEFAULTS {
        app.tab_order=[0,1,2,3,4];
        app.tab_keys=[0,0,0,0,0];
        app.tab_hidden=0;
    } else if act>=ACT_TAB_KEY {
        let kind=act-ACT_TAB_KEY;
        for n in 0..6 {
            let next=(app.tab_keys[kind]+1)%6;
            app.tab_keys[kind]=next;
            var taken=false;
            for i in 0..5 { if kind!=i && app.tab_keys[i]==next { taken=true; } }
            if next==0 || !taken { break; }
        }
    } else if act>=ACT_TAB_RAISE {
        let up=act<ACT_TAB_LOWER;
        let i=act-(if up { ACT_TAB_RAISE } else { ACT_TAB_LOWER });
        let j=i+(if up { -1 } else { 1 });
        if i<0 || i>=5 || j<0 || j>=5 { return false; }
        let tmp=app.tab_order[j];
        app.tab_order[j]=app.tab_order[i];
        app.tab_order[i]=tmp;
    } else {
        app.tab_hidden=app.tab_hidden ^ (1 << (act-ACT_TAB_SHOW));
    }
    picker_refresh(app);
    let _=save_default_state(app);
    true
}
