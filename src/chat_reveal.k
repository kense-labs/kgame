namespace kwrok;
import kgpui;
import math;
import std;

// Presentation only. Never keep a slice into a CLI buffer after it closes.
// A single foreground reply can finish painting after its turn is persisted.
struct ChatReveal {
    session:i64= -1, message:i64= -1, turn:i64=0,
    ends:i64[192]=[0;192], count:i64=0, visible:i64=0,
    next_ms:i64=0, interval:i64=0, step:i64=0,
}

fn chat_reveal_cancel(app:AppState&,sid:i64) {
    if app.chat_reveal.session==sid { app.chat_reveal.session= -1; }
}

fn chat_reveal_batch(app:AppState&,sid:i64,msg:i64,turn:i64,raw:const u8[:],before:i64,now:i64,after:i64=0) {
    // Large live replies already have a natural packet cadence. Avoid
    // rescanning the accumulated transcript on every token. Allow a larger
    // single, result-only packet, which will only be measured once.
    // Keep pre-tool progress and its markup intact. Only shape the fresh
    // response after the last activity, using absolute offsets in the UI.
    let limit=if before<=after { 8192 } else { 1536 };
    if after<0 || after>=raw.len || raw.len-after>limit || raw.len<=before || app.reduced_motion || !app.window_focused ||
       sid<0 || model_owner(app)!=sid || !kgpui::valid_utf8(raw[after..]) {
        chat_reveal_cancel(app,sid);
        return;
    }
    var base=after;
    while base>0 && base<raw.len && (raw[base]=='\n' || raw[base]=='\r') { base++; }
    chat_reveal_begin(app.chat_reveal,sid,msg,turn,raw[base..],max(before,base),now,base);
}

fn chat_reveal_begin(r:ChatReveal&,sid:i64,msg:i64,turn:i64,raw:const u8[:],before:i64,now:i64,base:i64=0) {
    let continuing=before>base && r.session==sid && r.message==msg && r.turn==turn && r.count>0 && r.ends[r.count-1]==before;
    let shown=if continuing { r.ends[r.visible-1] } else { before };
    r.session= -1;
    // Structured Markdown, inline files, plans and code must be parsed whole.
    var lines=1;
    for c in raw {
        if c=='\n' { lines++; }
        if lines>32 || c=='`' || c=='[' || c=='<' || c=='*' || c=='_' || c=='#' || c=='|' || c=='~' { return; }
    }
    // Sample long snapshots on complete grapheme boundaries, keeping the
    // first and last clusters and a fixed amount of state for the whole turn.
    let stride=max(1,(raw.len+r.ends.len-3)/(r.ends.len-2));
    var at=0;
    var count=0;
    var visible=0;
    while at<raw.len {
        if count>=r.ends.len { return; }
        let next=kgpui::next_grapheme(raw,at);
        if next<=at { return; }
        if count>0 && next<raw.len && base+next-r.ends[count-1]<stride {
            at=next;
            continue;
        }
        r.ends[count]=base+next;
        count++;
        // If the new bytes extend an existing cluster, reveal it intact.
        if count==1 || r.ends[count-2]<shown { visible=count; }
        at=next;
    }
    if !continuing && shown>base { visible++; }
    if visible>=count { return; }
    r.session=sid; r.message=msg; r.turn=turn;
    r.count=count; r.visible=visible;
    // Bound the tail to 20 frames / 400 ms even for one large snapshot.
    r.step=(count-visible+19)/20;
    r.interval=max(20,min(55,400/(count-visible)));
    if !continuing { r.next_ms=now+r.interval; }
    else { r.next_ms=min(r.next_ms,now+r.interval); }
}

fn chat_reveal_tick(app:AppState&,now:i64,selecting:bool) -> bool {
    let sid=app.chat_reveal.session;
    if sid<0 { return false; }
    if selecting || app.reduced_motion || !app.window_focused || model_owner(app)!=sid {
        chat_reveal_cancel(app,sid);
        return true;
    }
    if now<app.chat_reveal.next_ms { return false; }
    let ticks=1+(now-app.chat_reveal.next_ms)/app.chat_reveal.interval;
    app.chat_reveal.visible+=ticks*app.chat_reveal.step;
    app.chat_reveal.next_ms+=ticks*app.chat_reveal.interval;
    if app.chat_reveal.visible>=app.chat_reveal.count { chat_reveal_cancel(app,sid); }
    let si=find_session_idx(app,sid);
    if si>=0 { app.sessions[si].new_output=true; }
    true
}

fn chat_reveal_end(app:AppState&,sid:i64,msg:i64,turn:i64,size:i64) -> i64 {
    if sid<0 || app.chat_reveal.session!=sid || app.chat_reveal.message!=msg ||
       app.chat_reveal.turn!=turn || app.chat_reveal.count==0 || app.reduced_motion ||
       app.chat_reveal.ends[app.chat_reveal.count-1]!=size { return size; }
    app.chat_reveal.ends[app.chat_reveal.visible-1]
}
