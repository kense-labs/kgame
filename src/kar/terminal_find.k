namespace kgame;
import kgpui;
import math;
import regex;
import slice_pool;
import std;

// The active field has its own editor. In particular a drawer can cover a
// file or browser find bar without sharing their text, selection or undo.
let ED_TERM_FIND:i64=22;
var ed_term_find=kgpui::Editor {..};
var tl_term_find=kgpui::TextLayout {..};
var term_find_key:i64=0;

// Byte ranges are relative to a logical PTY line, never to a wrapped
// display row. Keep the newest results if a query matches every character.
let TERM_MATCH_LIMIT:i64=20000;
struct TermHit { row:i64, start:i64, end:i64 }
var terminal_hits=slice_pool<TermHit> {..};
struct TerminalFind {
    key:i64, owner:i64, base:i64,
    open:bool=false, exact:bool=false, whole:bool=false, pattern:bool=false,
    input:bool=false, focused:bool=false, zh:bool=false,
    query:u8[:]=terminal_bytes.items[..0],
    selection:kgpui::Selection=kgpui::Selection {..},
    editor_revision:i64= -1,
    revision:i64= -1, first:i64=0,
    matches:TermHit[:]=terminal_hits.items[..0],
    index:i64= -1, limited:bool=false, invalid:bool=false, reveal:bool=false,
}
// The UI, like the other KGPUI editors, has one root owner. A stable PTY
// key survives reordering, zoom, detaching and removal of a sibling shell.
var term_finds:TerminalFind[>..<]=[];

fn terminal_find_index(key:i64) -> i64 {
    for i in term_finds.len { if term_finds[i].key==key { return i; } }
    -1
}
fn terminal_find_open(key:i64) -> bool {
    let i=terminal_find_index(key);
    i>=0 && term_finds[i].open
}
fn clear_terminal_matches(f:TerminalFind&) {
    terminal_hits.free_slice(f.matches);
    f.matches=terminal_hits.items[..0];
    f.index= -1;
    f.limited=false;
    f.invalid=false;
    f.reveal=false;
    f.revision= -1;
}
fn drop_terminal_find(app:AppState&,key:i64) {
    let i=terminal_find_index(key);
    if i<0 { return; }
    if term_find_key==key {
        term_find_key=0;
        let _=ed_term_find.load_text("");
        if app.active_editor_id==ED_TERM_FIND { app.active_editor_id=ED_NONE; }
        if app.text_drag.id==ED_TERM_FIND { app.text_drag.id=ED_NONE; }
    }
    clear_terminal_matches(term_finds[i]);
    terminal_bytes.free_slice(term_finds[i].query);
    let last=term_finds.len-1;
    if i!=last { term_finds[i]=term_finds[last]; }
    let _=term_finds.pop();
}

fn terminal_line(t:LivePty&,row:i64) -> u8[:] {
    if row==t.count { return t.cur_line[..t.used]; }
    pty_row(t,row).text
}

// Match boundaries must be valid KGPUI grapheme boundaries, including
// combining marks and emoji joiners. Both cursors only advance.
fn terminal_edge(text:const u8[:],pos:i64,at:i64&) -> bool {
    if pos==0 || pos==text.len || (text[pos]<128 && text[pos-1]<128) { return true; }
    while at<pos { at=kgpui::next_grapheme(text,at); }
    at==pos
}
fn terminal_hit_ok(text:const u8[:],a:i64,b:i64,whole:bool,left:i64&,right:i64&) -> bool {
    if a>=b { return false; }
    if whole && ((a>0 && (syntax_word(text[a-1]) || digit_byte(text[a-1]))) ||
                 (b<text.len && (syntax_word(text[b]) || digit_byte(text[b])))) { return false; }
    terminal_edge(text,a,left) && terminal_edge(text,b,right)
}

fn terminal_scan_line(f:TerminalFind&,row:i64,text:u8[:],prefix:const i64[:],re:regex::Regex&,hits:TermHit[>..<]&) {
    if text.len==0 || !kgpui::valid_utf8(text) { return; }
    var left=0;
    var right=0;
    let first=hits.len;
    if f.pattern {
        regex::each_match(re,text) { a,b =>
            if terminal_hit_ok(text,a,b,f.whole,left,right) { hits.push(TermHit {row,a,b}); }
        };
    } else {
        // KMP, with the same case folding as Find in File. A rejected
        // partial cluster must not swallow a subsequent valid match.
        let q=f.query;
        var n=0;
        for i in text.len {
            let c=fold_byte(text[i],f.exact);
            while n>0 && fold_byte(q[n],f.exact)!=c { n=prefix[n-1]; }
            if fold_byte(q[n],f.exact)==c { n++; }
            if n<q.len { continue; }
            let a=i+1-n;
            if terminal_hit_ok(text,a,i+1,f.whole,left,right) {
                hits.push(TermHit {row,a,i+1});
                n=0;
            } else { n=prefix[n-1]; }
        }
    }
    // Lines are visited newest first. Reverse each run now so we can
    // stop at the cap, then store one ordered vector for painting.
    for n in (hits.len-first)/2 {
        let tmp=hits[first+n];
        hits[first+n]=hits[hits.len-1-n];
        hits[hits.len-1-n]=tmp;
    }
}

fn terminal_capture_query(f:TerminalFind&) {
    if term_find_key!=f.key { return; }
    f.selection=ed_term_find.selection;
    if f.editor_revision==ed_term_find.revision { return; }
    f.editor_revision=ed_term_find.revision;
    if str_eq(f.query,ed_term_find.text) { return; }
    terminal_bytes.free_slice(f.query);
    f.query=terminal_bytes.alloc_copy(ed_term_find.text);
    f.revision= -1;
}

fn sync_terminal_find(t:LivePty&,f:TerminalFind&) {
    if !f.open { return; }
    terminal_capture_query(f);
    if f.revision==t.revision { return; }
    let fresh=f.revision<0;
    var anchor=TermHit { -1,0,0 };
    if !fresh && f.index>=0 {
        anchor=f.matches[f.index];
        anchor.row-=(t.first+PTY_ROWS-f.first)%PTY_ROWS;
    }
    let pending=f.reveal;
    clear_terminal_matches(f);
    f.first=t.first;
    f.revision=t.revision;
    let q=f.query;
    if q.len==0 { return; }
    if q.len>(if f.pattern { 256 } else { PTY_LINE_BYTES }) { f.invalid=true; return; }
    var prefix:i64[>..<]=[];
    var err:u8[>..]=[];
    // The throwing overload aborts the process on a partially typed regexp.
    var re=if f.pattern { regex::compile(str(if f.exact { "" } else { "(?i)" },q),err) } else { regex::nothing() };
    if err.len>0 { f.invalid=true; return; }
    if !f.pattern {
        prefix.resize(q.len,0);
        var n=0;
        for i in 1..q.len {
            let c=fold_byte(q[i],f.exact);
            while n>0 && fold_byte(q[n],f.exact)!=c { n=prefix[n-1]; }
            if fold_byte(q[n],f.exact)==c { n++; }
            prefix[i]=n;
        }
    }
    var hits:TermHit[>..<]=[];
    var row=t.count+1;
    while row>0 && hits.len<=TERM_MATCH_LIMIT {
        row--;
        terminal_scan_line(f,row,terminal_line(t,row),prefix,re,hits);
    }
    if hits.len==0 { return; }
    f.limited=hits.len>TERM_MATCH_LIMIT;
    f.matches=terminal_hits.alloc_slice(min(hits.len,TERM_MATCH_LIMIT));
    f.index=f.matches.len-1;
    for i in f.matches.len {
        let hit=hits[f.matches.len-1-i];
        f.matches[i]=hit;
        if hit.row==anchor.row && hit.start==anchor.start { f.index=i; }
    }
    // Stream updates refresh counts without following the last result.
    f.reveal=pending || fresh || (anchor.row<0 && f.focused);
}

fn bind_terminal_find(key:i64) {
    if key==term_find_key { return; }
    let old=terminal_find_index(term_find_key);
    if old>=0 {
        terminal_capture_query(term_finds[old]);
        term_finds[old].focused=false;
    }
    term_find_key=key;
    let i=terminal_find_index(key);
    if i<0 { let _=ed_term_find.load_text(""); return; }
    let _=ed_term_find.load_text(term_finds[i].query);
    let s=term_finds[i].selection;
    let _=ed_term_find.select_range(s.anchor,s.cursor);
    term_finds[i].editor_revision=ed_term_find.revision;
}

fn terminal_hit_row(t:LivePty&,hit:TermHit) -> i64 {
    let _=terminal_reflow(t);
    var visual=0;
    for i in hit.row { visual+=pty_row(t,i).wrap_count; }
    let text=terminal_line(t,hit.row);
    var at=0;
    while at<hit.start {
        let end,cells=terminal_segment(text,at,t.cols);
        if end>hit.start { break; }
        at=end;
        visual++;
    }
    visual
}
fn reveal_terminal_find(t:LivePty&,tree:kgpui::Tree&,h:kgpui::ScrollHandle,resized:bool) -> bool {
    let i=terminal_find_index(t.key);
    if i<0 || !term_finds[i].open || term_finds[i].index<0 { return false; }
    if resized && term_finds[i].focused { term_finds[i].reveal=true; }
    if !term_finds[i].reveal { return false; }
    // The content height came from the previous column count on this
    // frame. Wait for reflow before clamping a translation to its bounds.
    if t.wrap_cols!=t.cols { return true; }
    let f=term_finds[i];
    let y=terminal_hit_row(t,f.matches[f.index])*TERM_ROW_H;
    let frame=h.bounds(tree);
    let top= -h.offset(tree).y;
    let target=if y>=top && y+TERM_ROW_H<=top+frame.h { top } else { max(0.0,y-(frame.h-TERM_ROW_H)*0.5) };
    let _=h.set_offset(tree,kgpui::Point {0,-target});
    t.scroll_y=h.offset(tree).y;
    t.follow=false;
    term_finds[i].reveal=false;
    true
}
