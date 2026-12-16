namespace kwrok;
import kgpui;
import gfx;
import std;
import math;

let ACT_COMPOSER_MENU:i64=1800;
let ACT_COMPOSER_ITEM:i64=1801;
let ACT_COMPOSER_CLEAR:i64=1815;
let ACT_COMPOSER_DISMISS:i64=1812;
let ACT_COMPOSER_UP:i64=1813;
let ACT_COMPOSER_DOWN:i64=1814;
let ACT_COMPOSER_BACK:i64=1816;
let ACT_COMPOSER_MANAGE_MCP:i64=1817;
let COMPOSER_MENU:i64=9750;
let COMPOSER_ITEM:i64=9760;
let COMPOSER_SERVER:i64=71980000;
let ACT_COMPOSER_MATCH:i64=120000000;
let ACT_COMPOSER_MATCH_END:i64=130000000;
let COMPOSER_ROW_LIMIT:i64=32;

struct ComposerMenu {
    open:bool=false, highlight:bool=false, owner:i64= -1, anchor:kgpui::Rect,
    previous:i64=ED_NONE, pty:bool=false, above:bool=false,
    motion:MenuMotion=MenuMotion {..},
    pointer:kgpui::Point=kgpui::Point {-1,-1},
    cursor:i64=0, first:i64=0, revision:i64= -1, count:i64=0, rows:i64[COMPOSER_ROW_LIMIT]=[0;COMPOSER_ROW_LIMIT],
    worktree:i64= -1, draft_revision:i64= -1,
    mcp:bool=false, manage:bool=false, parent_anchor:i64=0, parent_cursor:i64=0,
}
var composer_menu=ComposerMenu {..};
var composer_parent_query:u8[>..]=[];
var composer_server_motion:ToggleMotion[MCP_MAX_SERVERS]=[ToggleMotion {..};MCP_MAX_SERVERS];

// Dynamic actions belong to one search. Preserve the exact name shown even
// if an index is rebuilt, and recheck its identity before changing a draft.
enum ComposerMatchKind { File, Skill, Chat }
struct ComposerMatch {
    kind:ComposerMatchKind, source:i64, name:Span, path:Span, ax_start:i64,
}
root struct ComposerResults {
    items:ComposerMatch[>..<], names:u8[>..], base:i64=ACT_COMPOSER_MATCH,
    servers:McpServerCfg[>..<],
    next_file:i64=0, next_chat:i64=0, files:i64=0, chats:i64=0, active:bool=false,
}
var composer_results=ComposerResults {..};
fn composer_match_action(act:i64) -> bool { act>=ACT_COMPOSER_MATCH && act<ACT_COMPOSER_MATCH_END }
fn composer_match_name(item:ComposerMatch) -> const u8[:] {
    composer_results.names[item.name.start..item.name.start+item.name.len]
}
// Search results and MCP switches occupy separate pages. Invalidate the
// displayed actions when the query, server bindings or switch state change.
fn composer_actions_advance() {
    composer_results.base+=max(composer_results.items.len,composer_results.servers.len)+1;
    if composer_results.base+COMPOSER_ROW_LIMIT>=ACT_COMPOSER_MATCH_END { composer_results.base=ACT_COMPOSER_MATCH; }
}
fn composer_match_reset() {
    composer_actions_advance();
    composer_results.items.clear();
    composer_results.servers.clear();
    composer_results.names.clear();
    composer_results.next_file=0;
    composer_results.next_chat=0;
    composer_results.files=0;
    composer_results.chats=0;
    composer_results.active=false;
}
fn composer_match_add(kind:ComposerMatchKind,source:i64,name:const u8[:],path:Span) {
    if composer_menu.count>=composer_menu.rows.len { return; }
    let ax_start=composer_results.names.len;
    composer_results.names.append(if kind==ComposerMatchKind.File { "Mention file: " }
        else if kind==ComposerMatchKind.Skill { "Use skill: " } else { "Open chat: " });
    let span=Span {composer_results.names.len,name.len};
    composer_menu.rows[composer_menu.count]=composer_results.base+composer_results.items.len;
    composer_menu.count++;
    composer_results.names.append(name);
    composer_results.items.push(ComposerMatch {kind,source,span,path,ax_start});
}
fn composer_skill_available(app:AppState&,skill:SkillEntry) -> bool {
    if !skill.enabled || skill.name.len==0 || skill.name.len>256 { return false; }
    let name=app.txt(skill.name);
    if trim_slice(name).len!=name.len { return false; }
    for c in name { if c<32 || c==127 { return false; } }
    if skill.scope==1 { return true; }
    // The loaded skills may still belong to the previous worktree.
    let dir=active_worktree_dir(app);
    let path=app.txt(skill.path);
    if skill.scope!=0 || dir.len==0 || path.len<=dir.len || !str_starts_with(path,dir) { return false; }
    if path[dir.len]!='/' && dir[dir.len-1]!='/' { return false; }
    let start=dir.len+(if path[dir.len]=='/' { 1 } else { 0 });
    let rel=path[start..];
    str_starts_with(rel,".kwrok/skills/") || str_starts_with(rel,".agents/skills/") || str_starts_with(rel,".claude/skills/")
}
fn composer_chat_available(app:AppState&,s:SessionInfo) -> bool {
    !s.archived && s.worktree_id==app.active_worktree_id && s.id>0 && s.id<ACT_SELECT_TAB_BASE-ACT_SELECT_SESS_BASE &&
        s.title.len>0 && s.title.len<=4096
}
// Append matches in bounded batches. Newly indexed files must never reorder
// the keyboard or mouse target that was already visible.
fn composer_match_more(app:AppState&,q:const u8[:],advance:bool) -> bool {
    if q.len==0 { return false; }
    let before=composer_menu.count;
    let chat_end=min(app.sessions.len,composer_results.next_chat+128);
    while composer_results.chats<4 && composer_results.next_chat<chat_end {
        let s=app.sessions[composer_results.next_chat];
        composer_results.next_chat++;
        if !composer_chat_available(app,s) { continue; }
        let title=app.txt(s.title);
        if q!="聊天" && q!="chats" && !str_contains_ci(title,q) { continue; }
        composer_match_add(ComposerMatchKind.Chat,s.id,title,arena_empty());
        composer_results.chats++;
    }
    if app.index_owner==app.active_worktree_id && composer_results.files<8 {
        if advance && composer_results.next_file>=app.index_files.len { let _=index_step(app); }
        let file_end=min(app.index_files.len,composer_results.next_file+384);
        let query=if q[0]=='@' { trim_slice(q[1..]) } else { q };
        while composer_results.files<8 && composer_results.next_file<file_end {
            let i=composer_results.next_file;
            composer_results.next_file++;
            let path=index_path(app,app.index_files[i]);
            if !str_contains_ci(path,query) { continue; }
            composer_match_add(ComposerMatchKind.File,i,path,arena_empty());
            composer_results.files++;
        }
    }
    composer_menu.count!=before
}
fn composer_match_start(app:AppState&,q:const u8[:]) {
    if q.len==0 || q.len>256 || composer_menu.worktree!=app.active_worktree_id { return; }
    let wi=find_worktree_idx(app,app.active_worktree_id);
    if wi<0 || app.worktrees[wi].path.len==0 { return; }
    composer_results.active=true;
    if app.index_owner!=app.active_worktree_id { index_reset(app); }
    let query=if str_starts_with(q,"/skill ") { trim_slice(q[7..]) } else { q };
    for i in min(app.skills.len,SKILL_MAX_COUNT) {
        let skill=app.skills[i];
        if !composer_skill_available(app,skill) { continue; }
        let name=app.txt(skill.name);
        if q!="技能" && q!="skills" && q!="/skill" && !str_contains_ci(name,query) { continue; }
        composer_match_add(ComposerMatchKind.Skill,i,name,skill.path);
        if composer_results.items.len>=4 { break; }
    }
    let _=composer_match_more(app,q,false);
}

// Slots are stable across searches. A delayed AX press must never be
// reinterpreted as a different action at the same filtered row index.
fn composer_item_name(slot:i64,zh:bool) -> const u8[:] {
    if slot==0 { return tr(zh,"计划","Plan"); }
    if slot==7 { return tr(zh,"调试","Debug"); }
    if slot==8 { return tr(zh,"询问","Ask"); }
    if slot==9 { return "MCP"; }
    if slot==1 { return tr(zh,"多任务","Multitask"); }
    if slot==2 { return tr(zh,"提及文件","Mention file"); }
    if slot==6 { return tr(zh,"附加","Attach"); }
    if slot==10 { return tr(zh,"附加项目文件","Attach project file"); }
    if slot==3 { return tr(zh,"权限模式","Permission mode"); }
    if slot==4 { return tr(zh,"切换工作树","Switch worktree"); }
    tr(zh,"聊天设置","Chat settings")
}
fn composer_mode_color(th:Theme,slot:i64) -> kgpui::Rgba {
    if slot==0 { return if th.dark { c_rgb(0xf69f16) } else { th.amber }; }
    if slot==1 { return if th.dark { c_rgb(0xae90ff) } else { c_rgb(0x6c48ca) }; }
    if slot==7 { return if th.dark { c_rgb(0xff6161) } else { c_rgb(0xb2293a) }; }
    if slot==8 { return if th.dark { c_rgb(0x42cb7e) } else { c_rgb(0x19714e) }; }
    th.ink_muted
}
// The menu uses stronger accents than the chips on the tinted draft background.
fn composer_action_ink(th:Theme,slot:i64) -> kgpui::Rgba {
    if !th.dark { return composer_mode_color(th,slot); }
    if slot==0 { return c_rgb(0xeb8e0f); }
    if slot==7 { return c_rgb(0xfd3f49); }
    if slot==1 { return c_rgb(0x915cfc); }
    if slot==8 { return c_rgb(0x11b568); }
    if slot==6 || slot==9 { return c_rgb(0x8e8e8e); }
    th.ink_muted
}
fn composer_item_hint(slot:i64,zh:bool) -> const u8[:] {
    if slot==0 { return tr(zh,"生成实现计划","Create an implementation plan"); }
    if slot==1 { return tr(zh,"并行编排多个子智能体","Coordinate multiple agents in parallel"); }
    if slot==7 { return tr(zh,"找出问题的根本原因","Find the root cause of an issue"); }
    if slot==8 { return tr(zh,"回答问题，不进行编辑","Answer questions without editing"); }
    ""
}
fn composer_item_ax(slot:i64) -> const u8[:] {
    if slot==0 { return "Plan Mode"; }
    if slot==7 { return "Debug Mode"; }
    if slot==8 { return "Ask Mode"; }
    if slot==3 { return "Permission Mode"; }
    if slot==4 { return "Switch Worktree"; }
    if slot==5 { return "Chat Settings"; }
    composer_item_name(slot,false)
}
fn composer_menu_dirty(app:AppState&) -> bool {
    if composer_menu.revision!=ed_search.revision { return true; }
    if !composer_menu.mcp { return false; }
    if composer_results.servers.len!=min(app.mcp_servers.len,MCP_MAX_SERVERS) { return true; }
    for i in composer_results.servers.len {
        if composer_results.servers[i]!=app.mcp_servers[i] { return true; }
    }
    false
}
fn composer_menu_filter(app:AppState&) {
    if !composer_menu_dirty(app) { return; }
    composer_menu.revision=ed_search.revision;
    composer_menu.count=0;
    composer_match_reset();
    composer_menu.cursor=0;
    composer_menu.first=0;
    composer_menu.manage=false;
    let q=trim_slice(ed_search.text);
    composer_menu.highlight=!composer_menu.mcp && q.len>0;
    if composer_menu.mcp {
        // Only inspect the currently loaded config. Never probe a server on menu open.
        for i in min(app.mcp_servers.len,MCP_MAX_SERVERS) {
            let srv=app.mcp_servers[i];
            composer_results.servers.push(srv);
            let _=toggle_step(composer_server_motion[i],srv.enabled,0,true);
            if q.len>0 && !str_contains_ci(app.txt(srv.name),q) { continue; }
            composer_menu.rows[composer_menu.count]=i;
            composer_menu.count++;
        }
        return;
    }
    let aliases=["plan mode 计划 仅规划","multi task parallel 并行任务","mention file context 引用文件 上下文 @",
        "permissions access 执行权限","workspace branch 工作区 分支","preferences voice dictation 偏好 语音 听写","image images file documents 附件 图片 添加文件 文档",
        "debug mode troubleshoot bug 排查 根因 修复","ask mode read only 只读 提问 问答","tools servers 工具 服务器 配置",
        "repository files workspace files search project files 仓库文件 工作区文件 搜索项目文件 项目附件"];
    // Show modes and context on the first page. Additional workspace and
    // settings shortcuts remain searchable by name in either language.
    for slot in [0,7,1,8,6,9,10,2,3,4,5] {
        if q.len==0 && ((slot>=2 && slot<=5) || slot==10) { continue; }
        if q.len>0 && !str_contains_ci(composer_item_name(slot,true),q) &&
           !str_contains_ci(composer_item_hint(slot,true),q) && !str_contains_ci(composer_item_hint(slot,false),q) &&
           !str_contains_ci(composer_item_name(slot,false),q) && !str_contains_ci(aliases[slot],q) { continue; }
        composer_menu.rows[composer_menu.count]=slot;
        composer_menu.count++;
    }
    composer_match_start(app,q);
}
fn composer_menu_valid(app:AppState&) -> bool {
    let sid=composer_menu.owner;
    let si=find_session_idx(app,sid);
    si>=0 && sid>=0 && composer_menu.worktree==app.active_worktree_id && app.sessions[si].worktree_id==composer_menu.worktree &&
        sid==app.composer_session && sid==model_owner(app) &&
        !app.model_menu_open && !app.permission_menu_open && !task_review_open(app,sid)
}
fn composer_menu_hide(app:AppState&,now:i64) {
    if !composer_menu.open { return; }
    composer_parent_query.clear();
    composer_menu.open=false;
    let _=menu_step(composer_menu.motion,false,now,app.reduced_motion);
    if app.text_drag.id==ED_SEARCH { app.text_drag.id=ED_NONE; }
    if app.active_editor_id==ED_SEARCH && !app.palette_open && !tree_choice_open(app) {
        if app.composer_session==composer_menu.owner && app.top_view==TopView.Workspace {
            app.active_editor_id=composer_menu.previous;
            app.pty_focused=composer_menu.pty;
        } else { app.active_editor_id=ED_NONE; }
    }
}
fn composer_menu_close(app:AppState&) {
    composer_menu_hide(app,app.motion.now_ms);
}
fn composer_menu_tick(app:AppState&,now:i64) -> bool {
    if !composer_menu.open && composer_menu.motion.value==0 && !composer_menu.motion.opened { return false; }
    var changed=false;
    if composer_menu.open {
        if !composer_menu_valid(app) { composer_menu_hide(app,now); changed=true; }
        else {
            if composer_menu_dirty(app) { composer_menu_filter(app); changed=true; }
            if composer_results.active && composer_match_more(app,trim_slice(ed_search.text),true) { changed=true; }
            if composer_menu.mcp {
                for i in composer_results.servers.len {
                    let old=composer_server_motion[i].thumb;
                    if toggle_step(composer_server_motion[i],composer_results.servers[i].enabled,now,app.reduced_motion) ||
                        old!=composer_server_motion[i].thumb { changed=true; }
                }
            }
        }
    }
    let old=composer_menu.motion.value;
    let moving=menu_step(composer_menu.motion,composer_menu.open,now,app.reduced_motion);
    changed || moving || old!=composer_menu.motion.value
}
fn composer_menu_move(delta:i64) {
    let n=composer_menu.count;
    composer_menu.manage=false;
    if n==0 { return; }
    if composer_menu.highlight { composer_menu.cursor=(composer_menu.cursor+n+delta)%n; }
    else { composer_menu.cursor=if delta<0 { n-1 } else { 0 }; }
    composer_menu.highlight=true;
}
fn composer_mcp_page(app:AppState&,open:bool) {
    app.active_editor_id=ED_SEARCH;
    app.text_drag.id=ED_NONE;
    composer_menu.mcp=open;
    composer_menu.revision= -1;
    if open {
        composer_parent_query.clear();
        composer_parent_query.append(ed_search.text);
        composer_menu.parent_anchor=ed_search.selection.anchor;
        composer_menu.parent_cursor=ed_search.selection.cursor;
        editor_set(ED_SEARCH,"");
    } else {
        editor_set(ED_SEARCH,composer_parent_query);
        let _=ed_search.select_range(composer_menu.parent_anchor,composer_menu.parent_cursor);
        composer_parent_query.clear();
    }
    composer_menu_filter(app);
    if !open {
        for i in composer_menu.count {
            if composer_menu.rows[i]==9 { composer_menu.cursor=i; break; }
        }
    }
}
fn composer_server_editable(app:AppState&,srv:McpServerCfg) -> bool {
    app.integration_tree==composer_menu.worktree && srv.configured && srv.preference.len>0
}
fn composer_server_toggle(app:AppState&,act:i64,now:i64) -> i64 {
    let index=act-composer_results.base;
    if index<0 || index>=composer_results.servers.len || mcp_probe.index>=0 { return -1; }
    let srv=composer_results.servers[index];
    if !composer_server_editable(app,srv) || index>=app.mcp_servers.len || app.mcp_servers[index]!=srv { return -1; }
    let place=composer_menu_placement(app);
    for i in place.first..place.end {
        if composer_menu.rows[i]!=index { continue; }
        // The installed-plugins action persists the preference, protects
        // running turns and removes disabled tools from every bound tree.
        if !installed_change(app,SKILL_MAX_COUNT+index,srv.preference,now) { return -1; }
        if srv.enabled!=app.mcp_servers[index].enabled {
            composer_actions_advance();
            composer_results.servers[index]=app.mcp_servers[index];
            let _=toggle_step(composer_server_motion[index],app.mcp_servers[index].enabled,now,app.reduced_motion);
        }
        return 0;
    }
    -1
}
fn composer_match_pick(app:AppState&,act:i64,now:i64) -> i64 {
    let row=act-composer_results.base;
    if !composer_results.active || row<0 || row>=composer_results.items.len ||
       ed_composer.composing || talk_input_locked() || ed_composer.revision!=composer_menu.draft_revision { return -1; }
    let hit=composer_results.items[row];
    let name=composer_match_name(hit);
    if hit.kind==ComposerMatchKind.Chat {
        let si=find_session_idx(app,hit.source);
        if si<0 || !composer_chat_available(app,app.sessions[si]) || app.txt(app.sessions[si].title)!=name { return -1; }
        composer_menu_hide(app,now);
        return ACT_SELECT_SESS_BASE+hit.source;
    }
    let first=min(ed_composer.selection.anchor,ed_composer.selection.cursor);
    let last=max(ed_composer.selection.anchor,ed_composer.selection.cursor);
    if hit.kind==ComposerMatchKind.File {
        if app.index_owner!=composer_menu.worktree || hit.source>=app.index_files.len ||
           index_path(app,app.index_files[hit.source])!=name { return -1; }
        if !document_path_ok(active_worktree_dir(app),name) {
            show_toast(app,tr(app.zh_locale,"文件已移走或不可读取","File moved or unavailable"),true,now);
            return 0;
        }
        let start=if first==last && mention_trigger() { first-1 } else { first };
        composer_menu_hide(app,now);
        let _=insert_file_reference(app,name,start,last,now);
        return 0;
    }
    if hit.source>=app.skills.len { return -1; }
    let skill=app.skills[hit.source];
    if !composer_skill_available(app,skill) || skill.path!=hit.path || app.txt(skill.name)!=name { return -1; }
    composer_menu_hide(app,now);
    app.active_editor_id=ED_COMPOSER;
    app.pty_focused=false;
    // /skill takes the rest of the message as the name. Never submit a
    // command or silently overwrite an existing draft to make it parse.
    if ed_composer.text.len>0 && (first!=0 || last!=ed_composer.boundaries.len-1) {
        show_toast(app,tr(app.zh_locale,"技能需单独使用，请先保留草稿或全选后替换","A skill needs its own message. Save the draft or select all to replace it."),false,now);
        return 0;
    }
    let _=ed_composer.replace_range(first,last,str("/skill ",name));
    return 0;
}
// Menu-local operations return 0. A positive result is handled by the normal
// action dispatcher after the menu releases the shared search editor.
fn composer_menu_dispatch(app:AppState&,act:i64,now:i64) -> i64 {
    if act==ACT_COMPOSER_MENU {
        if composer_menu.open { composer_menu_hide(app,now); return 0; }
        let sid=model_owner(app);
        if sid<0 || sid!=app.composer_session || find_session_idx(app,sid)<0 ||
           task_review_open(app,sid) || ed_composer.composing { return -1; }
        close_popovers(app);
        composer_menu.open=true;
        composer_menu.mcp=false;
        composer_menu.pointer=kgpui::Point {-1,-1};
        composer_menu.owner=sid;
        composer_menu.worktree=app.active_worktree_id;
        composer_menu.draft_revision=ed_composer.revision;
        composer_menu.previous=app.active_editor_id;
        composer_menu.pty=app.pty_focused;
        composer_menu.above=false;
        for msg in app.messages {
            if msg.session_id==sid { composer_menu.above=true; break; }
        }
        app.active_editor_id=ED_SEARCH;
        app.pty_focused=false;
        app.text_drag.id=ED_NONE;
        editor_set(ED_SEARCH,"");
        composer_menu.revision= -1;
        composer_menu_filter(app);
        let _=menu_step(composer_menu.motion,true,now,app.reduced_motion);
        return 0;
    }
    if !composer_menu.open { return -1; }
    if !composer_menu_valid(app) { composer_menu_hide(app,now); return 0; }
    if act==ACT_COMPOSER_DISMISS || act==ACT_CLOSE_MODALS || act==ACT_CLOSE_POPOVERS {
        composer_menu_hide(app,now);
        return 0;
    }
    if act==ACT_FOCUS_ED_BASE+ED_SEARCH { composer_menu.manage=false; app.active_editor_id=ED_SEARCH; return 0; }
    if act==ACT_COMPOSER_CLEAR {
        editor_set(ED_SEARCH,"");
        composer_menu_filter(app);
        return 0;
    }
    composer_menu_filter(app);
    if act==ACT_COMPOSER_UP || act==ACT_COMPOSER_DOWN {
        composer_menu_move(if act==ACT_COMPOSER_UP { -1 } else { 1 });
        return 0;
    }
    if ed_search.composing { return -1; }
    if composer_menu.mcp {
        if act==ACT_COMPOSER_BACK { composer_mcp_page(app,false); return 0; }
        if composer_match_action(act) { return composer_server_toggle(app,act,now); }
        if act!=ACT_COMPOSER_MANAGE_MCP { return -1; }
        composer_menu_hide(app,now);
        return ACT_NAV_CUSTOMIZE;
    }
    if composer_match_action(act) { return composer_match_pick(app,act,now); }
    let slot=act-ACT_COMPOSER_ITEM;
    if slot<0 || slot>10 { return -1; }
    for i in 0..composer_menu.count {
        if composer_menu.rows[i]!=slot { continue; }
        if slot==9 { composer_mcp_page(app,true); return 0; }
        let si=find_session_idx(app,composer_menu.owner);
        let multi=if si>=0 && app.sessions[si].multitask { ACT_TASK_EXIT } else { ACT_MULTITASK };
        let actions=[ACT_PLAN_MODE,multi,ACT_MENTION,ACT_TOGGLE_PERM_MENU,ACT_JUMP,ACT_CHAT_SETTINGS,ACT_FILE_LOCAL,
            ACT_DEBUG_MODE,ACT_ASK_MODE,0,ACT_FILE_ADD];
        // Restore the prior editor before another picker snapshots its focus.
        composer_menu_hide(app,now);
        return actions[slot];
    }
    -1
}
fn composer_menu_events(app:AppState&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64) -> bool {
    if !composer_menu.open { return false; }
    if !composer_menu_valid(app) { composer_menu_hide(app,now); return true; }
    composer_menu_filter(app);
    for e in events {
        if e.kind==gfx::EVENT_FOCUS_LOST { composer_menu_hide(app,now); return true; }
        if e.kind==gfx::EVENT_MOUSE_BUTTON && e.button==gfx::MOUSE_LEFT {
            if e.down {
                let _=text_pointer(app,tree,ED_SEARCH,ed_search,tl_search,e.x,e.y,max(1,e.clicks),(e.mods & gfx::MOD_SHIFT)!=0);
            } else if app.text_drag.id==ED_SEARCH { app.text_drag.id=ED_NONE; }
        }
        if e.kind==gfx::EVENT_MOUSE_MOTION {
            if app.text_drag.id==ED_SEARCH { let _=drag_text(app,tree,e.x,e.y); continue; }
            // A stationary pointer can be reported again after an arrow key.
            if e.x==composer_menu.pointer.x && e.y==composer_menu.pointer.y { continue; }
            composer_menu.pointer=kgpui::Point {e.x,e.y};
            if composer_menu.mcp && hit_element_bounds(tree,9757,e.x,e.y) {
                composer_menu.manage=true;
            } else {
                composer_menu.manage=false;
                for i in 0..composer_menu.count {
                    let slot=composer_menu.rows[i];
                    let id=if composer_menu.mcp { COMPOSER_SERVER+slot }
                        else if composer_match_action(slot) { slot } else { COMPOSER_ITEM+slot };
                    if hit_element_bounds(tree,id,e.x,e.y) { composer_menu.highlight=true; composer_menu.cursor=i; break; }
                }
            }
        }
        if e.kind==gfx::EVENT_MOUSE_WHEEL && e.y!=0 { composer_menu_move(if e.y>0 { -1 } else { 1 }); continue; }
        let key=e.kind==gfx::EVENT_KEY && e.down;
        let sc=e.scancode;
        if key && !ed_search.composing {
            if composer_menu.mcp && (sc==gfx::scancode("Escape") || (ed_search.text.len==0 && sc==gfx::scancode("Left"))) {
                if !e.repeat { composer_mcp_page(app,false); }
                return true;
            }
            if sc==gfx::scancode("Escape") { composer_menu_hide(app,now); return true; }
            if composer_menu.mcp && sc==gfx::scancode("Tab") {
                if !e.repeat { composer_menu.manage=!composer_menu.manage; }
                continue;
            }
            if sc==gfx::scancode("Up") || sc==gfx::scancode("Down") {
                composer_menu_move(if sc==gfx::scancode("Up") { -1 } else { 1 });
                continue;
            }
            if sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter") {
                if composer_menu.mcp {
                    if composer_menu.manage && !e.repeat { return handle_action(app,ACT_COMPOSER_MANAGE_MCP,now); }
                    if !e.repeat && composer_menu.highlight && composer_menu.count>0 {
                        let index=composer_menu.rows[composer_menu.cursor];
                        if composer_server_editable(app,app.mcp_servers[index]) {
                            return handle_action(app,composer_results.base+index,now);
                        }
                    }
                    continue;
                }
                if composer_menu.highlight && composer_menu.count>0 {
                    let slot=composer_menu.rows[composer_menu.cursor];
                    return handle_action(app,if composer_match_action(slot) { slot } else { ACT_COMPOSER_ITEM+slot },now);
                }
                continue;
            }
        }
        if key || e.kind==gfx::EVENT_TEXT {
            let _=editor_edit_events(ED_SEARCH,[e]);
            composer_menu_filter(app);
        }
    }
    events.len>0
}

// The full unfiltered panel determines the edge, so typing a query cannot
// make a collision-flipped menu jump from one side of the composer to the other.
struct ComposerPlacement {
    box:kgpui::Rect, first:i64, end:i64, split:i64= -1,
}
fn composer_menu_placement(app:AppState&) -> ComposerPlacement {
    let m=composer_menu;
    let a=m.anchor;
    let above=max(0.0,a.y-16.0);
    let below=max(0.0,app.viewport_h-a.y-a.h-16.0);
    let up=if m.above { above>=263 || above>=below } else { below<263 && above>below };
    let room=min(320.0,if up { above } else { below });
    let width=min(a.w,app.viewport_w-16.0);
    let x=clamp(a.x,8.0,max(8.0,app.viewport_w-width-8));
    let cap=clamp(((room-71.0)/32.0) as! i64,1,composer_menu.rows.len);
    // Keep a hovered row under the pointer. Scroll only to reveal a cursor
    // outside the displayed rows or to fill space after a resize.
    let start=clamp(m.first,max(0,m.cursor-cap+1),min(m.cursor,max(0,m.count-cap)));
    let end=min(m.count,start+cap);
    var split= -1;
    for i in start+1..end {
        if !m.mcp && composer_item_hint(m.rows[i-1],false).len>0 && composer_item_hint(m.rows[i],false).len==0 { split=i; }
    }
    let height:f32=58+max(1,end-start)*32+(if split>=0 { 13 } else { 0 });
    let y=clamp(if up { a.y-8-height } else { a.y+a.h+8 },8.0,max(8.0,app.viewport_h-height-8));
    ComposerPlacement {kgpui::Rect {x,y,width,height},start,end,split}
}
// The pointer and keyboard share one cursor. Native hover would keep a
// second row lit while the mouse rests over the previous selection.
fn composer_row_box(id:i64,i:i64,w:f32,th:Theme) -> kgpui::Element {
    let selected=composer_menu.highlight && !composer_menu.manage && i==composer_menu.cursor;
    kgpui::div(id).flex_row().items_center().w(max(0.0,w-12.0)).mx(5).min_w(0).h(32)
        .gap(8).px(8).rounded(8).bg(if selected { th.bg_hover } else { rgba(0,0,0,0) })
        .aria_selected(selected).aria_size_of_set(composer_menu.count).aria_position_in_set(i+1)
}
fn composer_menu_row(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,i:i64,si:i64,w:f32) {
    let s=app.sessions[si];
    let slot=composer_menu.rows[i];
    let current=if slot==0 { active_plan(s) } else if slot==7 { s.draft_mode==DraftMode.Debug }
        else if slot==8 { s.draft_mode==DraftMode.Ask } else { slot==1 && s.multitask };
    let hint=composer_item_hint(slot,app.zh_locale);
    let icons=[ICON_PLAN_DRAFT,ICON_MULTI_DRAFT,ICON_FILES,ICON_SHIELD,ICON_BRANCH,ICON_SETTINGS,ICON_ATTACH_FILE,ICON_BUG,ICON_ASK_DRAFT,ICON_MCP,ICON_FILES];
    let icon_ink=composer_action_ink(th,slot);
    var item=composer_row_box(COMPOSER_ITEM+slot,i,w,th).pressed(th.bg_active)
        .accessible(kgpui::Role.MenuItem).on_click(ACT_COMPOSER_ITEM+slot);
    if hint.len>0 { item=item.aria_toggled(current); }
    let _=ui.container(parent,item,composer_item_ax(slot)) { u,row =>
        let _=el_icon(u,row,icons[slot],16,icon_ink);
        let label=composer_item_name(slot,app.zh_locale);
        if hint.len>0 && w>=270 {
            if app.zh_locale {
                let _=u.child(row,kgpui::div(uid()).w(if slot==1 { 42 } else { 28 }).flex_shrink_0()
                    .text_size(14).text_color(th.ink_primary).font_weight(500).whitespace_nowrap(),label);
            } else { let _=el_nowrap(u,row,label,14,th.ink_primary,500); }
            let _=el_label_grow(u,row,hint,14,th.ink_muted,418);
        } else {
            let _=el_label_grow(u,row,label,14,th.ink_primary,if current { 500 } else { 418 });
        }
        if current { let _=el_icon(u,row,ICON_CHECK,14,if slot==0 { th.amber } else if slot==1 { icon_ink } else { th.ink_primary }); }
        if slot==2 { let _=el_kbd(u,row,"@",th); }
        if slot==3 && w>=300 { let _=el_nowrap(u,row,permission_label(s.permission,app.zh_locale),FS_SMALL,th.ink_muted); }
        if slot==4 && w>=240 { let _=el_kbd(u,row,"⌘J",th); }
        if slot==3 || slot==4 || slot==9 { let _=el_icon(u,row,ICON_CHEVRON_RIGHT,13,th.ink_muted); }
    };
}
fn composer_match_row(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,i:i64,w:f32) {
    let act=composer_menu.rows[i];
    let hit=composer_results.items[act-composer_results.base];
    let name=composer_match_name(hit);
    let file=hit.kind==ComposerMatchKind.File;
    let skill=hit.kind==ComposerMatchKind.Skill;
    let icon=if file { ICON_FILE } else if skill { ICON_SPARKLES } else { ICON_CHAT };
    let label=if file { tr(app.zh_locale,"文件","File") } else if skill { tr(app.zh_locale,"技能","Skill") }
        else { tr(app.zh_locale,"聊天","Chat") };
    let ax=composer_results.names[hit.ax_start..hit.name.start+hit.name.len];
    let item=composer_row_box(act,i,w,th).pressed(th.bg_active).accessible(kgpui::Role.MenuItem).on_click(act);
    let _=ui.container(parent,item,ax) { u,row =>
        let _=el_icon(u,row,icon,16,th.ink_muted);
        if file && path_basename(name).len<name.len && w>=320 {
            let _=u.child(row,kgpui::div(uid()).max_w(w*0.5).min_w(0).text_size(14).font_weight(418)
                .text_color(th.ink_primary).whitespace_nowrap().truncate(),path_basename(name));
            let _=el_label_grow(u,row,path_dirname(name),14,th.ink_muted);
        } else {
            let _=el_label_grow(u,row,if file { path_basename(name) } else { name },14,th.ink_primary,418);
        }
        let _=el_nowrap(u,row,label,13,th.ink_muted);
    };
}
fn composer_server_row(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,i:i64,w:f32) {
    let index=composer_menu.rows[i];
    if index>=app.mcp_servers.len || index>=composer_results.servers.len { return; }
    let srv=app.mcp_servers[index];
    if srv!=composer_results.servers[index] { return; }
    let zh=app.zh_locale;
    let name=app.txt(srv.name);
    let editable=composer_server_editable(app,srv);
    let status=if !srv.configured { str(tr(zh,"配置已停用","Disabled in config")) }
        else if !srv.enabled { str(tr(zh,"已停用","Disabled")) }
        else if srv.connected { str(srv.tool_count,tr(zh," 个工具"," tools")) }
        else if srv.last_error.len>0 { str(tr(zh,"连接失败","Failed")) }
        else { str(tr(zh,"未连接","Not connected")) };
    let item=composer_row_box(COMPOSER_SERVER+index,i,w,th).accessible(kgpui::Role.ListItem);
    let _=ui.container(parent,item,str("MCP ",name," · ",status)) { u,row =>
        let _=u.container(row,kgpui::div(uid()).w(16).flex_shrink_0().items_center().justify_center()) { v,icon =>
            let _=el_icon(v,icon,ICON_MCP,12,composer_action_ink(th,9));
        };
        if !editable || (srv.enabled && !srv.connected) {
            let _=u.child(row,kgpui::div(uid()).max_w(w*0.50).min_w(0).text_size(14).font_weight(418)
                .text_color(th.ink_primary).whitespace_nowrap().truncate(),name);
            let _=el_label_grow(u,row,status,14,th.ink_muted,418);
        } else { let _=el_label_grow(u,row,name,14,th.ink_primary,418); }
        if editable {
            let act=composer_results.base+index;
            let toggle=kgpui::div(act).w(26).h(16).rounded_full().flex_shrink_0().focus_visible(th.focus_ring)
                .accessible(kgpui::Role.Switch,if srv.enabled { 1 } else { 0 }).on_click(act);
            let _=u.child(row,toggle,"",str("Enable MCP ",name));
            let motion=composer_server_motion[index];
            paint_reg_switch(act,motion.thumb,motion.track,th.cta_blue,
                if th.dark { c_rgb(0x313131) } else { c_rgba(0x101010,0.15) });
        }
    };
}
fn build_composer_menu(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    if !composer_menu.open && composer_menu.motion.value<=0.001 { return; }
    if !composer_menu_valid(app) || composer_menu.anchor.w<=0 { return; }
    // Menu events and the frame tick own search updates. Building the view
    // only borrows the cached names and must not reallocate them.
    let si=find_session_idx(app,composer_menu.owner);
    let place=composer_menu_placement(app);
    composer_menu.first=place.first;
    let b=place.box;
    let m=composer_menu;
    let p=m.motion.value;
    if m.open {
        var backdrop=kgpui::div(9751).absolute().left(0).top(0).size_full().on_click(ACT_COMPOSER_DISMISS,false);
        backdrop.cursor=kgpui::CursorStyle.Arrow;
        let _=ui.child(parent,backdrop,"","Dismiss composer actions");
    }
    var panel=kgpui::div(COMPOSER_MENU).absolute().left(b.x).top(b.y).w(b.w).h(b.h)
        .flex_col().min_w(0).pb(5).rounded(14).bg(th.popover).border_1().border_color(th.border)
        .opacity(p).centered_scale(if app.reduced_motion { 1.0 } else { 0.98+0.02*p })
        .track_pointer().accessible(kgpui::Role.Menu);
    panel.paint_only=!m.open;
    let _=ui.container(parent,panel,"Composer menu") { u,box =>
        picker_shadow(u,box,th);
        let _=u.container(box,kgpui::div(9752).flex_row().items_center().w_full().h(45)
            .px(if m.mcp { 10 } else { 11 }).gap(if m.mcp { 4 } else { 7 })
            .border_b_1().border_color(th.border_subtle)) { v,bar =>
            if m.mcp { let _=el_icon_btn(v,bar,ICON_ARROW_LEFT,th,ACT_COMPOSER_BACK,false,22,13,"Back to composer actions",9756); }
            let _=v.container(bar,kgpui::div(uid()).flex_col().flex_1().min_w(0).overflow_hidden()) { w,field =>
                let prompt=if m.mcp { tr(app.zh_locale,"搜索 MCP...","Search MCP...") }
                    else if b.w>=330 { tr(app.zh_locale,"搜索技能、上下文、聊天...","Search skills, context, chats...") }
                    else { tr(app.zh_locale,"搜索操作","Search actions") };
                let _=el_editor_box(w,field,ED_SEARCH,app,th,prompt,32,FS_BODY,rgba(0,0,0,0),false);
            };
            if ed_search.text.len>0 {
                let _=el_icon_btn(v,bar,ICON_CLOSE,th,ACT_COMPOSER_CLEAR,false,22,12,"Clear composer search",9753);
            }
            if place.end-place.first<m.count && (!m.mcp || b.w>=280) {
                let _=el_icon_btn(v,bar,ICON_ARROW_UP,th,ACT_COMPOSER_UP,false,22,12,"Previous composer action",9754);
                let _=el_icon_btn(v,bar,ICON_ARROW_DOWN,th,ACT_COMPOSER_DOWN,false,22,12,"Next composer action",9755);
            }
            if m.mcp {
                let _=v.container(bar,kgpui::div(9757).flex_row().items_center().gap(4).h(28).px(4).rounded(7)
                    .bg(if m.manage { th.bg_hover } else { rgba(0,0,0,0) }).pressed(th.bg_active)
                    .accessible(kgpui::Role.Button).on_click(ACT_COMPOSER_MANAGE_MCP),"Manage MCP servers") { x,button =>
                    if b.w>=240 { let _=el_nowrap(x,button,tr(app.zh_locale,"管理","Manage"),14,th.ink_secondary,500); }
                    let _=el_icon(x,button,ICON_EXTERNAL_LINK,12,th.ink_secondary);
                };
            }
        };
        let _=u.child(box,kgpui::div(uid()).h(6));
        for i in place.first..place.end {
            if i==place.split {
                let _=u.container(box,kgpui::div(uid()).w_full().h(13).px(13).justify_center().flex_col()) { v,sep =>
                    let _=v.child(sep,kgpui::div(uid()).h(1).w_full().bg(th.border_subtle));
                };
            }
            if m.mcp { composer_server_row(u,box,app,th,i,b.w); }
            else if composer_match_action(m.rows[i]) { composer_match_row(u,box,app,th,i,b.w); }
            else { composer_menu_row(u,box,app,th,i,si,b.w); }
        }
        if m.count==0 {
            let _=u.container(box,kgpui::div(uid()).h(32).w_full().px(8).flex_row().items_center()) { v,row =>
                let hint=if m.mcp && app.mcp_servers.len==0 { tr(app.zh_locale,"在 .kwrok/mcp.json 中添加服务器","Add a server in .kwrok/mcp.json") }
                    else if m.mcp { tr(app.zh_locale,"未找到匹配的服务器","No matching servers") }
                    else { tr(app.zh_locale,"未找到匹配操作","No matching actions") };
                let _=el_label_grow(v,row,hint,FS_BODY,th.ink_muted);
            };
        }
    };
}
