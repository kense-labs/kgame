namespace kwrok;
import json;
import os;
import std;

// Atomic JSON persistence (`~/.kwrok/state.json`) storing theme, locale, layout geometry,
// and motion preferences.

fn config_dir_path() -> u8[>..] {
    var home: u8[>..] = [];
    if env("HOME", home) && home.len > 0 {
        return str(home, "/.kwrok");
    }
    str(".kwrok")
}

fn state_file_path() -> u8[>..] {
    str(config_dir_path(), "/state.json")
}

// File paths and Kar ids are stable across launches. Runtime ids, shell
// commands, drafts, provider settings and document contents stay out of this list.
struct SavedLayout {
    path: Span,
    mode: SplitLayout,
    focus: i64,
    horizontal: f32,
    vertical: f32,
    start: i64,
    count: i64,
    tree: PaneTree,
    nested_focus: i64,
}
struct SavedTab {
    group: i64,
    kind: PaneKind,
    selected: bool,
    ref: Span,
    pinned: bool,
    reference: Span,
    shells: i64,
}

fn layout_name(mode: SplitLayout) -> const u8[:] {
    match mode {
        Single => "single",
        SplitHorizontal => "horizontal",
        SplitVertical => "vertical",
        Nested => "nested",
    }
}

fn tab_kind_name(kind: PaneKind) -> const u8[:] {
    match kind {
        Chat => "chat",
        Diff => "diff",
        Terminal => "terminal",
        Editor => "editor",
        Browser => "browser",
    }
}

fn write_cuts(out: u8[>..]&, tree: PaneTree) {
    out.append(",\"cuts\":[");
    for i in 1..tree.count+1 {
        let cut=tree.cuts[i];
        if i>1 { out.push(','); }
        out.append("{\"target\":"); json::format_int(out,cut.target);
        out.append(",\"down\":"); json::format_bool(out,cut.down);
        out.append(",\"ratio\":"); json::format_int(out,(cut.ratio*10000+0.5) as! i64);
        out.push('}');
    }
    out.push(']');
}

fn read_cuts(node: json::Node?, tree: PaneTree&) -> bool {
    let cuts=json::member(node,"cuts");
    guard cuts else { return false; }
    var item=cuts.first;
    while item {
        let target, a=json::as_i64(json::member(item,"target"));
        let down, b=json::as_bool(json::member(item,"down"));
        let ratio, c=json::as_i64(json::member(item,"ratio"));
        if !a || !b || !c || !append_cut(tree,target,down,ratio/10000.0) { return false; }
        item .= item.next;
    }
    tree.count>0
}

fn write_tab_state(out: u8[>..]&, kind: PaneKind, group: i64, selected: bool, key: const u8[:], pinned: bool, reference: const u8[:], layout: TerminalLayout) {
    out.append("{\"group\":"); json::format_int(out,group);
    out.append(",\"kind\":"); json::format_string(out,tab_kind_name(kind));
    out.append(",\"selected\":"); json::format_bool(out,selected);
    out.append(",\"ref\":"); json::format_string(out,key);
    if pinned { out.append(",\"pinned\":true"); }
    if reference.len>0 { out.append(",\"tab_id\":"); json::format_string(out,reference); }
    if kind==PaneKind.Terminal && layout.tree.count>0 {
        out.append(",\"shell_focus\":"); json::format_int(out,layout.focus);
        write_cuts(out,layout.tree);
    }
    out.push('}');
}

fn saved_layout_index(app: AppState&, path: const u8[:]) -> i64 {
    for i in app.saved_layouts.len {
        if str_eq(app.txt(app.saved_layouts[i].path),path) { return i; }
    }
    var physical:u8[>..]=[];
    if app.saved_layouts.len>0 && realpath(path,physical) && !str_eq(path,physical) {
        for i in app.saved_layouts.len {
            if str_eq(app.txt(app.saved_layouts[i].path),physical) { return i; }
        }
    }
    -1
}

fn layout_includes_chat(app: AppState&, layout: i64, chat_id: const u8[:]) -> bool {
    if layout < 0 { return false; }
    let saved = app.saved_layouts[layout];
    for i in saved.start..saved.start+saved.count {
        let t = app.saved_tabs[i];
        if t.kind == PaneKind.Chat && str_eq(app.txt(t.ref),chat_id) { return true; }
    }
    false
}

fn serialize_layouts(app: AppState&, out: u8[>..]&) {
    remember_groups(app);
    out.append("  \"active_tree\": ");
    let wi = find_worktree_idx(app,app.active_worktree_id);
    json::format_string(out,if wi >= 0 { app.txt(app.worktrees[wi].path) } else { "" });
    out.append(",\n  \"layouts\": [");
    var first = true;
    for wt in app.worktrees {
        let path = app.txt(wt.path);
        if path.len == 0 { continue; }
        var pane = wt.panes;
        let old = saved_layout_index(app,path);
        if !pane.saved {
            if old < 0 { continue; }
            let prior = app.saved_layouts[old];
            pane.mode = prior.mode;
            pane.tree = prior.tree;
            pane.nested_focus=prior.nested_focus;
            pane.focus = prior.focus;
            pane.horizontal = prior.horizontal;
            pane.vertical = prior.vertical;
        }
        if !first { out.push(','); }
        first = false;
        out.append("\n    {\"path\":"); json::format_string(out,path);
        out.append(",\"mode\":"); json::format_string(out,layout_name(pane.mode));
        out.append(",\"focus\":"); json::format_int(out,pane.focus);
        out.append(",\"x\":"); json::format_int(out,(pane.horizontal*10000+0.5) as! i64);
        out.append(",\"y\":"); json::format_int(out,(pane.vertical*10000+0.5) as! i64);
        if pane.tree.count>0 {
            out.append(",\"nested_focus\":"); json::format_int(out,clamp(pane.nested_focus,0,pane.tree.count));
            write_cuts(out,pane.tree);
        }
        out.append(",\"tabs\":[");
        var first_tab = true;
        if pane.saved {
            for tab in app.tabs {
                if tab.worktree_id != wt.id || tab.group < 0 || tab.group >= PANE_LIMIT { continue; }
                var key = arena_empty();
                if tab.kind == PaneKind.Editor {
                    if tab.file_idx < 0 || tab.file_idx >= app.documents.len { continue; }
                    key = app.documents[tab.file_idx].path;
                } else if tab.kind == PaneKind.Chat {
                    let si = find_session_idx(app,tab.session_id);
                    if si < 0 { continue; }
                    key = app.sessions[si].kar_chat_id;
                }
                if !first_tab { out.push(','); }
                first_tab = false;
                let bi=if tab.kind==PaneKind.Browser { web_index(app,tab.id) } else { -1 };
                let reference=if bi>=0 { web_saved(app.txt(app.web_tabs[bi].url)) } else { app.txt(key) };
                write_tab_state(out,tab.kind,tab.group,pane.active[tab.group] == tab.id,reference,tab.pinned,app.txt(tab.reference),
                    if tab.kind==PaneKind.Terminal { terminal_layout(app,tab.id) } else { TerminalLayout { .. } });
            }
        } else {
            let prior = app.saved_layouts[old];
            for i in prior.start..prior.start+prior.count {
                let t = app.saved_tabs[i];
                if !first_tab { out.push(','); }
                first_tab = false;
                write_tab_state(out,t.kind,t.group,t.selected,app.txt(t.ref),t.pinned,app.txt(t.reference),
                    if t.shells>=0 { app.saved_shells[t.shells] } else { TerminalLayout { .. } });
            }
        }
        out.append("]}");
    }
    out.append("],\n");
}

fn read_layout(app: AppState&, node: json::Node?) {
    let raw_path=kar_json_field(node,"path");
    if raw_path.len==0 { return; }
    var physical:u8[>..]=[];
    let path=if realpath(raw_path,physical) { physical[..] } else { raw_path[..] };
    if saved_layout_index(app,path)>=0 { return; }
    let mode = kar_json_field(node,"mode");
    let x, okx = json::as_i64(json::member(node,"x"));
    let y, oky = json::as_i64(json::member(node,"y"));
    let focus, okf = json::as_i64(json::member(node,"focus"));
    let tabs = json::member(node,"tabs");
    guard tabs else { return; }
    if !okx || x < 2800 || x > 7200 || !oky || y < 2500 || y > 7500 || !okf || focus < 0 || focus >= PANE_LIMIT { return; }
    var tree=PaneTree { .. };
    let nf,has_nf=json::as_i64(json::member(node,"nested_focus"));
    let has_tree=str_eq(mode,"nested");
    if has_tree || has_nf {
        if !read_cuts(node,tree) { return; }
        if tree.count<1 || (has_tree && focus>tree.count) { return; }
    }
    let layout = if has_tree { SplitLayout.Nested }
        else if str_eq(mode,"vertical") { SplitLayout.SplitVertical }
        else if str_eq(mode,"horizontal") || str_eq(mode,"triple") { SplitLayout.SplitHorizontal }
        else { SplitLayout.Single };
    let start = app.saved_tabs.len;
    var child = tabs.first;
    while child {
        let group, ok = json::as_i64(json::member(child,"group"));
        let selected, valid = json::as_bool(json::member(child,"selected"));
        let kind = kar_json_field(child,"kind");
        if ok && valid && group >= 0 && group < PANE_LIMIT {
            for k in [PaneKind.Chat,PaneKind.Diff,PaneKind.Terminal,PaneKind.Editor,PaneKind.Browser] {
                if str_eq(kind,tab_kind_name(k)) {
                    let pin,has_pin=json::as_bool(json::member(child,"pinned"));
                    let reference=kar_json_field(child,"tab_id");
                    var stable=arena_empty();
                    if reference.len>1 && reference.len<=64 && reference[0]=='t' {
                        var valid_ref=true;
                        for c in reference[1..] { if !digit_byte(c) && c!='-' { valid_ref=false; } }
                        if valid_ref { stable=app.put_txt(reference); }
                    }
                    var shells: i64=-1;
                    if k==PaneKind.Terminal {
                        let focus,valid_focus=json::as_i64(json::member(child,"shell_focus"));
                        var inner=PaneTree { .. };
                        if valid_focus && read_cuts(child,inner) && focus>=0 && focus<=inner.count {
                            shells=app.saved_shells.len;
                            app.saved_shells.push(TerminalLayout { tree:inner, focus:focus, .. });
                        }
                    }
                    app.saved_tabs.push(SavedTab { group,k,selected,app.put_txt(kar_json_field(child,"ref")),has_pin && pin,stable,shells });
                    break;
                }
            }
        }
        child .= child.next;
    }
    app.saved_layouts.push(SavedLayout { app.put_txt(path),layout,focus,x/10000.0,y/10000.0,start,app.saved_tabs.len-start,tree,if has_nf { clamp(nf,0,tree.count) } else { 0 } });
}

fn restore_layout_from_disk(app: AppState&, wi: i64, fallback_sid: i64) -> bool {
    let wt = app.worktrees[wi];
    let dir = str(app.txt(wt.path));
    if !app.restore_workspace { return false; }
    let idx = saved_layout_index(app,dir);
    if idx < 0 { return false; }
    let saved = app.saved_layouts[idx];
    var pane = PaneMemory { saved: true, nested_focus:saved.nested_focus, tree: saved.tree, mode: saved.mode, focus: saved.focus,
        horizontal: saved.horizontal, vertical: saved.vertical, .. };
    var nterm = 0;
    let initial = app.tabs.len;
    for i in saved.start..saved.start+saved.count {
        let t = app.saved_tabs[i];
        let key = str(app.txt(t.ref));
        var tab = TabItem { worktree_id: wt.id, group: t.group, kind: t.kind, session_id: fallback_sid, .. };
        if t.kind == PaneKind.Chat {
            var si = -1;
            for j in app.sessions.len {
                let session = app.sessions[j];
                if session.worktree_id == wt.id && str_eq(app.txt(session.kar_chat_id),key) { si = j; break; }
            }
            if si < 0 { continue; }
            tab.session_id = app.sessions[si].id;
            tab.title = app.sessions[si].title;
            tab.provider = app.sessions[si].provider;
        } else if t.kind == PaneKind.Editor {
            if !document_path_ok(dir,key) || stat_size(str(dir,"/",key),false) > (if picture_path(key) { PICTURE_LIMIT } else { 4194304 }) { continue; }
            var exists = false;
            for doc in app.documents {
                if str_eq(app.txt(doc.dir),dir) && str_eq(app.txt(doc.path),key) { exists = true; break; }
            }
            if exists { continue; }
            tab.file_idx = app.documents.len;
            app.documents.push(Document { dir: wt.path,path: t.ref, .. });
            if picture_path(key) { refresh_photo(app,tab.file_idx); }
            tab.title = app.put_txt(path_basename(key));
        } else if t.kind==PaneKind.Browser {
            tab.title=app.put_txt(tr(app.zh_locale,"浏览器","Browser"));
        } else if t.kind == PaneKind.Terminal {
            nterm++;
            tab.provider = ProviderKind.Shell;
            tab.title = if nterm == 1 { app.put_txt(str("zsh · ",path_basename(dir))) }
                else { app.put_txt(str("zsh ",nterm," · ",path_basename(dir))) };
        } else {
            tab.title = app.put_txt("Diff");
            tab.file_idx = 0;
        }
        tab.id = alloc_id(app);
        tab.pinned=t.pinned;
        tab.reference=t.reference;
        app.tabs.push(tab);
        if t.kind==PaneKind.Browser { web_restore(app,tab,key); }
        if t.kind==PaneKind.Terminal && t.shells>=0 {
            var layout=app.saved_shells[t.shells];
            layout.tab=tab.id;
            layout.keys[0]=tab.id;
            for j in 1..layout.tree.count+1 { layout.keys[j]=alloc_id(app); }
            app.terminal_layouts.push(layout);
        }
        if t.selected || pane.active[t.group] < 0 { pane.active[t.group] = tab.id; }
    }
    if saved.count > 0 && initial == app.tabs.len { return false; }
    app.terminal_sequence = max(app.terminal_sequence,nterm);
    // Only selected files in the saved groups need initial snapshots.
    for g in 0..PANE_LIMIT {
        let ti = find_tab_idx(app,pane.active[g]);
        if ti < 0 || app.tabs[ti].kind != PaneKind.Editor || is_photo(app,app.tabs[ti].file_idx) { continue; }
        let path = str(app.txt(app.documents[app.tabs[ti].file_idx].path));
        if load_file_into_code_editor(app,dir,path) { park_document(app); }
        else {
            remove_tab_at(app.tabs,ti);
            pane.active[g] = -1;
            for other in app.tabs {
                if other.worktree_id == wt.id && other.group == g { pane.active[g] = other.id; break; }
            }
        }
    }
    app.worktrees[wi].panes = pane;
    true
}

fn serialize_state_json(app: AppState&) -> u8[>..] {
    var out: u8[>..] = [];
    out.append("{\n");
    out.append("  \"version\": 7,\n");
    out.append("  \"dark_mode\": "); json::format_bool(out, app.dark_mode); out.append(",\n");
    out.append("  \"zh_locale\": "); json::format_bool(out, app.zh_locale); out.append(",\n");
    out.append("  \"enabled_clis\": "); json::format_int(out,app.enabled_clis); out.append(",\n");
    write_model_preferences(app,out);
    out.append("  \"submit_with_mod\": "); json::format_bool(out,app.submit_with_mod); out.append(",\n");
    out.append("  \"voice_language\": "); json::format_int(out,app.chat.language); out.append(",\n");
    out.append("  \"voice_speed\": "); json::format_int(out,app.chat.speed); out.append(",\n");
    out.append("  \"voice_id\": "); json::format_string(out,chat_voice_identifier(app)); out.append(",\n");
    out.append("  \"in_app_localhost\": "); json::format_bool(out,app.browser_links.local); out.append(",\n");
    out.append("  \"in_app_web\": "); json::format_bool(out,app.browser_links.web); out.append(",\n");
    out.append("  \"in_app_pr\": "); json::format_bool(out,app.browser_links.pull_request); out.append(",\n");
    out.append("  \"restore_workspace\": "); json::format_bool(out,app.restore_workspace); out.append(",\n");
    out.append("  \"check_updates\": "); json::format_bool(out,app.check_updates); out.append(",\n");
    out.append("  \"auto_cli_updates\": "); json::format_bool(out,app.auto_cli_updates); out.append(",\n");
    out.append("  \"reduced_motion\": "); json::format_bool(out, app.reduced_motion); out.append(",\n");
    out.append("  \"full_width_chat\": "); json::format_bool(out, app.full_width_chat); out.append(",\n");
    out.append("  \"sidebar_open\": "); json::format_bool(out, app.sidebar_open); out.append(",\n");
    // Preserve the integer fields for existing readers and the half-point
    // position of a divider on a Retina display for current readers.
    let left_twice=(app.sidebar_width*2+0.5) as! i64;
    out.append("  \"sidebar_width\": "); json::format_int(out,left_twice/2); out.append(",\n");
    if left_twice%2==1 { out.append("  \"sidebar_width_half\": true,\n"); }
    out.append("  \"sidebar_show_projects\": "); json::format_bool(out,app.sidebar_show_projects); out.append(",\n");
    out.append("  \"sidebar_chat_filter\": "); json::format_int(out,app.sidebar_chat_filter); out.append(",\n");
    out.append("  \"sidebar_show_time\": "); json::format_bool(out,app.sidebar_show_time); out.append(",\n");
    out.append("  \"sidebar_group\": "); json::format_int(out,app.sidebar_group); out.append(",\n");
    out.append("  \"sidebar_oldest_first\": "); json::format_bool(out,app.sidebar_oldest_first); out.append(",\n");
    out.append("  \"sidebar_sort_status\": "); json::format_bool(out,app.sidebar_sort_status); out.append(",\n");
    out.append("  \"sidebar_details\": "); json::format_int(out,app.sidebar_details); out.append(",\n");
    out.append("  \"sidebar_statuses\": "); json::format_int(out,app.sidebar_statuses); out.append(",\n");
    out.append("  \"sidebar_pull_filter\": "); json::format_int(out,app.sidebar_pull_filter); out.append(",\n");
    out.append("  \"sidebar_environment\": "); json::format_int(out,app.sidebar_environment); out.append(",\n");
    out.append("  \"sidebar_source\": "); json::format_int(out,app.sidebar_source); out.append(",\n");
    out.append("  \"apps_panel_open\": "); json::format_bool(out, app.apps_panel_open); out.append(",\n");
    let right_twice=(app.apps_panel_width*2+0.5) as! i64;
    out.append("  \"apps_panel_width\": "); json::format_int(out,right_twice/2); out.append(",\n");
    if right_twice%2==1 { out.append("  \"apps_panel_width_half\": true,\n"); }
    // A saved 540 pt split can be a user choice, not the initial 50% split.
    // Keep the unclamped ratio even if a narrow window hides the panel.
    if app.web_split_width==app.apps_panel_width && app.web_split_ratio>0 && app.web_split_ratio<1 {
        out.append("  \"apps_panel_ratio_ppm\": ");
        json::format_int(out,(app.web_split_ratio*1000000+0.5) as! i64);
        out.append(",\n");
    }
    out.append("  \"split_ratio_pct\": "); json::format_int(out, (app.split_ratio * 100.0) as! i64); out.append(",\n");
    out.append("  \"auto_save\": "); json::format_bool(out,app.auto_save); out.append(",\n");
    out.append("  \"final_newline\": "); json::format_bool(out,app.final_newline); out.append(",\n");
    out.append("  \"diff_tree\": "); json::format_bool(out,app.review.tree); out.append(",\n");
    out.append("  \"diff_wrap\": "); json::format_bool(out,app.review.wrap); out.append(",\n");
    out.append("  \"diff_numbers\": "); json::format_bool(out,app.review.numbers); out.append(",\n");
    out.append("  \"diff_spaces\": "); json::format_bool(out,app.review.spaces); out.append(",\n");
    out.append("  \"diff_collapse\": "); json::format_bool(out,app.review.collapse); out.append(",\n");
    out.append("  \"diff_tree_width\": "); json::format_int(out,app.review.tree_width as! i64); out.append(",\n");
    out.append("  \"customize_plugins\": "); json::format_int(out,app.customize_plugins); out.append(",\n");
    out.append("  \"customize_mcps\": "); json::format_int(out,app.customize_mcps); out.append(",\n");
    out.append("  \"customize_hooks\": "); json::format_int(out,app.customize_hooks); out.append(",\n");
    out.append("  \"customize_rules_always\": "); json::format_bool(out,app.customize_rules_always); out.append(",\n");
    out.append("  \"disabled_integrations\": [");
    for i in app.disabled_integrations.len {
        if i>0 { out.push(','); }
        json::format_string(out,app.txt(app.disabled_integrations[i]));
    }
    out.append("],\n");
    serialize_layouts(app,out);
    out.append("  \"diff_side_by_side\": "); json::format_bool(out, app.diff_side_by_side); out.append("\n");
    out.append("}\n");
    out
}

fn apply_state_json(app: AppState&, raw: const u8[:]) -> bool {
    var doc: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, doc, decoded);
    if err.len > 0 { return false; }
    let dm, ok_dm = json::as_bool(json::member(root, "dark_mode"));
    if ok_dm { app.dark_mode = dm; }
    let zh, ok_zh = json::as_bool(json::member(root, "zh_locale"));
    if ok_zh { app.zh_locale = zh; }
    let enabled,has_enabled=json::as_i64(json::member(root,"enabled_clis"));
    if has_enabled && enabled>=0 && enabled<8 { app.enabled_clis=enabled; }
    read_model_preferences(app,root);
    let modified,has_modified=json::as_bool(json::member(root,"submit_with_mod"));
    let language,has_language=json::as_i64(json::member(root,"voice_language"));
    let speed,has_speed=json::as_i64(json::member(root,"voice_speed"));
    if has_modified { app.submit_with_mod=modified; }
    let in_app_localhost,has_in_app_localhost=json::as_bool(json::member(root,"in_app_localhost"));
    if has_in_app_localhost { app.browser_links.local=in_app_localhost; }
    let in_app_web,has_in_app_web=json::as_bool(json::member(root,"in_app_web"));
    if has_in_app_web { app.browser_links.web=in_app_web; }
    let in_app_pr,has_in_app_pr=json::as_bool(json::member(root,"in_app_pr"));
    if has_in_app_pr { app.browser_links.pull_request=in_app_pr; }
    let restore_workspace,has_restore_workspace=json::as_bool(json::member(root,"restore_workspace"));
    if has_restore_workspace { app.restore_workspace=restore_workspace; }
    let check_updates,has_check_updates=json::as_bool(json::member(root,"check_updates"));
    if has_check_updates { app.check_updates=check_updates; }
    let auto_cli_updates,has_auto_cli_updates=json::as_bool(json::member(root,"auto_cli_updates"));
    if has_auto_cli_updates { app.auto_cli_updates=auto_cli_updates; }
    if has_language && language>=0 && language<3 { app.chat.language=language; }
    if has_speed && speed>=0 && speed<4 { app.chat.speed=speed; }
    restore_chat_voice(app,kar_json_field(root,"voice_id"));
    let rm, ok_rm = json::as_bool(json::member(root, "reduced_motion"));
    if ok_rm { app.reduced_motion = rm; }
    let full_width, has_full_width = json::as_bool(json::member(root, "full_width_chat"));
    if has_full_width { app.full_width_chat = full_width; }
    let lo, ok_lo = json::as_bool(json::member(root, "sidebar_open"));
    if ok_lo { app.sidebar_open = lo; }
    let lw, ok_lw = json::as_i64(json::member(root, "sidebar_width"));
    if ok_lw && lw >= SIDEBAR_MIN_W && lw <= SIDEBAR_MAX_W {
        let half,_=json::as_bool(json::member(root,"sidebar_width_half"));
        app.sidebar_width=if half && lw<SIDEBAR_MAX_W { lw+0.5 } else { lw };
    }
    let projects,has_projects=json::as_bool(json::member(root,"sidebar_show_projects"));
    if has_projects { app.sidebar_show_projects=projects; }
    let filter,has_filter=json::as_i64(json::member(root,"sidebar_chat_filter"));
    if has_filter && filter>=0 && filter<=7 { app.sidebar_chat_filter=filter; }
    let ages,has_ages=json::as_bool(json::member(root,"sidebar_show_time"));
    if has_ages { app.sidebar_show_time=ages; }
    let grouping,has_grouping=json::as_i64(json::member(root,"sidebar_group"));
    // Project and worktree keep their original IDs. Retired flat lists
    // become recent lists, never a newly introduced status group.
    if has_grouping && grouping>=0 && grouping<=SB_GROUP_SOURCE {
        app.sidebar_group=if grouping==3 { SB_GROUP_RECENT } else { grouping };
    }
    let oldest,has_oldest=json::as_bool(json::member(root,"sidebar_oldest_first"));
    if has_oldest { app.sidebar_oldest_first=oldest; }
    let by_status,has_by_status=json::as_bool(json::member(root,"sidebar_sort_status"));
    if has_by_status { app.sidebar_sort_status=by_status; }
    let details,has_details=json::as_i64(json::member(root,"sidebar_details"));
    if has_details && details>=0 && details<64 { app.sidebar_details=details; }
    let statuses,has_statuses=json::as_i64(json::member(root,"sidebar_statuses"));
    if has_statuses && statuses>=0 && statuses<64 { app.sidebar_statuses=statuses; }
    let pull,has_pull=json::as_i64(json::member(root,"sidebar_pull_filter"));
    if has_pull && pull>=0 && pull<=2 { app.sidebar_pull_filter=pull; }
    let environment,has_environment=json::as_i64(json::member(root,"sidebar_environment"));
    if has_environment && environment>=0 && environment<=3 { app.sidebar_environment=environment; }
    let source,has_source=json::as_i64(json::member(root,"sidebar_source"));
    if has_source && source>=0 && source<=3 { app.sidebar_source=source; }
    let ro, ok_ro = json::as_bool(json::member(root, "apps_panel_open"));
    if ok_ro { app.apps_panel_open = ro; }
    let rw, ok_rw = json::as_i64(json::member(root, "apps_panel_width"));
    if ok_rw && rw >= APPS_MIN_W && rw <= 16384 {
        let half,_=json::as_bool(json::member(root,"apps_panel_width_half"));
        app.apps_panel_width=if half && rw<16384 { rw+0.5 } else { rw };
        let ratio,valid=json::as_i64(json::member(root,"apps_panel_ratio_ppm"));
        app.web_split_ratio=if valid && ratio>0 && ratio<1000000 { ratio/1000000.0 } else { 0.0 };
        app.web_split_width=if app.web_split_ratio>0 { app.apps_panel_width } else { 0.0 };
    }
    let sp, ok_sp = json::as_i64(json::member(root, "split_ratio_pct"));
    if ok_sp && sp >= 28 && sp <= 72 { app.split_ratio = sp / 100.0; }
    let rtree,ok_tree=json::as_bool(json::member(root,"diff_tree"));
    if ok_tree { app.review.tree=rtree; }
    let rwrap,ok_wrap=json::as_bool(json::member(root,"diff_wrap"));
    if ok_wrap { app.review.wrap=rwrap; }
    let rnumbers,ok_numbers=json::as_bool(json::member(root,"diff_numbers"));
    if ok_numbers { app.review.numbers=rnumbers; }
    let rspaces,ok_spaces=json::as_bool(json::member(root,"diff_spaces"));
    if ok_spaces { app.review.spaces=rspaces; }
    let rcollapse,ok_collapse=json::as_bool(json::member(root,"diff_collapse"));
    if ok_collapse { app.review.collapse=rcollapse; }
    let rtree_width,ok_tree_width=json::as_i64(json::member(root,"diff_tree_width"));
    if ok_tree_width { app.review.tree_width=clamp(rtree_width,150,400); }
    let cplug,ok_cplug=json::as_i64(json::member(root,"customize_plugins"));
    if ok_cplug { app.customize_plugins=cplug & 0x1f; }
    let cmcp,ok_cmcp=json::as_i64(json::member(root,"customize_mcps"));
    if ok_cmcp { app.customize_mcps=cmcp & 0x0f; }
    let chook,ok_chook=json::as_i64(json::member(root,"customize_hooks"));
    if ok_chook { app.customize_hooks=chook & 0x0f; }
    let crules,ok_crules=json::as_bool(json::member(root,"customize_rules_always"));
    if ok_crules { app.customize_rules_always=crules; }
    let ds, ok_ds = json::as_bool(json::member(root, "diff_side_by_side"));
    if ok_ds { app.diff_side_by_side = ds; }
    let auto, has_auto = json::as_bool(json::member(root,"auto_save"));
    let newline, has_newline = json::as_bool(json::member(root,"final_newline"));
    if has_auto { app.auto_save = auto; }
    if has_newline { app.final_newline = newline; }
    app.saved_layouts.clear();
    app.saved_tabs.clear();
    app.saved_shells.clear();
    app.last_tree = app.put_txt(kar_json_field(root,"active_tree"));
    app.disabled_integrations.clear();
    let disabled=json::member(root,"disabled_integrations");
    if disabled {
        var entry=disabled.first;
        while entry {
            let key,valid=json::as_string(entry);
            if valid && key.len>0 { app.disabled_integrations.push(app.put_txt(key)); }
            entry .= entry.next;
        }
    }
    let layouts = json::member(root,"layouts");
    if layouts {
        var row = layouts.first;
        while row {
            read_layout(app,row);
            row .= row.next;
        }
    }
    true
}

fn save_state_to_disk(app: AppState&, path: const u8[:]) -> bool {
    let payload = serialize_state_json(app);
    write_file_atomic(path, payload)
}

fn save_default_state(app: AppState&) -> bool {
    let dir = config_dir_path();
    let _ = make_dir(dir);
    save_state_to_disk(app, state_file_path())
}

fn load_default_state(app: AppState&) -> bool {
    var raw: u8[>..] = [];
    if !read_file(state_file_path(), raw) { return false; }
    apply_state_json(app, raw)
}
