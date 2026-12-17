import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kgame from "..";

fn check(ok:bool,label:const u8[:]) {
    if !ok { abort(label); }
}

let sample="{\"mode\":\"tide\",\"tick\":4,\"seconds\":75,\"x\":120,\"y\":430,\"score\":0,\"life\":3,\"mask\":2,\"trace\":\"D → 120\",\"replay\":{\"startState\":[0,80,430,0,0,0,3,0,2],\"steps\":[[2,4]],\"endState\":[4,120,430,10,0,0,3,0,0]}}";

fn decoding() {
    var app=kgame::AppState {..};
    let link=kgame::PlayLink {tree:12,project:2,sid:22,..};
    var full=str(sample);
    while full.len<8192 { full.push(' '); }
    let first=kgame::play_mark_decode(app,link,full);
    check(first.id>0 && first.tree==12 && first.project==2 && first.sid==22 && first.tick==4 &&
        first.mode==0 && first.mask==2 && app.txt(first.raw)==full && app.txt(first.trace)=="D → 120" &&
        kgame::mark_time(4)=="00:00.20","8192-byte recording and parent-owned destination");
    full.push(' ');
    let size=app.arena_bytes.len;
    check(kgame::play_mark_decode(app,link,full).id<0 && kgame::play_mark_decode(app,link,"\xff").id<0 &&
        kgame::play_mark_decode(app,link,"{}").id<0,"oversized, invalid UTF-8 and incomplete markers");
    let start="{\"seconds\":10,\"x\":0,\"y\":430,\"score\":0,\"life\":3,";
    for tail in ["\"mode\":\"bad\",\"tick\":1,\"mask\":1", "\"mode\":\"duel\",\"tick\":201,\"mask\":1",
        "\"mode\":\"orbit\",\"tick\":-1,\"mask\":0", "\"mode\":\"tide\",\"tick\":0,\"mask\":32",
        "\"mode\":\"tide\",\"tick\":0,\"mask\":1,\"trace\":\"a\\nb\""] {
        check(kgame::play_mark_decode(app,link,str(start,tail,"}")).id<0,"invalid metadata rejected");
    }
    check(app.play_serial==first.id && size==app.arena_bytes.len,"failed reads allocate no marker");
    let mark=kgame::play_mark_decode(app,link,"{\"mode\":\"3d-card-game\",\"tick\":4,\"mask\":16,\"seconds\":180,\"score\":6,\"life\":101,\"x\":409600,\"y\":0}");
    check(mark.mode==12 && mark.target==10 && kgame::mark_metrics(mark,false)=="Progress 6 / 10" &&
        kgame::str_contains_ci(kgame::mark_prompt(app,mark),"3d-card-game") && kgame::mark_location(mark).len==0,
        "card replay keeps progress without treating the hand as coordinates or lives");
    let large=kgame::play_mark_decode(app,link,"{\"mode\":\"2d-idle\",\"tick\":46,\"mask\":0,\"seconds\":90,\"score\":404,\"target\":1010}");
    check(large.id>0 && kgame::mark_metrics(large,false)=="Progress 404 / 1010","large creator-defined targets survive the inbox");
    kgame::play_queue(app,first);
    for i in 1..kgame::PLAY_MARK_LIMIT { kgame::play_queue(app,kgame::play_mark_decode(app,link,sample)); }
    app.studio_edit.mark=first.id;
    let second=app.play_marks[1].id;
    kgame::play_queue(app,kgame::play_mark_decode(app,link,sample));
    check(app.play_marks.len==kgame::PLAY_MARK_LIMIT && app.play_marks[0].id==first.id &&
        kgame::play_mark_idx(app,second)<0 && app.play_selected==app.play_serial,"FIFO keeps the marker being edited");
    app.studio_edit.mark= -1;
    kgame::play_queue(app,kgame::play_mark_decode(app,link,sample));
    check(kgame::play_mark_idx(app,first.id)<0 && kgame::play_remove(app,app.play_selected) &&
        app.play_selected==app.play_serial-1,"normal FIFO and previous selection after removal");
}

fn briefs() {
    for zh in [true,false] {
        for i in kgame::game_genres.len {
            let doc=kgame::game_genre_brief(i,false,"",zh);
            var goal:u8[>..]=[];
            var verify:u8[>..]=[];
            kgame::studio_brief_lines(doc,goal,verify);
            let g=kgame::game_genres[i];
            check(goal==kgame::tr(zh,g.design_zh,g.design_en) && verify.len>0,"goal and verification come from the chosen game");
        }
        let mixed=kgame::game_genre_brief(-1,true,"卡牌 + 竞速",zh);
        var concept:u8[>..]=[];
        var checks:u8[>..]=[];
        kgame::studio_brief_lines(mixed,concept,checks);
        check(kgame::str_contains_ci(concept,"卡牌 + 竞速") && checks.len>0,"a creator's concept comes before the default rules");
    }
}

fn recipes() {
    for zh in [true,false] {
        for mode in kgame::game_mode_count() {
            var p=kgame::TaskPreview {studio:true,..};
            let team=kgame::studio_recipe_text(mode,2,false,zh);
            check(kgame::task_parse_lines(p,team,zh).len==0 && p.count==3,"three separate review assignments");
            kgame::editor_set(kgame::ED_STUDIO,team);
            for i in 3 {
                check(kgame::str_contains_ci(kgame::task_line(p,i),kgame::tr(zh,"不要改文件","Do not edit files")),
                    "each independent review is read-only");
            }
            let brief=kgame::studio_recipe_text(mode,0,true,zh);
            check(kgame::str_contains_ci(brief,"GAME_BRIEF.md") && kgame::task_parse_lines(p,brief,zh).len==0 &&
                p.count==1,"single build task for a genre brief");
        }
    }
    kgame::editor_set(kgame::ED_STUDIO,"");
}

fn main() {
    kgame::init_editors();
    decoding();
    briefs();
    recipes();
    let root=str("/private/tmp/kgame-playtest-",getpid(),"-",time_ns());
    let dir=str(root,"/game");
    let bin=str(root,"/codex");
    check(make_dir(root) && chmod(root,448) && make_dir(dir),"private test project");
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    defer { let _=kgame::run_cmd_sync(["/bin/rm","-rf","--",root],"/",out,err,3000); }
    let fifo=str(root,"/mark.json");
    var name=str(fifo,"\0");
    check(kgame::codex_mkfifo(name[0],384)==0 && !kgame::market_read_regular(fifo,8192,out),"reject named pipe without blocking");
    // Local test transport only. Nothing is sent to a provider.
    check(write_file(str(dir,"/game.k"),"// fixture") && write_file(str(dir,"/game.json"),kgame::game_modes[0]) &&
        write_file(bin,"#!/bin/sh\nexec /bin/sleep 10\n") && chmod(bin,448),"private game and CLI fixture");
    var cid:u8[>..]=[];
    check(kgame::kar_create_chat(root,"Codex CLI",bin,dir,"test-model",cid),"saved chat");
    var app=kgame::AppState {active_project_id:2,active_worktree_id:12,..};
    app.kar_store_dir=app.put_txt(root);
    app.provider_cfg.models[7]=app.put_txt("test-model");
    app.runtimes.push(kgame::DetectedRuntime {backend_id:7,available:true,bin_path:app.put_txt(bin),
        cli_status:kgame::CliStatus.SignedIn,..});
    let branch=app.put_txt("gameplay");
    let path=app.put_txt(dir);
    app.projects.push(kgame::ProjectInfo {id:2,name:app.put_txt("Island"),path:path,..});
    app.worktrees.push(kgame::WorktreeInfo {id:12,project_id:2,branch:branch,path:path,..});
    app.sessions.push(kgame::SessionInfo {id:22,worktree_id:12,kar_chat_id:app.put_txt(cid),
        provider:kgame::ProviderKind.CodexCli,model:app.put_txt("test-model"),
        permission:kgame::PermissionMode.AskBeforeEdits,worked_secs:3,..});
    let link=kgame::play_binding(app,12,22);
    let mark=kgame::play_mark_decode(app,link,sample);
    kgame::play_queue(app,mark);
    kgame::play_show_inbox(app);
    for act in [kgame::MARK_DRAFT,kgame::MARK_AGENT] {
        app.studio_targets.push(kgame::StudioTarget {act,2,22,mark.id});
    }
    check(kgame::mark_bound(app,mark) && kgame::handle_action(app,kgame::MARK_DRAFT,1) &&
        app.studio_edit.mark==mark.id && kgame::str_contains_ci(kgame::ed_studio.text,"tick 4") &&
        app.streams.len==0 && app.messages.len==0,"marker opens a local draft only");
    let edited="Review controls\nRetest the same four ticks.";
    kgame::editor_set(kgame::ED_STUDIO,edited);
    check(kgame::handle_action(app,kgame::STUDIO_SUBMIT,2) && app.studio_edit.review &&
        app.studio_edit.draft.count==1 && !app.studio_edit.draft.isolated &&
        kgame::task_line(app.studio_edit.draft,0)==edited,"multi-line marker feedback remains one task");
    app.worktrees[0].branch=app.put_txt("other");
    check(kgame::handle_action(app,kgame::STUDIO_SUBMIT,3) && app.studio_edit.issue.len>0 &&
        !app.play_marks[0].sent && app.streams.len==0 && kgame::ed_studio.text==edited &&
        kgame::studio_dismiss(app) && !kgame::handle_action(app,kgame::MARK_AGENT,4),"changed branch blocks new and pending feedback");
    app.worktrees[0].branch=branch;
    check(kgame::handle_action(app,kgame::MARK_AGENT,5) && app.studio_edit.draft.owner==22,"original agent binding");
    check(kgame::handle_action(app,kgame::STUDIO_ATTACH_REPLAY,5) && kgame::str_contains_ci(kgame::ed_studio.text,sample) &&
        !kgame::handle_action(app,kgame::STUDIO_ATTACH_REPLAY,5) && app.streams.len==0,"replay attachment requires review");
    kgame::editor_set(kgame::ED_STUDIO,"Retest from spawn");
    check(kgame::handle_action(app,kgame::STUDIO_SUBMIT,6) && app.streams.len==1 &&
        app.txt(app.streams[0].prompt_text)=="Retest from spawn" && app.play_marks.len==1 &&
        app.play_marks[0].sent && app.txt(app.play_marks[0].raw)==sample && app.play_inbox &&
        kgame::studio_stop(app,22,7),"successful feedback keeps the replay for comparison");
    write_stdout("PASS playtest marker validation, queue, review, branch binding and replay retention\n");
}
