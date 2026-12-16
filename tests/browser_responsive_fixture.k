namespace browser_responsive_fixture;
import kgame;
import std;

fn require(ok:bool,why:const u8[:]) { if !ok { abort(why); } }
fn activate(app:kgame::AppState&,action:i64) {
    require(kgame::web_responsive_action(app,action,100),str("viewport action ",action));
}

// Pure UI state: no window, native WebKit instance, requests or file access.
fn test_web_responsive() {
    kgame::init_editors();
    var app=kgame::AppState {..};
    app.web_enabled=false;
    app.apps_panel_open=true;
    app.apps_tab=kgame::AppsTab.Browser;
    app.active_worktree_id=11;
    app.worktrees.push(kgame::WorktreeInfo {id:11,..});
    let first=kgame::apps_create_browser(app,0);
    require(first>=0 && kgame::current_web(app)==0,"offline browser tab");
    app.web_tabs[0].url=app.put_txt("https://example.invalid/fixture");
    app.web_tabs[0].zoom=125;
    require(!kgame::web_responsive_action(app,kgame::WEB_RP_ROTATE,10),"reject controls while closed");
    kgame::web_responsive_toggle(app,0);
    kgame::web_responsive_prepare(app,0,500,640);
    require(app.web_tabs[0].responsive.active && kgame::ed_web_width.text=="500" &&
        kgame::ed_web_height.text=="640","adaptive viewport follows actual available content area");
    activate(app,kgame::WEB_RP_DEVICE);
    require(app.web_tabs[0].responsive.menu==kgame::WEB_RP_DEVICE,"device chooser");
    activate(app,kgame::WEB_RP_PHONE);
    let phone=kgame::web_responsive_layout(app.web_tabs[0],500,640);
    require(phone.width==390 && phone.height==844 && phone.scale>0.75 && phone.scale<0.76 &&
        phone.h>639.9 && phone.h<640.1 && phone.x>100 && app.web_tabs[0].responsive.menu==0,
        "phone fits the available height and remains horizontally centered");
    activate(app,kgame::WEB_RP_ROTATE);
    let rotated=kgame::web_responsive_layout(app.web_tabs[0],500,640);
    require(rotated.width==844 && rotated.height==390 && rotated.w<=500.1 && rotated.y>200,
        "rotate logical pixels before fitting to a narrow panel");
    activate(app,kgame::WEB_RP_RULERS);
    let rulers=kgame::web_responsive_layout(app.web_tabs[0],500,640);
    require(rulers.x>=23.9 && rulers.y>=23.9 && rulers.w<=476.1 && rulers.width==844,
        "rulers reserve space without changing a fixed viewport");
    activate(app,kgame::WEB_RP_ZOOM);
    activate(app,kgame::WEB_RP_FIT+7);
    let half=kgame::web_responsive_layout(app.web_tabs[0],500,640);
    require(half.scale==0.5 && half.w==422 && half.h==195 && app.web_tabs[0].zoom==125,
        "preview scale is independent of ordinary page zoom");
    let design=kgame::web_design_viewport(app.web_tabs[0],500,684);
    require(design.x==half.x && design.y==44+half.y && design.w==half.w && design.h==half.h,
        "Space in design mode preserves ruler offsets and the rotated device size");
    app.web_tabs[0].applied_scale=half.scale;
    require(kgame::web_capture_zoom(app.web_tabs[0])==50,"annotation recorded stale desktop zoom");
    activate(app,kgame::WEB_RP_TABLET);
    let tablet=kgame::web_responsive_layout(app.web_tabs[0],280,640);
    require(tablet.width==768 && tablet.height==1024 && tablet.w<=256.1 && tablet.h<=616.1,
        "tablet remains a logical tablet in a compact pane");
    activate(app,kgame::WEB_RP_XRAY);
    require(!app.web_tabs[0].responsive.xray && app.toast_is_warning,"X-ray cannot activate without a native page");
    activate(app,kgame::WEB_RP_RULERS);
    activate(app,kgame::WEB_RP_WIDTH);
    require(app.active_editor_id==kgame::ED_WEB_WIDTH && kgame::ed_web_width.text=="768","focus and select width");
    kgame::editor_set(kgame::ED_WEB_WIDTH,"412");
    kgame::web_responsive_prepare(app,0,488,620);
    require(kgame::ed_web_width.text=="412","live resizing preserves an in-progress number");
    activate(app,kgame::WEB_RP_APPLY);
    require(app.active_editor_id==kgame::ED_NONE && app.web_tabs[0].responsive.width==412 &&
        app.web_tabs[0].responsive.height==1024,"apply width only");
    activate(app,kgame::WEB_RP_HEIGHT);
    kgame::editor_set(kgame::ED_WEB_HEIGHT,"39px");
    activate(app,kgame::WEB_RP_APPLY);
    require(app.active_editor_id==kgame::ED_WEB_HEIGHT && app.web_tabs[0].responsive.height==1024 &&
        kgame::web_rp_number("0")==0 && kgame::web_rp_number("4097")==0,"invalid dimensions never affect the frame");
    activate(app,kgame::WEB_RP_CANCEL);
    kgame::web_responsive_prepare(app,0,488,620);
    require(kgame::ed_web_height.text=="1024" && app.active_editor_id==kgame::ED_NONE,"cancel restores the last height");
    activate(app,kgame::WEB_RP_HEIGHT);
    kgame::editor_set(kgame::ED_WEB_HEIGHT,"915");
    kgame::web_park(app);
    require(app.active_editor_id==kgame::ED_NONE && app.web_tabs[0].responsive.height==915,"park commits valid input");
    activate(app,kgame::WEB_RP_WIDTH);
    kgame::editor_set(kgame::ED_WEB_WIDTH,"999");
    let second=kgame::apps_create_browser(app,0);
    require(second>first,"second isolated viewport");
    app.tabs[second].visited=100;
    kgame::web_responsive_toggle(app,1);
    kgame::web_responsive_prepare(app,1,420,510);
    require(!kgame::web_responsive_action(app,kgame::WEB_RP_APPLY,110) && app.web_tabs[1].responsive.width==0 &&
        kgame::ed_web_width.text=="420","stale field cannot mutate a second tab");
    activate(app,kgame::WEB_RP_DESKTOP);
    require(app.web_tabs[1].viewport_preset==1280 && app.web_tabs[0].responsive.height==915,"independent tab presets");
    activate(app,kgame::WEB_RP_AUTO);
    let auto=kgame::web_responsive_layout(app.web_tabs[1],318,400);
    require(auto.width==318 && auto.height==400 && auto.scale==1 && app.web_tabs[1].viewport_preset==0,"restore automatic size");
    let adaptive=kgame::web_design_viewport(app.web_tabs[1],318,444);
    require(adaptive.x==0 && adaptive.y==44 && adaptive.w==318 && adaptive.h==400,
        "adaptive device keeps the preview bar inset");
    kgame::web_responsive_toggle(app,1);
    app.web_tabs[1].viewport_preset=390;
    let preset=kgame::web_design_viewport(app.web_tabs[1],520,452);
    let narrow=kgame::web_design_viewport(app.web_tabs[1],318,452);
    require(preset.x==65 && preset.y==0 && preset.w==390 && preset.h==452 &&
        narrow.x==0 && narrow.w==318 && narrow.h==452,"legacy width preset respects available console space");
    app.tabs[first].visited=101;
    kgame::web_responsive_toggle(app,0);
    require(!app.web_tabs[0].responsive.active && app.web_tabs[0].viewport_preset==0 && app.web_tabs[0].zoom==125,
        "closing viewport mode restores the normal browser");
}
