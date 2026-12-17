namespace kgame;
import kgpui;
import std;
import math;
import json;
import src.ui.game_start;

// Keep the saved marketplace and imported source indices stable.
let GAME_MARKET_ONLY:i64= -1;
let GAME_MARKET_FILTER:i64=88500055;
let GAME_MARKET_LOCATION:i64=88500056;
let GAME_MARKET_CREATE:i64=88500090;
let GAME_MARKET_CONFIRM:i64=88500098;
let GAME_MARKET_DISMISS:i64=88500099;
let GAME_PREVIEW_NODE:i64=88513009;
let GAME_MARKET_INSTALL:i64=88500060;
let GAME_MARKET_LOAD:i64=88500070;
let GAME_MARKET_MANAGE:i64=88500080;

struct GamePreview {
    choice:i64=0, worktree:i64=0, reveal:bool=false, parent:Span,
}

fn game_market_match(i:i64,template:bool,q:const u8[:]) -> bool {
    if q.len==0 || str_contains_ci("游戏制作 Game development",q) { return true; }
    if template {
        return str_contains_ci("游戏模板 Game templates",q) || str_contains_ci(game_template_ids[i],q) ||
            str_contains_ci(if i==4 { "3D" } else { "2D" },q) ||
            str_contains_ci(game_template_name(i,true),q) || str_contains_ci(game_template_name(i,false),q) ||
            str_contains_ci(game_style_zh[i],q) || str_contains_ci(game_style_en[i],q) ||
            str_contains_ci(game_template_description(i,true),q) || str_contains_ci(game_template_description(i,false),q);
    }
    str_contains_ci("游戏制作技能 Game skills",q) || str_contains_ci(game_skill_ids[i],q) ||
        str_contains_ci(game_skill_name(i,true),q) || str_contains_ci(game_skill_name(i,false),q) ||
        str_contains_ci(game_skill_description(i,true),q) || str_contains_ci(game_skill_description(i,false),q)
}

fn game_market_skill_action(app:AppState&,i:i64) -> i64 {
    let status=game_skill_status(app,i);
    if status==1 { return GAME_MARKET_LOAD+i; }
    if status==0 && market_free_slots(app)>0 { return GAME_MARKET_INSTALL+i; }
    GAME_MARKET_MANAGE+i
}

// A choice is a card ID, never a command to write a project. Revalidate the
// same choice at confirmation, including its 2D/3D dimension and live query.
fn game_market_choice(act:i64,q:const u8[:]) -> bool {
    if game_genre_library() {
        let i=act-GAME_GENRE_CREATE-(if market.filter==GAME_GENRES_3D { 100 } else { 0 });
        if i==99 { return q.len>0; }
        return i>=0 && i<game_genres.len && game_genre_match(i,q);
    }
    let base=act-GAME_MARKET_CREATE;
    (market.filter==GAME_MARKET_ONLY || market.filter==0) &&
        base>=0 && base<game_template_ids.len && game_market_match(base,true,q)
}

fn game_market_action(app:AppState&,act:i64,now:i64) -> bool {
    if act==GAME_MARKET_FILTER {
        market.filter=GAME_MARKET_ONLY;
        market.expanded=0;
        market.game_preview=GamePreview {..};
        app.reset_changes_scroll=true;
        return true;
    }
    if act==GAME_GENRE_OPEN || act==GAME_GENRE_FLAT || act==GAME_GENRE_SPATIAL {
        if act==GAME_GENRE_OPEN {
            if market.filter!=GAME_MARKET_ONLY && market.filter!=0 { return false; }
        } else if !game_genre_library() && !market.creating { return false; }
        let three=act==GAME_GENRE_SPATIAL || (act==GAME_GENRE_OPEN && str_contains_ci(market.query,"3D"));
        market.filter=if three { GAME_GENRES_3D } else { GAME_GENRES_2D };
        market.expanded=0;
        market.game_preview=GamePreview {..};
        app.reset_changes_scroll=true;
        return true;
    }
    let q=trim_slice(market.query);
    if act==GAME_MARKET_LOCATION {
        let selected=market.game_preview;
        if selected.worktree!=app.active_worktree_id || !game_market_choice(selected.choice,q) ||
            ed_search.composing || !str_eq(market.query,ed_search.text) { return false; }
        var parent:u8[>..]=[];
        let zh=app.zh_locale;
        if macos_open_folder_panel(parent,tr(zh,"选择新游戏的保存位置","Choose a folder for your game"),tr(zh,"选择","Choose")) {
            if game_is_project(parent) {
                show_toast(app,tr(zh,"请选择游戏项目以外的文件夹","Choose a folder outside an existing game."),true,now);
            } else {
                market.game_preview.parent=app.put_txt(parent);
            }
        }
        return true;
    }
    if act==GAME_MARKET_DISMISS && market.game_preview.choice!=0 {
        market.game_preview=GamePreview {..};
        return true;
    }
    if act==GAME_MARKET_CONFIRM || game_market_choice(act,q) {
        if ed_search.composing || !str_eq(market.query,ed_search.text) { return false; }
        if act!=GAME_MARKET_CONFIRM {
            market.game_preview=GamePreview {choice:act,worktree:app.active_worktree_id,reveal:true,..};
            return true;
        }
        let selected=market.game_preview;
        if selected.worktree!=app.active_worktree_id || !game_market_choice(selected.choice,q) { return false; }
        if game_genre_library() { return game_genre_action(app,selected.choice,now); }
        return game_create(app,selected.choice-GAME_MARKET_CREATE,now,"",selected.parent);
    }
    if market.filter!=GAME_MARKET_ONLY && market.filter!=0 { return false; }
    for i in game_skill_ids.len {
        if act!=game_market_skill_action(app,i) || !game_market_match(i,false,q) { continue; }
        if act==GAME_MARKET_MANAGE+i {
            let conflict=game_skill_status(app,i)==2;
            market_open(app,true);
            market.panel.editing=true;
            if conflict { editor_set(ED_SEARCH,str(game_skill_ids[i])); }
            return true;
        }
        // Recheck discovery and the local document contents before loading it into chat.
        return game_skill_install(app,i,now);
    }
    false
}

let game_style_zh=["航海投递","太空采集","平台跳跃","格斗","开放世界"];
let game_style_en=["Sailing","Collecting","Platformer","Fighting","Exploration"];
let game_goal_zh=[
    "驾驶小船避开岛礁和水母，把五封信送到浮标。",
    "驾驶飞船穿过卫星带，借惯性收集五枚星核。",
    "跳上树冠，避开巡游的甲虫，依次摘取五朵花。",
    "格挡对手的攻击，抓住收招时机，率先命中五次。",
    "穿越山野，自选路线点亮五座地标。",
];
let game_goal_en=[
    "Dodge reefs and jellyfish to deliver five letters.",
    "Coast past moving satellites to collect five star cores.",
    "Leap between treetops, dodge beetles and pick five flowers in order.",
    "Block your rival’s punches and land five hits first.",
    "Chart a route through the hills and light five landmarks in any order.",
];

fn game_base_style(i:i64,zh:bool) -> u8[>..] {
    str(if i==4 { "3D" } else { "2D" }," · ",tr(zh,game_style_zh[i],game_style_en[i]))
}

// KUI RadioCards pattern with one selected option, a visible check, and
// a separate, explicit primary action below the selected row.
fn game_option(id:i64,th:Theme,selected:bool) -> kgpui::Element {
    kgpui::div(id).flex_1().min_w(0).rounded(12).border_1()
        .border_color(if selected { th.codex_accent } else { th.border_subtle })
        .bg(if selected { th.codex_accent_soft } else { th.bg_surface })
        .hover(if selected { th.codex_accent_soft } else { th.bg_active_hover }).pressed(th.bg_active)
        .focus_visible(th.focus_ring).accessible(kgpui::Role.Button).aria_expanded(selected).on_click(id)
}

fn game_market_template(ui:kgpui::Elements&,parent:i64,th:Theme,zh:bool,i:i64,wide:bool,art:f32) {
    let name=game_template_name(i,zh);
    let meta=game_base_style(i,zh);
    let id=GAME_MARKET_CREATE+i;
    let active=market.game_preview.choice==id;
    let tile=game_option(id,th,active).px(5).gap(7).justify_center();
    let _=ui.container(parent,if wide { tile.flex_col() } else { tile.flex_row().items_center() },
        str(tr(zh,"预览 ","Preview "),name," · ",meta)) { u,card =>
        game_scene(u,card,i,art,art*0.55);
        let labels=kgpui::div(uid()).flex_col().min_w(0).gap(3).px(4);
        let _=u.container(card,if wide { labels.w_full() } else { labels.flex_1() }) { v,col =>
            let _=el_text(v,col,name,14,th.ink_primary,560);
            let _=v.container(col,kgpui::div(uid()).flex_row().items_center().min_w(0).w_full().gap(2)) { w,row =>
                let _=el_label_grow(w,row,meta,12,th.ink_secondary);
                let _=el_icon(w,row,if active { ICON_CHECK } else { ICON_CHEVRON_DOWN },13,
                    if active { th.codex_accent } else { th.ink_muted });
            };
        };
    };
}

fn game_key(ui:kgpui::Elements&,parent:i64,th:Theme,key:const u8[:],caption:const u8[:]) {
    let _=ui.container(parent,kgpui::div(uid()).flex_row().gap(5).items_center().flex_shrink_0()) { u,row =>
        var key_theme=th;
        key_theme.ink_faint=th.ink_primary;
        let _=el_kbd(u,row,key,key_theme);
        let _=el_nowrap(u,row,caption,13,th.ink_secondary);
    };
}

fn game_base_controls(ui:kgpui::Elements&,parent:i64,th:Theme,zh:bool,base:i64) {
    if game_mode_genre(base)>=0 {
        let _=el_text(ui,parent,game_template_description(base,zh),14,th.ink_primary,400,false);
        return;
    }
    let _=ui.container(parent,kgpui::div(uid()).flex_row().flex_wrap().gap(10).w_full().min_w(0).flex_shrink_0()) { u,row =>
        if base==4 {
            game_key(u,row,th,"↑ ↓",tr(zh,"行走","Walk"));
            game_key(u,row,th,"← →",tr(zh,"转向","Turn"));
        } else {
            game_key(u,row,th,if base<2 { "WASD" } else { "← →" },tr(zh,"移动","Move"));
        }
        if base==3 {
            game_key(u,row,th,"↑",tr(zh,"跳跃","Jump"));
            game_key(u,row,th,"↓",tr(zh,"格挡","Block"));
        }
        let action=if base==0 { tr(zh,"加速","Boost") } else if base==1 { tr(zh,"制动","Brake") }
            else if base==3 { tr(zh,"出拳","Punch") } else { tr(zh,"跳跃","Jump") };
        game_key(u,row,th,tr(zh,"空格","Space"),action);
    };
}

fn game_base_seconds(base:i64) -> i64 {
    if base<0 || base>=game_modes.len { return game_mode_spec(base).seconds; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let r,error=json::parse(game_modes[base],nodes,decoded);
    if error.len!=0 || !r { return 0; }
    let seconds,valid=json::as_i64(json::member(r,"seconds"));
    if valid { seconds } else { 0 }
}

fn game_market_preview(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32,base:i64,genre:i64,q:const u8[:]) {
    let zh=app.zh_locale;
    let brief=game_genre_library();
    let title=game_template_name(base,zh);
    let seconds=game_base_seconds(base);
    let playable=game_mode_genre(base)>=0;
    let header=str(if game_mode_three(base) { "3D · " } else { "2D · " },title);
    let _=ui.container(parent,kgpui::div(GAME_PREVIEW_NODE).flex_col().w_full().min_w(0).flex_shrink_0()
        .px(14).py(12).gap(8).rounded(12).border_1().border_color(th.border_subtle).bg(th.bg_surface)
        .accessible(kgpui::Role.Group),header) { u,box =>
        let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(8)) { v,row =>
            let _=el_label_grow(v,row,header,if width<360 { 14 } else { 16 },th.ink_primary,570);
            if seconds>0 { let _=el_nowrap(v,row,str(seconds,tr(zh," 秒","s")),13,th.ink_secondary,500); }
            let _=el_icon_btn(v,row,ICON_CLOSE,th,GAME_MARKET_DISMISS,false,26,14,tr(zh,"关闭预览","Close preview"),GAME_MARKET_DISMISS);
        };
        let _=u.container(box,kgpui::div(uid()).flex_row().items_center().gap(12).w_full().min_w(0)) { v,row =>
            if brief && width>=540 { game_scene(v,row,base,108,60); }
            let _=v.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(7)) { w,col =>
                if !playable { let _=el_text(w,col,tr(zh,game_goal_zh[base],game_goal_en[base]),14,th.ink_primary,400,false); }
                game_base_controls(w,col,th,zh,base);
            };
        };
        if brief {
            let label=if genre<0 { tr(zh,"自定义玩法","Custom concept") } else { tr(zh,game_genres[genre].zh,game_genres[genre].en) };
            let goal=if genre<0 { q } else { tr(zh,game_genres[genre].design_zh,game_genres[genre].design_en) };
            let _=u.child(box,kgpui::div(uid()).h(1).w_full().bg(th.border_subtle));
            let _=el_text(u,box,str(tr(zh,"下一步 · ","Next steps · "),label),14,th.ink_primary,560);
            let _=el_text(u,box,goal,13,th.ink_secondary,400,false);
        }
        let picked=market.game_preview.parent;
        let dir=if picked.len>0 { app.txt(picked) } else { game_creation_parent(active_worktree_dir(app)) };
        let folder=if dir.len>1 { str(tr(zh,"在此目录下新建文件夹 · ","New folder in "),path_basename(dir)) }
            else { str(tr(zh,"创建时选择保存位置","Choose a location on creation")) };
        let create=if brief { tr(zh,"创建并试玩","Create and play") } else { tr(zh,"创建游戏","Create game") };
        if width<400 { let _=el_text(u,box,folder,13,th.ink_secondary); }
        let _=u.container(box,kgpui::div(uid()).flex_row().w_full().min_w(0).items_center().pt(4).gap(6)) { v,row =>
            if width>=400 {
                let _=el_label_grow(v,row,folder,13,th.ink_secondary);
            } else { let _=v.child(row,kgpui::div(uid()).flex_1()); }
            let location=tr(zh,"更改位置","Location");
            let _=el_icon_btn(v,row,ICON_FOLDER,th,GAME_MARKET_LOCATION,false,28,15,location,GAME_MARKET_LOCATION);
            let _=el_pill_btn(v,row,create,if brief { ICON_PLAY } else { ICON_PLUS },th,GAME_MARKET_CONFIRM,true,false,32,
                str(create," · ",title," · ",folder),GAME_MARKET_CONFIRM);
        };
    };
}

let game_market_skill_icons=[ICON_CROSSHAIR,ICON_MODEL_CUBE,ICON_PLAY,ICON_CANVAS,ICON_VOLUME,ICON_BOT,ICON_FLOW_BOLT,ICON_CHECKS];
let game_market_skill_colors=[0x3885f6,0x20a275,0xf18642,0x9568dc,0xe05c93,0x299db7,0xd59926,0x32a25d];

fn game_market_skill(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,i:i64) {
    let zh=app.zh_locale;
    let act=game_market_skill_action(app,i);
    let label=if act==GAME_MARKET_INSTALL+i { tr(zh,"安装","Install") }
        else if act==GAME_MARKET_LOAD+i { tr(zh,"加载到对话","Use in chat") } else { tr(zh,"管理","Manage") };
    let tone=c_rgb(game_market_skill_colors[i]);
    let name=game_skill_name(i,zh);
    let _=ui.container(parent,kgpui::div(uid()).flex_row().flex_1().items_center().min_w(0).px(8).gap(10)) { v,row =>
        let _=v.container(row,kgpui::div(uid()).size(34).rounded(9).flex_shrink_0().items_center().justify_center()
            .bg(lerp_rgba(th.bg_surface,tone,if th.dark { 0.22 } else { 0.10 }))) { w,icon =>
            let _=el_icon(w,icon,game_market_skill_icons[i],19,lerp_rgba(tone,th.ink_primary,if th.dark { 0.28 } else { 0.16 }));
        };
        let _=v.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2).overflow_hidden()) { w,col =>
            let _=el_text(w,col,name,14,th.ink_primary,500);
            let _=el_text(w,col,game_skill_description(i,zh),13,th.ink_secondary,400,false);
        };
        let _=el_pill_btn(v,row,label,0,th,act,false,false,27,str(label," ",name),act);
    };
}

fn build_game_market(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32,q:const u8[:]) -> bool {
    if game_genre_library() {
        build_game_genres(ui,parent,app,th,width,q);
        return true;
    }
    if market.filter!=GAME_MARKET_ONLY && market.filter!=0 { return false; }
    let zh=app.zh_locale;
    let compact=width<610;
    let preview=market.filter==0 && q.len==0;
    var templates:i64[>..<]=[];
    var skills:i64[>..<]=[];
    for i in game_template_ids.len { if game_market_match(i,true,q) { templates.push(i); } }
    for i in game_skill_ids.len { if game_market_match(i,false,q) { skills.push(i); } }
    var matches=0;
    if q.len>0 { for i in game_genres.len { if game_genre_match(i,q) { matches++; } } }
    if templates.len>0 || (!market.creating && (matches>0 || market.filter==GAME_MARKET_ONLY)) {
        let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().h(34).gap(8).flex_shrink_0()) { u,row =>
            let heading=if templates.len>0 { tr(zh,"游戏模板","Game templates") }
                else if matches>0 { tr(zh,"游戏类型","Game genres") } else { tr(zh,"自定义玩法","Custom game") };
            let _=el_label_grow(u,row,heading,17,th.ink_primary,570);
            if !compact && q.len==0 {
                let _=el_nowrap(u,row,tr(zh,"选择模板，预览玩法和操作","Select a template to preview its controls"),13,th.ink_secondary);
            }
            let label=if matches>0 { str(tr(zh,"匹配类型","Matches")," · ",matches) }
                else if q.len>0 { str(tr(zh,"用此创意","Use this idea")) }
                else { str(tr(zh,"按类型创作","Browse genres")) };
            if !market.creating { let _=el_pill_btn(u,row,label,if width>=380 { ICON_SPARKLES } else { 0 },th,GAME_GENRE_OPEN,false,true,28,label,GAME_GENRE_OPEN); }
        };
        let wide=width>=640 && templates.len>=3;
        let cols=if wide { 5 } else if width>=500 { 2 } else { 1 };
        let art:f32=if wide { (width-32)/5-12 } else if width<270 { 60 } else { 84 };
        var first:i64=0;
        while first<templates.len {
            let end=min(templates.len,first+cols);
            let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().min_w(0).gap(8)
                .h(if wide { art*0.55+60 } else { 60 }).flex_shrink_0()) { u,row =>
                for j in first..end { game_market_template(u,row,th,zh,templates[j],wide,art); }
                if wide { for j in end..first+cols { let _=u.child(row,kgpui::div(uid()).flex_1()); } }
            };
            for j in first..end {
                if market.game_preview.choice==GAME_MARKET_CREATE+templates[j] {
                    game_market_preview(ui,parent,app,th,width,templates[j],-1,q);
                }
            }
            first+=cols;
        }
    }
    if market.creating {
        game_start_paths(ui,parent,th,zh,width,q);
        return true;
    }
    if skills.len>0 {
        let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().h(42).pt(12).px(8).flex_shrink_0()) { u,row =>
            let _=el_label_grow(u,row,tr(zh,"游戏制作技能","Game development skills"),16,th.ink_primary,550);
            if preview {
                let _=el_pill_btn(u,row,tr(zh,"查看全部","View all"),0,th,GAME_MARKET_FILTER,false,false,26,"View all game skills");
            } else if !compact {
                let _=el_nowrap(u,row,tr(zh,"安装后可加载到对话","Install a skill to use it in chat"),13,th.ink_muted);
            }
        };
        let cols=if compact { 1 } else { 2 };
        let count=if preview { min(skills.len,cols) } else { skills.len };
        var first:i64=0;
        while first<count {
            let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().min_w(0).gap(12).h(if zh { 60 } else { 72 }).flex_shrink_0()) { u,row =>
                for j in first..min(count,first+cols) { game_market_skill(u,row,app,th,skills[j]); }
            };
            first+=cols;
        }
    }
    market.filter==GAME_MARKET_ONLY || templates.len+skills.len+matches>0
}

fn game_genre_card(ui:kgpui::Elements&,parent:i64,th:Theme,zh:bool,three:bool,i:i64,q:const u8[:]) {
    let base=game_genre_mode(i,three,q);
    let custom=i<0;
    let act=(if custom { GAME_GENRE_CUSTOM } else { GAME_GENRE_CREATE+i })+(if three { 100 } else { 0 });
    let name=if custom { q } else { tr(zh,game_genres[i].zh,game_genres[i].en) };
    let source=str(game_template_name(base,zh)," · ",game_base_seconds(base),tr(zh," 秒","s"));
    let active=market.game_preview.choice==act;
    let _=ui.container(parent,game_option(act,th,active).flex_row().px(11).gap(8).items_center(),
        str(tr(zh,"预览 ","Preview "),name," · ",source)) { u,row =>
        if custom { let _=el_icon(u,row,ICON_SPARKLES,18,th.codex_accent); }
        let _=u.container(row,kgpui::div(uid()).flex_col().flex_1().gap(3).min_w(0).overflow_hidden()) { v,labels =>
            let _=el_text(v,labels,name,14,th.ink_primary,530);
            let _=el_text(v,labels,source,12,th.ink_secondary);
        };
        if custom { let _=el_nowrap(u,row,tr(zh,"自定义","Custom"),13,th.ink_secondary); }
        let _=el_icon(u,row,if active { ICON_CHECK } else { ICON_CHEVRON_DOWN },14,if active { th.codex_accent } else { th.ink_muted });
    };
}

fn build_game_genres(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32,q:const u8[:]) {
    let zh=app.zh_locale;
    let three=market.filter==GAME_GENRES_3D;
    let cols=if width>=610 { 3 } else if width>=410 { 2 } else { 1 };
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(6).h(34).flex_shrink_0()) { u,row =>
        let _=el_pill_btn(u,row,tr(zh,"返回","Back"),0,th,GAME_MARKET_FILTER,false,false,27,tr(zh,"返回游戏模板","Back to game templates"));
        let _=el_label_grow(u,row,tr(zh,"按类型创作","Browse genres"),16,th.ink_primary,550);
        for d in 0..2 {
            let selected=three==(d==1);
            let act=if d==0 { GAME_GENRE_FLAT } else { GAME_GENRE_SPATIAL };
            let label=if d==0 { "2D" } else { "3D" };
            let _=u.container(row,market_chip(act,th,selected,act).accessible(kgpui::Role.Tab).aria_selected(selected),label) { v,chip =>
                let _=el_nowrap(v,chip,label,14,if selected { th.ink_primary } else { th.ink_muted },500);
            };
        }
    };
    let info=tr(zh,"选择类型查看操作和目标。创建后直接试玩，在工作室调整规则或派发任务。",
        "Choose a genre to see its controls. Play immediately, then tune the rules or assign work in Studio.");
    let _=el_text(ui,parent,info,13,th.ink_secondary,400,false);
    let selected=market.game_preview.choice-(if three { 100 } else { 0 });
    if q.len>0 {
        let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().min_w(0).h(62).flex_shrink_0()) { u,row =>
            game_genre_card(u,row,th,zh,three,-1,q);
        };
        if selected==GAME_GENRE_CUSTOM { game_market_preview(ui,parent,app,th,width,game_genre_mode(-1,three,q),-1,q); }
    }
    var hits:i64[>..<]=[];
    for i in game_genres.len { if game_genre_match(i,q) { hits.push(i); } }
    var first:i64=0;
    while first<hits.len {
        let end=min(first+cols,hits.len);
        let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().min_w(0).gap(8).h(60).flex_shrink_0()) { u,row =>
            for j in first..end { game_genre_card(u,row,th,zh,three,hits[j],q); }
        };
        for j in first..end {
            let i=hits[j];
            if selected==GAME_GENRE_CREATE+i { game_market_preview(ui,parent,app,th,width,game_genre_mode(i,three,q),i,q); }
        }
        first+=cols;
    }
}

// Creation is local. Browsing/installing extensions stays in Skills & tools.
fn game_start_paths(ui:kgpui::Elements&,parent:i64,th:Theme,zh:bool,width:f32,q:const u8[:]) {
    let _=ui.child(parent,kgpui::div(uid()).w_full().mt(15).mb(10).h(1).bg(th.border_subtle));
    let _=el_nowrap(ui,parent,tr(zh,"从玩法出发","Start with a concept"),17,th.ink_primary,570);
    let info=if q.len==0 {
        str(tr(zh,"从 ","Choose from "),game_genres.len,tr(zh," 种可玩类型里挑选，或在上方写下自己的创意。每种都能以 2D 或 3D 试玩。"," playable genres in 2D or 3D, or describe your own idea above."))
    } else { str(tr(zh,"选择 2D 或 3D，查看与创意匹配的玩法和操作。","Choose 2D or 3D to preview the gameplay and controls.")) };
    let _=el_text(ui,parent,info,13,th.ink_secondary,400,false);
    let layout=kgpui::div(uid()).min_w(0).w_full().gap(8).pt(8).flex_shrink_0();
    let row=ui.child(parent,if width>=560 { layout.flex_row() } else { layout.flex_col() });
    for d in 0..2 {
        let act=if d==0 { GAME_GENRE_FLAT } else { GAME_GENRE_SPATIAL };
        let title=if d==0 { tr(zh,"2D 游戏","2D game") } else { tr(zh,"3D 游戏","3D game") };
        let tint=if d==0 { c_rgb(0x529cef) } else { c_rgb(0x57bc92) };
        let body=kgpui::div(act).min_w(0).h(76).p(12).flex_row().items_center().gap(11)
            .bg(lerp_rgba(th.bg_surface,tint,0.06)).border_1().border_color(lerp_rgba(th.border,tint,0.15))
            .rounded(13).hover(lerp_rgba(th.bg_surface,tint,0.13)).pressed(th.bg_active).on_click(act);
        let _=ui.container(row,if width>=560 { body.flex_1() } else { body.w_full() },title) { u,card =>
            let _=el_icon(u,card,if d==0 { ICON_CANVAS } else { ICON_MODEL_CUBE },21,tint);
            let _=u.container(card,kgpui::div(uid()).flex_1().min_w(0).flex_col().gap(5).overflow_hidden()) { v,col =>
                let _=el_nowrap(v,col,title,15,th.ink_primary,560);
                let desc=if d==0 { tr(zh,"格斗、平台跳跃、卡牌、经营","Fighters, platformers, cards, sims") }
                    else { tr(zh,"开放世界、探索、竞速、冒险","Open worlds, exploration, racing") };
                let _=el_nowrap(v,col,desc,12,th.ink_secondary);
            };
            let _=el_icon(u,card,ICON_CHEVRON_RIGHT,14,th.ink_muted);
        };
    }
}
