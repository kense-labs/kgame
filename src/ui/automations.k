namespace kwrok;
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
    let cur=if kind { app.flow.draft.kind } else { app.flow.draft.cadence };
    let pos=if kind { app.motion.cur_flow_kind } else { app.motion.cur_flow_cadence };
    let _=ui.container(parent,kgpui::div(seg).flex_row().w_full().h(34).p(3).rounded(9).bg(th.bg_surface).flex_shrink_0()) { u,strip =>
        for i in count {
            let label=if kind { flow_label(app.zh_locale,i) } else { flow_repeat(app.zh_locale,i) };
            let _=u.container(strip,kgpui::div(9520+base-FLOW_KIND+i).flex_row().items_center().justify_center().flex_1().min_w(0).h_full().rounded(6)
                .hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.Tab).aria_selected(i==cur)
                .on_click(base+i),label) { v,btn =>
                let _=el_nowrap(v,btn,label,13,if cur==i { th.ink_primary } else { th.ink_muted },500);
            };
        }
    };
    paint_reg_segment_pill(seg,count,pos,6,th.bg_tab_active,th.border_subtle);
}
fn flow_form(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let a=app.flow.draft;
    let add=a.id==0;
    let confirm=app.flow.deleting>=0;
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().gap(8)) { u,row =>
        let _=el_icon_btn(u,row,ICON_ARROW_LEFT,th,if confirm { FLOW_CANCEL } else { FLOW_BACK },false,28,16,"Back to Automations");
        let title=if confirm { tr(zh,"删除自动化？","Delete automation?") } else if add { tr(zh,"新建自动化","New automation") } else { tr(zh,"编辑自动化","Edit automation") };
        let _=el_label_grow(u,row,title,17,th.ink_primary,500);
        if !add && !confirm {
            let _=el_icon_btn(u,row,ICON_TRASH,th,if flow_busy(app,a.id) { 0 } else { FLOW_DELETE },false,28,15,"Delete automation",9519);
        }
    };
    if confirm {
        let _=el_text(ui,parent,str(app.txt(a.name),tr(zh," 的计划将被删除，已有运行记录会保留。"," will be removed. Existing runs will remain available.")),14,th.ink_secondary,400,false);
        let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().justify_end().gap(8)) { u,row =>
            let _=el_pill_btn(u,row,tr(zh,"取消","Cancel"),0,th,FLOW_CANCEL,false,false,30,"Cancel deletion",9518);
            let _=el_pill_btn(u,row,tr(zh,"确认删除","Delete"),ICON_TRASH,th,FLOW_CONFIRM,true,false,30,"Confirm deletion",9517,true);
        };
        return;
    }
    let _=el_editor_box(ui,parent,ED_FLOW_NAME,app,th,tr(zh,"自动化名称","Automation name"),36,17,th.bg_composer,true);
    if app.flow.invalid==ED_FLOW_NAME { let _=el_nowrap(ui,parent,tr(zh,"请输入简短的名称","Enter a short name"),13,th.danger); }
    flow_segments(ui,parent,app,th,true);
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).p(3).rounded(12).bg(th.bg_surface).border_1().border_color(th.border_subtle)) { u,box =>
        let target=if flow_workspace(app,a)<0 { tr(zh,"选择工作树","Choose worktree") } else { app.txt(a.dir) };
        tree_selector(u,box,th,tr(zh,"工作树","Worktree"),target,ICON_BRANCH,if app.worktrees.len>1 || flow_workspace(app,a)<0 { FLOW_TARGET } else { 0 },"Automation target",9510);
        if a.kind==FLOW_AGENT {
            tree_selector(u,box,th,tr(zh,"模型","Model"),str(backend_name(a.backend),"  ·  ",app.txt(a.model)),ICON_BOT,FLOW_PROVIDER,"Automation model",9511);
        }
    };
    if a.kind==FLOW_AGENT {
        let _=el_editor_box(ui,parent,ED_FLOW_PROMPT,app,th,tr(zh,"描述要在此工作树中完成的任务…","Describe the task for this worktree…"),96,13,if app.active_editor_id==ED_FLOW_PROMPT { th.bg_active } else { th.bg_composer },true);
    }
    flow_segments(ui,parent,app,th,false);
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().gap(8).min_w(0)) { u,row =>
        let _=el_icon(u,row,ICON_CALENDAR_CLOCK,16,th.ink_muted);
        let _=el_label_grow(u,row,if a.cadence==0 { tr(zh,"每小时按分钟运行","Minutes past each hour") } else { tr(zh,"本地时间","Local time") },13,th.ink_secondary);
        if a.cadence==3 { let _=el_pill_btn(u,row,flow_day(zh,a.weekday),ICON_CHEVRON_DOWN,th,FLOW_DAY,false,false,30,"Schedule day",9512); }
        let _=u.container(row,kgpui::div(uid()).w(76).flex_shrink_0()) { v,box =>
            let _=el_editor_box(v,box,ED_FLOW_TIME,app,th,if a.cadence==0 { ":00" } else { "09:00" },32,14,th.bg_composer,true);
        };
        let _=el_nowrap(u,row,tr(zh,"启用","Enable"),13,th.ink_secondary);
        let _=el_switch(u,row,a.enabled,th,FLOW_ENABLE,"Enable schedule",app.motion.flow_enabled,9513);
    };
    let hint=if a.kind==FLOW_AGENT { tr(zh,"运行时会向所选模型发送任务，并新建对话。定时运行需要保持应用打开。","Runs send this prompt to the selected model in a new chat. Leave the app open for schedules.") }
        else { tr(zh,"在本机只读检查 Git。定时运行需要保持应用打开。","Read-only local Git check. Leave the app open for schedules.") };
    if app.flow.invalid==ED_FLOW_TIME {
        let time_err=if a.cadence==0 { tr(zh,"请输入 0–59 分钟（如 :15）或 00:00–23:59","Use minute 0–59 (e.g. :15) or 00:00–23:59") }
            else { tr(zh,"请输入 00:00 至 23:59 之间的时间","Use a time from 00:00 to 23:59") };
        let _=el_nowrap(ui,parent,time_err,13,th.danger);
    } else if app.flow.invalid==ED_FLOW_PROMPT {
        let _=el_text(ui,parent,tr(zh,"请输入任务描述，不能以 / 开头","Enter a prompt without a leading slash"),13,th.danger,400,false);
    } else { let _=el_text(ui,parent,hint,13,th.ink_muted,400,false); }
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().justify_end().w_full().gap(8)) { u,row =>
        let _=el_pill_btn(u,row,tr(zh,"取消","Cancel"),0,th,FLOW_BACK,false,false,30,"Cancel automation",9516);
        let _=el_pill_btn(u,row,if add { tr(zh,"创建","Create") } else { tr(zh,"保存","Save") },0,th,FLOW_SAVE,true,false,30,"Save automation",9514);
    };
}
fn flow_heading(ui:kgpui::Elements&,parent:i64,title:const u8[:],th:Theme) {
    let _=ui.child(parent,kgpui::div(uid()).text_left().text_size(20).line_height(26).font_weight(600).text_color(th.ink_primary)
        .min_w(0).flex_1().truncate(),title);
}
fn flow_text(ui:kgpui::Elements&,parent:i64,strval:const u8[:],ink:kgpui::Rgba,w:f32,header:bool=false) {
    var el=kgpui::div(uid()).px(2).min_w(0).text_size(if header { 13 } else { 14 })
        .line_height(if header { 18 } else { 20 }).font_weight(400).text_color(ink).text_left().truncate();
    if w>0 { el=el.w(w).flex_shrink_0(); } else { el=el.flex_1(); }
    let _=ui.child(parent,el,strval);
}
fn flow_table(th:Theme,r:f32) -> kgpui::Element {
    kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0().pt(4).px(6).pb(6).rounded(r).border_1().border_color(th.border)
}
fn flow_rule(ui:kgpui::Elements&,parent:i64,th:Theme) {
    let _=ui.child(parent,kgpui::div(uid()).h(1).w_full().flex_shrink_0().bg(th.border_subtle));
}
fn flow_section(ui:kgpui::Elements&,parent:i64,th:Theme,title:const u8[:]) {
    let _=ui.container(parent,kgpui::div(uid()).flex_row().px(8).w_full().items_center().min_h(28)) { u,row =>
        let _=el_label_grow(u,row,title,14,th.ink_primary,500);
    };
}
fn flow_template_title(zh:bool,i:i64) -> const u8[:] {
    if i==FLOW_STATUS { return tr(zh,"每日工作树检查","Daily worktree check"); }
    if i==FLOW_DIFF { return tr(zh,"每周变更摘要","Weekly diff summary"); }
    tr(zh,"审查代码风险","Review code risks")
}
fn flow_templates(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let cols=if width>=960 { 3 } else if width>=640 { 2 } else { 1 };
    let text=[tr(zh,"查看当前分支和未提交的文件。","Check the branch and uncommitted files."),
        tr(zh,"统计暂存区和工作区的改动。","Count staged and unstaged changes."),
        tr(zh,"用新对话检查改动中的潜在问题。","Find potential issues in a new chat.")];
    let icons=[ICON_BRANCH,ICON_DIFF,ICON_AGENT_TASK];
    flow_section(ui,parent,th,tr(zh,"从模板开始","Start from a template"));
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(12).flex_shrink_0()) { u,grid =>
        for j in 0..((3+cols-1)/cols) {
            let _=u.container(grid,kgpui::div(uid()).flex_row().w_full().min_w(0).gap(12)) { v,row =>
                for k in cols {
                    let i=j*cols+k;
                    if i>=3 { let _=v.child(row,kgpui::div(uid()).flex_1()); continue; }
                    let _=v.container(row,kgpui::div(70820000+i).flex_col().flex_1().min_w(0).p(16).rounded(12)
                        .bg(th.bg_surface).border_1().border_color(th.border_subtle).hover(th.bg_active).pressed(th.pill_pressed).on_click(FLOW_TEMPLATE+i),str("Template: ",flow_label(false,i))) { w,card =>
                        let _=w.container(card,kgpui::div(uid()).flex_row().items_center().justify_center().w(32).h(32).rounded(8).bg(th.bg_elevated).mb(12)) { z,head =>
                            let _=el_icon(z,head,icons[i],17,th.ink_primary);
                        };
                        let _=w.child(card,kgpui::div(uid()).w_full().min_w(0).text_left().text_size(14).line_height(20).font_weight(550).text_color(th.ink_primary).truncate(),flow_template_title(zh,i));
                        let _=w.child(card,kgpui::div(uid()).w_full().min_w(0).mt(3).text_left().text_size(13).line_height(19).text_color(th.ink_muted).whitespace_normal(),text[i]);
                        let _=w.container(card,kgpui::div(uid()).flex_row().items_center().gap(6).mt(10).w_full().min_w(0)) { z,meta =>
                            let _=el_icon(z,meta,ICON_CALENDAR_CLOCK,13,th.ink_faint);
                            let _=el_nowrap(z,meta,flow_repeat(zh,if i==1 { 3 } else { 2 }),12,th.ink_muted);
                            let _=el_icon(z,meta,ICON_ARROW_RIGHT,11,th.ink_faint);
                            let _=el_label_grow(z,meta,flow_label(zh,i),12,th.ink_muted);
                        };
                    };
                }
            };
        }
    };
}
fn flow_toolbar(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let small=width<440;
    let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().min_w(0).items_center().gap(12).px(8).min_h(28)) { u,bar =>
        let items=[tr(zh,"全部","All"),tr(zh,"已启用","Active"),tr(zh,"已暂停","Paused")];
        let ids=["All automations","Enabled automations","Paused automations"];
        let _=u.container(bar,kgpui::div(uid()).flex_row().items_center().flex_1().min_w(0)) { u2,slot =>
            let _=u2.container(slot,kgpui::div(9549).flex_row().items_center().w(if small { 186 } else { 228 }).h(30).p(2).rounded(9)
                .bg(th.bg_surface).border_1().border_color(th.border_subtle)) { v,tabs =>
                paint_reg_segment_pill(9549,3,app.motion.cur_flow_filter_pos,7.0,th.bg_tab_active,th.border_subtle);
                for i in 0..3 {
                    let selected=app.flow_filter==i;
                    let _=v.container(tabs,kgpui::div(9550+i).flex_row().flex_1().min_w(0).h_full().px(if small { 4 } else { 8 }).rounded(7)
                        .items_center().justify_center()
                        .hover(if selected { rgba(0,0,0,0) } else { th.bg_hover }).accessible(kgpui::Role.Tab).aria_selected(selected)
                        .on_click(FLOW_FILTER+i),ids[i]) { w,tab =>
                        let _=el_nowrap(w,tab,items[i],13,if selected { th.ink_primary } else { th.ink_muted },if selected { 550 } else { 420 });
                    };
                }
            };
        };
        if !small {
            let _=u.container(bar,kgpui::div(uid()).flex_row().items_center().min_w(0).w(if width<610 { 120 } else { 160 })
                .h(28).px(7).rounded(7).border_1().border_color(if app.active_editor_id==ED_FLOW_FILTER { th.border_strong } else { th.border })) { v,box =>
                let _=el_icon(v,box,ICON_SEARCH,14,th.ink_muted);
                let _=v.container(box,kgpui::div(uid()).flex_1().min_w(0)) { w,field =>
                    let _=el_editor_box(w,field,ED_FLOW_FILTER,app,th,tr(zh,"搜索","Search"),26,13,rgba(0,0,0,0),false);
                };
                if ed_flow_filter.text.len>0 { let _=el_icon_btn(v,box,ICON_CLOSE,th,FLOW_CLEAR,false,18,11,"Clear automation search"); }
            };
        }
    };
    if small {
        let _=el_editor_box(ui,parent,ED_FLOW_FILTER,app,th,tr(zh,"搜索自动化","Search automations"),30,13,th.bg_composer);
    }
}
fn flow_rows(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let wide=width>=880;
    let read_only=app.flow.readonly || app.flow.observing;
    let run_w:f32=if wide { 160 } else if width<460 { 78 } else { 128 };
    let simple=width<545;
    let tiny=width<375;
    let _=ui.container(parent,flow_table(th,12)) { u,list =>
        let _=u.container(list,kgpui::div(uid()).flex_row().items_center().h(42).w_full().min_w(0).gap(12).px(8)) { v,row =>
            flow_text(v,row,tr(zh,"标题","Title"),th.ink_muted,0,true);
            if wide { flow_text(v,row,tr(zh,"模型","Model"),th.ink_muted,150,true); }
            if !simple { flow_text(v,row,tr(zh,"工具","Tools"),th.ink_muted,if wide { 240 } else { 112 },true); }
            if !tiny { flow_text(v,row,tr(zh,"运行","Runs"),th.ink_muted,run_w,true); }
            let _=v.child(row,kgpui::div(uid()).w(96).flex_shrink_0());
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
                .hover(if th.dark { c_rgba(0xf5f5f5,0.08) } else { th.bg_hover }).pressed(th.bg_active)
                .on_click(if read_only { 0 } else { FLOW_EDIT+i }),str("Automation: ",label)) { v,row =>
                let status=if busy { tr(zh,"运行中","Running") } else if a.enabled { tr(zh,"已启用","Active") } else { tr(zh,"已暂停","Paused") };
                let _=v.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0).px(2).py(12).gap(2)) { w,info =>
                    let _=w.child(info,kgpui::div(uid()).w_full().min_w(0).text_left().text_size(14).line_height(20).text_color(th.ink_primary).truncate(),label);
                    if !wide {
                        let _=w.child(info,kgpui::div(uid()).w_full().min_w(0).text_left().text_size(13).line_height(18).text_color(th.ink_muted).truncate(),
                            str(flow_schedule(zh,a),"  ·  ",if tiny { status } else { path_basename(app.txt(a.dir)) }));
                    }
                };
                if wide { flow_text(v,row,if a.kind==FLOW_AGENT { app.txt(a.model) } else { "—" },th.ink_secondary,150); }
                if !simple {
                    let tool=if wide { str(flow_label(zh,a.kind),"  ·  ",path_basename(app.txt(a.dir))) } else { str(flow_label(zh,a.kind)) };
                    flow_text(v,row,tool,th.ink_secondary,if wide { 240 } else { 112 });
                }
                if !tiny {
                    let runs=if wide && a.enabled && !busy { flow_schedule(zh,a) } else { str(status) };
                    flow_text(v,row,runs,if a.enabled || busy { th.ink_primary } else { th.ink_muted },run_w);
                }
                let _=v.container(row,kgpui::div(uid()).flex_row().items_center().w(96).gap(8).flex_shrink_0()) { w,ops =>
                    if busy {
                        let _=w.container(ops,kgpui::div(70801000+i).flex_row().items_center().justify_center().w(24).h(24).rounded(6).accessible(kgpui::Role.Button),str("Run: ",label)) { x,sp =>
                            let _=el_spinner(x,sp,14,th.codex_accent);
                        };
                    } else {
                        let _=el_icon_btn(w,ops,ICON_PLAY,th,if read_only { 0 } else { FLOW_RUN+i },false,24,14,str("Run: ",label),70801000+i);
                    }
                    let _=el_icon_btn(w,ops,ICON_EDIT,th,if read_only { 0 } else { FLOW_EDIT+i },false,24,14,str("Edit: ",label),70802000+i);
                    let _=el_switch(w,ops,a.enabled,th,if read_only { 0 } else { FLOW_TOGGLE+i },str(if a.enabled { "Pause: " } else { "Resume: " },label),app.motion.flow_switch[i],70900000+i);
                };
            };
        }
        if count==0 {
            let _=u.container(list,kgpui::div(uid()).flex_col().w_full().items_center().justify_center().min_h(120).gap(10)) { v,empty =>
                let _=el_nowrap(v,empty,tr(zh,"没有匹配的自动化","No matching automations"),13,th.ink_muted);
                let _=el_pill_btn(v,empty,tr(zh,"清除筛选","Reset filters"),0,th,FLOW_CLEAR,false,false,24,"Reset automation filters");
            };
        }
    };
}
fn flow_history(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    if app.flow_runs.len==0 { return; }
    let tiny=width<380;
    flow_section(ui,parent,th,tr(zh,"最近运行","Recent runs"));
    let _=ui.container(parent,flow_table(th,8)) { u,list =>
        let _=u.container(list,kgpui::div(uid()).flex_row().items_center().h(42).w_full().min_w(0).gap(12).px(8)) { v,row =>
            let _=v.child(row,kgpui::div(uid()).w(14));
            flow_text(v,row,tr(zh,"名称","Name"),th.ink_muted,0,true);
            if !tiny { flow_text(v,row,tr(zh,"开始时间","Started"),th.ink_muted,110,true); }
            flow_text(v,row,tr(zh,"状态","Status"),th.ink_muted,if tiny { 64 } else { 92 },true);
        };
        var i=app.flow_runs.len;
        while i>0 {
            i--;
            let r=app.flow_runs[i];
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
fn flow_list(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let empty=app.flows.len==0;
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(8).px(8).min_h(28)) { u,bar =>
        flow_heading(u,bar,tr(zh,"自动化","Automations"),th);
        if !app.flow.readonly && !app.flow.observing {
            let _=el_pill_btn(u,bar,tr(zh,"新建自动化","New automation"),ICON_PLUS,th,if app.flows.len<FLOW_LIMIT { FLOW_NEW } else { 0 },true,false,28,"New automation",9554);
        }
    };
    if app.flow.observing {
        let _=el_text(ui,parent,tr(zh,"另一窗口正在运行自动化，完成后会自动刷新。","Another window is running automations. This list will refresh when it finishes."),14,th.ink_muted,400,false);
    } else if app.flow.readonly {
        let _=el_text(ui,parent,tr(zh,"配置文件读取失败，已停止定时任务并保留原文件。","Could not read the settings file. Schedules are suspended and the file is unchanged."),13,th.danger,400,false);
    }
    if !empty {
        flow_toolbar(ui,parent,app,th,width);
        flow_rows(ui,parent,app,th,width);
    } else if !app.flow.readonly {
        let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).items_center().justify_center()
            .py(32).px(20).gap(12).rounded(12).border_1().border_color(th.border)) { u,box =>
            let _=el_icon(u,box,ICON_AGENT_TASK,24,th.ink_muted);
            let _=u.container(box,kgpui::div(uid()).flex_col().items_center().w_full().min_w(0).gap(2)) { v,text =>
                let _=el_nowrap(v,text,tr(zh,"暂无自动化","No automations yet"),14,th.ink_primary,500);
                let _=v.child(text,kgpui::div(uid()).w_full().min_w(0).text_size(14).line_height(20).text_color(th.ink_muted).whitespace_normal(),
                    tr(zh,"定时检查工作树，或在新对话中处理重复任务。","Schedule worktree checks or run recurring tasks in a new chat."));
            };
            let _=el_pill_btn(u,box,tr(zh,"新建自动化","New automation"),ICON_PLUS,th,FLOW_NEW,false,false,24,"Create first automation",9556);
        };
    }
    flow_history(ui,parent,app,th,width);
    if empty && !app.flow.readonly { flow_templates(ui,parent,app,th,width); }
    flow_section(ui,parent,th,tr(zh,"快捷操作","Quick actions"));
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(2)) { u,list =>
        let cmds=["/sh git status","/diff","/help"];
        let icons=[ICON_BRANCH,ICON_DIFF,ICON_MSG_SQUARE];
        for i in 0..3 {
            let title=if i==2 { tr(zh,"本地命令帮助","Local commands") } else { flow_label(zh,i) };
            let _=u.container(list,kgpui::div(70804000+i).flex_row().items_center().w_full().h(40).min_w(0).px(8).gap(8).rounded(8)
                .hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_QUICK_SLASH_BASE+i),str("Run Automation: ",cmds[i])) { v,row =>
                let _=el_icon(v,row,icons[i],20,th.ink_muted);
                let _=el_label_grow(v,row,title,13,th.ink_secondary);
                if width>=420 { let _=el_nowrap(v,row,if i==0 { "/sh git status -sb" } else { cmds[i] },13,th.ink_muted); }
                let _=el_icon(v,row,ICON_PLAY,14,th.ink_muted);
            };
        }
    };
}
fn build_automations_page(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,eff:EffectiveLayout) {
    let edit=app.flow.editing;
    let inset:f32=if app.viewport_w<=639 { 24 } else { 48 };
    let width=min(1152.0,eff.center_w)-2*inset;
    let short=app.viewport_h<660;
    let top:f32=if edit { 12 } else if app.viewport_w<=639 { 24 } else { 64 };
    let fade=app.motion.cur_view_fade;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden().bg(th.bg_canvas)) { u,root =>
        build_page_header(u,root,app,th,eff,if edit { tr(app.zh_locale,"自动化","Automations") } else { "" },"");
        let _=u.container(root,kgpui::div(9006).track_scroll(app.page_scroll).flex_col().items_center().flex_1().w_full().min_w(0).min_h(0)
            .px(inset).pt(top).pb(if short { 24 } else { 64 }).overflow_hidden()) { v,scroll =>
            let _=v.container(scroll,kgpui::div(9555).flex_col().w_full().max_w(if edit { 760 } else { 1152.0-2*inset }).min_w(0)
                .opacity(0.78+0.22*fade).flex_shrink_0().gap(if edit { if short { 10 } else { 16 } } else { 24 })) { w,body =>
                if edit { flow_form(w,body,app,th); } else { flow_list(w,body,app,th,width); }
            };
        };
    };
}

fn flow_menu(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    if app.top_view!=TopView.Automations || !app.flow.editing || app.palette_open { return; }
    let kind=flow_menu_kind(app);
    let open=app.flow.menu!=0;
    if kind==0 || (!open && app.motion.cur_flow_pop<=0.001) { return; }
    let count=flow_options(app);
    let cap=flow_capacity(app);
    let start=app.flow.cursor/cap*cap;
    let end=min(count,start+cap);
    let selected=flow_selected(app);
    if open { let _=ui.child(parent,kgpui::div(uid()).absolute().top(0).left(0).size_full().on_click(FLOW_DISMISS),"","Close automation choices"); }
    let row_h=flow_option_height(app);
    let height:f32=14+(end-start)*row_h+(if count>cap { 34 } else { 0 });
    // Keep the menu on the same side of its trigger on shorter pages.
    let extra_height:f32=if count>cap { (cap-end+start)*row_h } else { 0 };
    let pop=chat_popup(9515,app.flow.anchor,height+extra_height,app,th,app.motion.cur_flow_pop,if kind==FLOW_DAY { 200 } else { 320 },open);
    let _=ui.container(parent,pop,"Automation choices") { u,box =>
        for i in start..end {
            let day=kind==FLOW_DAY;
            let model=kind==FLOW_PROVIDER;
            let title=if day { flow_day(app.zh_locale,i) } else if model { backend_name(i) } else { app.txt(app.worktrees[i].name) };
            let ax=str(if day { "Schedule: " } else if model { "Provider: " } else { "Target: " },title);
            let _=u.container(box,kgpui::div(71000000+(kind-FLOW_TARGET)*1000000+i).flex_row().items_center().w_full().h(row_h).min_w(0).gap(9).px(8).rounded(8)
                .bg(if app.flow.cursor==i { th.bg_active } else { rgba(0,0,0,0) }).hover(th.bg_hover).pressed(th.bg_active)
                .accessible(kgpui::Role.MenuItem).on_click(FLOW_CHOOSE+i-start),ax) { v,row =>
                if day {
                    let _=el_label_grow(v,row,title,14,th.ink_primary,500);
                    if selected==i { let _=el_icon(v,row,ICON_CHECK,14,th.ink_primary); }
                } else {
                    let _=el_icon(v,row,if model { ICON_BOT } else { ICON_BRANCH },15,th.ink_muted);
                    choice_text(v,row,th,title,if model { configured_model(app,i) } else { app.txt(app.worktrees[i].path) },selected==i);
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
    let shift=if row.y<top || row.h>bottom-top { row.y-top } else { max(0.0,row.y+row.h-bottom) };
    if abs(shift)>0.5 { let _=app.page_scroll.set_offset(tree,kgpui::Point {0,app.page_scroll.offset(tree).y-shift}); }
}
