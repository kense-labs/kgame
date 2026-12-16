import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import kgame from "..";

fn verify(ok:bool,what:const u8[:]) {
    if !ok { abort(what); }
}
fn row(rows:const kgame::CrewItem[:],id:i64) -> kgame::CrewItem {
    var found=kgame::CrewItem {..};
    for item in rows {
        if item.id!=id { continue; }
        verify(found.id<0,"duplicate crew item");
        found=item;
    }
    verify(found.id==id,"missing crew item");
    found
}
fn main() {
    var app=kgame::AppState {active_project_id:1,active_worktree_id:10,..};
    var rows:kgame::CrewItem[>..<]=[];
    kgame::crew_collect(app,rows);
    verify(rows.len==0,"empty project");

    let root=app.put_txt("/fixture");
    let other=app.put_txt("/other");
    let dev=app.put_txt("dev");
    let title=app.put_txt("Improve movement");
    let objective=app.put_txt("Finish the next level");
    let role=app.put_txt("Animator");
    let model=app.put_txt("agent-model");
    let secret=app.put_txt("private output");
    let file=app.put_txt("player.k");
    let tool=app.put_txt("read_file");
    let cid=app.put_txt("saved-chat");
    let result=app.put_txt("  Added jump animation  \nPrivate second line");
    app.worktrees.push(kgame::WorktreeInfo {id:10,project_id:1,branch:dev,path:root,..});
    app.worktrees.push(kgame::WorktreeInfo {id:11,project_id:1,branch:dev,..});
    app.worktrees.push(kgame::WorktreeInfo {id:20,project_id:2,path:other,..});
    app.sessions.push(kgame::SessionInfo {id:100,worktree_id:10,title:title,multitask:true,..});
    app.sessions.push(kgame::SessionInfo {id:101,worktree_id:11,kar_turns:1,title:title,archived:true,..});
    app.sessions.push(kgame::SessionInfo {id:102,worktree_id:20,kar_turns:1,title:title,..});
    app.sessions.push(kgame::SessionInfo {id:103,worktree_id:10,kar_chat_id:other,kar_turns:1,title:title,..});
    app.sessions.push(kgame::SessionInfo {id:104,worktree_id:10,kar_chat_id:cid,kar_turns:1,title:title,..});
    app.messages.push(kgame::ChatMsg {session_id:100,kind:kgame::MsgKind.SystemNote,task_group:40,..});
    app.messages.push(kgame::ChatMsg {session_id:103,kind:kgame::MsgKind.AssistantText,body:result,..});
    app.orch_runs.push(kgame::OrchRun {id:40,project_id:1,objective:objective,..});
    app.orch_runs.push(kgame::OrchRun {id:41,project_id:2,..});
    app.orch_workers.push(kgame::OrchWorker {id:200,run_id:40,role:role,prompt:title,worktree_id:10,
        worktree_path:root,branch:dev,session_id:103,kar_chat_id:cid,backend:1,model:model,
        phase:kgame::OrchPhase.Completed,summary:result,..});
    app.orch_workers.push(kgame::OrchWorker {id:201,run_id:40,role:role,prompt:title,worktree_id:10,
        session_id:103,kar_chat_id:app.put_txt("removed-chat"),phase:kgame::OrchPhase.Cancelled,..});
    app.orch_workers.push(kgame::OrchWorker {id:202,run_id:41,prompt:secret,phase:kgame::OrchPhase.Running,..});
    app.orch_workers.push(kgame::OrchWorker {id:203,run_id:40,prompt:title,worktree_id:10,session_id:103,..});
    kgame::crew_collect(app,rows);
    verify(rows.len==4 && row(rows,103).group== -1 && kgame::crew_key(row(rows,103))== -1,
        "ignore blank, archived and foreign chats, keep an unrelated reused session id");
    let worker=row(rows,200);
    verify(worker.sid==104 && worker.worker && worker.group==40 && worker.lane==2 &&
        app.txt(worker.role)=="Animator" && app.txt(worker.model)=="agent-model" &&
        app.txt(worker.objective)=="Finish the next level" && app.txt(worker.detail)=="Added jump animation" &&
        worker.provider==kgame::ProviderKind.OpenAI,"rebind restored worker by persistent chat id and show one public line");
    verify(row(rows,201).sid== -1 && row(rows,201).state==kgame::CrewState.Cancelled &&
        row(rows,203).sid== -1 && row(rows,203).state==kgame::CrewState.Queued &&
        kgame::crew_key(row(rows,201))==kgame::crew_key(worker),"detached workers never open recycled numeric ids");

    app.sessions.push(kgame::SessionInfo {id:105,worktree_id:10,title:title,task_group:40,..});
    app.sessions.push(kgame::SessionInfo {id:106,worktree_id:10,title:title,status:kgame::AgentStatus.Working,
        task_group:40,task_status:kgame::AgentStatus.Error,task_finished:true,..});
    app.sessions.push(kgame::SessionInfo {id:107,worktree_id:11,title:title,status:kgame::AgentStatus.Working,task_group:42,..});
    app.agent_loops.push(kgame::LiveAgentLoop {session_id:105,active:true,waiting_approval:true,kar_turn:1,..});
    app.messages.push(kgame::ChatMsg {session_id:105,kind:kgame::MsgKind.ToolApproval,body:secret,approval_cmd:secret,..});
    app.messages.push(kgame::ChatMsg {session_id:107,kind:kgame::MsgKind.ToolRow,title:tool,body:secret,tool_subject:file,..});
    app.messages.push(kgame::ChatMsg {session_id:107,kind:kgame::MsgKind.ReasoningFold,body:secret,..});
    app.checkouts.push(kgame::Checkout {id:301,group:42,project:1,prompt:title,phase:kgame::CheckoutPhase.Started,target:11,..});
    app.checkouts.push(kgame::Checkout {id:302,group:42,project:1,prompt:title,phase:kgame::CheckoutPhase.SettingUp,..});
    app.checkouts.push(kgame::Checkout {id:303,group:42,project:1,prompt:title,phase:kgame::CheckoutPhase.Failed,reason:secret,..});
    app.checkouts.push(kgame::Checkout {id:304,group:50,project:2,prompt:secret,..});
    kgame::crew_collect(app,rows);
    verify(rows.len==9 && rows[0].lane==1 && rows[1].lane==1 && rows[2].lane==0 &&
        rows[6].lane==0 && rows[7].lane==2 && rows[8].lane==2,"live, pending, completed order with no duplicate checkout");
    verify(row(rows,105).state==kgame::CrewState.Approval && row(rows,105).detail.len==0 &&
        row(rows,106).state==kgame::CrewState.Failed && kgame::crew_key(row(rows,105))==kgame::crew_key(row(rows,106)) &&
        kgame::crew_key(row(rows,105))!=kgame::crew_key(worker),"shared task group and frozen first turn outcome");
    verify(row(rows,302).checkout && row(rows,302).sid== -1 && row(rows,302).state==kgame::CrewState.SettingUp &&
        kgame::crew_key(row(rows,302))==kgame::crew_key(row(rows,107)) && app.txt(row(rows,107).detail)=="player.k" &&
        row(rows,303).detail.len==0,"public file summary without setup logs, reasoning or private tool data");
    verify(kgame::crew_status(row(rows,105),true)=="等待审批" && kgame::crew_status(worker,false)=="Completed",
        "localized status");
    app.sessions.push(kgame::SessionInfo {id:108,worktree_id:10,title:title,..});
    app.streams.push(kgame::LiveAiStream {session_id:108,..});
    app.messages.push(kgame::ChatMsg {session_id:108,kind:kgame::MsgKind.ToolRow,title:tool,body:secret,
        tool_subject:other,tool_path:other,..});
    let arena=app.arena_bytes.len;
    for _ in 16 { kgame::crew_collect(app,rows); }
    verify(rows.len==10 && app.arena_bytes.len==arena && app.txt(row(rows,108).detail)=="read_file" &&
        row(rows,108).lane==1,"stream is live without a label, repeated reads never grow the text arena");
    board_layout(app);
    app.active_project_id=2;
    app.active_worktree_id=20;
    kgame::crew_collect(app,rows);
    verify(rows.len==3 && row(rows,102).tree==20 && row(rows,202).worker && row(rows,304).checkout,
        "all sources switch to the new project");
    write_stdout("PASS crew collection, project scope, worker identities, shared tasks, priorities and safe summaries\n");
}

fn hit(tree:kgpui::Tree&,els:kgpui::Elements&,id:i64) -> i64 {
    let bounds=kgame::element_rect(tree,id);
    if bounds.w<10 || bounds.h<18 { return 0; }
    els.element_action(tree,tree.hit_target(kgpui::Point {bounds.x+bounds.w/2,bounds.y+bounds.h/2}))
}

fn mount_board(app:kgame::AppState&,tree:kgpui::Tree&,els:kgpui::Elements&,state:kgpui::State&,vp:kgpui::Rect) {
    if app.reset_changes_scroll {
        let _=app.page_scroll.scroll_to_top(tree);
        app.reset_changes_scroll=false;
    }
    let eff=kgame::EffectiveLayout {center_w:vp.w,..};
    kgame::paint_clear();
    kgame::reset_frame_uids();
    verify(els.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).flex_col().size_full());
        kgame::build_crew_page(u,root,app,if vp.w==421 { kgame::light_theme() } else { kgame::dark_theme() },eff);
        let _=u.measure_elements() { text,size => kgpui::Size { text.len*4,20 } };
    },"render task board");
}

fn lane_action(app:kgame::AppState&,sid:i64) -> i64 {
    for target in app.studio_targets {
        if target.act>=kgame::STUDIO_CARD && target.sid==sid { return target.act; }
    }
    -1
}

fn studio_layout(app:kgame::AppState&,tree:kgpui::Tree&,els:kgpui::Elements&,state:kgpui::State&,vp:kgpui::Rect) {
    if !app.crew_studio {
        verify(kgame::handle_action(app,kgame::STUDIO_BASE,121),"return to studio from the team board");
    }
    let pick=kgame::studio_pick(0,0);
    let open=kgame::studio_jump(0);
    var rows:kgame::CrewItem[>..<]=[];
    // Let the checkout overtake a live conversation between rendering its
    // card and handling the click. The inspector must follow the same chat.
    app.checkouts[1].phase=kgame::CheckoutPhase.Queued;
    mount_board(app,tree,els,state,vp);
    kgame::crew_collect(app,rows);
    verify(rows[0].sid==108 && hit(tree,els,pick)==pick && !kgame::str_contains_ci(els.bytes,"private output"),
        str("studio live card and project isolation at ",vp.w));
    let key=kgame::crew_item_key(rows[0]);
    let pressed=kgame::studio_target(app,pick);
    app.checkouts[1].phase=kgame::CheckoutPhase.SettingUp;
    verify(kgame::handle_action(app,pick,122) && app.studio_selected[0]==key && app.studio_project[0]==1,
        "selection follows the rendered identity across a status change");
    mount_board(app,tree,els,state,vp);
    verify(!kgame::studio_still_bound(app,pressed),"cancel press if a new card occupies the same position");
    verify(hit(tree,els,open)==open && kgame::str_contains_ci(els.bytes,"read_file") &&
        kgame::str_contains_ci(els.bytes,if app.zh_locale { "最近活动" } else { "Recent activity" }) &&
        !kgame::str_contains_ci(els.bytes,"private output"),"inspect public tool activity without opening a chat");
    let si=kgame::find_session_idx(app,108);
    app.sessions[si].archived=true;
    verify(!kgame::handle_action(app,open,123) && app.top_view==kgame::TopView.Crew,"ignore stale inspector navigation");
    app.sessions[si].archived=false;
    verify(kgame::handle_action(app,kgame::studio_pick(0,1),124) && app.studio_selected[0]<0,
        "a second click on the moved card closes its inspector");

    var panels:kgame::CrewScope[>..<]=[];
    for i in [1,2] {
        let split=kgame::STUDIO_SPLIT+i;
        verify(hit(tree,els,split)==split && kgame::handle_action(app,split,125) && app.crew_split==(1<<i),
            str("select a studio split at ",vp.w));
        mount_board(app,tree,els,state,vp);
        kgame::crew_panels(app,panels);
        verify(panels.len==(1<<i) && panels[0].project==1 && panels[1].project==2,
            "split panels keep distinct projects");
        for slot in panels.len {
            let scope=kgame::STUDIO_SCOPE+slot;
            verify(els.element_action(tree,scope)==scope,str("scope selector in panel ",slot));
        }
        let left=tree.ids.get(kgame::STUDIO_SCOPE);
        let right=tree.ids.get(kgame::STUDIO_SCOPE+1);
        guard left else { abort("missing first studio"); }
        guard right else { abort("missing second studio"); }
        let a=tree.nodes[left].bounds;
        let b=tree.nodes[right].bounds;
        verify(if vp.w>900 { b.x>=a.x+a.w && a.y==b.y } else { b.y>=a.y+a.h && b.x==a.x },
            "wide studios sit side by side and narrow studios stack");
    }
    let slot=if vp.w>900 { 1 } else { 0 };
    let selector=kgame::STUDIO_SCOPE+slot;
    verify(hit(tree,els,selector)==selector && kgame::handle_action(app,selector,126) && app.studio_menu==slot,
        "open the correct panel's scope selector");
    mount_board(app,tree,els,state,vp);
    var choose= -1;
    for target in app.studio_targets {
        if target.act>=kgame::STUDIO_CHOOSE && target.act<kgame::STUDIO_CHOOSE+kgame::STUDIO_PAGE &&
           target.project==1 && target.sid==107 { choose=target.act; }
    }
    verify(choose>=0 && hit(tree,els,choose)==choose && kgame::handle_action(app,choose,127) &&
        app.studio_menu<0 && app.crew_sessions[slot]==107 && app.active_project_id==1 && app.active_worktree_id==10,
        "pin the requested chat without changing the editor workspace");
    mount_board(app,tree,els,state,vp);
    let pinned=kgame::find_session_idx(app,107);
    app.sessions[pinned].archived=true;
    verify(!kgame::handle_action(app,kgame::STUDIO_ASSIGN+slot,128) && app.studio_edit.slot<0,
        "an archived pin never redirects assignment to another studio");
    app.sessions[pinned].archived=false;
    let member=kgame::studio_pick(slot,0);
    verify(hit(tree,els,member)==member && !kgame::handle_action(app,choose,128) &&
        kgame::handle_action(app,member,128) && app.studio_selected[slot]==kgame::crew_item_key(row(rows,107)),
        "pinned chat remains selectable and closed menu actions expire");
    mount_board(app,tree,els,state,vp);
    verify(hit(tree,els,kgame::studio_jump(slot))==kgame::studio_jump(slot) &&
        kgame::str_contains_ci(els.bytes,"player.k") && kgame::handle_action(app,member,129),
        "the pinned chat has its own inspector");
    verify(kgame::handle_action(app,kgame::STUDIO_ASSIGN+slot,129) && app.top_view==kgame::TopView.Crew &&
        app.studio_edit.draft.owner==107 && app.active_editor_id==kgame::ED_STUDIO,"compose in pinned studio");
    mount_board(app,tree,els,state,vp);
    verify(kgame::element_rect(tree,9200+kgame::ED_STUDIO).w>0 &&
        kgame::handle_action(app,kgame::STUDIO_DISMISS,129) && app.studio_edit.slot<0,"close only the studio draft");
    mount_board(app,tree,els,state,vp);
    verify(kgame::handle_action(app,selector,129) && kgame::handle_action(app,kgame::ACT_CLOSE_MODALS,129) &&
        app.studio_menu<0 && app.top_view==kgame::TopView.Crew,"escape dismisses only the scope selector");
    verify(kgame::crew_select(app,slot,panels[slot]) && kgame::handle_action(app,kgame::STUDIO_SPLIT,129) &&
        app.crew_split==1 && !kgame::handle_action(app,kgame::STUDIO_SCOPE+1,129),
        "single-panel view rejects removed panel actions");
}

fn board_layout(app:kgame::AppState&) {
    kgame::init_editors();
    verify(kgame::handle_action(app,kgame::ACT_NAV_CREW,120) && app.top_view==kgame::TopView.Crew,"open the board");
    verify(app.crew_studio && app.crew_split==1,"open the single studio by default");
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    var state=kgpui::State {..};
    for width in [1120,421] {
        let vp=kgpui::Rect {0,0,width,900};
        app.viewport_h=900;
        app.viewport_w=width;
        app.zh_locale=width==421;
        studio_layout(app,tree,els,state,vp);
        for view in [kgame::CREW_LANES,kgame::CREW_TEAMS] {
            verify(kgame::handle_action(app,view,130) && app.crew_grouped==(view==kgame::CREW_TEAMS),"switch board grouping");
            mount_board(app,tree,els,state,vp);
            for id in [kgame::CREW_LANES,kgame::CREW_TEAMS,kgame::CREW_DELEGATE] {
                verify(hit(tree,els,id)==id,str("clickable board control ",id," at ",width));
            }
            let action=lane_action(app,105);
            if width==421 && view==kgame::CREW_TEAMS {
                // A single column stacks the earlier squads above this card.
                // Use its unclipped layout bounds to scroll the actual page.
                let found=tree.ids.get(action);
                guard found else { abort("missing approval card in narrow teams view"); }
                let card=tree.nodes[found].bounds;
                let page=kgame::element_rect(tree,9006);
                let offset=page.y+(page.h-card.h)/2-card.y;
                verify(card.h>=70 && page.h>card.h && offset<0 &&
                    app.page_scroll.set_offset(tree,kgpui::Point {0,offset}),"scroll to the approval team");
                mount_board(app,tree,els,state,vp);
                verify(app.page_scroll.offset(tree).y<0 && kgame::element_rect(tree,action).h==card.h,
                    "narrow teams view can reveal the entire approval card");
            }
            verify(hit(tree,els,action)==action,str("approval card targets the exact inspector at ",width," in ",view));
            if width==1120 && view==kgame::CREW_LANES {
                let left=kgame::element_rect(tree,action);
                let mid=kgame::element_rect(tree,lane_action(app,107));
                let right=kgame::element_rect(tree,lane_action(app,104));
                verify(left.w>=232 && mid.x>=left.x+left.w && right.x>=mid.x+mid.w && right.x+right.w<=width,"three distinct status columns");
            }
        }
    }
    verify(kgame::handle_action(app,kgame::ACT_CLOSE_MODALS,150) && app.top_view==kgame::TopView.Workspace &&
        !kgame::crew_action(app,kgame::CREW_DELEGATE,160),"escape returns to chat, stale buttons do nothing");
}
