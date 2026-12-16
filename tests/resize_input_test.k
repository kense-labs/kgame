import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import math;
import kwrok from "..";

fn check(ok:bool,msg:const u8[:]) { if !ok { abort(msg); } }

fn setup(app:kwrok::AppState&,apps_open:bool,count:i64) {
    app.next_id=500;
    app.viewport_w=1080; app.viewport_h=680;
    app.native_titlebar_active=true; app.sidebar_open=true;
    app.sidebar_width=kwrok::SIDEBAR_DEFAULT_W;
    app.apps_panel_open=apps_open;
    app.apps_panel_width=420.0;
    app.apps_tab=kwrok::AppsTab.Empty;
    app.zh_locale=true; app.dark_mode=true;
    app.active_project_id=11; app.active_worktree_id=21;
    app.projects.push(kwrok::ProjectInfo {id:11,name:app.put_txt("测试切换工作空间的资料夹"),..});
    app.worktrees.push(kwrok::WorktreeInfo {id:21,project_id:11,name:app.put_txt("重构顶部工具栏与标签切换时的抖动问题调查"),branch:app.put_txt("feature/review-responsive-top-toolbar-pills-and-navigation"),..});
    app.provider_cfg.active_backend=5;
    app.provider_cfg.active_model=app.put_txt("FixtureLongModelNameSomeVeryLongNameWithoutSpaces");
    app.provider_cfg.ollama_url=app.put_txt("fixture");
    app.provider_cfg.ollama_online=true;
    for i in 0..count {
        let title=str("第",i,"个具体任务标题-用于切换的示例文本");
        app.sessions.push(kwrok::SessionInfo {id:41+i,worktree_id:21,title:app.put_txt(title),..});
        let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,title,kwrok::backend_to_provider(5),41+i,-1);
    }
    app.active_editor_id=kwrok::ED_COMPOSER;
    kwrok::init_motion(app.motion,app.sidebar_open,app.sidebar_width,apps_open,app.apps_panel_width);
    var t=kwrok::build_motion_targets(app,0);
    t.reduced_motion=true;
    let _=kwrok::step_motion(app.motion,t,0);
}

fn mount(app:kwrok::AppState&,tree:kgpui::Tree&,els:kgpui::Elements&,st:kgpui::State&,sem:kgpui::Semantics&,width:i64,now:i64,x:f32=0,y:f32=0) {
    app.viewport_w=width; kwrok::settle_viewport(app,now);
    let r=kgpui::Rect {0,0,width,app.viewport_h};
    check(els.render_elements(tree,st,r) { u =>
        kwrok::build_root_ui(u,app);
        let _=u.measure_fonts(kwrok::live_book.ui_faces,14,2);
    },"mount");
    let _=kgpui::dispatch(st,tree.targets,kgpui::Input {x:x,y:y,..});
    check(els.describe_elements(tree,st,sem),"AX");
}

fn find(sem:kgpui::Semantics&,name:const u8[:]) -> kgpui::SemanticNode {
    for n in sem.nodes { if sem.bytes[n.name..n.value]==name { return n; } }
    kgpui::SemanticNode {..}
}

fn sweep(apps_open:bool,count:i64) {
    var app=kwrok::AppState {..};
    setup(app,apps_open,count);
    var tree=kgpui::Tree {..}; var els=kgpui::Elements {..}; var st=kgpui::State {..}; var sem=kgpui::Semantics {..};
    let controls=["Toggle Left Sidebar","Search","Back Worktree","Forward Worktree","New chat","Automations","Customize",
        "New project","Open Workspace","Customize Sidebar","Account Menu","Chat actions",
        if apps_open { "Hide Apps" } else { "Show Apps" }];
    var prev:kgpui::SemanticNode[>..<]=[];
    for i in 0..141 {
        let w=900+i;
        mount(app,tree,els,st,sem,w,100+i*8);
        var toggles=0;
        for n in sem.nodes {
            let label=sem.bytes[n.name..n.value];
            if label=="Hide Apps" || label=="Show Apps" { toggles++; }
        }
        check(toggles==1,"apps toggle must appear once across both header strips");
        for j in controls.len {
            let name=controls[j];
            let node=find(sem,name);
            let r=node.bounds;
            check(node.id>0 && r.w>=15 && r.x>=0 && r.x+r.w<=w,str("missing target ",name," ",w));
            if node.enabled {
                let hit=tree.hit_target(kgpui::Point {r.x+r.w/2,r.y+r.h/2});
                check(els.element_action(tree,hit)==els.element_action(tree,node.id),str("hit ",name," ",w));
            }
            if i>0 {
                let p=prev[j].bounds;
                check(prev[j].id==node.id,str("unstable id ",name," ",w));
                check(abs(r.x-p.x)<=2.1 && abs(r.w-p.w)<=2.1 && abs(r.y-p.y)<=0.5,
                    str("jump ",name," ",w," ",p.x," -> ",r.x," width ",p.w," -> ",r.w));
                prev[j]=node;
            } else { prev.push(node); }
        }
    }
}

fn title_and_dividers() {
    var app=kwrok::AppState {..}; setup(app,false,1);
    var tree=kgpui::Tree {..}; var els=kgpui::Elements {..}; var st=kgpui::State {..}; var sem=kgpui::Semantics {..};
    mount(app,tree,els,st,sem,1080,100,600,120);
    check(kwrok::desktop_title_hit(app,tree,420,17) && kwrok::desktop_title_hit(app,tree,420,39) &&
        kwrok::desktop_title_hit(app,tree,151,23),"background drag in title, empty home or sidebar");
    check(!kwrok::desktop_title_hit(app,tree,68,22) && !kwrok::desktop_title_hit(app,tree,420,46) &&
        !kwrok::desktop_title_hit(app,tree,990,-1),"traffic lights and out of title bar");
    for name in ["Search","Toggle Left Sidebar","Back Worktree","Forward Worktree","Chat actions","Show Apps"] {
        let n=find(sem,name);
        let r=n.bounds;
        let cx=r.x+r.w/2; let cy=r.y+r.h/2;
        check(n.id!=0 && !kwrok::desktop_title_hit(app,tree,cx,cy),str("drag through ",name));
    }
    check(kwrok::divider_hit(app,tree,kwrok::ID_DIV_LEFT,248.5,68),"left divider hit at 248pt");
    app.apps_panel_open=true;
    for dark in [false,true] {
        app.dark_mode=dark;
        mount(app,tree,els,st,sem,1080,if dark { 108 } else { 104 },500,110);
        for id in [kwrok::ID_DIV_LEFT,kwrok::ID_DIV_RIGHT] {
            let found=tree.ids.get(id);
            guard found else { abort("missing workbench divider"); }
            let el=els.records[found].element;
            let expected=if !dark { 0xe4e4e4 } else if id==kwrok::ID_DIV_LEFT { 0x232323 } else { 0x2d2d2d };
            check(kwrok::element_rect(tree,id).w==1 && el.cursor==kgpui::CursorStyle.ResizeColumn &&
                el.background.first==kwrok::c_rgb(expected) && el.has_hover &&
                el.hover_fill==kwrok::c_rgb(if dark { 0x474747 } else { 0xcacaca }),
                str("transparent or mismatched workspace divider ",id," dark=",dark));
        }
    }
    let div=kwrok::element_rect(tree,kwrok::ID_DIV_RIGHT);
    check(div.w>0 && kwrok::divider_hit(app,tree,kwrok::ID_DIV_RIGHT,div.x+0.5,17) &&
        !kwrok::desktop_title_hit(app,tree,div.x,17),"apps divider hit");
    for mode in 0..4 {
        app.palette_open=mode==0; app.model_menu_open=mode==1; app.floating_terminal_open=mode==2; app.create_modal_open=mode==3;
        check(!kwrok::desktop_title_hit(app,tree,151,23) &&
            !kwrok::divider_hit(app,tree,kwrok::ID_DIV_RIGHT,div.x,17),"drag through popup");
    }
}

fn drag_divider(app:kwrok::AppState&,tree:kgpui::Tree&,id:i64,dx:f32,release_delta:f32=0) {
    var host=desktop::Host {..};
    let x=kwrok::element_rect(tree,id).x+0.5;
    let down=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,clicks:1,x:x,y:66,..};
    let move=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:x+dx,y:66,..};
    let up=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:false,button:gfx::MOUSE_LEFT,x:x+dx+release_delta,y:66,..};
    check(kwrok::handle_shortcuts_and_events(app,host,tree,[down,move,up],false,700) &&
        app.drag_target==kwrok::DragTarget.None,"divider drag events");
}

fn clipped_dividers_and_focus() {
    var app=kwrok::AppState {..}; setup(app,true,1);
    var tree=kgpui::Tree {..}; var els=kgpui::Elements {..}; var st=kgpui::State {..}; var sem=kgpui::Semantics {..};
    app.sidebar_width=350;
    app.apps_panel_width=540;
    mount(app,tree,els,st,sem,900,400);
    let left=kwrok::element_rect(tree,kwrok::SIDEBAR_ROOT).w;
    let right=kwrok::element_rect(tree,kwrok::APPS_PANEL_NODE).w;
    check(left<app.sidebar_width && right<app.apps_panel_width,"clamped widths");
    check(right==kwrok::APPS_MIN_W,"maximum left width did not reserve Apps minimum");
    drag_divider(app,tree,kwrok::ID_DIV_RIGHT,12);
    check(app.apps_panel_width==right,"right drag bypassed minimum");
    drag_divider(app,tree,kwrok::ID_DIV_LEFT,-24);
    check(abs(app.sidebar_width-left+24)<0.1,"left drag used preferred rather than visible width");
    app.apps_panel_width=540;
    mount(app,tree,els,st,sem,900,720);
    let expanded=kwrok::element_rect(tree,kwrok::APPS_PANEL_NODE).w;
    check(abs(expanded-right-24)<0.1,"freed width not available after moving left divider");
    drag_divider(app,tree,kwrok::ID_DIV_RIGHT,12);
    check(abs(app.apps_panel_width-expanded+12)<0.1,"right drag did not follow pointer");
    app.sidebar_open=false;
    mount(app,tree,els,st,sem,900,800);
    drag_divider(app,tree,kwrok::ID_DIV_RIGHT,-450);
    check(abs(app.apps_panel_width-539.0)<0.1,"hidden sidebar constrained Apps width");

    app.sessions.push(kwrok::SessionInfo {id:42,worktree_id:21,title:app.put_txt("Second draft"),..});
    app.split_layout=kwrok::SplitLayout.SplitHorizontal;
    let _=kwrok::ensure_pane_tab(app,1,kwrok::PaneKind.Chat,"Second draft",kwrok::ProviderKind.OpenAI,42,-1);
    kwrok::editor_set(kwrok::ED_COMPOSER,"in group 2");
    kwrok::apps_open_tab(app,kwrok::AppsTab.Browser,820);
    kwrok::editor_set(kwrok::ED_ADDRESS,"pending");
    kwrok::sync_visible_group(app);
    check(app.focused_group==0 && app.composer_session==41 && app.active_editor_id==kwrok::ED_ADDRESS &&
        kwrok::str_eq(kwrok::ed_address.text,"pending") && kwrok::str_eq(app.txt(app.sessions[1].draft),"in group 2"),
        "collapsed group stole browser input or lost chat draft");
    kwrok::release_web(app);
}

fn accessibility_repaint() {
    var sem=kgpui::Semantics {..};
    var last=kwrok::AxPublication {..};
    let view=kgpui::Rect {0,0,1080,680};
    let next_view=kgpui::Rect {0,0,1081,680};
    let bindings=[kwrok::AxBinding {7,123}];
    let changed=[kwrok::AxBinding {7,124}];
    for i in 0..2 {
        sem.begin_semantics(7);
        check(sem.add_semantic(kgpui::SemanticNode {id:1,parent: -1,role:kgpui::Role.Window,bounds:view,enabled:true,..},"Kwork")==0,"window");
        check(sem.add_semantic(kgpui::SemanticNode {id:7,parent:0,role:kgpui::Role.Button,
            bounds:kgpui::Rect {18,120,200,32},enabled:true,..},"Open")==1,"button");
        if i==0 {
            check(!kwrok::same_ax_publication(last,sem,bindings,view,2,41),"empty AX publication");
            kwrok::remember_ax_publication(last,sem,bindings,view,2,41);
        }
    }
    check(last.generation!=sem.generation && kwrok::same_ax_publication(last,sem,bindings,view,2,41),"repaint replaced AX tree");
    check(!kwrok::same_ax_publication(last,sem,changed,view,2,41) &&
        !kwrok::same_ax_publication(last,sem,bindings,next_view,2,41) &&
        !kwrok::same_ax_publication(last,sem,bindings,view,1,41) &&
        !kwrok::same_ax_publication(last,sem,bindings,view,2,42),"stale action, viewport, scale or session");
    sem.focus=1;
    check(!kwrok::same_ax_publication(last,sem,bindings,view,2,41),"stale AX focus");
    sem.focus=7;
    sem.nodes[1].bounds.y+=1;
    check(!kwrok::same_ax_publication(last,sem,bindings,view,2,41),"stale AX bounds after scrolling");
    sem.nodes[1].bounds.y-=1;
    sem.bytes[sem.nodes[1].name]=97;
    check(!kwrok::same_ax_publication(last,sem,bindings,view,2,41),"stale AX name of equal length");
    kwrok::remember_ax_publication(last,sem,changed,view,2,41);
    check(last.generation==sem.generation && !kwrok::published_press(last.actions,7,123) &&
        kwrok::published_press(last.actions,7,124),"AX press after rebinding");
}

fn sidebar_motion() {
    var app=kwrok::AppState {..}; setup(app,false,1);
    var tree=kgpui::Tree {..}; var els=kgpui::Elements {..}; var st=kgpui::State {..}; var sem=kgpui::Semantics {..};
    mount(app,tree,els,st,sem,1200,401);
    drag_divider(app,tree,kwrok::ID_DIV_LEFT,40,-40);
    check(app.sidebar_width==248 && app.motion.cur_sidebar_w==248,"coalesced release lost left origin");
    drag_divider(app,tree,kwrok::ID_DIV_LEFT,210,40);
    check(app.sidebar_width==498 && app.sidebar_open,"arbitrary 26 percent sidebar cap");
    mount(app,tree,els,st,sem,1200,704);
    drag_divider(app,tree,kwrok::ID_DIV_LEFT,-480);
    check(!app.sidebar_open && app.sidebar_width==498,"drag to collapse lost preferred width");
    app.sidebar_open=true;
    app.apps_panel_open=true;
    mount(app,tree,els,st,sem,900,730);
    check(kwrok::element_rect(tree,kwrok::SIDEBAR_ROOT).w<498,"expected a clamped sidebar");
    drag_divider(app,tree,kwrok::ID_DIV_LEFT,-24,24);
    check(app.sidebar_width==498 && app.sidebar_open,"return to clamped origin replaced preferred width");
    drag_divider(app,tree,kwrok::ID_DIV_LEFT,-200,-100);
    check(!app.sidebar_open && app.sidebar_width==498,"collapsed sidebar forgot preferred unclamped width");
    app.sidebar_open=true;
    app.apps_panel_open=false;
    mount(app,tree,els,st,sem,1200,760);
    let widths:f32[14]=[498,248,221,220,219.5,218,211,210,177,149,103,54,12,0];
    for native in [true,false] {
        app.native_titlebar_active=native;
        let start:f32=if native { 88 } else { 10 };
        var previous_width:f32=0;
        var previous_x:f32=0;
        for width in widths {
            app.motion.cur_sidebar_w=width;
            check(els.render_elements(tree,st,kgpui::Rect {0,0,1200,800}) { u =>
                kwrok::build_root_ui(u,app);
                let _=u.measure_fonts(kwrok::live_book.ui_faces,14,2);
            },"sidebar motion frame");
            for i in 0..2 {
                let r=kwrok::element_rect(tree,kwrok::SIDEBAR_TOOLS+i);
                check(r.x==start+i*32 && r.y==8 && r.w==28 && r.h==28,str("titlebar jitter at ",width));
            }
            let back=kwrok::element_rect(tree,9630);
            let forward=kwrok::element_rect(tree,9631);
            if width<kwrok::SIDEBAR_MIN_W {
                check(back.w==0 && forward.w==0,"history controls remained on the collapsed sidebar");
                continue;
            }
            let search=kwrok::element_rect(tree,kwrok::SIDEBAR_TOOLS+1);
            check(back.x>=search.x+search.w && back.w==28 && forward.x==back.x+32 &&
                forward.w==28 && forward.x+forward.w<=width,str("history controls overlap at ",width));
            if previous_width>0 {
                check(back.x<=previous_x && previous_x-back.x<=previous_width-width,
                    str("history controls jumped at ",width));
            }
            previous_width=width;
            previous_x=back.x;
        }
    }
}

fn streaming_controls() {
    var app=kwrok::AppState {..};
    setup(app,false,1);
    var tree=kgpui::Tree {..}; var els=kgpui::Elements {..}; var st=kgpui::State {..}; var sem=kgpui::Semantics {..};
    app.messages.push(kwrok::ChatMsg {id:90,session_id:41,kar_turn:1,kind:kwrok::MsgKind.UserPrompt,body:app.put_txt("hello"),..});
    app.messages.push(kwrok::ChatMsg {id:91,session_id:41,kar_turn:1,kind:kwrok::MsgKind.AssistantText,..});
    app.streams.push(kwrok::LiveAiStream {backend:5,session_id:41,msg_id:91,kar_turn:1,started_ms:100,..});
    mount(app,tree,els,st,sem,1360,700);
    check(kwrok::element_rect(tree,kwrok::CONTEXT_TOGGLE).w==0,"first request displayed an empty usage ring");
    let first=kwrok::element_rect(tree,kwrok::COMPOSER_STOP);
    app.sessions[0].kar_turns=1;
    app.streams[0].kar_turn=2;
    for w in [1360,820,1080] {
        mount(app,tree,els,st,sem,w,710);
        let stop=kwrok::element_rect(tree,kwrok::COMPOSER_STOP);
        let ring=kwrok::element_rect(tree,kwrok::CONTEXT_TOGGLE);
        let plot=kwrok::element_rect(tree,kwrok::CONTEXT_PLOT+10);
        if w==1360 { check(first.x==stop.x && first.y==stop.y,"usage ring moved Stop"); }
        check(stop.w==28 && stop.h==28 && find(sem,"Stop Streaming").id==kwrok::COMPOSER_STOP,"stop target or label");
        let hit=tree.hit_target(kgpui::Point {stop.x+14,stop.y+14});
        check(els.element_action(tree,hit)==kwrok::ACT_STOP_SESSION_BASE+41,"stop did not target this session");
        check(ring.w==20 && ring.h==20 && plot.w==12 && plot.h==12,"context target or ring size");
        check(abs(stop.x+14-ring.x-10)<0.1 && abs(ring.y+10-stop.y-14-44)<0.1,"context and stop alignment");
    }
    let _=app.streams.pop();
    mount(app,tree,els,st,sem,1080,750);
    check(kwrok::element_rect(tree,kwrok::COMPOSER_STOP).w==0 && kwrok::element_rect(tree,kwrok::CONTEXT_TOGGLE).w==20,
        "completed stream did not restore the composer");
    write_stdout("PASS first and subsequent streaming controls, hit testing and context alignment\n");
}

fn context_controls() {
    var app=kwrok::AppState {..};
    setup(app,false,1);
    var tree=kgpui::Tree {..}; var els=kgpui::Elements {..}; var st=kgpui::State {..}; var sem=kgpui::Semantics {..};
    app.messages.push(kwrok::ChatMsg {id:90,session_id:41,kar_turn:1,kind:kwrok::MsgKind.UserPrompt,body:app.put_txt("hello"),..});
    mount(app,tree,els,st,sem,1360,800);
    check(kwrok::context_action(app,kwrok::CONTEXT_TOGGLE,801),"usage toggle");
    mount(app,tree,els,st,sem,1360,802);
    let box=kwrok::element_rect(tree,kwrok::CONTEXT_CARD);
    check(box.w==764 && box.h==275 && kwrok::element_rect(tree,kwrok::CONTEXT_ROW+6).h==26,"usage card dimensions");
    check(kwrok::context_action(app,kwrok::CONTEXT_ROW+6,810),"usage link");
    kwrok::context_reveal(app,tree);
    check(app.context_panel.reveal==6,"consumed jump before the panel was mounted");
    mount(app,tree,els,st,sem,1360,820);
    kwrok::context_reveal(app,tree);
    check(app.context_panel.reveal<0 && app.context_panel.expanded==64,"failed to reveal category");
    check(kwrok::context_action(app,kwrok::CONTEXT_TOGGLE,821),"usage reopen");
    app.context_panel.data.total= -1;
    check(kwrok::context_action(app,kwrok::CONTEXT_REFRESH,822) && app.context_panel.data.total==app.context_panel.report_data.total,
        "report and preview disagree after refresh");
    check(kwrok::context_action(app,kwrok::CONTEXT_MINIMIZE,830),"minimize preview");
    app.split_layout=kwrok::SplitLayout.SplitVertical;
    app.viewport_h=540;
    app.right_split_ratio=0.5;
    mount(app,tree,els,st,sem,820,831);
    check(app.plan.count==1 && app.plan.frames[0].h>=269 && app.plan.frames[0].h<=270,"short vertical split geometry");
    check(kwrok::context_action(app,kwrok::CONTEXT_TOGGLE,832) && app.context_panel.preview<0 &&
        app.apps_tab==kwrok::AppsTab.Context && app.context_panel.reveal==7,"short split must open report directly");
}

fn shared_right_divider() {
    var app=kwrok::AppState {..};
    setup(app,true,1);
    app.apps_panel_width=540;
    app.apps_tab=kwrok::AppsTab.Browser;
    app.viewport_w=1600;
    kwrok::settle_viewport(app,810);
    let original=kwrok::compute_effective_layout(app).right_w;
    check(original==676,"browser did not split available area equally");
    var tree=kgpui::Tree {..}; var els=kgpui::Elements {..}; var st=kgpui::State {..}; var sem=kgpui::Semantics {..};
    for first in [kwrok::AppsTab.Empty,kwrok::AppsTab.Files] {
        var fresh=kwrok::AppState {..}; setup(fresh,true,1);
        fresh.apps_panel_width=540;
        fresh.apps_tab=first;
        mount(fresh,tree,els,st,sem,1600,800);
        let before=kwrok::compute_effective_layout(fresh).right_w;
        drag_divider(fresh,tree,kwrok::ID_DIV_RIGHT,48,-48);
        check(fresh.apps_panel_width==540 && kwrok::compute_effective_layout(fresh).right_w==before,"coalesced release lost right origin");
        fresh.apps_tab=kwrok::AppsTab.Browser;
        check(kwrok::compute_effective_layout(fresh).right_w==before,"opening browser moved an existing divider");
        drag_divider(fresh,tree,kwrok::ID_DIV_RIGHT,35,17);
        check(kwrok::compute_effective_layout(fresh).right_w==before-52,"right release one frame late");
    }
    for tab in [kwrok::AppsTab.Empty,kwrok::AppsTab.Files,kwrok::AppsTab.Browser] {
        app.apps_tab=tab;
        check(kwrok::compute_effective_layout(app).right_w==original,"switching apps moved the divider");
    }
}

fn main() {
    accessibility_repaint();
    kwrok::live_font_scale=2; kwrok::live_dpr=2;
    kwrok::load_system_fonts(kwrok::live_book); kwrok::init_editors();
    title_and_dividers();
    clipped_dividers_and_focus();
    sidebar_motion();
    shared_right_divider();
    streaming_controls();
    context_controls();
    sweep(false,5);
    sweep(true,3);
    write_stdout("PASS pure Grok Build resize input, focus, dividers, and chrome across 900..1040\n");
}
