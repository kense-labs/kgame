namespace kwrok;
import std;
import json;

// A slot is a transient UI position. Store only backend + exact model ID so
// a CLI update that reorders a catalogue cannot change the user's choices.
let MODEL_CUSTOM_PER_API:i64=8;
let MODEL_CUSTOM_LIMIT:i64=6*MODEL_CUSTOM_PER_API;
let MODEL_HIDDEN_LIMIT:i64=256;
struct ModelRef {
    backend:i64= -1,
    id:Span,
}
struct ModelPreferences {
    pinned:ModelRef=ModelRef {..},
    recent:ModelRef=ModelRef {..},
    explore:ModelRef=ModelRef {..},
    disabled_apis:i64=0,
    custom:Span[MODEL_CUSTOM_LIMIT]=[Span {0,0};MODEL_CUSTOM_LIMIT],
    hidden:ModelRef[MODEL_HIDDEN_LIMIT]=[ModelRef {..};MODEL_HIDDEN_LIMIT],
    count:i64=0,
    revision:i64=0,
}

fn settings_api_enabled(app:AppState&,b:i64) -> bool {
    b>=0 && b<5 && (app.model_prefs.disabled_apis & (1<<b))==0 && provider_key_for_backend(app,b).len>0
}
fn settings_toggle_api(app:AppState&,b:i64) -> bool {
    if b<0 || b>=5 || provider_key_for_backend(app,b).len==0 { return false; }
    app.model_prefs.disabled_apis=app.model_prefs.disabled_apis ^ (1<<b);
    app.model_prefs.revision++;
    true
}
fn settings_refresh_models(app:AppState&,now:i64) -> bool {
    var started=false;
    for i in app.runtimes.len {
        let rt=app.runtimes[i];
        let b=rt.backend_id;
        if !provider_login_backend(b) || rt.bin_path.len==0 || cli_jobs[b-6].pid>=0 { continue; }
        let verified=rt.cli_status==CliStatus.SignedIn && !provider_cli_needs_model(app,b);
        if provider_cli_start(app,i,false,false,now,false,verified) { started=true; }
    }
    started
}

fn settings_model_id(app:AppState&,slot:i64) -> const u8[:] {
    let b=model_slot_backend(slot);
    if b<0 || !model_provider_verified(app,b) { return ""; }
    if slot<BACKEND_COUNT { return configured_model(app,b); }
    // Saved-default slots exist for the chat override only.
    if slot>=MODEL_SAVED_FIRST && slot<MODEL_CUSTOM_FIRST { return ""; }
    let id=catalog_slot_id(app,slot);
    if id==configured_model(app,b) { return ""; }
    id
}
fn settings_model_matches(app:AppState&,slot:i64,q:const u8[:]) -> bool {
    let id=settings_model_id(app,slot);
    if id.len==0 { return false; }
    let b=model_slot_backend(slot);
    q.len==0 || str_contains_ci(id,q) || str_contains_ci(backend_name(b),q) ||
        str_contains_ci(model_label(app,b,id),q)
}
fn model_hidden_index(app:AppState&,b:i64,id:const u8[:]) -> i64 {
    for i in app.model_prefs.count {
        let item=app.model_prefs.hidden[i];
        if item.backend==b && app.txt(item.id)==id { return i; }
    }
    -1
}
fn settings_model_enabled(app:AppState&,slot:i64) -> bool {
    let id=settings_model_id(app,slot);
    id.len>0 && model_hidden_index(app,model_slot_backend(slot),id)<0
}
fn settings_toggle_model(app:AppState&,slot:i64) -> bool {
    let id=settings_model_id(app,slot);
    if id.len==0 { return false; }
    let b=model_slot_backend(slot);
    let index=model_hidden_index(app,b,id);
    if index>=0 {
        app.model_prefs.count--;
        app.model_prefs.hidden[index]=app.model_prefs.hidden[app.model_prefs.count];
    } else {
        if app.model_prefs.count>=MODEL_HIDDEN_LIMIT { return false; }
        let pinned=app.model_prefs.pinned;
        let explore=app.model_prefs.explore;
        if pinned.backend==b && app.txt(pinned.id)==id { app.model_prefs.pinned=ModelRef {..}; }
        if explore.backend==b && app.txt(explore.id)==id { app.model_prefs.explore=ModelRef {..}; }
        app.model_prefs.hidden[app.model_prefs.count]=ModelRef {b,app.put_txt(str(id))};
        app.model_prefs.count++;
    }
    app.model_prefs.revision++;
    true
}
fn model_custom_insert(app:AppState&,b:i64,id:const u8[:]) -> bool {
    if b<0 || b>=6 || !model_id_ok(id) { return false; }
    for i in 0..MODEL_CUSTOM_PER_API {
        let k=b*MODEL_CUSTOM_PER_API+i;
        let prior=app.model_prefs.custom[k];
        if app.txt(prior)==id { return false; }
        if prior.len==0 {
            app.model_prefs.custom[k]=app.put_txt(id);
            app.model_prefs.revision++;
            return true;
        }
    }
    false
}
fn settings_add_model(app:AppState&,b:i64,id:const u8[:]) -> bool {
    b>=0 && b<6 && model_provider_verified(app,b) && id!=configured_model(app,b) && model_custom_insert(app,b,id)
}

fn settings_ref_slot(app:AppState&,item:ModelRef) -> i64 {
    if item.backend<0 || item.id.len==0 { return -1; }
    for i in 0..MODEL_SLOT_COUNT {
        if model_slot_backend(i)==item.backend && settings_model_id(app,i)==app.txt(item.id) &&
           model_hidden_index(app,item.backend,app.txt(item.id))<0 { return i; }
    }
    -1
}
fn settings_default_slot(app:AppState&) -> i64 { settings_ref_slot(app,app.model_prefs.pinned) }
fn settings_explore_slot(app:AppState&) -> i64 { settings_ref_slot(app,app.model_prefs.explore) }
fn settings_choose_default(app:AppState&,slot:i64) -> bool {
    if slot!= -1 && !settings_model_enabled(app,slot) { return false; }
    app.model_prefs.pinned=if slot<0 { ModelRef {..} } else {
        ModelRef {model_slot_backend(slot),app.put_txt(str(settings_model_id(app,slot)))}
    };
    app.model_prefs.revision++;
    true
}
fn settings_choose_explore(app:AppState&,slot:i64) -> bool {
    if slot!= -1 && !settings_model_enabled(app,slot) { return false; }
    app.model_prefs.explore=if slot<0 { ModelRef {..} } else {
        ModelRef {model_slot_backend(slot),app.put_txt(str(settings_model_id(app,slot)))}
    };
    app.model_prefs.revision++;
    true
}
fn preferred_model(app:AppState&) -> ModelRef {
    if app.model_prefs.pinned.backend>=0 { return app.model_prefs.pinned; }
    app.model_prefs.recent
}
fn remember_chat_model(app:AppState&,b:i64,id:Span) {
    if app.model_prefs.recent.backend==b && app.txt(app.model_prefs.recent.id)==app.txt(id) { return; }
    app.model_prefs.recent=ModelRef {b,id};
    app.model_prefs.revision++;
}

// Turning off a model must not rewrite an existing chat, nor prevent the
// settings page from turning the last model of a provider back on.
fn available_model_id(app:AppState&,b:i64) -> const u8[:] {
    let id=configured_model(app,b);
    if model_hidden_index(app,b,id)<0 { return id; }
    for i in BACKEND_COUNT..MODEL_SLOT_COUNT {
        if model_slot_backend(i)!=b { continue; }
        let candidate=settings_model_id(app,i);
        if candidate.len>0 && model_hidden_index(app,b,candidate)<0 { return candidate; }
    }
    ""
}
fn new_chat_model(app:AppState&,b:i64) -> const u8[:] {
    let item=preferred_model(app);
    if item.backend==b && (app.model_prefs.pinned.backend>=0 || settings_ref_slot(app,item)>=0) { return app.txt(item.id); }
    available_model_id(app,b)
}

// State contains model IDs and flags only. Provider keys and endpoints stay
// in their existing private store and are never rewritten by a toggle.
fn write_model_ref(app:AppState&,out:u8[>..]&,kind:const u8[:],item:ModelRef) {
    if item.backend<0 || item.id.len==0 { return; }
    if out[out.len-1]!='[' { out.push(','); }
    out.append("{\"kind\":"); json::format_string(out,kind);
    out.append(",\"backend\":"); json::format_int(out,item.backend);
    out.append(",\"id\":"); json::format_string(out,app.txt(item.id)); out.push('}');
}
fn write_model_preferences(app:AppState&,out:u8[>..]&) {
    out.append("  \"model_preferences\": {\"disabled_apis\":");
    json::format_int(out,app.model_prefs.disabled_apis);
    out.append(",\"choices\":[");
    write_model_ref(app,out,"default",app.model_prefs.pinned);
    write_model_ref(app,out,"last",app.model_prefs.recent);
    write_model_ref(app,out,"explore",app.model_prefs.explore);
    for i in app.model_prefs.count { write_model_ref(app,out,"hidden",app.model_prefs.hidden[i]); }
    for i in 0..MODEL_CUSTOM_LIMIT {
        write_model_ref(app,out,"custom",ModelRef {i/MODEL_CUSTOM_PER_API,app.model_prefs.custom[i]});
    }
    out.push(']');
    write_model_tuning(app,out);
    out.append("},\n");
}
fn read_model_preferences(app:AppState&,root:json::Node?) {
    let prefs=json::member(root,"model_preferences");
    read_model_tuning(app,prefs);
    guard prefs else { return; }
    app.model_prefs=ModelPreferences {revision:app.model_prefs.revision+1,..};
    let bits,ok=json::as_i64(json::member(prefs,"disabled_apis"));
    if ok && bits>=0 && bits<32 { app.model_prefs.disabled_apis=bits; }
    let items=json::member(prefs,"choices");
    guard items else { return; }
    var it=items.first;
    var n=0;
    while it && n<MODEL_CUSTOM_LIMIT+MODEL_HIDDEN_LIMIT+4 {
        let b,valid=json::as_i64(json::member(it,"backend"));
        let id=kar_json_field(it,"id");
        let kind=kar_json_field(it,"kind");
        if valid && b>=0 && b<BACKEND_COUNT && model_id_ok(id) {
            if kind=="custom" { let _=model_custom_insert(app,b,id); }
            else if kind=="default" { app.model_prefs.pinned=ModelRef {b,app.put_txt(id)}; }
            else if kind=="last" { app.model_prefs.recent=ModelRef {b,app.put_txt(id)}; }
            else if kind=="explore" { app.model_prefs.explore=ModelRef {b,app.put_txt(id)}; }
            else if kind=="hidden" && app.model_prefs.count<MODEL_HIDDEN_LIMIT && model_hidden_index(app,b,id)<0 {
                app.model_prefs.hidden[app.model_prefs.count]=ModelRef {b,app.put_txt(id)};
                app.model_prefs.count++;
            }
        }
        it .= it.next;
        n++;
    }
}
