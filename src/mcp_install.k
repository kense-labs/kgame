namespace kgame;
import kgpui;
import kgpui.desktop;
import json;
import std;
import os;

// Installation changes only the global registry. Discovery and tool calls
// still use the same worktree-aware stdio/HTTP transports as the CLI.
let MCP_OPEN:i64=88503000;
let MCP_PASTE:i64=88503001;
let MCP_ACCEPT:i64=88503002;
let MCP_CANCEL:i64=88503003;
let MCP_ABORT:i64=88503004;
let MCP_PRESET:i64=88503010;
let MCP_CONNECT:i64=88503100;
let MCP_REMOVE:i64=88503200;
let MCP_INSTALL_END:i64=88503300;
let MCP_CONFIG_LIMIT:i64=262144;

struct McpPreset { slug:const u8[:], title:const u8[:], url:const u8[:] }
let mcp_presets=[
    McpPreset {"exa","Exa","https://mcp.exa.ai/mcp"},
    McpPreset {"cloudflare","Cloudflare Docs","https://docs.mcp.cloudflare.com/mcp"},
    McpPreset {"microsoft-learn","Microsoft Learn","https://learn.microsoft.com/api/mcp"},
    McpPreset {"figma","Figma Desktop","http://127.0.0.1:3845/mcp"},
];

root struct McpReview {
    name:u8[>..], config:u8[>..], target:u8[>..],
    tree:i64= -1, removing:bool=false,
}
var mcp_review=McpReview {..};

fn mcp_reset_install() {
    stop_mcp_probe();
    mcp_review.name.clear();
    github_wipe(mcp_review.config);
    github_wipe(mcp_review.target);
    mcp_review.tree= -1;
    mcp_review.removing=false;
}

fn mcp_server_index(app:AppState&,name:const u8[:]) -> i64 {
    for i in app.mcp_servers.len { if app.txt(app.mcp_servers[i].name)==name { return i; } }
    -1
}

fn mcp_install_available(slug:const u8[:]) -> bool {
    for p in mcp_presets { if p.slug==slug { return true; } }
    false
}

fn mcp_header_ok(key:const u8[:],value:const u8[:]) -> bool {
    if key.len==0 || key.len>128 || value.len>8192 { return false; }
    for c in key {
        if !((c>='a' && c<='z') || (c>='A' && c<='Z') || digit_byte(c) || c=='-' || c=='_') { return false; }
    }
    for c in value { if c<32 || c==127 { return false; } }
    true
}

// Restrict imports to the fields that this client actually implements. No
// installer scripts, environment substitutions or hidden additional servers.
fn mcp_prepare_import(app:AppState&,input:const u8[:]) -> const u8[:] {
    mcp_reset_install();
    let zh=app.zh_locale;
    let invalid=tr(zh,"请粘贴仅含一个服务器的 mcpServers JSON","Paste mcpServers JSON containing one server");
    if input.len==0 || input.len>32768 || !kgpui::valid_utf8(input) { return invalid; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(input,nodes,decoded);
    if err.len>0 { return invalid; }
    let servers=json::member(root,"mcpServers");
    guard servers else { return invalid; }
    guard root else { return invalid; }
    let first=root.first;
    guard first else { return invalid; }
    if first.next { return invalid; }
    let entry=servers.first;
    guard entry else { return invalid; }
    if entry.next { return invalid; }
    let name=entry.key;
    if !kar_valid_id(name) || name.len>40 || str_contains_ci(name,"__") {
        return tr(zh,"请使用简短的英文、数字、单下划线或连字符作为名称","Use a short server ID with letters, digits, single underscores or hyphens");
    }
    if mcp_server_index(app,name)>=0 { return tr(zh,"已存在同名 MCP 服务器","MCP server name already in use"); }
    let command=kar_json_field(entry,"command");
    let url=kar_json_field(entry,"url");
    let http=url.len>0;
    let unsupported=tr(zh,"仅支持 command 和 args 或 url 和 headers","Use command and args or url and headers");
    if http==(command.len>0) { return unsupported; }
    var target:u8[>..]=[];
    if http {
        if !web_http(url) || web_target("",url)!=url || str_contains_ci(url," ") || str_contains_ci(url,"#") {
            return tr(zh,"请检查 MCP 的 HTTP 地址","Check the MCP HTTP URL");
        }
        target.append(web_saved(url));
    } else {
        var path:u8[>..]=[];
        if command[0]=='/' { path.append(command); }
        else if !str_contains_ci(command,"/") { let _=find_tool_in_path(command,path); }
        if !market_plain(command,1024) || path.len==0 || stat_kind(path,true)!=1 || (stat_mode(path,true)&73)==0 {
            return tr(zh,"找不到可执行的 MCP 命令，请先安装或使用绝对路径","Install the MCP command first or supply its executable path");
        }
        target.append(path);
    }
    var c=entry.first;
    var seen:i64=0;
    while c {
        let bit=if c.key=="type" { 1 } else if c.key==(if http { "url" } else { "command" }) { 2 }
            else if c.key==(if http { "headers" } else { "args" }) { 4 } else { 0 };
        if bit==0 || (seen&bit)!=0 { return unsupported; }
        seen=seen|bit;
        if bit==1 {
            let kind,ok=json::as_string(c);
            if !ok || kind!=(if http { "http" } else { "stdio" }) { return unsupported; }
        } else if bit==4 {
            if http { match c.val { Obj => {}, _ => { return unsupported; }, } }
            else { match c.val { Arr => {}, _ => { return unsupported; }, } }
            var arg=c.first;
            while arg {
                let value,ok=json::as_string(arg);
                if !ok { return unsupported; }
                if http {
                    if !mcp_header_ok(arg.key,value) { return unsupported; }
                    target.append(str("\n",arg.key," ••••"));
                } else {
                    for ch in value { if ch==0 { return unsupported; } }
                    target.push(' ');
                    json::format_string(target,value);
                }
                arg .= arg.next;
            }
        }
        c .= c.next;
    }
    mcp_review.name.append(name);
    mcp_review.target.append(target);
    json_serialize_node(entry,mcp_review.config);
    mcp_review.tree=app.active_worktree_id;
    ""
}

// Splice just one object member. Unrelated data, including integer precision,
// escaping and non-MCP keys, survives both installation and removal verbatim.
fn mcp_edit_config(raw:const u8[:],name:const u8[:],config:const u8[:],remove:bool,out:u8[>..]&) -> bool {
    var r=json::reader(raw);
    var found=false;
    var changed=false;
    var fields=0;
    var valid=true;
    var at:i64= -1;
    var end:i64= -1;
    var count=0;
    json::each_member(r) { field =>
        fields++;
        if field=="mcpServers" {
            if found { valid=false; }
            found=true;
            var prior:i64= -1;
            json::each_member(r) { key =>
                if str_contains_ci(key,"\\") { valid=false; }
                let start=json::peek(r);
                let value=r.pos;
                json::skip(r);
                if key==name {
                    if !remove || changed || start!='{' || raw[value..r.pos]!=config { valid=false; }
                    changed=true;
                    if prior>=0 { at=prior; end=r.pos; }
                    else {
                        // The key begins at the first quote before the colon.
                        at=value-1;
                        while at>=0 && raw[at]!='"' { at--; }
                        at-=key.len+1;
                        let next=json::peek(r);
                        end=r.pos+(if next==',' { 1 } else { 0 });
                    }
                }
                prior=r.pos;
                count++;
            }
            if !remove { at=r.pos-1; end=at; }
        } else {
            if str_contains_ci(field,"\\") { valid=false; }
            json::skip(r);
        }
    }
    if !json::finish(r) || !valid { return false; }
    if !found { at=r.pos-1; while at>=0 && raw[at]!='}' { at--; } end=at; }
    if at<0 || end<at || end>raw.len || (remove && !changed) || (!remove && count>=MCP_MAX_SERVERS) { return false; }
    out.append(raw[..at]);
    if !remove {
        if !found {
            if fields>0 { out.push(','); }
            out.append("\"mcpServers\":{");
        }
        if count>0 { out.push(','); }
        json::format_key(out,name);
        out.append(config);
        if !found { out.push('}'); }
    }
    out.append(raw[end..]);
    out.len<=MCP_CONFIG_LIMIT
}

fn mcp_store_review() -> bool {
    var home:u8[>..]=[];
    var root:u8[>..]=[];
    if !env("HOME",home) || home.len<2 || home[0]!='/' || !realpath(home,root) || root.len<2 { return false; }
    let base=str(root,"/.kwrok");
    if stat_kind(base,false)==0 && !make_dir(base) { return false; }
    if !market_directory_ok(base) { return false; }
    let lock=kar_lock_reserved_turn(base);
    if lock<0 { return false; }
    defer kar_unlock_fd(lock);
    let path=str(base,"/mcp.json");
    var raw:u8[>..]=[];
    let exists=stat_kind(path,false)!=0;
    if exists {
        if !market_read_regular(path,MCP_CONFIG_LIMIT,raw) { return false; }
    } else { raw.append("{}\n"); }
    var data:u8[>..]=[];
    let draft=mcp_review.config[..];
    let entry=if mcp_review.removing { str(draft) }
        else { str(draft[..draft.len-1],",\"_kgame\":\"",hash(draft),"\"}") };
    if !mcp_edit_config(raw,mcp_review.name,entry,mcp_review.removing,data) { return false; }
    let tmp=str(base,"/.mcp-",getpid(),"-",random_seed());
    if stat_kind(tmp,false)!=0 { return false; }
    defer { let _=delete_file(tmp); }
    if !write_file_atomic(tmp,data) || !chmod(tmp,384) { return false; }
    if !exists { return market_move(tmp,path); }
    var current:u8[>..]=[];
    market_read_regular(path,MCP_CONFIG_LIMIT,current) && current==raw && rename_file(tmp,path)
}

// Only offer removal for unchanged entries created here. Confirming removal
// compares the full serialized record with the current file under the lock.
fn mcp_managed_entry(app:AppState&,entry:json::Node?) -> Span {
    let receipt=kar_json_field(entry,"_kgame");
    if receipt.len==0 || receipt.len>20 { return arena_empty(); }
    var body:u8[>..]=[];
    json_serialize_node(entry,body);
    let suffix=str(",\"_kgame\":\"",receipt,"\"}");
    let end=body.len-suffix.len;
    if end<2 || body[end..]!=suffix || str(hash(str(body[..end],"}")))!=receipt { return arena_empty(); }
    app.put_txt(body)
}

fn mcp_accept_review(app:AppState&,now:i64) -> bool {
    let zh=app.zh_locale;
    if mcp_review.tree!=app.active_worktree_id || mcp_review.name.len==0 || mcp_review.config.len==0 { return false; }
    for s in app.sessions {
        if session_running(app,s.id) {
            show_toast(app,tr(zh,"任务结束后再修改 MCP","Wait for running tasks to finish"),true,now);
            return true;
        }
    }
    let dir=str(active_worktree_dir(app));
    load_mcp_configs(app,dir,true);
    let before=mcp_server_index(app,mcp_review.name);
    let remove=mcp_review.removing;
    if remove && (before<0 || app.txt(app.mcp_servers[before].managed)!=mcp_review.config) {
        show_toast(app,tr(zh,"服务器配置已变更，已保留原文件","Server configuration changed. File kept."),true,now);
        mcp_reset_install();
        return true;
    }
    if !remove && (before>=0 || app.mcp_servers.len>=MCP_MAX_SERVERS) {
        show_toast(app,tr(zh,"存在同名服务器或已达数量上限","Duplicate name or server limit reached"),true,now);
        return true;
    }
    if !mcp_store_review() {
        show_toast(app,tr(zh,"写入失败，请检查 mcp.json、重名和目录权限","Could not save. Check mcp.json, name conflicts and permissions."),true,now);
        return true;
    }
    if remove { installed_apply(app,app.mcp_servers[before].preference,false,false); }
    load_mcp_configs(app,dir);
    let idx=mcp_server_index(app,mcp_review.name);
    let ok=if remove { idx<0 } else { idx>=0 && app.mcp_servers[idx].managed.len>0 };
    mcp_reset_install();
    market.panel.scope=0;
    app.reset_changes_scroll=true;
    if !ok { show_toast(app,tr(zh,"配置已保存，请重新扫描","Configuration saved. Rescan servers."),true,now); }
    else if !remove { market.panel.reveal=SKILL_MAX_COUNT+idx; }
    true
}

fn mcp_install_action(app:AppState&,act:i64,now:i64) -> bool {
    if app.top_view!=TopView.Customize || shared_search_busy(app) || app.github_login_open || app.create_modal_open { return false; }
    let zh=app.zh_locale;
    let in_tab=market.managing && app.customize_tab==1;
    if act==MCP_OPEN || (act>=MCP_PRESET && act<MCP_PRESET+mcp_presets.len) {
        if !in_tab && act!=MCP_OPEN && (market.managing || market.detail<0 || market.detail>=market.items.len ||
            market_text(market.items[market.detail].title)!=mcp_presets[act-MCP_PRESET].slug) { return false; }
        market_open(app,true);
        customize_select_tab(app,1);
        if act==MCP_OPEN { return true; }
        let p=mcp_presets[act-MCP_PRESET];
        let err=mcp_prepare_import(app,str("{\"mcpServers\":{\"",p.slug,"\":{\"url\":\"",p.url,"\"}}}"));
        if err.len>0 { show_toast(app,err,true,now); }
        return true;
    }
    if !in_tab { return false; }
    if act==MCP_CANCEL { mcp_reset_install(); return true; }
    if act==MCP_ABORT && mcp_probe.index>=0 { stop_mcp_probe(); return true; }
    if act==MCP_ACCEPT { return mcp_accept_review(app,now); }
    if act==MCP_PASTE {
        var data:u8[>..]=[];
        defer github_wipe(data);
        if !desktop::exchange_clipboard(false,data) { data.clear(); }
        let err=mcp_prepare_import(app,data);
        if err.len>0 { show_toast(app,err,true,now); }
        else {
            editor_set(ED_SEARCH,"");
            app.active_editor_id=ED_NONE;
            market.query.clear();
            app.reset_changes_scroll=true;
        }
        return true;
    }
    let remove=act>=MCP_REMOVE;
    let i=act-(if remove { MCP_REMOVE } else { MCP_CONNECT });
    if i<0 || i>=app.mcp_servers.len || !installed_visible(app,SKILL_MAX_COUNT+i) || market.panel.tree!=app.active_worktree_id { return false; }
    let srv=app.mcp_servers[i];
    if market.panel.keys[SKILL_MAX_COUNT+i]!=srv.preference || srv.preference.len==0 { return false; }
    if remove {
        if srv.managed.len==0 || srv.scope!=1 { return false; }
        mcp_reset_install();
        mcp_review.name.append(app.txt(srv.name));
        mcp_review.config.append(app.txt(srv.managed));
        mcp_review.removing=true;
        mcp_review.tree=app.active_worktree_id;
        app.reset_changes_scroll=true;
        return true;
    }
    if !srv.enabled || mcp_probe.index>=0 || mcp_review.name.len>0 { return false; }
    mcp_probe_begin(app,i,now)
}

fn mcp_install_link(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let _=ui.container(parent,market_chip(MCP_OPEN,th,false,MCP_OPEN).gap(4).accessible(kgpui::Role.Button),"Install MCP") { u,pill =>
        let _=el_icon(u,pill,ICON_MCP,14,th.ink_muted);
        let _=el_nowrap(u,pill,tr(app.zh_locale,"安装 MCP","Install MCP"),14,th.ink_secondary);
    };
}

fn mcp_install_button(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,slug:const u8[:]) {
    for i in mcp_presets.len {
        let p=mcp_presets[i];
        if p.slug!=slug { continue; }
        let exists=mcp_server_index(app,p.slug)>=0;
        let label=if exists { tr(app.zh_locale,"管理 MCP","Manage MCP") }
            else if market.managing { tr(app.zh_locale,"安装","Install") }
            else { tr(app.zh_locale,"安装 MCP","Install MCP") };
        let _=el_pill_btn(ui,parent,label,0,th,if exists { MCP_OPEN } else { MCP_PRESET+i },false,false,28,
            str(if exists { "Manage MCP " } else { "Install MCP " },p.title));
    }
}

fn mcp_build_installer(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    if mcp_review.name.len>0 && mcp_review.tree==app.active_worktree_id {
        let remove=mcp_review.removing;
        let _=ui.container(parent,settings_card(th).px(14).py(14).gap(10)) { u,card =>
            let label=if remove { tr(zh,"卸载全局 MCP","Uninstall global MCP") } else { tr(zh,"安装全局 MCP","Install global MCP") };
            let _=el_text(u,card,str(label," · ",mcp_review.name),15,th.ink_primary,500,false);
            if !remove {
                let _=el_text(u,card,mcp_review.target,13,th.ink_secondary,400,false);
                if mcp_review.name=="figma" {
                    let _=el_text(u,card,tr(zh,"需在 Figma 桌面端的开发模式中启用 MCP。","Enable the MCP server in Figma Desktop Dev Mode."),13,th.ink_secondary,400,false);
                }
            }
            let note=if remove { tr(zh,"仅从 ~/.kwrok/mcp.json 移除此服务器。","Remove this server from ~/.kwrok/mcp.json.") }
                else { tr(zh,"配置以明文保存至 ~/.kwrok/mcp.json。连接时会运行命令或请求该地址，请只安装可信服务器。","Saved in plain text in ~/.kwrok/mcp.json. Connecting runs the command or contacts the URL. Only install trusted servers.") };
            let _=el_text(u,card,note,13,th.ink_muted,400,false);
            let _=u.container(card,kgpui::div(uid()).flex_row().items_center().gap(10)) { v,row =>
                let submit=if remove { tr(zh,"确认卸载","Confirm uninstall") } else { tr(zh,"确认安装","Confirm install") };
                market_button(v,row,th,uid(),MCP_ACCEPT,submit,if remove { "Confirm MCP uninstall" } else { "Confirm MCP install" });
                let _=el_pill_btn(v,row,tr(zh,"取消","Cancel"),0,th,MCP_CANCEL,false,false,28,"Cancel MCP changes");
            };
        };
        return;
    }
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().gap(8)) { u,row =>
        let _=el_label_grow(u,row,tr(zh,"安装 MCP 服务器","Install MCP servers"),14,th.ink_primary,500);
        let _=el_pill_btn(u,row,tr(zh,"粘贴 JSON","Paste JSON"),ICON_PLUS,th,MCP_PASTE,false,false,28,"Paste MCP JSON");
    };
    let _=ui.container(parent,settings_card(th)) { u,card =>
        var count=0;
        for i in mcp_presets.len {
            let p=mcp_presets[i];
            if !customize_matches(p.title,"MCP") || mcp_server_index(app,p.slug)>=0 { continue; }
            if count>0 { settings_divider(u,card,th); }
            count++;
            let _=u.container(card,kgpui::div(uid()).flex_row().items_center().gap(10).w_full().min_w(0).px(14).py(10)) { v,row =>
                market_badge(v,row,p.title,market_brand_icon(p.slug));
                let _=el_label_grow(v,row,p.title,14,th.ink_primary,500);
                mcp_install_button(v,row,app,th,p.slug);
            };
        }
        if count>0 { settings_divider(u,card,th); }
        let _=u.container(card,kgpui::div(uid()).flex_col().w_full().min_w(0).px(14).py(10)) { v,row =>
            let _=el_text(v,row,tr(zh,"自定义安装请粘贴单个 mcpServers 配置，支持 stdio 和 HTTP。","Paste a single mcpServers entry for custom stdio or HTTP servers."),13,th.ink_muted,400,false);
        };
    };
}

// One explicit desktop connection at a time. Keep the registered tools
// intact while a refresh is pending, including when the user cancels.
enum McpStep { Stdio, Initialize, Notify, List }
root struct McpProbe {
    index:i64= -1, tree:i64= -1, server:McpServerCfg=McpServerCfg {..},
    dir:u8[>..], stamp:u64=0, step:McpStep=McpStep.Stdio,
    pid:i64= -1, deadline:i64=0, stdout_done:bool=false, stderr_done:bool=false,
    config:u8[>..], reply:u8[>..],
}
var mcp_probe=McpProbe {..};

fn stop_mcp_probe() {
    if mcp_probe.pid>=0 {
        let _=proc_kill(mcp_probe.pid,9);
        let _=proc_wait(mcp_probe.pid);
        proc_close(mcp_probe.pid);
        mcp_probe.pid= -1;
    }
    mcp_probe.index= -1;
    mcp_probe.dir.clear();
    github_wipe(mcp_probe.config);
    github_wipe(mcp_probe.reply);
}

fn mcp_probe_http(step:McpStep,body:const u8[:]) -> bool {
    var argv:u8[>..]=[];
    for arg in MCP_HTTP_CURL { argv_push(argv,arg); }
    argv_finish(argv);
    let prefix=mcp_probe.config.len;
    mcp_http_payload(mcp_probe.config,body);
    mcp_probe.step=step;
    mcp_probe.stdout_done=false;
    mcp_probe.stderr_done=false;
    github_wipe(mcp_probe.reply);
    mcp_probe.pid=proc_spawn_ex(argv,"/","",true,mcp_probe.config,true,true);
    mcp_probe.config.resize(prefix,0);
    mcp_probe.pid>=0
}

fn mcp_probe_finish(app:AppState&,now:i64,ok:bool,result:const u8[:]) -> bool {
    let i=mcp_probe.index;
    var global_bytes:u8[>..]=[];
    var project:u8[>..]=[];
    let changed=mcp_config_stamp(mcp_probe.dir,global_bytes,project)!=mcp_probe.stamp;
    stop_mcp_probe();
    if changed {
        show_toast(app,tr(app.zh_locale,"MCP 配置已变更，请重新扫描","MCP configuration changed. Rescan servers."),true,now);
    } else if !mcp_register_tools(app,i,ok,result,"MCP connection failed") {
        show_toast(app,tr(app.zh_locale,"连接失败，请检查 MCP 配置和服务状态","Connection failed. Check the MCP configuration and service."),true,now);
    }
    true
}

fn mcp_probe_begin(app:AppState&,i:i64,now:i64) -> bool {
    if mcp_probe.index>=0 || i<0 || i>=app.mcp_servers.len || !app.mcp_servers[i].enabled { return false; }
    let srv=app.mcp_servers[i];
    let wi=find_worktree_idx(app,app.active_worktree_id);
    var global_bytes:u8[>..]=[];
    var project:u8[>..]=[];
    let dir=active_worktree_dir(app);
    let stamp=mcp_config_stamp(dir,global_bytes,project);
    if wi>=0 && (app.integration_tree!=app.active_worktree_id || stamp!=app.worktrees[wi].mcp_stamp) {
        show_toast(app,tr(app.zh_locale,"MCP 配置已变更，请重新扫描","MCP configuration changed. Rescan servers."),true,now);
        return true;
    }
    mcp_probe.index=i;
    mcp_probe.server=srv;
    mcp_probe.tree=app.active_worktree_id;
    mcp_probe.stamp=stamp;
    mcp_probe.dir.append(dir);
    mcp_probe.deadline=now+(if srv.transport==1 { 12000 } else { 8000 });
    if srv.transport==1 {
        var err:u8[>..]=[];
        if mcp_http_config(app.txt(srv.url),app.txt(srv.headers_json),mcp_probe.config,err) &&
           mcp_probe_http(McpStep.Initialize,MCP_HTTP_INIT) { return true; }
    } else {
        mcp_probe.step=McpStep.Stdio;
        mcp_probe.stdout_done=false;
        mcp_probe.stderr_done=false;
        mcp_probe.pid=mcp_stdio_start(app.txt(srv.command),app.txt(srv.args_json),dir,"tools/list","{}");
        if mcp_probe.pid>=0 { return true; }
    }
    mcp_probe_finish(app,now,false,"")
}

fn poll_mcp_probe(app:AppState&,now:i64) -> bool {
    let pid=mcp_probe.pid;
    if pid<0 { return false; }
    let i=mcp_probe.index;
    if app.top_view!=TopView.Customize || !market.managing || app.customize_tab!=1 ||
       app.active_worktree_id!=mcp_probe.tree || active_worktree_dir(app)!=mcp_probe.dir ||
       i<0 || i>=app.mcp_servers.len || app.mcp_servers[i]!=mcp_probe.server {
        stop_mcp_probe();
        return true;
    }
    // Bounded reads only. A process that closes its output early may still
    // be running, so also wait for the nonblocking exit flag before reaping.
    var result:u8[>..]=[];
    var err:u8[>..]=[];
    for _ in 4 {
        let flags=proc_poll(pid,0);
        if flags<0 || now>=mcp_probe.deadline { return mcp_probe_finish(app,now,false,""); }
        if flags==0 { break; }
        if !mcp_probe.stdout_done && (flags&1)!=0 {
            let n=proc_read_out(pid,mcp_probe.reply,32768);
            mcp_probe.stdout_done=n==0;
            let size=mcp_probe.reply.len;
            if size>4194304 { return mcp_probe_finish(app,now,false,""); }
            if mcp_probe.step==McpStep.Stdio && n>0 && mcp_probe.reply[size-1]=='\n' &&
               mcp_parse_jsonrpc_line(mcp_probe.reply,2,result,err) {
                return mcp_probe_finish(app,now,err.len==0,result);
            }
        }
        if !mcp_probe.stderr_done && (flags&2)!=0 {
            var discard:u8[>..]=[];
            mcp_probe.stderr_done=proc_read_err(pid,discard,8192)==0;
        }
        if !mcp_probe.stdout_done || !mcp_probe.stderr_done || (flags&4)==0 { continue; }
        let code=proc_wait(pid);
        proc_close(pid);
        mcp_probe.pid= -1;
        if mcp_probe.step!=McpStep.Stdio && !mcp_http_status(code,mcp_probe.reply,err) {
            return mcp_probe_finish(app,now,false,"");
        }
        if mcp_probe.step==McpStep.Initialize {
            if mcp_http_initialized(mcp_probe.config,mcp_probe.reply,err) &&
               mcp_probe_http(McpStep.Notify,MCP_HTTP_READY) { return false; }
        } else if mcp_probe.step==McpStep.Notify {
            if mcp_probe_http(McpStep.List,"{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/list\",\"params\":{}}") { return false; }
        } else if mcp_parse_jsonrpc_line(mcp_probe.reply,2,result,err) && err.len==0 {
            return mcp_probe_finish(app,now,true,result);
        }
        return mcp_probe_finish(app,now,false,"");
    }
    false
}
