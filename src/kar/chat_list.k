namespace kgame;
import kgpui;
import json;
import os;
import std;

// Sidebar mutations are not Kar turns. A label change must not rewrite a
// provider thread, conversation history or a different window's permissions.
fn chat_title_valid(title:const u8[:]) -> bool {
    if title.len==0 || title.len>240 || !kgpui::valid_utf8(title) { return false; }
    for c in title { if c<32 || c==127 { return false; } }
    true
}

struct ChatListing {
    revision:i64=0,
    pinned:bool=false,
    archived:bool=false,
    unread:bool=false,
    turn:i64=0,
}
fn read_chat_listing(path:const u8[:],entry:ChatListing&,title:u8[>..]&) -> bool {
    let kind=stat_kind(path,false);
    if kind==0 { return true; }
    var raw:u8[>..]=[];
    if kind!=1 || stat_size(path,false)>4096 || !read_file(path,raw) { return false; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(raw,nodes,decoded);
    if err.len>0 { return false; }
    let rev,ok=json::as_i64(json::member(root,"revision"));
    let pinned,has_pin=json::as_bool(json::member(root,"pinned"));
    let archived,has_archive=json::as_bool(json::member(root,"archived"));
    let unread,has_unread=json::as_bool(json::member(root,"unread"));
    let turn,has_turn=json::as_i64(json::member(root,"turn"));
    let name,has_name=json::as_string(json::member(root,"title"));
    if !ok || rev<=0 || rev>=9223372036854775807 || !has_pin || !has_archive || !has_unread ||
       !has_turn || turn<0 || !has_name || (name.len>0 && !chat_title_valid(name)) { return false; }
    entry=ChatListing {rev,pinned,archived,unread,turn};
    title.append(name);
    true
}
fn restore_chat_listing(app:AppState&,si:i64,dir:const u8[:]) {
    var label:u8[>..]=[];
    var entry=ChatListing {..};
    if !read_chat_listing(str(dir,"/sidebar.json"),entry,label) || entry.revision==0 { return; }
    app.sessions[si].listing_revision=entry.revision;
    app.sessions[si].pinned=entry.pinned;
    app.sessions[si].archived=entry.archived;
    app.sessions[si].unread=entry.unread && app.sessions[si].kar_turns==entry.turn;
    if label.len>0 {
        app.sessions[si].title=app.put_txt(label);
        app.sessions[si].custom_title=true;
    }
}
fn save_chat_listing(app:AppState&,si:i64) -> bool {
    let s=app.sessions[si];
    let id=app.txt(s.kar_chat_id);
    if id.len==0 || app.kar_store_dir.len==0 { return false; }
    if !kar_valid_id(id) { return false; }
    let dir=str(app.txt(app.kar_store_dir),"/",id);
    let lock=kar_lock_dir(dir);
    if lock<0 { return false; }
    defer kar_unlock_fd(lock);
    let path=str(dir,"/sidebar.json");
    var entry=ChatListing {..};
    var label:u8[>..]=[];
    if !read_chat_listing(path,entry,label) || entry.revision!=s.listing_revision { return false; }
    let title=if s.custom_title { app.txt(s.title) } else { "" };
    let record=str("{\"revision\":",entry.revision+1,",\"title\":",kar_json_quote(title),
        ",\"pinned\":",if s.pinned { "true" } else { "false" },
        ",\"archived\":",if s.archived { "true" } else { "false" },
        ",\"unread\":",if s.unread { "true" } else { "false" },",\"turn\":",s.kar_turns,"}\n");
    if !write_file_atomic(path,record) { return false; }
    app.sessions[si].listing_revision=entry.revision+1;
    chmod(path,384)
}
fn mark_chat_read(app:AppState&,si:i64) -> bool {
    if !app.sessions[si].unread { return true; }
    app.sessions[si].unread=false;
    save_chat_listing(app,si)
}
fn rename_chat(app:AppState&,si:i64,title:const u8[:]) -> bool {
    let clean=trim_slice(title);
    if !chat_title_valid(clean) { return false; }
    let span=app.put_txt(clean);
    app.sessions[si].title=span;
    app.sessions[si].custom_title=true;
    for ti in app.tabs.len {
        if app.tabs[ti].kind==PaneKind.Chat && app.tabs[ti].session_id==app.sessions[si].id {
            app.tabs[ti].title=span;
        }
    }
    true
}
