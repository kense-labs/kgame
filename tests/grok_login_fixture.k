namespace grok_login_fixture;
import kgame;
import os;
import std;

fn require(ok:bool,msg:const u8[:]) { if !ok { abort(msg); } }

fn settle(app:kgame::AppState&) {
    for i in 0..300 {
        let _=kgame::provider_login_tick(app,1000+10*i);
        if !kgame::provider_login_busy() { return; }
        sleep_ms(10);
    }
    abort("Grok fixture did not settle");
}

// Exercise the exact no-prompt metadata protocols, then a normal request
// to the same isolated executable. No real credentials or services.
fn test_live_models(store:const u8[:]) {
    let dir=str(store,"/CLI models");
    require(make_dir(dir),"create model probe directory");
    defer kgame::provider_login_stop();
    let script=str("#!/bin/sh\nset -eu\n",
        "case \"$1\" in\n",
        "  login|auth) [ \"$2\" = status ] && exit 0; exit 1 ;;\n",
        "  debug) [ \"$2\" = models ] && [ \"$PWD\" = / ] || exit 3\n",
        "    [ ! -f \"$0.failed\" ] || exit 1\n",
        "    echo '{\"models\":[{\"slug\":\"not-visible\",\"visibility\":\"hide\"},{\"slug\":\"Team-B\",\"priority\":2,\"display_name\":\"Beta\",\"visibility\":\"list\"},{\"slug\":\"Team-A\",\"priority\":1,\"visibility\":\"list\",\"instructions\":\"not-for-chat\"}]}' ;;\n",
        "  -p) [ \"$2\" = --input-format ] && [ \"$3\" = stream-json ] && [ \"$PWD\" = / ] || exit 3\n",
        "    read -r init; case \"$init\" in *control_request*initialize*) ;; *) exit 4 ;; esac\n",
        "    if read -r extra; then exit 5; fi\n",
        "    if [ -f \"$0.failed\" ]; then echo '{'; exit 0; fi\n",
        "    echo '{\"type\":\"system\",\"account\":\"not-for-chat\"}'\n",
        "    echo '{\"type\":\"control_response\",\"response\":{\"subtype\":\"success\",\"request_id\":\"kgame\",\"response\":{\"models\":[{\"value\":\"default\",\"displayName\":\"Recommended\"},{\"value\":\"Team-B\",\"displayName\":\"Beta\"},{\"value\":\"Team-B\"},{\"value\":\"-bad\"}]}}}' ;;\n",
        "  --model) [ \"$2\" = Team-B ] && [ \"$4\" = offline ] || exit 6\n",
        "    echo '{\"type\":\"result\",\"session_id\":\"fixture\",\"result\":\"verified\"}' ;;\n",
        "  app-server) read -r init; echo '{\"id\":1,\"result\":{}}'\n",
        "    read -r ready; read -r open; case \"$open\" in *thread/start*Team-B*) ;; *) exit 7 ;; esac\n",
        "    echo '{\"id\":2,\"result\":{\"thread\":{\"id\":\"fixture\"}}}'\n",
        "    read -r turn; case \"$turn\" in *turn/start*offline*) ;; *) exit 8 ;; esac\n",
        "    echo '{\"id\":3,\"result\":{\"turn\":{\"id\":\"turn\"}}}'\n",
        "    echo '{\"method\":\"item/completed\",\"params\":{\"threadId\":\"fixture\",\"item\":{\"type\":\"agentMessage\",\"text\":\"verified\"}}}'\n",
        "    echo '{\"method\":\"turn/completed\",\"params\":{\"threadId\":\"fixture\",\"turn\":{\"status\":\"completed\"}}}' ;;\n",
        "  *) exit 9 ;;\nesac\n");
    for b in 6..8 {
        let exe=str(dir,"/",kgame::provider_cli_name(b));
        require(write_file(exe,script) && chmod(exe,448),"write model probe");
        var app=kgame::AppState {..};
        app.enabled_clis=1<<(b-6);
        app.active_worktree_id=3;
        app.kar_store_dir=app.put_txt(dir);
        app.runtimes.push(kgame::DetectedRuntime {backend_id:b,bin_path:app.put_txt(exe),cli_status:kgame::CliStatus.Pending,..});
        app.sessions.push(kgame::SessionInfo {id:212,worktree_id:3,provider:kgame::backend_to_provider(b),
            model:app.put_txt(kgame::backend_default_model(b)),permission:kgame::PermissionMode.FullAccess,..});
        let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Test",kgame::backend_to_provider(b),212,-1);
        settle(app);
        let expected=if b==6 { "default" } else { "Team-A" };
        let slot=if b==6 { kgame::MODEL_CLAUDE_FIRST+1 } else { kgame::MODEL_CODEX_FIRST+1 };
        require(kgame::model_configured(app,b) && kgame::configured_model(app,b)==expected &&
            kgame::settings_model_matches(app,slot,"beta") && kgame::settings_model_id(app,slot)=="Team-B" &&
            !kgame::str_contains_ci(app.arena_bytes,"not-visible") && !kgame::str_contains_ci(app.arena_bytes,"not-for-chat"),
            "catalogue, priority, login or metadata isolation");
        kgame::begin_model_menu(app);
        require(app.model_menu.count==2 && kgame::choose_model(app,212,b,kgame::settings_model_id(app,slot),2000),
            "discover and choose a real CLI slug");
        require(write_file(str(exe,".failed"),"1") && kgame::settings_refresh_models(app,2100),"start offline refresh");
        settle(app);
        require(kgame::model_configured(app,b) && kgame::settings_model_id(app,slot)=="Team-B" &&
            kgame::menu_model(app,212,b)=="Team-B" && kgame::run_assistant_turn(app,212,"offline",dir,2200),
            "failed refresh discarded selection or login");
        for i in 0..300 {
            let _=kgame::poll_ai_stream(app,2201+i*10);
            if app.streams.len==0 { break; }
            sleep_ms(5);
        }
        require(app.streams.len==0 && app.sessions[0].status==kgame::AgentStatus.Ready &&
            app.messages.len>0 && app.txt(app.messages[app.messages.len-1].body)=="verified",
            "selected CLI model did not reach a completed turn");
    }
    kgame::out_line("PASS live Claude/Codex probe protocols, offline refresh and selected models through a local turn");
}

fn test_grok_login(store:const u8[:]) {
    test_live_models(store);
    let b=kgame::GROK_BACKEND;
    var banner=kgame::CliLoginJob {..};
    kgame::grok_status_bytes(banner,"You are log");
    kgame::grok_status_bytes(banner,"ged in with ");
    require(kgame::grok_status_code(banner,0)<0,"Grok accepted a partial banner");
    kgame::grok_status_bytes(banner,"a test account");
    require(kgame::grok_status_code(banner,0)<0,"Grok accepted a truncated account line");
    kgame::grok_status_bytes(banner,".\r\n\nDefault model: grok-4.6\n");
    require(kgame::grok_status_code(banner,0)==0 && kgame::grok_status_code(banner,1)<0,
        "Grok split banner or nonzero exit");
    for text in ["","Default model: grok-4.6","You are using XAI_API_KEY.",
        "Warning\nYou are logged in with a test account."] {
        var unknown=kgame::CliLoginJob {..};
        kgame::grok_status_bytes(unknown,text);
        require(kgame::grok_status_code(unknown,0)<0,"Grok accepted an unknown status");
    }

    // Only run the exact script we just wrote, even if a real CLI is on PATH.
    let home=str(store,"/Grok 认证 ",time_ns());
    let base=str(home,"/.grok");
    let dir=str(base,"/bin");
    let exe=str(dir,"/grok");
    let signed=str(exe,".signed");
    let skip=str(exe,".skip");
    require(stat_kind(home,false)==0 && make_dir(home) && chmod(home,448) &&
        make_dir(base) && make_dir(dir),"Grok fixture directories");
    let fake=str("#!/bin/sh\n",
        "[ \"$PWD\" = / ] && [ \"$HOME/.grok/bin/grok\" = \"$0\" ] || exit 4\n",
        "[ -z \"$XAI_API_KEY$GROK_API_KEY$GITHUB_TOKEN\" ] || exit 5\n",
        "printf 'private-grok-output' >&2\n",
        "if [ \"$#\" = 2 ] && [ \"$1\" = login ] && [ \"$2\" = --oauth ]; then\n",
        "  [ -f \"$0.skip\" ] || : > \"$0.signed\"\n  exit 0\nfi\n",
        "[ \"$#\" = 1 ] && [ \"$1\" = models ] || exit 6\n",
        "if [ -f \"$0.signed\" ]; then echo 'You are logged in with private-grok-output.'\n",
        "else echo 'You are not authenticated.'; fi\n",
        "printf '\\nDefault model: grok-4.7\\n\\nAvailable models:\\n  * grok-4.7 (default)\\n  * grok-4.5\\n'\n");
    var prior:u8[>..]=[];
    let had_home=env("HOME",prior);
    require(write_file(exe,fake) && chmod(exe,448) && setenv("HOME",home),"Grok fixture script");
    defer {
        if had_home { let _=setenv("HOME",prior); }
        else { let _=unsetenv("HOME"); }
    }
    defer kgame::provider_login_stop();
    var bin:u8[>..]=[];
    require(kgame::provider_cli_find(b,bin) && kgame::str_eq(bin,exe) && !kgame::provider_cli_valid(b,"./grok"),
        "Grok discovery outside the isolated HOME");
    var app=kgame::AppState {..};
    app.github_account.signed_in=true;
    app.runtimes.push(kgame::DetectedRuntime {backend_id:b,bin_path:app.put_txt(exe),cli_status:kgame::CliStatus.Pending,..});
    let login=kgame::CLI_LOGIN+b;
    let check=kgame::CLI_CHECK+b;
    require(kgame::settings_valid_target(app,kgame::SET_MODELS+10+b) && kgame::CLI_INSTALL+b<kgame::CLI_ACTION_END &&
        !kgame::provider_login_tick(app,91) && !kgame::ui_action(app,login,92),"Grok settings route or background login");
    app.top_view=kgame::TopView.Settings;
    app.settings_section=kgame::SettingsSection.Providers;
    settle(app);
    require(!kgame::model_configured(app,b) && !kgame::backend_is_ready(app,b) &&
        app.runtimes[0].cli_status==kgame::CliStatus.SignedOut,"Grok exit 0 while signed out");
    require(write_file(skip,"") && kgame::ui_action(app,login,100) && !kgame::ui_action(app,login,101),
        "Grok duplicate browser login");
    settle(app);
    require(!kgame::model_configured(app,b) && app.provider_cfg.models[b].len==0 &&
        delete_file(skip) && kgame::ui_action(app,login,200),"Grok trusted login exit code alone");
    settle(app);
    require((kgame::updates.pending&4)!=0,"newly enabled Grok must join the update queue");
    require(kgame::model_configured(app,b) && kgame::configured_model(app,b)=="grok-4.7" &&
        app.grok_models.count==2 && app.txt(app.grok_models.entries[1].slug)=="grok-4.5" &&
        !kgame::usable_model_id(app,b,"grok-4.6") && kgame::cli_model_error("unknown model id") &&
        !kgame::cli_model_error("not logged in") && !kgame::cli_auth_error("unknown model id") &&
        app.provider_cfg.active_backend==0 && app.github_account.signed_in &&
        !kgame::str_contains_ci(app.arena_bytes,"private-grok-output"),"Grok model, account isolation or output privacy");
    var restored=kgame::AppState {..};
    restored.top_view=kgame::TopView.Settings;
    restored.settings_section=kgame::SettingsSection.Providers;
    restored.runtimes.push(kgame::DetectedRuntime {backend_id:b,bin_path:restored.put_txt(exe),cli_status:kgame::CliStatus.Pending,..});
    settle(restored);
    require(kgame::backend_is_ready(restored,b) && !kgame::model_configured(restored,b) &&
        restored.grok_models.count==0 && restored.enabled_clis==0,"passive discovery activated Grok");
    restored.runtimes.clear();
    require(kgame::apply_state_json(restored,kgame::serialize_state_json(app)) &&
        restored.enabled_clis==4 && restored.provider_cfg.models[b].len==0,"remember only enabled CLI flags");
    restored.runtimes.push(kgame::DetectedRuntime {backend_id:b,bin_path:restored.put_txt(exe),cli_status:kgame::CliStatus.Pending,..});
    require(!kgame::model_configured(restored,b),"trusting persisted sign-in");
    settle(restored);
    require(kgame::model_configured(restored,b) && restored.provider_cfg.active_backend==0,
        "verified CLI unavailable after relaunch");
    app.provider_cfg.models[b]=kgame::arena_empty();
    require(kgame::ui_action(app,check,300),"Enable signed-in Grok");
    settle(app);
    require(kgame::model_configured(app,b) && delete_file(signed) && kgame::ui_action(app,check,400),
        "Enable or refresh Grok");
    settle(app);
    require(!kgame::backend_is_ready(app,b) && !kgame::model_configured(app,b) && write_file(skip,"") &&
        kgame::ui_action(app,login,500) && kgame::ui_action(app,kgame::CLI_CANCEL+b,501),"Grok sign-out or cancel");
    settle(app);
    require(!kgame::provider_login_busy() && !kgame::backend_is_ready(app,b),"Stale Grok login after cancel");
    restored.sessions.push(kgame::SessionInfo {id:55,kar_thread_id:restored.put_txt("prior-thread"),
        provider:kgame::ProviderKind.GrokCli,model:restored.put_txt("grok-Private"),..});
    require(delete_file(exe) && !kgame::run_assistant_turn(restored,55,"keep local",dir,600) &&
        restored.streams.len==0 && restored.sessions[0].kar_chat_id.len==0 &&
        restored.txt(restored.sessions[0].kar_thread_id)=="prior-thread" &&
        !kgame::model_configured(restored,b) && restored.runtimes[0].cli_status==kgame::CliStatus.None &&
        restored.runtimes[0].bin_path.len==0,"removed CLI stayed signed in or consumed a turn");
    kgame::out_line("PASS isolated Grok discovery, OAuth, status, model enablement, refresh and cancel");
}
