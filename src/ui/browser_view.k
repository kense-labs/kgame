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
        if link.owner!=app.active_worktree_id || str_eq(app.txt(link.url),q) || pick_score(q,app.txt(link.url),"")<0 { continue; }
        if count==0 {
            let _=el_nowrap(ui,parent,tr(app.zh_locale,"最近访问","Recent pages"),FS_XS,th.ink_muted,500);
        }
        let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().h(30).px(8).gap(8).rounded(7)
            .hover(th.bg_hover).pressed(th.bg_active).on_click(web_button(group,WEB_HISTORY+j)),app.txt(link.url)) { u, row =>
            let _=el_icon(u,row,ICON_BROWSER,14,th.ink_muted);
            let _=el_label_grow(u,row,app.txt(link.url),FS_SMALL,th.ink_secondary);
            let _=el_icon(u,row,ICON_ARROW_RIGHT,12,th.ink_faint);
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
    let h=max(1.0,app.plan.frames[g].h-TABBAR_H-88);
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
    let page=app.web_tabs[i];
    let g=app.focused_group;
    let zh=app.zh_locale;
    if page.design.active { build_web_design(ui,parent,app,th,page,g,width); return; }
    let editing=app.web_editing==tab.id && app.focused_group==g;
    let placeholder=tr(zh,"搜索或输入网址","Search or enter address");
    let root=kgpui::div(uid()).flex_col().flex_1().w_full().h_full().min_h(0).min_w(0).overflow_hidden().bg(th.bg_canvas);
    let _=ui.container(parent,root) { u, body =>
        let _=u.container(body,kgpui::div(uid()).flex_row().items_center().w_full().h(44).px(9).gap(4).flex_shrink_0().border_b_1().border_color(th.border_subtle)) { v, bar =>
            let _=el_icon_btn(v,bar,ICON_ARROW_LEFT,th,if page.back { web_button(g,WEB_BACK) } else { 0 },false,24,15,"Back");
            let _=el_icon_btn(v,bar,ICON_ARROW_RIGHT,th,if page.forward { web_button(g,WEB_FORWARD) } else { 0 },false,24,15,"Forward");
            let _=el_icon_btn(v,bar,if page.loading { ICON_CLOSE } else { ICON_REFRESH },th,
                if page.url.len>0 { web_button(g,if page.loading { WEB_STOP } else { WEB_RELOAD }) } else { 0 },false,24,13,
                if page.loading { "Stop loading" } else { "Reload" });
            let _=v.container(bar,kgpui::div(uid()).flex_row().items_center().flex_1().min_w(0).h(30).gap(5).mx(3)) { v2, box =>
                if editing {
                    let _=v2.container(box,kgpui::div(uid()).flex_1().min_w(0).overflow_hidden()) { v3, input =>
                        let _=el_editor_box(v3,input,ED_ADDRESS,app,th,placeholder,29,FS_SMALL,th.bg_composer,true);
                    };
                    let _=el_icon_btn(v2,box,ICON_ARROW_RIGHT,th,web_button(g,WEB_GO),false,24,14,"Go");
                } else {
                    let _=v2.container(box,kgpui::div(uid()).flex_row().items_center().h(29).flex_1().min_w(0).px(10).gap(7)
                        .bg(th.bg_composer).border_1().border_color(th.border).rounded(R_MD).hover(th.bg_hover)
                        .on_click(web_button(g,WEB_ADDRESS)),"Edit address") { v3, field =>
                        if page.loading { let _=el_spinner(v3,field,12,th.codex_accent); }
                        else { let _=el_icon(v3,field,if web_html(app.txt(page.url)) && !web_http(app.txt(page.url)) { ICON_FILE } else { ICON_BROWSER },13,th.ink_muted); }
                        let _=el_label_grow(v3,field,if page.url.len>0 { app.txt(page.url) } else { placeholder },FS_SMALL,if page.url.len>0 { th.ink_primary } else { th.ink_faint });
                        if page.zoom!=100 && width>400 { let _=el_nowrap(v3,field,str(page.zoom,"%"),FS_XS,th.codex_accent); }
                    };
                }
            };
            if width>=410 && page.url.len>0 {
                let _=el_icon_btn(v,bar,ICON_SEARCH,th,web_button(g,WEB_FIND),app.web_find==tab.id,25,14,"Find in page");
            }
            if page.url.len>0 {
                let err_total = page.probe.error_count + page.probe.net_fail_count;
                if err_total > 0 && width >= 470 {
                    let _ = el_pill_btn(v, bar, str(err_total, tr(zh, " 报错", " err")), ICON_SHIELD, th,
                        web_button(g, WEB_PROBE_SEND), false, true, 26, "Send browser errors and DOM context to chat");
                }
                let enter=if web_design_ready(page) || page.design.count>0 { web_button(g,WEB_DESIGN) } else { 0 };
                let label=if page.design.count>0 { str(tr(zh,"批注 ","Notes "),page.design.count) } else { str(tr(zh,"设计模式","Design Mode")) };
                if width>=430 {
                    let _=el_pill_btn(v,bar,label,ICON_EDIT,th,enter,false,page.design.count>0,26,"Design Mode");
                } else {
                    let _=el_icon_btn(v,bar,ICON_EDIT,th,enter,page.design.count>0,25,14,"Design Mode");
                }
            }
            let _=el_icon_btn(v,bar,ICON_MORE_H,th,web_button(g,WEB_MORE),page.more,25,15,"Browser options");
        };
        if page.more {
            let _=u.container(body,kgpui::div(uid()).flex_row().items_center().justify_center().w_full().h(39).px(8).gap(6).flex_shrink_0().overflow_hidden()
                .border_b_1().border_color(th.border_subtle)) { v, opts =>
                let _=el_pill_btn(v,opts,"−",0,th,web_button(g,WEB_ZOOM_OUT),false,false,24,"Zoom out");
                let _=el_pill_btn(v,opts,str(page.zoom,"%"),0,th,web_button(g,WEB_RESET),false,false,24,"Reset zoom");
                let _=el_pill_btn(v,opts,"+",0,th,web_button(g,WEB_ZOOM_IN),false,false,24,"Zoom in");
                let _=el_pill_btn(v,opts,tr(zh,"强制刷新","Hard reload"),0,th,web_button(g,WEB_HARD),false,false,24,"Reload from origin");
                if page.url.len > 0 {
                    let _=el_pill_btn(v,opts,tr(zh,"诊断→聊天","Probe→Chat"),0,th,web_button(g,WEB_PROBE_SEND),false,false,24,"Attach DOM/Console/Network probe to chat");
                }
                if width >= 540 {
                    let _=v.child(opts,kgpui::div(uid()).w(1).h(16).mx(2).bg(th.border_subtle).flex_shrink_0());
                    let vp_labels=[tr(zh,"自适应","Auto"),"390","768","1280"];
                    let vp_vals=[0,390,768,1280];
                    for k in 0..4 {
                        let _=el_pill_btn(v,opts,vp_labels[k],0,th,web_button(g,WEB_VP_AUTO+k),false,page.viewport_preset==vp_vals[k],24,str("Viewport ",vp_labels[k]));
                    }
                }
            };
        }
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
        let constrained=page.viewport_preset>0 && page.url.len>0 && !page.failed && (page.viewport_preset as f32)<width-8;
        if constrained {
            let _=u.container(body,kgpui::div(uid()).flex_col().items_center().justify_center().flex_1().min_h(0).w_full().min_w(0)
                .overflow_hidden().bg(th.bg_background)) { s, stage =>
                let vp_area=kgpui::div(WEB_NODE+tab.id).flex_col().items_center().justify_center().w(page.viewport_preset as f32).h_full().min_h(0)
                    .overflow_hidden().bg(th.editor_surface).border_x_1().border_color(th.border_subtle).accessible(kgpui::Role.Region);
                let _=s.container(stage,vp_area,"Web content") { v, canvas =>
                    if page.snapshot>0 {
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
        } else {
        let area=kgpui::div(WEB_NODE+tab.id).flex_col().items_center().justify_center().flex_1().min_h(0).w_full().min_w(0)
            .overflow_hidden().bg(th.editor_surface).accessible(kgpui::Role.Region);
        let _=u.container(body,area,"Web content") { v, canvas =>
            if page.url.len==0 || page.failed {
                let _=v.container(canvas,kgpui::div(uid()).flex_col().items_center().w(min(425.0,width-30)).gap(12).min_h(0).overflow_hidden()) { v2, card =>
                    let _=el_icon(v2,card,ICON_BROWSER,30,th.ink_muted);
                    let _=el_nowrap(v2,card,if page.failed { tr(zh,"网页加载失败","Unable to load page") } else { tr(zh,"打开网页","Open a page") },21,th.ink_primary,500);
                    if page.failed {
                        let _=el_pill_btn(v2,card,tr(zh,"重新加载","Try again"),ICON_REFRESH,th,web_button(g,WEB_RELOAD),false,false,29);
                    } else {
                        let _=el_nowrap(v2,card,tr(zh,"输入网址、本地端口或 HTML 文件路径","Enter a URL, local port or HTML path"),FS_SMALL,th.ink_muted);
                        let _=v2.container(card,kgpui::div(uid()).flex_row().items_center().justify_center().gap(8).w_full()) { v3, quick =>
                            let _=el_pill_btn(v3,quick,tr(zh,"地址栏  ⌘L","Address  ⌘L"),ICON_SEARCH,th,web_button(g,WEB_ADDRESS),false,false,28);
                            let _=el_pill_btn(v3,quick,tr(zh,"刷新端口","Refresh ports"),ICON_PORTS,th,ACT_WEB_REFRESH_PORTS,false,false,28);
                        };
                        let _=v2.container(card,kgpui::div(uid()).flex_col().gap(4).w_full().min_w(0).px(8)) { v3, list =>
                            if editing { web_history_rows(v3,list,app,th,g,ed_address.text,3); }
                            else { web_history_rows(v3,list,app,th,g,"",3); }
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
                        };
                    }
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
        }
    };
}
