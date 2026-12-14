namespace kwrok;
import kgpui;
import math;
import std;

let PAINT_GUTTER:i64=15;
let PAINT_PICTURE:i64=16;
let PICTURE_NODE:i64=71100000;

fn picture_node(g:i64,n:i64) -> i64 { PICTURE_NODE+g*100+n }
fn scrub_picture(app:AppState&,x:f32) {
    let i=app.review.drag_part;
    if i<0 || i>=app.parts.len || app.review.drag_width<=0 { return; }
    app.parts[i].fraction=clamp((x-app.drag_start_x)/app.review.drag_width,0.0,1.0);
}
fn start_picture_drag(app:AppState&,tree:kgpui::Tree&,x:f32,y:f32,clicks:i64) -> bool {
    if app.review.picture_mode==0 || app.create_modal_open || app.floating_terminal_open || app.review.options>=0 ||
       app.top_view!=TopView.Workspace || app.context_tab>=0 { return false; }
    for g in 0..PANE_LIMIT {
        for n in app.parts.len {
            let id=picture_node(g,n);
            let hit=element_rect(tree,id);
            if !app.parts[n].image || hit.w<=0 || hit.h<=0 || x<hit.x || x>hit.x+hit.w || y<hit.y || y>hit.y+hit.h { continue; }
            let box=review_bounds(tree,id);
            app.focused_group=g;
            app.pty_focused=false;
            app.review.drag_part=n;
            app.drag_start_x=box.x;
            app.review.drag_width=box.w;
            if clicks>=2 { app.parts[n].fraction=0.5; return true; }
            app.drag_target=DragTarget.Picture;
            scrub_picture(app,x);
            return true;
        }
    }
    false
}

fn photo_size(pic:Picture,zh:bool) -> u8[>..] {
    if pic.failed { return str(tr(zh,"无法预览","Unavailable")); }
    if pic.w==0 { return str("…"); }
    str(pic.w," × ",pic.h)
}

fn picture_canvas(ui:kgpui::Elements&,parent:i64,th:Theme,id:i64,n:i64,side:i64) {
    var element=kgpui::div(id).flex_1().min_w(0).h_full().min_h(0).overflow_hidden();
    if id>=PICTURE_NODE && id<PICTURE_NODE+PANE_LIMIT*100 {
        element=element.track_pointer();
        element.cursor=kgpui::CursorStyle.ResizeLeftRight;
    }
    let _=ui.child(parent,element);
    let _=paint_index.insert(id,paint_slots.len);
    paint_slots.push(PaintSlot {id,PAINT_PICTURE,n,side,0,0,th.bg_surface,th.ink_muted,0,0});
}

fn photo_preview(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,di:i64) {
    let doc=app.documents[di];
    let _=ui.container(parent,kgpui::div(uid()).flex_col().flex_1().min_h(0).min_w(0).w_full().bg(th.editor_surface)) { u,root =>
        let _=u.container(root,kgpui::div(uid()).flex_row().items_center().w_full().h(42).px(16).gap(12).border_b_1().border_color(th.border_subtle)) { v,head =>
            let _=el_label_grow(v,head,app.txt(doc.path),FS_SMALL,th.ink_secondary);
            let _=el_nowrap(v,head,photo_size(doc.photo,app.zh_locale),12,th.ink_muted);
        };
        let _=u.container(root,kgpui::div(uid()).flex_row().w_full().flex_1().min_h(0).p(20)) { v,body =>
            picture_canvas(v,body,th,uid(),di,3);
        };
    };
}
fn photo_modes(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,g:i64,w:f32) {
    let zh=app.zh_locale;
    let seg=uid();
    let labels=[tr(zh,"并排","Split"),tr(zh,"滑动","Swipe"),tr(zh,"叠加","Overlay")];
    let _=ui.container(parent,kgpui::div(seg).flex_row().items_center().w(min(w,if zh { 174.0 } else { 212.0 })).h(30).p(2)
        .rounded(9).bg(th.bg_elevated).border_1().border_color(th.border_subtle)) { u,tabs =>
        for mode in 0..3 {
            let on=app.review.picture_mode==mode;
            let _=u.container(tabs,kgpui::div(uid()).flex_row().items_center().justify_center().flex_1().h_full().rounded(6)
                .hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.Tab).aria_selected(on)
                .on_click(review_action(g,REVIEW_MODE,mode)),labels[mode]) { v,button =>
                let _=el_nowrap(v,button,labels[mode],12,if on { th.ink_primary } else { th.ink_muted },if on { 500 } else { 400 });
            };
        }
    };
    paint_reg_segment_pill(seg,3,app.motion.cur_picture_mode,6,th.bg_tab_active,th.border_subtle);
}
fn review_photo(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,w:f32,g:i64,n:i64) {
    let p=app.parts[n];
    let zh=app.zh_locale;
    let both=p.old.key>0 && p.fresh.key>0;
    let mode=if both && !p.old.failed && !p.fresh.failed { app.review.picture_mode } else { 0 };
    let narrow=w<470;
    let height=if app.review.all || app.parts.len>1 { clamp(w*0.41,185.0,348.0) } else { max(210.0,app.viewport_h-242.0) };
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).px(if narrow { 10 } else { 18 }).py(14).gap(12).flex_shrink_0()) { u,body =>
        if both && !p.old.failed && !p.fresh.failed {
            let _=u.container(body,kgpui::div(uid()).flex_row().items_center().w_full().justify_center().gap(10).h(32)) { v,row =>
                photo_modes(v,row,app,th,g,w-20);
            };
        }
        let _=u.container(body,kgpui::div(uid()).flex_row().w_full().min_w(0).h(height).gap(12).flex_shrink_0()) { v,canvas =>
            if mode==0 {
                if p.old.key>0 { picture_canvas(v,canvas,th,uid(),n,0); }
                if p.fresh.key>0 { picture_canvas(v,canvas,th,uid(),n,1); }
            } else {
                picture_canvas(v,canvas,th,if mode==1 { picture_node(g,n) } else { uid() },n,2);
            }
        };
        let _=u.container(body,kgpui::div(uid()).flex_row().items_center().justify_between().w_full().h(24).gap(6)) { v,row =>
            let before=if p.staged { "HEAD" } else { tr(zh,"暂存区","Index") };
            let after=if p.staged { tr(zh,"暂存区","Index") } else { tr(zh,"工作区","Working tree") };
            if p.old.key>0 { let _=el_nowrap(v,row,str(before,"   ",photo_size(p.old,zh)),11,th.ink_secondary); }
            if mode==2 && w>=480 { picture_canvas(v,row,th,picture_node(g,n),n,4); }
            else if mode==1 && w>=(if zh { 460 } else { 580 }) { let _=el_nowrap(v,row,tr(zh,"拖动比较 · 双击复位","Drag to compare · Double-click to reset"),11,th.ink_muted); }
            if p.fresh.key>0 { let _=el_nowrap(v,row,str(after,"   ",photo_size(p.fresh,zh)),11,th.ink_secondary); }
        };
        if mode==2 && w<480 {
            let _=u.container(body,kgpui::div(uid()).flex_row().h(24).w_full()) { v,row =>
                picture_canvas(v,row,th,picture_node(g,n),n,4);
            };
        }
    };
}

fn draw_photo(scene:kgpui::Scene&,mask:kgpui::Rect,box:kgpui::Rect,pic:Picture,scale:f32,alpha:f32) {
    if mask.w<=0 || mask.h<=0 || alpha<=0 { return; }
    let w=pic.w*scale;
    let h=pic.h*scale;
    scene.draw(mask,kgpui::Rect {box.x+(box.w-w)/2,box.y+(box.h-h)/2,w,h},kgpui::gray(255),kgpui::Paint.Asset {pic.key,1});
    scene.commands[scene.commands.len-1].opacity=alpha;
}

fn paint_picture(app:AppState&,th:Theme,scene:kgpui::Scene&,mask:kgpui::Rect,box:kgpui::Rect,slot:PaintSlot) {
    let side=slot.b;
    let n=slot.a;
    var old=Picture { .. };
    var fresh=Picture { .. };
    var t:f32=0.5;
    if side==3 { fresh=app.documents[n].photo; }
    else {
        let part=app.parts[n];
        t=part.fraction;
        if side!=1 { old=part.old; }
        if side!=0 { fresh=part.fresh; }
    }
    let x=box.x+t*box.w;
    let y=box.y+box.h/2;
    if side==4 {
        scene.draw(mask,kgpui::Rect {box.x,y-1.5,box.w,3},th.border.ink,kgpui::Paint.Fill {1.5});
        scene.commands[scene.commands.len-1].opacity=th.border.alpha;
        scene.draw(mask,kgpui::Rect {box.x,y-1.5,box.w*t,3},th.ink_primary.ink,kgpui::Paint.Fill {1.5});
        let cx=clamp(x,box.x+7,box.x+box.w-7);
        scene.draw(mask,kgpui::Rect {cx-7,y-7,14,14},th.ink_primary.ink,kgpui::Paint.Ellipse);
        return;
    }
    scene.draw(mask,box,th.bg_surface.ink,kgpui::Paint.Fill {9});
    if old.failed || fresh.failed || old.key>0 && old.w==0 || fresh.key>0 && fresh.w==0 {
        let msg=if old.failed || fresh.failed { tr(app.zh_locale,"图片无法读取或过大","Unavailable or too large") } else { tr(app.zh_locale,"正在载入图片…","Loading image…") };
        scene.label(mask,box,th.ink_muted.ink,msg,12);
        return;
    }
    let w=max(1,max(old.w,fresh.w));
    let h=max(1,max(old.h,fresh.h));
    let scale=max(0.001,min(1.0,min((box.w-24)/w,(box.h-24)/h)));
    let area=kgpui::Rect {box.x+(box.w-w*scale)/2,box.y+(box.h-h*scale)/2,w*scale,h*scale};
    let clip=kgpui::intersection(mask,area);
    let tint=lerp_rgba(th.bg_surface,th.ink_primary,0.065);
    for r in 0..(area.h/16) as! i64+1 {
        let top=area.y+r*16;
        if top>clip.y+clip.h || top+16<clip.y { continue; }
        for c in 0..(area.w/32) as! i64+1 {
            scene.draw(clip,kgpui::Rect {area.x+c*32+(r%2)*16,top,16,16},tint.ink,kgpui::Paint.Fill {0});
        }
    }
    let swipe=side==2 && app.review.picture_mode==1;
    if old.w>0 {
        let left=if swipe { kgpui::intersection(mask,kgpui::Rect {box.x,box.y,box.w*t,box.h}) } else { mask };
        draw_photo(scene,left,box,old,scale,1);
    }
    if fresh.w>0 {
        let right=if swipe { kgpui::intersection(mask,kgpui::Rect {x,box.y,box.w*(1-t),box.h}) } else { mask };
        draw_photo(scene,right,box,fresh,scale,if side==2 && !swipe { t } else { 1.0 });
    }
    scene.draw(mask,box,th.border_subtle.ink,kgpui::Paint.Stroke {9,1});
    scene.commands[scene.commands.len-1].opacity=th.border_subtle.alpha;
    if swipe {
        let cx=clamp(x,box.x+14,box.x+box.w-14);
        scene.draw(mask,kgpui::Rect {x-2,box.y,4,box.h},kgpui::rgb(0x333333).ink,kgpui::Paint.Fill {0});
        scene.draw(mask,kgpui::Rect {x-1,box.y,2,box.h},kgpui::gray(255),kgpui::Paint.Fill {0});
        scene.draw(mask,kgpui::Rect {cx-14,y-14,28,28},kgpui::gray(255),kgpui::Paint.Ellipse);
        scene.draw(mask,kgpui::Rect {cx-14,y-14,28,28},th.border.ink,kgpui::Paint.Stroke {14,1});
        scene.commands[scene.commands.len-1].opacity=th.border.alpha;
        scene.label(mask,kgpui::Rect {cx-14,y-14,28,28},kgpui::gray(40),"↔",16);
    }
}
