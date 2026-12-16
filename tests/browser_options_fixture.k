namespace browser_options_fixture;
import kgame;
import std;

fn require(ok:bool,why:const u8[:]) { if !ok { abort(why); } }

// No AppKit, pasteboard, filesystem or WebKit access. Synthetic native IDs
// are used only by predicates that compare integer identities.
fn test_web_options() {
    var app=kgame::AppState {..};
    app.web_enabled=false;
    app.apps_panel_open=true;
    app.apps_tab=kgame::AppsTab.Browser;
    app.active_worktree_id=11;
    app.worktrees.push(kgame::WorktreeInfo {id:11,..});
    app.worktrees.push(kgame::WorktreeInfo {id:12,..});
    require(kgame::apps_create_browser(app,0)>=0,"create offline tab");
    let blank=kgame::web_menu_rows(app.web_tabs[0],false);
    require(blank.len>3 && blank[3]==kgame::WEB_REFRESH_PORTS &&
        !kgame::web_more_action(app,0,kgame::WEB_REFRESH_PORTS,9),"refresh ports belongs to the blank tab menu");
    let url=app.put_txt("https://example.invalid/a");
    let other=app.put_txt("https://example.invalid/b");
    app.web_tabs[0].url=url;
    app.web_tabs[0].draft=other;
    app.web_history.push(kgame::WebLink {owner:11,url:url,..});
    app.web_history.push(kgame::WebLink {owner:12,url:other,..});
    app.web_history.push(kgame::WebLink {owner:11,url:other,..});
    app.web_closed.push(kgame::WebLink {owner:12,url:other,..});
    app.web_closed.push(kgame::WebLink {owner:11,url:url,..});
    app.active_worktree_id=12;
    require(!kgame::web_option_action(app,0,kgame::WEB_CLEAR_HISTORY,10) &&
        app.web_history.len==3 && app.web_closed.len==2,"ignore confirmation after worktree switch");
    app.active_worktree_id=11;
    require(kgame::web_option_action(app,0,kgame::WEB_CLEAR_HISTORY,20),"history command");
    require(app.web_history.len==1 && app.web_history[0].owner==12 && app.web_history[0].url==other &&
        app.web_closed.len==1 && app.web_closed[0].owner==12,"clear only current worktree history");
    require(app.web_tabs.len==1 && app.web_tabs[0].url==url && app.web_tabs[0].draft==other,
        "clearing history changed open document or draft");
    require(!kgame::web_option_action(app,0,kgame::WEB_RELOAD,30),"reject unrelated action");
    for cmd in [kgame::WEB_COPY_URL,kgame::WEB_CAPTURE,kgame::WEB_CLEAR_COOKIES,kgame::WEB_CLEAR_CACHE] {
        app.toast_is_warning=false;
        require(kgame::web_option_action(app,0,cmd,40) && app.toast_is_warning && app.toast_text.len>0,
            "disabled WebKit must not report success");
    }
    app.web_profiles.push(kgame::WebProfile {11,200});
    app.web_profiles.push(kgame::WebProfile {12,201});
    require(kgame::web_option_store(app,11)==200 && kgame::web_option_store(app,12)==0,
        "data store must belong to active worktree");
    app.web_profiles[1].store=200;
    require(kgame::web_option_store(app,11)==0,"refuse a shared data store");
    app.web_tabs[0].view=50;
    app.web_tabs[0].navigation=61;
    let shot=kgame::WebClipboardShot {serial:1,owner:11,tab:app.web_tabs[0].tab,view:50,navigation:61,changes:72,url:url,..};
    require(!app.web_tabs[0].visible && kgame::web_shot_current(app,shot,72),"allow hidden page to queue");
    app.web_tabs[0].visible=true;
    require(kgame::web_shot_current(app,shot,72),"matching screenshot after menu closes");
    app.web_tabs[0].more=true;
    require(!kgame::web_shot_current(app,shot,72),"discard shot on menu reopen");
    app.web_tabs[0].more=false;
    app.web_tabs[0].url=other;
    require(!kgame::web_shot_current(app,shot,72),"discard shot after URL changes");
    app.web_tabs[0].url=url;
    require(!kgame::web_shot_current(app,shot,73),"intervening clipboard change");
    app.web_tabs[0].navigation=62;
    require(!kgame::web_shot_current(app,shot,72),"discard screenshot after navigation");
    app.web_tabs[0].navigation=61;
    app.active_worktree_id=12;
    require(!kgame::web_shot_current(app,shot,72),"discard screenshot after worktree switch");
}
