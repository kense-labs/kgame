namespace kgame;
import kgpui;
import kgpui.macos;
import ffi;
import math;
import std;

// Shares the workspace popover's focus, animation, keyboard and backdrop.
// Action 0 in the menu opens the search page. Symbols are one-based.
let GROK_POP_REACTION:i64=10;
let REACTION_ACTION:i64=166000000;
let REACTION_GRID:i64=166004000;
let PAINT_REACTION:i64=21;
struct ReactionMenu {
    owner:ChatOwner=ChatOwner {..}, trigger:i64=0,
    more:bool=false, offset:f32=0, height:f32=328, content:f32=0,
}
struct ReactionEntry { group:i64, start:i64, end:i64, last:i64 }
struct ReactionRow { y:f32, first:i64, count:i64, group:i64 }
var reaction_menu=ReactionMenu {..};
var reaction_catalog:ReactionEntry[>..<]=[];
var reaction_rows:ReactionRow[>..<]=[];
var reaction_quick:i64[5]=[0;5];

fn reaction_symbol(n:i64) -> const u8[:] {
    if n<=0 || n>reaction_catalog.len { return ""; }
    let e=reaction_catalog[n-1];
    reaction_group_data(e.group)[e.start..e.end]
}
fn reaction_init() {
    if reaction_catalog.len>0 { return; }
    let quick=["👍","👎","❤️","😂","🎉"];
    for group in 0..10 {
        let text=reaction_group_data(group);
        var i=0;
        while i<text.len {
            let last,next=kgpui::label_row(text,i);
            var end=i;
            while end<last && text[end]!=' ' { end++; }
            reaction_catalog.push(ReactionEntry {group,i,end,last});
            for k in quick.len {
                if text[i..end]==quick[k] { reaction_quick[k]=reaction_catalog.len; }
            }
            i=next;
        }
    }
}

fn reaction_message(app:AppState&) -> i64 {
    let o=reaction_menu.owner;
    if o.kind!=MsgKind.AssistantText || o.live || app.top_view!=TopView.Workspace ||
       app.focused_group!=o.group || model_owner(app)!=o.session || app.active_worktree_id!=o.tree ||
       active_tab_id_for_group(app,o.group)!=o.tab || task_review_open(app,o.session) { return -1; }
    let ji=stream_index(app,o.session);
    for i in app.messages.len {
        let m=app.messages[i];
        if m.session_id==o.session && m.id==o.message && chat_owner(app,o.group,m,ji)==o { return i; }
    }
    -1
}
fn reaction_open(app:AppState&,o:ChatOwner,act:i64,now:i64) -> bool {
    if app.focused_group!=o.group || model_owner(app)!=o.session { return false; }
    reaction_init();
    reaction_menu=ReactionMenu {owner:o,trigger:CHAT_CONTROL+act,..};
    grok_pop_open_kind(app,GROK_POP_REACTION,now,o.session);
    true
}
fn reaction_choices() {
    reaction_menu.offset=0;
    reaction_rows.clear();
    if !reaction_menu.more {
        for n in reaction_quick { workspace_rows.push(REACTION_ACTION+n); }
        workspace_rows.push(REACTION_ACTION);
        return;
    }
    let q=trim_slice(ed_search.text);
    var last_group= -1;
    var y:f32=4;
    for i in reaction_catalog.len {
        let e=reaction_catalog[i];
        if q.len>0 && !str_contains_ci(reaction_group_data(e.group)[e.start..e.last],q) { continue; }
        if e.group!=last_group && q.len==0 {
            reaction_rows.push(ReactionRow {y,-1,0,e.group});
            y+=28;
        }
        last_group=e.group;
        if reaction_rows.len==0 || reaction_rows[reaction_rows.len-1].first<0 || reaction_rows[reaction_rows.len-1].count==9 {
            reaction_rows.push(ReactionRow {y,workspace_rows.len,0,e.group});
            y+=30;
        }
        reaction_rows[reaction_rows.len-1].count++;
        workspace_rows.push(REACTION_ACTION+i+1);
    }
    reaction_menu.content=y;
    if q.len>0 && workspace_rows.len>0 { grok_pop.cursor=0; }
}
fn reaction_select(app:AppState&,act:i64,now:i64) -> bool {
    let i=reaction_message(app);
    if i<0 || workspace_row_index(act)<0 { return false; }
    if act==REACTION_ACTION {
        if reaction_menu.more { return false; }
        reaction_menu.more=true;
        editor_set(ED_SEARCH,"");
        app.active_editor_id=ED_SEARCH;
        workspace_choices(app);
        return true;
    }
    let n=act-REACTION_ACTION;
    if n<=0 || n>reaction_catalog.len || (reaction_menu.more && (ed_search.composing || ed_search.revision!=grok_pop.revision)) {
        return false;
    }
    app.messages[i].reaction=if app.messages[i].reaction==n { 0 } else { n };
    grok_pop_hide(app,now);
    true
}
fn reaction_pan(delta:f32) {
    let limit=max(0.0,reaction_menu.content-reaction_menu.height);
    reaction_menu.offset=clamp(reaction_menu.offset-delta*30.0,0.0,limit);
    grok_pop.reveal=false;
    grok_pop.cursor= -1;
}
fn reaction_reveal() {
    if !reaction_menu.more || grok_pop.cursor<0 { return; }
    for row in reaction_rows {
        if row.first<0 || grok_pop.cursor<row.first || grok_pop.cursor>=row.first+row.count { continue; }
        reaction_menu.offset=clamp(reaction_menu.offset,max(0.0,row.y+28-reaction_menu.height),row.y);
        return;
    }
}

// Apple Color Emoji uses colour bitmaps outside the text atlas. Keep a
// bounded, direct-mapped cache of only the glyphs actually drawn at 2x.
extern ptr fn emoji_bitmap(fp:u64,obj:u64,sel:u64,planes:u64,w:i64,h:i64,bits:i64,samples:i64,
                           alpha:u8,planar:u8,space:u64,row:i64,pixel:i64) -> u64;
extern ptr fn emoji_size(fp:u64,obj:u64,sel:u64,attrs:u64) -> macos::NativePoint;
extern ptr fn emoji_draw(fp:u64,obj:u64,sel:u64,point:macos::NativePoint,attrs:u64);
var emoji_cache_id:i64[128]=[0;128];
var emoji_cache:u8[>..<]=[];
fn emoji_raster(symbol:const u8[:],pixels:u8[>..]&) -> bool {
    if symbol.len==0 || !macos::load_appkit() { return false; }
    let msg=macos::system.msg;
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let font=kw_named_font(msg,macos::cls("NSFont"),macos::selector("fontWithName:size:"),macos::string("Apple Color Emoji"),32);
    if font==0 { return false; }
    let attributes=macos::pair(macos::cls("NSDictionary"),"dictionaryWithObject:forKey:",font,macos::string("NSFont"));
    let text=macos::string(symbol);
    let size=emoji_size(msg,text,macos::selector("sizeWithAttributes:"),attributes);
    let image=emoji_bitmap(msg,macos::get(macos::cls("NSBitmapImageRep"),"alloc"),
        macos::selector("initWithBitmapDataPlanes:pixelsWide:pixelsHigh:bitsPerSample:samplesPerPixel:hasAlpha:isPlanar:colorSpaceName:bytesPerRow:bitsPerPixel:"),
        0,40,40,8,4,1,0,macos::string("NSDeviceRGBColorSpace"),160,32);
    if image==0 { return false; }
    defer macos::notify0(msg,image,macos::selector("release"));
    let cls=macos::cls("NSGraphicsContext");
    let surface=macos::call(cls,"graphicsContextWithBitmapImageRep:",image);
    if surface==0 { return false; }
    macos::notify0(msg,cls,macos::selector("saveGraphicsState"));
    macos::notify1(msg,cls,macos::selector("setCurrentContext:"),surface);
    emoji_draw(msg,text,macos::selector("drawAtPoint:withAttributes:"),macos::NativePoint {(40-size.x)/2,(40-size.y)/2-1},attributes);
    macos::notify0(msg,cls,macos::selector("restoreGraphicsState"));
    pixels.clear();
    if !ffi::bytes(macos::get(image,"bitmapData"),6400,pixels) || pixels.len!=6400 { return false; }
    for i in 0..1600 {
        let a=pixels[i*4+3] as i64;
        if a>0 && a<255 {
            for c in 0..3 { pixels[i*4+c]=min(255,((pixels[i*4+c] as i64)*255+a/2)/a) as! u8; }
        }
    }
    true
}
fn paint_reaction(scene:kgpui::Scene&,mask:kgpui::Rect,box:kgpui::Rect,n:i64) {
    paint_emoji_symbol(scene,mask,box,n,reaction_symbol(n));
}
fn paint_emoji_symbol(scene:kgpui::Scene&,mask:kgpui::Rect,box:kgpui::Rect,n:i64,symbol:const u8[:]) {
    if emoji_cache.len==0 { emoji_cache.resize(128*6400,0); }
    let k=n%128;
    let start=k*6400;
    if emoji_cache_id[k]!=n {
        var pixels:u8[>..]=[];
        if !emoji_raster(symbol,pixels) {
            scene.label(mask,box,kgpui::gray(180),symbol,15);
            return;
        }
        for i in pixels.len { emoji_cache[start+i]=pixels[i]; }
        emoji_cache_id[k]=n;
    }
    let _=scene.image_rgba(mask,box,REACTION_ACTION+n,1,40,40,emoji_cache[start..start+6400]);
}
fn reply_emoji(ui:kgpui::Elements&,parent:i64,n:i64,size:f32=20) {
    let id=uid();
    let _=ui.child(parent,kgpui::div(id).w(size).h(size).flex_shrink_0());
    let _=paint_index.insert(id,paint_slots.len);
    paint_slots.push(PaintSlot {node_id:id,kind:PAINT_REACTION,a:n,..});
}

fn reaction_cell(ui:kgpui::Elements&,parent:i64,th:Theme,zh:bool,index:i64,chosen:i64) {
    let act=workspace_rows[index];
    let n=act-REACTION_ACTION;
    let label=if n==0 { str(tr(zh,"更多表情符号","More emoji")) }
        else if zh { str("用 ",reaction_symbol(n)," 回应") } else { str("React with ",reaction_symbol(n)) };
    let selected=n>0 && chosen==n;
    let item=kgpui::div(WORKSPACE_ROW+act).w(28).h(28).rounded(7).flex_shrink_0()
        .items_center().justify_center().accessible(kgpui::Role.MenuItem).on_click(act)
        .bg(if selected || (!grok_pop.pointer_cursor && grok_pop.cursor==index) { th.bg_active } else { rgba(0,0,0,0) })
        .hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring);
    let _=ui.container(parent,item,label) { v,cell =>
        if n>0 { reply_emoji(v,cell,n); }
        else { let _=el_icon(v,cell,ICON_REACTION,14,th.ink_secondary); }
    };
}

fn reaction_popover(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,p:f32,open:bool) {
    let idx=reaction_message(app);
    if idx<0 || grok_pop.anchor.w<=0 { return; }
    let chosen=app.messages[idx].reaction;
    let zh=app.zh_locale;
    let a=grok_pop.anchor;
    let more=reaction_menu.more;
    let w=if more { 288.0 } else { 190.0 };
    let h=if more { min(376.0,app.viewport_h-16.0) } else { 40.0 };
    let x=clamp(a.x+a.w/2-w/2,8.0,max(8.0,app.viewport_w-w-8));
    let below=a.y-h-6<8 && a.y+a.h+h+6<=app.viewport_h-8;
    let y=if below { a.y+a.h+6 } else { max(8.0,a.y-h-6) };
    var card=kgpui::div(GROK_POP_NODE).absolute().left(x).top(y).w(w).h(h)
        .rounded(if more { 14 } else { 20 }).border_1().border_color(th.border).bg(th.popover)
        .overflow_hidden().track_pointer().accessible(kgpui::Role.Menu).opacity(p)
        .centered_scale(if app.reduced_motion { 1.0 } else { 0.98+0.02*p });
    card.paint_only=!open;
    card=if more { card.flex_col() } else { card.flex_row().items_center().justify_center().gap(2) };
    let _=ui.container(parent,card,tr(zh,"添加回应","React")) { u,box =>
        picker_shadow(u,box,th);
        if !more {
            for j in workspace_rows.len { reaction_cell(u,box,th,zh,j,chosen); }
            return;
        }
        let _=u.container(box,kgpui::div(uid()).w_full().h(43).pl(12).pr(4).flex_row().items_center()
            .border_b_1().border_color(th.border_subtle).flex_shrink_0()) { v,search =>
            let _=el_icon(v,search,ICON_SEARCH,14,th.ink_muted);
            let _=v.container(search,kgpui::div(uid()).flex_1().min_w(0).overflow_hidden()) { a,field =>
                let _=el_editor_box(a,field,ED_SEARCH,app,th,tr(zh,"搜索表情符号","Search emoji"),32,14,rgba(0,0,0,0),false);
            };
        };
        let viewport=max(28.0,h-48);
        reaction_menu.height=viewport;
        grok_pop.capacity=max(1,(viewport/30.0) as! i64)*9;
        reaction_menu.offset=min(reaction_menu.offset,max(0.0,reaction_menu.content-viewport));
        if grok_pop.reveal { reaction_reveal(); }
        let _=u.container(box,kgpui::div(REACTION_GRID).relative().w_full().h(viewport).overflow_hidden()) { v,grid =>
            if workspace_rows.len==0 {
                let _=el_nowrap(v,grid,tr(zh,"未找到表情符号","No emoji found"),13,th.ink_muted);
                return;
            }
            let names=[tr(zh,"表情与角色","Smileys & emotion"),tr(zh,"人物与身体","People & body"),
                tr(zh,"组件","Components"),tr(zh,"动物与自然","Animals & nature"),tr(zh,"食物与饮料","Food & drink"),
                tr(zh,"旅行与地点","Travel & places"),tr(zh,"活动","Activities"),tr(zh,"物品","Objects"),
                tr(zh,"符号","Symbols"),tr(zh,"旗帜","Flags")];
            for row in reaction_rows {
                let top=row.y-reaction_menu.offset;
                if top+28<=0 { continue; }
                if top>=viewport { break; }
                let _=v.container(grid,kgpui::div(uid()).absolute().top(top).left(9).w(268).h(28)
                    .flex_row().items_center().gap(2)) { b,r =>
                    if row.first<0 {
                        let _=b.child(r,kgpui::div(uid()).pl(4).text_size(13).text_color(th.ink_muted).font_weight(418),names[row.group]);
                    } else {
                        for j in row.count { reaction_cell(b,r,th,zh,row.first+j,chosen); }
                    }
                };
            }
        };
    };
}
