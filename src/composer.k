namespace kgame;
import kgpui;
import kgpui.desktop;
import gfx;
import math;
import std;

// The editable buffer and its layout are bound to one chat at a time.
struct ComposerScroll {
    y:f32=0, height:f32=0, total:f32=0,
    revision:i64= -1, cursor:i64= -1, caret_y:f32= -1,
    show_until:i64=0,
}
var composer_scroll=ComposerScroll {..};
var composer_ime_lines:i64=0;

fn reset_composer_scroll() {
    composer_scroll=ComposerScroll {..};
    composer_ime_lines=0;
}
fn composer_scroll_y(ed:kgpui::Editor&,tl:kgpui::TextLayout&,box:kgpui::Rect,caret:kgpui::Rect) -> f32 {
    let total=tl.height*tl.lines.len;
    var y=composer_scroll.y;
    // Preserve a manual scroll if the caret has not moved. A click inside
    // the visible range should never move the clicked line to another row.
    if ed.revision!=composer_scroll.revision || ed.selection.cursor!=composer_scroll.cursor ||
        composer_scroll.caret_y!=caret.y || box.h<composer_scroll.height {
        if caret.y<y { y=caret.y; }
        if caret.y+tl.height>y+box.h { y=caret.y+tl.height-box.h; }
    }
    composer_scroll.height=box.h;
    composer_scroll.total=total;
    composer_scroll.cursor=ed.selection.cursor;
    composer_scroll.revision=ed.revision;
    composer_scroll.caret_y=caret.y;
    composer_scroll.y=clamp(y,0.0,max(0.0,total-box.h));
    composer_scroll.y
}
fn scroll_composer(delta:f32,now:i64) -> bool {
    let limit=max(0.0,composer_scroll.total-composer_scroll.height);
    let y=clamp(composer_scroll.y+delta,0.0,limit);
    if y==composer_scroll.y { return false; }
    composer_scroll.y=y;
    composer_scroll.show_until=now+770;
    true
}
fn scroll_composer_selection(app:AppState&,tree:kgpui::Tree&,now:i64) -> bool {
    let d=app.text_drag;
    if d.id!=ED_COMPOSER || now<d.next_scroll { return false; }
    let r=element_rect(tree,9200+ED_COMPOSER);
    if d.revision!=ed_composer.revision || app.active_editor_id!=ED_COMPOSER || ed_composer.composing || r.h<=0 {
        app.text_drag.id=ED_NONE;
        return false;
    }
    let delta=d.y-clamp(d.y,r.y,r.y+r.h);
    if delta==0 { return false; }
    app.text_drag.next_scroll=now+30;
    let step=clamp(abs(delta)*0.7,12.0,72.0);
    if !scroll_composer(if delta>0 { step } else { -step },now) { return false; }
    let _=drag_text(app,tree,d.x,d.y);
    true
}
fn paint_composer_scroll(scene:kgpui::Scene&,box:kgpui::Rect,mask:kgpui::Rect,th:Theme,now:i64) {
    let s=composer_scroll;
    if s.total<=s.height || s.height<20 || now>=s.show_until { return; }
    let h=max(16.0,s.height*s.height/s.total);
    let dy=(s.height-h)*s.y/(s.total-s.height);
    let clip=kgpui::intersection(mask,box);
    if clip.h<=0 || clip.w<=0 { return; }
    scene.draw(clip,kgpui::Rect {box.x+box.w-3.0,box.y+1.0+dy,3,h},th.ink_muted.ink,kgpui::Paint.Fill {1.5});
    scene.commands[scene.commands.len-1].opacity=0.5*clamp(((s.show_until-now) as f32)/150.0,0.0,1.0);
}

let ACT_CHAT_SETTINGS:i64=1850;
let ACT_MOD_SUBMIT:i64=1851;
let COMPOSER_BOX:i64=73000000;
let COMPOSER_PLUS:i64=73000100;
let COMPOSER_MIC:i64=73000200;
let COMPOSER_VOICE:i64=73000300;

// Preserve software-wrapped lines when switching to the multiline layout.
fn composer_lines() -> i64 {
    if ed_composer.composing && composer_ime_lines>0 { return composer_ime_lines; }
    if ed_composer.text.len==0 { return 1; }
    if tl_composer.revision==ed_composer.revision && tl_composer.lines.len>0 { return tl_composer.lines.len; }
    var lines=1;
    for c in ed_composer.text { if c=='\n' { lines++; } }
    lines
}

// A fence takes precedence over plain Return. Keep Cmd+Return available
// when the user intentionally wants to submit an unfinished snippet.
fn composer_in_fence() -> bool {
    if ed_composer.boundaries.len==0 { return false; }
    let end=ed_composer.boundaries[ed_composer.selection.cursor];
    var start=0;
    var open=false;
    for i in 0..end+1 {
        if i<end && ed_composer.text[i]!='\n' { continue; }
        let line=trim_slice(ed_composer.text[start..i]);
        if line.len>=3 && line[0]==96 && line[1]==96 && line[2]==96 { open=!open; }
        start=i+1;
    }
    open
}

// PREEDIT uses an index into the IME payload. Flush the preceding text
// before applying that mark, including commit + next syllable in one frame.
fn dispatch_input(app:AppState&,host:desktop::Host&,tree:kgpui::Tree&,events:const gfx::Event[:],
                  marks:const desktop::Mark[:],bytes:const u8[:],click:bool,now:i64) -> bool {
    if marks.len==0 { return handle_shortcuts_and_events(app,host,tree,events,click,now); }
    var dirty=false;
    var first=0;
    for i in events.len {
        let e=events[i];
        if e.kind!=desktop::PREEDIT { continue; }
        let index=e.codepoint as i64;
        if index>=marks.len { continue; }
        if i>first && handle_shortcuts_and_events(app,host,tree,events[first..i],click,now) { dirty=true; }
        first=i+1;
        let id=app.active_editor_id;
        if terminal_keyboard_focus(app) {
            let mark=marks[index];
            if mark.start<0 || mark.end<mark.start || mark.end>bytes.len { continue; }
            // The shell receives only committed EVENT_TEXT, never the
            // provisional syllables or the key used to accept a candidate.
            terminal_mark(active_terminal_key(app),bytes[mark.start..mark.end]);
            dirty=true;
        } else if app.file_view.open || talk.settings || (id==ED_COMPOSER && talk_input_locked()) || app.permission_menu_open || app.flow.menu!=0 || id<=0 || (id==ED_CODE && app.review_doc>=0) { continue; }
        else if id==ED_STUDIO && !tree_field_visible(app,id) { continue; }
        else if editor_apply_mark(id,marks[index],bytes) {
            if id==ED_CODE && !ed_code.composing { code_changed(app); }
            dirty=true;
        }
        // Do not submit a return that just completed composition.
        if first<events.len && events[first].kind==gfx::EVENT_KEY && events[first].down &&
            (events[first].scancode==gfx::scancode("Return") || events[first].scancode==gfx::scancode("KP Enter")) { first++; }
    }
    if first<events.len && handle_shortcuts_and_events(app,host,tree,events[first..],click,now) { dirty=true; }
    dirty
}
