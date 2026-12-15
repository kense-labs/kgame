namespace kwrok;
import kgpui;
import std;
import math;

fn chat_popup(id:i64,anchor:kgpui::Rect,height:f32,app:AppState&,th:Theme,p:f32,max_width:f32=320,open:bool=true) -> kgpui::Element {
    let compact=id==PERMISSION_POPOVER;
    let w=min(max_width,app.viewport_w-20.0);
    let x=clamp(if id==PERMISSION_POPOVER { anchor.x } else { anchor.x+anchor.w-w },10.0,app.viewport_w-w-10.0);
    let y=menu_y(anchor,height,app.viewport_h,1);
    let opens_down=anchor.y-height<15.0;
    let dy = if app.reduced_motion { 0.0 } else { (1.0-p) * (if opens_down { -2.0 } else { 2.0 }) };
    var el=kgpui::div(id).absolute().top(y+dy).left(x)
        .flex_col().w(w).p(if compact { 4 } else { 6 }).rounded(if compact { 12 } else { 14 })
        .opacity(p).centered_scale(if app.reduced_motion { 1.0 } else { 0.98+0.02*p }).bg(th.popover)
        .border_1().border_color(if compact { th.border } else { th.border_strong }).track_pointer().accessible(kgpui::Role.Menu);
    el.paint_only=!open;
    el=el.shadow_lg();
    el
}

fn menu_line(th:Theme,cursor:bool,action:i64) -> kgpui::Element {
    let focus=if th.dark { c_rgba(0xf5f5f5,0.07843) } else { th.bg_hover };
    kgpui::div(72000000+action).flex_row().items_center().min_w(0).flex_1().h(32).gap(8).px(8).rounded(6)
        .bg(if cursor { focus } else { rgba(0,0,0,0) }).hover(focus).pressed(th.bg_active)
        .accessible(kgpui::Role.MenuItem).on_click(action)
}

fn choice_text(ui:kgpui::Elements&,row:i64,th:Theme,label:const u8[:],note:const u8[:],checked:bool) {
    if note.len==0 {
        let _=el_label_grow(ui,row,label,FS_SMALL,th.ink_primary);
    } else {
        let _=ui.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { u,col =>
            let _=el_text(u,col,label,FS_BODY,th.ink_primary,400);
            let _=el_text(u,col,note,FS_SM,th.ink_muted);
        };
    }
    if checked { let _=el_icon(ui,row,ICON_CHECK,14,th.ink_primary); }
}

fn permission_popup(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let si=find_session_idx(app,active_session_id(app));
    if si<0 { return; }
    let perm=app.sessions[si].permission;
    let pop=chat_popup(PERMISSION_POPOVER,app.permission_anchor,106,app,th,app.motion.cur_perm_pop,230,app.permission_menu_open);
    let _=ui.container(parent,pop,"Permission Menu") { u,box =>
        let alpha:f32=if th.dark { 0.18 } else { 0.09 };
        let _=u.set_shadows(box,[kgpui::elevation(3,8,0,alpha),kgpui::elevation(2,5,0,alpha),kgpui::elevation(1,1,0,alpha)]);
        let names=[tr(zh,"完全权限","Full access"),tr(zh,"执行前询问","Ask before running"),tr(zh,"仅规划","Plan only")];
        let notes=[tr(zh,"直接运行本地命令","Run local commands directly"),tr(zh,"运行本地命令前请求批准","Ask before running local commands"),tr(zh,"拦截本地 Shell 和构建命令","Block local shell and build commands")];
        let ax=["Permission: Full access","Permission: Ask before edits","Permission: Plan only"];
        let icons=[ICON_TERMINAL,ICON_SHIELD,ICON_PLAN];
        let selected=[perm==PermissionMode.FullAccess,perm==PermissionMode.AskBeforeEdits,perm==PermissionMode.PlanOnly];
        for i in 0..3 {
            let _=u.container(box,kgpui::div(uid()).flex_row().w_full().h(32).flex_shrink_0()) { v,line =>
                let item=menu_line(th,i==app.permission_index,ACT_SET_PERM_BASE+i).aria_selected(selected[i]);
                let idx=v.container(line,item,ax[i]) { w,row =>
                    let _=el_icon(w,row,icons[i],14,th.ink_secondary);
                    choice_text(w,row,th,names[i],"",selected[i]);
                };
                if idx>=0 { let _=v.aria_description(idx,notes[i]); }
            };
        }
    };
}

fn model_editor(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let b=app.model_menu.editing;
    let focus=app.model_menu.tab_action;
    let ok=model_id_ok(trim_slice(ed_model_filter.text));
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().gap(6).h(34).w_full()) { u,row =>
        let _=el_icon_btn(u,row,ICON_ARROW_LEFT,th,MODEL_BACK,focus==MODEL_BACK,26,14,"Back to models");
        let _=el_label_grow(u,row,backend_name(b),FS_SMALL,th.ink_primary,500);
        let _=el_icon_btn(u,row,ICON_CLOSE,th,ACT_CLOSE_POPOVERS,false,26,13,"Close models");
    };
    let _=el_editor_box(ui,parent,ED_MODEL_FILTER,app,th,tr(zh,"模型 ID","Model ID"),32,FS_SMALL);
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().h(28).px(6).w_full()) { u,row =>
        let _=el_label_grow(u,row,if ok { tr(zh,"仅用于当前对话","Applies to this chat only") } else { tr(zh,"请输入有效的模型 ID，不能包含空格","Enter a valid model ID without spaces") },FS_XS,if ok { th.ink_muted } else { th.amber });
    };
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().justify_between().h(36).w_full()) { u,row =>
        let _=el_pill_btn(u,row,tr(zh,"恢复默认","Use default"),0,th,MODEL_DEFAULT,false,focus==MODEL_DEFAULT,28,"Use default model");
        let _=el_pill_btn(u,row,tr(zh,"应用","Apply"),0,th,if ok { MODEL_APPLY } else { 0 },ok && focus!=MODEL_APPLY,focus==MODEL_APPLY,28,"Apply model");
    };
}

fn model_surface(id:i64,rect:kgpui::Rect,th:Theme,p:f32,open:bool,reduce:bool) -> kgpui::Element {
    var el=kgpui::div(id).absolute().left(rect.x).top(rect.y).w(rect.w).h(rect.h).flex_col().p(5).rounded(14)
        .bg(th.popover).border_1().border_color(th.border).shadow_lg().track_pointer().accessible(kgpui::Role.Menu)
        .opacity(p).centered_scale(if reduce { 1.0 } else { 0.98+0.02*p });
    el.paint_only=!open;
    el
}
fn model_shadow(ui:kgpui::Elements&,box:i64,th:Theme) {
    let alpha:f32=if th.dark { 0.18 } else { 0.09 };
    let _=ui.set_shadows(box,[kgpui::elevation(3,8,0,alpha),kgpui::elevation(2,5,0,alpha),kgpui::elevation(1,1,0,alpha)]);
}

fn model_summary(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let m=app.model_menu;
    let zh=app.zh_locale;
    let b=chat_backend(app,m.owner);
    let label=model_choice_label(app,m.owner);
    let id=menu_model(app,m.owner,b);
    let note=if label=="Auto" && id!="Auto" {
        str(tr(zh,"兼顾质量与速度，推荐用于大多数任务","Balanced speed and quality for most tasks"))
    } else { str(backend_name(b),tr(zh," · 当前对话使用的模型"," · Model for this chat")) };
    let pop=model_surface(MODEL_POPOVER,model_root_rect(app),th,app.motion.cur_model_pop,app.model_menu_open,app.reduced_motion);
    let _=ui.container(parent,pop,"Model Menu") { u,box =>
        model_shadow(u,box,th);
        let _=u.container(box,kgpui::div(uid()).flex_col().w_full().h(58).pt(6).px(8).flex_shrink_0().overflow_hidden()) { v,text =>
            let _=v.child(text,kgpui::div(uid()).w_full().min_w(0).text_left().text_size(14).line_height(20).font_weight(418)
                .text_color(th.ink_primary).whitespace_normal(),note);
        };
        let _=u.child(box,kgpui::div(uid()).mx(8).mb(6).h(1).flex_shrink_0().bg(th.border_subtle));
        let entry=kgpui::div(72000000+MODEL_OPEN).flex_row().w_full().h(32).px(8).gap(8).items_center().rounded(8)
            .bg(if m.choices { th.bg_hover } else { rgba(0,0,0,0) }).hover(th.bg_hover).pressed(th.bg_active)
            .accessible(kgpui::Role.MenuItem).aria_expanded(m.choices).on_click(MODEL_OPEN).focus_visible(th.focus_ring);
        let trigger=u.container(box,entry,"Choose model") { v,row =>
            let _=el_label_grow(v,row,tr(zh,"模型","Model"),14,th.ink_primary,500);
            let _=v.child(row,kgpui::div(uid()).max_w(124).min_w(0).text_color(th.ink_muted)
                .text_size(14).line_height(20).whitespace_nowrap().truncate(),label);
            let _=el_icon(v,row,ICON_CHEVRON_RIGHT,14,th.ink_muted);
        };
        if trigger>=0 { let _=u.aria_description(trigger,str(backend_name(b)," · ",id)); }
    };
}

fn model_search(u:kgpui::Elements&,box:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let row_el=kgpui::div(uid()).flex_row().items_center().h(39).w_full().pl(8).pr(2).pb(5)
        .border_b_1().border_color(th.border_subtle).flex_shrink_0();
    let _=u.container(box,row_el) { v,row =>
        let _=el_icon(v,row,ICON_SEARCH,15,th.ink_muted);
        let _=v.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0)) { w,field =>
            let _=el_editor_box(w,field,ED_MODEL_FILTER,app,th,tr(zh,"搜索模型","Search models"),32,14,rgba(0,0,0,0),false);
        };
        if ed_model_filter.text.len>0 {
            let _=el_icon_btn(v,row,ICON_CLOSE,th,MODEL_CLEAR,false,26,12,"Clear model search");
        } else {
            let _=el_icon_btn(v,row,ICON_CLOSE,th,ACT_CLOSE_POPOVERS,false,26,12,"Close models");
        }
    };
    let _=u.child(box,kgpui::div(uid()).mt(4).mx(8).h(1).bg(th.border_subtle).flex_shrink_0());
    let _=u.container(box,kgpui::div(uid()).flex_row().items_center().h(35).pl(8).w_full().flex_shrink_0()) { v,row =>
        let _=el_label_grow(v,row,if trim_slice(ed_model_filter.text).len>0 { tr(zh,"搜索结果","Results") } else {
            tr(zh,"其他模型","Other models") },13,th.ink_muted,500);
        let _=v.container(row,kgpui::div(uid()).flex_row().gap(4).items_center().px(8).h(28).rounded(6)
            .bg(if app.model_menu.tab_action==MODEL_CONFIG { th.bg_hover } else { rgba(0,0,0,0) })
            .hover(th.bg_hover).pressed(th.bg_active).on_click(MODEL_CONFIG),"Configure Providers") { w,settings =>
            let _=el_nowrap(w,settings,tr(zh,"配置服务商","Providers"),13,th.ink_muted);
            let _=el_icon(w,settings,ICON_SETTINGS,13,th.ink_muted);
        };
    };
}

fn model_disclosure(u:kgpui::Elements&,box:i64,app:AppState&,th:Theme) {
    let m=app.model_menu;
    let zh=app.zh_locale;
    let toggle=if m.expanded { MODEL_FEWER } else { MODEL_MORE };
    let label=if m.expanded { tr(zh,"收起","Show fewer") } else { tr(zh,"更多模型","More models") };
    let _=u.child(box,kgpui::div(uid()).mx(8).my(6).h(1).bg(th.border_subtle).flex_shrink_0());
    let _=u.container(box,kgpui::div(72000000+toggle).flex_row().items_center().gap(8).px(8).h(32).rounded(8).w_full()
        .bg(if m.tab_action==toggle { th.bg_hover } else { rgba(0,0,0,0) })
        .hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.Button).aria_expanded(m.expanded).on_click(toggle),if m.expanded { "Fewer models" } else { "More models" }) { v,row =>
        let _=el_label_grow(v,row,label,14,th.ink_secondary,500);
        let _=el_icon(v,row,if m.expanded { ICON_CHEVRON_DOWN } else { ICON_CHEVRON_RIGHT },14,th.ink_muted);
    };
}

fn model_option(u:kgpui::Elements&,box:i64,app:AppState&,th:Theme,i:i64,count:i64) {
    let m=app.model_menu;
    let b=m.rows[i];
    let current=b==chat_backend(app,m.owner);
    let id=menu_model(app,m.owner,b);
    let name=backend_name(b);
    let ready=backend_is_ready(app,b);
    let ink=if ready || current { th.ink_primary } else { th.ink_muted };
    let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().h(32).flex_shrink_0()) { v,line =>
        let item=menu_line(th,i==m.cursor && m.tab_action==0,MODEL_ROW+b).gap(4).aria_selected(current).aria_position_in_set(i+1).aria_size_of_set(count);
        let _=v.container(line,item,str("Model: ",name," · ",id)) { w,row =>
            let _=w.child(row,kgpui::div(uid()).min_w(0).text_color(ink).text_size(14).line_height(20)
                .font_weight(if current { 500 } else { 400 }).whitespace_nowrap().truncate(),id);
            let _=el_nowrap(w,row,name,13,th.ink_muted);
            if current {
                let _=w.child(row,kgpui::div(uid()).flex_1().min_w(0));
                let _=el_icon(w,row,ICON_CHECK,13,th.ink_primary);
            }
            let _=w.aria_description(row,str(name,if ready { "" } else { tr(app.zh_locale," · 未配置"," · Setup required") }));
        };
        // Keep the pencil in a fixed gutter. Hovering never changes the selection hit area.
        if i==m.cursor {
            let _=el_icon_btn(v,line,ICON_EDIT,th,MODEL_EDIT+b,m.tab_action==MODEL_EDIT+b,24,12,str("Edit model: ",name),MODEL_GUTTER+b);
        } else {
            let _=v.child(line,kgpui::div(uid()).w(24).h(24).flex_shrink_0());
        }
    };
}

fn model_popup(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    model_place(app);
    model_scroll_to_cursor(app);
    model_summary(ui,parent,app,th);
    let m=app.model_menu;
    let p=if app.reduced_motion { if m.choices { 1.0 } else { 0.0 } } else { m.list_motion.value };
    if !m.choices && p<=0.001 { return; }
    let count=model_count(app);
    let end=min(count,m.first+model_capacity(app));
    let more=m.count>m.primary;
    var rect=model_list_origin(app);
    rect.h=if m.editing>=0 { 142.0 } else {
        MODEL_LIST_FOOTER+32.0*max(1,end-m.first)-(if more { 0.0 } else { 45.0 })
    };
    let fade=if m.editing>=0 { app.motion.cur_model_detail } else { 1.0-app.motion.cur_model_detail };
    let pop=model_surface(MODEL_CHOICES,rect,th,p*app.motion.cur_model_pop*(0.68+0.32*fade),
        app.model_menu_open && m.choices,app.reduced_motion);
    let _=ui.container(parent,pop,"Model choices") { u,box =>
        model_shadow(u,box,th);
        if m.editing>=0 {
            model_editor(u,box,app,th);
        } else {
            model_search(u,box,app,th);
            if count==0 {
                let _=u.container(box,kgpui::div(uid()).flex_row().items_center().justify_center().h(32).w_full()) { v,row =>
                    let _=el_nowrap(v,row,tr(app.zh_locale,"未找到模型","No models found"),14,th.ink_muted);
                };
            }
            // Keep the disclosure in place while opening the extra rows.
            let disclosure=min(m.first+m.primary,end);
            for i in m.first..end {
                if more && i==disclosure { model_disclosure(u,box,app,th); }
                model_option(u,box,app,th,i,count);
            }
            if more && disclosure==end { model_disclosure(u,box,app,th); }
            if end-m.first<count {
                let unit:f32=(rect.h-91.0)/count;
                let _=u.child(box,kgpui::div(uid()).absolute().right(1).top(85.0+unit*m.first).w(2).h(unit*(end-m.first))
                    .rounded(1).bg(th.ink_faint).opacity(0.65),"");
            }
        }
    };
}
