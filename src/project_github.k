namespace kwrok;
import os;
import json;
import std;

let PROJECT_GITHUB_PAGE:i64=40;
let PROJECT_GITHUB_PAGES:i64=5;
let PROJECT_GITHUB_BYTES:i64=1048576;

root struct ProjectGitHub {
    repos:Span[>..<],
    busy:bool=false,
    cloning:bool=false,
    failed:bool=false,
    ready:bool=false,
    truncated:bool=false,
    cloned:Span,
    account:Span,
    token:Span,
    selected:Span,
    path:u8[>..],
    page:i64=0,
    pid:i64= -1,
    deadline:i64=0,
    stdout_done:bool=false,
    stderr_done:bool=false,
    reply:u8[>..],
}
var project_github=ProjectGitHub {..};

fn project_github_stop() {
    let pid=project_github.pid;
    if pid>=0 {
        let _=proc_kill(pid,9);
        let _=proc_wait(pid);
        proc_close(pid);
        project_github.pid= -1;
    }
    github_wipe(project_github.reply);
    // Never recursively delete a checkout, including one left by a late
    // cancellation. Each attempt owns a new private directory.
    project_github.path.clear();
    project_github.busy=false;
    project_github.cloning=false;
}

fn project_github_cancel() {
    project_github_stop();
    project_github.repos.clear();
    project_github.ready=false;
    project_github.failed=false;
    project_github.truncated=false;
    project_github.cloned=arena_empty();
    project_github.selected=arena_empty();
    project_github.account=arena_empty();
    project_github.token=arena_empty();
}

fn project_github_session(app:AppState&) -> bool {
    let a=app.github_account;
    a.signed_in && !github_expired(app) && a.login.len>0 && a.login==project_github.account &&
        a.token==project_github.token && github_token_syntax_ok(app.txt(a.token))
}

fn project_github_slug(slug:const u8[:]) -> bool {
    if slug.len>229 || !forge_github_slug(slug) { return false; }
    let repo=path_basename(slug);
    repo.len<=100 && !(repo.len==4 && str_contains_ci(repo,".git"))
}

fn project_github_known(app:AppState&,slug:const u8[:]) -> bool {
    for s in project_github.repos {
        if s.len==slug.len && str_contains_ci(app.txt(s),slug) { return true; }
    }
    false
}

// Use only the verified full_name, never a server-provided clone URL or
// pagination link. Validate the entire page before publishing any rows.
fn project_github_page(app:AppState&,raw:const u8[:]) -> i64 {
    if raw.len<5 || raw.len>PROJECT_GITHUB_BYTES+3 || raw[raw.len-3..]!="200" { return -1; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(raw[..raw.len-3],nodes,decoded);
    if err.len>0 || !root { return -1; }
    match root.val { Arr => {}, _ => { return -1; }, }
    var n=0;
    var item=root.first;
    while item {
        n++;
        if n>PROJECT_GITHUB_PAGE || !project_github_slug(kar_json_field(item,"full_name")) { return -1; }
        item .= item.next;
    }
    var row=root.first;
    while row {
        let slug=kar_json_field(row,"full_name");
        if !project_github_known(app,slug) { project_github.repos.push(app.put_txt(slug)); }
        row .= row.next;
    }
    n
}

// Do not inherit curlrc, proxies, git tracing, credential helpers, filters,
// template directories or user-controlled GIT_CONFIG_* from the parent.
fn project_github_environment(vars:u8[>..]&) {
    for v in ["PATH=/usr/bin:/bin","HOME=/var/empty","LC_ALL=C","GIT_CONFIG_NOSYSTEM=1",
        "GIT_CONFIG_GLOBAL=/dev/null","GIT_ATTR_NOSYSTEM=1","GIT_TERMINAL_PROMPT=0",
        "GIT_ASKPASS=/usr/bin/false","GIT_ALLOW_PROTOCOL=https","GIT_LFS_SKIP_SMUDGE=1"] { argv_push(vars,v); }
    argv_finish(vars);
}

fn project_github_start(args:u8[>..]&,input:const u8[:]) -> bool {
    var vars:u8[>..]=[];
    project_github_environment(vars);
    argv_finish(args);
    github_wipe(project_github.reply);
    project_github.stdout_done=false;
    project_github.stderr_done=false;
    project_github.pid=proc_spawn_ex(args,"/",vars,false,input,true,true);
    project_github.pid>=0
}

fn project_github_list_args(args:u8[>..]&,cfg:u8[>..]&,page:i64,token:const u8[:]) {
    for arg in ["/usr/bin/curl","-q","--proto","=https","--globoff","--silent","--fail","--max-time","10",
        "--max-filesize","1048576","--write-out","%{http_code}","-K","-"] { argv_push(args,arg); }
    argv_push(args,str("https://api.github.com/user/repos?sort=updated&direction=desc&per_page=",PROJECT_GITHUB_PAGE,
        "&page=",page));
    cfg.append("header = \"User-Agent: Kwork-Kar/0.3.2\"\nheader = \"Accept: application/vnd.github+json\"\n");
    cfg.append("header = \"Authorization: Bearer ");
    cfg.append(token);
    cfg.append("\"\n");
}

fn project_github_request(app:AppState&) -> bool {
    if !project_github_session(app) || project_github.page<1 || project_github.page>PROJECT_GITHUB_PAGES { return false; }
    var args:u8[>..]=[];
    var cfg:u8[>..]=[];
    defer github_wipe(cfg);
    project_github_list_args(args,cfg,project_github.page,app.txt(project_github.token));
    project_github_start(args,cfg)
}

fn project_github_load(app:AppState&,now:i64) {
    if project_github.busy || project_github.cloning || !project_dialog_open(app) || !app.project_draft.choosing { return; }
    project_github_cancel();
    if !app.github_account.signed_in { return; }
    project_github.account=app.github_account.login;
    project_github.token=app.github_account.token;
    project_github.page=1;
    project_github.deadline=now+35000;
    project_github.busy=project_github_request(app);
    project_github.failed= !project_github.busy;
}

fn project_github_selected(app:AppState&,slug:const u8[:]) -> bool {
    if !project_github_slug(slug) || !project_github_known(app,slug) { return false; }
    var selected=false;
    for i in app.project_options.len {
        let opt=app.project_options[i];
        if opt.name.len!=slug.len || !str_contains_ci(app.txt(opt.name),slug) { continue; }
        if opt.path.len>0 { return false; }
        if app.txt(opt.name)==slug && project_selected(app,i)>=0 { selected=true; }
    }
    selected
}

fn project_github_directory(slug:const u8[:]) -> u8[>..] {
    let home=project_store_home();
    let base=str(home,"/.kwrok");
    let parent=str(base,"/github");
    if home.len==0 || !project_github_slug(slug) || !project_store_private_dir(base) ||
       !project_store_private_dir(parent) { return str(""); }
    var dir=str(parent,"/checkout-XXXXXXXXXXXX\0");
    if turn_mkdtemp(dir[0])==0 { return str(""); }
    let _=dir.pop();
    let target=str(dir,"/",path_basename(slug));
    if !project_store_path(target) || stat_kind(target,false)!=0 { return str(""); }
    target
}

// stdin is a private, unlinked descriptor. Git owns its own protocol stdin,
// so preserve the input on fd 3 for a single GitHub credential lookup. The
// shell program is fixed. Neither the URL nor the destination is shell code.
fn project_github_clone_args(args:u8[>..]&,input:u8[>..]&,slug:const u8[:],path:const u8[:],token:const u8[:]) {
    for arg in ["/bin/sh","-c","exec /usr/bin/git \"$@\" 3<&0 </dev/null","kwork-github",
        "-c","credential.helper=","-c","credential.https://github.com.helper=!f() { if [ \"$1\" = get ]; then /bin/cat <&3; fi; }; f",
        "-c","core.hooksPath=/dev/null","-c","core.attributesFile=/dev/null","-c","core.fsmonitor=false",
        "-c","http.followRedirects=false","-c","submodule.recurse=false","-c","pack.threads=1",
        "-c","core.packedGitLimit=64m","-c","core.deltaBaseCacheLimit=32m","-c","checkout.workers=1",
        "clone","--template=","--quiet","--no-recurse-submodules","--"] { argv_push(args,arg); }
    argv_push(args,str("https://github.com/",slug,".git"));
    argv_push(args,path);
    input.append("username=x-access-token\npassword=");
    input.append(token);
    input.append("\n\n");
}

fn project_github_clone(app:AppState&,slug:const u8[:],now:i64) -> bool {
    if project_github.busy || project_github.cloning { return false; }
    project_github.cloned=arena_empty();
    if !project_dialog_open(app) || !project_github.ready || !project_github_session(app) ||
       !project_github_selected(app,slug) { return false; }
    let target=project_github_directory(slug);
    if target.len==0 { return false; }
    var args:u8[>..]=[];
    var input:u8[>..]=[];
    defer github_wipe(input);
    project_github_clone_args(args,input,slug,target,app.txt(project_github.token));
    project_github.cloning=project_github_start(args,input);
    project_github.failed= !project_github.cloning;
    if !project_github.cloning { return false; }
    project_github.path.clear();
    project_github.path.append(target);
    project_github.deadline=now+180000;
    project_github.selected=app.put_txt(slug);
    true
}

fn project_github_finish(app:AppState&,success:bool) {
    if project_github.cloning {
        var dir:u8[>..]=[];
        let ok=success && project_github_selected(app,app.txt(project_github.selected)) &&
            stat_kind(project_github.path,false)==2 && realpath(project_github.path,dir) &&
            dir==project_github.path && stat_kind(str(dir,"/.git"),false)==2 &&
            stat_kind(str(dir,"/.git/config"),false)==1;
        if ok { project_github.cloned=app.put_txt(dir); }
        project_github.failed= !ok;
    } else {
        let count=if success { project_github_page(app,project_github.reply) } else { -1 };
        if count==PROJECT_GITHUB_PAGE && project_github.page<PROJECT_GITHUB_PAGES {
            project_github.page++;
            if project_github_request(app) { return; }
            project_github.failed=true;
        } else { project_github.failed=count<0; }
        project_github.ready= !project_github.failed;
        project_github.truncated=project_github.ready && count==PROJECT_GITHUB_PAGE;
        if project_github.failed { project_github.repos.clear(); }
    }
    project_github_stop();
}

fn project_github_poll(app:AppState&,now:i64) -> bool {
    if !project_github.busy && !project_github.cloning && !project_github.ready { return false; }
    if !project_dialog_open(app) || !project_github_session(app) ||
       (project_github.busy && !app.project_draft.choosing) {
        project_github_cancel();
        return true;
    }
    let pid=project_github.pid;
    if pid<0 { return false; }
    for _ in 0..4 {
        let flags=proc_poll(pid,0);
        if flags<0 || now>=project_github.deadline || project_github.reply.len>PROJECT_GITHUB_BYTES+3 {
            project_github_finish(app,false);
            return true;
        }
        if flags==0 { return false; }
        if !project_github.stdout_done && (flags&1)!=0 {
            project_github.stdout_done=proc_read_out(pid,project_github.reply,16384)<=0;
        }
        if !project_github.stderr_done && (flags&2)!=0 {
            var discard:u8[>..]=[];
            project_github.stderr_done=proc_read_err(pid,discard,4096)<=0;
        }
        if project_github.stdout_done && project_github.stderr_done && (flags&4)!=0 {
            let ok=proc_wait(pid)==0;
            proc_close(pid);
            project_github.pid= -1;
            project_github_finish(app,ok);
            return true;
        }
    }
    false
}
