namespace kwrok;
import kgpui;
import std;
import math;

let NEW_TAB_MENU:i64=9474;

fn tab_preferences(ui:kgpui::Elements&, parent:i64, app:AppState&, th:Theme) {
    let zh=app.zh_locale;
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().h(38).px(8)) { u,row =>
        let _=el_label_grow(u,row,tr(zh,"自定义新标签","Customize new tab"),15,th.ink_primary,600);
        let _=el_pill_btn(u,row,tr(zh,"完成","Done"),0,th,ACT_TAB_CUSTOMIZE,true,false,27);
    };
    for j in 0..5 {
        let k=app.tab_order[j];
        let key=app.tab_keys[k];
        let visible=(app.tab_hidden & (1 << k))==0;
        let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().h(39).px(8).gap(7)) { u,row =>
            let _=el_icon(u,row,tab_symbol(k),17,th.ink_secondary);
            let _=el_label_grow(u,row,tab_choice(zh,k),FS_BODY,th.ink_primary);
            let _=el_icon_btn(u,row,ICON_ARROW_LEFT,th,if j>0 { ACT_TAB_RAISE+j } else { 0 },false,23,14,tr(zh,"左移","Move left"));
            let _=el_icon_btn(u,row,ICON_ARROW_RIGHT,th,if j<4 { ACT_TAB_LOWER+j } else { 0 },false,23,14,tr(zh,"右移","Move right"));
            let _=u.container(row,kgpui::div(uid()).w(49).h(26).rounded(7).items_center().justify_center()
                .bg(th.pill_bg).hover(th.pill_hover).pressed(th.pill_pressed).on_click(ACT_TAB_KEY+k),tr(zh,"循环切换快捷键","Cycle shortcut")) { v,b =>
                let shortcut:u8[>..]=if key==0 { str("—") } else { str("⌃",key) };
                let _=el_nowrap(v,b,shortcut,FS_SMALL,th.ink_secondary,500);
            };
            let _=el_switch(u,row,visible,th,ACT_TAB_SHOW+k,tab_choice(zh,k),app.motion.tab_switches[k]);
        };
    }
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().h(42).px(8).gap(8)
        .border_t_1().border_color(th.border_subtle)) { u,row =>
        let _=el_label_grow(u,row,tr(zh,"点击键位切换 ⌃1 – ⌃5","Cycle keys with a click · ⌃1–5"),FS_SMALL,th.ink_muted);
        let _=el_pill_btn(u,row,tr(zh,"重置","Reset"),0,th,ACT_TAB_DEFAULTS,false,false,26);
    };
}

fn build_new_tab_menu(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let p=app.motion.cur_create_tab_pop;
    let anchor=app.tab_menu_anchor;
    let width=min(448.0,app.viewport_w-20.0);
    let start=picker_start(app);
    let end=min(start+picker_capacity(app),app.pick_rows.len);
    let expanded=current_tree(app).count>0;
    let height=if app.tab_customize { 295.0 } else { 177.0+34.0*max(1,end-start) };
    let x=clamp(anchor.x-9,10.0,app.viewport_w-width-10);
    let below=anchor.y+anchor.h+6;
    let above=anchor.y-height-6;
    let flip=below+height>app.viewport_h-8 && above>=8;
    let y=clamp(if flip { above } else { below },8.0,max(8.0,app.viewport_h-height-8));
    let card=kgpui::div(NEW_TAB_MENU).absolute().left(x).top(y+(1-p)*(if flip { 5.0 } else { -5.0 }))
        .flex_col().w(width).min_w(0).p(9).rounded(12).opacity(p)
        .centered_scale(if app.reduced_motion { 1.0 } else { 0.98 + 0.02 * p })
        .bg(th.popover).border_1().border_color(th.border).shadow_lg().track_pointer().accessible(kgpui::Role.Dialog);
    let _=ui.container(parent,card,"New Tab Menu") { u,panel =>
        if app.tab_customize {
            tab_preferences(u,panel,app,th);
        } else {
            let _=u.container(panel,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(8).h(41).px(9)
                .rounded(6).bg(th.bg_background).border_1().border_color(th.border_subtle)) { v,field =>
                let _=el_icon(v,field,ICON_SEARCH,17,th.ink_muted);
                let placeholder=if width<370 { tr(zh,"搜索标签、文件或网址","Tabs, files, URLs, agents") }
                    else { tr(zh,"搜索标签、文件、网址或智能体","Search tabs, files, URLs or agents") };
                let _=v.container(field,kgpui::div(uid()).flex_1().min_w(0).overflow_hidden()) { a,slot =>
                    let _=el_editor_box(a,slot,ED_SEARCH,app,th,placeholder,32,14,rgba(0,0,0,0),false);
                };
                if ed_search.text.len>0 {
                    let _=el_icon_btn(v,field,ICON_CLOSE,th,ACT_TAB_CLEAR,false,23,12,tr(zh,"清空搜索","Clear search"));
                } else {
                    let _=el_icon_btn(v,field,ICON_CLOSE,th,ACT_CLOSE_POPOVERS,false,23,12,"Close New Tab Menu");
                }
            };
            let _=u.container(panel,kgpui::div(uid()).flex_row().items_center().w_full().h(67).gap(3)
                .border_b_1().border_color(th.border_subtle)) { v,tools =>
                let _=v.container(tools,kgpui::div(uid()).flex_row().items_center().flex_1().min_w(0).gap(2)) { a,strip =>
                    for k in app.tab_order {
                        if (app.tab_hidden & (1 << k))!=0 { continue; }
                        let _=a.container(strip,kgpui::div(uid()).flex_col().items_center().justify_center().h(53).gap(4)
                            .rounded(6).flex_1().min_w(0).max_w(78).hover(th.bg_hover).pressed(th.bg_active)
                            .on_click(ACT_CREATE_TAB_KIND_BASE+k),tab_choice(zh,k)) { b,choice =>
                            let _=el_icon(b,choice,tab_symbol(k),18,th.ink_secondary);
                            let _=el_nowrap(b,choice,tab_choice(zh,k),if width<375 { 11.0 } else { 12.0 },th.ink_secondary,500);
                        };
                    }
                };
                let _=el_icon_btn(v,tools,ICON_SETTINGS,th,ACT_TAB_CUSTOMIZE,false,28,15,tr(zh,"自定义新标签","Customize new tab"));
            };
            let _=u.container(panel,kgpui::div(uid()).flex_col().w_full().py(5)) { v,list =>
                for i in start..end {
                    let row=app.pick_rows[i];
                    let title=picker_text(app,row.label);
                    let detail=picker_text(app,row.detail);
                    let sel=app.palette_selected==i;
                    let _=v.container(list,kgpui::div(9330+i-start).flex_row().items_center().w_full().min_w(0).h(34)
                        .gap(9).px(10).rounded(9).overflow_hidden().bg(if sel { th.bg_active } else { rgba(0,0,0,0) })
                        .hover(th.pill_hover).pressed(th.pill_pressed).accessible(kgpui::Role.MenuItem).aria_selected(sel)
                        .on_click(ACT_PICK_ROW+i-start),str(title," ",detail)) { a,item =>
                        let _=el_icon(a,item,row.icon,16,th.ink_muted);
                        let _=el_label_grow(a,item,title,FS_BODY,th.ink_primary,if sel { 500 } else { 400 });
                        if detail.len>0 && !str_eq(detail,".") {
                            let _=a.child(item,kgpui::div(uid()).max_w(width*0.36).text_color(th.ink_muted).text_size(12).truncate(),detail);
                        }
                        if sel { let _=el_nowrap(a,item,"↵",FS_SMALL,th.ink_muted); }
                    };
                }
                if end==0 {
                    let _=v.container(list,kgpui::div(uid()).h(34).items_center().justify_center().w_full()) { a,row =>
                        let _=el_nowrap(a,row,tr(zh,"没有匹配结果","No results"),FS_SMALL,th.ink_muted);
                    };
                }
            };
            let _=u.container(panel,kgpui::div(uid()).flex_row().items_center().w_full().h(39).pt(5).gap(2)
                .border_t_1().border_color(th.border_subtle)) { v,bar =>
                let icons=[ICON_SPLIT_H,ICON_SPLIT_V,ICON_KANBAN];
                let labels=[tr(zh,"向右分屏","Split right"),tr(zh,"向下分屏","Split down"),tr(zh,"合并","Merge")];
                for i in 0..(if expanded { 3 } else { 2 }) {
                    let _=v.container(bar,kgpui::div(uid()).flex_row().items_center().justify_center().px(8).gap(6).h(29)
                        .rounded(8).hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_SPLIT_RIGHT+i),labels[i]) { a,b =>
                        let _=el_icon(a,b,icons[i],15,th.ink_muted);
                        if width>=350 || zh { let _=el_nowrap(a,b,labels[i],12,th.ink_secondary,500); }
                    };
                }
                let _=v.child(bar,kgpui::div(uid()).flex_1().min_w(0));
                if width>=395 && end>0 { let _=el_nowrap(v,bar,str(app.palette_selected+1," / ",app.pick_rows.len),FS_XS,th.ink_faint); }
            };
        }
    };
}
