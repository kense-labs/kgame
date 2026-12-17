namespace kgame;
import kgpui;
import os;
import std;
import math;

// The marketplace and the seven management tabs share one search bar.

let ACT_FOCUS_CUSTOMIZE_RULES: i64      = 4650;
let ACT_NAV_CUSTOMIZE: i64              = 4651;
let ACT_CUSTOMIZE_TAB_BASE: i64         = 4652; // + 0..6 (7 Grok tabs!)
let ACT_CUSTOMIZE_PLUGIN_BASE: i64      = 4660; // + 0..4
let ACT_CUSTOMIZE_RULES_ALWAYS: i64     = 4668;
let ACT_CUSTOMIZE_RULES_TEMPLATE: i64   = 4669;
let ACT_CUSTOMIZE_SAVE_RULES: i64       = 4670;
let ACT_CUSTOMIZE_TRY_SKILL_BASE: i64   = 4672; // + 0..10
let ACT_CUSTOMIZE_USE_BACKEND_BASE: i64 = 4685; // + backend ID
let ACT_CUSTOMIZE_MCP_BASE: i64         = 4695; // + 0..3
let ACT_CUSTOMIZE_HOOK_BASE: i64        = 4700; // + 0..3
let ACT_CUSTOMIZE_OPEN_PROVIDERS: i64   = 4705;
let ACT_CUSTOMIZE_DISCARD_RULES:i64     = 4706;
let ACT_CUSTOMIZE_KEEP_RULES:i64        = 4707;
let ACT_CUSTOMIZE_CONFIRM_DISCARD:i64   = 4708;
let ACT_CUSTOMIZE_END: i64              = 4710;

// Collision-free Kar capability actions (4900..4970)
let ACT_COMPANION_LAN: i64              = 4900;
let ACT_COMPANION_ROTATE: i64           = 4901;
let ACT_INBOX_JUMP_TOP: i64             = 4902;
let ACT_KAR_REFRESH: i64                = 4903;
let ACT_COPY_WEB_COMPANION_URL: i64     = 4904;
let ACT_CUSTOMIZE_TRY_EXTRA_BASE: i64   = 4910; // + 0..15 (slots 11..26 of slash menu)
let ACT_KAR_LOAD_SKILL_BASE: i64        = 4930; // + 0..31 (discovered SKILL.md entries)
let ACT_KAR_ACTIONS_END: i64            = 4970;

let CUSTOMIZE_SEG_NODE: i64             = 88400000;
let CUSTOMIZE_TAB_NODE: i64             = 88400010; // + 0..6
let CUSTOMIZE_PLUGIN_NODE: i64          = 88400020; // + 0..30

// A zero-byte draft is an explicit deletion of the file's contents.
// Parked drafts share a compact, process-local buffer outside the text arena.
struct RulesDraft {
    text:Span=Span {0,-1},
    dir:Span=Span {0,0},
    cursor:kgpui::Selection=kgpui::Selection {0,0},
}

fn rules_modified(app:AppState&) -> bool {
    app.customize_rules_worktree>=0 && ed_customize_rules.revision!=app.customize_rules_saved
}

fn rules_pending(app:AppState&,wi:i64) -> bool {
    app.worktrees[wi].rules_draft.text.len>=0 || (app.customize_rules_worktree==app.worktrees[wi].id &&
        (ed_customize_rules.composing || rules_modified(app)))
}

fn drop_rules_draft(app:AppState&,wi:i64) {
    let text=app.worktrees[wi].rules_draft.text;
    app.worktrees[wi].rules_draft=RulesDraft {..};
    if text.len<=0 { return; }
    let end=text.start+text.len;
    for j in end..app.rules_bytes.len { app.rules_bytes[j-text.len]=app.rules_bytes[j]; }
    app.rules_bytes.resize(app.rules_bytes.len-text.len,0);
    for j in app.worktrees.len {
        if app.worktrees[j].rules_draft.text.start>=end {
            app.worktrees[j].rules_draft.text.start-=text.len;
        }
    }
}

fn unbind_rules(app:AppState&,keep:bool) {
    let wi=find_worktree_idx(app,app.customize_rules_worktree);
    if keep && wi>=0 && rules_modified(app) {
        let text=Span {app.rules_bytes.len,ed_customize_rules.text.len};
        app.rules_bytes.append(ed_customize_rules.text);
        app.worktrees[wi].rules_draft=RulesDraft {text,app.customize_rules_dir,ed_customize_rules.selection};
    }
    app.customize_rules_worktree= -1;
    app.customize_rules_dir=arena_empty();
    app.customize_rules_dirty=false;
    app.customize_rules_discard= -1;
    editor_set(ED_CUSTOMIZE_RULES,"");
    field_offsets[ED_CUSTOMIZE_RULES]=0;
    if app.text_drag.id==ED_CUSTOMIZE_RULES { app.text_drag.id=ED_NONE; }
}

fn customize_sync_rules(app: AppState&) {
    if app.customize_rules_worktree==app.active_worktree_id { return; }
    if app.customize_rules_worktree>=0 { unbind_rules(app,true); }
    let wi=find_worktree_idx(app,app.active_worktree_id);
    if wi<0 { return; }
    app.customize_rules_worktree=app.active_worktree_id;
    app.customize_rules_dir=app.worktrees[wi].path;
    app.customize_rules_discard= -1;
    let saved=app.worktrees[wi].rules_draft;
    if saved.text.len>=0 {
        let _=ed_customize_rules.load_text(app.rules_bytes[saved.text.start..saved.text.start+saved.text.len]);
        let _=ed_customize_rules.select_range(saved.cursor.anchor,saved.cursor.cursor);
        app.customize_rules_dir=saved.dir;
        app.customize_rules_saved= -1;
        app.customize_rules_dirty=true;
        drop_rules_draft(app,wi);
        return;
    }
    let dir=app.txt(app.customize_rules_dir);
    let folder=str(dir,"/.kwrok");
    let path=str(folder,"/rules.md");
    var raw:u8[>..]=[];
    if dir.len>0 && stat_kind(folder,false)==2 && stat_kind(path,false)==1 && read_file(path,raw) && kgpui::valid_utf8(raw) {
        editor_set(ED_CUSTOMIZE_RULES,raw);
    } else { editor_set(ED_CUSTOMIZE_RULES,""); }
    app.customize_rules_dirty=false;
    app.customize_rules_saved=ed_customize_rules.revision;
}

// Check the target before selecting it. A file tab can point at a different
// chat whose draft is still parked in SessionInfo.
fn customize_open_chat(app:AppState&,now:i64,insert:bool) -> bool {
    let sid=active_session_id(app);
    let si=find_session_idx(app,sid);
    if si<0 || app.sessions[si].worktree_id!=app.active_worktree_id || find_worktree_idx(app,app.active_worktree_id)<0 {
        show_toast(app,tr(app.zh_locale,"请先在当前工作树新建对话","Start a chat in this worktree first"),true,now);
        return false;
    }
    let parked=sid!=app.composer_session && app.sessions[si].draft.len>0;
    if ed_composer.composing || talk_input_locked() || task_review_open(app,sid) ||
       (insert && (parked || ed_composer.text.len>0 || app.sessions[si].canvas_pending ||
                   app.sessions[si].multitask || attachment_count(app,sid)>0)) {
        show_toast(app,tr(app.zh_locale,"请先处理当前聊天草稿或任务","Finish your current draft or task first"),false,now);
        return false;
    }
    if !select_chat_session(app,sid,now) || app.composer_session!=sid { return false; }
    app.active_editor_id=ED_COMPOSER;
    app.pty_focused=false;
    true
}

fn customize_load_skill(app:AppState&,index:i64,now:i64) -> bool {
    if app.top_view!=TopView.Customize || app.customize_tab!=2 || index<0 || index>=app.skills.len { return false; }
    customize_prepare_skill(app,app.skills[index],now)
}

fn customize_prepare_skill(app:AppState&,skill:SkillEntry,now:i64) -> bool {
    if !composer_skill_available(app,skill) {
        show_toast(app,tr(app.zh_locale,"技能不可用，请重新扫描","Skill unavailable. Rescan skills."),true,now);
        return true;
    }
    if customize_open_chat(app,now,true) { editor_set(ED_COMPOSER,str("/skill ",app.txt(skill.name))); }
    true
}

fn customize_select_tab(app:AppState&,tab:i64) {
    mcp_reset_install();
    market.managing=true;
    market.panel.editing=false;
    market.panel.removing=arena_empty();
    market.panel.menu=false;
    market.panel.reveal= -1;
    market.detail= -1;
    stop_customize_market();
    app.customize_tab = tab;
    app.customize_rules_discard= -1;
    app.reset_changes_scroll = true;
    if app.customize_tab == 4 {
        customize_sync_rules(app);
        app.active_editor_id = ED_CUSTOMIZE_RULES;
    } else {
        app.active_editor_id = ED_NONE;
    }
    app.pty_focused = false;
}

// Older builds persisted display-only preference bits. Keep their action IDs
// readable for existing state files, but list only detected integrations.
fn customize_dispatch(app: AppState&, act: i64, now_ms: i64) -> i64 {
    if act == ACT_NAV_CUSTOMIZE {
        close_popovers(app);
        app.floating_terminal_open = false;
        app.pty_focused = false;
        app.top_view = TopView.Customize;
        market_open(app,false);
        app.customize_rules_discard= -1;
        return 0;
    }
    if act == ACT_FOCUS_CUSTOMIZE_RULES {
        if app.top_view != TopView.Customize || app.customize_tab != 4 { return -1; }
        app.active_editor_id = ED_CUSTOMIZE_RULES;
        app.pty_focused = false;
        return 0;
    }
    if app.top_view != TopView.Customize { return -1; }
    if act >= ACT_CUSTOMIZE_TAB_BASE && act < ACT_CUSTOMIZE_TAB_BASE + 7 {
        customize_select_tab(app,act-ACT_CUSTOMIZE_TAB_BASE);
        return 0;
    }
    if act >= ACT_CUSTOMIZE_PLUGIN_BASE && act < ACT_CUSTOMIZE_PLUGIN_BASE + 5 {
        let idx = act - ACT_CUSTOMIZE_PLUGIN_BASE;
        app.customize_plugins = app.customize_plugins ^ (1 << idx);
        let _ = save_default_state(app);
        return 0;
    }
    if act >= ACT_CUSTOMIZE_MCP_BASE && act < ACT_CUSTOMIZE_MCP_BASE + 4 {
        let idx = act - ACT_CUSTOMIZE_MCP_BASE;
        app.customize_mcps = app.customize_mcps ^ (1 << idx);
        let _ = save_default_state(app);
        return 0;
    }
    if act >= ACT_CUSTOMIZE_HOOK_BASE && act < ACT_CUSTOMIZE_HOOK_BASE + 4 {
        let idx = act - ACT_CUSTOMIZE_HOOK_BASE;
        app.customize_hooks = app.customize_hooks ^ (1 << idx);
        let _ = save_default_state(app);
        return 0;
    }
    if act == ACT_CUSTOMIZE_RULES_ALWAYS {
        app.customize_rules_always = !app.customize_rules_always;
        let _ = save_default_state(app);
        return 0;
    }
    if act == ACT_CUSTOMIZE_OPEN_PROVIDERS {
        app.settings_section = SettingsSection.Providers;
        return ACT_NAV_SETTINGS;
    }
    if act==ACT_CUSTOMIZE_RULES_TEMPLATE || act==ACT_CUSTOMIZE_SAVE_RULES ||
       act==ACT_CUSTOMIZE_DISCARD_RULES || act==ACT_CUSTOMIZE_KEEP_RULES || act==ACT_CUSTOMIZE_CONFIRM_DISCARD {
        if app.customize_tab!=4 || app.customize_rules_worktree!=app.active_worktree_id ||
           find_worktree_idx(app,app.active_worktree_id)<0 { return -1; }
        if ed_customize_rules.composing {
            show_toast(app,tr(app.zh_locale,"请先完成文字输入","Finish composing text first"),false,now_ms);
            return 0;
        }
    }
    if act==ACT_CUSTOMIZE_DISCARD_RULES {
        if !rules_modified(app) { return -1; }
        app.customize_rules_discard=ed_customize_rules.revision;
        return 0;
    }
    if act==ACT_CUSTOMIZE_KEEP_RULES || act==ACT_CUSTOMIZE_CONFIRM_DISCARD {
        if app.customize_rules_discard!=ed_customize_rules.revision { return -1; }
        app.customize_rules_discard= -1;
        if act==ACT_CUSTOMIZE_CONFIRM_DISCARD {
            unbind_rules(app,false);
            customize_sync_rules(app);
        }
        app.active_editor_id=ED_CUSTOMIZE_RULES;
        return 0;
    }
    if act == ACT_CUSTOMIZE_RULES_TEMPLATE {
        let tpl = if app.zh_locale {
            "# 工作区规则\n- 保持代码简洁、类型安全，优先复用现有组件与主题令牌。\n- 提交修改前运行 `make check` 与相关单元/端到端测试。\n- 避免引入未使用的外部依赖或临时调试输出。\n"
        } else {
            "# Workspace Rules\n- Keep code concise, type-safe, and aligned with existing components and theme tokens.\n- Run `make check` and relevant unit/E2E tests before finishing changes.\n- Avoid unnecessary dependencies or leftover debug output.\n"
        };
        if ed_customize_rules.text.len == 0 {
            editor_set(ED_CUSTOMIZE_RULES, tpl);
        } else {
            let end = max(0, ed_customize_rules.boundaries.len - 1);
            let _ = ed_customize_rules.select_range(end, end);
            let _ = ed_customize_rules.insert_text(str("\n", tpl));
        }
        app.customize_rules_dirty = true;
        app.active_editor_id = ED_CUSTOMIZE_RULES;
        return 0;
    }
    if act == ACT_CUSTOMIZE_SAVE_RULES {
        let wi=find_worktree_idx(app,app.active_worktree_id);
        let dir=str(app.txt(app.customize_rules_dir));
        if wi<0 || dir.len==0 || !str_eq(dir,app.txt(app.worktrees[wi].path)) || !is_dir(dir) {
            show_toast(app, tr(app.zh_locale, "当前工作树目录不可用", "Active worktree directory unavailable"), true, now_ms);
            return 0;
        }
        let kdir = str(dir, "/.kwrok");
        if (stat_kind(kdir,false)==0 && !make_dir(kdir)) || stat_kind(kdir,false)!=2 {
            show_toast(app, tr(app.zh_locale, "无法创建 .kwrok 目录", "Could not create .kwrok directory"), true, now_ms);
            return 0;
        }
        let path = str(kdir, "/rules.md");
        let kind=stat_kind(path,false);
        if (kind!=0 && kind!=1) || !write_file_atomic(path, ed_customize_rules.text) {
            show_toast(app, tr(app.zh_locale, "保存规则失败，请检查文件权限", "Failed to save rules; check permissions"), true, now_ms);
            return 0;
        }
        app.customize_rules_dirty = false;
        app.customize_rules_saved=ed_customize_rules.revision;
        app.customize_rules_discard= -1;
        show_toast(app, tr(app.zh_locale, "已保存工作区规则 (.kwrok/rules.md)", "Saved workspace rules (.kwrok/rules.md)"), false, now_ms);
        return 0;
    }
    let extra=act>=ACT_CUSTOMIZE_TRY_EXTRA_BASE && act<ACT_CUSTOMIZE_TRY_EXTRA_BASE+16;
    if extra || (act>=ACT_CUSTOMIZE_TRY_SKILL_BASE && act<ACT_CUSTOMIZE_TRY_SKILL_BASE+11) {
        let slot=if extra { 11+act-ACT_CUSTOMIZE_TRY_EXTRA_BASE } else { act-ACT_CUSTOMIZE_TRY_SKILL_BASE };
        if slot>=SLASH_TOTAL || (app.customize_tab!=2 && (app.customize_tab!=5 || slot<3)) { return -1; }
        if slot==SLASH_RULE { customize_select_tab(app,4); return 0; }
        if slot==SLASH_CANVAS {
            if customize_open_chat(app,now_ms,true) { let _=canvas_begin(app,now_ms); }
            return 0;
        }
        let navigation=slash_navigation(slot);
        if navigation==ACT_NAV_CUSTOMIZE { market_open(app,false); return 0; }
        if navigation>0 { return navigation; }
        if !customize_open_chat(app,now_ms,slot>=3) { return 0; }
        if slot == 0 { return ACT_PLAN_MODE; }
        if slot == 1 { return ACT_MULTITASK; }
        if slot == 2 { return REVIEW_ALL; }
        let cmd = slash_cmd_name(slot);
        let fill = if slash_needs_arg(slot) { str(cmd, " ") } else { str(cmd) };
        editor_set(ED_COMPOSER, fill);
        return 0;
    }
    if act >= ACT_CUSTOMIZE_USE_BACKEND_BASE && act < ACT_CUSTOMIZE_USE_BACKEND_BASE + BACKEND_COUNT {
        let b = act - ACT_CUSTOMIZE_USE_BACKEND_BASE;
        if !model_configured(app,b) { return -1; }
        return ACT_SET_BACKEND_BASE + b;
    }
    -1
}

fn build_customize_tabs(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, compact: bool) {
    let zh = app.zh_locale;
    let labels = [
        tr(zh, "插件", "Plugins"),
        "MCP",
        tr(zh, "技能", "Skills"),
        tr(zh, "子智能体", "Subagents"),
        tr(zh, "规则", "Rules"),
        tr(zh, "命令", "Commands"),
        tr(zh, "钩子", "Hooks"),
    ];
    let ax_names = [
        "Customize Plugins", "Customize MCPs", "Customize Skills",
        "Customize Subagents", "Customize Rules", "Customize Commands", "Customize Hooks",
    ];
    let _ = ui.container(parent, kgpui::div(CUSTOMIZE_SEG_NODE)
        .flex_row().flex_wrap().items_center().w_full().gap(8).flex_shrink_0()
        .accessible(kgpui::Role.TabList), "Customize Sections") { u, bar =>
        if installed_active(app) { installed_scope_chip(u,bar,app,th); }
        for i in 0..7 {
            let active = app.customize_tab == i;
            let _ = u.container(bar, market_chip(CUSTOMIZE_TAB_NODE+i,th,active,ACT_CUSTOMIZE_TAB_BASE+i)
                .accessible(kgpui::Role.Tab).aria_selected(active), ax_names[i]) { v, tab =>
                let _ = el_nowrap(v, tab, labels[i], 14, if active { th.ink_primary } else { th.ink_secondary }, if active { 500 } else { 400 });
            };
        }
    };
}

fn customize_query() -> const u8[:] {
    trim_slice(market.query)
}
fn customize_matches(label:const u8[:],subtitle:const u8[:]) -> bool {
    let q=customize_query();
    q.len==0 || str_contains_ci(label,q) || str_contains_ci(subtitle,q)
}

fn installed_empty(ui:kgpui::Elements&,card:i64,th:Theme,zh:bool) {
    let _=ui.container(card,kgpui::div(uid()).w_full().min_w(0).px(14).py(16)) { v,r =>
        let message=if customize_query().len>0 { tr(zh,"没有匹配项","No matches") }
            else if market.panel.scope!=0 { tr(zh,"所选范围内没有安装项","No installations in this scope") }
            else { tr(zh,"还没有本地技能或 MCP 配置。","No local skills or MCP servers configured.") };
        let _=el_text(v,r,message,14,th.ink_muted,400,false);
    };
}

fn build_customize_plugins(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    if market.panel.tree!=app.active_worktree_id {
        market.panel.tree=app.active_worktree_id;
        market.panel.editing=false;
        market.panel.removing=arena_empty();
    }
    let edit=market.panel.editing;
    var rows:i64[>..<]=[];
    for i in app.skills.len { if installed_visible(app,i) { rows.push(i); } }
    for i in app.mcp_servers.len {
        if installed_visible(app,SKILL_MAX_COUNT+i) { rows.push(SKILL_MAX_COUNT+i); }
    }
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).px(8).gap(8).h(24).flex_shrink_0()) { u,hdr =>
        let _=el_label_grow(u,hdr,str(tr(zh,"已安装","Installed")," ",rows.len),14,th.ink_secondary,500);
        if edit || rows.len>0 {
            let _=u.container(hdr,kgpui::div(INSTALLED_EDIT).flex_row().items_center().h(24).px(8).rounded(6)
                .hover(th.bg_hover).pressed(th.bg_active).on_click(INSTALLED_EDIT),if edit { "Finish editing" } else { "Edit installations" }) { v,b =>
                let _=el_nowrap(v,b,if edit { tr(zh,"完成","Done") } else { tr(zh,"编辑","Edit") },14,th.ink_secondary,450);
            };
        }
        let _=u.container(hdr,kgpui::div(uid()).flex_row().items_center().h(24).px(8).gap(4)
            .rounded(6).border_1().border_color(market_stroke(th,false)).hover(th.bg_hover)
            .pressed(th.bg_active).focus_visible(th.focus_ring).on_click(MARKET_BROWSE),"Add from marketplace") { v,b =>
            let _=el_icon(v,b,ICON_PLUS,13,th.ink_primary);
            let _=el_nowrap(v,b,tr(zh,"添加","Add"),13,th.ink_primary,500);
        };
    };
    settings_card_rows(ui,parent,th) { u,card =>
        if rows.len==0 { installed_empty(u,card,th,zh); }
        for j in rows.len {
            let i=rows[j];
            let skill=i<SKILL_MAX_COUNT;
            let mi=i-SKILL_MAX_COUNT;
            let package=if skill { installed_package(app,app.skills[i]) } else { -1 };
            let preset=if skill { -1 } else { installed_preset(app,app.mcp_servers[mi]) };
            let title=if skill { app.txt(app.skills[i].name) } else if preset>=0 { mcp_presets[preset].title }
                else { app.txt(app.mcp_servers[mi].name) };
            let scope=if skill { app.skills[i].scope } else { app.mcp_servers[mi].scope };
            let enabled=if skill { app.skills[i].enabled } else { app.mcp_servers[mi].enabled };
            let key=if skill { app.skills[i].path } else { app.mcp_servers[mi].preference };
            let editable=key.len>0 && (skill || app.mcp_servers[mi].configured);
            let subtitle=if skill {
                if scope==0 { tr(zh,"项目技能","Project skill") } else { tr(zh,"全局技能","Global skill") }
            } else if scope==0 { tr(zh,"项目 MCP","Project MCP") } else { tr(zh,"全局 MCP","Global MCP") };
            if market.panel.keys[i]!=key {
                market.panel.keys[i]=key;
                market.panel.toggles[i]=ToggleMotion {..};
            }
            if j>0 { settings_divider(u,card,th); }
            var row=kgpui::div(CUSTOMIZE_PLUGIN_NODE+i).flex_row().items_center().w_full().min_w(0).px(12).h(62)
                .gap(12).flex_shrink_0().hover(th.bg_hover);
            if !edit { row=row.pressed(th.bg_active).on_click(INSTALLED_OPEN+i); }
            let _=u.container(card,row,str(subtitle," ",title)) { v,r =>
                if package>=0 {
                    let item=market.items[package];
                    market_badge(v,r,market_title(item),item.icon,28);
                } else if preset>=0 {
                    market_badge(v,r,title,market_brand_icon(mcp_presets[preset].slug),28);
                } else {
                    let _=v.container(r,kgpui::div(uid()).flex_row().items_center().justify_center().w(28).h(28).rounded(6)
                        .flex_shrink_0().bg(th.bg_active)) { w,b =>
                        let _=el_icon(w,b,if skill { ICON_BOOK } else { ICON_PLUG },16,th.ink_primary);
                    };
                }
                let _=v.container(r,kgpui::div(uid()).flex_col().min_w(0).flex_1().gap(3)) { w,col =>
                    let _=el_text(w,col,title,14,th.ink_primary,450);
                    let source=if package>=0 { str(market_title(market.items[package])," · ",subtitle) } else { str(subtitle) };
                    let _=el_text(w,col,source,13,th.ink_muted);
                };
                let removable=edit && skill && app.skills[i].from_market && scope==1;
                let confirming=removable && market.panel.removing==key;
                if confirming {
                    let _=el_pill_btn(v,r,tr(zh,"取消","Cancel"),0,th,INSTALLED_CANCEL+i,false,false,26,"Cancel uninstall");
                    let _=el_pill_btn(v,r,tr(zh,"确认卸载","Uninstall"),0,th,INSTALLED_CONFIRM+i,false,false,26,str("Confirm uninstall ",title));
                } else if edit && editable {
                    if removable {
                        let _=el_pill_btn(v,r,tr(zh,"卸载","Uninstall"),0,th,INSTALLED_REMOVE+i,false,false,26,str("Uninstall ",title));
                    }
                    let _=el_switch(v,r,enabled,th,INSTALLED_TOGGLE+i,str("Enable ",subtitle," ",title),market.panel.toggles[i],INSTALLED_TOGGLE+i);
                } else if !enabled {
                    let msg=if edit { tr(zh,"配置已停用","Disabled in config") } else { tr(zh,"已停用","Disabled") };
                    let _=el_nowrap(v,r,msg,13,th.ink_muted);
                }
            };
        }
    };
}

fn build_customize_mcps(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let zh = app.zh_locale;
    market.panel.tree=app.active_worktree_id;
    mcp_build_installer(ui,parent,app,th);
    if mcp_review.name.len>0 && mcp_review.tree==app.active_worktree_id { return; }
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().px(2).pt(6)) { u, hdr =>
        let _ = el_label_grow(u, hdr, tr(zh,"已配置的服务器","Configured servers"),14,th.ink_primary,500);
        let _ = el_pill_btn(u,hdr,tr(zh,"重新扫描","Rescan"),ICON_REFRESH,th,ACT_KAR_REFRESH,false,false,26,"Refresh MCP servers");
    };
    let _ = ui.container(parent, settings_card(th)) { u, card =>
        if app.mcp_servers.len == 0 {
            let _ = u.container(card, kgpui::div(uid()).flex_col().w_full().px(14).py(12).gap(2)) { v, empty =>
                let _ = el_text(v, empty, tr(zh,"安装后点击连接，加载可用工具。","After installation, connect to load the available tools."), 13, th.ink_muted, 400, false);
            };
        } else {
            var count:i64=0;
            for si in app.mcp_servers.len {
                if !installed_visible(app,SKILL_MAX_COUNT+si) { continue; }
                if count>0 { settings_divider(u, card, th); }
                count++;
                let srv = app.mcp_servers[si];
                let probing=mcp_probe.index==si && mcp_probe.tree==app.active_worktree_id && mcp_probe.server.preference==srv.preference;
                market.panel.keys[SKILL_MAX_COUNT+si]=srv.preference;
                let _ = u.container(card, kgpui::div(INSTALLED_DETAIL+SKILL_MAX_COUNT+si).flex_row().items_center().w_full().min_w(0).px(14).py(11).gap(8)) { v, row =>
                    let preset=installed_preset(app,srv);
                    if preset>=0 {
                        market_badge(v,row,mcp_presets[preset].title,market_brand_icon(mcp_presets[preset].slug));
                    }
                    let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(3)) { w, col =>
                        let _=el_text(w,col,app.txt(srv.name),14,th.ink_primary,500,false);
                        let state=if probing { str(tr(zh,"连接中…","Connecting…")) }
                            else if !srv.enabled { str(tr(zh,"已停用","Disabled")) }
                            else if srv.connected { str(srv.tool_count,tr(zh," 个工具"," tools")) }
                            else if srv.last_error.len>0 { str(tr(zh,"连接失败","Connection failed")) }
                            else { str(tr(zh,"未连接","Not connected")) };
                        let scope=if srv.scope==1 { tr(zh,"全局","Global") } else { tr(zh,"项目","Project") };
                        let _=el_text(w,col,str(scope," · ",if srv.transport==1 { "HTTP" } else { "stdio" }," · ",state),12,
                            if probing { th.ink_muted } else if srv.last_error.len>0 { th.danger } else if srv.connected { th.ready } else { th.ink_muted },400,false);
                        let target=if srv.transport==1 { web_saved(app.txt(srv.url)) } else { app.txt(srv.command) };
                        let _=el_text(w,col,target,12,th.ink_muted,400,false);
                    };
                    if !probing && srv.managed.len>0 {
                        let _=el_pill_btn(v,row,tr(zh,"卸载","Uninstall"),0,th,MCP_REMOVE+si,false,false,26,str("Uninstall MCP ",app.txt(srv.name)));
                    }
                    if probing {
                        let _=el_pill_btn(v,row,tr(zh,"取消","Cancel"),0,th,MCP_ABORT,false,false,26,"Cancel MCP connection");
                    } else if srv.enabled && mcp_probe.index<0 {
                        let label=if srv.connected { tr(zh,"刷新","Refresh") } else { tr(zh,"连接","Connect") };
                        let _=el_pill_btn(v,row,label,0,th,MCP_CONNECT+si,false,false,26,str("Connect MCP ",app.txt(srv.name)));
                    }
                };
            }
            if count==0 { installed_empty(u,card,th,zh); }
        }
    };
}

fn build_customize_skills(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, compact: bool, commands_only: bool) {
    let zh = app.zh_locale;
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().px(2)) { u, hdr =>
        let caption = if commands_only {
            tr(zh, "在聊天输入框键入 / 执行快捷斜杠命令", "Type / in the composer to execute slash commands")
        } else {
            tr(zh, "在聊天输入框键入 / 唤起内置智能体技能", "Type / in the composer to invoke agent skills")
        };
        let _ = el_label_grow(u, hdr, caption, 13, th.ink_secondary, 420);
        let item_count = if commands_only { max(0, SLASH_TOTAL - 3) } else { SLASH_TOTAL };
        let _ = el_badge(u, hdr, str(item_count, tr(zh, " 项", " items")), th.pill_bg, th.ink_secondary);
    };
    settings_card_rows(ui,parent,th) { u, card =>
        var shown = 0;
        for i in 0..SLASH_TOTAL {
            if commands_only && i < 3 { continue; }
            if !customize_matches(slash_cmd_name(i),slash_cmd_desc(i,zh)) { continue; }
            if shown > 0 { settings_divider(u, card, th); }
            shown++;
            let cmd = slash_cmd_name(i);
            let hint = slash_cmd_arg_hint(i, zh);
            let desc = slash_cmd_desc(i, zh);
            let _ = u.container(card, kgpui::div(uid())
                .flex_row().items_center().w_full().min_w(0).px(14).py(11).gap(12)
                .hover(th.bg_hover)) { v, row =>
                let _ = v.container(row, kgpui::div(uid())
                    .flex_row().items_center().justify_center().w(28).h(28).rounded(6).flex_shrink_0()
                    .bg(th.bg_elevated)) { w, badge =>
                    let _ = el_nowrap(w, badge, "/", 13, th.ink_primary, 600);
                };
                let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w, col =>
                    let _ = w.container(col, kgpui::div(uid()).flex_row().items_center().gap(6).w_full().min_w(0)) { x, r1 =>
                        let _ = el_nowrap(x, r1, cmd, 13, th.ink_primary, 500);
                        if hint.len > 0 { let _ = el_badge(x, r1, hint, th.pill_bg, th.ink_muted); }
                    };
                    let _ = el_text(w, col, desc, 12, th.ink_muted, 400, compact);
                };
                let try_act = if i < 11 { ACT_CUSTOMIZE_TRY_SKILL_BASE + i } else { ACT_CUSTOMIZE_TRY_EXTRA_BASE + (i - 11) };
                let _ = el_pill_btn(v, row, tr(zh, "使用", "Use"), ICON_ARROW_RIGHT, th,
                    try_act, false, false, 26, str("Try skill ", cmd));
            };
        }
    };
    if !commands_only {
        let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().px(2).pt(6)) { u, hdr =>
            let _ = el_label_grow(u, hdr, tr(zh, "已发现的 SKILL.md 技能包", "Discovered SKILL.md Packages"), 13, th.ink_secondary, 500);
            let _ = el_pill_btn(u, hdr, tr(zh, "重新扫描", "Rescan"), ICON_REFRESH, th, MARKET_RESCAN, false, false, 24, "Rescan SKILL.md skills");
        };
        settings_card_rows(ui,parent,th) { u, card =>
            if app.skills.len == 0 {
                let _ = u.container(card, kgpui::div(uid()).flex_col().w_full().px(14).py(12)) { v, emp =>
                    let _ = el_text(v, emp, tr(zh, "未发现外部技能包。可将 SKILL.md 放入 .kwrok/skills/、.agents/skills/ 或 ~/.kwrok/skills/。",
                        "No SKILL.md packages found yet. Place SKILL.md in .kwrok/skills/, .agents/skills/, or ~/.kwrok/skills/."), 12, th.ink_muted, 400, false);
                };
            } else {
                var count:i64=0;
                for si in app.skills.len {
                    if !installed_visible(app,si) { continue; }
                    if count>0 { settings_divider(u, card, th); }
                    count++;
                    let sk = app.skills[si];
                    let _ = u.container(card, kgpui::div(INSTALLED_DETAIL+si).flex_row().items_center().w_full().min_w(0).px(14).py(11).gap(12).hover(th.bg_hover)) { v, row =>
                        let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w, col =>
                            let _ = w.container(col, kgpui::div(uid()).flex_row().items_center().gap(6)) { x, r1 =>
                                let _ = el_text(x, r1, app.txt(sk.name), 13, th.ink_primary, 500);
                                let _ = el_badge(x, r1, if sk.scope == 0 { tr(zh, "项目", "Project") } else { tr(zh, "全局", "Global") }, th.pill_bg, th.ink_muted);
                            };
                            let _ = el_text(w, col, app.txt(sk.desc), 12, th.ink_muted, 400, compact);
                        };
                        if sk.enabled {
                            let _ = el_pill_btn(v, row, tr(zh, "加载", "Load"), ICON_ARROW_RIGHT, th,
                                MARKET_LOAD + si, false, false, 26, str("Load skill ", app.txt(sk.name)));
                        } else { let _=el_badge(v,row,tr(zh,"已停用","Disabled"),th.pill_bg,th.ink_muted); }
                    };
                }
                if count==0 { installed_empty(u,card,th,zh); }
            }
        };
    }
}

fn build_customize_rules(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, compact: bool) {
    let zh = app.zh_locale;
    customize_sync_rules(app);
    if app.customize_rules_worktree<0 || app.customize_rules_dir.len==0 {
        let _=el_text(ui,parent,tr(zh,"请先打开工作树","Open a worktree to edit rules."),14,th.ink_secondary);
        return;
    }
    app.customize_rules_dirty=rules_modified(app);
    let wt_name = path_basename(app.txt(app.customize_rules_dir));
    let rel_display = str(wt_name, "/.kwrok/rules.md");
    let _ = ui.container(parent, settings_card(th)) { u, card =>
        let _ = u.container(card, kgpui::div(uid())
            .flex_row().items_center().justify_between().w_full().min_w(0).px(14).py(11).gap(10)
            .border_b_1().border_color(th.border_subtle)) { v, top =>
            let _ = v.container(top, kgpui::div(uid()).flex_row().items_center().gap(7).flex_1().min_w(0)) { w, l =>
                let _ = el_icon(w, l, ICON_BOOK, 14, th.ink_secondary);
                let _ = el_label_grow(w, l, rel_display, 13, th.ink_primary, 500);
                if app.customize_rules_dirty {
                    let _ = el_badge(w, l, tr(zh, "未保存", "Unsaved"), th.amber_bg, th.amber);
                } else if ed_customize_rules.text.len > 0 {
                    let _ = el_badge(w, l, tr(zh, "已同步", "Saved"), th.ready_bg, th.ready);
                }
            };
            let _ = v.container(top, kgpui::div(uid()).flex_row().items_center().gap(8).flex_shrink_0()) { w, r =>
                if !compact {
                    let _ = el_nowrap(w, r, tr(zh, "始终应用", "Always apply"), 12, th.ink_secondary);
                    let _ = el_switch(w, r, app.customize_rules_always, th, ACT_CUSTOMIZE_RULES_ALWAYS,
                        "Always apply workspace rules", app.motion.customize_switches[5]);
                }
                let _ = el_pill_btn(w, r, tr(zh, "模板", "Template"), ICON_PLUS, th,
                    ACT_CUSTOMIZE_RULES_TEMPLATE, false, false, 26, "Insert rules template");
                let _ = el_pill_btn(w, r, tr(zh, "保存 ⌘S", "Save ⌘S"), ICON_CHECK, th,
                    ACT_CUSTOMIZE_SAVE_RULES, true, false, 26, "Save workspace rules");
            };
        };
        let _ = u.container(card, kgpui::div(uid()).flex_col().w_full().min_w(0).p(12).gap(8)) { v, body =>
            let _ = el_editor_box(v, body, ED_CUSTOMIZE_RULES, app, th,
                tr(zh, "编写当前工作树的编码规范、架构约束或构建测试指令（保存后写入 .kwrok/rules.md）…",
                   "Write coding conventions, architecture invariants, or test commands for this worktree (.kwrok/rules.md)…"),
                210, 13, th.bg_composer, true);
            let _ = el_text(v, body,
                tr(zh, "规则文件仅在点击“保存 ⌘S”后写入当前工作树目录。",
                   "Rules are written to disk only when you explicitly click Save ⌘S."),
                12, th.ink_muted, 400, false);
            if app.customize_rules_dirty {
                let _=v.container(body,kgpui::div(uid()).flex_row().items_center().flex_wrap().w_full().gap(8)) { w,row =>
                    if app.customize_rules_discard==ed_customize_rules.revision {
                        let _=el_nowrap(w,row,tr(zh,"放弃未保存的规则？","Discard unsaved rules?"),13,th.ink_secondary);
                        let _=el_pill_btn(w,row,tr(zh,"取消","Cancel"),0,th,ACT_CUSTOMIZE_KEEP_RULES,false,false,26,"Keep rule changes");
                        let _=el_pill_btn(w,row,tr(zh,"确认放弃","Discard"),0,th,ACT_CUSTOMIZE_CONFIRM_DISCARD,false,false,26,"Confirm discard rule changes");
                    } else {
                        let _=el_pill_btn(w,row,tr(zh,"放弃更改","Discard changes"),0,th,ACT_CUSTOMIZE_DISCARD_RULES,false,false,26,"Discard rule changes");
                    }
                };
            }
        };
    };
}

fn build_customize_subagents(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let zh = app.zh_locale;
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().gap(8).px(2)) { u, hdr =>
        let _ = el_label_grow(u, hdr, tr(zh, "智能体与本机模型引擎", "Subagents & Local Model Runtimes"), 13, th.ink_secondary, 500);
        let _ = u.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(8).flex_shrink_0()) { v, acts =>
            let _ = el_pill_btn(v, acts, tr(zh, "重新扫描", "Rescan"), ICON_REFRESH, th, ACT_REFRESH_PROVIDERS, false, false, 26, "Rescan local providers");
            let _ = el_pill_btn(v, acts, tr(zh, "模型设置", "Model Settings"), ICON_SETTINGS, th, ACT_CUSTOMIZE_OPEN_PROVIDERS, true, false, 26, "Configure provider keys");
        };
    };
    settings_card_rows(ui,parent,th) { u, card =>
        var shown:i64=0;
        for b in 0..BACKEND_COUNT {
            if !customize_matches(backend_name(b),if model_configured(app,b) { configured_model(app,b) } else { "" }) { continue; }
            if shown>0 { settings_divider(u, card, th); }
            shown++;
            let prov = backend_to_provider(b);
            let ready = model_configured(app, b);
            let active = ready && app.provider_cfg.active_backend == b;
            let _ = u.container(card, kgpui::div(uid())
                .flex_row().items_center().w_full().min_w(0).px(14).py(11).gap(12)
                .bg(if active { th.bg_hover } else { rgba(0, 0, 0, 0) })
                .hover(th.bg_hover)) { v, row =>
                let _ = v.container(row, kgpui::div(uid())
                    .flex_row().items_center().justify_center().w(28).h(28).rounded(6).flex_shrink_0()
                    .bg(th.bg_elevated)) { w, ic =>
                    let _ = el_icon(w, ic, provider_icon(prov), 15, if ready { th.ink_primary } else { th.ink_muted });
                };
                let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w, col =>
                    let _ = w.container(col, kgpui::div(uid()).flex_row().items_center().gap(6).w_full().min_w(0)) { x, r1 =>
                        let _ = el_nowrap(x, r1, backend_name(b), 13, th.ink_primary, 500);
                        if ready {
                            let _ = el_badge(x, r1, tr(zh, "已就绪", "Ready"), th.ready_bg, th.ready);
                        } else {
                            let _ = el_badge(x, r1, tr(zh, "待配置", "Setup needed"), th.pill_bg, th.ink_muted);
                        }
                    };
                    if ready {
                        let _ = el_label_grow(w, col, model_label(app,b,configured_model(app,b)), 12, th.ink_muted, 400);
                    }
                };
                if !ready {
                    let target = SET_MODELS + 10 + b;
                    let _ = el_pill_btn(v, row, tr(zh, "去配置", "Configure"), 0, th,
                        if settings_valid_target(app,target) { target } else { SET_MODELS },
                        false, false, 26, str("Configure provider ", backend_name(b)));
                } else if active {
                    let _ = el_badge(v, row, tr(zh, "当前默认", "Default"), th.codex_accent_soft, th.codex_accent);
                } else {
                    let _ = el_pill_btn(v, row, tr(zh, "设为默认", "Set default"), 0, th,
                        ACT_CUSTOMIZE_USE_BACKEND_BASE + b, false, false, 26, str("Use provider ", backend_name(b)));
                }
            };
        }
    };
    // Generic CLI / ACP Adapter Registry & Multi-Agent Orchestration Summary
    if app.cli_adapters.len > 0 {
        let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().px(2).pt(6)) { u, hdr =>
            let _ = el_label_grow(u, hdr, tr(zh, "可扩展 CLI / ACP 引擎适配器", "Extensible CLI & ACP Adapters"), 13, th.ink_secondary, 500);
            let _ = el_badge(u, hdr, str(app.orch_runs.len, tr(zh, " 个编排任务", " orch runs")), th.pill_bg, th.ink_muted);
        };
        let _ = ui.container(parent, settings_card(th)) { u, card =>
            for ai in app.cli_adapters.len {
                if ai > 0 { settings_divider(u, card, th); }
                let ad = app.cli_adapters[ai];
                let _ = u.container(card, kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).px(14).py(10).gap(12)) { v, row =>
                    let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w, col =>
                        let _ = w.container(col, kgpui::div(uid()).flex_row().items_center().gap(6)) { x, r1 =>
                            let _ = el_nowrap(x, r1, app.txt(ad.name), 13, th.ink_primary, 500);
                            let _ = el_badge(x, r1, if ad.available { tr(zh, "可用", "Installed") } else { tr(zh, "未安装", "Not found") },
                                if ad.available { th.ready_bg } else { th.pill_bg }, if ad.available { th.ready } else { th.ink_muted });
                        };
                        let _ = el_text(w, col, str(app.txt(ad.binary), " ", app.txt(ad.args_template)), 12, th.ink_muted, 400, false);
                    };
                };
            }
        };
    }
}

fn build_customize_hooks(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let zh = app.zh_locale;
    let wt_hooks_path = str(active_worktree_dir(app), "/.kwrok/worktree.json");
    let has_wt_hooks = stat_kind(wt_hooks_path, false) == 1;
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().px(2).pt(6)) { u, hdr =>
        let _ = el_label_grow(u, hdr, tr(zh, "工作树钩子与事件自动化规则", "Worktree Hooks & Event Rules"), 13, th.ink_secondary, 500);
        let _ = el_badge(u, hdr, if has_wt_hooks { tr(zh, "worktree.json 已生效", "worktree.json active") } else { tr(zh, "无 worktree.json", "No worktree.json") },
            if has_wt_hooks { th.ready_bg } else { th.pill_bg }, if has_wt_hooks { th.ready } else { th.ink_muted });
    };
    let _ = ui.container(parent, settings_card(th)) { u, card =>
        if app.event_rules.len == 0 {
            let _ = u.container(card, kgpui::div(uid()).flex_col().w_full().px(14).py(12)) { v, emp =>
                let _ = el_text(v, emp, tr(zh, "暂无事件触发规则。可在 ~/.kwrok/event_rules.json 配置 GitCommit / GitDirty / FileChange / CiFailure / PrReview 规则，或使用 --cli automation install-launchd 安装后台守护。",
                    "No event rules yet. Configure GitCommit / GitDirty / FileChange / CiFailure / PrReview rules in ~/.kwrok/event_rules.json or install a launchd agent via --cli automation install-launchd."), 12, th.ink_muted, 400, false);
            };
        } else {
            var shown:i64=0;
            for ri in app.event_rules.len {
                if !customize_matches(app.txt(app.event_rules[ri].name),app.txt(app.event_rules[ri].prompt)) { continue; }
                if shown>0 { settings_divider(u, card, th); }
                shown++;
                let er = app.event_rules[ri];
                let _ = u.container(card, kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).px(14).py(10).gap(12)) { v, row =>
                    let _ = v.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w, col =>
                        let _ = w.container(col, kgpui::div(uid()).flex_row().items_center().gap(6)) { x, r1 =>
                            let _ = el_nowrap(x, r1, app.txt(er.name), 13, th.ink_primary, 500);
                            let _ = el_badge(x, r1, event_trigger_name(er.trigger), th.pill_bg, th.ink_muted);
                        };
                        let _ = el_text(w, col, str(tr(zh, "触发次数: ", "Fires: "), er.fire_count, " · ", app.txt(er.prompt)), 12, th.ink_muted, 400, false);
                    };
                };
            }
        }
    };
}

fn build_customize_page(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,eff:EffectiveLayout) {
    load_market_catalog();
    let manage=market.managing || app.customize_tab!=0;
    let compact=eff.center_w<600;
    let padding:f32=if compact { 16 } else { 32 };
    let width=min(732.0,max(0.0,eff.center_w-padding*2));
    let fade=clamp(app.motion.cur_view_fade,0.0,1.0);
    let _=ui.container(parent,kgpui::div(uid()).flex_col().flex_1().w_full().h_full().min_w(0).min_h(0)
        .overflow_hidden().bg(th.bg_canvas)) { u,root =>
        build_page_header(u,root,app,th,eff,"","");
        let _=u.container(root,kgpui::div(9006).track_scroll(app.page_scroll).flex_col().items_center()
            .flex_1().w_full().min_w(0).min_h(0).px(padding).pt(24).pb(48).overflow_hidden()
            .opacity(0.45+0.55*fade)) { v,sc =>
            let _=v.container(sc,kgpui::div(uid()).flex_col().w_full().max_w(732).min_w(0).gap(18).flex_shrink_0()) { w,wrap =>
                if !manage && market.adding {
                    build_market_sources(w,wrap,app,th);
                } else if !manage && market.detail>=0 && market.detail<market.items.len {
                    build_market_detail(w,wrap,app,th);
                } else {
                    if market.creating && !manage {
                        let zh=app.zh_locale;
                        let _=w.container(wrap,kgpui::div(uid()).h(36).w_full().min_w(0).flex_row().items_center().gap(8)) { x,row =>
                            let _=el_label_grow(x,row,tr(zh,"新建游戏","New game"),23,th.ink_primary,580);
                            let open=tr(zh,"打开已有项目","Open a project");
                            let _=el_pill_btn(x,row,open,ICON_FOLDER,th,ACT_OPEN_FOLDER,false,false,28,open);
                        };
                    }
                    market_toolbar(w,wrap,app,th,manage);
                    if manage { build_customize_tabs(w,wrap,app,th,compact); }
                    else if !market.creating { market_filters(w,wrap,app,th); }
                    let _=w.container(wrap,kgpui::div(uid()).flex_col().w_full().min_w(0).pt(if manage { 16 } else { 15 })
                        .gap(if app.customize_tab==0 { 6 } else { 14 }).flex_shrink_0()) { x,body =>
                        if market.creating && !manage { let _=build_game_market(x,body,app,th,width,trim_slice(market.query)); }
                        else if !manage { build_market_entries(x,body,app,th,width); }
                        else if app.customize_tab==0 { build_customize_plugins(x,body,app,th); }
                        else if app.customize_tab==1 { build_customize_mcps(x,body,app,th); }
                        else if app.customize_tab==2 { build_customize_skills(x,body,app,th,compact,false); }
                        else if app.customize_tab==3 { build_customize_subagents(x,body,app,th); }
                        else if app.customize_tab==4 { build_customize_rules(x,body,app,th,compact); }
                        else if app.customize_tab==5 { build_customize_skills(x,body,app,th,compact,true); }
                        else { build_customize_hooks(x,body,app,th); }
                    };
                }
            };
        };
    };
}
