namespace kgame;
import std;
import kgpui;

let JUMP_CLOSE_NODE:i64=149000001;
let JUMP_FILTER_NODE:i64=149000002;
let JUMP_BACKDROP:i64=149000003;
let JUMP_CLEAR_NODE:i64=149000004;
let JUMP_FOOTER:i64=149000005;
let JUMP_STEP:f32=36;
let JUMP_HEADING:f32=24;

fn jump_top(app:AppState&) -> f32 {
    if app.viewport_h<400 { app.viewport_h*0.04 } else { min(108.0,app.viewport_h*0.115) }
}
fn jump_capacity(app:AppState&) -> i64 {
    let chrome=52.0+36.0+14.0+2.0+(if jump.scope.len>0 { 32.0 } else { 0.0 });
    let room=app.viewport_h-jump_top(app)-chrome-12.0;
    let groups=if jump.filter { 1 } else if jump.query.len==0 { 3 } else { 2 };
    var count=1;
    while count<14 && (count+1)*JUMP_STEP+min(count+1,groups)*JUMP_HEADING<=room { count++; }
    count
}

fn jump_heading(action:i64,zh:bool) -> const u8[:] {
    if jump.filter { return tr(zh,"筛选项目","Filter by project"); }
    if action>=ACT_JUMP_PROJECT && action<ACT_JUMP_SCOPE { return tr(zh,"项目","Projects"); }
    if jump.query.len>0 {
        if action==ACT_OPEN_CREATE_MODAL { return ""; }
        return tr(zh,"标签页与工作树","Tabs & worktrees");
    }
    if action>=ACT_SELECT_WT_BASE && action<ACT_REMOVE_WT_BASE { return tr(zh,"最近工作树","Recent worktrees"); }
    tr(zh,"最近对话与终端","Recent chats & terminals")
}
fn jump_status_name(b:JumpBadge,zh:bool) -> const u8[:] {
    match b {
        Question => tr(zh,"等待处理","Needs you"), Failed => tr(zh,"出错","Error"),
        Unread => tr(zh,"未读","Unread"), Busy => tr(zh,"运行中","Working"),
        Done => tr(zh,"已完成","Done"), Idle => "",
    }
}
fn jump_age(app:AppState&,act:i64) -> u8[>..] {
    var at=jump_record(act).at;
    if act>=ACT_SELECT_TAB_BASE && act<ACT_CLOSE_TAB_BASE {
        let i=find_tab_idx(app,act-ACT_SELECT_TAB_BASE);
        if i>=0 {
            let tab=app.tabs[i];
            if tab.kind==PaneKind.Terminal { at=max(at,jump_record(ACT_SELECT_SHELL+selected_shell(app,tab.id)).at); }
            if tab.kind==PaneKind.Chat { at=max(at,jump_record(ACT_SELECT_SESS_BASE+tab.session_id).at); }
        }
    }
    if at<0 { return str(""); }
    let mins=max(0,jump_last.now-at)/60000;
    let zh=app.zh_locale;
    if mins==0 { return str(tr(zh,"刚刚","now")); }
    if mins<60 { return str(mins,tr(zh," 分钟","m")); }
    if mins<1440 { return str(mins/60,tr(zh," 小时","h")); }
    str(mins/1440,tr(zh," 天","d"))
}

// KGPUI's normal truncation keeps the beginning. Reserve the filename or
// branch suffix first; never split a composed character or emoji.
fn jump_suffix(text:const u8[:],width:f32) -> u8[>..] {
    var start=0;
    var i=0;
    var used:f32=0;
    while i<text.len {
        used+=if text[i]<128 { 7.2 } else { 13.0 };
        i=kgpui::next_grapheme(text,i);
        while start<i && used>width-(if start==0 { 0.0 } else { 14.0 }) {
            used-=if text[start]<128 { 7.2 } else { 13.0 };
            start=kgpui::next_grapheme(text,start);
        }
    }
    if start>0 { str("…",text[start..]) } else { str(text) }
}

fn jump_chips(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let count=jump.scope.len;
    if count==0 { return; }
    let visible=min(count,clamp(((width-72.0)/110.0) as! i64,1,5));
    let chip_w=min(156.0,(width-30.0-(if count>visible { 48.0 } else { 0.0 }))/visible-5.0);
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).h(32).pb(6).px(15).gap(5)
        .flex_shrink_0().overflow_hidden()) { u,line =>
        for i in count-visible..count {
            let pid=jump.scope[i];
            for j in jump.projects.len {
                if jump.projects[j].id!=pid { continue; }
                let label=app.txt(jump.projects[j].name);
                let action=ACT_JUMP_REMOVE+j;
                let _=u.container(line,kgpui::div(jump_node(action)).flex_row().items_center().min_w(0).max_w(chip_w).h(23)
                    .px(7).gap(5).rounded(6).bg(th.bg_active).hover(th.pill_hover).pressed(th.pill_pressed)
                    .on_click(action),str(tr(app.zh_locale,"移除项目筛选：","Remove project filter: "),label)) { v,chip =>
                    let _=el_icon(v,chip,ICON_FOLDER,12,th.ink_muted);
                    let _=v.child(chip,kgpui::div(uid()).min_w(0).max_w(max(12.0,chip_w-48)).truncate()
                        .text_size(12).text_color(th.ink_primary),label);
                    let _=el_icon(v,chip,ICON_CLOSE,10,th.ink_muted);
                };
                break;
            }
        }
        if count>visible {
            let _=el_pill_btn(u,line,str("+",count-visible),0,th,ACT_JUMP_FILTER,false,false,23,"All project filters");
        }
    };
}

fn jump_header(ui:kgpui::Elements&,card:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let placeholder=if jump.filter { tr(zh,"搜索项目","Search projects") } else { tr(zh,"仓库/工作树","repo/worktree") };
    let _=ui.container(card,kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0()
        .border_b_1().border_color(th.border_subtle)) { u,head =>
        let _=u.container(head,kgpui::div(uid()).flex_row().items_center().h(52).w_full().min_w(0).px(14).gap(8)) { v,row =>
            let _=el_icon(v,row,ICON_SEARCH,17,th.ink_muted);
            let _=v.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0).overflow_hidden()) { a,field =>
                let _=el_editor_box(a,field,ED_SEARCH,app,th,placeholder,34,15,rgba(0,0,0,0),false);
            };
            if ed_search.text.len>0 {
                let _=el_icon_btn(v,row,ICON_CLOSE,th,ACT_JUMP_CLEAR,false,23,12,"Clear search",JUMP_CLEAR_NODE);
            }
            let _=v.container(row,kgpui::div(JUMP_FILTER_NODE).flex_row().items_center().h(27).px(6).gap(5)
                .rounded(6).flex_shrink_0().bg(if jump.filter { th.bg_active } else { rgba(0,0,0,0) })
                .hover(th.bg_hover).pressed(th.pill_pressed).aria_expanded(jump.filter)
                .on_click(ACT_JUMP_FILTER),tr(zh,"按项目筛选","Filter by project")) { a,btn =>
                let _=el_icon(a,btn,ICON_SLIDERS,13,if jump.scope.len>0 { th.codex_accent } else { th.ink_muted });
                if width>=440 { let _=el_nowrap(a,btn,tr(zh,"项目","Projects"),12,th.ink_secondary); }
                let _=el_kbd(a,btn,"Tab",th);
            };
            let _=v.container(row,kgpui::div(JUMP_CLOSE_NODE).flex_row().items_center().justify_center().h(22).px(6)
                .rounded(5).flex_shrink_0().bg(th.kbd_bg).border_1().border_color(th.border_subtle)
                .hover(th.pill_hover).pressed(th.pill_pressed).on_click(ACT_CLOSE_MODALS),
                if jump.filter { "Back to results" } else { "Close Palette" }) { a,btn =>
                let _=el_nowrap(a,btn,"Esc",11,th.ink_muted,500);
            };
        };
        jump_chips(u,head,app,th,width);
    };
}

fn jump_row(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32,i:i64,first:i64) {
    let r=app.pick_rows[i];
    let item=picker_text(app,r.label);
    let create=r.action==ACT_OPEN_CREATE_MODAL;
    let name=if create { str(tr(app.zh_locale,"新建工作树 “","Create worktree “"),item,"”") } else { str(item) };
    let detail=picker_text(app,r.detail);
    let selected=i==app.palette_selected;
    let more=r.action==ACT_JUMP_RECENT || r.action==ACT_JUMP_TABS || r.action==ACT_JUMP_TREES;
    let index=r.action-ACT_JUMP_SCOPE;
    let checked=jump.filter && (if r.action==ACT_JUMP_ALL { jump.scope.len==0 }
        else { index>=0 && index<jump.projects.len && jump_scope_index(jump.projects[index].id)>=0 });
    let badge=jump_badge(app,r.action);
    let age=jump_age(app,r.action);
    let _=ui.container(parent,kgpui::div(jump_node(r.action)).flex_row().items_center().gap(9).w_full().min_w(0)
        .h(JUMP_STEP-2).mx(0).px(10).rounded(8).flex_shrink_0().overflow_hidden()
        .bg(if selected { th.bg_active } else { rgba(0,0,0,0) }).hover(if selected { th.bg_active_hover } else { th.bg_hover }).pressed(th.pill_pressed)
        .accessible(kgpui::Role.MenuItem).aria_selected(if jump.filter { checked } else { selected })
        .aria_size_of_set(app.pick_rows.len).aria_position_in_set(i+1).on_click(jump_click(i-first)),name) { u,row =>
        let _=u.aria_description(row,str(detail," ",jump_status_name(badge,app.zh_locale)," ",age,
            if i<jump.shortcuts { str(" ⌘",i+1) } else { str("") }));
        let _=el_icon(u,row,r.icon,16,if selected { th.ink_secondary } else { th.ink_muted });
        let _=el_label_grow(u,row,name,if more { 13 } else { 14 },if more { th.ink_secondary } else { th.ink_primary },
            if selected { 500 } else { 418 });
        if badge==JumpBadge.Busy { let _=el_spinner(u,row,13,th.working); }
        else if badge==JumpBadge.Question { let _=el_icon(u,row,ICON_HELP,14,th.needs_you); }
        else if badge==JumpBadge.Failed { let _=el_status_dot(u,row,AgentStatus.Error,th); }
        else if badge==JumpBadge.Unread { let _=el_status_dot(u,row,AgentStatus.Ready,th); }
        else if badge==JumpBadge.Done { let _=el_icon(u,row,ICON_CHECK,13,th.ready); }
        if !create && detail.len>0 && (width>=364 || more) {
            let chip=r.icon==ICON_TERMINAL || r.icon==ICON_BROWSER;
            let space=width*(if width<460 { 0.24 } else { 0.32 });
            let suffix=jump_suffix(detail,space);
            let _=u.container(row,kgpui::div(uid()).flex_row().items_center().h(20).min_w(0).max_w(space+12)
                .px(if chip { 6 } else { 0 }).rounded(5).bg(if chip { th.bg_hover } else { rgba(0,0,0,0) })) { v,box =>
                let _=v.child(box,kgpui::div(uid()).min_w(0).max_w(space).truncate().text_size(12).text_color(th.ink_muted),suffix);
            };
        }
        if age.len>0 && width>=508 { let _=el_nowrap(u,row,age,11,th.ink_faint); }
        if checked { let _=el_icon(u,row,ICON_CHECK,14,th.ink_primary); }
        if i<jump.shortcuts { let _=el_kbd(u,row,str("⌘",i+1),th); }
        else if selected { let _=el_nowrap(u,row,"↵",13,th.ink_muted); }
    };
}

fn jump_footer(ui:kgpui::Elements&,card:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let _=ui.container(card,kgpui::div(JUMP_FOOTER).flex_row().items_center().gap(5).w_full().h(36)
        .flex_shrink_0().px(13).border_t_1().border_color(th.border_subtle)) { u,bar =>
        for n in 0..2 {
            let _=u.container(bar,kgpui::div(149000010+n).w(21).h(21).flex_row().items_center().justify_center()
                .rounded(5).bg(th.kbd_bg).hover(th.pill_hover).pressed(th.pill_pressed).flex_shrink_0()
                .on_click(if n==0 { ACT_PICK_PREV } else { ACT_PICK_NEXT }),
                if n==0 { "Previous result" } else { "Next result" }) { v,key =>
                let _=el_nowrap(v,key,if n==0 { "↑" } else { "↓" },12,th.ink_muted);
            };
        }
        if width>=370 { let _=el_nowrap(u,bar,tr(zh,"选择","Navigate"),12,th.ink_muted); }
        let _=el_label_grow(u,bar,str("  ",app.palette_selected+1," / ",app.pick_rows.len),11,th.ink_faint);
        if app.palette_selected>=0 && app.palette_selected<app.pick_rows.len {
            let a=app.pick_rows[app.palette_selected].action;
            let label=if jump.filter { tr(zh,"切换筛选","Toggle filter") }
                else if a>=ACT_JUMP_RECENT && a<=ACT_JUMP_TREES { tr(zh,"查看更多","See more") }
                else if a==ACT_OPEN_CREATE_MODAL { tr(zh,"继续","Continue") } else { tr(zh,"跳转","Jump") };
            let _=el_nowrap(u,bar,label,12,th.ink_secondary);
            let _=el_kbd(u,bar,"↵",th);
        }
    };
}

fn build_jump_palette(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,p:f32) {
    let width=min(632.0,app.viewport_w-(if app.viewport_w<500 { 20.0 } else { 40.0 }));
    let first=jump_start(app);
    let end=min(first+jump_capacity(app),app.pick_rows.len);
    var scrim_el=kgpui::div(uid()).absolute().top(0).left(0).size_full().flex_col().items_center()
        .pt(jump_top(app)-6.0*(1-p)).opacity(p).bg(th.scrim);
    scrim_el.paint_only=!app.palette_open;
    let _=ui.container(parent,scrim_el) { u,scrim =>
        var dismiss=kgpui::div(JUMP_BACKDROP).absolute().top(0).left(0).size_full()
            .accessible(kgpui::Role.Region).on_click(ACT_JUMP_DISMISS,false);
        dismiss.cursor=kgpui::CursorStyle.Arrow;
        let _=u.child(scrim,dismiss,"","Dismiss Command Palette");
        let panel=el_safe_shadow(kgpui::div(JUMP_PANEL).relative().flex_col().w(width).min_w(0).rounded(14).overflow_hidden()
            .bg(th.dialog_surface).border_1().border_color(th.border_strong), width, min(580.0, app.viewport_h), 18.0, 32.0, -8.0, 0.28).track_pointer()
            .centered_scale(if app.reduced_motion { 1.0 } else { 0.98+0.02*p }).accessible(kgpui::Role.Dialog);
        let _=u.container(scrim,panel,"Command Palette Dialog") { v,card =>
            jump_header(v,card,app,th,width);
            let _=v.container(card,kgpui::div(uid()).flex_col().w_full().min_w(0).p(7).gap(2).flex_shrink_0()) { a,list =>
                for i in first..end {
                    let heading=jump_heading(app.pick_rows[i].action,app.zh_locale);
                    if heading.len>0 && (i==first || heading!=jump_heading(app.pick_rows[i-1].action,app.zh_locale)) {
                        let _=a.container(list,kgpui::div(uid()).flex_row().items_center().w_full().h(JUMP_HEADING-2).px(10)) { b,line =>
                            let _=el_label_grow(b,line,heading,12,th.ink_muted,500);
                        };
                    }
                    jump_row(a,list,app,th,width,i,first);
                }
                if end==0 {
                    let _=a.container(list,kgpui::div(uid()).flex_row().w_full().h(52).items_center().justify_center()) { b,box =>
                        let _=el_nowrap(b,box,tr(app.zh_locale,"没有匹配结果","No matching results"),14,th.ink_muted);
                    };
                }
            };
            jump_footer(v,card,app,th,width);
        };
    };
}
