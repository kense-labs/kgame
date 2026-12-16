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
    let ok=usable_model_id(app,b,trim_slice(ed_model_filter.text));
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
        .bg(th.popover).border_1().border_color(th.border).track_pointer().accessible(kgpui::Role.Menu)
        .opacity(p).centered_scale(if reduce { 1.0 } else { 0.98+0.02*p });
    el.paint_only=!open;
    el
}

fn tuning_row(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,c:ModelControls,i:i64) {
    let m=app.model_menu;
    let act=c.rows[i];
    let fast=act==MODEL_FAST;
    let on=c.tuning.fast==1;
    let name=if fast { "Fast" } else if act==MODEL_CONTEXT { "Context" } else { "Effort" };
    let focus=m.control==act || (m.keyboard && m.root_cursor==i);
    var row=kgpui::div(72000000+act).flex_row().w_full().h(32).flex_shrink_0().px(8).gap(8).items_center().rounded(8)
        .bg(if focus { th.bg_hover } else { rgba(0,0,0,0) }).hover(th.bg_hover).pressed(th.bg_active)
        .on_click(act).focus_visible(th.focus_ring);
    if fast { row=row.accessible(kgpui::Role.Switch,if on { 1 } else { 0 }); }
    else { row=row.accessible(kgpui::Role.MenuItem).aria_expanded(m.control==act); }
    let _=ui.container(parent,row,name) { u,line =>
        let _=el_label_grow(u,line,name,14,th.ink_primary,418);
        if fast {
            let pos=if on { 1.0 } else { 0.0 };
            let moving=m.fast_motion.ready && !app.reduced_motion;
            let track=lerp_rgba(th.bg_active,th.cta_blue,if moving { m.fast_motion.track } else { pos });
            let x=2.0+10.0*(if moving { m.fast_motion.thumb } else { pos });
            let _=u.container(line,kgpui::div(uid()).w(26).h(16).rounded_full().bg(track)) { v,t =>
                let _=v.child(t,kgpui::div(uid()).absolute().top(2).left(x).w(12).h(12).rounded_full().bg(c_rgb(0xffffff)));
            };
        } else {
            let value=if act==MODEL_CONTEXT { context_label(c.window) } else { str(effort_label(c.level)) };
            let _=el_nowrap(u,line,value,14,th.ink_muted,418);
            let _=el_icon(u,line,ICON_CHEVRON_RIGHT,14,th.ink_muted);
        }
    };
}

fn model_summary(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let m=app.model_menu;
    let zh=app.zh_locale;
    let b=chat_backend(app,m.owner);
    let label=model_choice_label(app,m.owner);
    let ready=model_configured(app,b) && usable_model_id(app,b,menu_model(app,m.owner,b));
    let c=model_controls(app);
    let pop=model_surface(MODEL_POPOVER,model_root_rect(app),th,app.motion.cur_model_pop,app.model_menu_open,app.reduced_motion);
    let _=ui.container(parent,pop,"Model Menu") { u,box =>
        picker_shadow(u,box,th);
        if c.count==0 {
            let note=if !ready {
                str(tr(zh,"选择已配置的模型，或在更多模型中添加。","Choose a configured model or add one in More models."))
            } else { str(backend_name(b),tr(zh," · 当前对话使用的模型"," · Model for this chat")) };
            let _=u.container(box,kgpui::div(uid()).flex_col().w_full().h(58).pt(6).px(8).flex_shrink_0().overflow_hidden()) { v,text =>
                let _=v.child(text,kgpui::div(uid()).w_full().min_w(0).text_left().text_size(14).line_height(20).font_weight(418)
                    .text_color(th.ink_primary).whitespace_normal(),note);
            };
        } else {
            for i in c.count { tuning_row(u,box,app,th,c,i); }
            let _=u.child(box,kgpui::div(uid()).h(6).flex_shrink_0());
        }
        let _=u.child(box,kgpui::div(uid()).mx(8).mb(6).h(1).flex_shrink_0().bg(th.border_subtle));
        let entry=kgpui::div(72000000+MODEL_OPEN).flex_row().w_full().h(32).px(8).gap(8).items_center().rounded(8)
            .bg(if m.choices || (m.keyboard && m.root_cursor==c.count) { th.bg_hover } else { rgba(0,0,0,0) }).hover(th.bg_hover).pressed(th.bg_active)
            .accessible(kgpui::Role.MenuItem).aria_expanded(m.choices).on_click(MODEL_OPEN).focus_visible(th.focus_ring);
        let trigger=u.container(box,entry,"Choose model") { v,row =>
            let _=el_label_grow(v,row,tr(zh,"模型","Model"),14,th.ink_primary,500);
            let _=v.child(row,kgpui::div(uid()).max_w(124).min_w(0).text_color(th.ink_muted)
                .text_size(14).line_height(20).whitespace_nowrap().truncate(),label);
            let _=el_icon(v,row,ICON_CHEVRON_RIGHT,14,th.ink_muted);
        };
        if trigger>=0 && ready { let _=u.aria_description(trigger,str(backend_name(b)," · ",model_label(app,b,menu_model(app,m.owner,b)))); }
    };
}

fn model_search(u:kgpui::Elements&,box:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let row_el=kgpui::div(uid()).flex_row().items_center().h(40).self_stretch().mx(-5).pl(13).pr(7).pb(5)
        .border_b_1().border_color(th.border_subtle).flex_shrink_0();
    let _=u.container(box,row_el) { v,row =>
        let _=el_icon(v,row,ICON_SEARCH,16,th.ink_muted);
        let _=v.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0)) { w,field =>
            let _=el_editor_box(w,field,ED_MODEL_FILTER,app,th,tr(zh,"搜索模型","Search models"),32,14,rgba(0,0,0,0),false);
        };
        if ed_model_filter.text.len>0 {
            let _=el_icon_btn(v,row,ICON_CLOSE,th,MODEL_CLEAR,false,26,12,"Clear model search");
        } else {
            let _=v.child(row,kgpui::div(uid()).w(26).flex_shrink_0());
        }
    };
}

fn model_heading(ui:kgpui::Elements&,parent:i64,y:f32,th:Theme,label:const u8[:]) {
    let _=ui.container(parent,kgpui::div(uid()).absolute().left(0).top(y).h(41).w_full().flex_col().pl(8).pr(14.5).pt(6)) { u,box =>
        let _=u.child(box,kgpui::div(uid()).h(1).w_full().bg(th.border_subtle));
        let _=u.container(box,kgpui::div(uid()).flex_row().items_center().h(34).pt(5).gap(8).w_full()) { v,row =>
            let _=el_label_grow(v,row,label,13,th.ink_muted,500);
        };
    };
}

fn model_list_item(action:i64,th:Theme,focus:bool) -> kgpui::Element {
    kgpui::div(72000000+action).flex_row().items_center().min_w(0).flex_1().h(32).gap(4).px(8).rounded(8)
        .bg(if focus { th.bg_hover } else { rgba(0,0,0,0) }).hover(th.bg_hover).pressed(th.bg_active)
        .accessible(kgpui::Role.MenuItem).on_click(action)
}

// Reserve the provider, the selection mark and the optional editor before
// laying out a long model ID. Keep the full ID in the accessible row name.
fn model_id_width(app:AppState&,name:const u8[:],current:bool,edit:bool) -> f32 {
    let scale=max(1,live_font_scale);
    var layout=kgpui::LabelLayout {..};
    let provider=if live_book.ui_faces.len>0 &&
        layout.layout_weighted(live_book.ui_faces,name,14*scale,400,-1,kgpui::Direction.Ltr) {
        ceil(layout.width/scale)+2.5
    } else { 9.0*name.len+4.0 };
    // Panel insets 2×6, row insets 8 + 14.5, and the 4pt gap between labels.
    max(1.0,model_list_origin(app).w-38.5-provider-(if edit { 24 } else { 0 })-(if current { 21 } else { 0 }))
}
fn model_option(u:kgpui::Elements&,box:i64,app:AppState&,th:Theme,i:i64,y:f32) {
    let m=app.model_menu;
    let slot=m.rows[i];
    let b=model_slot_backend(slot);
    let id=model_slot_id(app,m.owner,slot);
    let current=b==chat_backend(app,m.owner) && id==menu_model(app,m.owner,b);
    let name=backend_name(b);
    let label=model_label(app,b,id);
    let badge=model_badge(app,m.owner,b,id);
    let detail=if badge.len>0 { str(badge) } else { str(name) };
    let pinned=m.edit_target==slot;
    let edit=ed_model_filter.text.len>0 || pinned;
    let _=u.container(box,kgpui::div(uid()).absolute().left(0).top(y).flex_row().items_center().w_full().h(32)) { v,line =>
        let item=model_list_item(MODEL_ROW+slot,th,m.keyboard && i==m.cursor && m.tab_action==0).pr(14.5)
            .aria_selected(current).aria_position_in_set(i+1).aria_size_of_set(m.count);
        let _=v.container(line,item,str("Model: ",name," · ",label)) { w,row =>
            let _=w.child(row,kgpui::div(uid()).min_w(0).max_w(model_id_width(app,detail,current,edit)).text_color(th.ink_primary).text_size(14).line_height(20)
                .font_weight(418).whitespace_nowrap().truncate(),label);
            let _=el_nowrap(w,row,detail,14,th.ink_muted);
            if current {
                let _=w.child(row,kgpui::div(uid()).flex_1().min_w(0));
                let _=el_icon(w,row,ICON_CHECK,13,th.ink_muted);
            }
            let _=w.aria_description(row,str(name," · ",id));
        };
        // The normal list has one full-width target. While filtering, keep a
        // separate edit slot on every result so hover never steals a row click.
        if edit {
            if pinned || i==m.cursor {
                let _=el_icon_btn(v,line,ICON_EDIT,th,MODEL_EDIT+slot,m.tab_action==MODEL_EDIT+slot,24,12,str("Edit model: ",name),MODEL_GUTTER+slot);
            } else {
                let _=v.child(line,kgpui::div(uid()).w(24).h(24).flex_shrink_0());
            }
        }
    };
}

fn model_scroller(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,layout:ModelList) {
    let m=app.model_menu;
    let zh=app.zh_locale;
    let active=m.keyboard && m.tab_action==0;
    let _=ui.container(parent,kgpui::div(MODEL_MENU_BODY).relative().w_full().h(layout.height).overflow_hidden().flex_shrink_0()) { u,box =>
        if m.count>0 {
            let search=trim_slice(ed_model_filter.text).len>0;
            let heading=if search { tr(zh,"搜索结果","Results") } else { tr(zh,"模型","Models") };
            model_heading(u,box,layout.first-41-m.scroll,th,heading);
            for i in m.count {
                if model_row_in_bounds(layout,m,i) { model_option(u,box,app,th,i,model_offset(layout,i,m.count)-m.scroll); }
            }
        } else {
            let _=u.container(box,kgpui::div(uid()).flex_row().items_center().justify_center().h(38).w_full()) { v,row =>
                let empty=if m.configured==0 { tr(zh,"尚未配置模型","No models configured") } else { tr(zh,"未找到模型","No models found") };
                let _=el_nowrap(v,row,empty,14,th.ink_muted);
            };
        }
        let bottom=layout.more-m.scroll;
        let _=u.child(box,kgpui::div(uid()).absolute().left(8).right(14.5).top(bottom-7).h(1).bg(th.border_subtle));
        if model_row_in_bounds(layout,m,m.count) {
            let _=u.container(box,kgpui::div(uid()).absolute().left(0).top(bottom).flex_row().w_full().h(32)) { v,line =>
                let item=model_list_item(MODEL_MORE,th,m.tab_action==MODEL_MORE || (active && m.cursor==m.count));
                let _=v.container(line,item,"More models") { w,row =>
                    let _=el_label_grow(w,row,tr(zh,"更多模型","More models"),14,th.ink_muted,500);
                };
            };
        }
        if layout.limit>0 && (m.hover>=0 || m.scroll>0 || m.keyboard) {
            let scale:f32=(layout.height as f32)/(layout.height+layout.limit);
            let _=u.child(box,kgpui::div(uid()).absolute().right(0).top(scale*m.scroll).w(4).h(scale*layout.height)
                .rounded(2).bg(th.ink_faint).opacity(0.22));
        }
    };
}

fn tuning_popup(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let m=app.model_menu;
    let c=model_controls(app);
    let index=control_index(c,m.control);
    let choices=control_choices(c,m.control);
    if index<0 || choices.len==0 { return; }
    let root=model_root_rect(app);
    let w=min(200.0,max(1.0,app.viewport_w-16.0));
    let h:f32=12+32*choices.len;
    let right=root.x+root.w-4;
    let x=if right+w<=app.viewport_w-8 { right } else { root.x-w+4 };
    let rect=kgpui::Rect {clamp(x,8.0,max(8.0,app.viewport_w-w-8.0)),
        clamp(root.y+index*32,8.0,max(8.0,app.viewport_h-h-12.0)),w,h};
    let p=if app.reduced_motion { 1.0 } else { m.control_motion.value };
    let pop=model_surface(MODEL_CHOICES,rect,th,p*app.motion.cur_model_pop,app.model_menu_open,app.reduced_motion);
    let _=ui.container(parent,pop,if m.control==MODEL_EFFORT { "Effort options" } else { "Context options" }) { u,box =>
        picker_shadow(u,box,th);
        for i in choices.len {
            let act=choices[i];
            let selected=control_checked(c,act);
            let label=if m.control==MODEL_EFFORT { str(effort_label(act-MODEL_LEVEL)) }
                else { context_label(if act==MODEL_SMALL_WINDOW { c.caps.context } else { c.caps.max_context }) };
            let row=kgpui::div(72000000+act).flex_row().w_full().h(32).flex_shrink_0().px(8).gap(8).items_center().rounded(8)
                .bg(if m.keyboard && m.control_cursor==i { th.bg_hover } else { rgba(0,0,0,0) })
                .hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.MenuItem).aria_selected(selected).on_click(act);
            let _=u.container(box,row,label) { v,line =>
                let _=el_label_grow(v,line,label,14,th.ink_primary,418);
                if selected { let _=el_icon(v,line,ICON_CHECK,14,th.ink_muted); }
            };
        }
    };
}

fn model_popup(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    model_place(app);
    model_summary(ui,parent,app,th);
    let m=app.model_menu;
    if m.control!=0 && !m.choices { tuning_popup(ui,parent,app,th); return; }
    let p=if app.reduced_motion { if m.choices { 1.0 } else { 0.0 } } else { m.list_motion.value };
    if !m.choices && p<=0.001 { return; }
    let layout=model_list(app);
    var rect=model_list_origin(app);
    if m.editing>=0 { rect.h=142.0; }
    else {
        app.model_menu.scroll=clamp(m.scroll,0,layout.limit);
        rect.h=52.0+layout.height;
    }
    let fade=if m.editing>=0 { app.motion.cur_model_detail } else { 1.0-app.motion.cur_model_detail };
    let pop=model_surface(MODEL_CHOICES,rect,th,p*app.motion.cur_model_pop*(0.68+0.32*fade),
        app.model_menu_open && m.choices,app.reduced_motion);
    let _=ui.container(parent,pop,"Model choices") { u,box =>
        picker_shadow(u,box,th);
        if m.editing>=0 {
            model_editor(u,box,app,th);
        } else {
            model_search(u,box,app,th);
            model_scroller(u,box,app,th,layout);
        }
    };
}
