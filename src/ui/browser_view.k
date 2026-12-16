namespace kwrok;
import kgpui;
import math;
import std;

let WEB_HISTORY_POPUP:i64=75300207;

fn web_history_rows(ui:kgpui::Elements&, parent:i64, app:AppState&, th:Theme, group:i64, q:const u8[:], limit:i64) {
    var count=0;
    var j=app.web_history.len;
    while j>0 && count<limit {
        j--;
        let link=app.web_history[j];
        let url=app.txt(link.url);
        let title=app.txt(link.title);
        if link.owner!=app.active_worktree_id || str_eq(url,q) || pick_score(q,url,title)<0 { continue; }
        if count==0 {
            let _=ui.child(parent,kgpui::div(uid()).w_full().px(8).h(30).text_size(14).line_height(20)
                .text_color(th.ink_muted).font_weight(500),tr(app.zh_locale,"最近","Recent"));
        }
        let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().h(32).px(8).gap(10).rounded(8)
            .hover(th.bg_hover).pressed(th.bg_active).on_click(web_button(group,WEB_HISTORY+j)),url) { u,row =>
            let _=el_icon(u,row,ICON_BROWSER,14,th.ink_primary);
            let titled=title.len>0 && title!=url;
            if titled {
                let _=u.child(row,kgpui::div(uid()).max_w(220).min_w(0).text_size(14).line_height(20)
                    .text_color(th.ink_primary).font_weight(418).whitespace_nowrap().truncate(),title);
            }
            let visible=if str_starts_with(url,"https://") { url[8..] } else if str_starts_with(url,"http://") { url[7..] } else { url };
            let _=el_label_grow(u,row,visible,14,if titled { th.ink_muted } else { th.ink_primary });
        };
        count++;
    }
}

fn design_progress(m:MenuMotion,show:bool,reduced:bool) -> f32 {
    if reduced || m.opened!=show { return if show { 1 } else { 0 }; }
    m.value
}
fn design_toolbar_color(th:Theme,d:WebDesign,reduced:bool) -> kgpui::Rgba {
    let normal=if th.dark { c_rgb(0x191919) } else { th.bg_app_canvas };
    let active=if th.dark { c_rgb(0x1b2c39) } else { c_rgb(0xe8f4ff) };
    lerp_rgba(normal,active,design_progress(d.motion.mode,d.active,reduced))
}
fn design_outline(ui:kgpui::Elements&,parent:i64,g:i64,d:WebDesign,reduced:bool) {
    let opacity=design_progress(d.motion.mode,d.active,reduced);
    if !d.active && opacity<=0 { return; }
    // On exit WebKit takes focus immediately. Only the tint fades out.
    var outline=kgpui::div(design_button(g,61)).absolute().top(0).left(0).size_full()
        .border_2().border_color(c_rgb(0x3a96dd)).rounded(7).rounded_br(16).opacity(opacity);
    outline.paint_only=!d.active;
    let _=ui.child(parent,outline);
}

fn design_toolbar(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,p:WebTab,g:i64,width:f32) {
    let d=p.design;
    let zh=app.zh_locale;
    let blue=if th.dark { c_rgb(0x3a96dd) } else { c_rgb(0x1478bd) };
    let bar=kgpui::div(WEB_TOOLBAR).flex_row().items_center().gap(4).pl(8).pr(12).w_full().h(46).flex_shrink_0()
        .overflow_hidden().bg(design_toolbar_color(th,d,app.reduced_motion))
        .border_b_1().border_color(blue.with_alpha(0.22)).accessible(kgpui::Role.Toolbar);
    let _=ui.container(parent,bar,"Design Mode") { u,row =>
        let _=u.container(row,kgpui::div(uid()).size(26).flex_shrink_0().flex_row().items_center().justify_center()
            .rounded(6).hover(th.bg_hover).pressed(th.bg_active).on_click(design_button(g,DESIGN_EXIT)),"Exit Design Mode") { v,x =>
            let _=el_icon(v,x,ICON_CLOSE,14,blue);
        };
        let help=if d.request>0 { tr(zh,"正在截取…","Capturing…") }
            else if d.resume_until>0 { tr(zh,"正在等待网页加载…","Waiting for the page…") }
            else if d.interact { tr(zh,"松开空格键继续批注","Release Space to annotate") }
            else if d.queue { tr(zh,"勾选要加入的批注","Choose notes") }
            else if width<425 { tr(zh,"点击或拖动以选择","Click or drag to select") }
            else { tr(zh,"点击或拖动以选择 · 按住空格键以使用页面 · 按↑↓调整","Click or drag to select · Hold Space to use the page · ↑↓ to adjust") };
        let _=el_label_grow(u,row,help,14,blue,500);
        if d.count>0 && !d.editing && !d.interact {
            let n=design_selected(d);
            let _=el_pill_btn(u,row,str(d.count),ICON_CHEVRON_DOWN,th,design_button(g,DESIGN_QUEUE),false,d.queue,26,"Design notes");
            if !d.queue && d.latest>=0 && d.request==0 && d.count<DESIGN_LIMIT {
                let _=el_icon_btn(u,row,ICON_EXPAND_FILE,th,design_button(g,DESIGN_VIEWPORT),false,26,14,"Annotate full viewport");
            }
            let _=el_icon_btn(u,row,ICON_MSG_SQUARE,th,if n>0 { design_button(g,DESIGN_ATTACH) } else { 0 },
                false,26,15,"Add selected notes and crops to chat draft");
        }
        if width>=360 {
            let _=u.child(row,kgpui::div(uid()).w(1).h(28).ml(2.5).mr(1.5).bg(th.border_subtle).flex_shrink_0());
            let _=el_icon_btn(u,row,ICON_MOBILE,th,web_button(g,WEB_RESPONSIVE),p.responsive.active,28,14.5,"Responsive design mode",WEB_RESPONSIVE_BTN);
            let _=el_icon_btn(u,row,ICON_WEB_CONSOLE,th,web_button(g,WEB_CONSOLE),p.console_open,28,15,
                if p.console_open { "Hide console" } else { "Show console" },WEB_CONSOLE_BTN);
        }
        let _=el_icon_btn(u,row,ICON_MORE_H,th,web_button(g,WEB_MORE),false,28,14,"Browser options",WEB_MORE_BTN);
    };
}

fn design_floating_editor(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,p:WebTab,g:i64,image:kgpui::Rect,w:f32,h:f32) {
    let d=p.design;
    let a=d.draft.area;
    let zh=app.zh_locale;
    let bound=app.web_editing==p.tab && app.focused_group==g;
    let hint=tr(zh,"描述更改","Describe changes");
    let text=if bound { ed_address.text[..] } else { app.txt(d.draft.text) };
    let tag=if d.draft.tag.len>0 { app.txt(d.draft.tag) } else { tr(zh,"区域","Area") };
    // Anchor to the selected pixels but allow the card to extend into the
    // empty margins around a narrow phone or a short landscape capture.
    let bounds=if image.w>=332 && image.h>=100 { image } else { kgpui::Rect {0,0,w,h} };
    let width=min(320.0,max(1.0,bounds.w-12));
    let x=clamp(image.x+(a.x+a.w)*image.w-width,bounds.x+6,max(bounds.x+6,bounds.x+bounds.w-width-6));
    let above=image.y+a.y*image.h-59;
    let below=image.y+(a.y+a.h)*image.h+12;
    let y=clamp(if above>=bounds.y+5 { above } else { below },bounds.y+5,max(bounds.y+5,bounds.y+bounds.h-47));
    let bg=if th.dark { c_rgb(0x1d1d1d) } else { th.popover };
    let reveal=design_progress(d.motion.editor,true,app.reduced_motion);
    let card=kgpui::div(design_button(g,60)).absolute().left(x).top(y).w(width).h(42)
        .opacity(reveal).centered_scale(0.98+0.02*reveal)
        .flex_row().items_center().pl(13).pr(6).rounded(14).bg(bg).outline(c_rgba(0x3a96dd,0.35),1).track_pointer();
    let _=ui.container(parent,el_safe_shadow(card,width,42,5,12,-2,0.24),"Design note editor") { u,row =>
        let _=u.container(row,kgpui::div(uid()).h(20).px(8).max_w(if width<230 { 48 } else { 82 }).flex_row().items_center().rounded(4)
            .bg(if th.dark { c_rgb(0x272f39) } else { c_rgb(0xe7f2ff) })) { v,badge =>
            let _=el_text(v,badge,tag,13,if th.dark { c_rgb(0x73b4ff) } else { c_rgb(0x0961ab) });
        };
        let _=u.container(row,kgpui::div(uid()).flex_1().min_w(0).ml(-4).overflow_hidden()) { v,field =>
            if bound {
                let input=el_editor_box(v,field,ED_ADDRESS,app,th,hint,32,15,rgba(0,0,0,0),false);
                let _=v.aria_label(input,"Design note");
            } else {
                let _=v.container(field,kgpui::div(uid()).flex_row().items_center().w_full().h(32).px(10)
                    .on_click(design_button(g,DESIGN_FOCUS)),"Edit design note") { z,input =>
                    let _=el_label_grow(z,input,if text.len>0 { text } else { hint },14,th.ink_secondary);
                };
            }
        };
        if trim_slice(text).len>0 && (!bound || !ed_address.composing) {
            let _=el_icon_btn(u,row,ICON_CHECK,th,design_button(g,DESIGN_SAVE),false,25,15,"Save design note");
        }
        let _=el_icon_btn(u,row,ICON_WEB_ADJUST,th,design_button(g,DESIGN_OPTIONS),d.options,28,13,"Adjust selection");
    };
    if !d.options { return; }
    let top=if y+88<=h { y+46 } else { max(2.0,y-46) };
    let compact=width<220;
    let more=design_progress(d.motion.options,true,app.reduced_motion);
    let panel=kgpui::div(uid()).opacity(more).centered_scale(0.98+0.02*more).absolute().left(x).top(top).w(width).h(40).px(if compact { 3 } else { 8 }).flex_row().gap(if compact { 1 } else { 5 })
        .items_center().rounded(11).bg(bg).outline(th.border,1).shadow_sm().track_pointer();
    let _=ui.container(parent,panel,"Selection options") { u,row =>
        let live=d.draft.frame==d.latest && p.view!=0 && !p.loading && !p.pending && !p.failed;
        let manual=d.draft.tag.len==0;
        let higher=if manual { a.y>0 } else { live && d.depth<15 };
        let lower=if manual { a.y+a.h<1 } else { live && d.depth>0 };
        let _=el_icon_btn(u,row,ICON_ARROW_UP,th,if higher { design_button(g,DESIGN_PARENT) } else { 0 },false,25,14,"Adjust selection up");
        let _=el_icon_btn(u,row,ICON_ARROW_DOWN,th,if lower { design_button(g,DESIGN_CHILD) } else { 0 },false,25,14,"Adjust selection down");
        if a.w<1 || a.h<1 {
            let _=el_icon_btn(u,row,ICON_EXPAND_FILE,th,design_button(g,DESIGN_VIEWPORT),false,25,14,"Annotate full viewport");
        }
        if compact { let _=u.child(row,kgpui::div(uid()).flex_1().min_w(0)); }
        else {
            let crop=design_crop(d.frames[d.draft.frame],a);
            let _=el_label_grow(u,row,str(crop.w,"×",crop.h),12,th.ink_secondary);
        }
        if d.edit_index>=0 {
            let _=el_icon_btn(u,row,ICON_TRASH,th,design_button(g,DESIGN_DELETE+d.edit_index),false,24,13,"Delete design note");
        }
        let _=el_pill_btn(u,row,tr(zh,"取消","Cancel"),0,th,design_button(g,DESIGN_CANCEL),false,false,26,"Cancel design note");
    };
}

fn design_queue(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,d:WebDesign,g:i64,w:f32,h:f32) {
    let reveal=design_progress(d.motion.queue,true,app.reduced_motion);
    let _=ui.child(parent,kgpui::div(uid()).absolute().top(0).left(0).size_full().opacity(reveal).bg(c_rgba(0x0f1720,0.15))
        .on_click(design_button(g,DESIGN_QUEUE),false),"","Close design notes");
    let height=max(48.0,min(42.0+40*d.count,h-10));
    let card_w=min(300.0,w-12);
    let card=el_safe_shadow(kgpui::div(uid()).absolute().right(6).top(5).flex_col().w(card_w).h(height).p(5)
        .opacity(reveal).centered_scale(0.98+0.02*reveal)
        .rounded(12).bg(th.popover).outline(th.border,1), card_w, height, 10.0, 15.0, -3.0, 0.16).track_pointer().accessible(kgpui::Role.List);
    let zh=app.zh_locale;
    let _=ui.container(parent,card,"Design note queue") { u,box =>
        let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().px(5).h(32).flex_shrink_0()) { v,header =>
            let _=el_label_grow(v,header,str(tr(zh,"批注队列 · ","Notes · "),d.count),FS_SMALL,th.ink_primary,600);
            let all=design_selected(d)==d.count;
            let _=el_pill_btn(v,header,if all { tr(zh,"取消全选","Deselect all") } else { tr(zh,"全选","Select all") },0,
                th,design_button(g,DESIGN_ALL),false,false,24,"Toggle all design notes");
        };
        let list=kgpui::div(design_button(g,45)).track_scroll().flex_col().w_full().flex_1().min_h(0).overflow_hidden();
        let _=u.container(box,list) { v,rows =>
            for j in d.count {
                let n=d.notes[j];
                let f=d.frames[n.frame];
                let c=design_crop(f,n.area);
                let _=v.container(rows,kgpui::div(uid()).flex_row().items_center().gap(5).px(4).w_full().h(40).flex_shrink_0()
                    .rounded(7).hover(th.bg_hover)) { z,row =>
                    let check=kgpui::div(uid()).flex_row().items_center().justify_center().size(22).flex_shrink_0().rounded(6)
                        .bg(if n.selected { c_rgb(0x2178bd) } else { th.bg_composer }).outline(th.border,1)
                        .accessible(kgpui::Role.CheckBox,if n.selected { 1 } else { 0 }).on_click(design_button(g,DESIGN_TOGGLE+j));
                    let _=z.container(row,check,str("Include design note #",n.number)) { a,btn =>
                        if n.selected { let _=el_icon(a,btn,ICON_CHECK,13,c_rgb(0xffffff)); }
                    };
                    let _=z.container(row,kgpui::div(uid()).flex_col().justify_center().min_w(0).flex_1().h(38)
                        .on_click(design_button(g,DESIGN_PICK+j)),str("Edit design note #",n.number,": ",app.txt(n.text))) { a,details =>
                        let _=el_text(a,details,str("#",n.number,"  ",app.txt(n.text)),FS_SMALL,th.ink_primary,500);
                        let earlier=if n.frame!=d.latest { tr(zh,"原快照 · ","Earlier · ") } else { "" };
                        let _=el_text(a,details,str(earlier,c.w,"×",c.h," · ",f.zoom,"% · ",design_location(app,f)),FS_XS,th.ink_muted);
                    };
                    let _=el_icon_btn(z,row,ICON_TRASH,th,design_button(g,DESIGN_DELETE+j),false,24,13,str("Delete design note #",n.number));
                };
            }
        };
    };
}

fn design_selection(ui:kgpui::Elements&,parent:i64,app:AppState&,g:i64,d:WebDesign,w:f32,h:f32) {
    let hovering=design_show_hover(d);
    let reveal=design_progress(d.motion.selection,true,app.reduced_motion || d.drag.mode!=0);
    let drawing=d.drag.mode==DESIGN_DRAW && !hovering;
    let a=if hovering { d.hover } else { d.draft.area };
    let x=a.x*w; let y=a.y*h; let sw=a.w*w; let sh=a.h*h;
    if sw<1 || sh<1 { return; }
    let blue=c_rgb(0x3a96dd);
    var frame=kgpui::div(design_button(g,50)).absolute().left(x).top(y).w(sw).h(sh).track_pointer()
        .opacity(reveal).bg(blue.with_alpha(0.10)).outline(blue,2,if drawing { kgpui::BorderStyle.Dashed } else { kgpui::BorderStyle.Solid });
    frame.cursor=if hovering || d.drag.mode==DESIGN_DRAW { kgpui::CursorStyle.Crosshair } else { kgpui::CursorStyle.Move };
    let _=ui.child(parent,frame);
    if d.drag.mode!=0 && !hovering { return; }
    let desc=if hovering { d.caption } else { d.draft.detail };
    if desc.len>0 {
        let _=ui.container(parent,kgpui::div(uid()).absolute().right(max(0.0,w-x-sw)).top(max(0.0,y-23))
            .opacity(reveal).h(20).px(7).max_w(min(w,195.0)).flex_row().items_center().rounded(5).bg(c_rgb(0x2d6d9b))) { v,pill =>
            let _=el_text(v,pill,app.txt(desc),11,c_rgb(0xd6e9fb),600);
        };
        return;
    }
    if hovering { return; }
    for j in 0..9 {
        if j==4 { continue; }
        let left=clamp(x+sw*(j%3)/2-3,0.0,w-6);
        let top=clamp(y+sh*(j/3)/2-3,0.0,h-6);
        var handle=kgpui::div(design_button(g,51+j)).absolute().left(left).top(top).size(6).rounded(2)
            .opacity(reveal).bg(c_rgb(0xffffff)).outline(blue,1).track_pointer();
        handle.cursor=if j%3==1 { kgpui::CursorStyle.ResizeUpDown } else if j/3==1 { kgpui::CursorStyle.ResizeLeftRight }
            else if j==0 || j==8 { kgpui::CursorStyle.ResizeUpLeftDownRight } else { kgpui::CursorStyle.ResizeUpRightDownLeft };
        let _=ui.child(parent,handle);
    }
}

fn design_fit_image(f:DesignFrame,room:kgpui::Rect) -> kgpui::Rect {
    let scale=min(room.w/f.w,room.h/f.h);
    let w=f.w*scale; let h=f.h*scale;
    kgpui::Rect {room.x+(room.w-w)/2,room.y+(room.h-h)/2,w,h}
}
fn design_image(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,page:WebTab,g:i64,w:f32,h:f32) {
    let d=page.design;
    let k=design_frame(d);
    let f=d.frames[k];
    let id=design_asset(f.serial);
    var frame=kgpui::div(id).relative().w(w).h(h).flex_shrink_0().overflow_hidden().track_pointer().accessible(kgpui::Role.Image);
    frame.cursor=kgpui::CursorStyle.Crosshair;
    let _=paint_index.insert(id,paint_slots.len);
    paint_slots.push(PaintSlot {node_id:id,kind:PAINT_WEB,a:f.serial,..});
    let _=ui.container(parent,frame,"Frozen viewport: click or drag to annotate") { u,surface =>
        if !d.queue && (d.editing || d.drag.mode!=0 || d.hover.w>0) { design_selection(u,surface,app,g,d,w,h); }
        if !d.editing && d.drag.mode==0 && !d.queue {
            for j in d.count {
                let n=d.notes[j];
                if n.frame!=k { continue; }
                let a=n.area;
                let blue=if n.selected { c_rgb(0x2178bd) } else { c_rgb(0x626e7a) };
                let _=u.child(surface,kgpui::div(uid()).absolute().left(a.x*w).top(a.y*h).w(a.w*w).h(a.h*h)
                    .outline(blue,1.5).bg(blue.with_alpha(0.06)));
                let right=(a.x+a.w)*w;
                let x=clamp(if right+26<w { right+3 } else { a.x*w-25 },0.0,max(0.0,w-22));
                let y=clamp(a.y*h-11,0.0,max(0.0,h-22));
                let pick=design_button(g,DESIGN_PICK+j);
                let pin=kgpui::div(pick).absolute().left(x).top(y).size(22).rounded(11).rounded_bl(2).outline(c_rgb(0xffffff),1.5)
                    .flex_row().items_center().justify_center().bg(blue).hover(c_rgb(0x17619c)).shadow_sm().on_click(pick);
                let _=u.container(surface,pin,str("Design note #",n.number,": ",app.txt(n.text))) { v,mark =>
                    let _=el_nowrap(v,mark,str(n.number),12,c_rgb(0xffffff),600);
                };
            }
        }
    };
}

// Keep the live page and its latest capture in the same viewport. The
// annotation toolbar replaces the browser toolbar, not the device or console.
fn web_design_viewport(page:WebTab,room:f32,height:f32) -> kgpui::Rect {
    if page.responsive.active {
        let r=web_responsive_layout(page,room,max(1.0,height-44));
        return kgpui::Rect {r.x,44+r.y,r.w,r.h};
    }
    let preset=page.viewport_preset;
    let w=if preset>0 && preset<room-8 { preset as f32 } else { room };
    kgpui::Rect {(room-w)/2,0,w,height}
}

fn build_web_design(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,page:WebTab,g:i64,w:f32,room:f32,height:f32) {
    let d=page.design;
    let k=design_frame(d);
    let h=max(1.0,app.viewport_h-apps_header_height(w,apps_tab_count(app))-46);
    let body=kgpui::div(uid()).relative().flex_col().flex_1().w_full().h_full().min_h(0).min_w(0).overflow_hidden().bg(th.bg_canvas);
    let _=ui.container(parent,body) { u,box =>
        design_toolbar(u,box,app,th,page,g,w);
        let stage=kgpui::div(uid()).relative().flex_col().flex_1().w_full().min_h(0).min_w(0)
            .items_center().justify_center().overflow_hidden().bg(th.editor_surface);
        let _=u.container(box,stage) { v,area =>
            let viewport=web_design_viewport(page,room,height);
            let slot=kgpui::div(WEB_NODE+page.tab).absolute().left(viewport.x).top(viewport.y)
                .w(viewport.w).h(viewport.h).flex_col().items_center().justify_center();
            if d.interact { let _=v.child(area,slot); }
            else if k>=0 && d.frames[k].rgba.len>0 {
                // Very small previews and older notes need the whole canvas
                // for a readable editor. Keep their original aspect ratio.
                let in_slot=k==d.latest && viewport.w>=180 && viewport.h>=100 &&
                    (page.responsive.active || page.console_open || page.viewport_preset>0);
                let bounds=if in_slot { viewport } else { kgpui::Rect {2,2,max(1.0,w-4),max(1.0,h-4)} };
                let image=design_fit_image(d.frames[k],bounds);
                if in_slot {
                    let _=v.container(area,slot) { z,frame =>
                        design_image(z,frame,app,th,page,g,image.w,image.h);
                    };
                } else { design_image(v,area,app,th,page,g,image.w,image.h); }
                if d.editing && d.drag.mode==0 && !design_waiting_hit(d) {
                    design_floating_editor(v,area,app,th,page,g,image,w,h);
                }
            }
            else if d.request>0 {
                let _=v.child(area,slot);
                let _=el_spinner(v,area,18,th.codex_accent);
            }
            else if d.cache_full { let _=el_text(v,area,tr(app.zh_locale,"快照缓存已满，请先删除旧批注","Snapshot cache full. Remove older notes."),FS_SMALL,th.ink_secondary); }
            else { let _=el_text(v,area,tr(app.zh_locale,"快照不可用，请退出后重试","Snapshot unavailable. Exit and retry."),FS_SMALL,th.ink_secondary); }
            if d.queue { design_queue(v,area,app,th,d,g,w,h); }
        };
        design_outline(u,box,g,d,app.reduced_motion);
    };
}

fn build_web_pane(ui:kgpui::Elements&, parent:i64, app:AppState&, th:Theme, tab:TabItem, width:f32) {
    let i=web_index(app,tab.id);
    if i<0 { return; }
    let stacked=width<580;
    let console=app.web_tabs[i].console_open;
    let console_w=web_console_width(width,app.web_tabs[i].console_width);
    let room=if console && !stacked { max(1.0,width-console_w-1) } else { width };
    let content_h=app.viewport_h-apps_header_height(width,apps_tab_count(app))-46-
        (if app.web_find==tab.id { 40 } else { 0 })-(if console && stacked { 160 } else { 0 });
    let height=max(1.0,content_h-44);
    web_responsive_prepare(app,i,room,height);
    let page=app.web_tabs[i];
    let g=app.focused_group;
    let zh=app.zh_locale;
    if page.design.active { build_web_design(ui,parent,app,th,page,g,width,room,max(1.0,content_h)); return; }
    let editing=app.web_editing==tab.id && app.focused_group==g;
    let placeholder=tr(zh,"搜索或输入 URL","Search or enter URL");
    let field_bg=if th.dark { c_rgb(0x2b2b2b) } else { th.bg_composer };
    let root=kgpui::div(uid()).relative().flex_col().flex_1().w_full().h_full().min_h(0).min_w(0).overflow_hidden().bg(th.bg_canvas);
    let _=ui.container(parent,root) { u, body =>
        let _=u.container(body,kgpui::div(WEB_TOOLBAR).flex_row().items_center().w_full().h(46).pt(1).bg(design_toolbar_color(th,page.design,app.reduced_motion)).pl(8).pr(12).gap(4).flex_shrink_0().border_b_1().border_color(th.border_subtle)) { v, bar =>
            let _=el_icon_btn(v,bar,ICON_ARROW_LEFT,th,if page.back { web_button(g,WEB_BACK) } else { 0 },false,28,14,"Back");
            let _=el_icon_btn(v,bar,ICON_ARROW_RIGHT,th,if page.forward { web_button(g,WEB_FORWARD) } else { 0 },false,28,14,"Forward");
            let _=el_icon_btn(v,bar,if page.loading { ICON_CLOSE } else { ICON_REFRESH },th,
                if page.url.len>0 { web_button(g,if page.loading { WEB_STOP } else { WEB_RELOAD }) } else { 0 },false,28,14.5,
                if page.loading { "Stop loading" } else { "Reload" });
            let _=v.container(bar,kgpui::div(uid()).flex_row().items_center().flex_1().min_w(0).h(32).gap(4)
                .rounded(8).bg(if editing || page.url.len==0 { field_bg } else { rgba(0,0,0,0) }).overflow_hidden()) { v2, box =>
                if editing {
                    let _=v2.container(box,kgpui::div(uid()).flex_1().min_w(0).overflow_hidden()) { v3, input =>
                        let _=el_editor_box(v3,input,ED_ADDRESS,app,th,placeholder,32,14,rgba(0,0,0,0),false);
                    };
                    if ed_address.text.len>0 && width>=360 {
                        let _=el_icon_btn(v2,box,ICON_ARROW_RIGHT,th,web_button(g,WEB_GO),false,28,16,"Go");
                    }
                } else {
                    web_read_address(v2,box,app,th,page,g,width);
                }
            };
            web_toolbar_end(v,bar,app,th,page,g,width);
        };
        if page.responsive.active { web_responsive_bar(u,body,app,th,page,g,width); }
        if app.web_find==tab.id && app.focused_group==g {
            let _=u.container(body,kgpui::div(uid()).flex_row().items_center().w_full().h(40).px(9).gap(5).flex_shrink_0()
                .border_b_1().border_color(th.border_subtle)) { v, bar =>
                let _=v.container(bar,kgpui::div(uid()).flex_1().min_w(0)) { v2, field =>
                    let _=el_editor_box(v2,field,ED_WEB_FIND,app,th,tr(zh,"在网页中查找","Find in page"),28,FS_SMALL,th.bg_composer);
                };
                if page.found<0 { let _=el_nowrap(v,bar,tr(zh,"无结果","No match"),FS_XS,th.danger); }
                let _=el_icon_btn(v,bar,ICON_ARROW_UP,th,web_button(g,WEB_PREVIOUS),false,23,13,"Previous match");
                let _=el_icon_btn(v,bar,ICON_ARROW_DOWN,th,web_button(g,WEB_NEXT),false,23,13,"Next match");
                let _=el_icon_btn(v,bar,ICON_CLOSE,th,web_button(g,WEB_DISMISS),false,23,12,"Close find");
            };
        }
        var split=kgpui::div(uid()).w_full().flex_1().min_h(0).min_w(0).overflow_hidden();
        split=if stacked { split.flex_col() } else { split.flex_row() };
        let _=u.container(body,split) { line,row =>
            let stage=kgpui::div(uid()).relative().flex_col().items_center().flex_1().min_h(0).min_w(0)
                .overflow_hidden().bg(th.bg_background);
            let _=line.container(row,stage) { s,slot =>
                var area=kgpui::div(WEB_NODE+tab.id).flex_col().items_center().min_h(0).min_w(0)
                    .overflow_hidden().bg(th.editor_surface).accessible(kgpui::Role.Region);
                if page.url.len>0 { area=area.justify_center(); }
                if page.responsive.active && !page.failed && (page.url.len>0 || !editing) {
                    let rect=web_responsive_layout(page,room,height);
                    web_responsive_rulers(s,slot,th,page,rect);
                    area=area.absolute().left(rect.x).top(rect.y).w(rect.w).h(rect.h);
                } else if page.viewport_preset>0 && !page.responsive.active && page.viewport_preset<room-8 && !page.failed {
                    area=area.w(page.viewport_preset as f32).h_full().border_x_1().border_color(th.border_subtle);
                } else { area=area.w_full().h_full(); }
                let _=s.container(slot,area,"Web content") { v, canvas =>
                    if page.failed {
                        let _=v.container(canvas,kgpui::div(uid()).flex_col().items_center().justify_center().flex_1().gap(12)) { v2,card =>
                            let _=el_nowrap(v2,card,tr(zh,"网页加载失败","Unable to load page"),16,th.ink_primary,500);
                            let _=el_pill_btn(v2,card,tr(zh,"重新加载","Try again"),ICON_REFRESH,th,web_button(g,WEB_RELOAD),false,false,29);
                        };
                    } else if page.url.len==0 {
                        // Only history and listeners belonging to this workspace.
                        let top=clamp(app.viewport_h-535.0,16.0,90.0);
                        let _=v.container(canvas,kgpui::div(uid()).flex_col().w(max(1.0,min(540.0,room-92.0))).min_w(0).pt(top).gap(1).min_h(0).overflow_hidden()) { v3,list =>
                            web_history_rows(v3,list,app,th,g,if editing { ed_address.text[..] } else { "" },4);
                            for j in 0..min(4,app.ports.len) {
                                let p=app.ports[j];
                                if web_port_rank(app.txt(p.process),p.port)==0 { break; }
                                let _=v3.container(list,kgpui::div(uid()).flex_row().items_center().gap(8).h(34).w_full().px(9).rounded(8)
                                    .hover(th.bg_hover).pressed(th.bg_active).on_click(web_button(g,WEB_LOCAL+j)),app.txt(p.url)) { v4, row =>
                                    let _=el_icon(v4,row,ICON_PORTS,14,th.ink_muted);
                                    let _=el_nowrap(v4,row,str("localhost:",p.port),FS_SMALL,th.ink_primary,500);
                                    let _=el_label_grow(v4,row,app.txt(p.process),FS_XS,th.ink_muted);
                                    let _=el_icon(v4,row,ICON_ARROW_RIGHT,13,th.ink_muted);
                                };
                            }
                            let _=v3.container(list,kgpui::div(uid()).flex_row().items_center().w_full().h(32).gap(10).px(8).rounded(8)
                                .hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_WEB_REFRESH_PORTS),"Refresh ports") { z,row =>
                                let _=el_icon(z,row,ICON_PORTS,14,th.ink_muted);
                                let _=el_label_grow(z,row,tr(zh,"刷新本地端口","Refresh local ports"),14,th.ink_muted);
                            };
                        };
                    } else if page.snapshot>0 {
                        let id=WEB_NODE+tab.id;
                        let _=paint_index.insert(id,paint_slots.len);
                        paint_slots.push(PaintSlot {node_id:id,kind:PAINT_WEB,a:page.snapshot, ..});
                    } else if page.loading || page.pending {
                        let _=el_spinner(v,canvas,18,th.codex_accent);
                    } else {
                        let _=el_icon(v,canvas,ICON_BROWSER,24,th.ink_faint);
                        let _=el_nowrap(v,canvas,app.txt(tab.title),FS_SMALL,th.ink_faint);
                    }
                };
            };
            if console {
                if !stacked {
                    var divider=kgpui::div(ID_DIV_WEB_CONSOLE).w(1).h_full().flex_shrink_0().track_pointer()
                        .bg(if app.drag_target==DragTarget.WebConsole { th.focus_ring } else { th.border_subtle }).hover(th.border_strong);
                    divider.cursor=kgpui::CursorStyle.ResizeColumn;
                    let _=line.child(row,divider);
                }
                build_web_console(line,row,app,th,page,g,if stacked { width } else { console_w },stacked);
            }
        };
        // Suggestions float above the page. Typing another character must
        // not resize the viewport as matches appear and disappear.
        if editing && page.url.len>0 {
            let popup=kgpui::div(WEB_HISTORY_POPUP).absolute().left(0).top(46).w_full().flex_col()
                .min_w(0).px(12).gap(3).bg(th.bg_canvas);
            let _=u.container(body,popup) { v,list =>
                web_history_rows(v,list,app,th,g,ed_address.text,3);
            };
        }
        design_outline(u,body,g,page.design,app.reduced_motion);
    };
}
