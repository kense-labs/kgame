namespace grok_models_fixture;
import kwrok;
import os;
import std;

fn require(ok:bool,why:const u8[:]) { if !ok { abort(why); } }

fn open_picker(app:kwrok::AppState&,filter:const u8[:]) {
    kwrok::begin_model_menu(app);
    require(kwrok::model_action(app,kwrok::MODEL_OPEN,20),"open CLI model choices");
    kwrok::editor_set(kwrok::ED_MODEL_FILTER,filter);
    kwrok::rebuild_model_rows(app);
}

fn grok_choices(store:const u8[:]) {
    let b=kwrok::GROK_BACKEND;
    let provider=kwrok::ProviderKind.GrokCli;
    let model=kwrok::backend_default_model(b);
    let name=kwrok::backend_name(b);
    require(b==8 && kwrok::backend_to_provider(b)==provider && kwrok::provider_to_backend(provider)==b &&
        kwrok::provider_icon(provider)==kwrok::ICON_GROK && kwrok::stored_backend(name)==b &&
        kwrok::provider_icon(kwrok::ProviderKind.Shell)==kwrok::ICON_TERMINAL && model=="grok-4.6","Grok CLI identity");
    var cid:u8[>..]=[];
    require(kwrok::kar_create_chat(store,name,"fixture",store,model,cid),"create offline Grok chat");
    let dir=str(store,"/",cid);
    defer {
        let _=delete_file(str(dir,"/0"));
        let _=delete_file(str(dir,"/model.json"));
        let _=delete_file(str(dir,"/preferences.json"));
        let _=delete_dir(dir);
        let _=delete_file(str(store,"/latest"));
    }
    var app=kwrok::AppState {..};
    app.viewport_w=820;
    app.viewport_h=540;
    app.active_worktree_id=70;
    app.worktrees.push(kwrok::WorktreeInfo {id:70,..});
    app.kar_store_dir=app.put_txt(store);
    app.provider_cfg.models[b]=app.put_txt(model);
    app.runtimes.push(kwrok::DetectedRuntime {backend_id:b,available:true,cli_status:kwrok::CliStatus.Pending,..});
    let sid=kwrok::load_kar_chats_for_worktree(app,70,store);
    require(app.sessions.len==1 && kwrok::chat_backend(app,sid)==b,"load Grok backend from turn zero");
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Chat",provider,sid,-1);
    open_picker(app,"");
    require(app.model_menu.count==0 && !kwrok::model_in_view(app,-1),"pending CLI leaked a saved model");
    app.runtimes[0].cli_status=kwrok::CliStatus.SignedIn;
    var listed=kwrok::CliLoginJob {grok_check:true,..};
    kwrok::grok_status_bytes(listed,"You are logged in with hidden-account.\nDefault model: grok-4.7\n");
    kwrok::grok_status_bytes(listed,"Available models:\n  * grok-4.7 (default)\n  * grok-4.5\n");
    app.sessions.push(kwrok::SessionInfo {id:91,kar_thread_id:app.put_txt("keep-thread"),kar_turns:1,
        provider:provider,model:app.put_txt(model),model_mode:2,..});
    app.sessions.push(kwrok::SessionInfo {id:92,provider:provider,model:app.put_txt("grok-retired"),model_mode:2,..});
    require(kwrok::grok_catalog_publish(app,listed.grok_draft) && app.grok_models.count==2 &&
        kwrok::configured_model(app,b)=="grok-4.7" && app.txt(app.sessions[0].model)=="grok-4.7" &&
        app.txt(app.sessions[1].model)==model && app.txt(app.sessions[1].kar_thread_id)=="keep-thread" &&
        kwrok::menu_model(app,92,b)=="grok-retired" && !kwrok::usable_model_id(app,b,"grok-retired") &&
        kwrok::model_choice_label(app,92)==kwrok::tr(app.zh_locale,"选择模型","Select model") &&
        kwrok::usable_model_id(app,b,"grok-4.7") && !kwrok::usable_model_id(app,b,model) &&
        !kwrok::str_contains_ci(app.arena_bytes,"hidden-account"),
        "Grok catalogue ignored the CLI list or kept the account banner");
    let size=app.arena_bytes.len;
    var listed_again=kwrok::CliLoginJob {grok_check:true,..};
    kwrok::grok_status_bytes(listed_again,"Default model: grok-4.7\n  * grok-4.7 (default)\n  * grok-4.5\n");
    require(!kwrok::grok_catalog_publish(app,listed_again.grok_draft) && app.arena_bytes.len==size,
        "unchanged Grok catalogue grew the arena");
    kwrok::rebuild_model_rows(app);
    require(app.model_menu.count==2 && app.model_menu.rows[0]==b &&
        app.model_menu.rows[1]==kwrok::MODEL_GROK_FIRST+1,"Grok choices missing or duplicated");
    kwrok::editor_set(kwrok::ED_MODEL_FILTER,"Grok 4.5");
    kwrok::rebuild_model_rows(app);
    let choose=kwrok::MODEL_ROW+kwrok::MODEL_GROK_FIRST+1;
    app.runtimes[0].cli_status=kwrok::CliStatus.SignedOut;
    require(!kwrok::model_action(app,choose,21),"signed-out stale Grok row accepted");
    app.runtimes[0].cli_status=kwrok::CliStatus.SignedIn;
    require(app.model_menu.count==1 && kwrok::handle_action(app,choose,22) &&
        app.sessions[0].provider==provider && app.sessions[0].model_mode==2 &&
        app.txt(app.sessions[0].model)=="grok-4.5" && kwrok::configured_model(app,b)=="grok-4.7" &&
        kwrok::model_choice_label(app,sid)=="Grok 4.5","Grok action routed to wrong ID or changed global settings");
    var restored=kwrok::AppState {..};
    restored.kar_store_dir=restored.put_txt(store);
    let next=kwrok::load_kar_chats_for_worktree(restored,70,store);
    require(restored.sessions.len==1 && kwrok::chat_backend(restored,next)==b &&
        restored.sessions[0].model_mode==2 && restored.txt(restored.sessions[0].model)=="grok-4.5","Grok choice lost on reopen");
    open_picker(app,"");
    require(app.model_menu.count==2 && app.model_menu.rows[1]==kwrok::MODEL_GROK_FIRST &&
        kwrok::model_slot_id(app,sid,kwrok::MODEL_GROK_FIRST)=="grok-4.7","cannot return to the CLI default");
    kwrok::close_popovers(app);
    app.flow.menu=kwrok::FLOW_PROVIDER;
    app.flow.draft.kind=kwrok::FLOW_AGENT;
    app.flow.menu_models[b]=app.provider_cfg.models[b];
    require(kwrok::flow_options(app)==1 && kwrok::flow_provider_at(app,0)==b &&
        kwrok::flow_pick(app,kwrok::FLOW_MODEL_CHOOSE+b) && app.flow.draft.backend==b &&
        app.txt(app.flow.draft.model)=="grok-4.7","Grok automation menu routed to Settings");
}

// The fixture passes a private file explicitly. No user cache, login or
// provider configuration is read or modified by these tests.
fn codex_choices(path:const u8[:]) {
    var app=kwrok::AppState {..};
    app.viewport_w=820;
    app.viewport_h=540;
    app.active_worktree_id=70;
    app.worktrees.push(kwrok::WorktreeInfo {id:70,..});
    let provider=kwrok::ProviderKind.CodexCli;
    let legacy=kwrok::backend_default_model(7);
    app.provider_cfg.active_backend=7;
    app.provider_cfg.active_model=app.put_txt(legacy);
    app.sessions.push(kwrok::SessionInfo {id:90,worktree_id:70,provider:provider,model:app.put_txt(legacy),..});
    app.sessions.push(kwrok::SessionInfo {id:91,worktree_id:70,provider:provider,model:app.put_txt("custom-id"),model_mode:2,..});
    app.sessions.push(kwrok::SessionInfo {id:92,kar_turns:1,provider:provider,model:app.put_txt(legacy),..});
    app.sessions.push(kwrok::SessionInfo {id:93,kar_thread_id:app.put_txt("resume-id"),
        kar_turns:1,provider:provider,model:app.put_txt(legacy),..});
    app.sessions.push(kwrok::SessionInfo {id:94,kar_turns:1,provider:provider,model:app.put_txt(legacy),model_mode:2,..});
    app.runtimes.push(kwrok::DetectedRuntime {backend_id:7,available:true,cli_status:kwrok::CliStatus.SignedIn,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Chat",provider,90,-1);
    let _=kwrok::codex_catalog_refresh(app,path);
    require(!app.codex_models.present && kwrok::configured_model(app,7)==legacy,"missing Codex cache fallback");
    require(write_file(path,str("{\"models\":[",
        "{\"slug\":\"hidden-id\",\"visibility\":\"hide\",\"priority\":0},",
        "{\"slug\":\"-bad\",\"visibility\":\"list\",\"priority\":0},",
        "{\"slug\":\"alias-b\",\"display_name\":\"Model Bravo\",\"visibility\":\"list\",\"priority\":4},",
        "{\"slug\":\"alias-b\",\"visibility\":\"list\"},",
        "{\"slug\":\"gpt-6.3-astra\",\"visibility\":\"list\",\"priority\":1,\"input_modalities\":[\"text\",\"image\"],\"instructions\":\"ignored\"}]}")),
        "write offline Codex catalogue");
    defer delete_file(path);
    require(kwrok::codex_catalog_refresh(app,path) && app.codex_models.present &&
        app.codex_models.count==2 && kwrok::configured_model(app,7)=="gpt-6.3-astra" &&
        app.txt(app.sessions[0].model)=="gpt-6.3-astra" && app.txt(app.sessions[1].model)=="custom-id" &&
        kwrok::model_label(app,7,"alias-b")=="Model Bravo" &&
        kwrok::turn_image_supported(app,7,"gpt-6.3-astra") && !kwrok::turn_image_supported(app,7,"alias-b"),
        "visible, prioritized Codex choices, advertised image input and session isolation");
    require(app.txt(app.sessions[2].model)=="gpt-6.3-astra" && app.txt(app.sessions[3].model)==legacy &&
        app.txt(app.sessions[4].model)==legacy,"only migrate an implicit legacy model without a resumable thread");
    let size=app.arena_bytes.len;
    require(!kwrok::codex_catalog_refresh(app,path) && app.arena_bytes.len==size,"unchanged Codex cache grew arena");
    open_picker(app,"Bravo");
    let slot=kwrok::MODEL_CODEX_FIRST+1;
    require(app.model_menu.count==1 && app.model_menu.rows[0]==slot &&
        kwrok::handle_action(app,kwrok::MODEL_ROW+slot,23) && kwrok::chat_backend(app,90)==7 &&
        app.txt(app.sessions[0].model)=="alias-b" && kwrok::model_choice_label(app,90)=="Model Bravo",
        "Codex display name must search and resolve to the actual slug");
    open_picker(app,"astra");
    require(app.model_menu.count==1 && app.model_menu.rows[0]==kwrok::MODEL_CODEX_FIRST,
        "chat override duplicated the configured Codex catalogue entry");
    require(write_file(path,"{\"models\":[{\"slug\":\"private\",\"visibility\":\"hide\"}]}") &&
        kwrok::codex_catalog_refresh(app,path) && app.codex_models.count==0 &&
        !kwrok::model_configured(app,7) && !kwrok::model_action(app,kwrok::MODEL_ROW+kwrok::MODEL_CODEX_FIRST,24),
        "hidden-only catalogue enabled legacy default or kept a stale selection");
    kwrok::close_popovers(app);
    let count=app.sessions.len;
    app.kar_store_dir=app.put_txt(kwrok::path_dirname(path));
    let pending=kwrok::TaskPreview {backend:7,model:app.put_txt(legacy),permission:kwrok::PermissionMode.AskBeforeEdits,
        count:2,base:app.put_txt("base"),isolated:true,..};
    require(kwrok::task_blocker(app,pending).len>0 && kwrok::handle_action(app,kwrok::ACT_TEST_PROVIDER,25) &&
        app.sessions.len==count && app.checkouts.len==0 && app.streams.len==0,
        "connection test or task batch used a missing fallback");
    app.provider_cfg.active_model=app.put_txt("my-deployment");
    app.provider_cfg.models[7]=app.provider_cfg.active_model;
    require(kwrok::model_configured(app,7) && kwrok::menu_model(app,93,7)==legacy &&
        kwrok::model_slot_id(app,93,7)=="my-deployment" && !kwrok::usable_model_id(app,7,legacy) &&
        app.txt(app.sessions[3].kar_thread_id)=="resume-id",
        "an unavailable model was offered or a saved conversation silently switched");
    require(write_file(path,"{\"models\":[{\"slug\":\"available\",\"visibility\":\"list\"}]}") &&
        kwrok::codex_catalog_refresh(app,path) && kwrok::configured_model(app,7)=="my-deployment" &&
        app.txt(app.sessions[0].model)=="alias-b","cache refresh replaced a custom preference or explicit chat model");
}

fn model_preferences() {
    var app=kwrok::AppState {..};
    app.provider_cfg.openai_key=app.put_txt("test-key-never-in-ui-state");
    let first=kwrok::MODEL_CUSTOM_FIRST+kwrok::MODEL_CUSTOM_PER_API;
    require(!kwrok::settings_add_model(app,4,"not-set-up") && !kwrok::settings_add_model(app,7,"not-a-cli") &&
        !kwrok::settings_add_model(app,1,"-broken") && kwrok::settings_add_model(app,1,"Team/Beta") &&
        !kwrok::settings_add_model(app,1,"Team/Beta") && kwrok::settings_model_matches(app,first,"beta"),
        "custom model IDs must belong to their configured provider");
    require(kwrok::settings_choose_default(app,first) && kwrok::settings_choose_explore(app,1) &&
        kwrok::settings_explore_slot(app)==1 && kwrok::settings_default_slot(app)==first &&
        kwrok::new_chat_backend(app)==1 && kwrok::new_chat_model(app,1)=="Team/Beta","new agent and Explore defaults");
    require(kwrok::settings_toggle_model(app,1) && !kwrok::settings_model_enabled(app,1) &&
        !kwrok::settings_choose_explore(app,1) && kwrok::settings_explore_slot(app)<0 &&
        kwrok::settings_choose_explore(app,first) && kwrok::model_configured(app,1) &&
        kwrok::available_model_id(app,1)=="Team/Beta","off state or disabled default");
    open_picker(app,"");
    require(app.model_menu.count==1 && kwrok::model_slot_id(app,-1,app.model_menu.rows[0])=="Team/Beta",
        "disabled API model or duplicate leaked into menu");
    kwrok::close_popovers(app);
    let state=kwrok::serialize_state_json(app);
    var restored=kwrok::AppState {..};
    restored.provider_cfg.openai_key=restored.put_txt("test-key-never-in-ui-state");
    require(!kwrok::str_contains_ci(state,"test-key-never-in-ui-state") && kwrok::apply_state_json(restored,state) &&
        !kwrok::settings_model_enabled(restored,1) && kwrok::settings_explore_slot(restored)==first &&
        kwrok::settings_default_slot(restored)==first && kwrok::settings_model_id(restored,first)=="Team/Beta",
        "model preferences did not survive relaunch or leaked key material");
    require(kwrok::settings_toggle_api(restored,1) && !kwrok::provider_turn_ready(restored,1) &&
        kwrok::new_chat_backend(restored)==1 && kwrok::new_chat_model(restored,1)=="Team/Beta" &&
        kwrok::settings_explore_slot(restored)<0 &&
        !kwrok::settings_api_enabled(restored,1) && kwrok::settings_toggle_api(restored,1) &&
        kwrok::provider_turn_ready(restored,1) && kwrok::settings_default_slot(restored)==first &&
        kwrok::settings_toggle_model(restored,first) && !kwrok::model_configured(restored,1) &&
        kwrok::settings_toggle_model(restored,1) && kwrok::model_configured(restored,1),
        "API and model switches must be reversible");
    kwrok::remember_chat_model(restored,1,restored.put_txt("gpt-4.1"));
    require(kwrok::settings_choose_default(restored,-1) && kwrok::new_chat_backend(restored)==1 &&
        kwrok::new_chat_model(restored,1)=="gpt-4.1","last-used model");
    require(kwrok::gemini_stream_url("https://gateway.example/v1beta/models/","models/preview")==
        "https://gateway.example/v1beta/models/preview:streamGenerateContent?alt=sse" &&
        kwrok::gemini_stream_url("http://localhost:3000","preview")==
        "http://localhost:3000/v1beta/models/preview:streamGenerateContent?alt=sse","Gemini custom endpoint");
}

fn test_grok_models() {
    let root=kwrok::turn_private_dir();
    require(root.len>0,"private CLI model fixture");
    defer delete_dir(root);
    grok_choices(root);
    codex_choices(str(root,"/models_cache.json"));
    model_preferences();
    write_stdout("PASS Grok Build provider, chat persistence, automation, filtered Codex cache and explicit models\n");
}
