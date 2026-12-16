namespace kgame;
import kgpui;
import std;
import dictionary;

// Native KGPUI adaptation of KUI's agent-inbox-board and agent-crew.
// Card placement is derived from Kar, never committed as a second task state.
let CREW_NAV_NODE:i64=88700000;
let CREW_LANES:i64=88700001;
let CREW_TEAMS:i64=88700002;
let CREW_DELEGATE:i64=88700003;
let CREW_MORE:i64=88700004;

fn crew_action(app:AppState&,act:i64,now:i64) -> bool {
    if app.top_view!=TopView.Crew || app.palette_open || app.create_modal_open { return false; }
    if act==CREW_MORE { app.crew_limit+=18; return true; }
    if act==CREW_LANES || act==CREW_TEAMS {
        app.crew_grouped=act==CREW_TEAMS;
        app.reset_changes_scroll=true;
        return true;
    }
    if act!=CREW_DELEGATE || ed_composer.composing { return false; }
    // Only open an editable draft. Leave the previous chat and its pending
    // approvals intact, including when there is a live turn in that chat.
    let n=app.sessions.len;
    if !new_chat(app,now) || app.sessions.len!=n+1 { return true; }
    let sid=app.sessions[n].id;
    bind_composer(app,sid);
    task_mode(app,n,true,now);
    true
}

fn crew_toolbar(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32,total:i64,done:i64) {
    let zh=app.zh_locale;
    let narrow=width<540;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().gap(14).flex_shrink_0()) { u,head =>
        let _=u.container(head,kgpui::div(uid()).flex_row().items_center().h(34).w_full().gap(10)) { v,row =>
            let _=el_label_grow(v,row,tr(zh,"任务看板","Task board"),if narrow { 18 } else { 21 },th.ink_primary,580);
            let _=el_pill_btn(v,row,tr(zh,"分派任务","Delegate tasks"),ICON_PLUS,th,CREW_DELEGATE,true,false,30,"Delegate tasks",CREW_DELEGATE);
        };
        if total>0 {
            let _=u.container(head,kgpui::div(uid()).flex_row().items_center().w_full().gap(10).h(32)) { v,row =>
                let _=v.container(row,kgpui::div(uid()).flex_row().items_center().p(3).gap(2).h(32).rounded(10).bg(th.bg_surface).flex_shrink_0()) { w,options =>
                    for i in 2 {
                        let selected=app.crew_grouped==(i==1);
                        let act=CREW_LANES+i;
                        let _=w.container(options,kgpui::div(act).flex_row().items_center().justify_center().h(26).gap(6).px(10).rounded(7)
                            .bg(if selected { th.bg_active } else { rgba(0,0,0,0) }).hover(th.bg_active_hover).aria_selected(selected)
                            .focus_visible(th.focus_ring).on_click(act),if i==0 { "Group by status" } else { "Group by team" }) { x,tab =>
                            let color=if selected { th.ink_primary } else { th.ink_muted };
                            if width>=395 { let _=el_icon(x,tab,if i==0 { ICON_KANBAN } else { ICON_FORK },14,color); }
                            let _=el_nowrap(x,tab,if i==0 { tr(zh,"按状态","Status") } else { tr(zh,"按小队","Team") },13,color,500);
                        };
                    }
                };
                let _=v.child(row,kgpui::div(uid()).flex_1());
                if !narrow {
                    let _=v.container(row,kgpui::div(uid()).w(96).h(5).flex_row().bg(th.bg_active).rounded_full()) { w,track =>
                        if done>0 { let _=w.child(track,kgpui::div(uid()).w(96.0*done/total).h(5).rounded_full().bg(th.ready)); }
                    };
                }
                if width>=305 {
                    let _=el_nowrap(v,row,str(done," / ",total,tr(zh," 已完成"," complete")),12,th.ink_secondary);
                }
            };
        }
    };
}

fn crew_show_card(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,item:CrewItem,width:f32) {
    // Use the sidebar's actual session action so opening a member restores
    // the correct worktree, conversation, model, draft and tool approvals.
    let act=if item.sid>0 && item.sid<ACT_SELECT_TAB_BASE-ACT_SELECT_SESS_BASE { ACT_SELECT_SESS_BASE+item.sid } else { 0 };
    crew_card(ui,parent,app,th,item,act,width);
}

fn crew_lanes(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,items:CrewItem[>..<]&,width:f32) {
    let zh=app.zh_locale;
    let wide=width>=754;
    let w=if wide { (width-28)/3.0 } else { width };
    let labels=[tr(zh,"待处理","Needs attention"),tr(zh,"进行中","Running"),tr(zh,"已完成","Completed")];
    let colors=[th.needs_you,th.working,th.ready];
    var box=kgpui::div(uid()).w_full().min_w(0).items_start().gap(14).flex_shrink_0();
    box=if wide { box.flex_row() } else { box.flex_col() };
    let _=ui.container(parent,box) { u,columns =>
        for lane in 3 {
            var count=0;
            for item in items { if item.lane==lane { count++; } }
            if !wide && count==0 { continue; }
            let _=u.container(columns,kgpui::div(uid()).w(w).min_w(0).flex_col().gap(9).flex_shrink_0()) { v,col =>
                let _=v.container(col,kgpui::div(uid()).w_full().h(28).flex_row().items_center().gap(8).px(3)) { x,h =>
                    let _=x.child(h,kgpui::div(uid()).w(7).h(7).rounded_full().bg(colors[lane]));
                    let _=el_label_grow(x,h,labels[lane],14,th.ink_primary,510);
                    let _=el_nowrap(x,h,str("",count),13,th.ink_muted);
                };
                if count==0 {
                    let _=v.container(col,kgpui::div(uid()).w_full().h(70).rounded(12).border_1().border_color(th.border_subtle).items_center().justify_center()) { x,p =>
                        let hints=[tr(zh,"暂时无需处理","All clear"),tr(zh,"没有进行中的任务","No running tasks"),tr(zh,"还没有完成的任务","No completed tasks")];
                        let _=el_nowrap(x,p,hints[lane],13,th.ink_muted);
                    };
                }
                var shown=0;
                for item in items {
                    if item.lane!=lane { continue; }
                    if shown>=app.crew_limit { break; }
                    crew_show_card(v,col,app,th,item,w);
                    shown++;
                }
            };
        }
    };
}

// Members can arrive in any order as streams finish. Index once per build
// and keep each squad together, including across different model providers.
struct CrewSquad {
    first:i64, last:i64, done:i64=0, count:i64=0,
}
fn crew_teams(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,items:CrewItem[>..<]&,width:f32) {
    var links:i64[>..<]=[];
    var squads:CrewSquad[>..<]=[];
    var group=dictionary<i64,i64> {..};
    for i in items.len {
        let key=crew_key(items[i]);
        let found=group.get(key);
        let j=if found { found } else { squads.len };
        if found {
            links[squads[found].last]=i;
            squads[found].last=i;
        } else {
            let _=group.insert(key,squads.len);
            squads.push(CrewSquad {first:i,last:i,..});
        }
        links.push(-1);
        squads[j].count++;
        if items[i].lane==2 { squads[j].done++; }
    }
    let cols:i64=if width>=780 { 3 } else if width>=496 { 2 } else { 1 };
    let w=(width-12.0*(cols-1))/cols;
    var displayed=0;
    for squad in squads {
        if displayed>=app.crew_limit { break; }
        let first=items[squad.first];
        let zh=app.zh_locale;
        let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().gap(10).flex_shrink_0()) { u,team =>
            let _=u.container(team,kgpui::div(uid()).flex_row().items_center().gap(8).w_full().h(26)) { v,heading =>
                let _=el_icon(v,heading,if first.group>0 { ICON_FORK } else { ICON_TASKS },15,th.ink_muted);
                var title=str(tr(zh,"独立任务","Individual tasks"));
                if first.group>0 {
                    title=if first.worker && first.objective.len>0 { str(app.txt(first.objective)) }
                        else { str(tr(zh,"并行任务 #","Batch #"),first.group) };
                }
                let _=el_label_grow(v,heading,title,14,th.ink_primary,520);
                let _=el_nowrap(v,heading,str(squad.done," / ",squad.count),13,th.ink_secondary,460);
            };
            var current=squad.first;
            while current>=0 && displayed<app.crew_limit {
                let _=u.container(team,kgpui::div(uid()).flex_row().items_start().gap(12).w_full().flex_shrink_0()) { v,row =>
                    for _ in cols {
                        if current<0 || displayed>=app.crew_limit { break; }
                        let item=items[current];
                        let _=v.container(row,kgpui::div(uid()).w(w).min_w(0).flex_col().flex_shrink_0()) { x,slot =>
                            crew_show_card(x,slot,app,th,item,w);
                        };
                        current=links[current];
                        displayed++;
                    }
                };
            }
        };
    }
}

fn build_crew_page(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,eff:EffectiveLayout) {
    let zh=app.zh_locale;
    let pi=find_project_idx(app,app.active_project_id);
    let project=if pi>=0 { app.txt(app.projects[pi].name) } else { path_basename(active_worktree_dir(app)) };
    let inset:f32=if eff.center_w<540 { 14 } else if eff.center_w<950 { 22 } else { 36 };
    let width=max(1.0,min(1180.0,eff.center_w-inset*2));
    var items:CrewItem[>..<]=[];
    crew_collect(app,items);
    var counts:i64[3]=[0,0,0];
    for item in items { counts[item.lane]++; }
    let _=ui.container(parent,kgpui::div(uid()).flex_col().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden().bg(th.bg_canvas)) { u,root =>
        build_page_header(u,root,app,th,eff,"",project);
        let _=u.container(root,kgpui::div(9006).track_scroll(app.page_scroll).flex_col().items_center().flex_1().w_full().min_w(0).min_h(0)
            .px(inset).pt(if app.viewport_h<680 { 12 } else { 34 }).pb(40).overflow_hidden()) { v,scroll =>
            let _=v.container(scroll,kgpui::div(uid()).w(width).min_w(0).flex_col().gap(22).flex_shrink_0().opacity(0.8+0.2*app.motion.cur_view_fade)) { w,body =>
                crew_toolbar(w,body,app,th,width,items.len,counts[2]);
                if items.len==0 {
                    let _=w.container(body,kgpui::div(uid()).flex_col().items_center().justify_center().gap(12).w_full().py(52)
                        .rounded(16).border_1().border_color(th.border_subtle)) { x,empty =>
                        let _=el_icon(x,empty,ICON_KANBAN,26,th.ink_muted);
                        let _=el_nowrap(x,empty,tr(zh,"还没有任务","No tasks yet"),16,th.ink_primary,530);
                        let _=el_text(x,empty,tr(zh,"分派任务时，每行写一件事，确认后再开始。","Delegate one task per line. Review the list before starting."),13,th.ink_muted);
                    };
                } else {
                    if app.crew_grouped { crew_teams(w,body,app,th,items,width); }
                    else { crew_lanes(w,body,app,th,items,width); }
                    if (if app.crew_grouped { items.len } else { max(counts[0],max(counts[1],counts[2])) })>app.crew_limit {
                        let _=el_pill_btn(w,body,tr(zh,"显示更多任务","Show more tasks"),0,th,CREW_MORE,false,false,30,"Show more tasks",CREW_MORE);
                    }
                }
            };
        };
    };
}
