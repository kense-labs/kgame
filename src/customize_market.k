namespace kwrok;
import kgpui;
import ffi;
import os;
import std;
import math;

let MARKET_MANAGE:i64=88500000;
let MARKET_BROWSE:i64=88500001;
let MARKET_CLEAR:i64=88500002;
let MARKET_BACK:i64=88500003;
let MARKET_SOURCE:i64=88500004;
let MARKET_INSTALL:i64=88500005;
let MARKET_CANCEL:i64=88500006;
let MARKET_RESCAN:i64=88500007;
let MARKET_RELATED:i64=88500008;
let MARKET_APPLY:i64=88500009;
let MARKET_FILTER:i64=88500010;
let MARKET_MORE:i64=88500100;
let MARKET_PREVIEW:i64=88500200;
let MARKET_LOAD:i64=88500300;
let MARKET_DETAIL:i64=88501000;
let MARKET_END:i64=88503000;
let MARKET_ITEM_NODE:i64=88510000;
let MARKET_SEARCH_NODE:i64=88513000;
let MARKET_MANAGE_NODE:i64=88513001;
let MARKET_SECTION_NODE:i64=88513010;

struct MarketItem {
    group:i64,
    title:Span,
    path:Span,
    sha:Span=Span {0,0},
    sub:Span=Span {0,0},
    skills:Span=Span {0,0},
    components:Span=Span {0,0},
    icon:i64=0,
    related:i64= -1,
}
root struct CustomizeMarket {
    panel:InstalledPanel=InstalledPanel {..},
    items:MarketItem[>..<],
    libraries:MarketLibrary[>..<],
    sources_hash:u64=0,
    sources_invalid:bool=false,
    sources_loaded:bool=false,
    adding:bool=false,
    list_y:f32=0,
    save_list:bool=false,
    restore_list:bool=false,
    forget:i64= -1,
    bytes:u8[>..],
    query:u8[>..],
    restore_query:bool=false,
    managing:bool=false,
    expanded:i64=0,
    filter:i64=0,
    detail:i64= -1,
    from_listing:i64= -1,
    skill:i64= -1,
    pid:i64= -1,
    deadline:i64=0,
    stdout_done:bool=false,
    stderr_done:bool=false,
    reply:u8[>..],
    preview_ready:bool=false,
    installed:bool=false,
    failed:bool=false,
}
var market=CustomizeMarket {..};

fn market_text(s:Span) -> const u8[:] { market.bytes[s.start..s.start+s.len] }

fn market_rows(group:i64,raw:const u8[:]) {
    let base=market.bytes.len;
    market.bytes.append(raw);
    var fields:Span[6]=[Span {0,0};6];
    var col:i64=0;
    var start:i64=0;
    for i in 0..raw.len+1 {
        if i<raw.len && raw[i]!='|' && raw[i]!='\n' { continue; }
        if col<6 { fields[col]=Span {base+start,i-start}; }
        col++;
        start=i+1;
        if i<raw.len && raw[i]=='|' { continue; }
        let icon=if group<=MARKET_GROUPS { market_brand_icon(market_text(fields[0])) } else { 0 };
        if col==2 && group<MARKET_GROUPS {
            market.items.push(MarketItem {group:group,title:fields[0],path:fields[1],icon:icon,..});
        } else if col==6 && group>=MARKET_GROUPS {
            market.items.push(MarketItem {group,fields[0],fields[1],fields[2],fields[3],fields[4],fields[5],icon,-1});
        }
        col=0;
    }
}

fn load_market_catalog() {
    if market.items.len>0 { return; }
    for i in MARKET_GROUPS { market_rows(i,cursor_group_data(i)); }
    market_rows(MARKET_GROUPS,xai_market_data());
    // Keep source matching and URL validation off the render path.
    for i in market.items.len {
        if market.items[i].group>=MARKET_GROUPS { break; }
        let related=market_related(market.items[i]);
        market.items[i].related=related;
    }
}

fn market_group_name(i:i64,zh:bool) -> const u8[:] {
    if i>MARKET_GROUPS { return market_text(market.libraries[i-MARKET_GROUPS-1].name); }
    let cn=["精选","开发者工具","基础设施","安全","智能体技能与记忆","DevOps","数据库","可观测性","语言和框架",
        "效率工具","金融","设计与媒体","营销","数据与分析","销售","研究","商业与运营","通信","旅行与生活","其他插件","Kwork 市场"];
    let en=["Featured","Developer Tools","Infrastructure","Security","Agent Skills & Memory","DevOps","Databases",
        "Observability","Languages & Frameworks","Productivity","Finance","Design & Media","Marketing","Data & Analytics",
        "Sales","Research","Business & Operations","Communication","Travel & Lifestyle","Other Plugins","Kwork Marketplace"];
    tr(zh,cn[i],en[i])
}

// Concise descriptions written for Kwork. Unannotated entries show their
// actual directory and category, never a fabricated integration status.
fn market_summary(item:MarketItem,zh:bool) -> const u8[:] {
    if item.group>=MARKET_GROUPS { return market_text(item.components); }
    let title=market_text(item.title);
    if str_eq(title,"Atlassian") { return tr(zh,"通过 MCP 和技能访问 Jira 与 Confluence","Jira and Confluence tools"); }
    if str_eq(title,"Datadog") { return tr(zh,"查询日志、指标、链路和仪表板","Explore logs, metrics and dashboards"); }
    if str_eq(title,"Figma") { return tr(zh,"将设计转换为代码并同步界面","Work with UI designs and code"); }
    if str_eq(title,"Google Drive") { return tr(zh,"搜索、读取与共享云端文件","Find and share documents in Drive"); }
    if str_eq(title,"Linear") { return tr(zh,"管理团队项目、问题和文档","Track team projects and issues"); }
    if str_eq(title,"Notion") { return tr(zh,"查找页面和管理数据库","Work with pages and databases"); }
    if str_eq(title,"Slack") { return tr(zh,"与团队协作和开发 Slack 应用","Team collaboration and Slack apps"); }
    if str_eq(title,"Sentry") { return tr(zh,"排查异常和应用故障","Investigate application errors"); }
    if str_eq(title,"Supabase") { return tr(zh,"管理项目、数据库和身份验证","Projects, databases and authentication"); }
    if str_eq(title,"1Password Developer Tools") { return tr(zh,"管理项目密钥","Manage project secrets"); }
    if str_eq(title,"Adaption") { return tr(zh,"管理数据集和模型微调","Manage datasets and fine-tuning"); }
    if str_eq(title,"AgentMail") { return tr(zh,"为智能体提供邮箱","Email inboxes for agents"); }
    if str_eq(title,"Algolia Productivity") { return tr(zh,"集成 Algolia 搜索工具","Algolia search tools"); }
    if str_eq(title,"Appwrite") { return tr(zh,"管理 Appwrite 项目和云服务","Manage Appwrite projects and services"); }
    if str_eq(title,"AWS Amplify") { return tr(zh,"开发基于 AWS 的全栈应用","Build full-stack apps on AWS"); }
    if str_eq(title,"AWS Core") { return tr(zh,"开发和运维 AWS 应用","Build and operate AWS apps"); }
    if str_eq(title,"AWS Deployments") { return tr(zh,"向 AWS 部署应用","Application deployment on AWS"); }
    if str_eq(title,"Aikido") { return tr(zh,"应用安全扫描","Application security scans"); }
    if str_eq(title,"Apiiro Guardian") { return tr(zh,"代码安全技能和命令","Code security skills and commands"); }
    if str_eq(title,"Auth0") { return tr(zh,"集成 Auth0 身份验证","Authentication with Auth0"); }
    if str_eq(title,"Bright Security") { return tr(zh,"动态应用安全测试","Dynamic application security testing"); }
    market_group_name(item.group,zh)
}

fn market_match(item:MarketItem,q:const u8[:]) -> bool {
    // Exclude host-specific extensions from the public directory without
    // renaming third-party products or changing their source records.
    if item.group<MARKET_GROUPS && str_contains_ci(market_text(item.title),"Cursor") { return false; }
    let path=market_text(item.path);
    let searchable=if str_starts_with(path,"cursor/") { path[7..] } else { path };
    q.len==0 || str_contains_ci(market_text(item.title),q) ||
        ((item.group>MARKET_GROUPS || !str_contains_ci(searchable,"cursor")) && str_contains_ci(searchable,q)) ||
        str_contains_ci(market_text(item.skills),q) || str_contains_ci(market_text(item.components),q) ||
        str_contains_ci(market_group_name(item.group,true),q) || str_contains_ci(market_group_name(item.group,false),q) ||
        str_contains_ci(market_summary(item,true),q) || str_contains_ci(market_summary(item,false),q)
}
fn market_matches(group:i64,q:const u8[:],out:i64[>..<]&) {
    out.clear();
    for i in market.items.len {
        let item=market.items[i];
        if item.group>group { break; }
        if item.group==group && market_match(item,q) { out.push(i); }
    }
}

fn market_slug(s:const u8[:]) -> bool {
    if s.len==0 || s.len>100 || s[0]=='.' || s[0]=='-' || str_contains_ci(s,"..") { return false; }
    for c in s {
        if (c>='a' && c<='z') || (c>='A' && c<='Z') || (c>='0' && c<='9') || c=='-' || c=='_' || c=='.' { continue; }
        return false;
    }
    true
}
fn market_path(s:const u8[:]) -> bool {
    if s.len==0 || s.len>320 { return false; }
    var start:i64=0;
    for i in 0..s.len+1 {
        if i<s.len && s[i]!='/' { continue; }
        if !market_slug(s[start..i]) { return false; }
        start=i+1;
    }
    true
}
fn market_sha(s:const u8[:]) -> bool {
    if s.len!=40 { return false; }
    for c in s { if !(c>='a' && c<='f') && !(c>='0' && c<='9') { return false; } }
    true
}
fn market_skill(item:MarketItem,idx:i64) -> const u8[:] {
    let skills=market_text(item.skills);
    var n:i64=0;
    var start:i64=0;
    for i in 0..skills.len+1 {
        if i<skills.len && skills[i]!=',' { continue; }
        if n==idx { return skills[start..i]; }
        n++;
        start=i+1;
    }
    ""
}
fn market_source(item:MarketItem) -> u8[>..] {
    if market_local(item) { return market_local_folder(item); }
    let path=market_text(item.path);
    if !market_path(path) { return str(""); }
    if item.group<MARKET_GROUPS { return str("https://cursor.com/marketplace/",path); }
    let sha=market_text(item.sha);
    let sub=market_text(item.sub);
    if sub.len>0 && !market_path(sub) { return str(""); }
    if !market_sha(sha) { return str(""); }
    str("https://github.com/",path,"/tree/",sha,if sub.len>0 { "/" } else { "" },sub)
}
// The published skill name is the installation identity. A few pinned
// plugins use a different folder name or group their skills by category.
// Scope these paths to their exact sources, including imported copies.
fn market_skill_folder(item:MarketItem,skill:const u8[:]) -> u8[>..] {
    let path=market_text(item.path);
    let sha=market_text(item.sha);
    if item.sub.len==0 {
        if path=="firecrawl/firecrawl-grok-plugin" && sha=="a6af1882b1839d57d46ef20f5d3c54a10f3ec448" && skill=="firecrawl" {
            return str("firecrawl-cli");
        }
        if path=="tavily-ai/skills" && sha=="7805c202e844e1542d54a2458dbcec8e08245eef" {
            if skill=="tavily-search" { return str("core/",skill); }
            if skill=="tavily-sdk" { return str("developers/",skill); }
            if skill=="tavily-entity" || skill=="tavily-list" || skill=="tavily-monitor" || skill=="tavily-research" {
                return str("tasks/",skill);
            }
        }
    }
    str(skill)
}
fn market_raw_url(item:MarketItem,idx:i64) -> u8[>..] {
    let skill=market_skill(item,idx);
    if item.group<MARKET_GROUPS || market_local(item) || !market_slug(skill) || !market_sha(market_text(item.sha)) ||
        market_source(item).len==0 { return str(""); }
    let sub=market_text(item.sub);
    str("https://raw.githubusercontent.com/",market_text(item.path),"/",market_text(item.sha),"/",
        sub,if sub.len>0 { "/" } else { "" },"skills/",market_skill_folder(item,skill),"/SKILL.md")
}

// Match only public listings with a known title and slug. The skill detail
// keeps its pinned source, preview and separate installation decision.
fn market_related_name(title:const u8[:],slug:const u8[:]) -> const u8[:] {
    if title.len==slug.len && str_contains_ci(title,slug) { return slug; }
    if title=="Browser Use" && slug=="browser-use" { return slug; }
    if title=="Cal.com" && slug=="cal-com" { return "calcom"; }
    if title=="Chrome Devtools for Agents" && slug=="devtools-for-agents" { return "chrome-devtools"; }
    if title=="HTML/CSS to Image" && slug=="html-css-to-image" { return slug; }
    if title=="Modern Web Guidance" && slug=="modern-web-guidance" { return slug; }
    if title=="MongoDB Atlas" && slug=="mongodb-atlas" { return slug; }
    if title=="Neon Postgres" && slug=="neon" { return slug; }
    if title=="Pi Security" && slug=="pi-security" { return slug; }
    ""
}
fn market_related(item:MarketItem) -> i64 {
    if item.group>=MARKET_GROUPS { return -1; }
    let title=market_text(item.title);
    let slug=market_related_name(title,path_basename(market_text(item.path)));
    if slug.len==0 { return -1; }
    var found:i64= -1;
    for offset in market.items.len {
        let i=market.items.len-1-offset;
        let candidate=market.items[i];
        if candidate.group>MARKET_GROUPS { continue; }
        if candidate.group!=MARKET_GROUPS { break; }
        if !str_eq(market_text(candidate.title),slug) { continue; }
        if found>=0 || market_raw_url(candidate,0).len==0 { return -1; }
        found=i;
    }
    found
}

fn market_offline() -> bool {
    var value:u8[>..]=[];
    env("KWORK_MARKET_OFFLINE",value) && str_eq(value,"1")
}
fn stop_customize_market() {
    if market.pid>=0 {
        let _=proc_kill(market.pid,9);
        let _=proc_wait(market.pid);
        proc_close(market.pid);
        market.pid= -1;
    }
    market.skill= -1;
    market.reply.clear();
    market.preview_ready=false;
    market.installed=false;
    market.failed=false;
}

fn market_begin_preview(item:MarketItem,idx:i64,now:i64) -> bool {
    if market_local(item) { return market_local_preview(item,idx); }
    let url=market_raw_url(item,idx);
    if url.len==0 { return false; }
    stop_customize_market();
    market.skill=idx;
    if market_offline() { market.failed=true; return true; }
    // Absolute executable and fixed HTTPS host. No inherited curlrc,
    // redirects, tokens, repository data or search terms are submitted.
    var argv:u8[>..]=[];
    for arg in ["/usr/bin/curl","-q","--globoff","--proto","=https","--silent","--fail",
        "--max-time","12","--max-filesize"] { argv_push(argv,arg); }
    argv_push(argv,str(SKILL_MAX_BYTES));
    argv_push(argv,url);
    argv_finish(argv);
    market.pid=proc_spawn_ex(argv,"/","",true,"",true,true);
    market.deadline=now+14000;
    market.stdout_done=false;
    market.stderr_done=false;
    market.failed=market.pid<0;
    true
}
fn market_valid_skill(name:const u8[:],data:const u8[:]) -> bool {
    if !market_slug(name) || data.len==0 || data.len>SKILL_MAX_BYTES || !kgpui::valid_utf8(data) ||
       !(str_starts_with(data,"---\n") || str_starts_with(data,"---\r\n")) { return false; }
    for byte in data { if byte<32 && byte!='\n' && byte!='\r' && byte!='\t' { return false; } }
    var parsed:u8[>..]=[];
    var desc:u8[>..]=[];
    parse_skill_frontmatter(data,"",parsed,desc);
    str_eq(name,parsed) && kgpui::valid_utf8(desc) &&
        (str_contains_ci(data,"\n---\n") || str_contains_ci(data,"\n---\r\n"))
}
fn poll_customize_market(app:AppState&,now:i64) -> bool {
    if market.skill<0 { return false; }
    if app.top_view!=TopView.Customize || market.managing || market.detail<0 || market.detail>=market.items.len {
        stop_customize_market();
        return false;
    }
    let pid=market.pid;
    if pid<0 { return false; }
    for _ in 0..4 {
        let flags=proc_poll(pid,0);
        if flags<0 || now>=market.deadline || market.reply.len>SKILL_MAX_BYTES {
            let skill=market.skill;
            stop_customize_market();
            market.skill=skill;
            market.failed=true;
            return true;
        }
        if flags==0 { return false; }
        if !market.stdout_done && (flags&1)!=0 && proc_read_out(pid,market.reply,16384)<=0 { market.stdout_done=true; }
        if !market.stderr_done && (flags&2)!=0 {
            var discard:u8[>..]=[];
            if proc_read_err(pid,discard,4096)<=0 { market.stderr_done=true; }
        }
        if market.stdout_done && market.stderr_done && (flags&4)!=0 {
            let code=proc_wait(pid);
            proc_close(pid);
            market.pid= -1;
            let item=market.items[market.detail];
            market.preview_ready=code==0 && market_valid_skill(market_skill(item,market.skill),market.reply);
            market.failed=!market.preview_ready;
            if market.failed { market.reply.clear(); }
            return true;
        }
    }
    false
}

// Darwin RENAME_EXCL publishes the complete directory only if no existing
// file, directory or symlink occupies its name, even after concurrent edits.
extern ptr fn market_rename_excl(fp:u64,src:u64,dst:u64,flags:u32) -> i32;
fn market_move(src:const u8[:],dest:const u8[:]) -> bool {
    let lib=ffi::dlopen("/usr/lib/libSystem.B.dylib");
    if lib==0 { return false; }
    defer ffi::dlclose(lib);
    let rename_excl=ffi::dlsym(lib,"renamex_np");
    if rename_excl==0 { return false; }
    var from=str(src,"\0");
    var to=str(dest,"\0");
    market_rename_excl(rename_excl,ffi::slice_ptr(from),ffi::slice_ptr(to),4)==0
}

fn market_receipt(name:const u8[:],data:const u8[:]) -> u8[>..] {
    // Keep the reviewed, bounded original for an exact comparison on removal.
    str("Kwork Market 1\n",name,"\n",data.len,"\n",data,"\n")
}
fn market_receipt_matches(dir:const u8[:],name:const u8[:],data:const u8[:]) -> bool {
    let path=str(dir,"/.kwork-market");
    var receipt:u8[>..]=[];
    if stat_kind(path,false)!=1 || stat_size(path,false)>SKILL_MAX_BYTES+8192 || !read_file(path,receipt) { return false; }
    let prefix=market_receipt(name,data);
    receipt.len>prefix.len && str_starts_with(receipt,prefix)
}

fn market_install_document(home:const u8[:],name:const u8[:],data:const u8[:],source:const u8[:] = "") -> bool {
    if home.len<=1 || home[0]!='/' || !market_valid_skill(name,data) { return false; }
    var root:u8[>..]=[];
    if !realpath(home,root) || root.len<=1 || stat_kind(root,false)!=2 { return false; }
    let base=str(root,"/.kwrok");
    let skills=str(base,"/skills");
    for path in [base[..],skills[..]] {
        if stat_kind(path,false)==0 && !make_dir(path) { return false; }
        if stat_kind(path,false)!=2 { return false; }
    }
    let final_dir=str(skills,"/",name);
    let stage=str(skills,"/.market-",getpid(),"-",clock_ns());
    if stat_kind(final_dir,false)!=0 || stat_kind(stage,false)!=0 || !make_dir(stage) || stat_kind(stage,false)!=2 { return false; }
    let file=str(stage,"/SKILL.md");
    let receipt=str(stage,"/.kwork-market");
    if chmod(stage,448) && write_file_atomic(file,data) && chmod(file,384) &&
       (source.len==0 || (write_file_atomic(receipt,str(market_receipt(name,data),source)) && chmod(receipt,384))) &&
       market_move(stage,final_dir) { return true; }
    let _=delete_file(receipt);
    let _=delete_file(file);
    let _=delete_dir(stage);
    false
}
fn market_already_installed(app:AppState&,name:const u8[:]) -> bool {
    for s in app.skills { if str_eq(app.txt(s.name),name) { return true; } }
    false
}
fn market_installed_index(app:AppState&,name:const u8[:],home:const u8[:]) -> i64 {
    let path=str(home,"/.kwrok/skills/",name,"/SKILL.md");
    for i in app.skills.len {
        let s=app.skills[i];
        if str_eq(app.txt(s.name),name) && s.scope==1 && s.enabled && str_eq(app.txt(s.path),path) { return i; }
    }
    -1
}

fn market_apply_installed(app:AppState&,item:MarketItem,now:i64) -> bool {
    if !market.installed || !market_document(item,market.skill) { return false; }
    let name=market_skill(item,market.skill);
    var home:u8[>..]=[];
    discover_skills(app,str(active_worktree_dir(app)));
    let index=if env("HOME",home) { market_installed_index(app,name,home) } else { -1 };
    // A worktree can shadow a global skill. Only insert the document the
    // user just reviewed, and check its contents again at click time.
    if index>=0 {
        let skill=app.skills[index];
        let path=app.txt(skill.path);
        var bytes:u8[>..]=[];
        if stat_kind(path,false)==1 && stat_size(path,false)==market.reply.len &&
           read_file(path,bytes) && str_eq(bytes,market.reply) {
            let handled=customize_prepare_skill(app,skill,now);
            if app.top_view!=TopView.Customize { stop_customize_market(); }
            return handled;
        }
    }
    stop_customize_market();
    show_toast(app,tr(app.zh_locale,"技能已变更或不可用，请在管理页重新扫描","Skill changed or unavailable. Rescan it in Manage."),true,now);
    true
}

fn market_install(app:AppState&,item:MarketItem,now:i64) -> bool {
    if !market.preview_ready || market.pid>=0 || !market_document(item,market.skill) { return false; }
    let name=market_skill(item,market.skill);
    var home:u8[>..]=[];
    if !env("HOME",home) || market_already_installed(app,name) || app.skills.len>=SKILL_MAX_COUNT ||
       !market_install_document(home,name,market.reply,market_source(item)) {
        show_toast(app,tr(app.zh_locale,"无法安装，请检查同名技能、数量上限和目录权限","Check for duplicate skills, the skill limit and directory permissions"),true,now);
        return true;
    }
    discover_skills(app,str(active_worktree_dir(app)));
    let found=market_installed_index(app,name,home)>=0;
    market.preview_ready=false;
    market.installed=found;
    if !found { stop_customize_market(); }
    app.reset_changes_scroll=true;
    show_toast(app,if found { tr(app.zh_locale,"已安装技能文档","Skill document installed") }
        else { tr(app.zh_locale,"已保存文档，技能尚未加载","Document saved, skill not yet loaded") },!found,now);
    true
}

fn market_open(app:AppState&,manage:bool) {
    stop_customize_market();
    load_market_catalog();
    if !market.sources_loaded { market_read_sources(); }
    market.detail= -1;
    market.from_listing= -1;
    market.list_y=0;
    market.save_list=false;
    market.restore_list=false;
    market.managing=manage;
    market.panel=InstalledPanel {..};
    market.adding=false;
    market.forget= -1;
    market.expanded=0;
    market.filter=0;
    market.query.clear();
    market.restore_query=false;
    app.customize_tab=0;
    app.active_editor_id=ED_NONE;
    app.reset_changes_scroll=true;
    editor_set(ED_SEARCH,"");
}

// The command palette also owns ED_SEARCH while open. Retain the market
// filter separately so a private palette query never becomes a plugin query.
fn market_sync_search(app:AppState&) {
    if shared_search_busy(app) { market.restore_query=true; return; }
    if market.restore_query {
        editor_set(ED_SEARCH,market.query);
        market.restore_query=false;
    } else if !str_eq(ed_search.text,market.query) {
        market.query.clear();
        market.query.append(ed_search.text);
        market.restore_list=false;
        app.reset_changes_scroll=true;
    }
}

// The list and detail page share a scroll handle. Remember the list
// before resetting it, then restore only after its rows exist again.
fn market_before_layout(app:AppState&,tree:kgpui::Tree&) {
    if app.top_view==TopView.Customize && market.save_list {
        market.list_y=app.page_scroll.offset(tree).y;
        market.save_list=false;
    }
}
fn market_after_layout(app:AppState&,tree:kgpui::Tree&) {
    if installed_active(app) {
        market.panel.anchor=element_rect(tree,INSTALLED_SCOPE);
        if market.panel.reveal>=0 {
            tree.reveal(INSTALLED_DETAIL+market.panel.reveal);
            market.panel.reveal= -1;
        }
    }
    if app.top_view==TopView.Customize && market.restore_list {
        market.restore_list=false;
        let _=app.page_scroll.set_offset(tree,kgpui::Point {0,market.list_y});
    }
}

fn market_action(app:AppState&,act:i64,now:i64) -> bool {
    if app.top_view!=TopView.Customize || shared_search_busy(app) || app.github_login_open || app.create_modal_open { return false; }
    if act>=INSTALLED_SCOPE && act<INSTALLED_CONFIRM+SKILL_MAX_COUNT { return installed_action(app,act,now); }
    if market.adding || act==MARKET_ADD { return market_sources_action(app,act,now); }
    if act==MARKET_MANAGE || act==MARKET_BROWSE {
        market_open(app,act==MARKET_MANAGE);
        return true;
    }
    if act==MARKET_CLEAR {
        editor_set(ED_SEARCH,"");
        market.query.clear();
        app.active_editor_id=ED_SEARCH;
        app.reset_changes_scroll=true;
        return true;
    }
    if app.customize_tab==2 && act==MARKET_RESCAN {
        discover_skills(app,str(active_worktree_dir(app)));
        return true;
    }
    if app.customize_tab==2 && act>=MARKET_LOAD && act<MARKET_LOAD+app.skills.len {
        if !installed_visible(app,act-MARKET_LOAD) { return false; }
        return customize_load_skill(app,act-MARKET_LOAD,now);
    }
    if market.managing || app.customize_tab!=0 { return false; }
    if market.detail>=0 && market.detail<market.items.len {
        let item=market.items[market.detail];
        if act==MARKET_BACK || act==MARKET_CANCEL {
            stop_customize_market();
            if act==MARKET_BACK {
                market.detail=market.from_listing;
                market.restore_list=market.detail<0;
                market.from_listing= -1;
            }
            app.reset_changes_scroll=true;
            return true;
        }
        if act==MARKET_RELATED {
            let next=market_related(item);
            if next<0 { return false; }
            market.from_listing=market.detail;
            market.detail=next;
            app.reset_changes_scroll=true;
            return true;
        }
        if act==MARKET_SOURCE {
            let url=market_source(item);
            var out:u8[>..]=[];
            var err:u8[>..]=[];
            let unavailable=if market_local(item) { !market_directory_ok(url) } else { market_offline() };
            if url.len==0 || unavailable || run_cmd_sync(["/usr/bin/open",url],"/",out,err,2500)!=0 {
                show_toast(app,tr(app.zh_locale,"无法打开官方页面","Unable to open the official listing"),true,now);
            }
            return true;
        }
        if act>=MARKET_PREVIEW && act<MARKET_PREVIEW+100 {
            if market.skill>=0 { return false; }
            app.reset_changes_scroll=true;
            return market_begin_preview(item,act-MARKET_PREVIEW,now);
        }
        if act==MARKET_INSTALL { return market_install(app,item,now); }
        if act==MARKET_APPLY { return market_apply_installed(app,item,now); }
        return false;
    }
    if act>=MARKET_FILTER && act<MARKET_FILTER+3+market.libraries.len {
        market.filter=act-MARKET_FILTER;
        market.expanded=0;
        app.reset_changes_scroll=true;
        return true;
    }
    if act>=MARKET_MORE && act<=MARKET_MORE+MARKET_GROUPS+market.libraries.len {
        market.expanded=market.expanded ^ (1 << (act-MARKET_MORE));
        return true;
    }
    if act>=MARKET_DETAIL && act<MARKET_DETAIL+market.items.len {
        if !market_match(market.items[act-MARKET_DETAIL],"") { return false; }
        market.save_list=true;
        market.detail=act-MARKET_DETAIL;
        market.from_listing= -1;
        app.active_editor_id=ED_NONE;
        app.reset_changes_scroll=true;
        return true;
    }
    false
}

fn market_stroke(th:Theme,active:bool) -> kgpui::Rgba {
    if th.dark { return c_rgb(if active { 0x525252 } else { 0x323232 }); }
    if active { th.border_strong } else { th.border_subtle }
}
fn market_chip(id:i64,th:Theme,active:bool,act:i64) -> kgpui::Element {
    kgpui::div(id).flex_row().items_center().justify_center().h(28).px(10).gap(5).rounded(14)
        .flex_shrink_0().border_1().border_color(market_stroke(th,active))
        .bg(if active { if th.dark { c_rgb(0x292929) } else { th.bg_active } } else { rgba(0,0,0,0) })
        .hover(th.bg_hover).pressed(th.bg_active).on_click(act)
}
fn market_button(ui:kgpui::Elements&,parent:i64,th:Theme,id:i64,act:i64,label:const u8[:],ax:const u8[:]) {
    let _=ui.container(parent,kgpui::div(id).h(28).px(if id==MARKET_MANAGE_NODE { 11.5 } else { 13 }).flex_shrink_0().rounded(14).flex_row().items_center()
        .justify_center().bg(th.ink_primary).hover(th.ink_secondary).pressed(th.ink_muted)
        .accessible(kgpui::Role.Button).on_click(act),ax) { u,b =>
        let _=el_nowrap(u,b,label,14,th.bg_canvas,500);
    };
}
fn market_toolbar(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,manage:bool) {
    let zh=app.zh_locale;
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().gap(8).min_w(0).h(28).flex_shrink_0()) { u,row =>
        let _=u.container(row,kgpui::div(MARKET_SEARCH_NODE).flex_row().items_center().flex_1().min_w(0).h(28).px(8).gap(5)
            .rounded(14).border_1().border_color(market_stroke(th,app.active_editor_id==ED_SEARCH))
            .bg(settings_surface(th)).overflow_hidden()) { v,box =>
            let _=el_icon(v,box,ICON_SEARCH,14,th.ink_muted);
            let _=v.container(box,kgpui::div(uid()).flex_1().min_w(0).overflow_hidden()) { w,input =>
                if !shared_search_busy(app) {
                    let _=el_editor_box(w,input,ED_SEARCH,app,th,tr(zh,"搜索插件、技能、MCP...","Search plugins, skills, MCP..."),26,14,rgba(0,0,0,0),false);
                }
            };
            if ed_search.text.len>0 && !shared_search_busy(app) {
                let _=el_icon_btn(v,box,ICON_CLOSE,th,MARKET_CLEAR,false,20,12,"Clear marketplace search");
            }
        };
        market_button(u,row,th,MARKET_MANAGE_NODE,if manage { MARKET_BROWSE } else { MARKET_MANAGE },
            if manage { tr(zh,"浏览市场","Browse marketplace") } else { tr(zh,"管理","Manage") },
            if manage { "Browse marketplace" } else { "Manage Plugins" });
    };
}

fn market_filters(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let _=ui.container(parent,kgpui::div(CUSTOMIZE_SEG_NODE).flex_row().items_center().w_full().min_w(0).gap(8)
        .flex_wrap().flex_shrink_0().accessible(kgpui::Role.Group),"Marketplaces") { u,bar =>
        for i in 0..3+market.libraries.len {
            let active=market.filter==i;
            if i==1 && !active { continue; }
            let label=if i==0 { tr(zh,"全部","All") } else if i==1 { tr(zh,"第三方目录","External listings") }
                else if i==2 { market_group_name(MARKET_GROUPS,zh) }
                else { market_text(market.libraries[i-3].name) };
            let name=if i==0 { "All marketplaces" } else if i==1 { "External listings" }
                else if i==2 { market_group_name(MARKET_GROUPS,false) } else { label };
            let _=u.container(bar,market_chip(CUSTOMIZE_TAB_NODE+i,th,active,MARKET_FILTER+i).max_w(210).min_w(0)
                .accessible(kgpui::Role.Tab).aria_selected(active),name) { v,pill =>
                if i>=3 {
                    let _=v.child(pill,kgpui::div(uid()).max_w(186).min_w(0).text_size(14).font_weight(if active { 500 } else { 400 })
                        .text_color(if active { th.ink_primary } else { th.ink_secondary }).text_left().whitespace_nowrap().truncate(),label);
                } else {
                    let _=el_nowrap(v,pill,label,14,if active { th.ink_primary } else { th.ink_secondary },if active { 500 } else { 400 },NAV_LETTER_SPACING);
                }
            };
        }
        let _=u.container(bar,market_chip(MARKET_ADD,th,false,MARKET_ADD).gap(4).accessible(kgpui::Role.Button),"Add marketplace") { v,pill =>
            let _=el_icon(v,pill,ICON_PLUS,14,th.ink_muted);
            let _=el_nowrap(v,pill,tr(zh,"添加市场","Add marketplace"),14,th.ink_secondary);
        };
    };
}

fn market_monogram(ui:kgpui::Elements&,parent:i64,item:MarketItem) {
    let title=market_text(item.title);
    let icon=item.icon;
    let colors=[0x1459c7,0x6224a5,0xdc422a,0x198354,0x483ad8,0x202020,0x3b5375,0x8e2381];
    let bg=if icon>=ICON_COUNT { market_logos[icon-ICON_COUNT].background }
        else if icon==119 { 0x003dff } else if icon==ICON_AGENT_MAIL { 0x2b2c30 }
        else if icon==120 { 0x29292f } else { 0xffffff };
    let _=ui.container(parent,kgpui::div(uid()).w(32).h(32).flex_shrink_0().rounded(6)
        .flex_row().items_center().justify_center().bg(c_rgb(bg))) { v,mark =>
        if icon>0 {
            let size=if icon>=ICON_COUNT && market_logos[icon-ICON_COUNT].png { 28 }
                else if icon==ICON_MARKET_FIGMA || icon==ICON_AGENT_MAIL || icon==ICON_COUNT { 23 } else { 20 };
            let _=el_icon(v,mark,icon,size,
                c_rgb(if icon==ICON_AGENT_MAIL { 0xffffff } else { 0x181818 }));
        } else {
            var end=if title.len>0 { 1 } else { 0 };
            while end<title.len && (title[end]&0xc0)==0x80 { end++; }
            let _=el_nowrap(v,mark,title[..end],18,c_rgb(colors[(hash(title)%8) as i64]),600);
        }
    };
}

fn market_card(ui:kgpui::Elements&,parent:i64,th:Theme,zh:bool,i:i64) {
    let item=market.items[i];
    let title=market_text(item.title);
    let _=ui.container(parent,kgpui::div(MARKET_ITEM_NODE+i).flex_row().flex_1().items_center().min_w(0)
        .h(53).px(8).gap(12).rounded(10).hover(th.bg_hover).pressed(th.bg_active)
        .accessible(kgpui::Role.Button).on_click(MARKET_DETAIL+i),
        str(if item.group>MARKET_GROUPS { "Imported plugin: " } else if item.group==MARKET_GROUPS { "Kwork Marketplace plugin: " } else { "External listing: " },title)) { v,row =>
        market_monogram(v,row,item);
        let _=v.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0).pt(3).gap(2).overflow_hidden()) { w,col =>
            let _=el_text(w,col,title,14,th.ink_primary,450);
            let _=el_text(w,col,market_summary(item,zh),13,if th.dark { c_rgb(0xbbbbbb) } else { th.ink_muted });
        };
        let _=v.container(row,kgpui::div(uid()).flex_row().items_center().justify_center().px(10).h(24).rounded(12)
            .flex_shrink_0().bg(if th.dark { c_rgb(0x2a2a2a) } else { th.bg_active })) { w,b =>
            let label=if item.group<MARKET_GROUPS {
                    if item.related>=0 { tr(zh,"查看技能","Skills") } else { tr(zh,"外部详情","External") }
                }
                else if item.skills.len==0 { tr(zh,"来源","Source") } else { tr(zh,"安装","Install") };
            let _=el_nowrap(w,b,label,14,th.ink_primary,450);
        };
    };
}

fn build_market_entries(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let cols=if width>=610 { 2 } else { 1 };
    let query=trim_slice(market.query);
    var hits:i64[>..<]=[];
    var groups:i64=0;
    for group in 0..MARKET_GROUPS+1+market.libraries.len {
        if (market.filter==1 && group>=MARKET_GROUPS) || (market.filter==2 && group!=MARKET_GROUPS) ||
            (market.filter>2 && group!=MARKET_GROUPS+market.filter-2) { continue; }
        market_matches(group,query,hits);
        if hits.len==0 { continue; }
        let expanded=(market.expanded & (1 << group))!=0;
        let visible=if expanded { hits.len } else { min(hits.len,4) };
        let _=ui.container(parent,kgpui::div(MARKET_SECTION_NODE+group).flex_col().w_full().min_w(0)
            .pt(if groups==0 { 0 } else { 55 }).flex_shrink_0()) { u,section =>
            let _=u.child(section,kgpui::div(uid()).w_full().h(24).pl(8).text_left().text_size(14).font_weight(500)
                .text_color(th.ink_primary).accessible(kgpui::Role.Heading).aria_level(2),market_group_name(group,zh));
            let _=u.container(section,kgpui::div(uid()).flex_col().w_full().min_w(0).pt(12).gap(8).flex_shrink_0()) { v,list =>
                var start:i64=0;
                while start<visible {
                    let _=v.container(list,kgpui::div(uid()).flex_row().w_full().min_w(0).gap(16).h(53).flex_shrink_0()) { w,row =>
                        market_card(w,row,th,zh,hits[start]);
                        if cols==2 {
                            if start+1<visible { market_card(w,row,th,zh,hits[start+1]); }
                            else { let _=w.child(row,kgpui::div(uid()).flex_1().min_w(0)); }
                        }
                    };
                    start+=cols;
                }
            };
            if hits.len>4 {
                let text=if expanded { str(tr(zh,"收起","Show less")) }
                    else if zh { str("再显示 ",hits.len-4," 个") } else { str("Show ",hits.len-4," more") };
                let _=u.container(section,kgpui::div(uid()).w_full().flex_row().pt(15).flex_shrink_0()) { v,footer =>
                    let _=v.container(footer,kgpui::div(uid()).px(8).h(28).rounded(7).flex_row().items_center()
                        .hover(th.bg_hover).pressed(th.bg_active).on_click(MARKET_MORE+group),
                        str(if expanded { "Collapse " } else { "Show more " },market_group_name(group,false))) { w,button =>
                        let _=el_nowrap(w,button,text,14,if th.dark { c_rgb(0xbbbbbb) } else { th.ink_muted });
                    };
                };
            }
        };
        groups++;
    }
    if groups==0 { let _=el_text(ui,parent,tr(zh,"没有匹配的插件或技能","No matching plugins or skills"),14,th.ink_muted); }
}

fn market_preview(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,item:MarketItem) {
    let zh=app.zh_locale;
    let name=market_skill(item,market.skill);
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().gap(10)) { u,r =>
        let _=el_label_grow(u,r,name,15,th.ink_primary,500);
        let _=el_pill_btn(u,r,tr(zh,"返回","Back"),ICON_CLOSE,th,MARKET_CANCEL,false,false,26,"Close skill preview");
    };
    if market.pid>=0 {
        let _=el_text(ui,parent,tr(zh,"正在从 GitHub 读取技能文档…","Fetching skill document from GitHub…"),13,th.ink_muted);
    } else if market.installed {
        let _=el_text(ui,parent,str(tr(zh,"已安装至 ","Installed in "),"~/.kwrok/skills/",name,"/SKILL.md"),14,th.ink_secondary,400,false);
        let _=el_text(ui,parent,str(tr(zh,"加载后会在当前对话中填入 ","Load will fill the current chat with "),"/skill ",name,
            tr(zh,"，由你确认后发送。",". Review it before sending.")),13,th.ink_muted,400,false);
        market_button(ui,parent,th,uid(),MARKET_APPLY,tr(zh,"加载到对话","Load into chat"),"Load installed skill into chat");
    } else if market.failed {
        let _=el_text(ui,parent,tr(zh,"无法读取该版本的兼容 SKILL.md。请检查网络，或在来源仓库中查看。","Could not retrieve a compatible SKILL.md at this revision. Check your connection or inspect the source."),14,th.danger,400,false);
    } else if market.preview_ready {
        let _=el_text(ui,parent,tr(zh,"以下为第三方技能原文。安装后，名称和描述会进入模型上下文，智能体可以读取并遵循文档里的指令。请先审阅来源和全部内容。","Third-party instructions follow. The model will see the name and description and may read and follow the instructions. Review the source and full document before installing."),14,th.ink_secondary,400,false);
        let _=ui.container(parent,settings_card(th).px(14).py(12)) { u,card =>
            let _=el_text(u,card,market.reply,13,th.ink_secondary,400,false);
        };
        let _=el_text(ui,parent,str(tr(zh,"只安装文档至 ","Document destination "),"~/.kwrok/skills/",name,"/SKILL.md"),13,th.ink_muted,400,false);
        market_button(ui,parent,th,uid(),MARKET_INSTALL,tr(zh,"信任并安装技能文档","Trust and install skill document"),"Trust and install skill document");
    }
}

fn build_market_detail(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let item=market.items[market.detail];
    let xai=item.group>=MARKET_GROUPS;
    let linked=market.from_listing>=0;
    let _=ui.container(parent,kgpui::div(uid()).w_full().min_w(0).flex_row().items_center().gap(10)) { u,r =>
        let _=el_pill_btn(u,r,if linked { tr(zh,"返回详情","Back to details") } else { tr(zh,"返回市场","Back") },
            ICON_ARROW_LEFT,th,MARKET_BACK,false,false,28,if linked { "Back to listing" } else { "Back to marketplace" });
        let _=u.child(r,kgpui::div(uid()).flex_1().min_w(0));
        market_button(u,r,th,uid(),MARKET_SOURCE,if market_local(item) { tr(zh,"打开目录","Open folder") } else if xai { tr(zh,"查看源码","View source") } else { tr(zh,"官方详情","Official listing") },"Open official listing");
    };
    let _=ui.container(parent,kgpui::div(uid()).w_full().min_w(0).flex_row().items_center().gap(12)) { u,r =>
        market_monogram(u,r,item);
        let _=el_label_grow(u,r,market_text(item.title),19,th.ink_primary,500);
    };
    let _=el_text(ui,parent,market_summary(item,zh),14,th.ink_secondary,400,false);
    if !xai {
        let _=el_text(ui,parent,tr(zh,"这是外部目录条目。官方详情在浏览器中打开，无法直接安装到 Kwork。","This external listing opens in the browser and cannot be installed directly in Kwork."),14,th.ink_secondary,400,false);
        let related=market_related(item);
        if related>=0 {
            let _=el_text(ui,parent,tr(zh,"Kwork 市场另有相关技能包，安装前可逐项预览。","Kwork Marketplace has a separate skill package. Review each skill before installing."),14,th.ink_secondary,400,false);
            market_button(ui,parent,th,uid(),MARKET_RELATED,tr(zh,"查看可安装技能","View installable skills"),
                str("View Kwork Marketplace skills for ",market_text(item.title)));
        }
        return;
    }
    // Keep the pinned source actionable. Show its immutable revision for
    // repos whose owner is also a host brand, without aliasing that owner.
    if str_starts_with(market_text(item.path),"cursor/") {
        let _=el_text(ui,parent,str("GitHub · ",market_text(item.sha)),13,th.ink_muted,400,false);
    } else {
        let _=el_text(ui,parent,market_source(item),13,th.ink_muted,400,false);
    }
    if item.skills.len==0 {
        let _=el_text(ui,parent,tr(zh,"此版本没有可单独预览的固定版本技能文档。","No individually pinned skill documents are available for this version."),14,th.ink_muted,400,false);
        return;
    }
    if market.skill>=0 { market_preview(ui,parent,app,th,item); return; }
    if item.group>MARKET_GROUPS {
        let src=market_group_name(item.group,zh);
        let label=if market_local(item) { tr(zh,"预览会读取本机技能文档。","Preview reads a local skill document.") }
            else { tr(zh,"预览会下载固定版本的技能文档。","Preview fetches a pinned skill document.") };
        let _=el_text(ui,parent,str(src," · ",label,tr(zh," 安装仅保存 SKILL.md，不运行插件脚本。"," Installation saves only SKILL.md and does not execute plugin scripts.")),14,th.ink_secondary,400,false);
    } else {
    let _=el_text(ui,parent,tr(zh,"来源为 xAI 公开插件目录。预览只从 GitHub 下载指定版本的单个 SKILL.md。安装文档不会运行脚本、连接 MCP 或安装整个插件，依赖其他文件或服务的技能可能无法独立使用。","Listed in the public xAI catalog. Preview fetches one pinned SKILL.md from GitHub. Installing the document does not run scripts, connect MCP servers or install the full plugin. Some skills require additional files or services."),14,th.ink_secondary,400,false);
    }
    let _=ui.container(parent,settings_card(th)) { u,card =>
        for i in 100 {
            let name=market_skill(item,i);
            if name.len==0 { break; }
            if i>0 { settings_divider(u,card,th); }
            let _=u.container(card,kgpui::div(uid()).flex_row().items_center().gap(8).w_full().min_w(0).h(48).px(12).flex_shrink_0()) { v,r =>
                let _=el_label_grow(v,r,name,14,th.ink_primary);
                if market_already_installed(app,name) {
                    let _=el_nowrap(v,r,tr(zh,"已有同名技能","Name in use"),13,th.ink_muted);
                } else {
                    let _=el_pill_btn(v,r,tr(zh,"预览","Preview"),ICON_BOOK,th,MARKET_PREVIEW+i,false,false,26,str("Preview skill ",name));
                }
            };
        }
    };
}
