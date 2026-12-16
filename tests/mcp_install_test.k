import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kwrok from "..";

fn check(ok:bool,msg:const u8[:]) {
    if !ok { abort(msg); }
}

fn rendered_action(app:kwrok::AppState&,action:i64) -> bool {
    var els=kgpui::Elements {..};
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    let vp=kgpui::Rect {0,0,1120,900};
    check(els.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).flex_col().size_full());
        kwrok::build_customize_page(u,root,app,kwrok::dark_theme(),kwrok::compute_effective_layout(app));
        let _=u.measure_elements() { text,size => kgpui::Size {text.len*7,18} };
    },"render MCP panel");
    for target in tree.targets {
        if !target.enabled || els.element_action(tree,target.id)!=action { continue; }
        let b=target.bounds;
        let hit=tree.hit_target(kgpui::Point {b.x+b.w/2,b.y+b.h/2});
        return b.w>0 && b.h>=24 && els.element_action(tree,hit)==action;
    }
    false
}

fn finish_probe(app:kwrok::AppState&) {
    let deadline=clock_ns()+4000000000;
    while kwrok::mcp_probe.pid>=0 && clock_ns()<deadline {
        let _=kwrok::poll_mcp_probe(app,clock_ns()/1000000);
        sleep_ms(5);
    }
    check(kwrok::mcp_probe.index<0 && kwrok::mcp_probe.pid<0,"connection finished");
}

fn main() {
    var base:u8[>..]=[];
    check(temp_dir(base),"temporary root");
    let home=str(base,"/kwork-mcp-install-",getpid(),"-",time_ns());
    let dir=str(home,"/workspace");
    let folder=str(home,"/.kwrok");
    let path=str(folder,"/mcp.json");
    let marker=str(dir,"/invoked");
    var previous:u8[>..]=[];
    check(env("HOME",previous) && make_dir(home) && make_dir(dir) && setenv("HOME",home),"disposable profile");
    defer { let _=setenv("HOME",previous); }
    kwrok::init_editors();
    var app=kwrok::AppState {..};
    app.viewport_w=1120;
    app.viewport_h=900;
    app.active_worktree_id=1;
    app.worktrees.push(kwrok::WorktreeInfo {id:1,path:app.put_txt(dir),..});
    kwrok::select_integrations(app,1,true);
    check(kwrok::handle_action(app,kwrok::ACT_NAV_CUSTOMIZE,1) && kwrok::handle_action(app,kwrok::MCP_OPEN,2)
        && rendered_action(app,kwrok::MCP_PRESET) && rendered_action(app,kwrok::MCP_PASTE),"install and paste buttons");
    check(kwrok::handle_action(app,kwrok::MCP_PRESET,3) && rendered_action(app,kwrok::MCP_ACCEPT) &&
        kwrok::mcp_review.name=="exa" && stat_kind(path,false)==0 && kwrok::handle_action(app,kwrok::MCP_CANCEL,4)
        && !kwrok::handle_action(app,kwrok::MCP_ACCEPT,5) && stat_kind(path,false)==0,"review and cancel without writes");
    check(kwrok::handle_action(app,kwrok::MCP_PRESET,6) && kwrok::handle_action(app,kwrok::MCP_ACCEPT,7)
        && app.mcp_servers.len==1 && app.mcp_servers[0].managed.len>0 && !app.mcp_servers[0].connected
        && app.mcp_servers[0].last_error.len==0 && (stat_mode(path,false)&511)==384,"persist private unprobed preset");
    var cold=kwrok::AppState {..};
    kwrok::load_mcp_configs(cold,dir);
    check(cold.mcp_servers.len==1 && cold.txt(cold.mcp_servers[0].url)=="https://mcp.exa.ai/mcp"
        && cold.mcp_servers[0].managed.len>0 && !cold.mcp_servers[0].connected,"cold discovery");
    check(rendered_action(app,kwrok::MCP_REMOVE) && kwrok::handle_action(app,kwrok::MCP_REMOVE,8)
        && kwrok::handle_action(app,kwrok::MCP_ACCEPT,9) && app.mcp_servers.len==0,"remove unchanged preset");
    let prior="{\"keep\": 98765432109876543210987654321, \"mcpServers\":{\"legacy\":{\"command\":\"/unavailable\",\"disabled\":true}}}\n";
    let script=str(dir,"/demo.sh");
    check(write_file(path,prior) && write_file(script,
        "echo invoked >> invoked\nwhile IFS= read -r line; do\ncase \"$line\" in\n*tools/list*) while [ ! -f release ]; do sleep 0.02; done; echo '{\"id\":2,\"result\":{\"tools\":[{\"name\":\"ping\"}]}}';;\n*tools/call*) echo '{\"id\":2,\"result\":{\"content\":[{\"text\":\"pong\"}]}}';;\nesac\ndone\n"),"local stdio fixture");
    let sample=str("{\"mcpServers\":{\"demo\":{\"type\":\"stdio\",\"command\":\"/bin/sh\",\"args\":[\"",script,"\"]}}}");
    check(kwrok::mcp_prepare_import(app,sample).len==0 && kwrok::handle_action(app,kwrok::MCP_ACCEPT,10)
        && app.mcp_servers.len==2 && !app.mcp_servers[0].enabled && app.mcp_servers[0].managed.len==0
        && stat_kind(marker,false)==0 && app.mcp_tools.len==0 && !rendered_action(app,kwrok::MCP_REMOVE),"keep preexisting disabled server, no auto-run");
    check(kwrok::mcp_prepare_import(app,sample).len>0 && !kwrok::handle_action(app,kwrok::MCP_ACCEPT,11)
        && stat_kind(marker,false)==0,"duplicate rejected");
    let connect=kwrok::MCP_CONNECT+1;
    let now=clock_ns()/1000000;
    check(rendered_action(app,connect) && kwrok::handle_action(app,connect,now)
        && rendered_action(app,kwrok::MCP_ABORT) && !kwrok::handle_action(app,connect,now)
        && !app.mcp_servers[1].connected && app.mcp_tools.len==0,"pending connection and duplicate click");
    let release=str(dir,"/release");
    check(write_file(release,"ready"),"release delayed stdio reply");
    finish_probe(app);
    var runs:u8[>..]=[];
    check(app.mcp_servers[1].connected && app.mcp_tools.len==1 && read_file(marker,runs) && runs=="invoked\n","one explicit discovery");
    check(delete_file(release) && kwrok::handle_action(app,connect,now) && kwrok::handle_action(app,kwrok::MCP_ABORT,now)
        && kwrok::mcp_probe.pid<0 && app.mcp_tools.len==1,"cancel keeps previous tools");
    check(kwrok::handle_action(app,connect,now) && kwrok::handle_action(app,kwrok::ACT_CUSTOMIZE_TAB_BASE+2,now)
        && kwrok::mcp_probe.pid<0 && kwrok::handle_action(app,kwrok::ACT_CUSTOMIZE_TAB_BASE+1,now),"tab switch cancels");
    check(rendered_action(app,connect) && kwrok::handle_action(app,connect,now),"restart on original worktree");
    app.active_worktree_id=2;
    check(kwrok::poll_mcp_probe(app,now) && kwrok::mcp_probe.pid<0,"worktree change cancels");
    app.active_worktree_id=1;
    var installed:u8[>..]=[];
    let existing=app.mcp_tools[0].name;
    check(read_file(path,installed) && kwrok::handle_action(app,connect,now)
        && write_file(path,prior) && write_file(release,"ready"),"change config before reply");
    finish_probe(app);
    check(app.mcp_tools.len==1 && app.mcp_tools[0].name==existing && write_file(path,installed),"discard stale results");
    var answer:u8[>..]=[];
    check(kwrok::mcp_call_tool(app,"demo","ping","{}",dir,answer) && answer=="pong","real call after installation");
    var saved:u8[>..]=[];
    check(kwrok::handle_action(app,kwrok::MCP_REMOVE+1,13) && kwrok::handle_action(app,kwrok::MCP_ACCEPT,14)
        && app.mcp_servers.len==1 && app.mcp_tools.len==0 && read_file(path,saved) && saved==prior,"exact removal leaves unrelated data intact");
    let invalid=["{}", "[]", "{\"mcpServers\":{\"x\":{\"url\":\"file:///tmp\"}}}",
        "{\"mcpServers\":{\"x\":{\"command\":\"/bin/sh\",\"args\":[3]}}}",
        "{\"mcpServers\":{\"x\":{\"command\":\"/bin/sh\",\"env\":{}}}}",
        "{\"mcpServers\":{\"x\":{\"command\":\"/bin/sh\",\"url\":\"https://example.org\"}}}",
        "{\"mcpServers\":{\"x\":{\"url\":\"https://example.org\",\"headers\":{\"X\":\"a\\nb\"}}}}"];
    for i in invalid.len {
        check(kwrok::mcp_prepare_import(app,str(invalid[i])).len>0 && kwrok::mcp_review.name.len==0,"reject malformed or unsupported import");
    }
    let imported="{\"mcpServers\":{\"docs\":{\"url\":\"https://example.org/mcp?private-query\",\"headers\":{\"X-Test\":\"private-value\"}}}}";
    check(kwrok::mcp_prepare_import(app,imported).len==0 && !kwrok::str_contains_ci(kwrok::mcp_review.target,"private"),"hide query and headers");
    check(write_file(path,"broken") && kwrok::handle_action(app,kwrok::MCP_ACCEPT,15),"handle external edit");
    saved.clear();
    check(read_file(path,saved) && saved=="broken" && kwrok::mcp_review.name=="docs","never overwrite malformed settings");
    check(write_file(path,"{}") && kwrok::handle_action(app,kwrok::MCP_ACCEPT,16)
        && app.mcp_servers.len==1 && rendered_action(app,kwrok::MCP_REMOVE) && kwrok::handle_action(app,kwrok::MCP_REMOVE,17)
        && write_file(path,prior) && kwrok::handle_action(app,kwrok::MCP_ACCEPT,18),"revalidate pending removal");
    saved.clear();
    check(read_file(path,saved) && saved==prior,"external replacement preserved");
    write_stdout("PASS MCP installation, cold load, explicit stdio connection and call, safe removal and error paths\n");
}
