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
        if app.studio_edit.slot>=0 { return false; }
        app.crew_studio=false;
        app.studio_menu= -1;
        app.crew_grouped=act==CREW_TEAMS;
        app.reset_changes_scroll=true;
        return true;
    }
    if act!=CREW_DELEGATE || ed_composer.composing { return false; }
    var panels:CrewScope[>..<]=[];
    app.crew_studio=true;
    app.studio_menu= -1;
    crew_panels(app,panels);
    let project=crew_active_project(app);
    for slot in panels.len {
        if panels[slot].project==project && panels[slot].sid<=0 {
            return studio_open(app,slot,panels[slot],studio_tree(app,panels[slot]),CrewItem {..},false);
        }
    }
    if !crew_select(app,0,CrewScope {project:project,..}) { return true; }
    crew_panels(app,panels);
    app.reset_changes_scroll=true;
    return studio_open(app,0,panels[0],studio_tree(app,panels[0]),CrewItem {..},false);
}

fn crew_toolbar(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32,total:i64,done:i64) {
    let zh=app.zh_locale;
    let narrow=width<540;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().gap(14).flex_shrink_0()) { u,head =>
        let _=u.container(head,kgpui::div(uid()).flex_row().items_center().h(34).w_full().gap(10)) { v,row =>
            let _=el_label_grow(v,row,tr(zh,"游戏工作室","Game studio"),if narrow { 18 } else { 21 },th.ink_primary,580);
            if app.crew_studio {
                play_inbox_button(v,row,app,th,width>=470);
                let start=tr(zh,"新建游戏","New game");
                if width>=365 { let _=el_pill_btn(v,row,start,ICON_PLUS,th,SB_NEW_GAME,false,false,28,start); }
                else { let _=el_icon_btn(v,row,ICON_PLUS,th,SB_NEW_GAME,false,27,15,start); }
            }
            if !app.crew_studio {
                let _=el_pill_btn(v,row,tr(zh,"分派任务","Delegate tasks"),ICON_PLUS,th,CREW_DELEGATE,true,false,30,"Delegate tasks",CREW_DELEGATE);
            }
        };
        studio_toolbar(u,head,app,th,width,total,done);
    };
}

fn crew_show_card(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,item:CrewItem,width:f32) {
    // Cards in every view open the same inspector, without leaving the board.
    let key=crew_item_key(item);
    let act=if key>0 && app.studio_targets.len<STUDIO_STRIDE { STUDIO_CARD+app.studio_targets.len } else { 0 };
    if act!=0 { app.studio_targets.push(StudioTarget {act,item.project,item.sid,key}); }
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
    app.studio_tick= -1;
    let zh=app.zh_locale;
    let pi=find_project_idx(app,app.active_project_id);
    let project=if pi>=0 { app.txt(app.projects[pi].name) } else { path_basename(active_worktree_dir(app)) };
    let inset:f32=if eff.center_w<540 { 14 } else if eff.center_w<950 { 22 } else { 36 };
    let width=max(1.0,min((if app.crew_studio { 1760.0 } else { 1180.0 }),eff.center_w-inset*2));
    var items:CrewItem[>..<]=[];
    if !app.crew_studio { app.studio_targets.clear(); crew_collect(app,items); }
    var counts:i64[3]=[0,0,0];
    for item in items { counts[item.lane]++; }
    let _=ui.container(parent,kgpui::div(uid()).flex_col().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden().bg(th.bg_canvas)) { u,root =>
        build_page_header(u,root,app,th,eff,"",project);
        let _=u.container(root,kgpui::div(9006).track_scroll(app.page_scroll).flex_col().items_center().flex_1().w_full().min_w(0).min_h(0)
            .px(inset).pt(if app.viewport_h<680 || app.crew_studio { 12 } else { 34 }).pb(if app.crew_studio { 12 } else { 40 }).overflow_hidden()) { v,scroll =>
            let _=v.container(scroll,kgpui::div(uid()).w(width).min_w(0).flex_col().gap(22).flex_shrink_0().opacity(0.8+0.2*app.motion.cur_view_fade)) { w,body =>
                crew_toolbar(w,body,app,th,width,items.len,counts[2]);
                if app.crew_studio { studio_grid(w,body,app,th,width); }
                else if items.len==0 {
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
