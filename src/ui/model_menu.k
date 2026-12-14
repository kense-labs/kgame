namespace kwrok;
import kgpui;
import std;
import math;

fn chat_popup(id:i64,anchor:kgpui::Rect,height:f32,app:AppState&,th:Theme,p:f32,max_width:f32=320,open:bool=true) -> kgpui::Element {
    let compact=id==MODEL_POPOVER || id==PERMISSION_POPOVER;
    let w=min(max_width,app.viewport_w-20.0);
    let x=clamp(if id==PERMISSION_POPOVER { anchor.x } else { anchor.x+anchor.w-w },10.0,app.viewport_w-w-10.0);
    let y=if id==MODEL_POPOVER && app.model_menu.side>0 {
        clamp(anchor.y+anchor.h+7,8.0,max(8.0,app.viewport_h-height-8.0))
    } else { menu_y(anchor,height,app.viewport_h,1) };
    let opens_down = (id==MODEL_POPOVER && app.model_menu.side>0) || (anchor.y-height < 15.0);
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
    let ok=model_id_ok(trim_slice(ed_model_filter.text));
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().gap(6).h(34).w_full()) { u,row =>
        let _=el_icon_btn(u,row,ICON_ARROW_LEFT,th,MODEL_BACK,false,26,14,"Back to models");
        let _=el_label_grow(u,row,backend_name(b),FS_SMALL,th.ink_primary,500);
        let _=el_icon_btn(u,row,ICON_CLOSE,th,ACT_CLOSE_POPOVERS,false,26,13,"Close models");
    };
    let _=el_editor_box(ui,parent,ED_MODEL_FILTER,app,th,tr(zh,"模型 ID","Model ID"),32,FS_SMALL);
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().h(28).px(6).w_full()) { u,row =>
        let _=el_label_grow(u,row,if ok { tr(zh,"仅用于当前对话","Applies to this chat only") } else { tr(zh,"请输入有效的模型 ID，不能包含空格","Enter a valid model ID without spaces") },FS_XS,if ok { th.ink_muted } else { th.amber });
    };
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().justify_between().h(36).w_full()) { u,row =>
        let _=el_pill_btn(u,row,tr(zh,"恢复默认","Use default"),0,th,MODEL_DEFAULT,false,false,28,"Use default model");
        let _=el_pill_btn(u,row,tr(zh,"应用","Apply"),0,th,if ok { MODEL_APPLY } else { 0 },ok,false,28,"Apply model");
    };
}

fn model_search(u:kgpui::Elements&,box:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    var row_el = kgpui::div(uid()).flex_row().items_center().h(34).w_full().pl(8);
    if app.model_menu.side > 0 { row_el = row_el.border_b_1().border_color(th.border_subtle); }
    else { row_el = row_el.border_t_1().border_color(th.border_subtle); }
    let _=u.container(box,row_el) { v,row =>
        let _=el_icon(v,row,ICON_SEARCH,14,th.ink_muted);
        let _=v.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0)) { w,field =>
            let _=el_editor_box(w,field,ED_MODEL_FILTER,app,th,tr(zh,"搜索模型","Search models"),30,FS_SMALL,rgba(0,0,0,0),false);
        };
        if ed_model_filter.text.len>0 {
            let _=el_icon_btn(v,row,ICON_CLOSE,th,MODEL_CLEAR,false,26,12,"Clear model search");
        } else {
            let _=el_icon_btn(v,row,ICON_CLOSE,th,ACT_CLOSE_POPOVERS,false,26,12,"Close models");
        }
    };
}

fn model_disclosure(u:kgpui::Elements&,box:i64,app:AppState&,th:Theme) {
    let m=app.model_menu;
    let zh=app.zh_locale;
    let toggle=if m.expanded { MODEL_FEWER } else { MODEL_MORE };
    let label=if m.expanded { tr(zh,"收起","Show fewer") } else { tr(zh,"更多模型","More models") };
    let hidden=max(0, m.count - m.primary);
    let _=u.container(box,kgpui::div(72000000+toggle).flex_row().items_center().gap(8).px(8).h(32).rounded(6).w_full()
        .hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.Button).aria_expanded(m.expanded).on_click(toggle),if m.expanded { "Fewer models" } else { "More models" }) { v,row =>
        let _=el_icon(v,row,if m.expanded { ICON_CHEVRON_DOWN } else { ICON_CHEVRON_RIGHT },14,th.ink_muted);
        let _=el_label_grow(v,row,label,FS_SMALL,th.ink_secondary);
        if !m.expanded && hidden > 0 {
            let _=el_nowrap(v,row,str(hidden),FS_XS,th.ink_faint,500);
        }
    };
}

fn model_popup(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    model_place(app);
    model_scroll_to_cursor(app);
    let m=app.model_menu;
    let zh=app.zh_locale;
    let count=model_count(app);
    let end=min(count,m.first+model_capacity(app));
    let height=if m.editing>=0 { 140.0 } else { model_footer_height(app)+32.0*max(1,end-m.first) };
    let fade=if m.editing>=0 { app.motion.cur_model_detail } else { 1.0-app.motion.cur_model_detail };
    let pop=chat_popup(MODEL_POPOVER,app.model_anchor,height,app,th,app.motion.cur_model_pop,230,app.model_menu_open)
        .opacity(app.motion.cur_model_pop*(0.68+0.32*fade));
    let _=ui.container(parent,pop,"Model Menu") { u,box =>
        let opacity:f32=if th.dark { 0.18 } else { 0.09 };
        let _=u.set_shadows(box,[kgpui::elevation(3,8,0,opacity),kgpui::elevation(2,5,0,opacity),kgpui::elevation(1,1,0,opacity)]);
        if m.editing>=0 {
            model_editor(u,box,app,th);
        } else {
            if m.side>0 { model_search(u,box,app,th); }
            if count==0 {
                let _=u.container(box,kgpui::div(uid()).flex_row().items_center().justify_center().h(32).w_full()) { v,row =>
                    let _=el_nowrap(v,row,tr(zh,"未找到模型","No models found"),FS_SMALL,th.ink_muted);
                };
            }
            let current=chat_backend(app,m.owner);
            // Grow away from the trigger without putting a model under the
            // pointer that just opened More models.
            let disclosure=if m.side>0 && m.expanded { min(m.first+m.primary,end) } else { end };
            for i in m.first..end {
                if m.count>m.primary && i==disclosure { model_disclosure(u,box,app,th); }
                let b=m.rows[i];
                let id=menu_model(app,m.owner,b);
                let name=backend_name(b);
                let ready=backend_is_ready(app,b);
                let ink=if ready || b==current { th.ink_primary } else { th.ink_muted };
                let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().h(32)) { v,line =>
                    let item=menu_line(th,i==m.cursor,MODEL_ROW+b).aria_selected(b==current).aria_position_in_set(i+1).aria_size_of_set(count);
                    let _=v.container(line,item,str("Model: ",name," · ",id)) { w,row =>
                        let _=el_icon(w,row,provider_icon(backend_to_provider(b)),14,if ready { provider_color(backend_to_provider(b), th) } else { ink });
                        let _=el_label_grow(w,row,id,FS_SMALL,ink,if b==current { 500 } else { 400 });
                        if b>=6 {
                            let _=w.container(row,kgpui::div(uid()).flex_row().items_center().justify_center().h(16).px(4).rounded(4).bg(th.pill_bg).flex_shrink_0()) { c,tag =>
                                let _=el_nowrap(c,tag,"CLI",10,th.ink_muted,500);
                            };
                        }
                        if b==current { let _=el_icon(w,row,ICON_CHECK,14,th.ink_primary); }
                        let _=w.aria_description(row,str(name,if ready { "" } else { tr(zh," · 未配置"," · Setup required") }));
                    };
                    // The edit slot is never part of the selection target. Moving
                    // the pointer across it cannot replace a model click with Edit.
                    if i==m.cursor {
                        let _=el_icon_btn(v,line,ICON_EDIT,th,MODEL_EDIT+b,false,24,12,str("Edit model: ",name),MODEL_GUTTER+b);
                    } else {
                        let _=v.child(line,kgpui::div(uid()).w(24).h(24).flex_shrink_0());
                    }
                };
            }
            if end-m.first<count {
                let unit:f32=32.0*(end-m.first)/count;
                let _=u.child(box,kgpui::div(uid()).absolute().right(1).top((if m.side>0 { 39.0 } else { 5.0 })+unit*m.first).w(2).h(unit*(end-m.first))
                    .rounded(1).bg(th.ink_faint).opacity(0.65),"");
            }
            if m.count>m.primary && disclosure==end { model_disclosure(u,box,app,th); }
            let _=u.child(box,kgpui::div(uid()).mx(8).my(4).h(1).bg(th.border),"");
            let _=u.container(box,kgpui::div(uid()).flex_row().items_center().gap(8).px(8).h(32).rounded(6).w_full()
                .hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.Button).on_click(MODEL_CONFIG),"Configure Providers") { v,row =>
                let _=el_icon(v,row,ICON_SETTINGS,14,th.ink_muted);
                let _=el_label_grow(v,row,tr(zh,"配置服务商","Configure providers"),FS_SMALL,th.ink_secondary);
            };
            if m.side<0 { model_search(u,box,app,th); }
        }
    };
}
