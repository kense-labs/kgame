namespace kgame;
import kgpui;
import math;
import slice_pool;
import std;

let CHAT_STRONG:i64=1;
let CHAT_EM:i64=2;
let CHAT_MONO:i64=4;
let CHAT_STRIKE:i64=8;
let CHAT_GOAL:i64=32;
let CHAT_EMOJI:i64=128;
let CHAT_MISSING:i64=256;
let CHAT_CODE_SIZE:f32=13;
let CHAT_CODE_LEADING:f32=20;
let PAINT_CHAT_CODE:i64=17;

// Every range refers to original UTF-8 bytes, not grapheme indices or
// offsets in a string with its Markdown delimiters stripped.
struct ChatRun { first:i64, end:i64, marks:i64, link:Span }
fn chat_ascii_word(c:u8) -> bool {
    digit_byte(c) || (c>='a' && c<='z') || (c>='A' && c<='Z') || c=='_'
}
fn chat_escaped(c:u8) -> bool {
    (c>=33 && c<=47) || (c>=58 && c<=64) || (c>=91 && c<=96) || (c>=123 && c<=126)
}
fn chat_inline_end(s:const u8[:],a:i64,count:i64,b:i64,budget:i64&) -> i64 {
    let mark=s[a];
    var i=a+count;
    while i<b && budget>0 {
        budget--;
        if s[i]=='\\' && mark!='`' { i+=2; continue; }
        if s[i]!=mark { i++; continue; }
        var j=i+1;
        while j<b && s[j]==mark { j++; }
        if j-i==count && i>a+count && (mark=='`' || s[i-1]>32) &&
           !(mark=='_' && j<b && chat_ascii_word(s[j])) { return i; }
        i=j;
    }
    -1
}
fn chat_link_at(s:const u8[:],a:i64,b:i64) -> i64,Span {
    var i=a+1;
    while i<b && s[i]!=']' && s[i]!='[' { i++; }
    if i==a+1 || i+2>=b || s[i]!=']' || s[i+1]!='(' { return -1,arena_empty(); }
    let first=i+2;
    var j=first;
    var depth=1;
    while j<b && j-first<=4095 {
        if s[j]=='(' { depth++; }
        if s[j]==')' {
            depth--;
            if depth==0 {
                if chat_link_kind(s[first..j])==0 { break; }
                return i,Span {first,j-first};
            }
        }
        j++;
    }
    return -1,arena_empty();
}
fn chat_url_end(s:const u8[:],a:i64,b:i64) -> i64 {
    var end=a;
    var depth=0;
    var brackets=0;
    while end<b && end-a<=4095 {
        let c=s[end];
        if c<=32 || c=='<' || c=='>' || c=='"' || c=='`' || c=='*' || c=='|' { break; }
        if c=='[' { brackets++; }
        if c==']' { if brackets==0 { break; } brackets--; }
        if c=='(' { depth++; }
        if c==')' { if depth==0 { break; } depth--; }
        if c>=128 && (str_starts_with(s[end..b],"。") || str_starts_with(s[end..b],"，") ||
           str_starts_with(s[end..b],"）") || str_starts_with(s[end..b],"！")) { break; }
        end++;
    }
    while end>a && (s[end-1]=='.' || s[end-1]==',' || s[end-1]==';' || s[end-1]=='!' || s[end-1]==':') { end--; }
    if chat_link_kind(s[a..end])==1 { end } else { a }
}

// Match only complete pairs. A dangling backtick, star or link is ordinary
// text until a later stream frame completes it. Cap speculative scans on
// pathological runs of unmatched delimiters, never the actual output.
recursive fn chat_inline(s:const u8[:],a:i64,b:i64,marks:i64,link:Span,runs:ChatRun[>..<]&,budget:i64&,depth:i64=0) {
    var start=a;
    var i=a;
    while i<b && depth<5 {
        let c=s[i];
        if c=='\\' && i+1<b && chat_escaped(s[i+1]) {
            if i>start { runs.push(ChatRun {start,i,marks,link}); }
            start=i+1; i+=2; continue;
        }
        if c=='[' && link.len==0 && (i==a || s[i-1]!='!') {
            let end,dest=chat_link_at(s,i,b);
            if end>0 {
                if i>start { runs.push(ChatRun {start,i,marks,link}); }
                chat_inline(s,i+1,end,marks,dest,runs,budget,depth+1);
                i=dest.start+dest.len+1; start=i; continue;
            }
        }
        if c=='h' && link.len==0 && (i==a || (!chat_ascii_word(s[i-1]) && s[i-1]!='(')) && web_http(s[i..b]) {
            let end=chat_url_end(s,i,b);
            if end>i {
                let angled=i>start && s[i-1]=='<' && end<b && s[end]=='>';
                let until=if angled { i-1 } else { i };
                if until>start { runs.push(ChatRun {start,until,marks,link}); }
                runs.push(ChatRun {i,end,marks,Span {i,end-i}});
                i=if angled { end+1 } else { end }; start=i; continue;
            }
        }
        if c!='`' && c!='*' && c!='_' && c!='~' { i++; continue; }
        var j=i+1;
        while j<b && s[j]==c { j++; }
        let n=j-i;
        if j==b || (c!='`' && (s[j]<=32 || n>3)) || (c=='~' && n!=2) ||
           (c=='_' && i>a && chat_ascii_word(s[i-1])) { i=j; continue; }
        let end=chat_inline_end(s,i,n,b,budget);
        if end<0 { i=j; continue; }
        if i>start { runs.push(ChatRun {start,i,marks,link}); }
        if c=='`' { runs.push(ChatRun {j,end,marks|CHAT_MONO,link}); }
        else {
            let add=if c=='~' { CHAT_STRIKE } else if n==1 { CHAT_EM } else if n==2 { CHAT_STRONG } else { CHAT_STRONG|CHAT_EM };
            chat_inline(s,j,end,marks|add,link,runs,budget,depth+1);
        }
        i=end+n;
        start=i;
    }
    if b>start { runs.push(ChatRun {start,b,marks,link}); }
}

enum ChatFlow { Prose, Literal, Code, Goal }
struct ChatStyle {
    size:f32=15, weight:i64=418, flow:ChatFlow=ChatFlow.Prose, grammar:Grammar=Grammar.Plain,
}
struct ChatPiece {
    first:i64, end:i64, marks:i64, link:Span, tone:u8, row:i64, x:f32, width:f32,
}
var chat_bytes=slice_pool<u8> {..};
var chat_pieces=slice_pool<ChatPiece> {..};
struct ChatLine {
    source:u8[:]=chat_bytes.items[..0], shown:u8[:]=chat_bytes.items[..0],
    pieces:ChatPiece[:]=chat_pieces.items[..0],
    style:ChatStyle, wrap:f32, width:f32, rows:i64, revision:i64, scale:i64, simple:bool, generated:bool=false,
}
var chat_storage=slice_pool<ChatLine> {..};
struct ChatLayout {
    lines:ChatLine[:]=chat_storage.items[..0], count:i64, used:i64,
    // Number of physical lines that actually needed shaping this build.
    shaped:i64, shaped_bytes:i64,
}
// The Changes panel renders inert Markdown after the transcript. Its
// canvases and the chat canvases both need their lines until paint.
let REVIEW_CHAT_LANE:i64=PANE_LIMIT;
var chat_layouts:ChatLayout[PANE_LIMIT+1]=[ChatLayout {..};PANE_LIMIT+1];

fn chat_release_line(line:ChatLine&) {
    chat_bytes.free_slice(line.source);
    chat_bytes.free_slice(line.shown);
    chat_pieces.free_slice(line.pieces);
    line=ChatLine {..};
}
fn chat_begin(group:i64) {
    if group<PANE_LIMIT { chat_bindings[group].count=0; }
    chat_layouts[group].count=0;
    chat_layouts[group].shaped=0;
    chat_layouts[group].shaped_bytes=0;
}
fn chat_end(group:i64) {
    if group<PANE_LIMIT { chat_finish_bindings(group); }
    let lane=chat_layouts[group];
    for i in lane.count..lane.used { chat_release_line(lane.lines[i]); }
    chat_layouts[group].used=lane.count;
}
fn chat_weight(style:ChatStyle,marks:i64) -> i64 {
    if (marks&CHAT_MONO)!=0 { return 0; }
    if (marks&CHAT_STRONG)!=0 { return 600; }
    // KGPUI exposes weight, not synthetic italic, on native text commands.
    if (marks&CHAT_EM)!=0 { return max(style.weight,500); }
    style.weight
}
fn chat_size(style:ChatStyle,marks:i64) -> f32 {
    if (marks&CHAT_MONO)!=0 { min(CHAT_CODE_SIZE,style.size) } else { style.size }
}
fn chat_tabs(s:const u8[:],out:u8[>..<]&) {
    var pos=0;
    var col=0;
    while pos<s.len {
        let end=kgpui::next_grapheme(s,pos);
        if s[pos]=='\t' {
            let spaces=4-col%4;
            for j in spaces { out.push(' '); }
            col+=spaces;
        } else {
            out.append(s[pos..end]);
            col+=if s[pos]>=0xe0 { 2 } else { 1 };
        }
        pos=end;
    }
}
struct ChatCell { first:i64, end:i64, run:i64, special:i64, metric:kgpui::ClusterMetric }

// A missing glyph makes the native atlas reject an entire label. Isolate
// colour emoji as single graphemes so the surrounding text keeps its font,
// weight and advance. Preserve text-style symbols such as arrows and ©.
fn chat_special_cluster(s:const u8[:],faces:const kgpui::TrueTypeFace[:],probe:bool) -> i64 {
    if s.len>=3 && s.len<=128 {
        let cp,n=kgpui::utf8_decode(s,0);
        if cp>=0x1f1e6 && cp<=0x1f1ff { return CHAT_EMOJI; }
        if (cp>=0x1f000 || cp<=0x32ff) && (kgpui::unicode_properties(cp)&16)!=0 {
            if n<s.len {
                let selector,_=kgpui::utf8_decode(s,n);
                if selector==0xfe0e { return if probe && kgpui::covering_face(faces,s)<0 { CHAT_MISSING } else { 0 }; }
                if selector==0xfe0f { return CHAT_EMOJI; }
            }
            if cp>=0x1f000 || (probe && kgpui::covering_face(faces,s)<0) { return CHAT_EMOJI; }
        } else if cp<128 && s.len>=4 {
            let last,_=kgpui::utf8_decode(s,s.len-3);
            if last==0x20e3 { return CHAT_EMOJI; }
        }
    }
    if probe && kgpui::covering_face(faces,s)<0 { return CHAT_MISSING; }
    0
}

// KGPUI's styled_text is single-line and divides width by character count.
// Shape native runs at the display scale, then wrap all runs together at
// actual Unicode line-break opportunities. Never split a grapheme cluster.
fn chat_measure(s:const u8[:],run:ChatRun,index:i64,style:ChatStyle,flags:const u8[:],cells:ChatCell[>..<]&) {
    let mono=(run.marks&CHAT_MONO)!=0;
    let faces=if mono { live_book.mono_faces[..] } else { live_book.ui_faces[..] };
    let scale=max(1,live_font_scale);
    let size=chat_size(style,run.marks);
    var layout=kgpui::LabelLayout {..};
    var advances:f32[>..<]=[];
    var at=run.first;
    var probe=false;
    while at<run.end {
        // LabelLayout accepts at most 4096 bytes per shaping request.
        var stop=at;
        var special=0;
        while stop<run.end && stop-at<1024 {
            let next=kgpui::next_grapheme(s[..run.end],stop);
            let kind=chat_special_cluster(s[stop..next],faces,probe);
            if kind!=0 {
                if stop==at { special=kind; stop=next; }
                break;
            }
            stop=next;
        }
        let part=s[at..stop];
        let ok=special==0 && faces.len>0 && layout.layout_weighted(faces,part,size*scale,chat_weight(style,run.marks),-1,kgpui::Direction.Ltr) &&
            layout.cluster_advances(part,scale,advances);
        // Only pay for per-cluster coverage checks if normal shaping failed.
        if !ok && special==0 && !probe && faces.len>0 { probe=true; continue; }
        var k=0;
        while at<stop {
            let next=kgpui::next_grapheme(s[..stop],at);
            var w=if special==CHAT_EMOJI { size+2 } else if ok && k<advances.len { advances[k] } else if s[at]<128 { size*0.66 } else { size };
            if (run.marks&CHAT_GENERATED)!=0 {
                if at==run.first { w+=19; }
            } else if mono && style.flow!=ChatFlow.Code && (run.marks&CHAT_READ_LINK)==0 {
                if at==run.first { w+=4; }
                if next==run.end { w+=4; }
            }
            let soft=flags[next]!=0 || s[at]==' ' || s[at]=='\t';
            cells.push(ChatCell {at,next,index,special,kgpui::ClusterMetric {max(0.0,w),false,soft}});
            at=next; k++;
        }
    }
}
fn chat_wrap(s:const u8[:],style:ChatStyle,wrap:f32,runs:const ChatRun[:],pieces:ChatPiece[>..<]&) -> i64,f32 {
    var flags:u8[>..<]=[];
    kgpui::line_breaks(s,flags);
    var colors:u8[>..<]=[];
    if style.flow==ChatFlow.Code { token_styles(s,style.grammar,colors); }
    var cells:ChatCell[>..<]=[];
    for i in runs.len { chat_measure(s,runs[i],i,style,flags,cells); }
    var cursor=kgpui::RowCursor {..};
    var row=0;
    var widest:f32=0;
    while cursor.start<cells.len {
        let first=cursor.start;
        var end=cells.len;
        while cursor.index<cells.len {
            let cut=cursor.advance_row(cells[cursor.index].metric,max(8.0,wrap-2));
            if cut>=0 { end=cut; break; }
        }
        var x:f32=0;
        var i=first;
        while i<end {
            let cell=cells[i];
            let run=runs[cell.run];
            let tone:u8=if colors.len>0 { colors[cell.first] } else { 0 };
            let left=x;
            while i<end && cells[i].run==cell.run && cells[i].special==cell.special && (colors.len==0 || colors[cells[i].first]==tone) {
                x+=cells[i].metric.width;
                i++;
                if cell.special!=0 { break; }
            }
            pieces.push(ChatPiece {cell.first,cells[i-1].end,run.marks|cell.special,run.link,tone,row,left,x-left});
        }
        widest=max(widest,x);
        row++;
        if end==cells.len { break; }
    }
    return max(1,row),widest;
}

// Keep only one layout per displayed hard line. Appending a token rebuilds
// the trailing line (or table cell) only. Recycle the replaced buffers and
// never put intermediate Markdown, stream bytes or wrapped text in AppState.
fn chat_layout_line(group:i64,raw:const u8[:],wrap:f32,style:ChatStyle,files:const GeneratedRun[:]=[]) -> ChatLine {
    var lane=chat_layouts[group];
    let i=lane.count;
    if i==lane.lines.len { lane.lines=chat_storage.realloc_slice(lane.lines,max(16,i*2)); }
    lane.count++;
    let prev=lane.lines[i];
    let same=prev.rows>0 && !prev.generated && files.len==0 && prev.wrap==wrap && prev.style==style &&
        prev.revision==live_book.revision && prev.scale==live_font_scale;
    if same && str_eq(prev.source,raw) {
        chat_layouts[group]=lane;
        return prev;
    }
    lane.shaped++;
    var runs:ChatRun[>..<]=[];
    var expanded:u8[>..<]=[];
    let code=style.flow==ChatFlow.Code;
    if code && str_contains_ci(raw,"\t") { chat_tabs(raw,expanded); }
    let s=if expanded.len>0 { expanded[..] } else { raw };
    if style.flow==ChatFlow.Prose {
        var budget=raw.len*6+16;
        var at=0;
        for ref in files {
            chat_inline(s,at,ref.start,0,arena_empty(),runs,budget);
            let mark=if ref.read { CHAT_READ_LINK } else { CHAT_GENERATED };
            runs.push(ChatRun {ref.label.start,ref.label.start+ref.label.len,CHAT_MONO|mark,ref.dest});
            at=ref.end;
        }
        chat_inline(s,at,s.len,0,arena_empty(),runs,budget);
    } else if style.flow==ChatFlow.Goal && str_starts_with(s,"Goal ") {
        runs.push(ChatRun {0,4,CHAT_GOAL,arena_empty()});
        runs.push(ChatRun {4,s.len,0,arena_empty()});
    } else if s.len>0 {
        runs.push(ChatRun {0,s.len,if code { CHAT_MONO } else { 0 },arena_empty()});
    }
    // For a long, still-growing plain paragraph retain complete visual rows.
    // Rewind two rows for a word moving to the next line or a final combining
    // mark. A closing delimiter can change earlier styles, so recheck the
    // runs above and fall back to a full shape whenever markup is involved.
    let simple=runs.len==1 && runs[0].first==0 && runs[0].end==s.len && runs[0].link.len==0 &&
        expanded.len==0 && style.grammar==Grammar.Plain && (code || runs[0].marks==0);
    let extending=same && prev.simple && simple && prev.rows>3 && prev.source.len>=1024 &&
        raw.len>prev.source.len && str_starts_with(raw,prev.source);
    let keep=if extending { prev.rows-2 } else { 0 };
    let from=if extending { prev.pieces[keep].first } else { 0 };
    var pieces:ChatPiece[>..<]=[];
    if extending {
        pieces.append(prev.pieces[..keep]);
        runs[0].end-=from;
    }
    lane.shaped_bytes+=s.len-from;
    let rows,width=chat_wrap(s[from..],style,wrap,runs,pieces);
    // The incremental shortcut above indexes one piece per retained row.
    var line=ChatLine {style:style,wrap:wrap,width:width,rows:rows+keep,revision:live_book.revision,scale:live_font_scale,simple:simple && pieces.len==rows+keep,generated:files.len>0,..};
    if extending {
        for k in keep { line.width=max(line.width,pieces[k].width); }
        for k in keep..pieces.len { pieces[k].first+=from; pieces[k].end+=from; pieces[k].row+=keep; }
        chat_pieces.free_slice(prev.pieces);
        line.source=chat_bytes.realloc_slice(prev.source,raw.len);
    } else {
        chat_release_line(lane.lines[i]);
        line.source=chat_bytes.alloc_slice(raw.len);
    }
    let start=if extending { prev.source.len } else { 0 };
    for j in start..raw.len { line.source[j]=raw[j]; }
    if expanded.len>0 { line.shown=chat_bytes.alloc_copy(expanded); }
    line.pieces=chat_pieces.alloc_copy(pieces);
    lane.lines[i]=line;
    chat_layouts[group]=lane;
    line
}

fn chat_code_slot(node:i64,group:i64,first:i64,lines:i64,ink:kgpui::Rgba,inline_part:i64= -1) {
    let idx=paint_slots.len;
    paint_slots.push(PaintSlot {node_id:node,kind:PAINT_CHAT_CODE,a:group,b:first,color:ink,text_start:inline_part,text_len:lines,..});
    let _=paint_index.insert(node,idx);
}

// One KGPUI canvas per fence, independent of token/line count. During
// scrolling issue glyph commands only for rows inside the current scissor.
fn paint_chat_code(scene:kgpui::Scene&,th:Theme,mask:kgpui::Rect,box:kgpui::Rect,slot:PaintSlot) {
    let lane=chat_layouts[slot.a];
    if slot.b+slot.text_len>lane.count { return; }
    var y=box.y;
    for i in slot.b..slot.b+slot.text_len {
        let line=lane.lines[i];
        let s=if line.shown.len>0 { line.shown } else { line.source };
        let inline_code=slot.text_start>=0;
        let height=if inline_code { box.h } else { CHAT_CODE_LEADING };
        if y>=mask.y+mask.h { break; }
        if y+line.rows*height>mask.y {
            let start=if inline_code { slot.text_start } else { 0 };
            let end=if inline_code { min(start+1,line.pieces.len) } else { line.pieces.len };
            for j in start..end {
                let p=line.pieces[j];
                let top=if inline_code { y } else { y+height*p.row };
                if top>=mask.y+mask.h { break; }
                if top+height<=mask.y { continue; }
                let x=if !inline_code { p.x } else if (p.marks&CHAT_MONO)==0 || (j>0 && line.pieces[j-1].end==p.first) { 0.0 }
                    else if (p.marks&CHAT_GENERATED)!=0 { 19.0 } else if (p.marks&CHAT_READ_LINK)!=0 { 0.0 } else { 4.0 };
                if (p.marks&CHAT_EMOJI)!=0 {
                    let symbol=s[p.first..p.end];
                    let side=min(height,chat_size(line.style,p.marks)+2);
                    let icon=kgpui::Rect {box.x+x,top+(height-side)/2,side,side};
                    // Share the bounded reaction cache, reserving its low ids.
                    let key=10000000000+(hash(symbol)%1000000000000000000) as i64;
                    paint_emoji_symbol(scene,mask,icon,key,symbol);
                    continue;
                }
                let rect=kgpui::Rect {box.x+x,top,p.width+3,height};
                let text=if (p.marks&CHAT_MISSING)!=0 { "�" } else { s[p.first..p.end] };
                scene.label(mask,rect,token_color(p.tone,th.dark,slot.color.ink),text,chat_size(line.style,p.marks),true);
                scene.commands[scene.commands.len-1].monospace=true;
            }
        }
        y+=line.rows*height;
    }
}
