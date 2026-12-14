import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import math;
import kwrok from "..";

// No window, listener discovery, or action execution. Pointer events stop
// after resolution to a Kwork action. Every entry below is synthetic.
fn check(ok:bool,why:const u8[:]) {
    if !ok { abort(why); }
}
fn mount(app:kwrok::AppState&,els:kgpui::Elements&,tree:kgpui::Tree&,state:kgpui::State&,scene:kgpui::Scene&) {
    let frame=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    let th=kwrok::active_theme(app.dark_mode);
    let eff=kwrok::EffectiveLayout {right_w:frame.w,..};
    kwrok::reset_frame_uids();
    kwrok::paint_clear();
    check(els.render_elements(tree,state,frame) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        kwrok::build_right_sidebar(u,root,app,th,eff);
        let _=u.measure_fonts(kwrok::live_book.ui_faces,14,2);
    },"mount inspector");
    check(els.paint_elements_with(tree,state,scene,2) { canvas,i,node =>
        kwrok::paint_custom_node(app,kwrok::live_book,th,canvas,node)
    },"paint inspector");
}
fn click(els:kgpui::Elements&,tree:kgpui::Tree&,id:i64,action:i64,x:f32,y:f32) {
    check(tree.hit_target(kgpui::Point {x,y})==id,"incorrect hit");
    check(tree.cursor_at(x,y)==kgpui::CursorStyle.PointingHand,"missing hand cursor");
    let index=tree.ids.get(id);
    guard index else { abort("missing target"); }
    let el=els.records[index].element;
    var st=kgpui::State {..};
    check(kgpui::dispatch(st,tree.targets,kgpui::Input {x:x,y:y,..})==0 && st.hover==id,"hover");
    let hover=el.element_fill(st).first.alpha;
    check(kgpui::dispatch(st,tree.targets,kgpui::Input {x:x,y:y,down:true,..})==0 &&
        st.capture==id && st.focus==id,"capture");
    check(hover>0 && el.element_fill(st).first.alpha>hover,"hover / down visual feedback");
    let released=kgpui::dispatch(st,tree.targets,kgpui::Input {x:x,y:y,up:true,..});
    check(st.capture==0 && released==id && els.element_action(tree,released)==action,"click binding");
    check(kgpui::dispatch(st,tree.targets,kgpui::Input {x:x,y:y,activate:true,..})==id &&
        st.keyboard && el.keyboard_border.active,"keyboard activation and focus ring");
}
fn controls(els:kgpui::Elements&,tree:kgpui::Tree&,w:f32) {
    let slots=[1,2,0,3];
    for i in 0..6 {
        let id=kwrok::INSPECTOR_TAB+i;
        let box=kwrok::element_rect(tree,id);
        let side=if i==5 { 24 } else { 28 };
        let cx=if i<4 { 22+i*32 } else { w-26 };
        let cy=if i==5 { 56.0 } else { (kwrok::TABBAR_H-1)/2 };
        check(box.w==side && box.h==side && box.x+side/2==cx && box.y+side/2==cy,"control geometry");
        let action=if i<4 { kwrok::ACT_RIGHT_TAB_BASE+slots[i] } else {
            if i==4 { kwrok::ACT_TOGGLE_RIGHT } else { kwrok::ACT_WEB_REFRESH_PORTS }
        };
        click(els,tree,id,action,cx,cy);
        click(els,tree,id,action,box.x+0.5,box.y+0.5);
        click(els,tree,id,action,box.x+side-0.5,box.y+side-0.5);
        if i<4 {
            check(tree.hit_target(kgpui::Point {box.x+30,cy})==0,"animated tab steals clicks in gap");
            let index=tree.ids.get(id);
            guard index else { abort("missing tab"); }
            let tab=els.records[index].element;
            check(tab.semantic_role==kgpui::Role.Tab && tab.aria.position==i+1 && tab.aria.set_size==4 &&
                tab.aria.selected==(if i==3 { 1 } else { 0 }),"tab accessibility selection");
        }
    }
}
fn rows(app:kwrok::AppState&,els:kgpui::Elements&,tree:kgpui::Tree&,scene:kgpui::Scene&) {
    for i in app.ports.len {
        let port=app.ports[i].port;
        let id=kwrok::INSPECTOR_PORT+port;
        let box=kwrok::element_rect(tree,id);
        check(box.x==6 && box.w==app.viewport_w-12 && box.y==72+32*i && box.h==32,"port row geometry");
        for x in [box.x+1,box.x+15,box.x+50,box.x+110,app.viewport_w-26,app.viewport_w-7] {
            click(els,tree,id,kwrok::ACT_WEB_PORT+port,x,box.y+16);
        }
        let p=app.ports[i];
        let proc=app.txt(p.process);
        let index=tree.ids.get(id);
        guard index else { abort("missing port"); }
        let desc=els.records[index].strings.description;
        let ax=els.bytes[desc.start..desc.end];
        check(kwrok::str_contains_ci(ax,str("localhost:",port)) &&
            (proc.len==0 || kwrok::str_contains_ci(ax,proc)) &&
            (p.pid==0 || kwrok::str_contains_ci(ax,str("PID ",p.pid))),"full AX description");
        let name=str(if app.zh_locale { "端口 " } else { "Port " },port);
        let pid=str(if proc.len>0 { "· PID " } else { "PID " },p.pid);
        var saw_port=false; var saw_proc=proc.len==0; var saw_pid=p.pid==0;
        var right:f32=38;
        for c in scene.commands {
            let r=c.rect;
            if r.y<box.y || r.y>=box.y+32 { continue; }
            match c.paint {
                Text t=>{
                    let text=scene.bytes[t.start..t.start+t.length];
                    var label=kgpui::LabelLayout {..};
                    let limit=if t.ellipsis { r.w*2 } else { -1.0 };
                    check(label.layout_weighted(kwrok::live_book.ui_faces,text,t.size*2,t.weight,limit),"shape inspector label");
                    let end=r.x+label.width/2;
                    check(r.x>=right && r.x>=c.clip.x && end<=c.clip.x+c.clip.w && end<=app.viewport_w-48,
                        "text overlapped or clipped");
                    check(r.y+r.h<=box.y+32 && r.y>=c.clip.y && r.y+r.h<=c.clip.y+c.clip.h,"text exceeds line");
                    right=end;
                    if kwrok::str_eq(text,name) { saw_port=!label.truncated && t.size==13 && t.weight==400; }
                    if kwrok::str_eq(text,pid) { saw_pid=!label.truncated && t.size==12 && t.weight==400; }
                    if kwrok::str_eq(text,proc) {
                        saw_proc=label.visible>0 && t.size==12 && t.weight==400;
                        if proc.len>30 { check(label.truncated,"long process lacks ellipsis"); }
                    }
                },
                _=>{},
            }
        }
        check(saw_port && saw_proc && saw_pid,"missing port, process or PID");
    }
    var held=kgpui::State {..};
    let _=kgpui::dispatch(held,tree.targets,kgpui::Input {x:42,y:88,down:true,..});
    check(held.capture!=0 && kgpui::dispatch(held,tree.targets,kgpui::Input {x:42,y:120,up:true,..})==0,
        "dragging between rows triggers a click");
}
fn check_marker(scene:kgpui::Scene&,slot:f32) {
    var found=false;
    for c in scene.commands {
        let r=c.rect;
        if r.y!=3.5 || r.w!=28 || r.h!=28 { continue; }
        match c.paint {
            Fill f=>{
                check(!found && abs(r.x-(8+slot*32))<0.01 && f.radius==6,"moving tab marker");
                found=true;
            },
            _=>{},
        }
    }
    check(found,"tab marker missing");
}
fn exercise(width:f32,zh:bool) {
    var app=kwrok::AppState {..};
    app.viewport_h=300;
    app.viewport_w=width;
    app.zh_locale=zh;
    app.dark_mode=zh;
    app.right_tab=kwrok::RightTab.Ports;
    kwrok::init_motion(app.motion,false,0,true,width);
    let target=kwrok::MotionTargets {right_open:true,right_target:width,right_tab_index:3,..};
    let _=kwrok::step_motion(app.motion,target,100);
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    var scene=kgpui::Scene {..};
    var state=kgpui::State {..};
    mount(app,els,tree,state,scene);
    controls(els,tree,width);
    check_marker(scene,app.motion.cur_right_tab_pos);
    var empty=false;
    for c in scene.commands {
        match c.paint {
            Text t=>{
                let text=scene.bytes[t.start..t.start+t.length];
                if kwrok::str_eq(text,if zh { "未检测到监听端口" } else { "No ports detected" }) {
                    empty=c.rect.x>=6 && c.rect.x+c.rect.w<=width-6;
                }
            },
            _=>{},
        }
    }
    check(empty,"empty state");
    kwrok::record_listener(app,"node",3000,1728);
    kwrok::record_listener(app,"service-name-that-will-never-fit-in-the-inspector",65535,99999);
    kwrok::record_listener(app,"开发服务器与工作区链接预览",55010,11223);
    kwrok::record_listener(app,"",8080,234);
    kwrok::record_listener(app,"python",5000,0);
    let _=kwrok::step_motion(app.motion,target,158);
    check(app.motion.cur_right_tab_pos>2 && app.motion.cur_right_tab_pos<3,"transition sample");
    mount(app,els,tree,state,scene);
    controls(els,tree,width);
    check_marker(scene,app.motion.cur_right_tab_pos);
    rows(app,els,tree,scene);
    app.reduced_motion=true;
    mount(app,els,tree,state,scene);
    check_marker(scene,3);
    controls(els,tree,width);
    app.reduced_motion=false;
    for i in 0..7 { kwrok::record_listener(app,"mock",9000+i,3100+i); }
    let _=kwrok::step_motion(app.motion,target,500);
    mount(app,els,tree,state,scene);
    controls(els,tree,width);
    check(tree.scroll_at(100,190,999),"scroll listener list");
    check(app.right_scroll.is_scrolled_to_end(tree),"scroll end");
    controls(els,tree,width);
    let last=app.ports[app.ports.len-1].port;
    let box=kwrok::element_rect(tree,kwrok::INSPECTOR_PORT+last);
    check(box.h==32 && box.y+32<=app.viewport_h,"last row clipped");
    click(els,tree,kwrok::INSPECTOR_PORT+last,kwrok::ACT_WEB_PORT+last,100,box.y+16);
}
fn main() {
    kwrok::load_system_fonts(kwrok::live_book);
    kwrok::live_font_scale=2;
    kwrok::live_dpr=2;
    check(kwrok::live_book.ui_faces.len>0,"missing UI fonts");
    for width in [270,296,340] {
        exercise(width,true);
        exercise(width,false);
    }
    write_stdout("PASS inspector 270 / 296 / 340, en + zh, tabs, ports, scrolling\n");
}
