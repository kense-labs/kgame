namespace context_usage_fixture;
import kwrok;
import os;
import std;
import math;

fn require(ok:bool,why:const u8[:]) { if !ok { abort(why); } }

fn test_context_track() {
    let empty=kwrok::context_track(kwrok::ContextUsage {limit:256000,..},740);
    require(empty.remaining==740 && empty.gap==0,"empty track should be all unused");
    for w in empty.widths { require(w==0,"zero category has a visible mark"); }
    let preview=kwrok::ContextUsage {parts:[645,4330,2842,2045,4413,1321,1021],total:16617,limit:256000,..};
    let bar=kwrok::context_track(preview,740);
    let expected:f32[7]=[4,12.5,8,6,12.5,4,4];
    for i in expected.len { require(bar.widths[i]==expected[i],"preview lost a small category"); }
    require(bar.gap==1 && bar.remaining==682,"context separators changed the track length");
    let sparse=kwrok::context_track(kwrok::ContextUsage {parts:[0,1,0,0,0,0,9999],total:10000,limit:10000,..},180);
    require(sparse.widths[1]==4 && sparse.widths[6]==175 && sparse.remaining==0,
        "zero categories consumed space at capacity");
    let collapsed=kwrok::context_track(preview,0);
    require(collapsed.remaining==0 && collapsed.gap==0,"collapsed context track overflow");
    for w in collapsed.widths { require(w==0,"collapsed track retained a segment"); }
    for limit in [0,100,16617,256000] {
        var usage=preview;
        usage.limit=limit;
        for width in [9,34,51,740] {
            let track=kwrok::context_track(usage,width);
            var length=track.remaining+track.gap*(if track.remaining>0 { 7 } else { 6 });
            for segment in track.widths {
                require(segment>0 && (width<34 || segment>=3.999),"narrow context category disappeared");
                length+=segment;
            }
            require(abs(length-width)<0.001 && (limit>usage.total || track.remaining==0),
                "context bar overflow or unused space at capacity");
        }
    }
}

fn message(app:kwrok::AppState&,sid:i64,turn:i64,text:const u8[:],status:const u8[:],user:bool=false) {
    app.messages.push(kwrok::ChatMsg {id:app.messages.len+1,session_id:sid,kar_turn:turn,
        kind:if user { kwrok::MsgKind.UserPrompt } else { kwrok::MsgKind.AssistantText },
        body:app.put_txt(text),timestamp:app.put_txt(status),..});
}

// Compare each category against Kar's local prompt/schema builders. No
// provider, CLI, Git process or external tool is started by this fixture.
fn test_context_usage() {
    test_context_track();
    let root=str("/private/tmp/kwork-context-usage-",getpid(),"-",time_ns());
    let folder=str(root,"/.kwrok");
    let file=str(folder,"/rules.md");
    require(stat_kind(root,false)==0 && make_dir(root) && chmod(root,448) && make_dir(folder),"usage sandbox");
    defer delete_dir(root);
    defer delete_dir(folder);
    require(write_file(file,"  Local rules only.\n"),"usage rules");
    defer delete_file(file);
    var app=kwrok::AppState {..};
    app.active_worktree_id=10;
    app.worktrees.push(kwrok::WorktreeInfo {id:10,path:app.put_txt(root),..});
    app.sessions.push(kwrok::SessionInfo {id:11,worktree_id:10,model:app.put_txt("custom-model"),..});
    app.customize_rules_always=false;
    app.agent_tools_enabled=false;
    let base=kwrok::context_usage(app,11);
    require(base.limit==0 && !base.external && base.total>0 && base.total==base.parts[0] &&
        kwrok::context_usage(app,77).total==0,"unknown capacity, empty context or invalid session");
    app.sessions[0].draft=app.put_txt("unsent");
    app.sessions[0].tokens_in=900000;
    app.sessions[0].tokens_out=100000;
    app.sessions[0].goal.token_budget=30000;
    message(app,11,0,"unsent local preview","now",true);
    message(app,22,1,"other chat","now",true);
    for status in ["error","streaming","stopped","step 3"] { message(app,11,1,"not included",status); }
    require(kwrok::context_usage(app,11).total==base.total,"draft, cumulative tokens, failed turn or another chat counted");
    message(app,11,1,"abcdefgh","now",true);
    message(app,11,1,"ijkl","completed");
    message(app,11,2,"mnop","now",true);
    require(kwrok::context_usage(app,11).parts[6]==4,"history must count only reserved provider messages");
    app.sessions[0].compacted_through_turn=1;
    app.sessions[0].compact_summary=app.put_txt("summary");
    app.sessions[0].goal.status=kwrok::GoalStatus.Active;
    app.sessions[0].goal.objective=app.put_txt("preserve local behavior");
    app.customize_rules_always=true;
    let compact=kwrok::context_usage(app,11);
    let history="\n\nCompacted Earlier Conversation Summary:\nsummarymnop";
    let rules="\n\nWorkspace Rules:\nLocal rules only.";
    require(compact.parts[6]==kwrok::estimate_tokens(history.len) && compact.parts[0]>base.parts[0] &&
        compact.parts[2]==kwrok::estimate_tokens(rules.len) && compact.limit==0,"summary, rules, objective or goal budget");
    require(write_file(file,"changed") && kwrok::context_usage(app,11).parts[2]<compact.parts[2],"refresh did not reread rules");
    var oversized:u8[>..]=[];
    oversized.resize(16385,'x');
    require(write_file(file,oversized) && kwrok::context_usage(app,11).parts[2]==0 &&
        write_file(file,"\xff") && kwrok::context_usage(app,11).parts[2]==0,"invalid or oversized rules were counted");
    app.skills.push(kwrok::SkillEntry {name:app.put_txt("useful"),desc:app.put_txt("helpful"),..});
    app.skills.push(kwrok::SkillEntry {name:app.put_txt("disabled"),enabled:false,..});
    app.mcp_tools.push(kwrok::McpToolInfo {server_name:app.put_txt("local"),name:app.put_txt("lookup"),..});
    let off=kwrok::context_usage(app,11);
    require(off.parts[1]==0 && off.parts[3]==0 && off.parts[4]==0,"disabled tools or skills counted");
    app.agent_tools_enabled=true;
    var skills:u8[>..]=[];
    kwrok::append_skills_prompt(app,skills);
    for backend in [0,1,2,3,4,5] {
        app.sessions[0].provider=kwrok::backend_to_provider(backend);
        app.sessions[0].planning=false;
        let size=app.arena_bytes.len;
        let normal=kwrok::context_usage(app,11);
        var total:i64=0;
        for value in normal.parts { total+=value; }
        require(normal.parts[1]>0 && normal.parts[3]==kwrok::estimate_tokens(skills.len) && normal.parts[4]>0 &&
            normal.parts[5]==0 && normal.total==total && !normal.external && app.arena_bytes.len==size,"tool split or snapshot mutation");
        app.sessions[0].planning=true;
        let plan=kwrok::context_usage(app,11);
        var restricted:u8[>..]=[];
        kwrok::append_agent_tools_schema(app,backend,true,restricted);
        require(plan.parts[1]==kwrok::estimate_tokens(restricted.len) && plan.parts[1]<normal.parts[1] &&
            plan.parts[0]>normal.parts[0] && plan.parts[4]==0,"read-only schema or MCP exclusion");
    }
    app.sessions[0].planning=false;
    app.attachments.push(kwrok::Attachment {token:1,sid:11,worktree:10,message:app.messages[app.messages.len-1].id,
        label:app.put_txt("input.txt"),ready:true,data:kwrok::attachment_bytes.alloc_copy("attachment sample"),..});
    app.streams.push(kwrok::LiveAiStream {backend:5,session_id:11,kar_turn:2,has_attachments:true,..});
    require(kwrok::context_usage(app,11).parts[6]>compact.parts[6],"current text attachment missing");
    app.streams.clear();
    require(kwrok::context_usage(app,11).parts[6]==compact.parts[6],"old attachment was counted again");
    kwrok::attachment_forget(app,0);
    app.agent_loops.push(kwrok::LiveAgentLoop {session_id:11,active:true,backend:5,..});
    app.agent_loop_steps.push(kwrok::AgentStepExchange {session_id:11,step:1,assistant_text:app.put_txt("checking"),..});
    app.agent_loop_calls.push(kwrok::AgentToolCall {session_id:11,step:1,name:app.put_txt("read_file"),result:app.put_txt("done"),..});
    require(kwrok::context_usage(app,11).parts[6]>compact.parts[6],"live tool exchange omitted");
    app.agent_loops.clear();
    for backend in [6,7] {
        app.sessions[0].provider=kwrok::backend_to_provider(backend);
        let idle=kwrok::context_usage(app,11);
        require(idle.external && idle.limit==0 && idle.total==0,"CLI history, rules and schemas are not resent");
        app.streams.push(kwrok::LiveAiStream {backend:backend,session_id:11,prompt_text:app.put_txt("sent"),..});
        let live=kwrok::context_usage(app,11);
        require(live.external && live.total==1 && live.parts[6]==1,"only the current CLI input is known");
        app.streams.clear();
    }
    kwrok::out_line("PASS context estimate, provider-specific tools, compacted history, rules and CLI ownership");
}
