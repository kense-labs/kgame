namespace kgame;
import json;
import os;
import std;
import kgpui;
import src.ui.game_start;

// Titles and goals are project data, never placeholder agents or canned status.
// Cache the four currently visible files. No reads in the frame painter.
struct StudioScene {
    tree:i64= -1, mode:i64= -1, title:Span, goal:Span, intent:Span, design:Span, acceptance:Span, seconds:i64, brief:bool=false,
}

// The brief belongs to the project. Never turn its untrusted lines into
// separate agent jobs. Preserve the custom concept ahead of suggested rules.
fn studio_brief_lines(doc:const u8[:],goal:u8[>..]&,checks:u8[>..]&) {
    var section=0;
    var start=0;
    while start<doc.len {
        var end=start;
        while end<doc.len && doc[end]!='\n' && doc[end]!='\r' { end++; }
        let line=trim_slice(doc[start..end]);
        start=end+1;
        if line.len==0 { continue; }
        if line=="玩家的创意" || line=="Player concept" { section=1; continue; }
        if line=="## 核心机制与目标" || line=="## Mechanics and goals" { section=2; continue; }
        if line=="## 验证" || line=="## Verification" { section=3; continue; }
        if line[0]=='#' { section=0; continue; }
        if section==0 || (section==3 && checks.len>0) || (section<3 && goal.len>0) { continue; }
        var offset=0;
        if section==2 && line.len>=6 && str_starts_with(line,"- **") {
            for i in 4..line.len-1 {
                if line[i]=='*' && line[i+1]=='*' { offset=i+2; break; }
            }
        }
        let body=trim_slice(line[offset..]);
        let limit=utf8_limit(body,if section==3 { 420 } else { 360 });
        for c in body[..limit] {
            if c<32 || c==127 || c=='`' { continue; }
            if section==3 { checks.push(c); } else { goal.push(c); }
        }
        if limit<body.len {
            if section==3 { checks.append("…"); } else { goal.append("…"); }
        }
    }
}

fn studio_scene(app:AppState&,tree:i64,old:StudioScene) -> StudioScene {
    let none=StudioScene {tree:tree,..};
    let wi=find_worktree_idx(app,tree);
    if wi<0 { return none; }
    let dir=str(app.txt(app.worktrees[wi].path));
    var raw:u8[>..]=[];
    if !game_is_project(dir) || !studio_tune_read(str(dir,"/game.json"),raw) || !kgpui::valid_utf8(raw) { return none; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(raw,nodes,decoded);
    if err.len>0 || !root { return none; }
    let mode=play_mode(kar_json_field(root,"mode"));
    let seconds,ok=json::as_i64(json::member(root,"seconds"));
    let rawTitle=kar_json_field(root,"title"); let title=trim_slice(rawTitle);
    let rawGoal=kar_json_field(root,"tagline"); let goal=trim_slice(rawGoal);
    if mode<0 || !ok || seconds<10 || seconds>600 || title.len==0 || goal.len==0 { return none; }
    let name=title[..utf8_limit(title,140)];
    let desc=goal[..utf8_limit(goal,280)];
    // Keep the gameplay controls separate from future design requests.
    var doc:u8[>..]=[];
    let brief=studio_tune_read(str(dir,"/GAME_BRIEF.md"),doc,65536) && kgpui::valid_utf8(doc);
    var intent=arena_empty();
    if brief && doc.len>2 && doc[0]=='#' && doc[1]==' ' {
        var end=2;
        while end<doc.len && doc[end]>=32 { end++; }
        let heading=trim_slice(doc[2..end]);
        let label=heading[..utf8_limit(heading,100)];
        if label.len>0 { intent=if app.txt(old.intent)==label { old.intent } else { app.put_txt(label) }; }
    }
    var design:u8[>..]=[];
    var acceptance:u8[>..]=[];
    if brief { studio_brief_lines(doc,design,acceptance); }
    StudioScene {tree:tree,mode:mode,
        title:if app.txt(old.title)==name { old.title } else { app.put_txt(name) },
        goal:if app.txt(old.goal)==desc { old.goal } else { app.put_txt(desc) },intent:intent,
        design:if app.txt(old.design)==design { old.design } else { app.put_txt(design) },
        acceptance:if app.txt(old.acceptance)==acceptance { old.acceptance } else { app.put_txt(acceptance) },
        seconds:seconds,brief:brief}
}
fn studio_scene_tick(app:AppState&,now:i64) -> bool {
    if app.top_view!=TopView.Crew || !app.crew_studio { app.scene_refresh=0; return false; }
    if app.scene_refresh>now { return false; }
    app.scene_refresh=now+1500;
    var scopes:CrewScope[>..<]=[];
    crew_panels(app,scopes);
    let open=studio_tune.slot;
    if open>=0 && (open>=scopes.len || scopes[open].project!=studio_tune.project ||
        scopes[open].sid!=studio_tune.sid || studio_tree(app,scopes[open])!=studio_tune.tree) { studio_tune_close(); }
    var changed=false;
    for i in scopes.len {
        let old=app.studio_scenes[i];
        let scene=studio_scene(app,studio_tree(app,scopes[i]),old);
        if scene.tree!=old.tree || scene.mode!=old.mode || scene.seconds!=old.seconds || scene.brief!=old.brief ||
            scene.design.start!=old.design.start || scene.acceptance.start!=old.acceptance.start ||
            scene.intent.start!=old.intent.start || scene.title.start!=old.title.start || scene.goal.start!=old.goal.start { changed=true; }
        app.studio_scenes[i]=scene;
    }
    changed
}

fn studio_recipe_text(mode:i64,kind:i64,brief:bool,zh:bool) -> u8[>..] {
    if mode<0 || mode>=game_mode_count() || kind<0 || kind>=3 { return str(""); }
    let focus_zh=["转向惯性、贴礁碰撞与停船距离","惯性漂移和制动距离","起跳响应、边缘起跳宽限与落地缓冲","格挡时机、拳击判定与收招硬直","镜头转向、坡面移动与跳跃落点"];
    let focus_en=["steering inertia, reef collisions and stopping distance","drift and braking distance","jump response, coyote time and landing buffer","guard timing, hit detection and recovery","camera turning, slope movement and landings"];
    let genre=game_mode_genre(mode);
    let focus=if genre>=0 { str(tr(zh,game_genres[genre].zh,game_genres[genre].en),
        tr(zh,"的输入与进度反馈（"," controls and progress ("),game_template_description(mode,zh),tr(zh,"）",")")) }
        else { str(tr(zh,focus_zh[mode],focus_en[mode])) };
    if kind==0 && brief {
        return str(tr(zh,"阅读 GAME_BRIEF.md 和 AGENTS.md，先试玩现有关卡，找出与目标的首个差距并完成改进。保持 KX 与 KRun 兼容，验证胜负和重开，列出试玩步骤。",
            "Read GAME_BRIEF.md and AGENTS.md. Play the existing level and close the first gap between its mechanics and the brief. Keep KX and KRun compatibility. Verify win, loss and restart. Give playtest steps."));
    }
    if kind==0 {
        return str(tr(zh,"围绕","Improve "),focus,tr(zh,"，先复现手感最差的一种情况，调整一处最关键的玩法参数。保留原值，用相同输入比较修改前后的实际表现，给我一条能亲自验证的试玩路线。",
            ". Reproduce the worst case, tune one key parameter and keep the original value. Compare the same input before and after, then give me one playtest route."));
    }
    if kind==1 {
        return str(tr(zh,"只读试玩审查。用固定输入验证","Read-only playtest. Use fixed inputs to test "),focus,
            tr(zh,"和胜负边界。记录最早异常帧、最短复现操作与预期表现。无法实测的部分标为待验证，不修改文件。",
                " and round boundaries. Report the earliest failing tick, shortest reproduction and expected behavior. Flag untested steps. Do not edit files."));
    }
    // Deliberately read-only. The three findings are useful even for a new,
    // unversioned game where every worker would otherwise share one folder.
    return str(tr(zh,"玩法设计 · 只读分析","Game design · Review "),focus,
        tr(zh,"，找出一个最影响手感的细节，给出具体调整前后数值和验收方法。不要改文件。\n关卡设计 · 只读检查新玩家前 30 秒的目标引导和难度曲线，指出最易迷路或失败的位置，画出一条可试玩的替代路线。不要改文件。\n试玩测试 · 用固定输入验证成功、失败和重开，按影响排序列出实际复现步骤和未覆盖项。不要改文件。",
            ". Identify the most important issue and propose a measurable change. Do not edit files.\nLevel design · Trace the first 30 seconds, find the most confusing location, and propose a playable route. Do not edit files.\nQA · Test win, loss and restart with fixed inputs. Rank reproducible issues and list gaps. Do not edit files."));
}

fn studio_recipe_open(app:AppState&,slot:i64,scope:CrewScope,act:i64) -> bool {
    let tree=studio_tree(app,scope);
    let target=studio_target(app,act);
    let scene=app.studio_scenes[slot];
    if target.act!=act || target.project!=scope.project || target.sid!=scope.sid ||
       target.key!=tree || tree!=scene.tree || scene.mode<0 { return false; }
    let kind=act-STUDIO_RECIPE-slot*3;
    let fresh=studio_scene(app,tree,scene);
    if fresh.mode!=scene.mode || fresh.brief!=scene.brief || fresh.design.start!=scene.design.start || fresh.intent.start!=scene.intent.start || fresh.acceptance.start!=scene.acceptance.start { app.scene_refresh=0; return false; }
    var text=studio_recipe_text(scene.mode,kind,scene.brief,app.zh_locale);
    if scene.brief && kind==1 {
        text=str(tr(app.zh_locale,"只读验收。读取 GAME_BRIEF.md，对照当前游戏逐项检查目标机制、胜负与重开。区分已实测、缺失、无法验证的行为，附最短操作步骤。基础原型通过测试不代表目标玩法完成。不要改文件。",
            "Read-only acceptance test. Compare the game with GAME_BRIEF.md. Check the requested mechanics, outcomes and restart. List tested, missing and unverified behavior with minimal repro steps. Verify the actual target beyond the base smoke test. Do not edit files."));
    }
    if text.len==0 || !studio_open(app,slot,scope,tree,CrewItem {..},false) { return false; }
    // QA and team reviews need the exact playable build, including uncommitted files.
    app.studio_edit.local_only=kind!=0 || scene.brief;
    editor_set(ED_STUDIO,text);
    true
}

fn studio_scene_card(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,slot:i64,scope:CrewScope,width:f32,empty:bool) {
    let zh=app.zh_locale;
    let scene=app.studio_scenes[slot];
    let base=scene.mode;
    let narrow=width<560;
    let tall=empty && width>=720;
    let art:f32=if tall { 256 } else if width>=610 { 156 } else { 110 };
    let h=art*9/16;
    let tint=c_rgb(game_scene_tint(base));
    let bg=lerp_rgba(th.bg_surface,tint,if th.dark { 0.14 } else { 0.09 });
    let fill=kgpui::linear_gradient(105,bg,lerp_rgba(th.bg_surface,th.bg_canvas,0.28));
    let _=ui.container(parent,kgpui::div(uid()).w_full().min_w(0).flex_col().p(12).gap(12)
        .rounded(13).bg(fill).flex_shrink_0().overflow_hidden()) { u,box =>
        let _=u.container(box,kgpui::div(uid()).flex_row().items_center().gap(if narrow { 12 } else { 20 }).w_full().min_w(0)) { v,main =>
            if width>=300 { game_scene(v,main,base,art,h); }
            let _=v.container(main,kgpui::div(uid()).flex_1().min_w(0).flex_col().gap(if tall { 9 } else { 5 })) { w,info =>
                let genre=game_mode_genre(base);
                let label=if genre>=0 { tr(zh,game_genres[genre].zh,game_genres[genre].en) } else { "" };
                let meta=str(if game_mode_three(base) { "3D" } else { "2D" },if genre>=0 { " · " } else { "" },label,"   ·   ",scene.seconds,tr(zh," 秒"," s"));
                let _=el_text(w,info,meta,12,th.ink_secondary,480);
                let _=el_text(w,info,app.txt(crew_line(app,scene.title)),if tall { 23 } else { 17 },th.ink_primary,580);
                if !narrow { let _=el_text(w,info,app.txt(crew_line(app,scene.goal)),13,th.ink_secondary,400,false); }
                if tall && genre<0 { game_base_controls(w,info,th,zh,base); }
            };
        };
        if narrow && empty { let _=el_text(u,box,app.txt(crew_line(app,scene.goal)),13,th.ink_secondary,400,false); }
        if scene.brief {
            let title=if scene.intent.len>0 { app.txt(scene.intent) } else { "GAME_BRIEF.md" };
            let _=u.container(box,kgpui::div(uid()).w_full().min_w(0).flex_col().pt(10).gap(5).border_t(1).border_color(th.border_subtle)) { v,brief =>
                let _=el_text(v,brief,str(tr(zh,"制作目标   ·   ","Design goal   ·   "),title),14,th.ink_primary,560);
                if scene.design.len>0 { let _=el_text(v,brief,app.txt(scene.design),14,th.ink_primary,418,false); }
                if scene.acceptance.len>0 && !narrow {
                    let _=el_text(v,brief,str(tr(zh,"验收   ","Verify   "),app.txt(scene.acceptance)),13,th.ink_secondary,400,false);
                }
            };
        }
        if app.studio_edit.slot<0 {
            let _=u.container(box,kgpui::div(uid()).flex_row().flex_wrap().w_full().gap(6).items_center()) { v,actions =>
                let labels=[if scene.brief { tr(zh,"按简报改进","Refine from brief") } else { tr(zh,"打磨手感","Tune controls") },
                    if scene.brief { tr(zh,"验收玩法","Verify mechanics") } else { tr(zh,"排查问题","Look for bugs") },tr(zh,"小队评审","Team review")];
                let icons=[ICON_CROSSHAIR,ICON_BUG,ICON_FORK];
                for j in labels.len {
                    let act=STUDIO_RECIPE+slot*3+j;
                    app.studio_targets.push(StudioTarget {act,scope.project,scope.sid,scene.tree});
                    let _=el_pill_btn(v,actions,labels[j],if width<450 { 0 } else { icons[j] },th,act,false,false,28,labels[j],act);
                }
            };
        }
    };
}

// A test result lives with the project it ran against. A different branch
// or a reused panel must never inherit an old green check.
fn studio_audit_card(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,slot:i64,scope:CrewScope,tree:i64,width:f32) {
    let r=app.play_reports[slot];
    if !audit_bound(app,r,tree,scope) { return; }
    let zh=app.zh_locale;
    let narrow=width<445;
    let ok=r.total>0 && r.passed==r.total;
    let words=if r.pending { tr(zh,"正在试玩","Playtesting") } else if r.total==0 { tr(zh,"未完成","Incomplete") }
        else { tr(zh,"上次试玩","Last run") };
    let tint=if r.pending { th.ink_secondary } else if ok { lerp_rgba(c_rgb(0x25be83),th.ink_primary,0.25) } else { th.needs_you };
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0().gap(7).p(11).rounded(12)
        .bg(lerp_rgba(th.bg_surface,tint,0.059)).border_1().border_color(lerp_rgba(th.border,tint,0.2))) { u,box =>
        let _=u.container(box,kgpui::div(uid()).flex_row().w_full().h(24).min_w(0).gap(6).items_center()) { v,row =>
            let _=el_icon(v,row,if r.pending { ICON_PLAY } else if ok { ICON_CHECKS } else { ICON_BUG },15,tint);
            let _=el_label_grow(v,row,words,13,th.ink_primary,550);
            if r.total>0 { let _=el_nowrap(v,row,str(r.passed," / ",r.total),13,tint,550); }
            if !r.pending && app.studio_edit.slot<0 {
                let hide=AUDIT_HIDE+slot;
                app.studio_targets.push(StudioTarget {hide,scope.project,scope.sid,tree});
                let _=el_icon_btn(v,row,ICON_CLOSE,th,hide,false,24,13,tr(zh,"收起报告","Dismiss report"),hide);
            }
        };
        if r.pending || ok {
            let _=el_text(u,box,tr(zh,"操作   ·   目标进度   ·   同输入复现   ·   结算和重开","Controls   ·   Progress   ·   Repeatability   ·   End and restart"),12,th.ink_secondary,400,false);
        }
        if !r.pending {
            if ok && r.mode>=0 && r.mode<game_template_ids.len && r.tick>0 {
                let keys=if r.mode==4 { "W" } else if r.mode==2 || r.mode==3 { "D + Space" } else { "D" };
                let first=str(tr(zh,"持续按住 ","Held "),keys,tr(zh,"，在 "," · first point by "),mark_time(r.tick),
                    tr(zh," 检测到首次得分。","."));
                let _=el_text(u,box,first,13,th.ink_primary,450,false);
            } else { let _=el_text(u,box,app.txt(r.summary),12,th.ink_secondary,400,false); }
            if app.studio_edit.slot<0 {
                let _=u.container(box,kgpui::div(uid()).flex_row().w_full().flex_wrap().items_center().gap(6)) { v,row =>
                    if !ok && r.total>0 && studio_tune.slot<0 {
                        let fix=AUDIT_REPAIR+slot;
                        app.studio_targets.push(StudioTarget {fix,scope.project,scope.sid,tree});
                        let label=tr(zh,"起草排查任务","Draft investigation");
                        let _=el_pill_btn(v,row,label,0,th,fix,true,false,26,label,fix);
                    }
                    let copy=AUDIT_MCP+slot;
                    app.studio_targets.push(StudioTarget {copy,scope.project,scope.sid,tree});
                    let label=tr(zh,"复制 MCP 配置","Copy MCP config");
                    let _=el_pill_btn(v,row,label,if narrow { 0 } else { ICON_COPY },th,copy,false,false,26,label,copy);
                };
            }
        }
    };
}
