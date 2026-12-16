namespace kgame;
import std;
import math;
import kgpui;

let CONTEXT_TOGGLE:i64=164000000; // + pane
let CONTEXT_MINIMIZE:i64=164000100;
let CONTEXT_REPORT:i64=164000101;
let CONTEXT_REFRESH:i64=164000102;
let CONTEXT_COLLAPSE:i64=164000103;
let CONTEXT_ROW:i64=164000110;
let CONTEXT_DETAIL:i64=164000120;
let CONTEXT_CARD:i64=164000150;
let CONTEXT_SCROLL:i64=164000151;
let CONTEXT_REPORT_SCROLL:i64=164000152;
let CONTEXT_PLOT:i64=164000153;
let PAINT_CONTEXT:i64=18;

struct ContextPanel {
    preview:i64= -1,
    report:i64= -1,
    data:ContextUsage=ContextUsage {..},
    report_data:ContextUsage=ContextUsage {..},
    expanded:i64=0,
    reveal:i64= -1,
}

fn context_label(i:i64,zh:bool) -> const u8[:] {
    let names=[tr(zh,"系统提示词","System prompt"),tr(zh,"工具定义","Tool definitions"),tr(zh,"规则","Rules"),
        tr(zh,"技能","Skills"),tr(zh,"MCP 和动态工具","MCP and dynamic tools"),
        tr(zh,"子智能体定义","Subagent definitions"),tr(zh,"对话","Conversation")];
    names[i]
}
fn context_color(i:i64) -> kgpui::Rgba {
    let colors=[c_rgb(0xa4a4a4),c_rgb(0xae90ff),c_rgb(0x42cb7e),c_rgb(0xf69f16),c_rgb(0xff6cac),c_rgb(0x71afff),c_rgb(0xff7c55)];
    colors[i]
}

struct ContextTrack {
    widths:f32[7]=[0;7], gap:f32=0, remaining:f32=0, reported:f32=0,
}

// Give every nonempty category a visible mark. At capacity, fit only the
// excess above those minima into the space left after separators.
fn context_track(usage:ContextUsage,width:f32) -> ContextTrack {
    var track=ContextTrack {remaining:max(0.0,width),..};
    if usage.external && usage.limit>0 && width>0 {
        // The CLI can report occupancy without a breakdown by category.
        track.reported=width*((usage.total as f32)/usage.limit);
        track.remaining=max(0.0,width-track.reported);
        return track;
    }
    var count:i64=0;
    for part in usage.parts { if part>0 { count++; } }
    if width<=0 || count==0 { return track; }
    let denom=max(1,max(usage.total,usage.limit)) as f32;
    track.gap=min(1.0,width/(5.0*count-1.0));
    let minimum=4.0*track.gap;
    // Only the space between separators is available for the data. A
    // nonempty unused segment needs one more separator after the last bin.
    let available=width-(count-1)*track.gap;
    let pixels=max(0.0,available-(if usage.total<usage.limit { track.gap } else { 0.0 }));
    let room=max(0.0,available-count*minimum);
    var excess:f32=0;
    for i in usage.parts.len {
        if usage.parts[i]<=0 { continue; }
        let natural=round(pixels*usage.parts[i]*2.0/denom)*0.5;
        track.widths[i]=max(0.0,natural-minimum);
        excess+=track.widths[i];
    }
    let full=usage.total>=usage.limit || excess+track.gap>=room;
    let scale=if !full { 1.0 } else if excess>0 { room/excess } else { 0.0 };
    var left=count;
    for i in usage.parts.len {
        if usage.parts[i]<=0 { continue; }
        if left<count { track.remaining=max(0.0,track.remaining-track.gap); }
        let w=if full && left==1 { track.remaining } else { minimum+track.widths[i]*scale };
        track.widths[i]=min(track.remaining,w);
        track.remaining-=track.widths[i];
        left--;
    }
    track.remaining=max(0.0,track.remaining-track.gap);
    track
}

fn context_short(n:i64,zh:bool) -> u8[>..] {
    let scale=if zh { 10000 } else { 1000 };
    if n<scale { return str(n); }
    let tenths=(n+scale/20)/(scale/10);
    let suffix=if zh { "万" } else { "k" };
    if tenths%10==0 { return str(tenths/10,suffix); }
    str(tenths/10,".",tenths%10,suffix)
}
fn context_available(app:AppState&,sid:i64) -> bool {
    let si=find_session_idx(app,sid);
    si>=0 && app.sessions[si].worktree_id==app.active_worktree_id
}
fn context_space(app:AppState&,group:i64,sid:i64,pane_w:f32) -> f32 {
    app.plan.frames[group].h-app.motion.cur_composer_height-140-welcome_extra_height(app,sid,group,pane_w,chat_column_limit(app))
}
fn context_open_report(app:AppState&,sid:i64,category:i64,now:i64) {
    app.context_panel.preview= -1;
    app.context_panel.report=sid;
    app.context_panel.report_data=context_usage(app,sid);
    app.context_panel.reveal=category;
    app.context_panel.expanded=if category==7 { 1 } else { 1<<category };
    apps_open_tab(app,AppsTab.Context,now);
}
fn context_action(app:AppState&,act:i64,now:i64) -> bool {
    if app.top_view!=TopView.Workspace || app.palette_open || app.create_modal_open || app.floating_terminal_open ||
       app.file_view.open || app.github_login_open || app.remove_target>=0 { return false; }
    if act>=CONTEXT_TOGGLE && act<CONTEXT_TOGGLE+PANE_LIMIT {
        let g=act-CONTEXT_TOGGLE;
        let tid=active_tab_id_for_group(app,g);
        let ti=find_tab_idx(app,tid);
        if ti<0 || !group_visible(compute_effective_layout(app),g) || app.tabs[ti].kind!=PaneKind.Chat { return false; }
        let sid=app.tabs[ti].session_id;
        if !context_available(app,sid) || is_home_empty(app,sid) { return false; }
        if g!=app.focused_group && !select_tab(app,tid,now) { return false; }
        if app.context_panel.preview==sid { app.context_panel.preview= -1; return true; }
        let pane=app.plan.frames[g];
        if pane.h>0 && context_space(app,g,sid,pane.w)<125 {
            context_open_report(app,sid,7,now);
            return true;
        }
        app.context_panel.data=context_usage(app,sid);
        if app.context_panel.report==sid { app.context_panel.report_data=app.context_panel.data; }
        app.context_panel.preview=sid;
        return true;
    }
    if act==CONTEXT_MINIMIZE || act==CONTEXT_REPORT || (act>=CONTEXT_ROW && act<CONTEXT_ROW+7) {
        let sid=app.context_panel.preview;
        if sid!=app.composer_session || !context_available(app,sid) { return false; }
        app.context_panel.preview= -1;
        if act==CONTEXT_MINIMIZE { return true; }
        context_open_report(app,sid,if act==CONTEXT_REPORT { 7 } else { act-CONTEXT_ROW },now);
        return true;
    }
    if !app.apps_panel_open || app.apps_tab!=AppsTab.Context || !context_available(app,app.context_panel.report) { return false; }
    if act==CONTEXT_REFRESH {
        app.context_panel.report_data=context_usage(app,app.context_panel.report);
        if app.context_panel.preview==app.context_panel.report { app.context_panel.data=app.context_panel.report_data; }
        return true;
    }
    if act==CONTEXT_COLLAPSE {
        app.context_panel.expanded=if app.context_panel.expanded==0 { 127 } else { 0 };
        return true;
    }
    if act>=CONTEXT_DETAIL && act<CONTEXT_DETAIL+7 {
        let index=act-CONTEXT_DETAIL;
        app.context_panel.expanded=app.context_panel.expanded^(1<<index);
        app.context_panel.reveal=index;
        return true;
    }
    false
}
fn context_reveal(app:AppState&,tree:kgpui::Tree&) {
    if !app.apps_panel_open || app.apps_tab!=AppsTab.Context || app.context_panel.reveal<0 { return; }
    // Opening the panel starts at zero width. Keep the pending jump until
    // layout has mounted the scroll view and its final line wrapping.
    let scroll=kgpui::scroll_handle(CONTEXT_REPORT_SCROLL);
    let i=app.context_panel.reveal;
    let box=scroll.bounds(tree);
    if box.h<=0 || box.w<=0 || abs(app.motion.cur_right_w-app.apps_panel_width)>0.5 { return; }
    let idx=tree.ids.get(CONTEXT_DETAIL+min(6,i));
    guard idx else { return; }
    app.context_panel.reveal= -1;
    if i==7 { let _=scroll.scroll_to_top(tree); return; }
    let row=tree.nodes[idx].bounds;
    if row.y<box.y || row.y+110>box.y+box.h {
        let _=scroll.set_offset(tree,kgpui::Point {0,scroll.offset(tree).y+box.y+12-row.y});
    }
}

fn context_arc(scene:kgpui::Scene&,mask:kgpui::Rect,box:kgpui::Rect,ink:kgpui::Rgba,thick:f32,from:f32,to:f32) {
    if to<=from { return; }
    let radius=(box.w-thick)/2;
    let steps=max(2,ceil((to-from)*(if box.w>20 { 152.0 } else { 24.0 })) as! i64);
    var arc:kgpui::Point[>..<]=[];
    for i in 0..steps+1 {
        let angle=(from+(to-from)*i/steps)*6.2831853;
        arc.push(kgpui::Point {radius*sin(angle),-radius*cos(angle)});
    }
    scene.path(mask,box,ink.ink,arc,thick);
}
// At 12 pt a polygonal stroke leaves visible corners. Sample the circular
// band at Retina resolution, keeping the centre clear for the hover fill.
fn paint_context_ring(th:Theme,scene:kgpui::Scene&,mask:kgpui::Rect,box:kgpui::Rect,slot:PaintSlot) {
    let track=if th.dark { c_rgb(0x3f3f3f) } else { c_rgb(0xe6e6e6) };
    let steps=round(slot.val*1024) as i64;
    let sweep=steps*6.2831853/1024.0;
    var pixels:u8[2304]=[0;2304];
    for y in 0..24 {
        for x in 0..24 {
            let dx=x-11.5;
            let dy=y-11.5;
            let coverage=clamp(2.5-abs(sqrt(dx*dx+dy*dy)-10.0),0.0,1.0);
            if coverage<=0 { continue; }
            var ink=track.ink;
            if steps>0 {
                let angle=atan2(dx,-dy)+(if dx<0 { 6.2831853 } else { 0.0 });
                if angle<sweep { ink=th.ink_secondary.ink; }
            }
            let i=(24*y+x)*4;
            pixels[i]=ink.r; pixels[i+1]=ink.g; pixels[i+2]=ink.b;
            pixels[i+3]=round(255*coverage) as! u8;
        }
    }
    let version=steps+(if th.dark { 2048 } else { 0 });
    let _=scene.image_rgba(mask,box,slot.node_id,version,24,24,pixels);
}

fn paint_context_plot(app:AppState&,th:Theme,scene:kgpui::Scene&,mask:kgpui::Rect,box:kgpui::Rect,slot:PaintSlot) {
    if slot.a!=0 {
        paint_context_ring(th,scene,mask,box,slot);
        return;
    }
    let width=round(box.w*0.135);
    let base=if th.dark { c_rgb(0x2b2b2b) } else { c_rgb(0xe6e6e6) };
    context_arc(scene,mask,box,base,width,0,1);
    let usage=app.context_panel.report_data;
    if usage.external && usage.limit>0 {
        context_arc(scene,mask,box,th.ink_secondary,width,0,(usage.total as f32)/usage.limit);
        return;
    }
    var n=0;
    let scale=max(1,max(usage.total,usage.limit)) as f32;
    for i in 0..7 {
        let part=usage.parts[i];
        if part==0 { continue; }
        let end=(n+part)/scale;
        let gap=min(0.004,part/scale*0.15);
        context_arc(scene,mask,box,context_color(i),width,n/scale+gap,end-gap);
        n+=part;
    }
}
fn context_plot(ui:kgpui::Elements&,parent:i64,app:AppState&,size:f32,id:i64,sid:i64= -1) {
    let _=ui.child(parent,kgpui::div(id).w(size).h(size).flex_shrink_0());
    let small=sid>=0;
    var used:f32=0;
    if small {
        let usage=if app.context_panel.preview==sid { app.context_panel.data } else { reported_context(app,find_session_idx(app,sid)) };
        if usage.limit>0 { used=clamp((usage.total as f32)/usage.limit,0.0,1.0); }
    }
    let _=paint_index.insert(id,paint_slots.len);
    paint_slots.push(PaintSlot {node_id:id,kind:PAINT_CONTEXT,a:if small { 1 } else { 0 },val:used,..});
}

fn context_button(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,group:i64,sid:i64) {
    let on=app.context_panel.preview==sid;
    let el=kgpui::div(CONTEXT_TOGGLE+group).w(20).h(20).rounded(4).flex_shrink_0().items_center().justify_center()
        .bg(if on { th.bg_active } else { rgba(0,0,0,0) }).hover(th.bg_hover).pressed(th.bg_active_hover)
        .aria_expanded(on).on_click(CONTEXT_TOGGLE+group);
    let _=ui.container(parent,el,"Context usage") { u,btn =>
        let _=u.aria_description(btn,tr(app.zh_locale,"上下文用量","Context usage"));
        context_plot(u,btn,app,12,CONTEXT_PLOT+10+group,sid);
    };
}

fn context_preview(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,pane_w:f32,height:f32) {
    let zh=app.zh_locale;
    let usage=app.context_panel.data;
    let inset=composer_inset(pane_w);
    let width=min(chat_column_limit(app),pane_w-2*inset);
    let h=if height<125 { 34.0 } else { min(275.0,height) };
    let border=if th.dark { c_rgb(0x393939) } else { th.border };
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().px(inset).items_center().pt(6).pb(2).flex_shrink_0()) { u,wrap =>
        let _=u.container(wrap,kgpui::div(CONTEXT_CARD).flex_col().w_full().max_w(chat_column_limit(app)).min_w(0).h(h).flex_shrink_0()
            .rounded(12).border_1().border_color(border).bg(th.popover).overflow_hidden().accessible(kgpui::Role.Region),"Context usage preview") { v,box =>
            let _=v.container(box,kgpui::div(uid()).flex_row().w_full().h(32).pt(2).pl(11).pr(3).gap(6).items_center().flex_shrink_0()) { a,row =>
                let _=el_nowrap(a,row,tr(zh,"上下文用量","Context usage"),14,th.ink_secondary,418);
                let _=a.container(row,kgpui::div(CONTEXT_REPORT).h(20).px(2).rounded(4).hover(th.bg_hover)
                    .pressed(th.bg_active).items_center().justify_center().on_click(CONTEXT_REPORT),"View context report") { b,btn =>
                    let _=el_nowrap(b,btn,tr(zh,"查看报告","View report"),14,th.ink_muted,460);
                };
                let _=a.child(row,kgpui::div(uid()).flex_1().min_w(0));
                let _=a.container(row,kgpui::div(CONTEXT_MINIMIZE).w(20).h(20).rounded(4).items_center().justify_center()
                    .hover(th.bg_hover).pressed(th.bg_active).on_click(CONTEXT_MINIMIZE),"Minimize context") { b,btn =>
                    let _=b.child(btn,kgpui::div(uid()).w(10).h(1).rounded_full().bg(th.ink_muted));
                };
            };
            if h<125 { return; }
            let _=v.container(box,kgpui::div(uid()).flex_row().w_full().h(25).px(11).gap(6).items_center().flex_shrink_0()) { a,row =>
                let status=if usage.limit>0 { str(tr(zh,"已用 ","Used "),usage.total*100/usage.limit,"%") }
                    else if usage.external { str(tr(zh,"由 CLI 管理","Managed by CLI")) }
                    else { str(tr(zh,"估算用量","Estimated usage")) };
                let _=el_label_grow(a,row,status,13,th.ink_secondary,418);
                let value=if usage.limit>0 { str("~",context_short(usage.total,zh)," / ",context_short(usage.limit,zh)," token") }
                    else if usage.external && usage.total==0 { str(tr(zh,"用量未知","Unknown")) }
                    else { str("~",context_short(usage.total,zh)," token") };
                let _=el_nowrap(a,row,value,13,th.ink_secondary,418);
            };
            let bar=context_track(usage,width-24.0);
            let _=v.container(box,kgpui::div(uid()).w_full().h(21).pt(4).px(11).gap(bar.gap).flex_row().flex_shrink_0()) { a,track =>
                if bar.reported>0 { let _=a.child(track,kgpui::div(uid()).w(bar.reported).h(5).rounded_full().bg(th.ink_secondary)); }
                for i in 0..7 {
                    if bar.widths[i]<=0 { continue; }
                    let _=a.child(track,kgpui::div(uid()).w(bar.widths[i]).h(5).rounded_full().bg(context_color(i)));
                }
                if bar.remaining>0 { let _=a.child(track,kgpui::div(uid()).w(bar.remaining).h(5).rounded_full().bg(th.bg_active)); }
            };
            let _=v.container(box,kgpui::div(CONTEXT_SCROLL).w_full().min_h(0).flex_1().flex_col().px(5).gap(1).pb(6)
                .track_scroll(kgpui::scroll_handle(CONTEXT_SCROLL)).overflow_hidden()) { a,list =>
                for i in 0..7 {
                    let _=a.container(list,kgpui::div(CONTEXT_ROW+i).flex_row().items_center().w_full().min_w(0).h(26)
                        .px(6).gap(8).rounded(6).flex_shrink_0().hover(th.bg_hover).pressed(th.bg_active)
                        .on_click(CONTEXT_ROW+i),str("Context category: ",context_label(i,zh))) { b,row =>
                        let _=b.child(row,kgpui::div(uid()).w(12).h(12).rounded(2).bg(context_color(i)).flex_shrink_0());
                        let _=el_label_grow(b,row,context_label(i,zh),13,th.ink_primary,418);
                        let number=if usage.external && usage.parts[i]==0 { str("—") } else { str(usage.parts[i]) };
                        let _=el_nowrap(b,row,number,13,th.ink_secondary,418);
                    };
                }
            };
        };
    };
}

fn context_description(i:i64,zh:bool) -> const u8[:] {
    let text=[
        tr(zh,"当前工作目录、分支、目标和模式指令。","Current folder, branch, goal and mode instructions."),
        tr(zh,"当前模式下发给模型的内置工具定义。","Built-in tool schemas sent to this model in the current mode."),
        tr(zh,"本次请求中启用的工作区规则。","Workspace rules included with the request."),
        tr(zh,"已注入提示词的技能清单。","Skill descriptions included in the prompt."),
        tr(zh,"本次可用的 MCP 工具定义。","Definitions for MCP tools available to this request."),
        tr(zh,"仅统计独立的子智能体定义。协调任务工具归入工具定义。","Dedicated subagent definitions. The orchestration tool is counted under tools."),
        tr(zh,"保留的对话、压缩摘要和当前轮次的工具交互。","Retained conversation, compact summary and current tool exchanges.")
    ];
    text[i]
}

fn context_report(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let sid=app.context_panel.report;
    let si=find_session_idx(app,sid);
    let usage=app.context_panel.report_data;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().flex_1().min_w(0).h_full().overflow_hidden(),"Context usage report") { u,body =>
        let _=u.container(body,kgpui::div(uid()).w_full().h(45).px(8).flex_row().items_center().gap(6)
            .border_b_1().border_color(th.border_subtle).flex_shrink_0()) { v,bar =>
            let _=el_label_grow(v,bar,tr(zh,"上下文用量","Context usage"),14,th.ink_primary,520);
            let _=el_icon_btn(v,bar,ICON_REFRESH,th,CONTEXT_REFRESH,false,28,14,"Refresh context report",CONTEXT_REFRESH);
        };
        if si<0 || !context_available(app,sid) {
            let _=el_text(u,body,tr(zh,"会话已关闭","Chat closed"),14,th.ink_muted);
            return;
        }
        let padding:f32=if width<410 { 16 } else { 32 };
        let available=max(100.0,width-padding*2);
        let _=u.container(body,kgpui::div(CONTEXT_REPORT_SCROLL).w_full().min_h(0).flex_1().flex_col().items_center()
            .px(padding).py(24).track_scroll(kgpui::scroll_handle(CONTEXT_REPORT_SCROLL)).overflow_hidden()) { v,list =>
            let _=v.container(list,kgpui::div(uid()).w_full().max_w(764).min_w(0).flex_col().gap(8).flex_shrink_0()) { a,col =>
                let _=el_text(a,col,tr(zh,"上下文用量报告","Context usage report"),13,th.ink_muted,460);
                let _=el_text(a,col,app.txt(app.sessions[si].title),23,th.ink_primary,520);
                let wi=find_worktree_idx(app,app.sessions[si].worktree_id);
                let n=if width<410 { 1 } else { 3 };
                for row in 3/n {
                    let _=a.container(col,kgpui::div(uid()).mt(if row==0 { 14 } else { 0 }).w_full().flex_row().gap(12).flex_shrink_0()) { b,summary =>
                        for j in n {
                            let i=row*n+j;
                            let label=if i==0 { tr(zh,"仓库","Repository") } else if i==1 { tr(zh,"上下文大小","Context size") } else { tr(zh,"已用 token 数","Tokens used") };
                            let value=if i==0 { if wi>=0 { str(app.txt(app.worktrees[wi].name)) } else { str("—") } }
                                else if i==1 { if usage.limit>0 { context_short(usage.limit,zh) } else { str(tr(zh,"未知","Unknown")) } }
                                else if usage.external && usage.total==0 { str("—") } else { str("~",context_short(usage.total,zh)) };
                            let _=b.container(summary,kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(5)) { c,cell =>
                                let _=el_text(c,cell,label,13,th.ink_muted,418);
                                let _=el_text(c,cell,value,16,th.ink_primary,500);
                            };
                        }
                    };
                }
                let description=if usage.external && usage.limit>0 {
                    tr(zh,"用量来自 CLI 最近一次请求。CLI 未提供各分类的明细。",
                        "The CLI reported usage for the latest request without a category breakdown.")
                } else if usage.external {
                    tr(zh,"此会话由 CLI 管理。这里只统计 kgame 能看到的当前请求内容。CLI 自行加载的历史、工具和规则无法统计。",
                        "This CLI manages its own history, tools and rules. Only the current input visible to kgame can be estimated.")
                } else {
                    tr(zh,"按当前会话的文本和工具定义估算，每 4 个 UTF-8 字节约计 1 个 token。未计入图片和服务商内部提示。模型未报告容量时，图表表示各分类在估算总量中的占比。",
                        "Estimated from the current chat and tool definitions at four UTF-8 bytes per token. Images and provider instructions are excluded. When capacity is unknown, the chart shows each category’s share of the estimate.")
                };
                let _=a.child(col,kgpui::div(uid()).mt(14).w_full().text_size(14).text_color(th.ink_secondary).font_weight(418)
                    .line_height(20).whitespace_normal().text_left(),description);
                let size=min(240.0,available-4);
                let _=a.container(col,kgpui::div(uid()).w_full().h(size+60).flex_shrink_0().items_center().justify_center()) { b,plot =>
                    context_plot(b,plot,app,size,CONTEXT_PLOT);
                    let _=b.container(plot,kgpui::div(uid()).absolute().top(0).left(0).size_full().flex_col().items_center().justify_center().gap(6)) { c,middle =>
                        let value=if usage.limit>0 { str(usage.total*100/usage.limit,"%") } else if usage.external && usage.total==0 { str("—") } else { str("~",context_short(usage.total,zh)) };
                        let _=el_nowrap(c,middle,value,if size<200 { 17 } else { 24 },th.ink_primary,520);
                        let _=el_nowrap(c,middle,if usage.limit>0 { tr(zh,"已用","Used") } else { tr(zh,"估算用量","Estimated") },13,th.ink_muted,418);
                    };
                };
                let _=a.child(col,kgpui::div(uid()).w_full().h(1).bg(th.border_subtle));
                let _=a.container(col,kgpui::div(uid()).w_full().h(42).flex_row().items_center().gap(6)) { b,title =>
                    let _=el_label_grow(b,title,tr(zh,"上下文浏览器","Context browser"),if width<410 { 15 } else { 22 },th.ink_primary,500);
                    let _=el_pill_btn(b,title,if app.context_panel.expanded!=0 { tr(zh,"全部折叠","Collapse all") }
                        else { tr(zh,"全部展开","Expand all") },0,th,CONTEXT_COLLAPSE,false,false,24,"Toggle all context categories");
                };
                var order:i64[7]=[0,1,2,3,4,5,6];
                for i in 0..7 {
                    for j in i+1..7 {
                        if usage.parts[order[j]]>usage.parts[order[i]] { let old=order[i]; order[i]=order[j]; order[j]=old; }
                    }
                }
                for i in order {
                    let on=(app.context_panel.expanded&(1<<i))!=0;
                    let _=a.container(col,kgpui::div(CONTEXT_DETAIL+i).w_full().min_w(0).h(36).px(10).gap(8).flex_row().items_center()
                        .rounded(6).bg(th.bg_active).hover(th.bg_active_hover).aria_expanded(on).on_click(CONTEXT_DETAIL+i),
                        str("Context detail: ",context_label(i,zh))) { b,row =>
                        let _=el_icon(b,row,if on { ICON_CHEVRON_DOWN } else { ICON_CHEVRON_RIGHT },12,th.ink_muted);
                        let _=b.child(row,kgpui::div(uid()).w(10).h(10).rounded(2).bg(context_color(i)));
                        let _=el_label_grow(b,row,context_label(i,zh),13,th.ink_primary,500);
                        let number=if usage.external && usage.parts[i]==0 { str("—") } else { str("~",usage.parts[i],if width<410 { "" } else { " token" }) };
                        let _=el_nowrap(b,row,number,13,th.ink_secondary,418);
                    };
                    if on {
                        let _=a.child(col,kgpui::div(uid()).w_full().px(10).py(6).text_size(13).line_height(20).whitespace_normal()
                            .text_color(th.ink_secondary).text_left(),if usage.external && usage.parts[i]==0 { tr(zh,"CLI 未报告此项。","The CLI did not report this category.") } else { context_description(i,zh) });
                    }
                }
                let s=app.sessions[si];
                let _=el_text(a,col,str(tr(zh,"会话累计（含估算）输入 ","Chat totals (includes estimates) · input "),s.tokens_in,tr(zh," · 输出 "," · output "),s.tokens_out," token"),13,th.ink_muted,418,false);
            };
        };
    };
}
