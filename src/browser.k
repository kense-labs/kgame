namespace kwrok;
import src.browser_design;
import src.browser_options;
import kgpui;
import kgpui.macos;
import std;
import math;

let ACT_BROWSER:i64=440;
let ACT_BROWSER_RIGHT:i64=441;
let ACT_WEB_REOPEN:i64=442;
let ACT_WEB_LOCATION:i64=443;
let ACT_WEB_RELOAD:i64=444;
let ACT_WEB_HARD:i64=445;
let ACT_WEB_BACK:i64=446;
let ACT_WEB_FORWARD:i64=447;
let ACT_WEB_PREVIEW:i64=448;
let ACT_WEB_NEW_TAB:i64=449;
let ACT_WEB_REFRESH_PORTS:i64=450;
let ACT_WEB_CONTROLS:i64=30000;
let ACT_WEB_PORT:i64=40000;
let WEB_NODE:i64=75000000;
let WEB_BACK:i64=0;
let WEB_FORWARD:i64=1;
let WEB_RELOAD:i64=2;
let WEB_STOP:i64=3;
let WEB_HARD:i64=4;
let WEB_ADDRESS:i64=5;
let WEB_GO:i64=6;
let WEB_ZOOM_OUT:i64=7;
let WEB_ZOOM_IN:i64=8;
let WEB_RESET:i64=9;
let WEB_MORE:i64=10;
let WEB_FIND:i64=11;
let WEB_PREVIOUS:i64=12;
let WEB_NEXT:i64=13;
let WEB_DISMISS:i64=14;
let WEB_DESIGN:i64=15;
let WEB_HISTORY:i64=16;
let WEB_LOCAL:i64=144;
let WEB_REFRESH_PORTS:i64=159;
let WEB_VP_AUTO:i64=160;
let WEB_VP_390:i64=161;
let WEB_VP_768:i64=162;
let WEB_VP_1280:i64=163;
let WEB_PROBE_SEND:i64=164;
let WEB_PROBE_REFRESH:i64=165;
let WEB_CONSOLE:i64=166;
let WEB_RESPONSIVE:i64=167;
let WEB_COPY_URL:i64=168;
let WEB_CAPTURE:i64=169;
let WEB_CLEAR_HISTORY:i64=170;
let WEB_CLEAR_COOKIES:i64=171;
let WEB_CLEAR_CACHE:i64=172;
let WEB_CONSOLE_CLEAR:i64=173;
let WEB_CONFIRM:i64=174;
let WEB_CANCEL_CLEAR:i64=175;

struct WebProfile { owner:i64, store:u64 }
struct WebLink {
    title:Span=Span {0,0},
    owner:i64,
    url:Span=Span {0,0},
    group:i64=0,
}
struct WebTab {
    tab:i64,
    owner:i64,
    view:u64=0,
    navigation:u64=0,
    url:Span=Span {0,0},
    draft:Span=Span {0,0},
    visible:bool=false,
    // While a capture is painted by Metal, keep the document mounted and
    // transparent. Only a visible tab is eligible for page interactions.
    underlay:bool=false,
    loading:bool=false,
    failed:bool=false,
    pending:bool=false,
    back:bool=false,
    forward:bool=false,
    zoom:i64=100,
    viewport_preset:i64=0,
    more:bool=false,
    more_motion:MenuMotion=MenuMotion {..},
    more_index:i64= -1,
    clear_choice:i64=0,
    console_open:bool=false,
    console_width:f32=0,
    responsive:WebResponsive=WebResponsive {..},
    applied_scale:f32=1,
    found:i64=0,
    find_serial:i64=0,
    shot_serial:i64=0,
    snapshot_due:i64=0,
    frame_w:f32=0,
    frame_h:f32=0,
    snapshot:i64=0,
    design:WebDesign=WebDesign {..},
    probe:WebProbeState=WebProbeState {..},
}

fn web_index(app:AppState&, tid:i64) -> i64 {
    for i in app.web_tabs.len { if app.web_tabs[i].tab==tid { return i; } }
    -1
}

fn current_web(app:AppState&) -> i64 {
    if app.top_view!=TopView.Workspace || app.floating_terminal_open ||
       !app.apps_panel_open || app.apps_tab!=AppsTab.Browser { return -1; }
    let ti=apps_find_tab_of_kind(app,PaneKind.Browser);
    if ti>=0 { web_index(app,app.tabs[ti].id) } else { -1 }
}

fn web_http(text:const u8[:]) -> bool {
    str_starts_with(text,"http://") || str_starts_with(text,"https://")
}
fn web_html(text:const u8[:]) -> bool {
    (text.len>=5 && str_contains_ci(text[text.len-5..],".html")) || (text.len>=4 && str_contains_ci(text[text.len-4..],".htm"))
}

fn web_query(query:const u8[:]) -> u8[>..] {
    let hex="0123456789ABCDEF";
    var dest=str("https://duckduckgo.com/?q=");
    for c in query {
        if (c>='a' && c<='z') || (c>='A' && c<='Z') || digit_byte(c) || c=='-' || c=='_' || c=='.' { dest.push(c); }
        else { dest.push('%'); dest.push(hex[c/16]); dest.push(hex[c%16]); }
        if dest.len>4095 { return str(""); }
    }
    dest
}

// Both address entry and link routing must agree on the host boundary.
// A colon inside an IPv6 literal never starts the optional port.
fn web_hostname(authority:const u8[:]) -> const u8[:] {
    if authority.len==0 || str_contains_ci(authority,"@") || str_contains_ci(authority," ") { return ""; }
    var end=0;
    if authority[0]=='[' {
        while end<authority.len && authority[end]!=']' { end++; }
        if end==authority.len || !str_contains_ci(authority[..end],":") { return ""; }
        end++;
    } else {
        while end<authority.len && authority[end]!=':' {
            if authority[end]=='[' || authority[end]==']' { return ""; }
            end++;
        }
    }
    if end<authority.len {
        if authority[end]!=':' || end+1==authority.len || authority.len-end>6 { return ""; }
        let port=authority[end+1..];
        for c in port { if !digit_byte(c) { return ""; } }
        let n=parse_i64_prefix(port);
        if n<1 || n>65535 { return ""; }
    }
    if end>0 && authority[end-1]=='.' { end--; }
    authority[..end]
}

fn ipv6_loopback(host:const u8[:]) -> bool {
    if host.len<5 || host[0]!='[' || host[host.len-1]!=']' || host[host.len-2]!='1' { return false; }
    var groups=0;
    var compressed=false;
    var digits=0;
    for i in 1..host.len-1 {
        if host[i]==':' {
            if digits>0 { groups++; digits=0; }
            else if i==1 { if host[i+1]!=':' { return false; } }
            else if compressed { return false; }
            else { compressed=true; }
        } else {
            if digits>=4 || (i<host.len-2 && host[i]!='0') { return false; }
            digits++;
        }
    }
    if compressed { groups<7 } else { groups==7 }
}

fn browser_loopback(host:const u8[:]) -> bool {
    if (host.len==9 && str_contains_ci(host,"localhost")) || ipv6_loopback(host) { return true; }
    if !str_starts_with(host,"127.") { return false; }
    var segments=0;
    var first=0;
    for i in 0..host.len+1 {
        if i<host.len && host[i]!='.' {
            if !digit_byte(host[i]) { return false; }
            continue;
        }
        if i==first || i-first>3 || parse_i64_prefix(host[first..i])>255 { return false; }
        segments++;
        first=i+1;
    }
    segments==4
}

fn web_target(root:const u8[:], value:const u8[:]) -> u8[>..] {
    let text=trim_slice(value);
    if text.len==0 || text.len>4095 || !kgpui::valid_utf8(text) { return str(""); }
    for c in text { if c<32 || c==127 || c=='\\' { return str(""); } }
    if text[0]=='?' && text.len>1 { return web_query(trim_slice(text[1..])); }
    if text.len<=5 {
        var number=true;
        for c in text { if !digit_byte(c) { number=false; } }
        if number && parse_i64_prefix(text)>0 && parse_i64_prefix(text)<=65535 { return str("http://localhost:",text); }
    }
    let explicit=web_http(text);
    if !explicit && web_html(text) && document_path_ok(root,text) { return str(text); }
    if !explicit && web_html(text) && !str_contains_ci(text,"/") { return str(""); }
    if text[0]=='/' || text[0]=='.' || text[0]=='~' { return str(""); }
    let prefix=if str_starts_with(text,"https://") { 8 } else if explicit { 7 } else { 0 };
    var end=prefix;
    while end<text.len && text[end]!='/' && text[end]!='?' && text[end]!='#' { end++; }
    let host=text[prefix..end];
    let name=web_hostname(host);
    if name.len==0 {
        if !explicit && str_contains_ci(host," ") && !str_contains_ci(host,".") &&
            !str_contains_ci(text,"/") && !str_contains_ci(text,":") && !str_contains_ci(host,"@") {
            return web_query(text);
        }
        return str("");
    }
    let local=browser_loopback(name);
    if !explicit && !local && !str_contains_ci(name,".") && name[0]!='[' {
        if str_contains_ci(text,"/") || str_contains_ci(text,":") { return str(""); }
        return web_query(text);
    }
    if explicit { return str(text); }
    let scheme=if local { "http://" } else { "https://" };
    if text.len+scheme.len>4095 { return str(""); }
    str(scheme,text)
}

// Never persist credentials, query strings, fragments, search drafts or page data.
fn web_saved(url:const u8[:]) -> const u8[:] {
    if !web_http(url) { return if web_html(url) { url } else { "" }; }
    for i in url.len {
        if url[i]=='@' { return ""; }
        if url[i]=='?' || url[i]=='#' { return url[..i]; }
    }
    url
}

fn web_restore(app:AppState&, tab:TabItem, url:const u8[:]) {
    let wi=find_worktree_idx(app,tab.worktree_id);
    var page=WebTab {tab:tab.id,owner:tab.worktree_id, ..};
    if wi>=0 && url.len>0 {
        let target=web_target(app.txt(app.worktrees[wi].path),url);
        if str_eq(target,url) && str_eq(web_saved(url),url) {
            page.url=app.put_txt(url);
            page.draft=page.url;
            page.pending=true;
        }
    }
    app.web_tabs.push(page);
}

fn web_visit(app:AppState&, i:i64) {
    let page=app.web_tabs[i];
    if page.url.len==0 { return; }
    let ti=find_tab_idx(app,page.tab);
    let title=if ti>=0 { app.tabs[ti].title } else { arena_empty() };
    var hit:i64 = -1;
    for j in app.web_history.len {
        if app.web_history[j].owner==page.owner && str_eq(app.txt(page.url),app.txt(app.web_history[j].url)) { hit=j; break; }
    }
    if hit<0 {
        if app.web_history.len>=128 {
            for j in 1..app.web_history.len { app.web_history[j-1]=app.web_history[j]; }
            let _=app.web_history.pop();
        }
        app.web_history.push(WebLink {title:title,owner:page.owner,url:page.url, ..});
    } else {
        var link=app.web_history[hit];
        link.title=title;
        for j in hit+1..app.web_history.len { app.web_history[j-1]=app.web_history[j]; }
        app.web_history[app.web_history.len-1]=link;
    }
}

fn web_park(app:AppState&) {
    web_responsive_park(app);
    let i=web_index(app,app.web_editing);
    if i>=0 && app.web_tabs[i].design.editing {
        // A note borrows the browser text field, never the URL or its history.
        if !str_eq(app.txt(app.web_tabs[i].design.draft.text),ed_address.text) {
            app.web_tabs[i].design.draft.text=app.put_txt(ed_address.text);
        }
        editor_set(ED_ADDRESS,"");
    } else if i>=0 && !str_eq(app.txt(app.web_tabs[i].draft),ed_address.text) {
        app.web_tabs[i].draft=app.put_txt(ed_address.text);
    }
    app.web_editing= -1;
    if app.active_editor_id==ED_ADDRESS { app.active_editor_id=ED_NONE; }
}

fn web_address(app:AppState&, i:i64) {
    if app.web_tabs[i].design.active { return; }
    app.web_find= -1;
    if app.web_editing!=app.web_tabs[i].tab {
        web_park(app);
        app.web_editing=app.web_tabs[i].tab;
        editor_set(ED_ADDRESS,app.txt(app.web_tabs[i].draft));
    }
    let _=ed_address.select_range(0,max(0,ed_address.boundaries.len-1));
    app.web_tabs[i].more=false;
    app.active_editor_id=ED_ADDRESS;
    app.pty_focused=false;
}

fn web_cancel_edit(app:AppState&) {
    let i=web_index(app,app.web_editing);
    if i>=0 && app.web_tabs[i].design.editing { web_design_cancel(app,i); return; }
    web_park(app);
    if i>=0 { app.web_tabs[i].draft=app.web_tabs[i].url; }
}

fn web_navigate(app:AppState&, i:i64, text:const u8[:], now:i64) -> bool {
    let dest=web_target(active_worktree_dir(app),text);
    if dest.len==0 {
        show_toast(app,tr(app.zh_locale,"请输入网址或工作树内的 HTML 文件路径","Enter a URL or a workspace HTML path"),true,now);
        return true;
    }
    if app.web_tabs[i].design.active && !web_design_leave(app,i,now) { return true; }
    web_park(app);
    app.web_find= -1;
    web_probe_reset(app.web_tabs[i]);
    app.web_tabs[i].url=app.put_txt(dest);
    app.web_tabs[i].draft=app.web_tabs[i].url;
    app.web_tabs[i].failed=false;
    app.web_tabs[i].pending=true;
    app.web_tabs[i].more=false;
    app.active_editor_id=ED_NONE;
    app.pty_focused=false;
    true
}

fn web_new(app:AppState&, group:i64, url:const u8[:], now:i64) -> bool {
    if app.active_worktree_id<=0 || app.create_modal_open { return false; }
    let input=str(url);
    close_popovers(app);
    app.top_view=TopView.Workspace;
    let g=if group_visible(compute_effective_layout(app),group) { group } else { 0 };
    let ti=apps_create_browser(app,g);
    if ti<0 || !select_tab(app,app.tabs[ti].id,now) { return false; }
    let i=app.web_tabs.len-1;
    if input.len>0 { return web_navigate(app,i,input,now); }
    true
}

fn web_close(app:AppState&, tid:i64, remember:bool) {
    let i=web_index(app,tid);
    if i<0 { return; }
    if web_rp_owner==tid { web_rp_release(app); }
    if app.web_editing==tid { web_park(app); }
    let page=app.web_tabs[i];
    let ti=find_tab_idx(app,tid);
    if remember && ti>=0 {
        if app.web_closed.len>=32 {
            for j in 1..app.web_closed.len { app.web_closed[j-1]=app.web_closed[j]; }
            let _=app.web_closed.pop();
        }
        app.web_closed.push(WebLink {owner:page.owner,url:page.url,group:app.tabs[ti].group, ..});
    }
    if app.web_find==tid {
        app.web_find= -1;
        if app.active_editor_id==ED_WEB_FIND { app.active_editor_id=ED_NONE; }
    }
    web_design_release(app,i);
    if page.snapshot>0 { app.web_retired.push(WEB_NODE+tid); }
    web_dispose(page.view);
    let last=app.web_tabs.len-1;
    if i!=last { app.web_tabs[i]=app.web_tabs[last]; }
    let _=app.web_tabs.pop();
}

fn release_web(app:AppState&, owner:i64 = -1) {
    var i=app.web_tabs.len;
    while i>0 {
        i--;
        if owner<0 || app.web_tabs[i].owner==owner { web_close(app,app.web_tabs[i].tab,false); }
    }
    i=app.web_profiles.len;
    while i>0 {
        i--;
        if owner>=0 && app.web_profiles[i].owner!=owner { continue; }
        let _=macos::get(app.web_profiles[i].store,"release");
        app.web_profiles[i]=app.web_profiles[app.web_profiles.len-1];
        let _=app.web_profiles.pop();
    }
    web_forget(app.web_history,owner);
    web_forget(app.web_closed,owner);
}

fn web_forget(links:WebLink[>..<]&, owner:i64) {
    var kept=0;
    for i in links.len {
        if owner<0 || links[i].owner==owner { continue; }
        links[kept]=links[i]; kept++;
    }
    while links.len>kept { let _=links.pop(); }
}

fn web_button(group:i64, act:i64) -> i64 { ACT_WEB_CONTROLS+group*176+act }

fn web_refresh_ports(app:AppState&,now:i64) -> bool {
    scan_listening_ports(app);
    if app.ports.len==0 { show_toast(app,tr(app.zh_locale,"未发现本地监听端口","No local listeners found"),false,now); }
    true
}

fn web_action(app:AppState&, action:i64, now:i64) -> bool {
    if app.create_modal_open || app.palette_open { return false; }
    if action>=ACT_WEB_DESIGN && action<ACT_WEB_DESIGN+PANE_LIMIT*100 { return web_design_action(app,action,now); }
    let group=app.focused_group;
    if action==ACT_BROWSER || action==ACT_WEB_NEW_TAB { return web_new(app,group,"",now); }
    if action==ACT_BROWSER_RIGHT || action==ACT_WEB_PREVIEW {
        if action==ACT_WEB_PREVIEW && (app.editor_doc<0 || !web_html(app.txt(app.editor_file_path))) { return false; }
        let path=if action==ACT_WEB_PREVIEW { str(app.txt(app.editor_file_path)) } else { str("") };
        return web_new(app,group,path,now);
    }
    if action==ACT_WEB_REFRESH_PORTS { return web_refresh_ports(app,now); }
    if action>=ACT_WEB_PORT && action<ACT_WEB_PORT+65536 {
        let port=action-ACT_WEB_PORT;
        for p in app.ports {
            if p.port==port { return web_new(app,group,str("http://localhost:",port),now); }
        }
        return false;
    }
    if action==ACT_WEB_REOPEN {
        var j=app.web_closed.len;
        while j>0 {
            j--;
            let link=app.web_closed[j];
            if link.owner!=app.active_worktree_id { continue; }
            let ok=web_new(app,link.group,app.txt(link.url),now);
            if ok {
                for k in j+1..app.web_closed.len { app.web_closed[k-1]=app.web_closed[k]; }
                let _=app.web_closed.pop();
            }
            return ok;
        }
        return false;
    }
    var cmd=if action==ACT_WEB_LOCATION { WEB_ADDRESS } else if action==ACT_WEB_BACK { WEB_BACK }
        else if action==ACT_WEB_FORWARD { WEB_FORWARD } else if action==ACT_WEB_HARD { WEB_HARD }
        else if action==ACT_WEB_RELOAD { WEB_RELOAD } else { -1 };
    if action>=ACT_WEB_CONTROLS {
        let g=(action-ACT_WEB_CONTROLS)/176;
        let in_apps=app.apps_panel_open && app.apps_tab==AppsTab.Browser && current_web(app)>=0;
        if !in_apps {
            let tid=active_tab_id_for_group(app,g);
            if web_index(app,tid)<0 || !group_visible(compute_effective_layout(app),g) { return false; }
            if g!=group { let _=select_tab(app,tid,now); }
        }
        cmd=(action-ACT_WEB_CONTROLS)%176;
    }
    let i=current_web(app);
    if i<0 || cmd<0 { return false; }
    if cmd==WEB_REFRESH_PORTS || (cmd>=WEB_COPY_URL && cmd<=WEB_CLEAR_CACHE) || cmd==WEB_CONFIRM || cmd==WEB_CANCEL_CLEAR {
        return web_more_action(app,i,cmd,now);
    }
    let zoom=cmd==WEB_RESET || cmd==WEB_ZOOM_IN || cmd==WEB_ZOOM_OUT;
    if zoom && (app.web_tabs[i].design.active || app.web_tabs[i].responsive.active || app.file_view.open) { return false; }
    if cmd!=WEB_MORE && !zoom { web_more_close(app.web_tabs[i]); }
    if cmd==WEB_DESIGN { return web_design_start(app,i,now); }
    if app.web_tabs[i].design.active {
        if cmd==WEB_GO { return web_design_save(app,i,now); }
        if !web_design_leave(app,i,now) { return true; }
    }
    if cmd==WEB_ADDRESS { web_address(app,i); return true; }
    if cmd==WEB_GO {
        if app.web_editing!=app.web_tabs[i].tab || ed_address.composing { return false; }
        return web_navigate(app,i,ed_address.text,now);
    }
    if cmd==WEB_FIND {
        web_cancel_edit(app);
        app.web_find=app.web_tabs[i].tab;
        app.active_editor_id=ED_WEB_FIND;
        app.web_tabs[i].more=false;
        app.web_tabs[i].found=0;
        let _=ed_web_find.select_range(0,max(0,ed_web_find.boundaries.len-1));
        return true;
    }
    if cmd==WEB_DISMISS {
        app.web_find= -1;
        app.active_editor_id=ED_NONE;
        return true;
    }
    if cmd==WEB_PREVIOUS || cmd==WEB_NEXT {
        if app.web_find!=app.web_tabs[i].tab || ed_web_find.composing { return false; }
        return web_find_text(app.web_tabs[i],ed_web_find.text,cmd==WEB_PREVIOUS);
    }
    if cmd>=WEB_VP_AUTO && cmd<=WEB_VP_1280 {
        let widths=[0,390,768,1280];
        app.web_tabs[i].viewport_preset=widths[cmd-WEB_VP_AUTO];
        app.web_dirty=true;
        return true;
    }
    if cmd==WEB_PROBE_SEND {
        let _ = web_eval_js(app.web_tabs[i], WEB_PROBE_DIAG, web_probe_collect_diag_js());
        return web_probe_send_to_draft(app, i, true, true, now);
    }
    if cmd==WEB_RESPONSIVE { web_responsive_toggle(app,i); return true; }
    if cmd==WEB_CONSOLE_CLEAR { web_console_clear(app,i); return true; }
    if cmd==WEB_CONSOLE {
        web_cancel_edit(app);
        app.web_tabs[i].console_open=!app.web_tabs[i].console_open;
        app.web_dirty=true;
        if !app.web_tabs[i].console_open { return true; }
    }
    if cmd==WEB_PROBE_REFRESH || cmd==WEB_CONSOLE {
        if app.web_tabs[i].console_open {
            app.web_tabs[i].probe.console_due_ms=0;
            web_console_tick(app.web_tabs[i],now);
        }
        let _ = web_eval_js(app.web_tabs[i], WEB_PROBE_DIAG, web_probe_collect_diag_js());
        return true;
    }
    if cmd>=WEB_LOCAL {
        let n=cmd-WEB_LOCAL;
        if n>=app.ports.len { return false; }
        return web_navigate(app,i,str("http://localhost:",app.ports[n].port),now);
    }
    if cmd>=WEB_HISTORY {
        let n=cmd-WEB_HISTORY;
        if n>=app.web_history.len || app.web_history[n].owner!=app.active_worktree_id { return false; }
        return web_navigate(app,i,app.txt(app.web_history[n].url),now);
    }
    web_cancel_edit(app);
    if cmd==WEB_MORE {
        let open=!app.web_tabs[i].more;
        close_popovers(app);
        if open {
            let _=web_cancel_clipboard_shot();
            // The overlay hides the native view on this frame. An asynchronous
            // capture here can return a blank frame and replace a valid image.
            app.web_tabs[i].more=true;
        }
        return true;
    }
    if app.web_tabs[i].failed && (cmd==WEB_RELOAD || cmd==WEB_HARD) {
        return web_navigate(app,i,app.txt(app.web_tabs[i].url),now);
    }
    web_native_action(app.web_tabs[i],cmd,now);
    true
}
