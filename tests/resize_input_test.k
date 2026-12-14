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
fn setup(app:kwrok::AppState&,inspector:bool,status:bool,count:i64) {
    app.next_id=500;
    app.viewport_w=1000; app.viewport_h=640;
    app.native_titlebar_active=true; app.sidebar_open=true;
    app.right_sidebar_open=inspector; app.right_tab=kwrok::RightTab.Ports;
    app.zh_locale=true; app.dark_mode=true;
    app.show_status_bar=status;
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
    kwrok::init_motion(app.motion,app.sidebar_open,app.sidebar_width,inspector,app.right_sidebar_width);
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
// Input stays inside KGPUI. Never run the resolved action or open a window.
fn held(inspector:bool,count:i64,w:i64,x:f32) {
    var app=kwrok::AppState {..};
    setup(app,inspector,true,count);
    var tree=kgpui::Tree {..}; var els=kgpui::Elements {..}; var st=kgpui::State {..}; var sem=kgpui::Semantics {..};
    let y:f32=17.5;
    mount(app,tree,els,st,sem,w,100,x,y);
    let _=kgpui::dispatch(st,tree.targets,kgpui::Input {x:x,y:y,down:true,..});
    let before=st.capture;
    let original=els.element_action(tree,before);
    check(original!=0,"press a real toolbar action");
    mount(app,tree,els,st,sem,w+1,108,x,y);
    let released=kgpui::dispatch(st,tree.targets,kgpui::Input {x:x,y:y,up:true,..});
    let focused=kgpui::dispatch(st,tree.targets,kgpui::Input {x:x,y:y,activate:true,..});
    check(released==0 || els.element_action(tree,released)==original,"pointer changed action during resize");
    check(focused==0 || els.element_action(tree,focused)==original,"keyboard focus moved to an unrelated action");
}
fn sweep(inspector:bool,count:i64) {
    var app=kwrok::AppState {..};
    setup(app,inspector,true,count);
    var tree=kgpui::Tree {..}; var els=kgpui::Elements {..}; var st=kgpui::State {..}; var sem=kgpui::Semantics {..};
    let title=app.txt(app.sessions[count-1].title);
    let tab=str("Tab: ",title);
    let close=str("Close Tab: ",title);
    let controls=["Toggle Left Sidebar","Search","Back Worktree","Forward Worktree","New chat","Worktrees Board",
        "Open Folder","Create Worktree","Tasks","Reveal Current Workspace","Customize Sidebar","Kwork Home",
        "Active Provider Status","PTY Status","Refresh Providers","View Changes","Toggle Floating Terminal",
        "New Tab","Toggle Right Sidebar","Split Vertical",tab,close];
    var prev:kgpui::SemanticNode[>..<]=[];
    for i in 0..181 {
        let w=820+i;
        mount(app,tree,els,st,sem,w,100+i*8);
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
fn title_and_tools() {
    var app=kwrok::AppState {..}; setup(app,false,false,1);
    var tree=kgpui::Tree {..}; var els=kgpui::Elements {..}; var st=kgpui::State {..}; var sem=kgpui::Semantics {..};
    app.motion.project_tools.strength=0;
    mount(app,tree,els,st,sem,1000,100,600,120);
    check(kwrok::desktop_title_hit(app,tree,370,17) && kwrok::desktop_title_hit(app,tree,370,39) &&
        kwrok::desktop_title_hit(app,tree,151,23),"background drag in title, empty home or sidebar");
    check(!kwrok::desktop_title_hit(app,tree,68,22) && !kwrok::desktop_title_hit(app,tree,370,45) &&
        !kwrok::desktop_title_hit(app,tree,990, -1),"traffic lights and out of title bar");
    for name in ["Search","Toggle Left Sidebar","Back Worktree","Forward Worktree","New Tab","Toggle Right Sidebar"] {
        let n=find(sem,name);
        let r=n.bounds;
        let cx=r.x+r.w/2; let cy=r.y+r.h/2;
        check(n.id!=0 && !kwrok::desktop_title_hit(app,tree,cx,cy),str("drag through ",name));
        let hit=tree.hit_target(kgpui::Point {cx,cy});
        if cx<233 { check(kwrok::sidebar_pointer(tree,hit,cx,cy),str("sidebar hover gap ",name)); }
    }
    for name in ["Worktrees Board","Create Worktree","Open Folder","Tasks","Reveal Current Workspace"] {
        let n=find(sem,name); let r=n.bounds;
        let x=r.x+r.w/2; let y=r.y+r.h/2;
        let _=kgpui::dispatch(st,tree.targets,kgpui::Input {x:x,y:y,down:true,..});
        check(st.capture==n.id && kwrok::transparent_sidebar_tool(tree,els,st.capture),str("hidden press ",name));
        st.capture=0;
        check(kgpui::dispatch(st,tree.targets,kgpui::Input {x:x,y:y,up:true,..})==0,"cancel release");
        check(kgpui::dispatch(st,tree.targets,kgpui::Input {x:x,y:y,activate:true,..})==n.id && st.keyboard,"keyboard action retained");
    }
    check(!kwrok::divider_hit(app,tree,kwrok::ID_DIV_LEFT,229,68) &&
        kwrok::divider_hit(app,tree,kwrok::ID_DIV_LEFT,235,68),"left divider overlaps New chat");
    app.motion.project_tools.strength=1;
    app.right_sidebar_open=true;
    mount(app,tree,els,st,sem,1000,108,500,110);
    let a=find(sem,"Open Folder");
    check(!kwrok::transparent_sidebar_tool(tree,els,a.id),"visible tool blocked");
    let div=kwrok::element_rect(tree,kwrok::ID_DIV_RIGHT);
    check(div.w>0 && kwrok::divider_hit(app,tree,kwrok::ID_DIV_RIGHT,div.x+0.5,17) &&
        !kwrok::desktop_title_hit(app,tree,div.x,17),"divider dragged window");
    check(!kwrok::desktop_title_hit(app,tree,370,17) && !kwrok::desktop_title_hit(app,tree,560,39),
        "tab or body stole title drag");
    for mode in 0..4 {
        app.palette_open=mode==0; app.model_menu_open=mode==1; app.floating_terminal_open=mode==2; app.create_modal_open=mode==3;
        check(!kwrok::desktop_title_hit(app,tree,151,23) &&
            !kwrok::divider_hit(app,tree,kwrok::ID_DIV_RIGHT,div.x,17),"drag through popup");
    }
}
fn main() {
    kwrok::live_font_scale=2; kwrok::live_dpr=2;
    kwrok::load_system_fonts(kwrok::live_book); kwrok::init_editors();
    title_and_tools();
    held(false,5,914,743.5);
    held(true,3,910,533.75);
    held(false,1,957,932);
    held(false,1,957,910);
    sweep(false,5);
    sweep(true,3);
    write_stdout("PASS resize input, focus and toolbar positions across 820..1000\n");
}
