namespace kwrok;
import kgpui;
import std;
import math;

let ATTACHMENT_CANVAS:i64=100000000;

fn attachment_size(n:i64) -> u8[>..] {
    if n<1024 { return str(n," B"); }
    if n<1048576 { return str((n+1023)/1024," KiB"); }
    let tenths=(n*10+524288)/1048576;
    str(tenths/10,".",tenths%10," MiB")
}
fn attachment_tile_width(f:Attachment,available:f32) -> f32 {
    min(max(40.0,available-24.0),if f.image { attachment_width(f.w,f.h) } else { 172.0 })
}
fn attachment_rows(app:AppState&,sid:i64,available:f32) -> i64 {
    var end:f32=0;
    var rows=0;
    for f in app.attachments {
        if f.sid!=sid || f.message>=0 { continue; }
        let w=attachment_tile_width(f,available);
        if rows==0 || end+w>available-24.0 { rows++; end=0; }
        end+=w+8;
    }
    rows
}
fn attachment_height(app:AppState&,sid:i64,available:f32,group:i64) -> f32 {
    let rows=attachment_rows(app,sid,available);
    if rows==0 { return 0; }
    let limit=clamp(app.plan.frames[group].h-TABBAR_H-178.0,71.0,200.0);
    min(limit,rows*72.0-1.0)
}
fn attachment_tile(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,f:Attachment,group:i64,width:f32) {
    let draft=f.message<0;
    let active=app.focused_group==group;
    let hover=draft && app.file_hover==f.token && active;
    let h:f32=if draft { 64 } else { 32 };
    let radius:f32=if draft { 10 } else { 4 };
    let ink=if th.dark { c_rgb(0x71aeff) } else { c_rgb(0x2362b5) };
    let name=app.txt(f.label);
    let show=if active { ATTACHMENT_ACTION+f.token } else { ACT_FOCUS_GROUP_BASE+group };
    let id=if active { ATTACHMENT_THUMB+f.token } else { uid() };
    var item=kgpui::div(id).relative().w(width).h(h).rounded(radius).flex_shrink_0()
        .flex_row().items_center().justify_center().bg(th.pill_bg).hover(th.pill_hover).pressed(th.pill_pressed);
    if f.ready { item=item.on_click(show); }
    let _=ui.container(parent,item,str(if f.ready { "Preview attachment: " } else { "Loading: " },name)) { u,box =>
        if !f.ready {
            let _=el_spinner(u,box,16,th.ink_muted);
        } else if f.image {
            let _=u.child(box,kgpui::div(ATTACHMENT_CANVAS+group*1000000+f.token).w(width).h(h).flex_shrink_0());
        } else if !draft || width<98 {
            let _=el_icon(u,box,ICON_FILE,17,ink);
        } else {
            let _=u.container(box,kgpui::div(uid()).w_full().min_w(0).items_center().flex_row().px(12).gap(9)) { a,row =>
                let _=el_icon(a,row,ICON_FILE,20,ink);
                let _=a.container(row,kgpui::div(uid()).flex_col().min_w(0).flex_1().gap(3)) { v,col =>
                    let _=el_text(v,col,name,13,th.ink_primary,500);
                    let _=el_nowrap(v,col,attachment_size(f.size),12,th.ink_muted);
                };
            };
        }
        if draft && active {
            // Keep the remove target keyboard- and AX-reachable AND subtly visible at rest like Grok Build.
            let pill_bg_col = if th.dark { c_rgb(0x3d3d3d) } else { c_rgb(0x4a4a4a) };
            let badge=kgpui::div(ATTACHMENT_BADGE+f.token).absolute().right(-5).top(-5).w(20).h(20)
                .flex_row().items_center().justify_center().rounded_full().opacity(if hover { 1.0 } else { 0.78 })
                .on_click(ATTACHMENT_REMOVE+f.token);
            let _=u.container(box,badge,str("Remove attachment: ",name)) { a,b =>
                let _=a.container(b,kgpui::div(uid()).absolute().left(-2).top(-2).w(24).h(24).rounded_full().bg(th.bg_composer)
                    .flex_row().items_center().justify_center()) { v,ring =>
                    let _=v.container(ring,kgpui::div(uid()).w(20).h(20).rounded_full()
                        .bg(if hover { th.danger_bg } else { pill_bg_col }).items_center().justify_center()) { z,inner =>
                        let _=el_icon(z,inner,ICON_CLOSE,10,c_rgb(0xffffff));
                    };
                };
            };
        }
    };
}
fn build_attachment_grid(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,group:i64,sid:i64,available:f32) {
    let id=ATTACHMENT_GRID+group;
    let h=attachment_height(app,sid,available,group);
    if h<=0 { return; }
    let _=ui.container(parent,kgpui::div(id).track_scroll(kgpui::scroll_handle(id)).w_full().min_w(0).flex_shrink_0()
        .h(h).flex_col().overflow_hidden()) { u,grid =>
        let _=u.container(grid,kgpui::div(uid()).w_full().flex_shrink_0().flex_row().flex_wrap().px(4).pt(5).pb(2).gap(8)) { v,row =>
            for f in app.attachments {
                if f.sid==sid && f.message<0 { attachment_tile(v,row,app,th,f,group,attachment_tile_width(f,available)); }
            }
        };
    };
}
fn sent_attachments(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,group:i64,sid:i64,message:i64) {
    let n=attachment_count(app,sid,message);
    if n<=0 { return; }
    let _=ui.container(parent,kgpui::div(uid()).flex_row().flex_wrap().min_w(0).pt(4).pb(2).gap(8).overflow_hidden().flex_shrink_0()) { u,row =>
        for f in app.attachments {
            if f.sid==sid && f.message==message { attachment_tile(u,row,app,th,f,group,32); }
        }
    };
}
fn paint_attachment(app:AppState&,scene:kgpui::Scene&,node:kgpui::Node) {
    let view=node.id==FILE_PREVIEW;
    let i=if view { attachment_current(app) } else { attachment_index(app,(node.id-ATTACHMENT_CANVAS)%1000000) };
    if i<0 { return; }
    let f=app.attachments[i];
    let box=node.bounds;
    let mask=kgpui::intersection(node.mask,box);
    if mask.w<=0 || mask.h<=0 || !f.ready || !f.image { return; }
    var dest=box;
    let mode=if view { 0 } else if f.message>=0 { 2 } else { 1 };
    if view {
        let scale=min(box.w/f.w,box.h/f.h)*attachment_zoom(app.file_view.zoom)/100.0;
        let w=f.w*scale; let h=f.h*scale;
        let x=max(0.0,(w-box.w)/2); let y=max(0.0,(h-box.h)/2);
        dest=kgpui::Rect {box.x+(box.w-w)/2+clamp(app.file_view.dx,-x,x),box.y+(box.h-h)/2+clamp(app.file_view.dy,-y,y),w,h};
    }
    scene.draw(mask,dest,kgpui::gray(255),kgpui::Paint.Asset {attachment_key(f.token,mode),1});
}
fn build_file_view(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let view=app.file_view;
    let p=view.motion.value;
    if !view.open && p<=0.001 { return; }
    let i=attachment_current(app);
    if i<0 { return; }
    let f=app.attachments[i];
    let zh=app.zh_locale;
    let wide=app.viewport_w>=620;
    let edge:f32=if wide { 32 } else { 12 };
    let w=min(if f.image { 980.0 } else { 720.0 },app.viewport_w-edge*2);
    let h=min(if f.image { 752.0 } else { 620.0 },app.viewport_h-edge*2);
    let total=attachment_count(app,f.sid,f.message);
    var pos=1;
    for j in i { if app.attachments[j].sid==f.sid && app.attachments[j].message==f.message { pos++; } }
    var overlay=kgpui::div(FILE_OVERLAY).absolute().top(0).left(0).size_full().flex_col().items_center().justify_center().opacity(p);
    if !view.menu { overlay=overlay.bg(th.scrim); }
    overlay.paint_only=!view.open;
    let _=ui.container(parent,overlay) { u,layer =>
        var dismiss=kgpui::div(FILE_DISMISS).absolute().left(0).top(0).size_full().on_click(ACT_FILE_CLOSE);
        dismiss.cursor=kgpui::CursorStyle.Arrow;
        let _=u.child(layer,dismiss,"","Dismiss attachment preview");
        if view.menu {
            let _=u.container(layer,kgpui::div(FILE_REMOVE_MENU).absolute().left(clamp(view.anchor.x,8.0,app.viewport_w-176))
                .top(clamp(view.anchor.y,8.0,app.viewport_h-48)).w(168).p(4).rounded(12).shadow_2xl().bg(th.popover).track_pointer()) { a,menu =>
                let _=a.container(menu,kgpui::div(uid()).w_full().h(32).px(8).gap(8).rounded(6).flex_row().items_center()
                    .hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_FILE_DISCARD),"Remove from preview") { b,row =>
                    let _=el_icon(b,row,ICON_TRASH,14,th.ink_secondary);
                    let _=el_nowrap(b,row,tr(zh,"移除","Remove"),13,th.ink_primary);
                };
            };
            return;
        }
        let panel=el_safe_shadow(kgpui::div(uid()).flex_col().w(w).h(h).min_h(0).rounded(18).bg(th.dialog_surface)
            .border_1().border_color(th.border_subtle), w, h, 8.0, 14.0, -3.0, 0.24)
            .centered_scale(if app.reduced_motion { 1.0 } else { 0.98 + 0.02 * p })
            .overflow_hidden().track_pointer().accessible(kgpui::Role.Dialog);
        let _=u.container(layer,panel,"Attachment preview") { v,card =>
            let _=v.container(card,kgpui::div(uid()).flex_row().w_full().h(52).px(14).gap(8).flex_shrink_0().items_center()
                .border_b_1().border_color(th.border_subtle)) { a,head =>
                let _=el_label_grow(a,head,app.txt(f.label),14,th.ink_primary,500);
                if wide {
                    if f.image { let _=el_nowrap(a,head,str(f.w," × ",f.h),12,th.ink_muted); }
                    let _=el_nowrap(a,head,attachment_size(if f.data.len>0 { f.data.len } else { f.size }),12,th.ink_muted);
                }
                if f.message<0 { let _=el_icon_btn(a,head,ICON_TRASH,th,ACT_FILE_DISCARD,false,28,14,"Remove from preview"); }
                let _=el_icon_btn(a,head,ICON_CLOSE,th,ACT_FILE_CLOSE,false,28,14,"Close attachment preview");
            };
            if f.image {
                var img_canvas=kgpui::div(FILE_PREVIEW).w_full().flex_1().min_h(0).track_pointer().overflow_hidden().bg(th.bg_canvas);
                if view.zoom>0 {
                    img_canvas.cursor=if view.dragging { kgpui::CursorStyle.ClosedHand } else { kgpui::CursorStyle.OpenHand };
                }
                let _=v.child(card,img_canvas);
            } else {
                let _=v.container(card,kgpui::div(FILE_SCROLL).track_scroll(kgpui::scroll_handle(FILE_SCROLL))
                    .flex_col().flex_1().w_full().min_w(0).min_h(0).overflow_hidden().bg(th.bg_canvas)) { a,sc =>
                    let _=a.container(sc,kgpui::div(uid()).flex_shrink_0().w_full().px(24).py(18)) { b,body =>
                        let _=el_text(b,body,f.data,14,th.ink_primary,400,false);
                    };
                };
            }
            if f.image || total>1 {
                let _=v.container(card,kgpui::div(uid()).flex_row().w_full().h(48).px(12).items_center().justify_center().gap(4).flex_shrink_0()
                    .border_t_1().border_color(th.border_subtle)) { a,row =>
                    if total>1 {
                        let prev=attachment_neighbor(app,i,-1);
                        let next=attachment_neighbor(app,i,1);
                        let _=el_icon_btn(a,row,ICON_ARROW_LEFT,th,if prev>=0 { ACT_FILE_PREV } else { 0 },false,28,14,"Previous attachment");
                        let _=el_nowrap(a,row,str(pos," / ",total),13,th.ink_secondary);
                        let _=el_icon_btn(a,row,ICON_ARROW_RIGHT,th,if next>=0 { ACT_FILE_NEXT } else { 0 },false,28,14,"Next attachment");
                    }
                    if f.image {
                        if total>1 { let _=a.child(row,kgpui::div(uid()).w(1).h(16).mx(6).bg(th.border)); }
                        let _=el_icon_btn(a,row,ICON_ZOOM_OUT,th,if view.zoom> -2 { ACT_FILE_MINUS } else { 0 },false,28,15,"Zoom out");
                        let zoom=str(attachment_zoom(view.zoom),"%");
                        let _=a.container(row,kgpui::div(uid()).w(42).h(24).items_center().justify_center().accessible(kgpui::Role.Status),str("Zoom: ",zoom)) { b,t =>
                            let _=el_nowrap(b,t,zoom,13,th.ink_primary);
                        };
                        let _=el_icon_btn(a,row,ICON_ZOOM_IN,th,if view.zoom<5 { ACT_FILE_ZOOM } else { 0 },false,28,15,"Zoom in");
                        let _=el_icon_btn(a,row,ICON_EXPAND_FILE,th,ACT_FILE_FIT,false,28,15,"Fit to window");
                    }
                };
            }
        };
    };
}
