namespace kgame;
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
let MARKET_PACKAGE:i64=88500050;
let MARKET_PREVIOUS_DOC:i64=88500051;
let MARKET_NEXT_DOC:i64=88500052;
let MARKET_CONNECT:i64=88500053;
let MARKET_SHOW_SKILLS:i64=88500054;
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
    description:i64= -1,
    repo:Span, documents:Span, server:Span, endpoint:Span,
    game_group:i64= -1,
}
root struct CustomizeMarket {
    panel:InstalledPanel=InstalledPanel {..},
    items:MarketItem[>..<],
    packages:i64[>..<],
    gallery:i64[>..<],
    game_tools:i64[>..<],
    all_skills:bool=false,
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
    creating:bool=false,
    expanded:i64=0,
    game_preview:GamePreview=GamePreview {..},
    filter:i64=0,
    detail:i64= -1,
    from_listing:i64= -1,
    skill:i64= -1,
    pid:i64= -1,
    deadline:i64=0,
    stdout_done:bool=false,
    stderr_done:bool=false,
    reply:u8[>..],
    // Only the current document is rendered. The package keeps the exact
    // bytes of every reviewed document until confirmation or cancellation.
    pending:i64[>..<],
    documents:Span[>..<],
    contents:u8[>..],
    selected:i64=0,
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
            market.items.push(MarketItem {group:group,title:fields[0],path:fields[1],sha:fields[2],sub:fields[3],skills:fields[4],components:fields[5],icon:icon,..});
        }
        col=0;
    }
}

// Reviewed public package metadata, in the same order as the public directory.
// A mismatched path never inherits another publisher's files or endpoint.
// A row without a pinned, compatible component remains directory-only.
let MARKET_BINDINGS:const u8[:]=embed_file("../assets/market-packages.tsv");
fn market_bind_sources(count:i64) {
    let base=market.bytes.len;
    market.bytes.append(MARKET_BINDINGS);
    var fields:Span[7]=[Span {0,0};7];
    var row=0;
    var col=0;
    var start=0;
    for i in MARKET_BINDINGS.len {
        let c=MARKET_BINDINGS[i];
        if c!='\n' && c!='\t' { continue; }
        if col<7 { fields[col]=Span {base+start,i-start}; }
        start=i+1;
        col++;
        if c=='\t' { continue; }
        if row>=count { return; }
        if (col==5 || col==7) && market_text(fields[0])==market_text(market.items[row].path) &&
           market_path(market_text(fields[1])) && market_sha(market_text(fields[2])) {
            market.items[row].repo=fields[1];
            market.items[row].sha=fields[2];
            market.items[row].skills=fields[3];
            market.items[row].documents=fields[4];
            if col==7 && kar_valid_id(market_text(fields[5])) && str_starts_with(market_text(fields[6]),"https://") {
                market.items[row].server=fields[5];
                market.items[row].endpoint=fields[6];
            }
        }
        row++;
        col=0;
    }
}

fn market_has_skill(item:MarketItem,name:const u8[:]) -> bool {
    let names=market_text(item.skills);
    var start=0;
    for i in 0..names.len+1 {
        if i<names.len && names[i]!=',' { continue; }
        if i>start && names[start..i]==name { return true; }
        start=i+1;
    }
    false
}

// A second source may publish additional skills or its own MCP endpoint.
// Keep both revisions separate so previews and receipts stay unambiguous.
fn market_adds_components(item:MarketItem,curated:MarketItem) -> bool {
    if item.endpoint.len>0 { return true; }
    for i in 100 {
        let name=market_skill(item,i);
        if name.len==0 { break; }
        if !market_has_skill(curated,name) { return true; }
    }
    false
}

fn market_build_gallery(count:i64) {
    market.gallery.clear();
    for i in count {
        let item=market.items[i];
        if str_contains_ci(market_text(item.title),"Cursor") { continue; }
        if item.related>=0 && market_match(market.items[item.related],"") &&
           !market_adds_components(item,market.items[item.related]) { market.gallery.push(item.related); }
        else if item.skills.len>0 || item.endpoint.len>0 { market.gallery.push(i); }
    }
    for i in market.packages {
        let item=market.items[i];
        if !market_match(item,"") { continue; }
        var found=false;
        for idx in market.gallery {
            if idx==i || market.items[idx].related==i || market_title(market.items[idx])==market_title(item) { found=true; break; }
        }
        if !found { market.gallery.push(i); }
    }
    // Select only installable entries. Keep their original indices, pinned
    // sources and receipts so this view never changes an existing install.
    market.game_tools.clear();
    for name in game_featured {
        for i in market.gallery {
            if market_title(market.items[i])!=name { continue; }
            market.items[i].game_group=0;
            market.game_tools.push(i);
            break;
        }
    }
    for i in market.gallery {
        let item=market.items[i];
        if item.game_group==0 { continue; }
        let group=market_game_group(market_title(item));
        if group<0 { continue; }
        market.items[i].game_group=group;
        market.game_tools.push(i);
    }
}

let game_featured=["Unity","Figma","Playwright","Sentry","Datadog","Supabase","Browserstack","GitHub","ElevenLabs"];

fn market_game_group(name:const u8[:]) -> i64 {
    for tool in game_featured { if name==tool { return 0; } }
    for tool in ["Chrome DevTools","Chrome Devtools for Agents","Browser Use","Postman","Jam","Meticulous",
                 "NVIDIA TAO","Nvidia Skills","AMD","Roboflow","GitLab","Superpowers","React Doctor","Browserbase"] {
        if name==tool { return 1; }
    }
    for tool in ["Cloudflare","Netlify","Railway","Vercel","PubNub","Cloudinary","MongoDB","MongoDB Atlas","Neon"] {
        if name==tool { return 2; }
    }
    for tool in ["Expo","GSAP","Motion","Remotion","Modern Web Guidance","Dart and Flutter","Meta Reality Labs"] {
        if name==tool { return 8; }
    }
    for tool in ["Artlist","Cartesia","Excalidraw","fal","HTML/CSS to Image","Krea","OpenArt","Runway","Streamline Icons","tldraw","VideoGen"] {
        if name==tool { return 11; }
    }
    -1
}

fn market_section_name(group:i64,zh:bool) -> const u8[:] {
    if market.filter<=2 {
        if group==0 { return tr(zh,"游戏开发精选","Game development essentials"); }
        if group==1 { return tr(zh,"开发与测试","Development and testing"); }
        if group==2 { return tr(zh,"游戏后端与部署","Game services and deployment"); }
        if group==8 { return tr(zh,"动画与跨平台开发","Animation and cross-platform development"); }
        if group==11 { return tr(zh,"美术与音频","Art and audio"); }
    }
    market_group_name(group,zh)
}

fn load_market_catalog() {
    if market.items.len>0 { return; }
    for i in MARKET_GROUPS { market_rows(i,cursor_group_data(i)); }
    let first=market.items.len;
    market_bind_sources(first);
    market_rows(MARKET_GROUPS,xai_market_data());
    // Preserve source indices for installation, receipts and detail actions.
    // Imported catalogs never acquire the built-in package's name or icon.
    market.packages.clear();
    for d in market_descriptions.len {
        for i in first..market.items.len {
            if market_text(market.items[i].title)!=market_descriptions[d].slug { continue; }
            market.items[i].description=d;
            market.packages.push(i);
            break;
        }
    }
    for i in first..market.items.len {
        if market.items[i].description<0 { market.packages.push(i); }
    }
    // Keep source matching and URL validation off the render path.
    for i in market.items.len {
        if market.items[i].group>=MARKET_GROUPS { break; }
        let related=market_related(market.items[i]);
        market.items[i].related=related;
    }
    market_build_gallery(first);
}

fn market_group_name(i:i64,zh:bool) -> const u8[:] {
    if i>MARKET_GROUPS { return market_text(market.libraries[i-MARKET_GROUPS-1].name); }
    let cn=["精选","开发者工具","基础设施","安全","智能体技能与记忆","DevOps","数据库","可观测性","语言和框架",
        "效率工具","金融","设计与媒体","营销","数据与分析","销售","研究","商业与运营","通信","旅行与生活","其他插件","kgame 市场"];
    let en=["Featured","Developer Tools","Infrastructure","Security","Agent Skills & Memory","DevOps","Databases",
        "Observability","Languages & Frameworks","Productivity","Finance","Design & Media","Marketing","Data & Analytics",
        "Sales","Research","Business & Operations","Communication","Travel & Lifestyle","Other Plugins","kgame Marketplace"];
    tr(zh,cn[i],en[i])
}

fn market_title(item:MarketItem) -> const u8[:] {
    if item.description>=0 { return market_descriptions[item.description].title; }
    market_text(item.title)
}
fn market_category(item:MarketItem) -> i64 {
    if item.description>=0 { return market_descriptions[item.description].category; }
    if item.group==MARKET_GROUPS { return MARKET_GROUPS-1; }
    item.group
}

fn market_summary(item:MarketItem,zh:bool) -> const u8[:] {
    if item.description>=0 {
        let d=market_descriptions[item.description];
        return tr(zh,d.zh,d.en);
    }
    if item.group==MARKET_GROUPS {
        let text=market_text(item.components);
        if item.skills.len==0 { return tr(zh,"MCP 服务器","MCP server"); }
        if str_starts_with(text,"observability") || str_starts_with(text,"monitoring") { return market_group_name(7,zh); }
        if str_starts_with(text,"productivity") { return market_group_name(9,zh); }
        if str_starts_with(text,"database") { return market_group_name(6,zh); }
        if str_starts_with(text,"deployment") { return tr(zh,"部署","Deployment"); }
        if str_starts_with(text,"media") { return market_group_name(11,zh); }
        if str_starts_with(text,"data") { return market_group_name(13,zh); }
        if str_starts_with(text,"security") { return market_group_name(3,zh); }
        return market_group_name(1,zh);
    }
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
    if item.group<=MARKET_GROUPS && str_contains_ci(q,"cursor") { return false; }
    if item.group<MARKET_GROUPS && str_contains_ci(market_text(item.title),"Cursor") { return false; }
    if item.group>=MARKET_GROUPS && item.skills.len==0 &&
       !(item.group==MARKET_GROUPS && mcp_install_available(market_text(item.title))) { return false; }
    // A manifest may mention MCP while requiring the user to provide a
    // server configuration. Only a preset offers an installation action.
    if item.group<MARKET_GROUPS && q.len==3 && str_contains_ci(q,"MCP") { return item.endpoint.len>0; }
    if item.group==MARKET_GROUPS && q.len==3 && str_contains_ci(q,"MCP") {
        return mcp_install_available(market_text(item.title));
    }
    let path=market_text(item.path);
    let searchable=if str_starts_with(path,"cursor/") { path[7..] } else { path };
    q.len==0 || str_contains_ci(market_text(item.title),q) || str_contains_ci(market_title(item),q) ||
        ((item.group>MARKET_GROUPS || !str_contains_ci(searchable,"cursor")) && str_contains_ci(searchable,q)) ||
        str_contains_ci(market_text(item.skills),q) || str_contains_ci(market_text(item.components),q) ||
        (item.group==MARKET_GROUPS && (str_contains_ci(market_group_name(item.group,true),q) ||
            str_contains_ci(market_group_name(item.group,false),q))) ||
        str_contains_ci(market_group_name(market_category(item),true),q) || str_contains_ci(market_group_name(market_category(item),false),q) ||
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
// Sections belong to the selected source. Only the explicit external
// directory view can include entries that cannot be installed in kgame.
fn market_section_matches(group:i64,q:const u8[:],out:i64[>..<]&) {
    out.clear();
    if market.filter==1 {
        for i in market.items.len {
            let item=market.items[i];
            if item.group>=MARKET_GROUPS { break; }
            if market_game_group(market_title(item))==group && market_match(item,q) { out.push(i); }
        }
    } else if group>MARKET_GROUPS {
        if market.filter==0 || market.filter==group-MARKET_GROUPS+2 { market_matches(group,q,out); }
    } else if group<MARKET_GROUPS && market.filter==0 {
        for i in market.game_tools {
            let item=market.items[i];
            if item.game_group!=group { continue; }
            if market_match(item,q) || str_contains_ci(market_section_name(group,true),q) ||
               str_contains_ci(market_section_name(group,false),q) { out.push(i); }
            else if item.related>=0 && market_match(market.items[item.related],q) { out.push(item.related); }
        }
    } else if group<MARKET_GROUPS && market.filter==2 {
        for i in market.packages {
            let item=market.items[i];
            if market_game_group(market_title(item))==group && market_match(item,q) { out.push(i); }
        }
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
    market_at(item.skills,idx)
}
fn market_at(values:Span,idx:i64) -> const u8[:] {
    let skills=market_text(values);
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
fn market_install_source(item:MarketItem) -> u8[>..] {
    if item.repo.len==0 { return market_source(item); }
    str("https://github.com/",market_text(item.repo),"/tree/",market_text(item.sha))
}

fn market_source_label(item:MarketItem) -> u8[>..] {
    let sha=market_text(item.sha);
    if market_local(item) || !market_sha(sha) { return market_source(item); }
    let repo=if item.repo.len>0 { market_text(item.repo) } else { market_text(item.path) };
    if str_contains_ci(repo,"cursor") { return str("GitHub · ",sha[..12]); }
    str(repo," · ",sha[..12])
}

fn market_raw_url(item:MarketItem,idx:i64) -> u8[>..] {
    let skill=market_skill(item,idx);
    if item.repo.len>0 {
        let file=market_at(item.documents,idx);
        if !market_slug(skill) || !market_path(file) || path_basename(file)!="SKILL.md" { return str(""); }
        return str("https://raw.githubusercontent.com/",market_text(item.repo),"/",market_text(item.sha),"/",file);
    }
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
    env("KGAME_MARKET_OFFLINE",value) && str_eq(value,"1")
}
fn stop_customize_market() {
    market.game_preview=GamePreview {..};
    if market.pid>=0 {
        let _=proc_kill(market.pid,9);
        let _=proc_wait(market.pid);
        proc_close(market.pid);
        market.pid= -1;
    }
    market.skill= -1;
    market.reply.clear();
    market.pending.clear();
    market.documents.clear();
    market.contents.clear();
    market.selected=0;
    market.preview_ready=false;
    market.installed=false;
    market.failed=false;
}

fn market_begin_preview(item:MarketItem,idx:i64,now:i64) -> bool {
    if !market_document(item,idx) { return false; }
    stop_customize_market();
    market_fetch_document(item,idx,now)
}

fn market_fetch_document(item:MarketItem,idx:i64,now:i64) -> bool {
    market.reply.clear();
    market.preview_ready=false;
    market.failed=false;
    if market_local(item) { return market_local_preview(item,idx); }
    let url=market_raw_url(item,idx);
    if url.len==0 { return false; }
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

fn market_show_document(index:i64) -> bool {
    if market.documents.len!=market.pending.len || index<0 || index>=market.documents.len { return false; }
    let doc=market.documents[index];
    market.selected=index;
    market.skill=market.pending[index];
    market.reply.clear();
    market.reply.append(market.contents[doc.start..doc.start+doc.len]);
    true
}

// One bounded curl at a time. A failed or cancelled package never publishes
// its earlier documents. Local packages follow the same validation path.
fn market_fetch_package(item:MarketItem,now:i64) {
    while market.documents.len<market.pending.len {
        if market.preview_ready {
            market.documents.push(Span {market.contents.len,market.reply.len});
            market.contents.append(market.reply);
            if market.documents.len==market.pending.len {
                let _=market_show_document(0);
                return;
            }
        }
        let idx=market.pending[market.documents.len];
        if !market_fetch_document(item,idx,now) {
            market.skill=idx;
            market.failed=true;
        }
        if !market.preview_ready { return; }
    }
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
            else if market.pending.len>0 { market_fetch_package(item,now); }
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
    str("Kgame Market 1\n",name,"\n",data.len,"\n",data,"\n")
}
fn market_receipt_origin(dir:const u8[:],name:const u8[:],data:const u8[:]) -> u8[>..] {
    let current=str(dir,"/.kgame-market");
    let legacy=stat_kind(current,false)==0;
    let path=if legacy { str(dir,"/.",v3_storage_slug(),"-market") } else { str(current) };
    var receipt:u8[>..]=[];
    if stat_kind(path,false)!=1 || stat_size(path,false)>SKILL_MAX_BYTES+8192 || !read_file(path,receipt) { return str(""); }
    let prefix=if legacy { str(v3_storage_title()," Market 1\n",name,"\n",data.len,"\n",data,"\n") }
        else { market_receipt(name,data) };
    if receipt.len<=prefix.len || !str_starts_with(receipt,prefix) { return str(""); }
    str(receipt[prefix.len..])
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
    let receipt=str(stage,"/.kgame-market");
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

// A matching name alone might be a project override, a manual installation
// or the same skill from another revision. Never claim it for this package.
fn market_component(app:AppState&,name:const u8[:],source:const u8[:]) -> i64 {
    for i in app.skills.len {
        let skill=app.skills[i];
        if app.txt(skill.name)!=name { continue; }
        if skill.from_market && app.txt(skill.market_origin)==source { return i; }
        return -2;
    }
    -1
}
fn market_begin_package(app:AppState&,item:MarketItem,now:i64) -> bool {
    if market.skill>=0 || !market_document(item,0) { return false; }
    stop_customize_market();
    discover_skills(app,str(active_worktree_dir(app)));
    let source=market_install_source(item);
    for i in 100 {
        let name=market_skill(item,i);
        if name.len==0 { break; }
        let existing=market_component(app,name,source);
        if existing>=0 { continue; }
        if existing== -2 {
            stop_customize_market();
            show_toast(app,str(tr(app.zh_locale,"已有同名技能，请单独选择其他技能 · ","Name in use. Choose individual skills instead · "),name),true,now);
            return true;
        }
        market.pending.push(i);
    }
    if market.pending.len==0 { return false; }
    if market.pending.len>market_free_slots(app) {
        stop_customize_market();
        show_toast(app,tr(app.zh_locale,"技能数量超出上限，请单独选择技能","Skill limit exceeded. Select individual skills."),true,now);
        return true;
    }
    market_fetch_package(item,now);
    app.reset_changes_scroll=true;
    true
}

fn market_install(app:AppState&,item:MarketItem,now:i64) -> bool {
    if !market.preview_ready || market.pid>=0 || !market_document(item,market.skill) { return false; }
    if market.pending.len==0 {
        market.pending.push(market.skill);
        market.documents.push(Span {0,market.reply.len});
        market.contents.append(market.reply);
    }
    if market.documents.len!=market.pending.len { return false; }
    let source=market_install_source(item);
    var home:u8[>..]=[];
    discover_skills(app,str(active_worktree_dir(app)));
    if !env("HOME",home) || home.len<=1 || home[0]!='/' || source.len==0 || market.pending.len>market_free_slots(app) {
        show_toast(app,tr(app.zh_locale,"无法安装，请检查技能数量上限和主目录","Check the skill limit and home directory"),true,now);
        return true;
    }
    for idx in market.pending {
        let name=market_skill(item,idx);
        if !market_document(item,idx) || market_already_installed(app,name) || stat_kind(str(home,"/.kwrok/skills/",name),false)!=0 {
            show_toast(app,str(tr(app.zh_locale,"目标已存在或不可用 · ","Destination in use or unavailable · "),name),true,now);
            return true;
        }
    }
    var published=0;
    for i in market.pending.len {
        let doc=market.documents[i];
        let name=market_skill(item,market.pending[i]);
        if !market_install_document(home,name,market.contents[doc.start..doc.start+doc.len],source) { break; }
        published++;
    }
    discover_skills(app,str(active_worktree_dir(app)));
    var verified=published==market.pending.len;
    for i in published {
        let name=market_skill(item,market.pending[i]);
        let slot=market_installed_index(app,name,home);
        if slot<0 || app.txt(app.skills[slot].market_origin)!=source { verified=false; break; }
    }
    if !verified {
        // Archive only our own unchanged writes. Keep concurrent edits and
        // preexisting installations, even if a later write failed.
        var restored=true;
        for i in published {
            let doc=market.documents[i];
            let name=market_skill(item,market.pending[i]);
            let path=str(home,"/.kwrok/skills/",name,"/SKILL.md");
            if !market_archive_document(home,name,path,market.contents[doc.start..doc.start+doc.len],source) { restored=false; }
        }
        discover_skills(app,str(active_worktree_dir(app)));
        show_toast(app,if restored { tr(app.zh_locale,"未能安装，请检查目录权限和技能冲突","Install failed. Check permissions and skill conflicts.") }
            else { tr(app.zh_locale,"部分文件已更改，未能全部撤回，请检查管理页","Some files changed during installation. Check remaining skills in Manage.") },true,now);
        return true;
    }
    market.preview_ready=false;
    market.installed=true;
    app.reset_changes_scroll=true;
    true
}

fn market_open(app:AppState&,manage:bool) {
    mcp_reset_install();
    stop_customize_market();
    load_market_catalog();
    if !market.sources_loaded { market_read_sources(); }
    market.detail= -1;
    market.from_listing= -1;
    market.list_y=0;
    market.save_list=false;
    market.restore_list=false;
    market.managing=manage;
    market.creating=false;
    market.game_preview=GamePreview {..};
    market.panel=InstalledPanel {..};
    market.adding=false;
    market.forget= -1;
    market.expanded=0;
    market.filter=if manage { 0 } else { GAME_MARKET_ONLY };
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
    if market.game_preview.choice!=0 && market.game_preview.worktree!=app.active_worktree_id {
        market.game_preview=GamePreview {..};
    }
    if shared_search_busy(app) { market.restore_query=true; return; }
    if market.restore_query {
        editor_set(ED_SEARCH,market.query);
        market.restore_query=false;
    } else if !str_eq(ed_search.text,market.query) {
        market.query.clear();
        market.query.append(ed_search.text);
        market.expanded=0;
        market.game_preview=GamePreview {..};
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
    if app.top_view==TopView.Customize && market.game_preview.reveal {
        market.game_preview.reveal=false;
        tree.reveal(GAME_PREVIEW_NODE);
    }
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
    if act==MARKET_ADD { market.game_preview=GamePreview {..}; }
    if market.adding || act==MARKET_ADD { return market_sources_action(app,act,now); }
    if act==MARKET_MANAGE || act==MARKET_BROWSE {
        market_open(app,act==MARKET_MANAGE);
        return true;
    }
    if act==MARKET_CLEAR {
        editor_set(ED_SEARCH,"");
        market.query.clear();
        market.expanded=0;
        market.game_preview=GamePreview {..};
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
        if act==MARKET_SHOW_SKILLS && item.skills.len>0 {
            market.all_skills=!market.all_skills;
            return true;
        }
        if act==MARKET_CONNECT && market.filter!=1 && item.endpoint.len>0 && item.server.len>0 {
            let name=str(market_text(item.server));
            let url=str(market_text(item.endpoint));
            market_open(app,true);
            customize_select_tab(app,1);
            if mcp_server_index(app,name)<0 {
                let err=mcp_prepare_import(app,str("{\"mcpServers\":{\"",name,"\":{\"url\":\"",url,"\"}}}"));
                if err.len>0 { show_toast(app,err,true,now); }
            }
            return true;
        }
        if act==MARKET_RELATED {
            if market.skill>=0 || market.from_listing>=0 { return false; }
            let next=market_related(item);
            if next<0 { return false; }
            market.from_listing=market.detail;
            market.detail=next;
            market.all_skills=false;
            app.reset_changes_scroll=true;
            return true;
        }
        if act==MARKET_SOURCE {
            let url=if market.filter==1 { market_source(item) } else { market_install_source(item) };
            var out:u8[>..]=[];
            var err:u8[>..]=[];
            let unavailable=if market_local(item) { !market_directory_ok(url) } else { market_offline() };
            if url.len==0 || unavailable || run_cmd_sync(["/usr/bin/open",url],"/",out,err,2500)!=0 {
                show_toast(app,tr(app.zh_locale,"无法打开官方页面","Unable to open the official listing"),true,now);
            }
            return true;
        }
        if act>=MARKET_PREVIEW && act<MARKET_PREVIEW+100 {
            if market.skill>=0 || (market.filter==1 && item.group<MARKET_GROUPS) { return false; }
            app.reset_changes_scroll=true;
            return market_begin_preview(item,act-MARKET_PREVIEW,now);
        }
        if act==MARKET_PACKAGE && (market.filter!=1 || item.group>=MARKET_GROUPS) { return market_begin_package(app,item,now); }
        if act==MARKET_PREVIOUS_DOC || act==MARKET_NEXT_DOC {
            if !market_show_document(market.selected+(if act==MARKET_NEXT_DOC { 1 } else { -1 })) { return false; }
            app.reset_changes_scroll=true;
            return true;
        }
        if act==MARKET_INSTALL { return market_install(app,item,now); }
        if act==MARKET_APPLY { return market_apply_installed(app,item,now); }
        return false;
    }
    if (act>=GAME_MARKET_FILTER && act<MARKET_MORE) || (act>=GAME_GENRE_CREATE && act<GAME_GENRE_END) {
        return game_market_action(app,act,now);
    }
    if act>=MARKET_FILTER && act<MARKET_FILTER+3+market.libraries.len {
        market.filter=act-MARKET_FILTER;
        market.expanded=0;
        market.game_preview=GamePreview {..};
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
        market.all_skills=false;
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
        .hover(if active { th.bg_active_hover } else { th.bg_hover }).pressed(th.bg_active)
        .focus_visible(th.focus_ring).on_click(act)
}
fn market_button(ui:kgpui::Elements&,parent:i64,th:Theme,id:i64,act:i64,label:const u8[:],ax:const u8[:]) {
    let _=ui.container(parent,kgpui::div(id).h(28).px(if id==MARKET_MANAGE_NODE { 11.5 } else { 13 }).flex_shrink_0().rounded(14).flex_row().items_center()
        .justify_center().bg(th.ink_primary).hover(th.ink_secondary).pressed(th.ink_muted).focus_visible(th.focus_ring)
        .accessible(kgpui::Role.Button).on_click(act),ax) { u,b =>
        let _=el_nowrap(u,b,label,14,th.bg_canvas,500);
    };
}
fn market_toolbar(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,manage:bool) {
    let zh=app.zh_locale;
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().gap(8).min_w(0).h(28).flex_shrink_0()) { u,row =>
        let _=u.container(row,kgpui::div(MARKET_SEARCH_NODE).flex_row().items_center().flex_1().min_w(0).h(28).px(8).gap(5)
            .rounded(14).border_1().border_color(market_stroke(th,app.active_editor_id==ED_SEARCH))
            .bg(settings_surface(th)).overflow_hidden().accessible(kgpui::Role.Group)
            .on_click(ACT_FOCUS_ED_BASE+ED_SEARCH,false)) { v,box =>
            let _=el_icon(v,box,ICON_SEARCH,14,th.ink_muted);
            let _=v.container(box,kgpui::div(uid()).flex_1().min_w(0).overflow_hidden()) { w,input =>
                if !shared_search_busy(app) {
                    let hint=if market.creating { tr(zh,"搜索游戏类型，或描述你想做的游戏…","Search genres or describe your idea…") }
                        else if !manage && game_genre_library() { tr(zh,"搜索类型，或输入自定义玩法…","Search genres or describe your own game…") }
                        else if !manage && market.filter==GAME_MARKET_ONLY { tr(zh,"搜索游戏模板、类型和制作技能…","Search game templates, genres and skills…") }
                        else if !manage && market.filter==0 { tr(zh,"搜索游戏开发工具、测试和美术资源…","Search game development, testing and art tools…") }
                        else { tr(zh,"搜索插件、技能、MCP…","Search plugins, skills, MCP…") };
                    let _=el_editor_box(w,input,ED_SEARCH,app,th,hint,26,14,rgba(0,0,0,0),false);
                }
            };
            if ed_search.text.len>0 && !shared_search_busy(app) {
                let _=el_icon_btn(v,box,ICON_CLOSE,th,MARKET_CLEAR,false,20,12,"Clear marketplace search");
            }
        };
        if !market.creating { market_button(u,row,th,MARKET_MANAGE_NODE,if manage { MARKET_BROWSE } else { MARKET_MANAGE },
            if manage { tr(zh,"浏览市场","Browse marketplace") } else { tr(zh,"管理","Manage") },
            if manage { "Browse marketplace" } else { "Manage Plugins" }); }
    };
}

fn market_filters(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let _=ui.container(parent,kgpui::div(CUSTOMIZE_SEG_NODE).flex_row().items_center().w_full().min_w(0).gap(8)
        .flex_wrap().flex_shrink_0().accessible(kgpui::Role.Group),"Marketplaces") { u,bar =>
        let games=market.filter==GAME_MARKET_ONLY || game_genre_library();
        let _=u.container(bar,market_chip(GAME_MARKET_FILTER,th,games,GAME_MARKET_FILTER)
            .accessible(kgpui::Role.Tab).aria_selected(games),"Game development") { v,pill =>
            let ink=if games { th.ink_primary } else { th.ink_secondary };
            let _=el_icon(v,pill,ICON_MODEL_CUBE,15,ink);
            let _=el_nowrap(v,pill,tr(zh,"游戏制作","Game development"),14,ink,if games { 500 } else { 400 },NAV_LETTER_SPACING);
        };
        for i in 0..3+market.libraries.len {
            let active=market.filter==i;
            if i==1 && !active { continue; }
            let label=if i==0 { tr(zh,"开发工具","Game tools") } else if i==1 { tr(zh,"第三方目录","External listings") }
                else if i==2 { market_group_name(MARKET_GROUPS,zh) }
                else { market_text(market.libraries[i-3].name) };
            let name=if i==0 { "Game tools" } else if i==1 { "External listings" }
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
        mcp_install_link(u,bar,app,th);
    };
}

fn market_monogram(ui:kgpui::Elements&,parent:i64,item:MarketItem) {
    market_badge(ui,parent,market_title(item),item.icon);
}
fn market_badge(ui:kgpui::Elements&,parent:i64,title:const u8[:],icon:i64,edge:f32=32) {
    let colors=[0x1459c7,0x6224a5,0xdc422a,0x198354,0x483ad8,0x202020,0x3b5375,0x8e2381];
    let bg=if icon>=ICON_COUNT { market_logos[icon-ICON_COUNT].background }
        else if icon==119 { 0x003dff } else if icon==ICON_AGENT_MAIL { 0x2b2c30 }
        else if icon==120 { 0x29292f } else { 0xffffff };
    let _=ui.container(parent,kgpui::div(uid()).w(edge).h(edge).flex_shrink_0().rounded(6)
        .flex_row().items_center().justify_center().bg(c_rgb(bg))) { v,mark =>
        if title=="Microsoft Learn" {
            let squares=[0xf25022,0x7fba00,0x00a4ef,0xffb900];
            let _=v.container(mark,kgpui::div(uid()).flex_col().gap(1)) { w,grid =>
                for r in 2 {
                    let _=w.container(grid,kgpui::div(uid()).flex_row().gap(1)) { x,line =>
                        for c in 2 { let _=x.child(line,kgpui::div(uid()).size(edge*10/32).bg(c_rgb(squares[r*2+c]))); }
                    };
                }
            };
        } else if icon>0 {
            let size=if icon>=ICON_COUNT && market_logos[icon-ICON_COUNT].png { 28 }
                else if icon==ICON_MARKET_FIGMA || icon==ICON_AGENT_MAIL || icon==ICON_COUNT { 23 } else { 20 };
            let _=el_icon(v,mark,icon,edge*size/32,
                c_rgb(if icon==ICON_AGENT_MAIL { 0xffffff } else { 0x181818 }));
        } else {
            var end=if title.len>0 { 1 } else { 0 };
            while end<title.len && (title[end]&0xc0)==0x80 { end++; }
            let _=el_nowrap(v,mark,title[..end],18,c_rgb(colors[(hash(title)%8) as i64]),600);
        }
    };
}

fn market_free_slots(app:AppState&) -> i64 { max(0,SKILL_MAX_COUNT-app.skills.len) }

fn market_skill_counts(app:AppState&,item:MarketItem) -> i64,i64,i64 {
    let source=market_install_source(item);
    let names=market_text(item.skills);
    var start=0;
    var total=0;
    var installed=0;
    var conflicts=0;
    for i in 0..names.len+1 {
        if i<names.len && names[i]!=',' { continue; }
        if i>start {
            let slot=market_component(app,names[start..i],source);
            if slot>=0 { installed++; }
            if slot== -2 { conflicts++; }
            total++;
        }
        start=i+1;
    }
    return total,installed,conflicts;
}
fn market_card_label(zh:bool,item:MarketItem,total:i64,installed:i64,conflicts:i64) -> const u8[:] {
    if item.group<MARKET_GROUPS && market.filter==1 {
        if item.related>=0 { return tr(zh,"查看技能","Skills"); }
        return tr(zh,"外部详情","External");
    }
    if total==0 { return tr(zh,"连接","Connect"); }
    if installed==total { return tr(zh,"技能已安装","Skills installed"); }
    if conflicts+installed==total { return tr(zh,"同名冲突","Name in use"); }
    if installed>0 { return tr(zh,"部分安装","Partial"); }
    tr(zh,"连接","Connect")
}
fn market_card(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,i:i64) {
    let zh=app.zh_locale;
    let item=market.items[i];
    let title=market_title(item);
    let total,installed,conflicts=market_skill_counts(app,item);
    let id=MARKET_ITEM_NODE+i;
    let hot=live_host.state.hover==id || live_host.state.focus==id;
    let _=ui.container(parent,kgpui::div(id).flex_row().flex_1().items_center().min_w(0)
        .h(53).px(8).gap(12).rounded(10).hover(th.bg_hover).pressed(th.bg_active)
        .focus_visible(th.focus_ring).accessible(kgpui::Role.Button).on_click(MARKET_DETAIL+i),
        str(if item.group>MARKET_GROUPS { "Imported plugin: " } else if item.group==MARKET_GROUPS || market.filter!=1 { "kgame Marketplace plugin: " } else { "External listing: " },market_text(item.title))) { v,row =>
        market_monogram(v,row,item);
        let _=v.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0).pt(3).gap(2).overflow_hidden()) { w,col =>
            let _=el_text(w,col,title,14,th.ink_primary,500);
            let _=el_text(w,col,market_summary(item,zh),14,if th.dark { c_rgb(0xbbbbbb) } else { th.ink_muted });
        };
        let _=v.container(row,kgpui::div(uid()).flex_row().items_center().justify_center().px(10).h(24).rounded(12)
            .flex_shrink_0().bg(if hot { th.pill_hover } else if th.dark { c_rgb(0x2a2a2a) } else { th.bg_active })) { w,b =>
            let _=el_nowrap(w,b,market_card_label(zh,item,total,installed,conflicts),14,th.ink_primary,450);
        };
    };
}

fn build_market_entries(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let cols=if width>=610 { 2 } else { 1 };
    let query=trim_slice(market.query);
    var hits:i64[>..<]=[];
    let games=build_game_market(ui,parent,app,th,width,query);
    var groups:i64=0;
    for group in 0..MARKET_GROUPS+1+market.libraries.len {
        market_section_matches(group,query,hits);
        if hits.len==0 { continue; }
        let expanded=(market.expanded & (1 << group))!=0;
        let limit=4;
        let visible=if expanded { hits.len } else { min(hits.len,limit) };
        let _=ui.container(parent,kgpui::div(MARKET_SECTION_NODE+group).flex_col().w_full().min_w(0)
            .pt(if groups>0 { 55 } else if games { 20 } else { 0 }).flex_shrink_0()) { u,section =>
            let _=u.child(section,kgpui::div(uid()).w_full().h(24).pl(8).text_left().text_size(16).font_weight(500)
                .text_color(th.ink_primary).accessible(kgpui::Role.Heading).aria_level(2),market_section_name(group,zh));
            let _=u.container(section,kgpui::div(uid()).flex_col().w_full().min_w(0).pt(12).gap(8).flex_shrink_0()) { v,list =>
                var start:i64=0;
                while start<visible {
                    let _=v.container(list,kgpui::div(uid()).flex_row().w_full().min_w(0).gap(16).h(53).flex_shrink_0()) { w,row =>
                        market_card(w,row,app,th,hits[start]);
                        if cols==2 {
                            if start+1<visible { market_card(w,row,app,th,hits[start+1]); }
                            else { let _=w.child(row,kgpui::div(uid()).flex_1().min_w(0)); }
                        }
                    };
                    start+=cols;
                }
            };
            if hits.len>limit {
                let text=if expanded { str(tr(zh,"收起","Show less")) }
                    else if zh { str("再显示 ",hits.len-limit," 个") } else { str("Show ",hits.len-limit," more") };
                let _=u.container(section,kgpui::div(uid()).w_full().flex_row().pt(15).flex_shrink_0()) { v,footer =>
                    let _=v.container(footer,kgpui::div(MARKET_MORE+group).px(8).h(28).rounded(7).flex_row().items_center()
                        .hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring)
                        .accessible(kgpui::Role.Button).aria_expanded(expanded).on_click(MARKET_MORE+group),
                        str(if expanded { "Collapse " } else { "Show more " },market_section_name(group,false))) { w,button =>
                        let _=el_nowrap(w,button,text,14,if th.dark { c_rgb(0xbbbbbb) } else { th.ink_muted });
                    };
                };
            }
        };
        groups++;
    }
    if groups==0 && !games {
        let empty=if market.filter==GAME_MARKET_ONLY { tr(zh,"没有匹配的游戏模板或技能","No matching game templates or skills") }
            else if market.filter==0 { tr(zh,"没有匹配的模板、插件或技能","No matching templates, plugins or skills") }
            else { tr(zh,"没有匹配的插件或技能","No matching plugins or skills") };
        let _=el_text(ui,parent,empty,14,th.ink_muted);
    }
}

fn market_preview(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,item:MarketItem) {
    let zh=app.zh_locale;
    let name=market_skill(item,market.skill);
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().gap(10)) { u,r =>
        let _=el_label_grow(u,r,name,15,th.ink_primary,500);
        let _=el_pill_btn(u,r,tr(zh,"返回","Back"),ICON_CLOSE,th,MARKET_CANCEL,false,false,26,"Close skill preview");
    };
    let count=market.pending.len;
    if count>1 && market.documents.len==count {
        let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().gap(10)) { u,r =>
            let _=el_label_grow(u,r,str(tr(zh,"技能 ","Skill "),market.selected+1," / ",count),14,th.ink_secondary);
            if market.selected>0 {
                let _=el_pill_btn(u,r,tr(zh,"上一个","Previous"),0,th,MARKET_PREVIOUS_DOC,false,false,26,"Previous package skill");
            }
            if market.selected+1<count {
                let _=el_pill_btn(u,r,tr(zh,"下一个","Next"),0,th,MARKET_NEXT_DOC,false,false,26,"Next package skill");
            }
        };
    }
    if market.pid>=0 {
        let progress=if count>1 { str(" ",market.documents.len+1," / ",count) } else { str("") };
        let _=el_text(ui,parent,str(tr(zh,"正在从 GitHub 读取技能文档…","Fetching skill document from GitHub…"),progress),13,th.ink_muted);
    } else if market.installed {
        let _=el_text(ui,parent,str(tr(zh,"已安装至 ","Installed in "),"~/.kwrok/skills/",name,"/SKILL.md"),14,th.ink_secondary,400,false);
        let _=el_text(ui,parent,str(tr(zh,"加载后会在当前对话中填入 ","Load will fill the current chat with "),"/skill ",name,
            tr(zh,"，由你确认后发送。",". Review it before sending.")),13,th.ink_muted,400,false);
        market_button(ui,parent,th,uid(),MARKET_APPLY,tr(zh,"加载到对话","Load into chat"),"Load installed skill into chat");
    } else if market.failed {
        let _=el_text(ui,parent,tr(zh,"无法读取该版本的兼容 SKILL.md。请检查网络，或在来源仓库中查看。","Could not retrieve a compatible SKILL.md at this revision. Check your connection or inspect the source."),14,th.danger,400,false);
    } else if market.preview_ready {
        let _=el_text(ui,parent,tr(zh,"以下为第三方技能原文。安装后，名称和描述会进入模型上下文，智能体可以读取并遵循文档里的指令。请先审阅来源和全部内容。","Third-party instructions follow. The model will see the name and description and may read and follow the instructions. Review the source and full document before installing."),14,th.ink_secondary,400,false);
        if max(1,count)>market_free_slots(app) {
            let _=el_text(ui,parent,tr(zh,"剩余容量不足，请先在管理页卸载不再使用的技能。","Not enough space. Uninstall unused skills in Manage first."),13,th.ink_muted,400,false);
        } else if count>1 {
            let _=el_text(ui,parent,tr(zh,"所有选中的 SKILL.md 将安装到 ~/.kwrok/skills/。MCP、脚本和依赖需另行配置。","All selected SKILL.md files go to ~/.kwrok/skills/. Configure MCP, scripts and dependencies separately."),13,th.ink_muted,400,false);
            let confirm=if zh { str("信任并安装 ",count," 个技能") } else { str("Trust and install ",count," skills") };
            market_button(ui,parent,th,uid(),MARKET_INSTALL,confirm,"Trust and install package skills");
        } else {
            let _=el_text(ui,parent,str(tr(zh,"只安装文档至 ","Document destination "),"~/.kwrok/skills/",name,"/SKILL.md"),13,th.ink_muted,400,false);
            market_button(ui,parent,th,uid(),MARKET_INSTALL,tr(zh,"信任并安装技能文档","Trust and install skill document"),"Trust and install skill document");
        }
        let _=ui.container(parent,settings_card(th).px(14).py(12)) { u,card =>
            let _=el_text(u,card,market.reply,13,th.ink_secondary,400,false);
        };
    }
}

fn build_market_detail(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let item=market.items[market.detail];
    let package=item.group>=MARKET_GROUPS || (market.filter!=1 && item.repo.len>0);
    let linked=market.from_listing>=0;
    let _=ui.container(parent,kgpui::div(uid()).w_full().min_w(0).flex_row().items_center().gap(10)) { u,r =>
        let _=el_pill_btn(u,r,if linked { tr(zh,"返回详情","Back to details") } else { tr(zh,"返回市场","Back") },
            ICON_ARROW_LEFT,th,MARKET_BACK,false,false,28,if linked { "Back to listing" } else { "Back to marketplace" });
        let _=u.child(r,kgpui::div(uid()).flex_1().min_w(0));
        market_button(u,r,th,uid(),MARKET_SOURCE,if market_local(item) { tr(zh,"打开目录","Open folder") } else if package { tr(zh,"查看源码","View source") } else { tr(zh,"官方详情","Official listing") },"Open official listing");
    };
    let _=ui.container(parent,kgpui::div(uid()).w_full().min_w(0).flex_row().items_center().gap(12)) { u,r =>
        market_monogram(u,r,item);
        let _=el_label_grow(u,r,market_title(item),19,th.ink_primary,500);
    };
    let _=el_text(ui,parent,market_summary(item,zh),14,th.ink_secondary,400,false);
    if !package {
        let _=el_text(ui,parent,tr(zh,"这是外部目录条目。官方详情在浏览器中打开，无法直接安装到 kgame。","This external listing opens in the browser and cannot be installed directly in kgame."),14,th.ink_secondary,400,false);
        let related=market_related(item);
        if related>=0 {
            let _=el_text(ui,parent,tr(zh,"kgame 市场另有相关技能包，安装前可逐项预览。","kgame Marketplace has a separate skill package. Review each skill before installing."),14,th.ink_secondary,400,false);
            market_button(ui,parent,th,uid(),MARKET_RELATED,tr(zh,"查看可安装技能","View installable skills"),
                str("View kgame Marketplace skills for ",market_text(item.title)));
        }
        return;
    }
    let _=el_text(ui,parent,market_source_label(item),13,th.ink_muted,400,false);
    if market.skill>=0 { market_preview(ui,parent,app,th,item); return; }
    let source=market_install_source(item);
    let total,installed,conflicts=market_skill_counts(app,item);
    let available=total-installed-conflicts;
    let slots=market_free_slots(app);
    if total>0 {
        let _=el_text(ui,parent,tr(zh,"安装前可预览技能包，也可单独选择技能。仅安装 SKILL.md，脚本、钩子、命令、子智能体和依赖需另行配置。","Review the package or choose individual skills. Installation includes SKILL.md files only. Scripts, hooks, commands, agents and dependencies require separate setup."),14,th.ink_secondary,400,false);
    }
    if available>slots {
        let message=if slots==0 { str(tr(zh,"技能数量已达上限。请先在管理页卸载不再使用的技能。","Skill limit reached. Uninstall unused skills in Manage first.")) }
            else if zh { str("还可安装 ",slots," 个技能，请在下方逐个选择。") }
            else { str("Room for ",slots," more skills. Choose individual skills below.") };
        let _=el_text(ui,parent,message,13,th.ink_muted,400,false);
    }
    let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().min_w(0).items_center().gap(8).flex_wrap().flex_shrink_0()) { u,row =>
        if available>0 && available<=slots && conflicts==0 {
            let label=if zh { str("安装技能包 · ",available) } else { str("Install skills · ",available) };
            market_button(u,row,th,uid(),MARKET_PACKAGE,label,"Review and install package skills");
        }
        if installed>0 || (available>0 && slots==0) {
            let _=el_pill_btn(u,row,tr(zh,"管理已安装技能","Manage installed skills"),0,th,MARKET_MANAGE,false,false,28,"Manage installed skills");
        }
        if item.endpoint.len>0 {
            let exists=mcp_server_index(app,market_text(item.server))>=0;
            let _=el_pill_btn(u,row,if exists { tr(zh,"管理 MCP","Manage MCP") } else { tr(zh,"安装 MCP","Install MCP") },
                ICON_MCP,th,MARKET_CONNECT,false,false,28,str(if exists { "Manage MCP " } else { "Install MCP " },market_title(item)));
        }
        if item.related>=0 {
            market_button(u,row,th,uid(),MARKET_RELATED,tr(zh,"查看 kgame 版技能包","View kgame package"),
                str("View kgame Marketplace skills for ",market_title(item)));
        }
        if item.group==MARKET_GROUPS {
            let slug=market_text(item.title);
            if mcp_install_available(slug) { mcp_install_button(u,row,app,th,slug); }
            else if str_contains_ci(market_text(item.components),"mcpServers") {
                // This package needs a user-provided definition. Only a
                // preset can go straight to the install confirmation.
                let _=el_pill_btn(u,row,tr(zh,"配置 MCP…","Configure MCP…"),ICON_MCP,th,MCP_OPEN,false,false,28,"Configure MCP");
            }
        }
    };
    if total==0 { return; }
    let _=el_nowrap(ui,parent,str(tr(zh,"技能","Skills"),"  ",total),14,th.ink_secondary,500);
    let _=ui.container(parent,settings_card(th)) { u,card =>
        for i in (if market.all_skills { total } else { min(5,total) }) {
            let name=market_skill(item,i);
            if name.len==0 { break; }
            if i>0 { settings_divider(u,card,th); }
            let _=u.container(card,kgpui::div(uid()).flex_row().items_center().gap(8).w_full().min_w(0).h(48).px(12).flex_shrink_0()) { v,r =>
                let _=el_label_grow(v,r,name,14,th.ink_primary);
                let slot=market_component(app,name,source);
                if slot>=0 {
                    let label=if app.skills[slot].enabled { tr(zh,"已安装","Installed") } else { tr(zh,"已停用","Disabled") };
                    let _=el_nowrap(v,r,label,13,th.ink_muted);
                } else if slot== -2 {
                    let _=el_nowrap(v,r,tr(zh,"已有同名技能","Name in use"),13,th.ink_muted);
                } else {
                    let _=el_pill_btn(v,r,tr(zh,"预览","Preview"),ICON_BOOK,th,MARKET_PREVIEW+i,false,false,26,str("Preview skill ",name));
                }
            };
        }
    };
    if total>5 {
        let label=if market.all_skills { str(tr(zh,"收起","Show less")) }
            else if zh { str("查看另外 ",total-5," 个") } else { str("Show ",total-5," more") };
        let _=el_pill_btn(ui,parent,label,0,th,MARKET_SHOW_SKILLS,false,false,26,"Toggle all skills");
    }
}
