namespace kwrok;
import os;
import json;
import std;
import math;
import kgpui;

// Pure-K WKWebView DOM + Computed CSS + Console + Network Diagnostics Probe:
// - Injects a lightweight zero-dependency JS probe into WKWebView via WKUserScript / evaluateJavaScript
// - Captures console.error/warn, window.onerror, unhandledrejection, and failed fetch/XHR requests
// - Inspects exact DOM element at viewport point (nx, ny) or CSS selector (outerHTML, selector, computed CSS)
// - Bridges visual/runtime diagnostics straight into Design Mode notes, chat drafts, and Agent Loop tools

let WEB_PROBE_DIAG: i64 = 1;
let WEB_PROBE_DOM: i64 = 2;
let WEB_PROBE_AGENT: i64 = 3;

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
}

fn web_probe_bootstrap_js() -> const u8[:] {
    "(function(){if(window.__kworkProbeInstalled)return;'use strict';window.__kworkProbeInstalled=true;var P={console:[],network:[]};window.__kworkProbe=P;function push(a,v){a.push(v);if(a.length>64)a.shift();}function fmt(args){var s=[];for(var i=0;i<args.length;i++){try{var x=args[i];s.push(typeof x==='string'?x:JSON.stringify(x));}catch(e){s.push(String(args[i]));}}return s.join(' ').slice(0,800);}var ce=console.error,cw=console.warn;console.error=function(){push(P.console,{level:'error',msg:fmt(arguments),ts:Date.now()});if(ce)ce.apply(console,arguments);};console.warn=function(){push(P.console,{level:'warn',msg:fmt(arguments),ts:Date.now()});if(cw)cw.apply(console,arguments);};window.addEventListener('error',function(e){push(P.console,{level:'error',msg:String(e.message||'Error')+(e.filename?' @ '+e.filename+':'+e.lineno:''),ts:Date.now()});});window.addEventListener('unhandledrejection',function(e){push(P.console,{level:'error',msg:'UnhandledRejection: '+String(e.reason||''),ts:Date.now()});});if(window.fetch){var of=window.fetch;window.fetch=function(u,o){var url=typeof u==='string'?u:(u&&u.url?u.url:String(u));var m=(o&&o.method)?o.method:'GET';return of.apply(this,arguments).then(function(r){if(!r.ok)push(P.network,{kind:'fetch',method:m,url:url.slice(0,400),status:r.status,ts:Date.now()});return r;},function(err){push(P.network,{kind:'fetch',method:m,url:url.slice(0,400),status:0,error:String(err).slice(0,240),ts:Date.now()});throw err;});};}if(window.XMLHttpRequest){var xo=XMLHttpRequest.prototype.open,xs=XMLHttpRequest.prototype.send;XMLHttpRequest.prototype.open=function(m,u){this.__kwM=m;this.__kwU=String(u||'');return xo.apply(this,arguments);};XMLHttpRequest.prototype.send=function(){var self=this;self.addEventListener('loadend',function(){if(self.status===0||self.status>=400)push(P.network,{kind:'xhr',method:self.__kwM||'GET',url:(self.__kwU||'').slice(0,400),status:self.status,ts:Date.now()});});return xs.apply(this,arguments);};}function cssPath(el){if(!el||el.nodeType!==1)return '';if(el.id)return '#'+el.id;var parts=[],cur=el;for(var d=0;cur&&cur.nodeType===1&&d<6;d++){var s=cur.tagName.toLowerCase();if(cur.id){parts.unshift('#'+cur.id);break;}if(cur.className&&typeof cur.className==='string'){var cs=cur.className.trim().split(/\\s+/).slice(0,2).filter(Boolean);if(cs.length)s+='.'+cs.join('.');}parts.unshift(s);cur=cur.parentElement;}return parts.join(' > ');}function packEl(el){if(!el)return null;var r=el.getBoundingClientRect();var cs=window.getComputedStyle?getComputedStyle(el):{};var keys=['display','position','color','backgroundColor','fontSize','fontFamily','fontWeight','padding','margin','border','borderRadius','width','height'];var st={};for(var i=0;i<keys.length;i++){if(cs[keys[i]])st[keys[i]]=cs[keys[i]];}return {selector:cssPath(el),tag:el.tagName.toLowerCase(),id:el.id||'',text:(el.innerText||'').trim().slice(0,400),html:(el.outerHTML||'').slice(0,2048),rect:{x:Math.round(r.x),y:Math.round(r.y),w:Math.round(r.width),h:Math.round(r.height)},styles:st};}window.__kworkCollectDiagnostics=function(){return JSON.stringify({url:location.href,title:document.title||'',console:P.console,network:P.network});};window.__kworkInspectAt=function(nx,ny){var x=Math.max(0,Math.min(window.innerWidth-1,nx*window.innerWidth));var y=Math.max(0,Math.min(window.innerHeight-1,ny*window.innerHeight));var el=document.elementFromPoint(x,y);return JSON.stringify({url:location.href,element:packEl(el),console:P.console,network:P.network});};window.__kworkInspectSelector=function(sel){var el=sel?document.querySelector(sel):document.body;return JSON.stringify({url:location.href,title:document.title||'',element:packEl(el),console:P.console,network:P.network});};})();"
}

fn web_probe_inspect_point_js(nx: f32, ny: f32) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(web_probe_bootstrap_js());
    out.append("window.__kworkInspectAt(");
    out.append(str(clamp(nx, 0.0, 1.0)));
    out.push(',');
    out.append(str(clamp(ny, 0.0, 1.0)));
    out.append(");");
    out
}

fn web_probe_inspect_selector_js(selector: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(web_probe_bootstrap_js());
    out.append("window.__kworkInspectSelector(");
    json::format_string(out, selector);
    out.append(");");
    out
}

fn web_probe_collect_diag_js() -> u8[>..] {
    var out: u8[>..] = [];
    out.append(web_probe_bootstrap_js());
    out.append("window.__kworkCollectDiagnostics();");
    out
}

fn web_probe_apply_json(app: AppState&, tab_idx: i64, raw_json: const u8[:], now_ms: i64) -> bool {
    if tab_idx < 0 || tab_idx >= app.web_tabs.len || raw_json.len < 2 { return false; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw_json, nodes, decoded);
    if err.len > 0 { return false; }

    var pr = app.web_tabs[tab_idx].probe;
    let el = json::member(root, "element");
    if el {
        let sel = kar_json_field(el, "selector");
        let tag = kar_json_field(el, "tag");
        let html = kar_json_field(el, "html");
        if sel.len > 0 { pr.selector = app.put_txt(sel); }
        if tag.len > 0 { pr.tag = app.put_txt(tag); }
        if html.len > 0 { pr.html = app.put_txt(html); }
        let st = json::member(el, "styles");
        if st {
            var css_buf: u8[>..] = [];
            json_serialize_node(st, css_buf);
            pr.css = app.put_txt(css_buf);
        }
    }

    var errs: i64 = 0;
    var warns: i64 = 0;
    let cons = json::member(root, "console");
    if cons {
        var cbuf: u8[>..] = [];
        json_serialize_node(cons, cbuf);
        pr.console_json = app.put_txt(cbuf);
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
        pr.network_json = app.put_txt(nbuf);
        var c = net_arr.first;
        while c { net_fails++; c .= c.next; }
    }

    pr.error_count = errs;
    pr.warn_count = warns;
    pr.net_fail_count = net_fails;
    pr.last_updated_ms = now_ms;
    app.web_tabs[tab_idx].probe = pr;
    true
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
                out.append("### Console Diagnostics\n");
                var c = arr.first;
                var shown: i64 = 0;
                while c && shown < 16 {
                    out.append("- ["); out.append(kar_json_field(c, "level")); out.append("] ");
                    out.append(kar_json_field(c, "msg")); out.push('\n');
                    shown++;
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
