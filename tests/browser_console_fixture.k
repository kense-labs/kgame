namespace browser_console_fixture;
import kgame;
import kgpui;
import std;

fn require(ok:bool,why:const u8[:]) { if !ok { abort(why); } }

fn console_layout(app:kgame::AppState&,stacked:bool) {
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    var els=kgpui::Elements {..};
    let page=app.web_tabs[0];
    let width:f32=if stacked { 312 } else { 488 };
    kgame::paint_clear();
    kgame::reset_frame_uids();
    require(els.render_elements(tree,state,kgpui::Rect {0,0,width,520}) { u =>
        let root=u.child(-1,kgpui::div(1).flex_col().size_full());
        kgame::build_web_console(u,root,app,kgame::dark_theme(),page,0,width,stacked);
        let _=u.measure_elements() { text,size => kgpui::Size {text.len*6,18} };
    },"mount console panel");
    let panel=kgame::element_rect(tree,kgame::WEB_CONSOLE_PANEL+page.tab);
    require(panel.w==width && panel.h==(if stacked { 160 } else { 520 }) &&
        kgame::str_contains_ci(els.bytes,"only-on-first") && !kgame::str_contains_ci(els.bytes,"only-on-second"),
        "console layout or tab isolation");
    for cmd in [kgame::WEB_PROBE_REFRESH,kgame::WEB_CONSOLE_CLEAR,kgame::WEB_CONSOLE] {
        let action=kgame::web_button(0,cmd);
        var reached=false;
        for rec in els.records {
            if rec.element.action!=action { continue; }
            let r=kgame::element_rect(tree,rec.element.id);
            reached=els.element_action(tree,tree.hit_target(kgpui::Point {r.x+r.w/2,r.y+r.h/2}))==action;
        }
        require(reached,"unreachable console control");
    }
}

// Native view IDs stay zero. These payloads exercise the two WebKit response
// paths without opening a URL, running JavaScript or touching user data.
fn test_web_console() {
    var app=kgame::AppState {..};
    app.web_enabled=false;
    app.active_worktree_id=11;
    let url=app.put_txt("https://example.invalid/console");
    app.web_tabs.push(kgame::WebTab {tab:1,owner:11,url:url,..});
    app.web_tabs.push(kgame::WebTab {tab:2,owner:11,url:url,..});
    app.web_tabs.push(kgame::WebTab {tab:3,owner:12,url:url,..});
    for i in app.web_tabs.len { app.web_tabs[i].console_open=true; }
    let draft=str(kgame::ed_composer.text);
    let diag="{\"element\":{\"selector\":\"#panel\"},\"console\":[{\"level\":\"warn\",\"msg\":\"obsolete\"},{\"level\":\"error\",\"msg\":\"fixture-error\"}],\"network\":[{\"method\":\"GET\",\"url\":\"/api\",\"status\":404}]}";
    let first="{\"consoleRevision\":9,\"entries\":[{\"level\":\"log\",\"msg\":\"only-on-first\",\"ts\":1766100000000},{\"level\":\"error\",\"msg\":\"fixture-error\"}]}";
    let second="{\"consoleRevision\":8,\"entries\":[{\"level\":\"info\",\"msg\":\"only-on-second\"}]}";
    require(kgame::web_probe_apply_json(app,0,diag,5) && app.web_tabs[0].probe.error_count==1 &&
        app.web_tabs[0].probe.warn_count==1 && app.web_tabs[0].probe.net_fail_count==1 &&
        kgame::str_contains_ci(app.txt(app.web_tabs[0].probe.console_text),"GET /api"),"page diagnostics missing");
    require(kgame::web_probe_apply_json(app,0,first,6,true) && kgame::web_probe_apply_json(app,1,second,6,true) &&
        !kgame::web_probe_apply_json(app,2,first,6,true) && !kgame::web_probe_apply_json(app,0,diag,6,true),
        "tab scope or console response type");
    let size=app.arena_bytes.len;
    require(!kgame::web_probe_apply_json(app,0,first,7,true) && !kgame::web_probe_apply_json(app,0,second,7,true) &&
        !kgame::web_probe_apply_json(app,0,diag,8) && app.arena_bytes.len==size,"unchanged data grew the arena");
    var ctx:u8[>..]=[];
    kgame::web_probe_format_context(app,0,true,true,ctx);
    require(kgame::str_contains_ci(ctx,"fixture-error") && !kgame::str_contains_ci(ctx,"only-on-first") &&
        !kgame::str_contains_ci(ctx,"only-on-second"),"ordinary console data leaked into chat context");
    console_layout(app,false);
    console_layout(app,true);
    app.active_worktree_id=12;
    kgame::web_console_clear(app,0);
    require(app.web_tabs[0].probe.console_rev==9 && app.web_tabs[0].probe.error_count==1,
        "late clear action affected another worktree");
    app.active_worktree_id=11;
    app.web_tabs[0].loading=true;
    let empty="{\"consoleRevision\":10,\"entries\":[]}";
    require(!kgame::web_probe_apply_json(app,0,empty,9,true),"accepted a callback while navigating");
    app.web_tabs[0].loading=false;
    require(!kgame::web_probe_apply_json(app,0,"{\"consoleRevision\":11,\"entries\":{}}",9,true) &&
        app.web_tabs[0].probe.console_rev==9,"malformed snapshot replaced the last good revision");
    app.web_tabs[0].probe.console_serial=17;
    app.web_tabs[0].probe.diag_serial=18;
    app.web_tabs[0].probe.dom_serial=19;
    kgame::web_console_clear(app,0);
    let cleared=app.web_tabs[0].probe;
    require(cleared.console_text.len==0 && cleared.error_count==0 && cleared.warn_count==0 && cleared.net_fail_count==0 &&
        cleared.console_serial==0 && cleared.diag_serial==0 && cleared.dom_serial==0 &&
        app.txt(cleared.selector)=="#panel" && kgame::str_contains_ci(app.txt(app.web_tabs[1].probe.console_text),"only-on-second"),
        "clear must invalidate stale callbacks without deleting DOM or a sibling console");
    var large:u8[>..]=[];
    large.append("{\"consoleRevision\":80,\"entries\":[");
    for i in 0..70 {
        if i>0 { large.push(','); }
        format(large,"{\"level\":\"debug\",\"msg\":\"输出-",i,"!\"}");
    }
    large.append("]}");
    require(kgame::web_probe_apply_json(app,0,large,9,true) && !kgame::str_contains_ci(app.txt(app.web_tabs[0].probe.console_text),"输出-5!") &&
        kgame::str_contains_ci(app.txt(app.web_tabs[0].probe.console_text),"输出-6!") &&
        kgame::str_contains_ci(app.txt(app.web_tabs[0].probe.console_text),"输出-69!"),"retain only 64 newest rows");
    let bounded=app.arena_bytes.len;
    kgame::web_probe_reset(app.web_tabs[0]);
    require(app.web_tabs[0].probe.console_text.len==0 && app.web_tabs[0].probe.selector.len==0 &&
        kgame::web_probe_apply_json(app,0,first,10,true) && app.arena_bytes.len==bounded,"reload must reset revision and reuse storage");
    require(kgame::web_probe_apply_json(app,0,empty,11,true) && app.web_tabs[0].probe.console_text.len==0 &&
        !kgame::web_probe_apply_json(app,0,first,12,true),"page clear must discard old snapshots");
    app.web_tabs[0].console_open=false;
    require(!kgame::web_probe_apply_json(app,0,large,11,true) && app.messages.len==0 && kgame::ed_composer.text==draft,
        "closed console accepted an update or modified chat");
    kgame::out_line("PASS read-only browser console, layout, bounded snapshots, tab isolation and clear");
}
