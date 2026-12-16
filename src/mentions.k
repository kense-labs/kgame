namespace kgame;
import kgpui;
import gfx;
import std;
import math;

let MENTION_MENU:i64=9855;
let ACT_MENTION_ITEM:i64=1940;
let MENTION_ROW:i64=85000000;
let MENTION_LIMIT:i64=25;

// Keep the insertion range in graphemes, like Editor. The query has no
// separate input or focus. Files are identified by their worktree index.
struct MentionMenu {
    open:bool=false, owner:i64= -1, worktree:i64= -1, anchor:kgpui::Rect,
    motion:MenuMotion=MenuMotion {..}, above:bool=false,
    first:i64=0, last:i64=0, revision:i64= -1, caret:i64= -1,
    scan:i64=0, count:i64=0, cursor:i64=0, moved:bool=false, scroll:f32=0,
    files:i64[MENTION_LIMIT]=[0;MENTION_LIMIT], scores:i64[MENTION_LIMIT]=[0;MENTION_LIMIT],
}
var mention_menu=MentionMenu {..};

fn mention_valid(app:AppState&) -> bool {
    let sid=mention_menu.owner;
    sid>=0 && sid==app.composer_session && sid==model_owner(app) && app.active_editor_id==ED_COMPOSER &&
        app.active_worktree_id==mention_menu.worktree && app.index_owner==app.active_worktree_id &&
        !app.permission_menu_open && !app.model_menu_open && !composer_menu.open && !talk_input_locked() &&
        !task_review_open(app,sid)
}
fn mention_close(app:AppState&,now:i64) {
    if !mention_menu.open { return; }
    mention_menu.open=false;
    let _=menu_step(mention_menu.motion,false,now,app.reduced_motion);
}
fn mention_break(c:u8) -> bool {
    c<=32 || c=='@' || c=='"' || c==96 || c=='(' || c==')' || c==',' || c==';' || c=='<' || c=='>'
}
fn mention_range() -> i64,i64 {
    let pos=ed_composer.selection.cursor;
    let b=ed_composer.boundaries[..];
    let text=ed_composer.text[..];
    if pos<=0 || pos>=b.len || ed_composer.selection.anchor!=pos { return -1,-1; }
    var start=pos-1;
    while start>=0 && text[b[start]]!='@' {
        if mention_break(text[b[start]]) || pos-start>48 { return -1,-1; }
        start--;
    }
    if start<0 { return -1,-1; }
    let at=b[start];
    if at>0 && text[at-1]>32 && text[at-1]!='(' && text[at-1]<128 { return -1,-1; }
    if composer_in_fence() { return -1,-1; }
    var i=at;
    var code=false;
    while i>0 && text[i-1]!='\n' {
        i--;
        if text[i]==96 && (i==0 || text[i-1]!='\\') { code=!code; }
    }
    if code { return -1,-1; }
    var end=pos;
    while end+1<b.len && !mention_break(text[b[end]]) {
        if end-start>48 { return -1,-1; }
        end++;
    }
    if ed_composer.units[end]-ed_composer.units[start+1]>48 { return -1,-1; }
    return start,end;
}
fn mention_query() -> const u8[:] {
    if mention_menu.revision!=ed_composer.revision || mention_menu.last>=ed_composer.boundaries.len { return ""; }
    ed_composer.text[ed_composer.boundaries[mention_menu.first+1]..ed_composer.boundaries[mention_menu.last]]
}
// Only the top results are kept. Directory traversal appends to the shared
// file index. Newly discovered files never disturb a deliberate selection.
fn mention_collect(app:AppState&) {
    let q=mention_query();
    let limit=if q.len==0 { 10 } else { MENTION_LIMIT };
    let selected=if mention_menu.moved && mention_menu.count>0 { mention_menu.files[mention_menu.cursor] } else { -1 };
    for i in mention_menu.scan..app.index_files.len {
        if q.len==0 && mention_menu.count==limit { break; }
        let path=index_path(app,app.index_files[i]);
        let name=path_basename(path);
        var score=pick_score(q,name,path);
        if score<0 { continue; }
        if q.len>0 {
            if str_contains_ci(path,q) { score+=10; }
            if str_eq(path,app.txt(app.editor_file_path)) { score+=4; }
        }
        if mention_menu.count>=limit && score<=mention_menu.scores[limit-1] { continue; }
        var row=min(limit-1,mention_menu.count);
        while row>0 && score>mention_menu.scores[row-1] {
            mention_menu.scores[row]=mention_menu.scores[row-1];
            mention_menu.files[row]=mention_menu.files[row-1];
            row--;
        }
        mention_menu.files[row]=i;
        mention_menu.scores[row]=score;
        mention_menu.count=min(limit,mention_menu.count+1);
    }
    mention_menu.scan=app.index_files.len;
    if selected>=0 {
        for i in mention_menu.count {
            if mention_menu.files[i]==selected { mention_menu.cursor=i; break; }
        }
    }
}
fn mention_sync(app:AppState&,now:i64) -> bool {
    if !mention_valid(app) { mention_close(app,now); return true; }
    if ed_composer.composing { return false; }
    let changed=mention_menu.revision!=ed_composer.revision || mention_menu.caret!=ed_composer.selection.cursor ||
        ed_composer.selection.anchor!=ed_composer.selection.cursor;
    if changed {
        let start,end=mention_range();
        if start<0 { mention_close(app,now); return true; }
        if start!=mention_menu.first || end!=mention_menu.last || mention_menu.revision!=ed_composer.revision {
            mention_menu.first=start;
            mention_menu.last=end;
            mention_menu.scan=0;
            mention_menu.count=0;
            mention_menu.moved=false;
            mention_menu.cursor=0;
            mention_menu.scroll=0;
        }
        mention_menu.caret=ed_composer.selection.cursor;
        mention_menu.revision=ed_composer.revision;
    }
    if mention_menu.scan==app.index_files.len { return changed; }
    mention_collect(app);
    true
}
fn mention_show(app:AppState&,now:i64) -> bool {
    let sid=model_owner(app);
    if sid<0 || sid!=app.composer_session || app.active_editor_id!=ED_COMPOSER ||
        ed_composer.composing || talk_input_locked() || task_review_open(app,sid) { return false; }
    let start,end=mention_range();
    if start<0 { return false; }
    close_popovers(app);
    index_reset(app);
    let _=index_step(app);
    mention_menu.open=true;
    mention_menu.owner=sid;
    mention_menu.worktree=app.active_worktree_id;
    mention_menu.above=false;
    for message in app.messages {
        if message.session_id==sid { mention_menu.above=true; break; }
    }
    mention_menu.revision= -1;
    let _=mention_sync(app,now);
    let _=menu_step(mention_menu.motion,mention_menu.open,now,app.reduced_motion);
    mention_menu.open
}
fn mention_tick(app:AppState&,now:i64) -> bool {
    if !mention_menu.open && mention_menu.motion.value==0 && !mention_menu.motion.opened { return false; }
    var dirty=false;
    if mention_menu.open {
        if mention_valid(app) { dirty=index_step(app); }
        if mention_sync(app,now) { dirty=true; }
    }
    let old=mention_menu.motion.value;
    let moving=menu_step(mention_menu.motion,mention_menu.open,now,app.reduced_motion);
    dirty || moving || old!=mention_menu.motion.value
}
fn mention_choose(app:AppState&,row:i64,now:i64) -> bool {
    if !mention_menu.open || ed_composer.composing || row<0 || row>=mention_menu.count { return false; }
    if !mention_valid(app) { mention_close(app,now); return false; }
    // Reject a delayed press after AX replaced the draft or moved the caret.
    if mention_menu.revision!=ed_composer.revision || mention_menu.caret!=ed_composer.selection.cursor ||
       ed_composer.selection.anchor!=mention_menu.caret { let _=mention_sync(app,now); return false; }
    let file=mention_menu.files[row];
    if file<0 || file>=app.index_files.len { return false; }
    let path=index_path(app,app.index_files[file]);
    var end=mention_menu.last;
    if end+1<ed_composer.boundaries.len && ed_composer.text[ed_composer.boundaries[end]]==' ' { end++; }
    let ok=insert_file_reference(app,path,mention_menu.first,end,now);
    if ok { mention_close(app,now); }
    ok
}
fn mention_action(app:AppState&,act:i64,now:i64) -> bool {
    if act<ACT_MENTION_ITEM || act>=ACT_MENTION_ITEM+MENTION_LIMIT { return false; }
    mention_choose(app,act-ACT_MENTION_ITEM,now)
}

fn mention_bounds(app:AppState&) -> kgpui::Rect {
    let a=mention_menu.anchor;
    let above=max(0.0,a.y-16);
    let below=max(0.0,app.viewport_h-a.y-a.h-16);
    let desired:f32=min(320,8+32*max(1,mention_menu.count));
    let up=if mention_menu.above { above>=desired || above>=below } else { below<desired && above>below };
    let h=min(desired,if up { above } else { below });
    let w=min(a.w,max(0.0,app.viewport_w-16));
    let x=clamp(a.x,8.0,max(8.0,app.viewport_w-w-8));
    kgpui::Rect { x,if up { a.y-h-8 } else { a.y+a.h+8 },w,h }
}
fn mention_reveal(h:f32) {
    let height=max(0.0,h-8);
    let y:f32=mention_menu.cursor*32;
    let first=max(0.0,y+32-height);
    mention_menu.scroll=clamp(mention_menu.scroll,min(y,first),y);
    mention_menu.scroll=min(mention_menu.scroll,max(0.0,mention_menu.count*32-height));
}
fn mention_highlight(app:AppState&,row:i64) {
    if mention_menu.count==0 { return; }
    mention_menu.cursor=clamp(row,0,mention_menu.count-1);
    mention_menu.moved=true;
    mention_reveal(mention_bounds(app).h);
}
fn mention_key(app:AppState&,e:gfx::Event,now:i64) -> bool {
    let sc=e.scancode;
    if sc==gfx::scancode("Escape") { mention_close(app,now); return true; }
    let ctrl=(e.mods & gfx::MOD_CTRL)!=0 && (e.mods & (gfx::MOD_ALT | gfx::MOD_GUI | gfx::MOD_SHIFT))==0;
    let up=sc==gfx::scancode("Up") || (ctrl && (sc==gfx::scancode("P") || sc==gfx::scancode("K")));
    let down=sc==gfx::scancode("Down") || (ctrl && (sc==gfx::scancode("N") || sc==gfx::scancode("J")));
    let n=max(1,mention_menu.count);
    let row=mention_menu.cursor;
    if up || down { mention_highlight(app,(row+n+(if up { -1 } else { 1 }))%n); return true; }
    if sc==gfx::scancode("Home") || sc==gfx::scancode("End") {
        mention_highlight(app,if sc==gfx::scancode("Home") { 0 } else { n-1 });
        return true;
    }
    if sc==gfx::scancode("PageUp") || sc==gfx::scancode("PageDown") {
        mention_highlight(app,row+(if sc==gfx::scancode("PageUp") { -9 } else { 9 }));
        return true;
    }
    let enter=sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter");
    if enter || sc==gfx::scancode("Tab") {
        if (e.mods & gfx::MOD_SHIFT)!=0 {
            if enter { let _=ed_composer.insert_text("\n"); mention_close(app,now); }
        } else { let _=mention_choose(app,row,now); }
        return true;
    }
    false
}
fn mention_hit(tree:kgpui::Tree&,x:f32,y:f32) -> i64 {
    if !hit_element_bounds(tree,MENTION_MENU,x,y) { return -1; }
    let clip=element_rect(tree,MENTION_MENU);
    if y<clip.y+4 || y>=clip.y+clip.h-4 { return -1; }
    for i in mention_menu.count {
        if hit_element_bounds(tree,MENTION_ROW+mention_menu.files[i],x,y) { return i; }
    }
    -1
}
fn mention_events(app:AppState&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64) -> bool {
    if !mention_menu.open { return false; }
    let _=mention_sync(app,now);
    var at=0;
    while at<events.len && mention_menu.open {
        let e=events[at];
        at++;
        if e.kind==gfx::EVENT_FOCUS_LOST {
            let _=editor_edit_events(ED_COMPOSER,[e]);
            mention_close(app,now);
            break;
        }
        if e.kind==gfx::EVENT_MOUSE_BUTTON && e.down {
            if !hit_element_bounds(tree,MENTION_MENU,e.x,e.y) {
                mention_close(app,now);
                if e.button==gfx::MOUSE_LEFT {
                    let _=text_pointer(app,tree,ED_COMPOSER,ed_composer,tl_composer,e.x,e.y,max(1,e.clicks),(e.mods & gfx::MOD_SHIFT)!=0);
                }
            } else if e.button==gfx::MOUSE_LEFT && (e.mods & gfx::MOD_CTRL)==0 {
                let _=mention_choose(app,mention_hit(tree,e.x,e.y),now);
            }
            continue;
        }
        if e.kind==gfx::EVENT_MOUSE_MOTION {
            let row=mention_hit(tree,e.x,e.y);
            if row>=0 { mention_menu.cursor=row; mention_menu.moved=true; }
            continue;
        }
        if e.kind==gfx::EVENT_MOUSE_WHEEL && e.y!=0 {
            let height=max(0.0,mention_bounds(app).h-8);
            let limit=max(0.0,mention_menu.count*32-height);
            mention_menu.scroll=clamp(mention_menu.scroll-32*e.y,0.0,limit);
            continue;
        }
        if e.kind==gfx::EVENT_KEY && e.down && !ed_composer.composing && mention_key(app,e,now) { continue; }
        if (e.kind==gfx::EVENT_KEY && e.down) || e.kind==gfx::EVENT_TEXT {
            let first=at-1;
            if e.kind==gfx::EVENT_TEXT { while at<events.len && events[at].kind==gfx::EVENT_TEXT { at++; } }
            let _=editor_edit_events(ED_COMPOSER,events[first..at]);
            let _=mention_sync(app,now);
        }
    }
    events.len>0
}

// Use natural widths for runs so proportional and CJK glyphs remain aligned
// when just the matching part of a filename is tinted.
fn mention_label(ui:kgpui::Elements&,parent:i64,text:const u8[:],q:const u8[:],ink:kgpui::Rgba,blue:kgpui::Rgba) {
    var hit= -1;
    if q.len>0 && text.len>=q.len {
        for i in 0..text.len-q.len+1 {
            if str_contains_ci(text[i..i+q.len],q) { hit=i; break; }
        }
    }
    if hit<0 { let _=el_text(ui,parent,text,13,ink); return; }
    if hit>0 { let _=el_nowrap(ui,parent,text[..hit],13,ink); }
    let _=el_nowrap(ui,parent,text[hit..hit+q.len],13,blue);
    if hit+q.len<text.len { let _=el_text(ui,parent,text[hit+q.len..],13,ink); }
}
fn mention_row(ui:kgpui::Elements&,list:i64,app:AppState&,th:Theme,i:i64,w:f32) {
    let file=mention_menu.files[i];
    if file<0 || file>=app.index_files.len { return; }
    let path=index_path(app,app.index_files[file]);
    let label=path_basename(path);
    let hint=if label.len<path.len { path[..path.len-label.len-1] } else { "" };
    let selected=i==mention_menu.cursor;
    let blue=if th.dark { c_rgb(0x71aeff) } else { th.codex_accent };
    let focus=if th.dark { c_rgba(0xf5f5f5,0.07843) } else { th.bg_hover };
    let y:f32=i*32-mention_menu.scroll;
    var el=kgpui::div(MENTION_ROW+file).absolute().left(0).top(y).w(w).h(32)
        .flex_row().items_center().min_w(0).gap(8).px(8).rounded(6)
        .bg(if selected { focus } else { rgba(0,0,0,0) }).hover(focus).pressed(th.bg_active)
        .accessible(kgpui::Role.ListBoxOption).aria_selected(selected)
        .aria_position_in_set(i+1).aria_size_of_set(mention_menu.count);
    if mention_menu.open { el=el.on_click(ACT_MENTION_ITEM+i,false); }
    let _=ui.container(list,el,path) { u,row =>
        let _=el_icon(u,row,ICON_FILE,13,th.ink_secondary);
        let query=mention_query();
        let _=u.container(row,kgpui::div(uid()).min_w(0).flex_row().items_center().overflow_hidden()) { v,name =>
            mention_label(v,name,label,query,th.ink_primary,blue);
        };
        if hint.len>0 {
            let _=u.container(row,kgpui::div(uid()).flex_1().min_w(0).flex_row().items_center().overflow_hidden()) { v,detail =>
                mention_label(v,detail,hint,query,th.ink_muted,blue);
            };
        }
    };
}
fn build_mentions(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    if (!mention_menu.open && mention_menu.motion.value<=0.001) || !mention_valid(app) { return; }
    if mention_menu.open { let _=mention_sync(app,app.motion.now_ms); }
    let b=mention_bounds(app);
    if b.w<64 || b.h<12 { return; }
    let p=mention_menu.motion.value;
    var menu=kgpui::div(MENTION_MENU).absolute().left(b.x).top(b.y).w(b.w).h(b.h)
        .flex_col().rounded(12).bg(th.popover).border_1().border_color(th.border).opacity(p)
        .centered_scale(if app.reduced_motion { 1.0 } else { 0.98 + 0.02 * p })
        .track_pointer().accessible(kgpui::Role.ListBox);
    menu.paint_only=!mention_menu.open;
    let _=ui.container(parent,menu,"Mentions") { u,box =>
        let opacity:f32=if th.dark { 0.18 } else { 0.09 };
        let _=u.set_shadows(box,[kgpui::elevation(3,8,0,opacity),kgpui::elevation(2,5,0,opacity),kgpui::elevation(1,1,0,opacity)]);
        let w=b.w-8;
        let h=b.h-8;
        let _=u.container(box,kgpui::div(uid()).absolute().left(4).top(4).w(w).h(h).overflow_hidden()) { v,list =>
            if mention_menu.count==0 {
                let pending=app.index_next<app.index_dirs.len;
                let _=v.container(list,kgpui::div(uid()).flex_row().items_center().w_full().h(32).px(8)) { a,line =>
                    let _=el_label_grow(a,line,if pending { tr(app.zh_locale,"正在搜索…","Searching…") } else { tr(app.zh_locale,"无结果","No results") },13,th.ink_muted);
                };
            } else {
                for i in mention_menu.count {
                    let y:f32=i*32-mention_menu.scroll;
                    if y+32<=0 || y>=h { continue; }
                    mention_row(v,list,app,th,i,w);
                }
            }
        };
    };
}
