namespace kgame;
import kgpui;
import gfx;
import json;
import os;
import std;
import math;
import src.model_preferences;
import src.model_controls;
import src.kar.model_tuning;

// Rows 0..BACKEND_COUNT refer to the chat's current or configured ID.
// Extra slots are menu-local. They must never become persisted backend IDs.
let CODEX_MODEL_LIMIT:i64=48;
let GROK_MODEL_LIMIT:i64=16;
let MODEL_GROK_FIRST:i64=BACKEND_COUNT;
let MODEL_CODEX_FIRST:i64=MODEL_GROK_FIRST+GROK_MODEL_LIMIT;
let MODEL_CLAUDE_FIRST:i64=MODEL_CODEX_FIRST+CODEX_MODEL_LIMIT;
let MODEL_SAVED_FIRST:i64=MODEL_CLAUDE_FIRST+CODEX_MODEL_LIMIT;
let MODEL_CUSTOM_FIRST:i64=MODEL_SAVED_FIRST+BACKEND_COUNT;
let MODEL_SLOT_COUNT:i64=MODEL_CUSTOM_FIRST+MODEL_CUSTOM_LIMIT;

// Keep provider and catalogue targets distinct from the worktree dialogue.
let MODEL_ROW:i64=24000;
let MODEL_EDIT:i64=MODEL_ROW+MODEL_SLOT_COUNT;
let MODEL_OPEN:i64=MODEL_EDIT+MODEL_SLOT_COUNT;
// MODEL_OPEN+1 is retired. Ignore stale selection events using that ID.
let MODEL_APPLY:i64=MODEL_OPEN+2;
let MODEL_BACK:i64=MODEL_OPEN+3;
let MODEL_CLEAR:i64=MODEL_OPEN+4;
let MODEL_DEFAULT:i64=MODEL_OPEN+5;
let MODEL_MORE:i64=MODEL_OPEN+6;
let MODEL_CONFIG:i64=MODEL_OPEN+7;
let MODEL_FAST:i64=MODEL_CONFIG+1;
let MODEL_CONTEXT:i64=MODEL_CONFIG+2;
let MODEL_EFFORT:i64=MODEL_CONFIG+3;
let MODEL_SMALL_WINDOW:i64=MODEL_CONFIG+4;
let MODEL_LARGE_WINDOW:i64=MODEL_CONFIG+5;
let MODEL_LEVEL:i64=MODEL_CONFIG+6;
let MODEL_TUNE_END:i64=MODEL_LEVEL+MAX_EFFORT_ID;
let MODEL_GUTTER:i64=72001100;
let MODEL_CHOICES:i64=72001010;
let MODEL_ROOT_HEIGHT:f32=109.0;
let MODEL_LIST_HEIGHT:f32=392.0;
let MODEL_MENU_BODY:i64=72001011;

// The single active model editor reuses the filter field for its draft.
var model_saved_filter:u8[>..]=[];

struct ModelMenu {
    owner:i64= -1,
    editing:i64= -1,
    cursor:i64=0, // 0..count-1 models, count opens settings
    scroll:i64=0,
    configured:i64= -1,
    choices:bool=false,
    tab_action:i64=0,
    edit_target:i64= -1, // Keep the Tab-revealed pencil stable until activated or dismissed.
    list_motion:MenuMotion=MenuMotion {..},
    keyboard:bool=false,
    hover:i64= -1,
    root_cursor:i64= -1,
    control:i64=0,
    control_cursor:i64=0,
    control_motion:MenuMotion=MenuMotion {..},
    fast_motion:ToggleMotion=ToggleMotion {..},
    side:i64=0,
    anchor_vh:f32=0.0,
    pointer_x:f32= -1,
    pointer_y:f32= -1,
    previous:i64=ED_NONE,
    query_revision:i64= -1,
    grok_revision:i64= -1,
    rows:i64[MODEL_SLOT_COUNT]=[0;MODEL_SLOT_COUNT],
    defaults:Span[BACKEND_COUNT]=[Span {0,0};BACKEND_COUNT],
    catalog_revision:i64= -1,
    claude_revision:i64= -1,
    prefs_revision:i64= -1,
    unfiltered:i64=0,
    count:i64=0,
}

fn stored_backend(name:const u8[:]) -> i64 {
    for b in 0..BACKEND_COUNT {
        if str_eq(name,backend_name(b)) || str_eq(name,provider_name(backend_to_provider(b))) { return b; }
    }
    -1
}
fn model_id_ok(value:const u8[:]) -> bool {
    if value.len==0 || value.len>256 || value[0]=='-' || !kgpui::valid_utf8(value) { return false; }
    for c in value { if c<=32 || c==127 { return false; } }
    true
}

struct CodexModel {
    slug:Span, label:Span, priority:i64=0,
    images:i64= -1, // -1 not reported, 0 text only, 1 image input
    caps:ModelCaps=ModelCaps {..},
}
struct CodexCatalog {
    entries:CodexModel[CODEX_MODEL_LIMIT]=[CodexModel {..};CODEX_MODEL_LIMIT],
    count:i64=0, revision:i64=0, present:bool=false, automatic:Span, live:bool=false,
}

// This runs after CLI verification, never from a layout or paint callback.
// Keep only public model metadata. Model instructions and the original JSON
// die with the parser buffers. Lower priority numbers come first.
fn codex_read_catalog(path:const u8[:],catalog:CodexCatalog&,data:u8[>..]&) {
    let kind=stat_kind(path,false);
    catalog.present=kind!=0;
    var raw:u8[>..]=[];
    if kind!=1 || stat_size(path,false)>4194304 || !read_file(path,raw) ||
       raw.len>4194304 || !kgpui::valid_utf8(raw) { return; }
    cli_catalog_json(7,raw,catalog,data);
}

fn model_image_capability(item:json::Node?) -> i64 {
    let modes=json::member(item,"input_modalities");
    guard modes else { return -1; }
    match modes.val { Arr => {}, _ => { return -1; }, }
    var mode=modes.first;
    while mode {
        let name,ok=json::as_string(mode);
        if ok && name=="image" { return 1; }
        mode .= mode.next;
    }
    0
}
fn cli_catalog_json(b:i64,raw:const u8[:],catalog:CodexCatalog&,data:u8[>..]&) {
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(raw,nodes,decoded);
    if err.len>0 { return; }
    let response=json::member(root,"response");
    if b==6 && (kar_json_field(root,"type")!="control_response" ||
       kar_json_field(response,"request_id")!="kgame" || kar_json_field(response,"subtype")!="success") { return; }
    let models=if b==6 { json::member(json::member(response,"response"),"models") } else { json::member(root,"models") };
    guard models else { return; }
    match models.val { Arr => {}, _ => { return; }, }
    var item=models.first;
    while item {
        let slug=kar_json_field(item,if b==6 { "value" } else { "slug" });
        if (b==6 || kar_json_field(item,"visibility")=="list") && model_id_ok(slug) {
            let rank,known=json::as_i64(json::member(item,"priority"));
            let priority=if b==6 && slug=="default" { -1 } else if known { rank } else { 2147483647 };
            var pos=catalog.count;
            var duplicate=false;
            for i in catalog.count {
                let prior=catalog.entries[i];
                if data[prior.slug.start..prior.slug.start+prior.slug.len]==slug { duplicate=true; break; }
                if pos==catalog.count && priority<prior.priority { pos=i; }
            }
            if !duplicate && pos<CODEX_MODEL_LIMIT {
                let original=kar_json_field(item,if b==6 { "displayName" } else { "display_name" });
                let display=trim_slice(original);
                var safe=display.len<=128 && display!=slug;
                for c in display { if c<32 || c==127 { safe=false; break; } }
                let id=Span {data.len,slug.len};
                data.append(slug);
                let name=Span {data.len,if safe { display.len } else { 0 }};
                if safe { data.append(display); }
                catalog.count=min(CODEX_MODEL_LIMIT,catalog.count+1);
                var j=catalog.count-1;
                while j>pos { catalog.entries[j]=catalog.entries[j-1]; j--; }
                catalog.entries[pos]=CodexModel {id,name,priority,model_image_capability(item),cli_model_caps(b,item)};
            }
        }
        item .= item.next;
    }
}

fn codex_catalog_refresh(app:AppState&,path:const u8[:]) -> bool {
    if app.codex_models.live { return false; }
    var next=CodexCatalog {..};
    var data:u8[>..]=[];
    codex_read_catalog(path,next,data);
    cli_catalog_publish(app,7,next,data)
}

// Only a complete response from the CLI may supersede a working catalogue.
// Claude emits several JSONL events. Ignore everything except the reply to
// our initialization request, including any system and account metadata.
fn cli_catalog_response(app:AppState&,b:i64,raw:const u8[:]) -> bool {
    if raw.len==0 || raw.len>4194304 || !kgpui::valid_utf8(raw) { return false; }
    var next=CodexCatalog {present:true,live:true,..};
    var data:u8[>..]=[];
    if b==7 { cli_catalog_json(b,raw,next,data); }
    else if b==6 {
        var start=0;
        for i in 0..raw.len+1 {
            if i<raw.len && raw[i]!=10 { continue; }
            if i>start { cli_catalog_json(b,raw[start..i],next,data); }
            if next.count>0 { break; }
            start=i+1;
        }
    }
    if next.count==0 { return false; }
    cli_catalog_publish(app,b,next,data)
}

fn cli_catalog_publish(app:AppState&,b:i64,next:CodexCatalog&,data:const u8[:]) -> bool {
    let old=if b==6 { app.claude_models } else { app.codex_models };
    var changed=next.present!=old.present || next.count!=old.count;
    for i in next.count {
        let row=next.entries[i];
        let id=data[row.slug.start..row.slug.start+row.slug.len];
        let label=data[row.label.start..row.label.start+row.label.len];
        let prev=old.entries[i];
        if i<old.count && app.txt(prev.slug)==id && app.txt(prev.label)==label {
            next.entries[i].slug=prev.slug;
            next.entries[i].label=prev.label;
            if prev.images!=row.images || !same_model_caps(prev.caps,row.caps) { changed=true; }
        } else {
            next.entries[i].slug=app.put_txt(id);
            next.entries[i].label=app.put_txt(label);
            changed=true;
        }
    }
    let prior=default_model_span(app,b);
    var legacy_visible=false;
    for i in next.count {
        if app.txt(next.entries[i].slug)==backend_default_model(b) { legacy_visible=true; break; }
    }
    // Never rewrite a saved deployment or an explicit chat selection. The
    // legacy built-in default is only a fallback when the cache is absent.
    if prior.len==0 || app.txt(prior)==backend_default_model(b) ||
       (prior.start==old.automatic.start && prior.len==old.automatic.len) {
        if next.count>0 { next.automatic=next.entries[0].slug; }
        else if !next.present {
            next.automatic=if app.txt(prior)==backend_default_model(b) { prior } else { app.put_txt(backend_default_model(b)) };
        }
        let selected=next.automatic;
        if app.txt(prior)!=app.txt(selected) { changed=true; }
        app.provider_cfg.models[b]=selected;
        if app.provider_cfg.active_backend==b { app.provider_cfg.active_model=selected; }
        if selected.len>0 {
            for si in app.sessions.len {
                let s=app.sessions[si];
                if s.provider!=backend_to_provider(b) || s.model_mode==2 || session_running(app,s.id) ||
                   chat_has_draft(app,s) { continue; }
                // A failed first attempt can leave a turn record but no
                // resumable thread. Retire only its unavailable built-in ID.
                if s.kar_turns>0 && (s.kar_thread_id.len>0 || legacy_visible || next.count==0 ||
                    app.txt(s.model)!=backend_default_model(b)) { continue; }
                if s.model.len==0 || app.txt(s.model)==backend_default_model(b) || app.txt(s.model)==app.txt(old.automatic) {
                    app.sessions[si].model=selected;
                }
            }
        }
    }
    next.revision=old.revision+(if changed { 1 } else { 0 });
    if b==6 { app.claude_models=next; }
    else { app.codex_models=next; }
    changed
}

fn refresh_codex_models(app:AppState&) -> bool {
    var dir:u8[>..]=[];
    if !env("CODEX_HOME",dir) || dir.len==0 {
        dir.clear();
        if !env("HOME",dir) || dir.len==0 { return false; }
        dir.append("/.codex");
    }
    if dir[0]!='/' || dir.len>4096 { return false; }
    codex_catalog_refresh(app,str(dir,"/models_cache.json"))
}

// Ids reported by `grok models`. The account banner never enters this buffer.
struct GrokModel { slug:Span, caps:ModelCaps=ModelCaps {..} }
struct GrokCatalog {
    entries:GrokModel[GROK_MODEL_LIMIT]=[GrokModel {..};GROK_MODEL_LIMIT],
    count:i64=0, revision:i64=0, present:bool=false, automatic:Span,
}
struct GrokDraft {
    buf:u8[1024]=[0;1024],
    len:i64=0,
    count:i64=0,
    off:i64[GROK_MODEL_LIMIT]=[0;GROK_MODEL_LIMIT],
    n:i64[GROK_MODEL_LIMIT]=[0;GROK_MODEL_LIMIT],
    preferred:u8[256]=[0;256],
    preferred_len:i64=0,
    marked:i64= -1,
    line:u8[288]=[0;288],
    line_len:i64=0,
    overflow:bool=false,
}

fn grok_draft_add(d:GrokDraft&, id:const u8[:], marked:bool) {
    if !model_id_ok(id) { return; }
    for i in d.count {
        if d.buf[d.off[i]..d.off[i]+d.n[i]]==id {
            if marked { d.marked=i; }
            return;
        }
    }
    if d.count>=GROK_MODEL_LIMIT || d.len+id.len>d.buf.len { return; }
    d.off[d.count]=d.len;
    d.n[d.count]=id.len;
    for c in id { d.buf[d.len]=c; d.len++; }
    if marked { d.marked=d.count; }
    d.count++;
}
// `grok models` prints an account line, then "Default model:" and "* id" rows.
// Keep only ids that can be sent back to the CLI.
fn grok_draft_line(d:GrokDraft&, raw:const u8[:]) {
    let line=trim_slice(raw);
    if line.len==0 { return; }
    let prefix="Default model:";
    if str_starts_with(line,prefix) {
        let id=trim_slice(line[prefix.len..]);
        if model_id_ok(id) && id.len<=d.preferred.len {
            for i in id.len { d.preferred[i]=id[i]; }
            d.preferred_len=id.len;
        }
        return;
    }
    if line[0]!='*' || line.len<3 || line[1]!=' ' { return; }
    var i=2;
    while i<line.len && line[i]==' ' { i++; }
    var end=i;
    while end<line.len && line[end]!=' ' { end++; }
    let id=line[i..end];
    let rest=trim_slice(line[end..]);
    if rest.len==0 { grok_draft_add(d,id,false); }
    else if rest=="(default)" { grok_draft_add(d,id,true); }
}
fn grok_draft_emit(d:GrokDraft&) {
    if d.overflow || d.line_len==0 { d.line_len=0; d.overflow=false; return; }
    var copy:u8[>..]=[];
    for i in d.line_len { copy.push(d.line[i]); }
    d.line_len=0;
    grok_draft_line(d,copy);
}
fn grok_draft_feed(d:GrokDraft&, chunk:const u8[:]) {
    for c in chunk {
        if c==10 || c==13 {
            grok_draft_emit(d);
            d.overflow=false;
            continue;
        }
        if d.overflow { continue; }
        if d.line_len>=d.line.len { d.overflow=true; d.line_len=0; continue; }
        d.line[d.line_len]=c;
        d.line_len++;
    }
}
fn grok_draft_flush(d:GrokDraft&) {
    grok_draft_emit(d);
}
fn grok_catalog_has(app:AppState&, id:const u8[:]) -> bool {
    for i in app.grok_models.count {
        if app.txt(app.grok_models.entries[i].slug)==id { return true; }
    }
    false
}
// A saved Grok id the CLI no longer lists cannot be sent. Follow the CLI
// default when the saved value was only the previous default. An explicit
// chat selection stays put while its id is still listed; a removed id with
// no resumable thread moves to the CLI default instead of failing the turn.
fn grok_catalog_publish(app:AppState&, d:GrokDraft&) -> bool {
    grok_draft_flush(d);
    var data:u8[>..]=[];
    var ids:Span[GROK_MODEL_LIMIT]=[Span {0,0};GROK_MODEL_LIMIT];
    var count=0;
    var auto= -1;
    let prefer=d.preferred[..d.preferred_len];
    if d.preferred_len>0 && model_id_ok(prefer) {
        for i in d.count {
            if d.buf[d.off[i]..d.off[i]+d.n[i]]==prefer { auto=i; break; }
        }
        if auto<0 {
            ids[0]=Span {data.len,prefer.len};
            data.append(prefer);
            count=1;
            auto=0;
        }
    }
    for i in d.count {
        if count>=GROK_MODEL_LIMIT { break; }
        let id=d.buf[d.off[i]..d.off[i]+d.n[i]];
        var seen=false;
        for j in count { if data[ids[j].start..ids[j].start+ids[j].len]==id { seen=true; break; } }
        if seen { continue; }
        ids[count]=Span {data.len,id.len};
        data.append(id);
        if auto<0 && d.marked==i { auto=count; }
        count++;
    }
    if count==0 { return false; }
    if auto<0 { auto=0; }
    var next=GrokCatalog {present:true,count:count,..};
    let old=app.grok_models;
    var changed=!old.present || old.count!=count;
    for i in count {
        let id=data[ids[i].start..ids[i].start+ids[i].len];
        if i<old.count && app.txt(old.entries[i].slug)==id { next.entries[i].slug=old.entries[i].slug; }
        else { next.entries[i].slug=app.put_txt(id); changed=true; }
    }
    grok_read_caps(app,next);
    for i in count {
        if !same_model_caps(old.entries[i].caps,next.entries[i].caps) { changed=true; }
    }
    next.automatic=next.entries[auto].slug;
    let legacy=backend_default_model(GROK_BACKEND);
    let prior=default_model_span(app,GROK_BACKEND);
    let prior_id=app.txt(prior);
    let old_auto=app.txt(old.automatic);
    var listed=false;
    for i in count { if app.txt(next.entries[i].slug)==prior_id { listed=true; break; } }
    let tracks=prior.len==0 || prior_id==legacy || (old.automatic.len>0 && prior_id==old_auto);
    if !listed || (tracks && prior_id!=app.txt(next.automatic)) {
        if app.txt(prior)!=app.txt(next.automatic) { changed=true; }
        app.provider_cfg.models[GROK_BACKEND]=next.automatic;
        if app.provider_cfg.active_backend==GROK_BACKEND { app.provider_cfg.active_model=next.automatic; }
    }
    let selected=next.automatic;
    for si in app.sessions.len {
        let s=app.sessions[si];
        if s.provider!=ProviderKind.GrokCli || s.model_mode==2 || session_running(app,s.id) || chat_has_draft(app,s) { continue; }
        let id=app.txt(s.model);
        var known=false;
        for i in count { if app.txt(next.entries[i].slug)==id { known=true; break; } }
        let follows=s.model.len==0 || id==legacy || (old.automatic.len>0 && id==old_auto);
        if known {
            if !follows || id==app.txt(selected) || (s.kar_turns>0 && s.kar_thread_id.len>0) { continue; }
        } else if s.kar_thread_id.len>0 { continue; }
        app.sessions[si].model=selected;
        let _=save_model_choice(app,si);
    }
    if old.automatic.len==0 || app.txt(old.automatic)!=app.txt(next.automatic) { changed=true; }
    next.revision=old.revision+(if changed { 1 } else { 0 });
    app.grok_models=next;
    changed
}

// Unlike the pending model override, these preferences survive new turns.
fn save_chat_preferences(app:AppState&,si:i64) -> bool {
    let s=app.sessions[si];
    let cid=app.txt(s.kar_chat_id);
    let store=app.txt(app.kar_store_dir);
    if cid.len==0 || store.len==0 { return true; }
    if !kar_valid_id(cid) { return false; }
    let dir=str(store,"/",cid);
    let lock=kar_lock_dir(dir);
    if lock<0 { return false; }
    defer kar_unlock_fd(lock);
    let mode=if s.permission==PermissionMode.PlanOnly { "plan" } else if s.permission==PermissionMode.AskBeforeEdits { "ask" } else { "full" };
    let title=if s.kar_turns==0 { app.txt(s.title) } else { "" };
    let record=str("{\"production\":",if s.production_task { "true" } else { "false" },",\"permission\":",kar_json_quote(mode),",\"emptyTitle\":",kar_json_quote(title[..utf8_limit(title,128)]),"}\n");
    write_file_atomic(str(dir,"/preferences.json"),record)
}

fn restore_chat_preferences(app:AppState&,si:i64,dir:const u8[:]) {
    let path=str(dir,"/preferences.json");
    if stat_kind(path,false)!=1 { return; }
    // A damaged preference must not silently elevate access.
    app.sessions[si].permission=PermissionMode.PlanOnly;
    var data:u8[>..]=[];
    if stat_size(path,false)>2048 || !read_file(path,data) { return; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(data,nodes,decoded);
    if err.len>0 { return; }
    let mode=kar_json_field(root,"permission");
    if str_eq(mode,"full") { app.sessions[si].permission=PermissionMode.FullAccess; }
    if str_eq(mode,"ask") { app.sessions[si].permission=PermissionMode.AskBeforeEdits; }
    let production,valid=json::as_bool(json::member(root,"production"));
    app.sessions[si].production_task=valid && production;
    let title=kar_json_field(root,"emptyTitle");
    if app.sessions[si].kar_turns==0 && title.len>0 { app.sessions[si].title=app.put_txt(title); }
}

// A pending selection belongs to the current head, never to a completed
// turn. Another writer advancing the chat supersedes this preference.
fn save_model_choice(app:AppState&,si:i64) -> bool {
    let s=app.sessions[si];
    let cid=app.txt(s.kar_chat_id);
    let store=app.txt(app.kar_store_dir);
    if cid.len==0 || store.len==0 { return true; }
    if !kar_valid_id(cid) { return false; }
    let dir=str(store,"/",cid);
    let lock=kar_lock_dir(dir);
    if lock<0 { return false; }
    defer kar_unlock_fd(lock);
    if kar_last_turn(dir)!=s.kar_turns { return false; }
    let value=str("{\"turn\":",s.kar_turns,",\"backend\":",provider_to_backend(s.provider),
        ",\"model\":",kar_json_quote(app.txt(s.model)),",\"mode\":",s.model_mode,
        ",\"resume\":",if s.kar_thread_id.len>0 { "true" } else { "false" },"}\n");
    write_file_atomic(str(dir,"/model.json"),value)
}
fn restore_model_choice(app:AppState&,si:i64,dir:const u8[:],model_since:i64) {
    let file=str(dir,"/model.json");
    var bytes:u8[>..]=[];
    if stat_kind(file,false)!=1 || stat_size(file,false)>2048 || !read_file(file,bytes) { return; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(bytes,nodes,decoded);
    if err.len>0 { return; }
    let turn,tok=json::as_i64(json::member(root,"turn"));
    let b,bok=json::as_i64(json::member(root,"backend"));
    let resume,rok=json::as_bool(json::member(root,"resume"));
    let id=kar_json_field(root,"model");
    let s=app.sessions[si];
    if !tok || !bok || !rok || turn<0 || turn>s.kar_turns || b<0 || b>=BACKEND_COUNT || !model_id_ok(id) { return; }
    let mode,known=json::as_i64(json::member(root,"mode"));
    // Older mode 1 records already store the resolved backend and model ID.
    let display=if known && mode==2 { 2 } else { 0 };
    if turn<s.kar_turns {
        // A submitted choice can explain the selection mark only while every
        // subsequent turn used it. The actual model and thread come from Kar.
        if display!=0 && turn+1>=model_since && s.provider==backend_to_provider(b) && app.txt(s.model)==id {
            app.sessions[si].model_mode=display;
        }
        return;
    }
    if !resume || app.sessions[si].provider!=backend_to_provider(b) { app.sessions[si].kar_thread_id=arena_empty(); }
    app.sessions[si].provider=backend_to_provider(b);
    app.sessions[si].model=app.put_txt(id);
    app.sessions[si].model_mode=display;
}

fn configured_model(app:AppState&,b:i64) -> const u8[:] {
    let sp=default_model_span(app,b);
    if sp.len>0 { return app.txt(sp); }
    backend_default_model(b)
}
fn menu_model(app:AppState&,sid:i64,b:i64) -> const u8[:] {
    if chat_backend(app,sid)==b {
        let sp=chat_model_span(app,sid);
        if sp.len>0 { return app.txt(sp); }
    }
    configured_model(app,b)
}
// An explicitly enabled first CLI can serve a new chat before the user
// chooses a default. Discovery alone and an expired default never qualify.
fn new_chat_backend(app:AppState&) -> i64 {
    // A pinned default remains the user's choice even while signed out.
    // Never route that chat to another provider during discovery.
    if app.model_prefs.pinned.backend>=0 { return app.model_prefs.pinned.backend; }
    let item=preferred_model(app);
    if settings_ref_slot(app,item)>=0 { return item.backend; }
    let b=app.provider_cfg.active_backend;
    if app.provider_cfg.chosen || b>=6 || app.enabled_clis==0 || model_configured(app,b) { return b; }
    var available:i64= -1;
    for rt in app.runtimes {
        let i=rt.backend_id;
        if !provider_login_backend(i) { continue; }
        let enabled=(app.enabled_clis & (1<<(i-6)))!=0;
        // Do not let the fastest login check capture the next blank chat.
        if rt.cli_status==CliStatus.SigningIn || rt.cli_status==CliStatus.Installing ||
           (rt.cli_status==CliStatus.Checking && (enabled || cli_jobs[i-6].authorized)) ||
           (enabled && rt.cli_status==CliStatus.Pending) { return b; }
        if !enabled || !model_configured(app,i) { continue; }
        if available>=0 { return b; }
        available=i;
    }
    if available>=0 { available } else { b }
}

// Only a pristine composer can adopt a newly configured default. In
// particular a draft in the live editor may not yet be in SessionInfo.
fn chat_has_draft(app:AppState&,s:SessionInfo) -> bool {
    s.draft.len>0 || s.canvas_pending || s.multitask || attachment_count(app,s.id)>0 ||
        (app.composer_session==s.id && (ed_composer.composing || ed_composer.text.len>0))
}
fn adopt_blank_chat_default(app:AppState&,b:i64) -> bool {
    if !model_configured(app,b) || new_chat_backend(app)!=b { return false; }
    let ti=find_tab_idx(app,active_tab_id_for_group(app,app.focused_group));
    if ti<0 || app.tabs[ti].kind!=PaneKind.Chat { return false; }
    let sid=app.tabs[ti].session_id;
    let si=find_session_idx(app,sid);
    if si<0 || app.composer_session!=sid { return false; }
    let s=app.sessions[si];
    if s.worktree_id!=app.active_worktree_id || s.model_mode==2 || s.kar_turns!=0 || s.kar_thread_id.len>0 ||
        s.task_group>=0 || session_running(app,sid) || chat_has_draft(app,s) { return false; }
    for m in app.messages { if m.session_id==sid { return false; } }
    let old=provider_to_backend(s.provider);
    if old!=b && model_configured(app,old) { return false; }
    if s.model.len>0 && app.txt(s.model)!=backend_default_model(old) &&
        app.txt(s.model)!=configured_model(app,old) { return false; }
    let chosen=str(new_chat_model(app,b));
    if old==b && app.txt(s.model)==chosen { return false; }
    if !set_chat_backend(app,sid,b) { return false; }
    if app.txt(app.sessions[si].model)!=chosen { app.sessions[si].model=app.put_txt(chosen); }
    app.sessions[si].model_mode=0;
    if save_model_choice(app,si) { return true; }
    // Another writer may already have advanced the on-disk conversation.
    app.sessions[si]=s;
    for i in app.tabs.len {
        if app.tabs[i].kind==PaneKind.Chat && app.tabs[i].session_id==sid { app.tabs[i].provider=s.provider; }
    }
    false
}

fn usable_model_id(app:AppState&,b:i64,id:const u8[:]) -> bool {
    model_hidden_index(app,b,id)<0 && verified_model_id(app,b,id)
}
fn verified_model_id(app:AppState&,b:i64,id:const u8[:]) -> bool {
    if !model_id_ok(id) { return false; }
    if !provider_login_backend(b) { return true; }
    // A saved conversation can override the configured ID, but it cannot
    // enable a provider that was only discovered by the login check.
    if provider_cli_needs_model(app,b) { return false; }
    let configured=configured_model(app,b);
    // Grok turns use the CLI's own list. A hardcoded fallback is not sendable
    // once that list has been read.
    if b==GROK_BACKEND && app.grok_models.present &&
       (!grok_catalog_has(app,id) || !grok_catalog_has(app,configured)) { return false; }
    model_id_ok(configured) && !(b==7 && app.codex_models.present && app.codex_models.count==0 &&
        (id==backend_default_model(7) || configured==backend_default_model(7)))
}
// API keys (including environment keys) configure their provider. A local
// executable or an answering Ollama server alone does not configure a model.
fn model_configured(app:AppState&,b:i64) -> bool {
    model_provider_verified(app,b) && available_model_id(app,b).len>0
}
fn model_provider_verified(app:AppState&,b:i64) -> bool {
    if b<0 || b>=BACKEND_COUNT || !backend_is_ready(app,b) { return false; }
    if b==5 && app.provider_cfg.models[b].len==0 &&
        !(app.provider_cfg.chosen && app.provider_cfg.active_backend==b && app.provider_cfg.active_model.len>0) { return false; }
    verified_model_id(app,b,configured_model(app,b))
}

// Keep deployment IDs opaque outside this presentation helper. Recognize
// model families, including catalog namespaces, without rewriting aliases.
fn model_display_name(id:const u8[:]) -> u8[>..] {
    var start=0;
    for i in id.len {
        // Mixed-case aliases are opaque even when they start with a known
        // family. Formatting one can collapse distinct deployment names.
        if id[i]>='A' && id[i]<='Z' { return str(id); }
        if id[i]=='/' { start=i+1; }
    }
    let key=id[start..];
    var out:u8[>..]=[];
    var pos=0;
    if str_starts_with(key,"gpt-") { out.append("GPT-"); pos=4; }
    else if str_starts_with(key,"claude-") { out.append("Claude "); pos=7; }
    else if str_starts_with(key,"deepseek-") { out.append("DeepSeek "); pos=9; }
    else if str_starts_with(key,"grok-") { out.append("Grok "); pos=5; }
    else if str_starts_with(key,"gemini-") { out.append("Gemini "); pos=7; }
    else if str_starts_with(key,"qwen") && key.len>4 && key[4]>='0' && key[4]<='9' { out.append("Qwen"); pos=4; }
    else { return str(id); }
    var word=true;
    for i in pos..key.len {
        var c=key[i];
        if c=='-' || c==':' {
            // Anthropic encodes the decimal point in e.g. sonnet-4-5.
            let decimal=key[0]=='c' && i>=2 && key[i-2]=='-' && key[i-1]>='0' && key[i-1]<='9' &&
                i+1<key.len && key[i+1]>='0' && key[i+1]<='9' && (i+2==key.len || key[i+2]=='-');
            out.push(if decimal { '.' } else { ' ' });
            word=true;
            continue;
        }
        if (word || (c=='b' && i>0 && key[i-1]>='0' && key[i-1]<='9')) && c>='a' && c<='z' { c-=32; }
        out.push(c);
        word=false;
    }
    out
}
fn model_choice_label(app:AppState&,sid:i64) -> u8[>..] {
    let b=chat_backend(app,sid);
    if !model_configured(app,b) || !usable_model_id(app,b,menu_model(app,sid,b)) {
        return str(tr(app.zh_locale,"选择模型","Select model"));
    }
    model_label(app,b,menu_model(app,sid,b))
}
fn model_label(app:AppState&,b:i64,id:const u8[:]) -> u8[>..] {
    if b==6 {
        for i in app.claude_models.count {
            let row=app.claude_models.entries[i];
            if row.label.len>0 && app.txt(row.slug)==id { return str(app.txt(row.label)); }
        }
    } else if b==7 {
        for i in app.codex_models.count {
            let row=app.codex_models.entries[i];
            if row.label.len>0 && app.txt(row.slug)==id {
                let label=app.txt(row.label);
                if str_starts_with(id,"gpt-") && id.len==label.len && str_contains_ci(id,label) { return model_display_name(id); }
                return str(label);
            }
        }
    }
    model_display_name(id)
}

fn model_slot_backend(slot:i64) -> i64 {
    if slot<0 || slot>=MODEL_SLOT_COUNT { return -1; }
    if slot>=MODEL_CUSTOM_FIRST { return (slot-MODEL_CUSTOM_FIRST)/MODEL_CUSTOM_PER_API; }
    if slot>=MODEL_SAVED_FIRST { return slot-MODEL_SAVED_FIRST; }
    if slot>=MODEL_CLAUDE_FIRST { return 6; }
    if slot>=MODEL_CODEX_FIRST { return 7; }
    if slot>=BACKEND_COUNT { return GROK_BACKEND; }
    slot
}
fn model_slot_id(app:AppState&,sid:i64,slot:i64) -> const u8[:] {
    if slot<0 || slot>=MODEL_SLOT_COUNT { return ""; }
    if slot<BACKEND_COUNT {
        let id=menu_model(app,sid,slot);
        return if usable_model_id(app,slot,id) { id } else { available_model_id(app,slot) };
    }
    catalog_slot_id(app,slot)
}
fn catalog_slot_id(app:AppState&,slot:i64) -> const u8[:] {
    if slot<BACKEND_COUNT || slot>=MODEL_SLOT_COUNT { return ""; }
    if slot>=MODEL_CUSTOM_FIRST { return app.txt(app.model_prefs.custom[slot-MODEL_CUSTOM_FIRST]); }
    if slot>=MODEL_SAVED_FIRST { return configured_model(app,slot-MODEL_SAVED_FIRST); }
    if slot>=MODEL_CLAUDE_FIRST {
        let k=slot-MODEL_CLAUDE_FIRST;
        if k>=app.claude_models.count { return ""; }
        return app.txt(app.claude_models.entries[k].slug);
    }
    if slot>=MODEL_CODEX_FIRST {
        let k=slot-MODEL_CODEX_FIRST;
        if k<0 || k>=app.codex_models.count { return ""; }
        return app.txt(app.codex_models.entries[k].slug);
    }
    let k=slot-MODEL_GROK_FIRST;
    if k<0 || k>=app.grok_models.count { return ""; }
    app.txt(app.grok_models.entries[k].slug)
}
fn model_add_option(app:AppState&,sid:i64,slot:i64,q:const u8[:]) {
    let b=model_slot_backend(slot);
    let id=model_slot_id(app,sid,slot);
    if id.len==0 || !usable_model_id(app,b,id) || (slot>=BACKEND_COUNT && id==model_slot_id(app,sid,b)) { return; }
    // The chat override occupies the provider's first row. Keep its saved
    // default searchable, without duplicating a CLI catalogue row.
    if slot>=MODEL_CUSTOM_FIRST && id==configured_model(app,b) { return; }
    if slot>=MODEL_SAVED_FIRST && slot<MODEL_CUSTOM_FIRST {
        let first=if b==6 { MODEL_CLAUDE_FIRST } else if b==7 { MODEL_CODEX_FIRST } else { MODEL_GROK_FIRST };
        let count=if b==6 { app.claude_models.count } else if b==7 { app.codex_models.count }
            else if b==GROK_BACKEND { app.grok_models.count } else { 0 };
        for k in count { if id==model_slot_id(app,sid,first+k) { return; } }
    }
    app.model_menu.unfiltered++;
    if q.len>0 && !str_contains_ci(backend_name(b),q) && !str_contains_ci(id,q) &&
       !str_contains_ci(model_label(app,b,id),q) { return; }
    app.model_menu.rows[app.model_menu.count]=slot;
    app.model_menu.count++;
}
fn model_owner(app:AppState&) -> i64 {
    if app.top_view!=TopView.Workspace || app.palette_open || app.create_modal_open || app.floating_terminal_open { return -1; }
    let ti=find_tab_idx(app,active_tab_id_for_group(app,app.focused_group));
    if ti<0 || app.tabs[ti].kind!=PaneKind.Chat || app.tabs[ti].worktree_id!=app.active_worktree_id { return -1; }
    app.tabs[ti].session_id
}
fn choose_model(app:AppState&,sid:i64,b:i64,value:const u8[:],now:i64) -> bool {
    let si=find_session_idx(app,sid);
    if si<0 || model_owner(app)!=sid || !model_configured(app,b) || !usable_model_id(app,b,value) { return false; }
    if session_running(app,sid) {
        show_toast(app,tr(app.zh_locale,"生成结束后可以切换模型","Wait for this response to finish"),false,now);
        return true;
    }
    let id=str(value);
    if !set_chat_backend(app,sid,b) { return false; }
    if !str_eq(app.txt(app.sessions[si].model),id) { app.sessions[si].model=app.put_txt(id); }
    app.sessions[si].model_mode=2;
    if app.context_panel.preview==sid { app.context_panel.data=context_usage(app,sid); }
    if app.context_panel.report==sid { app.context_panel.report_data=context_usage(app,sid); }
    close_popovers(app);
    if !save_model_choice(app,si) {
        show_toast(app,tr(app.zh_locale,"模型已切换，但未能保存到会话","Model changed for this run only"),true,now);
    }
    true
}
fn cycle_chat_model(app:AppState&,now:i64) -> bool {
    let sid=model_owner(app);
    if sid<0 { return false; }
    let b=chat_backend(app,sid);
    for i in 1..BACKEND_COUNT {
        let next=(b+i)%BACKEND_COUNT;
        if model_configured(app,next) { return choose_model(app,sid,next,available_model_id(app,next),now); }
    }
    show_toast(app,tr(app.zh_locale,"没有其他可用模型","No other model is ready"),false,now);
    true
}

fn rebuild_model_rows(app:AppState&) {
    // Typing from the first level, including a native IME mark, opens search.
    if app.model_menu_open && !app.model_menu.choices && (ed_model_filter.composing ||
       (ed_model_filter.text.len>0 && app.model_menu.query_revision!=ed_model_filter.revision)) {
        app.model_menu.control=0;
        app.model_menu.control_motion=MenuMotion {..};
        app.model_menu.choices=true;
    }
    var mask:i64=0;
    var changed=false;
    for i in 0..BACKEND_COUNT {
        if !model_configured(app,i) { continue; }
        mask |= 1 << i;
        if app.model_menu.defaults[i]!=default_model_span(app,i) { changed=true; }
    }
    if app.model_menu.editing>=0 {
        if (mask & (1 << app.model_menu.editing))!=0 { return; }
        app.model_menu.editing= -1;
        editor_set(ED_MODEL_FILTER,model_saved_filter);
        model_saved_filter.clear();
    }
    if !changed && app.model_menu.query_revision==ed_model_filter.revision && app.model_menu.configured==mask &&
       app.model_menu.prefs_revision==app.model_prefs.revision &&
       app.model_menu.claude_revision==app.claude_models.revision &&
       app.model_menu.catalog_revision==app.codex_models.revision &&
       app.model_menu.grok_revision==app.grok_models.revision { return; }
    app.model_menu.configured=mask;
    app.model_menu.prefs_revision=app.model_prefs.revision;
    app.model_menu.catalog_revision=app.codex_models.revision;
    app.model_menu.claude_revision=app.claude_models.revision;
    app.model_menu.grok_revision=app.grok_models.revision;
    app.model_menu.query_revision=ed_model_filter.revision;
    let sid=app.model_menu.owner;
    let b=chat_backend(app,sid);
    let q=trim_slice(ed_model_filter.text);
    app.model_menu.count=0;
    app.model_menu.cursor=0;
    app.model_menu.scroll=0;
    app.model_menu.hover= -1;
    app.model_menu.control=0;
    app.model_menu.root_cursor= -1;
    app.model_menu.keyboard=false;
    app.model_menu.tab_action=0;
    app.model_menu.edit_target= -1;
    // Put the current provider first only while it is still configured.
    app.model_menu.unfiltered=0;
    for j in 0..BACKEND_COUNT+1 {
        let i=if j==0 { b } else { j-1 };
        if (j>0 && i==b) || (mask & (1 << i))==0 { continue; }
        app.model_menu.defaults[i]=default_model_span(app,i);
        model_add_option(app,sid,i,q);
        if i==b { model_add_option(app,sid,MODEL_SAVED_FIRST+i,q); }
        if i==GROK_BACKEND {
            for k in app.grok_models.count { model_add_option(app,sid,MODEL_GROK_FIRST+k,q); }
        } else if i==7 {
            for k in app.codex_models.count { model_add_option(app,sid,MODEL_CODEX_FIRST+k,q); }
        } else if i==6 {
            for k in app.claude_models.count { model_add_option(app,sid,MODEL_CLAUDE_FIRST+k,q); }
        } else if i<6 {
            for k in 0..MODEL_CUSTOM_PER_API { model_add_option(app,sid,MODEL_CUSTOM_FIRST+i*MODEL_CUSTOM_PER_API+k,q); }
        }
    }
}
fn begin_model_menu(app:AppState&) {
    model_saved_filter.clear();
    app.model_menu=ModelMenu {owner:model_owner(app),previous:app.active_editor_id,..};
    app.model_menu_open=true;
    app.active_editor_id=ED_MODEL_FILTER;
    app.pty_focused=false;
    editor_set(ED_MODEL_FILTER,"");
    rebuild_model_rows(app);
}
fn model_menu_tick(app:AppState&,now:i64) -> bool {
    let visible=app.model_menu_open && app.model_menu.choices;
    if !app.model_menu_open && app.model_menu.list_motion.value==0 { return false; }
    let before=app.model_menu.list_motion.value;
    let moving=menu_step(app.model_menu.list_motion,visible,now,app.reduced_motion);
    let sub=app.model_menu.control_motion.value;
    let sliding=menu_step(app.model_menu.control_motion,app.model_menu_open && app.model_menu.control!=0,now,app.reduced_motion);
    let thumb=app.model_menu.fast_motion.thumb;
    let toggling=toggle_step(app.model_menu.fast_motion,model_controls(app).tuning.fast==1,now,app.reduced_motion);
    moving || sliding || toggling || before!=app.model_menu.list_motion.value ||
        sub!=app.model_menu.control_motion.value || thumb!=app.model_menu.fast_motion.thumb
}
fn menu_room(anchor:kgpui::Rect,height:f32) -> f32 {
    max(0.0,max(anchor.y,height-anchor.y-anchor.h)-20.0)
}
fn model_count(app:AppState&) -> i64 { app.model_menu.count }
fn model_place(app:AppState&) {
    let a=app.model_anchor;
    if a.w<=0 || a.h<=0 { return; }
    if app.model_menu.anchor_vh > 0.0 && abs(app.model_menu.anchor_vh - app.viewport_h) > 0.5 { return; }
    let above=a.y;
    let below=app.viewport_h-a.y-a.h;
    let side=app.model_menu.side;
    let room=if side<0 { above } else { below };
    let other=if side<0 { below } else { above };
    // Keep the same edge through filtering and expansion. Only reconsider
    // on resize if a row no longer fits or the other side gains three rows.
    if side==0 || room<169 || (room<388 && other>room+96) {
        app.model_menu.side=if above>below { -1 } else { 1 };
    }
}
fn model_root_rect(app:AppState&) -> kgpui::Rect {
    let a=app.model_anchor;
    let w=min(230.0,max(1.0,app.viewport_w-16.0));
    let x=clamp(a.x+a.w-w,8.0,max(8.0,app.viewport_w-w-8.0));
    let count=model_controls(app).count;
    let h:f32=if count==0 { MODEL_ROOT_HEIGHT } else { 57+32*count };
    let y=if app.model_menu.side<0 { a.y-h-4.0 } else { a.y+a.h+4.0 };
    kgpui::Rect {x,clamp(y,8.0,max(8.0,app.viewport_h-h-8.0)),w,h}
}
fn model_list_origin(app:AppState&) -> kgpui::Rect {
    let root=model_root_rect(app);
    let w=min(245.0,max(1.0,app.viewport_w-16.0));
    let right=root.x+root.w-4.0;
    let left=root.x-w+4.0;
    let x=if right+w<=app.viewport_w-8.0 { right } else { left };
    // Anchor to the unfiltered list. Reserving eight rows for one provider
    // leaves a dead gap between the trigger and submenu above the composer.
    let n=app.model_menu.unfiltered;
    let full:f32=max(142.0,52.0+(model_content_height(n) as f32));
    let h=min(min(MODEL_LIST_HEIGHT,full),max(1.0,app.viewport_h-16.0));
    let y=min(root.y+root.h-90.0,max(8.0,app.viewport_h-8.0-h));
    kgpui::Rect {clamp(x,8.0,max(8.0,app.viewport_w-w-8.0)),y,w,h}
}

// The search field is fixed. One set of content coordinates drives clipping,
// pointer eligibility, keyboard navigation and the scroll thumb.
struct ModelList {
    first:i64=0, more:i64=0, height:i64=0, limit:i64=0,
}
fn model_content_height(count:i64) -> i64 {
    let initial=if count==0 { 38 } else { 0 };
    initial+(if count>0 { 41+32*count } else { 0 })+13+32
}
fn model_list(app:AppState&) -> ModelList {
    let m=app.model_menu;
    var layout=ModelList {..};
    layout.first=if m.count>0 { 41 } else { 0 };
    let content=model_content_height(m.count);
    layout.more=content-32;
    layout.height=min(content,max(1,(model_list_origin(app).h as! i64)-52));
    layout.limit=content-layout.height;
    layout
}
fn model_offset(layout:ModelList,i:i64,count:i64) -> i64 {
    if i==count { return layout.more; }
    layout.first+32*i
}
// Paint the same clipped rows during the fade out, but stop accepting actions
// as soon as the menu closes.
fn model_row_in_bounds(layout:ModelList,m:ModelMenu,i:i64) -> bool {
    if i<0 || i>m.count { return false; }
    let y=model_offset(layout,i,m.count)-m.scroll;
    y<layout.height && y+32>0
}
fn model_in_view(app:AppState&,i:i64) -> bool {
    let m=app.model_menu;
    m.choices && m.editing<0 && model_row_in_bounds(model_list(app),m,i)
}
fn model_options_current(app:AppState&,b:i64) -> bool {
    model_configured(app,b) && app.model_menu.query_revision==ed_model_filter.revision &&
        app.model_menu.defaults[b]==default_model_span(app,b) &&
        app.model_menu.prefs_revision==app.model_prefs.revision &&
        app.model_menu.claude_revision==app.claude_models.revision &&
        app.model_menu.catalog_revision==app.codex_models.revision &&
        app.model_menu.grok_revision==app.grok_models.revision
}
fn model_visible(app:AppState&,slot:i64) -> bool {
    if !model_options_current(app,model_slot_backend(slot)) { return false; }
    for i in app.model_menu.count {
        if app.model_menu.rows[i]==slot { return model_in_view(app,i); }
    }
    false
}
fn model_reveal(app:AppState&,i:i64) {
    let layout=model_list(app);
    let y=model_offset(layout,i,app.model_menu.count);
    app.model_menu.scroll=clamp(app.model_menu.scroll,max(0,y+32-layout.height),min(y,layout.limit));
}
fn model_edit_current(app:AppState&) -> i64 {
    let m=app.model_menu;
    if m.count==0 { return 0; }
    let i=clamp(m.cursor,0,m.count-1);
    app.model_menu.cursor=i;
    app.model_menu.edit_target=m.rows[i];
    model_reveal(app,i);
    MODEL_EDIT+m.rows[i]
}
fn model_tab(app:AppState&,reverse:bool) {
    let m=app.model_menu;
    var actions:i64[>..]=[];
    actions.push(0);
    if m.editing>=0 {
        actions.push(MODEL_DEFAULT);
        if usable_model_id(app,m.editing,trim_slice(ed_model_filter.text)) { actions.push(MODEL_APPLY); }
        actions.push(MODEL_BACK);
    } else {
        if m.count>0 { actions.push(MODEL_EDIT+m.rows[clamp(m.cursor,0,m.count-1)]); }
        actions.push(MODEL_MORE);
    }
    var position=0;
    for i in actions.len { if actions[i]==m.tab_action { position=i; break; } }
    let delta=if reverse { -1 } else { 1 };
    let focus=actions[(position+delta+actions.len)%actions.len];
    app.model_menu.tab_action=focus;
    app.model_menu.edit_target= -1;
    if m.editing>=0 { return; }
    if focus==MODEL_MORE { model_reveal(app,m.count); }
    else if focus==0 { model_reveal(app,m.cursor); }
    else { let _=model_edit_current(app); }
}
fn model_pick(app:AppState&,slot:i64,now:i64) -> bool {
    let sid=app.model_menu.owner;
    let b=model_slot_backend(slot);
    if !model_configured(app,b) { return false; }
    let id=model_slot_id(app,sid,slot);
    choose_model(app,sid,b,id,now)
}
fn model_action(app:AppState&,act:i64,now:i64) -> bool {
    if !app.model_menu_open { return false; }
    let m=app.model_menu;
    if model_owner(app)!=m.owner { close_popovers(app); return true; }
    app.model_menu.tab_action=0;
    app.model_menu.hover= -1;
    if act>MODEL_CONFIG && act<=MODEL_TUNE_END { return control_action(app,act,now); }
    if act==MODEL_OPEN && m.editing<0 {
        app.model_menu.control=0;
        app.model_menu.control_motion=MenuMotion {..};
        app.model_menu.choices=true;
        app.active_editor_id=ED_MODEL_FILTER;
        return true;
    }
    if !m.choices { return false; }
    if act==MODEL_BACK && m.editing<0 {
        app.model_menu.choices=false;
        app.model_menu.edit_target= -1;
        app.text_drag.id=ED_NONE;
        return true;
    }
    if act==MODEL_MORE && model_in_view(app,m.count) { return settings_action(app,SET_MODELS,now); }
    if act==MODEL_BACK && m.editing>=0 {
        app.model_menu.editing= -1;
        editor_set(ED_MODEL_FILTER,model_saved_filter);
        model_saved_filter.clear();
        // The result list and cursor never changed while editing the ID.
        app.model_menu.query_revision=ed_model_filter.revision;
        return true;
    }
    if act==MODEL_CLEAR && m.editing<0 && ed_model_filter.text.len>0 {
        editor_set(ED_MODEL_FILTER,"");
        rebuild_model_rows(app);
        return true;
    }
    if act>=MODEL_EDIT && act<MODEL_EDIT+MODEL_SLOT_COUNT && m.editing<0 {
        let b=act-MODEL_EDIT;
        if !model_visible(app,b) { return false; }
        if m.edit_target!=b && (ed_model_filter.text.len==0 || m.cursor<0 || m.cursor>=m.count || m.rows[m.cursor]!=b) { return false; }
        app.model_menu.edit_target= -1;
        model_saved_filter.clear();
        model_saved_filter.append(ed_model_filter.text);
        app.model_menu.editing=model_slot_backend(b);
        editor_set(ED_MODEL_FILTER,model_slot_id(app,m.owner,b));
        let _=ed_model_filter.select_range(0,max(0,ed_model_filter.boundaries.len-1));
        return true;
    }
    if act==MODEL_DEFAULT && m.editing>=0 {
        editor_set(ED_MODEL_FILTER,configured_model(app,m.editing));
        return true;
    }
    if act==MODEL_APPLY && m.editing>=0 && model_configured(app,m.editing) {
        return choose_model(app,m.owner,m.editing,trim_slice(ed_model_filter.text),now);
    }
    if act>=MODEL_ROW && act<MODEL_ROW+MODEL_SLOT_COUNT && m.editing<0 {
        let b=act-MODEL_ROW;
        if !model_visible(app,b) { return false; }
        return model_pick(app,b,now);
    }
    false
}

fn menu_pointer(app:AppState&,tree:kgpui::Tree&,x:f32,y:f32) {
    // Repeated events at a stationary pointer must not steal keyboard focus.
    if x==app.model_menu.pointer_x && y==app.model_menu.pointer_y { return; }
    app.model_menu.pointer_x=x;
    app.model_menu.pointer_y=y;
    app.model_menu.tab_action=0;
    let target=tree.hit_target(kgpui::Point {x,y});
    if app.permission_menu_open {
        for i in 0..3 {
            if tree.contains_target(72000000+ACT_SET_PERM_BASE+i,target) { app.permission_index=i; break; }
        }
    } else if app.model_menu_open && app.model_menu.editing<0 {
        app.model_menu.root_cursor= -1;
        app.model_menu.keyboard=false;
        app.model_menu.hover= -1;
        if tree.contains_target(72000000+MODEL_OPEN,target) {
            let _=model_action(app,MODEL_OPEN,app.motion.now_ms);
            return;
        }
        let c=model_controls(app);
        for i in c.count {
            let act=c.rows[i];
            if tree.contains_target(72000000+act,target) {
                open_control(app,c,if act==MODEL_FAST { 0 } else { act });
                return;
            }
        }
        if !app.model_menu.choices {
            let choices=control_choices(c,app.model_menu.control);
            for i in choices.len {
                if tree.contains_target(72000000+choices[i],target) { app.model_menu.control_cursor=i; break; }
            }
            return;
        }
        if tree.contains_target(72000000+MODEL_MORE,target) { app.model_menu.cursor=app.model_menu.count; }
        for i in app.model_menu.count {
            let b=app.model_menu.rows[i];
            if tree.contains_target(72000000+MODEL_ROW+b,target) || target==MODEL_GUTTER+b {
                app.model_menu.cursor=i;
                app.model_menu.hover=i;
                break;
            }
        }

    }
}
fn menu_events(app:AppState&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64) -> bool {
    for e in events {
        if e.kind==gfx::EVENT_FOCUS_LOST { close_popovers(app); return true; }
        if e.kind==gfx::EVENT_MOUSE_BUTTON && e.button==gfx::MOUSE_LEFT && e.down && app.model_menu_open && app.model_menu.choices {
            app.model_menu.tab_action=0;
            let _=text_pointer(app,tree,ED_MODEL_FILTER,ed_model_filter,tl_model_filter,e.x,e.y,max(1,e.clicks),(e.mods & gfx::MOD_SHIFT)!=0);
        }
        if e.kind==gfx::EVENT_MOUSE_MOTION {
            if app.text_drag.id==ED_MODEL_FILTER { let _=drag_text(app,tree,e.x,e.y); }
            else { menu_pointer(app,tree,e.x,e.y); }
        }
        if e.kind==gfx::EVENT_MOUSE_BUTTON && !e.down { app.text_drag.id=ED_NONE; }
        let down=e.kind==gfx::EVENT_KEY && e.down;
        let sc=e.scancode;
        if down && app.model_menu_open && sc==gfx::scancode("/") && !ed_model_filter.composing &&
           (e.mods & (gfx::MOD_CTRL | gfx::MOD_GUI | gfx::MOD_ALT | gfx::MOD_SHIFT))==gfx::MOD_GUI {
            if !e.repeat { close_popovers(app); return true; }
            continue;
        }
        if down && sc==gfx::scancode("Escape") && !ed_model_filter.composing {
            if e.repeat { continue; }
            if app.model_menu_open && app.model_menu.control!=0 {
                open_control(app,model_controls(app),0);
                return true;
            }
            if app.model_menu_open && app.model_menu.choices { return model_action(app,MODEL_BACK,now); }
            close_popovers(app);
            return true;
        }
        let wheel=e.kind==gfx::EVENT_MOUSE_WHEEL && e.y!=0;
        let arrow=down && (sc==gfx::scancode("Up") || sc==gfx::scancode("Down"));
        let enter=down && (sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter"));
        let step=if (wheel && e.y>0) || (arrow && sc==gfx::scancode("Up")) { -1 } else { 1 };
        if app.permission_menu_open {
            if arrow { app.permission_index=(app.permission_index+step+3)%3; }
            if enter { return handle_action(app,ACT_SET_PERM_BASE+app.permission_index,now); }
            continue;
        }
        if !ed_model_filter.composing {
            if enter && e.repeat { continue; }
            if !app.model_menu.choices {
                let c=model_controls(app);
                let tab=down && sc==gfx::scancode("Tab");
                let right=down && sc==gfx::scancode("Right");
                if app.model_menu.control!=0 {
                    let choices=control_choices(c,app.model_menu.control);
                    if choices.len==0 || (down && sc==gfx::scancode("Left")) {
                        open_control(app,c,0);
                        continue;
                    }
                    if arrow || tab {
                        let dir=if tab && (e.mods & gfx::MOD_SHIFT)!=0 { -1 } else { step };
                        app.model_menu.control_cursor=(app.model_menu.control_cursor+dir+choices.len)%choices.len;
                        app.model_menu.keyboard=true;
                        continue;
                    }
                    if enter { return model_action(app,choices[app.model_menu.control_cursor],now); }
                    if right { continue; }
                } else if c.count>0 {
                    let cursor=app.model_menu.root_cursor;
                    if arrow || tab {
                        let dir=if tab && (e.mods & gfx::MOD_SHIFT)!=0 { -1 } else { step };
                        app.model_menu.root_cursor=if cursor<0 { if dir<0 { c.count } else { 0 } } else { (cursor+dir+c.count+1)%(c.count+1) };
                        app.model_menu.keyboard=true;
                        continue;
                    }
                    if cursor>=0 && cursor<=c.count && (enter || right || (down && sc==gfx::scancode("Space") && c.rows[cursor]==MODEL_FAST)) {
                        if !e.repeat && !(right && c.rows[cursor]==MODEL_FAST) { return model_action(app,c.rows[cursor],now); }
                        continue;
                    }
                }
                if enter || arrow || (down && (sc==gfx::scancode("Right") || sc==gfx::scancode("Tab"))) {
                    if !e.repeat { let _=model_action(app,MODEL_OPEN,now); }
                    continue;
                }
                if wheel { continue; }
            }
            if down || wheel || e.kind==gfx::EVENT_TEXT {
                app.model_menu.hover= -1;
            }
            if down && sc==gfx::scancode("Tab") {
                model_tab(app,(e.mods & gfx::MOD_SHIFT)!=0);
                continue;
            }
            if enter && app.model_menu.tab_action>0 { return model_action(app,app.model_menu.tab_action,now); }
            if down || wheel || e.kind==gfx::EVENT_TEXT {
                app.model_menu.tab_action=0;
                app.model_menu.edit_target= -1;
            }
            let m=app.model_menu;
            if (wheel || arrow) && m.editing<0 {
                app.model_menu.keyboard=arrow;
                if wheel {
                    let layout=model_list(app);
                    app.model_menu.scroll=clamp(m.scroll+step*32,0,layout.limit);
                    // A hidden row cannot remain the implicit Return target.
                    if !model_in_view(app,m.cursor) {
                        for i in 0..m.count+1 {
                            if model_in_view(app,i) { app.model_menu.cursor=i; break; }
                        }
                    }
                } else {
                    let next=m.cursor+step;
                    let i=if next>m.count { 0 } else if next<0 { m.count } else { next };
                    app.model_menu.cursor=i;
                    model_reveal(app,i);
                }
                continue;
            }
            if down && ed_model_filter.text.len==0 && m.editing<0 && m.choices && sc==gfx::scancode("Left") {
                return model_action(app,MODEL_BACK,now);
            }
            if enter && m.editing<0 && (e.mods & gfx::MOD_GUI)!=0 {
                let edit=model_edit_current(app);
                if edit>0 { return model_action(app,edit,now); }
                continue;
            }
            if enter {
                if m.editing>=0 { return model_action(app,MODEL_APPLY,now); }
                if m.cursor<m.count { return model_action(app,MODEL_ROW+m.rows[m.cursor],now); }
                if m.keyboard { return model_action(app,MODEL_MORE,now); }
                continue;
            }
        }
        if down || e.kind==gfx::EVENT_TEXT {
            let _=editor_edit_events(ED_MODEL_FILTER,[e]);
            rebuild_model_rows(app);
        }
    }
    events.len>0
}
