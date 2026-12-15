namespace kwrok;
import kgpui;
import json;
import os;
import std;

// A library is a snapshot. Browsing it after restart must never re-scan
// external drives, contact a remote host, or run a plugin's own code.
let MARKET_ADD:i64=88500024;
let MARKET_PICK_FOLDER:i64=88500025;
let MARKET_REMOVE:i64=88500030;
let MARKET_CONFIRM_REMOVE:i64=88500040;
let MARKET_SOURCE_LIMIT:i64=8;
let MARKET_LIBRARY_LIMIT:i64=128;
let MARKET_INDEX_LIMIT:i64=524288;
struct MarketLibrary { name:Span, root:Span, rows:Span }

fn market_local(item:MarketItem) -> bool {
    item.group>MARKET_GROUPS && item.path.len==0
}
fn market_directory_ok(path:const u8[:]) -> bool {
    var real:u8[>..]=[];
    path.len>1 && path[0]=='/' && stat_kind(path,false)==2 && realpath(path,real) && str_eq(path,real)
}
fn market_local_folder(item:MarketItem) -> u8[>..] {
    let i=item.group-MARKET_GROUPS-1;
    let sub=market_text(item.sub);
    if i<0 || i>=market.libraries.len || !market_path(sub) { return str(""); }
    str(market_text(market.libraries[i].root),"/",sub)
}
fn market_document(item:MarketItem,idx:i64) -> bool {
    if market_local(item) { return market_slug(market_skill(item,idx)) && market_local_folder(item).len>0; }
    market_raw_url(item,idx).len>0
}
fn market_read_regular(path:const u8[:],limit:i64,data:u8[>..]&) -> bool {
    var real:u8[>..]=[];
    if stat_kind(path,false)!=1 || stat_size(path,false)>limit ||
       !realpath(path,real) || !str_eq(path,real) { return false; }
    read_file(path,data) && data.len>0 && data.len<=limit && kgpui::valid_utf8(data)
}
fn market_local_preview(item:MarketItem,idx:i64) -> bool {
    if !market_document(item,idx) { return false; }
    let name=str(market_skill(item,idx));
    let path=str(market_local_folder(item),"/skills/",name,"/SKILL.md");
    stop_customize_market();
    market.skill=idx;
    market.preview_ready=market_read_regular(path,SKILL_MAX_BYTES,market.reply) &&
        market_valid_skill(name,market.reply);
    market.failed=!market.preview_ready;
    if market.failed { market.reply.clear(); }
    true
}

fn market_plain(s:const u8[:],maximum:i64) -> bool {
    if s.len==0 || s.len>maximum { return false; }
    for c in s { if c<32 || c==127 || c=='|' { return false; } }
    true
}
fn market_repository(s:const u8[:]) -> bool {
    if !market_path(s) { return false; }
    var slashes=0;
    for c in s { if c=='/' { slashes++; } }
    slashes==1
}
fn market_github_repo(url:const u8[:]) -> const u8[:] {
    let prefix="https://github.com/";
    if !str_starts_with(url,prefix) { return ""; }
    let end=if url[url.len-4..]==".git" { url.len-4 } else { url.len };
    let repo=url[prefix.len..end];
    if market_repository(repo) { repo } else { "" }
}

// Normalize the public .grok-plugin manifests. Only include a component
// when the index and source refer to the same revision.
fn market_source_rows(raw:const u8[:],index:const u8[:],label:u8[>..]&,rows:u8[>..]&) -> bool {
    var nodes:json::Node[>..]=[];
    var text:u8[>..]=[];
    var index_nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(raw,nodes,text);
    let data,problem=json::parse(index,index_nodes,decoded);
    if err.len>0 || problem.len>0 { return false; }
    let version,ok=json::as_i64(json::member(data,"version"));
    let name=kar_json_field(root,"name");
    if !ok || version!=1 || !market_slug(name) || name.len>48 { return false; }
    let catalog=json::member(root,"plugins");
    guard catalog else { return false; }
    match catalog.val { Arr => {}, _ => { return false; }, }
    let entries=json::member(data,"plugins");
    var plugin=catalog.first;
    var count=0;
    while plugin {
        let title=kar_json_field(plugin,"name");
        let input=json::member(plugin,"source");
        let link=kar_json_field(input,"url");
        let rev=kar_json_field(input,"sha");
        let kind=kar_json_field(input,"type");
        let path=kar_json_field(input,"path");
        let sub=if str_starts_with(path,"./") { path[2..] } else { path[..] };
        let repo=market_github_repo(link);
        let local=kind=="local";
        if !market_slug(title) || (sub.len>0 && !market_path(sub)) { return false; }
        if local {
            if sub.len==0 || rev.len>0 || link.len>0 { return false; }
        } else if kar_json_field(input,"source")!="url" || !market_sha(rev) || repo.len==0 { return false; }
        let components=json::member(entries,title);
        guard components else { return false; }
        if !str_eq(rev,kar_json_field(components,"sha")) { return false; }
        let skills=json::member(json::member(components,"components"),"skills");
        var names:u8[>..]=[];
        if skills {
            match skills.val { Arr => {}, _ => { return false; }, }
            var skill=skills.first;
            var total=0;
            while skill {
                let id=kar_json_field(skill,"name");
                if !market_slug(id) || total>=100 { return false; }
                if total>0 { names.push(','); }
                names.append(id);
                total++;
                skill .= skill.next;
            }
        }
        let desc=kar_json_field(plugin,"description");
        let category=kar_json_field(plugin,"category");
        let summary=if market_plain(desc,512) { desc[..] } else if market_plain(category,80) { category[..] } else { title[..] };
        if count>0 { rows.push('\n'); }
        rows.append(str(title,"|",repo,"|",rev,"|",sub,"|",names,"|",summary));
        count++;
        if count>MARKET_LIBRARY_LIMIT || rows.len>MARKET_INDEX_LIMIT { return false; }
        plugin .= plugin.next;
    }
    label.append(name);
    count>0
}

fn market_validate_rows(rows:const u8[:]) -> bool {
    var count=0;
    var first=0;
    var col=0;
    var local=false;
    for i in 0..rows.len+1 {
        if i<rows.len && rows[i]!='|' && rows[i]!='\n' { continue; }
        let field=rows[first..i];
        if col==0 && !market_slug(field) { return false; }
        if col==1 {
            local=field.len==0;
            if !local && !market_repository(field) { return false; }
        }
        if col==2 && (if local { field.len>0 } else { !market_sha(field) }) { return false; }
        if col==3 && (local || field.len>0) && !market_path(field) { return false; }
        if col==4 && field.len>0 {
            var start=0;
            var total=0;
            for j in 0..field.len+1 {
                if j<field.len && field[j]!=',' { continue; }
                if !market_slug(field[start..j]) || total>=100 { return false; }
                start=j+1;
                total++;
            }
        }
        if col==5 && !market_plain(field,512) { return false; }
        first=i+1;
        col++;
        if i<rows.len && rows[i]=='|' { continue; }
        if col!=6 || count>=MARKET_LIBRARY_LIMIT { return false; }
        col=0;
        count++;
    }
    count>0
}

fn market_storage() -> u8[>..] {
    var home:u8[>..]=[];
    var real:u8[>..]=[];
    if !env("HOME",home) || !realpath(home,real) || real.len<=1 || real[0]!='/' { return str(""); }
    str(real,"/.kwrok")
}
fn market_store_text(s:const u8[:]) -> Span {
    let result=Span {market.bytes.len,s.len};
    market.bytes.append(s);
    result
}
fn market_same_name(label:const u8[:]) -> bool {
    for lib in market.libraries {
        if lib.name.len==label.len && str_contains_ci(market_text(lib.name),label) { return true; }
    }
    false
}
fn market_decode_sources(raw:const u8[:]) -> bool {
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let document,err=json::parse(raw,nodes,decoded);
    if err.len>0 { return false; }
    let v,ok=json::as_i64(json::member(document,"version"));
    if !ok || v!=1 { return false; }
    let entries=json::member(document,"libraries");
    guard entries else { return false; }
    match entries.val { Arr => {}, _ => { return false; }, }
    var n=entries.first;
    while n {
        let name=kar_json_field(n,"name");
        let root=kar_json_field(n,"root");
        let rows=kar_json_field(n,"rows");
        if market.libraries.len>=MARKET_SOURCE_LIMIT || !market_slug(name) || name.len>48 || market_same_name(name) ||
           !market_plain(root,4096) || root[0]!='/' || !market_validate_rows(rows) { return false; }
        let label=market_store_text(name);
        let dir=market_store_text(root);
        let body=Span {market.bytes.len,rows.len};
        market_rows(MARKET_GROUPS+1+market.libraries.len,rows);
        market.libraries.push(MarketLibrary {label,dir,body});
        n .= n.next;
    }
    true
}
fn market_builtins() {
    market.items.clear();
    market.libraries.clear();
    market.bytes.clear();
    load_market_catalog();
}
fn market_read_sources() {
    market.sources_loaded=true;
    market.sources_invalid=false;
    market.sources_hash=0;
    let base=market_storage();
    let file=str(base,"/marketplaces.json");
    if base.len==0 || stat_kind(file,false)==0 { return; }
    var raw:u8[>..]=[];
    if !market_read_regular(file,MARKET_INDEX_LIMIT,raw) || !market_decode_sources(raw) {
        market.sources_invalid=true;
        market_builtins();
        return;
    }
    market.sources_hash=hash(raw);
}

fn market_append_source(out:u8[>..]&,label:const u8[:],folder:const u8[:],rows:const u8[:]) {
    out.append("{\"name\":"); json::format_string(out,label);
    out.append(",\"root\":"); json::format_string(out,folder);
    out.append(",\"rows\":"); json::format_string(out,rows);
    out.push('}');
}
fn market_save_sources(drop:i64,label:const u8[:],folder:const u8[:],rows:const u8[:]) -> bool {
    if market.sources_invalid || market.pid>=0 || market.detail>=0 { return false; }
    let base=market_storage();
    if base.len==0 || (stat_kind(base,false)==0 && !make_dir(base)) || !market_directory_ok(base) { return false; }
    let file=str(base,"/marketplaces.json");
    if stat_kind(file,false)!=0 {
        var prior:u8[>..]=[];
        if !market_read_regular(file,MARKET_INDEX_LIMIT,prior) || hash(prior)!=market.sources_hash { return false; }
    } else if market.sources_hash!=0 { return false; }
    var out=str("{\"version\":1,\"libraries\":[");
    var count=0;
    for i in market.libraries.len {
        if i==drop { continue; }
        let lib=market.libraries[i];
        if count>0 { out.push(','); }
        market_append_source(out,market_text(lib.name),market_text(lib.root),market_text(lib.rows));
        count++;
    }
    if drop<0 {
        if count>=MARKET_SOURCE_LIMIT || !market_slug(label) || label.len>48 || market_same_name(label) ||
           !market_plain(folder,4096) || !market_directory_ok(folder) || !market_validate_rows(rows) { return false; }
        if count>0 { out.push(','); }
        market_append_source(out,label,folder,rows);
    } else if drop>=market.libraries.len { return false; }
    out.append("]}\n");
    if out.len>MARKET_INDEX_LIMIT || !write_file_atomic(file,out) { return false; }
    market_builtins();
    market_read_sources();
    market.forget= -1;
    market.filter=0;
    market.expanded=0;
    !market.sources_invalid
}
fn market_import_folder(folder:const u8[:]) -> bool {
    var root:u8[>..]=[];
    if !realpath(folder,root) || !market_directory_ok(root) { return false; }
    let dir=str(root,"/.grok-plugin");
    var meta:u8[>..]=[];
    var index:u8[>..]=[];
    var rows:u8[>..]=[];
    var label:u8[>..]=[];
    if !market_read_regular(str(dir,"/marketplace.json"),MARKET_INDEX_LIMIT,meta) ||
       !market_read_regular(str(dir,"/plugin-index.json"),MARKET_INDEX_LIMIT,index) ||
       !market_source_rows(meta,index,label,rows) { return false; }
    market_save_sources(-1,label,root,rows)
}

fn market_sources_action(app:AppState&,act:i64,now:i64) -> bool {
    if market.managing || app.customize_tab!=0 || market.detail>=0 { return false; }
    if act==MARKET_ADD && !market.adding {
        app.active_editor_id=ED_NONE;
        market.adding=true;
        market.save_list=true;
        market.forget= -1;
        app.reset_changes_scroll=true;
        return true;
    }
    if !market.adding { return false; }
    if act==MARKET_BACK {
        if market.forget>=0 { market.forget= -1; return true; }
        market.adding=false;
        market.restore_list=true;
        app.reset_changes_scroll=true;
        return true;
    }
    if act==MARKET_FILTER+1 {
        market.adding=false;
        market.forget= -1;
        market.filter=1;
        market.expanded=0;
        app.reset_changes_scroll=true;
        return true;
    }
    if act==MARKET_PICK_FOLDER && !market.sources_invalid && market.libraries.len<MARKET_SOURCE_LIMIT {
        var folder:u8[>..]=[];
        market.forget= -1;
        if !macos_open_folder_panel(folder,tr(app.zh_locale,"选择市场根目录","Choose a marketplace folder"),
            tr(app.zh_locale,"添加","Add")) { return true; }
        return market_add_selection(app,folder,now);
    }
    if act>=MARKET_REMOVE && act<MARKET_REMOVE+market.libraries.len {
        market.forget=act-MARKET_REMOVE;
        return true;
    }
    if market.forget>=0 && act==MARKET_CONFIRM_REMOVE+market.forget {
        if !market_save_sources(market.forget,"","","") {
            show_toast(app,tr(app.zh_locale,"目录已更改或不可写，请重新打开应用","The catalog changed or is read-only. Reopen Kwork."),true,now);
        } else {
            market.list_y=0;
            show_toast(app,tr(app.zh_locale,"已移除市场，已安装的技能不受影响","Marketplace removed. Installed skills are unchanged."),false,now);
        }
        return true;
    }
    false
}
fn market_add_selection(app:AppState&,folder:const u8[:],now:i64) -> bool {
    if !market.adding || app.top_view!=TopView.Customize || market.detail>=0 || market.managing { return false; }
    if !market_import_folder(folder) {
        show_toast(app,tr(app.zh_locale,"无法添加市场，请检查目录格式、名称是否重复和写入权限","Check the catalog format, duplicate name and write access."),true,now);
        return true;
    }
    market.adding=false;
    market.save_list=false;
    market.restore_list=false;
    market.filter=2+market.libraries.len;
    editor_set(ED_SEARCH,"");
    market.query.clear();
    app.active_editor_id=ED_NONE;
    app.reset_changes_scroll=true;
    true
}

fn build_market_sources(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let _=el_pill_btn(ui,parent,tr(zh,"返回市场","Back to marketplace"),ICON_ARROW_LEFT,th,MARKET_BACK,false,false,28,"Back to marketplace");
    let _=el_nowrap(ui,parent,tr(zh,"添加市场","Add marketplace"),17,th.ink_primary,500);
    let _=ui.container(parent,settings_card(th).p(14).gap(12)) { u,card =>
        let _=el_text(u,card,tr(zh,"选择包含 .grok-plugin 文件夹的本机目录。Kwork 会读取 marketplace.json 和 plugin-index.json，支持本地插件及固定版本的 GitHub 仓库。","Choose a local folder containing .grok-plugin/marketplace.json and plugin-index.json. Local plugins and pinned GitHub repositories are supported."),14,th.ink_primary,400,false);
        let _=el_text(u,card,tr(zh,"只导入目录信息。预览后可单独安装技能文档。","Only catalog metadata is imported. Preview skill documents before installing them individually."),13,th.ink_secondary,400,false);
        if market.sources_invalid {
            let _=el_text(u,card,tr(zh,"无法读取本机市场列表，请检查 ~/.kwrok/marketplaces.json。","Cannot read ~/.kwrok/marketplaces.json."),14,th.danger,400,false);
        } else if market.libraries.len<MARKET_SOURCE_LIMIT {
            market_button(u,card,th,uid(),MARKET_PICK_FOLDER,tr(zh,"选择文件夹…","Choose folder…"),"Choose marketplace folder");
        } else {
            let _=el_text(u,card,tr(zh,"请先移除一个市场再添加。","Remove a marketplace before adding another."),13,th.ink_muted);
        }
    };
    if market.libraries.len>0 {
        let _=el_nowrap(ui,parent,tr(zh,"已添加","Added"),14,th.ink_secondary,500);
        let _=ui.container(parent,settings_card(th)) { u,card =>
            for i in market.libraries.len {
                let src=market.libraries[i];
                let removing=market.forget==i;
                if i>0 { settings_divider(u,card,th); }
                let _=u.container(card,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(8).p(12)) { v,row =>
                    let _=el_label_grow(v,row,market_text(src.name),14,th.ink_primary);
                    if removing {
                        let _=el_pill_btn(v,row,tr(zh,"取消","Cancel"),0,th,MARKET_BACK,false,false,28,"Cancel removal");
                    }
                    let _=el_pill_btn(v,row,if removing { tr(zh,"确认移除","Remove") } else { tr(zh,"移除","Remove") },
                        0,th,if removing { MARKET_CONFIRM_REMOVE+i } else { MARKET_REMOVE+i },false,false,28,
                        str(if removing { "Confirm removal of " } else { "Remove " },market_text(src.name)));
                };
            }
        };
    }
    let _=el_pill_btn(ui,parent,tr(zh,"浏览 Cursor 市场","Browse Cursor Marketplace"),ICON_CHEVRON_RIGHT,
        th,MARKET_FILTER+1,false,false,28,"Cursor Marketplace");
}
