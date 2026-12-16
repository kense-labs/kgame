namespace kgame;
import std;
import kgpui;
import math;

let CHAT_GENERATED:i64=16;
let CHAT_READ_LINK:i64=64;
struct GeneratedRun {
    start:i64, end:i64, label:Span, dest:Span, read:bool,
}
fn chat_written(app:AppState&,m:ChatMsg) -> bool {
    m.kind==MsgKind.ToolRow && tool_change_title(app.txt(m.title)) &&
        (if m.tool_item.len>0 { app.txt(m.timestamp)=="done" } else { app.txt(m.meta)=="ok" })
}

// Match only explicit references to a successful read or write in this reply. A
// normal Markdown link still goes through preview and confirmation. Never
// interpret a basename as the path of some other file in a nested directory.
fn chat_document_index(app:AppState&,o:ChatOwner,text:const u8[:]) -> i64 {
    if o.kind!=MsgKind.AssistantText || o.turn<=0 || text.len==0 || text.len>4095 { return -1; }
    let root=active_worktree_dir(app);
    let dest=if str_starts_with(text,"./") { text[2..] }
        else if root.len>0 && text.len>root.len && text[root.len]=='/' && str_starts_with(text,root) { text[root.len+1..] }
        else { text };
    if dest.len==0 || dest[0]=='/' { return -1; }
    var i=app.messages.len;
    while i>0 {
        i--;
        let m=app.messages[i];
        if m.session_id!=o.session || m.kar_turn!=o.turn { continue; }
        if m.kind==MsgKind.UserPrompt && m.tool_offset<0 { break; }
        if m.tool_path.len!=dest.len || m.kind!=MsgKind.ToolRow || app.txt(m.tool_path)!=dest { continue; }
        if chat_written(app,m) { return i; }
        if app.txt(m.title)=="read_file" &&
            (if m.tool_item.len>0 { app.txt(m.timestamp)=="done" } else { app.txt(m.meta)=="ok" }) { return i; }
    }
    -1
}
fn chat_generated_runs(app:AppState&,o:ChatOwner,s:const u8[:],files:GeneratedRun[>..<]&) {
    if o.kind!=MsgKind.AssistantText || o.turn<=0 || o.message<0 || s.len>65536 { return; }
    var i=0;
    var attempts=0;
    while i<s.len && attempts<64 {
        let c=s[i];
        if c=='\\' { i+=2; continue; }
        if c!='[' && c!=96 { i++; continue; }
        let code=c==96;
        var j=i+1;
        let close=if code { 96 } else { 93 };
        while j<s.len && s[j]!=close && j-i<4096 { j++; }
        if j>=s.len || s[j]!=close { break; }
        let start=i;
        i=j+1;
        if j<=start+1 || (start>0 && s[start-1]=='!') { continue; }
        var label=Span {start+1,j-start-1};
        var dest=label;
        if !code {
            if i>=s.len || s[i]!='(' { continue; }
            var end=i+1;
            var depth=1;
            while end<s.len && end-i<=4096 {
                if s[end]=='(' { depth++; }
                if s[end]==')' { depth--; if depth==0 { break; } }
                end++;
            }
            if depth!=0 { break; }
            dest=Span {i+1,end-i-1};
            i=end+1;
            if label.len>=2 && s[label.start]==96 && s[j-1]==96 { label.start++; label.len-=2; }
        }
        attempts++;
        let path=s[dest.start..dest.start+dest.len];
        let title=s[label.start..label.start+label.len];
        if title!=path && title!=path_basename(path) { continue; }
        let index=chat_document_index(app,o,path);
        if index<0 { continue; }
        files.push(GeneratedRun {start,i,label,dest,app.txt(app.messages[index].title)=="read_file"});
    }
}
fn chat_generated_open(app:AppState&,m:ChatMsg,now:i64) -> bool {
    let path=tool_document(app,m.session_id,active_worktree_dir(app),app.txt(m.tool_path));
    if path.len==0 || path!=app.txt(m.tool_path) {
        show_toast(app,tr(app.zh_locale,"当前工作树中没有这个文件","File unavailable in this worktree"),true,now);
        return true;
    }
    open_document(app,path,max(1,m.tool_line),1,now,true)
}

fn chat_write_row(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,o:ChatOwner,m:ChatMsg,width:f32,detail:bool,open:bool) {
    let label=if app.txt(m.title)=="create_file" { tr(app.zh_locale,"已创建","Created") }
        else { tr(app.zh_locale,"已编辑","Edited") };
    let file=app.txt(m.tool_subject);
    let ax:u8[>..]=if detail { str(file) } else { str(label," ",file) };
    let linked=m.tool_path.len>0;
    let control=if !detail { chat_toggle_button(ChatCommand {owner:o,op:ChatOp.ToggleWrite,..},open) }
        else if linked {
            let act=chat_bind(ChatCommand {owner:o,op:ChatOp.OpenToolFile,span:m.tool_path,..});
            kgpui::div(CHAT_CONTROL+act).on_click(act)
        } else { kgpui::div(uid()).accessible(kgpui::Role.Status) };
    let hover=live_host.state.hover==control.id || live_host.state.focus==control.id;
    let inset=if width>=400 { 12.0 } else { 0.0 };
    let muted=if th.dark { c_rgb(0xa1a1a1) } else { th.ink_muted };
    let faint=if th.dark { c_rgb(0x676767) } else { th.ink_faint };
    let _=ui.container(parent,kgpui::div(uid()).w_full().h(20).min_w(0).px(inset).flex_shrink_0().flex_row().items_center()) { u,bar =>
        let _=u.container(bar,control.h(20).max_w(width-2*inset).min_w(0).flex_row().items_center().gap(4).focus_visible(th.focus_ring),
                ax) { a,row =>
            let _=el_nowrap(a,row,label,15,if hover { th.ink_primary } else { muted },418);
            let _=a.child(row,kgpui::div(uid()).min_w(0).text_size(15).text_left().font_weight(418)
                .text_color(if hover { muted } else { faint }).truncate(),file);
            if m.delta_add>0 { let _=el_nowrap(a,row,str("+",m.delta_add),15,th.git_added,418); }
            if m.delta_del>0 { let _=el_nowrap(a,row,str("-",m.delta_del),15,th.git_deleted,418); }
            if !detail && (hover || open) { let _=el_icon(a,row,if open { ICON_CHEVRON_DOWN } else { ICON_CHEVRON_RIGHT },15,muted); }
        };
        if detail && linked {
            for f in app.diff_files {
                if f.worktree_id==o.tree && app.txt(f.path)==app.txt(m.tool_path) {
                    chat_icon(u,bar,app,th,ChatCommand {owner:o,op:ChatOp.ChangeDiff,span:m.tool_path,..},ICON_PANE_EXPAND,
                        tr(app.zh_locale,"展开编辑差异","Expand edit diff"),20);
                    break;
                }
            }
        }
    };
}
fn chat_write_block(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,group:i64,ji:i64,width:f32,
                     order:const i64[:],pos:i64,end:i64) -> i64 {
    let m=app.messages[order[pos]];
    let owner=chat_owner(app,group,m,ji);
    let open=chat_folded(ChatCommand {owner:owner,op:ChatOp.ToggleWrite,..});
    var next=pos+1;
    if next<end {
        let after=app.messages[order[next]];
        if after.kind==MsgKind.ReasoningFold && after.body.len==0 && after.reasoning_ms>0 &&
           !chat_owner(app,group,after,ji).live { next++; }
    }
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(8).flex_shrink_0()) { u,list =>
        chat_write_row(u,list,app,th,owner,m,width,false,open);
        if open {
            chat_write_row(u,list,app,th,owner,m,width,true,true);
            if next>pos+1 {
                let after=app.messages[order[pos+1]];
                chat_detail(u,list,app,th,chat_owner(app,group,after,ji),after,"",width);
            }
        }
    };
    next
}
