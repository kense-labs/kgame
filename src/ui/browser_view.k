namespace kwrok;
import kgpui;
import math;
import std;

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

fn design_toolbar(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,p:WebTab,g:i64,width:f32) {
    let d=p.design;
    let zh=app.zh_locale;
    let n=design_selected(d);
    let narrow=width<470;
    let bar=kgpui::div(uid()).flex_row().items_center().gap(5).px(8).w_full().h(44).flex_shrink_0().overflow_hidden()
        .bg(c_rgba(0x3a96dd,if th.dark { 0.18 } else { 0.14 })).border_b_1().border_color(c_rgba(0x3a96dd,0.22))
        .accessible(kgpui::Role.Toolbar);
    let _=ui.container(parent,bar,"Design Mode") { u,row =>
        if narrow {
            let _=el_icon_btn(u,row,ICON_CLOSE,th,design_button(g,DESIGN_EXIT),false,26,14,"Exit Design Mode");
        } else {
            let _=el_pill_btn(u,row,tr(zh,"退出","Exit"),ICON_CLOSE,th,design_button(g,DESIGN_EXIT),false,false,26,"Exit Design Mode");
        }
        if d.editing {
            let f=d.frames[d.draft.frame];
            let c=design_crop(f,d.draft.area);
            let prefix=if d.edit_index<0 { str(tr(zh,"新批注","New note")) } else {
                str(if d.draft.frame!=d.latest { tr(zh,"原快照 ","Earlier capture ") } else { "" },"#",d.draft.number)
            };
            let _=el_label_grow(u,row,str(prefix," · ",c.w,"×",c.h," px · ",f.zoom,"% · ",design_location(app,f)),FS_SMALL,th.ink_primary,500);
            if !narrow { let _=el_nowrap(u,row,tr(zh,"拖动选区或边角调整","Drag to move or resize"),FS_XS,th.ink_secondary); }
        } else {
            let help=if d.request>0 { tr(zh,"正在截取…","Capturing…") }
                else if d.latest<0 { tr(zh,"批注","Notes") }
                else if d.queue { tr(zh,"勾选要加入的批注","Choose notes") }
                else if narrow && d.count>0 { tr(zh,"框选区域","Select area") }
                else { tr(zh,"点击定位或拖动框选","Click a point or drag a region") };
            let _=el_label_grow(u,row,help,FS_SMALL,th.ink_primary,500);
            if d.count>0 {
                let _=el_pill_btn(u,row,str(tr(zh,"队列 ","Queue "),d.count),if narrow { 0 } else { ICON_CHEVRON_DOWN },
                    th,design_button(g,DESIGN_QUEUE),false,d.queue,26,"Design notes");
                let _=el_pill_btn(u,row,str(tr(zh,"加入草稿 ","Add to draft "),n),if narrow { 0 } else { ICON_MSG_SQUARE },
                    th,if n>0 { design_button(g,DESIGN_ATTACH) } else { 0 },n>0,false,26,"Add selected notes and crops to chat draft");
            }
        }
    };
}

fn design_footer(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,p:WebTab,g:i64,width:f32) {
    let zh=app.zh_locale;
    let d=p.design;
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().h(44).px(8).gap(5)
        .flex_shrink_0().border_t_1().border_color(th.border_subtle).overflow_hidden()) { u,row =>
        if d.editing {
            let bound=app.web_editing==p.tab && app.focused_group==g;
            let hint=tr(zh,"描述希望修改的地方…","Describe the change…");
            let text=if bound { ed_address.text[..] } else { app.txt(d.draft.text) };
            if bound {
                let _=u.container(row,kgpui::div(uid()).flex_1().min_w(0).overflow_hidden()) { v,field =>
                    let input=el_editor_box(v,field,ED_ADDRESS,app,th,hint,30,FS_SMALL,th.bg_composer);
                    let _=v.aria_label(input,"Design note");
                };
            } else {
                let _=u.container(row,kgpui::div(uid()).flex_row().items_center().flex_1().min_w(0).h(30).px(10)
                    .bg(th.bg_composer).rounded(R_MD).outline(th.border,1).on_click(design_button(g,DESIGN_FOCUS)),"Edit design note") { v,field =>
                    let _=el_label_grow(v,field,if text.len>0 { text } else { hint },FS_SMALL,th.ink_secondary);
                };
            }
            if d.edit_index>=0 {
                let _=el_icon_btn(u,row,ICON_TRASH,th,design_button(g,DESIGN_DELETE+d.edit_index),false,24,13,"Delete design note");
            }
            let _=el_pill_btn(u,row,tr(zh,"取消","Cancel"),0,th,design_button(g,DESIGN_CANCEL),false,false,26,"Cancel design note");
            let ok=trim_slice(text).len>0 && (!bound || !ed_address.composing);
            let _=el_pill_btn(u,row,tr(zh,"保存","Save"),if width>=410 { ICON_CHECK } else { 0 },
                th,if ok { design_button(g,DESIGN_SAVE) } else { 0 },ok,false,26,"Save design note");
        } else {
            if d.count>0 {
                let si=design_target(app,p.tab);
                let message=if si<0 { str(tr(zh,"请先在本工作树打开对话","Open a chat in this worktree first")) } else {
                    str(tr(zh,"裁剪图和批注 → ","Crops and notes → "),app.txt(app.sessions[si].title),tr(zh," · 仅草稿"," · draft only"))
                };
                let _=el_icon(u,row,ICON_PAPERCLIP,14,th.ink_secondary);
                let _=el_label_grow(u,row,message,FS_SM,th.ink_secondary);
            } else {
                let _=el_label_grow(u,row,tr(zh,"冻结视口 · 退出后可滚动网页","Frozen viewport · exit to scroll"),FS_SM,th.ink_secondary);
            }
            if !d.queue && d.latest>=0 && d.request==0 && d.count<DESIGN_LIMIT {
                let _=el_pill_btn(u,row,tr(zh,"整幅","Full view"),ICON_EXPAND_FILE,th,design_button(g,DESIGN_VIEWPORT),false,false,24,"Annotate full viewport");
            }
        }
    };
}

fn design_queue(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,d:WebDesign,g:i64,w:f32,h:f32) {
    let _=ui.child(parent,kgpui::div(uid()).absolute().top(0).left(0).size_full().bg(c_rgba(0x0f1720,0.15))
        .on_click(design_button(g,DESIGN_QUEUE),false),"","Close design notes");
    let height=max(48.0,min(42.0+40*d.count,h-10));
    let card_w=min(300.0,w-12);
    let card=el_safe_shadow(kgpui::div(uid()).absolute().right(6).top(5).flex_col().w(card_w).h(height).p(5)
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

fn design_selection(ui:kgpui::Elements&,parent:i64,g:i64,d:WebDesign,w:f32,h:f32) {
    let a=d.draft.area;
    let x=a.x*w; let y=a.y*h; let sw=a.w*w; let sh=a.h*h;
    if sw<1 || sh<1 { return; }
    for r in [kgpui::Rect {0,0,w,y},kgpui::Rect {0,y+sh,w,h-y-sh},kgpui::Rect {0,y,x,sh},kgpui::Rect {x+sw,y,w-x-sw,sh}] {
        if r.w>0 && r.h>0 { let _=ui.child(parent,kgpui::div(uid()).absolute().left(r.x).top(r.y).w(r.w).h(r.h).bg(c_rgba(0x0f1720,0.24))); }
    }
    let blue=c_rgb(0x3a96dd);
    var frame=kgpui::div(design_button(g,50)).absolute().left(x).top(y).w(sw).h(sh).track_pointer()
        .outline(blue,2,if d.drag.mode==DESIGN_DRAW { kgpui::BorderStyle.Dashed } else { kgpui::BorderStyle.Solid });
    frame.cursor=if d.drag.mode==DESIGN_DRAW { kgpui::CursorStyle.Crosshair } else { kgpui::CursorStyle.Move };
    let _=ui.child(parent,frame);
    if d.drag.mode==DESIGN_DRAW { return; }
    for j in 0..9 {
        if j==4 { continue; }
        let left=clamp(x+sw*(j%3)/2-3,0.0,w-6);
        let top=clamp(y+sh*(j/3)/2-3,0.0,h-6);
        var handle=kgpui::div(design_button(g,51+j)).absolute().left(left).top(top).size(6).rounded(2)
            .bg(c_rgb(0xffffff)).outline(blue,1).track_pointer();
        handle.cursor=if j%3==1 { kgpui::CursorStyle.ResizeUpDown } else if j/3==1 { kgpui::CursorStyle.ResizeLeftRight }
            else if j==0 || j==8 { kgpui::CursorStyle.ResizeUpLeftDownRight } else { kgpui::CursorStyle.ResizeUpRightDownLeft };
        let _=ui.child(parent,handle);
    }
}

fn design_image(ui:kgpui::Elements&,parent:i64,app:AppState&,d:WebDesign,g:i64,room_w:f32,room_h:f32) {
    let k=design_frame(d);
    let f=d.frames[k];
    let scale=min(max(1.0,room_w-4.0)/f.w,max(1.0,room_h-4.0)/f.h);
    let w=f.w*scale; let h=f.h*scale;
    let id=design_asset(f.serial);
    var frame=kgpui::div(id).relative().w(w).h(h).flex_shrink_0().overflow_hidden().track_pointer().accessible(kgpui::Role.Image);
    frame.cursor=kgpui::CursorStyle.Crosshair;
    let _=paint_index.insert(id,paint_slots.len);
    paint_slots.push(PaintSlot {node_id:id,kind:PAINT_WEB,a:f.serial,..});
    let _=ui.container(parent,frame,"Frozen viewport: click or drag to annotate") { u,surface =>
        if d.editing || d.drag.mode!=0 { design_selection(u,surface,g,d,w,h); }
        else if !d.queue {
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

fn build_web_design(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,page:WebTab,g:i64,w:f32) {
    let d=page.design;
    let k=design_frame(d);
    let h=max(1.0,app.viewport_h-apps_header_height(w,apps_tab_count(app))-88);
    let body=kgpui::div(uid()).flex_col().flex_1().w_full().h_full().min_h(0).min_w(0).overflow_hidden().bg(th.bg_canvas);
    let _=ui.container(parent,body) { u,box =>
        design_toolbar(u,box,app,th,page,g,w);
        let stage=kgpui::div(WEB_NODE+page.tab).relative().flex_col().flex_1().w_full().min_h(0).min_w(0)
            .items_center().justify_center().overflow_hidden().bg(th.editor_surface).outline(c_rgba(0x3a96dd,0.65),2);
        let _=u.container(box,stage) { v,area =>
            if k>=0 && d.frames[k].rgba.len>0 { design_image(v,area,app,d,g,w,h); }
            else if d.request>0 { let _=el_spinner(v,area,18,th.codex_accent); }
            else if d.cache_full { let _=el_text(v,area,tr(app.zh_locale,"快照缓存已满，请先删除旧批注","Snapshot cache full. Remove older notes."),FS_SMALL,th.ink_secondary); }
            else { let _=el_text(v,area,tr(app.zh_locale,"快照不可用，请退出后重试","Snapshot unavailable. Exit and retry."),FS_SMALL,th.ink_secondary); }
            if d.queue { design_queue(v,area,app,th,d,g,w,h); }
        };
        design_footer(u,box,app,th,page,g,w);
    };
}

fn build_web_pane(ui:kgpui::Elements&, parent:i64, app:AppState&, th:Theme, tab:TabItem, width:f32) {
    let i=web_index(app,tab.id);
    if i<0 { return; }
    let stacked=width<580;
    let console=app.web_tabs[i].console_open;
    let console_w=web_console_width(width,app.web_tabs[i].console_width);
    let room=if console && !stacked { max(1.0,width-console_w-1) } else { width };
    let height=app.viewport_h-apps_header_height(width,apps_tab_count(app))-46-44-
        (if app.web_find==tab.id { 40 } else { 0 })-(if console && stacked { 160 } else { 0 });
    web_responsive_prepare(app,i,room,max(1.0,height));
    let page=app.web_tabs[i];
    let g=app.focused_group;
    let zh=app.zh_locale;
    if page.design.active { build_web_design(ui,parent,app,th,page,g,width); return; }
    let editing=app.web_editing==tab.id && app.focused_group==g;
    let placeholder=tr(zh,"搜索或输入 URL","Search or enter URL");
    let field_bg=if th.dark { c_rgb(0x2b2b2b) } else { th.bg_composer };
    let root=kgpui::div(uid()).flex_col().flex_1().w_full().h_full().min_h(0).min_w(0).overflow_hidden().bg(th.bg_canvas);
    let _=ui.container(parent,root) { u, body =>
        let _=u.container(body,kgpui::div(WEB_TOOLBAR).flex_row().items_center().w_full().h(46).pt(1).bg(if th.dark { c_rgb(0x191919) } else { th.bg_app_canvas }).pl(8).pr(12).gap(4).flex_shrink_0().border_b_1().border_color(th.border_subtle)) { v, bar =>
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
        if editing && page.url.len>0 {
            let _=u.container(body,kgpui::div(uid()).flex_col().w_full().min_w(0).px(12).gap(3).flex_shrink_0()) { v, list =>
                web_history_rows(v,list,app,th,g,ed_address.text,3);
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
                if page.responsive.active && !page.failed && !editing {
                    let rect=web_responsive_layout(page,room,max(1.0,height));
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
    };
}
