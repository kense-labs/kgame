namespace kgame;
import os;
import std;
import json;
import kgpui;

// Zero effort/context and an unset speed leave the CLI's preferences alone.
// Only these numeric values cross the asynchronous transport boundary.
struct ModelTuning {
    effort:i64=0, fast:i64= -1, context:i64=0,
}
struct ModelCaps {
    efforts:i64=0, default_effort:i64=0, fast:bool=false,
    context:i64=0, max_context:i64=0,
}
let MAX_EFFORT_ID:i64=9;

fn effort_name(i:i64) -> const u8[:] {
    match i {
        1 => "minimal", 2 => "low", 3 => "medium", 4 => "high", 5 => "xhigh",
        6 => "max", 7 => "ultra", 8 => "persistent", 9 => "none", _ => "",
    }
}
fn effort_id(name:const u8[:]) -> i64 {
    for i in 1..MAX_EFFORT_ID+1 { if effort_name(i)==name { return i; } }
    0
}
fn effort_available(caps:ModelCaps,i:i64) -> bool {
    i>0 && i<=MAX_EFFORT_ID && (caps.efforts & (1<<i))!=0
}
fn same_model_caps(a:ModelCaps,b:ModelCaps) -> bool {
    a.efforts==b.efforts && a.default_effort==b.default_effort && a.fast==b.fast &&
    a.context==b.context && a.max_context==b.max_context
}
fn effort_caps(levels:json::Node?,key:const u8[:],preferred:const u8[:]) -> ModelCaps {
    var caps=ModelCaps {..};
    guard levels else { return caps; }
    match levels.val { Arr => {}, _ => { return caps; }, }
    var item=levels.first;
    while item {
        let value,ok=json::as_string(item);
        let level=if ok { effort_id(value) } else { effort_id(kar_json_field(item,key)) };
        if level>0 {
            caps.efforts|=1<<level;
            let selected,_=json::as_bool(json::member(item,"default"));
            if selected { caps.default_effort=level; }
        }
        item .= item.next;
    }
    let reported=effort_id(preferred);
    if effort_available(caps,reported) { caps.default_effort=reported; }
    caps
}
fn codex_fast_supported(tiers:json::Node?) -> bool {
    guard tiers else { return false; }
    match tiers.val { Arr => {}, _ => { return false; }, }
    var item=tiers.first;
    while item {
        if kar_json_field(item,"id")=="priority" { return true; }
        let tier,ok=json::as_string(item);
        if ok && tier=="fast" { return true; }
        item .= item.next;
    }
    false
}
fn cli_model_caps(b:i64,item:json::Node?) -> ModelCaps {
    if b==6 {
        let supported,reported=json::as_bool(json::member(item,"supportsEffort"));
        if reported && !supported { return ModelCaps {..}; }
        return effort_caps(json::member(item,"supportedEffortLevels"),"id",kar_json_field(item,"defaultEffortLevel"));
    }
    if b==GROK_BACKEND {
        let supported,reported=json::as_bool(json::member(item,"supports_reasoning_effort"));
        if reported && !supported { return ModelCaps {..}; }
        // The headless CLI exposes --reasoning-effort. The interactive
        // /context-window picker isn't a flag, nor is Fast a built-in tier.
        return effort_caps(json::member(item,"reasoning_efforts"),"id",kar_json_field(item,"reasoning_effort"));
    }
    if b!=7 { return ModelCaps {..}; }
    var caps=effort_caps(json::member(item,"supported_reasoning_levels"),"effort",kar_json_field(item,"default_reasoning_level"));
    caps.fast=codex_fast_supported(json::member(item,"service_tiers")) ||
        codex_fast_supported(json::member(item,"additional_speed_tiers"));
    let normal,known=json::as_i64(json::member(item,"context_window"));
    let expanded,has_max=json::as_i64(json::member(item,"max_context_window"));
    if known && normal>0 {
        caps.context=normal;
        if has_max && expanded>normal { caps.max_context=expanded; }
    }
    caps
}

// "grok models" owns the set of selectable IDs. Match only those IDs to
// the CLI's published cache, retaining no account, endpoint or key data.
fn grok_read_caps(app:AppState&,catalog:GrokCatalog&) {
    var home:u8[>..]=[];
    if !env("GROK_HOME",home) || home.len==0 {
        home.clear();
        if !env("HOME",home) || home.len==0 { return; }
        home.append("/.grok");
    }
    if home[0]!='/' || home.len>4096 { return; }
    let path=str(home,"/models_cache.json");
    var raw:u8[>..]=[];
    if stat_kind(path,false)!=1 || stat_size(path,false)>4194304 || !read_file(path,raw) { return; }
    grok_caps_json(app,catalog,raw);
}
fn grok_caps_json(app:AppState&,catalog:GrokCatalog&,raw:const u8[:]) {
    if raw.len==0 || raw.len>4194304 || !kgpui::valid_utf8(raw) { return; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(raw,nodes,decoded);
    if err.len>0 { return; }
    let models=json::member(root,"models");
    for i in catalog.count {
        let id=app.txt(catalog.entries[i].slug);
        let info=json::member(json::member(models,id),"info");
        if kar_json_field(info,"id")==id { catalog.entries[i].caps=cli_model_caps(GROK_BACKEND,info); }
    }
}
fn model_caps(app:AppState&,b:i64,id:const u8[:]) -> ModelCaps {
    if b==GROK_BACKEND {
        for i in app.grok_models.count {
            let row=app.grok_models.entries[i];
            if app.txt(row.slug)==id { return row.caps; }
        }
    } else if b==7 {
        for i in app.codex_models.count {
            let row=app.codex_models.entries[i];
            if app.txt(row.slug)==id { return row.caps; }
        }
    } else if b==6 {
        for i in app.claude_models.count {
            let row=app.claude_models.entries[i];
            if app.txt(row.slug)==id { return row.caps; }
        }
    }
    ModelCaps {..}
}
fn validated_model_tuning(caps:ModelCaps,requested:ModelTuning) -> ModelTuning {
    var result=ModelTuning {..};
    if effort_available(caps,requested.effort) { result.effort=requested.effort; }
    if caps.fast && (requested.fast==0 || requested.fast==1) { result.fast=requested.fast; }
    if caps.max_context>caps.context && caps.context>0 &&
       (requested.context==caps.context || requested.context==caps.max_context) {
        result.context=requested.context;
    }
    result
}
