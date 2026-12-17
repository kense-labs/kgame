namespace kgame;
import kgpui;
import dictionary;
import std;
import math;
import src.ui.chat_actions;
import src.ui.chat_text;
import src.ui.chat_content;
import src.ui.chat_markdown;

// A browser note is presentation metadata on the sent crop. Keep the
// original message for context, copy, retry and rollback. Plain text on
// either side of each generated block still uses the ordinary chat layout.
let CHAT_NOTE_ICON_SLOT:f32=18;
struct ChatNoteLine {
    first:i64, end:i64, tag:Span, text:Span, tag_width:f32,
}
fn chat_prompt_layout(app:AppState&,o:ChatOwner,body:const u8[:],width:f32,
                      notes:ChatNoteLine[>..<]&,goal:bool=false) -> i64,f32 {
    let style=ChatStyle {size:15,flow:ChatFlow.Literal,..};
    var cursor=0;
    var rows=0;
    var widest:f32=0;
    for f in app.attachments {
        if f.message!=o.message || f.sid!=o.session || f.worktree!=o.tree || !f.image ||
           f.note_start<cursor || f.note_size<=0 || f.note_start+f.note_size>body.len || f.note_text.len==0 { continue; }
        let prior=trim_slice(body[cursor..f.note_start]);
        if prior.len>0 || (goal && cursor==0) {
            let n,w=chat_literal_lines(o.group,prior,width,style,goal && cursor==0);
            rows+=n;
            widest=max(widest,w);
        }
        let tag=app.txt(f.note_tag);
        let text=app.txt(f.note_text);
        let first=chat_layouts[o.group].count;
        var tag_width:f32=0;
        if tag.len>0 {
            let name=chat_layout_line(o.group,tag,512,style);
            tag_width=min(ceil(name.width),max(0.0,(width-CHAT_NOTE_ICON_SLOT)*0.45));
        }
        let caption=if tag.len>0 { str(": ",text) } else { str(text) };
        let n,w=chat_literal_lines(o.group,caption,max(8.0,width-CHAT_NOTE_ICON_SLOT-tag_width),style);
        rows+=n;
        widest=max(widest,w+CHAT_NOTE_ICON_SLOT+tag_width);
        notes.push(ChatNoteLine {first,chat_layouts[o.group].count,f.note_tag,f.note_text,tag_width});
        cursor=f.note_start+f.note_size;
    }
    if notes.len==0 {
        let n,w=chat_literal_lines(o.group,body,width,style,goal);
        return n,w;
    }
    let tail=trim_slice(body[cursor..]);
    if tail.len>0 {
        let n,w=chat_literal_lines(o.group,tail,width,style);
        rows+=n;
        widest=max(widest,w);
    }
    return rows,widest;
}
fn chat_note_row(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,o:ChatOwner,n:ChatNoteLine,left:i64) -> i64 {
    let tag=app.txt(n.tag);
    let ink=if th.dark { c_rgb(0x71aeff) } else { th.codex_accent };
    let label=str("Web annotation: ",tag,if tag.len>0 { ": " } else { "" },app.txt(n.text));
    let first=n.first+(if tag.len>0 { 1 } else { 0 });
    var used=0;
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_start().w_full().min_w(0).flex_shrink_0()
        .accessible(kgpui::Role.Group),label) { u,row =>
        let _=u.container(row,kgpui::div(uid()).flex_row().items_center().w(CHAT_NOTE_ICON_SLOT).h(24).flex_shrink_0()) { v,slot =>
            let _=el_icon(v,slot,ICON_WEB_ANNOTATE,16,ink);
        };
        if n.tag_width>0 {
            let _=u.child(row,kgpui::div(uid()).w(n.tag_width).h(24).flex_shrink_0().text_color(ink).font_weight(418)
                .text_size(15).line_height(24).whitespace_nowrap().truncate(),tag);
        }
        let _=u.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0)) { v,column =>
            for i in first..n.end {
                if used>=left { break; }
                chat_show_line(v,column,th,o,i,0,24,th.ink_primary,kgpui::Role.Paragraph,0,left-used);
                used+=chat_layouts[o.group].lines[i].rows;
            }
        };
    };
    used
}

fn scroll_handle_for_group(app: AppState&, group: i64) -> kgpui::ScrollHandle {
    if group == 0 { return app.chat0_scroll; }
    if group == 1 { return app.chat1_scroll; }
    if group==2 { return app.chat2_scroll; }
    kgpui::scroll_handle(scroll_id_for_group(group))
}

fn scroll_id_for_group(group: i64) -> i64 {
    if group == 0 { return 9002; }
    if group == 1 { return 9003; }
    if group==2 { return 9004; }
    70000400+group
}

let MODEL_BUTTON: i64 = 70000300;
let PERMISSION_POPOVER: i64 = 9460;
let MODEL_POPOVER: i64 = 9461;

let CHAT_SHORTCUTS:i64=73000600;
let CHAT_SHORTCUT_GROUP:i64=73000607;
let CHAT_SHORTCUT_TOGGLE:i64=73000608;
let ACT_CHAT_SHORTCUTS_TOGGLE:i64=73000609;

let CHAT_REVIEW_CARD:i64=73000610;
let CHAT_REVIEW_HEADER:i64=73000611;
let CHAT_REVIEW_ROW:i64=73000612;
let CHAT_REVIEW_LIMIT:i64=4;

struct ChatChanges {
    count:i64=0, added:i64=0, removed:i64=0,
    rows:i64[4]=[0;4],
}

// The workspace shortcut and Git commands reflect all local changes.
// Preserve the actual diff indices even if other worktrees precede this one.
fn chat_changes(app:AppState&) -> ChatChanges {
    var changes=ChatChanges {..};
    for i in app.diff_files.len {
        let f=app.diff_files[i];
        if f.worktree_id!=app.active_worktree_id { continue; }
        if changes.count<changes.rows.len { changes.rows[changes.count]=i; }
        changes.count++;
        changes.added+=f.additions;
        changes.removed+=f.deletions;
    }
    changes
}

struct ChatReviewFile {
    path:Span, index:i64= -1, added:i64=0, removed:i64=0, created:bool=false,
}
struct ChatReviewFiles {
    count:i64=0,
    rows:ChatReviewFile[CHAT_REVIEW_LIMIT]=[ChatReviewFile {..};CHAT_REVIEW_LIMIT],
}

// A tool turn owns only its successful writes. Read-only, failed and stale
// tool events must not turn unrelated working-tree edits into assistant output.
// Reconcile paths against the current diff without relying on its ordering.
fn chat_review_files(app:AppState&,owner:ChatOwner) -> ChatReviewFiles {
    var card=ChatReviewFiles {..};
    if owner.live || owner.kind!=MsgKind.AssistantText { return card; }
    let si=find_session_idx(app,owner.session);
    if si<0 || app.sessions[si].worktree_id!=owner.tree ||
       (owner.turn>0 && app.sessions[si].kar_turns>owner.turn) { return card; }
    // Kar restores writes after its answer placeholder. Walk back to the
    // prompt, ignoring other sessions, and reject actions from older replies.
    // Local rows with no turn ID can only claim tools before their answer.
    var first=app.messages.len;
    var end=first;
    var found_owner=false;
    while first>0 {
        first--;
        let m=app.messages[first];
        if m.session_id!=owner.session { continue; }
        if m.kind==MsgKind.UserPrompt && m.tool_offset<0 { first++; break; }
        if m.kind!=MsgKind.AssistantText { continue; }
        if found_owner && owner.turn<=0 { first++; break; }
        if !found_owner {
            if m.id!=owner.message || m.kar_turn!=owner.turn { return card; }
            found_owner=true;
            if owner.turn<=0 { end=first; }
        }
    }
    if !found_owner { return card; }
    var paths=dictionary<const u8[:],i64> {..};
    var files:ChatReviewFile[>..<]=[];
    for i in first..end {
        let m=app.messages[i];
        if m.session_id!=owner.session || m.kar_turn!=owner.turn || m.kind!=MsgKind.ToolRow { continue; }
        let title=app.txt(m.title);
        if m.tool_path.len==0 || !chat_written(app,m) { continue; }
        let path=app.txt(m.tool_path);
        let found=paths.get(path);
        var slot=files.len;
        if found { slot=found; }
        else {
            let _=paths.insert(path,slot);
            files.push(ChatReviewFile {path:m.tool_path,..});
        }
        if title=="create_file" {
            files[slot].created=true;
            files[slot].added=m.delta_add;
            files[slot].removed=0;
        } else if files[slot].created {
            files[slot].added=max(0,files[slot].added+m.delta_add-m.delta_del);
        } else {
            files[slot].added+=m.delta_add;
            files[slot].removed+=m.delta_del;
        }
    }
    if files.len==0 { return card; }
    for i in app.diff_files.len {
        let f=app.diff_files[i];
        if f.worktree_id!=owner.tree { continue; }
        let found=paths.get(app.txt(f.path));
        if found { files[found].index=i; }
    }
    for file in files {
        if file.index<0 { continue; }
        if card.count<CHAT_REVIEW_LIMIT { card.rows[card.count]=file; }
        card.count++;
    }
    card
}

// Reserve the same advance for every digit so live totals do not move
// horizontally when a narrow digit is replaced. Keep one accessible name.
fn chat_change_count(ui:kgpui::Elements&,parent:i64,value:const u8[:],color:kgpui::Rgba,rail:bool) {
    if !rail {
        let _=el_nowrap(ui,parent,value,14,color,418);
        return;
    }
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().flex_shrink_0()
        .mb(0.5).accessible(kgpui::Role.Label),value) { u,total =>
        for j in value.len {
            let width:f32=if value[j]=='-' { 7.5 } else { 8.5 };
            let _=u.child(total,kgpui::div(uid()).w(width).flex_shrink_0().text_center()
                .text_size(14).font_weight(418).text_color(color).whitespace_nowrap(),value[j..j+1]);
        }
    };
}

fn chat_change_counts(ui:kgpui::Elements&,parent:i64,th:Theme,added:i64,removed:i64,rail:bool=false) {
    if added>0 { chat_change_count(ui,parent,str("+",added),if !th.dark { th.git_added } else if rail { c_rgb(0x42cb7e) } else { c_rgb(0x6cc885) },rail); }
    if removed>0 { chat_change_count(ui,parent,str("-",removed),if !th.dark { th.git_deleted } else if rail { c_rgb(0xff6161) } else { c_rgb(0xff6868) },rail); }
}

fn chat_review_card(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,owner:ChatOwner,width:f32) {
    if width<234 { return; }
    let changes=chat_review_files(app,owner);
    if changes.count==0 { return; }
    let zh=app.zh_locale;
    let shown=min(changes.count,CHAT_REVIEW_LIMIT);
    let label=if zh { str(changes.count," 个文件已更改") }
        else { str(changes.count,if changes.count==1 { " file changed" } else { " files changed" }) };
    let review=tr(zh,"审核","Review");
    let ink=if th.dark { c_rgb(0xbbbbbb) } else { th.ink_secondary };
    let target=changes.rows[0].path;
    let _=ui.container(parent,kgpui::div(uid()).w_full().mt(8).pl(if width<400 { 0 } else { 12 })
        .pr(if width<400 { 0 } else { 14 }).min_w(0).flex_shrink_0()) { a,wrap =>
        let _=a.container(wrap,kgpui::div(CHAT_REVIEW_CARD).flex_col().w_full().min_w(0).h(40+28*shown)
            .pt(4).px(4).rounded(12).border_1().border_color(if th.dark { c_rgb(0x343434) } else { th.border })
            .bg(th.editor_surface).overflow_hidden()) { b,card =>
            let _=b.container(card,kgpui::div(CHAT_REVIEW_HEADER).flex_row().w_full().min_w(0).h(28).items_center().px(8).gap(6)
                .rounded(7).hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring)
                .on_click(chat_bind(ChatCommand {owner,ChatOp.ReviewChanges,target,1})),"Review changed files") { c,row =>
                let _=el_label_grow(c,row,label,14,ink,418);
                let _=el_nowrap(c,row,review,14,ink,418);
            };
            for slot in shown {
                let file=changes.rows[slot];
                let path=app.txt(file.path);
                let name=path_basename(path);
                var duplicate=false;
                for other in shown {
                    if slot!=other && path_basename(app.txt(changes.rows[other].path))==name { duplicate=true; break; }
                }
                let _=b.container(card,kgpui::div(CHAT_REVIEW_ROW+slot).flex_row().w_full().h(28).min_w(0).pl(10.5).pr(8).gap(7)
                    .items_center().rounded(7).hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring)
                    .on_click(chat_bind(ChatCommand {owner,ChatOp.ReviewFile,file.path,1})),str("Review file: ",path)) { c,row =>
                    let _=el_icon(c,row,if markdown_path(path) { ICON_MARKDOWN } else { ICON_FILE },14,
                        if th.dark { c_rgb(0xaaaaaa) } else { th.ink_muted });
                    let _=el_label_grow(c,row,if duplicate { path } else { name },14,ink,418);
                    chat_change_counts(c,row,th,file.added,file.removed);
                };
            }
        };
    };
}

// Keep the feed anchored while the full Apps panel replaces the shortcuts.
// The extra column only consumes space outside the 764pt reading width.
fn build_chat_surface(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,eff:EffectiveLayout,group:i64,sid:i64,width:f32,home:bool) {
    let wi=find_worktree_idx(app,app.active_worktree_id);
    let eligible=eff.groups==1 && wi>=0 && !home && !task_review_open(app,sid) && app.viewport_h>=440;
    let changes=if app.focused_group==group && !home { chat_changes(app) } else { ChatChanges {..} };
    let phase=if app.motion.dock_session==sid && !app.reduced_motion { app.motion.cur_dock } else { 0.0 };
    let room=width+eff.right_w;
    let space=if eligible && room>=1024.0 { clamp(room-836.0,188.0,260.0) } else { 0.0 };
    let fold=if app.reduced_motion { if app.motion.shortcuts_collapsed { 1.0 } else { 0.0 } } else { app.motion.cur_shortcut_fold };
    let rail=max(0.0,(space-max(0.0,space-40.0)*fold)*(1.0-phase)-eff.right_w);
    if rail<1 {
        build_chat_pane(ui,parent,app,th,group,sid,width,changes);
        return;
    }
    let _=ui.container(parent,kgpui::div(uid()).flex_row().flex_1().w_full().min_w(0).min_h(0).overflow_hidden()) { u,body =>
        let _=u.container(body,kgpui::div(uid()).flex_col().flex_1().min_w(0).h_full().overflow_hidden()) { v,center =>
            build_chat_pane(v,center,app,th,group,sid,width-rail,changes);
        };
        let faded=clamp((rail-140.0)/60.0,0.0,1.0);
        let closed=app.motion.shortcuts_collapsed;
        let alpha=if closed { clamp(rail/40.0,0.0,1.0) } else { faded };
        let _=u.container(body,kgpui::div(CHAT_SHORTCUTS).w(rail).flex_shrink_0().h_full().pl(4).pr(12).pt(4)
            .flex_col().overflow_hidden().opacity(alpha)) { v,col =>
            if alpha<=0 || app.apps_panel_open { return; }
            let _=v.container(col,kgpui::div(CHAT_SHORTCUT_GROUP).w_full().min_w(0).flex_col().track_pointer()
                .accessible(kgpui::Role.Group),"Working location") { a,list =>
                let zh=app.zh_locale;
                let state=live_host.state;
                let reveal=closed || (state.hover>CHAT_SHORTCUTS && state.hover<=CHAT_SHORTCUT_TOGGLE) ||
                    state.focus==CHAT_SHORTCUT_TOGGLE || state.capture==CHAT_SHORTCUT_TOGGLE;
                let _=a.container(list,kgpui::div(uid()).w_full().min_w(0).flex_row().justify_end().items_center().h(24)) { b,head =>
                    if !closed {
                        let wt=app.worktrees[wi];
                        let pi=find_project_idx(app,wt.project_id);
                        let location_name=if wt.is_primary && pi>=0 && app.projects[pi].name.len>0 { app.projects[pi].name } else { wt.name };
                        let title=str(tr(zh,"工作位置：","Working in: "),app.txt(location_name));
                        let _=b.child(head,kgpui::div(uid()).flex_1().min_w(0).pl(8).mt(0.75).text_size(13).line_height(18)
                            .text_color(if th.dark { c_rgb(0x9f9f9f) } else { th.ink_muted }).font_weight(418).text_left().truncate(),title);
                    }
                    let _=b.container(head,kgpui::div(CHAT_SHORTCUT_TOGGLE).w(24).h(24).flex_shrink_0().items_center().justify_center()
                        .rounded(6).opacity(if reveal { 1.0 } else { 0.0 }).hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring)
                        .aria_expanded(!closed).on_click(ACT_CHAT_SHORTCUTS_TOGGLE),
                        if closed { tr(zh,"展开","Expand") } else { tr(zh,"收起","Collapse") }) { c,toggle =>
                        let _=el_icon(c,toggle,if closed { ICON_RAIL_EXPAND } else { ICON_RAIL_COLLAPSE },14,if th.dark { c_rgb(0x898989) } else { th.ink_muted });
                    };
                };
                if closed { return; }
                let names=[tr(zh,"文件","Files"),tr(zh,"更改","Changes"),tr(zh,"终端","Terminal"),tr(zh,"浏览器","Browser"),tr(zh,"画布","Canvas"),tr(zh,"侧边对话","Side chat")];
                let labels=["Open files","Open changes","Open terminal","Open browser","Open canvas","Open side chat"];
                let icons=[ICON_FILE,ICON_RAIL_CHANGES,ICON_RAIL_TERMINAL,ICON_BROWSER,ICON_CANVAS,ICON_SIDE_CHAT];
                let actions=[ACT_APPS_SELECT_BASE+2,ACT_APPS_SELECT_BASE+1,ACT_APPS_SELECT_BASE+3,ACT_APPS_SELECT_BASE+4,ACT_APPS_SELECT_BASE+6,ACT_SPLIT_RIGHT];
                for i in names.len {
                    let _=a.container(list,kgpui::div(CHAT_SHORTCUTS+1+i).w_full().min_w(0).h(28).flex_row().items_center().pl(8).pr(8).gap(5)
                        .rounded(7).overflow_hidden().hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring).on_click(actions[i]),labels[i]) { z,row =>
                        let _=z.container(row,kgpui::div(uid()).w(16).h(16).flex_shrink_0().items_center().justify_center()) { b,slot =>
                            let _=el_icon(b,slot,icons[i],if i==2 { 16 } else { 14 },if th.dark { c_rgb(0xa9a9a9) } else { th.ink_muted });
                        };
                        let changes_row=i==1 && rail>=202 && changes.count>0;
                        var text=kgpui::div(uid()).text_size(14).line_height(20).font_weight(500).letter_spacing(NAV_LETTER_SPACING).text_left()
                            .text_color(if th.dark { c_rgb(0xbababa) } else { th.ink_secondary }).whitespace_nowrap();
                        if changes_row && zh { text=text.w(29).flex_shrink_0(); }
                        else if !changes_row { text=text.flex_1().min_w(0).truncate(); }
                        let _=z.child(row,text,names[i]);
                        if changes_row { chat_change_counts(z,row,th,changes.added,changes.removed,true); }
                    };
                }
            };
        };
    };
}

fn build_chat_pane(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, group: i64, session_id: i64, pane_w: f32, changes:ChatChanges) {
    let sidx = find_session_idx(app, session_id);
    let short_pane=app.plan.frames[group].h<480;
    let compact = pane_w < 460.0;
    let is_focused_group = app.focused_group == group;
    let ji = stream_index(app,session_id);
    let is_streaming = ji >= 0;
    let multi=sidx>=0 && app.sessions[sidx].multitask;
    let purple=if th.dark { c_rgb(0xad90ff) } else { c_rgb(0x6c48ca) };

    let backend = chat_backend(app,session_id);
    let perm = if sidx >= 0 { local_permission(app.sessions[sidx]) } else { PermissionMode.FullAccess };
    let restricted=sidx>=0 && app.sessions[sidx].permission==PermissionMode.PlanOnly;

    var msg_count = 0;
    for m in app.messages {
        if m.session_id == session_id { msg_count++; }
    }

    // Keep the task and composer together on a new thread. Short splits and
    // growing drafts collapse the welcome controls before they can clip input.
    let empty_thread=msg_count==0;
    let editor_h=if is_focused_group { app.motion.cur_composer_height } else { 46.0 };
    let h=app.plan.frames[group].h;
    let welcome=empty_thread && welcome_fits(h,editor_h,welcome_extra_height(app,session_id,group,pane_w));
    // Keep the empty composer a fixed distance from the pane midpoint.
    // Use the same inset when the first message starts the dock animation.
    let bottom_space:f32=120;
    let phase=if !empty_thread && app.motion.dock_session==session_id && !short_pane && !app.reduced_motion {
        app.motion.cur_dock
    } else { 0.0 };
    let input_h=editor_h+max(0.0,57.0-editor_h)*(if welcome { 1.0 } else { phase });
    // Match the first frame to the welcome field, including the gap
    // between the docked composer and its workspace controls.
    let footer_h=COMPOSER_FOOTER_GAP+COMPOSER_FOOTER_ROW+COMPOSER_FOOTER_BOTTOM;
    let settling=max(0.0,(h-HEADER_H-app.motion.dock_extra-6.0-51.0-max(57.0,editor_h)+bottom_space)*0.5-footer_h)*phase;
    let ready=backend_is_ready(app,backend);
    let zh=app.zh_locale;
    let pane = kgpui::div(uid())
        .flex_col().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden();

    let _ = ui.container(parent, pane) { u, root =>
        if multi && is_focused_group && task_review_open(app,session_id) {
            task_review_panel(u,root,app,th,pane_w,purple);
            return;
        }
        let sc_id = scroll_id_for_group(group);
        let sc_handle = scroll_handle_for_group(app, group);
        let pad_x: f32 = if compact { 14.0 } else { 28.0 };

        if empty_thread {
            let _ = u.container(root,kgpui::div(sc_id).flex_col().flex_1().w_full().min_h(0).min_w(0)
                .items_center().justify_end().overflow_hidden().on_click(ACT_FOCUS_GROUP_BASE+group)
                .accessible(kgpui::Role.Region),"Chat Empty State") { u2,top =>
                if welcome {
                    let _=u2.container(top,kgpui::div(uid()).w_full().px(composer_inset(pane_w)).items_center().flex_col().pb(2)) { v,wrap =>
                        let wi=find_worktree_idx(app,app.active_worktree_id);
                        let pi=branch_picker_project(app);
                        let branch=if pi<0 { "" } else if app.worktrees[wi].branch.len>0 { app.txt(app.worktrees[wi].branch) }
                            else { tr(zh,"分支","Branch") };
                        let title=if branch.len>0 && app.projects[pi].name.len>0 { app.txt(app.projects[pi].name) }
                            else if wi>=0 && app.worktrees[wi].name.len>0 { app.txt(app.worktrees[wi].name) } else { tr(zh,"打开项目","Open project") };
                        // Reserve the chevrons and the Mac control before truncating either name.
                        let available=min(608.0,pane_w-composer_inset(pane_w)*2)-14;
                        let compact_env=available<380;
                        let policy_w=if restricted { if zh { 42.0 } else { 61.0 } } else { 0.0 };
                        let labels=max(0.0,available-(if compact_env { 48.0 } else { 114.0 })-policy_w-(if branch.len>0 { 58.0 } else { 29.0 }));
                        let project_w=if branch.len>0 { labels*0.48 } else { min(265.0,labels) };
                        let proj_open = grok_pop.kind == GROK_POP_PROJECT && grok_pop.group == group;
                        let branch_open=grok_pop.kind==GROK_POP_BRANCH && grok_pop.group==group;
                        let env_open = grok_pop.kind == GROK_POP_ENV && grok_pop.group == group;
                        let _=v.container(wrap,kgpui::div(uid()).flex_row().items_center().w_full().max_w(608).h(28).px(7).gap(2)) { a,row =>
                            let _=a.container(row,kgpui::div(COMPOSER_PROJECT_BTN+group).flex_row().items_center().h(26).gap(4).px(6).rounded(6)
                                .hover(th.bg_hover).pressed(th.bg_active).aria_expanded(proj_open)
                                .on_click(if wi>=0 { ACT_PROJECT_PANE+group } else { ACT_OPEN_FOLDER }),"Choose workspace") { b,project =>
                                let _=b.aria_description(project,title);
                                let _=b.child(project,kgpui::div(uid()).max_w(project_w).min_w(0).text_size(14).font_weight(418).line_height(20).text_color(if proj_open { th.ink_primary } else { th.ink_secondary }).truncate(),title);
                                let _=el_icon(b,project,ICON_CHEVRON_DOWN,11,if proj_open { th.ink_primary } else { th.ink_muted });
                            };
                            if branch.len>0 {
                                let _=a.container(row,kgpui::div(COMPOSER_BRANCH_BTN+group).flex_row().items_center().h(26).gap(4).px(6).rounded(6)
                                    .hover(th.bg_hover).pressed(th.bg_active).aria_expanded(branch_open)
                                    .on_click(ACT_BRANCH_PANE+group),"Choose branch") { b,item =>
                                    let _=b.aria_description(item,branch);
                                    let _=b.child(item,kgpui::div(uid()).max_w(labels-project_w).min_w(0).text_size(14).font_weight(418).line_height(20)
                                        .text_color(if branch_open { th.ink_primary } else { th.ink_secondary }).truncate(),branch);
                                    let _=el_icon(b,item,ICON_CHEVRON_DOWN,11,if branch_open { th.ink_primary } else { th.ink_muted });
                                };
                            }
                            let _=a.container(row,kgpui::div(COMPOSER_ENV_BTN+group).flex_row().items_center().gap(5).h(26).px(6).pt(1).rounded(6).flex_shrink_0()
                                .bg(if env_open { th.bg_hover } else { rgba(0,0,0,0) })
                                .hover(th.bg_hover).pressed(th.bg_active).aria_expanded(env_open)
                                .on_click(ACT_ENV_PANE+group),"Run environment") { b,device =>
                                let _=el_icon(b,device,ICON_LAPTOP,14,if env_open { th.ink_primary } else { th.ink_muted });
                                if !compact_env { let _=el_nowrap(b,device,tr(zh,"这台 Mac","This Mac"),14,if env_open { th.ink_primary } else { th.ink_muted }); }
                                if restricted { let _=el_nowrap(b,device,permission_label(perm,zh),12,th.ink_muted); }
                                let _=el_icon(b,device,ICON_CHEVRON_DOWN,11,if env_open { th.ink_primary } else { th.ink_muted });
                            };
                        };
                    };
                }
            };
        } else {
            let inset=if pane_w<320 { pad_x } else { 16.0 };
            let transcript_w=max(40.0,min(chat_column_limit(app),pane_w-inset*2));
            chat_begin(group);
            var order:i64[>..<]=[];
            chat_message_order(app,session_id,order);
            var last_assistant_pos:i64= -1;
            for p_idx in order.len {
                let candidate=app.messages[order[p_idx]];
                let local_out=candidate.kar_turn==0 && p_idx>0 && app.messages[order[p_idx-1]].kind==MsgKind.ToolRow;
                if candidate.kind==MsgKind.AssistantText && !local_out { last_assistant_pos=p_idx; }
            }
            // Keep the composer in normal flow. Extend the transcript behind it
            // and reserve an equal amount of scrollable space after the last row.
            let context_open=is_focused_group && app.context_panel.preview==session_id && session_id>=0;
            let overlay=phase<=0.001 && !context_open && !short_pane && talk.owner!=session_id;
            let overlap:f32=if overlay { 60.0 } else { 0.0 };
            let git=overlay && changes.count>0 && is_focused_group && chat_git_available(app,group);
            let proposal=if overlay && is_focused_group && sidx>=0 && active_plan(app.sessions[sidx]) &&
                !app.sessions[sidx].canvas_pending && h-editor_h>=380 { latest_plan(app,session_id) } else { -1 };
            let plan_space=if proposal>=0 && !chat_folded(plan_toggle(app,group,proposal)) { 136.0 } else { 0.0 };
            let _ = u.container(root, kgpui::div(uid()).relative().flex_col().flex_1().w_full().min_w(0).min_h(0)
                .mb(-overlap).overflow_hidden()) { u_rel, rel_box =>
            let _ = u_rel.container(rel_box, kgpui::div(sc_id).track_scroll(sc_handle)
                .flex_col().items_center().flex_1().w_full().min_w(0).min_h(0).px(inset).overflow_hidden()
                .accessible(kgpui::Role.Region).on_click(ACT_FOCUS_GROUP_BASE + group), "Chat Transcript") { u2, sc_wrap =>
                let _ = u2.container(sc_wrap, kgpui::div(uid())
                    .flex_col().w_full().max_w(chat_column_limit(app)).min_w(0).gap(16).pt(16).pb(16+overlap+plan_space+(if git || proposal>=0 { 30.0 } else { 0.0 })).flex_shrink_0()) { u3, feed =>
                    var work=ChatWork {..};
                    for pos in order.len {
                        let m=app.messages[order[pos]];
                        if pos>=work.end {
                            work=chat_work_plan(app,order,pos);
                            if work.tools && work.answer>=0 {
                                let answer=app.messages[order[work.answer]];
                                work.hidden=chat_work_summary(u3,feed,app,th,group,ji,transcript_w,answer);
                            }
                        }
                        if pos<work.read_end { continue; }
                        let owner=chat_owner(app,group,m,ji);
                        if m.tool_offset>=0 && pos<work.answer {
                            let response=app.messages[order[work.answer]];
                            let original=chat_body(app,response,ji);
                            // A cancelled turn can end with only the pre-tool text.
                            // Keep that final paragraph visible when details are folded.
                            let cut=utf8_limit(original,min(original.len,m.tool_offset));
                            let end=if trim_slice(original[cut..]).len==0 && !chat_owner(app,group,response,ji).live { work.offset }
                                else { cut };
                            if end>work.offset {
                                if !work.hidden && kgpui::valid_utf8(original[..end]) && trim_slice(original[work.offset..end]).len>0 {
                                    let inset=if transcript_w>=400 { 12.0 } else { 0.0 };
                                    let part=chat_owner(app,group,response,ji);
                                    let _=u3.container(feed,kgpui::div(uid()).flex_col().w_full().min_w(0).px(inset).flex_shrink_0()) { progress,chunk =>
                                        chat_markdown(progress,chunk,app,th,part,original[..end],transcript_w-2*inset,work.offset);
                                    };
                                }
                                // Keep the offsets of code blocks and links relative to
                                // the original answer, even when its history is collapsed.
                                work.offset=end;
                                while work.offset<original.len && (original[work.offset]=='\n' || original[work.offset]=='\r') { work.offset++; }
                            }
                        }
                        if work.hidden && pos!=work.answer && m.kind!=MsgKind.UserPrompt { continue; }
                        if chat_written(app,m) && m.tool_subject.len>0 {
                            work.read_end=chat_write_block(u3,feed,app,th,group,ji,transcript_w,order,pos,work.end);
                            continue;
                        }
                        if chat_is_read(app,m) {
                            work.read_end=chat_read_block(u3,feed,app,th,group,ji,transcript_w,order,pos,work.end);
                            if work.read_end>pos { continue; }
                        }
                        let raw=if m.kind==MsgKind.ReasoningFold && !m.expanded { "" } else { chat_body(app,m,ji) };
                        var fixed:u8[>..<]=[];
                        if !kgpui::valid_utf8(raw) { chat_repair_text(raw,fixed); }
                        let m_body=if fixed.len>0 { fixed[..] } else { raw };
                        let m_title = app.txt(m.title);
                        let m_meta = app.txt(m.meta);

                        match m.kind {
                            UserPrompt => chat_prompt(u3,feed,app,th,owner,m_body,transcript_w,sidx,m.sent_at_s,m.attachment_total,m.goal_prompt),
                            ReasoningFold => chat_detail(u3,feed,app,th,owner,m,m_body,transcript_w),
                            ToolRow => chat_detail(u3,feed,app,th,owner,m,m_body,transcript_w),
                            ToolApproval => {
                                let pending=m.approval_state==0;
                                let blocked=perm==PermissionMode.PlanOnly;
                                let title=if pending { m_title } else { tr(app.zh_locale,"本地命令","Local command") };
                                let _ = u3.container(feed, kgpui::div(uid())
                                    .flex_col().w_full().min_w(0).p(14).gap(10).rounded(14).overflow_hidden()
                                    .bg(th.bg_surface).border_1().border_color(if pending { th.border_strong } else { th.border_subtle })) { u4, card =>
                                    let _ = u4.container(card, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().min_w(0).gap(6)) { u5, hdr =>
                                        let _ = u5.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(7).flex_1().min_w(0)) { u6, l =>
                                            let _ = el_icon(u6, l, ICON_SHIELD, 15, if pending { th.amber } else { th.ink_muted });
                                            let _ = el_label_grow(u6, l, title, FS_BODY, th.ink_primary, 550);
                                        };
                                        let _=u5.child(hdr,kgpui::div(uid()).max_w(105).text_size(FS_SM).text_color(th.ink_muted).truncate(),m_meta);
                                    };
                                    let _ = u4.container(card, kgpui::div(uid()).flex_col().w_full().min_w(0).px(12).py(9).rounded(8).bg(th.editor_surface).border_1().border_color(th.border_subtle)) { u5, cb =>
                                        chat_literal(u5,cb,th,owner,m_body,transcript_w-56,13,th.ink_primary);
                                    };
                                    if pending {
                                        if blocked {
                                            let _=el_text(u4,card,tr(app.zh_locale,"仅规划模式下无法执行命令","Commands are disabled in plan mode"),FS_SM,th.ink_muted);
                                        }
                                        let _ = u4.container(card, kgpui::div(uid()).w_full().flex_row().flex_wrap().items_center().gap(8)) { u5, btns =>
                                            let in_range=m.id>0 && m.id<1000000;
                                            let _=u5.child(btns,kgpui::div(uid()).flex_1().min_w(0),"");
                                            let _ = el_pill_btn(u5, btns, tr(app.zh_locale, "跳过", "Skip"), 0, th, if in_range { ACT_REJECT_MSG_BASE+m.id } else { 0 }, false, false, 28, "Skip");
                                            if !blocked && in_range && transcript_w>=380 {
                                                let _ = el_pill_btn(u5, btns, tr(app.zh_locale, "始终允许", "Always Run"), ICON_SHIELD_CHECK, th, ACT_APPROVE_ALWAYS_BASE+m.id, false, false, 28, "Always Run");
                                            }
                                            let approve_act = if blocked || !in_range { 0 } else { ACT_APPROVE_MSG_BASE+m.id };
                                            var approve_el = kgpui::div(uid()).flex_row().items_center().justify_center().gap(6).h(28).px(12).rounded_full()
                                                .bg(if approve_act>0 { th.cta_blue } else { th.pill_bg })
                                                .focus_visible(th.focus_ring).flex_shrink_0();
                                            if approve_act>0 {
                                                approve_el = approve_el.hover(th.cta_blue_hover).pressed(th.cta_blue_pressed).on_click(approve_act);
                                            }
                                            let _ = u5.container(btns, approve_el, "Approve & Run") { u6, ab =>
                                                let fg = if approve_act>0 { c_rgb(0xffffff) } else { th.ink_faint };
                                                let _ = el_nowrap(u6, ab, tr(app.zh_locale, "运行 ⏎", "Run ⏎"), FS_SMALL, fg, 600);
                                            };
                                        };
                                    } else {
                                        let st_s = if m.approval_state == 1 { tr(app.zh_locale, "已批准执行", "Approved & executed") } else { tr(app.zh_locale, "已拒绝执行", "Rejected") };
                                        let _ = el_nowrap(u4, card, st_s, FS_SMALL, if m.approval_state == 1 { th.ready } else { th.ink_faint }, 500);
                                    }
                                };
                            },
                            SetupHint => {
                                let _ = u3.container(feed, kgpui::div(uid())
                                    .flex_col().w_full().min_w(0).p(15).gap(10).rounded(R_XL).overflow_hidden()
                                    .bg(th.bg_surface).border_1().border_color(th.border)) { u4, card =>
                                    let _ = u4.container(card, kgpui::div(uid()).flex_row().items_center().gap(7).min_w(0)) { u5, hdr =>
                                        let _ = el_icon(u5, hdr, ICON_SETTINGS, 14, th.needs_you);
                                        let _ = el_label_grow(u5, hdr, m_title, FS_BODY, th.ink_primary, 600);
                                    };
                                    chat_literal(u4,card,th,owner,m_body,transcript_w-32,FS_SMALL,th.ink_muted);
                                    let _ = u4.container(card, kgpui::div(uid()).flex_row().flex_wrap().w_full().items_center().gap(8)) { u5, row =>
                                        let _ = el_pill_btn(u5, row, tr(app.zh_locale, "模型设置", "Provider Settings"), ICON_SETTINGS, th, SET_MODELS, true, false, 28);
                                        let _ = el_pill_btn(u5, row, tr(app.zh_locale, "重新扫描", "Rescan"), ICON_REFRESH, th, ACT_REFRESH_PROVIDERS, false, false, 28);
                                    };
                                };
                            },
                            SystemNote => {
                                if m.task_group>0 {
                                    task_group_rows(u3,feed,app,th,m,transcript_w);
                                    continue;
                                }
                                let _ = u3.container(feed, kgpui::div(uid())
                                    .flex_col().w_full().min_w(0).px(14).py(11).gap(6).rounded(R_XL).overflow_hidden()
                                    .bg(th.bg_surface).border_1().border_color(th.border_subtle)) { u4, card =>
                                    let _ = u4.container(card, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().min_w(0).gap(6)) { u5, hdr =>
                                        let _ = u5.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(7).flex_1().min_w(0)) { u6, l =>
                                            let _ = el_icon(u6, l, provider_icon(m.provider), 13, provider_color(m.provider, th));
                                            let _ = el_label_grow(u6, l, m_title, FS_SMALL, th.ink_primary, 600);
                                        };
                                        if m_meta.len>0 { let _=u5.child(hdr,kgpui::div(uid()).max_w(92).text_size(FS_MICRO).text_color(th.ink_faint).truncate(),m_meta); }
                                        if m_body.len>0 { chat_copy(u5,hdr,app,th,owner); }
                                    };
                                    if m_body.len > 0 {
                                        chat_literal(u4,card,th,owner,m_body,transcript_w-30,FS_BODY,th.ink_secondary);
                                    }
                                };
                            },
                            AssistantText => {
                                if is_streaming && owner.live && m_body.len==0 &&
                                   (app.streams[ji].think_id>0 || app.streams[ji].active_tools>0) { continue; }
                                let begin=if pos==work.answer && fixed.len==0 { min(m_body.len,work.offset) } else { 0 };
                                if begin>0 && begin==m_body.len && owner.live {
                                    if app.streams[ji].active_tools==0 && app.streams[ji].reasoning_since_ms<0 {
                                        chat_pending_row(u3,feed,app,th,if transcript_w>=400 { 12.0 } else { 0.0 },ji);
                                    }
                                    continue;
                                }
                                let local_output=!owner.live && m.kar_turn==0 && pos>0 && app.messages[order[pos-1]].kind==MsgKind.ToolRow;
                                let retry_ok=!is_streaming && !local_output && pos==last_assistant_pos && is_focused_group;
                                chat_answer(u3,feed,app,th,owner,m_body,app.txt(m.timestamp),transcript_w,local_output || fixed.len>0,retry_ok,m.sent_at_s,m.feedback,m.reaction,begin,m.plan_result);
                            },
                        }
                    }
                    if !is_streaming && is_focused_group && last_assistant_pos>=0 && changes.count>0 && !session_running(app,session_id) {
                        let owner=chat_owner(app,group,app.messages[order[last_assistant_pos]],ji);
                        chat_review_card(u3,feed,app,th,owner,transcript_w);
                    }
                };
            };
            chat_edge_layers(u_rel,rel_box,th,group,overlap);
            chat_dock_row(u_rel,rel_box,app,th,group,pane_w,overlap,git,proposal);
            };
            chat_end(group);
        }

        if !empty_thread && is_focused_group && app.context_panel.preview==session_id && session_id>=0 {
            context_preview(u,root,app,th,pane_w,context_space(app,group,session_id,pane_w));
        }
        let comp_px=composer_inset(pane_w);
        build_composer(u,root,app,th,group,session_id,pane_w,empty_thread,welcome,phase,input_h,settling);
        if welcome {
            let _=u.container(root,kgpui::div(uid()).flex_col().items_center().w_full().px(comp_px).flex_1().min_h(0).pb(bottom_space)
                .overflow_hidden().on_click(ACT_FOCUS_GROUP_BASE+group)) { u2,lower =>
                if is_focused_group {
                    let _=u2.container(lower,kgpui::div(uid()).flex_row().pt(12).max_w(608).w_full().gap(8).min_w(0).overflow_hidden()) { v,row =>
                        let plan=sidx>=0 && active_plan(app.sessions[sidx]);
                        if !plan {
                            let label=if app.game_project { tr(zh,"规划玩法","Plan gameplay") } else { tr(zh,"规划新想法","Plan an idea") };
                            let _=v.container(row,kgpui::div(uid()).flex_row().items_center().h(28).gap(4).pl(10).pr(if compact { 10.0 } else if zh { 7.5 } else { 8.0 }).rounded_full().border_1().border_color(th.border)
                                .hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_PLAN_MODE),label) { a,chip =>
                                let _=el_nowrap(a,chip,label,14,th.ink_secondary,418);
                                if !compact { let _=el_nowrap(a,chip,"⇧Tab",13,th.ink_muted); }
                            };
                        }
                        if !multi {
                            let inset=if zh { 8.0 } else { 8.5 };
                            let _=v.container(row,kgpui::div(9620).flex_row().items_center().h(28).pl(inset+2).pr(inset-1).rounded_full()
                                .border_1().border_color(th.border).hover(th.bg_hover).pressed(th.bg_active)
                                .on_click(ACT_MULTITASK),"Multitask") { a,chip =>
                                let _=el_nowrap(a,chip,if app.game_project { tr(zh,"并行制作","Parallel tasks") } else { tr(zh,"多任务","Multitask") },14,th.ink_secondary,418);
                            };
                        }
                    };
                }
            };
        } else if !empty_thread {
            let wi=find_worktree_idx(app,app.active_worktree_id);
            let git=branch_picker_project(app)>=0;
            let label=if git {
                if app.worktrees[wi].branch.len>0 { app.txt(app.worktrees[wi].branch) } else { tr(zh,"分支","Branch") }
            } else if wi>=0 && app.worktrees[wi].name.len>0 { app.txt(app.worktrees[wi].name) }
                else { tr(zh,"打开项目","Open project") };
            let _=u.container(root,kgpui::div(uid()).flex_row().justify_center().w_full().px(comp_px).pb(COMPOSER_FOOTER_BOTTOM).flex_shrink_0()) { v,wrap =>
                let _=v.container(wrap,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).max_w(chat_column_limit(app)).h(COMPOSER_FOOTER_ROW).px(6).pr(12).gap(8)
                    .overflow_hidden()) { z,bar =>
                    let narrow=pane_w<445;
                    let button=if git { COMPOSER_BRANCH_BTN+group } else { COMPOSER_PROJECT_BTN+group };
                    let action=if git { ACT_BRANCH_PANE+group } else if wi>=0 { ACT_PROJECT_PANE+group } else { ACT_OPEN_FOLDER };
                    let open=grok_pop.kind==(if git { GROK_POP_BRANCH } else { GROK_POP_PROJECT }) && grok_pop.group==group;
                    let env_open=grok_pop.kind==GROK_POP_ENV && grok_pop.group==group;
                    let _=z.container(bar,kgpui::div(button).flex_row().items_center().gap(5).h(24).px(6)
                        .rounded(6).min_w(0).max_w(max(72.0,min(300.0,pane_w-270.0))).overflow_hidden().aria_expanded(open)
                        .hover(th.bg_hover).pressed(th.bg_active).on_click(action),if git { "Choose branch" } else { "Choose workspace" }) { a,btn =>
                        let _=a.aria_description(btn,label);
                        let _=el_icon(a,btn,if git { ICON_BRANCH } else { ICON_FOLDER },14,th.ink_secondary);
                        let _=a.child(btn,kgpui::div(uid()).min_w(0).text_size(14).line_height(20).font_weight(418)
                            .text_color(if open { th.ink_primary } else { th.ink_secondary }).truncate(),label);
                        let _=el_icon(a,btn,ICON_CHEVRON_DOWN,11,th.ink_muted);
                    };
                    let _=z.container(bar,kgpui::div(COMPOSER_ENV_BTN+group).flex_row().items_center().gap(5).h(24).px(6)
                        .rounded(6).flex_shrink_0().aria_expanded(env_open).hover(th.bg_hover).pressed(th.bg_active)
                        .on_click(ACT_ENV_PANE+group),"Run environment") { a,btn =>
                        let _=el_icon(a,btn,ICON_LAPTOP,14,th.ink_secondary);
                        if !narrow { let _=el_nowrap(a,btn,tr(zh,"这台 Mac","This Mac"),14,if env_open { th.ink_primary } else { th.ink_secondary },418); }
                        let _=el_icon(a,btn,ICON_CHEVRON_DOWN,11,th.ink_muted);
                    };
                    let _=z.child(bar,kgpui::div(uid()).flex_1().min_w(0));
                    // A first request has no completed context yet. Keep the footer
                    // mounted so the controls stay put when the first reply arrives.
                    if sidx>=0 && (app.sessions[sidx].kar_turns>0 || !session_running(app,session_id) || app.context_panel.preview==session_id) {
                        context_button(z,bar,app,th,group,session_id);
                    }
                };
            };
        }
    };
}

fn task_review_panel(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32,purple:kgpui::Rgba) {
    let zh=app.zh_locale;
    let p=app.task_preview;
    let blocked=task_blocker(app,p);
    let compact=width<360;
    let heading=if zh { str("确认 ",p.count," 项任务") } else { str("Review ",p.count,if p.count==1 { " task" } else { " tasks" }) };
    let permission=permission_label(p.permission,zh);
    let _=ui.container(parent,kgpui::div(9622).track_scroll(kgpui::scroll_handle(9622))
        .flex_col().flex_1().w_full().min_h(0).items_center().px(if width<460 { 12 } else { 24 }).py(18).overflow_hidden()) { u,scroll =>
        let _=u.child(scroll,kgpui::div(uid()).flex_1().min_h(0));
        let _=u.container(scroll,kgpui::div(uid()).flex_col().w_full().max_w(608).min_w(0).flex_shrink_0().p(if compact { 12 } else { 16 })
            .gap(12).bg(th.bg_composer).rounded(20).border_1().border_color(th.border)) { v,box =>
            let _=v.container(box,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(4).flex_shrink_0()) { w,head =>
                let _=w.container(head,kgpui::div(uid()).flex_row().w_full().items_center().gap(8).h(24)) { z,title =>
                    let _=el_icon(z,title,ICON_TASKS,16,purple);
                    let _=el_label_grow(z,title,heading,15,th.ink_primary,500);
                    if !compact { let _=el_nowrap(z,title,permission,13,th.ink_muted); }
                };
                var detail=str(backend_name(p.backend)," · ",model_label(app,p.backend,app.txt(p.model))," · ",path_basename(active_worktree_dir(app)));
                if compact { detail.append(" · "); detail.append(permission); }
                let _=el_text(w,head,detail,13,th.ink_muted,418,false);
            };
            if p.project>=0 {
                let policy_seg = uid();
                let _=v.container(box,kgpui::div(policy_seg).flex_row().items_center().w_full().h(32).p(2).flex_shrink_0()
                    .bg(th.bg_background).border_1().border_color(th.border_subtle).rounded(9).accessible(kgpui::Role.TabList),"Task worktree policy") { w,bar =>
                    for i in 0..2 {
                        let selected=p.isolated==(i==0);
                        let action=if i==0 { ACT_ISOLATE_TASKS } else { ACT_SHARE_TASKS };
                        let _=w.container(bar,kgpui::div(9625+i).flex_row().items_center().justify_center().min_w(0)
                            .flex_1().h_full().gap(6).rounded(7)
                            .hover(th.bg_hover).pressed(th.pill_pressed).focus_visible(th.focus_ring).accessible(kgpui::Role.Tab).aria_selected(selected).on_click(action),
                            if i==0 { "Isolate each task" } else { "Share current worktree" }) { z,button =>
                            if width>430 { let _=el_icon(z,button,if i==0 { ICON_BRANCH } else { ICON_FOLDER },14,if selected { th.ink_primary } else { th.ink_muted }); }
                            let _=el_nowrap(z,button,if i==0 { tr(zh,if width<248 { "独立" } else { "独立工作树" },"Isolated") }
                                else { tr(zh,if width<248 { "共享" } else { "共享当前目录" },"Shared") },
                                14,if selected { th.ink_primary } else { th.ink_secondary },if selected { 500 } else { 418 });
                        };
                    }
                };
                paint_reg_segment_pill(policy_seg,2,app.motion.cur_task_policy_pos,7,th.bg_tab_active,th.border_subtle);
            }
            let _=v.container(box,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(8).flex_shrink_0()) { w,list =>
                for i in p.count {
                    let _=w.container(list,kgpui::div(uid()).flex_row().items_start().w_full().min_w(0).gap(8).flex_shrink_0()) { z,row =>
                        let _=z.child(row,kgpui::div(uid()).w(16).flex_shrink_0().text_size(14).line_height(22).text_color(th.ink_muted),str(i+1,"."));
                        let _=z.child(row,kgpui::div(uid()).flex_1().min_w(0).text_left().whitespace_normal().text_size(15).line_height(22)
                            .text_color(th.ink_primary).font_weight(418),task_line(p,i));
                    };
                }
            };
            let _=v.child(box,kgpui::div(uid()).w_full().h(1).flex_shrink_0().bg(th.border_subtle));
            let base=app.txt(p.base);
            let note:u8[>..]=if blocked.len>0 { str(blocked) }
                else if p.isolated { str(tr(zh,"每项任务从提交 ","Each task starts from commit "),base[..min(base.len,8)],
                    tr(zh," 建立独立分支与聊天，不含未提交的修改。命令行工具沿用自身权限。"," in its own branch and chat. Uncommitted changes are excluded. CLI tools retain their own permissions.")) }
                else { str(tr(zh,"每项任务将单独发给所选模型。所有任务共享当前目录，编辑可能冲突。命令行工具沿用自身权限。","Each task uses a separate chat in the same folder. Edits can conflict. CLI tools retain their own permissions.")) };
            let _=el_text(v,box,note,13,if blocked.len>0 || !p.isolated { th.amber } else { th.ink_muted },418,false);
            let _=v.container(box,kgpui::div(uid()).flex_row().flex_wrap().justify_end().w_full().gap(8).flex_shrink_0()) { w,row =>
                let _=el_pill_btn(w,row,tr(zh,"返回编辑","Edit"),0,th,ACT_TASK_EDIT,false,false,28,"Edit tasks",9623);
                let _=el_pill_btn(w,row,tr(zh,"开始任务","Start tasks"),0,th,if blocked.len==0 { ACT_TASK_START } else { 0 },true,false,28,"Start tasks",9624);
            };
        };
        let _=u.child(scroll,kgpui::div(uid()).flex_1().min_h(0));
    };
}

// A checkout and the session it launches share one position in the original
// batch. If A fails, launching B must not move it above A's recovery button.
struct TaskCardRow { checkout:i64= -1, session:i64= -1 }
fn task_card_rows(app:AppState&,group:i64,rows:TaskCardRow[>..<]&) {
    rows.clear();
    for i in app.checkouts.len {
        if app.checkouts[i].group==group { rows.push(TaskCardRow {checkout:i,..}); }
    }
    let jobs=rows.len;
    for i in app.sessions.len {
        let s=app.sessions[i];
        if s.task_group!=group { continue; }
        var slot= -1;
        for k in jobs {
            let j=app.checkouts[rows[k].checkout];
            if j.phase==CheckoutPhase.Started && j.target==s.worktree_id && rows[k].session<0 { slot=k; break; }
        }
        if slot>=0 { rows[slot].session=i; }
        else { rows.push(TaskCardRow {session:i,..}); }
    }
}

fn task_group_rows(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,m:ChatMsg,width:f32=764) {
    let zh=app.zh_locale;
    let compact=width<408;
    var entries:TaskCardRow[>..<]=[];
    task_card_rows(app,m.task_group,entries);
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0().p(6).gap(2).rounded(14)
        .bg(th.bg_composer).border_1().border_color(th.border_subtle)) { u,box =>
        let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).px(8).gap(8).h(32).flex_shrink_0()) { v,header =>
            let _=el_icon(v,header,ICON_TASKS,16,th.ink_muted);
            let _=el_nowrap(v,header,app.txt(m.title),14,th.ink_primary,500);
            let _=el_label_grow(v,header,model_label(app,provider_to_backend(m.provider),app.txt(m.meta)),13,th.ink_muted);
            let _=v.aria_description(header,app.txt(m.meta));
        };
        for entry in entries {
            if entry.session<0 {
                task_checkout_row(u,box,app,th,app.checkouts[entry.checkout]);
                continue;
            }
            let s=app.sessions[entry.session];
            let wi=find_worktree_idx(app,s.worktree_id);
            let busy=first_task_turn_active(app,s);
            let waiting=busy && s.status==AgentStatus.NeedsYou;
            let state=if waiting { tr(zh,"等待确认","Needs approval") }
                else if busy { tr(zh,"运行中","Running") } else if s.task_status==AgentStatus.Ready { tr(zh,"已完成","Done") }
                else if s.task_status==AgentStatus.Idle { tr(zh,"已停止","Stopped") } else { tr(zh,"失败","Failed") };
            let status=if wi<0 { tr(zh,"已移除","Removed") } else { state };
            let branch=if wi>=0 && app.worktrees[wi].id!=app.active_worktree_id { app.txt(app.worktrees[wi].branch) } else { "" };
            let status_col=if waiting { th.needs_you } else if !busy && s.task_status==AgentStatus.Error { th.danger } else { th.ink_muted };
            let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(2).flex_shrink_0()) { v,row =>
                let line=kgpui::div(uid()).flex_row().flex_1().min_w(0).items_center().gap(8).h(if compact || branch.len>0 { 52 } else { 36 })
                    .px(8).rounded(8).hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring);
                let _=v.container(row,el_maybe_click(line,if wi>=0 { ACT_SELECT_SESS_BASE+s.id } else { 0 }),str("Open task: ",app.txt(s.title))) { w,item =>
                    let _=w.aria_description(item,str(status,if branch.len>0 { " · " } else { "" },branch));
                    let _=w.container(item,kgpui::div(uid()).w(16).h(16).items_center().justify_center().flex_shrink_0()) { z,mark =>
                        if busy && !waiting { let _=el_spinner(z,mark,14,th.working); }
                        else { let _=el_status_dot(z,mark,if waiting { AgentStatus.NeedsYou } else { s.task_status },th); }
                    };
                    let _=w.container(item,kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { a,labels =>
                        let _=a.child(labels,kgpui::div(uid()).w_full().text_left().text_size(14).line_height(20).font_weight(418).text_color(th.ink_primary).truncate(),app.txt(s.title));
                        if compact || branch.len>0 {
                            let _=a.container(labels,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(6).h(18)) { z,meta =>
                                if compact { let _=el_nowrap(z,meta,status,13,status_col); }
                                if branch.len>0 { let _=el_label_grow(z,meta,branch,13,th.ink_muted); }
                            };
                        }
                    };
                    if !compact { let _=el_nowrap(w,item,status,13,status_col); }
                    // The chevron replaces the stop button without moving the status.
                    if !busy {
                        let _=w.container(item,kgpui::div(uid()).w(18).h(24).items_center().justify_center().flex_shrink_0()) { z,end =>
                            let _=el_icon(z,end,ICON_CHEVRON_RIGHT,12,th.ink_muted);
                        };
                    }
                };
                if busy { let _=el_icon_btn(v,row,ICON_STOP,th,ACT_STOP_TASK_BASE+s.id,false,24,14,str("Stop task: ",app.txt(s.title))); }
            };
        }
    };
}

fn task_checkout_row(u:kgpui::Elements&,box:i64,app:AppState&,th:Theme,j:Checkout) {
    let zh=app.zh_locale;
    let pending=checkout_pending(j);
    let recovered=j.phase==CheckoutPhase.Recovered;
    // A started checkout reaches this row only after its child is gone.
    let status=if j.phase==CheckoutPhase.Started { tr(zh,"已移除","Removed") }
        else if recovered { tr(zh,"已放回草稿","Restored to draft") }
        else if j.phase==CheckoutPhase.Failed { app.txt(j.reason) }
        else if j.phase==CheckoutPhase.Cancelled && j.target>=0 { tr(zh,"已取消，独立目录已保留","Cancelled, checkout retained") }
        else if j.phase==CheckoutPhase.Cancelled { tr(zh,"已取消","Cancelled") }
        else if j.phase==CheckoutPhase.SettingUp && j.cancel { tr(zh,"正在取消初始化…","Cancelling setup…") }
        else if j.phase==CheckoutPhase.SettingUp { tr(zh,"正在初始化工作树…","Setting up worktree…") }
        else if j.cancel { tr(zh,"等待 Git 结束，不再发送","Finishing checkout without sending") }
        else if j.phase==CheckoutPhase.Queued { tr(zh,"等待创建工作树","Queued") }
        else { tr(zh,"正在创建独立工作树…","Creating a worktree…") };
    let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(8).pl(8).pr(4).min_h(52).py(6).flex_shrink_0()) { v,row =>
        let _=v.container(row,kgpui::div(uid()).w(16).h(16).flex_shrink_0().items_center().justify_center()) { z,mark =>
            if pending { let _=el_spinner(z,mark,14,th.ink_muted); }
            else { let _=el_icon(z,mark,ICON_BRANCH,14,th.ink_muted); }
        };
        let _=v.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w,col =>
            let _=w.child(col,kgpui::div(uid()).w_full().text_left().text_size(14).line_height(20).font_weight(418).text_color(th.ink_primary).truncate(),app.txt(j.prompt));
            let _=w.child(col,kgpui::div(uid()).w_full().min_w(0).text_left().text_size(13).line_height(18).whitespace_normal()
                .text_color(if j.phase==CheckoutPhase.Failed { th.danger } else { th.ink_muted }),status);
            let _=w.aria_description(col,status);
        };
        if pending && !j.cancel {
            let _=el_icon_btn(v,row,ICON_STOP,th,ACT_CANCEL_CHECKOUT+j.id,false,24,14,str("Cancel checkout: ",app.txt(j.prompt)));
        } else if j.phase==CheckoutPhase.Cancelled || j.phase==CheckoutPhase.Failed {
            let _=el_pill_btn(v,row,tr(zh,"放回草稿","Restore"),0,th,ACT_RECOVER_CHECKOUT+j.id,false,false,24,
                str("Recover task: ",app.txt(j.prompt)));
        }
    };
}
