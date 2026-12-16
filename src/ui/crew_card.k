namespace kgame;
import kgpui;
import std;

// Keep the model in the header when there is no worker role to show.
fn crew_card_footer(item:CrewItem) -> bool {
    item.branch.len>0 || (item.role.len>0 && item.model.len>0)
}

fn crew_card_height(item:CrewItem) -> f32 {
    var height:f32=70;
    if item.detail.len>0 { height+=24; }
    if crew_card_footer(item) { height+=24; }
    height
}

fn crew_card_tone(item:CrewItem,th:Theme) -> kgpui::Rgba {
    if item.state==CrewState.Failed { return th.danger; }
    if item.state==CrewState.Approval || item.state==CrewState.BudgetLimited { return th.needs_you; }
    if item.lane==1 { return th.working; }
    if item.lane==2 { return th.ready; }
    th.ink_muted
}

fn crew_card_model(ui:kgpui::Elements&,row:i64,th:Theme,provider:ProviderKind,name:const u8[:]) {
    let _=el_icon(ui,row,provider_icon(provider),15,provider_color(provider,th));
    let _=el_label_grow(ui,row,name,12,th.ink_secondary,500);
}

fn crew_card(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,item:CrewItem,act:i64,width:f32) {
    let title=if item.title.len>0 { app.txt(item.title) } else { app.txt(item.objective) };
    let role=app.txt(item.role);
    let model=model_label(app,provider_to_backend(item.provider),app.txt(item.model));
    let detail=app.txt(item.detail);
    let branch=app.txt(item.branch);
    let status=crew_status(item,app.zh_locale);
    let tone=crew_card_tone(item,th);
    let compact=width<280;
    let edge=if item.lane==1 { lerp_rgba(th.border,tone,0.20) } else { th.border };
    var box=kgpui::div(if act>0 { act } else { uid() }).flex_col().w_full().min_w(0)
        .h(crew_card_height(item)).flex_shrink_0().overflow_hidden().gap(6).py(11).px(if compact { 10 } else { 12 })
        .rounded(RADIUS_MD).border_1().border_color(edge).bg(th.bg_surface);
    if act>0 {
        box=box.hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring)
            .accessible(kgpui::Role.Button).on_click(act);
    } else {
        box=box.accessible(kgpui::Role.Group);
    }
    let name=if act>0 { str("Open task: ",title) } else { str(title) };
    let _=ui.container(parent,box,name) { u,card =>
        // Retain full labels for assistive technology while the view elides by glyph cluster.
        var description=str(status);
        sidebar_detail(description,role);
        if model.len>0 {
            sidebar_detail(description,provider_name(item.provider));
            sidebar_detail(description,model);
        }
        sidebar_detail(description,detail);
        sidebar_detail(description,branch);
        let _=u.aria_description(card,description);
        let _=u.container(card,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0)
            .h(22).gap(6).flex_shrink_0()) { v,row =>
            if role.len>0 {
                let _=el_icon(v,row,ICON_AGENT_TASK,14,th.ink_muted);
                let _=el_label_grow(v,row,role,12,th.ink_secondary,500);
            } else if model.len>0 {
                crew_card_model(v,row,th,item.provider,model);
            }
            let _=v.container(row,kgpui::div(uid()).flex_row().items_center().flex_shrink_0()
                .h(21).px(7).gap(4).rounded(6).bg(lerp_rgba(th.bg_surface,tone,0.10))) { w,pill =>
                if item.lane==1 { let _=el_spinner(w,pill,12,tone,SPINNER_CHAT); }
                else if item.lane==2 { let _=el_icon(w,pill,ICON_CHECK,12,tone); }
                else { let _=w.child(pill,kgpui::div(uid()).w(6).h(6).rounded_full().bg(tone).flex_shrink_0()); }
                let _=el_nowrap(w,pill,status,11,tone,500);
            };
        };
        let _=u.child(card,kgpui::div(uid()).w_full().min_w(0).h(20).flex_shrink_0().text_left()
            .text_size(if compact { 14 } else { 15 }).font_weight(550).line_height(20).text_color(th.ink_primary).truncate(),title);
        if detail.len>0 {
            let _=u.child(card,kgpui::div(uid()).w_full().min_w(0).h(18).flex_shrink_0().text_left()
                .text_size(13).line_height(18).text_color(th.ink_secondary).truncate(),detail);
        }
        if crew_card_footer(item) {
            let _=u.container(card,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0)
                .h(18).gap(6).flex_shrink_0()) { v,row =>
                if role.len>0 && model.len>0 { crew_card_model(v,row,th,item.provider,model); }
                if branch.len>0 {
                    let _=el_icon(v,row,ICON_BRANCH,13,th.ink_muted);
                    let _=el_label_grow(v,row,branch,12,th.ink_muted);
                }
            };
        }
    };
}
