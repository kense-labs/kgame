namespace grok_models_fixture;
import kgame;
import os;
import std;

fn require(ok:bool,why:const u8[:]) { if !ok { abort(why); } }

fn open_picker(app:kgame::AppState&,filter:const u8[:]) {
    kgame::begin_model_menu(app);
    require(kgame::model_action(app,kgame::MODEL_OPEN,20),"open CLI model choices");
    kgame::editor_set(kgame::ED_MODEL_FILTER,filter);
    kgame::rebuild_model_rows(app);
}

fn grok_choices(store:const u8[:]) {
    let b=kgame::GROK_BACKEND;
    let provider=kgame::ProviderKind.GrokCli;
    let model=kgame::backend_default_model(b);
    let name=kgame::backend_name(b);
    require(b==8 && kgame::backend_to_provider(b)==provider && kgame::provider_to_backend(provider)==b &&
        kgame::provider_icon(provider)==kgame::ICON_GROK && kgame::stored_backend(name)==b &&
        kgame::provider_icon(kgame::ProviderKind.Shell)==kgame::ICON_TERMINAL && model=="grok-4.6","Grok CLI identity");
    var cid:u8[>..]=[];
    require(kgame::kar_create_chat(store,name,"fixture",store,model,cid),"create offline Grok chat");
    let dir=str(store,"/",cid);
    defer {
        let _=delete_file(str(dir,"/0"));
        let _=delete_file(str(dir,"/model.json"));
        let _=delete_file(str(dir,"/preferences.json"));
        let _=delete_dir(dir);
        let _=delete_file(str(store,"/latest"));
    }
    var app=kgame::AppState {..};
    app.viewport_w=820;
    app.viewport_h=540;
    app.active_worktree_id=70;
    app.worktrees.push(kgame::WorktreeInfo {id:70,..});
    app.kar_store_dir=app.put_txt(store);
    app.provider_cfg.models[b]=app.put_txt(model);
    app.runtimes.push(kgame::DetectedRuntime {backend_id:b,available:true,cli_status:kgame::CliStatus.Pending,..});
    let sid=kgame::load_kar_chats_for_worktree(app,70,store);
    require(app.sessions.len==1 && kgame::chat_backend(app,sid)==b,"load Grok backend from turn zero");
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Chat",provider,sid,-1);
    open_picker(app,"");
    require(app.model_menu.count==0 && !kgame::model_in_view(app,-1),"pending CLI leaked a saved model");
    app.runtimes[0].cli_status=kgame::CliStatus.SignedIn;
    var listed=kgame::CliLoginJob {grok_check:true,..};
    kgame::grok_status_bytes(listed,"You are logged in with hidden-account.\nDefault model: grok-4.7\n");
    kgame::grok_status_bytes(listed,"Available models:\n  * grok-4.7 (default)\n  * grok-4.5\n");
    app.sessions.push(kgame::SessionInfo {id:91,kar_thread_id:app.put_txt("keep-thread"),kar_turns:1,
        provider:provider,model:app.put_txt(model),model_mode:2,..});
    app.sessions.push(kgame::SessionInfo {id:92,provider:provider,model:app.put_txt("grok-retired"),model_mode:2,..});
    require(kgame::grok_catalog_publish(app,listed.grok_draft) && app.grok_models.count==2 &&
        kgame::configured_model(app,b)=="grok-4.7" && app.txt(app.sessions[0].model)=="grok-4.7" &&
        app.txt(app.sessions[1].model)==model && app.txt(app.sessions[1].kar_thread_id)=="keep-thread" &&
        kgame::menu_model(app,92,b)=="grok-retired" && !kgame::usable_model_id(app,b,"grok-retired") &&
        kgame::model_choice_label(app,92)==kgame::tr(app.zh_locale,"选择模型","Select model") &&
        kgame::usable_model_id(app,b,"grok-4.7") && !kgame::usable_model_id(app,b,model) &&
        !kgame::str_contains_ci(app.arena_bytes,"hidden-account"),
        "Grok catalogue ignored the CLI list or kept the account banner");
    let size=app.arena_bytes.len;
    var listed_again=kgame::CliLoginJob {grok_check:true,..};
    kgame::grok_status_bytes(listed_again,"Default model: grok-4.7\n  * grok-4.7 (default)\n  * grok-4.5\n");
    require(!kgame::grok_catalog_publish(app,listed_again.grok_draft) && app.arena_bytes.len==size,
        "unchanged Grok catalogue grew the arena");
    kgame::rebuild_model_rows(app);
    require(app.model_menu.count==2 && app.model_menu.rows[0]==b &&
        app.model_menu.rows[1]==kgame::MODEL_GROK_FIRST+1,"Grok choices missing or duplicated");
    kgame::editor_set(kgame::ED_MODEL_FILTER,"Grok 4.5");
    kgame::rebuild_model_rows(app);
    let choose=kgame::MODEL_ROW+kgame::MODEL_GROK_FIRST+1;
    app.runtimes[0].cli_status=kgame::CliStatus.SignedOut;
    require(!kgame::model_action(app,choose,21),"signed-out stale Grok row accepted");
    app.runtimes[0].cli_status=kgame::CliStatus.SignedIn;
    require(app.model_menu.count==1 && kgame::handle_action(app,choose,22) &&
        app.sessions[0].provider==provider && app.sessions[0].model_mode==2 &&
        app.txt(app.sessions[0].model)=="grok-4.5" && kgame::configured_model(app,b)=="grok-4.7" &&
        kgame::model_choice_label(app,sid)=="Grok 4.5","Grok action routed to wrong ID or changed global settings");
    var restored=kgame::AppState {..};
    restored.kar_store_dir=restored.put_txt(store);
    let next=kgame::load_kar_chats_for_worktree(restored,70,store);
    require(restored.sessions.len==1 && kgame::chat_backend(restored,next)==b &&
        restored.sessions[0].model_mode==2 && restored.txt(restored.sessions[0].model)=="grok-4.5","Grok choice lost on reopen");
    open_picker(app,"");
    require(app.model_menu.count==2 && app.model_menu.rows[1]==kgame::MODEL_GROK_FIRST &&
        kgame::model_slot_id(app,sid,kgame::MODEL_GROK_FIRST)=="grok-4.7","cannot return to the CLI default");
    kgame::close_popovers(app);
    app.flow.menu=kgame::FLOW_PROVIDER;
    app.flow.draft.kind=kgame::FLOW_AGENT;
    app.flow.menu_models[b]=app.provider_cfg.models[b];
    require(kgame::flow_options(app)==1 && kgame::flow_provider_at(app,0)==b &&
        kgame::flow_pick(app,kgame::FLOW_MODEL_CHOOSE+b) && app.flow.draft.backend==b &&
        app.txt(app.flow.draft.model)=="grok-4.7","Grok automation menu routed to Settings");
}

// The fixture passes a private file explicitly. No user cache, login or
// provider configuration is read or modified by these tests.
fn codex_choices(path:const u8[:]) {
    var app=kgame::AppState {..};
    app.viewport_w=820;
    app.viewport_h=540;
    app.active_worktree_id=70;
    app.worktrees.push(kgame::WorktreeInfo {id:70,..});
    let provider=kgame::ProviderKind.CodexCli;
    let legacy=kgame::backend_default_model(7);
    app.provider_cfg.active_backend=7;
    app.provider_cfg.active_model=app.put_txt(legacy);
    app.sessions.push(kgame::SessionInfo {id:90,worktree_id:70,provider:provider,model:app.put_txt(legacy),..});
    app.sessions.push(kgame::SessionInfo {id:91,worktree_id:70,provider:provider,model:app.put_txt("custom-id"),model_mode:2,..});
    app.sessions.push(kgame::SessionInfo {id:92,kar_turns:1,provider:provider,model:app.put_txt(legacy),..});
    app.sessions.push(kgame::SessionInfo {id:93,kar_thread_id:app.put_txt("resume-id"),
        kar_turns:1,provider:provider,model:app.put_txt(legacy),..});
    app.sessions.push(kgame::SessionInfo {id:94,kar_turns:1,provider:provider,model:app.put_txt(legacy),model_mode:2,..});
    app.runtimes.push(kgame::DetectedRuntime {backend_id:7,available:true,cli_status:kgame::CliStatus.SignedIn,..});
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Chat",provider,90,-1);
    let _=kgame::codex_catalog_refresh(app,path);
    require(!app.codex_models.present && kgame::configured_model(app,7)==legacy,"missing Codex cache fallback");
    require(write_file(path,str("{\"models\":[",
        "{\"slug\":\"hidden-id\",\"visibility\":\"hide\",\"priority\":0},",
        "{\"slug\":\"-bad\",\"visibility\":\"list\",\"priority\":0},",
        "{\"slug\":\"alias-b\",\"display_name\":\"Model Bravo\",\"visibility\":\"list\",\"priority\":4},",
        "{\"slug\":\"alias-b\",\"visibility\":\"list\"},",
        "{\"slug\":\"gpt-6.3-astra\",\"visibility\":\"list\",\"priority\":1,\"input_modalities\":[\"text\",\"image\"],\"instructions\":\"ignored\"}]}")),
        "write offline Codex catalogue");
    defer delete_file(path);
    require(kgame::codex_catalog_refresh(app,path) && app.codex_models.present &&
        app.codex_models.count==2 && kgame::configured_model(app,7)=="gpt-6.3-astra" &&
        app.txt(app.sessions[0].model)=="gpt-6.3-astra" && app.txt(app.sessions[1].model)=="custom-id" &&
        kgame::model_label(app,7,"alias-b")=="Model Bravo" &&
        kgame::turn_image_supported(app,7,"gpt-6.3-astra") && !kgame::turn_image_supported(app,7,"alias-b"),
        "visible, prioritized Codex choices, advertised image input and session isolation");
    require(app.txt(app.sessions[2].model)=="gpt-6.3-astra" && app.txt(app.sessions[3].model)==legacy &&
        app.txt(app.sessions[4].model)==legacy,"only migrate an implicit legacy model without a resumable thread");
    let size=app.arena_bytes.len;
    require(!kgame::codex_catalog_refresh(app,path) && app.arena_bytes.len==size,"unchanged Codex cache grew arena");
    open_picker(app,"Bravo");
    let slot=kgame::MODEL_CODEX_FIRST+1;
    require(app.model_menu.count==1 && app.model_menu.rows[0]==slot &&
        kgame::handle_action(app,kgame::MODEL_ROW+slot,23) && kgame::chat_backend(app,90)==7 &&
        app.txt(app.sessions[0].model)=="alias-b" && kgame::model_choice_label(app,90)=="Model Bravo",
        "Codex display name must search and resolve to the actual slug");
    open_picker(app,"astra");
    require(app.model_menu.count==1 && app.model_menu.rows[0]==kgame::MODEL_CODEX_FIRST,
        "chat override duplicated the configured Codex catalogue entry");
    require(write_file(path,"{\"models\":[{\"slug\":\"private\",\"visibility\":\"hide\"}]}") &&
        kgame::codex_catalog_refresh(app,path) && app.codex_models.count==0 &&
        !kgame::model_configured(app,7) && !kgame::model_action(app,kgame::MODEL_ROW+kgame::MODEL_CODEX_FIRST,24),
        "hidden-only catalogue enabled legacy default or kept a stale selection");
    kgame::close_popovers(app);
    let count=app.sessions.len;
    app.kar_store_dir=app.put_txt(kgame::path_dirname(path));
    let pending=kgame::TaskPreview {backend:7,model:app.put_txt(legacy),permission:kgame::PermissionMode.AskBeforeEdits,
        count:2,base:app.put_txt("base"),isolated:true,..};
    require(kgame::task_blocker(app,pending).len>0 && kgame::handle_action(app,kgame::ACT_TEST_PROVIDER,25) &&
        app.sessions.len==count && app.checkouts.len==0 && app.streams.len==0,
        "connection test or task batch used a missing fallback");
    app.provider_cfg.active_model=app.put_txt("my-deployment");
    app.provider_cfg.models[7]=app.provider_cfg.active_model;
    require(kgame::model_configured(app,7) && kgame::menu_model(app,93,7)==legacy &&
        kgame::model_slot_id(app,93,7)=="my-deployment" && !kgame::usable_model_id(app,7,legacy) &&
        app.txt(app.sessions[3].kar_thread_id)=="resume-id",
        "an unavailable model was offered or a saved conversation silently switched");
    require(write_file(path,"{\"models\":[{\"slug\":\"available\",\"visibility\":\"list\"}]}") &&
        kgame::codex_catalog_refresh(app,path) && kgame::configured_model(app,7)=="my-deployment" &&
        app.txt(app.sessions[0].model)=="alias-b","cache refresh replaced a custom preference or explicit chat model");
}

fn model_preferences() {
    var app=kgame::AppState {..};
    app.provider_cfg.openai_key=app.put_txt("test-key-never-in-ui-state");
    let first=kgame::MODEL_CUSTOM_FIRST+kgame::MODEL_CUSTOM_PER_API;
    require(!kgame::settings_add_model(app,4,"not-set-up") && !kgame::settings_add_model(app,7,"not-a-cli") &&
        !kgame::settings_add_model(app,1,"-broken") && kgame::settings_add_model(app,1,"Team/Beta") &&
        !kgame::settings_add_model(app,1,"Team/Beta") && kgame::settings_model_matches(app,first,"beta"),
        "custom model IDs must belong to their configured provider");
    require(kgame::settings_choose_default(app,first) && kgame::settings_choose_explore(app,1) &&
        kgame::settings_explore_slot(app)==1 && kgame::settings_default_slot(app)==first &&
        kgame::new_chat_backend(app)==1 && kgame::new_chat_model(app,1)=="Team/Beta","new agent and Explore defaults");
    require(kgame::settings_toggle_model(app,1) && !kgame::settings_model_enabled(app,1) &&
        !kgame::settings_choose_explore(app,1) && kgame::settings_explore_slot(app)<0 &&
        kgame::settings_choose_explore(app,first) && kgame::model_configured(app,1) &&
        kgame::available_model_id(app,1)=="Team/Beta","off state or disabled default");
    open_picker(app,"");
    require(app.model_menu.count==1 && kgame::model_slot_id(app,-1,app.model_menu.rows[0])=="Team/Beta",
        "disabled API model or duplicate leaked into menu");
    kgame::close_popovers(app);
    let state=kgame::serialize_state_json(app);
    var restored=kgame::AppState {..};
    restored.provider_cfg.openai_key=restored.put_txt("test-key-never-in-ui-state");
    require(!kgame::str_contains_ci(state,"test-key-never-in-ui-state") && kgame::apply_state_json(restored,state) &&
        !kgame::settings_model_enabled(restored,1) && kgame::settings_explore_slot(restored)==first &&
        kgame::settings_default_slot(restored)==first && kgame::settings_model_id(restored,first)=="Team/Beta",
        "model preferences did not survive relaunch or leaked key material");
    require(kgame::settings_toggle_api(restored,1) && !kgame::provider_turn_ready(restored,1) &&
        kgame::new_chat_backend(restored)==1 && kgame::new_chat_model(restored,1)=="Team/Beta" &&
        kgame::settings_explore_slot(restored)<0 &&
        !kgame::settings_api_enabled(restored,1) && kgame::settings_toggle_api(restored,1) &&
        kgame::provider_turn_ready(restored,1) && kgame::settings_default_slot(restored)==first &&
        kgame::settings_toggle_model(restored,first) && !kgame::model_configured(restored,1) &&
        kgame::settings_toggle_model(restored,1) && kgame::model_configured(restored,1),
        "API and model switches must be reversible");
    kgame::remember_chat_model(restored,1,restored.put_txt("gpt-4.1"));
    require(kgame::settings_choose_default(restored,-1) && kgame::new_chat_backend(restored)==1 &&
        kgame::new_chat_model(restored,1)=="gpt-4.1","last-used model");
    require(kgame::gemini_stream_url("https://gateway.example/v1beta/models/","models/preview")==
        "https://gateway.example/v1beta/models/preview:streamGenerateContent?alt=sse" &&
        kgame::gemini_stream_url("http://localhost:3000","preview")==
        "http://localhost:3000/v1beta/models/preview:streamGenerateContent?alt=sse","Gemini custom endpoint");
}

fn test_grok_models() {
    let root=kgame::turn_private_dir();
    require(root.len>0,"private CLI model fixture");
    defer delete_dir(root);
    grok_choices(root);
    codex_choices(str(root,"/models_cache.json"));
    model_preferences();
    write_stdout("PASS Grok provider, chat persistence, automation, filtered Codex cache and explicit models\n");
}
