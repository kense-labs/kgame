namespace apps_launcher_fixture;
import kwrok;
import kgpui;
import std;

fn require(ok:bool, why:const u8[:]) { if !ok { abort(why); } }

fn launcher_layout(width:f32, height:f32, cols:i64, tile_h:f32, with_tabs:bool) {
    var app=kwrok::AppState {..};
    app.viewport_w=width;
    app.viewport_h=height;
    app.apps_panel_open=true;
    app.apps_tab=kwrok::AppsTab.Empty;
    app.zh_locale=!with_tabs;
    if with_tabs { app.apps_open_mask=(1<<2)|(1<<4); }
    let crowded=with_tabs && width==220;
    if crowded { app.apps_open_mask=(1<<7)-2; }
    var els=kgpui::Elements {..};
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    let eff=kwrok::EffectiveLayout {right_w:width,..};
    kwrok::reset_frame_uids();
    kwrok::paint_clear();
    require(els.render_elements(tree,state,kgpui::Rect {0,0,width,height}) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        kwrok::build_apps_panel(u,root,app,kwrok::dark_theme(),eff);
        let _=u.measure_fonts(kwrok::live_book.ui_faces,14,2);
    },"mount launcher");
    let header:f32=if with_tabs && width<340 { 68 } else { 44 };
    let slots=[2,1,3,4,6];
    let rows=(slots.len+cols-1)/cols;
    let left=(width-(132*cols-12))/2;
    let top=(height+header-(tile_h+12)*rows+12)/2;
    for j in slots.len {
        let slot=slots[j];
        let tile=kwrok::element_rect(tree,kwrok::APPS_LAUNCH_NODE+slot);
        require(tile.x==left+132*(j%cols) && tile.y==top+(tile_h+12)*(j/cols) &&
            tile.w==120 && tile.h==tile_h && tile.y>=header && tile.y+tile.h<=height,
            str("launcher card ",slot," at width ",width," is misplaced or clipped"));
        let hit=tree.hit_target(kgpui::Point {tile.x+60,tile.y+tile_h/2});
        require(els.element_action(tree,hit)==kwrok::ACT_APPS_SELECT_BASE+slot,"launch card hit target");
    }
    if with_tabs {
        let tab=kwrok::element_rect(tree,kwrok::APPS_TAB_NODE+2);
        require(tab.w>0 && tab.y+tab.h<=header,"launcher must retain the open tabs");
    }
    if crowded {
        require(kwrok::apps_tab_count(app)==6 && kwrok::apps_slot_tab(5)==kwrok::AppsTab.Context &&
            kwrok::apps_slot_tab(6)==kwrok::AppsTab.Canvas,"canvas displaced the context report");
        for slot in 1..7 {
            let close=kwrok::element_rect(tree,kwrok::APPS_CLOSE_NODE+slot);
            let hit=tree.hit_target(kgpui::Point {close.x+8,close.y+8});
            require(close.w==16 && close.x+close.w<=width && els.element_action(tree,hit)==kwrok::ACT_APPS_CLOSE_BASE+slot,
                "six open app tabs clipped a close action");
        }
        require(kwrok::apps_panel_dispatch(app,kwrok::ACT_APPS_SELECT_BASE+6,10) && app.apps_tab==kwrok::AppsTab.Canvas &&
            kwrok::apps_panel_dispatch(app,kwrok::ACT_APPS_CLOSE_BASE+6,11) && app.apps_tab==kwrok::AppsTab.Context &&
            kwrok::apps_tab_count(app)==5,"canvas selection, close or adjacent tab restoration");
    }
}

// Page disposal is independent of native WebKit, network access and the
// conversation's active tab. Use unique page IDs across the two worktrees.
fn browser_close() {
    var app=kwrok::AppState {..};
    app.web_enabled=false;
    app.worktrees.push(kwrok::WorktreeInfo {id:11,..});
    app.worktrees.push(kwrok::WorktreeInfo {id:12,..});
    app.active_worktree_id=12;
    let other=kwrok::apps_create_browser(app,0);
    let other_id=app.tabs[other].id;
    app.tabs[other].visited=100;
    app.active_worktree_id=11;
    let first=kwrok::apps_create_browser(app,0);
    let second=kwrok::apps_create_browser(app,0);
    let first_id=app.tabs[first].id;
    let second_id=app.tabs[second].id;
    app.tabs[first].visited=1;
    app.tabs[second].visited=2;
    let url=app.put_txt("https://example.invalid/second");
    let i=kwrok::web_index(app,second_id);
    app.web_tabs[i].url=url;
    app.web_tabs[i].draft=url;
    let close=kwrok::ACT_APPS_CLOSE_BASE+4;
    kwrok::apps_open_tab(app,kwrok::AppsTab.Browser,10);
    require(kwrok::current_web(app)==i,"last visited page in current worktree");
    kwrok::web_address(app,i);
    kwrok::editor_set(kwrok::ED_ADDRESS,"unfinished address");
    require(kwrok::apps_panel_dispatch(app,close,11) && kwrok::current_web(app)==i &&
        kwrok::ed_address.text=="unfinished address" && app.web_closed.len==0,"discarded active address draft");
    require(kwrok::apps_panel_dispatch(app,kwrok::ACT_APPS_LAUNCHER,12) &&
        kwrok::apps_panel_dispatch(app,close,13) && kwrok::web_index(app,second_id)==i &&
        app.apps_tab==kwrok::AppsTab.Empty,"closing a background tab discarded a parked draft");
    kwrok::apps_open_tab(app,kwrok::AppsTab.Browser,14);
    kwrok::web_address(app,i);
    kwrok::web_cancel_edit(app);
    app.web_tabs[i].design.count=1;
    require(kwrok::apps_panel_dispatch(app,close,15) && kwrok::current_web(app)==i && app.web_tabs[i].design.count==1 &&
        app.web_closed.len==0,"discarded queued annotations");
    app.web_tabs[i].design.count=0;
    app.tabs[second].pinned=true;
    require(kwrok::apps_panel_dispatch(app,close,16) && kwrok::current_web(app)==i,"closed pinned page");
    app.tabs[second].pinned=false;
    require(kwrok::apps_panel_dispatch(app,close,17) && kwrok::web_index(app,second_id)<0 &&
        kwrok::current_web(app)==kwrok::web_index(app,first_id) && app.web_closed.len==1 &&
        app.web_closed[0].url==url && app.web_closed[0].owner==11,"close did not return to previous browser page");
    require(kwrok::apps_panel_dispatch(app,close,18) && app.apps_tab==kwrok::AppsTab.Empty &&
        app.apps_open_mask==0 && app.web_tabs.len==1 && app.web_tabs[0].tab==other_id,
        "last page must return to launcher without affecting the other workspace");
    kwrok::apps_open_tab(app,kwrok::AppsTab.Browser,19);
    require(kwrok::apps_panel_dispatch(app,kwrok::ACT_APPS_LAUNCHER,20) &&
        kwrok::apps_panel_dispatch(app,close,21) && app.apps_open_mask==0 && app.web_tabs.len==1,
        "last background page left a stale browser tab");
    kwrok::release_web(app);
}

fn compact_focus() {
    var app=kwrok::AppState {..};
    app.viewport_w=320;
    app.apps_panel_open=true;
    app.apps_tab=kwrok::AppsTab.Files;
    app.apps_compact_list=true;
    for field in [kwrok::ED_CODE,kwrok::ED_FIND,kwrok::ED_REPLACE] {
        app.active_editor_id=field;
        require(!kwrok::apps_compact_list_visible(app),"compact tree hid the active file editor");
        require(kwrok::apps_panel_dispatch(app,kwrok::ACT_APPS_TOGGLE_FILES_TREE,100) &&
            app.active_editor_id==kwrok::ED_NONE && kwrok::apps_compact_list_visible(app),
            "explicitly showing the tree must release the editor");
    }
    app.apps_tab=kwrok::AppsTab.Changes;
    app.active_editor_id=kwrok::ED_NOTE;
    require(!kwrok::apps_compact_list_visible(app),"compact list hid the active change note");
}

fn test_apps_launcher() {
    launcher_layout(768,1168,3,96,false);
    launcher_layout(408,540,3,96,true);
    launcher_layout(276,540,2,96,true);
    launcher_layout(220,480,1,68,true);
    browser_close();
    compact_focus();
}
