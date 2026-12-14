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

fn build_web_pane(ui:kgpui::Elements&, parent:i64, app:AppState&, th:Theme, tab:TabItem, width:f32) {
    let i=web_index(app,tab.id);
    if i<0 { return; }
    let page=app.web_tabs[i];
    let g=tab.group;
    let zh=app.zh_locale;
    let editing=app.web_editing==tab.id && app.focused_group==g;
    let placeholder=tr(zh,"搜索或输入网址","Search or enter address");
    let root=kgpui::div(uid()).flex_col().flex_1().w_full().min_h(0).min_w(0).overflow_hidden().bg(th.bg_canvas);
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
            let _=el_icon_btn(v,bar,ICON_MORE_H,th,web_button(g,WEB_MORE),page.more,25,15,"Browser options");
        };
        if page.more {
            let _=u.container(body,kgpui::div(uid()).flex_row().items_center().justify_center().w_full().h(39).gap(6).flex_shrink_0()
                .border_b_1().border_color(th.border_subtle)) { v, opts =>
                let _=el_pill_btn(v,opts,"−",0,th,web_button(g,WEB_ZOOM_OUT),false,false,24,"Zoom out");
                let _=el_pill_btn(v,opts,str(page.zoom,"%"),0,th,web_button(g,WEB_RESET),false,false,24,"Reset zoom");
                let _=el_pill_btn(v,opts,"+",0,th,web_button(g,WEB_ZOOM_IN),false,false,24,"Zoom in");
                let _=el_pill_btn(v,opts,tr(zh,"强制刷新","Hard reload"),0,th,web_button(g,WEB_HARD),false,false,24,"Reload from origin");
            };
        }
        if app.web_find==tab.id && app.focused_group==g {
            let _=u.container(body,kgpui::div(uid()).flex_row().items_center().w_full().h(40).px(9).gap(5).flex_shrink_0()
                .border_b_1().border_color(th.border_subtle)) { v, bar =>
                let _=v.container(bar,kgpui::div(uid()).flex_1().min_w(0)) { v2, field =>
                    let _=el_editor_box(v2,field,ED_WEB_FIND,app,th,tr(zh,"在网页中查找","Find in page"),28,FS_SMALL,th.bg_composer);
                };
                if page.found<0 { let _=el_nowrap(v,bar,tr(zh,"无结果","No match"),FS_XS,th.danger); }
                let _=el_icon_btn(v,bar,ICON_ARROW_LEFT,th,web_button(g,WEB_PREVIOUS),false,23,13,"Previous match");
                let _=el_icon_btn(v,bar,ICON_ARROW_RIGHT,th,web_button(g,WEB_NEXT),false,23,13,"Next match");
                let _=el_icon_btn(v,bar,ICON_CLOSE,th,web_button(g,WEB_DISMISS),false,23,12,"Close find");
            };
        }
        if editing && page.url.len>0 {
            let _=u.container(body,kgpui::div(uid()).flex_col().w_full().min_w(0).px(12).gap(3).flex_shrink_0()) { v, list =>
                web_history_rows(v,list,app,th,g,ed_address.text,3);
            };
        }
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
    };
}
