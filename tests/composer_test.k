import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kwrok from "..";

// Pure in-memory input tests. No native host, system input or live model.
fn check(ok:bool,message:const u8[:]) {
    if !ok { abort(message); }
}
fn key(name:const u8[:],mods:i32=0,repeat:bool=false) -> gfx::Event {
    let code=gfx::scancode(name);
    check(code>0,"unknown test key");
    gfx::Event {kind:gfx::EVENT_KEY,scancode:code as i32,mods:mods,repeat:repeat,down:true,..}
}
fn text(cp:u32) -> gfx::Event { gfx::Event {kind:gfx::EVENT_TEXT,codepoint:cp,..} }
fn click(x:f32,y:f32,count:i32=1,mods:i32=0) -> gfx::Event {
    gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,mods:mods,down:true,button:gfx::MOUSE_LEFT,clicks:count,x:x,y:y,..}
}
fn dispatch(app:kwrok::AppState&,host:desktop::Host&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64=10) -> bool {
    kwrok::dispatch_input(app,host,tree,events,[],"",false,now)
}
fn setup(app:kwrok::AppState&) {
    kwrok::init_editors();
    app.viewport_w=980;
    app.viewport_h=640;
    app.active_worktree_id=7;
    app.worktrees.push(kwrok::WorktreeInfo {id:7,project_id:6,..});
    for i in 0..2 {
        app.sessions.push(kwrok::SessionInfo {id:10+i,worktree_id:7,provider:kwrok::ProviderKind.OpenAI,
            model:app.put_txt("unconfigured"),..});
    }
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Local",kwrok::ProviderKind.OpenAI,10,-1);
    app.active_editor_id=kwrok::ED_COMPOSER;
}
fn mount(tree:kgpui::Tree&,host:desktop::Host&,width:f32,height:f32) -> kgpui::Rect {
    var ui=kgpui::Elements { .. };
    let _=ui.child(-1,kgpui::div(9200+kwrok::ED_COMPOSER).size_full());
    let frame=kgpui::Rect {52,80,width,height};
    check(ui.mount_elements(tree,host.state,frame),"mount composer");
    kwrok::editor_inset(kwrok::ED_COMPOSER,frame,24)
}
fn draw(scene:kgpui::Scene&,box:kgpui::Rect) {
    scene.reset();
    let ink=kwrok::c_rgb(0xeeeeee).ink;
    // No fonts gives a deterministic 9 px advance per grapheme.
    kwrok::paint_one_editor(kwrok::ed_composer,kwrok::tl_composer,[],scene,box,box,
        15,24,ink,ink,ink,"",true,true,kwrok::ED_COMPOSER);
}
fn check_scroll() {
    var app=kwrok::AppState { .. };
    setup(app);
    var host=desktop::Host { .. };
    var tree=kgpui::Tree { .. };
    var scene=kgpui::Scene { .. };
    let box=mount(tree,host,200,98);
    let body="00 abc\n01 abc\n02 abc\n03 abc\n04 abc\n05 abc\n06 abc\n07 abc\n08 abc\n09 abc\n10 abc\n11 abc";
    kwrok::editor_set(kwrok::ED_COMPOSER,body);
    check(kwrok::composer_lines()==12,"hard breaks before first layout");
    draw(scene,box);
    let limit=12*24-box.h;
    check(kwrok::composer_scroll.y==limit && kwrok::composer_scroll.total==288 &&
        kwrok::composer_ime_rect.y==box.y+box.h-23 && kwrok::composer_ime_rect.x==box.x+54,
        "end of long draft not visible");
    let wheel=gfx::Event {kind:gfx::EVENT_MOUSE_WHEEL,y:1.5,..};
    host.pointer=desktop::Pointer {box.x-20,box.y};
    let _=dispatch(app,host,tree,[wheel]);
    check(kwrok::composer_scroll.y==limit,"wheel outside moved editor");
    host.pointer=desktop::Pointer {box.x+10,box.y+10};
    check(dispatch(app,host,tree,[wheel],20) && kwrok::composer_scroll.y==limit-48,"wheel delta or sign");
    draw(scene,box);
    check(kwrok::composer_scroll.y==limit-48 && kwrok::composer_ime_rect.h==0,
        "repaint lost manual scroll or stale caret target");
    let frame=kwrok::element_rect(tree,9200+kwrok::ED_COMPOSER);
    scene.reset();
    let th=kwrok::active_theme(true);
    kwrok::paint_composer_scroll(scene,frame,frame,th,20);
    check(scene.commands.len==1 && scene.commands[0].rect.h>=16 && scene.commands[0].opacity==0.5,
        "scroll indicator missing");
    kwrok::paint_composer_scroll(scene,frame,frame,th,715);
    check(scene.commands.len==2 && scene.commands[1].opacity==0.25,"indicator fade");
    kwrok::paint_composer_scroll(scene,frame,frame,th,790);
    check(scene.commands.len==2,"expired scroll indicator visible");
    check(kwrok::scroll_composer(-999,25) && !kwrok::scroll_composer(-10,25) && kwrok::composer_scroll.y==0,
        "top scroll clamp");
    check(kwrok::scroll_composer(96,30),"scroll to middle");
    draw(scene,box);
    let x=box.x+36;
    let y=box.y+36;
    let up=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:false,button:gfx::MOUSE_LEFT,x:x,y:y,..};
    check(dispatch(app,host,tree,[click(x,y),up]) && kwrok::ed_composer.selection.cursor==39,"scrolled hit index");
    draw(scene,box);
    check(kwrok::composer_scroll.y==96 && kwrok::composer_ime_rect.y==box.y+25 &&
        kwrok::composer_ime_rect.x==x,"click moved the same visible row");
    check(dispatch(app,host,tree,[click(x,y,2),up]) &&
        kwrok::ed_composer.selection==(kgpui::Selection {38,41}),"double click word");
    check(dispatch(app,host,tree,[click(x,y,3),up]) &&
        kwrok::ed_composer.selection==(kgpui::Selection {35,42}),"triple click logical line");
    check(dispatch(app,host,tree,[click(x,y),up,click(x,y+24,1,gfx::MOD_SHIFT),up]) &&
        kwrok::ed_composer.selection==(kgpui::Selection {39,46}),"shift click moved anchor");
    check(dispatch(app,host,tree,[click(x,y)]) && app.text_drag.id==kwrok::ED_COMPOSER,"arm drag");
    let drag=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:x,y:frame.y+frame.h+30,..};
    check(dispatch(app,host,tree,[drag]) && kwrok::ed_composer.selection.anchor==39,"start drag below frame");
    let old=kwrok::ed_composer.selection.cursor;
    check(old==53,"bottom padding hit the hidden next line");
    check(kwrok::scroll_selection(app,tree,100) && kwrok::composer_scroll.y>96,"drag did not scroll");
    check(kwrok::ed_composer.selection.cursor>old,"autoscroll did not extend selection");
    check(!kwrok::scroll_selection(app,tree,110),"drag autoscroll cadence");
    let back=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:x,y:frame.y-100,..};
    check(dispatch(app,host,tree,[back]) && kwrok::scroll_selection(app,tree,140) &&
        kwrok::ed_composer.selection.anchor==39 && kwrok::ed_composer.selection.cursor<39,
        "reversing drag lost selection anchor");
    let _=dispatch(app,host,tree,[up]);
    check(app.text_drag.id==kwrok::ED_NONE && !kwrok::scroll_selection(app,tree,200),"released drag kept scrolling");
    check(dispatch(app,host,tree,[key("End")]),"move to end");
    draw(scene,box);
    check(kwrok::composer_scroll.y==limit && kwrok::composer_ime_rect.h>0,"End did not reveal caret");
    let smaller=mount(tree,host,200,52);
    draw(scene,smaller);
    check(kwrok::composer_scroll.y==288-smaller.h && kwrok::composer_ime_rect.y==smaller.y+smaller.h-23,
        "resize stranded the caret");
    check(dispatch(app,host,tree,[key("Home")]),"move to first line");
    draw(scene,smaller);
    check(kwrok::composer_scroll.y==0 && kwrok::composer_ime_rect.y==smaller.y+1,"Home did not reveal caret");
    check(dispatch(app,host,tree,[click(smaller.x+9,smaller.y+8),drag]),"arm second drag");
    check(kwrok::ed_composer.insert_text("x") && !kwrok::scroll_selection(app,tree,260) &&
        app.text_drag.id==kwrok::ED_NONE,"stale drag survived document revision");
    kwrok::out_line("PASS long draft scrolling, caret geometry, hit testing, selection, reversal and drag cancellation");
}
fn check_wrap_and_drafts() {
    var app=kwrok::AppState { .. };
    setup(app);
    var host=desktop::Host { .. };
    var tree=kgpui::Tree { .. };
    var scene=kgpui::Scene { .. };
    let box=mount(tree,host,53,50);
    let value="ab👩‍💻deFGHIJklmno";
    kwrok::editor_set(kwrok::ED_COMPOSER,value);
    draw(scene,box);
    check(kwrok::composer_lines()>=3 && kwrok::ed_composer.boundaries.len==16 &&
        kwrok::composer_scroll.y>0,"wrapped grapheme accounting");
    let before=kwrok::ed_composer.selection;
    check(dispatch(app,host,tree,[key("Up",gfx::MOD_SHIFT)]) &&
        kwrok::ed_composer.selection.cursor<before.cursor &&
        kwrok::ed_composer.selection.anchor==before.anchor,"visual selection on soft wrap");
    let range=kwrok::ed_composer.selection;
    kwrok::bind_composer(app,11);
    check(kwrok::composer_scroll.y==0 && kwrok::composer_scroll.total==0 && kwrok::ed_composer.text.len==0,
        "new chat inherited scrolling or text");
    kwrok::editor_set(kwrok::ED_COMPOSER,"second draft");
    kwrok::bind_composer(app,10);
    check(kwrok::str_eq(kwrok::ed_composer.text,value) && kwrok::ed_composer.selection==range,
        "returning to draft lost text or selection");
    let wide=mount(tree,host,300,98);
    draw(scene,wide);
    check(kwrok::composer_lines()==1 && kwrok::composer_scroll.y==0 && !kwrok::scroll_composer(99,90),
        "wider field retained obsolete soft breaks");
    check(kwrok::point_in_editor(app,tree,wide.x+27,wide.y+10,1,false) &&
        kwrok::ed_composer.selection.cursor==3 && kwrok::ed_composer.boundaries[3]==13,"click split a ZWJ grapheme");
    kwrok::out_line("PASS soft wrap, Unicode hit testing, visual arrows and isolated drafts");
}
fn check_keys_and_ime() {
    var app=kwrok::AppState { .. };
    setup(app);
    var host=desktop::Host { .. };
    var tree=kgpui::Tree { .. };
    let _=mount(tree,host,300,98);
    // Review mode consumes the actual send action without launching a job.
    check(kwrok::handle_action(app,kwrok::ACT_MULTITASK,1),"enable review");
    let enter=key("Return");
    let shift=key("Return",gfx::MOD_SHIFT);
    let submit=key("Return",gfx::MOD_GUI);
    check(dispatch(app,host,tree,[text(65),shift,text(66),enter]) && app.task_preview.count==2 &&
        kwrok::str_eq(kwrok::ed_composer.text,"A\nB"),"plain submit or Shift+Return order");
    check(kwrok::handle_action(app,kwrok::ACT_TASK_EDIT,20),"return from review");
    app.submit_with_mod=true;
    check(dispatch(app,host,tree,[enter,text(67)]) && kwrok::str_eq(kwrok::ed_composer.text,"A\nB\nC") &&
        app.task_preview.owner<0,"modified-submit preference");
    check(dispatch(app,host,tree,[submit]) && app.task_preview.count==3,"Command+Return did not submit");
    let _=kwrok::handle_action(app,kwrok::ACT_TASK_EDIT,30);
    app.submit_with_mod=false;
    let fence="\x60\x60\x60";
    kwrok::editor_set(kwrok::ED_COMPOSER,str("snippet\n",fence,"k\nlet x=1;"));
    check(kwrok::composer_in_fence() && dispatch(app,host,tree,[enter]) &&
        kwrok::ed_composer.text[kwrok::ed_composer.text.len-1]=='\n' && app.task_preview.owner<0,
        "Return submitted an open code block");
    check(kwrok::ed_composer.insert_text(fence) && !kwrok::composer_in_fence(),"fence did not close");
    let _=dispatch(app,host,tree,[key("Return",0,true)]);
    check(app.task_preview.owner<0,"held Return submitted a second time");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    let pre=gfx::Event {kind:desktop::PREEDIT,codepoint:0,..};
    let change=gfx::Event {kind:desktop::PREEDIT,codepoint:1,..};
    let marks=[desktop::Mark {0,0,5,5,0},desktop::Mark {1,5,8,3,0}];
    check(kwrok::dispatch_input(app,host,tree,[pre,text(0x4e2d),change],marks,"zhongwen",false,60) &&
        kwrok::str_eq(kwrok::ed_composer.text,"中") && kwrok::ed_composer.composing &&
        kwrok::str_eq(kwrok::ed_composer.preedit,"wen"),"same-frame IME commit and next syllable");
    let _=dispatch(app,host,tree,[text(0x6587),enter]);
    check(kwrok::str_eq(kwrok::ed_composer.text,"中文") && !kwrok::ed_composer.composing &&
        app.task_preview.owner<0,"IME selection Return submitted the draft");
    check(kwrok::dispatch_input(app,host,tree,[pre,enter],[desktop::Mark {0,0,2,2,0}],"ma",false,70) &&
        kwrok::ed_composer.composing && app.task_preview.owner<0,"marked Return leaked");
    check(dispatch(app,host,tree,[gfx::Event {kind:gfx::EVENT_FOCUS_LOST,..}]) &&
        !kwrok::ed_composer.composing && kwrok::str_eq(kwrok::ed_composer.text,"中文"),"blur lost committed text");
    check(app.streams.len==0 && app.messages.len==0 && app.sessions.len==2,"editing launched a job");
    kwrok::out_line("PASS Return modes, code fences, repeat suppression and ordered IME composition");
}
fn check_card() {
    var app=kwrok::AppState { .. };
    setup(app);
    var long:u8[>..]=[];
    for i in 0..35 { long.append("a line\n"); }
    app.viewport_h=900;
    kwrok::editor_set(kwrok::ED_COMPOSER,long);
    let tall=kwrok::composer_height_target(app);
    check(tall>400 && tall<=420 && app.sessions[0].composer_card,"new chat lost expanded height cap");
    app.viewport_h=480;
    let short=kwrok::composer_height_target(app);
    check(short>200 && short<=app.viewport_h*0.75,"short pane height cap");
    app.viewport_h=900;
    app.messages.push(kwrok::ChatMsg {id:90,session_id:10,kind:kwrok::MsgKind.SystemNote,..});
    check(kwrok::composer_height_target(app)==200,"follow-up height cap");
    kwrok::editor_set(kwrok::ED_COMPOSER,"remaining text");
    let _=kwrok::composer_height_target(app);
    check(app.sessions[0].composer_card,"editing down to one line collapsed an active card");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    let _=kwrok::composer_height_target(app);
    check(!app.sessions[0].composer_card,"empty follow-up did not collapse");
    var host=desktop::Host { .. };
    var tree=kgpui::Tree { .. };
    var scene=kgpui::Scene { .. };
    let box=mount(tree,host,80,98);
    kwrok::editor_set(kwrok::ED_COMPOSER,"abcdefghijklmnopqrstuvwxyz");
    draw(scene,box);
    check(kwrok::composer_height_target(app)>46 && app.sessions[0].composer_card,"soft wrapping did not expand card");
    kwrok::out_line("PASS expanded height limits and follow-up card lifecycle");
}
fn check_locked_input() {
    var app=kwrok::AppState { .. };
    setup(app);
    var host=desktop::Host { .. };
    var tree=kgpui::Tree { .. };
    let _=mount(tree,host,300,98);
    check(kwrok::handle_action(app,kwrok::ACT_MULTITASK,1),"enable offline send review");
    kwrok::editor_set(kwrok::ED_COMPOSER,"unsent draft");
    let revision=kwrok::ed_composer.revision;
    let keys=[key("Return"),key("Return",gfx::MOD_GUI),key("Return",gfx::MOD_SHIFT),text(65)];
    let pre=gfx::Event {kind:desktop::PREEDIT,codepoint:0,..};
    let marks=[desktop::Mark {0,0,3,3,0}];
    // Populate only the UI's lock states. Never start a microphone, a
    // speech service, a provider, or any other native resource.
    for phase in [kwrok::SPEECH_PENDING,kwrok::SPEECH_LISTENING,kwrok::SPEECH_FINISHING,0] {
        kwrok::talk=kwrok::TalkState {owner:10,worktree:7,phase:phase,..};
        if phase==0 {
            kwrok::talk.call=true;
            kwrok::talk.joined=true;
            kwrok::talk.waiting=200;
        }
        check(kwrok::talk_input_locked(),"input guard fixture not locked");
        for e in keys { let _=dispatch(app,host,tree,[e]); }
        let _=kwrok::dispatch_input(app,host,tree,[pre],marks,"abc",false,100);
        check(!kwrok::handle_action(app,kwrok::ACT_SEND_CHAT,101) && !kwrok::ed_composer.composing &&
            kwrok::ed_composer.revision==revision && kwrok::str_eq(kwrok::ed_composer.text,"unsent draft") &&
            app.task_preview.owner<0 && app.active_editor_id==kwrok::ED_COMPOSER,"locked input leaked a key or mark");
    }
    kwrok::talk=kwrok::TalkState { .. };
    app.active_editor_id=kwrok::ED_NONE;
    let _=dispatch(app,host,tree,[key("Return")]);
    check(app.task_preview.owner<0 && kwrok::ed_composer.revision==revision,"unfocused Return submitted a draft");
    app.active_editor_id=kwrok::ED_COMPOSER;
    check(dispatch(app,host,tree,[key("Return")]) && app.task_preview.count==1 &&
        app.messages.len==0 && app.streams.len==0 && kwrok::voice_synth==0,"unlock did not restore editing");
    kwrok::out_line("PASS guarded input, ignored Enter and preedit while locked, and recovery after unlock");
}
fn check_native_edit_menu() {
    var app=kwrok::AppState {..};
    setup(app);
    var host=desktop::Host {..};
    var tree=kgpui::Tree {..};
    let _=mount(tree,host,300,98);
    var events:gfx::Event[>..<]=[];
    kwrok::editor_set(kwrok::ED_COMPOSER,"保留🙂");
    kwrok::macos_forward_edits(app,tree,[kwrok::ACT_MENU_SELECT_ALL],events);
    check(dispatch(app,host,tree,events) && kwrok::ed_composer.selection==(kgpui::Selection {0,3}),"menu select all");
    events.clear();
    kwrok::macos_forward_edits(app,tree,[kwrok::ACT_MENU_COPY,kwrok::ACT_MENU_CUT],events);
    var writes=0;
    let _=desktop::edit_with_clipboard(kwrok::ed_composer,events,false) { write,bytes =>
        check(write && bytes=="保留🙂","incorrect clipboard selection");
        writes++;
        true
    };
    check(writes==2 && kwrok::ed_composer.text.len==0,"menu copy and cut order");
    events.clear();
    events.push(key("Z",gfx::MOD_GUI));
    kwrok::macos_forward_edits(app,tree,[kwrok::ACT_MENU_UNDO],events);
    check(events.len==1 && dispatch(app,host,tree,events) && kwrok::ed_composer.text=="保留🙂","duplicate menu undo");
    events.clear();
    kwrok::macos_forward_edits(app,tree,[kwrok::ACT_MENU_REDO],events);
    check(dispatch(app,host,tree,events) && kwrok::ed_composer.text.len==0,"menu redo lost Shift");
    events.clear();
    app.web_edit_target=true;
    kwrok::macos_forward_edits(app,tree,[kwrok::ACT_MENU_UNDO],events);
    app.web_edit_target=false;
    app.active_editor_id=kwrok::ED_MODEL;
    kwrok::macos_forward_edits(app,tree,[kwrok::ACT_MENU_CUT],events);
    app.active_editor_id=kwrok::ED_COMPOSER;
    app.permission_menu_open=true;
    kwrok::macos_forward_edits(app,tree,[kwrok::ACT_MENU_SELECT_ALL],events);
    check(events.len==0,"native menu reached a hidden editor");
}
fn main() {
    check_native_edit_menu();
    check_card();
    check_wrap_and_drafts();
    check_keys_and_ime();
    check_locked_input();
    check_scroll();
}
