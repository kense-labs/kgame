namespace grok_login_fixture;
import kwrok;
import os;
import std;

fn require(ok:bool,msg:const u8[:]) { if !ok { abort(msg); } }

fn settle(app:kwrok::AppState&) {
    for i in 0..300 {
        let _=kwrok::provider_login_tick(app,1000+10*i);
        if !kwrok::provider_login_busy() { return; }
        sleep_ms(10);
    }
    abort("Grok fixture did not settle");
}

fn test_grok_login(store:const u8[:]) {
    let b=kwrok::GROK_BACKEND;
    var banner=kwrok::CliLoginJob {..};
    kwrok::grok_status_bytes(banner,"You are log");
    kwrok::grok_status_bytes(banner,"ged in with ");
    require(kwrok::grok_status_code(banner,0)<0,"Grok accepted a partial banner");
    kwrok::grok_status_bytes(banner,"a test account");
    require(kwrok::grok_status_code(banner,0)<0,"Grok accepted a truncated account line");
    kwrok::grok_status_bytes(banner,".\r\n\nDefault model: grok-4.6\n");
    require(kwrok::grok_status_code(banner,0)==0 && kwrok::grok_status_code(banner,1)<0,
        "Grok split banner or nonzero exit");
    for text in ["","Default model: grok-4.6","You are using XAI_API_KEY.",
        "Warning\nYou are logged in with a test account."] {
        var unknown=kwrok::CliLoginJob {..};
        kwrok::grok_status_bytes(unknown,text);
        require(kwrok::grok_status_code(unknown,0)<0,"Grok accepted an unknown status");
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
    defer kwrok::provider_login_stop();
    var bin:u8[>..]=[];
    require(kwrok::provider_cli_find(b,bin) && kwrok::str_eq(bin,exe) && !kwrok::provider_cli_valid(b,"./grok"),
        "Grok discovery outside the isolated HOME");
    var app=kwrok::AppState {..};
    app.github_account.signed_in=true;
    app.runtimes.push(kwrok::DetectedRuntime {backend_id:b,bin_path:app.put_txt(exe),cli_status:kwrok::CliStatus.Pending,..});
    let login=kwrok::CLI_LOGIN+b;
    let check=kwrok::CLI_CHECK+b;
    require(kwrok::settings_valid_target(app,kwrok::SET_MODELS+10+b) && kwrok::CLI_INSTALL+b<kwrok::CLI_ACTION_END &&
        !kwrok::provider_login_tick(app,91) && !kwrok::ui_action(app,login,92),"Grok settings route or background login");
    app.top_view=kwrok::TopView.Settings;
    app.settings_section=kwrok::SettingsSection.Providers;
    settle(app);
    require(!kwrok::model_configured(app,b) && !kwrok::backend_is_ready(app,b) &&
        app.runtimes[0].cli_status==kwrok::CliStatus.SignedOut,"Grok exit 0 while signed out");
    require(write_file(skip,"") && kwrok::ui_action(app,login,100) && !kwrok::ui_action(app,login,101),
        "Grok duplicate browser login");
    settle(app);
    require(!kwrok::model_configured(app,b) && app.provider_cfg.models[b].len==0 &&
        delete_file(skip) && kwrok::ui_action(app,login,200),"Grok trusted login exit code alone");
    settle(app);
    require(kwrok::model_configured(app,b) && kwrok::configured_model(app,b)=="grok-4.7" &&
        app.grok_models.count==2 && app.txt(app.grok_models.entries[1].slug)=="grok-4.5" &&
        !kwrok::usable_model_id(app,b,"grok-4.6") && kwrok::cli_model_error("unknown model id") &&
        !kwrok::cli_model_error("not logged in") && !kwrok::cli_auth_error("unknown model id") &&
        app.provider_cfg.active_backend==0 && app.github_account.signed_in &&
        !kwrok::str_contains_ci(app.arena_bytes,"private-grok-output"),"Grok model, account isolation or output privacy");
    var restored=kwrok::AppState {..};
    require(kwrok::apply_state_json(restored,kwrok::serialize_state_json(app)) &&
        restored.enabled_clis==4 && restored.provider_cfg.models[b].len==0,"remember only enabled CLI flags");
    restored.runtimes.push(kwrok::DetectedRuntime {backend_id:b,bin_path:restored.put_txt(exe),cli_status:kwrok::CliStatus.Pending,..});
    require(!kwrok::model_configured(restored,b),"trusting persisted sign-in");
    settle(restored);
    require(kwrok::model_configured(restored,b) && restored.provider_cfg.active_backend==0,
        "verified CLI unavailable after relaunch");
    app.provider_cfg.models[b]=kwrok::arena_empty();
    require(kwrok::ui_action(app,check,300),"Enable signed-in Grok");
    settle(app);
    require(kwrok::model_configured(app,b) && delete_file(signed) && kwrok::ui_action(app,check,400),
        "Enable or refresh Grok");
    settle(app);
    require(!kwrok::backend_is_ready(app,b) && !kwrok::model_configured(app,b) && write_file(skip,"") &&
        kwrok::ui_action(app,login,500) && kwrok::ui_action(app,kwrok::CLI_CANCEL+b,501),"Grok sign-out or cancel");
    settle(app);
    require(!kwrok::provider_login_busy() && !kwrok::backend_is_ready(app,b),"Stale Grok login after cancel");
    restored.sessions.push(kwrok::SessionInfo {id:55,kar_thread_id:restored.put_txt("prior-thread"),
        provider:kwrok::ProviderKind.GrokCli,model:restored.put_txt("grok-Private"),..});
    require(delete_file(exe) && !kwrok::run_assistant_turn(restored,55,"keep local",dir,600) &&
        restored.streams.len==0 && restored.sessions[0].kar_chat_id.len==0 &&
        restored.txt(restored.sessions[0].kar_thread_id)=="prior-thread" &&
        !kwrok::model_configured(restored,b) && restored.runtimes[0].cli_status==kwrok::CliStatus.None &&
        restored.runtimes[0].bin_path.len==0,"removed CLI stayed signed in or consumed a turn");
    kwrok::out_line("PASS isolated Grok discovery, OAuth, status, model enablement, refresh and cancel");
}
