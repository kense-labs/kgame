namespace kwrok;
import kgpui;
import kgpui.desktop;
import dictionary;
import slice_pool;
import std;

// Never add a Kar message ID to an action base: IDs are unbounded, and
// neighbouring ranges include running a command and truncating a chat.
let CHAT_CONTENT_BASE:i64=92000000;
let CHAT_CONTENT_END:i64=93000000;
let CHAT_CONTROL:i64=500000000;

enum ChatOp { None, CopyMessage, CopyCode, ToggleCode, TogglePrompt, ToggleDetail, OpenPlan, TogglePlan, BuildPlan,
              PreviewLink, CopyLink, OpenLink, AskRollback, ConfirmRollback, Dismiss,
              SpeakMessage, RetryTurn, ForkTurn, ReviewFile, ReviewChanges,
              Upvote, Downvote, ToggleReactions, QuoteReply, ToggleWork, ToggleReads, OpenToolFile, OpenGenerated, ToggleWrite, ChangeDiff }
struct ChatOwner {
    group:i64, tab:i64, tree:i64, session:i64, message:i64, turn:i64,
    kind:MsgKind=MsgKind.AssistantText, body:Span, live:bool,
}
struct ChatCommand {
    owner:ChatOwner, op:ChatOp=ChatOp.None, span:Span, nonce:i64,
}
struct ChatBinding { command:ChatCommand, action:i64 }
var chat_binding_pool=slice_pool<ChatBinding> {..};
struct ChatBindings {
    slots:ChatBinding[:]=chat_binding_pool.items[..0],
    count:i64=0, used:i64=0, serial:i64=0,
}
var chat_bindings:ChatBindings[PANE_LIMIT]=[ChatBindings {..};PANE_LIMIT];
var chat_action_slots=dictionary<i64,i64> {..};
var chat_folds:ChatCommand[>..<]=[];
var chat_copied=ChatCommand {..};
var chat_copied_until:i64=0;
struct ChatQuestion {
    command:ChatCommand, nonce:i64, expires:i64, turns:i64, chat:Span,
}
var chat_question=ChatQuestion {..};
var chat_retry_pending_send: bool = false;

fn chat_owner(app:AppState&,group:i64,m:ChatMsg,ji:i64) -> ChatOwner {
    let live=ji>=0 && (app.streams[ji].msg_id==m.id || app.streams[ji].think_id==m.id);
    ChatOwner {group,active_tab_id_for_group(app,group),app.active_worktree_id,m.session_id,m.id,m.kar_turn,m.kind,m.body,live}
}

// A provider chunk may end mid-scalar. Leave that suffix in StreamBuffer;
// KGPUI rejects the *whole frame* if even one label is invalid UTF-8.
fn chat_live_prefix(raw:const u8[:]) -> const u8[:] {
    if raw.len==0 || raw[raw.len-1]<128 { return raw; }
    var at=raw.len-1;
    while at>0 && raw.len-at<4 && (raw[at]&0xc0)==0x80 { at--; }
    let lead=raw[at];
    let need=if lead>=0xf0 { 4 } else if lead>=0xe0 { 3 } else if lead>=0xc2 { 2 } else { 1 };
    if raw.len-at<need { raw[..at] } else { raw }
}
fn chat_body(app:AppState&,m:ChatMsg,ji:i64) -> const u8[:] {
    if ji>=0 && app.streams[ji].msg_id==m.id {
        return chat_live_prefix(app.streams[ji].answer.data[..app.streams[ji].answer.len]);
    }
    if ji>=0 && app.streams[ji].think_id==m.id {
        return chat_live_prefix(app.streams[ji].thinking.data[..app.streams[ji].thinking.len]);
    }
    let body=app.txt(m.body);
    if m.kind==MsgKind.UserPrompt {
        if m.attachment_caption.len>0 && attachment_count(app,m.session_id,m.id)==0 {
            return app.txt(m.attachment_caption);
        }
        let end=canvas_end(body);
        if end>0 { return body[..end]; }
    }
    body
}

// Rebind a pane independently. Identical controls retain their identities
// across frames; inserting/removing a row retires any affected old presses.
fn chat_bind(cmd:ChatCommand) -> i64 {
    let g=cmd.owner.group;
    var lane=chat_bindings[g];
    let index=lane.count;
    let capacity=(CHAT_CONTENT_END-CHAT_CONTENT_BASE)/PANE_LIMIT;
    if index>=capacity { return 0; }
    if index==lane.slots.len {
        lane.slots=chat_binding_pool.realloc_slice(lane.slots,max(16,index*2));
    }
    let old=lane.slots[index];
    if old.action==0 || old.command!=cmd {
        // An open fence can grow between mouse-down and mouse-up. Keep
        // its copy button stable and bind the newly displayed range.
        if cmd.op==ChatOp.CopyCode && old.command.op==cmd.op && old.command.owner==cmd.owner &&
           old.command.span.start==cmd.span.start {
            lane.slots[index].command=cmd;
        } else {
            if old.action>0 { let _=chat_action_slots.remove(old.action); }
            for attempt in capacity {
                lane.serial=(lane.serial+1)%capacity;
                let act=CHAT_CONTENT_BASE+lane.serial*PANE_LIMIT+g;
                if chat_action_slots.contains(act) { continue; }
                lane.slots[index]=ChatBinding {cmd,act};
                let _=chat_action_slots.insert(act,index);
                break;
            }
        }
    }
    lane.count++;
    chat_bindings[g]=lane;
    lane.slots[index].action
}
fn chat_finish_bindings(g:i64) {
    let lane=chat_bindings[g];
    for i in lane.count..lane.used {
        let _=chat_action_slots.remove(lane.slots[i].action);
        lane.slots[i]=ChatBinding {..};
    }
    chat_bindings[g].used=lane.count;
}
fn chat_command(act:i64) -> ChatCommand {
    if act>=CHAT_CONTENT_BASE && act<CHAT_CONTENT_END {
        let lane=chat_bindings[(act-CHAT_CONTENT_BASE)%PANE_LIMIT];
        let i=chat_action_slots.get(act);
        if i && i<lane.count && lane.slots[i].action==act { return lane.slots[i].command; }
    }
    ChatCommand {..}
}
fn chat_folded(cmd:ChatCommand) -> bool {
    for f in chat_folds { if f==cmd { return true; } }
    false
}
fn chat_toggle_fold(cmd:ChatCommand) {
    for i in chat_folds.len {
        if chat_folds[i]==cmd {
            chat_folds[i]=chat_folds[chat_folds.len-1];
            let _=chat_folds.pop();
            return;
        }
    }
    chat_folds.push(cmd);
}
fn chat_is_copy(op:ChatOp) -> bool {
    op==ChatOp.CopyMessage || op==ChatOp.CopyCode || op==ChatOp.CopyLink
}
fn chat_can_rollback(app:AppState&,owner:ChatOwner,si:i64) -> bool {
    owner.kind==MsgKind.UserPrompt && owner.turn>0 && si>=0 && app.focused_group==owner.group &&
    app.sessions[si].kar_turns>=owner.turn && app.kar_store_dir.len>0 && kar_valid_id(app.txt(app.sessions[si].kar_chat_id)) &&
    !session_running(app,owner.session) && !talk_input_locked()
}
fn chat_asking(owner:ChatOwner,op:ChatOp,now:i64) -> bool {
    chat_question.command.owner==owner && chat_question.command.op==op && now<chat_question.expires
}

// Only link *previews* are actionable in prose. No HTML dispatch, remote
// images, OS shell or automatic resolution of an untrusted filename.
fn chat_link_kind(dest:const u8[:]) -> i64 {
    if dest.len==0 || dest.len>4095 { return 0; }
    for c in dest { if c<32 || c==127 || c=='\\' || c=='<' || c=='>' { return 0; } }
    if web_http(dest) {
        if str_contains_ci(dest," ") { return 0; }
        return if str_eq(web_target("",dest),dest) { 1 } else { 0 };
    }
    let path,line,col=file_location(dest);
    if path.len==0 || path[0]=='/' || path[0]=='~' || path[0]=='#' || str_contains_ci(path,":") ||
       str_contains_ci(path,"?") || str_contains_ci(str("/",path,"/"),"/../") { return 0; }
    2
}

fn chat_action_with_clipboard<F>(app:AppState&,act:i64,now:i64) -> bool {
    let cmd=chat_command(act);
    let o=cmd.owner;
    let op=cmd.op;
    if op==ChatOp.None || app.top_view!=TopView.Workspace || !desktop_surface_open(app) ||
       o.tree!=app.active_worktree_id || o.group>app.plan.count || active_tab_id_for_group(app,o.group)!=o.tab { return false; }
    let ti=find_tab_idx(app,o.tab);
    let si=find_session_idx(app,o.session);
    if ti<0 || si<0 || app.tabs[ti].kind!=PaneKind.Chat || app.tabs[ti].session_id!=o.session ||
       app.tabs[ti].worktree_id!=o.tree || app.sessions[si].worktree_id!=o.tree || task_review_open(app,o.session) { return false; }
    let ji=stream_index(app,o.session);
    for i in app.messages.len {
        let m=app.messages[i];
        if m.id!=o.message || m.session_id!=o.session { continue; }
        if chat_owner(app,o.group,m,ji)!=o { return false; }
        if op==ChatOp.OpenPlan || op==ChatOp.TogglePlan || op==ChatOp.BuildPlan {
            if o.live || !m.plan_result || o.kind!=MsgKind.AssistantText || o.group!=app.focused_group { return false; }
            if op==ChatOp.OpenPlan {
                canvas_sync(app);
                app.canvas.plan_message=m.id;
                apps_open_tab(app,AppsTab.Canvas,now);
                return true;
            }
            if op==ChatOp.TogglePlan {
                if latest_plan(app,o.session)!=i { return false; }
                chat_toggle_fold(cmd);
                return true;
            }
            return build_local_plan(app,i,now);
        }
        if op==ChatOp.ReviewFile || op==ChatOp.ReviewChanges {
            if o.live || o.kind!=MsgKind.AssistantText || o.group!=app.focused_group ||
               session_running(app,o.session) || ed_composer.composing || app.diff_files.len==0 { return false; }
            // Never widen a tool-scoped review to the entire worktree, even
            // if its first file was removed while the pointer was held down.
            if cmd.nonce!=1 { return false; }
            let card=chat_review_files(app,o);
            for slot in min(card.count,CHAT_REVIEW_LIMIT) {
                let target=card.rows[slot];
                if target.path==cmd.span { return select_diff_file(app,target.index,now); }
            }
            return false;
        }
        if op==ChatOp.ToggleWrite {
            if !chat_written(app,m) { return false; }
            chat_toggle_fold(cmd);
            return true;
        }
        if op==ChatOp.OpenGenerated {
            let body=chat_body(app,m,ji);
            if cmd.span.len<1 || cmd.span.start<0 || cmd.span.start+cmd.span.len>body.len { return false; }
            let at=chat_document_index(app,o,body[cmd.span.start..cmd.span.start+cmd.span.len]);
            if at<0 { return false; }
            return chat_generated_open(app,app.messages[at],now);
        }
        if op==ChatOp.ChangeDiff {
            if !chat_written(app,m) || m.tool_path.len==0 || cmd.span!=m.tool_path { return false; }
            for idx in app.diff_files.len {
                let f=app.diff_files[idx];
                if f.worktree_id==o.tree && app.txt(f.path)==app.txt(m.tool_path) { return select_diff_file(app,idx,now); }
            }
            return false;
        }
        if op==ChatOp.OpenToolFile {
            if m.kind!=MsgKind.ToolRow || m.tool_path.len==0 || m.tool_path!=cmd.span ||
               (app.txt(m.title)!="read_file" && !chat_written(app,m)) ||
               app.file_view.open || app.create_modal_open || app.palette_open { return false; }
            return chat_generated_open(app,m,now);
        }
        if op==ChatOp.ToggleWork || op==ChatOp.ToggleReads {
            if op==ChatOp.ToggleWork && (m.kind!=MsgKind.AssistantText || m.worked_ms<0 || o.live) { return false; }
            if op==ChatOp.ToggleReads && !chat_is_read(app,m) { return false; }
            chat_toggle_fold(cmd);
            return true;
        }
        if op==ChatOp.ForkTurn {
            if o.live || o.kind!=MsgKind.AssistantText { return false; }
            return fork_conversation(app,o.session,o.turn,o.message,now);
        }
        if op==ChatOp.Upvote || op==ChatOp.Downvote || op==ChatOp.ToggleReactions {
            if o.kind!=MsgKind.AssistantText || o.live || m.body.len==0 { return false; }
            if op==ChatOp.ToggleReactions { return reaction_open(app,o,act,now); }
            let choice=if op==ChatOp.Upvote { 1 } else { -1 };
            app.messages[i].feedback=if m.feedback==choice { 0 } else { choice };
            return true;
        }
        if op==ChatOp.QuoteReply {
            if o.kind!=MsgKind.AssistantText || o.live || m.body.len==0 || o.group!=app.focused_group ||
               app.composer_session!=o.session || ed_composer.composing || talk_input_locked() ||
               app.sessions[si].multitask || file_sheet.panel!=0 { return false; }
            if cmd.span.start<0 || cmd.span.start>=m.body.len { return false; }
            return insert_reply_reference(app,Span {m.body.start+cmd.span.start,m.body.len-cmd.span.start});
        }
        let body=chat_body(app,m,ji);
        let span=if op==ChatOp.CopyMessage { Span {cmd.span.start,body.len-cmd.span.start} } else { cmd.span };
        if span.start<0 || span.len<0 || span.start+span.len>body.len { return false; }
        let text=body[span.start..span.start+span.len];
        let zh=app.zh_locale;
        if cmd.nonce!=0 && (cmd.nonce!=chat_question.nonce || chat_question.command.owner!=o ||
           chat_question.command.span!=span || now>=chat_question.expires) { return false; }
        if op==ChatOp.Dismiss { chat_question.command=ChatCommand {..}; return true; }
        if op==ChatOp.SpeakMessage {
            if voice_speaking() && app.speaking_msg_id==o.message {
                voice_silence();
                app.speaking_msg_id= -1;
                return true;
            }
            let speeds:f32[4]=[0.75,1.0,1.2,1.5];
            let sp=speeds[clamp(app.chat.speed,0,3)];
            if voice_say(text,voice_uses_zh(app),app.chat.voice,sp) {
                app.speaking_msg_id=o.message;
            } else {
                app.speaking_msg_id= -1;
                show_toast(app,tr(zh,"当前系统没有可用的本地语音","No local system voice available"),true,now);
            }
            return true;
        }
        if op==ChatOp.RetryTurn {
            chat_retry_pending_send=false;
            if o.kind!=MsgKind.AssistantText || o.live || session_running(app,o.session) ||
               o.group!=app.focused_group || talk_input_locked() { return false; }
            // Retrying must never send an unrelated draft or its attachments.
            if app.composer_session!=o.session || ed_composer.composing || ed_composer.text.len>0 ||
               attachment_count(app,o.session)>0 || app.sessions[si].multitask || app.sessions[si].canvas_pending ||
               file_sheet.panel!=0 || attachment_owner(app)!=o.session {
                show_toast(app,tr(zh,"请先处理当前草稿和附件，再重新生成","Finish your draft and attachments before retrying"),false,now);
                return true;
            }
            var source:i64= -1;
            var k=i;
            while k>0 {
                k--;
                let pm=app.messages[k];
                if pm.session_id==o.session && pm.kind==MsgKind.UserPrompt && pm.tool_offset<0 && (o.turn<=0 || pm.kar_turn==o.turn) {
                    source=k;
                    break;
                }
            }
            if source<0 { return false; }
            let pm=app.messages[source];
            let raw=app.txt(pm.body);
            let canvas=canvas_end(raw)>0;
            let original=if pm.attachment_caption.len>0 { app.txt(pm.attachment_caption) } else { canvas_user_text(raw) };
            if original.len==0 { return false; }
            let planning=pm.plan_prompt || m.plan_result;
            // Preserve a literal slash at the start of a stripped plan body.
            // Otherwise Retry could dispatch a local command instead.
            let prompt_txt=if planning && !canvas && str_starts_with(trim_slice(original),"/") { str("/plan ",original) } else { str(original) };
            let expected=max(pm.attachment_total,attachment_count(app,o.session,pm.id));
            let legacy=pm.attachment_total<0 && (pm.attachment_caption.len>0 ||
                prompt_txt=="请查看附件。" || prompt_txt=="Please review the attached files.");
            bind_composer(app,o.session);
            editor_set(ED_COMPOSER,prompt_txt);
            if !str_eq(ed_composer.text,prompt_txt) {
                editor_set(ED_COMPOSER,"");
                show_toast(app,tr(zh,"原指令无法完整恢复，未发送","Could not restore the complete prompt. Nothing sent."),true,now);
                return true;
            }
            app.sessions[si].canvas_pending=canvas;
            if pm.goal_prompt && !active_plan(app.sessions[si]) && app.sessions[si].draft_mode==DraftMode.Normal {
                app.sessions[si].draft_mode=DraftMode.Goal;
            }
            if planning {
                app.sessions[si].draft_mode=DraftMode.Normal;
                app.sessions[si].planning=true;
            }
            app.active_editor_id=ED_COMPOSER;
            app.pty_focused=false;
            if legacy || (expected>0 && !attachment_retry_text(app,pm,now)) {
                // Return can activate Retry and reach the editor in the same
                // frame. Require a fresh focus or explicit Send in this case.
                app.active_editor_id=ED_NONE;
                show_toast(app,tr(zh,"已恢复指令，未发送。请重新添加原附件后发送。",
                    "Prompt restored. Reattach the original files before sending."),true,now);
                return true;
            }
            chat_retry_pending_send=true;
            return true;
        }
        if op==ChatOp.TogglePrompt || op==ChatOp.ToggleCode { chat_toggle_fold(cmd); return true; }
        if op==ChatOp.ToggleDetail {
            if m.kind!=MsgKind.ReasoningFold && m.kind!=MsgKind.ToolRow { return false; }
            app.messages[i].expanded=!m.expanded;
            return true;
        }
        if chat_is_copy(op) {
            if op==ChatOp.CopyLink && !chat_asking(o,ChatOp.PreviewLink,now) { return false; }
            var ok=false;
            if text.len>0 && text.len<=desktop::CLIPBOARD_LIMIT && kgpui::clipboard_text_valid(text) {
                var data=str(text);
                ok=F(&data);
            }
            chat_copied=if ok { cmd } else { ChatCommand {..} };
            chat_copied_until=now+2000;
            show_toast(app,if !ok { tr(zh,"复制失败","Copy failed") }
                else if op==ChatOp.CopyCode { tr(zh,"代码已复制","Code copied") }
                else if op==ChatOp.CopyLink { tr(zh,"链接已复制","Link copied") }
                else { tr(zh,"消息已复制","Message copied") },!ok,now);
            return true;
        }
        if op==ChatOp.AskRollback || op==ChatOp.PreviewLink {
            if op==ChatOp.AskRollback && !chat_can_rollback(app,o,si) { return false; }
            if op==ChatOp.PreviewLink && chat_link_kind(text)==0 { return false; }
            let open=chat_question.command==cmd && now<chat_question.expires;
            chat_question=ChatQuestion {if open { ChatCommand {..} } else { cmd },chat_question.nonce+1,
                now+30000,app.sessions[si].kar_turns,app.sessions[si].kar_chat_id};
            return true;
        }
        if cmd.nonce==0 || app.focused_group!=o.group || !app.window_focused { return false; }
        if op==ChatOp.ConfirmRollback && chat_asking(o,ChatOp.AskRollback,now) {
            chat_question.command=ChatCommand {..};
            if !chat_can_rollback(app,o,si) || chat_question.turns!=app.sessions[si].kar_turns ||
               chat_question.chat!=app.sessions[si].kar_chat_id { return false; }
            let dir=str(app.txt(app.kar_store_dir),"/",app.txt(chat_question.chat));
            if kar_last_turn(dir)!=chat_question.turns || !rollback_session_to_turn(app,o.session,o.turn-1,now,false) {
                show_toast(app,tr(zh,"未能回滚对话","Could not roll back this chat"),true,now);
            }
            return true;
        }
        if op==ChatOp.OpenLink && chat_asking(o,ChatOp.PreviewLink,now) {
            chat_question.command=ChatCommand {..};
            let dest=str(text);
            let kind=chat_link_kind(dest);
            if kind==1 { return open_user_url(app,o.group,dest,!link_in_app(app.browser_links,dest),now); }
            if kind!=2 { return false; }
            let path,line,col=file_location(dest);
            let dir=active_worktree_dir(app);
            if dir.len==0 || !document_path_ok(dir,path) {
                show_toast(app,tr(zh,"当前工作树中没有这个文件","File unavailable in this worktree"),true,now);
                return true;
            }
            return open_document(app,path,max(1,line),col,now,line<=0);
        }
        return false;
    }
    false
}
fn chat_content_action(app:AppState&,act:i64,now:i64) -> bool {
    chat_action_with_clipboard(app,act,now) { bytes => desktop::exchange_clipboard(true,bytes) }
}
