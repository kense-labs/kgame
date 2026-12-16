namespace kgame;
import std;
import math;
import kgpui;

fn flow_repeat(zh:bool,i:i64) -> const u8[:] {
    let names=[tr(zh,"每小时","Hourly"),tr(zh,"每天","Daily"),tr(zh,"工作日","Weekdays"),tr(zh,"每周","Weekly")];
    names[i]
}
fn flow_day(zh:bool,i:i64) -> const u8[:] {
    let names=[tr(zh,"周日","Sun"),tr(zh,"周一","Mon"),tr(zh,"周二","Tue"),tr(zh,"周三","Wed"),tr(zh,"周四","Thu"),tr(zh,"周五","Fri"),tr(zh,"周六","Sat")];
    names[i]
}
fn flow_schedule(zh:bool,a:Automation) -> u8[>..] {
    if a.cadence==0 { return str(flow_repeat(zh,0),"  :",digits2(a.hm%100)); }
    str(if a.cadence==3 { flow_day(zh,a.weekday) } else { flow_repeat(zh,a.cadence) },"  ",flow_time(a.hm))
}
fn flow_segments(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,kind:bool) {
    let seg=uid();
    let count=if kind { 3 } else { 4 };
    let base=if kind { FLOW_KIND } else { FLOW_CADENCE };
    let cur=if kind { flow_kind_slot(app.flow.draft.kind) } else { app.flow.draft.cadence };
    let pos=if kind { app.motion.cur_flow_kind } else { app.motion.cur_flow_cadence };
    let _=ui.container(parent,kgpui::div(seg).flex_row().w_full().h(34).p(3).rounded(9).bg(th.bg_surface).flex_shrink_0()) { u,strip =>
        for i in count {
            let label=if kind { flow_label(app.zh_locale,flow_slot_kind(app,i)) } else { flow_repeat(app.zh_locale,i) };
            let _=u.container(strip,kgpui::div(9520+base-FLOW_KIND+i).flex_row().items_center().justify_center().flex_1().min_w(0).h_full().rounded(6)
                .hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring).accessible(kgpui::Role.Tab).aria_selected(i==cur)
                .on_click(base+i),label) { v,btn =>
                let _=el_nowrap(v,btn,label,13,if cur==i { th.ink_primary } else { th.ink_muted },500);
            };
        }
    };
    paint_reg_segment_pill(seg,count,pos,6,th.bg_tab_active,th.border_subtle);
}
fn flow_editor_header(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,eff:EffectiveLayout) {
    let zh=app.zh_locale;
    let a=app.flow.draft;
    let confirm=app.flow.deleting>=0;
    let left=max(8.0,title_content_left(app,eff));
    let _=ui.container(parent,kgpui::div(if eff.traffic_in_center { ID_TITLE_DRAG } else { uid() })
        .flex_row().items_center().w_full().h(HEADER_H).pl(left).pr(12).gap(6).flex_shrink_0().overflow_hidden()) { u,row =>
        let _=u.container(row,kgpui::div(9541).flex_row().items_center().h(28).px(4).rounded(6)
            .hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring).on_click(if confirm { FLOW_CANCEL } else { FLOW_BACK }),
            "Back to Automations") { v,link =>
            let _=el_nowrap(v,link,tr(zh,"自动化","Automations"),13,th.ink_secondary,500);
        };
        let _=el_icon(u,row,ICON_CHEVRON_RIGHT,13,th.ink_muted);
        let title=trim_slice(ed_flow_name.text);
        let _=el_label_grow(u,row,if title.len>0 { title } else { "Untitled" },13,th.ink_primary,500);
        if !confirm {
            let _=el_pill_btn(u,row,tr(zh,"完成","Done"),0,th,FLOW_SAVE,false,false,28,"Save automation",9514);
            let _=el_pill_btn(u,row,tr(zh,"取消","Cancel"),0,th,FLOW_BACK,false,false,28,"Cancel automation",9516);
            if !app.flow.editing_memory {
                let busy=flow_busy(app,if a.id>0 { a.id } else { app.flow.testing_id });
                let _=el_pill_btn(u,row,tr(zh,"测试","Test"),ICON_PLAY,th,if busy { 0 } else { FLOW_TEST },false,false,28,"Test automation",9562);
            }
            if a.id>0 && !app.flow.editing_memory {
                let _=el_icon_btn(u,row,ICON_TRASH,th,if flow_busy(app,a.id) { 0 } else { FLOW_DELETE },false,28,15,"Delete automation",9519);
            }
        }
    };
}
fn flow_identity(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,compact:bool) {
    let zh=app.zh_locale;
    let a=app.flow.draft;
    if !compact {
        let _=ui.container(parent,kgpui::div(uid()).flex_row().h(32).items_center().pl(10).mb(8)) { u,logo =>
            let _=el_icon(u,logo,ICON_FLOW_BOLT,26,th.ink_muted);
        };
    }
    var title_theme=th;
    title_theme.ink_faint=th.ink_primary;
    let _=el_editor_box(ui,parent,ED_FLOW_NAME,app,title_theme,"Untitled",32,16,rgba(0,0,0,0),false);
    if app.flow.invalid==ED_FLOW_NAME { let _=el_nowrap(ui,parent,tr(zh,"请输入简短的名称","Enter a short name"),13,th.danger); }
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).pl(8).mt(if compact { 0 } else { 6 }).gap(8).h(28)) { u,row =>
        let _=el_switch(u,row,a.enabled,th,FLOW_ENABLE,"Enable schedule",app.motion.flow_enabled,9513);
        let _=el_nowrap(u,row,if a.enabled { tr(zh,"已启用","Enabled") } else { tr(zh,"未启用","Disabled") },14,th.ink_secondary);
        let _=u.child(row,kgpui::div(uid()).w(1).h(14).bg(th.border_strong));
        let ws=flow_workspace(app,a);
        let dir=app.txt(a.dir);
        let target=if ws<0 { tr(zh,"选择工作区","Choose workspace") } else { path_basename(dir) };
        let _=u.container(row,kgpui::div(9510).flex_row().items_center().min_w(0).max_w(300).gap(6).px(6).h(28).rounded(6)
            .hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring).on_click(FLOW_TARGET),"Automation target") { v,btn =>
            let _=v.aria_description(btn,dir);
            let _=v.child(btn,kgpui::div(uid()).min_w(0).text_left().text_size(14).text_color(th.ink_secondary).truncate(),target);
            let _=el_icon(v,btn,ICON_CHEVRON_DOWN,12,th.ink_muted);
        };
    };
    let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().items_center().h(28).gap(4).mt(if compact { 6 } else { 24 })) { u,row =>
        for i in 0..2 {
            let selected=app.flow.history==(i==1);
            let _=u.container(row,kgpui::div(9542+i).flex_row().items_center().justify_center().h(28).px(9).rounded_full()
                .bg(if !selected { rgba(0,0,0,0) } else if th.dark { c_rgb(0x2a2a2a) } else { th.bg_tab_active })
                .hover(th.bg_hover).pressed(th.pill_pressed).focus_visible(th.focus_ring)
                .accessible(kgpui::Role.Tab).aria_selected(selected).on_click(FLOW_SETTINGS+i),
                if i==0 { "Automation settings" } else { "Automation run history" }) { v,tab =>
                let _=el_nowrap(v,tab,if i==0 { tr(zh,"设置","Settings") } else { tr(zh,"运行历史","Run history") },
                    14,if selected { th.ink_primary } else { th.ink_secondary },if selected { 500 } else { 400 });
            };
        }
    };
}
fn flow_form_label(ui:kgpui::Elements&,parent:i64,th:Theme,label:const u8[:],compact:bool,first:bool=false) {
    let _=ui.child(parent,kgpui::div(uid()).w_full().pl(8).mt(if compact { 8 } else if first { 20 } else { 48 })
        .mb(if compact { 4 } else { 10 }).text_left().line_height(20).text_size(14).text_color(th.ink_secondary).font_weight(500),label);
}
fn flow_trigger(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,compact:bool) {
    let zh=app.zh_locale;
    let a=app.flow.draft;
    flow_form_label(ui,parent,th,tr(zh,"触发器","Triggers"),compact,true);
    if !app.flow.schedule_open {
        let _=ui.container(parent,kgpui::div(flow_anchor_id(FLOW_TRIGGER)).flex_row().items_center().w_full().min_w(0)
            .h(if compact { 40 } else { 48 }).px(14).gap(10).rounded(12).bg(th.bg_surface).border_1().border_color(th.border_subtle)
            .hover(th.bg_elevated).pressed(th.bg_active).focus_visible(th.focus_ring).on_click(FLOW_TRIGGER),"Add automation trigger") { u,btn =>
            let _=el_icon(u,btn,ICON_PLUS,16,th.ink_secondary);
            let _=el_label_grow(u,btn,tr(zh,"添加触发器","Add trigger"),14,th.ink_secondary);
        };
        return;
    }
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).p(5).rounded(12).bg(th.bg_surface).border_1().border_color(th.border_subtle)) { u,box =>
        flow_segments(u,box,app,th,false);
        let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).px(8).gap(8).h(40)) { v,row =>
            let _=el_icon(v,row,ICON_CALENDAR_CLOCK,16,th.ink_muted);
            let _=el_label_grow(v,row,if a.cadence==0 { tr(zh,"每小时按分钟运行","Minutes past each hour") } else { tr(zh,"本地时间","Local time") },13,th.ink_secondary);
            if a.cadence==3 { let _=el_pill_btn(v,row,flow_day(zh,a.weekday),ICON_CHEVRON_DOWN,th,FLOW_DAY,false,false,30,"Schedule day",9512); }
            let _=v.container(row,kgpui::div(uid()).w(76).flex_shrink_0()) { w,input =>
                let _=el_editor_box(w,input,ED_FLOW_TIME,app,th,if a.cadence==0 { ":00" } else { "09:00" },32,14,th.bg_composer,true);
            };
        };
    };
    if app.flow.invalid==ED_FLOW_TIME {
        let time_err=if a.cadence==0 { tr(zh,"请输入 0–59 分钟（如 :15）或 00:00–23:59","Use minute 0–59 (e.g. :15) or 00:00–23:59") }
            else { tr(zh,"请输入 00:00 至 23:59 之间的时间","Use a time from 00:00 to 23:59") };
        let _=el_text(ui,parent,time_err,13,th.danger,400,false);
    }
}
fn flow_instructions(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,compact:bool) {
    let zh=app.zh_locale;
    let a=app.flow.draft;
    flow_form_label(ui,parent,th,tr(zh,"智能体指令","Agent instructions"),compact);
    let _=ui.container(parent,kgpui::div(9544).flex_col().w_full().min_w(0).px(10).pt(10).pb(8).rounded(8)
        .bg(th.bg_composer).border_1().border_color(if app.active_editor_id==ED_FLOW_PROMPT { th.border_strong } else { th.border_subtle })) { u,card =>
        let _=el_editor_box(u,card,ED_FLOW_PROMPT,app,th,if a.backend<6 && app.agent_tools_enabled { tr(zh,"描述要完成的任务，或从下方添加工具…","Describe your task or add tools below…") } else { tr(zh,"描述要在此工作区中完成的任务…","Describe the task for this workspace…") },
            if compact { 54 } else { 94 },14,rgba(0,0,0,0),false);
        let model=if flow_model_ready(app,a) { str(model_label(app,a.backend,app.txt(a.model))) } else { str(tr(zh,"选择模型","Choose model")) };
        let _=u.container(card,kgpui::div(uid()).flex_row().w_full().min_w(0)) { v,bar =>
            let _=v.container(bar,kgpui::div(9511).flex_row().items_center().min_w(0).h(28).gap(6).px(8).rounded(6)
                .hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring).on_click(FLOW_PROVIDER),"Automation model") { w,btn =>
                let _=w.aria_description(btn,if flow_model_ready(app,a) { backend_name(a.backend) } else { flow_model_error(app) });
                let _=w.child(btn,kgpui::div(uid()).min_w(0).text_left().text_size(14).text_color(th.ink_muted).truncate(),model);
                let _=el_icon(w,btn,ICON_CHEVRON_DOWN,12,th.ink_muted);
            };
        };
    };
    if app.flow.invalid==ED_FLOW_PROMPT {
        let _=el_text(ui,parent,tr(zh,"请输入任务描述，不能以 / 开头","Enter a prompt without a leading slash"),13,th.danger,400,false);
    } else if app.flow.invalid==FLOW_PROVIDER { let _=el_text(ui,parent,flow_model_error(app),13,th.danger,400,false); }
}
fn flow_tools(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,compact:bool) {
    let zh=app.zh_locale;
    flow_form_label(ui,parent,th,tr(zh,"工具","Tools"),compact);
    let h:f32=if compact { 38 } else { 48 };
    let _=ui.container(parent,settings_card(th)) { u,card =>
        if app.flow.draft.memory_on {
            let _=u.container(card,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).px(12).gap(9).h(h)) { v,row =>
                let _=el_icon(v,row,ICON_FLOW_MEMORY,16,th.ink_muted);
                let _=el_label_grow(v,row,tr(zh,"记忆","Memory"),14,th.ink_primary,500);
                let _=el_pill_btn(v,row,tr(zh,"管理","Manage"),0,th,FLOW_MEMORY,false,false,24,"Manage automation memory",9563);
                let _=el_icon_btn(v,row,ICON_TRASH,th,FLOW_FORGET,false,24,14,"Remove automation memory",9564);
            };
            settings_divider(u,card,th);
        }
        let _=u.container(card,kgpui::div(flow_anchor_id(FLOW_TOOLS)).flex_row().items_center().w_full().min_w(0)
            .px(12).h(h).gap(10).rounded(10).hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring)
            .on_click(FLOW_TOOLS),"Add automation tool or MCP") { v,row =>
            let _=el_icon(v,row,ICON_PLUS,15,th.ink_muted);
            let _=el_label_grow(v,row,tr(zh,"添加工具或 MCP","Add tool or MCP"),14,th.ink_secondary,400);
        };
    };
}
fn flow_form(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let a=app.flow.draft;
    let compact=app.viewport_h<660;
    if app.flow.deleting>=0 {
        let _=el_nowrap(ui,parent,tr(zh,"删除自动化？","Delete automation?"),17,th.ink_primary,500);
        let _=el_text(ui,parent,str(app.txt(a.name),tr(zh," 的计划将被删除，已有运行记录会保留。"," will be removed. Existing runs will remain available.")),14,th.ink_secondary,400,false);
        let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().justify_end().gap(8)) { u,row =>
            let _=el_pill_btn(u,row,tr(zh,"取消","Cancel"),0,th,FLOW_CANCEL,false,false,30,"Cancel deletion",9518);
            let _=el_pill_btn(u,row,tr(zh,"确认删除","Delete"),ICON_TRASH,th,FLOW_CONFIRM,true,false,30,"Confirm deletion",9517,true);
        };
        return;
    }
    if app.flow.editing_memory {
        let _=el_text(ui,parent,tr(zh,"记忆","Memory"),16,th.ink_primary,500);
        let _=el_text(ui,parent,tr(zh,"仅用于此自动化。每次运行时，这些备注都会随指令发送给所选模型。","These notes are sent to the selected model on every run of this automation."),14,th.ink_secondary,400,false);
        let _=el_editor_box(ui,parent,ED_FLOW_PROMPT,app,th,tr(zh,"添加备注…","Add notes…"),150,14,th.bg_surface,true);
        if app.flow.invalid==FLOW_MEMORY {
            let _=el_text(ui,parent,tr(zh,"备注不能超过 4096 字节","Notes must fit in 4096 bytes"),13,th.danger);
        }
        return;
    }
    flow_identity(ui,parent,app,th,compact);
    if app.flow.history {
        flow_history(ui,parent,app,th,width);
        return;
    }
    flow_trigger(ui,parent,app,th,compact);
    if a.kind==FLOW_AGENT {
        flow_instructions(ui,parent,app,th,compact);
        flow_tools(ui,parent,app,th,compact);
    }
    flow_form_label(ui,parent,th,tr(zh,"运行类型","Task type"),compact);
    let _=ui.container(parent,kgpui::div(9545).flex_col().w_full().min_w(0).p(if compact { 4 } else { 10 }).gap(6)
        .rounded(12).bg(th.bg_surface).border_1().border_color(th.border_subtle)) { u,box =>
        flow_segments(u,box,app,th,true);
        let hint=if a.kind>=FLOW_SMOKE { tr(zh,"在本机用 KRun 测试游戏，无需调用模型。定时运行需要保持应用打开。","KRun tests the game locally without a model. Leave Kgame open for schedules.") }
            else if a.kind==FLOW_AGENT { tr(zh,"运行时会向所选模型发送任务，并新建对话。定时运行需要保持应用打开。","Runs send these instructions to the selected model in a new chat. Leave Kgame open for schedules.") }
            else { tr(zh,"在本机只读检查 Git。定时运行需要保持应用打开。","Read-only local Git check. Leave Kgame open for schedules.") };
        let _=u.child(box,kgpui::div(uid()).w_full().min_w(0).px(8).pb(4).text_size(13).line_height(20).text_left()
            .text_color(th.ink_muted).whitespace_normal(),hint);
    };
}
fn flow_heading(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).px(8).gap(4).flex_shrink_0()) { u,head =>
        let _=u.container(head,kgpui::div(uid()).flex_row().w_full().h(28).items_center().gap(8)) { v,bar =>
            let _=v.child(bar,kgpui::div(uid()).text_left().text_size(16).line_height(24).font_weight(550).text_color(th.ink_primary)
                .min_w(0).flex_1().truncate(),tr(zh,"自动化","Automations"));
            if !app.flow.readonly && !app.flow.observing {
                var button=kgpui::div(9554).flex_row().items_center().justify_center().h(28).w(if zh { 92 } else { 134 })
                    .flex_shrink_0().rounded(8).bg(th.accent_bg).hover(th.accent_hover).pressed(th.accent_pressed);
                button=el_maybe_click(button,if app.flows.len<FLOW_LIMIT { FLOW_NEW } else { 0 });
                let _=v.container(bar,button,"New automation") { w,btn =>
                    let _=el_nowrap(w,btn,tr(zh,"新建自动化","New automation"),14,th.accent_fg,500);
                };
            }
        };
        let desc=if width<600 { tr(zh,"保持 Kgame 打开，定时测试游戏或排查 Bug。","Keep Kgame open to schedule game tests and bug checks.") }
            else { tr(zh,"用 KRun 测试游戏启动和玩法变化，或让智能体复现 Bug。计划在 Kgame 打开时按本机时间运行。","Run local game tests with KRun or ask an agent to reproduce bugs. Schedules use local time while Kgame is open.") };
        let _=u.child(head,kgpui::div(uid()).w_full().text_left().text_size(14).line_height(20).text_color(th.ink_secondary).whitespace_normal(),desc);
    };
}
fn flow_text(ui:kgpui::Elements&,parent:i64,strval:const u8[:],ink:kgpui::Rgba,w:f32,header:bool=false) {
    var el=kgpui::div(uid()).px(2).min_w(0).text_size(if header { 13 } else { 14 })
        .line_height(if header { 18 } else { 20 }).font_weight(400).text_color(ink).text_left().truncate();
    if w>0 { el=el.w(w).flex_shrink_0(); } else { el=el.flex_1(); }
    let _=ui.child(parent,el,strval);
}
fn flow_table(th:Theme,r:f32) -> kgpui::Element {
    kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0().pt(4).px(6).pb(6).rounded(r).bg(th.bg_surface)
        .border_1().border_color(th.border_subtle)
}
fn flow_rule(ui:kgpui::Elements&,parent:i64,th:Theme) {
    let _=ui.child(parent,kgpui::div(uid()).h(1).w_full().flex_shrink_0().bg(if th.dark { th.bg_elevated } else { th.border_subtle }));
}
fn flow_section(ui:kgpui::Elements&,parent:i64,th:Theme,title:const u8[:],id:i64=0) {
    let _=ui.container(parent,kgpui::div(if id>0 { id } else { uid() }).flex_row().px(8).w_full().items_center().min_h(28)) { u,row =>
        let _=el_label_grow(u,row,title,14,th.ink_primary,500);
    };
}
fn flow_template_title(zh:bool,i:i64) -> const u8[:] {
    if i==0 { return tr(zh,"游戏启动测试","Game smoke test"); }
    if i==1 { return tr(zh,"玩法回归测试","Gameplay regression"); }
    if i==2 { return tr(zh,"复现游戏 Bug","Reproduce a bug"); }
    tr(zh,"排查玩法边界","Gameplay edge cases")
}
fn flow_template_note(zh:bool,i:i64) -> const u8[:] {
    if i==0 { return tr(zh,"启动游戏，验证首帧和移动输入。","Check startup and the first movement."); }
    if i==1 { return tr(zh,"验证移动、重开、回放和超时结算。","Test movement, restart, replay and timeout."); }
    if i==2 { return tr(zh,"复现异常并记录触发步骤和实际结果。","Trace a bug and document how to repeat it."); }
    tr(zh,"检查碰撞边界、计时与胜负判定。","Check collisions, timing and win conditions.")
}
fn flow_template_icon(i:i64) -> i64 {
    let icons=[ICON_PLAY,ICON_CHECKS,ICON_BUG,ICON_CROSSHAIR];
    icons[i]
}
fn flow_template_action(app:AppState&,i:i64) -> i64 {
    if app.flow.readonly || app.flow.observing || app.flows.len>=FLOW_LIMIT { return 0; }
    FLOW_TEMPLATE+i
}
fn flow_templates(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let expanded=flow_templates_visible(app);
    let cols=if width>=840 { 3 } else if width>=462 { 2 } else { 1 };
    let compact=app.viewport_h<660 || width<600;
    // The template borders sit one point outside the list on each side.
    let bleed:f32=if compact { 0 } else { 1 };
    let cell_width=(width+2*bleed-10.0*(cols-1))/cols;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(if compact { 8 } else { 11 }).flex_shrink_0()) { u,section =>
        let _=u.container(section,kgpui::div(9556).flex_row().w_full().items_center().h(20).px(8).gap(6)) { v,head =>
            let _=el_label_grow(v,head,tr(zh,"来自 Kgame","From Kgame"),14,th.ink_muted);
            let _=v.container(head,kgpui::div(uid()).flex_row().h(20).items_center().gap(4).on_click(FLOW_SHOW_TEMPLATES),
                if expanded { "Collapse automation templates" } else { "Expand automation templates" }) { w,btn =>
                let _=el_nowrap(w,btn,if expanded { tr(zh,"收起","Collapse") } else { tr(zh,"展开模板","Show templates") },14,th.ink_muted);
                let _=el_icon(w,btn,if expanded { ICON_CHEVRON_UP } else { ICON_CHEVRON_DOWN },12,th.ink_muted);
            };
        };
        if expanded {
            let _=u.container(section,kgpui::div(uid()).flex_col().self_stretch().mx(-bleed).min_w(0).gap(10).flex_shrink_0()) { v,grid =>
                for j in 0..((FLOW_TEMPLATE_COUNT+cols-1)/cols) {
                    let _=v.container(grid,kgpui::div(uid()).flex_row().w_full().min_w(0).gap(10).flex_shrink_0()) { w,row =>
                        for k in cols {
                            let i=j*cols+k;
                            if i>=FLOW_TEMPLATE_COUNT { break; }
                            let act=flow_template_action(app,i);
                            let ax=flow_template_title(false,i);
                            var cell=kgpui::div(70820000+i).relative().flex_col().w(cell_width).min_w(0).p(if compact { 12 } else { 16 })
                                .rounded(12).bg(th.bg_surface).border_1().border_color(if th.dark { c_rgb(0x292929) } else { th.border_subtle })
                                .hover(th.bg_elevated).pressed(th.bg_active);
                            cell=el_maybe_click(cell,act);
                            let _=w.container(row,cell,str("Template: ",ax)) { x,card =>
                                let _=x.aria_description(card,flow_template_note(zh,i));
                                let size:f32=if compact { 26 } else { 32 };
                                let _=x.container(card,kgpui::div(uid()).flex_row().items_center().justify_center().size(size).rounded_full()
                                    .bg(if th.dark { c_rgb(0x313131) } else { th.bg_active }).mb(if compact { 6 } else { 12 }).flex_shrink_0()) { y,head =>
                                    let _=el_icon(y,head,flow_template_icon(i),if compact { 15 } else { 17 },th.ink_muted);
                                };
                                let _=x.container(card,kgpui::div(uid()).absolute().right(12).top(12).flex_row().items_center().justify_center()
                                    .w(if zh { 53.5 } else { 60 }).h(if compact { 24 } else { 28 }).rounded_full().bg(th.accent_bg)) { y,pill =>
                                    let _=el_nowrap(y,pill,tr(zh,"使用","Use"),14,th.accent_fg,500);
                                };
                                let _=x.container(card,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(8).h(20)) { y,line =>
                                    let _=y.child(line,kgpui::div(uid()).min_w(0).text_left().text_size(14).line_height(20).font_weight(500).text_color(th.ink_primary).truncate(),
                                        flow_template_title(zh,i));
                                    if width/cols>=280 { let _=el_nowrap(y,line,if i<2 { tr(zh,"本地 KRun","Local KRun") } else { tr(zh,"模型任务","Agent task") },14,th.ink_muted); }
                                };
                                let _=x.child(card,kgpui::div(uid()).w_full().min_w(0).mt(2).text_left().text_size(14).line_height(20).text_color(th.ink_muted)
                                    .whitespace_normal(),flow_template_note(zh,i));
                            };
                        }
                    };
                }
            };
        }
    };
}
fn flow_search(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let enabled=app.flows.len>0;
    var field=kgpui::div(9558).flex_row().items_center().min_w(0).h(28).px(7).gap(4).rounded(8).bg(if th.dark { c_rgb(0x1e1e1e) } else { th.bg_surface })
        .border_1().border_color(if app.active_editor_id==ED_FLOW_FILTER { th.border_strong } else { th.border });
    if width<430 { field=field.w_full(); } else { field=field.w(if width<510 { 124 } else { 160 }); }
    let _=ui.container(parent,field) { u,box =>
        let _=el_icon(u,box,ICON_SEARCH,14,th.ink_muted);
        let hint=tr(app.zh_locale,"搜索…","Search…");
        if enabled {
            let _=u.container(box,kgpui::div(uid()).flex_1().min_w(0)) { v,input =>
                let _=el_editor_box(v,input,ED_FLOW_FILTER,app,th,hint,26,14,rgba(0,0,0,0),false);
            };
            if ed_flow_filter.text.len>0 { let _=el_icon_btn(u,box,ICON_CLOSE,th,FLOW_CLEAR_QUERY,false,18,11,"Clear automation search"); }
        } else { let _=el_label_grow(u,box,hint,14,search_hint_ink(th)); }
    };
}
fn flow_toolbar(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let mine=!app.flow.explore;
    let _=ui.container(parent,kgpui::div(9557).flex_row().self_stretch().ml(-2).items_center().gap(8).pr(8).h(28).flex_shrink_0()) { u,bar =>
        for i in 0..2 {
            let selected=mine==(i==0);
            let _=u.container(bar,kgpui::div(9560+i).flex_row().items_center().justify_center().h(28).px(8.5).rounded_full()
                .bg(if selected { if th.dark { c_rgb(0x2a2a2a) } else { th.bg_tab_active } } else { rgba(0,0,0,0) })
                .hover(if selected { th.bg_active_hover } else { th.bg_hover })
                .pressed(th.pill_pressed).accessible(kgpui::Role.Tab).aria_selected(selected).on_click(FLOW_MINE+i),
                if i==0 { "My automations" } else { "Explore automations" }) { v,tab =>
                let _=el_nowrap(v,tab,if i==0 { tr(zh,"我的","Mine") } else { tr(zh,"探索","Explore") },
                    14,if selected { th.ink_primary } else { th.ink_secondary },if selected { 500 } else { 400 });
            };
        }
        let _=u.child(bar,kgpui::div(uid()).flex_1().min_w(0));
        var history=kgpui::div(uid()).flex_row().items_center().gap(6).h(28).px(4).rounded(6).hover(th.bg_hover).pressed(th.bg_active);
        history=el_maybe_click(history,if app.flow_runs.len>0 { FLOW_SHOW_HISTORY } else { 0 });
        let _=u.container(bar,history,"All runs") { v,link =>
            if width>=340 || zh { let _=el_nowrap(v,link,tr(zh,"所有运行","All runs"),14,th.ink_secondary); }
            let _=el_icon(v,link,ICON_EXTERNAL_LINK,12,th.ink_secondary);
        };
        if mine {
            let _=el_icon_btn(u,bar,ICON_FILTER,th,if app.flows.len>0 { FLOW_SHOW_FILTERS } else { 0 },app.flow.filters || app.flow_filter!=0,28,16,"Filter automations",9562);
            if width>=430 { flow_search(u,bar,app,th,width); }
        }
    };
    if !mine { return; }
    if width<430 && app.flows.len>0 { flow_search(ui,parent,app,th,width); }
    if !app.flow.filters || app.flows.len==0 { return; }
    let items=[tr(zh,"全部","All"),tr(zh,"已启用","Active"),tr(zh,"已暂停","Paused")];
    let ids=["All automations","Enabled automations","Paused automations"];
    let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().justify_end().px(8)) { u,row =>
        let _=u.container(row,kgpui::div(9549).flex_row().items_center().w(228).h(30).p(2).rounded(9)
            .bg(th.bg_surface).border_1().border_color(th.border_subtle)) { v,tabs =>
            paint_reg_segment_pill(9549,3,app.motion.cur_flow_filter_pos,7.0,th.bg_tab_active,th.border_subtle);
            for i in 0..3 {
                let selected=app.flow_filter==i;
                let _=v.container(tabs,kgpui::div(9550+i).flex_row().flex_1().min_w(0).h_full().px(8).rounded(7)
                    .items_center().justify_center().hover(if selected { rgba(0,0,0,0) } else { th.bg_hover }).pressed(th.bg_active)
                    .accessible(kgpui::Role.Tab).aria_selected(selected).on_click(FLOW_FILTER+i),ids[i]) { w,tab =>
                    let _=el_nowrap(w,tab,items[i],13,if selected { th.ink_primary } else { th.ink_muted },if selected { 550 } else { 420 });
                };
            }
        };
    };
}
// Right-align the retained results for this automation. Empty slots stay
// neutral and neither skipped schedules nor other tasks count as a run.
fn flow_recent_runs(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,id:i64) {
    var slots:i64[15]=[-1;15];
    var n=0;
    var i=app.flow_runs.len;
    while i>0 && n<15 {
        i--;
        if app.flow_runs[i].id!=id { continue; }
        slots[14-n]=i;
        n++;
    }
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_end().w(132).h(20).gap(4).flex_shrink_0()) { u,strip =>
        for idx in slots {
            let ink=if idx<0 { th.border_strong } else if app.flow_runs[idx].pending { th.ink_muted }
                else if app.flow_runs[idx].ok { th.ready } else { th.danger };
            let _=u.child(strip,kgpui::div(uid()).w(5).h(if idx<0 { 2 } else { 6 }).rounded(1).bg(ink));
        }
    };
}
fn flow_rows(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let wide=width>=880;
    let medium=width>=620;
    let read_only=app.flow.readonly || app.flow.observing;
    let ops_width:f32=if wide { 72 } else { 32 };
    let _=ui.container(parent,flow_table(th,12)) { u,list =>
        let _=u.container(list,kgpui::div(uid()).flex_row().items_center().h(42).w_full().min_w(0).gap(12).px(8)) { v,row =>
            flow_text(v,row,tr(zh,"标题","Title"),th.ink_muted,0,true);
            if medium { flow_text(v,row,tr(zh,"模型","Model"),th.ink_muted,154,true); }
            if wide {
                flow_text(v,row,tr(zh,"工具","Tools"),th.ink_muted,244,true);
                let _=v.child(row,kgpui::div(uid()).w(132).flex_shrink_0());
            }
            let _=v.child(row,kgpui::div(uid()).w(ops_width).flex_shrink_0());
        };
        var count=0;
        for i in app.flows.len {
            let a=app.flows[i];
            if !flow_matches(app,a) { continue; }
            count++;
            flow_rule(u,list,th);
            let busy=flow_busy(app,a.id);
            let label=app.txt(a.name);
            let _=u.container(list,kgpui::div(70800000+i).flex_row().items_center().w_full().min_w(0).px(8).gap(12).rounded(6)
                .hover(th.bg_hover).pressed(th.bg_active).on_click(if read_only { 0 } else { FLOW_EDIT+i }),str("Automation: ",label)) { v,row =>
                let status=if busy { tr(zh,"运行中","Running") } else if a.enabled { tr(zh,"已启用","Active") } else { tr(zh,"已暂停","Paused") };
                let _=v.container(row,kgpui::div(uid()).flex_row().flex_1().items_center().min_w(0).px(2).gap(12).py(10)) { w,item =>
                    if width>=420 {
                        let _=w.container(item,kgpui::div(uid()).size(24).flex_row().items_center().justify_center().flex_shrink_0()) { x,icon =>
                            if busy { let _=el_spinner(x,icon,14,th.codex_accent); }
                            else { let _=el_icon(x,icon,ICON_FLOW_BOLT,16,th.ink_muted); }
                        };
                    }
                    let _=w.container(item,kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { x,info =>
                        let _=x.child(info,kgpui::div(uid()).w_full().min_w(0).text_left().text_size(14).line_height(20).text_color(th.ink_primary).truncate(),label);
                        let _=x.child(info,kgpui::div(uid()).w_full().min_w(0).text_left().text_size(13).line_height(20).text_color(th.ink_muted).truncate(),
                            str(flow_schedule(zh,a),"  ·  ",status,if wide { "" } else { "  ·  " },if wide { "" } else { path_basename(app.txt(a.dir)) }));
                    };
                };
                if medium {
                    if a.kind!=FLOW_AGENT { flow_text(v,row,"—",th.ink_secondary,154); }
                    else if flow_model_ready(app,a) { flow_text(v,row,model_label(app,a.backend,app.txt(a.model)),th.ink_secondary,154); }
                    else { flow_text(v,row,tr(zh,"需配置模型","Model setup needed"),th.ink_muted,154); }
                }
                if wide {
                    flow_text(v,row,str(flow_label(zh,a.kind),"  ·  ",path_basename(app.txt(a.dir))),th.ink_secondary,244);
                    flow_recent_runs(v,row,app,th,a.id);
                }
                let _=v.container(row,kgpui::div(uid()).flex_row().items_center().justify_end().w(ops_width).flex_shrink_0()) { w,ops =>
                    let _=el_icon_btn(w,ops,ICON_MORE_H,th,if read_only { 0 } else { FLOW_MORE+i },app.flow.menu==FLOW_MORE+i,
                        32,13.5,str("Automation actions: ",label),flow_anchor_id(FLOW_MORE+i));
                };
            };
        }
        if count==0 {
            flow_rule(u,list,th);
            let _=u.container(list,kgpui::div(uid()).flex_col().w_full().items_center().justify_center().min_h(92).gap(10)) { v,empty =>
                if app.flows.len==0 {
                    let _=el_nowrap(v,empty,tr(zh,"暂无自动化","No automations yet"),14,th.ink_muted);
                } else {
                    let _=el_nowrap(v,empty,tr(zh,"没有匹配的自动化","No matching automations"),13,th.ink_muted);
                    let _=el_pill_btn(v,empty,tr(zh,"清除筛选","Reset filters"),0,th,FLOW_CLEAR,false,false,24,"Reset automation filters");
                }
            };
        }
    };
}
fn flow_history(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    var count=0;
    for r in app.flow_runs { if flow_run_visible(app,r) { count++; } }
    let has_runs=count>0;
    if app.flow.editing {
        let label=if zh { str("显示 ",count," 次运行") } else { str(count,if count==1 { " run" } else { " runs" }) };
        flow_form_label(ui,parent,th,label,app.viewport_h<660,true);
    } else if !has_runs { return; }
    else { flow_section(ui,parent,th,tr(zh,"最近运行","Recent runs"),9559); }
    let tiny=width<380;
    let _=ui.container(parent,flow_table(th,8)) { u,list =>
        let _=u.container(list,kgpui::div(uid()).flex_row().items_center().h(42).w_full().min_w(0).gap(12).px(8)) { v,row =>
                let _=v.child(row,kgpui::div(uid()).w(14));
                flow_text(v,row,tr(zh,"名称","Name"),th.ink_muted,0,true);
                if !tiny { flow_text(v,row,tr(zh,"开始时间","Started"),th.ink_muted,110,true); }
                flow_text(v,row,tr(zh,"状态","Status"),th.ink_muted,if tiny { 64 } else { 92 },true);
        };
        if !has_runs {
            let _=u.container(list,kgpui::div(uid()).flex_row().items_center().justify_center().h(88).w_full()) { v,row =>
                let _=el_nowrap(v,row,tr(zh,"暂无运行记录","No runs yet"),14,th.ink_muted);
            };
        }
        var i=app.flow_runs.len;
        while i>0 {
            i--;
            let r=app.flow_runs[i];
            if !flow_run_visible(app,r) { continue; }
            let open=app.flow.detail==i;
            let stamp=str(digits2(r.stamp/1000000%100),"/",digits2(r.stamp/10000%100),"  ",flow_time(r.stamp));
            flow_rule(u,list,th);
            let _=u.container(list,kgpui::div(70803000+i).flex_row().items_center().w_full().min_w(0).gap(12).px(8).h(44).rounded(6)
                .hover(th.bg_hover).pressed(th.bg_active).on_click(FLOW_DETAIL+i),str("Run details ",i+1)) { v,row =>
                let _=el_icon(v,row,if open { ICON_CHEVRON_DOWN } else { ICON_CHEVRON_RIGHT },14,th.ink_muted);
                flow_text(v,row,app.txt(r.name),th.ink_secondary,0);
                if !tiny { flow_text(v,row,stamp,th.ink_muted,110); }
                flow_text(v,row,if r.pending { tr(zh,"运行中","Running") } else if r.ok { tr(zh,"已完成","Completed") } else { tr(zh,"失败","Failed") },
                    if r.pending { th.ink_muted } else if r.ok { th.ready } else { th.danger },if tiny { 64 } else { 92 });
            };
            if open {
                let _=u.container(list,kgpui::div(70805000+i).flex_col().w_full().min_w(0).gap(8).p(12).rounded(8).bg(th.bg_composer)) { v,box =>
                    if tiny { let _=el_nowrap(v,box,stamp,12,th.ink_muted); }
                    let _=el_text(v,box,app.txt(r.dir),12,th.ink_muted);
                    if r.detail.len>0 { let _=el_text(v,box,app.txt(r.detail),13,th.ink_secondary,400,false); }
                    if r.chat.len>0 {
                        for s in app.sessions {
                            if str_eq(app.txt(s.kar_chat_id),app.txt(r.chat)) {
                                let _=el_pill_btn(v,box,tr(zh,"打开对话","Open chat"),ICON_MSG_SQUARE,th,ACT_SELECT_SESS_BASE+s.id,false,false,28,"Open run chat");
                            }
                        }
                    }
                };
            }
        }
    };
}
fn flow_discover(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    flow_section(ui,parent,th,tr(zh,"快捷操作","Quick actions"));
    let _=ui.container(parent,flow_table(th,12)) { u,list =>
        let cmds=["/sh git status","/diff","/help"];
        let icons=[ICON_BRANCH,ICON_DIFF,ICON_MSG_SQUARE];
        for i in 0..3 {
            if i>0 { flow_rule(u,list,th); }
            let game=app.game_project;
            let title=if game { flow_template_title(zh,i) } else if i==2 { tr(zh,"本地命令帮助","Local commands") } else { flow_label(zh,i) };
            let act=if game { flow_template_action(app,i) } else { ACT_QUICK_SLASH_BASE+i };
            let ax=if game { str("Open game check: ",flow_template_title(false,i)) } else { str("Run Automation: ",cmds[i]) };
            let line=kgpui::div(70804000+i).flex_row().items_center().w_full().h(40).min_w(0).px(8).gap(8).rounded(8)
                .hover(th.bg_hover).pressed(th.bg_active);
            let _=u.container(list,el_maybe_click(line,act),ax) { v,row =>
                let _=el_icon(v,row,if game { flow_template_icon(i) } else { icons[i] },16,th.ink_muted);
                let _=el_label_grow(v,row,title,14,th.ink_primary);
                if width>=420 {
                    let hint=if game { tr(zh,"打开草稿","Open draft") } else if i==0 { "/sh git status -sb" } else { cmds[i] };
                    let _=el_nowrap(v,row,hint,13,th.ink_muted);
                }
                let _=el_icon(v,row,if game { ICON_CHEVRON_RIGHT } else { ICON_PLAY },14,th.ink_muted);
            };
        }
    };
    if flow_templates_visible(app) { return; }
    flow_section(ui,parent,th,tr(zh,"本地模板","Local templates"));
    let _=ui.container(parent,flow_table(th,12)) { u,list =>
        for i in 0..FLOW_TEMPLATE_COUNT {
            if i>0 { flow_rule(u,list,th); }
            let line=kgpui::div(70820000+i).flex_row().items_center().w_full().h(52).min_w(0).px(8).gap(8).rounded(8)
                .hover(th.bg_hover).pressed(th.bg_active);
            let ax=flow_template_title(false,i);
            let _=u.container(list,el_maybe_click(line,flow_template_action(app,i)),str("Template: ",ax)) { v,row =>
                let _=el_icon(v,row,flow_template_icon(i),16,th.ink_muted);
                choice_text(v,row,th,flow_template_title(zh,i),flow_template_note(zh,i),false);
                let _=el_icon(v,row,ICON_CHEVRON_RIGHT,14,th.ink_muted);
            };
        }
    };
}
fn flow_list(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let short=app.viewport_h<660;
    flow_heading(ui,parent,app,th,width);
    if app.flow.observing {
        let _=el_text(ui,parent,tr(zh,"另一窗口正在运行自动化，完成后会自动刷新。","Another window is running automations. This list will refresh when it finishes."),14,th.ink_muted,400,false);
    } else if app.flow.readonly {
        let _=el_text(ui,parent,tr(zh,"配置文件读取失败，已停止定时任务并保留原文件。","Could not read the settings file. Schedules are suspended and the file is unchanged."),13,th.danger,400,false);
    }
    flow_templates(ui,parent,app,th,width);
    let inset:f32=if !short && flow_templates_visible(app) { if width>=600 { 27 } else { 26 } } else { 0 };
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).mt(inset).gap(if short { 8 } else { 12 }).flex_shrink_0()) { u,area =>
        flow_toolbar(u,area,app,th,width);
        if app.flow.explore { flow_discover(u,area,app,th,width); }
        else {
            flow_rows(u,area,app,th,width);
            flow_history(u,area,app,th,width);
        }
    };
}
fn build_automations_page(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,eff:EffectiveLayout) {
    let edit=app.flow.editing;
    let inset:f32=if eff.center_w<480 { 16 } else if eff.center_w<840 { 24 } else { 36 };
    let width=min(1056.0,eff.center_w-2*inset);
    let short=app.viewport_h<660;
    let top:f32=if short { 12 } else if app.viewport_w<=639 { 24 } else { 64 };
    let fade=app.motion.cur_view_fade;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden().bg(th.bg_canvas)) { u,root =>
        if edit { flow_editor_header(u,root,app,th,eff); } else { build_page_header(u,root,app,th,eff,"",""); }
        let _=u.container(root,kgpui::div(9006).track_scroll(app.page_scroll).flex_col().items_center().flex_1().w_full().min_w(0).min_h(0)
            .px(inset).pt(top).pb(if short { 24 } else { 64 }).overflow_hidden()) { v,scroll =>
            let _=v.container(scroll,kgpui::div(9555).flex_col().w_full().max_w(1056).min_w(0)
                .opacity(0.78+0.22*fade).flex_shrink_0().gap(if edit { if app.flow.deleting>=0 { 16 } else { 0 } } else if short { 12 } else { 28 })) { w,body =>
                if edit { flow_form(w,body,app,th,width); } else { flow_list(w,body,app,th,width); }
            };
        };
    };
}

fn flow_row_choice(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,kind:i64,i:i64,act:i64) {
    let idx=kind-FLOW_MORE;
    let a=app.flows[idx];
    let zh=app.zh_locale;
    let busy=i==1 && flow_busy(app,a.id);
    let title=if i==0 { tr(zh,"编辑","Edit") } else if i==1 {
        if busy { tr(zh,"运行中","Running") } else { tr(zh,"立即运行","Run now") }
    } else if a.enabled { tr(zh,"暂停","Pause") } else { tr(zh,"启用","Enable") };
    let label=str(if i==0 { "Edit: " } else if i==1 { "Run: " } else if a.enabled { "Pause: " } else { "Resume: " },app.txt(a.name));
    var el=kgpui::div(flow_option_id(kind,i)).flex_row().items_center().w_full().h(32).min_w(0).gap(8).px(8).rounded(8)
        .bg(if app.flow.cursor==i && !busy { th.bg_active } else { rgba(0,0,0,0) }).pressed(th.bg_active);
    el=el_maybe_click(el,if busy { 0 } else { act });
    let _=ui.container(parent,el.accessible(kgpui::Role.MenuItem),label) { v,row =>
        if busy { let _=el_spinner(v,row,14,th.ink_muted); }
        else { let _=el_icon(v,row,if i==0 { ICON_EDIT } else if i==1 { ICON_PLAY } else { ICON_CALENDAR_CLOCK },15,th.ink_muted); }
        let _=el_label_grow(v,row,title,14,th.ink_primary,500);
        if i==2 {
            let _=el_switch(v,row,a.enabled,th,act,tr(zh,"启用计划","Enable schedule"),app.motion.flow_switch[idx],70900000+idx);
        }
    };
}

fn flow_menu(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    if app.top_view!=TopView.Automations || app.palette_open { return; }
    let kind=flow_menu_kind(app);
    let open=app.flow.menu!=0;
    if kind==0 || (!open && app.motion.cur_flow_pop<=0.001) { return; }
    let actions=kind>=FLOW_MORE;
    if actions==app.flow.editing { return; }
    if actions && (kind-FLOW_MORE>=app.flows.len || app.flows[kind-FLOW_MORE].id!=app.flow.menu_id) { return; }
    let count=flow_options(app);
    let cap=flow_capacity(app);
    let start=clamp(app.flow.cursor,0,max(0,count-1))/cap*cap;
    let end=min(count,start+cap);
    let selected=flow_selected(app);
    if open { let _=ui.child(parent,kgpui::div(uid()).absolute().top(0).left(0).size_full().on_click(FLOW_DISMISS),"","Close automation choices"); }
    let row_h=flow_option_height(app);
    let setup=kind==FLOW_PROVIDER && count==0;
    let height:f32=14+(if setup { 1 } else { end-start })*row_h+(if count>cap { 34 } else { 0 });
    // Keep the menu on the same side of its trigger on shorter pages.
    let extra_height:f32=if count>cap { (cap-end+start)*row_h } else { 0 };
    let trigger=kind==FLOW_TRIGGER;
    let tools=kind==FLOW_TOOLS;
    let menu_width:f32=if actions { 180 } else if kind==FLOW_DAY { 200 } else if trigger { 280 } else { 320 };
    var pop=chat_popup(9515,app.flow.anchor,height+extra_height,app,th,app.motion.cur_flow_pop,menu_width,open);
    if tools || trigger || kind==FLOW_PROVIDER || kind==FLOW_TARGET {
        pop=pop.left(clamp(app.flow.anchor.x,10.0,max(10.0,app.viewport_w-menu_width-10.0)));
        if (trigger || tools) && app.flow.anchor.y+app.flow.anchor.h+height+extra_height+8<=app.viewport_h {
            pop=pop.top(app.flow.anchor.y+app.flow.anchor.h);
        }
    }
    let _=ui.container(parent,pop,"Automation choices") { u,box =>
        if setup {
            let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().h(row_h).min_w(0).gap(9).px(8).rounded(8)
                .hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.MenuItem).on_click(FLOW_MODEL_SETUP),"Configure automation models") { v,row =>
                let _=el_icon(v,row,ICON_SETTINGS,15,th.ink_muted);
                let _=el_label_grow(v,row,tr(app.zh_locale,"前往设置配置模型","Configure models in Settings"),14,th.ink_primary,500);
                let _=el_icon(v,row,ICON_CHEVRON_RIGHT,14,th.ink_muted);
            };
        }
        for i in start..end {
            if actions {
                flow_row_choice(u,box,app,th,kind,i,FLOW_CHOOSE+i-start);
                continue;
            }
            if tools {
                let memory=i==0;
                let title=if memory { tr(app.zh_locale,"记忆","Memory") } else { flow_tool_label(app,i-1) };
                let _=u.container(box,kgpui::div(flow_option_id(kind,i)).flex_row().items_center().w_full().h(row_h).min_w(0).gap(9).px(8).rounded(8)
                    .bg(if app.flow.cursor==i { th.bg_active } else { rgba(0,0,0,0) }).pressed(th.bg_active)
                    .accessible(kgpui::Role.MenuItem).on_click(FLOW_CHOOSE+i-start),str("Automation tool: ",title)) { v,row =>
                    let _=el_icon(v,row,if memory { ICON_FLOW_MEMORY } else if i>flow_builtin_tools.len { ICON_MCP } else { ICON_CODE },15,th.ink_muted);
                    let _=el_label_grow(v,row,title,14,th.ink_primary,500);
                    if memory && app.flow.draft.memory_on { let _=el_nowrap(v,row,tr(app.zh_locale,"已添加","Added"),13,th.ink_muted); }
                };
                continue;
            }
            let day=kind==FLOW_DAY;
            let model=kind==FLOW_PROVIDER;
            let slot=if model { flow_provider_at(app,i) } else { i };
            if slot<0 { continue; }
            let act=if model { FLOW_MODEL_CHOOSE+slot } else { FLOW_CHOOSE+i-start };
            let title=if trigger { flow_repeat(app.zh_locale,i) } else if day { flow_day(app.zh_locale,i) } else if model { backend_name(slot) } else { app.txt(app.worktrees[i].name) };
            let ax=str(if trigger { "" } else if day { "Schedule: " } else if model { "Provider: " } else { "Target: " },title);
            let _=u.container(box,kgpui::div(flow_option_id(kind,slot)).flex_row().items_center().w_full().h(row_h).min_w(0).gap(9).px(8).rounded(8)
                .bg(if app.flow.cursor==i { th.bg_active } else { rgba(0,0,0,0) }).pressed(th.bg_active)
                .accessible(kgpui::Role.MenuItem).aria_selected(selected==i).on_click(act),ax) { v,row =>
                if trigger || day {
                    if trigger { let _=el_icon(v,row,ICON_CALENDAR_CLOCK,15,th.ink_muted); }
                    let _=el_label_grow(v,row,title,14,th.ink_primary,500);
                    if selected==i { let _=el_icon(v,row,ICON_CHECK,14,th.ink_primary); }
                } else {
                    let _=el_icon(v,row,if model { provider_icon(backend_to_provider(slot)) } else { ICON_BRANCH },15,th.ink_muted);
                    if model { choice_text(v,row,th,title,model_label(app,slot,configured_model(app,slot)),selected==i); }
                    else { choice_text(v,row,th,title,app.txt(app.worktrees[i].path),selected==i); }
                }
            };
        }
        if extra_height>0 { let _=u.child(box,kgpui::div(uid()).h(extra_height).w_full()); }
        if count>cap {
            let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().h(34).gap(6).px(6)) { v,row =>
                let _=el_label_grow(v,row,str(start/cap+1," / ",(count+cap-1)/cap),13,th.ink_muted);
                let _=el_icon_btn(v,row,ICON_ARROW_UP,th,if start>0 { FLOW_PREV } else { 0 },false,25,14,"Previous choices");
                let _=el_icon_btn(v,row,ICON_ARROW_DOWN,th,if end<count { FLOW_NEXT } else { 0 },false,25,14,"Next choices");
            };
        }
    };
}

// Reveal the selected result once, then give scrolling back to the user.
fn reveal_flow_item(app:AppState&,tree:kgpui::Tree&) {
    let id=app.flow_reveal;
    if id==0 { return; }
    app.flow_reveal=0;
    if app.top_view!=TopView.Automations { return; }
    let item=tree.ids.get(id);
    guard item else { return; }
    let row=tree.nodes[item].bounds;
    let box=app.page_scroll.bounds(tree);
    let gap:f32=if app.viewport_h<660 { 24 } else { 64 };
    let top=box.y+gap;
    let bottom=box.y+box.h-gap;
    let shift=if id==9559 || row.y<top || row.h>bottom-top { row.y-top } else { max(0.0,row.y+row.h-bottom) };
    if abs(shift)>0.5 { let _=app.page_scroll.set_offset(tree,kgpui::Point {0,app.page_scroll.offset(tree).y-shift}); }
}
