import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import math;
import kwrok from "..";

var app=kwrok::AppState {..};
var tree=kgpui::Tree {..};
var elements=kgpui::Elements {..};
var state=kgpui::State {..};
var book=kwrok::FontBook {..};

fn check(ok:bool,why:const u8[:]) {
    if !ok { abort(why); }
}
fn rect(id:i64) -> kgpui::Rect {
    let r=kwrok::element_rect(tree,id);
    if r.w<=0 || r.h<=0 { abort(str("missing target ",id)); }
    r
}
fn mount() {
    let vp=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    kwrok::settle_viewport(app,1000);
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    check(elements.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        kwrok::model_popup(u,root,app,kwrok::dark_theme());
        let _=u.measure_fonts(book.ui_faces,14,2);
    },"model layout");
    let r=rect(kwrok::MODEL_POPOVER);
    let a=app.model_anchor;
    let gap=if app.model_menu.side>0 { r.y-a.y-a.h } else { a.y-r.y-r.h };
    check(abs(r.w-230)<0.01 && abs(r.x+r.w-a.x-a.w)<0.01 && abs(gap-7)<0.01,"popup moved off anchor");
    check(r.y>=7.99 && r.y+r.h<=app.viewport_h-7.99,"menu clipped");
}
fn query(q:const u8[:]) {
    kwrok::editor_set(kwrok::ED_MODEL_FILTER,q);
    kwrok::rebuild_model_rows(app);
    mount();
}
fn action(a:i64) {
    check(kwrok::model_action(app,a,1000),"model action rejected");
    mount();
}
fn run_at(y:f32) {
    app.viewport_h=540;
    app.model_anchor=kgpui::Rect {420,y,140,28};
    kwrok::begin_model_menu(app);
    mount();
    let search=9200+kwrok::ED_MODEL_FILTER;
    let field=rect(search);
    let toggle=rect(72000000+kwrok::MODEL_MORE);
    let row_id=72000000+kwrok::MODEL_ROW+1;
    let row=rect(row_id);
    let point=kgpui::Point {row.x+row.w-1,row.y+16};
    check(tree.hit_target(point)==row_id,"initial row hit");
    kwrok::menu_pointer(app,tree,point.x,point.y);
    mount();
    check(app.model_menu.cursor==1 && rect(row_id)==row && tree.hit_target(point)==row_id,"pencil stole selection");
    let pencil=rect(kwrok::MODEL_GUTTER+1);
    check(pencil.x>=row.x+row.w && elements.element_action(tree,tree.hit_target(kgpui::Point {pencil.x+12,pencil.y+12}))==kwrok::MODEL_EDIT+1,"edit slot");
    action(kwrok::MODEL_MORE);
    check(rect(search)==field && rect(72000000+kwrok::MODEL_FEWER)==toggle,"expansion moved search or disclosure");
    let wheel=gfx::Event {kind:gfx::EVENT_MOUSE_WHEEL,y: -1,..};
    for i in 0..8 { let _=kwrok::menu_events(app,tree,[wheel],1010); mount(); }
    let first=app.model_menu.first;
    let cursor=app.model_menu.cursor;
    check(first>0 && first+kwrok::model_capacity(app)==8,"short menu scrolling");
    action(kwrok::MODEL_EDIT+app.model_menu.rows[cursor]);
    check(!kwrok::model_action(app,kwrok::MODEL_CLEAR,1020),"stale clear");
    action(kwrok::MODEL_BACK);
    check(app.model_menu.first==first && app.model_menu.cursor==cursor && rect(search)==field,"back lost scroll");
    query("coDEx");
    check(kwrok::model_count(app)==1 && rect(search)==field,"filter moved search");
    check(!kwrok::model_action(app,kwrok::MODEL_ROW+1,1030) && !kwrok::model_action(app,kwrok::MODEL_EDIT+1,1031),"hidden action");
    action(kwrok::MODEL_EDIT+7);
    kwrok::editor_set(kwrok::ED_MODEL_FILTER,"temporary-id");
    action(kwrok::MODEL_BACK);
    check(kwrok::str_eq(kwrok::ed_model_filter.text,"coDEx") && rect(search)==field,"back lost query");
    query("none-xyz");
    check(kwrok::model_count(app)==0 && rect(search)==field,"empty results moved search");
    action(kwrok::MODEL_CLEAR);
    action(kwrok::MODEL_FEWER);
    check(rect(search)==field,"collapse moved search");
    kwrok::close_popovers(app);
}
fn main() {
    kwrok::load_system_fonts(book);
    kwrok::init_editors();
    app.viewport_w=820;
    app.active_worktree_id=70;
    app.reduced_motion=true;
    app.worktrees.push(kwrok::WorktreeInfo {id:70,..});
    app.sessions.push(kwrok::SessionInfo {id:90,worktree_id:70,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Chat",kwrok::ProviderKind.Anthropic,90,-1);
    for b in 0..8 { app.runtimes.push(kwrok::DetectedRuntime {backend_id:b,available:b==1 || b==7,..}); }
    run_at(241);
    run_at(297);
    app.viewport_h=820;
    app.model_anchor=kgpui::Rect {420,380,140,28};
    kwrok::begin_model_menu(app);
    for y in 380..412 {
        app.model_anchor.y=y;
        mount();
        check(app.model_menu.side>0,"flipped when crossing the old height threshold");
    }
    check(app.streams.len==0 && app.messages.len==0,"a menu launched a model");
    kwrok::out_line("PASS menu hit targets, anchored search, disclosure, scroll, editing, stale actions and resize");
}
