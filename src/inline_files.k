namespace kgame;
import kgpui;
import kgpui.desktop;
import gfx;
import std;
import math;

// References are marks on exact editor splices, not a parser for @text.
// The ordinary editor still owns the full path, selection, IME and undo.
struct InlineMark {
    sid:i64, tree:i64, at:i64, length:i64, quoted:bool, born:i64, text:Span, removed:i64= -1, reply:bool=false,
}
struct InlineRun { first:i64,last:i64,mark:i64,width:f32=0 }
var inline_marks:InlineMark[>..<]=[];
var inline_runs:InlineRun[>..<]=[];
var inline_owner:i64= -1;
var inline_tree:i64= -1;
var inline_revision:i64= -1;
var inline_checked:i64= -1;
var inline_position:i64=0;
var inline_painted:i64= -1;
var inline_dark=true;
var inline_hot:i64= -1;
var inline_old:i64= -1;
var inline_since:i64= -1;
var inline_mix:f32=1;
var inline_focus:i64= -1;
var inline_at:i64= -1;
var inline_suppress:u32=0;
var inline_suppress_until:i64= -1;

fn inline_reset() {
    inline_marks.clear(); inline_runs.clear();
    inline_owner= -1; inline_tree= -1;
    inline_revision= -1; inline_checked= -1; inline_position=0; inline_painted= -1;
    inline_hot= -1; inline_old= -1; inline_mix=1;
    inline_focus= -1;
    inline_suppress=0;
}
fn inline_forget(all:bool) {
    var n=0;
    for i in inline_marks.len {
        var m=inline_marks[i];
        if m.sid<0 { continue; }
        if m.sid==inline_owner {
            if all || m.removed>=0 || m.born>inline_position { continue; }
            m.born=0;
        }
        inline_marks[n]=m;
        n++;
    }
    while inline_marks.len>n { let _=inline_marks.pop(); }
    inline_revision= -1;
    inline_checked= -1;
    inline_painted= -1;
    inline_position=0;
    inline_runs.clear();
    inline_hot= -1;
    inline_old= -1;
    inline_focus= -1;
}
fn inline_rebuild() {
    inline_runs.clear();
    inline_hot= -1;
    inline_old= -1;
    inline_focus= -1;
    inline_painted= -1;
    inline_revision=ed_composer.revision;
    inline_checked= -1;
    inline_position=ed_composer.position;
    if inline_owner<0 || ed_composer.text.len==0 { return; }
    for i in inline_marks.len {
        let m=inline_marks[i];
        if m.sid!=inline_owner || m.tree!=inline_tree || m.born>inline_position || m.removed>=0 ||
            m.at<0 || m.at+m.length>ed_composer.text.len || ed_composer.text[m.at]!=(if m.reply { '"' } else { '@' }) { continue; }
        let first=kgpui::boundary_at_or_after(ed_composer.boundaries,m.at);
        let last=kgpui::boundary_at_or_after(ed_composer.boundaries,m.at+m.length);
        if ed_composer.boundaries[first]!=m.at || ed_composer.boundaries[last]!=m.at+m.length { continue; }
        inline_runs.push(InlineRun {first,last,i,..});
    }
    sort(inline_runs) { a,b => a.first<b.first };
}
fn inline_refresh() {
    if inline_owner<0 || inline_revision==ed_composer.revision { return; }
    if inline_position>ed_composer.history.len { inline_forget(true); }
    for j in inline_marks.len {
        var m=inline_marks[j];
        if m.sid!=inline_owner || m.tree!=inline_tree { continue; }
        // A deleted reference is dormant until that exact edit is undone.
        var p=inline_position;
        while p>ed_composer.position {
            let edit=ed_composer.history[p-1];
            if m.removed==p { m.removed= -1; }
            else if m.removed<0 && p>m.born && edit.start+edit.inserted<=m.at {
                m.at+=edit.removed-edit.inserted;
            }
            p--;
        }
        while p<ed_composer.position {
            let edit=ed_composer.history[p];
            if p>=m.born && m.removed<0 {
                if edit.start+edit.removed<=m.at { m.at+=edit.inserted-edit.removed; }
                else if edit.start<m.at+m.length { m.removed=p+1; }
            }
            p++;
        }
        inline_marks[j]=m;
    }
    inline_rebuild();
}
fn inline_sync(app:AppState&) {
    inline_dark=app.dark_mode;
    if inline_focus>=0 && !inline_focused(app) { inline_focus= -1; }
    if inline_owner!=app.composer_session {
        // bind_composer syncs the old draft before loading the new one.
        // Its editor history was reset, so retain only live occurrences.
        inline_forget(false);
        inline_owner=app.composer_session;
        let si=find_session_idx(app,inline_owner);
        inline_tree=if si>=0 { app.sessions[si].worktree_id } else { -1 };
        inline_rebuild();
    } else { inline_refresh(); }
    // A replacement draft or an alternate redo branch can occupy the same
    // byte range. Only offer a link for the original, exact selected text.
    if inline_checked==inline_revision {
        if !ed_composer.composing && inline_runs.len>0 { inline_snap(); }
        return;
    }
    inline_checked=inline_revision;
    var valid=0;
    for i in inline_runs.len {
        let r=inline_runs[i];
        let m=inline_marks[r.mark];
        if app.txt(m.text)!=ed_composer.text[m.at..m.at+m.length] { continue; }
        inline_runs[valid]=r;
        valid++;
    }
    while inline_runs.len>valid { let _=inline_runs.pop(); }
    if !ed_composer.composing && inline_runs.len>0 { inline_snap(); }
}
fn remember_file_reference(app:AppState&,path:const u8[:],value:const u8[:]) {
    inline_sync(app);
    if inline_owner<0 || inline_tree!=app.active_worktree_id || ed_composer.position<=0 ||
       path.len==0 || !document_path_ok(active_worktree_dir(app),path) { return; }
    let quoted=str_contains_ci(path," ");
    let expected=if quoted { str("@\"",path,"\" ") } else { str("@",path," ") };
    let edit=ed_composer.history[ed_composer.position-1];
    if expected!=value || edit.inserted!=value.len || edit.start+value.len>ed_composer.text.len ||
       ed_composer.text[edit.start..edit.start+value.len]!=value { return; }
    for i in inline_marks.len {
        if inline_marks[i].sid==inline_owner && inline_marks[i].born>=ed_composer.position {
            inline_marks[i].sid= -1;
        }
    }
    inline_marks.push(InlineMark {inline_owner,inline_tree,edit.start,value.len-1,quoted,ed_composer.position,
        app.put_txt(value[..value.len-1]),..});
    inline_rebuild();
    tl_composer.revision= -1;
}
// Keep a reply in the draft as a literal quotation. Its compact label is
// only a presentation of those same bytes, and is never a file reference.
fn insert_reply_reference(app:AppState&,message:Span) -> bool {
    inline_sync(app);
    if inline_owner<0 || inline_tree!=app.active_worktree_id { return false; }
    let sep=if ed_composer.text.len>0 && ed_composer.text[ed_composer.text.len-1]!=' ' { " " } else { "" };
    var quote=str(sep,"\"");
    for c in trim_slice(app.txt(message)) {
        if c=='\r' || c=='\n' {
            if quote[quote.len-1]!=' ' { quote.push(' '); }
        } else { quote.push(c); }
    }
    quote.append("\" ");
    let at=ed_composer.text.len+sep.len;
    let end=max(0,ed_composer.boundaries.len-1);
    if !ed_composer.replace_range(end,end,quote) { return false; }
    inline_refresh();
    for j in inline_marks.len {
        if inline_marks[j].sid==inline_owner && inline_marks[j].born>=ed_composer.position {
            inline_marks[j].sid= -1;
        }
    }
    let label=quote[sep.len..quote.len-1];
    inline_marks.push(InlineMark {sid:inline_owner,tree:inline_tree,at:at,length:label.len,
        quoted:false,born:ed_composer.position,text:app.put_txt(label),reply:true,..});
    inline_rebuild();
    tl_composer.revision= -1;
    app.active_editor_id=ED_COMPOSER;
    app.pty_focused=false;
    true
}
fn inline_label(r:InlineRun) -> const u8[:] {
    let m=inline_marks[r.mark];
    if m.reply { return ed_composer.text[m.at..m.at+m.length]; }
    path_basename(inline_path(r))
}
fn inline_path(run:InlineRun) -> const u8[:] {
    let m=inline_marks[run.mark];
    if m.reply { return ""; }
    let offset=if m.quoted { 1 } else { 0 };
    ed_composer.text[m.at+1+offset..m.at+m.length-offset]
}
fn inline_skip(position:i64,forward:bool) -> i64 {
    for r in inline_runs {
        if position>r.first && position<r.last { return if forward { r.last } else { r.first }; }
    }
    position
}
fn inline_snap() {
    let s=ed_composer.selection;
    let a=inline_skip(s.anchor,s.anchor>=s.cursor);
    let b=inline_skip(s.cursor,s.cursor>=s.anchor);
    if a!=s.anchor || b!=s.cursor { let _=ed_composer.select_range(a,b); }
}
fn inline_key(e:gfx::Event) -> bool {
    if e.kind!=gfx::EVENT_KEY || !e.down || ed_composer.composing || (e.mods&(gfx::MOD_CTRL|gfx::MOD_GUI))!=0 { return false; }
    let left=e.scancode==gfx::scancode("Left");
    let right=e.scancode==gfx::scancode("Right");
    let back=e.scancode==gfx::scancode("Backspace");
    let del=e.scancode==gfx::scancode("Delete");
    if !left && !right && !back && !del { return false; }
    let s=ed_composer.selection;
    let shift=(e.mods&gfx::MOD_SHIFT)!=0;
    if s.anchor!=s.cursor && (!shift || back || del) { return false; }
    for r in inline_runs {
        let space=r.last+1<ed_composer.boundaries.len && ed_composer.text[ed_composer.boundaries[r.last]]==' ';
        let end=if space { r.last+1 } else { r.last };
        if (left || back) && s.cursor>r.first && s.cursor<=end {
            if back { return ed_composer.replace_range(r.first,s.cursor,""); }
            return ed_composer.select_range(if shift { s.anchor } else { r.first },r.first);
        }
        if (right || del) && s.cursor>=r.first && s.cursor<r.last {
            if del { return ed_composer.replace_range(r.first,end,""); }
            return ed_composer.select_range(if shift { s.anchor } else { end },end);
        }
    }
    false
}
fn inline_edit(events:const gfx::Event[:]) -> bool {
    if inline_owner<0 || inline_marks.len==0 { return desktop::edit_batch(ed_composer,events,false); }
    inline_refresh();
    if !ed_composer.composing { inline_snap(); }
    var changed=false;
    var i=0;
    while i<events.len {
        let e=events[i];
        let first=i;
        i++;
        if e.kind==gfx::EVENT_TEXT {
            while i<events.len && events[i].kind==gfx::EVENT_TEXT { i++; }
        }
        let position=ed_composer.position;
        let branch=position<ed_composer.history.len &&
            !(e.kind==gfx::EVENT_KEY && e.scancode==gfx::scancode("Z") && (e.mods&(gfx::MOD_CTRL|gfx::MOD_GUI))!=0);
        let handled=inline_key(e) || desktop::edit_batch(ed_composer,events[first..i],false);
        if branch && ed_composer.position>position {
            for j in inline_marks.len {
                if inline_marks[j].sid==inline_owner && inline_marks[j].born>position { inline_marks[j].sid= -1; }
            }
        }
        inline_refresh();
        changed=changed || handled;
        if e.kind==gfx::EVENT_FOCUS_LOST { break; }
    }
    changed
}

// Use the normal KGPUI layout, assigning all of a mark's width to its
// first grapheme. Its remaining edges coincide, so clicks, soft wrapping,
// selection and vertical navigation use the same visual positions.
fn inline_prepare(ed:kgpui::Editor&,faces:const kgpui::TrueTypeFace[:],size:f32,wrap:f32) -> bool {
    if inline_runs.len==0 || inline_revision!=ed.revision || ed.composing ||
        ed.direction==kgpui::Direction.Rtl || wrap<40 { return false; }
    for i in ed.boundaries.len-1 {
        let cp,_=kgpui::utf8_decode(ed.text,ed.boundaries[i]);
        if cp<128 { continue; }
        let kind=kgpui::bidi_type(cp);
        if kind==kgpui::BC_R || kind==kgpui::BC_AL || kind==kgpui::BC_AN || kind>=kgpui::BC_LRI { return false; }
    }
    kgpui::line_breaks(ed.text,ed.breaks);
    var label=kgpui::LabelLayout {..};
    for i in inline_runs.len {
        let r=inline_runs[i];
        let name=inline_label(r);
        let width=if label.layout_label(faces,name,size) { label.width } else { name.len*size*0.6 };
        inline_runs[i].width=min(wrap,size*1.143+min(size*20,width+1));
        for j in r.first+1..r.last { ed.breaks[ed.boundaries[j]]=0; }
        ed.breaks[ed.boundaries[r.first]]=1;
        ed.breaks[ed.boundaries[r.last]]=1;
    }
    true
}
fn inline_width(pos:i64,index:i64&) -> f32 {
    while index<inline_runs.len && pos>=inline_runs[index].last { index++; }
    if index>=inline_runs.len || pos<inline_runs[index].first { return -1; }
    if pos==inline_runs[index].first { inline_runs[index].width } else { 0 }
}
fn inline_line(scene:kgpui::Scene&,tl:kgpui::TextLayout&,ln:kgpui::TextLine,mask:kgpui::Rect,box:kgpui::Rect,
               size:f32,ink:kgpui::Color) {
    var at=ln.start;
    for r in inline_runs {
        if r.last<=ln.start { continue; }
        if r.first>=ln.end { break; }
        if r.first<at || r.last>ln.end { continue; }
        let a=tl.line_x(ln,at);
        let x=tl.line_x(ln,r.first);
        if r.first>at {
            scene.label(mask,kgpui::Rect {box.x+a,box.y,x-a+2,box.h},ink,
                ed_composer.text[ed_composer.boundaries[at]..ed_composer.boundaries[r.first]],size,true);
        }
        let blue=if inline_dark { c_rgb(0x71aeff) } else { c_rgb(0x1267cc) };
        let hover=if r.mark==inline_hot { inline_mix } else if r.mark==inline_old { 1.0-inline_mix } else { 0.0 };
        if hover>0 {
            scene.draw(mask,kgpui::Rect {box.x+x-2,box.y+1,r.width+4,box.h-2},blue.ink,kgpui::Paint.Fill {4});
            scene.commands[scene.commands.len-1].opacity=0.12*hover;
        }
        if r.mark==inline_focus {
            scene.draw(mask,kgpui::Rect {box.x+x-1,box.y+0.5,r.width+2,box.h-1},
                blue.ink,kgpui::Paint.Stroke {4,1});
        }
        let path=inline_path(r);
        let icon=if picture_path(path) { c_rgb(0x9a88ec) } else if grammar_for(path)==Grammar.Json { c_rgb(0xe3a14b) } else { blue };
        let reply=inline_marks[r.mark].reply;
        let side=if reply { size } else { size*0.857 };
        paint_icon(scene,mask,kgpui::Rect {box.x+x,box.y+(box.h-side)/2,side,side},if reply { ICON_SIDE_CHAT } else { ICON_FILE },icon);
        let gap=size*1.143;
        scene.label(mask,kgpui::Rect {box.x+x+gap,box.y,max(1.0,r.width-gap),box.h},blue.ink,inline_label(r),size,true,true);
        at=r.last;
    }
    if at<ln.end {
        let x=tl.line_x(ln,at);
        scene.label(mask,kgpui::Rect {box.x+x,box.y,max(box.w-x,ln.width-x+3),box.h},ink,
            ed_composer.text[ed_composer.boundaries[at]..ed_composer.boundaries[ln.end]],size,true);
    }
}
fn inline_hit(app:AppState&,tree:kgpui::Tree&,x:f32,y:f32) -> i64 {
    if inline_painted!=ed_composer.revision || inline_runs.len==0 || ed_composer.composing ||
       !app.window_focused || inline_owner!=app.composer_session || inline_tree!=app.active_worktree_id ||
       model_owner(app)!=inline_owner || talk_input_locked() || app.model_menu_open || app.permission_menu_open ||
       composer_menu.open || mention_menu.open || app.file_view.open || app.remove_target>=0 { return -1; }
    let id=9200+ED_COMPOSER;
    if tree.hit_target(kgpui::Point {x,y})!=id { return -1; }
    let bounds=element_rect(tree,id);
    let box=editor_inset(ED_COMPOSER,bounds,tl_composer.height);
    if !kgpui::inside(box,x,y) || tl_composer.height<=0 { return -1; }
    let row=((y-box.y+composer_scroll.y)/tl_composer.height) as! i64;
    if row<0 || row>=tl_composer.lines.len { return -1; }
    let line=tl_composer.lines[row];
    for i in inline_runs.len {
        let r=inline_runs[i];
        if inline_marks[r.mark].reply || r.first<line.start || r.last>line.end { continue; }
        let start=box.x+tl_composer.line_x(line,r.first);
        if x>=start && x<start+r.width { return i; }
    }
    -1
}
fn inline_hover(app:AppState&,tree:kgpui::Tree&,x:f32,y:f32,now:i64) -> bool {
    if inline_focus>=0 && !inline_focused(app) { inline_focus= -1; return true; }
    if inline_runs.len==0 && inline_hot<0 { return false; }
    let i=inline_hit(app,tree,x,y);
    let next=if i>=0 { inline_runs[i].mark } else { -1 };
    let changed=next!=inline_hot;
    if changed { inline_old=inline_hot; inline_hot=next; inline_since=now; }
    let before=inline_mix;
    inline_mix=if app.reduced_motion { 1.0 } else { clamp((now-inline_since)/100.0,0.0,1.0) };
    return changed || before!=inline_mix || inline_mix<1.0;
}
fn inline_pointer(app:AppState&,tree:kgpui::Tree&,x:f32,y:f32,now:i64) -> bool {
    let index=inline_hit(app,tree,x,y);
    if index<0 { return false; }
    return inline_open(app,inline_runs[index],now);
}
fn inline_open(app:AppState&,r:InlineRun,now:i64) -> bool {
    inline_focus= -1;
    if inline_marks[r.mark].reply { return false; }
    let path=str(inline_path(r));
    if !document_path_ok(active_worktree_dir(app),path) {
        show_toast(app,tr(app.zh_locale,"文件不在当前工作树中或已经移除。","File is no longer available in this worktree."),true,now);
        return true;
    }
    app.text_drag.id=ED_NONE;
    open_document(app,path,1,1,now,true)
}

fn inline_active(app:AppState&) -> bool {
    inline_runs.len>0 && inline_owner>=0 && inline_owner==app.composer_session &&
        inline_tree==app.active_worktree_id && app.active_editor_id==ED_COMPOSER && app.window_focused &&
        inline_painted==ed_composer.revision && !ed_composer.composing && !app.pty_focused &&
        !app.model_menu_open && !app.permission_menu_open && !app.file_view.open && !composer_menu.open &&
        !mention_menu.open && app.remove_target<0 && app.review.options<0 &&
        !talk_input_locked() && model_owner(app)==inline_owner && !task_review_open(app,inline_owner)
}
fn inline_focused(app:AppState&) -> bool {
    inline_focus>=0 && inline_active(app) && ed_composer.selection.anchor==inline_at &&
        ed_composer.selection.cursor==inline_at
}
fn inline_adjacent(at:i64) -> i64 {
    for r in inline_runs {
        if !inline_marks[r.mark].reply && (at==r.first || at==r.last) { return r.mark; }
    }
    for r in inline_runs {
        if !inline_marks[r.mark].reply && at==r.last+1 && ed_composer.text[ed_composer.boundaries[r.last]]==' ' { return r.mark; }
    }
    -1
}
// Keep handled keys out of the desktop host's generic focus traversal.
// The composer still receives the original event in inline_event.
fn inline_route(app:AppState&,e:gfx::Event) -> bool {
    if e.kind!=gfx::EVENT_KEY || inline_runs.len==0 ||
       (e.mods&(gfx::MOD_GUI|gfx::MOD_CTRL|gfx::MOD_ALT|gfx::MOD_SHIFT))!=0 { return false; }
    let key=e.scancode;
    if key==gfx::scancode("Tab") {
        return inline_active(app) && ed_composer.selection.anchor==ed_composer.selection.cursor &&
               inline_adjacent(ed_composer.selection.cursor)>=0;
    }
    inline_focused(app) && (key==gfx::scancode("Return") || key==gfx::scancode("KP Enter") ||
        key==gfx::scancode("Space") || key==gfx::scancode("Escape") ||
        key==gfx::scancode("Backspace") || key==gfx::scancode("Delete") ||
        key==gfx::scancode("Left") || key==gfx::scancode("Right"))
}
// Tab is an explicit link focus action, only when next to a reference.
// Plain Return and Space retain their normal editing and submission rules.
fn inline_event(app:AppState&,e:gfx::Event,clean:bool,now:i64) -> bool {
    if e.kind==gfx::EVENT_TEXT && inline_suppress!=0 {
        let swallow=now<=inline_suppress_until && (e.codepoint==inline_suppress ||
            (inline_suppress==13 && e.codepoint==10));
        inline_suppress=0;
        if swallow { return true; }
    }
    if e.kind==gfx::EVENT_MOUSE_BUTTON && e.down || e.kind==gfx::EVENT_FOCUS_LOST ||
       e.kind==gfx::EVENT_TEXT || !clean {
        inline_focus= -1;
        inline_suppress=0;
        return false;
    }
    if e.kind!=gfx::EVENT_KEY || !e.down { return false; }
    inline_suppress=0;
    let key=e.scancode;
    let tab=key==gfx::scancode("Tab");
    if !tab && inline_focus<0 { return false; }
    if !inline_active(app) || (e.mods&(gfx::MOD_GUI|gfx::MOD_CTRL|gfx::MOD_ALT|gfx::MOD_SHIFT))!=0 ||
       ed_composer.selection.cursor!=ed_composer.selection.anchor {
        inline_focus= -1;
        return false;
    }
    let at=ed_composer.selection.cursor;
    if inline_focus<0 && tab {
        inline_focus=inline_adjacent(at);
        if inline_focus<0 { return false; }
        inline_at=at;
        inline_suppress=9;
        inline_suppress_until=now+100;
        return true;
    }
    if !inline_focused(app) { inline_focus= -1; return false; }
    if e.repeat && (tab || key==gfx::scancode("Return") || key==gfx::scancode("KP Enter")) { return true; }
    let target=inline_focus;
    inline_focus= -1;
    for r in inline_runs {
        if r.mark!=target { continue; }
        if tab || key==gfx::scancode("Escape") { return true; }
        if key==gfx::scancode("Return") || key==gfx::scancode("KP Enter") || key==gfx::scancode("Space") {
            inline_suppress=if key==gfx::scancode("Space") { 32 } else { 13 };
            inline_suppress_until=now+100;
            return inline_open(app,r,now);
        }
        if key==gfx::scancode("Left") || key==gfx::scancode("Right") {
            let dest=if key==gfx::scancode("Left") { r.first } else { r.last };
            return ed_composer.select_range(dest,dest);
        }
        if key==gfx::scancode("Backspace") || key==gfx::scancode("Delete") {
            let has_space=r.last+1<ed_composer.boundaries.len && ed_composer.text[ed_composer.boundaries[r.last]]==' ';
            return ed_composer.replace_range(r.first,if has_space { r.last+1 } else { r.last },"");
        }
        return false;
    }
    false
}
