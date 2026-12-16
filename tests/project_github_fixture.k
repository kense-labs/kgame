namespace project_github_fixture;
import kgame;
import std;

fn require(ok:bool,why:const u8[:]) { if !ok { abort(why); } }

// Offline only. Exercise parsing, authorization and argv construction
// without creating a directory, starting a process or reading credentials.
fn test_project_github() {
    require(kgame::project_github.pid<0,"fixture requires an idle repository picker");
    kgame::project_github_cancel();
    defer kgame::project_github_cancel();
    var app=kgame::AppState {..};
    let sample="fixture_secret_471";
    let slug="Example/client.app";
    let rows="[{\"full_name\":\"Example/client.app\",\"clone_url\":\"file:///ignore\"},{\"full_name\":\"example/CLIENT.APP\"},{\"full_name\":\"Org/.github\"}]200";
    require(kgame::project_github_page(app,rows)==3 && kgame::project_github.repos.len==2 &&
        app.txt(kgame::project_github.repos[0])==slug,"valid repository names and case-insensitive deduplication");
    require(kgame::project_github_page(app,"[]200")==0 &&
        kgame::project_github_page(app,"[]403")<0 && kgame::project_github_page(app,"{}200")<0 &&
        kgame::project_github_page(app,"[{200")<0,"bad HTTP or JSON response");
    require(kgame::project_github_page(app,"[{\"full_name\":\"other/good\"},{\"full_name\":\"../bad\"}]200")<0 &&
        kgame::project_github.repos.len==2,"malformed page published a partial list");
    for bad in ["../repo","a/..","org/.Git","user/b/c","org/space here","a/$(id)","user/path%2Fescape","file:///tmp/x"] {
        require(!kgame::project_github_slug(bad),"unsafe GitHub slug");
    }
    var many=str("[");
    for i in 0..kgame::PROJECT_GITHUB_PAGE+1 {
        if i>0 { many.push(','); }
        many.append("{\"full_name\":\"org/project\"}");
    }
    many.append("]200");
    require(kgame::project_github_page(app,many)<0 && kgame::project_github.repos.len==2,"page size bound");

    app.github_account.login=app.put_txt("Example");
    app.github_account.token=app.put_txt(sample);
    kgame::project_github.account=app.github_account.login;
    kgame::project_github.token=app.github_account.token;
    require(!kgame::project_github_session(app),"signed-out session");
    app.github_account.signed_in=true;
    require(kgame::project_github_session(app),"current account");
    app.github_account.expires_at=1;
    require(!kgame::project_github_session(app),"expired session");
    app.github_account.expires_at=0;
    app.github_account.token=app.put_txt("replacement");
    require(!kgame::project_github_session(app),"stale token binding");
    app.project_options.push(kgame::ProjectOption {kgame::project_github.repos[0],kgame::arena_empty()});
    require(!kgame::project_github_selected(app,slug),"unselected remote");
    app.project_chosen.push(0);
    require(kgame::project_github_selected(app,slug) && !kgame::project_github_selected(app,"org/unlisted"),
        "selection must come from the account list");
    app.project_options.push(kgame::ProjectOption {app.put_txt("example/CLIENT.APP"),app.put_txt("/fixture")});
    require(!kgame::project_github_selected(app,slug),"already local repository");

    var args:u8[>..]=[];
    var input:u8[>..]=[];
    var vars:u8[>..]=[];
    kgame::project_github_environment(vars);
    require(kgame::str_contains_ci(vars,"GIT_TERMINAL_PROMPT=0") && kgame::str_contains_ci(vars,"GIT_CONFIG_GLOBAL=/dev/null") &&
        kgame::str_contains_ci(vars,"GIT_ALLOW_PROTOCOL=https") && !kgame::str_contains_ci(vars,sample),"isolated environment");
    kgame::project_github_list_args(args,input,2,sample);
    require(!kgame::str_contains_ci(args,sample) && kgame::str_contains_ci(input,str("Bearer ",sample)) &&
        kgame::str_contains_ci(args,"https://api.github.com/user/repos?") && kgame::str_contains_ci(args,"&page=2"),
        "repository request must use a fixed host and private stdin");
    args.clear();
    kgame::github_wipe(input);
    kgame::project_github_clone_args(args,input,slug,"/fixture/中文 空格/$example",sample);
    require(!kgame::str_contains_ci(args,sample) && kgame::str_contains_ci(input,str("password=",sample)) &&
        kgame::str_contains_ci(args,"https://github.com/Example/client.app.git\0/fixture/中文 空格/$example\0"),
        "clone URL and path must be separate literal arguments");
    require(kgame::str_contains_ci(args,"core.hooksPath=/dev/null") && kgame::str_contains_ci(args,"--no-recurse-submodules") &&
        kgame::str_contains_ci(args,"--template=\0") && kgame::str_contains_ci(args,"http.followRedirects=false"),
        "clone protections");
    kgame::project_github.ready=true;
    app.create_modal_open=true;
    app.project_draft.active=true;
    require(kgame::project_github_poll(app,42) && !kgame::project_github.ready &&
        kgame::project_github.repos.len==0 && kgame::project_github.cloned.len==0,"stale picker cleanup");
}
