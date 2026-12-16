// Hidden KGPUI host, two disposable HTML documents, no provider or live site.
import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import kwrok from "..";
import std;
import os;
import math;

var app=kwrok::AppState {..};
var host=desktop::Host {..};
var images=desktop::Images {..};
var book=kwrok::FontBook {..};
var tree=kgpui::Tree {..};
var els=kgpui::Elements {..};
var scene=kgpui::Scene {..};
var scale:i64=1;

fn check(ok:bool,why:const u8[:]) { if !ok { abort(why); } }
fn now() -> i64 { clock_ns()/1000000 }
fn mount() {
    let t=now();
    let _=kwrok::step_motion(app.motion,kwrok::build_motion_targets(app,t),t);
    let _=kwrok::web_design_tick(app,t);
    check(host.render_view(tree,els,kwrok::ui_fonts(book,scale)) { ui => kwrok::build_root_ui(ui,app); },"layout");
    kwrok::layout_web(app,tree);
}
fn tick() {
    kwrok::macos_idle_pump_runloop(0.015);
    let _=kwrok::poll_web(app,now());
    let _=kwrok::web_drain(app,images);
}
fn wait_page(title:const u8[:]) {
    mount();
    let ti=kwrok::find_tab_idx(app,app.web_tabs[0].tab);
    for j in 0..350 {
        tick();
        if kwrok::web_design_ready(app.web_tabs[0]) && app.txt(app.tabs[ti].title)==title {
            mount();
            return;
        }
    }
    abort(str("page not ready: ",title));
}
fn action_rect(action:i64) -> kgpui::Rect {
    for t in tree.targets {
        if !t.enabled || t.bounds.w<1 || t.bounds.h<1 || els.element_action(tree,t.id)!=action { continue; }
        let b=t.bounds;
        if els.element_action(tree,tree.hit_target(kgpui::Point {b.x+b.w/2,b.y+b.h/2}))==action { return b; }
    }
    let page=app.web_tabs[0];
    abort(str("missing or obscured control ",action,", group=",app.focused_group,", design=",page.design.active,
        ", editor=",page.design.editing,", lookup=",page.design.lookup,", notes=",page.design.count,", edit_index=",page.design.edit_index,
        ", visible=",page.visible,", loading=",page.loading,", pending=",page.pending,", dirty=",app.web_dirty));
}
fn press(action:i64) {
    let b=action_rect(action);
    let x=b.x+b.w/2; let y=b.y+b.h/2;
    let _=kgpui::dispatch(host.state,tree.targets,kgpui::Input {x:x,y:y,down:true,..});
    let id=kgpui::dispatch(host.state,tree.targets,kgpui::Input {x:x,y:y,up:true,..});
    let a=els.element_action(tree,id);
    check(a==action,str("wrong button: ",a," instead of ",action));
    check(kwrok::ui_action(app,a,now()),str("rejected control ",a));
    mount();
}
fn design(cmd:i64) { press(kwrok::design_button(0,cmd)); }
fn image_rect() -> kgpui::Rect {
    let d=app.web_tabs[0].design;
    let k=kwrok::design_frame(d);
    check(d.active && k>=0 && d.frames[k].rgba.len>0,"missing frozen frame");
    let f=d.frames[k];
    let r=kwrok::element_rect(tree,kwrok::design_asset(f.serial));
    check(r.w>80 && r.h>80 && abs(r.h*f.w/f.h-r.w)<1,"stretched or clipped snapshot");
    r
}
fn capture(channel:i64) -> i64 {
    press(kwrok::web_button(0,kwrok::WEB_DESIGN));
    let request=app.web_tabs[0].design.request;
    check(request>0 && app.web_tabs[0].visible && kwrok::web_divider.capturing &&
        !kwrok::web_flag(app.web_tabs[0].view,"isHidden"),"reduced motion blanked the page while capturing");
    for n in 0..350 {
        tick();
        if app.web_tabs[0].design.request==0 { break; }
    }
    mount();
    let _=image_rect();
    check(!app.web_tabs[0].visible && app.web_tabs[0].underlay && kwrok::web_divider.frozen,
        "WebKit was not isolated beneath the frozen capture");
    let d=app.web_tabs[0].design;
    let f=d.frames[d.latest];
    check(f.serial==request && f.w*f.h*4==f.rgba.len,"wrong image generation or dimensions");
    check(f.zoom==110 && color_at(f,channel)>130 && color_at(f,(channel+1)%3)<100,
        str("expected channel ",channel," at 110%, got ",f.zoom,"%: ",color_at(f,0),",",color_at(f,1),",",color_at(f,2)));
    f.serial
}
fn drag(x:f32,y:f32,end_x:f32,end_y:f32) {
    drag_in(image_rect(),x,y,end_x,end_y);
}
fn drag_in(r:kgpui::Rect,x:f32,y:f32,end_x:f32,end_y:f32) {
    let down=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,x:r.x+x*r.w,y:r.y+y*r.h,..};
    let move=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:r.x+end_x*r.w,y:r.y+end_y*r.h,..};
    let up=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,button:gfx::MOUSE_LEFT,x:move.x,y:move.y,..};
    for event in [down,move,up] {
        check(kwrok::handle_shortcuts_and_events(app,host,tree,[event],false,now()),"selection pointer event");
        mount();
    }
}
fn save_note(text:const u8[:]) {
    check(app.web_tabs[0].design.editing && app.active_editor_id==kwrok::ED_ADDRESS,"note text field not focused");
    kwrok::editor_set(kwrok::ED_ADDRESS,text);
    mount();
    design(kwrok::DESIGN_SAVE);
    if app.web_tabs[0].design.save_revision>=0 {
        for j in 0..160 { tick(); if !app.web_tabs[0].design.editing { break; } }
        mount();
        check(!app.web_tabs[0].design.editing,"pending note did not finish saving");
    }
}
fn await_element(tag:const u8[:]) {
    for i in 0..160 { tick(); if app.web_tabs[0].design.lookup==0 { break; } }
    mount();
    let d=app.web_tabs[0].design;
    check(d.lookup==0 && d.editing && app.txt(d.draft.tag)==tag,"wrong DOM element or late inspection");
}
fn check_hover() {
    let r=image_rect();
    let t=now();
    let a=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:r.x+r.w*0.15,y:r.y+r.h*0.15,..};
    let b=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:r.x+r.w*0.50,y:r.y+r.h*0.50,..};
    let _=kwrok::web_design_event(app,tree,a,t);
    let serial=app.web_tabs[0].design.lookup;
    let _=kwrok::web_design_event(app,tree,b,t);
    check(serial>0 && app.web_tabs[0].design.hover_pending && app.web_tabs[0].design.lookup==serial,
        "second hover point lost during throttle");
    let reply="{\"x\":10000,\"y\":10000,\"right\":90000,\"bottom\":90000,\"tag\":\"section\"}";
    check(!kwrok::design_apply_hit(app,0,serial,reply) && app.web_tabs[0].design.hover.w==0,
        "late hover result flashed over the final pointer location");
    for n in 0..160 {
        tick();
        if !app.web_tabs[0].design.hover_pending && app.web_tabs[0].design.lookup==0 { break; }
    }
    let d=app.web_tabs[0].design;
    check(d.hover.w>0 && app.txt(d.caption)=="div .mx-auto" && abs(d.point.x-0.5)<0.01,
        "hover did not inspect the final point without further motion");
    // The confirmed outline stays under the pointer across a small press
    // movement, without a temporary manual crop or a jumping note card.
    mount();
    let frame=kwrok::element_rect(tree,kwrok::design_button(0,50));
    drag(0.50,0.50,0.501,0.501);
    check(frame.w>0 && kwrok::design_waiting_hit(app.web_tabs[0].design) &&
        kwrok::element_rect(tree,kwrok::design_button(0,50))==frame &&
        kwrok::element_rect(tree,kwrok::design_button(0,60)).w==0,"pending click replaced its hover outline");
    await_element("div");
    check(kwrok::element_rect(tree,kwrok::design_button(0,60)).w>0,"confirmed DOM click did not reveal the editor");
    let esc=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Escape") as i32,down:true,..};
    check(kwrok::web_design_event(app,tree,esc,now()),"leave confirmed DOM selection");
    mount();
    let _=kwrok::web_design_event(app,tree,gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:0,y:0,..},now());
    check(app.web_tabs[0].design.hover.w==0,"hover retained outside the image");
}
fn check_saved_parent(up:gfx::Event) {
    // The center of the section hits div, not the aside on its left edge.
    drag(0.15,0.50,0.15,0.50);
    await_element("aside");
    let child=app.web_tabs[0].design.draft.area;
    check(kwrok::web_design_event(app,tree,up,now()),"could not expand off-center child");
    await_element("section");
    save_note("父级批注");
    design(kwrok::DESIGN_PICK);
    design(kwrok::DESIGN_OPTIONS);
    design(kwrok::DESIGN_CHILD);
    await_element("aside");
    check(app.web_tabs[0].design.draft.area==child && kwrok::ed_address.text=="父级批注",
        "reopened parent lost the selected child or note");
    design(kwrok::DESIGN_CANCEL);
    design(kwrok::DESIGN_PICK);
    check(app.web_tabs[0].design.depth==1 && app.txt(app.web_tabs[0].design.draft.tag)=="section",
        "cancel overwrote saved DOM selection");
    drag(0.40,0.50,0.45,0.50);
    save_note("手动移动");
    design(kwrok::DESIGN_PICK);
    check(app.web_tabs[0].design.depth==0 && app.web_tabs[0].design.draft.tag.len==0,
        "manual crop retained DOM selection");
    design(kwrok::DESIGN_OPTIONS);
    design(kwrok::DESIGN_DELETE);
}
fn check_fast_selection(up:gfx::Event) {
    // Queue two keystrokes and Return before WebKit can send the first hit.
    drag(0.50,0.50,0.50,0.50);
    let first=app.web_tabs[0].design.lookup;
    check(first>0 && kwrok::web_design_event(app,tree,up,now()) && kwrok::web_design_event(app,tree,up,now()) &&
        app.web_tabs[0].design.lookup==first && app.web_tabs[0].design.adjust_steps==2,"rapid parent selection lost");
    kwrok::editor_set(kwrok::ED_ADDRESS,"快速保存");
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,..};
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[enter],false,now()) &&
        app.web_tabs[0].design.save_revision>=0 && app.web_tabs[0].design.count==0,"saved a temporary click crop");
    for j in 0..160 { tick(); if !app.web_tabs[0].design.editing { break; } }
    mount();
    let d=app.web_tabs[0].design;
    check(!d.editing && d.lookup==0 && d.count==1 && app.txt(d.notes[0].text)=="快速保存" &&
        d.notes[0].hit_depth==2 && app.txt(d.notes[0].tag)=="main","saved the wrong ancestor");
    design(kwrok::DESIGN_PICK);
    design(kwrok::DESIGN_OPTIONS);
    design(kwrok::DESIGN_DELETE);

    // A cancelled or revised note must never be committed by a late reply.
    drag(0.15,0.50,0.15,0.50);
    kwrok::editor_set(kwrok::ED_ADDRESS,"旧草稿");
    check(kwrok::web_design_save(app,0,now()),"defer save");
    kwrok::editor_set(kwrok::ED_ADDRESS,"新草稿");
    await_element("aside");
    check(app.web_tabs[0].design.count==0 && kwrok::ed_address.text=="新草稿","late lookup saved over a changed draft");
    design(kwrok::DESIGN_OPTIONS);
    design(kwrok::DESIGN_CANCEL);
    drag(0.50,0.50,0.50,0.50);
    let pending=app.web_tabs[0].design.lookup;
    check(pending>0 && kwrok::element_rect(tree,kwrok::design_button(0,60)).w==0,"provisional editor shown during lookup");
    kwrok::editor_set(kwrok::ED_ADDRESS,"待确认");
    check(kwrok::web_design_save(app,0,now()),"defer pending save");
    app.web_tabs[0].design.lookup_deadline=1;
    check(kwrok::web_design_poll(app,0,now()) && app.web_tabs[0].design.editing &&
        app.web_tabs[0].design.lookup==0 && app.web_tabs[0].design.save_revision<0 &&
        app.web_tabs[0].design.count==0 && kwrok::ed_address.text=="待确认","timed-out lookup discarded a draft");
    check(!kwrok::design_apply_hit(app,0,pending,"") && app.web_tabs[0].design.editing,"late timeout reply");
    // The poll requests a repaint. The previous tree still represents
    // the unresolved click and must not have any editor hit targets.
    mount();
    check(kwrok::element_rect(tree,kwrok::design_button(0,60)).w>0,"timeout left the fallback crop without a note editor");
    design(kwrok::DESIGN_OPTIONS);
    design(kwrok::DESIGN_CANCEL);
    kwrok::out_line("PASS queued DOM parents, deferred save, changed draft and lookup timeout");
}
fn check_design_interaction() {
    let initial=capture(0);
    check_hover();
    let bar=kwrok::element_rect(tree,kwrok::WEB_TOOLBAR);
    let frame=kwrok::element_rect(tree,kwrok::design_button(0,61));
    let mobile=action_rect(kwrok::web_button(0,kwrok::WEB_RESPONSIVE));
    let console=action_rect(kwrok::web_button(0,kwrok::WEB_CONSOLE));
    let more=action_rect(kwrok::web_button(0,kwrok::WEB_MORE));
    check(abs(bar.h-46)<1 && frame.w>=bar.w-2 && frame.h>bar.h+100 &&
        mobile.x<console.x && console.x<more.x,"annotation toolbar geometry");
    var space=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Space") as i32,down:true,..};
    check(kwrok::web_design_event(app,tree,space,now()),"Space did not activate page");
    mount();
    check(app.web_tabs[0].visible && app.web_tabs[0].design.interact,"webpage stayed frozen");
    space.down=false;
    check(kwrok::web_design_event(app,tree,space,now()),"Space release did not recapture");
    mount();
    wait_recapture();
    mount();
    let page=app.web_tabs[0];
    check(!page.visible && !page.design.interact && page.design.latest>=0 &&
        page.design.frames[page.design.latest].serial>initial,"Space returned a stale viewport");
    drag(0.50,0.50,0.50,0.50);
    await_element("div");
    let input=kwrok::element_rect(tree,kwrok::design_button(0,60));
    let view=image_rect();
    let rect=app.web_tabs[0].design.draft.area;
    check(app.txt(app.web_tabs[0].design.draft.detail)=="div .mx-auto" &&
        abs(input.w-320)<1 && abs(input.h-42)<1 && input.y>=view.y && input.x>=view.x &&
        input.x+input.w<=view.x+view.w+1,"element badge or floating editor geometry");
    let up=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Up") as i32,down:true,..};
    check(kwrok::web_design_event(app,tree,up,now()),"Up did not select parent");
    await_element("section");
    check(app.web_tabs[0].design.draft.area.w>rect.w,"parent did not expand the crop");
    let point=app.web_tabs[0].design.point;
    let parent_area=app.web_tabs[0].design.draft.area;
    check(kwrok::design_lookup(app.web_tabs[0],point,15),"probe beyond DOM root");
    await_element("section");
    check(app.web_tabs[0].design.depth==1 && app.web_tabs[0].design.draft.area==parent_area,
        "empty DOM reply consumed a parent step");
    design(kwrok::DESIGN_OPTIONS);
    design(kwrok::DESIGN_CHILD);
    await_element("div");
    space.down=true;
    kwrok::editor_set(kwrok::ED_ADDRESS,"保留内容");
    check(!kwrok::web_design_event(app,tree,space,now()) && !kwrok::web_design_event(app,tree,up,now()),
        "selection shortcuts took over text editing");
    check(kwrok::design_lookup(app.web_tabs[0],point,1),"inspect immediately before cancel");
    let late=app.web_tabs[0].design.lookup;
    design(kwrok::DESIGN_CANCEL);
    check(late>0 && !kwrok::design_apply_hit(app,0,late,
        "{\"x\":10000,\"y\":10000,\"right\":90000,\"bottom\":90000,\"tag\":\"section\"}") &&
        !app.web_tabs[0].design.editing && app.web_tabs[0].design.hover.w==0,"cancelled inspection changed selection");
    check_saved_parent(up);
    check_fast_selection(up);
    design(kwrok::DESIGN_EXIT);
    // layout_web unhides the native view after the toolbar is built. The
    // desktop loop consumes web_dirty and rebuilds the controls next frame.
    check(app.web_dirty && kwrok::web_design_ready(app.web_tabs[0]) && kwrok::poll_web(app,now()),
        "exit failed to restore the page or request a toolbar redraw");
    mount();
    kwrok::out_line("PASS DOM selection, floating note, parent/child controls, Space and toolbar restoration");
}
fn check_live_phone(slot:kgpui::Rect) {
    let p=app.web_tabs[0];
    let frame=macos::ax_rect(macos::system.msg,p.view,macos::selector("frame"));
    let zoom=macos::ax_double_value(macos::system.msg,p.view,macos::selector("pageZoom"));
    let r=kwrok::element_rect(tree,kwrok::WEB_NODE+p.tab);
    check(p.visible && !kwrok::web_flag(p.view,"isHidden") && abs(zoom-0.5)<0.001 &&
        abs(frame.w-195)<1 && abs(frame.h-422)<1 && abs(frame.x-slot.x)<1 &&
        abs(r.x-slot.x)<1 && abs(r.y-slot.y)<1 && abs(r.w-slot.w)<1 && abs(r.h-slot.h)<1,
        str("phone preview moved or changed zoom: ",r.x,",",r.y," ",frame.w,"x",frame.h," at ",zoom));
}
fn wait_recapture() {
    for n in 0..350 {
        tick();
        if !app.web_tabs[0].design.interact && app.web_tabs[0].design.request==0 { return; }
    }
    abort("annotation did not return after Space");
}
fn return_from_page(root:const u8[:]) {
    var space=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Space") as i32,down:true,..};
    check(kwrok::web_design_event(app,tree,space,now()),"interact before navigation");
    mount();
    if root.len>0 { kwrok::web_load(app.web_tabs[0],root,"two.html"); }
    space.down=false;
    check(kwrok::web_design_event(app,tree,space,now()) && app.web_tabs[0].design.resume_until>0,
        "Space release lost pending annotation");
    if root.len>0 {
        check(app.web_tabs[0].loading && !kwrok::web_design_poll(app,0,now()) &&
            app.web_tabs[0].design.interact && app.web_tabs[0].design.request==0,"captured while navigating");
    }
}
fn check_annotate_loading(root:const u8[:]) {
    let action=kwrok::web_button(0,kwrok::WEB_DESIGN);
    let button=action_rect(action);
    let view=app.web_tabs[0].view;
    check(kwrok::web_navigate(app,0,"two.html",now()),"navigate from a loaded document");
    mount();
    let nav=app.web_tabs[0].navigation;
    check(app.web_tabs[0].loading && action_rect(action)==button,"annotate moved or disabled while loading");
    press(action);
    check(app.web_tabs[0].design.interact && app.web_tabs[0].design.resume_until>0 &&
          app.web_tabs[0].visible && app.web_tabs[0].design.request==0,"early click must keep the page live");
    wait_recapture();
    mount();
    let _=image_rect();
    let d=app.web_tabs[0].design;
    check(app.web_tabs[0].navigation==nav && app.web_tabs[0].view==view &&
        app.txt(d.frames[d.latest].url)=="two.html" && color_at(d.frames[d.latest],2)>130,
        "annotation reloaded the page or used the old snapshot");
    design(kwrok::DESIGN_EXIT);
    wait_page("Blue");

    // Navigate again before the asynchronous blue bitmap arrives.
    press(action);
    let old=app.web_tabs[0].design.request;
    kwrok::web_load(app.web_tabs[0],root,"one.html");
    app.web_check=0;
    let _=kwrok::poll_web(app,now());
    check(old>0 && app.web_tabs[0].design.active && app.web_tabs[0].design.interact &&
        app.web_tabs[0].design.request==0,"new navigation must retire the in-flight request");
    wait_recapture();
    mount();
    let _=image_rect();
    let next=app.web_tabs[0].design;
    check(next.frames[next.latest].serial>old && app.txt(next.frames[next.latest].url)=="one.html" &&
        color_at(next.frames[next.latest],0)>130,"stale capture won the navigation race");
    design(kwrok::DESIGN_EXIT);
    wait_page("Red");
    kwrok::out_line("PASS stable annotation during load and in-flight navigation");
}
fn check_resume_navigation(root:const u8[:]) {
    let original=app.web_tabs[0].tab;
    let first=capture(0);
    return_from_page(root);
    wait_recapture();
    mount();
    let _=image_rect();
    let d=app.web_tabs[0].design;
    let f=d.frames[d.latest];
    check(f.serial>first && app.txt(f.url)=="two.html" && color_at(f,2)>130 && color_at(f,0)<100,
        "annotation used the prior document after a link");
    return_from_page("");
    let esc=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Escape") as i32,down:true,..};
    check(kwrok::web_design_event(app,tree,esc,now()),"cancel pending recapture");
    wait_page("Blue");
    check(app.web_tabs[0].design.resume_until==0 && app.web_tabs[0].design.request==0,
        "Escape left a delayed recapture armed");
    let _=capture(2);
    return_from_page("");
    check(kwrok::web_new(app,0,"",now()) && kwrok::current_web(app)==1,"switch tab during return");
    let other=app.web_tabs[1].tab;
    mount();
    tick();
    check(!app.web_tabs[0].design.active && app.web_tabs[0].design.resume_until==0 &&
        !app.web_tabs[1].design.active,"annotation followed a different tab");
    check(kwrok::close_tab(app,other,now()) && kwrok::select_tab(app,original,now()) &&
        kwrok::web_navigate(app,0,"one.html",now()),"restore first tab");
    wait_page("Red");
    kwrok::out_line("PASS Space across navigation, cancelled return and tab switch");
}
fn check_frozen_phone(slot:kgpui::Rect) -> i64 {
    wait_recapture();
    mount();
    let r=image_rect();
    let d=app.web_tabs[0].design;
    let f=d.frames[d.latest];
    check(!app.web_tabs[0].visible && !d.interact && f.zoom==50 && f.device_w==390 && f.device_h==844 &&
        f.viewport_w==195 && f.viewport_h==422 && abs(r.x-slot.x)<1 && abs(r.y-slot.y)<1 &&
        abs(r.w-slot.w)<1 && abs(r.h-slot.h)<1,"frozen phone no longer matches its live page");
    f.serial
}
fn phone_divider_down() -> gfx::Event {
    let bar=kwrok::element_rect(tree,kwrok::ID_DIV_RIGHT);
    let down=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,clicks:1,
        x:bar.x+bar.w/2,y:bar.y+bar.h/2,..};
    check(bar.w>0 && kwrok::handle_shortcuts_and_events(app,host,tree,[down],false,now()) &&
        app.drag_target==kwrok::DragTarget.RightSidebar,"start a divider resize over live annotation");
    down
}
fn check_phone_divider(slot:kgpui::Rect) {
    let original=app.web_tabs[0].view;
    let before=app.web_tabs[0].design.frames[app.web_tabs[0].design.latest].serial;
    var space=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Space") as i32,down:true,..};
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[space],false,now()),"start live phone resize");
    mount();
    let _=phone_divider_down();
    mount();
    app.palette_open=true;
    check(!kwrok::design_live_resize(app),"a modal overlay still allowed live annotation");
    app.palette_open=false;
    let lost=gfx::Event {kind:gfx::EVENT_FOCUS_LOST,..};
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[lost],false,now()) &&
        app.drag_target==kwrok::DragTarget.None && !app.web_tabs[0].design.active,
        "focus loss left a live annotation or divider gesture behind");
    mount();
    check_live_phone(slot);
    check(!kwrok::web_divider.dragging,"focus loss left WebKit unable to receive clicks");
    press(kwrok::web_button(0,kwrok::WEB_DESIGN));
    let resumed=check_frozen_phone(slot);
    check(resumed>before && kwrok::handle_shortcuts_and_events(app,host,tree,[space],false,now()),
        "restart live annotation after losing focus");
    mount();
    // A fast drag may have no motion event before the button comes up.
    var release=phone_divider_down();
    release.down=false;
    release.x+=32;
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[release],false,now()) &&
        app.drag_target==kwrok::DragTarget.None && app.web_tabs[0].design.interact,
        "annotation swallowed divider release");
    mount();
    let moved=kwrok::element_rect(tree,kwrok::WEB_NODE+app.web_tabs[0].tab);
    check(abs(moved.x-slot.x-16)<1 && app.web_tabs[0].view==original,"live phone did not follow divider");
    check_live_phone(moved);
    // Drag back, this time releasing Space before the pointer. The native
    // page must remain visible until the last pointer position is applied.
    release=phone_divider_down();
    let move=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:release.x-16,y:release.y,..};
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[move],false,now()),"move active phone divider");
    mount();
    check(kwrok::web_divider.dragging && app.web_tabs[0].view==original,"lost native pointer capture");
    space.down=false;
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[space],false,now()) &&
        app.web_tabs[0].design.resume_until>0 && !kwrok::web_design_poll(app,0,now()) &&
        app.web_tabs[0].design.interact && app.web_tabs[0].design.request==0,
        "started a capture while the divider was moving");
    let middle=kwrok::element_rect(tree,kwrok::WEB_NODE+app.web_tabs[0].tab);
    check(abs(middle.x-slot.x-8)<1,"first live resize motion was swallowed");
    check_live_phone(middle);
    release.down=false;
    release.x-=32;
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[release],false,now()) &&
        app.drag_target==kwrok::DragTarget.None,"divider capture survived release");
    mount();
    check_live_phone(slot);
    check(!kwrok::web_divider.dragging && check_frozen_phone(slot)>resumed,"stale phone after live divider resize");
    kwrok::out_line("PASS Space plus divider resize, coalesced release, native capture and final phone recapture");
}
fn check_phone_interaction() {
    press(kwrok::web_button(0,kwrok::WEB_RESPONSIVE));
    check(kwrok::web_responsive_action(app,kwrok::WEB_RP_PHONE,now()) &&
        kwrok::web_responsive_action(app,kwrok::WEB_RP_FIT+7,now()),"select phone at 50%");
    mount();
    press(kwrok::web_button(0,kwrok::WEB_CONSOLE));
    let tid=app.web_tabs[0].tab;
    let slot=kwrok::element_rect(tree,kwrok::WEB_NODE+tid);
    check(kwrok::element_rect(tree,kwrok::WEB_CONSOLE_PANEL+tid).h==160,"stacked console missing");
    check_live_phone(slot);
    press(kwrok::web_button(0,kwrok::WEB_ADDRESS));
    check_live_phone(slot);
    kwrok::editor_set(kwrok::ED_ADDRESS,"one");
    mount();
    let list=kwrok::element_rect(tree,kwrok::WEB_HISTORY_POPUP);
    check(list.h>=62 && !app.web_tabs[0].visible && kwrok::element_rect(tree,kwrok::WEB_NODE+tid)==slot,
        "history suggestions pushed the phone down or were obscured by WebKit");
    let _=action_rect(kwrok::web_button(0,kwrok::WEB_HISTORY));
    kwrok::editor_set(kwrok::ED_ADDRESS,"not-a-match");
    mount();
    check_live_phone(slot);
    kwrok::web_cancel_edit(app);
    mount();
    check_live_phone(slot);
    for n in 0..8 { tick(); }
    press(kwrok::web_button(0,kwrok::WEB_DESIGN));
    let initial=check_frozen_phone(slot);
    var space=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Space") as i32,down:true,..};
    check(kwrok::web_design_event(app,tree,space,now()),"activate live phone");
    mount();
    check_live_phone(slot);
    space.down=false;
    check(kwrok::web_design_event(app,tree,space,now()),"recapture phone");
    mount();
    check(check_frozen_phone(slot)>initial,"stale phone capture");
    check_phone_divider(slot);
    drag(0.50,0.50,0.50,0.50);
    await_element("div");
    let note=app.web_tabs[0].design.draft;
    check(app.txt(note.detail)=="div .mx-auto" && abs(note.area.x-0.22)<0.01 &&
        abs(note.area.y-0.22)<0.01,"element selection shifted after Space");
    design(kwrok::DESIGN_OPTIONS);
    design(kwrok::DESIGN_CANCEL);
    design(kwrok::DESIGN_EXIT);
    check_live_phone(slot);
    press(kwrok::web_button(0,kwrok::WEB_CONSOLE));
    press(kwrok::web_button(0,kwrok::WEB_RESPONSIVE));
    for n in 0..8 { tick(); }
    mount();
    check(abs(app.web_tabs[0].applied_scale-1.1)<0.001,"ordinary page zoom not restored");
    kwrok::out_line("PASS 390x844 phone at 50%, address history overlay, stacked console, Space recapture and DOM target");
}
fn check_tiny_editor() {
    press(kwrok::web_button(0,kwrok::WEB_RESPONSIVE));
    for j in 0..2 {
        let w=if j==0 { 100 } else { 1000 };
        let h=if j==0 { 1000 } else { 100 };
        kwrok::web_rp_size(app.web_tabs[0],w,h);
        mount();
        for n in 0..8 { tick(); }
        mount();
        press(kwrok::web_button(0,kwrok::WEB_DESIGN));
        wait_recapture();
        mount();
        let d=app.web_tabs[0].design;
        check(d.latest>=0,"custom viewport capture failed");
        let f=d.frames[d.latest];
        let r=kwrok::element_rect(tree,kwrok::design_asset(f.serial));
        check(f.device_w==w && f.device_h==h && min(r.w,r.h)>30 && min(r.w,r.h)<80 &&
            abs(r.h*f.w/f.h-r.w)<1,"custom viewport changed aspect ratio");
        drag_in(r,0.2,0.2,0.8,0.8);
        let a=app.web_tabs[0].design.draft.area;
        let card=kwrok::element_rect(tree,kwrok::design_button(0,60));
        check(abs(a.x-0.2)<0.001 && abs(a.h-0.6)<0.001 && abs(card.w-320)<1 &&
            abs(card.h-42)<1 && app.active_editor_id==kwrok::ED_ADDRESS,"small device clipped the note or changed its crop");
        kwrok::editor_set(kwrok::ED_ADDRESS,"窄屏批注");
        mount();
        let _=action_rect(kwrok::design_button(0,kwrok::DESIGN_SAVE));
        design(kwrok::DESIGN_OPTIONS);
        design(kwrok::DESIGN_CANCEL);
        design(kwrok::DESIGN_EXIT);
    }
    press(kwrok::web_button(0,kwrok::WEB_RESPONSIVE));
    for n in 0..8 { tick(); }
    mount();
    kwrok::out_line("PASS custom portrait and landscape viewport crops and unobscured note controls");
}
fn color_at(f:kwrok::DesignFrame,channel:i64) -> i64 { f.rgba[((f.h/2)*f.w+f.w/4)*4+channel] }
fn check_annotation_motion() {
    var d=kwrok::WebDesign {active:true,..};
    check(kwrok::design_motion_step(d,1000,false) && d.motion.mode.value==0,"entry did not start");
    d.hover=kgpui::Rect {0.25,0.25,0.5,0.5};
    let _=kwrok::design_motion_step(d,1030,false);
    check(d.motion.mode.value>0 && d.motion.mode.value<1,"entry skipped intermediate frames");
    let _=kwrok::design_motion_step(d,1060,false);
    check(d.motion.selection.value>0 && d.motion.selection.value<1,"hover did not ease in");
    d.editing=true;
    d.options=true;
    d.draft.area=d.hover;
    let _=kwrok::design_motion_step(d,1080,false);
    let _=kwrok::design_motion_step(d,1110,false);
    check(d.motion.mode.value==1 && d.motion.editor.value>0 && d.motion.editor.value<1 &&
        d.motion.options.value==d.motion.editor.value && d.draft.area==d.hover,"editor reveal mutated the crop");
    d.drag.mode=kwrok::DESIGN_MOVE;
    let _=kwrok::design_motion_step(d,1115,false);
    check(d.motion.selection.value==1,"dragged crop lagged behind pointer");
    d.active=false;
    let _=kwrok::design_motion_step(d,1120,false);
    let _=kwrok::design_motion_step(d,1150,false);
    let mid=d.motion.mode.value;
    check(mid>0 && mid<1,"exit did not fade");
    d.active=true;
    let _=kwrok::design_motion_step(d,1150,false);
    check(d.motion.mode.value==mid,"rapid reopen reset the transition");
    d.drag.mode=0;
    let _=kwrok::design_motion_step(d,1151,true);
    check(d.motion.mode.value==1 && d.motion.editor.value==1,"reduced motion delayed entry");
    d.active=false;
    let _=kwrok::design_motion_step(d,1152,true);
    check(d.motion.mode.value==0 && d.motion.editor.value==0 &&
        !kwrok::design_motion_step(d,1153,true),"reduced motion kept an animation active");
}
// Use the real WebKit document, including state that a browser reload cannot
// restore from its URL or history. Distinct titles acknowledge each script.
fn annotation_script(script:const u8[:],title:const u8[:]) {
    let code=str("(()=>{",script,";document.title='",title,"';})()");
    check(kwrok::web_eval_js(app.web_tabs[0],kwrok::WEB_PROBE_DIAG,code),"annotation script");
    for n in 0..180 {
        tick();
        let actual=kwrok::web_string(macos::get(app.web_tabs[0].view,"title"));
        if actual==title { return; }
    }
    abort(str("page state lost at ",title));
}
fn check_animated_capture() {
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    annotation_script(str(
        "history.replaceState({test:42},'','#annotation');scrollTo(0,64);",
        "const input=document.createElement('input');input.hidden=true;document.body.append(input);input.value='unsaved';",
        "const url=location.href, len=history.length;let y=scrollY;if(y<10)throw Error();",
        "window.checkPage=()=>{if(!input.isConnected||input.value!=='unsaved'||location.href!==url||",
        "location.hash!=='#annotation'||history.length!==len||history.state.test!==42||scrollY!==y)throw Error()};",
        "window.movePage=()=>{checkPage();scrollTo(0,128);if(scrollY===y)throw Error();y=scrollY};"),"Seeded");
    let saved_view=app.web_tabs[0].view;
    let saved_tab=app.web_tabs[0].tab;
    let saved_navigation=app.web_tabs[0].navigation;
    let saved_url=app.web_tabs[0].url;
    let saved_back=app.web_tabs[0].back;
    let saved_forward=app.web_tabs[0].forward;
    let list=macos::get(saved_view,"backForwardList");
    let item=macos::get(list,"currentItem");
    let address=kwrok::web_string(macos::get(macos::get(saved_view,"URL"),"absoluteString"));
    let history=app.web_history.len;
    let slot=kwrok::element_rect(tree,kwrok::WEB_NODE+saved_tab);
    app.reduced_motion=false;
    press(kwrok::web_button(0,kwrok::WEB_DESIGN));
    let f=macos::ax_rect(macos::system.msg,saved_view,macos::selector("frame"));
    let center=macos::NativePoint {f.x+f.w/2,f.y+f.h/2};
    check(app.web_tabs[0].visible && app.web_tabs[0].design.request>0 && kwrok::web_divider.capturing &&
        kwrok::web_hit_native(macos::system.msg,saved_view,macos::selector("hitTest:"),center)==0,
        "pending snapshot blanked the page or accepted a native click");
    let over=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:slot.x+slot.w/2,y:slot.y+slot.h/2,..};
    let _=kwrok::web_design_event(app,tree,over,now());
    let _=kwrok::web_design_tick(app,now());
    check(app.web_tabs[0].design.hover_pending && app.web_tabs[0].design.lookup==0,
        "pointer was lost or inspected before the capture");
    wait_recapture();
    // A completion may land between building the pending tree and laying
    // out its native subviews. The old frame must still contain the page.
    kwrok::layout_web(app,tree);
    check(app.web_tabs[0].visible && kwrok::web_divider.capturing,"completion exposed a blank frame");
    mount();
    let frozen=image_rect();
    check(abs(slot.x-frozen.x)<1 && abs(slot.y-frozen.y)<1 && abs(slot.w-frozen.w)<1 &&
        abs(slot.h-frozen.h)<1,"page shifted or shrank when annotation started");
    check(!app.web_tabs[0].visible && !kwrok::web_divider.capturing && kwrok::web_divider.frozen &&
        !kwrok::web_flag(saved_view,"isHidden") && macos::ax_double_value(macos::system.msg,saved_view,macos::selector("alphaValue"))==0 &&
        kwrok::web_hit_native(macos::system.msg,saved_view,macos::selector("hitTest:"),center)==0,
        "native view obscured the annotation or accepted a click");
    annotation_script("checkPage()","Frozen");
    for n in 0..160 {
        tick();
        if app.web_tabs[0].design.hover.w>0 { break; }
    }
    check(app.web_tabs[0].design.hover.w>0 && app.txt(app.web_tabs[0].design.caption)=="div .mx-auto",
        "stationary pointer did not resolve after capture");
    var space=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Space") as i32,down:true,..};
    check(kwrok::web_design_event(app,tree,space,now()),"interact with stateful page");
    mount();
    check(app.web_tabs[0].visible && !kwrok::web_divider.frozen &&
        macos::ax_double_value(macos::system.msg,saved_view,macos::selector("alphaValue"))==1,"Space kept page transparent");
    annotation_script("movePage()","Scrolled");
    space.down=false;
    check(kwrok::web_design_event(app,tree,space,now()),"resume stateful page");
    wait_recapture();
    mount();
    let _=image_rect();
    annotation_script("checkPage()","Recaptured");
    design(kwrok::DESIGN_EXIT);
    check(kwrok::web_design_ready(app.web_tabs[0]),"exit delayed WebKit interaction");
    annotation_script("checkPage()","Restored");
    let after=app.web_tabs[0];
    check(after.view==saved_view && after.navigation==saved_navigation && after.url==saved_url &&
        after.back==saved_back && after.forward==saved_forward && app.web_history.len==history &&
        macos::get(list,"currentItem")==item && kwrok::web_string(macos::get(macos::get(after.view,"URL"),"absoluteString"))==address &&
        macos::ax_double_value(macos::system.msg,saved_view,macos::selector("alphaValue"))==1,
        "annotation changed URL, browser history, WebKit identity or native opacity");
    annotation_script("history.replaceState(null,'',location.href.split('#')[0]);scrollTo(0,0);document.querySelector('input').remove();delete window.checkPage;delete window.movePage","Red");
    app.reduced_motion=true;
    mount();
    check(kwrok::element_rect(tree,kwrok::design_button(0,61)).w==0,"exit outline survived reduced motion");
    kwrok::out_line("PASS annotation handoff, DOM, scroll, URL/hash, navigation history, pointer isolation and reduced motion");
}
fn check_geometry() {
    let a=kgpui::Rect {0.2,0.3,0.4,0.5};
    let r=kgpui::Rect {0,0,320,420};
    for j in 0..9 {
        let p=kgpui::Point {a.x+a.w*(j%3)/2,a.y+a.h*(j/3)/2};
        let mode=kwrok::design_drag_mode(a,p,r);
        let expected=[5,4,6,1,kwrok::DESIGN_MOVE,2,9,8,10];
        check(mode==expected[j],"incorrect resize handle");
        let b=kwrok::design_drag_area(kwrok::DesignDrag {mode,p,a},kgpui::Point {0.99,0.99},r);
        check(b.x+b.w<1.001 && b.y+b.h<1.001 && b.w*r.w>=11.99 && b.h*r.h>=11.99,"resize limits");
    }
    for k in [1,2] {
        let f=kwrok::DesignFrame {w:k*320,h:k*420,..};
        check(kwrok::design_crop(f,a)==kwrok::DesignCrop {64*k,126*k,128*k,210*k},"1x / 2x pixel conversion");
    }
    let url=app.put_txt("http://localhost/demo?omit-this=1#fragment");
    check(kwrok::design_location(app,kwrok::DesignFrame {url:url,..})=="http://localhost/demo","draft URL filtering");
    // Only the interior pixels belong in the downsampled image.
    var src:u8[>..]=[];
    for y in 40 {
        for x in 60 {
            let red:u8=if x<10 || x>=50 || y<10 || y>=30 { 255 } else { 0 };
            src.append([red,0,75,255]);
        }
    }
    let f=kwrok::DesignFrame {w:60,h:40,rgba:src[..],..};
    var png:u8[>..]=[];
    check(kwrok::design_png(f,kwrok::DesignCrop {10,10,40,20},9000,png),"scaled crop");
    var rgba:u8[>..<]=[];
    let w,h,ok=kgpui::decode_png(rgba,png);
    check(ok && w<40 && h<20 && w==h*2,"incorrectly scaled crop");
    for j in w*h { check(rgba[j*4]==0 && rgba[j*4+2]==75,"scaled crop sampled an adjacent pixel"); }
}
fn check_crop(f:kwrok::DesignFrame,a:kgpui::Rect,index:i64) {
    let c=kwrok::design_crop(f,a);
    let file=app.attachments[index];
    check(file.ready && file.image && file.message<0 && file.worktree==7 && file.sid==9,"wrong attachment owner");
    var pixels:u8[>..<]=[];
    let w,h,ok=kgpui::decode_png(pixels,file.data);
    check(ok && c.w==w && c.h==h,"crop size");
    for y in h {
        let start=((c.y+y)*f.w+c.x)*4;
        check(pixels[y*w*4..(y+1)*w*4]==f.rgba[start..start+w*4],"crop contains UI chrome or wrong image");
    }
}
// Exercise the real native layer and the pixels Metal passes to AppKit.
// This window stays hidden and no system accessibility preference is changed.
// Draw the real dialog on a uniform backing so a square panel or footer
// leaking through the dialog's rounded rim is visible in either theme.
fn check_settings_corners() {
    let section=app.settings_section;
    let dark=app.dark_mode;
    for night in [false,true] {
        app.dark_mode=night;
        let th=kwrok::active_theme(night);
        for page in [kwrok::SettingsSection.Appearance,kwrok::SettingsSection.Providers] {
            app.settings_section=page;
            let fonts=kwrok::ui_fonts(book,scale);
            check(host.begin_frame(tree,[]),"settings begin");
            kwrok::paint_clear();
            kwrok::reset_frame_uids();
            check(host.render_view(tree,els,fonts) { u =>
                let root=u.child(-1,kgpui::div(1).relative().size_full().bg(kwrok::c_rgb(0x19d781)));
                kwrok::build_settings_shell(u,root,app,th,kwrok::compute_effective_layout(app));
            },"settings layout");
            check(els.paint_elements(tree,host.state,scene,host.pixel_scale) &&
                host.finish_frame(scene,images,0,fonts),"settings paint");
            let r=kwrok::element_rect(tree,kwrok::SETTINGS_FRAME);
            let size=gfx::screen_size();
            let pixels=gfx::read_pixels(gfx::screen());
            let dpr=host.pixel_scale;
            check(r.x>4 && r.y>4 && r.w>600 && r.h>400,"expected floating settings frame");
            for y in [r.y+2,r.y+r.h-2] {
                let row=(round(y*dpr) as! i64)*size.x;
                for x in [r.x+2,r.x+r.w-2] {
                    let edge=4*(row+(round(x*dpr) as! i64));
                    for c in 0..4 {
                        check(pixels[edge+c]==pixels[4*row+c],str("settings corner overpaint at ",x,",",y));
                    }
                }
            }
        }
    }
    app.settings_section=section;
    app.dark_mode=dark;
    kwrok::out_line("PASS Metal settings corners in light and dark appearance and provider pages");
}
fn check_sidebar_material() {
    check(kwrok::macos_install_sidebar_material(host,app.sidebar_material),"native sidebar material");
    let view=app.sidebar_material.view;
    let msg=macos::system.msg;
    check(view!=0 && macos::get(view,"material")==7 && macos::get(view,"blendingMode")==0 &&
        kwrok::macos_install_sidebar_material(host,app.sidebar_material) &&
        view==app.sidebar_material.view,"one behind-window sidebar view");
    let reduced=kwrok::sidebar_reduce_transparency(app.sidebar_material);
    let dark=app.dark_mode;
    app.sidebar_open=true;
    app.apps_panel_open=true;
    for width in [248,351] {
        app.dark_mode=width==248;
        app.sidebar_width=width;
        kwrok::init_motion(app.motion,true,width,true,560);
        mount();
        check(host.begin_frame(tree,[]) && kwrok::render_kwrok_frame(host,tree,els,scene,images,book,app,0.1,scale),"sidebar frame");
        let sidebar=kwrok::element_rect(tree,kwrok::SIDEBAR_ROOT);
        let bounds=macos::ax_rect(msg,view,macos::selector("frame"));
        let dpr=host.pixel_scale;
        let size=gfx::screen_size();
        let rgba=gfx::read_pixels(gfx::screen());
        let row=((sidebar.h/2*dpr) as! i64)*size.x;
        let left=rgba[(row+(3*dpr as! i64))*4+3] as i64;
        let center=rgba[(row+size.x/2)*4+3] as i64;
        check(center==255,"content outside sidebar must stay opaque");
        for id in [kwrok::ID_DIV_LEFT,kwrok::ID_DIV_RIGHT] {
            let line=kwrok::element_rect(tree,id);
            check(line.w==1 && line.h==sidebar.h,"missing full-height sidebar divider");
            let start=round(line.x*dpr) as! i64;
            let end=round((line.x+line.w)*dpr) as! i64;
            for x in start..end {
                let offset=4*(row+x);
                let value=rgba[offset] as i64;
                check(rgba[offset+3]==255 && (if app.dark_mode { value>=30 && value<=75 } else { value>=200 && value<=235 }),
                    str("exposed window background at divider ",id," channel=",value," alpha=",rgba[offset+3]));
            }
        }
        if reduced {
            check(left==255 && app.sidebar_material.width==0,"reduce transparency or high contrast ignored");
        } else {
            let expected=if app.dark_mode { 222 } else { 209 };
            check(left>=expected-2 && left<=expected+2,str("Metal sidebar alpha ",left," expected ",expected));
            check(abs(bounds.w-sidebar.w)<0.6 && abs(bounds.h-sidebar.h)<1 &&
                macos::get(view,"isHidden")==0,"material did not follow the sidebar");
            check(kwrok::web_hit_native(msg,view,macos::selector("hitTest:"),macos::NativePoint {20,64})==0,
                "material intercepted input");
        }
    }
    app.apps_panel_open=false;
    kwrok::init_motion(app.motion,true,app.sidebar_width,false,560);
    app.top_view=kwrok::TopView.Settings;
    mount();
    check(macos::get(view,"isHidden")!=0 && app.sidebar_material.width==0,"settings did not hide the native material");
    check_settings_corners();
    app.top_view=kwrok::TopView.Workspace;
    mount();
    check((macos::get(view,"isHidden")!=0)==reduced,"leaving settings did not restore the material");
    app.dark_mode=dark;
    app.sidebar_open=false;
    app.sidebar_width=260;
    kwrok::init_motion(app.motion,false,260,false,560);
    mount();
    check(macos::get(view,"isHidden")!=0 && app.sidebar_material.width==0,"collapsed material still active");
    kwrok::out_line(str("PASS native sidebar, light/dark alpha, resize, no hit capture and collapse. Reduced transparency ",reduced));
}
fn await_snapshot(previous:i64) -> i64 {
    for j in 0..240 {
        tick();
        let p=app.web_tabs[0];
        if p.snapshot>previous && p.shot_serial==0 && p.snapshot_due==0 { return p.snapshot; }
    }
    abort("browser background did not refresh");
}
fn check_zoom_snapshot() {
    let original=await_snapshot(0);
    let start=now();
    let zoom_key=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("=") as i32,mods:gfx::MOD_GUI,down:true,..};
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[zoom_key],false,start) &&
        app.web_tabs[0].zoom==110,"browser keyboard zoom before annotation");
    check(kwrok::web_action(app,kwrok::web_button(0,kwrok::WEB_ZOOM_IN),start+1) &&
        kwrok::web_action(app,kwrok::web_button(0,kwrok::WEB_ZOOM_OUT),start+2) &&
        app.web_tabs[0].snapshot_due==start+202 && app.web_tabs[0].shot_serial==0,"zoom burst started extra snapshots");
    mount();
    let zoomed=await_snapshot(original);
    press(kwrok::web_button(0,kwrok::WEB_MORE));
    check(!app.web_tabs[0].visible && app.web_tabs[0].snapshot==zoomed && app.web_tabs[0].zoom==110,
        "overlay used the old zoom level");
    let esc=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Escape") as i32,down:true,..};
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[esc],false,now()),"close zoom overlay");
    mount();
    check(app.web_tabs[0].visible && abs(app.web_tabs[0].applied_scale-1.1)<0.001,"zoom changed after menu dismissal");
    // The first layout restores WebKit after building the toolbar. Consume
    // the invalidation exactly as the desktop loop does before the next click.
    check(app.web_dirty && kwrok::web_design_ready(app.web_tabs[0]) && kwrok::poll_web(app,now()),
        "menu dismissal did not schedule the restored annotation button");
    mount();
    kwrok::out_line("PASS coalesced page zoom and fresh WebKit overlay image");
}
fn main() {
    let viewport=kgpui::Rect {0,50,600,400};
    check(kwrok::design_editor_top(190,240,viewport)==252 &&
        kwrok::design_editor_top(368,430,viewport)==310 &&
        kwrok::design_editor_top(120,460,viewport)==62 &&
        kwrok::design_editor_top(51,110,kgpui::Rect {0,50,320,80})==83,
        "annotation editor must prefer below, flip at the edge and stay inside short captures");
    check_annotation_motion();
    check_geometry();
    check(host.open("Browser design test",1120,720,false,true),"hidden Metal host");
    defer host.close(images);
    host.pixel_scale=max(1.0,gfx::pixel_density());
    scale=max(1,round(host.pixel_scale) as! i64);
    kwrok::load_system_fonts(book);
    let _=kwrok::upload_icon_atlas(images);
    var home:u8[>..]=[];
    check(env("HOME",home),"isolated HOME");
    let root=str(home,"/browser-design-",time_ns());
    check(make_dir(root),"fixture directory");
    defer delete_dir(root);
    let one=str(root,"/one.html"); let two=str(root,"/two.html");
    check(write_file(one,"<!doctype html><meta charset='utf-8'><title>Red</title><style>body{margin:0;background:#cf3227}body>div{margin-top:175vh;height:150vh;background:#249b43;display:grid;place-items:center}span{position:absolute;left:25vw;top:24vh;color:white}section{position:absolute;inset:10vh 10vw}section div{position:absolute;inset:15%}aside{position:absolute;left:0;top:30%;width:12%;height:40%}</style><span>Test region</span><main style='position:absolute;inset:0'><section><aside></aside><div class='mx-auto'></div></section></main><div>LowerTarget</div>"),"fixture A");
    defer delete_file(one);
    check(write_file(two,"<!doctype html><title>Blue</title><body style='background:#2242d2'>"),"fixture B");
    defer delete_file(two);
    defer kwrok::release_web(app);
    defer kwrok::release_attachments(app);
    kwrok::init_editors();
    app.viewport_w=1120;
    app.viewport_h=720;
    app.active_worktree_id=7;
    app.zh_locale=true;
    app.reduced_motion=true;
    app.native_titlebar_active=true;
    app.sidebar_open=false;
    app.apps_panel_open=false;
    app.apps_panel_width=560;
    app.web_enabled=true;
    app.split_layout=kwrok::SplitLayout.SplitHorizontal;
    app.split_ratio=0.5;
    kwrok::init_motion(app.motion,false,260,false,560);
    app.worktrees.push(kwrok::WorktreeInfo {id:7,path:app.put_txt(root),..});
    app.worktrees.push(kwrok::WorktreeInfo {id:8,path:app.put_txt(home),..});
    check_sidebar_material();
    app.sessions.push(kwrok::SessionInfo {id:9,worktree_id:7,title:app.put_txt("Draft 9"),..});
    app.sessions.push(kwrok::SessionInfo {id:10,worktree_id:8,draft:app.put_txt("Untouched"),title:app.put_txt("Other"),..});
    let chat=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Draft 9",kwrok::ProviderKind.OpenAI,9,-1);
    kwrok::editor_set(kwrok::ED_COMPOSER,"保留草稿");
    let _=kwrok::ed_composer.select_range(0,2);
    check(kwrok::web_new(app,0,"one.html",now()),"create browser");
    let tid=app.web_tabs[0].tab;
    wait_page("Red");
    check_zoom_snapshot();
    check_animated_capture();
    check_design_interaction();
    check_phone_interaction();
    check_tiny_editor();
    check_annotate_loading(root);
    check_resume_navigation(root);
    press(kwrok::web_button(0,kwrok::WEB_DESIGN));
    let abandoned=app.web_tabs[0].design.request;
    design(kwrok::DESIGN_EXIT);
    mount();
    let first=capture(0);
    check(abandoned>0 && abandoned!=first,"a cancelled request became the next snapshot");
    check(host.begin_frame(tree,[]) && kwrok::render_kwrok_frame(host,tree,els,scene,images,book,app,0.1,scale),"Metal frame");
    let view=image_rect();
    let screen=gfx::screen_size();
    let rgba=gfx::read_pixels(gfx::screen());
    let offset=(((view.y+view.h/2)*host.pixel_scale) as! i64*screen.x+((view.x+view.w/4)*host.pixel_scale) as! i64)*4;
    check(rgba[offset]>150 && rgba[offset+1]<100,"Metal did not show the frozen image");
    let esc=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Escape") as i32,down:true,..};
    let down=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,x:view.x+20,y:view.y+20,..};
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[down,esc],false,now()) &&
        app.web_tabs[0].design.active && app.web_tabs[0].design.drag.mode==0 && !app.web_tabs[0].design.editing,"Escape did not cancel drag");
    drag(0.48,0.44,0.12,0.14);
    let area=app.web_tabs[0].design.draft.area;
    check(abs(area.x-0.12)<0.001 && abs(area.w-0.36)<0.001,"reverse drag");
    drag(0.30,0.29,0.34,0.32);
    drag(0.52,0.47,0.63,0.54);
    check(abs(app.web_tabs[0].design.draft.area.w-0.47)<0.002,"move and resize region");
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,..};
    let pre=gfx::Event {kind:desktop::PREEDIT,..};
    check(kwrok::dispatch_input(app,host,tree,[pre,enter],[desktop::Mark {0,0,3,3,0}],"zhb",false,now()) &&
        kwrok::ed_address.composing && app.web_tabs[0].design.count==0,"IME prematurely submitted");
    kwrok::editor_set(kwrok::ED_ADDRESS,"改标题");
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[enter],false,now()) && app.web_tabs[0].design.count==1 &&
        app.txt(app.web_tabs[0].url)=="one.html" && !app.web_tabs[0].pending,"Return unexpectedly navigated");
    mount();
    design(kwrok::DESIGN_PICK);
    save_note("对齐标题");
    let saved=app.web_tabs[0].design.notes[0].area;
    drag(0.8,0.78,0.8,0.78);
    kwrok::editor_set(kwrok::ED_ADDRESS,"不要加入");
    app.active_editor_id=kwrok::ED_COMPOSER;
    check(!kwrok::web_design_event(app,tree,esc,now()) && app.web_tabs[0].design.editing &&
        kwrok::ed_address.text=="不要加入","Escape in chat discarded a browser annotation");
    app.active_editor_id=kwrok::ED_ADDRESS;
    check(kwrok::select_tab(app,chat,now()) && kwrok::ed_address.text.len==0 && kwrok::select_tab(app,tid,now()),"park active mark");
    mount();
    // Switching tabs does not pump WebKit's asynchronous hit test. The
    // parked draft must survive the reply before its focus target appears.
    check(kwrok::design_waiting_hit(app.web_tabs[0].design) && kwrok::element_rect(tree,kwrok::design_button(0,60)).w==0 &&
        app.txt(app.web_tabs[0].design.draft.text)=="不要加入","pending click exposed or lost a parked draft");
    await_element("section");
    check(kwrok::ed_address.text.len==0 && app.txt(app.web_tabs[0].design.draft.text)=="不要加入",
        "DOM completion stole focus or replaced the parked note");
    design(kwrok::DESIGN_FOCUS);
    check(kwrok::ed_address.text=="不要加入" && app.txt(app.web_tabs[0].draft)=="one.html","note leaked into address draft");
    save_note("不要加入");
    design(kwrok::DESIGN_VIEWPORT);
    save_note("待删除");
    app.apps_panel_width=320;
    mount();
    let narrow=image_rect();
    check(narrow.w<=330 && app.web_tabs[0].design.notes[0].area==saved,"narrow pane changed mark");
    design(kwrok::DESIGN_QUEUE);
    design(kwrok::DESIGN_DELETE+2);
    design(kwrok::DESIGN_ALL);
    check(kwrok::design_selected(app.web_tabs[0].design)==0 &&
        !kwrok::ui_action(app,kwrok::design_button(0,kwrok::DESIGN_ATTACH),now()),"empty selection changed draft");
    design(kwrok::DESIGN_ALL);
    design(kwrok::DESIGN_TOGGLE+1);
    check(app.web_tabs[0].design.count==2 && kwrok::design_selected(app.web_tabs[0].design)==1,"queue choices");
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[esc],false,now()) &&
        app.web_tabs[0].design.active && !app.web_tabs[0].design.queue,"Escape closed more than the queue");
    mount();
    design(kwrok::DESIGN_EXIT);
    check(app.web_tabs[0].visible && !app.web_tabs[0].design.active && app.attachments.len==0 && kwrok::ed_composer.text=="保留草稿","exit was not local");
    kwrok::out_line("PASS native WebKit freeze, Metal pixels, 110% zoom, reverse drag, eight handles, IME, edit, delete and narrow queue");

    app.apps_panel_width=560;
    mount();
    check(kwrok::web_find_text(app.web_tabs[0],"LowerTarget",false),"scroll via native page search");
    for n in 0..80 { tick(); if n>28 && app.web_tabs[0].found==1 { break; } }
    let lower=capture(1);
    check(lower!=first,"fresh viewport did not follow scroll");
    check(kwrok::element_rect(tree,kwrok::design_button(0,kwrok::DESIGN_PICK)).w==0,"mark overlaid a new viewport");
    design(kwrok::DESIGN_EXIT);
    check(kwrok::web_navigate(app,0,"two.html",now()),"navigate");
    wait_page("Blue");
    let other=capture(2);
    design(kwrok::DESIGN_QUEUE);
    design(kwrok::DESIGN_PICK);
    check(kwrok::element_rect(tree,kwrok::design_asset(first)).w>100 && kwrok::ed_address.text=="对齐标题","review did not restore original image");
    design(kwrok::DESIGN_OPTIONS);
    design(kwrok::DESIGN_CANCEL);
    drag(0.1,0.2,0.25,0.39);
    save_note("按钮改为蓝色");
    let blue_area=app.web_tabs[0].design.notes[2].area;
    let disk=kwrok::serialize_state_json(app);
    check(!kwrok::str_contains_ci(disk,"对齐标题") && !kwrok::str_contains_ci(disk,"不要加入"),"annotation persisted");
    app.active_worktree_id=8;
    check(!kwrok::ui_action(app,kwrok::design_button(0,kwrok::DESIGN_ATTACH),now()) && app.attachments.len==0,"cross-tree handoff");
    app.active_worktree_id=7;
    // Fail the second image after queueing the first. The user's text,
    // queue choices and attachments must be unchanged on a rejected batch.
    app.file_serial=999998;
    design(kwrok::DESIGN_ATTACH);
    check(app.attachments.len==0 && kwrok::ed_composer.text=="保留草稿" && kwrok::current_web(app)==0 &&
        kwrok::design_selected(app.web_tabs[0].design)==2,"partial handoff on attachment failure");
    app.file_serial=0;
    app.web_tabs[0].probe.selector=app.put_txt("#other-selection");
    app.web_tabs[0].probe.html=app.put_txt("<p>unselected-private-content</p>");
    design(kwrok::DESIGN_ATTACH);
    check(app.composer_session==9 && app.focused_group==0 && app.active_editor_id!=kwrok::ED_COMPOSER && app.attachments.len==2,"handoff destination");
    let draft=kwrok::ed_composer.text[..];
    check(!kwrok::str_contains_ci(draft,"other-selection") && !kwrok::str_contains_ci(draft,"unselected-private-content") &&
        !kwrok::str_contains_ci(draft,"## Browser Context"),"unselected page data leaked into notes");
    check(kwrok::str_starts_with(draft,"保留草稿") && kwrok::str_contains_ci(draft,"对齐标题") && kwrok::str_contains_ci(draft,"按钮改为蓝色") &&
          kwrok::str_contains_ci(draft,"one.html") && kwrok::str_contains_ci(draft,"two.html") && kwrok::str_contains_ci(draft,"110%") &&
          !kwrok::str_contains_ci(draft,"不要加入") && !kwrok::str_contains_ci(draft,"待删除") && !kwrok::str_contains_ci(draft,root),"wrong notes or source data");
    for n in 0..600 {
        let _=kwrok::attachment_poll(app,images,now());
        if app.file_job.worker<0 { break; }
        tick();
    }
    check(app.attachments.len==2 && app.file_job.worker<0,"attachment worker rejected a crop");
    check_crop(app.web_tabs[0].design.frames[app.web_tabs[0].design.notes[0].frame],saved,0);
    check_crop(app.web_tabs[0].design.frames[app.web_tabs[0].design.notes[2].frame],blue_area,1);
    check(app.messages.len==0 && app.streams.len==0 && app.txt(app.sessions[1].draft)=="Untouched","sent content or changed other session");
    kwrok::release_web(app);
    let _=kwrok::web_drain(app,images);
    for serial in [abandoned,first,lower,other] {
        let texture=images.assets.get(kwrok::design_asset(serial));
        if texture { abort("design texture retained after closing tab"); }
    }
    kwrok::out_line("PASS scroll and navigation isolation, exact cropped PNG rows, selective local draft, no send, GPU retirement");
}
