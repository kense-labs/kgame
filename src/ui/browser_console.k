namespace kwrok;
import kgpui;
import std;

let WEB_CONSOLE_PANEL:i64=302000000;
let WEB_CONSOLE_LIST:i64=303000000;

fn web_console_level(zh:bool,code:u8) -> const u8[:] {
    if code=='E' { return tr(zh,"错误","Error"); }
    if code=='W' { return tr(zh,"警告","Warn"); }
    if code=='N' { return tr(zh,"网络","Network"); }
    if code=='I' { return tr(zh,"信息","Info"); }
    if code=='D' { return tr(zh,"调试","Debug"); }
    tr(zh,"日志","Log")
}

fn web_console_row(ui:kgpui::Elements&,parent:i64,th:Theme,zh:bool,width:f32,line:const u8[:]) {
    if line.len<9 { return; }
    let code=line[0];
    let error=code=='E' || code=='N';
    let ink=if error { th.danger } else if code=='W' { th.amber } else if code=='I' { th.codex_accent } else { th.ink_muted };
    let bg=if error { th.danger_bg } else if code=='W' { th.amber_bg } else { rgba(0,0,0,0) };
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_start().w_full().min_w(0).px(10).py(5).gap(8)
        .flex_shrink_0().bg(bg).border_b_1().border_color(th.border_subtle)) { u,row =>
        if width>=400 && line[1]!=' ' {
            let _=u.child(row,kgpui::div(uid()).w(58).text_left().text_size(12).line_height(18).text_color(th.ink_muted).flex_shrink_0(),line[1..9]);
        }
        let _=u.child(row,kgpui::div(uid()).w(if zh { 28 } else { 52 }).text_left().text_size(12).font_weight(500)
            .line_height(18).text_color(ink).flex_shrink_0(),web_console_level(zh,code));
        let _=u.child(row,kgpui::div(uid()).flex_1().min_w(0).text_left().text_size(12).line_height(18).whitespace_normal()
            .text_color(if error || code=='W' { ink } else { th.ink_primary }),line[9..]);
    };
}

fn build_web_console(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,page:WebTab,g:i64,width:f32,stacked:bool=false) {
    if !page.console_open || page.owner!=app.active_worktree_id { return; }
    let zh=app.zh_locale;
    let ready=page.url.len>0 && !page.pending && !page.loading && !page.failed;
    let data=if ready { app.txt(page.probe.console_text) } else { "" };
    var panel=kgpui::div(WEB_CONSOLE_PANEL+page.tab).flex_col().min_w(0).min_h(0).flex_shrink_0()
        .bg(th.editor_surface).overflow_hidden().accessible(kgpui::Role.Region);
    if stacked { panel=panel.w_full().h(160).border_t_1().border_color(th.border); }
    else { panel=panel.w(width).h_full(); }
    let _=ui.container(parent,panel,"Browser console") { u,box =>
        let _=u.container(box,kgpui::div(uid()).flex_row().items_center().h(36).w_full().min_w(0).pl(10).pr(6).gap(3)
            .flex_shrink_0().bg(th.bg_surface).border_b_1().border_color(th.border_subtle)) { v,bar =>
            let _=v.container(bar,kgpui::div(uid()).flex_row().h_full().items_center().px(3).border_b_1().border_color(th.ink_primary)) { w,selected =>
                let _=el_nowrap(w,selected,tr(zh,"控制台","Console"),13,th.ink_primary,500);
            };
            let _=v.child(bar,kgpui::div(uid()).flex_1().min_w(0));
            if width>=356 && data.len>0 { let _=el_nowrap(v,bar,tr(zh,"最新在前","Newest first"),12,th.ink_muted); }
            let _=el_icon_btn(v,bar,ICON_SEND,th,if ready { web_button(g,WEB_PROBE_SEND) } else { 0 },false,24,14,"Attach page diagnostics to draft");
            let _=el_icon_btn(v,bar,ICON_REFRESH,th,if ready { web_button(g,WEB_PROBE_REFRESH) } else { 0 },false,24,14,"Refresh console");
            let _=el_icon_btn(v,bar,ICON_TRASH,th,if data.len>0 { web_button(g,WEB_CONSOLE_CLEAR) } else { 0 },false,24,14,"Clear console");
            let _=el_icon_btn(v,bar,ICON_CLOSE,th,web_button(g,WEB_CONSOLE),false,24,14,"Close console");
        };
        if data.len==0 {
            let label=if page.failed { tr(zh,"网页加载失败","Page failed to load") }
                else if page.pending || page.loading { tr(zh,"正在加载网页…","Loading page…") }
                else if page.url.len==0 { tr(zh,"打开网页以查看日志","Open a page to view logs") }
                else { tr(zh,"暂无控制台消息","No console messages") };
            let _=u.child(box,kgpui::div(uid()).w_full().min_w(0).p(12).text_size(13).line_height(18).text_left()
                .text_color(th.ink_muted).whitespace_normal(),label);
        } else {
            let _=u.container(box,kgpui::div(WEB_CONSOLE_LIST+page.tab).track_scroll().flex_col().w_full().min_w(0)
                .flex_1().min_h(0).overflow_hidden()) { v,list =>
                var end=data.len;
                var n=0;
                while end>0 && n<WEB_CONSOLE_ROWS {
                    if data[end-1]=='\n' { end--; }
                    var start=end;
                    while start>0 && data[start-1]!='\n' { start--; }
                    web_console_row(v,list,th,zh,width,data[start..end]);
                    end=start;
                    n++;
                }
            };
        }
    };
}
