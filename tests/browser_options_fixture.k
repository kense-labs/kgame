namespace browser_options_fixture;
import kwrok;
import std;

fn require(ok:bool,why:const u8[:]) { if !ok { abort(why); } }

// No AppKit, pasteboard, filesystem or WebKit access. Synthetic native IDs
// are used only by predicates that compare integer identities.
fn test_web_options() {
    var app=kwrok::AppState {..};
    app.web_enabled=false;
    app.apps_panel_open=true;
    app.apps_tab=kwrok::AppsTab.Browser;
    app.active_worktree_id=11;
    app.worktrees.push(kwrok::WorktreeInfo {id:11,..});
    app.worktrees.push(kwrok::WorktreeInfo {id:12,..});
    require(kwrok::apps_create_browser(app,0)>=0,"create offline tab");
    let blank=kwrok::web_menu_rows(app.web_tabs[0],false);
    require(blank.len>3 && blank[3]==kwrok::WEB_REFRESH_PORTS &&
        !kwrok::web_more_action(app,0,kwrok::WEB_REFRESH_PORTS,9),"refresh ports belongs to the blank tab menu");
    let url=app.put_txt("https://example.invalid/a");
    let other=app.put_txt("https://example.invalid/b");
    app.web_tabs[0].url=url;
    app.web_tabs[0].draft=other;
    app.web_history.push(kwrok::WebLink {owner:11,url:url,..});
    app.web_history.push(kwrok::WebLink {owner:12,url:other,..});
    app.web_history.push(kwrok::WebLink {owner:11,url:other,..});
    app.web_closed.push(kwrok::WebLink {owner:12,url:other,..});
    app.web_closed.push(kwrok::WebLink {owner:11,url:url,..});
    app.active_worktree_id=12;
    require(!kwrok::web_option_action(app,0,kwrok::WEB_CLEAR_HISTORY,10) &&
        app.web_history.len==3 && app.web_closed.len==2,"ignore confirmation after worktree switch");
    app.active_worktree_id=11;
    require(kwrok::web_option_action(app,0,kwrok::WEB_CLEAR_HISTORY,20),"history command");
    require(app.web_history.len==1 && app.web_history[0].owner==12 && app.web_history[0].url==other &&
        app.web_closed.len==1 && app.web_closed[0].owner==12,"clear only current worktree history");
    require(app.web_tabs.len==1 && app.web_tabs[0].url==url && app.web_tabs[0].draft==other,
        "clearing history changed open document or draft");
    require(!kwrok::web_option_action(app,0,kwrok::WEB_RELOAD,30),"reject unrelated action");
    for cmd in [kwrok::WEB_COPY_URL,kwrok::WEB_CAPTURE,kwrok::WEB_CLEAR_COOKIES,kwrok::WEB_CLEAR_CACHE] {
        app.toast_is_warning=false;
        require(kwrok::web_option_action(app,0,cmd,40) && app.toast_is_warning && app.toast_text.len>0,
            "disabled WebKit must not report success");
    }
    app.web_profiles.push(kwrok::WebProfile {11,200});
    app.web_profiles.push(kwrok::WebProfile {12,201});
    require(kwrok::web_option_store(app,11)==200 && kwrok::web_option_store(app,12)==0,
        "data store must belong to active worktree");
    app.web_profiles[1].store=200;
    require(kwrok::web_option_store(app,11)==0,"refuse a shared data store");
    app.web_tabs[0].view=50;
    app.web_tabs[0].navigation=61;
    let shot=kwrok::WebClipboardShot {serial:1,owner:11,tab:app.web_tabs[0].tab,view:50,navigation:61,changes:72,url:url,..};
    require(!app.web_tabs[0].visible && kwrok::web_shot_current(app,shot,72),"allow hidden page to queue");
    app.web_tabs[0].visible=true;
    require(kwrok::web_shot_current(app,shot,72),"matching screenshot after menu closes");
    app.web_tabs[0].more=true;
    require(!kwrok::web_shot_current(app,shot,72),"discard shot on menu reopen");
    app.web_tabs[0].more=false;
    app.web_tabs[0].url=other;
    require(!kwrok::web_shot_current(app,shot,72),"discard shot after URL changes");
    app.web_tabs[0].url=url;
    require(!kwrok::web_shot_current(app,shot,73),"intervening clipboard change");
    app.web_tabs[0].navigation=62;
    require(!kwrok::web_shot_current(app,shot,72),"discard screenshot after navigation");
    app.web_tabs[0].navigation=61;
    app.active_worktree_id=12;
    require(!kwrok::web_shot_current(app,shot,72),"discard screenshot after worktree switch");
}
