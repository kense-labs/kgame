namespace kgame;
import os;
import json;
import std;
import math;
import kgpui;

// Pure-K WKWebView DOM + Computed CSS + Console + Network Diagnostics Probe:
// - Injects a lightweight zero-dependency JS probe into WKWebView via WKUserScript / evaluateJavaScript
// - Displays local console output and captures errors, warnings and failed fetch/XHR requests
// - Inspects exact DOM element at viewport point (nx, ny) or CSS selector (outerHTML, selector, computed CSS)
// - Bridges visual/runtime diagnostics straight into Design Mode notes, chat drafts, and Agent Loop tools

let WEB_PROBE_DIAG: i64 = 1;
let WEB_PROBE_DOM: i64 = 2;
let WEB_PROBE_AGENT: i64 = 3;
let WEB_PROBE_CONSOLE:i64=4;
let WEB_CONSOLE_ROWS:i64=64;
let WEB_PROBE_MAX:i64=65536;

struct WebProbeState {
    selector: Span,
    tag: Span,
    html: Span,
    css: Span,
    console_json: Span,
    network_json: Span,
    error_count: i64 = 0,
    warn_count: i64 = 0,
    net_fail_count: i64 = 0,
    diag_serial: i64 = 0,
    dom_serial: i64 = 0,
    last_updated_ms: i64 = 0,
    // Local display only. Ordinary console output never joins the diagnostic
    // data used for notes, chat drafts or the browser_inspect tool.
    console_serial:i64=0,
    console_due_ms:i64=0,
    console_rev:i64=0,
    console_text:Span=Span {0,0},
    console_capacity:i64=0,
    console_json_capacity:i64=0,
    network_json_capacity:i64=0,
}

fn web_probe_reset(page:WebTab&) {
    let old=page.probe;
    // Invalidate outstanding completions even on a reload of the same URL.
    // Only the private scratch storage survives. No row is visible until the
    // new document has supplied its own snapshot.
    page.probe=WebProbeState {
        console_json:Span {old.console_json.start,0},network_json:Span {old.network_json.start,0},
        console_text:Span {old.console_text.start,0},console_capacity:old.console_capacity,
        console_json_capacity:old.console_json_capacity,network_json_capacity:old.network_json_capacity,..};
}

fn web_console_tick(page:WebTab&,now:i64) {
    if !page.console_open || !page.visible || page.view==0 || page.loading || page.failed || page.pending ||
       page.url.len==0 || now<page.probe.console_due_ms { return; }
    if page.probe.console_serial!=0 && page.probe.console_due_ms>0 && now-page.probe.console_due_ms<4000 { return; }
    page.probe.console_due_ms=now+650;
    let _=web_eval_js(page,WEB_PROBE_CONSOLE,str("window.__kgameReadConsole(",page.probe.console_rev,",false);"));
}

fn web_console_clear(app:AppState&,i:i64) {
    if i<0 || i>=app.web_tabs.len || app.web_tabs[i].owner!=app.active_worktree_id || !app.web_tabs[i].console_open { return; }
    var pr=app.web_tabs[i].probe;
    for old in [pr.console_text,pr.console_json,pr.network_json] {
        for j in 0..old.len { app.arena_bytes[old.start+j]=0; }
    }
    pr.console_text.len=0;
    pr.console_json.len=0;
    pr.network_json.len=0;
    pr.console_rev=0;
    pr.error_count=0;
    pr.warn_count=0;
    pr.net_fail_count=0;
    pr.console_serial=0;
    pr.dom_serial=0;
    pr.diag_serial=0;
    pr.console_due_ms=app.motion.now_ms+650;
    app.web_tabs[i].probe=pr;
    if !app.web_tabs[i].pending && !app.web_tabs[i].loading && !app.web_tabs[i].failed {
        let _=web_eval_js(app.web_tabs[i],WEB_PROBE_CONSOLE,"window.__kgameReadConsole(0,true);");
    }
}

fn web_probe_bootstrap_js() -> u8[>..] {
    var out:u8[>..]=[];
    out.append("(function(){'use strict';if(window.__kgameProbeInstalled)return;window.__kgameProbeInstalled=true;");
    out.append("var P={console:[],network:[]},rows=[],rev=1;window.__kgameProbe=P;");
    out.append("function clip(x,n){return String(x).slice(0,n).replace(/[\\uD800-\\uDBFF]$/,'');}");
    out.append("function append(a,v){a.push(v);if(a.length>64)a.shift();}");
    out.append("function write(level,msg,ts){append(rows,{level:level,msg:clip(msg,800),ts:ts});rev++;}");
    out.append("function push(a,v){if(a===P.console){v.msg=clip(v.msg,800);write(v.level,v.msg,v.ts);}else{v.method=clip(v.method||'GET',16);write('network',v.method+' '+v.url+' — '+(v.status?'HTTP '+v.status:(v.error||'Network error')),v.ts);}append(a,v);}");
    out.append("function clear(){rows.length=0;P.console.length=0;P.network.length=0;rev++;}");
    // Preview a small number of data properties. Never stringify the entire object graph.
    out.append("function fmt(args){var s='';for(var i=0;i<args.length&&i<24&&s.length<800;i++){if(i)s+=' ';var x=args[i];try{");
    out.append("if(!x||typeof x!=='object'){s+=typeof x==='function'?'[Function]':clip(x,800);continue;}");
    out.append("if(x instanceof Error){s+=clip(x,800);continue;}if(Array.isArray(x)){s+='Array('+x.length+')';continue;}");
    out.append("var p=[],n=0;for(var k in x){if(++n>6){p.push('…');break;}var d=Object.getOwnPropertyDescriptor(x,k);if(!d)continue;var v=d.value;");
    out.append("p.push(clip(k,48)+': '+(!('value' in d)?'[Accessor]':(v&&typeof v==='object'?'[…]':(typeof v==='function'?'[Function]':clip(v,96)))));}s+='{'+p.join(', ')+'}';");
    out.append("}catch(e){s+='[…]';}}return clip(s,800);}");
    out.append("['log','info','debug','warn','error','clear'].forEach(function(level){var f=console[level];if(typeof f!=='function')return;");
    out.append("console[level]=function(){try{if(level==='clear')clear();else if(level==='error'||level==='warn')push(P.console,{level:level,msg:fmt(arguments),ts:Date.now()});");
    out.append("else write(level,fmt(arguments),Date.now());}catch(e){}return f.apply(console,arguments);};});");
    // Bound the UTF-8 response below the native 64 KiB bridge even for CJK text.
    out.append("window.__kgameReadConsole=function(last,reset){if(reset)clear();if(last===rev)return '';var a=rows.slice(),out='';");
    out.append("do{out=JSON.stringify({consoleRevision:rev,entries:a});if(out.length<=20000||a.length<=1)break;a=a.slice(Math.ceil(a.length/2));}while(a.length);return out;};");
    out.append("window.addEventListener('error',function(e){push(P.console,{level:'error',msg:String(e.message||'Error')+(e.filename?' @ '+e.filename+':'+e.lineno:''),ts:Date.now()});});");
    out.append("window.addEventListener('unhandledrejection',function(e){push(P.console,{level:'error',msg:'UnhandledRejection: '+String(e.reason||''),ts:Date.now()});});");
    out.append("if(window.fetch){var of=window.fetch;window.fetch=function(u,o){var url=typeof u==='string'?u:(u&&u.url?u.url:String(u));var m=(o&&o.method)?o.method:'GET';return of.apply(this,arguments).then(function(r){if(!r.ok)push(P.network,{kind:'fetch',method:m,url:url.slice(0,400),status:r.status,ts:Date.now()});return r;},function(err){push(P.network,{kind:'fetch',method:m,url:url.slice(0,400),status:0,error:String(err).slice(0,240),ts:Date.now()});throw err;});};}");
    out.append("if(window.XMLHttpRequest){var xo=XMLHttpRequest.prototype.open,xs=XMLHttpRequest.prototype.send;XMLHttpRequest.prototype.open=function(m,u){this.__kwM=m;this.__kwU=String(u||'');return xo.apply(this,arguments);};XMLHttpRequest.prototype.send=function(){var self=this;self.addEventListener('loadend',function(){if(self.status===0||self.status>=400)push(P.network,{kind:'xhr',method:self.__kwM||'GET',url:(self.__kwU||'').slice(0,400),status:self.status,ts:Date.now()});});return xs.apply(this,arguments);};}");
    out.append("function cssPath(el){if(!el||el.nodeType!==1)return '';if(el.id)return '#'+el.id;var parts=[],cur=el;for(var d=0;cur&&cur.nodeType===1&&d<6;d++){var s=cur.tagName.toLowerCase();if(cur.id){parts.unshift('#'+cur.id);break;}if(cur.className&&typeof cur.className==='string'){var cs=cur.className.trim().split(/\\s+/).slice(0,2).filter(Boolean);if(cs.length)s+='.'+cs.join('.');}parts.unshift(s);cur=cur.parentElement;}return parts.join(' > ');}");
    out.append("function packEl(el){if(!el)return null;var r=el.getBoundingClientRect();var cs=window.getComputedStyle?getComputedStyle(el):{};var keys=['display','position','color','backgroundColor','fontSize','fontFamily','fontWeight','padding','margin','border','borderRadius','width','height'];var st={};for(var i=0;i<keys.length;i++){if(cs[keys[i]])st[keys[i]]=cs[keys[i]];}return {selector:cssPath(el),tag:el.tagName.toLowerCase(),id:el.id||'',text:(el.innerText||'').trim().slice(0,400),html:(el.outerHTML||'').slice(0,2048),rect:{x:Math.round(r.x),y:Math.round(r.y),w:Math.round(r.width),h:Math.round(r.height)},styles:st};}");
    // Keep DOM inspection usable even if the page produced a large burst of errors.
    out.append("function diagnostics(info){var c=P.console,n=P.network,s;info.url=clip(location.href,2048);info.title=clip(document.title||'',512);");
    out.append("for(;;){info.console=c;info.network=n;s=JSON.stringify(info);if(s.length<=20000)return s;if(!c.length&&!n.length)return '';");
    out.append("if(c.length>=n.length)c=c.slice(Math.ceil(c.length/2));else n=n.slice(Math.ceil(n.length/2));}}");
    out.append("window.__kgameCollectDiagnostics=function(){return diagnostics({});};");
    out.append("window.__kgameInspectAt=function(nx,ny){var x=Math.max(0,Math.min(window.innerWidth-1,nx*window.innerWidth));var y=Math.max(0,Math.min(window.innerHeight-1,ny*window.innerHeight));var el=document.elementFromPoint(x,y);return diagnostics({element:packEl(el)});};");
    out.append("window.__kgameInspectSelector=function(sel){var el=sel?document.querySelector(sel):document.body;return diagnostics({element:packEl(el)});};})();");
    out
}

fn web_probe_inspect_point_js(nx: f32, ny: f32) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(web_probe_bootstrap_js());
    out.append("window.__kgameInspectAt(");
    out.append(str(clamp(nx, 0.0, 1.0)));
    out.push(',');
    out.append(str(clamp(ny, 0.0, 1.0)));
    out.append(");");
    out
}

fn web_probe_inspect_selector_js(selector: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(web_probe_bootstrap_js());
    out.append("window.__kgameInspectSelector(");
    json::format_string(out, selector);
    out.append(");");
    out
}

fn web_probe_collect_diag_js() -> u8[>..] {
    var out: u8[>..] = [];
    out.append(web_probe_bootstrap_js());
    out.append("window.__kgameCollectDiagnostics();");
    out
}

// These three spans are private to one WebTab. Grow geometrically and reuse
// their storage so console polling cannot keep appending to the text arena.
fn web_probe_store(app:AppState&,old:Span,capacity:i64&,data:const u8[:]) -> Span {
    if data.len>WEB_PROBE_MAX { return old; }
    if app.txt(old)==data { return old; }
    var start=old.start;
    if data.len>capacity {
        capacity=256;
        while capacity<data.len { capacity*=2; }
        var reserved:u8[>..]=[];
        reserved.resize(capacity,0);
        start=app.put_txt(reserved).start;
    }
    for i in data.len { app.arena_bytes[start+i]=data[i]; }
    if old.len>data.len {
        for i in data.len..old.len { app.arena_bytes[old.start+i]=0; }
    }
    Span {start,data.len}
}

// One severity byte, an eight-byte local time and one UTF-8 message per
// line. Rendering the panel requires no JSON parsing or timestamp conversion.
fn web_console_line(out:u8[>..]&,node:json::Node?,network:bool) {
    let level,_=json::as_string(json::member(node,"level"));
    let code:u8=if network || level=="network" { 'N' } else if level=="error" { 'E' }
        else if level=="warn" { 'W' } else if level=="info" { 'I' } else if level=="debug" { 'D' } else { 'L' };
    let ts,ok=json::as_i64(json::member(node,"ts"));
    out.push(code);
    if ok && ts>0 && ts<253402300800000 {
        let sec=ts/1000;
        out.append(flow_time(flow_clock(sec).stamp));
        out.push(':');
        out.append(digits2(sec%60));
    } else { out.append("        "); }
    var detail:u8[>..]=[];
    if network {
        let status,_=json::as_i64(json::member(node,"status"));
        detail.append(kar_json_field(node,"method"));
        detail.push(' ');
        detail.append(kar_json_field(node,"url"));
        if status>0 { format(detail," — HTTP ",status); }
        else { detail.append(" — "); detail.append(kar_json_field(node,"error")); }
    }
    let value,has_msg=json::as_string(json::member(node,"msg"));
    let msg=if network { detail[..] } else if has_msg { value } else { "" };
    let n=utf8_limit(msg,896);
    for c in msg[..n] { out.push(if c<32 || c==127 { ' ' } else { c }); }
    if n<msg.len { out.append("…"); }
    out.push('\n');
}

fn web_console_lines(out:u8[>..]&,items:json::Node?,network:bool) {
    guard items else { return; }
    match items.val { Arr => {}, _ => { return; }, }
    var count=0;
    var cursor=items.first;
    while cursor { count++; cursor .= cursor.next; }
    var skip=max(0,count-WEB_CONSOLE_ROWS);
    var item=items.first;
    while item {
        if skip>0 { skip--; }
        else if out.len+910<=WEB_PROBE_MAX { web_console_line(out,item,network); }
        item .= item.next;
    }
}

fn web_probe_apply_json(app: AppState&, tab_idx: i64, raw_json: const u8[:], now_ms: i64, console_only:bool=false) -> bool {
    if tab_idx < 0 || tab_idx >= app.web_tabs.len || raw_json.len < 2 || raw_json.len>WEB_PROBE_MAX ||
       app.web_tabs[tab_idx].loading || app.web_tabs[tab_idx].pending || app.web_tabs[tab_idx].failed ||
       !kgpui::valid_utf8(raw_json) { return false; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw_json, nodes, decoded);
    if err.len > 0 { return false; }

    var pr = app.web_tabs[tab_idx].probe;
    if console_only {
        if !app.web_tabs[tab_idx].console_open || app.web_tabs[tab_idx].owner!=app.active_worktree_id { return false; }
        let revision,ok=json::as_i64(json::member(root,"consoleRevision"));
        if !ok || revision<=pr.console_rev { return false; }
        let items=json::member(root,"entries");
        guard items else { return false; }
        match items.val { Arr => {}, _ => { return false; }, }
        var text:u8[>..]=[];
        web_console_lines(text,items,false);
        let changed=pr.console_rev==0 || app.txt(pr.console_text)!=text;
        pr.console_text=web_probe_store(app,pr.console_text,pr.console_capacity,text);
        pr.console_rev=revision;
        app.web_tabs[tab_idx].probe=pr;
        return changed;
    }
    var changed=false;
    let el = json::member(root, "element");
    if el {
        let sel = kar_json_field(el, "selector");
        let tag = kar_json_field(el, "tag");
        let html = kar_json_field(el, "html");
        if sel.len>0 && app.txt(pr.selector)!=sel { pr.selector=app.put_txt(sel); changed=true; }
        if tag.len>0 && app.txt(pr.tag)!=tag { pr.tag=app.put_txt(tag); changed=true; }
        if html.len>0 && app.txt(pr.html)!=html { pr.html=app.put_txt(html); changed=true; }
        let st = json::member(el, "styles");
        if st {
            var css_buf: u8[>..] = [];
            json_serialize_node(st, css_buf);
            if app.txt(pr.css)!=css_buf { pr.css=app.put_txt(css_buf); changed=true; }
        }
    }

    var errs: i64 = 0;
    var warns: i64 = 0;
    let cons = json::member(root, "console");
    if cons {
        var cbuf: u8[>..] = [];
        json_serialize_node(cons, cbuf);
        if app.txt(pr.console_json)!=cbuf {
            pr.console_json=web_probe_store(app,pr.console_json,pr.console_json_capacity,cbuf);
            changed=true;
        }
        var c = cons.first;
        while c {
            let lv = kar_json_field(c, "level");
            if str_eq(lv, "error") { errs++; }
            else if str_eq(lv, "warn") { warns++; }
            c .= c.next;
        }
    }

    var net_fails: i64 = 0;
    let net_arr = json::member(root, "network");
    if net_arr {
        var nbuf: u8[>..] = [];
        json_serialize_node(net_arr, nbuf);
        if app.txt(pr.network_json)!=nbuf {
            pr.network_json=web_probe_store(app,pr.network_json,pr.network_json_capacity,nbuf);
            changed=true;
        }
        var c = net_arr.first;
        while c { net_fails++; c .= c.next; }
    }

    if cons {
        pr.error_count = errs;
        pr.warn_count = warns;
    }
    if net_arr { pr.net_fail_count = net_fails; }
    if pr.console_rev==0 && changed {
        var text:u8[>..]=[];
        web_console_lines(text,cons,false);
        web_console_lines(text,net_arr,true);
        pr.console_text=web_probe_store(app,pr.console_text,pr.console_capacity,text);
    }
    pr.last_updated_ms = now_ms;
    app.web_tabs[tab_idx].probe = pr;
    changed
}

fn web_probe_format_context(app: AppState&, tab_idx: i64, include_dom: bool, include_diag: bool, out: u8[>..]&) {
    out.clear();
    if tab_idx < 0 || tab_idx >= app.web_tabs.len { return; }
    let tab = app.web_tabs[tab_idx];
    let pr = tab.probe;
    let url = app.txt(tab.url);
    out.append("## Browser Context");
    if url.len > 0 { out.append(" (`"); out.append(url); out.append("`)"); }
    out.push('\n');

    if include_dom && pr.selector.len > 0 {
        out.append("- **DOM Selector**: `"); out.append(app.txt(pr.selector)); out.append("`\n");
        if pr.css.len > 0 {
            out.append("- **Computed CSS**: `");
            let css = app.txt(pr.css);
            out.append(css[..min(css.len, 1024)]);
            out.append("`\n");
        }
        if pr.html.len > 0 {
            out.append("```html\n");
            let h = app.txt(pr.html);
            out.append(h[..min(h.len, 1800)]);
            out.append("\n```\n");
        }
    }

    if include_diag {
        if pr.console_json.len > 2 {
            var nodes: json::Node[>..] = [];
            var decoded: u8[>..] = [];
            let arr, err = json::parse(app.txt(pr.console_json), nodes, decoded);
            if err.len == 0 && arr && arr.first {
                var c = arr.first;
                var shown: i64 = 0;
                while c && shown < 16 {
                    let level=kar_json_field(c,"level");
                    if level=="warn" || level=="error" {
                        if shown==0 { out.append("### Console Diagnostics\n"); }
                        out.append("- ["); out.append(level); out.append("] ");
                        out.append(kar_json_field(c, "msg")); out.push('\n');
                        shown++;
                    }
                    c .= c.next;
                }
            }
        }
        if pr.network_json.len > 2 {
            var nodes: json::Node[>..] = [];
            var decoded: u8[>..] = [];
            let arr, err = json::parse(app.txt(pr.network_json), nodes, decoded);
            if err.len == 0 && arr && arr.first {
                out.append("### Failed Network Requests\n");
                var c = arr.first;
                var shown: i64 = 0;
                while c && shown < 16 {
                    let st, _ = json::as_i64(json::member(c, "status"));
                    out.append("- "); out.append(kar_json_field(c, "method")); out.push(' ');
                    out.append(kar_json_field(c, "url"));
                    out.append(" -> HTTP "); format(out, st);
                    let em = kar_json_field(c, "error");
                    if em.len > 0 { out.append(" ("); out.append(em); out.push(')'); }
                    out.push('\n');
                    shown++;
                    c .= c.next;
                }
            }
        }
    }
}

fn web_probe_send_to_draft(app: AppState&, tab_idx: i64, include_dom: bool, include_diag: bool, now_ms: i64) -> bool {
    if tab_idx < 0 || tab_idx >= app.web_tabs.len { return false; }
    var ctx_text: u8[>..] = [];
    web_probe_format_context(app, tab_idx, include_dom, include_diag, ctx_text);
    if ctx_text.len == 0 {
        show_toast(app, tr(app.zh_locale, "当前页面没有可发送的 DOM 或报错信息", "No DOM or console/network diagnostics captured yet"), false, now_ms);
        return false;
    }
    let si = design_target(app, app.web_tabs[tab_idx].tab);
    if si < 0 {
        show_toast(app, tr(app.zh_locale, "请先在本工作树打开对话", "Open a chat in this worktree first"), true, now_ms);
        return false;
    }
    let sid = app.sessions[si].id;
    if sid == app.composer_session {
        var cur = str(ed_composer.text);
        if cur.len > 0 && cur[cur.len - 1] != '\n' { cur.push('\n'); }
        cur.append(ctx_text);
        editor_set(ED_COMPOSER, cur);
    } else {
        var cur = str(app.txt(app.sessions[si].draft));
        if cur.len > 0 && cur[cur.len - 1] != '\n' { cur.push('\n'); }
        cur.append(ctx_text);
        app.sessions[si].draft = app.put_txt(cur);
    }
    show_toast(app, tr(app.zh_locale, "已将页面 DOM / 报错上下文加入聊天草稿", "Added browser DOM & diagnostics to chat draft"), false, now_ms);
    true
}

// Agent Loop tool bridges: `browser_inspect` and `browser_navigate`
fn browser_probe_summary_for_agent(app: AppState&, cwd_path: const u8[:], selector: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var target_idx: i64 = -1;
    for i in app.web_tabs.len {
        if app.web_tabs[i].owner == app.active_worktree_id {
            target_idx = i;
            if app.web_tabs[i].visible { break; }
        }
    }
    if target_idx < 0 {
        out.append("no browser tab open for the active worktree; call browser_navigate first");
        return true;
    }
    if app.web_tabs[target_idx].view != 0 {
        let js = if selector.len > 0 { web_probe_inspect_selector_js(selector) } else { web_probe_collect_diag_js() };
        let _ = web_eval_js(app.web_tabs[target_idx], WEB_PROBE_AGENT, js);
    }
    web_probe_format_context(app, target_idx, true, true, out);
    if out.len == 0 { out.append("browser tab open, no diagnostics recorded yet"); }
    true
}

fn browser_agent_navigate(app: AppState&, url: const u8[:], now_ms: i64, out: u8[>..]&) -> bool {
    out.clear();
    let dest = web_target(active_worktree_dir(app), url);
    if dest.len == 0 {
        out.append("error: invalid URL or workspace HTML path");
        return false;
    }
    var target_idx: i64 = -1;
    for i in app.web_tabs.len {
        if app.web_tabs[i].owner == app.active_worktree_id { target_idx = i; break; }
    }
    if target_idx >= 0 {
        let _ = web_navigate(app, target_idx, dest, now_ms);
        out.append(str("navigated worktree browser to ", dest));
        return true;
    }
    if web_new(app, app.focused_group, dest, now_ms) {
        out.append(str("opened new worktree browser tab at ", dest));
        return true;
    }
    out.append("error: could not open browser tab");
    false
}
