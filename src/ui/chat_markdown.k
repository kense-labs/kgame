namespace kwrok;
import kgpui;
import math;
import std;

enum ChatBlock { Text, Heading, Item, Quote, Rule, Fence, Table }
struct ChatBlockLine {
    kind:ChatBlock=ChatBlock.Text, body:Span, marker:Span, level:i64, task:i64= -1,
}
fn chat_space(c:u8) -> bool { c==' ' || c=='\t' }
fn chat_trim(s:const u8[:],start:i64,end:i64) -> Span {
    var a=start; var b=end;
    while a<b && chat_space(s[a]) { a++; }
    while b>a && chat_space(s[b-1]) { b--; }
    Span {a,b-a}
}
fn chat_block(s:const u8[:],start:i64,end:i64) -> ChatBlockLine {
    let t=chat_trim(s,start,end);
    var line=ChatBlockLine {body:t,..};
    if t.len==0 { return line; }
    let a=t.start;
    let b=a+t.len;
    let c=s[a];
    var j=a+1;
    while j<b && s[j]==c { j++; }
    if (c=='`' || c=='~') && j-a>=3 && end<s.len && (c!='`' || !str_contains_ci(s[j..b],"`")) {
        return ChatBlockLine {kind:ChatBlock.Fence,body:chat_trim(s,j,b),marker:Span {a,j-a},..};
    }
    if c=='#' && j-a<=6 && j<b && chat_space(s[j]) {
        var text_end=b;
        while text_end>j && s[text_end-1]=='#' { text_end--; }
        if text_end<=j || !chat_space(s[text_end-1]) { text_end=b; }
        return ChatBlockLine {kind:ChatBlock.Heading,body:chat_trim(s,j,text_end),level:j-a,..};
    }
    if c=='>' {
        j=a;
        while j<b && s[j]=='>' {
            line.level++; j++;
            while j<b && chat_space(s[j]) { j++; }
        }
        line.kind=ChatBlock.Quote;
        line.body=Span {j,b-j};
        return line;
    }
    if c=='-' || c=='_' || c=='*' {
        var n=0;
        for ch in s[a..b] {
            if ch==c { n++; } else if !chat_space(ch) { n=0; break; }
        }
        if n>=3 { line.kind=ChatBlock.Rule; return line; }
    }
    var mark_end=a;
    if c=='-' || c=='*' || c=='+' { mark_end=a+1; }
    else if digit_byte(c) {
        j=a+1;
        while j<b && j-a<=9 && digit_byte(s[j]) { j++; }
        if j-a<=9 && j<b && (s[j]=='.' || s[j]==')') { mark_end=j+1; }
    }
    if mark_end>a && mark_end<b && chat_space(s[mark_end]) {
        line.kind=ChatBlock.Item;
        line.level=min(6,(a-start)/2);
        line.marker=Span {a,mark_end-a};
        line.body=chat_trim(s,mark_end,b);
        let first=line.body.start;
        if b-first>=4 && s[first]=='[' && s[first+2]==']' && chat_space(s[first+3]) &&
           (s[first+1]==' ' || s[first+1]=='x' || s[first+1]=='X') {
            line.task=if s[first+1]==' ' { 0 } else { 1 };
            line.body=chat_trim(s,first+3,b);
        }
    }
    line
}

// Remove exactly the line break before a real closing fence. A missing
// fence, shorter run, or fence with a suffix is still part of the payload.
fn chat_fence(s:const u8[:],marker:Span,start:i64) -> Span,i64 {
    var at=start;
    var previous=start;
    while at<s.len {
        let end,next=kgpui::label_row(s,at);
        let t=chat_trim(s,at,end);
        if t.len>=marker.len && t.start-at<=3 && s[t.start]==s[marker.start] {
            var j=t.start;
            while j<t.start+t.len && s[j]==s[marker.start] { j++; }
            if j==t.start+t.len { return Span {start,previous-start},next; }
        }
        previous=end;
        at=next;
    }
    return Span {start,s.len-start},s.len;
}
fn chat_grammar(info:const u8[:]) -> Grammar {
    var end=0;
    while end<info.len && !chat_space(info[end]) { end++; }
    let lang=info[..end];
    if lang=="python" { return Grammar.Python; }
    if lang=="javascript" || lang=="typescript" { return Grammar.Script; }
    if lang=="rust" || lang=="c++" || lang=="csharp" || lang=="kotlin" { return Grammar.Braces; }
    if lang=="shell" || lang=="console" { return Grammar.Shell; }
    grammar_for(lang)
}
fn chat_code_body(ui:kgpui::Elements&,parent:i64,th:Theme,o:ChatOwner,s:const u8[:],w:f32,grammar:Grammar) {
    let first=chat_layouts[o.group].count;
    let rows,widest=chat_literal_lines(o.group,s,max(8.0,w),ChatStyle {size:CHAT_CODE_SIZE,flow:ChatFlow.Code,grammar:grammar,..});
    let id=uid();
    let _=ui.child(parent,kgpui::div(id).w_full().min_w(0).h(rows*CHAT_CODE_LEADING).flex_shrink_0()
        .accessible(kgpui::Role.Paragraph),"",s);
    chat_code_slot(id,o.group,first,chat_layouts[o.group].count-first,th.ink_primary);
}
fn chat_code_block(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,o:ChatOwner,s:const u8[:],w:f32,info:Span,payload:Span) {
    let zh=app.zh_locale;
    let lang=s[info.start..info.start+info.len];
    let label=if lang.len>0 { lang[..utf8_limit(lang,256)] } else { tr(zh,"代码","Code") };
    let inert=o.message<0;
    let cmd=ChatCommand {owner:o,op:ChatOp.ToggleCode,span:Span {payload.start,0},..};
    let folded=!inert && chat_folded(cmd);
    var line_n:i64=if payload.len>0 { 1 } else { 0 };
    if !o.live && w>=380.0 && payload.len>0 {
        for ch in s[payload.start..payload.start+payload.len] { if ch=='\n' { line_n++; } }
    }
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0().rounded(12)
        .bg(th.editor_surface).border_1().border_color(th.border).overflow_hidden()) { u,box =>
        var hdr_el=kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).h(34).px(6).gap(6).bg(th.code_bg);
        if folded { hdr_el=hdr_el.rounded(11); }
        else { hdr_el=hdr_el.rounded_t(11).border_b_1().border_color(th.border_subtle); }
        let _=u.container(box,hdr_el) { v,hdr =>
            if inert {
                let _=v.container(hdr,kgpui::div(uid()).flex_row().items_center().min_w(0).flex_1().gap(6).px(5).h(26)) { a,b =>
                    let _=el_icon(a,b,ICON_CODE,12,th.ink_muted);
                    let _=el_label_grow(a,b,label,12,th.ink_secondary,500);
                };
            } else {
                let _=v.container(hdr,chat_toggle_button(cmd,!folded).flex_row().items_center().min_w(0).flex_1().gap(6).px(5)
                    .h(26).rounded(6).hover(th.bg_hover).pressed(th.bg_active),
                    if folded { tr(zh,"展开代码","Expand code") } else { tr(zh,"收起代码","Collapse code") }) { a,b =>
                    let _=el_icon(a,b,if folded { ICON_CHEVRON_RIGHT } else { ICON_CHEVRON_DOWN },11,th.ink_muted);
                    let _=el_icon(a,b,ICON_CODE,12,th.ink_muted);
                    let _=el_label_grow(a,b,label,12,th.ink_secondary,500);
                };
                if !o.live && w>=380.0 && line_n>=2 {
                    let _=el_nowrap(v,hdr,str(line_n,tr(zh," 行"," lines")),11,th.ink_faint,400);
                }
                if payload.len>0 {
                    let cp_cmd=ChatCommand {owner:o,op:ChatOp.CopyCode,span:payload,..};
                    let cp_done=chat_copied==cp_cmd && app.motion.now_ms<chat_copied_until;
                    if cp_done && !o.live && w>=380.0 {
                        let _=el_nowrap(v,hdr,tr(zh,"已复制","Copied"),11,th.ready,500);
                    }
                    chat_icon(v,hdr,app,th,cp_cmd,ICON_COPY,tr(zh,"复制代码","Copy Code"));
                }
            }
        };
        if !folded {
            let _=u.container(box,kgpui::div(uid()).flex_col().w_full().min_w(0).px(12).pt(7).pb(10)) { v,area =>
                chat_code_body(v,area,th,o,s[payload.start..payload.start+payload.len],w-26,chat_grammar(lang));
            };
        }
    };
}

// Tables require a matching separator row. Do not swallow an incomplete
// streamed row or discard extra cells: the next block renders it literally.
fn chat_cells(s:const u8[:],a:i64,b:i64,out:Span[>..<]&) {
    out.clear();
    let t=chat_trim(s,a,b);
    if t.len<2 { return; }
    var i=t.start;
    let end=i+t.len;
    if s[i]=='|' { i++; }
    var start=i;
    var ticks=0;
    while i<end {
        if s[i]=='\\' && i+1<end { i+=2; continue; }
        if s[i]=='`' {
            var j=i+1;
            while j<end && s[j]=='`' { j++; }
            if ticks==0 { ticks=j-i; } else if ticks==j-i { ticks=0; }
            i=j; continue;
        }
        if ticks==0 && s[i]=='|' {
            out.push(chat_trim(s,start,i));
            start=i+1;
        }
        i++;
    }
    if start<end { out.push(chat_trim(s,start,end)); }
}
fn chat_table_header(s:const u8[:],start:i64,end:i64,next:i64,head:Span[>..<]&,align:i64[>..<]&) -> i64 {
    if next>=s.len || !str_contains_ci(s[start..end],"|") { return -1; }
    let b,after=kgpui::label_row(s,next);
    var separators:Span[>..<]=[];
    chat_cells(s,next,b,separators);
    if separators.len<2 || separators.len>24 { return -1; }
    chat_cells(s,start,end,head);
    if head.len!=separators.len { return -1; }
    align.clear();
    for span in separators {
        if span.len<3 { return -1; }
        let left=s[span.start]==':';
        let right=s[span.start+span.len-1]==':';
        let a=span.start+(if left { 1 } else { 0 });
        let stop=span.start+span.len-(if right { 1 } else { 0 });
        if stop-a<3 { return -1; }
        for c in s[a..stop] { if c!='-' { return -1; } }
        align.push(if left && right { 1 } else if right { 2 } else { 0 });
    }
    after
}
fn chat_table_row(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,o:ChatOwner,s:const u8[:],w:f32,head:const Span[:],
                  cells:const Span[:],align:const i64[:],header:bool,stack:bool,first:bool) {
    var row=kgpui::div(uid()).w_full().min_w(0).flex_shrink_0().accessible(kgpui::Role.Row);
    row=if stack { row.flex_col().py(4) } else { row.flex_row() };
    if !first { row=row.border_t_1().border_color(th.border_subtle); }
    if header { row=row.bg(th.bg_surface); }
    let _=ui.container(parent,row) { u,tr_node =>
        for i in cells.len {
            let col=if stack { w } else { w/cells.len };
            var cell=kgpui::div(uid()).min_w(0).px(10).py(if stack { 4 } else { 6 }).flex_col().gap(2)
                .accessible(if header { kgpui::Role.ColumnHeader } else { kgpui::Role.Cell });
            cell=if stack { cell.w_full() } else { cell.flex_1() };
            let _=u.container(tr_node,cell) { v,td =>
                if stack && !header { chat_prose(v,td,app,th,o,s,head[i],col-20,12,18,600,th.ink_muted,kgpui::Role.ColumnHeader); }
                chat_prose(v,td,app,th,o,s,cells[i],col-20,14,22,if header { 600 } else { 400 },th.ink_primary,
                    kgpui::Role.Paragraph,if stack { 0 } else { align[i] });
            };
        }
    };
}
fn chat_table(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,o:ChatOwner,s:const u8[:],w:f32,head:const Span[:],align:const i64[:],after:i64) -> i64 {
    let stack=w-2<head.len*92.0;
    var at=after;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0().rounded(10).overflow_hidden()
        .border_1().border_color(th.border).accessible(kgpui::Role.Table)) { u,table =>
        if !stack { chat_table_row(u,table,app,th,o,s,w-2,head,head,align,true,false,true); }
        var cells:Span[>..<]=[];
        while at<s.len {
            let end,next=kgpui::label_row(s,at);
            chat_cells(s,at,end,cells);
            if cells.len!=head.len { break; }
            chat_table_row(u,table,app,th,o,s,w-2,head,cells,align,false,stack,stack && at==after);
            at=next;
        }
        if stack && at==after { chat_table_row(u,table,app,th,o,s,w-2,head,head,align,true,true,true); }
    };
    at
}

fn chat_list_item(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,o:ChatOwner,s:const u8[:],line:ChatBlockLine,w:f32,ink:kgpui::Rgba) {
    let indent=min(line.level*24.0,max(0.0,w-140.0));
    let marker=s[line.marker.start..line.marker.start+line.marker.len];
    let gutter:f32=max(24.0,marker.len*9.0+8);
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_start().min_w(0).w_full().pl(indent)
        .accessible(kgpui::Role.ListItem)) { u,item =>
        let _=u.container(item,kgpui::div(uid()).flex_row().items_center().justify_end().w(gutter).pr(8).h(24).flex_shrink_0()) { v,mark =>
            if line.task>=0 {
                let done=line.task==1;
                let _=v.container(mark,kgpui::div(uid()).w(14).h(14).rounded(4).border_1().border_color(th.border_strong)
                    .items_center().justify_center().bg(if done { th.ink_secondary } else { th.bg_canvas })
                    .accessible(kgpui::Role.CheckBox,line.task)) { a,b =>
                    if done { let _=el_icon(a,b,ICON_CHECK,10,th.bg_canvas); }
                };
            } else if marker.len>1 { let _=el_nowrap(v,mark,marker,15,ink); }
            else { let _=v.child(mark,kgpui::div(uid()).mr(6).w(5).h(5).rounded_full().bg(ink)); }
        };
        let _=u.container(item,kgpui::div(uid()).flex_col().flex_1().min_w(0)) { v,col =>
            chat_prose(v,col,app,th,o,s,line.body,w-indent-gutter,15,24,418,ink);
        };
    };
}
fn chat_gap(prev:ChatBlock,level:i64,line:ChatBlockLine,blank:bool) -> f32 {
    if line.kind==ChatBlock.Heading { return if line.level==1 { 28.0 } else { 24.0 }; }
    if prev==ChatBlock.Heading { return if level<=2 { 12.0 } else { 6.0 }; }
    if prev==ChatBlock.Rule || line.kind==ChatBlock.Rule { return 24; }
    if !blank && prev==line.kind {
        if prev==ChatBlock.Text || prev==ChatBlock.Quote { return 0; }
        if prev==ChatBlock.Item { return 6; }
    }
    12
}
fn chat_markdown(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,o:ChatOwner,s:const u8[:],w:f32,begin:i64=0) {
    let ink=if o.kind==MsgKind.ReasoningFold { th.ink_muted } else { th.ink_primary };
    var prev=ChatBlock.Text;
    var prev_level=0;
    var first=true;
    var blank=false;
    var at=begin;
    var head:Span[>..<]=[];
    var align:i64[>..<]=[];
    while at<s.len {
        let start=at;
        let end,next=kgpui::label_row(s,start);
        var line=chat_block(s,start,end);
        at=next;
        if line.kind==ChatBlock.Text && line.body.len==0 { blank=true; continue; }
        let after=if line.kind==ChatBlock.Text { chat_table_header(s,start,end,next,head,align) } else { -1 };
        if after>=0 { line.kind=ChatBlock.Table; }
        let gap=if first { 0.0 } else { chat_gap(prev,prev_level,line,blank) };
        if gap>0 { let _=ui.child(parent,kgpui::div(uid()).h(gap).flex_shrink_0()); }
        match line.kind {
            Text => chat_prose(ui,parent,app,th,o,s,line.body,w,15,24,418,ink),
            Heading => {
                let sizes:f32[6]=[22,19,17,15,13,13];
                let leads:f32[6]=[28,26,24,24,18,18];
                chat_prose(ui,parent,app,th,o,s,line.body,w,sizes[line.level-1],leads[line.level-1],600,
                    if line.level>4 { th.ink_secondary } else { ink },kgpui::Role.Heading,0,line.level);
            },
            Rule => { let _=ui.child(parent,kgpui::div(uid()).w_full().h(1).flex_shrink_0().bg(th.border)); },
            Quote => {
                let inset=min(24.0*line.level,max(12.0,w-100));
                let _=ui.container(parent,kgpui::div(uid()).w_full().min_w(0).flex_col().pl(inset-2)
                    .border_l_2().border_color(th.border_strong)) { u,quote =>
                    chat_prose(u,quote,app,th,o,s,line.body,w-inset,15,24,418,th.ink_secondary);
                };
            },
            Item => chat_list_item(ui,parent,app,th,o,s,line,w,ink),
            Table => { at=chat_table(ui,parent,app,th,o,s,w,head,align,after); },
            Fence => {
                let payload,following=chat_fence(s,line.marker,next);
                chat_code_block(ui,parent,app,th,o,s,w,line.body,payload);
                at=following;
            },
        }
        let dest=chat_question.command.span;
        if chat_asking(o,ChatOp.PreviewLink,app.motion.now_ms) && dest.start>=start && dest.start<at {
            chat_question_panel(ui,parent,app,th,o,s);
        }
        prev=line.kind; prev_level=line.level; first=false; blank=false;
    }
}
