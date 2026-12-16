namespace kwrok;
import os;
import json;
import std;
import math;
import kgpui;

// Pure-K Long-Session Governance & Full-Text Transcript Search:
// 1. Token & estimated USD cost tracking per turn/session (`usage.json`)
// 2. Context Compaction (`/compact` + automatic threshold compaction into `compaction.json`)
// 3. Persistent `/goal` objective & token budget guard (`goal.json`)
// 4. Cross-project full-text transcript search across ALL `~/.kar-k/k-v1/chat-*/<turn>` records

enum GoalStatus { None, Active, Paused, BudgetLimited, Complete }

// A CLI may stream a short progress note before its planning tools, then
// start the actual Markdown document in a new message with no separator.
// Keep the note in history but leave it out of the plan title and preview.
fn plan_document(answer:const u8[:]) -> const u8[:] {
    let text=trim_slice(answer);
    let end=min(text.len,4096);
    var i=0;
    while i+1<end {
        if text[i]=='`' { break; }
        if text[i]=='#' {
            if text[i+1]=='#' { break; }
            if text[i+1]==' ' && (i==0 || text[i-1]<=32 || text[i-1]=='.' || text[i-1]>=128) { return text[i..]; }
        }
        i++;
    }
    text
}

// A planning turn can legitimately ask a clarification question. Only
// promote an actual Markdown proposal to an actionable plan.
fn plan_ready(response:const u8[:]) -> bool {
    let answer=plan_document(response);
    var a=0;
    var title=false;
    var items=0;
    while a<answer.len {
        var b=a;
        while b<answer.len && answer[b]!=10 && answer[b]!=13 { b++; }
        let line=chat_block(answer,a,b);
        if line.kind==ChatBlock.Fence { return false; }
        if line.body.len>0 {
            let text=trim_slice(answer[a..b]);
            if text.len>0 && (text[text.len-1]=='?' || (text.len>=3 && text[text.len-3..]=="？")) { return false; }
            if line.kind==ChatBlock.Item { items++; }
            if items>=2 || (title && (line.kind==ChatBlock.Item || line.kind==ChatBlock.Heading)) { return true; }
            if line.kind==ChatBlock.Heading { title=true; }
        }
        a=b+1;
    }
    false
}

// The card and the tab label have no rich-text renderer. Reuse the chat
// parser so the compact preview displays the same text as the open plan.
fn plan_line_label(text:const u8[:]) -> u8[>..] {
    var runs:ChatRun[>..<]=[];
    var budget=text.len*6+16;
    chat_inline(text,0,text.len,0,arena_empty(),runs,budget);
    var label:u8[>..]=[];
    for run in runs { label.append(text[run.first..run.end]); }
    label
}
fn plan_excerpt(answer:const u8[:],summary:bool) -> u8[>..] {
    let text=plan_document(answer);
    let first=canvas_line(text);
    let heading=chat_block(first,0,first.len);
    let title=heading.kind==ChatBlock.Heading;
    if !summary {
        if title || heading.kind==ChatBlock.Item {
            return plan_line_label(first[heading.body.start..heading.body.start+heading.body.len]);
        }
        return plan_line_label(first);
    }
    var start=0;
    while start<text.len && text[start]!=10 && text[start]!=13 { start++; }
    let rest=trim_slice(text[start..]);
    var end=0;
    let limit=utf8_limit(rest,480);
    while end<limit && rest[end]!=10 && rest[end]!=13 { end++; }
    let line=chat_block(rest,0,end);
    plan_line_label(rest[line.body.start..line.body.start+line.body.len])
}

struct ChatGoal {
    status: GoalStatus = GoalStatus.None,
    objective: Span,
    token_budget: i64 = 0, // 0 = unlimited
    tokens_used: i64 = 0,
    turns_run: i64 = 0,
}

struct TranscriptHit {
    chat_id: Span,
    turn: i64 = 0,
    cwd: Span,
    model: Span,
    snippet: Span,
    role: i64 = 0, // 0=prompt, 1=answer, 2=tools
}

fn goal_status_str(st: GoalStatus) -> const u8[:] {
    match st {
        None => "none",
        Active => "active",
        Paused => "paused",
        BudgetLimited => "budgetLimited",
        Complete => "complete",
    }
}

fn goal_parse_status(s: const u8[:]) -> GoalStatus {
    if str_eq(s, "active") { return GoalStatus.Active; }
    if str_eq(s, "paused") { return GoalStatus.Paused; }
    if str_eq(s, "budgetLimited") { return GoalStatus.BudgetLimited; }
    if str_eq(s, "complete") { return GoalStatus.Complete; }
    GoalStatus.None
}

// Parse token usage from Anthropic / OpenAI / DeepSeek / Gemini / Ollama SSE or JSON payloads.
fn parse_sse_usage(backend: i64, raw_line: const u8[:], in_tok: i64&, out_tok: i64&) -> bool {
    let trimmed = trim_slice(raw_line);
    if trimmed.len == 0 { return false; }
    var payload = trimmed;
    if str_starts_with(trimmed, "data:") { payload = trim_slice(trimmed[5..]); }
    if payload.len < 2 || payload[0] != '{' || str_eq(payload, "[DONE]") { return false; }

    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(payload, nodes, decoded);
    if err.len > 0 { return false; }

    var got = false;
    let u = json::member(root, "usage");
    if u {
        let a, oka = json::as_i64(json::member(u, "input_tokens"));
        let b, okb = json::as_i64(json::member(u, "output_tokens"));
        let c, okc = json::as_i64(json::member(u, "prompt_tokens"));
        let d, okd = json::as_i64(json::member(u, "completion_tokens"));
        if oka && a > 0 { in_tok = max(in_tok, a); got = true; }
        if okb && b > 0 { out_tok = max(out_tok, b); got = true; }
        if okc && c > 0 { in_tok = max(in_tok, c); got = true; }
        if okd && d > 0 { out_tok = max(out_tok, d); got = true; }
    }
    let mu = json::member(json::member(root, "message"), "usage");
    if mu {
        let a, oka = json::as_i64(json::member(mu, "input_tokens"));
        let b, okb = json::as_i64(json::member(mu, "output_tokens"));
        if oka && a > 0 { in_tok = max(in_tok, a); got = true; }
        if okb && b > 0 { out_tok = max(out_tok, b); got = true; }
    }
    let um = json::member(root, "usageMetadata");
    if um {
        let a, oka = json::as_i64(json::member(um, "promptTokenCount"));
        let b, okb = json::as_i64(json::member(um, "candidatesTokenCount"));
        if oka && a > 0 { in_tok = max(in_tok, a); got = true; }
        if okb && b > 0 { out_tok = max(out_tok, b); got = true; }
    }
    let oe, okoe = json::as_i64(json::member(root, "prompt_eval_count"));
    let oc, okoc = json::as_i64(json::member(root, "eval_count"));
    if okoe && oe > 0 { in_tok = max(in_tok, oe); got = true; }
    if okoc && oc > 0 { out_tok = max(out_tok, oc); got = true; }
    got
}

fn estimate_tokens(text_len: i64) -> i64 {
    if text_len <= 0 { return 0; }
    max(1, (text_len + 3) / 4)
}

// Estimated cost in micro-USD (1 USD = 1_000_000) to avoid floating-point drift.
fn estimate_cost_micro_usd(backend: i64, model: const u8[:], in_tok: i64, out_tok: i64) -> i64 {
    if backend == 5 { return 0; } // Local Ollama is free
    var in_per_m: i64 = 3000000;  // $3 / 1M default
    var out_per_m: i64 = 15000000; // $15 / 1M default
    if str_contains_ci(model, "haiku") || str_contains_ci(model, "mini") || str_contains_ci(model, "flash") {
        in_per_m = 400000; out_per_m = 1600000;
    } else if str_contains_ci(model, "deepseek") {
        in_per_m = 270000; out_per_m = 1100000;
    } else if str_contains_ci(model, "opus") {
        in_per_m = 15000000; out_per_m = 75000000;
    } else if str_contains_ci(model, "gpt-4") || str_contains_ci(model, "o3") || str_contains_ci(model, "codex") {
        in_per_m = 2500000; out_per_m = 10000000;
    }
    (in_tok * in_per_m + out_tok * out_per_m) / 1000000
}

fn format_cost_usd(micro_usd: i64) -> u8[>..] {
    let cents_hundredths = micro_usd / 100; // 0.0001 USD precision
    let whole = cents_hundredths / 10000;
    let frac = cents_hundredths % 10000;
    var out: u8[>..] = [];
    out.push('$');
    format(out, whole);
    out.push('.');
    if frac < 1000 { out.push('0'); }
    if frac < 100 { out.push('0'); }
    if frac < 10 { out.push('0'); }
    format(out, frac);
    out
}

fn save_session_usage(app: AppState&, sidx: i64) -> bool {
    if sidx < 0 || sidx >= app.sessions.len { return false; }
    let store = app.txt(app.kar_store_dir);
    let cid = app.txt(app.sessions[sidx].kar_chat_id);
    if store.len == 0 || cid.len == 0 { return false; }
    let dir = str(store, "/", cid);
    if !is_dir(dir) { return false; }
    let s = app.sessions[sidx];
    var out: u8[>..] = [];
    out.append("{\"tokens_in\":"); format(out, s.tokens_in);
    out.append(",\"tokens_out\":"); format(out, s.tokens_out);
    out.append(",\"cost_micro_usd\":"); format(out, s.cost_micro_usd);
    out.append("}\n");
    write_file_atomic(str(dir, "/usage.json"), out)
}

fn load_session_usage(app: AppState&, sidx: i64) {
    if sidx < 0 || sidx >= app.sessions.len { return; }
    let store = app.txt(app.kar_store_dir);
    let cid = app.txt(app.sessions[sidx].kar_chat_id);
    if store.len == 0 || cid.len == 0 { return; }
    let path = str(store, "/", cid, "/usage.json");
    var raw: u8[>..] = [];
    if stat_kind(path, false) != 1 || !read_file(path, raw) { return; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 { return; }
    let ti, oki = json::as_i64(json::member(root, "tokens_in"));
    let to, oko = json::as_i64(json::member(root, "tokens_out"));
    let cm, okc = json::as_i64(json::member(root, "cost_micro_usd"));
    if oki && ti >= 0 { app.sessions[sidx].tokens_in = ti; }
    if oko && to >= 0 { app.sessions[sidx].tokens_out = to; }
    if okc && cm >= 0 { app.sessions[sidx].cost_micro_usd = cm; }
}

// --- Persistent Goal & Budget Guard (`goal.json`) ---

fn save_session_goal(app: AppState&, sidx: i64) -> bool {
    if sidx < 0 || sidx >= app.sessions.len { return false; }
    let store = app.txt(app.kar_store_dir);
    let cid = app.txt(app.sessions[sidx].kar_chat_id);
    if store.len == 0 || cid.len == 0 { return false; }
    let dir = str(store, "/", cid);
    if !is_dir(dir) { return false; }
    let g = app.sessions[sidx].goal;
    let path = str(dir, "/goal.json");
    if g.status == GoalStatus.None {
        return !file_exists(path) || delete_file(path);
    }
    var out: u8[>..] = [];
    out.append("{\"status\":"); json::format_string(out, goal_status_str(g.status));
    out.append(",\"objective\":"); json::format_string(out, app.txt(g.objective));
    out.append(",\"token_budget\":"); format(out, g.token_budget);
    out.append(",\"tokens_used\":"); format(out, g.tokens_used);
    out.append(",\"turns_run\":"); format(out, g.turns_run);
    out.append("}\n");
    write_file_atomic(path, out)
}

fn load_session_goal(app: AppState&, sidx: i64) {
    if sidx < 0 || sidx >= app.sessions.len { return; }
    let store = app.txt(app.kar_store_dir);
    let cid = app.txt(app.sessions[sidx].kar_chat_id);
    if store.len == 0 || cid.len == 0 { return; }
    let path = str(store, "/", cid, "/goal.json");
    var raw: u8[>..] = [];
    if stat_kind(path, false) != 1 || !read_file(path, raw) { return; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 { return; }
    let st = goal_parse_status(kar_json_field(root, "status"));
    let obj = kar_json_field(root, "objective");
    let tb, _ = json::as_i64(json::member(root, "token_budget"));
    let tu, _ = json::as_i64(json::member(root, "tokens_used"));
    let trn, _ = json::as_i64(json::member(root, "turns_run"));
    app.sessions[sidx].goal = ChatGoal {
        status: st,
        objective: app.put_txt(obj),
        token_budget: max(0, tb),
        tokens_used: max(0, tu),
        turns_run: max(0, trn),
    };
}

fn record_turn_tokens(app: AppState&, sidx: i64, backend: i64, model: const u8[:], in_tok: i64, out_tok: i64) {
    if sidx < 0 || sidx >= app.sessions.len { return; }
    app.sessions[sidx].tokens_in += max(0, in_tok);
    app.sessions[sidx].tokens_out += max(0, out_tok);
    app.sessions[sidx].cost_micro_usd += estimate_cost_micro_usd(backend, model, max(0, in_tok), max(0, out_tok));
    let _ = save_session_usage(app, sidx);

    if app.sessions[sidx].goal.status == GoalStatus.Active {
        app.sessions[sidx].goal.tokens_used += max(0, in_tok) + max(0, out_tok);
        app.sessions[sidx].goal.turns_run++;
        if app.sessions[sidx].goal.token_budget > 0 &&
           app.sessions[sidx].goal.tokens_used >= app.sessions[sidx].goal.token_budget {
            app.sessions[sidx].goal.status = GoalStatus.BudgetLimited;
        }
        let _ = save_session_goal(app, sidx);
    }
}

fn goal_budget_exceeded(app: AppState&, sid: i64) -> bool {
    let si = find_session_idx(app, sid);
    if si < 0 { return false; }
    let g = app.sessions[si].goal;
    if g.status == GoalStatus.BudgetLimited { return true; }
    g.status == GoalStatus.Active && g.token_budget > 0 && g.tokens_used >= g.token_budget
}

// Positions refer to the trimmed draft, not to the text arena. Match whole
// tokens so paths like /plans and a slash in the objective stay untouched.
enum TurnPrefix { None, Plan, Goal, GoalControl, InvalidGoal }
struct TurnCommand {
    kind:TurnPrefix=TurnPrefix.None,
    start:i64=0,
    end:i64=0,
    budget:i64=0,
}
fn command_token(text:const u8[:],token:const u8[:]) -> bool {
    str_starts_with(text,token) && (text.len==token.len || text[token.len]==' ' ||
        text[token.len]=='\t' || text[token.len]=='\n' || text[token.len]=='\r')
}
fn turn_command(text:const u8[:]) -> TurnCommand {
    let plan=command_token(text,"/plan");
    if !plan && !command_token(text,"/goal") { return TurnCommand {..}; }
    let cmd=if plan { "/plan" } else { "/goal" };
    var rest=text;
    while command_token(rest,cmd) { rest=trim_slice(rest[cmd.len..]); }
    if plan { return TurnCommand {kind:TurnPrefix.Plan,start:text.len-rest.len,end:text.len,..}; }
    if rest.len==0 || rest=="status" || rest=="pause" || rest=="resume" || rest=="complete" || rest=="clear" {
        return TurnCommand {kind:TurnPrefix.GoalControl,start:text.len-rest.len,end:text.len,..};
    }
    if command_token(rest,"set") { rest=trim_slice(rest[3..]); }
    var budget=0;
    // Accept both Kwork's historical leading option and Grok's trailing
    // option. Neither belongs in the user bubble or the provider prompt.
    if command_token(rest,"--budget") || str_starts_with(rest,"--budget=") {
        let option=if rest.len>8 && rest[8]=='=' { 9 } else { 8 };
        rest=trim_slice(rest[option..]);
        var i=0;
        while i<rest.len && rest[i]>32 { i++; }
        budget=kar_parse_turn(rest[..i]);
        if budget<=0 { return TurnCommand {kind:TurnPrefix.InvalidGoal,..}; }
        rest=trim_slice(rest[i..]);
    }
    let start=text.len-rest.len;
    for i in rest.len {
        if rest[i]!='-' || (i>0 && rest[i-1]>32) { continue; }
        let equals=str_starts_with(rest[i..],"--budget=");
        if !equals && !command_token(rest[i..],"--budget") { continue; }
        if budget>0 { return TurnCommand {kind:TurnPrefix.InvalidGoal,..}; }
        let val=i+(if equals { 9 } else { 8 });
        budget=kar_parse_turn(rest[val..]);
        if budget<=0 { return TurnCommand {kind:TurnPrefix.InvalidGoal,..}; }
        rest=trim_slice(rest[..i]);
        break;
    }
    if rest.len==0 { return TurnCommand {kind:TurnPrefix.InvalidGoal,..}; }
    TurnCommand {kind:TurnPrefix.Goal,start:start,end:start+rest.len,budget:budget}
}

fn handle_goal_slash(app: AppState&, session_id: i64, arg_str: const u8[:], cwd_path: const u8[:], now_ms: i64) -> bool {
    let si = find_session_idx(app, session_id);
    if si < 0 { return false; }
    let zh=app.zh_locale;
    let arg=trim_slice(arg_str);
    let g=app.sessions[si].goal;
    var reply:u8[>..]=[];
    if arg.len==0 || arg=="status" {
        if g.status==GoalStatus.None {
            reply.append(tr(zh,"还没有目标。输入 /goal 和任务内容即可开始。","No goal yet. Enter /goal followed by a task to begin."));
        } else {
            let status=if g.status==GoalStatus.Active { tr(zh,"进行中","Active") }
                else if g.status==GoalStatus.Paused { tr(zh,"已暂停","Paused") }
                else if g.status==GoalStatus.Complete { tr(zh,"已完成","Complete") }
                else { tr(zh,"已达预算上限","Budget reached") };
            reply.append(str(status," · ",app.txt(g.objective),"\n",tr(zh,"已用 ","Used "),g.tokens_used,
                if g.token_budget>0 { str(" / ",g.token_budget) } else { str("") }," tokens · ",
                g.turns_run,tr(zh," 轮对话"," turns")));
        }
    } else if arg=="clear" {
        app.sessions[si].goal=ChatGoal {..};
        reply.append(tr(zh,"目标已清除","Goal cleared"));
    } else if arg=="pause" || arg=="resume" || arg=="complete" {
        if g.status==GoalStatus.None {
            reply.append(tr(zh,"当前没有目标","No current goal"));
        } else if arg=="resume" && g.token_budget>0 && g.tokens_used>=g.token_budget {
            reply.append(tr(zh,"已达预算上限，请重新设置目标和预算","Budget reached. Set a new goal and budget."));
        } else if arg=="resume" {
            app.sessions[si].goal.status=GoalStatus.Active;
            reply.append(tr(zh,"目标已恢复","Goal resumed"));
        } else if arg=="pause" {
            app.sessions[si].goal.status=GoalStatus.Paused;
            reply.append(tr(zh,"目标已暂停","Goal paused"));
        } else {
            app.sessions[si].goal.status=GoalStatus.Complete;
            reply.append(tr(zh,"目标已标记为完成","Goal marked complete"));
        }
    } else {
        // Direct offline callers can still seed a budget before launching
        // a turn. User-submitted objectives go through run_mode_turn.
        if !command_token(arg,"set") { return false; }
        let text=str("/goal ",arg);
        let cmd=turn_command(text);
        if cmd.kind!=TurnPrefix.Goal { return false; }
        app.sessions[si].goal=ChatGoal {status:GoalStatus.Active,objective:app.put_txt(text[cmd.start..cmd.end]),token_budget:cmd.budget,..};
        reply.append(tr(zh,"目标已保存","Goal saved"));
    }
    if g.status!=app.sessions[si].goal.status || g.objective!=app.sessions[si].goal.objective {
        let _=ensure_session_kar_chat(app,si,cwd_path);
        if !save_session_goal(app,si) {
            app.sessions[si].goal=g;
            show_toast(app,tr(zh,"无法保存目标","Could not save the goal"),true,now_ms);
            return true;
        }
    }
    app.messages.push(ChatMsg {
        id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.SystemNote,
        provider: app.sessions[si].provider,
        title: app.put_txt(tr(app.zh_locale, "目标与预算管理", "Goal & Budget")),
        body: app.put_txt(reply), meta: app.put_txt("goal"), timestamp: app.put_txt("now"), expanded: true, ..
    });
    true
}

// --- Deterministic Context Compaction (`compaction.json`) ---

fn save_session_compaction(app: AppState&, sidx: i64) -> bool {
    if sidx < 0 || sidx >= app.sessions.len { return false; }
    let store = app.txt(app.kar_store_dir);
    let cid = app.txt(app.sessions[sidx].kar_chat_id);
    if store.len == 0 || cid.len == 0 { return false; }
    let dir = str(store, "/", cid);
    if !is_dir(dir) { return false; }
    var out: u8[>..] = [];
    out.append("{\"through_turn\":"); format(out, app.sessions[sidx].compacted_through_turn);
    out.append(",\"summary\":"); json::format_string(out, app.txt(app.sessions[sidx].compact_summary));
    out.append("}\n");
    write_file_atomic(str(dir, "/compaction.json"), out)
}

fn load_session_compaction(app: AppState&, sidx: i64) {
    if sidx < 0 || sidx >= app.sessions.len { return; }
    let store = app.txt(app.kar_store_dir);
    let cid = app.txt(app.sessions[sidx].kar_chat_id);
    if store.len == 0 || cid.len == 0 { return; }
    let path = str(store, "/", cid, "/compaction.json");
    var raw: u8[>..] = [];
    if stat_kind(path, false) != 1 || !read_file(path, raw) { return; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 { return; }
    let tt, ok = json::as_i64(json::member(root, "through_turn"));
    let sum = kar_json_field(root, "summary");
    if ok && tt > 0 && tt <= app.sessions[sidx].kar_turns && sum.len > 0 && kgpui::valid_utf8(sum) {
        app.sessions[sidx].compacted_through_turn = tt;
        app.sessions[sidx].compact_summary = app.put_txt(sum);
    }
}

// Compact turns older than the most recent `keep_recent` turns into a bounded summary without deleting raw Kar logs.
fn compact_session_context(app: AppState&, session_id: i64, keep_recent: i64, out_report: u8[>..]&) -> bool {
    out_report.clear();
    let si = find_session_idx(app, session_id);
    if si < 0 { return false; }
    var max_turn: i64 = 0;
    for m in app.messages {
        if in_chat_context(app, m, session_id) && m.kar_turn > max_turn { max_turn = m.kar_turn; }
    }
    let cutoff = max_turn - max(1, keep_recent);
    if cutoff <= app.sessions[si].compacted_through_turn {
        out_report.append("Nothing older to compact yet.");
        return false;
    }

    var summary: u8[>..] = [];
    let prev = app.txt(app.sessions[si].compact_summary);
    if prev.len > 0 {
        summary.append(prev[..utf8_limit(prev, 2400)]);
        summary.push('\n');
    }
    var compacted_turns: i64 = 0;
    var saved_bytes: i64 = 0;
    var through = app.sessions[si].compacted_through_turn;
    for t in (app.sessions[si].compacted_through_turn + 1)..(cutoff + 1) {
        var u_snip: u8[>..] = [];
        var a_snip: u8[>..] = [];
        for m in app.messages {
            if !in_chat_context(app, m, session_id) || m.kar_turn != t { continue; }
            let b = trim_slice(app.txt(m.body));
            saved_bytes += b.len;
            if m.kind == MsgKind.UserPrompt && u_snip.len == 0 {
                u_snip.append(b[..utf8_limit(b, 160)]);
            } else if m.kind == MsgKind.AssistantText && a_snip.len == 0 {
                a_snip.append(b[..utf8_limit(b, 240)]);
            }
        }
        if u_snip.len > 0 || a_snip.len > 0 {
            summary.append(str("- Turn ", t, ": User: ", u_snip, " => Assistant: ", a_snip, "\n"));
            compacted_turns++;
            through = t;
            if summary.len > 6000 { break; }
        }
    }
    if compacted_turns == 0 {
        out_report.append("No eligible completed turns found to compact.");
        return false;
    }
    // Only hide turns actually covered by the bounded summary.
    let old_through = app.sessions[si].compacted_through_turn;
    let old_summary = app.sessions[si].compact_summary;
    app.sessions[si].compacted_through_turn = through;
    app.sessions[si].compact_summary = app.put_txt(summary);
    if !save_session_compaction(app, si) {
        app.sessions[si].compacted_through_turn = old_through;
        app.sessions[si].compact_summary = old_summary;
        out_report.append("Could not save the conversation summary. The original context was kept.");
        return false;
    }
    out_report.append(str("Compacted turns 1..", through, " (", compacted_turns, " turns, ~",
                          estimate_tokens(saved_bytes), " tokens condensed to ~", estimate_tokens(summary.len), " tokens). Raw ~/.kar-k logs preserved."));
    true
}

// --- Cross-Project Full-Text Transcript Search (`~/.kar-k/k-v1/chat-*/<N>`) ---

fn transcript_matches_all_terms(hay: const u8[:], query: const u8[:]) -> bool {
    var start: i64 = 0;
    var any_term = false;
    for i in 0..query.len + 1 {
        if i == query.len || query[i] <= 32 {
            let term = query[start..i];
            start = i + 1;
            if term.len == 0 { continue; }
            any_term = true;
            if !str_contains_ci(hay, term) { return false; }
        }
    }
    any_term
}

fn search_kar_transcripts(app: AppState&, store_base: const u8[:], query: const u8[:],
                          limit: i64, out_hits: TranscriptHit[>..<]&) -> i64 {
    out_hits.clear();
    let q = trim_slice(query);
    if q.len == 0 || store_base.len == 0 || !is_dir(store_base) { return 0; }
    var entries: u8[>..] = [];
    if !list_dir(store_base, entries) { return 0; }

    let cap = max(1, min(limit, 100));
    var start: i64 = 0;
    for i in 0..entries.len + 1 {
        if out_hits.len >= cap { break; }
        if i == entries.len || entries[i] == '\n' {
            let cid = trim_slice(entries[start..i]);
            start = i + 1;
            if !str_starts_with(cid, "chat-") || !kar_valid_id(cid) { continue; }
            let cdir = str(store_base, "/", cid);
            if !is_dir(cdir) || stat_kind(str(cdir, "/0"), false) != 1 { continue; }
            let last = kar_last_turn(cdir);
            if last <= 0 { continue; }
            var t = last;
            while t >= 1 && out_hits.len < cap {
                var p: u8[>..] = []; var a: u8[>..] = []; var st: u8[>..] = []; var th: u8[>..] = [];
                var m: u8[>..] = []; var rt: u8[>..] = []; var cwd: u8[>..] = []; var tl: u8[>..] = [];
                if kar_read_turn(cdir, t, p, a, st, th, m, rt, cwd, tl) {
                    var matched_role: i64 = -1;
                    if transcript_matches_all_terms(p, q) { matched_role = 0; }
                    else if transcript_matches_all_terms(a, q) { matched_role = 1; }
                    else if transcript_matches_all_terms(tl, q) { matched_role = 2; }
                    else if transcript_matches_all_terms(str(p, "\n", a), q) { matched_role = 0; }
                    if matched_role >= 0 {
                        let snip = if matched_role == 0 { trim_slice(p[..utf8_limit(p, 180)]) }
                            else if matched_role == 1 { trim_slice(a[..utf8_limit(a, 180)]) }
                            else { trim_slice(tl[..utf8_limit(tl, 180)]) };
                        out_hits.push(TranscriptHit {
                            chat_id: app.put_txt(cid),
                            turn: t,
                            cwd: app.put_txt(cwd),
                            model: app.put_txt(m),
                            snippet: app.put_txt(snip),
                            role: matched_role,
                        });
                    }
                }
                t--;
            }
        }
    }
    out_hits.len
}
