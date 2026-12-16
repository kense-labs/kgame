namespace apps_launcher_fixture;
import kgame;
import kgpui;
import std;

fn require(ok:bool, why:const u8[:]) { if !ok { abort(why); } }

fn launcher_layout(width:f32, height:f32, cols:i64, tile_h:f32, with_tabs:bool) {
    var app=kgame::AppState {..};
    app.viewport_w=width;
    app.viewport_h=height;
    app.apps_panel_open=true;
    app.apps_tab=kgame::AppsTab.Empty;
    app.zh_locale=!with_tabs;
    if with_tabs { app.apps_open_mask=(1<<2)|(1<<4); }
    let crowded=with_tabs && width<=250;
    if crowded { app.apps_open_mask=(1<<7)-2; }
    var els=kgpui::Elements {..};
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    let eff=kgame::EffectiveLayout {right_w:width,..};
    kgame::reset_frame_uids();
    kgame::paint_clear();
    require(els.render_elements(tree,state,kgpui::Rect {0,0,width,height}) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        kgame::build_apps_panel(u,root,app,kgame::dark_theme(),eff);
        let _=u.measure_fonts(kgame::live_book.ui_faces,14,2);
    },"mount launcher");
    let header:f32=if with_tabs && width<340 { 68 } else { 44 };
    let slots=[2,1,3,4,6];
    let rows=(slots.len+cols-1)/cols;
    let left=(width-(132*cols-12))/2;
    let top=(height+header-(tile_h+12)*rows+12)/2;
    for j in slots.len {
        let slot=slots[j];
        let tile=kgame::element_rect(tree,kgame::APPS_LAUNCH_NODE+slot);
        require(tile.x==left+132*(j%cols) && tile.y==top+(tile_h+12)*(j/cols) &&
            tile.w==120 && tile.h==tile_h && tile.y>=header && tile.y+tile.h<=height,
            str("launcher card ",slot," at width ",width," is misplaced or clipped"));
        let hit=tree.hit_target(kgpui::Point {tile.x+60,tile.y+tile_h/2});
        require(els.element_action(tree,hit)==kgame::ACT_APPS_SELECT_BASE+slot,"launch card hit target");
        let command=kgame::ACT_APPS_SELECT_BASE+slot;
        require(kgame::hint_for_control(hit,command,tile.w)==0 &&
            kgame::hint_for_control(kgame::CHAT_SHORTCUTS+slot,command,148)==0 &&
            kgame::hint_for_control(kgame::APPS_TAB_NODE+slot,command,120)==0 &&
            kgame::hint_for_control(kgame::APPS_TAB_NODE+slot,command,38)==command,
            "only icon-only app tabs should repeat the app label");
    }
    if with_tabs {
        let tab=kgame::element_rect(tree,kgame::APPS_TAB_NODE+2);
        require(tab.w>=32 && tab.h==32 && tab.y+tab.h<=header,"launcher must retain the open tabs");
    }
    if crowded {
        require(kgame::apps_tab_count(app)==6 && kgame::apps_slot_tab(5)==kgame::AppsTab.Context &&
            kgame::apps_slot_tab(6)==kgame::AppsTab.Canvas,"canvas displaced the context report");
        for slot in 1..7 {
            let tab=kgame::element_rect(tree,kgame::APPS_TAB_NODE+slot);
            let middle=tree.hit_target(kgpui::Point {tab.x+tab.w/2,tab.y+16});
            require(els.element_action(tree,middle)==kgame::ACT_APPS_SELECT_BASE+slot,
                "center of a compact tab must select it without closing");
            let close=kgame::element_rect(tree,kgame::APPS_CLOSE_NODE+slot);
            let hit=tree.hit_target(kgpui::Point {close.x+8,close.y+8});
            require(close.w==16 && close.x+close.w<=width && els.element_action(tree,hit)==kgame::ACT_APPS_CLOSE_BASE+slot,
                "six open app tabs clipped a close action");
        }
        require(kgame::apps_panel_dispatch(app,kgame::ACT_APPS_SELECT_BASE+6,10) && app.apps_tab==kgame::AppsTab.Canvas &&
            kgame::apps_panel_dispatch(app,kgame::ACT_APPS_CLOSE_BASE+6,11) && app.apps_tab==kgame::AppsTab.Context &&
            kgame::apps_tab_count(app)==5,"canvas selection, close or adjacent tab restoration");
    }
}

// Page disposal is independent of native WebKit, network access and the
// conversation's active tab. Use unique page IDs across the two worktrees.
fn browser_close() {
    var app=kgame::AppState {..};
    app.web_enabled=false;
    app.worktrees.push(kgame::WorktreeInfo {id:11,..});
    app.worktrees.push(kgame::WorktreeInfo {id:12,..});
    app.active_worktree_id=12;
    let other=kgame::apps_create_browser(app,0);
    let other_id=app.tabs[other].id;
    app.tabs[other].visited=100;
    app.active_worktree_id=11;
    let first=kgame::apps_create_browser(app,0);
    let second=kgame::apps_create_browser(app,0);
    let first_id=app.tabs[first].id;
    let second_id=app.tabs[second].id;
    app.tabs[first].visited=1;
    app.tabs[second].visited=2;
    let url=app.put_txt("https://example.invalid/second");
    let i=kgame::web_index(app,second_id);
    app.web_tabs[i].url=url;
    app.web_tabs[i].draft=url;
    let close=kgame::ACT_APPS_CLOSE_BASE+4;
    kgame::apps_open_tab(app,kgame::AppsTab.Browser,10);
    require(kgame::current_web(app)==i,"last visited page in current worktree");
    kgame::web_address(app,i);
    kgame::editor_set(kgame::ED_ADDRESS,"unfinished address");
    require(kgame::apps_panel_dispatch(app,close,11) && kgame::current_web(app)==i &&
        kgame::ed_address.text=="unfinished address" && app.web_closed.len==0,"discarded active address draft");
    require(kgame::apps_panel_dispatch(app,kgame::ACT_APPS_LAUNCHER,12) &&
        kgame::apps_panel_dispatch(app,close,13) && kgame::web_index(app,second_id)==i &&
        app.apps_tab==kgame::AppsTab.Empty,"closing a background tab discarded a parked draft");
    kgame::apps_open_tab(app,kgame::AppsTab.Browser,14);
    kgame::web_address(app,i);
    kgame::web_cancel_edit(app);
    app.web_tabs[i].design.count=1;
    require(kgame::apps_panel_dispatch(app,close,15) && kgame::current_web(app)==i && app.web_tabs[i].design.count==1 &&
        app.web_closed.len==0,"discarded queued annotations");
    app.web_tabs[i].design.count=0;
    app.tabs[second].pinned=true;
    require(kgame::apps_panel_dispatch(app,close,16) && kgame::current_web(app)==i,"closed pinned page");
    app.tabs[second].pinned=false;
    require(kgame::apps_panel_dispatch(app,close,17) && kgame::web_index(app,second_id)<0 &&
        kgame::current_web(app)==kgame::web_index(app,first_id) && app.web_closed.len==1 &&
        app.web_closed[0].url==url && app.web_closed[0].owner==11,"close did not return to previous browser page");
    require(kgame::apps_panel_dispatch(app,close,18) && app.apps_tab==kgame::AppsTab.Empty &&
        app.apps_open_mask==0 && app.web_tabs.len==1 && app.web_tabs[0].tab==other_id,
        "last page must return to launcher without affecting the other workspace");
    kgame::apps_open_tab(app,kgame::AppsTab.Browser,19);
    require(kgame::apps_panel_dispatch(app,kgame::ACT_APPS_LAUNCHER,20) &&
        kgame::apps_panel_dispatch(app,close,21) && app.apps_open_mask==0 && app.web_tabs.len==1,
        "last background page left a stale browser tab");
    kgame::release_web(app);
}

fn compact_focus() {
    var app=kgame::AppState {..};
    app.viewport_w=320;
    app.apps_panel_open=true;
    app.apps_tab=kgame::AppsTab.Files;
    app.apps_compact_list=true;
    for field in [kgame::ED_CODE,kgame::ED_FIND,kgame::ED_REPLACE] {
        app.active_editor_id=field;
        require(!kgame::apps_compact_list_visible(app),"compact tree hid the active file editor");
        require(kgame::apps_panel_dispatch(app,kgame::ACT_APPS_TOGGLE_FILES_TREE,100) &&
            app.active_editor_id==kgame::ED_NONE && kgame::apps_compact_list_visible(app),
            "explicitly showing the tree must release the editor");
    }
    app.apps_tab=kgame::AppsTab.Changes;
    app.active_editor_id=kgame::ED_NOTE;
    require(!kgame::apps_compact_list_visible(app),"compact list hid the active change note");
}

fn ordered_tabs() {
    var app=kgame::AppState {..};
    app.zh_locale=true;
    app.active_worktree_id=21;
    app.sessions.push(kgame::SessionInfo {id:7,worktree_id:21,..});
    app.messages.push(kgame::ChatMsg {id:3,session_id:7,kind:kgame::MsgKind.AssistantText,
        body:app.put_txt("# 测试文稿\n\n正文"),canvas:true,..});
    kgame::apps_open_tab(app,kgame::AppsTab.Canvas,1);
    require(kgame::apps_tab_title(app,6)=="画布" && kgame::canvas_select(app,3) &&
        kgame::apps_tab_title(app,6)=="测试文稿","canvas tab must show the selected document");
    kgame::apps_open_tab(app,kgame::AppsTab.Files,2);
    kgame::apps_open_tab(app,kgame::AppsTab.Changes,3);
    kgame::apps_open_tab(app,kgame::AppsTab.Files,4);
    require(app.apps_tab_order[0]==6 && app.apps_tab_order[1]==2 && app.apps_tab_order[2]==1 &&
        kgame::apps_tab_title(app,6)=="测试文稿","selection reordered open tabs or dropped the caption");
    kgame::apps_close_tab(app,2,5);
    require(app.apps_tab==kgame::AppsTab.Changes,"close should select the adjacent tab on the right");
    kgame::apps_open_tab(app,kgame::AppsTab.Files,6);
    require(app.apps_tab_order[0]==6 && app.apps_tab_order[1]==1 && app.apps_tab_order[2]==2,
        "reopened tab must follow all remaining tabs");
    kgame::apps_close_tab(app,2,7);
    require(app.apps_tab==kgame::AppsTab.Changes,"last tab should return to the left neighbor");
    app.active_worktree_id=22;
    require(kgame::apps_tab_title(app,6)=="画布","another workspace leaked the previous canvas title");
}

fn test_apps_launcher() {
    launcher_layout(768,1168,3,96,false);
    launcher_layout(408,540,3,96,true);
    launcher_layout(276,540,2,96,true);
    launcher_layout(220,480,1,68,true);
    launcher_layout(244,480,1,68,true);
    launcher_layout(250,480,1,68,true);
    browser_close();
    compact_focus();
    ordered_tabs();
}
