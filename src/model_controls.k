namespace kgame;
import std;
import json;
import kgpui;
import math;

// Persist per provider + exact model ID, independent of list order. A catalogue
// refresh may remove a level, so never forward a saved preference unchecked.
let TUNING_LIMIT:i64=128;
struct SavedTuning {
    model:ModelRef=ModelRef {..},
    value:ModelTuning=ModelTuning {..},
}
struct TuningStore {
    items:SavedTuning[TUNING_LIMIT]=[SavedTuning {..};TUNING_LIMIT],
    count:i64=0,
}
fn tuning_index(app:AppState&,b:i64,id:const u8[:]) -> i64 {
    for i in app.tuning.count {
        let item=app.tuning.items[i].model;
        if item.backend==b && app.txt(item.id)==id { return i; }
    }
    -1
}
fn model_tuning(app:AppState&,sid:i64,b:i64,id:const u8[:]) -> ModelTuning {
    let i=tuning_index(app,b,id);
    if i<0 { return ModelTuning {..}; }
    validated_model_tuning(model_caps(app,b,id),app.tuning.items[i].value)
}
fn set_model_tuning(app:AppState&,b:i64,id:const u8[:],value:ModelTuning) -> bool {
    if b<6 || b>=BACKEND_COUNT || !model_id_ok(id) { return false; }
    var i=tuning_index(app,b,id);
    if i<0 {
        i=app.tuning.count;
        if i>=TUNING_LIMIT { return false; }
        app.tuning.items[i].model=ModelRef {b,app.put_txt(str(id))};
        app.tuning.count++;
    }
    app.tuning.items[i].value=value;
    true
}
fn write_model_tuning(app:AppState&,out:u8[>..]&) {
    out.append(",\"tuning\":[");
    for i in app.tuning.count {
        if i>0 { out.push(','); }
        let item=app.tuning.items[i];
        out.append("{\"backend\":"); json::format_int(out,item.model.backend);
        out.append(",\"id\":"); json::format_string(out,app.txt(item.model.id));
        out.append(",\"effort\":"); json::format_string(out,effort_name(item.value.effort));
        out.append(",\"fast\":"); json::format_int(out,item.value.fast);
        out.append(",\"context\":"); json::format_int(out,item.value.context);
        out.push('}');
    }
    out.push(']');
}
fn read_model_tuning(app:AppState&,prefs:json::Node?) {
    app.tuning.count=0;
    let list=json::member(prefs,"tuning");
    guard list else { return; }
    var item=list.first;
    var n=0;
    while item && n<TUNING_LIMIT {
        let b,ok=json::as_i64(json::member(item,"backend"));
        let level=effort_id(kar_json_field(item,"effort"));
        let fast,has_fast=json::as_i64(json::member(item,"fast"));
        let window,has_window=json::as_i64(json::member(item,"context"));
        if ok {
            let _=set_model_tuning(app,b,kar_json_field(item,"id"),ModelTuning {
                effort:level, fast:if has_fast && (fast==0 || fast==1) { fast } else { -1 },
                context:if has_window && window>0 { window } else { 0 },
            });
        }
        item .= item.next;
        n++;
    }
}

fn effort_label(i:i64) -> const u8[:] {
    match i {
        1 => "Minimal", 2 => "Low", 3 => "Medium", 4 => "High", 5 => "Extra High",
        6 => "Max", 7 => "Ultra", 8 => "Persistent", 9 => "None", _ => "Default",
    }
}
fn context_label(tokens:i64) -> u8[>..] {
    if tokens>=1000000 && tokens%1000000==0 { return str(tokens/1000000,"M"); }
    if tokens>=1000 && tokens%1000==0 { return str(tokens/1000,"K"); }
    if tokens>=1024 && tokens%1024==0 { return str(tokens/1024,"K"); }
    str(tokens)
}
fn displayed_effort(b:i64,caps:ModelCaps,t:ModelTuning) -> i64 {
    // Codex applies user and project overrides after loading the catalogue.
    // Its suggested effort need not be the effective value for this thread.
    if b==7 || t.effort>0 { return t.effort; }
    caps.default_effort
}
fn model_badge(app:AppState&,sid:i64,b:i64,id:const u8[:]) -> u8[>..] {
    let caps=model_caps(app,b,id);
    let t=model_tuning(app,sid,b,id);
    let level=displayed_effort(b,caps,t);
    var note:u8[>..]=[];
    if t.context>0 && t.context==caps.max_context { note.append(context_label(t.context)); }
    if effort_available(caps,level) {
        if note.len>0 { note.push(' '); }
        note.append(effort_label(level));
    }
    if t.fast==1 {
        if note.len>0 { note.push(' '); }
        note.append("Fast");
    }
    note
}
struct ModelControls {
    caps:ModelCaps=ModelCaps {..},
    tuning:ModelTuning=ModelTuning {..},
    rows:i64[4]=[0;4], count:i64=0,
    // The first three rows are optional. The final Model row always exists.
    level:i64=0, window:i64=0,
}
fn model_controls(app:AppState&) -> ModelControls {
    let sid=app.model_menu.owner;
    let b=chat_backend(app,sid);
    let id=menu_model(app,sid,b);
    var c=ModelControls {..};
    if model_configured(app,b) && usable_model_id(app,b,id) {
        c.caps=model_caps(app,b,id);
        c.tuning=model_tuning(app,sid,b,id);
        c.level=displayed_effort(b,c.caps,c.tuning);
        c.window=if c.tuning.context>0 { c.tuning.context } else { c.caps.context };
        if c.caps.fast { c.rows[c.count]=MODEL_FAST; c.count++; }
        if c.caps.context>0 && c.caps.max_context>c.caps.context { c.rows[c.count]=MODEL_CONTEXT; c.count++; }
        if c.caps.efforts!=0 { c.rows[c.count]=MODEL_EFFORT; c.count++; }
    }
    c.rows[c.count]=MODEL_OPEN;
    c
}
fn control_index(c:ModelControls,act:i64) -> i64 {
    for i in 0..c.count+1 { if c.rows[i]==act { return i; } }
    -1
}
fn control_choices(c:ModelControls,control:i64) -> i64[>..] {
    var choices:i64[>..]=[];
    if control==MODEL_CONTEXT && control_index(c,control)>=0 {
        choices.push(MODEL_SMALL_WINDOW);
        choices.push(MODEL_LARGE_WINDOW);
    } else if control==MODEL_EFFORT {
        for i in 1..MAX_EFFORT_ID+1 { if effort_available(c.caps,i) { choices.push(MODEL_LEVEL+i); } }
    }
    choices
}
fn control_checked(c:ModelControls,act:i64) -> bool {
    if act==MODEL_SMALL_WINDOW { return c.window==c.caps.context; }
    if act==MODEL_LARGE_WINDOW { return c.window==c.caps.max_context; }
    act==MODEL_LEVEL+c.level
}
fn open_control(app:AppState&,c:ModelControls,act:i64) {
    if app.model_menu.control==act && !app.model_menu.choices { return; }
    app.model_menu.choices=false;
    app.model_menu.list_motion=MenuMotion {..};
    app.text_drag.id=ED_NONE;
    app.model_menu.edit_target= -1;
    app.model_menu.control=act;
    app.model_menu.control_cursor=0;
    app.model_menu.control_motion=MenuMotion {..};
    let choices=control_choices(c,act);
    for i in choices.len {
        if control_checked(c,choices[i]) { app.model_menu.control_cursor=i; }
    }
}
fn control_action(app:AppState&,act:i64,now:i64) -> bool {
    let m=app.model_menu;
    let b=chat_backend(app,m.owner);
    if m.editing>=0 || !model_options_current(app,b) { return false; }
    let c=model_controls(app);
    if act==MODEL_CONTEXT || act==MODEL_EFFORT {
        if control_index(c,act)<0 { return false; }
        open_control(app,c,act);
        return true;
    }
    var value=c.tuning;
    if act==MODEL_FAST && c.caps.fast {
        value.fast=if value.fast==1 { 0 } else { 1 };
    } else if m.control==MODEL_EFFORT && effort_available(c.caps,act-MODEL_LEVEL) {
        value.effort=act-MODEL_LEVEL;
    } else if m.control==MODEL_CONTEXT && control_index(c,MODEL_CONTEXT)>=0 &&
              (act==MODEL_SMALL_WINDOW || act==MODEL_LARGE_WINDOW) {
        value.context=if act==MODEL_SMALL_WINDOW { c.caps.context } else { c.caps.max_context };
    } else { return false; }
    let id=menu_model(app,m.owner,b);
    let idx=tuning_index(app,b,id);
    let saved=set_model_tuning(app,b,id,value);
    if !saved || !save_default_state(app) {
        if saved {
            if idx>=0 { app.tuning.items[idx].value=c.tuning; }
            else { app.tuning.count--; }
        }
        show_toast(app,tr(app.zh_locale,"无法保存模型设置","Could not save model settings"),true,now);
        return true;
    }
    if act==MODEL_FAST {
        open_control(app,c,0);
        if !app.model_menu.fast_motion.ready { let _=toggle_step(app.model_menu.fast_motion,c.tuning.fast==1,now,true); }
        let _=toggle_step(app.model_menu.fast_motion,value.fast==1,now,app.reduced_motion);
    }
    true
}
