namespace kwrok;
import kgpui;
import std;

let TERM_TOOL_NODE:i64=83000000;
fn terminal_tool_node(action:i64) -> i64 { TERM_TOOL_NODE+action-TERM_TOOL_BASE }

fn terminal_find_toggle(ui:kgpui::Elements&,parent:i64,th:Theme,caption:const u8[:],name:const u8[:],act:i64,on:bool) {
    let toggle=kgpui::div(terminal_tool_node(act)).flex_row().items_center().justify_center().flex_shrink_0()
        .w(23).h(23).rounded(R_SM).bg(if on { th.codex_accent_soft } else { th.bg_surface })
        .hover(th.bg_hover).pressed(th.bg_active).on_click(act);
    let _=ui.container(parent,toggle,name) { u,button =>
        let _=el_nowrap(u,button,caption,12,if on { th.codex_accent } else { th.ink_muted },500);
    };
}

fn build_terminal_find(ui:kgpui::Elements&,parent:i64,th:Theme,f:TerminalFind) {
    let b=f.base;
    let zh=f.zh;
    let row=kgpui::div(terminal_tool_node(b+15)).flex_row().items_center().w_full().min_w(0).h(36)
        .px(6).gap(2).flex_shrink_0().overflow_hidden().bg(th.bg_surface).border_b_1().border_color(th.border_subtle);
    let _=ui.container(parent,row) { u,bar =>
        let placeholder=tr(zh,"查找","Find");
        let label=tr(zh,"在终端历史中查找","Find in terminal");
        let id=if f.focused { 9200+ED_TERM_FIND } else { terminal_tool_node(b+TERM_QUERY) };
        var field=kgpui::div(id).flex_row().items_center().flex_1().min_w(0).h(26).px(10)
            .rounded(R_MD).overflow_hidden().bg(th.bg_background).border_1()
            .border_color(if f.invalid { th.danger } else if f.focused { th.border_strong } else { th.border })
            .on_click(b+TERM_QUERY);
        field.cursor=kgpui::CursorStyle.IBeam;
        if f.focused {
            let idx=u.child(bar,field.track_focus().accessible(kgpui::Role.TextField),"",label);
            if idx>=0 { let _=u.aria_value(idx,f.query); }
            paint_reg_editor(id,ED_TERM_FIND,FS_SMALL,18,th.ink_primary,th.ink_faint,placeholder,true);
        } else {
            let _=u.container(bar,field,label) { v,box =>
                let _=el_label_grow(v,box,if f.query.len>0 { f.query } else { placeholder },FS_SMALL,
                    if f.query.len>0 { th.ink_secondary } else { th.ink_faint });
            };
        }
        terminal_find_toggle(u,bar,th,"Aa",tr(zh,"区分大小写 ⌥C","Match case ⌥C"),b+TERM_CASE,f.exact);
        terminal_find_toggle(u,bar,th,"ab",tr(zh,"全字匹配 ⌥W","Whole word ⌥W"),b+TERM_WORD,f.whole);
        terminal_find_toggle(u,bar,th,".*",tr(zh,"正则表达式 ⌥R","Regular expression ⌥R"),b+TERM_REGEX,f.pattern);
        let has=f.matches.len>0;
        if f.query.len>0 {
            let count=if f.invalid { str(tr(zh,"无效","Invalid")) } else { str(f.index+1,"/",f.matches.len,if f.limited { "+" } else { "" }) };
            let _=el_nowrap(u,bar,count,FS_XS,if has { th.ink_muted } else { th.danger });
        }
        let _=el_icon_btn(u,bar,ICON_ARROW_UP,th,if has { b+TERM_PREV } else { 0 },false,21,12,
            tr(zh,"上一个匹配项 ⇧↵","Previous match ⇧↵"),terminal_tool_node(b+TERM_PREV));
        let _=el_icon_btn(u,bar,ICON_ARROW_DOWN,th,if has { b+TERM_NEXT } else { 0 },false,21,12,
            tr(zh,"下一个匹配项 ↵","Next match ↵"),terminal_tool_node(b+TERM_NEXT));
        let _=el_icon_btn(u,bar,ICON_CLOSE,th,b+TERM_DISMISS,false,21,12,
            tr(zh,"关闭终端查找 Esc","Close terminal find Esc"),terminal_tool_node(b+TERM_DISMISS));
    };
}

fn build_terminal_menu(ui:kgpui::Elements&,parent:i64,th:Theme,f:TerminalFind) {
    let menu=kgpui::div(TERM_MENU_NODE).absolute().left(term_menu.x).top(term_menu.y).w(208)
        .flex_col().p(5).gap(1).rounded(R_LG).bg(th.popover).border_1().border_color(th.border_strong)
        .track_pointer().shadow_md().accessible(kgpui::Role.Menu);
    let b=f.base;
    let zh=f.zh;
    let _=ui.container(parent,menu,tr(zh,"终端操作","Terminal actions")) { u,panel =>
        if term_menu.context {
            tab_menu_row(u,panel,th,tr(zh,"复制上下文","Copy context"),ICON_COPY,b+TERM_MENU_COPY);
            tab_menu_row(u,panel,th,tr(zh,"复制终端 ID","Copy terminal ID"),ICON_TERMINAL,b+TERM_COPY_ID);
            tab_menu_row(u,panel,th,tr(zh,"在终端中查找","Find in terminal"),ICON_SEARCH,b+TERM_MENU_FIND,"⌘F");
            if f.key>0 {
                tab_menu_row(u,panel,th,tr(zh,"编辑命令","Edit command"),ICON_TERMINAL,b+TERM_MENU_COMMAND);
                let icons=[ICON_CHEVRON_DOWN,ICON_MSG_SQUARE,ICON_TRASH,ICON_REFRESH,ICON_SPLIT_H,ICON_SPLIT_V,ICON_CLOSE];
                let _=u.container(panel,kgpui::div(uid()).flex_row().items_center().justify_between().w_full().h(28)) { v,bar =>
                    for i in TERM_MENU_COUNT {
                        let _=el_icon_btn(v,bar,icons[i],th,b+TERM_MENU_TOOLS+i,false,25,14,
                            shell_hint_label(zh,terminal_menu_command(i),false));
                    }
                };
            }
        } else {
            let _=u.container(panel,kgpui::div(uid()).flex_row().items_center().h(21).px(8).w_full()) { v,row =>
                let _=el_label_grow(v,row,term_menu.url,FS_XS,th.ink_muted);
            };
            tab_menu_row(u,panel,th,tr(zh,"在 Kwork 中打开","Open in Kwork"),ICON_BROWSER,b+TERM_OPEN_LINK);
            tab_menu_row(u,panel,th,tr(zh,"在系统浏览器中打开","System browser"),ICON_EXTERNAL,b+TERM_SYSTEM_LINK);
            tab_menu_row(u,panel,th,tr(zh,"复制链接","Copy link"),ICON_COPY,b+TERM_COPY_LINK);
        }
    };
}

// Slice each logical hit into the same visual segments as the text. Walk
// forward from the previous span, even on a line with thousands of hits.
fn paint_terminal_matches(scene:kgpui::Scene&,mask:kgpui::Rect,box:kgpui::Rect,th:Theme,
                          text:const u8[:],row:i64,start:i64,end:i64,f:TerminalFind&) {
    var lo=0;
    var hi=f.matches.len;
    while lo<hi {
        let mid=lo+(hi-lo)/2;
        let hit=f.matches[mid];
        if hit.row<row || (hit.row==row && hit.end<=start) { lo=mid+1; } else { hi=mid; }
    }
    var at=start;
    var col=0;
    while lo<f.matches.len {
        let hit=f.matches[lo];
        if hit.row!=row || hit.start>=end { break; }
        let a=max(start,hit.start);
        let b=min(end,hit.end);
        let left,gap=terminal_segment(text[..a],at,PTY_LINE_BYTES);
        let right,width=terminal_segment(text[..b],a,PTY_LINE_BYTES);
        col+=gap;
        let active=lo==f.index;
        let ink=if active { c_rgb(0xe2b55a).ink } else { kgpui::gray(if th.dark { 255 } else { 0 }) };
        scene.draw(mask,kgpui::Rect {box.x+col*TERM_COL_W,box.y,width*TERM_COL_W,TERM_ROW_H},ink,kgpui::Paint.Fill {2});
        scene.commands[scene.commands.len-1].opacity=if active { 0.50 } else { 0.15 };
        at=b;
        col+=width;
        lo++;
    }
}

fn paint_terminal_urls(scene:kgpui::Scene&,mask:kgpui::Rect,box:kgpui::Rect,th:Theme,
                       text:const u8[:],start:i64,end:i64,link:Span&) {
    while link.len>0 && link.start<end {
        let b=link.start+link.len;
        if b>start {
            let a=max(link.start,start);
            let first,col=terminal_segment(text[..a],start,PTY_LINE_BYTES);
            let last,width=terminal_segment(text[..min(end,b)],a,PTY_LINE_BYTES);
            scene.draw(mask,kgpui::Rect {box.x+col*TERM_COL_W,box.y+TERM_ROW_H-2,width*TERM_COL_W,1},th.ink_muted.ink,kgpui::Paint.Fill {0});
        }
        if b>end { break; }
        link=terminal_next_url(text,b);
    }
}
