namespace kgame;
import kgpui;
import kgpui.desktop;
import std;
import math;

let CHAT_FADE_TOP:i64=74640000;
let CHAT_FADE_BOTTOM:i64=74640100;
let CHAT_FLOAT_ROW:i64=74640200;
let CHAT_JUMP_NODE:i64=74640300;
let CHAT_GIT_PILL:i64=74640400;
let CHAT_GIT_MENU:i64=74640500;
let CHAT_DOCK_GUARD:i64=74640600;
let CHAT_GIT_PRIMARY:i64=74640700;
let ACT_CHAT_GIT_MENU:i64=6700;
let ACT_CHAT_GIT_PRIMARY:i64=6740;
let ACT_CHAT_GIT_CHOICE:i64=6780;
let GROK_POP_GIT:i64=12;
let CHAT_FADE_ASSET:i64=806110;

// A tinted alpha ramp uses one quad per edge. Reuse both tiny textures at
// every viewport width and scale, even during inertial trackpad scrolling.
fn upload_chat_fades(images:desktop::Images&) -> bool {
    for edge in 0..2 {
        var pixels:u8[1024]=[255;1024];
        for y in 0..256 { pixels[4*y+3]=(if edge==0 { 255-y } else { y }) as! u8; }
        if !images.upload_asset(kgpui::Asset {CHAT_FADE_ASSET+edge,1,1,256},pixels) { return false; }
    }
    true
}

let PAINT_CHAT_SCROLL:i64=82;
let PAINT_CHAT_FADE:i64=83;
fn register_chat_paint(id:i64,g:i64,edge:i64,color:kgpui::Rgba) {
    let idx=paint_slots.len;
    paint_slots.push(PaintSlot {node_id:id,kind:if edge<0 { PAINT_CHAT_SCROLL } else { PAINT_CHAT_FADE },
        a:g,b:edge,color:color,..});
    let _=paint_index.insert(id,idx);
}

fn chat_edge_layers(ui:kgpui::Elements&,parent:i64,th:Theme,g:i64,overlap:f32) {
    register_chat_paint(scroll_id_for_group(g),g,-1,th.bg_canvas);
    for edge in 0..2 {
        let id=(if edge==0 { CHAT_FADE_TOP } else { CHAT_FADE_BOTTOM })+g;
        var box=kgpui::div(id).absolute().left(0).w_full();
        box=if edge==0 { box.top(0).h(32) } else { box.bottom(0).h(140+overlap) };
        let _=ui.child(parent,box);
        register_chat_paint(id,g,edge,th.bg_canvas);
    }
    if overlap>0 {
        // The actual composer follows this guard in paint order. A click on
        // its margins must not activate a transcript link underneath.
        let _=ui.child(parent,kgpui::div(CHAT_DOCK_GUARD+g).absolute().left(0).bottom(0).w_full().h(overlap).track_pointer());
    }
}

fn chat_git_default(app:AppState&) -> i64 {
    let wi=find_worktree_idx(app,app.active_worktree_id);
    if wi<0 { return -1; }
    let branch=app.txt(app.worktrees[wi].branch);
    if (branch=="main" || branch=="master") && chat_git_enabled(app,0) { return 0; }
    if chat_git_enabled(app,4) { 4 } else { -1 }
}
fn chat_git_label(choice:i64,zh:bool) -> const u8[:] {
    if choice==0 { return tr(zh,"创建分支并提交","Create branch and commit"); }
    if choice==2 { return tr(zh,"创建分支","Create branch"); }
    tr(zh,"提交","Commit")
}
fn chat_git_available(app:AppState&,group:i64) -> bool {
    let sid=model_owner(app);
    app.top_view==TopView.Workspace && group==app.focused_group && sid>=0 && app.composer_session==sid &&
        !app.apps_fullscreen && !session_running(app,sid) && !task_review_open(app,sid) &&
        chat_changes(app).count>0 && chat_git_default(app)>=0
}
fn chat_git_choices(app:AppState&) {
    let primary=chat_git_default(app);
    for choice in [0,2,4] {
        if choice!=primary && chat_git_enabled(app,choice) { workspace_rows.push(ACT_CHAT_GIT_CHOICE+choice); }
    }
}
fn chat_git_dispatch(app:AppState&,act:i64,now:i64) -> i64 {
    let menu=act<ACT_CHAT_GIT_PRIMARY;
    let group=act-(if menu { ACT_CHAT_GIT_MENU } else { ACT_CHAT_GIT_PRIMARY });
    if !chat_git_available(app,group) { return -1; }
    if menu { grok_pop_open_kind(app,GROK_POP_GIT,now); return 0; }
    if grok_pop_open() { return -1; }
    if chat_git_prepare(app,chat_git_default(app),now) { 0 } else { -1 }
}

let PLAN_PREVIEW_CARD:i64=74640900;
let PLAN_TOGGLE:i64=74641000;
let PLAN_BUILD:i64=74641100;

fn plan_toggle(app:AppState&,group:i64,mi:i64) -> ChatCommand {
    ChatCommand {owner:chat_owner(app,group,app.messages[mi],-1),op:ChatOp.TogglePlan,..}
}
fn local_plan_available(app:AppState&,mi:i64) -> bool {
    if mi<0 || mi>=app.messages.len { return false; }
    let m=app.messages[mi];
    let si=find_session_idx(app,m.session_id);
    if si<0 || m.session_id!=app.composer_session || mi!=latest_plan(app,m.session_id) { return false; }
    let s=app.sessions[si];
    !s.archived && !s.multitask && !s.canvas_pending && s.draft_mode==DraftMode.Normal &&
        s.kar_turns==m.kar_turn && s.permission!=PermissionMode.PlanOnly && s.worktree_id==app.active_worktree_id
}
fn plan_build_button(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,id:i64,act:i64,detail:bool) {
    let color=c_rgb(0xc77a0f);
    let button=kgpui::div(id).flex_row().items_center().justify_center().h(if detail { 28 } else { 24 })
        .px(10).rounded(if detail { 8 } else { 12 }).flex_shrink_0().bg(color).hover(c_rgb(0xd88917))
        .pressed(c_rgb(0xb26b0b)).focus_visible(th.focus_ring).on_click(act);
    let label=tr(app.zh_locale,"在本地构建","Build locally");
    let _=ui.container(parent,button,label) { u,b =>
        let _=el_nowrap(u,b,label,14,c_rgb(0xffffff),500);
    };
}
fn chat_plan_body(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,o:ChatOwner,body:const u8[:]) {
    let open=chat_bind(ChatCommand {owner:o,op:ChatOp.OpenPlan,..});
    let box=kgpui::div(CHAT_CONTROL+open).flex_row().w_full().min_w(0).items_center().h(68).pl(8).pr(6)
        .rounded(12).border_1().border_color(if th.dark { c_rgb(0x343434) } else { th.border })
        .bg(if th.dark { c_rgb(0x191919) } else { th.popover }).hover(th.bg_hover).pressed(th.bg_active)
        .focus_visible(th.focus_ring).on_click(open);
    let _=ui.container(parent,box,"View plan") { u,line =>
        let _=u.container(line,kgpui::div(uid()).flex_col().min_w(0).flex_1().gap(2)) { v,col =>
            let _=v.child(col,kgpui::div(uid()).text_left().text_size(14).line_height(20).text_color(th.ink_muted).truncate(),
                tr(app.zh_locale,"已创建计划","Created plan"));
            let _=v.child(col,kgpui::div(uid()).text_left().text_size(15).line_height(22).text_color(th.ink_primary).truncate(),
                plan_excerpt(body,false));
        };
        let _=el_icon(u,line,ICON_CHEVRON_RIGHT,14,th.ink_faint);
    };
}
fn chat_plan_preview(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,g:i64,mi:i64,pane_w:f32,overlap:f32,toggle:i64) {
    let m=app.messages[mi];
    let body=app.txt(m.body);
    let o=chat_owner(app,g,m,-1);
    let open=chat_bind(ChatCommand {owner:o,op:ChatOp.OpenPlan,..});
    let frame=kgpui::div(uid()).absolute().bottom(overlap+38).left(0).w_full().h(128)
        .px(composer_inset(pane_w)).flex_row().items_center().justify_center();
    let _=ui.container(parent,frame) { u,outer =>
        let box=kgpui::div(PLAN_PREVIEW_CARD+g).w_full().max_w(chat_column_limit(app)).min_w(0).h(128).flex_col()
            .px(11).pt(5).pb(11).rounded(12).border_1().border_color(if th.dark { c_rgb(0x393939) } else { th.border })
            .bg(th.bg_composer).track_pointer();
        let _=u.container(outer,box,"Plan preview") { v,col =>
            let _=v.container(col,kgpui::div(uid()).w_full().min_w(0).flex_row().items_center().h(24)) { a,row =>
                let _=a.child(row,kgpui::div(uid()).flex_1().min_w(0).text_size(14).line_height(22)
                    .text_color(th.ink_secondary).truncate().on_click(open).text_left(),tr(app.zh_locale,"查看计划","View plan"));
                let _=a.container(row,kgpui::div(uid()).w(24).h(24).mr(-6).rounded(6).items_center().justify_center()
                    .hover(th.bg_hover).pressed(th.bg_active).on_click(toggle),"Collapse plan") { b,minus =>
                    let _=b.child(minus,kgpui::div(uid()).w(10).h(1).rounded_full().bg(th.ink_muted));
                };
            };
            let _=v.child(col,kgpui::div(uid()).w_full().text_size(15).line_height(22).text_color(th.ink_primary)
                .truncate().on_click(open).text_left(),plan_excerpt(body,false));
            let _=v.child(col,kgpui::div(uid()).w_full().text_size(13).line_height(22).text_color(th.ink_secondary)
                .truncate().on_click(open).text_left(),plan_excerpt(body,true));
            if local_plan_available(app,mi) {
                let build=chat_bind(ChatCommand {owner:o,op:ChatOp.BuildPlan,..});
                let _=v.container(col,kgpui::div(uid()).w_full().flex_row().justify_end().mt(18).h(24)) { a,row =>
                    plan_build_button(a,row,app,th,PLAN_BUILD+g,build,false);
                };
            }
        };
    };
}

fn chat_dock_row(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,g:i64,pane_w:f32,overlap:f32,git:bool,proposal:i64= -1) {
    let jump=(app.chat_off_bottom_mask & (1<<g))!=0;
    if !git && !jump && proposal<0 { return; }
    let zh=app.zh_locale;
    let ink=if th.dark { c_rgb(0xbbbbbb) } else { th.ink_secondary };
    let bg=if th.dark { c_rgb(0x1f1f1f) } else { th.popover };
    let border=if th.dark { c_rgb(0x393939) } else { th.border };
    var toggle=0;
    var expanded=false;
    if proposal>=0 {
        let cmd=plan_toggle(app,g,proposal);
        toggle=chat_bind(cmd);
        expanded=!chat_folded(cmd);
        if expanded { chat_plan_preview(ui,parent,app,th,g,proposal,pane_w,overlap,toggle); }
    }
    let row=kgpui::div(CHAT_FLOAT_ROW+g).absolute().bottom(overlap+2).left(0).w_full().h(28)
        .px(composer_inset(pane_w)).flex_row().items_center().justify_center();
    let _=ui.container(parent,row) { u,wrap =>
        let _=u.container(wrap,kgpui::div(uid()).w_full().max_w(chat_column_limit(app)).min_w(0).h(28).flex_row().items_center().gap(4)) { v,line =>
            if toggle>0 {
                let chip=kgpui::div(PLAN_TOGGLE+g).flex_row().items_center().h(28).px(10).rounded_full()
                    .bg(if expanded { th.pill_bg } else { bg }).border_1().border_color(if expanded { th.border_strong } else { border })
                    .hover(th.pill_hover).pressed(th.pill_pressed).aria_expanded(expanded).on_click(toggle);
                let _=v.container(line,chip,"Toggle plan") { a,pill =>
                    let _=el_nowrap(a,pill,tr(zh,"计划","Plan"),14,if expanded { th.ink_primary } else { ink },418);
                };
            }
            if git {
                let choice=chat_git_default(app);
                let w=if choice==0 { if zh { 137.0 } else { 222.0 } } else if zh { 68.0 } else { 97.0 };
                let pill=kgpui::div(CHAT_GIT_PILL+g).flex_row().items_center().h(28).w(w).min_w(0).rounded_full()
                    .bg(bg).border_1().border_color(border).overflow_hidden();
                let _=v.container(line,pill) { a,body =>
                    // The scissor is rectangular. Match the inner rim of the
                    // 28 px pill on both painted states, leaving the join flat.
                    let radius:f32=13;
                    let label=chat_git_label(choice,zh);
                    let _=a.container(body,kgpui::div(CHAT_GIT_PRIMARY+g).flex_1().min_w(0).h(26).flex_row().items_center()
                        .pl(10).rounded_l(radius).hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring)
                        .on_click(ACT_CHAT_GIT_PRIMARY+g),chat_git_label(choice,false)) { b,action =>
                        let _=el_label_grow(b,action,label,14,ink,418,-0.125);
                    };
                    let open=grok_pop.kind==GROK_POP_GIT && grok_pop.group==g;
                    let _=a.container(body,kgpui::div(CHAT_GIT_MENU+g).w(26).h(26).pr(3).flex_shrink_0().flex_row().items_center()
                        .justify_center().rounded_r(radius).bg(if open { th.bg_hover } else { rgba(0,0,0,0) }).hover(th.bg_hover)
                        .pressed(th.bg_active).focus_visible(th.focus_ring).aria_expanded(open)
                        .accessible(kgpui::Role.ComboBox).on_click(ACT_CHAT_GIT_MENU+g),"Git actions") { b,btn =>
                        let _=el_icon(b,btn,ICON_CHEVRON_DOWN,15,th.ink_muted);
                    };
                };
            }
            if jump {
                let _=v.container(line,kgpui::div(CHAT_JUMP_NODE+g).flex_row().items_center().justify_center().w(28).h(28)
                    .flex_shrink_0().rounded_full().bg(bg).border_1().border_color(border)
                    .hover(th.pill_hover).pressed(th.pill_pressed).focus_visible(th.focus_ring)
                    .on_click(ACT_CHAT_SCROLL_END+g),"Scroll to bottom") { a,button =>
                    let _=el_icon(a,button,ICON_ARROW_DOWN,16,ink);
                };
            }
        };
    };
}
