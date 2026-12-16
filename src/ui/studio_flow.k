namespace kgame;
import kgpui;
import dictionary;
import math;
import std;

// Adapted from KUI registry/components/project_flow.k (polyline windows),
// agent_orchestration.k (branch layout and pulses) and agent_crew.k (status pills).
// Copyright (c) 2026 Kense. MIT license, see LICENSE.

// Links occupy their own layout cells. Their measured bounds and masks follow
// the cards through scrolling, split resizing and the one-column breakpoint.
let PAINT_STUDIO_FLOW:i64=22;
let STUDIO_TRUNK:i64=0;
let STUDIO_FORK:i64=1;
let STUDIO_DROP:i64=2;
let STUDIO_SIDE:i64=3;
let STUDIO_NODE_H:f32=82;

fn studio_wire(ui:kgpui::Elements&,parent:i64,th:Theme,w:f32,h:f32,kind:i64,
               next:bool,tone:kgpui::Rgba,live:i64) {
    let id=uid();
    let _=ui.child(parent,kgpui::div(id).w(w).h(h).flex_shrink_0());
    let idx=paint_slots.len;
    paint_slots.push(PaintSlot {node_id:id,kind:PAINT_STUDIO_FLOW,a:kind,b:live,
        val:if next { 1 } else { 0 },val2:0,color:tone,
        color2:lerp_rgba(th.bg_canvas,th.ink_muted,0.44),text_start:0,text_len:0});
    let _=paint_index.insert(id,idx);
}

// Window the measured path by distance. A straight chord across a corner
// would let the bright front of the pulse drift away from a narrow link.
fn studio_pulse(scene:kgpui::Scene&,mask:kgpui::Rect,box:kgpui::Rect,
                line:const kgpui::Point[:],tone:kgpui::Rgba,phase:f32) {
    var lengths:f32[..11]=[];
    lengths.push(0);
    var total:f32=0;
    for i in 1..line.len {
        let dx=line[i].x-line[i-1].x;
        let dy=line[i].y-line[i-1].y;
        total+=sqrt(dx*dx+dy*dy);
        lengths.push(total);
    }
    let width=clamp(total*0.34,22.0,72.0);
    let tail=(total+width*1.2)*phase-width*1.2;
    for k in 6 {
        let a=tail+width*k/6.0;
        let b=a+width/6.0;
        if b<=0 || a>=total { continue; }
        var path:kgpui::Point[..11]=[];
        for j in 1..line.len {
            if lengths[j]<=a || lengths[j-1]>=b { continue; }
            let p=line[j-1];
            let dx=line[j].x-p.x;
            let dy=line[j].y-p.y;
            let span=max(0.001,lengths[j]-lengths[j-1]);
            if path.len==0 {
                let start=clamp((a-lengths[j-1])/span,0.0,1.0);
                path.push(kgpui::Point {p.x+dx*start,p.y+dy*start});
            }
            let end=clamp((b-lengths[j-1])/span,0.0,1.0);
            path.push(kgpui::Point {p.x+dx*end,p.y+dy*end});
        }
        if path.len>=2 {
            scene.path(mask,box,tone.ink,path,2.2);
            let opacity=(k+1)/6.0;
            scene.commands[scene.commands.len-1].opacity=opacity*opacity*0.92;
        }
    }
}

fn paint_studio_flow(app:AppState&,scene:kgpui::Scene&,mask:kgpui::Rect,box:kgpui::Rect,slot:PaintSlot) {
    let drop=slot.a==STUDIO_DROP;
    let side=slot.a==STUDIO_SIDE;
    let rail=slot.color2;
    let line=lerp_rgba(rail,slot.color,if slot.b>0 { 0.34 } else { 0.24 });
    let cx=box.w/2.0;
    let cy=box.h/2.0;
    let x=if drop { cx } else { 14.0 };
    let y=if side { cy+4.0 } else { 11.0 };
    if slot.a==STUDIO_TRUNK || slot.val>0 {
        let span=if drop { kgpui::Rect {box.x,box.y+y-0.75,box.w,1.5} }
            else { kgpui::Rect {box.x+x-0.75,box.y,1.5,box.h} };
        scene.draw(mask,span,rail.ink,kgpui::Paint.Fill {0});
    }
    if slot.a==STUDIO_TRUNK { return; }
    let radius:f32=8.0;
    var points:kgpui::Point[..11]=[];
    points.push(if drop { kgpui::Point {-cx,y-cy} } else { kgpui::Point {x-cx,-cy} });
    for j in 9 {
        let a:f32=1.5707963*j/8.0;
        let px=if drop { x-radius+radius*sin(a) } else { x+radius-radius*cos(a) };
        let py=if drop { y+radius-radius*cos(a) } else { y-radius+radius*sin(a) };
        points.push(kgpui::Point {px-cx,py-cy});
    }
    points.push(if drop { kgpui::Point {x-cx,cy} } else { kgpui::Point {cx,y-cy} });
    scene.path(mask,box,line.ink,points,1.5);
    if side || drop {
        let px=if drop { x } else { box.w-3.0 };
        let py=if drop { box.h-3.0 } else { y };
        scene.draw(mask,kgpui::Rect {box.x+px-3,box.y+py-3,6,6},line.ink,kgpui::Paint.Ellipse);
    }
    if slot.b<=0 || app.reduced_motion || !app.window_focused { return; }
    let phase:f32=(max(0,app.motion.now_ms)+(slot.b%13)*137)%1350;
    studio_pulse(scene,mask,box,points,slot.color,phase/1350.0);
}

fn studio_node_status(item:CrewItem,zh:bool,compact:bool) -> const u8[:] {
    if item.empty { return tr(zh,"未开始","Empty"); }
    if !compact { return crew_status(item,zh); }
    match item.state {
        Approval => tr(zh,"待审批","Approval"),
        NeedsYou => tr(zh,"待处理","Attention"),
        Creating => tr(zh,"创建中","Creating"),
        SettingUp => tr(zh,"初始化","Setup"),
        Restored => tr(zh,"已放回","Restored"),
        BudgetLimited => tr(zh,"预算上限","At limit"),
        _ => crew_status(item,zh),
    }
}

fn studio_node(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,item:CrewItem,
               width:f32,action:i64,selected:bool) {
    let zh=app.zh_locale;
    let compact=width<282;
    let role=app.txt(item.role);
    let model=model_label(app,provider_to_backend(item.provider),app.txt(item.model));
    let name=if role.len>0 { role } else if item.checkout { tr(zh,"工作树","Worktree") }
        else if model.len>0 { model[..] } else { provider_name(item.provider) };
    let title=if item.title.len>0 && app.txt(item.title)!=role { app.txt(item.title) }
        else if item.objective.len>0 { app.txt(item.objective) }
        else if item.title.len>0 { app.txt(item.title) }
        else { tr(zh,"新会话","New session") };
    let status=studio_node_status(item,zh,compact);
    let tint=provider_color(item.provider,th);
    let tone=if item.state==CrewState.NeedsYou { th.needs_you } else { crew_card_tone(item,th) };
    let edge=if selected { th.codex_accent } else if item.lane==1 { lerp_rgba(th.bg_surface,tone,0.38) } else { th.border };
    let fill=if selected { lerp_rgba(th.bg_surface,th.codex_accent,0.09) } else { th.bg_surface };
    let label=if name==title { str(title) } else { str(title," · ",name) };
    let elapsed=studio_duration(item.elapsed_ms);
    let turns=if item.turns>0 { str(tr(zh,"第 ","Turn "),item.turns,tr(zh," 轮","")) } else { str("") };
    // Completed detail can contain answer text. Only show the public live tool summary.
    let active=item.lane==1 && item.detail.len>0;
    let branch=!active && !item.followup && item.group>0 && item.branch.len>0 && app.txt(item.branch)!="local";
    let box=kgpui::div(action).flex_col().w_full().min_w(0).h(STUDIO_NODE_H).flex_shrink_0()
        .px(if compact { 10 } else { 12 }).py(8).gap(3).rounded(RADIUS_LG).border_1().border_color(edge)
        .bg(fill).overflow_hidden().hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring)
        .accessible(kgpui::Role.Button).aria_selected(selected).on_click(action);
    let _=ui.container(parent,box,label) { u,card =>
        var details=str(studio_node_status(item,zh,false));
        if name!=provider_name(item.provider) { sidebar_detail(details,provider_name(item.provider)); }
        if name!=model { sidebar_detail(details,model); }
        sidebar_detail(details,app.txt(item.branch));
        if active { sidebar_detail(details,app.txt(item.detail)); }
        sidebar_detail(details,turns);
        if item.tools>0 { sidebar_detail(details,str(tr(zh,"工具调用 ","Tool calls "),item.tools)); }
        sidebar_detail(details,elapsed);
        let _=u.aria_description(card,details);
        let _=u.container(card,kgpui::div(uid()).flex_row().w_full().min_w(0).h(20)
            .flex_shrink_0().items_center().gap(6)) { v,row =>
            let _=el_icon(v,row,if item.checkout { ICON_BRANCH } else { provider_icon(item.provider) },14,tint);
            let _=el_label_grow(v,row,name,12,th.ink_secondary,510);
            let _=v.container(row,kgpui::div(uid()).flex_row().items_center().flex_shrink_0()
                .gap(4).px(6).h(18).rounded(4).bg(lerp_rgba(fill,tone,0.12))) { w,badge =>
                if item.lane==2 { let _=el_icon(w,badge,ICON_CHECK,12,tone); }
                else if item.state==CrewState.Failed { let _=el_icon(w,badge,ICON_STATUS_ERROR,12,tone); }
                else if item.state==CrewState.Approval { let _=el_icon(w,badge,ICON_SHIELD,12,tone); }
                else if item.lane==1 && !app.reduced_motion { let _=el_spinner(w,badge,12,tone); }
                else { let _=w.child(badge,kgpui::div(uid()).w(6).h(6).rounded_full().bg(tone)); }
                let _=el_nowrap(w,badge,status,11,tone,510);
            };
        };
        let _=u.child(card,kgpui::div(uid()).w_full().min_w(0).h(20).flex_shrink_0()
            .text_left().text_size(14).line_height(20).font_weight(560).text_color(th.ink_primary).truncate(),title);
        let _=u.container(card,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0)
            .h(18).flex_shrink_0().gap(5)) { v,row =>
            let icon=if active { ICON_TERMINAL } else if branch { ICON_BRANCH }
                else if item.agent { ICON_AGENT_TASK } else { ICON_MSG_SQUARE };
            let meta=if active { app.txt(item.detail) } else if branch { app.txt(item.branch) }
                else if turns.len>0 { turns[..] }
                else if role.len>0 && model.len>0 { model[..] }
                else if item.sid<=0 && item.worker { tr(zh,"未关联会话","No linked chat") }
                else { tr(zh,"查看详情","View details") };
            let _=el_icon(v,row,icon,13,if active { tone } else { th.ink_muted });
            let _=el_label_grow(v,row,meta,12,if active { th.ink_secondary } else { th.ink_muted },460);
            if item.tools>0 && (!compact || item.elapsed_ms<0) {
                let _=el_icon(v,row,ICON_FLOW_BOLT,12,th.ink_muted);
                let _=el_nowrap(v,row,str(item.tools),11,th.ink_secondary,500);
            }
            if item.elapsed_ms>=0 {
                let _=el_nowrap(v,row,elapsed,11,th.ink_muted,470);
            }
        };
    };
}

struct StudioBranch {
    first:i64, last:i64, shown:i64=0, total:i64=0, done:i64=0, live:i64=0,
    failed:i64=0, attention:i64=0,
}

fn studio_branch_root(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,
                      first:CrewItem,branch:StudioBranch,width:f32) {
    let zh=app.zh_locale;
    let team=first.group>0;
    let color=if team { th.ai_accent } else { th.codex_accent };
    var title=str(tr(zh,"独立会话","Sessions"));
    var owner=str("");
    if team {
        if first.owner>0 {
            let si=find_session_idx(app,first.owner);
            if si>=0 { owner=str(app.txt(crew_line(app,app.sessions[si].title))); }
        }
        title=if first.worker && first.objective.len>0 { str(app.txt(first.objective)) }
            else if owner.len>0 { owner.copy() } else { str(tr(zh,"并行任务 #","Batch #"),first.group) };
    } else if first.branch.len>0 && app.txt(first.branch)!="local" { title=str(app.txt(first.branch)); }
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0)
        .h(28).gap(9).flex_shrink_0()) { u,row =>
        let _=u.container(row,kgpui::div(uid()).w(28).h(28).rounded(8).items_center()
            .justify_center().flex_shrink_0().bg(lerp_rgba(th.bg_canvas,color,0.13))) { v,badge =>
            let _=el_icon(v,badge,if team { ICON_FORK } else { ICON_BRANCH },16,color);
        };
        let _=el_label_grow(u,row,title,14,th.ink_primary,560);
        if owner.len>0 && owner!=title { let _=u.aria_description(row,owner); }
        if branch.failed>0 {
            let _=el_nowrap(u,row,str(branch.failed,tr(zh," 失败"," failed")),12,th.danger,540);
        } else if branch.attention>0 {
            let _=el_nowrap(u,row,str(branch.attention,tr(zh," 待处理"," pending")),12,th.needs_you,540);
        } else if width>=390 && branch.live>0 {
            let _=el_nowrap(u,row,str(branch.live,tr(zh," 进行中"," running")),11,th.working,500);
        }
        // Chats have no fixed finish line. Only a delegated batch has progress.
        if team && branch.total>1 {
            if width>=390 {
                let _=el_mini_bar(u,row,branch.done/(branch.total as f32),th.ready,th.bg_active);
            }
            let _=el_nowrap(u,row,str(branch.done," / ",branch.total),12,th.ink_muted,500);
        }
    };
}

// Group only the visible prefix, keeping original indices for actions. Count
// the complete branch so loading another page never changes its progress.
fn studio_flow(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,
               items:const CrewItem[:],width:f32,panel:i64,selected:i64,limit:i64) -> i64 {
    let count=clamp(limit,0,items.len);
    if count==0 { return items.len; }
    var by_key=dictionary<i64,i64> {..};
    var branches:StudioBranch[>..<]=[];
    var links:i64[>..<]=[];
    links.resize(count,-1);
    for i in items.len {
        let item=items[i];
        // A batch is one delegated run. Ordinary chats share a worktree,
        // never a made-up agent or a guessed common assignment.
        let key=if item.group>0 { crew_key(item) } else { -max(1,item.tree) };
        let found=by_key.get(key);
        if !found && i>=count { continue; }
        let k=if found { found } else { branches.len };
        if !found {
            let _=by_key.insert(key,k);
            branches.push(StudioBranch {first:i,last:i,..});
        } else if i<count {
            links[branches[k].last]=i;
            branches[k].last=i;
        }
        if i<count { branches[k].shown++; }
        branches[k].total++;
        if item.lane==2 { branches[k].done++; }
        if item.lane==1 { branches[k].live++; }
        if item.state==CrewState.Failed { branches[k].failed++; }
        if item.state==CrewState.Approval || item.state==CrewState.NeedsYou ||
            item.state==CrewState.BudgetLimited { branches[k].attention++; }
    }
    let columns=if width>=1080 { 4 } else if width>=810 { 3 } else if width>=550 { 2 } else { 1 };
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(18).flex_shrink_0()) { u,canvas =>
        for branch in branches {
            var current=branch.first;
            var remaining=branch.shown;
            let _=u.container(canvas,kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0()) { v,tree =>
                studio_branch_root(v,tree,app,th,items[branch.first],branch,width);
                while remaining>0 {
                    // Balance the last two rows instead of orphaning a card
                    // at full width below a three- or four-column row.
                    let rows=(remaining+columns-1)/columns;
                    let cols=(remaining+rows-1)/rows;
                    let more=remaining>cols;
                    if cols==1 {
                        let item=items[current];
                        let tone=crew_card_tone(item,th);
                        let _=v.container(tree,kgpui::div(uid()).flex_row().items_end().w_full()
                            .min_w(0).h(STUDIO_NODE_H+8).flex_shrink_0()) { w,row =>
                            studio_wire(w,row,th,33,STUDIO_NODE_H+8,STUDIO_SIDE,more,tone,
                                if item.lane==1 { current+1 } else { 0 });
                            let _=w.container(row,kgpui::div(uid()).flex_col().min_w(0).flex_1()) { x,cell =>
                                studio_node(x,cell,app,th,item,width-33,studio_pick(panel,current),selected==current);
                            };
                        };
                        current=links[current];
                    } else {
                        let cell_w=(width-28.0)/cols;
                        let _=v.container(tree,kgpui::div(uid()).flex_row().w_full().h(29).flex_shrink_0()) { w,row =>
                            studio_wire(w,row,th,28,29,STUDIO_FORK,more,th.ink_muted,0);
                            var index=current;
                            for j in cols {
                                let item=items[index];
                                studio_wire(w,row,th,cell_w,29,STUDIO_DROP,j+1<cols,crew_card_tone(item,th),
                                    if item.lane==1 { index+1 } else { 0 });
                                index=links[index];
                            }
                        };
                        let _=v.container(tree,kgpui::div(uid()).flex_row().w_full().min_w(0)
                            .h(STUDIO_NODE_H).flex_shrink_0()) { w,row =>
                            if more { studio_wire(w,row,th,28,STUDIO_NODE_H,STUDIO_TRUNK,false,th.ink_muted,0); }
                            else { let _=w.child(row,kgpui::div(uid()).w(28).flex_shrink_0()); }
                            for j in cols {
                                let _=w.container(row,kgpui::div(uid()).flex_col().w(cell_w).min_w(0)
                                    .px(5).flex_shrink_0()) { x,cell =>
                                    studio_node(x,cell,app,th,items[current],cell_w-10,studio_pick(panel,current),selected==current);
                                };
                                current=links[current];
                            }
                        };
                    }
                    remaining-=cols;
                }
            };
        }
    };
    items.len-count
}
