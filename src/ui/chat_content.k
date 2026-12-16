namespace kwrok;
import kgpui;
import math;
import os;
import std;

// Kar reserves the assistant placeholder before it receives any reasoning.
// Show the reasoning fold before its answer without changing the store or
// disturbing messages interleaved from other panes.
fn chat_message_order(app:AppState&,sid:i64,order:i64[>..<]&) {
    for i in app.messages.len {
        let m=app.messages[i];
        if m.session_id!=sid { continue; }
        if (m.kind==MsgKind.ReasoningFold || m.tool_item.len>0 || (m.kind==MsgKind.UserPrompt && m.tool_offset>=0)) && m.kar_turn>0 && order.len>0 {
            let prev=order[order.len-1];
            if app.messages[prev].kind==MsgKind.AssistantText && app.messages[prev].kar_turn==m.kar_turn {
                order[order.len-1]=i;
                order.push(prev);
                continue;
            }
        }
        order.push(i);
    }
}
fn chat_repair_text(s:const u8[:],out:u8[>..<]&) {
    var at=0;
    while at<s.len {
        let cp,n=kgpui::utf8_decode(s,at);
        if cp==0xfffd && n==1 { out.append("�"); }
        else { out.append(s[at..at+n]); }
        at+=n;
    }
}

fn chat_bound_icon(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,cmd:ChatCommand,act:i64,icon:i64,name:const u8[:],size:f32) {
    if act==0 { return; }
    let done=chat_is_copy(cmd.op) && chat_copied==cmd && app.motion.now_ms<chat_copied_until;
    let _=el_icon_btn(ui,parent,if done { ICON_CHECK } else { icon },th,act,false,size,if size==24 { 15 } else { 13 },
        if done { tr(app.zh_locale,"已复制","Copied") } else { name },CHAT_CONTROL+act);
}
fn chat_icon(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,cmd:ChatCommand,icon:i64,name:const u8[:],size:f32=26) {
    chat_bound_icon(ui,parent,app,th,cmd,chat_bind(cmd),icon,name,size);
}
fn chat_copy(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,o:ChatOwner,size:f32=26) {
    chat_icon(ui,parent,app,th,ChatCommand {owner:o,op:ChatOp.CopyMessage,..},ICON_COPY,tr(app.zh_locale,"复制消息","Copy message"),size);
}
fn chat_toggle_button(cmd:ChatCommand,expanded:bool) -> kgpui::Element {
    let act=chat_bind(cmd);
    let id=if act>0 { CHAT_CONTROL+act } else { uid() };
    el_maybe_click(kgpui::div(id).aria_expanded(expanded),act)
}
fn chat_confirm_button(ui:kgpui::Elements&,parent:i64,th:Theme,op:ChatOp,label:const u8[:]) {
    var cmd=chat_question.command;
    cmd.op=op; cmd.nonce=chat_question.nonce;
    let act=chat_bind(cmd);
    if act==0 { return; }
    let _=ui.container(parent,kgpui::div(CHAT_CONTROL+act).h(28).px(9).items_center().justify_center().rounded(7)
        .bg(th.pill_bg).hover(th.pill_hover).pressed(th.pill_pressed).on_click(act),label) { u,b =>
        let _=el_nowrap(u,b,label,13,if op==ChatOp.ConfirmRollback { th.danger } else { th.ink_primary },500);
    };
}
fn chat_question_panel(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,o:ChatOwner,body:const u8[:]) {
    let zh=app.zh_locale;
    let rollback=chat_asking(o,ChatOp.AskRollback,app.motion.now_ms);
    let span=chat_question.command.span;
    if !rollback && (!chat_asking(o,ChatOp.PreviewLink,app.motion.now_ms) || span.start+span.len>body.len) { return; }
    let dest=body[span.start..span.start+span.len];
    let kind=if rollback { 0 } else { chat_link_kind(dest) };
    if !rollback && kind==0 { return; }
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0().gap(8).mt(6).p(10)
        .rounded(12).bg(th.bg_surface).border_1().border_color(if rollback { th.amber_border } else { th.border })
        .accessible(if rollback { kgpui::Role.Alert } else { kgpui::Role.Region }),
        if rollback { "Confirm rollback" } else { "Link preview" }) { u,panel =>
        if rollback {
            let title=if zh { str("移除第 ",o.turn," 轮及之后的对话？") } else { str("Remove turn ",o.turn," and all later turns?") };
            let _=el_text(u,panel,title,14,th.ink_primary,600,false);
            let _=el_text(u,panel,tr(zh,"将永久删除这些对话记录，不会还原工作区文件。","Permanently deletes these messages. Workspace files will not be reverted."),13,th.ink_secondary,400,false);
        } else {
            let _=el_text(u,panel,dest,13,th.ink_secondary,400,false);
        }
        let _=u.container(panel,kgpui::div(uid()).flex_row().flex_wrap().w_full().min_w(0).items_center().justify_end().gap(6)) { v,row =>
            if !rollback {
                chat_icon(v,row,app,th,ChatCommand {o,ChatOp.CopyLink,span,chat_question.nonce},ICON_COPY,tr(zh,"复制链接","Copy link"));
            }
            chat_confirm_button(v,row,th,ChatOp.Dismiss,tr(zh,"取消","Cancel"));
            if rollback { chat_confirm_button(v,row,th,ChatOp.ConfirmRollback,tr(zh,"确认回滚","Roll back")); }
            else if app.focused_group==o.group {
                let label=if kind!=1 { tr(zh,"打开文件","Open file") }
                    else if link_in_app(app.browser_links,dest) { tr(zh,"在 Kwork 中打开","Open in Kwork") }
                    else { tr(zh,"在系统浏览器中打开","System browser") };
                chat_confirm_button(v,row,th,ChatOp.OpenLink,label);
            }
        };
    };
}

// Plain runs can be one pre-measured native label even when they occupy many
// visual lines. The presenter must not shape the whole answer every frame.
fn chat_native(ui:kgpui::Elements&,parent:i64,e:kgpui::Element,s:const u8[:],w:f32,h:f32) -> i64 {
    var label=e.whitespace_nowrap();
    label.content=kgpui::Size {max(1.0,w),h};
    ui.child(parent,label,s)
}
fn chat_show_line(ui:kgpui::Elements&,parent:i64,th:Theme,o:ChatOwner,index:i64,offset:i64,leading:f32,ink:kgpui::Rgba,
                  role:kgpui::Role=kgpui::Role.Paragraph,align:i64=0,limit:i64=0,level:i64=0) {
    let line=chat_layouts[o.group].lines[index];
    let rows=if limit>0 { min(limit,line.rows) } else { line.rows };
    let height=rows*leading;
    var el=kgpui::div(uid()).w_full().min_w(0).h(height).flex_shrink_0().accessible(role);
    if level>0 { el=el.aria_level(level); }
    var plain=true;
    for p in line.pieces { if p.marks!=0 || p.link.len>0 { plain=false; break; } }
    if plain {
        el=el.text_color(ink).font_weight(line.style.weight).text_size(line.style.size).line_height(leading);
        el=if align==1 { el.text_center() } else if align==2 { el.text_right() } else { el.text_left() };
        var text:u8[>..<]=[];
        var row=0;
        for p in line.pieces {
            if p.row>=rows { break; }
            if p.row!=row { text.push('\n'); row=p.row; }
            text.append(line.source[p.first..p.end]);
        }
        let _=chat_native(ui,parent,el,text,line.width,height);
        return;
    }
    let _=ui.container(parent,el.relative()) { u,box =>
        var shift:f32=0;
        var last_link:i64= -1;
        for i in line.pieces.len {
            let p=line.pieces[i];
            if p.row>=rows { break; }
            if align>0 && (i==0 || line.pieces[i-1].row!=p.row) {
                var j=i;
                while j+1<line.pieces.len && line.pieces[j+1].row==p.row { j++; }
                let space=max(0.0,line.wrap-line.pieces[j].x-line.pieces[j].width);
                shift=if align==1 { space/2 } else { space };
            }
            let code=(p.marks&CHAT_MONO)!=0;
            let link=p.link.len>0;
            let file=(p.marks&(CHAT_GENERATED|CHAT_READ_LINK))!=0;
            let accent=(p.marks&CHAT_GOAL)!=0 || file;
            let color=if accent && th.dark { c_rgb(0x71aeff) } else if link || accent { th.codex_accent } else { ink };
            let h=if code { min(20.0,leading) } else { leading };
            let width=max(1.0,min(line.wrap-shift-p.x,p.width+(if link { 0.0 } else { 1.5 })));
            // Review notes reuse chat Markdown with message<0 so links stay
            // visible but inert: no URL load, path leak, or chat binding.
            let act=if link && o.message>=0 { chat_bind(ChatCommand {owner:o,op:if file { ChatOp.OpenGenerated } else { ChatOp.PreviewLink },span:Span {offset+p.link.start,p.link.len},..}) } else { 0 };
            let id=if act>0 { CHAT_CONTROL+act } else { uid() };
            var run=kgpui::div(id).absolute().left(p.x+shift).top(p.row*leading+(leading-h)/2).w(width).h(h)
                .text_left().text_color(color).text_size(chat_size(line.style,p.marks)).line_height(h)
                .font_weight(if code { 400 } else { chat_weight(line.style,p.marks) });
            if code && !file { run=run.rounded(3).bg(th.bg_elevated); }
            if (p.marks&CHAT_STRIKE)!=0 { run=run.line_through(); }
            let first_link=link && last_link!=p.link.start;
            if act>0 {
                if !file { run=run.underline(); }
                run=run.accessible(kgpui::Role.Link).hover(th.codex_accent_soft).pressed(th.bg_active)
                    .on_click(act,first_link).focus_ring(th.focus_ring.ink,1);
                last_link=p.link.start;
            } else if link {
                run=run.underline();
                last_link=p.link.start;
            }
            if (p.marks&CHAT_GENERATED)!=0 && first_link {
                let mark=uid();
                let _=u.child(box,kgpui::div(mark).absolute().left(p.x+shift).top(p.row*leading+(leading-14)/2).w(14).h(14));
                let dest=line.source[p.link.start..p.link.start+p.link.len];
                paint_reg_icon(mark,if markdown_path(dest) { ICON_MARKDOWN } else { ICON_FILE },th.ink_muted);
            }
            let text=line.source[p.first..p.end];
            let child=if code {
                if !link { run=run.accessible(kgpui::Role.Label); }
                chat_code_slot(id,o.group,index,1,color,i);
                u.child(box,run,"",text)
            } else { chat_native(u,box,run,text,width,h) };
            if first_link && child>=0 {
                let _=u.aria_description(child,line.source[p.link.start..p.link.start+p.link.len]);
            }
        }
    };
}
fn chat_prose(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,o:ChatOwner,body:const u8[:],span:Span,w:f32,
              size:f32,leading:f32,weight:i64,ink:kgpui::Rgba,role:kgpui::Role=kgpui::Role.Paragraph,align:i64=0,level:i64=0) {
    // Match paths relative to this text span, including list items and cells.
    // chat_show_line adds the containing span's offset once when binding the link.
    var files:GeneratedRun[>..<]=[];
    chat_generated_runs(app,o,body[span.start..span.start+span.len],files);
    let index=chat_layouts[o.group].count;
    let _=chat_layout_line(o.group,body[span.start..span.start+span.len],max(8.0,w),ChatStyle {size:size,weight:weight,..},files);
    chat_show_line(ui,parent,th,o,index,span.start,leading,ink,role,align,0,level);
}
fn chat_literal_lines(group:i64,s:const u8[:],w:f32,style:ChatStyle,goal:bool=false) -> i64,f32 {
    var count=0;
    var widest:f32=0;
    var at=0;
    while at<=s.len {
        let end,next=kgpui::label_row(s,at);
        // Prefix only the displayed first line. Provider text, attachment
        // offsets and the rest of the prompt remain literal.
        var flow=style;
        var prefixed:u8[>..<]=[];
        if goal && at==0 {
            prefixed.append("Goal ");
            prefixed.append(s[..end]);
            flow.flow=ChatFlow.Goal;
        }
        let raw=if prefixed.len>0 { prefixed[..] } else { s[at..end] };
        let line=chat_layout_line(group,raw,w,flow);
        count+=line.rows;
        widest=max(widest,line.width);
        at=next;
    }
    return count,widest;
}
fn chat_literal(ui:kgpui::Elements&,parent:i64,th:Theme,o:ChatOwner,body:const u8[:],w:f32,size:f32,ink:kgpui::Rgba) {
    let first=chat_layouts[o.group].count;
    let rows,widest=chat_literal_lines(o.group,body,max(8.0,w),ChatStyle {size:size,flow:ChatFlow.Literal,..});
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0()) { u,col =>
        for i in first..chat_layouts[o.group].count { chat_show_line(u,col,th,o,i,0,size+7,ink); }
    };
}
let CHAT_PROMPT_NODE:i64=520000000;
let CHAT_PROMPT_TOOLS:i64=530000000;
fn chat_prompt_control(id:i64,copy:i64,rollback:i64) -> bool {
    (copy>0 && id==CHAT_CONTROL+copy) || (rollback>0 && id==CHAT_CONTROL+rollback)
}
fn chat_prompt(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,o:ChatOwner,body:const u8[:],w:f32,si:i64,sent_at_s:i64=0,attachment_total:i64=0,goal:bool=false) {
    let zh=app.zh_locale;
    let max_width=min(w,min(560.0,max(164.0,w-82)));
    let first=chat_layouts[o.group].count;
    var notes:ChatNoteLine[>..<]=[];
    let rows,widest=chat_prompt_layout(app,o,body,max(10.0,max_width-24),notes,goal);
    let annotated=notes.len>0;
    let limit=8;
    let toggle=ChatCommand {owner:o,op:ChatOp.TogglePrompt,..};
    let more=rows>limit;
    let expanded=more && chat_folded(toggle);
    let attachments=attachment_count(app,o.session,o.message);
    let missing=attachment_total-attachments;
    let width=min(max_width,max(if missing>0 { 164.0 } else if more { 126.0 } else { 42.0 },max(ceil(widest)+24,attachments*40.0+16)));
    let rollback=chat_can_rollback(app,o,si);
    let asking=rollback && chat_asking(o,ChatOp.AskRollback,app.motion.now_ms);
    let copy_cmd=ChatCommand {owner:o,op:ChatOp.CopyMessage,..};
    let back_cmd=ChatCommand {owner:o,op:ChatOp.AskRollback,..};
    let cp=if body.len>0 { chat_bind(copy_cmd) } else { 0 };
    let back=if rollback { chat_bind(back_cmd) } else { 0 };
    // The action slot is scoped to this pane and message, unlike raw Kar IDs.
    let key=if cp>0 { cp } else { back };
    let bubble_id=if key>0 { CHAT_PROMPT_NODE+key } else { uid() };
    let tools_id=if key>0 { CHAT_PROMPT_TOOLS+key } else { uid() };
    let state=live_host.state;
    let hot=state.hover==bubble_id || state.hover==tools_id || chat_prompt_control(state.hover,cp,back);
    let reveal=hot || asking || chat_prompt_control(state.focus,cp,back) || chat_prompt_control(state.capture,cp,back);
    let _=ui.container(parent,kgpui::div(uid()).relative().flex_col().items_end().min_w(0).w_full().flex_shrink_0()) { u,row =>
        let _=u.container(row,kgpui::div(bubble_id).flex_col().w(width).min_w(0).px(12).py(8).rounded(20)
            .bg(if annotated && th.dark { c_rgb(0x212121) } else { th.user_bubble }).hover(if th.dark { c_rgb(0x292929) } else { c_rgb(0xeeeeee) })
            .track_pointer().overflow_hidden()) { v,bubble =>
            sent_attachments(v,bubble,app,th,o.group,o.session,o.message);
            if missing>0 {
                let label=if zh { str(missing," 个附件未保留") }
                    else { str(missing,if missing==1 { " file unavailable" } else { " files unavailable" }) };
                let _=el_nowrap(v,bubble,label,12,th.ink_muted);
            }
            if annotated { let _=v.child(bubble,kgpui::div(uid()).h(4).flex_shrink_0()); }
            if body.len>0 {
                var left=if expanded { rows } else { limit };
                var i=first;
                var note=0;
                while i<chat_layouts[o.group].count && left>0 {
                    if note<notes.len && notes[note].first==i {
                        let used=chat_note_row(v,bubble,app,th,o,notes[note],left);
                        left-=used;
                        i=notes[note].end;
                        note++;
                        continue;
                    }
                    chat_show_line(v,bubble,th,o,i,0,24,th.ink_primary,kgpui::Role.Paragraph,0,left);
                    left-=chat_layouts[o.group].lines[i].rows;
                    i++;
                }
            }
            if more {
                let label=if expanded { tr(zh,"收起","Show less") } else { tr(zh,"展开","Show more") };
                let _=v.container(bubble,chat_toggle_button(toggle,expanded).flex_row().items_center().h(24).px(8).rounded(6)
                    .hover(th.bg_hover).pressed(th.bg_active),label) { a,b =>
                    let _=el_nowrap(a,b,label,13,th.ink_secondary,500);
                };
            }
        };
        // Keep keyboard and accessibility actions mounted. The toolbar's
        // padding bridges the pointer path between the bubble and buttons.
        if key>0 {
            var tools=kgpui::div(tools_id).relative().flex_row().items_center().justify_end().w(56).pr(6).h(24).gap(2)
                .track_pointer().opacity(if reveal { 1.0 } else { 0.0 }).accessible(kgpui::Role.Toolbar);
            if w-width>=56 { tools=tools.absolute().right(width).top(8); }
            let _=u.container(row,tools,"Message actions") { v,bar =>
                chat_bound_icon(v,bar,app,th,copy_cmd,cp,ICON_COPY,tr(zh,"复制消息","Copy message"),24);
                chat_bound_icon(v,bar,app,th,back_cmd,back,ICON_MORE_H,tr(zh,"回滚选项","Rollback options"),24);
            };
        }
        if sent_at_s>0 {
            // Reserve the line while idle so a hover cannot move the reply.
            let _=u.container(row,kgpui::div(uid()).flex_row().items_center().justify_end().w_full().h(24).pt(8).flex_shrink_0()) { v,time =>
                if hot || annotated { let _=el_nowrap(v,time,sidebar_age(sent_at_s,time_ns()/1000000000,zh),15,th.ink_muted,418); }
            };
        }
        if asking { chat_question_panel(u,row,app,th,o,body); }
    };
}

fn chat_tool_icon(title:const u8[:],body:const u8[:]) -> i64 {
    if str_contains_ci(title,"Read") || str_contains_ci(title,"读取") || str_starts_with(body,"/read") { return ICON_FILE; }
    if str_contains_ci(title,"Grep") || str_contains_ci(title,"Search") || str_contains_ci(title,"搜索") || str_starts_with(body,"/grep") { return ICON_SEARCH; }
    if str_contains_ci(title,"Diff") || str_contains_ci(title,"Edit") || str_contains_ci(title,"Write") || str_contains_ci(title,"变更") || str_starts_with(body,"/diff") { return ICON_DIFF; }
    if str_contains_ci(title,"Git") || str_starts_with(body,"git ") || str_starts_with(body,"/git") { return ICON_BRANCH; }
    ICON_TERMINAL
}

let CHAT_REPLY_NODE:i64=540000000;
fn chat_reply_control(o:ChatOwner,id:i64) -> bool {
    if id<CHAT_CONTROL+CHAT_CONTENT_BASE || id>=CHAT_CONTROL+CHAT_CONTENT_END { return false; }
    let cmd=chat_command(id-CHAT_CONTROL);
    cmd.op!=ChatOp.None && cmd.owner==o
}
// Keep the same text origin and typeface through preflight, reasoning and
// completion. The native text painter suppresses the sweep when inactive.
fn chat_pending_label(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,ji:i64) {
    let thinking=ji<0 || !app.streams[ji].policy.planning;
    let label=if thinking { tr(app.zh_locale,"思考中","Thinking") }
        else { tr(app.zh_locale,"正在规划下一步","Planning next steps") };
    let animate= !app.reduced_motion && app.window_focused;
    let base=if thinking && th.dark { if animate { c_rgb(0x969696) } else { th.ink_secondary } }
        else if th.dark && animate { c_rgb(0x7a7a7a) } else { th.ink_muted };
    let id=uid();
    let _=ui.child(parent,kgpui::div(id).text_size(15).font_weight(418).line_height(20)
        .text_color(base).whitespace_nowrap().flex_shrink_0(),label);
    if animate {
        let peak=if !th.dark { th.ink_primary } else if thinking { c_rgb(0xf4f4f4) } else { c_rgb(0xdadada) };
        paint_reg_text_shimmer(id,label,15,base,peak,if thinking { 172 } else { 14 });
    }
}
fn chat_pending_row(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,inset:f32,ji:i64= -1) {
    let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().px(inset).items_center().h(22)
        .min_w(0).overflow_hidden().flex_shrink_0().accessible(kgpui::Role.Status)) { u,status =>
        chat_pending_label(u,status,app,th,ji);
    };
}
fn chat_reply_age(at:i64,now:i64,zh:bool) -> u8[>..] {
    if !zh { return sidebar_age(at,now,false); }
    let elapsed=max(0,now-at);
    if elapsed<60 { return str("刚刚"); }
    if elapsed<3600 { return str(elapsed/60,"分钟前"); }
    if elapsed<86400 { return str(elapsed/3600,"小时前"); }
    if elapsed<2592000 { return str(elapsed/86400,"天前"); }
    if elapsed<31536000 { return str(elapsed/2592000,"个月前"); }
    str(elapsed/31536000,"年前")
}
fn chat_reply_button(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,cmd:ChatCommand,act:i64,
                     icon:i64,label:const u8[:],active:bool=false,reaction:i64=0) {
    if act==0 { return; }
    let done=cmd.op==ChatOp.CopyMessage && chat_copied==cmd && app.motion.now_ms<chat_copied_until;
    var el=kgpui::div(CHAT_CONTROL+act).w(24).h(24).items_center().justify_center().rounded(6)
        .flex_shrink_0().hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring).on_click(act);
    if active { el=el.bg(th.bg_active); }
    if cmd.op==ChatOp.ToggleReactions { el=el.accessible(kgpui::Role.ComboBox).aria_expanded(active); }
    else if cmd.op==ChatOp.Upvote || cmd.op==ChatOp.Downvote { el=el.accessible(kgpui::Role.CheckBox).aria_toggled(active); }
    let _=ui.container(parent,el,if done { tr(app.zh_locale,"已复制","Copied") } else { label }) { v,b =>
        let ink=if active || done || reaction>0 { th.ink_primary } else if th.dark { c_rgb(0x8a8a8a) } else { th.ink_muted };
        if reaction>0 { reply_emoji(v,b,reaction,17); }
        else { let _=el_icon(v,b,if done { ICON_CHECK } else { icon },13,ink); }
    };
}

fn chat_aux_actions(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,o:ChatOwner,length:i64,speaking:bool,can_retry:bool,begin:i64) {
    let zh=app.zh_locale;
    chat_icon(ui,parent,app,th,ChatCommand {owner:o,op:ChatOp.SpeakMessage,span:Span {begin,length-begin},..},
        if speaking { ICON_STOP } else { ICON_VOLUME },
        if speaking { tr(zh,"停止朗读","Stop speaking") } else { tr(zh,"朗读回复","Read aloud") },24);
    if can_retry { chat_icon(ui,parent,app,th,ChatCommand {owner:o,op:ChatOp.RetryTurn,..},ICON_REFRESH,tr(zh,"重新生成","Retry"),24); }
}

fn chat_answer(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,o:ChatOwner,body:const u8[:],stamp:const u8[:],width:f32,literal:bool,
               can_retry:bool=false,sent_at_s:i64=0,feedback:i64=0,reaction:i64=0,begin:i64=0,plan_result:bool=false) {
    let reactions_open=grok_pop.kind==GROK_POP_REACTION && reaction_menu.owner==o;
    let zh=app.zh_locale;
    // Replies line up with the text inside the prompt, while the prompt
    // itself stays flush with the composer. Preserve room for narrow panes.
    let inset=if width>=400 { 12.0 } else { 0.0 };
    let w=width-2*inset;
    if o.live && body.len==0 {
        chat_pending_row(ui,parent,app,th,inset,stream_index(app,o.session));
        return;
    }
    let speaking=app.speaking_msg_id==o.message && o.message>=0 && voice_speaking();
    let copy_cmd=ChatCommand {owner:o,op:ChatOp.CopyMessage,span:Span {begin,0},..};
    let cp=if body.len>0 { chat_bind(copy_cmd) } else { 0 };
    let node=if cp>0 { CHAT_REPLY_NODE+cp } else { uid() };
    var article=kgpui::div(node).flex_col().w_full().px(inset).min_w(0).flex_shrink_0().accessible(kgpui::Role.Article);
    // A click on another pane still belongs to its transcript focus target.
    if app.focused_group==o.group { article=article.track_pointer(); }
    let state=live_host.state;
    let hot=state.hover==node || chat_reply_control(o,state.hover) ||
        chat_reply_control(o,state.focus) || chat_reply_control(o,state.capture);
    let end=if literal { body.len } else { max(begin,chat_reveal_end(app,o.session,o.message,o.turn,body.len)) };
    let revealing=end<body.len;
    let reveal= (!o.live && !revealing) || hot;
    let final=body.len>0 && !o.live && !revealing && !literal && o.message>=0;
    let compact=w<225;
    let _=ui.container(parent,article,
        tr(zh,"助手回复","Assistant message")) { u,answer =>
        if plan_result && !o.live { chat_plan_body(u,answer,app,th,o,body); }
        else if literal { chat_code_body(u,answer,th,o,body,w,Grammar.Plain); }
        else if body.len>0 { chat_markdown(u,answer,app,th,o,body[..end],w,begin); }
        // Reserve the final action strip to avoid a jump at completion. The
        // live copy target remains available to the keyboard and VoiceOver.
        let _=u.container(answer,kgpui::div(uid()).flex_row().items_center().min_w(0).w_full().gap(2).h(24)
            .opacity(if reveal { 1.0 } else { 0.0 })
            .mt(if body.len>0 { 16 } else { 0 }).accessible(kgpui::Role.Toolbar),"Turn actions") { v,bar =>
            if final {
                let ops=[ChatOp.Upvote,ChatOp.Downvote,ChatOp.ToggleReactions,ChatOp.CopyMessage,ChatOp.ForkTurn,ChatOp.QuoteReply];
                let icons=[ICON_THUMBS_UP,ICON_THUMBS_DOWN,ICON_REACTION,ICON_REPLY_COPY,ICON_REPLY_BRANCH,ICON_QUOTE_REPLY];
                let labels=[tr(zh,"回答很好","Like"),tr(zh,"回答不佳","Dislike"),tr(zh,"添加回应","React"),
                    tr(zh,"复制消息","Copy message"),tr(zh,"派生聊天","Fork chat here"),tr(zh,"回复","Quote reply")];
                for i in ops.len {
                    let cmd=ChatCommand {owner:o,op:ops[i],span:Span {
                        if ops[i]==ChatOp.CopyMessage || ops[i]==ChatOp.QuoteReply { begin } else { 0 },0},..};
                    let act=if ops[i]==ChatOp.CopyMessage { cp } else { chat_bind(cmd) };
                    let active=(i==0 && feedback>0) || (i==1 && feedback<0) || (i==2 && reactions_open);
                    chat_reply_button(v,bar,app,th,cmd,act,icons[i],labels[i],active,if i==2 { reaction } else { 0 });
                }
            } else if body.len>0 {
                chat_bound_icon(v,bar,app,th,copy_cmd,cp,ICON_COPY,tr(zh,"复制消息","Copy message"),24);
            }
            if o.live {
                if reveal { let _=el_nowrap(v,bar,tr(zh,"生成中","Generating"),13,th.ink_muted,418); }
            } else if stamp=="stopped" || stamp=="error" || stamp=="streaming" {
                let info=if stamp=="stopped" { tr(zh,"已停止","Stopped") } else { tr(zh,"回复未完成","Incomplete response") };
                let _=el_label_grow(v,bar,info,12,if stamp=="error" { th.danger } else { th.ink_muted });
            } else if str_starts_with(stamp,"step ") {
                let info=if zh { str("第 ",stamp[5..]," 步") } else { str(stamp) };
                let _=el_label_grow(v,bar,info,12,th.ink_muted);
            } else if sent_at_s>0 && (can_retry || live_host.state.hover==node ||
                    chat_reply_control(o,live_host.state.hover) || chat_reply_control(o,live_host.state.focus)) {
                let age=chat_reply_age(sent_at_s,time_ns()/1000000000,zh);
                let _=v.container(bar,kgpui::div(uid()).flex_row().items_center().pl(6).min_w(0).flex_1()) { a,time =>
                    let _=el_label_grow(a,time,age,15,if th.dark { c_rgb(0x9d9d9d) } else { th.ink_muted },418);
                };
            } else if final { let _=v.child(bar,kgpui::div(uid()).flex_1().min_w(0)); }
            if final && !compact {
                let _=v.container(bar,kgpui::div(uid()).flex_row().gap(2).items_center().flex_shrink_0()
                    .opacity(if hot || speaking { 1.0 } else { 0.0 })) { a,aux =>
                    chat_aux_actions(a,aux,app,th,o,body.len,speaking,can_retry,begin);
                };
            }
        };
        if final && compact {
            let _=u.container(answer,kgpui::div(uid()).flex_row().items_center().gap(2).h(24).mt(2)
                .opacity(if hot || speaking { 1.0 } else { 0.0 })) { a,aux =>
                chat_aux_actions(a,aux,app,th,o,body.len,speaking,can_retry,begin);
            };
        }
    };
}

// An activity is a row in a turn, not a separate answer. Keep the original
// byte offsets for links and fenced code when a CLI interleaves public
// progress text and tool events with the final response.
struct ChatWork {
    end:i64=0, answer:i64= -1, offset:i64=0, read_end:i64=0,
    hidden:bool=false, tools:bool=false,
}
fn chat_work_plan(app:AppState&,order:const i64[:],pos:i64) -> ChatWork {
    let turn=app.messages[order[pos]].kar_turn;
    var plan=ChatWork {end:pos+1,..};
    if turn<=0 { return plan; }
    var j=pos;
    while j<order.len {
        let m=app.messages[order[j]];
        if m.kar_turn!=turn || (m.kind==MsgKind.UserPrompt && m.tool_offset<0) { break; }
        if m.kind==MsgKind.AssistantText { plan.answer=j; }
        if m.kind==MsgKind.ToolRow { plan.tools=true; }
        j++;
    }
    plan.end=max(pos+1,j);
    plan
}
fn chat_work_label(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32,cmd:ChatCommand,
                   title:const u8[:],detail:const u8[:],open:bool,active:bool=false) {
    let button=chat_toggle_button(cmd,open);
    let hovered=live_host.state.hover==button.id || live_host.state.focus==button.id;
    let work=cmd.op==ChatOp.ToggleWork;
    let item=button.flex_row().items_center().w_full().min_w(0).h(if work && open { 24 } else { 20 })
        .mt(if work && !open { 2 } else { 0 }).gap(if app.zh_locale { 2 } else { 4 }).flex_shrink_0()
        .px(if width>=400 { 12 } else { 0 }).focus_visible(th.focus_ring);
    let _=ui.container(parent,item,str(title," ",detail)) { u,line =>
        let muted=if th.dark { c_rgb(0xa1a1a1) } else { th.ink_muted };
        let ink=if hovered { th.ink_primary } else { muted };
        let id=uid();
        let _=u.child(line,kgpui::div(id).text_size(15).line_height(20).font_weight(418).text_color(ink)
            .text_left().whitespace_nowrap().flex_shrink_0(),title);
        if active && app.window_focused && !app.reduced_motion { paint_reg_text_shimmer(id,title,15,ink,th.ink_secondary,172); }
        let _=u.child(line,kgpui::div(uid()).min_w(0).text_size(15).line_height(20).font_weight(418).truncate()
            .text_left().text_color(if work || hovered { muted } else if th.dark { c_rgb(0x676767) } else { th.ink_faint }),detail);
        if work || hovered || open {
            let _=el_icon(u,line,if open { ICON_CHEVRON_DOWN } else { ICON_CHEVRON_RIGHT },15,if th.dark { c_rgb(0xaaaaaa) } else { th.ink_muted });
        }
    };
}
fn chat_work_summary(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,group:i64,ji:i64,width:f32,m:ChatMsg) -> bool {
    if m.worked_ms<0 || m.body.len==0 { return false; }
    let owner=chat_owner(app,group,m,ji);
    if owner.live { return false; }
    let command=ChatCommand {owner:owner,op:ChatOp.ToggleWork,..};
    let closed=chat_folded(command);
    let seconds=max(1,m.worked_ms/1000);
    let age=if app.zh_locale { str("用时 ",seconds,"秒") } else { str(seconds,"s") };
    chat_work_label(ui,parent,app,th,width,command,tr(app.zh_locale,"已工作","Worked for"),age,!closed);
    closed
}
fn chat_is_read(app:AppState&,m:ChatMsg) -> bool {
    if m.kind!=MsgKind.ToolRow { return false; }
    let title=app.txt(m.title);
    if title!="read_file" && !(m.tool_item.len>0 && (title=="search" || title=="list_files")) { return false; }
    let state=app.txt(if m.tool_item.len>0 { m.timestamp } else { m.meta });
    state=="done" || state=="ok" || state=="running"
}
fn chat_read_block(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,group:i64,ji:i64,width:f32,
                   order:const i64[:],pos:i64,end:i64) -> i64 {
    let first=app.messages[order[pos]];
    var next=pos;
    var active=false;
    var files=0;
    var file=arena_empty();
    while next<end {
        let m=app.messages[order[next]];
        if !chat_is_read(app,m) || m.tool_offset!=first.tool_offset { break; }
        if app.txt(m.timestamp)=="running" { active=true; }
        if app.txt(m.title)=="read_file" { files++; file=m.tool_subject; }
        next++;
    }
    if next-pos<2 { return pos; }
    let searches=next-pos-files;
    // A completed timing row immediately after the reads belongs to their
    // disclosure. Always expose an ongoing thought or an actual summary.
    if next<end {
        let after=app.messages[order[next]];
        if after.kind==MsgKind.ReasoningFold && after.reasoning_ms>0 && after.body.len==0 &&
           !chat_owner(app,group,after,ji).live { next++; }
    }
    let cmd=ChatCommand {owner:chat_owner(app,group,first,ji),op:ChatOp.ToggleReads,..};
    let expanded=chat_folded(cmd);
    let zh=app.zh_locale;
    let read=if files==0 { str("") } else if files==1 && file.len>0 { str(app.txt(file)) }
        else { str(files,if zh { " 个文件" } else if files==1 { " file" } else { " files" }) };
    let detail=if searches==0 { str(read) } else {
        str(read,if files>0 { ", " } else { "" },searches,if zh { " 次搜索" } else if searches==1 { " search" } else { " searches" })
    };
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(8).flex_shrink_0()) { u,list =>
        let title=if active { tr(zh,"正在探索","Exploring") } else { tr(zh,"已探索","Explored") };
        chat_work_label(u,list,app,th,width,cmd,title,detail,expanded,active);
        if expanded {
            for i in pos..next {
                let m=app.messages[order[i]];
                chat_detail(u,list,app,th,chat_owner(app,group,m,ji),m,app.txt(m.body),width);
            }
        }
    };
    next
}

fn tool_activity_label(zh:bool,title:const u8[:],status:const u8[:]) -> const u8[:] {
    let active=status=="running";
    if tool_change_title(title) {
        if status=="error" { return tr(zh,"写入失败","Write failed"); }
        if status=="stopped" { return tr(zh,"已停止写入","Write stopped"); }
        if title=="create_file" { return if active { tr(zh,"正在创建","Creating") } else { tr(zh,"已创建","Created") }; }
        return if active { tr(zh,"正在编辑","Editing") } else { tr(zh,"已编辑","Edited") };
    }
    if title=="read_file" {
        if status=="error" { return tr(zh,"读取失败","Read failed"); }
        if status=="stopped" { return tr(zh,"已停止读取","Read stopped"); }
        return if active { tr(zh,"正在读取","Reading") } else { tr(zh,"已读取","Read") };
    }
    if status=="error" { return tr(zh,"工具调用失败","Tool failed"); }
    if status=="stopped" { return tr(zh,"已中断","Interrupted"); }
    if title=="search" { return if active { tr(zh,"正在搜索","Searching") } else { tr(zh,"已搜索","Searched") }; }
    if title=="list_files" { return if active { tr(zh,"正在搜索文件","Searching files") } else { tr(zh,"已搜索文件","Searched files") }; }
    if title=="command" { return if active { tr(zh,"正在运行命令","Running command") } else { tr(zh,"已运行命令","Ran command") }; }
    if title=="edit_file" { return if active { tr(zh,"正在编辑文件","Editing files") } else { tr(zh,"已编辑文件","Edited files") }; }
    if title=="mcp" { return if active { tr(zh,"正在调用 MCP 工具","Calling MCP tool") } else { tr(zh,"已调用 MCP 工具","Called MCP tool") }; }
    if active { tr(zh,"正在调用工具","Calling tool") } else { tr(zh,"已调用工具","Called tool") }
}

fn chat_detail(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,o:ChatOwner,m:ChatMsg,body:const u8[:],width:f32) {
    let zh=app.zh_locale;
    let tool=m.kind==MsgKind.ToolRow;
    let activity=tool && (m.tool_item.len>0 || app.txt(m.title)=="read_file");
    let inset=if (!tool || activity) && width>=400 { 12.0 } else { 0.0 };
    let w=width-2*inset;
    let title=app.txt(m.title);
    let meta=app.txt(m.meta);
    let ji=if !tool && o.live { stream_index(app,o.session) } else { -1 };
    let thinking=ji>=0 && app.streams[ji].reasoning_since_ms>=0;
    let duration=if ji>=0 { app.streams[ji].reasoning_ms } else { m.reasoning_ms };
    // Duration-only events have no public summary to expand or copy.
    let linked=tool && m.tool_path.len>0 && title=="read_file";
    let expandable=if tool { !linked && body.len>0 } else { chat_body(app,m,ji).len>0 };
    if !tool && !expandable && !thinking && duration<=0 {
        // The assistant placeholder is skipped while a reasoning row exists.
        if ji>=0 {
            let buf=app.streams[ji].answer;
            if app.streams[ji].active_tools==0 && chat_live_prefix(buf.data[..buf.len]).len==0 { chat_pending_row(ui,parent,app,th,inset,ji); }
        }
        return;
    }
    let state=if m.tool_item.len>0 { app.txt(m.timestamp) } else { meta };
    let caption=tool_activity_label(zh,title,state);
    let muted=if th.dark { c_rgb(0xa1a1a1) } else { th.ink_muted };
    let faint=if th.dark { c_rgb(0x676767) } else { th.ink_faint };
    let subject=if title=="list_files" && m.tool_subject.len>0 { str("* in ",app.txt(m.tool_subject)) }
        else if m.tool_line<=0 || m.tool_subject.len==0 { str(app.txt(m.tool_subject)) }
        else if m.tool_last>=m.tool_line { str(app.txt(m.tool_subject)," L",m.tool_line,"-",m.tool_last) }
        else { str(app.txt(m.tool_subject)," L",m.tool_line) };
    let name:u8[>..]=if activity { str(caption," ",subject) } else if tool { str("Tool: ",title) }
        else if expandable { str("Toggle Reasoning") } else { str("") };
    let toggle=ChatCommand {owner:o,op:ChatOp.ToggleDetail,..};
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().px(inset).min_w(0).flex_shrink_0()) { u,fold =>
        let _=u.container(fold,kgpui::div(uid()).flex_row().w_full().min_w(0).items_center().gap(4)) { v,row =>
            let target=if linked { chat_bind(ChatCommand {owner:o,op:ChatOp.OpenToolFile,span:m.tool_path,..}) } else { 0 };
            var control=if target>0 { kgpui::div(CHAT_CONTROL+target).on_click(target).focus_visible(th.focus_ring) }
                else if expandable { chat_toggle_button(toggle,m.expanded) }
                else { kgpui::div(uid()).accessible(kgpui::Role.Status) };
            if expandable && !activity { control=control.hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring); }
            let hot=live_host.state.hover==control.id || live_host.state.focus==control.id;
            let _=v.container(row,control.flex_row().flex_1().min_w(0).items_center()
                .gap(if tool && !activity { 6 } else if zh && duration>0 && duration<1000 { 0 } else if zh { 2 } else { 4 }).px(if tool && !activity { 6 } else { 0 })
                .h(if tool && !activity { 28 } else if thinking { 22 } else { 20 })
                .rounded(7),name) { a,hdr =>
                if activity {
                    let id=uid();
                    let _=a.child(hdr,kgpui::div(id).text_size(15).font_weight(418).line_height(20)
                        .text_left().text_color(if hot { th.ink_primary } else { muted }).whitespace_nowrap().flex_shrink_0(),caption);
                    if state=="running" && app.window_focused && !app.reduced_motion {
                        paint_reg_text_shimmer(id,caption,15,th.ink_muted,th.ink_secondary,172);
                    }
                    if subject.len>0 {
                        let _=a.child(hdr,kgpui::div(uid()).min_w(0).text_size(15).font_weight(418).line_height(20)
                            .text_left().text_color(if hot { muted } else { faint }).truncate(),subject);
                    }
                } else if tool {
                    let _=el_icon(a,hdr,chat_tool_icon(title,body),14,th.ink_muted);
                    let end,next=kgpui::label_row(body,0);
                    let title_cap=min(156.0,max(76.0,w*0.28));
                    let _=a.child(hdr,kgpui::div(uid()).max_w(title_cap).text_size(14).font_weight(500).text_color(th.ink_secondary).truncate(),title);
                    let _=el_label_grow(a,hdr,body[..utf8_limit(body,min(512,end))],14,th.ink_muted);
                    if m.delta_add>0 { let _=el_nowrap(a,hdr,str("+",m.delta_add),12,th.git_added,500); }
                    if m.delta_del>0 { let _=el_nowrap(a,hdr,str("-",m.delta_del),12,th.git_deleted,500); }
                    if meta.len>0 && !((m.delta_add>0 || m.delta_del>0) && (meta[0]=='+' || meta[0]=='-')) {
                        let col=if meta[0]=='+' { th.git_added } else if meta[0]=='-' { th.git_deleted } else { th.ink_muted };
                        let _=a.child(hdr,kgpui::div(uid()).max_w(72).text_size(12).text_color(col).truncate(),meta);
                    }
                } else if thinking {
                    chat_pending_label(a,hdr,app,th,ji);
                } else if duration>0 {
                    let amount=if duration<1000 { str(tr(zh,"片刻","a moment")) }
                        else { str(duration/1000,if zh { "秒" } else { "s" }) };
                    let _=el_nowrap(a,hdr,tr(zh,"思考了","Thought for"),15,muted,418);
                    let _=a.child(hdr,kgpui::div(uid()).min_w(0).text_size(15).font_weight(418).text_left().text_color(faint).truncate(),amount);
                } else {
                    let _=a.child(hdr,kgpui::div(uid()).min_w(0).text_size(15).font_weight(418).text_color(th.ink_muted).truncate(),
                        tr(zh,"思考过程","Thought process"));
                }
                if expandable && ((tool && !activity) || m.expanded || live_host.state.hover==control.id || live_host.state.focus==control.id) {
                    let _=el_icon(a,hdr,if m.expanded { ICON_CHEVRON_DOWN } else { ICON_CHEVRON_RIGHT },12,th.ink_faint);
                }
            };
            if expandable && m.expanded && body.len>0 { chat_copy(v,row,app,th,o); }
        };
        if expandable && m.expanded && body.len>0 {
            if tool {
                let _=u.container(fold,kgpui::div(uid()).flex_col().w_full().min_w(0).mt(4).px(12).py(8).rounded(10)
                    .bg(th.editor_surface).border_1().border_color(th.border_subtle).overflow_hidden()) { v,detail =>
                    chat_code_body(v,detail,th,o,body,w-26,Grammar.Plain);
                };
            } else {
                let _=u.container(fold,kgpui::div(uid()).flex_col().w_full().min_w(0).pl(15).border_l_1().border_color(th.border).py(4)) { v,detail =>
                    chat_markdown(v,detail,app,th,o,body,w-16);
                };
            }
        }
    };
}
