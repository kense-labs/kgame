// Exercise the complete KGPUI tree with real fonts and one persistent session.
// No window, saved workspace, model, or pointer injection is required.
import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import math;
import kgame from "..";

var app=kgame::AppState {..};
var tree=kgpui::Tree {..};
var elements=kgpui::Elements {..};
var state=kgpui::State {..};
var book=kgame::FontBook {..};
var tick:i64=1000;
var samples:i64=0;

struct Frame {
    pane:kgpui::Rect, left:kgpui::Rect, right:kgpui::Rect,
    box:kgpui::Rect, field:kgpui::Rect, pop:kgpui::Rect,
    plus:f32, model:f32,
}

fn check(ok:bool,message:const u8[:]) {
    if !ok { abort(str(app.viewport_w," × ",app.viewport_h,", frame ",samples," — ",message)); }
}
fn near(a:f32,b:f32,message:const u8[:]) {
    if abs(a-b)>0.01 { check(false,str(message," (",a," vs ",b,")")); }
}
fn edge(r:kgpui::Rect) -> f32 { r.x+r.w }
fn mid(r:kgpui::Rect) -> f32 { r.x+r.w*0.5 }
fn rect(id:i64) -> kgpui::Rect {
    let r=kgame::element_rect(tree,id);
    if r.w<=0 || r.h<=0 { check(false,str("missing or hidden node ",id)); }
    r
}
fn parent_rect(id:i64) -> kgpui::Rect {
    let index=tree.ids.get(id);
    guard index else { abort(str("missing child ",id)); }
    let parent=tree.nodes[index].parent;
    check(parent>=0,"missing container");
    rect(tree.nodes[parent].id)
}
fn mount() {
    let viewport=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    check(elements.render_elements(tree,state,viewport) { u =>
        kgame::build_root_ui(u,app);
        let _=u.measure_fonts(book.ui_faces,14,2);
    },"layout failed");
}
fn popup(action:i64,box:kgpui::Rect) -> kgpui::Rect {
    if action==0 { return kgpui::Rect {..}; }
    let model=action==kgame::ACT_TOGGLE_MODEL_MENU;
    let actions=action==kgame::ACT_COMPOSER_MENU;
    let anchor=if actions { box } else if model { rect(kgame::MODEL_BUTTON) } else { rect(kgame::COMPOSER_PLUS) };
    let saved=if actions { kgame::composer_menu.anchor } else if model { app.model_anchor } else { app.permission_anchor };
    check(saved==anchor,"popup used a stale anchor");
    let r=rect(if actions { kgame::COMPOSER_MENU } else if model { kgame::MODEL_POPOVER } else { kgame::PERMISSION_POPOVER });
    check(r.x>=7.9 && r.y>=7.9 && edge(r)<=app.viewport_w-7.9 && r.y+r.h<=app.viewport_h-7.9,"popup clipped");
    if model { near(edge(r),edge(anchor),"model right edge"); }
    else { near(r.x,anchor.x,"popup left edge"); }
    if actions { near(r.w,box.w,"actions width"); }
    let gap=if r.y<anchor.y { anchor.y-r.y-r.h } else { r.y-anchor.y-anchor.h };
    near(gap,if actions { 8 } else if model { 4 } else { 7 },"popup vertical attachment");
    r
}
fn layout(w:f32,h:f32,action:i64=0) -> Frame {
    app.viewport_w=w;
    app.viewport_h=h;
    samples++;
    tick+=16;
    kgame::settle_viewport(app,tick);
    let _=kgame::composer_menu_tick(app,tick);
    mount();
    // Mirror render_kgame_frame's correction before any paint is submitted.
    if kgame::sync_composer_anchors(app,tree) { mount(); }
    check(!kgame::sync_composer_anchors(app,tree),"anchors did not settle in one correction");
    let left=rect(kgame::SIDEBAR_ROOT);
    let dl=rect(kgame::ID_DIV_LEFT);
    let center=parent_rect(kgame::PANE_NODE);
    let pane=rect(kgame::PANE_NODE);
    let dr=rect(kgame::ID_DIV_RIGHT);
    let right=rect(kgame::APPS_PANEL_NODE);
    let box=rect(kgame::COMPOSER_BOX);
    let field=rect(9200+kgame::ED_COMPOSER);
    near(left.x,0,"left edge");
    near(edge(left),dl.x,"left sidebar gap");
    near(edge(dl),center.x,"left divider gap");
    near(edge(center),dr.x,"right divider gap");
    near(edge(dr),right.x,"right sidebar gap");
    near(edge(right),app.viewport_w,"right edge");
    near(dl.w,1,"left divider width");
    near(dr.w,1,"right divider width");
    near(pane.x,center.x,"center alignment");
    near(edge(pane),edge(center),"pane right edge");
    near(left.w+dl.w+center.w+dr.w+right.w,app.viewport_w,"unallocated row width");
    near(pane.w,app.plan.frames[0].w,"pane measurement mismatch");
    check(right.w>=220 && left.w>=210 && center.w>=320,"unexpected sidebar collapse");
    check(box.x>pane.x && edge(box)<edge(pane) && field.x>box.x && edge(field)<edge(box),"composer clipped");
    near(mid(box),mid(pane),"composer off center");
    near(mid(field),mid(box),"input off center");
    return Frame {pane,left,right,box,field,popup(action,box),rect(kgame::COMPOSER_PLUS).x,edge(rect(kgame::MODEL_BUTTON))};
}
fn advancing(before:f32,after:f32,message:const u8[:],rounding:f32=0) {
    if after<before-rounding-0.01 || after>before+0.51+rounding {
        check(false,str(message," (",before," → ",after,")"));
    }
}
fn sweep(vertical:bool) {
    // Feed one physical pixel per frame, including odd drawable sizes.
    let begin=if vertical { 540*2 } else { 820*2 };
    let end=if vertical { 900*2 } else { 1200*2 };
    var frames:Frame[>..]=[];
    for pixel in begin..end+1 {
        let size:f32=pixel*0.5;
        let f=if vertical { layout(960,size) } else { layout(size,720) };
        if pixel>begin {
            let older=frames[frames.len-1];
            if vertical {
                near(f.pane.x,older.pane.x,"pane moved during vertical resize");
                near(f.pane.w,older.pane.w,"pane widened during vertical resize");
                near(mid(f.field),mid(older.field),"input drifted horizontally");
                advancing(older.field.y,f.field.y,"input jumped vertically");
                advancing(older.box.y,f.box.y,"composer jumped vertically");
            } else {
                advancing(older.pane.x,f.pane.x,"left boundary reversed");
                advancing(older.right.x,f.right.x,"right boundary reversed");
                // Both sidebars can round up on the same physical pixel.
                advancing(older.pane.w,f.pane.w,"center width reversed",0.5);
                advancing(mid(older.box),mid(f.box),"composer center reversed");
                advancing(mid(older.field),mid(f.field),"input center reversed");
                // A centered box can still shrink abruptly at a padding breakpoint.
                // Symmetric insets round to a physical pixel on a 2x display.
                advancing(older.box.w,f.box.w,"composer width reversed",0.5);
                advancing(older.box.x,f.box.x,"composer left edge jumped",0.5);
                advancing(edge(older.box),edge(f.box),"composer right edge reversed",0.5);
                advancing(older.plus,f.plus,"actions anchor jumped",0.5);
                advancing(older.model,f.model,"model anchor reversed",0.5);
                near(f.field.y,older.field.y,"input drifted vertically");
            }
        }
        frames.push(f);
    }
    for i in frames.len {
        let size:f32=(end-i)*0.5;
        let f=if vertical { layout(960,size) } else { layout(size,720) };
        check(f==frames[end-i-begin],"direction-dependent layout");
    }
}
fn check_home(w:f32,h:f32,sidebar:f32) {
    app.viewport_w=w;
    app.viewport_h=h;
    app.sidebar_width=sidebar;
    app.apps_panel_open=false;
    kgame::init_motion(app.motion,true,sidebar,false,app.apps_panel_width);
    tick+=250;
    samples++;
    kgame::settle_viewport(app,tick);
    mount();
    let box=rect(kgame::COMPOSER_BOX);
    near(mid(box),(w+sidebar+1)*0.5,"home composer horizontal center");
    near(box.y,h*0.5-89,"home composer vertical offset");
    near(box.w,608,"home composer width");
    near(box.h,108,"home composer height");
    near(rect(kgame::COMPOSER_PLUS).x,box.x+8,"home attach button inset");
    near(edge(rect(kgame::COMPOSER_MIC)),edge(box)-44,"home microphone inset");
    let multi=rect(9620);
    near(multi.y,box.y+box.h+12,"mode row spacing");
    near(multi.h,28,"mode button height");
    let hit=tree.hit_target(kgpui::Point { box.x+20,multi.y+14 });
    check(elements.element_action(tree,hit)==kgame::ACT_PLAN_MODE,"missing plan button");
    let plan=rect(hit);
    near(plan.x,box.x,"plan button left edge");
    near(multi.x,edge(plan)+8,"gap between mode buttons");
    // Allow half a physical pixel for fractional system font advances.
    check(abs(plan.w-133.5)<=0.25 && abs(multi.w-63.5)<=0.25,
        str("mode button widths ",plan.w," and ",multi.w));
    check(kgame::handle_action(app,kgame::ACT_PLAN_MODE,tick),"activate plan draft");
    mount();
    let draft=rect(9621);
    near(draft.w,85.5,"plan draft width");
    near(draft.x,edge(rect(kgame::COMPOSER_PLUS))+4,"plan draft gap");
    near(edge(draft)-edge(rect(9622)),5.5,"dismiss inset");
    check(kgame::handle_action(app,kgame::ACT_PLAN_MODE,tick),"dismiss plan draft");
    mount();
}
fn check_attachment_dock() {
    // Four file tiles need two rows. At 480pt the draft is already docked.
    for i in 0..4 {
        app.attachments.push(kgame::Attachment {token:500+i,sid:91,worktree:71,
            label:app.put_txt("notes.txt"),ready:true,..});
    }
    mount();
    near(rect(kgame::ATTACHMENT_GRID).h,143,"two attachment rows");
    check(kgame::element_rect(tree,9620).w==0,"mode buttons should be hidden");
    kgame::dock_composer(app,91,tick);
    check(app.motion.dock_session<0,"already docked draft replayed the entrance");

    // In a taller pane the first animation frame must preserve the field's y.
    app.viewport_h=720;
    tick+=250;
    kgame::settle_viewport(app,tick);
    mount();
    let _=rect(9620);
    let start=rect(9200+kgame::ED_COMPOSER);
    kgame::dock_composer(app,91,tick);
    check(app.motion.dock_session==91,"welcome draft did not animate");
    app.messages.push(kgame::ChatMsg {id:100,session_id:91,kind:kgame::MsgKind.UserPrompt,body:app.put_txt("Review"),..});
    kgame::attachment_sent(app,91,100);
    mount();
    near(rect(9200+kgame::ED_COMPOSER).y,start.y,"first send moved the field when attachments left the draft");
}
fn main() {
    kgame::load_system_fonts(book);
    kgame::init_editors();
    app.native_titlebar_active=true;
    app.zh_locale=true;
    app.sidebar_open=true;
    app.apps_panel_open=true;
    app.reduced_motion=false;
    app.active_worktree_id=71;
    app.worktrees.push(kgame::WorktreeInfo {id:71,name:app.put_txt("Resize"),..});
    app.sessions.push(kgame::SessionInfo {id:91,worktree_id:71,permission:kgame::PermissionMode.PlanOnly,..});
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Chat",kgame::ProviderKind.OpenAI,91,-1);
    app.active_editor_id=kgame::ED_COMPOSER;
    kgame::init_motion(app.motion,true,app.sidebar_width,true,app.apps_panel_width);
    sweep(false);
    sweep(true);
    kgame::out_line("PASS widths 820–1200 and heights 540–900 at 2x in both directions");
    for request in [kgame::ACT_TOGGLE_MODEL_MENU,kgame::ACT_TOGGLE_PERM_MENU,kgame::ACT_PLAN_MODE,kgame::ACT_COMPOSER_MENU] {
        let draft=request==kgame::ACT_PLAN_MODE;
        if draft { check(kgame::handle_action(app,request,tick),"enter plan draft"); }
        let action=if draft { kgame::ACT_TOGGLE_PERM_MENU } else { request };
        check(kgame::handle_action(app,action,tick),"open menu");
        kgame::settle_viewport(app,tick);
        tick+=250;
        let initial=layout(960,720,action);
        for i in 0..12 { check(layout(960,720,action)==initial,"fixed viewport drift"); }
        for size in [820,919,958,959,960,961,962,979,980,981,1100,1200,980,961,960,959,820] {
            let _=layout(size,540+size-820,action);
        }
        check(layout(960,720,action)==initial,"popup drift after resizing");
        kgame::close_popovers(app);
        if draft {
            check(rect(9621).h==28 && rect(9622).w==16,"plan chip clipped after resizing");
            check(kgame::handle_action(app,request,tick) && !kgame::active_plan(app.sessions[0]) &&
                kgame::local_permission(app.sessions[0])==kgame::PermissionMode.PlanOnly,"lost plan-only policy on resize");
        }
        tick+=250;
        let _=layout(960,720);
    }
    check_home(1730,1176,248);
    check_home(1806,1188,238);
    check_home(1825,1208,238);
    check_home(1100,720,248);
    check_home(1100,540,248);
    check_home(1100,480,248);
    check_attachment_dock();
    kgame::out_line(str("PASS ",samples," KGPUI layouts including Retina home, repeated sizes, model, permissions, plan and composer menu anchors"));
}
