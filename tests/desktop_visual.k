// Runs against a disposable, already launched KgameReview bundle only.
// Usage: desktop_visual /path/to/agent-desktop w-123 /path/to/artifacts
// Uses AXPress, AXValue and per-window captures without moving the pointer.
import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import json;
import kgame from "..";
import desktop_suite;

// Only a failed lookup before AXPress can be retried. A post-action read
// failure (including delivered_unverified) is never evidence of non-delivery.
fn stale_click_lookup(raw:const u8[:]) -> bool {
    var nodes:json::Node[>..]=[]; var decoded:u8[>..]=[];
    let root,err=json::parse(raw,nodes,decoded);
    if err.len>0 || kgame::kar_json_field(root,"command")!="click" { return false; }
    let success,known=json::as_bool(json::member(root,"ok"));
    let failure=json::member(root,"error");
    if !known || success || kgame::kar_json_field(failure,"code")!="STALE_REF" { return false; }
    for i in nodes.len {
        let node .= nodes[i];
        if json::member(node,"after_action") || json::member(node,"delivery") || json::member(node,"disposition") { return false; }
    }
    let recovery=json::member(failure,"recovery");
    let retry,has_retry=json::as_bool(json::member(recovery,"retryable"));
    if has_retry && !retry { return false; }
    let message=kgame::kar_json_field(failure,"message");
    if message=="Accessibility surface read failed for AXRole" ||
       message=="Accessibility surface read failed for AXSubrole" {
        // This lookup error has no recovery object in agent-desktop 2.7.
        let details=json::member(failure,"details");
        let code,has_code=json::as_i64(json::member(details,"ax_error"));
        let complete,has_complete=json::as_bool(json::member(details,"complete"));
        return has_code && code== -25202 && has_complete && !complete &&
            kgame::kar_json_field(details,"kind")=="surface_read" &&
            message==str("Accessibility surface read failed for ",kgame::kar_json_field(details,"attribute")) &&
            kgame::kar_json_field(details,"process_state")=="running";
    }
    has_retry && retry && (kgame::str_starts_with(message,"Element not found:") ||
        message=="Element became invalid while reading live state")
}

fn run(cmd:const u8[:][:],allow_stale:bool=false) -> u8[>..] {
    var output:u8[>..]=[];
    var err:u8[>..]=[];
    for attempt in 0..3 {
        output.clear();
        err.clear();
        if kgame::run_cmd_sync(cmd,".",output,err,15000)==0 && kgame::str_contains_ci(output,"\"ok\":true") {
            return output;
        }
        if allow_stale && cmd[1]=="click" && stale_click_lookup(output) { return str(""); }
        // Never replay a click with its original reference or a set-value.
        if cmd[1]=="click" || cmd[1]=="set-value" { break; }
        if attempt==0 && cmd[1]=="screenshot" && kgame::str_contains_ci(output,"\"code\":\"TIMEOUT\"") &&
           kgame::str_contains_ci(output,"screencapture: timed out") {
            sleep_ms(350);
            continue;
        }
        if (cmd[1]=="snapshot" || cmd[1]=="screenshot") && kgame::str_contains_ci(output,"\"code\":\"TIMEOUT\"") &&
           kgame::str_contains_ci(output,"held the ref store lock") && kgame::str_contains_ci(output,"\"retryable\":true") {
            sleep_ms(300);
            continue;
        }
        if !kgame::str_contains_ci(output,"POLICY_DENIED") && !kgame::str_contains_ci(output,"global_window_inventory_unstable") {
            break;
        }
        sleep_ms(200);
    }
    write_stdout(str(output[..min(output.len,350)],err,"\n"));
    abort("agent-desktop failed");
}
fn allows(node:json::Node?,action:const u8[:]) -> bool {
    let actions=json::member(node,"available_actions");
    guard actions else { return false; }
    var item=actions.first;
    while item {
        let val,ok=json::as_string(item);
        if ok && kgame::str_eq(val,action) { return true; }
        item .= item.next;
    }
    false
}
fn find_control(raw:const u8[:],name:const u8[:],click:bool) -> u8[>..] {
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(raw,nodes,decoded);
    if err.len>0 { return str(""); }
    let data=json::member(root,"data");
    if !kgame::str_eq(kgame::kar_json_field(data,"app"),"KgameReview") { abort("Unexpected application"); }
    for i in nodes.len {
        let node .= nodes[i];
        if !kgame::str_eq(kgame::kar_json_field(node,"name"),name) { continue; }
        if !click { return str("found"); }
        let ref=kgame::kar_json_field(node,"ref_id");
        if ref.len>0 && allows(node,if kgame::str_eq(name,"Search automations") || kgame::str_eq(name,"Automation name") || kgame::str_eq(name,"Automation prompt") || kgame::str_eq(name,"Automation time") || kgame::str_eq(name,"Model search") || kgame::str_eq(name,"Chat Composer") || kgame::str_eq(name,"Command Search") || kgame::str_eq(name,"Worktree Name") || kgame::str_eq(name,"Worktree Prompt") { "SetValue" } else { "Click" }) { return str(ref); }
    }
    str("")
}
fn model_controls(raw:const u8[:],step:i64) -> bool {
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let _,err=json::parse(raw,nodes,decoded);
    if err.len>0 { return false; }
    var rows=0;
    var edits=0;
    for i in nodes.len {
        let node .= nodes[i];
        if kgame::kar_json_field(node,"ref_id").len==0 || !allows(node,"Click") { continue; }
        let name=kgame::kar_json_field(node,"name");
        if kgame::str_starts_with(name,"Model: ") { rows++; }
        if kgame::str_starts_with(name,"Edit model: ") { edits++; }
    }
    if find_control(raw,"Auto",false).len>0 { return false; }
    if step==51 || step==59 || step==63 { return rows==0 && edits==0; }
    let saved=find_control(raw,"Model: Codex CLI · GPT-5.2 Codex",true).len>0;
    let custom=find_control(raw,"Model: Codex CLI · local-fixture",true).len>0;
    if step==50 || step==53 { return rows==1 && edits==1 && saved; }
    if step==58 { return rows==1 && edits==1 && custom; }
    // The override belongs to the chat. The configured default remains
    // available both in the unfiltered list and in a provider search.
    if !saved || custom!=(step>=57) || rows!=(if custom { 2 } else { 1 }) { return false; }
    if step==64 { return edits==1; }
    edits==0 &&
        find_control(raw,"Configure Providers",false).len==0 && find_control(raw,"Close models",false).len==0 &&
        find_control(raw,"Clear model search",false).len==0
}
fn observed(raw:const u8[:],name:const u8[:],step:i64) -> bool {
    if find_control(raw,name,false).len==0 { return false; }
    if (step==45 || step==46) && find_control(raw,"Toast Notification",false).len>0 { return false; }
    if step==50 || step==51 || step==53 || step==55 || step==58 || step==59 || step==63 || step==64 || step==66 {
        if !flow_value(raw,"Model search",model_query(step)) { return false; }
    }
    if (step==4 || (step>=49 && step<=53) || (step>=57 && step<=60) || (step>=62 && step<=64)) && !model_controls(raw,step) { return false; }
    if step==56 { return (find_control(raw,"local-fixture",false).len>0 || kgame::str_contains_ci(raw,"local-fixture")) && find_control(raw,"Model Menu",false).len==0; }
    // The catalog and defaults occupy the initial viewport. The provider
    // configuration form below them is mounted on scroll.
    if step==5 {
        return flow_value(raw,"Settings: AI Providers","1") &&
            find_control(raw,"Default models",false).len>0 &&
            find_control(raw,"Available model catalog",false).len>0 &&
            flow_value(raw,"Toggle model: Codex CLI GPT-5.2 Codex","1") &&
            find_control(raw,"Save Config",true).len>0;
    }
    if step==63 || step==64 { return find_control(raw,"More models",true).len>0 && find_control(raw,"Fewer models",false).len==0; }
    if step==66 { return find_control(raw,"Apply model",true).len==0 && find_control(raw,"Apply model",false).len>0; }
    if step==67 { return find_control(raw,"Apply model",true).len>0; }
    if step==61 || step==69 { return find_control(raw,"Model Menu",false).len==0; }
    // The launcher button also exists on other tabs. Check the terminal itself.
    if step==32 { return find_control(raw,"zsh",false).len>0 && find_control(raw,"显示终端列表",true).len>0; }
    if step==50 { return find_control(raw,"Edit model: Anthropic",false).len==0; }
    if step==51 || step==59 { return find_control(raw,"Edit model: Codex CLI",false).len==0; }
    if step==37 { return find_control(raw,"Hide Apps",false).len==0; }
    if step==40 { return find_control(raw,"Create Project Dialog",false).len==0 && find_control(raw,"Project workspace picker",false).len==0; }
    if step==47 { return find_control(raw,"Automations",false).len==0; }
    if step==3 { return find_control(raw,"Permission Menu",false).len==0; }
    if step==14 { return find_control(raw,"Command Search",false).len==0; }
    if step==23 { return find_control(raw,"Diff Note",false).len==0; }
    if step==18 || step==19 || step==20 || step==25 || step==26 {
        let mode=if step==18 || step==25 { "滑动" } else { name };
        var nodes:json::Node[>..]=[];
        var decoded:u8[>..]=[];
        let root,err=json::parse(raw,nodes,decoded);
        if err.len>0 { return false; }
        for i in nodes.len {
            let node .= nodes[i];
            if kgame::str_eq(kgame::kar_json_field(node,"name"),mode) &&
               kgame::str_eq(kgame::kar_json_field(node,"value"),"1") { return true; }
        }
        return false;
    }
    true
}
// The root menu and the file picker reuse the search editor. Acquire a
// fresh reference after every transition and restrict actions to this window.
fn visual_window(raw:const u8[:],win:const u8[:]) -> bool {
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(raw,nodes,decoded);
    if err.len>0 { return false; }
    let data=json::member(root,"data");
    let complete,ok=json::as_bool(json::member(data,"complete"));
    return ok && complete && kgame::str_eq(kgame::kar_json_field(data,"app"),"KgameReview") &&
        kgame::str_eq(kgame::kar_json_field(json::member(data,"window"),"id"),win);
}
fn visual_ready(tool:const u8[:],win:const u8[:],name:const u8[:],action:bool) -> u8[>..] {
    for attempt in 0..14 {
        if attempt>0 { sleep_ms(160); }
        let raw=run([tool,"snapshot","--window-id",win,"--app","KgameReview"]);
        if visual_window(raw,win) && find_control(raw,name,action).len>0 { return raw; }
    }
    write_stdout(str("Missing control ",name," in ",win,"\n"));
    abort("Expected a complete fixture window");
}
fn composer_item_snapshot(tool:const u8[:],win:const u8[:],item:const u8[:],query:const u8[:]) -> u8[>..] {
    var menu=visual_ready(tool,win,"Composer menu",false);
    if find_control(menu,item,true).len>0 { return menu; }
    // At very short heights the menu fits only its first few rows.
    let search=find_control(menu,"Command Search",true);
    if search.len==0 { abort("Missing composer action search"); }
    set_field_once(tool,search,query);
    let filtered=visual_ready(tool,win,item,true);
    if !flow_value(filtered,"Command Search",query) { abort("Wrong composer filter"); }
    menu.clear(); menu.append(filtered);
    menu
}
fn permission_entry(tool:const u8[:],win:const u8[:],raw:u8[>..]&) {
    let ref=find_control(raw,"Composer actions",true);
    if ref.len==0 || !visual_window(raw,win) { abort("Missing composer actions"); }
    let _=run([tool,"click",ref]);
    let menu=composer_item_snapshot(tool,win,"Permission Mode","permission");
    raw.clear(); raw.append(menu);
}
fn model_query(step:i64) -> const u8[:] {
    if step==66 { return "invalid id"; }
    if step==63 { return "Auto"; }
    if step==50 || step==53 || step==64 { return "codex"; }
    if step==55 || step==58 { return "local-fixture"; }
    "no-matching-model-xyz"
}
fn set_field_once(tool:const u8[:],ref:const u8[:],value:const u8[:]) {
    // Never retry a delivered text change. Verify the exact value on readback.
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    let status=kgame::run_cmd_sync([tool,"set-value",ref,value],".",out,err,15000);
    var nodes:json::Node[>..]=[]; var decoded:u8[>..]=[];
    let root,parse_error=json::parse(out,nodes,decoded);
    let ok,known=json::as_bool(json::member(root,"ok"));
    if parse_error.len>0 || !known || kgame::kar_json_field(root,"command")!="set-value" { abort("Invalid fixture text result"); }
    if ok && status==0 { return; }
    let failure=json::member(root,"error");
    let after=json::member(json::member(failure,"details"),"after_action");
    if ok || kgame::kar_json_field(failure,"code")!="ACTION_FAILED" ||
       kgame::kar_json_field(after,"action")!="set-value" ||
       kgame::kar_json_field(json::member(after,"disposition"),"delivery")!="delivered_unverified" {
        abort("Failed to enter fixture text");
    }
}
// Exercise the composer and local permissions without contacting a provider.
// Only send after verifying both the literal local command and the test window.
fn verify_approval(tool:const u8[:],win:const u8[:],dir:const u8[:]) {
    let actions=["Chat Composer","Send Message","Permission Mode","Permission: Ask before edits",
        "Chat Composer","Send Message","Skip"];
    let expect=["Chat Composer","仅规划模式已拦截命令","Permission: Ask before edits","Chat Composer",
        "Chat Composer","Approve & Run","已拒绝执行"];
    var raw=run([tool,"snapshot","--window-id",win,"--app","KgameReview"]);
    if find_control(raw,"Project: Studio",false).len==0 || find_control(raw,"仅规划",false).len==0 ||
       find_control(raw,"local-fixture",false).len==0 { abort("Unexpected test window"); }
    for i in actions.len {
        let key=str(dir,"/",81+i);
        if i==2 { permission_entry(tool,win,raw); }
        let ref=find_control(raw,actions[i],true);
        if ref.len==0 { abort("Missing approval control"); }
        if i==0 || i==4 {
            set_field_once(tool,ref,"/git status -sb");
        } else {
            if i==1 || i==5 {
                var nodes:json::Node[>..]=[];
                var decoded:u8[>..]=[];
                let root,err=json::parse(raw,nodes,decoded);
                var local=false;
                for j in nodes.len {
                    let node .= nodes[j];
                    if kgame::str_eq(kgame::kar_json_field(node,"name"),"Chat Composer") &&
                       kgame::str_eq(kgame::kar_json_field(node,"value"),"/git status -sb") { local=true; }
                }
                if err.len>0 || !local { abort("Expected local status command"); }
            }
            let _=run([tool,"click",ref]);
        }
        sleep_ms(540);
        let fresh=run([tool,"snapshot","--window-id",win,"--app","KgameReview"]);
        raw.clear(); raw.append(fresh);
        let _=write_file(str(key,".json"),raw);
        let _=run([tool,"screenshot","--window-id",win,"--app","KgameReview",str(key,".png")]);
        if i==6 && (find_control(raw,"Approve & Run",true).len>0 || find_control(raw,"Toast Notification",false).len>0) {
            abort("Rejected command left a live button or covered the composer");
        }
        if !visual_window(raw,win) || ((i==0 || i==4) && !flow_value(raw,"Chat Composer","/git status -sb")) ||
           find_control(raw,expect[i],false).len==0 || find_control(raw,"Tool: Bash git status -sb",false).len>0 {
            abort("Wrong command permission state");
        }
        write_stdout(str("PASS ",i," ",actions[i]," -> ",expect[i],"\n"));
    }
}
// Run only inside a dedicated local fixture. Git references are validated
// again outside the window by the test runner before removing the folder.
fn worktree_step(tool:const u8[:],win:const u8[:],dir:const u8[:],idx:i64,
                 name:const u8[:],expect:const u8[:],value:const u8[:]="") {
    // During a layout change macOS can briefly publish only the window buttons.
    // Wait for this window's fixture before looking up the action. Never replay creation.
    if name=="Select Project" {
        // Opening the dialog uses a shortcut. Wait for key focus and
        // the end of its entrance animation before taking the AX reference.
        let _=run([tool,"focus-window","--window-id",win,"--app","KgameReview","--headed"]);
        sleep_ms(450);
    }
    let initial=visual_ready(tool,win,"Project: TreeFixture",false);
    if name=="New worktree" {
        if find_control(initial,"New project",true).len==0 { abort("Expected project navigation"); }
        // This shortcut, unlike AXPress, requires keyboard focus on the fixture.
        let _=run([tool,"press","cmd+alt+n","--window-id",win,"--app","KgameReview","--headed"]);
    } else if name.len>0 {
        let ref=find_control(initial,name,true);
        if ref.len==0 { write_stdout(str("Missing control ",name,"\n")); abort("Unavailable worktree action"); }
        if value.len>0 { set_field_once(tool,ref,value); }
        else { let _=run([tool,"click",ref]); }
    }
    let key=str(dir,"/",idx);
    var raw:u8[>..]=[];
    for attempt in 0..10 {
        sleep_ms(200);
        let fresh=run([tool,"snapshot","--window-id",win,"--app","KgameReview"]);
        raw.clear(); raw.append(fresh);
        if visual_window(raw,win) && find_control(raw,expect,false).len>0 &&
           (value.len==0 || flow_value(raw,name,value)) { break; }
    }
    let _=write_file(str(key,".json"),raw);
    let _=run([tool,"screenshot","--window-id",win,"--app","KgameReview",str(key,".png")]);
    if !visual_window(raw,win) || (value.len>0 && !flow_value(raw,name,value)) ||
       find_control(raw,expect,false).len==0 { write_stdout(str("Missing ",expect,"\n")); abort("Wrong worktree state"); }
    if (idx==16 || idx==17) && find_control(raw,"Submit Create Worktree",true).len>0 { abort("Invalid form enabled"); }
    if idx==14 && !kgame::str_contains_ci(raw,"Draft only") { abort("Prompt not editable"); }
    if idx==15 && find_control(raw,"Worktree Prompt",false).len>0 { abort("Hidden prompt visible"); }
    if idx==19 && (find_control(raw,"Create Worktree Dialog",false).len>0 || find_control(raw,"Worktree Name",false).len>0) { abort("Create dialog stayed open"); }
    if idx==27 && find_control(raw,"Confirm removal",false).len>0 { abort("Cancel did not dismiss confirmation"); }
    if idx==30 && find_control(raw,"Submit Create Worktree",true).len>0 { abort("Non-git project enabled"); }
    if idx==34 && find_control(raw,"Submit Create Worktree",true).len>0 { abort("Checked-out branch enabled"); }
    if idx==11 || idx==38 || idx==39 {
        if find_control(raw,"Agent: Anthropic",false).len>0 || find_control(raw,"Agent: Codex CLI",false).len>0 ||
           find_control(raw,"Agent: Gemini",true).len==0 || !kgame::str_contains_ci(raw,"Gemini 2.5 Flash") ||
           (find_control(raw,"Agent: OpenAI",true).len>0)!=(idx!=39) { abort("Agent availability or filter failed"); }
    }
    if idx==20 && (kgame::str_contains_ci(raw,"#42") || kgame::str_contains_ci(raw,"Draft only")) { abort("Cancelled form leaked"); }
    if idx==24 && (find_control(raw,"Worktree Name",false).len>0 || find_control(raw,"Chat Composer",false).len==0) { abort("Missing new chat"); }
    var bytes:u8[>..]=[];
    if !read_file(str(key,".png"),bytes) || bytes.len<4096 { abort("Empty capture"); }
    write_stdout(str("PASS ",idx," ",name," -> ",expect,"\n"));
}
fn worktree_scenario(tool:const u8[:],win:const u8[:],dir:const u8[:]) {
    worktree_step(tool,win,dir,0,"New worktree","Worktree Name");
    worktree_step(tool,win,dir,1,"Select Project","Repository: TreeFixture");
    worktree_step(tool,win,dir,2,"Command Search","Repository: TreeFixture","treefix");
    worktree_step(tool,win,dir,3,"Repository: TreeFixture","Worktree Name");
    worktree_step(tool,win,dir,4,"Create From Branch","Browse local branches");
    worktree_step(tool,win,dir,5,"Browse local branches","Existing branch: review/source");
    worktree_step(tool,win,dir,6,"Existing branch: review/source","Choose existing branch");
    worktree_step(tool,win,dir,7,"Worktree Name","Branch from","feat/search-layout");
    worktree_step(tool,win,dir,8,"Branch from","Start from: review/source");
    worktree_step(tool,win,dir,9,"Command Search","Start from: review/source","source");
    worktree_step(tool,win,dir,10,"Start from: review/source","review/source");
    worktree_step(tool,win,dir,11,"Select Agent","Agent: OpenAI");
    worktree_step(tool,win,dir,12,"Agent: OpenAI","Toggle Advanced");
    worktree_step(tool,win,dir,13,"Toggle Advanced","Worktree Prompt");
    worktree_step(tool,win,dir,14,"Worktree Prompt","创建并发送","Draft only");
    worktree_step(tool,win,dir,15,"Toggle Advanced","创建工作树");
    worktree_step(tool,win,dir,16,"Create From Local PR","本地引用");
    worktree_step(tool,win,dir,17,"Worktree Name","请输入本地 PR 编号，如 #42","#oops");
    worktree_step(tool,win,dir,18,"Worktree Name","refs/pull/42/head","#42");
    worktree_step(tool,win,dir,19,"Close Modal","Chat Composer");
    worktree_step(tool,win,dir,20,"New worktree","Worktree Name");
    worktree_step(tool,win,dir,21,"Worktree Name","feat/search-layout","Search layout");
    worktree_step(tool,win,dir,22,"Branch from","Start from: review/source");
    worktree_step(tool,win,dir,23,"Start from: review/source","review/source");
    worktree_step(tool,win,dir,24,"Submit Create Worktree","Worktree: feat/search-layout");
    worktree_step(tool,win,dir,28,"New worktree","Select Project");
    worktree_step(tool,win,dir,29,"Select Project","Repository: SideProject");
    worktree_step(tool,win,dir,30,"Repository: SideProject","请选择 Git 仓库");
    worktree_step(tool,win,dir,31,"Select Project","Repository: TreeFixture");
    worktree_step(tool,win,dir,32,"Repository: TreeFixture","Select Agent");
    worktree_step(tool,win,dir,33,"Create From Branch","Browse local branches");
    worktree_step(tool,win,dir,34,"Worktree Name","分支已在其他工作树中使用","main");
    worktree_step(tool,win,dir,35,"Browse local branches","Existing branch: review/source");
    worktree_step(tool,win,dir,36,"Command Search","没有匹配结果","no-such-ref");
    worktree_step(tool,win,dir,37,"Back to worktree","Worktree Name");
    worktree_step(tool,win,dir,38,"Select Agent","Agent: OpenAI");
    worktree_step(tool,win,dir,39,"Command Search","Agent: Gemini","gemini");
    worktree_step(tool,win,dir,40,"Agent: Gemini","Worktree Name");
    worktree_step(tool,win,dir,41,"Close Modal","Chat Composer");
    worktree_step(tool,win,dir,42,"Worktree: TreeFixture","Chat Composer");
    worktree_step(tool,win,dir,43,"Back Worktree","Chat Composer");
    worktree_step(tool,win,dir,44,"Forward Worktree","Chat Composer");
    worktree_step(tool,win,dir,45,"Worktree: feat/search-layout","Chat Composer");
}

fn flow_value(raw:const u8[:],name:const u8[:],value:const u8[:]) -> bool {
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(raw,nodes,decoded);
    if err.len>0 { return false; }
    for i in nodes.len {
        let n .= nodes[i];
        if kgame::str_eq(kgame::kar_json_field(n,"name"),name) && kgame::str_eq(kgame::kar_json_field(n,"value"),value) { return true; }
    }
    false
}
fn flow_observed(raw:const u8[:],idx:i64,expect:const u8[:],name:const u8[:],value:const u8[:]) -> bool {
    if find_control(raw,expect,false).len==0 { return false; }
    if value.len>0 && !flow_value(raw,name,value) { return false; }
    if idx==8 || idx==47 {
        return flow_value(raw,"Automation name","") && flow_value(raw,"Automation settings","1") &&
            flow_value(raw,"模型任务","1") && flow_value(raw,"Enable schedule","0") &&
            find_control(raw,"Automation prompt",true).len>0 && find_control(raw,"Add automation trigger",true).len>0 &&
            find_control(raw,"Automation time",false).len==0;
    }
    if idx==77 {
        if find_control(raw,"Automation choices",false).len==0 { return false; }
        for cadence in ["每小时","每天","工作日","每周"] {
            if find_control(raw,cadence,true).len==0 { return false; }
        }
        return true;
    }
    if idx==11 {
        return flow_value(raw,name,"1") && find_control(raw,"Automation choices",false).len==0 &&
            find_control(raw,"Automation time",true).len>0 && flow_value(raw,"Enable schedule","0");
    }
    if idx==78 || idx==83 {
        return flow_value(raw,name,"1") && find_control(raw,"Run details 1",false).len==0 &&
            find_control(raw,"Run details 2",false).len==0;
    }
    if idx==79 || idx==81 {
        return flow_value(raw,name,"1") && flow_value(raw,"Automation name",if idx==79 { "每日巡检" } else { "变更巡检" }) &&
            find_control(raw,"Run details 2",false).len==0;
    }
    if idx==80 {
        return flow_value(raw,name,"1") && find_control(raw,"Run details 1",true).len>0 &&
            find_control(raw,"Run details 2",true).len>0 && !kgame::str_contains_ci(raw,"notes.txt");
    }
    if idx==82 { return flow_value(raw,name,"1") && find_control(raw,"Automation prompt",false).len==0; }
    if idx==50 || idx==115 || idx==117 {
        let menu=if idx==50 { "Automation choices" } else { "Environment Picker Menu" };
        return find_control(raw,menu,false).len>0 && find_control(raw,expect,true).len>0;
    }
    if idx==114 || idx==116 || idx==118 {
        return flow_value(raw,"Chat Composer","读代码\n检查测试") && find_control(raw,"Model Menu",false).len==0 &&
            find_control(raw,"Permission Menu",false).len==0 && find_control(raw,"Environment Picker Menu",false).len==0 &&
            find_control(raw,"Plan draft",false).len==0 && (find_control(raw,"仅规划",false).len>0)==(idx!=118);
    }
    if idx==100 || idx==105 {
        return find_control(raw,"Multitask",true).len==0 && find_control(raw,"Multitask draft",true).len>0;
    }
    if idx==102 || idx==110 {
        return find_control(raw,"读代码",false).len>0 && find_control(raw,"检查测试",false).len>0 &&
            find_control(raw,"Chat Composer",false).len==0 && find_control(raw,"Start tasks",false).len>0 &&
            (idx!=110 || find_control(raw,"Start tasks",true).len==0);
    }
    if idx==103 || idx==104 || idx==106 || idx==111 || idx==112 {
        return flow_value(raw,"Chat Composer","读代码\n检查测试") && find_control(raw,"Start tasks",false).len==0 &&
            (idx==103 || idx==111 || find_control(raw,"Remove multitask mode",false).len==0);
    }
    if idx==57 || idx==59 || idx==60 { return flow_value(raw,name,"1"); }
    if idx==33 { return flow_value(raw,"Enable schedule","1"); }
    if idx==31 || idx==12 || idx==15 || idx==13 || idx==19 || idx==23 { return flow_value(raw,name,"1"); }
    if idx==26 || idx==37 || idx==43 || idx==84 { return kgame::str_contains_ci(raw,"notes.txt"); }
    if idx==27 { return !kgame::str_contains_ci(raw,"notes.txt"); }
    if idx==24 || idx==28 || idx==29 || idx==34 || idx==35 || idx==42 {
        return find_control(raw,"Automation choices",false).len==0 &&
            kgame::str_contains_ci(raw,if idx==28 || idx==34 { "09:37  ·  已启用" } else { "09:37  ·  已暂停" });
    }
    if idx==52 || idx==54 || idx==22 || idx==14 { return find_control(raw,"Automation choices",false).len==0; }
    return true;
}
fn flow_step(tool:const u8[:],win:const u8[:],dir:const u8[:],idx:i64,
                 name:const u8[:],expect:const u8[:],value:const u8[:]="") {
    let key=str(dir,"/",idx);
    let menu_trigger=name=="Run environment" || name=="Schedule day" || name=="Add automation trigger";
    var initial=visual_ready(tool,win,if menu_trigger { name } else { "Project: FlowFixture" },menu_trigger);
    if find_control(initial,"Project: FlowFixture",false).len==0 { abort("Expected disposable FlowFixture"); }
    if name.len>0 {
        if idx==107 { permission_entry(tool,win,initial); }
        if idx==49 || idx==57 {
            let menu=if idx==49 { "Explore automations" } else { "Filter automations" };
            let _=run([tool,"click",find_control(initial,menu,true)]);
            let opened=visual_ready(tool,win,name,true);
            initial.clear(); initial.append(opened);
        }
        let ref=find_control(initial,name,true);
        if ref.len==0 { write_stdout(str("Missing control ",name,"\n")); abort("Unavailable automation action"); }
        // Keep one delivery. flow_observed verifies the exact field value
        // after accessibility catches up, even on delivered_unverified.
        if value.len>0 { set_field_once(tool,ref,value); }
        else if menu_trigger { fixture_control_click(tool,win,initial,name,ref,str(key,".click")); }
        else { let _=run([tool,"click",ref]); }
    }
    var raw:u8[>..]=[];
    for attempt in 0..10 {
        sleep_ms(200);
        let fresh=run([tool,"snapshot","--window-id",win,"--app","KgameReview"]);
        raw.clear(); raw.append(fresh);
        if visual_window(raw,win) && flow_observed(raw,idx,expect,name,value) { break; }
    }
    if !write_file(str(key,".json"),raw) { abort("Could not save flow AX state"); }
    let _=run([tool,"screenshot","--window-id",win,"--app","KgameReview",str(key,".png")]);
    if !visual_window(raw,win) || !flow_observed(raw,idx,expect,name,value) || stat_size(str(key,".png"),false)<4096 {
        abort(str("Unexpected flow state ",idx," ",name," -> ",expect));
    }
    if (idx==26 || idx==37 || idx==43) && !kgame::str_contains_ci(raw,"notes.txt") { abort("Missing Git result"); }
    if idx==62 && !flow_value(raw,"Automation name","游戏启动测试") { abort("Incorrect smoke test template"); }
    if idx==64 && !flow_value(raw,"Automation name","玩法回归测试") { abort("Incorrect gameplay regression template"); }
    if idx==66 && !flow_value(raw,"Automation name","复现游戏 Bug") { abort("Incorrect bug reproduction template"); }
    if idx==66 && !kgame::str_contains_ci(raw,"请勿修改文件") { abort("Missing template prompt"); }
    if idx==46 && find_control(raw,"Automation actions: 变更巡检",false).len>0 { abort("Deleted item still visible"); }
    if (idx==14 || idx==22 || idx==52) && find_control(raw,"Automation choices",false).len>0 { abort("Menu did not close"); }
    if idx==23 && find_control(raw,"Automation prompt",false).len>0 { abort("Hidden prompt still visible"); }
    write_stdout(str("PASS ",idx," ",name," -> ",expect,"\n"));
}
fn automation_scenario(tool:const u8[:],win:const u8[:],dir:const u8[:],restart:bool) {
    if restart {
        flow_step(tool,win,dir,42,"Automations","Automation actions: 变更巡检");
        flow_step(tool,win,dir,43,"Run details 2","Run details 2");
        flow_step(tool,win,dir,76,"Automation actions: 变更巡检","Resume: 变更巡检");
        flow_step(tool,win,dir,44,"Edit: 变更巡检","Delete automation");
        flow_step(tool,win,dir,45,"Delete automation","Confirm deletion");
        flow_step(tool,win,dir,46,"Confirm deletion","New automation");
        flow_step(tool,win,dir,47,"New automation","Automation name");
        // Deleted schedules retain their global runs, but a new draft owns none.
        flow_step(tool,win,dir,83,"Automation run history","暂无运行记录");
        flow_step(tool,win,dir,48,"Cancel automation","Run details 2");
        let _=run([tool,"move-window","--window-id",win,"--app","KgameReview","--x","40","--y","40"]);
        let _=run([tool,"resize-window","--window-id",win,"--app","KgameReview","--width","1806","--height","1188"]);
        sleep_ms(800);
        flow_step(tool,win,dir,61,"","Template: Game smoke test");
        flow_step(tool,win,dir,62,"Template: Game smoke test","Automation name");
        flow_step(tool,win,dir,63,"Cancel automation","Template: Gameplay regression");
        flow_step(tool,win,dir,64,"Template: Gameplay regression","Schedule day");
        flow_step(tool,win,dir,65,"Cancel automation","Template: Reproduce a bug");
        flow_step(tool,win,dir,66,"Template: Reproduce a bug","Automation prompt");
        flow_step(tool,win,dir,67,"Cancel automation","New automation");
        flow_step(tool,win,dir,49,"Run Automation: /help","Chat Composer");
        return;
    }
        flow_step(tool,win,dir,0,"","Chat Composer");
        flow_step(tool,win,dir,1,"Show Apps","Launch Changes");
        flow_step(tool,win,dir,4,"Launch Changes","Line 2");
        flow_step(tool,win,dir,7,"Automations","New automation");
        flow_step(tool,win,dir,8,"New automation","Automation name");
        flow_step(tool,win,dir,9,"Save automation","请输入简短的名称");
        flow_step(tool,win,dir,10,"Automation name","Add automation trigger","每日巡检");
        flow_step(tool,win,dir,78,"Automation run history","暂无运行记录");
        flow_step(tool,win,dir,79,"Automation settings","Add automation trigger");
        flow_step(tool,win,dir,77,"Add automation trigger","每小时");
        flow_step(tool,win,dir,11,"每小时","每小时按分钟运行");
        flow_step(tool,win,dir,12,"工作日","本地时间");
        flow_step(tool,win,dir,13,"每周","Schedule day");
        flow_step(tool,win,dir,50,"Schedule day","Schedule: 周二");
        flow_step(tool,win,dir,14,"Schedule: 周二","周二");
        flow_step(tool,win,dir,15,"每天","本地时间");
        flow_step(tool,win,dir,16,"Automation time","Save automation","25:79");
        flow_step(tool,win,dir,17,"Save automation","请输入 00:00 至 23:59 之间的时间");
        flow_step(tool,win,dir,18,"Automation time","Save automation","09:37");
        // Keep the narrow scheduling checks above. The task-type selector
        // below tools is outside the accessible viewport at 540 points.
        let _=run([tool,"move-window","--window-id",win,"--app","KgameReview","--x","40","--y","40"]);
        let _=run([tool,"resize-window","--window-id",win,"--app","KgameReview","--width","980","--height","1160"]);
        sleep_ms(600);
        flow_step(tool,win,dir,82,"Git 状态","Enable schedule");
        flow_step(tool,win,dir,19,"模型任务","Automation prompt");
        flow_step(tool,win,dir,20,"Automation prompt","Automation model","/sh test");
        flow_step(tool,win,dir,21,"Save automation","请输入任务描述，不能以 / 开头");
        flow_step(tool,win,dir,51,"Automation model","Automation choices");
        flow_step(tool,win,dir,52,"Close automation choices","Automation prompt");
        flow_step(tool,win,dir,53,"Automation model","Automation choices");
        flow_step(tool,win,dir,54,"Provider: OpenAI","Automation prompt");
        flow_step(tool,win,dir,68,"Automation model","Provider: Anthropic");
        flow_step(tool,win,dir,22,"Provider: Anthropic","Automation prompt");
        flow_step(tool,win,dir,23,"Git 状态","Enable schedule");
        flow_step(tool,win,dir,24,"Save automation","Automation actions: 每日巡检");
        flow_step(tool,win,dir,55,"Search automations","没有匹配的自动化","no-match-abc");
        flow_step(tool,win,dir,56,"Clear automation search","Automation actions: 每日巡检");
        flow_step(tool,win,dir,57,"Enabled automations","没有匹配的自动化");
        flow_step(tool,win,dir,58,"Reset automation filters","Automation actions: 每日巡检");
        flow_step(tool,win,dir,59,"Paused automations","Automation actions: 每日巡检");
        flow_step(tool,win,dir,60,"All automations","Automation actions: 每日巡检");
        flow_step(tool,win,dir,69,"Automation actions: 每日巡检","Run: 每日巡检");
        flow_step(tool,win,dir,25,"Run: 每日巡检","已完成");
        flow_step(tool,win,dir,26,"Run details 1","Run details 1");
        flow_step(tool,win,dir,27,"Run details 1","Run details 1");
        flow_step(tool,win,dir,70,"Automation actions: 每日巡检","Resume: 每日巡检");
        flow_step(tool,win,dir,28,"Resume: 每日巡检","Automation actions: 每日巡检");
        flow_step(tool,win,dir,71,"Automation actions: 每日巡检","Pause: 每日巡检");
        flow_step(tool,win,dir,29,"Pause: 每日巡检","Automation actions: 每日巡检");
        flow_step(tool,win,dir,72,"Automation actions: 每日巡检","Resume: 每日巡检");
        flow_step(tool,win,dir,30,"Edit: 每日巡检","Delete automation");
        flow_step(tool,win,dir,31,"变更摘要","Enable schedule");
        flow_step(tool,win,dir,32,"Automation name","Save automation","变更巡检");
        flow_step(tool,win,dir,33,"Enable schedule","Save automation");
        flow_step(tool,win,dir,34,"Save automation","Automation actions: 变更巡检");
        flow_step(tool,win,dir,73,"Automation actions: 变更巡检","Pause: 变更巡检");
        flow_step(tool,win,dir,35,"Pause: 变更巡检","Automation actions: 变更巡检");
        flow_step(tool,win,dir,74,"Automation actions: 变更巡检","Resume: 变更巡检");
        flow_step(tool,win,dir,36,"Run: 变更巡检","Run details 2");
        flow_step(tool,win,dir,37,"Run details 2","Run details 2");
        flow_step(tool,win,dir,75,"Automation actions: 变更巡检","Edit: 变更巡检");
        flow_step(tool,win,dir,38,"Edit: 变更巡检","Delete automation");
        flow_step(tool,win,dir,80,"Automation run history","Run details 2");
        flow_step(tool,win,dir,84,"Run details 2","Run details 2");
        flow_step(tool,win,dir,81,"Automation settings","Delete automation");
        flow_step(tool,win,dir,39,"Delete automation","Confirm deletion");
        flow_step(tool,win,dir,40,"Cancel deletion","Save automation");
        flow_step(tool,win,dir,41,"Cancel automation","New automation");
}

// Keep this offline even when the developer machine has configured providers.
// Review tasks and inspect the per-line preview, never start jobs from this test.
fn multitask_scenario(tool:const u8[:],win:const u8[:],dir:const u8[:]) {
    // Focus the verified fixture window before rapid menu transitions on macOS.
    let _=run([tool,"focus-window","--window-id",win,"--app","KgameReview","--headed"]);
    sleep_ms(400);
    flow_step(tool,win,dir,100,"Multitask","Remove multitask mode");
    flow_step(tool,win,dir,101,"Chat Composer","Review tasks","读代码\n检查测试");
    flow_step(tool,win,dir,102,"Review tasks","Edit tasks");
    flow_step(tool,win,dir,103,"Edit tasks","Remove multitask mode");
    flow_step(tool,win,dir,104,"Remove multitask mode","Multitask");
    flow_step(tool,win,dir,105,"Multitask","Remove multitask mode");
    flow_step(tool,win,dir,106,"Remove multitask mode","Multitask");
    flow_step(tool,win,dir,107,"Permission Mode","Permission: Plan only");
    flow_step(tool,win,dir,108,"Permission: Plan only","仅规划");
    flow_step(tool,win,dir,109,"Multitask","Review tasks");
    flow_step(tool,win,dir,110,"Review tasks","Edit tasks");
    flow_step(tool,win,dir,111,"Edit tasks","Remove multitask mode");
    flow_step(tool,win,dir,112,"Remove multitask mode","Multitask");
    flow_step(tool,win,dir,113,"Select Model","Model Menu");
    flow_step(tool,win,dir,114,"Dismiss Popover","Chat Composer");
    flow_step(tool,win,dir,115,"Run environment","This Mac permissions");
    flow_step(tool,win,dir,119,"This Mac permissions","Env Permission Plan");
    flow_step(tool,win,dir,116,"Dismiss Popover","仅规划");
    flow_step(tool,win,dir,117,"Run environment","This Mac permissions");
    flow_step(tool,win,dir,120,"This Mac permissions","Env Permission Ask");
    flow_step(tool,win,dir,118,"Env Permission Ask","规划新想法");
}
// This path is intentionally offline. The voice button opens the disclosure
// panel only. The call, dictation, playback and send controls are never invoked.
fn first_installed_voice(raw:const u8[:]) -> u8[>..] {
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(raw,nodes,decoded);
    if err.len>0 { abort("Invalid installed voice list"); }
    for i in nodes.len {
        let node .= nodes[i];
        let label=kgame::kar_json_field(node,"name");
        if !kgame::str_starts_with(label,"Voice ") || !kgame::str_contains_ci(label," · ") || !allows(node,"Click") { continue; }
        // The default entry is 74200000. Require an installed voice row,
        // not a language selector, a preview control or a matching text label.
        let id=kgame::kar_json_field(json::member(node,"native_id"),"value");
        for j in 1..kgame::VOICE_PAGE_SIZE+1 {
            if kgame::str_eq(id,str("kgpui-",74200000+j)) { return str(label); }
        }
    }
    abort("No selectable installed voice in the fixture");
}
// The disclosure panel stays disconnected throughout. Validate full menu
// transitions so an old AX snapshot cannot satisfy a later selection.
fn voice_menu_expected(raw:const u8[:],idx:i64,voice:const u8[:],toggle:const u8[:]) -> bool {
    if find_control(raw,"Microphone level",false).len>0 || find_control(raw,"Send Message",true).len>0 { return false; }
    if idx==252 || idx==253 {
        let result=if idx==252 { toggle } else if kgame::str_eq(toggle,"1") { "0" } else { "1" };
        return flow_value(raw,"Use Command Enter to submit",result);
    }
    if !flow_value(raw,"Chat Composer","") { return false; }
    let panel=idx>=234 && idx<=248;
    let popup=idx>=235 && idx<=247;
    if (find_control(raw,"Voice Chat Panel",false).len>0)!=panel ||
       (find_control(raw,"Start Voice Chat",false).len>0)!=panel ||
       (find_control(raw,"Voice Settings Menu",false).len>0)!=popup { return false; }
    if !panel {
        if idx==250 { return find_control(raw,"Composer menu",false).len>0; }
        if idx==251 { return find_control(raw,"Chat Settings",true).len>0; }
        return find_control(raw,"Voice Chat",true).len>0 && find_control(raw,"Composer menu",false).len==0;
    }
    if find_control(raw,"End Voice Chat",true).len==0 { return false; }
    if !popup { return find_control(raw,"Close voice settings",false).len==0; }
    if find_control(raw,"Close voice settings",true).len==0 { return false; }
    let voices=idx==236 || idx==238;
    let rates=idx==240 || idx==242;
    let languages=idx==244 || idx==246;
    let nested=voices || rates || languages;
    if (find_control(raw,"Voice menu back",true).len>0)!=nested ||
       (find_control(raw,"Voice system default",true).len>0)!=voices ||
       (find_control(raw,"Voice speed 0.75×",true).len>0)!=rates ||
       (find_control(raw,"Voice language 中文",true).len>0)!=languages { return false; }
    if nested {
        if find_control(raw,"Next speech rate",false).len>0 { return false; }
        if rates {
            return find_control(raw,"Voice speed 1.2×",true).len>0 &&
                find_control(raw,"Voice speed 1.5×",true).len>0;
        }
        if languages {
            return find_control(raw,"Voice language Interface",true).len>0 &&
                find_control(raw,"Voice language English",true).len>0;
        }
        return true;
    }
    if find_control(raw,"Next voice",true).len==0 || find_control(raw,"Next speech rate",true).len==0 ||
       find_control(raw,"Next voice language",true).len==0 { return false; }
    if voice.len<=6 || (find_control(raw,voice[6..],false).len>0)!=(idx<239) { return false; }
    if find_control(raw,if idx<241 { "1.5×" } else { "0.75×" },false).len==0 { return false; }
    if idx==245 { return find_control(raw,"中文",false).len>0; }
    if idx==247 { return find_control(raw,"跟随界面",false).len>0 || find_control(raw,"Interface",false).len>0; }
    find_control(raw,"English",false).len>0
}
fn composer_expected(raw:const u8[:],idx:i64,name:const u8[:],expect:const u8[:],value:const u8[:],
                     draft:const u8[:],voice:const u8[:],toggle:const u8[:]) -> bool {
    if find_control(raw,expect,false).len==0 { return false; }
    if value.len>0 && !flow_value(raw,name,value) { return false; }
    if idx>=233 { return voice_menu_expected(raw,idx,voice,toggle); }
    if idx>=201 && idx<=205 {
        if find_control(raw,"Start Voice Chat",false).len==0 || find_control(raw,"End Voice Chat",true).len==0 ||
           find_control(raw,"Microphone level",false).len>0 { return false; }
        if (find_control(raw,"Voice Settings Menu",false).len>0)!=(idx==202) { return false; }
        if (find_control(raw,"Close Voice Transcript",true).len>0)!=(idx==204) { return false; }
    }
    if idx==202 { return find_control(raw,"Close voice settings",true).len>0 && find_control(raw,"Next voice language",false).len>0; }
    if idx==206 { return find_control(raw,"Voice Chat Panel",false).len==0 && find_control(raw,"Start Voice Chat",false).len==0; }
    if idx==208 || idx==216 || idx==227 || idx==230 {
        if find_control(raw,"Clear composer search",true).len==0 || find_control(raw,"Plan Mode",false).len>0 ||
           find_control(raw,expect,true).len==0 { return false; }
    }
    if idx==209 { return flow_value(raw,"Command Search","") && find_control(raw,"Clear composer search",true).len==0; }
    if idx==210 { return find_control(raw,"Composer menu",false).len==0 && find_control(raw,"Permission Menu",false).len>0; }
    if idx==211 { return find_control(raw,"Permission Menu",false).len==0; }
    if idx==213 { return find_control(raw,"Command Palette Dialog",false).len>0 && find_control(raw,"Composer menu",false).len==0; }
    if idx==214 { return find_control(raw,"Command Search",false).len==0 && find_control(raw,"Close Palette",false).len==0; }
    if idx==217 { return flow_value(raw,"Settings: Chat","1") && find_control(raw,"Chat voice settings",true).len>0; }
    if idx==218 || idx==219 { return flow_value(raw,name,"1"); }
    if idx==220 { return find_control(raw,"Installed voices",false).len>0 && find_control(raw,"Voice Default",false).len>0; }
    if idx==221 || idx==231 {
        if voice.len<=6 || find_control(raw,"Installed voices",false).len>0 ||
           find_control(raw,voice[6..],false).len==0 { return false; }
        if idx==231 && (!flow_value(raw,"Speech rate 1.5×","1") || !flow_value(raw,"Voice language English","1")) { return false; }
    }
    if idx==222 && !flow_value(raw,"Use Command Enter to submit",toggle) { return false; }
    if idx==223 && find_control(raw,"Back to App",false).len>0 { return false; }
    if idx==228 && find_control(raw,"Composer menu",false).len>0 { return false; }
    if idx>=225 && idx!=231 && !flow_value(raw,"Chat Composer",draft) { return false; }
    if idx==224 || idx==225 || idx==228 || idx==232 {
        return find_control(raw,"Voice Chat",true).len==0 && find_control(raw,"Send Message",false).len>0;
    }
    true
}
// Re-resolve local view controls only. A fresh snapshot must retain the
// exact window, fixture, name, role, native identifier and control state.
fn fixture_control_id(raw:const u8[:],name:const u8[:],ref:const u8[:]) -> u8[>..] {
    var nodes:json::Node[>..]=[]; var decoded:u8[>..]=[];
    let _,err=json::parse(raw,nodes,decoded);
    if err.len>0 || ref.len==0 { return str(""); }
    var id:u8[>..]=[];
    for i in nodes.len {
        let node .= nodes[i];
        if kgame::kar_json_field(node,"name")!=name || !allows(node,"Click") { continue; }
        if id.len>0 || kgame::kar_json_field(node,"ref_id")!=ref { return str(""); }
        let role=kgame::kar_json_field(node,"role");
        let native=json::member(node,"native_id");
        let ax_id=kgame::kar_json_field(native,"value");
        if role.len==0 || kgame::kar_json_field(native,"kind")!="ax_identifier" ||
           !kgame::str_starts_with(ax_id,"kgpui-") { return str(""); }
        id.append(str(role,"/",ax_id,"/",kgame::kar_json_field(node,"value")));
    }
    id
}
// Keep the AXPress receipt separate from the post-action snapshot. A delivered
// press can be unverified even when the menu opens on the following frame.
fn fixture_press(tool:const u8[:],ref:const u8[:],receipt:const u8[:]) -> bool {
    let result=run([tool,"click",ref],true);
    if result.len==0 { return false; }
    if receipt.len>0 && !write_file(receipt,result) { abort("Could not save AXPress receipt"); }
    true
}
fn fixture_control_click(tool:const u8[:],win:const u8[:],raw:const u8[:],name:const u8[:],ref:const u8[:],
                         receipt:const u8[:]="") {
    let context=if name=="Choose model" { "Project: Studio" }
        else if find_control(raw,"Settings Navigation",false).len>0 { "Settings Navigation" } else { "Project: FlowFixture" };
    if !visual_window(raw,win) || find_control(raw,context,false).len==0 || ref.len==0 ||
       name=="Send Message" || name=="Start tasks" || name=="Approve & Run" { abort("Unexpected fixture control"); }
    let id=fixture_control_id(raw,name,ref);
    if id.len==0 { abort("Expected a unique clickable fixture control"); }
    let opening=if name=="Composer actions" { "Composer menu" } else if name=="Run environment" { "Environment Picker Menu" }
        else if name=="Schedule day" || name=="Add automation trigger" { "Automation choices" } else { "" };
    if opening.len>0 && find_control(raw,opening,false).len>0 { abort("Fixture menu is already open"); }
    if fixture_press(tool,ref,receipt) { return; }
    let voice=find_control(raw,"Voice Settings Menu",false).len>0;
    var last_ref=str(ref);
    for _ in 0..2 {
        sleep_ms(160);
        let fresh=visual_ready(tool,win,name,true);
        let next=find_control(fresh,name,true);
        if next==ref || next==last_ref || find_control(fresh,context,false).len==0 ||
           (opening.len>0 && find_control(fresh,opening,false).len>0) ||
           voice!=(find_control(fresh,"Voice Settings Menu",false).len>0) ||
           fixture_control_id(fresh,name,next)!=id {
            abort("Control changed while refreshing a stale reference");
        }
        if fixture_press(tool,next,receipt) { return; }
        last_ref.clear(); last_ref.append(next);
    }
    abort("Could not resolve the fixture control");
}
fn composer_scenario(tool:const u8[:],win:const u8[:],dir:const u8[:]) {
    var raw=visual_ready(tool,win,"Project: FlowFixture",false);
    if find_control(raw,"Voice Chat",true).len==0 || find_control(raw,"Start Voice Chat",false).len>0 ||
       find_control(raw,"Chat Composer",true).len==0 || !flow_value(raw,"Chat Composer","") ||
       find_control(raw,"Composer actions",true).len==0 { abort("Need a fresh empty FlowFixture chat"); }
    let steps=[
        "","Voice Chat","Voice Settings","Close voice settings","Voice Transcript","Close Voice Transcript","End Voice Chat",
        "Composer actions","Command Search","Clear composer search","Permission Mode","Permission: Ask before edits",
        "Composer actions","Attach project file","Close Palette","Composer actions","Command Search","Chat Settings",
        "Voice language English","Speech rate 1.5×","Choose installed voice","",
        "Use Command Enter to submit","Back to App","Chat Composer","Chat Composer",
        "Composer actions","Command Search","Dismiss composer actions",
        "Composer actions","Command Search","Chat Settings","Back to App",
        "Chat Composer","Voice Chat","Voice Settings","Next voice","Voice menu back",
        "Next voice","Voice system default","Next speech rate","Voice speed 0.75×",
        "Next speech rate","Voice menu back","Next voice language","Voice language 中文",
        "Next voice language","Voice language Interface","Close voice settings","End Voice Chat",
        "Composer actions","Command Search","Chat Settings","Use Command Enter to submit","Back to App"
    ];
    let expected=[
        "Chat Composer","Voice Settings","Voice Settings Menu","Voice Transcript","Close Voice Transcript","End Voice Chat","Voice Chat",
        "Command Search","Permission Mode","Plan Mode","Permission: Ask before edits","Chat Composer",
        "Command Search","Close Palette","Chat Composer","Command Search","Chat Settings","Use Command Enter to submit",
        "Voice language English","Speech rate 1.5×","Installed voices","Choose installed voice",
        "Use Command Enter to submit","Chat Composer","Send Message","Send Message",
        "Command Search","Permission Mode","Chat Composer",
        "Command Search","Chat Settings","Choose installed voice","Chat Composer",
        "Voice Chat","Voice Settings","Voice Settings Menu","Voice system default","Next voice",
        "Voice system default","Next voice","Voice speed 0.75×","Next speech rate",
        "Voice menu back","Next speech rate","Voice language 中文","Next voice language",
        "Voice language Interface","Next voice language","End Voice Chat","Voice Chat",
        "Command Search","Chat Settings","Use Command Enter to submit","Use Command Enter to submit","Chat Composer"
    ];
    if steps.len!=expected.len { abort("Mismatched composer scenario"); }
    // Setting the value leaves the caret at the end. The last numbered line
    // should be visible after the editor reaches its height limit.
    var draft:u8[>..]=[];
    for line in 1..37 {
        if line>1 { draft.append("\n"); }
        draft.append(str("第 ",line," 行　检查工作树中的变更，保留这份中文草稿。"));
    }
    var voice:u8[>..]=[];
    var toggle:const u8[:]="1";
    for j in steps.len {
        let idx=200+j;
        if idx==221 { voice.append(first_installed_voice(raw)); }
        let name:const u8[:]=if idx==221 { voice[..] } else { steps[j] };
        let expect=expected[j];
        let value:const u8[:]=if idx==208 || idx==227 { "permission" } else if idx==216 || idx==230 || idx==251 { "settings" }
            else if idx==224 { "第一行，检查输入框。\n第二行，保留草稿。" } else if idx==225 { draft[..] } else { "" };
        if idx==218 {
            fixture_control_click(tool,win,raw,"Chat voice settings",find_control(raw,"Chat voice settings",true));
            let vpage=visual_ready(tool,win,"Voice language English",true);
            raw.clear(); raw.append(vpage);
        }
        if idx==222 {
            fixture_control_click(tool,win,raw,"Settings: Agents",find_control(raw,"Settings: Agents",true));
            let apage=visual_ready(tool,win,"Use Command Enter to submit",true);
            raw.clear(); raw.append(apage);
        }
        if idx==254 {
            fixture_control_click(tool,win,raw,"Chat voice settings",find_control(raw,"Chat voice settings",true));
            let vpage=visual_ready(tool,win,"Speech rate 0.75×",true);
            if !flow_value(vpage,"Speech rate 0.75×","1") || !flow_value(vpage,"Voice language Follow interface language","1") ||
               (find_control(vpage,"默认音色",false).len==0 && find_control(vpage,"Default voice",false).len==0) {
                abort("Voice settings did not persist to Voice page");
            }
            raw.clear(); raw.append(vpage);
        }
        if idx==222 && flow_value(raw,name,"1") { toggle="0"; }
        if name.len>0 {
            if idx==210 || idx==213 {
                let menu=composer_item_snapshot(tool,win,name,if idx==210 { "permission" } else { "project file" });
                raw.clear(); raw.append(menu);
            }
            if !visual_window(raw,win) || kgame::str_eq(name,"Start Voice Chat") || kgame::str_eq(name,"Dictate") ||
               kgame::str_eq(name,"Send Message") { abort("Unexpected composer target"); }
            let ref=find_control(raw,name,true);
            if ref.len==0 { write_stdout(str("Missing ",idx," ",name,"\n")); abort("Missing composer control"); }
            if idx==233 && !flow_value(raw,"Chat Composer",draft) { abort("Refusing to clear an unexpected draft"); }
            if idx==231 {
                fixture_control_click(tool,win,raw,name,ref);
                let apage=visual_ready(tool,win,"Chat voice settings",true);
                fixture_control_click(tool,win,apage,"Chat voice settings",find_control(apage,"Chat voice settings",true));
            } else if value.len>0 || idx==233 { set_field_once(tool,ref,value); }
            else { fixture_control_click(tool,win,raw,name,ref); }
        }
        let key=str(dir,"/",idx);
        var ok=false;
        for attempt in 0..14 {
            sleep_ms(if attempt==0 { 350 } else { 180 });
            let fresh=run([tool,"snapshot","--window-id",win,"--app","KgameReview"]);
            raw.clear(); raw.append(fresh);
            if !visual_window(raw,win) { continue; }
            if composer_expected(raw,idx,name,expect,value,draft,voice,toggle) { ok=true; break; }
        }
        if !write_file(str(key,".json"),raw) { abort("Could not save composer AX state"); }
        let _=run([tool,"screenshot","--window-id",win,"--app","KgameReview",str(key,".png")]);
        if !ok || stat_size(str(key,".png"),false)<4096 {
            write_stdout(str("Failed ",idx," ",name," -> ",expect,"\n"));
            abort("Unexpected composer state");
        }
        write_stdout(str("PASS ",idx," ",name," -> ",expect,"\n"));
    }
}
// Run in a newly launched FlowFixture window at the requested test size.
// Only the fixture's indexed files and named AX controls are ever selected.
fn attachment_expected(raw:const u8[:],idx:i64,expect:const u8[:],draft:const u8[:]) -> bool {
    if find_control(raw,expect,false).len==0 { return false; }
    let preview=idx==305 || (idx>=312 && idx<=318) || idx==323;
    if (find_control(raw,"Attachment preview",false).len>0)!=preview { return false; }
    if preview {
        let image=idx>=312 && idx<=318 && idx!=317;
        if find_control(raw,"Close attachment preview",true).len==0 ||
           find_control(raw,"Remove from preview",true).len==0 ||
           (find_control(raw,"Zoom in",true).len>0)!=image { return false; }
        if image {
            let zoom=if idx==313 || idx==315 { "Zoom: 125%" } else { "Zoom: 100%" };
            if find_control(raw,zoom,false).len==0 { return false; }
        }
        if idx>=312 && idx<=318 {
            if image && find_control(raw,"Previous attachment",true).len==0 { return false; }
            if !image && find_control(raw,"Next attachment",true).len==0 { return false; }
        }
        return true;
    }
    if idx==301 || idx==308 || idx==330 {
        return find_control(raw,"Command Search",true).len>0 && flow_value(raw,"Command Search","") &&
            find_control(raw,"Dismiss composer actions",true).len>0;
    }
    let palette=idx==302 || idx==303 || idx==309 || idx==310 || idx==331 || idx==332;
    if (find_control(raw,"Command Palette Dialog",false).len>0)!=palette { return false; }
    if palette {
        let query=if idx==303 { "notes.txt" } else if idx==310 || idx==332 { "dashboard.png" } else { "" };
        return flow_value(raw,"Command Search",query) && find_control(raw,"Close Palette",true).len>0 &&
            (query.len==0 || find_control(raw,expect,true).len>0);
    }
    let notes=idx>=304 && idx<=323 && idx!=320;
    let image=idx>=311 && idx<=321 && idx!=320;
    if (find_control(raw,"Preview attachment: notes.txt",true).len>0)!=notes ||
       (find_control(raw,"Remove attachment: notes.txt",true).len>0)!=notes ||
       (find_control(raw,"Preview attachment: dashboard.png",true).len>0)!=image ||
       (find_control(raw,"Remove attachment: dashboard.png",true).len>0)!=image { return false; }
    if idx==320 && find_control(raw,"Session: FlowFixture session",true).len==0 { return false; }
    let mention=idx==325 || idx==327;
    if (find_control(raw,"Mentions",false).len>0)!=mention || (mention && find_control(raw,"notes.txt",true).len==0) { return false; }
    let text=if idx==325 { "@not" } else if idx==326 { "@notes.txt " }
        else if idx==327 { "查看 @not" } else if idx==328 { "查看 @notes.txt " }
        else if idx>=307 && idx<=324 && idx!=320 { draft } else { "" };
    if !flow_value(raw,"Chat Composer",text) { return false; }
    let ready=text.len>0 || notes || image;
    if !mention && (find_control(raw,"Send Message",true).len>0)!=ready { return false; }
    if !ready && find_control(raw,"Voice Chat",true).len==0 { return false; }
    true
}
fn attachment_scenario(tool:const u8[:],win:const u8[:],dir:const u8[:]) {
    var raw=visual_ready(tool,win,"Project: FlowFixture",false);
    if !flow_value(raw,"Chat Composer","") ||
       find_control(raw,"Composer actions",true).len==0 || find_control(raw,"Voice Chat",true).len==0 ||
       find_control(raw,"Send Message",true).len>0 { abort("Need a new empty FlowFixture attachment window"); }
    let steps=[
        "","Composer actions","Attach project file","Command Search","notes.txt  .",
        "Preview attachment: notes.txt","Close attachment preview","Chat Composer","Composer actions","Attach project file",
        "Command Search","dashboard.png  .","Preview attachment: dashboard.png","Zoom in","Fit to window",
        "Zoom in","Zoom out","Previous attachment","Next attachment","Close attachment preview",
        "New chat","Session: FlowFixture session","Remove attachment: dashboard.png","Preview attachment: notes.txt","Remove from preview",
        "Chat Composer","notes.txt","Chat Composer","notes.txt","Chat Composer",
        "Composer actions","Attach project file","Command Search","Close Palette"
    ];
    let expected=[
        "Chat Composer","Composer menu","Command Palette Dialog","notes.txt  .","Preview attachment: notes.txt",
        "Attachment preview","Remove attachment: notes.txt","Send Message","Composer menu","Command Palette Dialog",
        "dashboard.png  .","Preview attachment: dashboard.png","Zoom in","Fit to window","Zoom in",
        "Zoom out","Previous attachment","Next attachment","Zoom in","Remove attachment: dashboard.png",
        "Voice Chat","Preview attachment: notes.txt","Preview attachment: notes.txt","Remove from preview","Send Message",
        "Mentions","Send Message","Mentions","Send Message","Voice Chat",
        "Composer menu","Command Palette Dialog","dashboard.png  .","Voice Chat"
    ];
    if steps.len!=expected.len || steps.len!=34 { abort("Mismatched attachment scenario"); }
    let draft="保留短稿，核对附件。";
    for j in steps.len {
        let idx=300+j;
        let key=str(dir,"/",idx);
        let name=if idx==320 && find_control(raw,"New chat",true).len==0 { "New session" } else { steps[j] };
        let expect=expected[j];
        if name.len>0 {
            if name=="Composer actions" {
                // Clearing a mention can republish the editor during capture.
                let before=visual_ready(tool,win,name,true);
                if !attachment_expected(before,idx-1,expected[j-1],draft) { abort("Attachment state changed before opening the menu"); }
                raw.clear(); raw.append(before);
            } else if kgame::str_eq(name,"Attach project file") {
                let menu=composer_item_snapshot(tool,win,name,"project file");
                raw.clear(); raw.append(menu);
            }
            if !visual_window(raw,win) || kgame::str_eq(name,"Send Message") || kgame::str_eq(name,"Browse Mac") ||
               kgame::str_eq(name,"Dictate") || kgame::str_eq(name,"Start Voice Chat") { abort("Unexpected attachment target"); }
            let ref=find_control(raw,name,true);
            if ref.len==0 { write_stdout(str("Missing ",idx," ",name,"\n")); abort("Missing attachment control"); }
            if kgame::str_eq(name,"Command Search") {
                if find_control(raw,"Command Palette Dialog",false).len==0 { abort("Expected fixture file picker"); }
                set_field_once(tool,ref,if idx==303 { "notes.txt" } else { "dashboard.png" });
            } else if kgame::str_eq(name,"Chat Composer") {
                let prior=if idx==325 { draft } else if idx==327 { "@notes.txt " } else if idx==329 { "查看 @notes.txt " } else { "" };
                if !flow_value(raw,name,prior) { abort("Unexpected attachment draft"); }
                let value=if idx==307 { draft } else if idx==325 { "@not" } else if idx==327 { "查看 @not" } else { "" };
                set_field_once(tool,ref,value);
            } else if name=="Composer actions" { fixture_control_click(tool,win,raw,name,ref,str(key,".click")); }
            else { let _=run([tool,"click",ref]); }
        }
        var ok=false;
        for attempt in 0..14 {
            sleep_ms(if attempt==0 { 200 } else { 180 });
            let fresh=run([tool,"snapshot","--window-id",win,"--app","KgameReview"]);
            raw.clear(); raw.append(fresh);
            if visual_window(raw,win) && attachment_expected(raw,idx,expect,draft) { ok=true; break; }
        }
        if !write_file(str(key,".json"),raw) { abort("Could not save attachment AX state"); }
        let _=run([tool,"screenshot","--window-id",win,"--app","KgameReview",str(key,".png")]);
        if !ok || stat_size(str(key,".png"),false)<4096 {
            write_stdout(str("Failed ",idx," ",name," -> ",expect,"\n"));
            abort("Unexpected attachment state");
        }
        write_stdout(str("PASS ",idx," ",name," -> ",expect,"\n"));
    }
}
// A postcondition must belong to a fresh snapshot of this exact window.
// Save the AX tree that satisfied the assertion together with its pixels.
fn desktop_step(tool:const u8[:],win:const u8[:],dir:const u8[:],idx:i64,
                name:const u8[:],expect:const u8[:],input:const u8[:]="",absent:const u8[:]="") {
    let key=str(dir,"/",idx);
    if file_exists(str(key,".json")) || file_exists(str(key,".png")) {
        abort(str("Duplicate desktop checkpoint ",idx," in ",dir));
    }
    let opening=name=="Composer actions" || name=="Run environment";
    if opening {
        // The editor can retain AX focus while the window loses key focus.
        // Let pending focus events settle before resolving the menu trigger.
        let _=run([tool,"focus-window","--window-id",win,"--app","KgameReview","--headed"]);
        sleep_ms(400);
    }
    let before=visual_ready(tool,win,if name=="" { "Project: FlowFixture" } else { name },name!="");
    if find_control(before,"Project: FlowFixture",false).len==0 { abort("Wrong fixture project"); }
    if name=="Send Message" || name=="Start tasks" {
        var config:u8[>..]=[];
        if !read_file("home/.kwrok/providers.json",config) || !kgame::str_contains_ci(config,"\"endpoint_1\":\"http://127.0.0.1:") ||
           !kgame::str_contains_ci(config,"\"active_model\":\"kgame-offline-e2e\"") || !kgame::str_contains_ci(before,"kgame-offline-e2e") {
            abort("Not the isolated loopback model");
        }
        if name=="Send Message" && !flow_value(before,"Chat Composer",if idx==503 { "fixture-plan" } else { "fixture-follow-up" }) {
            abort("Unrecognized fixture prompt");
        }
        if name=="Start tasks" && (!flow_value(before,"Isolate each task","1") ||
            find_control(before,"fixture-alpha",false).len==0 || find_control(before,"fixture-beta",false).len==0) {
            abort("Unexpected task preview");
        }
    }
    if name.len>0 {
        let ref=find_control(before,name,true);
        if input.len>0 { set_field_once(tool,ref,input); }
        // Replies and parallel task completions can republish the AX tree.
        // Allow refresh for folding and navigation only, never sending or launching.
        else if opening {
            fixture_control_click(tool,win,before,name,ref,str(key,".click"));
        } else if (idx==504 && name=="收起代码") || (idx==505 && name=="展开代码") ||
                (idx==514 && name=="Open task: fixture-alpha") || (idx==515 && name=="Session: fixture-beta") {
            fixture_control_click(tool,win,before,name,ref);
        } else { let _=run([tool,"click",ref]); }
    }
    var raw:u8[>..]=[];
    var ok=false;
    for attempt in 0..35 {
        sleep_ms(if attempt==0 { 180 } else { 140 });
        let next=run([tool,"snapshot","--window-id",win,"--app","KgameReview"]);
        raw.clear(); raw.append(next);
        if !visual_window(raw,win) || find_control(raw,expect,false).len==0 { continue; }
        if absent.len>0 && find_control(raw,absent,false).len>0 { continue; }
        if input.len>0 && !flow_value(raw,name,input) { continue; }
        if ((idx>=401 && idx<=420) || (idx>=430 && idx<=446)) && !flow_value(raw,"Chat Composer","保留草稿") { continue; }
        if idx==421 && !flow_value(raw,"Chat Composer","") { continue; }
        if idx==528 && !flow_value(raw,"Chat Composer","@notes.txt ") { continue; }
        if idx==511 && (!flow_value(raw,"Share current worktree","1") || !flow_value(raw,"Isolate each task","0")) { continue; }
        if idx==512 && !flow_value(raw,"Isolate each task","1") { continue; }
        if idx==513 && find_control(raw,"Open task: fixture-beta",true).len==0 { continue; }
        ok=true;
        break;
    }
    if !write_file(str(key,".json"),raw) { abort("Failed to save AX evidence"); }
    let _=run([tool,"screenshot","--window-id",win,"--app","KgameReview",str(key,".png")]);
    if !ok || stat_size(str(key,".png"),false)<4096 { abort(str("Unexpected desktop state ",idx," ",name," -> ",expect)); }
    write_stdout(str("PASS ",idx," ",name," -> ",expect,"\n"));
}

fn workspace_scenario(tool:const u8[:],win:const u8[:],dir:const u8[:],restart:bool) {
    if restart {
        desktop_step(tool,win,dir,421,"","Session: 设计复核","","Remove plan mode");
        desktop_step(tool,win,dir,422,"Chat options: 设计复核","Unpin chat");
        desktop_step(tool,win,dir,423,"Archive chat","Chat Composer","","Session: 设计复核");
        desktop_step(tool,win,dir,424,"Customize Sidebar","Sidebar Filter Archived");
        desktop_step(tool,win,dir,425,"Sidebar Filter Archived","Clear sidebar filters");
        desktop_step(tool,win,dir,429,"Dismiss Popover","Chat options: 设计复核","","Sidebar Filter Archived");
        desktop_step(tool,win,dir,426,"Chat options: 设计复核","Unarchive chat");
        desktop_step(tool,win,dir,427,"Unarchive chat","Clear chat filter","","Session: 设计复核");
        desktop_step(tool,win,dir,428,"Clear chat filter","Session: 设计复核","","Clear chat filter");
        return;
    }
    desktop_step(tool,win,dir,400,"","Choose workspace");
    // Own key focus before repeatedly opening and dismissing native menus.
    let _=run([tool,"focus-window","--window-id",win,"--app","KgameReview","--headed"]);
    sleep_ms(400);
    desktop_step(tool,win,dir,401,"Chat Composer","Send Message","保留草稿");
    desktop_step(tool,win,dir,402,"Choose workspace","Pick workspace: FlowFixture","","Picker Remote");
    desktop_step(tool,win,dir,403,"Command Search","Clear workspace search","no-match","Pick workspace: FlowFixture");
    desktop_step(tool,win,dir,404,"Clear workspace search","Pick workspace: FlowFixture");
    desktop_step(tool,win,dir,439,"Picker This Mac","Back to Project Picker");
    desktop_step(tool,win,dir,440,"Back to Project Picker","Pick workspace: FlowFixture");
    desktop_step(tool,win,dir,405,"Pick workspace: FlowFixture","Send Message","","Project Picker Menu");
    desktop_step(tool,win,dir,441,"Choose branch","Pick branch: main");
    desktop_step(tool,win,dir,442,"Command Search","Clear branch search","no-match","Pick branch: main");
    desktop_step(tool,win,dir,443,"Clear branch search","Pick branch: main");
    desktop_step(tool,win,dir,444,"Pick branch: main","Send Message","","Branch Picker Menu");
    desktop_step(tool,win,dir,406,"Run environment","This Mac permissions","","Cloud execution unavailable");
    desktop_step(tool,win,dir,446,"This Mac permissions","Env Permission Ask");
    desktop_step(tool,win,dir,407,"Env Permission Ask","Send Message","","Environment Picker Menu");
    desktop_step(tool,win,dir,408,"规划新想法","Remove plan mode","","规划新想法");
    desktop_step(tool,win,dir,447,"Plan draft","Remove plan mode","","Permission Menu");
    desktop_step(tool,win,dir,409,"Remove plan mode","规划新想法","","Plan draft");
    desktop_step(tool,win,dir,430,"Composer actions","Command Search");
    desktop_step(tool,win,dir,431,"Command Search","Ask Mode","ask mode","Debug Mode");
    desktop_step(tool,win,dir,432,"Ask Mode","Remove ask mode","","Composer menu");
    desktop_step(tool,win,dir,433,"Composer actions","Command Search");
    desktop_step(tool,win,dir,434,"Command Search","Debug Mode","debug","Ask Mode");
    desktop_step(tool,win,dir,435,"Debug Mode","Remove debug mode","","Remove ask mode");
    desktop_step(tool,win,dir,436,"Remove debug mode","Send Message","","Remove debug mode");
    desktop_step(tool,win,dir,410,"Chat options: FlowFixture session","Rename chat");
    desktop_step(tool,win,dir,411,"Rename chat","Save chat name");
    desktop_step(tool,win,dir,412,"Command Search","Save chat name","设计复核");
    desktop_step(tool,win,dir,413,"Save chat name","Session: 设计复核","","Rename chat panel");
    desktop_step(tool,win,dir,414,"Chat options: 设计复核","Pin chat");
    desktop_step(tool,win,dir,415,"Pin chat","Chat Composer","","Pin chat");
    desktop_step(tool,win,dir,416,"Account Menu","Account Open Settings");
    desktop_step(tool,win,dir,445,"Account Help","Account Open Shortcuts");
    desktop_step(tool,win,dir,417,"Dismiss Popover","Chat Composer","","Account Open Settings");
    desktop_step(tool,win,dir,418,"Account Menu","Account Sign in with GitHub");
    desktop_step(tool,win,dir,419,"Account Sign in with GitHub","GitHub Token");
    desktop_step(tool,win,dir,437,"Set up GitHub browser sign-in","GitHub OAuth Client ID","","GitHub Token");
    desktop_step(tool,win,dir,438,"Back to GitHub Login","GitHub Token","","GitHub OAuth Client ID");
    desktop_step(tool,win,dir,420,"Close GitHub Login","Chat Composer","","GitHub Token");
}

// Explicitly select the fixture in each chat so the pre-send endpoint,
// model and prompt checks still guard every request.
fn select_loopback_model(tool:const u8[:],win:const u8[:],dir:const u8[:],idx:i64) {
    let row="Model: OpenAI · kgame-offline-e2e";
    desktop_step(tool,win,dir,idx,"Select Model","Choose model");
    desktop_step(tool,win,dir,idx+1,"Choose model",row);
    desktop_step(tool,win,dir,idx+2,row,"kgame-offline-e2e","","Model Menu");
}

fn turns_scenario(tool:const u8[:],win:const u8[:],dir:const u8[:]) {
    desktop_step(tool,win,dir,500,"","Choose workspace");
    select_loopback_model(tool,win,dir,529);
    desktop_step(tool,win,dir,501,"规划新想法","Remove plan mode");
    desktop_step(tool,win,dir,502,"Chat Composer","Send Message","fixture-plan");
    desktop_step(tool,win,dir,503,"Send Message","Collapse plan","","Stop Streaming");
    desktop_step(tool,win,dir,536,"Collapse plan","Toggle plan","","Collapse plan");
    desktop_step(tool,win,dir,537,"Toggle plan","Collapse plan");
    desktop_step(tool,win,dir,538,"View plan","Back to canvases");
    desktop_step(tool,win,dir,539,"Hide Apps","Remove plan mode","","Back to canvases");
    desktop_step(tool,win,dir,506,"Remove plan mode","Chat Composer","","Remove plan mode");
    desktop_step(tool,win,dir,507,"Chat Composer","Send Message","fixture-follow-up");
    desktop_step(tool,win,dir,508,"Send Message","Offline follow-up complete","","Stop Streaming");
    desktop_step(tool,win,dir,504,"收起代码","展开代码");
    desktop_step(tool,win,dir,505,"展开代码","收起代码");
    desktop_step(tool,win,dir,524,"Choose branch","Pick branch: main");
    desktop_step(tool,win,dir,525,"Pick branch: main","Offline follow-up complete","","Branch Picker Menu");
    desktop_step(tool,win,dir,520,"Review Changes","Enter Full Screen","","Review changed files");
    desktop_step(tool,win,dir,535,"Enter Full Screen","Diff: notes.txt");
    desktop_step(tool,win,dir,521,"Diff: notes.txt","Line 2");
    desktop_step(tool,win,dir,522,"Review All Changes","Line 2","","在编辑器中打开");
    desktop_step(tool,win,dir,523,"Hide Apps","Offline follow-up complete","","Line 2");
    desktop_step(tool,win,dir,526,"Composer actions","Command Search");
    desktop_step(tool,win,dir,527,"Command Search","Mention file: notes.txt","notes.txt","Plan Mode");
    desktop_step(tool,win,dir,528,"Mention file: notes.txt","Send Message","","Composer menu");
    desktop_step(tool,win,dir,509,"New chat","Multitask");
    select_loopback_model(tool,win,dir,532);
    desktop_step(tool,win,dir,510,"Multitask","Remove multitask mode");
    desktop_step(tool,win,dir,516,"Chat Composer","Review tasks","fixture-alpha\nfixture-beta");
    desktop_step(tool,win,dir,517,"Review tasks","Start tasks");
    desktop_step(tool,win,dir,511,"Share current worktree","Start tasks");
    desktop_step(tool,win,dir,512,"Isolate each task","Start tasks");
    desktop_step(tool,win,dir,513,"Start tasks","Open task: fixture-alpha","","Start tasks");
    desktop_step(tool,win,dir,514,"Open task: fixture-alpha","Alpha result","","Stop Streaming");
    desktop_step(tool,win,dir,515,"Session: fixture-beta","Beta result","","Stop Streaming");
}
fn main() {
    let argv=args();
    if (argv.len==4 || argv.len==5) && argv[1]=="--suite" {
        desktop_suite::run(argv[2],argv[3],if argv.len==5 { argv[4] } else { "all" });
        return;
    }
    if (argv.len!=4 && argv.len!=5) || !kgame::str_starts_with(argv[2],"w-") { abort("Need CLI, window ID and artifact folder"); }
    let tool:const u8[:]=argv[1];
    let win:const u8[:]=argv[2];
    let dir=argv[3];
    if argv.len==5 {
        if argv[4]=="--workspace" || argv[4]=="--workspace-restart" { workspace_scenario(tool,win,dir,argv[4]=="--workspace-restart"); return; }
        if argv[4]=="--turns" { turns_scenario(tool,win,dir); return; }
        if kgame::str_eq(argv[4],"--attachments") { attachment_scenario(tool,win,dir); return; }
        if kgame::str_eq(argv[4],"--composer") { composer_scenario(tool,win,dir); return; }
        if kgame::str_eq(argv[4],"--multitask") { multitask_scenario(tool,win,dir); return; }
        if kgame::str_eq(argv[4],"--automations") { automation_scenario(tool,win,dir,false); return; }
        if kgame::str_eq(argv[4],"--automations-restart") { automation_scenario(tool,win,dir,true); return; }
        if kgame::str_eq(argv[4],"--worktree") { worktree_scenario(tool,win,dir); return; }
        if !kgame::str_eq(argv[4],"--check-approval") { abort("Unexpected option"); }
        verify_approval(tool,win,dir);
        return;
    }
    if kgame::str_eq(dir,"--check-restart") {
        let raw=run([tool,"snapshot","--window-id",win,"--app","KgameReview"]);
        if find_control(raw,"Project: Studio",false).len==0 || find_control(raw,"仅规划",false).len==0 ||
           find_control(raw,"local-fixture",false).len==0 { abort("Lost workspace, permission or model after restart"); }
        write_stdout("PASS workspace, plan mode and custom model after cold restart\n");
        return;
    }
    let steps=[
        "","规划新想法","Permission Mode","Permission: Plan only","Select Model",
        "More models","Back to App","Customize","Customize MCPs","Customize Rules",
        "Back to Chat","Automations","Back to Chat","Search","Close Palette",
        "Show Apps","Launch Changes","Review All Changes","滑动","叠加",
        "并排","Line 2","添加批注 · Line 2","Cancel Note","Diff: dashboard.png",
        "滑动","叠加","在编辑器中打开","File: app.k","Find in File",
        "File: dashboard.png","App Launcher","Launch Terminal","App Launcher","Launch Browser",
        "Enter Full Screen","Exit Full Screen","Hide Apps","New project","Project workspace",
        "Close project dialog","Account Open Settings","Settings: Editor & Terminal","Chat voice settings","Settings: Appearance",
        "Dark Theme","Back to App","Toggle Left Sidebar","Toggle Left Sidebar","Select Model",
        "Model search","Model search","Clear model search","Model search","Edit model: Codex CLI",
        "Model search","Apply model","Select Model","Model search","Model search",
        "Clear model search","Dismiss Popover","Select Model","Model search","Model search",
        "Edit model: Codex CLI","Model search","Use default model","Back to models","Dismiss Popover"
    ];
    let expect=[
        "Chat Composer","Remove plan mode","Permission: Plan only","仅规划","Model search",
        "Back to App","Chat Composer","Manage Plugins","Customize Rules","Back to Chat",
        "Chat Composer","Back to Chat","Chat Composer","Command Search","Chat Composer",
        "Launch Changes","Review All Changes","Line 2","滑动","叠加",
        "并排","Line 2","Diff Note","Line 2","叠加",
        "滑动","叠加","1220 × 795","Find in File","Close Find",
        "1220 × 795","Launch Terminal","App Launcher","Launch Browser","Enter Full Screen",
        "Exit Full Screen","Hide Apps","Show Apps","Create Project Dialog","Project workspace picker",
        "Chat Composer","Back to App","Open Terminal","Voice language English","Dark Theme",
        "Chinese UI","Chat Composer","Chat Composer","Automations","Model search",
        "Edit model: Codex CLI","Clear model search","Model: Codex CLI · GPT-5.2 Codex","Edit model: Codex CLI","Use default model",
        "Apply model","Chat Composer","Model: Codex CLI · local-fixture","Edit model: Codex CLI","Clear model search",
        "Model: Codex CLI · local-fixture","Chat Composer","Model search","More models","Edit model: Codex CLI",
        "Use default model","Use default model","Apply model","Model: Codex CLI · local-fixture","Chat Composer"
    ];
    var raw=run([tool,"snapshot","--window-id",win,"--app","KgameReview"]);
    if !kgame::str_contains_ci(raw,"Project: Studio") { abort("Expected isolated Studio fixture"); }
    var previous:u8[>..]=[];
    if steps.len!=expect.len { abort("Mismatched scenario"); }
    for i in steps.len {
        let step=steps[i];
        if step.len>0 {
            if i==2 {
                let plan=visual_ready(tool,win,"Remove plan mode",true);
                let _=run([tool,"click",find_control(plan,"Remove plan mode",true)]);
                let editor=visual_ready(tool,win,"规划新想法",true);
                raw.clear(); raw.append(editor);
                permission_entry(tool,win,raw);
            }
            if i==8 {
                let _=run([tool,"click",find_control(raw,"Manage Plugins",true)]);
                let managed=visual_ready(tool,win,"Customize MCPs",true);
                raw.clear(); raw.append(managed);
            }
            if i==5 {
                // The settings link is the last item in the scrollable list.
                set_field_once(tool,find_control(raw,"Model search",true),"codex");
                let filtered=visual_ready(tool,win,"Edit model: Codex CLI",true);
                if !flow_value(filtered,"Model search","codex") { abort("Model filter not applied"); }
                raw.clear(); raw.append(filtered);
            }
            // In a compact Apps pane the document and its list share a slot.
            // Exercise the list toggles before selecting a sibling file.
            if (i==24 || i==28 || i==30) && find_control(raw,step,true).len==0 {
                let switcher=if i==24 { "Toggle Changes List" } else { "Toggle Files Tree" };
                let current=visual_ready(tool,win,switcher,true);
                let _=run([tool,"click",find_control(current,switcher,true)]);
                let list=visual_ready(tool,win,step,true);
                raw.clear(); raw.append(list);
            }
            if i==40 {
                if find_control(raw,"Empty workspace",true).len==0 || find_control(raw,"Add repository",true).len==0 {
                    abort("Missing workspace actions");
                }
                let _=run([tool,"click",find_control(raw,"Empty workspace",true)]);
                let panel=visual_ready(tool,win,"Close project dialog",true);
                raw.clear(); raw.append(panel);
            }
            if i==41 {
                let _=run([tool,"click",find_control(raw,"Account Menu",true)]);
                let panel=visual_ready(tool,win,"Account Open Settings",true);
                raw.clear(); raw.append(panel);
            }
            if i==43 {
                let _=run([tool,"click",find_control(raw,"Settings: Chat",true)]);
                let panel=visual_ready(tool,win,"Chat voice settings",true);
                raw.clear(); raw.append(panel);
            }
            if i==62 {
                // Exercise model search after resizing the viewport.
                let _=run([tool,"resize-window","--window-id",win,"--app","KgameReview","--width","1130","--height","764"]);
                sleep_ms(360);
                let sized=run([tool,"snapshot","--window-id",win,"--app","KgameReview"]);
                raw.clear(); raw.append(sized);
            }
            // Re-read while notifications or window changes invalidate AX references.
            var ref:u8[>..]=[];
            for attempt in 0..15 {
                if attempt>0 || i>0 {
                    if attempt>0 { sleep_ms(140); }
                    let fresh=run([tool,"snapshot","--window-id",win,"--app","KgameReview"]);
                    raw.clear(); raw.append(fresh);
                }
                if !visual_window(raw,win) { continue; }
                ref.append(find_control(raw,step,true));
                if ref.len>0 { break; }
            }
            if ref.len==0 { write_stdout(str("Missing ",step,"\n")); abort("Control not available"); }
            if kgame::str_eq(step,"Model search") {
                set_field_once(tool,ref,model_query(i));
            } else {
                if step=="Select Model" {
                    if find_control(raw,"Project: Studio",false).len==0 ||
                       !kgame::str_starts_with(fixture_control_id(raw,step,ref),str("button/kgpui-",kgame::MODEL_BUTTON,"/")) {
                        abort("Unexpected model trigger");
                    }
                    let _=run([tool,"click",ref]);
                    // During the opening transition the first AX reference
                    // may point at the previous frame's submenu.
                    sleep_ms(200);
                    let primary=visual_ready(tool,win,"Choose model",true);
                    let submenu=find_control(primary,"Choose model",true);
                    if find_control(primary,"Model Menu",false).len==0 || find_control(primary,"Project: Studio",false).len==0 ||
                       !kgame::str_starts_with(fixture_control_id(primary,"Choose model",submenu),str("menuitem/kgpui-",72000000+kgame::MODEL_OPEN,"/")) {
                        abort("Unexpected model submenu");
                    }
                    // Pointer hover may have already opened the child automatically.
                    if find_control(primary,"Model search",true).len==0 {
                        fixture_control_click(tool,win,primary,"Choose model",submenu);
                    }
                } else { let _=run([tool,"click",ref]); }
            }
        }
        if i==16 {
            // Launching Changes schedules a Git refresh. Wait for the fixture
            // diff and its transition before resolving a new AX toggle target.
            let _=visual_ready(tool,win,"Line 2",false);
            sleep_ms(360);
            let changes=visual_ready(tool,win,"Toggle Changes List",true);
            if find_control(changes,"Review All Changes",true).len==0 {
                let _=run([tool,"click",find_control(changes,"Toggle Changes List",true)]);
            }
        }
        let key=str(dir,"/",i);
        for attempt in 0..10 {
            sleep_ms(if attempt==0 { 200 } else { 160 });
            let next=run([tool,"snapshot","--window-id",win,"--app","KgameReview"]);
            raw.clear(); raw.append(next);
            if visual_window(raw,win) && observed(raw,expect[i],i) { break; }
        }
        let _=write_file(str(key,".json"),raw);
        let _=run([tool,"screenshot","--window-id",win,"--app","KgameReview",str(key,".png")]);
        var screenshot:u8[>..]=[];
        if !read_file(str(key,".png"),screenshot) || screenshot.len<4096 || kgame::str_eq(previous,screenshot) {
            abort("No new visual result");
        }
        previous.clear(); previous.append(screenshot);
        if !visual_window(raw,win) || !observed(raw,expect[i],i) { write_stdout(str("Missing ",expect[i],"\n")); abort("Unexpected state"); }
        write_stdout(str("PASS ",i," ",step," -> ",expect[i],"\n"));
    }
}
