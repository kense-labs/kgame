namespace kgame;
import kgpui;
import std;
import math;

// Keep the saved marketplace and imported source indices stable.
let GAME_MARKET_ONLY:i64= -1;
let GAME_MARKET_FILTER:i64=88500055;
let GAME_MARKET_CREATE:i64=88500090;
let GAME_MARKET_INSTALL:i64=88500060;
let GAME_MARKET_LOAD:i64=88500070;
let GAME_MARKET_MANAGE:i64=88500080;

fn game_market_match(i:i64,template:bool,q:const u8[:]) -> bool {
    if q.len==0 || str_contains_ci("游戏制作 Game development",q) { return true; }
    if template {
        return str_contains_ci("游戏模板 Game templates",q) || str_contains_ci(game_template_ids[i],q) ||
            str_contains_ci(if i==4 { "3D" } else { "2D" },q) ||
            str_contains_ci(game_template_name(i,true),q) || str_contains_ci(game_template_name(i,false),q) ||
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

fn game_market_action(app:AppState&,act:i64,now:i64) -> bool {
    if act==GAME_MARKET_FILTER {
        market.filter=GAME_MARKET_ONLY;
        market.expanded=0;
        app.reset_changes_scroll=true;
        return true;
    }
    if act==GAME_GENRE_OPEN || act==GAME_GENRE_FLAT || act==GAME_GENRE_SPATIAL {
        if act==GAME_GENRE_OPEN {
            if market.filter!=GAME_MARKET_ONLY && market.filter!=0 { return false; }
        } else if !game_genre_library() { return false; }
        let three=act==GAME_GENRE_SPATIAL || (act==GAME_GENRE_OPEN && str_contains_ci(market.query,"3D"));
        market.filter=if three { GAME_GENRES_3D } else { GAME_GENRES_2D };
        market.expanded=0;
        app.reset_changes_scroll=true;
        return true;
    }
    if market.filter!=GAME_MARKET_ONLY && market.filter!=0 { return false; }
    let q=trim_slice(market.query);
    if act>=GAME_MARKET_CREATE && act<GAME_MARKET_CREATE+game_template_ids.len {
        let i=act-GAME_MARKET_CREATE;
        return game_market_match(i,true,q) && game_create(app,i,now);
    }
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

// A two-pixel grid keeps the icons sharp at both 1x and 2x display scales.
let game_market_tiles=[
    ["......222.....","......22......",".....11.......","....111.1.....",
     "...1111.11....","..11111.111...","......1.......","..22222222222.",
     "...222222222..","....3333333...","444...444...44","...444...444..",
     ".11....11.....","....44....444."],
    ["...1..........","..111.........","...1.2222.....","....223332..11",
     "...2233333211.","...23333311...","...333311133..","...331113333..",
     "..111333333...","111.3333344...","....333344....",".....4444..1..",
     "..........111.","...........1.."],
    ["..........11..",".222....3221..",".1222..32221..","..1222.2221...",
     "...1333221....","......3.......","......3.......","......3.......",
     "..2222222222..",".111111111111.","..4344434434..","..4443444444..",
     "...44444444...","....44..44...."],
    ["..............",".....3333.....","...3322223....","..322222223...",
     "..321212123...",".3222222223...",".32222333333..",".32223222223..",
     "..322233333...","...3333333....","...4111114....","...4111114....",
     "...4444444....",".............."],
    ["..............","..........22..","....1....2222.","...111....22..",
     "..11121.......","..112221..1...",".1133322.111..","1133333211111.",
     "13343333333411","33443333334433","34444433344443","44444444444444",
     "..2222....22..",".....22222...."]
];
let game_market_palette=[
    [0x155476,0xfff9df,0xffb45e,0xef7864,0x54e3e2],
    [0x34326a,0xffec9c,0xddceff,0xaa90ff,0x8161dc],
    [0x184639,0x66c688,0xd3fa7b,0x88de70,0xe39857],
    [0x522442,0xfff1c8,0xff9961,0xf54a65,0xbb638e],
    [0x19516d,0xf7f8fd,0xffdc8e,0x72cea3,0x328d85]
];

fn game_market_icon(ui:kgpui::Elements&,parent:i64,i:i64) {
    let palette=game_market_palette[i];
    let _=ui.container(parent,kgpui::div(uid()).size(36).rounded(9).flex_shrink_0().bg(c_rgb(palette[0]))) { u,box =>
        for y in game_market_tiles[i].len {
            let line=game_market_tiles[i][y];
            var x:i64=0;
            while x<line.len {
                let start=x;
                let ch=line[x];
                x++;
                while x<line.len && line[x]==ch { x++; }
                if ch=='.' { continue; }
                let _=u.child(box,kgpui::div(uid()).absolute().left(4+2*start).top(4+2*y)
                    .w((x-start)*2).h(2).bg(c_rgb(palette[ch-'0'])));
            }
        }
    };
}

fn game_market_template(ui:kgpui::Elements&,parent:i64,th:Theme,zh:bool,i:i64,compact:bool) {
    let name=game_template_name(i,zh);
    let desc=game_template_description(i,zh);
    let tone=c_rgb(game_market_palette[i][3]);
    let id=GAME_MARKET_CREATE+i;
    let _=ui.container(parent,kgpui::div(id).flex_col().flex_1().min_w(0).justify_center().gap(8).px(12).rounded(12)
        .border_1().border_color(lerp_rgba(th.border_subtle,tone,0.22))
        .bg(lerp_rgba(th.bg_surface,tone,if th.dark { 0.09 } else { 0.06 }))
        .hover(lerp_rgba(th.bg_surface,tone,0.18)).pressed(th.bg_active).focus_visible(th.focus_ring)
        .accessible(kgpui::Role.Button).on_click(id),str(tr(zh,"创建游戏 ","Create game "),name)) { u,card =>
        let _=u.container(card,kgpui::div(uid()).flex_row().items_center().gap(9).min_w(0).w_full()) { v,row =>
            game_market_icon(v,row,i);
            let _=v.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w,labels =>
                let _=el_text(w,labels,name,14,th.ink_primary,550);
                if compact { let _=el_text(w,labels,desc,13,th.ink_secondary); }
            };
            let _=el_nowrap(v,row,tr(zh,"创建","Create"),13,th.ink_primary,500);
        };
        if !compact { let _=el_text(u,card,desc,13,th.ink_secondary,400,false); }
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
    if templates.len>0 || matches>0 || market.filter==GAME_MARKET_ONLY {
        let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().h(34).px(6).gap(10).flex_shrink_0()) { u,row =>
            let heading=if templates.len>0 { tr(zh,"游戏模板","Game templates") }
                else if matches>0 { tr(zh,"游戏类型","Game genres") } else { tr(zh,"自定义玩法","Custom game") };
            let _=el_label_grow(u,row,heading,16,th.ink_primary,550);
            if !compact && q.len==0 { let _=el_nowrap(u,row,tr(zh,"在当前工作区创建独立文件夹","Creates a new folder in this workspace"),13,th.ink_muted); }
            let label=if matches>0 { str(tr(zh,"浏览匹配类型","Matching genres")," · ",matches) }
                else { str(tr(zh,"按类型创建","Create by genre")) };
            let _=el_pill_btn(u,row,label,ICON_MODEL_CUBE,th,GAME_GENRE_OPEN,false,true,28,"Create by genre",GAME_GENRE_OPEN);
        };
        let cols=if compact { 1 } else { 3 };
        var first:i64=0;
        while first<templates.len {
            let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().min_w(0).gap(10).h(if compact { 65 } else { 106 }).flex_shrink_0()) { u,row =>
                for j in first..min(templates.len,first+cols) { game_market_template(u,row,th,zh,templates[j],compact); }
            };
            first+=cols;
        }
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
    let base=game_genre_base(i,three,q);
    let custom=i<0;
    let act=(if custom { GAME_GENRE_CUSTOM } else { GAME_GENRE_CREATE+i })+(if three { 100 } else { 0 });
    let name=if custom { q } else { tr(zh,game_genres[i].zh,game_genres[i].en) };
    let source=str(tr(zh,"基于 ","Base · "),game_template_name(base,zh));
    let tone=c_rgb(game_market_palette[base][3]);
    let _=ui.container(parent,kgpui::div(act).flex_row().flex_1().min_w(0).px(11).gap(8).items_center().rounded(10)
        .border_1().border_color(if custom { th.codex_accent_border } else { th.border_subtle })
        .bg(if custom { th.codex_accent_soft } else { th.bg_surface }).hover(lerp_rgba(th.bg_surface,tone,0.16))
        .pressed(th.bg_active).focus_visible(th.focus_ring).accessible(kgpui::Role.Button).on_click(act),
        str(tr(zh,"创建 ","Create "),name," · ",source)) { u,row =>
        if custom { let _=el_icon(u,row,ICON_SPARKLES,20,th.codex_accent); }
        let _=u.container(row,kgpui::div(uid()).flex_col().flex_1().gap(3).min_w(0).overflow_hidden()) { v,labels =>
            let _=el_text(v,labels,name,14,th.ink_primary,500);
            let _=el_text(v,labels,source,12,th.ink_muted);
        };
        if custom { let _=el_nowrap(u,row,tr(zh,"创建自定义游戏","Create custom game"),13,th.ink_primary,500); }
        else { let _=el_icon(u,row,ICON_PLUS,15,th.ink_muted); }
    };
}

fn build_game_genres(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32,q:const u8[:]) {
    let zh=app.zh_locale;
    let three=market.filter==GAME_GENRES_3D;
    let cols=if width>=610 { 3 } else if width>=410 { 2 } else { 1 };
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(6).h(34).flex_shrink_0()) { u,row =>
        let _=el_pill_btn(u,row,tr(zh,"返回","Back"),0,th,GAME_MARKET_FILTER,false,false,27,"Back to game templates");
        let _=el_label_grow(u,row,tr(zh,"按类型创建","Create by genre"),16,th.ink_primary,550);
        for d in 0..2 {
            let selected=three==(d==1);
            let act=if d==0 { GAME_GENRE_FLAT } else { GAME_GENRE_SPATIAL };
            let label=if d==0 { "2D" } else { "3D" };
            let _=u.container(row,market_chip(act,th,selected,act).accessible(kgpui::Role.Tab).aria_selected(selected),label) { v,chip =>
                let _=el_nowrap(v,chip,label,14,if selected { th.ink_primary } else { th.ink_muted },500);
            };
        }
    };
    let _=el_text(ui,parent,tr(zh,"选择类型，或在上方输入混合玩法。点击卡片创建可玩原型、创作简报和对话草稿。","Choose a genre or type a combination above. Each card creates a playable base, a design brief and a chat draft."),13,th.ink_secondary,400,false);
    if q.len>0 {
        let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().min_w(0).h(62).flex_shrink_0()) { u,row =>
            game_genre_card(u,row,th,zh,three,-1,q);
        };
    }
    var hits:i64[>..<]=[];
    for i in game_genres.len { if game_genre_match(i,q) { hits.push(i); } }
    var first:i64=0;
    while first<hits.len {
        let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().min_w(0).gap(8).h(60).flex_shrink_0()) { u,row =>
            for j in first..min(first+cols,hits.len) { game_genre_card(u,row,th,zh,three,hits[j],q); }
        };
        first+=cols;
    }
}
