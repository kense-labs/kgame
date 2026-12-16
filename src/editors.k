namespace kgame;
import kgpui;
import kgpui.desktop;
import gfx;
import math;
import std;

// Editor IDs matching focusable KGPUI input surfaces.
let ED_NONE: i64          = 0;
let ED_COMPOSER: i64      = 1;
let ED_TERMINAL: i64      = 2;
let ED_SEARCH: i64        = 3;
let ED_CREATE_PROMPT: i64 = 4;
let ED_NOTE: i64          = 5;
let ED_COMMIT: i64        = 6;
let ED_GIT_BRANCH: i64        = 28;
let ED_API_KEY: i64       = 7;
let ED_MODEL: i64         = 8;
let ED_SETTINGS_MODEL: i64         = 29;
let ED_CREATE_NAME: i64   = 9;
let ED_BASE_URL: i64      = 10;
let ED_GREP: i64          = 11;
let ED_FIND: i64          = 13;
let ED_WEB_FIND: i64          = 16;
let ED_WEB_WIDTH:i64 = 25;
let ED_WEB_HEIGHT:i64 = 26;
let ED_MODEL_FILTER: i64          = 17;
let ED_FLOW_NAME: i64          = 18;
let ED_FLOW_PROMPT: i64          = 19;
let ED_FLOW_TIME: i64          = 20;
let ED_FLOW_FILTER: i64          = 21;
let ED_CANVAS: i64          = 27;
let ED_ADDRESS: i64          = 15;
let ED_REPLACE: i64          = 14;
let ED_CODE: i64          = 12;
let ED_CUSTOMIZE_RULES: i64  = 23;
let ED_GITHUB_TOKEN: i64     = 24;
// IDs 30 through 61 paint editor previews. Focus action 262 belongs to Quick Slash.
let ED_STUDIO: i64           = 63;

// Module-level root owners for all live KGPUI editors and their cached text layouts.
var ed_composer: kgpui::Editor      = kgpui::Editor { .. };
var ed_studio: kgpui::Editor        = kgpui::Editor { .. };
var ed_terminal: kgpui::Editor      = kgpui::Editor { .. };
var ed_search: kgpui::Editor        = kgpui::Editor { .. };
var ed_create_prompt: kgpui::Editor = kgpui::Editor { .. };
var ed_note: kgpui::Editor          = kgpui::Editor { .. };
var ed_commit: kgpui::Editor        = kgpui::Editor { .. };
var ed_git_branch: kgpui::Editor        = kgpui::Editor { .. };
var ed_api_key: kgpui::Editor       = kgpui::Editor { .. };
var ed_model: kgpui::Editor         = kgpui::Editor { .. };
var ed_settings_model: kgpui::Editor         = kgpui::Editor { .. };
var ed_create_name: kgpui::Editor   = kgpui::Editor { .. };
var ed_base_url: kgpui::Editor      = kgpui::Editor { .. };
var ed_grep: kgpui::Editor          = kgpui::Editor { .. };
var ed_find: kgpui::Editor          = kgpui::Editor { .. };
var ed_web_find: kgpui::Editor          = kgpui::Editor { .. };
var ed_web_width: kgpui::Editor          = kgpui::Editor { .. };
var ed_web_height: kgpui::Editor          = kgpui::Editor { .. };
var ed_model_filter: kgpui::Editor          = kgpui::Editor { .. };
var ed_flow_name: kgpui::Editor          = kgpui::Editor { .. };
var ed_flow_prompt: kgpui::Editor          = kgpui::Editor { .. };
var ed_flow_time: kgpui::Editor          = kgpui::Editor { .. };
var ed_flow_filter: kgpui::Editor          = kgpui::Editor { .. };
var ed_canvas: kgpui::Editor          = kgpui::Editor { .. };
var ed_address: kgpui::Editor          = kgpui::Editor { .. };
var ed_replace: kgpui::Editor          = kgpui::Editor { .. };
var ed_code: kgpui::Editor          = kgpui::Editor { .. };
var ed_customize_rules: kgpui::Editor  = kgpui::Editor { .. };
var ed_github_token: kgpui::Editor     = kgpui::Editor { .. };

var tl_composer: kgpui::TextLayout      = kgpui::TextLayout { .. };
var tl_studio: kgpui::TextLayout        = kgpui::TextLayout { .. };
var tl_terminal: kgpui::TextLayout      = kgpui::TextLayout { .. };
var tl_search: kgpui::TextLayout        = kgpui::TextLayout { .. };
var tl_create_prompt: kgpui::TextLayout = kgpui::TextLayout { .. };
var tl_note: kgpui::TextLayout          = kgpui::TextLayout { .. };
var tl_commit: kgpui::TextLayout        = kgpui::TextLayout { .. };
var tl_git_branch: kgpui::TextLayout        = kgpui::TextLayout { .. };
var tl_api_key: kgpui::TextLayout       = kgpui::TextLayout { .. };
var tl_model: kgpui::TextLayout         = kgpui::TextLayout { .. };
var tl_settings_model: kgpui::TextLayout         = kgpui::TextLayout { .. };
var tl_create_name: kgpui::TextLayout   = kgpui::TextLayout { .. };
var tl_base_url: kgpui::TextLayout      = kgpui::TextLayout { .. };
var tl_grep: kgpui::TextLayout          = kgpui::TextLayout { .. };
var tl_find: kgpui::TextLayout          = kgpui::TextLayout { .. };
var tl_web_find: kgpui::TextLayout          = kgpui::TextLayout { .. };
var tl_web_width: kgpui::TextLayout          = kgpui::TextLayout { .. };
var tl_web_height: kgpui::TextLayout          = kgpui::TextLayout { .. };
var tl_model_filter: kgpui::TextLayout          = kgpui::TextLayout { .. };
var tl_flow_name: kgpui::TextLayout          = kgpui::TextLayout { .. };
var tl_flow_prompt: kgpui::TextLayout          = kgpui::TextLayout { .. };
var tl_flow_time: kgpui::TextLayout          = kgpui::TextLayout { .. };
var tl_flow_filter: kgpui::TextLayout          = kgpui::TextLayout { .. };
var tl_canvas: kgpui::TextLayout          = kgpui::TextLayout { .. };
var tl_address: kgpui::TextLayout          = kgpui::TextLayout { .. };
var tl_replace: kgpui::TextLayout          = kgpui::TextLayout { .. };
var tl_code: kgpui::TextLayout          = kgpui::TextLayout { .. };
var tl_customize_rules: kgpui::TextLayout  = kgpui::TextLayout { .. };
var tl_github_token: kgpui::TextLayout     = kgpui::TextLayout { .. };

// The same logical offset is used for glyphs, selection, IME and clicks.
// Preserve the current view until the caret would leave the field.
var field_offsets:f32[ED_STUDIO+1]=[0;ED_STUDIO+1];
fn reveal_field(id:i64, width:f32, line:f32, x:f32, focused:bool) -> f32 {
    let span=max(1.0,width-3.0);
    let max_left=max(0.0,line-span);
    var left=clamp(field_offsets[id],0.0,max_left);
    if !focused { left=0; }
    else if x<left { left=max(0.0,x-12.0); }
    else if x>left+span { left=min(max_left,x+12.0-span); }
    field_offsets[id]=left;
    left
}

fn init_editors() {
    inline_reset();
    reset_composer_scroll();
    field_offsets=[0;ED_STUDIO+1];
    let _ = ed_composer.load_text("");
    let _ = ed_studio.load_text("");
    let _ = ed_terminal.load_text("");
    let _ = ed_search.load_text("");
    let _ = ed_create_prompt.load_text("");
    let _ = ed_note.load_text("");
    let _ = ed_commit.load_text("");
    let _ = ed_git_branch.load_text("");
    let _ = ed_api_key.load_text("");
    let _ = ed_model.load_text("claude-sonnet-4-5");
    let _ = ed_settings_model.load_text("");
    let _ = ed_create_name.load_text("");
    let _ = ed_base_url.load_text("");
    let _ = ed_grep.load_text("");
    let _ = ed_find.load_text("");
    let _ = ed_web_find.load_text("");
    let _ = ed_web_width.load_text("");
    let _ = ed_web_height.load_text("");
    let _ = ed_term_find.load_text("");
    let _ = ed_model_filter.load_text("");
    let _ = ed_flow_name.load_text("");
    let _ = ed_flow_prompt.load_text("");
    let _ = ed_flow_time.load_text("");
    let _ = ed_flow_filter.load_text("");
    let _ = ed_canvas.load_text("");
    let _ = ed_address.load_text("");
    let _ = ed_replace.load_text("");
    let _ = ed_code.load_text("");
    let _ = ed_customize_rules.load_text("");
    let _ = ed_github_token.load_text("");
}

fn editor_set_one(ed: kgpui::Editor&, text: const u8[:]) {
    let _ = ed.load_text(text);
    let end = max(0, ed.boundaries.len - 1);
    let _ = ed.select_range(end, end);
}

fn editor_set(id: i64, text: const u8[:]) {
    if id == ED_COMPOSER { inline_forget(true); reset_composer_scroll(); editor_set_one(ed_composer, text); }
    else if id == ED_STUDIO { editor_set_one(ed_studio, text); }
    else if id == ED_TERMINAL { editor_set_one(ed_terminal, text); }
    else if id == ED_SEARCH { editor_set_one(ed_search, text); }
    else if id == ED_CREATE_PROMPT { editor_set_one(ed_create_prompt, text); }
    else if id == ED_NOTE { editor_set_one(ed_note, text); }
    else if id == ED_COMMIT { editor_set_one(ed_commit, text); }
    else if id == ED_GIT_BRANCH { editor_set_one(ed_git_branch, text); }
    else if id == ED_API_KEY { editor_set_one(ed_api_key, text); }
    else if id == ED_MODEL { editor_set_one(ed_model, text); }
    else if id == ED_SETTINGS_MODEL { editor_set_one(ed_settings_model, text); }
    else if id == ED_CREATE_NAME { editor_set_one(ed_create_name, text); }
    else if id == ED_BASE_URL { editor_set_one(ed_base_url, text); }
    else if id == ED_GREP { editor_set_one(ed_grep, text); }
    else if id == ED_FIND { editor_set_one(ed_find, text); }
    else if id == ED_WEB_FIND { editor_set_one(ed_web_find, text); }
    else if id == ED_WEB_WIDTH { editor_set_one(ed_web_width, text); }
    else if id == ED_WEB_HEIGHT { editor_set_one(ed_web_height, text); }
    else if id == ED_TERM_FIND { editor_set_one(ed_term_find,text); }
    else if id == ED_MODEL_FILTER { editor_set_one(ed_model_filter, text); }
    else if id == ED_FLOW_NAME { editor_set_one(ed_flow_name, text); }
    else if id == ED_FLOW_PROMPT { editor_set_one(ed_flow_prompt, text); }
    else if id == ED_FLOW_TIME { editor_set_one(ed_flow_time, text); }
    else if id == ED_FLOW_FILTER { editor_set_one(ed_flow_filter, text); }
    else if id == ED_CANVAS { editor_set_one(ed_canvas, text); }
    else if id == ED_ADDRESS { editor_set_one(ed_address, text); }
    else if id == ED_REPLACE { editor_set_one(ed_replace, text); }
    else if id == ED_CODE { editor_set_one(ed_code, text); }
    else if id == ED_CUSTOMIZE_RULES { editor_set_one(ed_customize_rules, text); }
    else if id == ED_GITHUB_TOKEN { editor_set_one(ed_github_token, text); }
}

fn editor_text_copy(id: i64, out: u8[>..]&) {
    out.clear();
    if id == ED_COMPOSER { out.append(ed_composer.text); }
    else if id == ED_STUDIO { out.append(ed_studio.text); }
    else if id == ED_TERMINAL { out.append(ed_terminal.text); }
    else if id == ED_SEARCH { out.append(ed_search.text); }
    else if id == ED_CREATE_PROMPT { out.append(ed_create_prompt.text); }
    else if id == ED_NOTE { out.append(ed_note.text); }
    else if id == ED_COMMIT { out.append(ed_commit.text); }
    else if id == ED_GIT_BRANCH { out.append(ed_git_branch.text); }
    else if id == ED_API_KEY { out.append(ed_api_key.text); }
    else if id == ED_MODEL { out.append(ed_model.text); }
    else if id == ED_SETTINGS_MODEL { out.append(ed_settings_model.text); }
    else if id == ED_CREATE_NAME { out.append(ed_create_name.text); }
    else if id == ED_BASE_URL { out.append(ed_base_url.text); }
    else if id == ED_GREP { out.append(ed_grep.text); }
    else if id == ED_FIND { out.append(ed_find.text); }
    else if id == ED_WEB_FIND { out.append(ed_web_find.text); }
    else if id == ED_WEB_WIDTH { out.append(ed_web_width.text); }
    else if id == ED_WEB_HEIGHT { out.append(ed_web_height.text); }
    else if id == ED_TERM_FIND { out.append(ed_term_find.text); }
    else if id == ED_MODEL_FILTER { out.append(ed_model_filter.text); }
    else if id == ED_FLOW_NAME { out.append(ed_flow_name.text); }
    else if id == ED_FLOW_PROMPT { out.append(ed_flow_prompt.text); }
    else if id == ED_FLOW_TIME { out.append(ed_flow_time.text); }
    else if id == ED_FLOW_FILTER { out.append(ed_flow_filter.text); }
    else if id == ED_CANVAS { out.append(ed_canvas.text); }
    else if id == ED_ADDRESS { out.append(ed_address.text); }
    else if id == ED_REPLACE { out.append(ed_replace.text); }
    else if id == ED_CODE { out.append(ed_code.text); }
    else if id == ED_CUSTOMIZE_RULES { out.append(ed_customize_rules.text); }
    else if id == ED_GITHUB_TOKEN { out.append(ed_github_token.text); }
}

fn editor_len(id: i64) -> i64 {
    if id == ED_COMPOSER { return ed_composer.text.len; }
    if id == ED_STUDIO { return ed_studio.text.len; }
    if id == ED_TERMINAL { return ed_terminal.text.len; }
    if id == ED_SEARCH { return ed_search.text.len; }
    if id == ED_CREATE_PROMPT { return ed_create_prompt.text.len; }
    if id == ED_NOTE { return ed_note.text.len; }
    if id == ED_COMMIT { return ed_commit.text.len; }
    if id == ED_GIT_BRANCH { return ed_git_branch.text.len; }
    if id == ED_API_KEY { return ed_api_key.text.len; }
    if id == ED_MODEL { return ed_model.text.len; }
    if id == ED_SETTINGS_MODEL { return ed_settings_model.text.len; }
    if id == ED_CREATE_NAME { return ed_create_name.text.len; }
    if id == ED_BASE_URL { return ed_base_url.text.len; }
    if id == ED_GREP { return ed_grep.text.len; }
    if id == ED_FIND { return ed_find.text.len; }
    if id == ED_WEB_FIND { return ed_web_find.text.len; }
    if id == ED_WEB_WIDTH { return ed_web_width.text.len; }
    if id == ED_WEB_HEIGHT { return ed_web_height.text.len; }
    if id == ED_TERM_FIND { return ed_term_find.text.len; }
    if id == ED_MODEL_FILTER { return ed_model_filter.text.len; }
    if id == ED_FLOW_NAME { return ed_flow_name.text.len; }
    if id == ED_FLOW_PROMPT { return ed_flow_prompt.text.len; }
    if id == ED_FLOW_TIME { return ed_flow_time.text.len; }
    if id == ED_FLOW_FILTER { return ed_flow_filter.text.len; }
    if id == ED_CANVAS { return ed_canvas.text.len; }
    if id == ED_ADDRESS { return ed_address.text.len; }
    if id == ED_REPLACE { return ed_replace.text.len; }
    if id == ED_CODE { return ed_code.text.len; }
    if id == ED_CUSTOMIZE_RULES { return ed_customize_rules.text.len; }
    if id == ED_GITHUB_TOKEN { return ed_github_token.text.len; }
    0
}

fn editor_is_single_line(id: i64) -> bool {
    id == ED_TERMINAL || id == ED_TERM_FIND || id == ED_SEARCH || id == ED_COMMIT || id == ED_GIT_BRANCH || id == ED_API_KEY ||
    id == ED_MODEL || id == ED_SETTINGS_MODEL || id == ED_CREATE_NAME || id == ED_BASE_URL || id == ED_GREP || id == ED_FIND || id == ED_REPLACE || id == ED_ADDRESS || id == ED_WEB_FIND || id == ED_WEB_WIDTH || id == ED_WEB_HEIGHT || id == ED_MODEL_FILTER || id == ED_FLOW_NAME || id == ED_FLOW_TIME || id == ED_FLOW_FILTER || id == ED_CANVAS || id == ED_GITHUB_TOKEN
}

fn editor_ax_name(id: i64) -> const u8[:] {
    if id == ED_COMPOSER { return "Chat Composer"; }
    if id == ED_STUDIO { return "Studio task"; }
    if id == ED_TERMINAL { return "Terminal Command"; }
    if id == ED_SEARCH { return "Command Search"; }
    if id == ED_CREATE_PROMPT { return "Worktree Prompt"; }
    if id == ED_NOTE { return "Diff Note"; }
    if id == ED_COMMIT { return "Commit Message"; }
    if id == ED_GIT_BRANCH { return "New Branch Name"; }
    if id == ED_API_KEY { return "API Key"; }
    if id == ED_MODEL { return "Model ID"; }
    if id == ED_SETTINGS_MODEL { return "Add or search models"; }
    if id == ED_CREATE_NAME { return "Worktree Name"; }
    if id == ED_BASE_URL { return "Base URL"; }
    if id == ED_GREP { return "Repository Search"; }
    if id == ED_FIND { return "Find in File"; }
    if id == ED_WEB_FIND { return "Find in Page"; }
    if id == ED_WEB_WIDTH { return "Viewport width"; }
    if id == ED_WEB_HEIGHT { return "Viewport height"; }
    if id == ED_TERM_FIND { return "Find in terminal"; }
    if id == ED_MODEL_FILTER { return "Model search"; }
    if id == ED_FLOW_NAME { return "Automation name"; }
    if id == ED_FLOW_PROMPT { return "Automation prompt"; }
    if id == ED_FLOW_TIME { return "Automation time"; }
    if id == ED_FLOW_FILTER { return "Search automations"; }
    if id == ED_CANVAS { return "Search canvas"; }
    if id == ED_ADDRESS { return "Web Address"; }
    if id == ED_REPLACE { return "Replace in File"; }
    if id == ED_CODE { return "Code Editor"; }
    if id == ED_CUSTOMIZE_RULES { return "Workspace Rules"; }
    if id == ED_GITHUB_TOKEN { return "GitHub Token"; }
    "Text Input"
}

fn editor_edit_events(id: i64, events: const gfx::Event[:]) -> bool {
    let single = editor_is_single_line(id);
    if id == ED_COMPOSER { return inline_edit(events); }
    if id == ED_STUDIO { return desktop::edit_batch(ed_studio, events, single); }
    if id == ED_TERMINAL { return desktop::edit_batch(ed_terminal, events, single); }
    if id == ED_SEARCH { return desktop::edit_batch(ed_search, events, single); }
    if id == ED_CREATE_PROMPT { return desktop::edit_batch(ed_create_prompt, events, single); }
    if id == ED_NOTE { return desktop::edit_batch(ed_note, events, single); }
    if id == ED_COMMIT { return desktop::edit_batch(ed_commit, events, single); }
    if id == ED_GIT_BRANCH { return desktop::edit_batch(ed_git_branch, events, single); }
    if id == ED_API_KEY { return desktop::edit_batch(ed_api_key, events, single); }
    if id == ED_MODEL { return desktop::edit_batch(ed_model, events, single); }
    if id == ED_SETTINGS_MODEL { return desktop::edit_batch(ed_settings_model, events, single); }
    if id == ED_CREATE_NAME { return desktop::edit_batch(ed_create_name, events, single); }
    if id == ED_BASE_URL { return desktop::edit_batch(ed_base_url, events, single); }
    if id == ED_GREP { return desktop::edit_batch(ed_grep, events, single); }
    if id == ED_FIND { return desktop::edit_batch(ed_find, events, single); }
    if id == ED_WEB_FIND { return desktop::edit_batch(ed_web_find, events, single); }
    if id == ED_WEB_WIDTH { return desktop::edit_batch(ed_web_width, events, single); }
    if id == ED_WEB_HEIGHT { return desktop::edit_batch(ed_web_height, events, single); }
    if id == ED_TERM_FIND { return desktop::edit_batch(ed_term_find,events,single); }
    if id == ED_MODEL_FILTER { return desktop::edit_batch(ed_model_filter, events, single); }
    if id == ED_FLOW_NAME { return desktop::edit_batch(ed_flow_name, events, single); }
    if id == ED_FLOW_PROMPT { return desktop::edit_batch(ed_flow_prompt, events, single); }
    if id == ED_FLOW_TIME { return desktop::edit_batch(ed_flow_time, events, single); }
    if id == ED_FLOW_FILTER { return desktop::edit_batch(ed_flow_filter, events, single); }
    if id == ED_CANVAS { return desktop::edit_batch(ed_canvas, events, single); }
    if id == ED_ADDRESS { return desktop::edit_batch(ed_address, events, single); }
    if id == ED_REPLACE { return desktop::edit_batch(ed_replace, events, single); }
    if id == ED_CODE { return desktop::edit_batch(ed_code, events, single); }
    if id == ED_CUSTOMIZE_RULES { return desktop::edit_batch(ed_customize_rules, events, single); }
    if id == ED_GITHUB_TOKEN { return desktop::edit_batch(ed_github_token, events, single); }
    false
}

fn editor_apply_mark(id: i64, mark: desktop::Mark, bytes: const u8[:]) -> bool {
    if id == ED_COMPOSER {
        let changed=desktop::apply_mark(ed_composer, mark, bytes);
        if changed { inline_refresh(); }
        return changed;
    }
    if id == ED_STUDIO { return desktop::apply_mark(ed_studio, mark, bytes); }
    if id == ED_TERMINAL { return desktop::apply_mark(ed_terminal, mark, bytes); }
    if id == ED_SEARCH { return desktop::apply_mark(ed_search, mark, bytes); }
    if id == ED_CREATE_PROMPT { return desktop::apply_mark(ed_create_prompt, mark, bytes); }
    if id == ED_NOTE { return desktop::apply_mark(ed_note, mark, bytes); }
    if id == ED_COMMIT { return desktop::apply_mark(ed_commit, mark, bytes); }
    if id == ED_GIT_BRANCH { return desktop::apply_mark(ed_git_branch, mark, bytes); }
    if id == ED_API_KEY { return desktop::apply_mark(ed_api_key, mark, bytes); }
    if id == ED_MODEL { return desktop::apply_mark(ed_model, mark, bytes); }
    if id == ED_SETTINGS_MODEL { return desktop::apply_mark(ed_settings_model, mark, bytes); }
    if id == ED_CREATE_NAME { return desktop::apply_mark(ed_create_name, mark, bytes); }
    if id == ED_BASE_URL { return desktop::apply_mark(ed_base_url, mark, bytes); }
    if id == ED_GREP { return desktop::apply_mark(ed_grep, mark, bytes); }
    if id == ED_FIND { return desktop::apply_mark(ed_find, mark, bytes); }
    if id == ED_WEB_FIND { return desktop::apply_mark(ed_web_find, mark, bytes); }
    if id == ED_WEB_WIDTH { return desktop::apply_mark(ed_web_width, mark, bytes); }
    if id == ED_WEB_HEIGHT { return desktop::apply_mark(ed_web_height, mark, bytes); }
    if id == ED_TERM_FIND { return desktop::apply_mark(ed_term_find,mark,bytes); }
    if id == ED_MODEL_FILTER { return desktop::apply_mark(ed_model_filter, mark, bytes); }
    if id == ED_FLOW_NAME { return desktop::apply_mark(ed_flow_name, mark, bytes); }
    if id == ED_FLOW_PROMPT { return desktop::apply_mark(ed_flow_prompt, mark, bytes); }
    if id == ED_FLOW_TIME { return desktop::apply_mark(ed_flow_time, mark, bytes); }
    if id == ED_FLOW_FILTER { return desktop::apply_mark(ed_flow_filter, mark, bytes); }
    if id == ED_CANVAS { return desktop::apply_mark(ed_canvas, mark, bytes); }
    if id == ED_ADDRESS { return desktop::apply_mark(ed_address, mark, bytes); }
    if id == ED_REPLACE { return desktop::apply_mark(ed_replace, mark, bytes); }
    if id == ED_CODE { return desktop::apply_mark(ed_code, mark, bytes); }
    if id == ED_CUSTOMIZE_RULES { return desktop::apply_mark(ed_customize_rules, mark, bytes); }
    if id == ED_GITHUB_TOKEN { return desktop::apply_mark(ed_github_token, mark, bytes); }
    false
}

// Logical line numbers are cached alongside the wrapped KGPUI rows.
// A zero denotes a continuation, so a soft wrap never changes file coordinates.
var code_numbers: i64[>..<] = [];

fn code_gutter(ed: kgpui::Editor&, tl: kgpui::TextLayout&, numbers: i64[>..<]&, rebuild: bool,
               scene: kgpui::Scene&, box: kgpui::Rect, mask: kgpui::Rect, ink: kgpui::Color, focused: bool) {
    if rebuild || numbers.len != tl.lines.len {
        numbers.clear();
        var n = 0;
        for line in tl.lines {
            if line.start == 0 || ed.hard_break(line.start-1) { n++; numbers.push(n); }
            else { numbers.push(0); }
        }
    }
    let caret = tl.caret_rect(kgpui::Caret { ed.selection.cursor, ed.upstream });
    let first = clamp(((mask.y - box.y)/tl.height) as! i64,0,tl.lines.len);
    for i in first..tl.lines.len {
        let y = box.y + i*tl.height;
        if y >= mask.y+mask.h { break; }
        if focused && abs(i*tl.height-caret.y) < 0.5 {
            scene.draw(mask,kgpui::Rect { box.x - 49.0,y,box.w+49.0,tl.height },ink,kgpui::Paint.Fill { 3 });
            scene.commands[scene.commands.len-1].opacity = 0.065;
        }
        if numbers[i] == 0 { continue; }
        let label = str(numbers[i]);
        scene.label(mask,kgpui::Rect { box.x-12.0-label.len*6.0,y,44.0,tl.height },ink,label,10.0,true,false);
    }
}

fn cluster_advance(faces: const kgpui::TrueTypeFace[:], cluster: const u8[:], font_size: f32, widths: f32[128]&) -> f32 {
    let key: i64 = if cluster.len == 1 && cluster[0] < 128 { cluster[0] } else { 0 };
    if key > 0 && widths[key] > 0 { widths[key] }
    else {
        var advance = font_size * 0.6;
        if faces.len > 0 {
            var lay = kgpui::LabelLayout { .. };
            if lay.layout_weighted(faces, cluster, font_size, 0, -1, kgpui::Direction.Ltr) { advance = lay.width; }
        }
        widths[key] = advance;
        advance
    }
}

// Keep the full candidate-panel anchor independent from the narrower
// paint rectangle, including while the caret is off or during IME preedit.
var composer_ime_rect=kgpui::Rect { .. };
// Each frame publishes only the caret of the focused text control. Use
// the provisional IME layout and its actual scroll offset, even mid-blink.
var field_ime_rect=kgpui::Rect { .. };
var field_ime_id:i64=0;
fn remember_ime_anchor(field:i64,mask:kgpui::Rect,rect:kgpui::Rect) {
    let visible=kgpui::intersection(mask,rect);
    if field==ED_COMPOSER { composer_ime_rect=visible; }
    if field>0 { field_ime_id=field; field_ime_rect=visible; }
}
fn editor_ime_anchor(id:i64) -> kgpui::Rect {
    if id>0 && id==field_ime_id { return field_ime_rect; }
    kgpui::Rect { .. }
}
fn editor_caret_box(caret:kgpui::Rect,box:kgpui::Rect,x:f32,y:f32) -> kgpui::Rect {
    kgpui::Rect {min(x+caret.x,box.x+box.w-2.0),y+caret.y+1.0,1.5,max(12.0,caret.h-2.0)}
}

fn editor_caret_ink(field:i64,rect:kgpui::Rect,preedit:bool) -> kgpui::Rect {
    if field!=ED_COMPOSER || preedit { return rect; }
    // Measured at 2x: 2 by 35 physical pixels. Keep both edges sharp at 1x.
    let scale=max(1.0,render_pixel_scale);
    let h=min(rect.h,round(17.5*scale)/scale);
    kgpui::Rect {round(rect.x*scale)/scale,round((rect.y+(rect.h-h)*0.5)*scale)/scale,1.0,h}
}

fn paint_one_editor(ed: kgpui::Editor&, tl: kgpui::TextLayout&, faces: const kgpui::TrueTypeFace[:],
                    scene: kgpui::Scene&, mask: kgpui::Rect, box: kgpui::Rect,
                    font_size: f32, line_h: f32, ink: kgpui::Color, placeholder_ink: kgpui::Color,
                    highlight: kgpui::Color, placeholder: const u8[:], focused: bool, caret_on: bool,
                    field:i64=0, masked: bool = false, follow_caret: bool = true, code_id: i64 = 0, styles: const u8[:] = "", dark: bool = true, matches: const Span[:] = [], current: i64 = -1) {
    if field==ED_COMPOSER {
        composer_ime_rect=kgpui::Rect { .. };
        composer_ime_lines=0;
    }
    if mask.w<=0 || mask.h<=0 { return; }
    // Preedit replaces the active range only in the provisional document.
    // Its grapheme indices and UTF-16 ranges must never enter the committed
    // layout, syntax cache, selection or undo history.
    if ed.composing && focused && !masked {
        var display=kgpui::Editor { .. };
        if ed.preview(display) {
            var layout=kgpui::TextLayout { .. };
            paint_editor_display(display,layout,faces,scene,mask,box,font_size,line_h,ink,placeholder_ink,
                highlight,placeholder,focused,caret_on,field,false,follow_caret,code_id,"",dark,[],-1,ed.marked);
            if field==ED_COMPOSER { composer_ime_lines=max(1,layout.lines.len); }
            return;
        }
    }
    paint_editor_display(ed,tl,faces,scene,mask,box,font_size,line_h,ink,placeholder_ink,highlight,placeholder,
        focused,caret_on,field,masked,follow_caret,code_id,styles,dark,matches,current,kgpui::Utf16Range { .. });
}
fn paint_editor_display(ed:kgpui::Editor&,tl:kgpui::TextLayout&,faces:const kgpui::TrueTypeFace[:],
                        scene:kgpui::Scene&,mask:kgpui::Rect,box:kgpui::Rect,font_size:f32,line_h:f32,
                        ink:kgpui::Color,placeholder_ink:kgpui::Color,highlight:kgpui::Color,placeholder:const u8[:],
                        focused:bool,caret_on:bool,field:i64,masked:bool,follow_caret:bool,code_id:i64,
                        styles:const u8[:],dark:bool,matches:const Span[:],current:i64,marked:kgpui::Utf16Range) {
    let single=field>0 && field<field_offsets.len && editor_is_single_line(field);
    let wrap=if single { 0.0 } else { max(40.0,box.w) };
    if ed.text.len == 0 && !ed.composing {
        if single { field_offsets[field]=0; }
        if placeholder.len > 0 {
            scene.label(mask, kgpui::Rect { box.x, box.y, box.w, line_h }, placeholder_ink, placeholder, font_size, true, true,false,if field==ED_COMPOSER { 500 } else { 400 });
        }
        if focused {
            let rect=editor_caret_box(kgpui::Rect {0,0,1,line_h},box,box.x,box.y);
            remember_ime_anchor(field,mask,rect);
            if caret_on { scene.draw(mask,editor_caret_ink(field,rect,false),ink,kgpui::Paint.Fill { 0 }); }
        }
        return;
    }
    if ed.boundaries.len == 0 { ed.reindex(); }
    var ok = tl.revision == ed.revision && tl.wrap == wrap && tl.height == line_h && tl.lines.len > 0;
    let rebuild = !ok;
    let references=field==ED_COMPOSER && marked.absent() && !ed_composer.composing && inline_runs.len>0;
    if !ok {
        var widths: f32[128] = [0; 128];
        let mask_star_adv = if masked { cluster_advance(faces, "*", font_size, widths) } else { 0.0 };
        // Resolve kerning and ligatures for the whole single-line value so
        // clicks stay aligned with glyphs even at the end of a long URL.
        var advances:f32[>..<]=[];
        var shaped=kgpui::LabelLayout { .. };
        let exact=!masked && single && shaped.layout_label(faces,ed.text,font_size,-1,kgpui::Direction.Ltr) &&
            shaped.cluster_advances(ed.text,1,advances) && advances.len+1==ed.boundaries.len;
        var n=0;
        var ref_index=0;
        let show_refs=!masked && references && inline_prepare(ed,faces,font_size,wrap);
        ok = tl.typeset(ed, wrap, line_h) { cluster =>
            if show_refs { while n+1<ed_composer.boundaries.len && ed_composer.hard_break(n) { n++; } }
            let token=if show_refs { inline_width(n,ref_index) } else { -1.0 };
            let width=if masked { mask_star_adv } else if token>=0 { token } else if exact && n<advances.len { advances[n] } else { cluster_advance(faces,cluster,font_size,widths) };
            n++;
            width
        };
        if field==ED_COMPOSER && marked.absent() && !ed_composer.composing {
            inline_painted=if ok && show_refs { ed.revision } else { -1 };
        }
    }
    if ok {
        if code_id==ED_CODE {
            if marked.absent() { code_gutter(ed,tl,code_numbers,rebuild,scene,box,mask,placeholder_ink,focused); }
            else {
                var numbers:i64[>..<]=[];
                code_gutter(ed,tl,numbers,true,scene,box,mask,placeholder_ink,focused);
            }
        }
        let caret_rect = tl.caret_rect(kgpui::Caret { ed.selection.cursor, ed.upstream });
        let offset=if single { reveal_field(field,box.w,tl.width,caret_rect.x,focused) } else { 0.0 };
        let origin_x=box.x-offset;
        let origin_y = if field==ED_COMPOSER { box.y-composer_scroll_y(ed,tl,box,caret_rect) } else if follow_caret { box.y - max(0.0,caret_rect.y + line_h - box.h) } else { box.y };

        let left = min(ed.selection.cursor, ed.selection.anchor);
        let right = max(ed.selection.cursor, ed.selection.anchor);
        let first = clamp(((mask.y - origin_y)/line_h) as! i64, 0, tl.lines.len);
        for i in first..tl.lines.len {
            let y = origin_y + i * line_h;
            if y >= mask.y + mask.h { break; }
            // At the bottom limit a fractional row can leave only the
            // descenders of a hidden line above the first readable row.
            if field==ED_COMPOSER && i==first && y+line_h<=box.y+line_h*0.33 && i!=caret_rect.y/line_h { continue; }
            let ln = tl.lines[i];
            if matches.len > 0 {
                paint_matches(scene,mask,kgpui::Rect { box.x,y,box.w,line_h },tl,ln,matches,current,c_rgb(if dark { 0xEEB559 } else { 0xE98D19 }).ink);
            }
            if right > left && right > ln.start && left <= ln.end {
                let a = tl.line_x(ln, left);
                let b = tl.line_x(ln, right);
                if b > a {
                    scene.draw(mask, kgpui::Rect { origin_x + a, y, b - a, line_h }, highlight, kgpui::Paint.Fill { 0 });
                    scene.commands[scene.commands.len - 1].opacity = 0.35;
                }
            }
            if ln.start<ln.end && masked {
                var stars: u8[>..] = [];
                for _ in ln.start..ln.end { stars.push('*'); }
                scene.label(mask, kgpui::Rect { origin_x, y, max(box.w, ln.width + 4.0), line_h }, ink, stars, font_size, true, false);
            } else if ln.start<ln.end && references && inline_painted==ed.revision {
                inline_line(scene,tl,ln,mask,kgpui::Rect {origin_x,y,box.w,line_h},font_size,ink);
            } else if ln.start < ln.end && styles.len == ed.text.len && !tl.measured_cells && !tl.rtl[i] {
                paint_token_runs(ed.text,ed.boundaries,tl.advances,ln,styles,scene,mask,kgpui::Rect {box.x,y,box.w,line_h},font_size,ink,dark);
            } else if ln.start < ln.end {
                let line_bytes = ed.text[ed.boundaries[ln.start]..ed.boundaries[ln.end]];
                scene.label(mask, kgpui::Rect { origin_x, y, max(box.w, ln.width + 4.0), line_h }, ink, line_bytes, font_size, true, false);
            }
        }
        if focused {
            let rect=editor_caret_box(caret_rect,box,origin_x,origin_y);
            remember_ime_anchor(field,mask,rect);
            if caret_on && left==right && (field!=ED_COMPOSER || inline_focus<0) {
                scene.draw(mask,editor_caret_ink(field,rect,!marked.absent()),ink,kgpui::Paint.Fill { 0 });
            }
        }
        if !marked.absent() {
            let _=tl.underline_marked_text(ed,marked,scene,kgpui::Point {origin_x,origin_y},mask,ink);
        }
    } else if masked {
        var shown: u8[>..] = [];
        for _ in 0..min(24, max(0, ed.boundaries.len-1)) { shown.push('*'); }
        scene.label(mask, kgpui::Rect { box.x, box.y, box.w, line_h }, ink, shown, font_size, true, true);
    } else {
        scene.label(mask, kgpui::Rect { box.x, box.y, box.w, line_h }, ink, ed.text, font_size, true, true);
    }
}

fn paint_editor_by_id(app: AppState&, id: i64, faces: const kgpui::TrueTypeFace[:],
                      scene: kgpui::Scene&, mask: kgpui::Rect, box: kgpui::Rect,
                      font_size: f32, line_h: f32, ink: kgpui::Color, placeholder_ink: kgpui::Color,
                      highlight: kgpui::Color, placeholder: const u8[:], focused: bool, caret_on: bool) {
    var mode = Grammar.Plain;
    if id == ED_CODE { mode = grammar_for(app.txt(app.editor_file_path)); }
    if id>=30 && id<30+PANE_LIMIT {
        paint_preview(app,id-30,faces,scene,mask,box,font_size,line_h,ink,placeholder_ink);
        return;
    }
    if id == ED_COMPOSER {
        inline_sync(app);
        paint_one_editor(ed_composer, tl_composer, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on,ED_COMPOSER);
    }
    else if id == ED_STUDIO { paint_one_editor(ed_studio, tl_studio, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_TERMINAL { paint_one_editor(ed_terminal, tl_terminal, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_SEARCH { paint_one_editor(ed_search, tl_search, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_CREATE_PROMPT { paint_one_editor(ed_create_prompt, tl_create_prompt, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_NOTE { paint_one_editor(ed_note, tl_note, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_COMMIT { paint_one_editor(ed_commit, tl_commit, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_GIT_BRANCH { paint_one_editor(ed_git_branch, tl_git_branch, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_API_KEY { paint_one_editor(ed_api_key, tl_api_key, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id, true); }
    else if id == ED_MODEL { paint_one_editor(ed_model, tl_model, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_SETTINGS_MODEL { paint_one_editor(ed_settings_model, tl_settings_model, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_CREATE_NAME { paint_one_editor(ed_create_name, tl_create_name, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_BASE_URL { paint_one_editor(ed_base_url, tl_base_url, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_GREP { paint_one_editor(ed_grep, tl_grep, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_FIND { paint_one_editor(ed_find, tl_find, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_WEB_FIND { paint_one_editor(ed_web_find, tl_web_find, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_WEB_WIDTH { paint_one_editor(ed_web_width, tl_web_width, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_WEB_HEIGHT { paint_one_editor(ed_web_height, tl_web_height, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_TERM_FIND { paint_one_editor(ed_term_find,tl_term_find,faces,scene,mask,box,font_size,line_h,ink,placeholder_ink,highlight,placeholder,focused,caret_on,id); }
    else if id == ED_MODEL_FILTER { paint_one_editor(ed_model_filter, tl_model_filter, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_FLOW_NAME { paint_one_editor(ed_flow_name, tl_flow_name, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_FLOW_PROMPT { paint_one_editor(ed_flow_prompt, tl_flow_prompt, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_FLOW_TIME { paint_one_editor(ed_flow_time, tl_flow_time, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_FLOW_FILTER { paint_one_editor(ed_flow_filter, tl_flow_filter, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_CANVAS { paint_one_editor(ed_canvas, tl_canvas, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_ADDRESS { paint_one_editor(ed_address, tl_address, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_REPLACE { paint_one_editor(ed_replace, tl_replace, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_CUSTOMIZE_RULES { paint_one_editor(ed_customize_rules, tl_customize_rules, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id); }
    else if id == ED_GITHUB_TOKEN {
        let public_id = app.github_job.client_setup && !ed_github_token.composing && github_public_client_id(ed_github_token.text);
        paint_one_editor(ed_github_token, tl_github_token, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id, !public_id);
    }
    else if id == ED_CODE {
        prepare_tokens(active_tokens,ed_code,mode);
        paint_one_editor(ed_code, tl_code, faces, scene, mask, box, font_size, line_h, ink, placeholder_ink, highlight, placeholder, focused, caret_on, id, false, false, id, active_tokens.styles, app.dark_mode,app.matches,app.find_index);
    }
}

fn editor_inset(id: i64, box: kgpui::Rect, line_h: f32) -> kgpui::Rect {
    if id == ED_CODE || (id >= 30 && id < 30+PANE_LIMIT) {
        return kgpui::Rect { box.x+50.0,box.y+4.0,max(1.0,box.w-60.0),max(line_h,box.h-8.0) };
    }
    let pad_x: f32 = if id == ED_COMPOSER { 3.0 } else if id==ED_ADDRESS { 8.0 }
        else if id==ED_WEB_WIDTH || id==ED_WEB_HEIGHT { if editor_len(id)>=4 { 1.5 } else { 5.5 } }
        else if id == ED_SEARCH || id==ED_FLOW_FILTER || id==ED_CANVAS { 2.0 } else if id==ED_FLOW_PROMPT { 6.0 } else { 10.0 };
    let pad_y: f32 = if editor_is_single_line(id) { max(0.0,(box.h-line_h)/2.0) } else if id==ED_COMPOSER { 1.0 } else if id==ED_FLOW_PROMPT { 3.0 } else { 4.0 };
    kgpui::Rect { box.x+pad_x, box.y+pad_y, max(1.0,box.w-2*pad_x), max(line_h,box.h-2*pad_y) }
}

fn mention_trigger() -> bool {
    let pos = ed_composer.selection.cursor;
    if pos <= 0 || pos >= ed_composer.boundaries.len { return false; }
    let b = ed_composer.boundaries[pos];
    if b <= 0 || ed_composer.text[b-1] != '@' { return false; }
    b == 1 || ed_composer.text[b-2] <= 32 || ed_composer.text[b-2] >= 128
}

fn code_changed(app: AppState&) {
    app.editor_file_dirty = !str_eq(app.editor_original,ed_code.text);
    let di = app.editor_doc;
    if di >= 0 {
        app.documents[di].dirty = app.editor_file_dirty;
        if !app.documents[di].ending_known { line_ending(app.documents[di],ed_code.text); }
        if app.documents[di].state == DiskState.Conflict { app.watch_check = true; }
        app.documents[di].due = if app.auto_save && app.editor_file_dirty && app.documents[di].state == DiskState.Current {
            app.motion.now_ms+DEFAULT_SAVE_DELAY
        } else { 0 };
    }
    app.editor_reveal = true;
    app.editor_file_lines = 1;
    for c in ed_code.text { if c == '\n' { app.editor_file_lines++; } }
}

fn reveal_document(app: AppState&, tree: kgpui::Tree&) -> bool {
    if app.editor_doc < 0 || app.code_scroll.scroll_node(tree) < 0 { return false; }
    if ed_code.text.len > 0 && tl_code.revision != ed_code.revision { return false; }
    let rows = if ed_code.text.len == 0 { 1 } else { tl_code.lines.len };
    if app.editor_visual_lines != rows {
        app.editor_visual_lines = rows;
        return true;
    }
    if !app.editor_reveal { return false; }
    app.editor_reveal = false;
    let frame = app.code_scroll.bounds(tree);
    let top = -app.code_scroll.offset(tree).y;
    let caret = tl_code.caret_rect(kgpui::Caret { ed_code.selection.cursor, ed_code.upstream });
    let y = if ed_code.text.len > 0 { caret.y + 4.0 } else { 0.0 };
    if y < top || y + 28.0 > top + frame.h {
        return app.code_scroll.set_offset(tree,kgpui::Point { 0, -max(0.0, y - frame.h*0.35) });
    }
    false
}

fn move_visual_line(ed: kgpui::Editor&, tl: kgpui::TextLayout&, delta: i64, extend: bool) -> bool {
    if ed.composing || tl.revision != ed.revision || tl.lines.len == 0 { return false; }
    let r = tl.caret_rect(kgpui::Caret { ed.selection.cursor, ed.upstream });
    let pos = tl.hit_text(r.x, r.y + (delta + 0.5)*tl.height);
    if !ed.select_range(if extend { ed.selection.anchor } else { pos.index },pos.index) { return false; }
    ed.upstream = pos.upstream;
    true
}

// The anchor is a grapheme range. Dragging back across it reverses the
// selection without losing the word or line where the gesture started.
struct TextDrag {
    id: i64, revision: i64, unit: i64, left: i64, right: i64,
    x: f32, y: f32, next_scroll: i64,
}
fn word_class(ed: kgpui::Editor&, i: i64) -> i64 {
    let b=ed.text[ed.boundaries[i]];
    if ed.hard_break(i) { return 0; }
    if b==' ' || b=='\t' { return 1; }
    if syntax_word(b) || digit_byte(b) { return 2; }
    -1
}

fn selection_unit(ed: kgpui::Editor&, index: i64, unit: i64) -> Span {
    var left=index;
    var right=index;
    let end=ed.boundaries.len-1;
    if unit==3 {
        while left>0 && !ed.hard_break(left-1) { left--; }
        while right<end && !ed.hard_break(right) { right++; }
        if right<end { right++; }
    } else if unit==2 && index<end {
        let kind=word_class(ed,index);
        right++;
        if kind>0 {
            while left>0 && word_class(ed,left-1)==kind { left--; }
            while right<end && word_class(ed,right)==kind { right++; }
        }
    }
    Span { left,right-left }
}

fn text_pointer(app: AppState&, tree: kgpui::Tree&, id: i64, ed: kgpui::Editor&, tl: kgpui::TextLayout&,
                x: f32, y: f32, clicks: i64, extend: bool) -> bool {
    let start=clicks>0;
    if ed.composing || tl.revision!=ed.revision || tl.lines.len==0 || ed.text.len==0 { return false; }
    let found=tree.ids.get(9200+id);
    guard found else { return false; }
    let node=tree.nodes[found];
    if !node.active || node.hidden { return false; }
    let clip=kgpui::intersection(node.bounds,node.mask);
    if clip.w<=0 || clip.h<=0 || (start && !kgpui::inside(clip,x,y)) { return false; }
    if !start && (app.text_drag.revision!=ed.revision || id!=app.active_editor_id) { return false; }
    let box=editor_inset(id,node.bounds,tl.height);
    let caret=tl.caret_rect(kgpui::Caret { ed.selection.cursor,ed.upstream });
    let scroll=if id==ED_CODE { 0.0 } else if id==ED_COMPOSER { composer_scroll.y } else { max(0.0,caret.y+tl.height-box.h) };
    let hit=kgpui::intersection(clip,box);
    if hit.w<=0 || hit.h<=0 { return false; }
    let local_y=clamp(y,hit.y,hit.y+hit.h-0.1)-box.y+scroll;
    let local_x=x-box.x+(if editor_is_single_line(id) { field_offsets[id] } else { 0.0 });
    let pos=tl.hit_text(local_x,local_y);
    var unit=app.text_drag.unit;
    if start {
        unit=if extend { 1 } else if id==ED_CODE && x<box.x-4.0 { 3 } else { min(3,clicks) };
    }
    var at=pos.index;
    if unit==2 {
        let row=clamp((local_y/tl.height) as! i64,0,tl.lines.len-1);
        let line=tl.lines[row];
        if at>line.start && local_x<tl.line_x(line,at) { at--; }
    }
    let range=selection_unit(ed,at,unit);
    var a=range.start;
    var b=a+range.len;
    if start {
        if extend { a=ed.selection.anchor; }
        app.text_drag=TextDrag { id:id,revision:ed.revision,unit:unit,left:a,right:if extend { a } else { b }, .. };
    } else if a<app.text_drag.left {
        b=a;
        a=app.text_drag.right;
    } else { a=app.text_drag.left; }
    if id==ED_COMPOSER && inline_painted==ed.revision {
        if a==b { a=inline_skip(a,true); b=a; }
        else {
            let forward=a<b;
            a=inline_skip(a,!forward);
            b=inline_skip(b,forward);
        }
    }
    app.text_drag.x=x;
    app.text_drag.y=y;
    if !ed.select_range(a,b) { return false; }
    if unit==1 { ed.upstream=pos.upstream; }
    if id==ED_CODE { app.editor_reveal=false; }
    true
}

fn point_in_editor(app: AppState&, tree: kgpui::Tree&, x: f32, y: f32, clicks: i64, extend: bool) -> bool {
    if app.github_login_open {
        if text_pointer(app,tree,ED_GITHUB_TOKEN,ed_github_token,tl_github_token,x,y,clicks,extend) {
            let _=handle_action(app,ACT_FOCUS_ED_BASE+ED_GITHUB_TOKEN,app.motion.now_ms);
            return true;
        }
        return false;
    }
    if app.top_view==TopView.Crew {
        if !tree_field_visible(app,ED_STUDIO) || !kgpui::inside(element_rect(tree,9200+ED_STUDIO),x,y) { return false; }
        if !handle_action(app,ACT_FOCUS_ED_BASE+ED_STUDIO,app.motion.now_ms) { return false; }
        let _=text_pointer(app,tree,ED_STUDIO,ed_studio,tl_studio,x,y,clicks,extend);
        return true;
    }
    if app.palette_open || app.create_modal_open || app.permission_menu_open || app.model_menu_open ||
       (app.top_view!=TopView.Workspace && app.top_view!=TopView.Settings && app.top_view!=TopView.Customize) { return false; }
    if app.top_view == TopView.Customize {
        if text_pointer(app,tree,ED_SEARCH,ed_search,tl_search,x,y,clicks,extend) {
            let _=handle_action(app,ACT_FOCUS_ED_BASE+ED_SEARCH,app.motion.now_ms);
            return true;
        }
        if app.customize_tab == 4 && text_pointer(app,tree,ED_CUSTOMIZE_RULES,ed_customize_rules,tl_customize_rules,x,y,clicks,extend) {
            let _=handle_action(app,ACT_FOCUS_CUSTOMIZE_RULES,app.motion.now_ms);
            return true;
        }
        return false;
    }
    if app.top_view == TopView.Settings {
        if settings_location.models.popup!=0 { return false; }
        if text_pointer(app,tree,ED_API_KEY,ed_api_key,tl_api_key,x,y,clicks,extend) ||
           text_pointer(app,tree,ED_MODEL,ed_model,tl_model,x,y,clicks,extend) ||
           text_pointer(app,tree,ED_SETTINGS_MODEL,ed_settings_model,tl_settings_model,x,y,clicks,extend) ||
           text_pointer(app,tree,ED_BASE_URL,ed_base_url,tl_base_url,x,y,clicks,extend) {
            let _=handle_action(app,ACT_FOCUS_ED_BASE+app.text_drag.id,app.motion.now_ms);
            return true;
        }
        return false;
    }
    if app.floating_terminal_open { return false; }
    if app.apps_panel_open && app.apps_tab==AppsTab.Canvas && text_pointer(app,tree,ED_CANVAS,ed_canvas,tl_canvas,x,y,clicks,extend) {
        let _=handle_action(app,ACT_FOCUS_ED_BASE+ED_CANVAS,app.motion.now_ms);
        return true;
    }
    if app.active_editor_id==ED_WEB_WIDTH && text_pointer(app,tree,ED_WEB_WIDTH,ed_web_width,tl_web_width,x,y,clicks,extend) { return true; }
    if app.active_editor_id==ED_WEB_HEIGHT && text_pointer(app,tree,ED_WEB_HEIGHT,ed_web_height,tl_web_height,x,y,clicks,extend) { return true; }
    if (app.review_doc<0 && text_pointer(app,tree,ED_CODE,ed_code,tl_code,x,y,clicks,extend)) ||
       text_pointer(app,tree,ED_COMPOSER,ed_composer,tl_composer,x,y,clicks,extend) ||
       text_pointer(app,tree,ED_FIND,ed_find,tl_find,x,y,clicks,extend) ||
       text_pointer(app,tree,ED_WEB_FIND,ed_web_find,tl_web_find,x,y,clicks,extend) ||
       text_pointer(app,tree,ED_ADDRESS,ed_address,tl_address,x,y,clicks,extend) ||
       text_pointer(app,tree,ED_REPLACE,ed_replace,tl_replace,x,y,clicks,extend) ||
       text_pointer(app,tree,ED_TERMINAL,ed_terminal,tl_terminal,x,y,clicks,extend) ||
       text_pointer(app,tree,ED_COMMIT,ed_commit,tl_commit,x,y,clicks,extend) ||
       text_pointer(app,tree,ED_GIT_BRANCH,ed_git_branch,tl_git_branch,x,y,clicks,extend) ||
       text_pointer(app,tree,ED_GREP,ed_grep,tl_grep,x,y,clicks,extend) ||
       text_pointer(app,tree,ED_NOTE,ed_note,tl_note,x,y,clicks,extend) {
        let _=handle_action(app,ACT_FOCUS_ED_BASE+app.text_drag.id,app.motion.now_ms);
        return true;
    }
    false
}

fn drag_text(app: AppState&, tree: kgpui::Tree&, x: f32, y: f32) -> bool {
    let id=app.text_drag.id;
    if id==ED_CODE { return text_pointer(app,tree,id,ed_code,tl_code,x,y,0,false); }
    if id==ED_CREATE_NAME { return text_pointer(app,tree,id,ed_create_name,tl_create_name,x,y,0,false); }
    if id==ED_CREATE_PROMPT { return text_pointer(app,tree,id,ed_create_prompt,tl_create_prompt,x,y,0,false); }
    if id==ED_SEARCH { return text_pointer(app,tree,id,ed_search,tl_search,x,y,0,false); }
    if id==ED_COMPOSER { return text_pointer(app,tree,id,ed_composer,tl_composer,x,y,0,false); }
    if id==ED_STUDIO { return tree_field_visible(app,id) && text_pointer(app,tree,id,ed_studio,tl_studio,x,y,0,false); }
    if id==ED_FIND { return text_pointer(app,tree,id,ed_find,tl_find,x,y,0,false); }
    if id==ED_WEB_FIND { return text_pointer(app,tree,id,ed_web_find,tl_web_find,x,y,0,false); }
    if id==ED_WEB_WIDTH { return text_pointer(app,tree,id,ed_web_width,tl_web_width,x,y,0,false); }
    if id==ED_WEB_HEIGHT { return text_pointer(app,tree,id,ed_web_height,tl_web_height,x,y,0,false); }
    if id==ED_TERM_FIND { return text_pointer(app,tree,id,ed_term_find,tl_term_find,x,y,0,false); }
    if id==ED_MODEL_FILTER { return text_pointer(app,tree,id,ed_model_filter,tl_model_filter,x,y,0,false); }
    if id==ED_FLOW_NAME { return text_pointer(app,tree,id,ed_flow_name,tl_flow_name,x,y,0,false); }
    if id==ED_FLOW_PROMPT { return text_pointer(app,tree,id,ed_flow_prompt,tl_flow_prompt,x,y,0,false); }
    if id==ED_FLOW_TIME { return text_pointer(app,tree,id,ed_flow_time,tl_flow_time,x,y,0,false); }
    if id==ED_FLOW_FILTER { return text_pointer(app,tree,id,ed_flow_filter,tl_flow_filter,x,y,0,false); }
    if id==ED_CANVAS { return text_pointer(app,tree,id,ed_canvas,tl_canvas,x,y,0,false); }
    if id==ED_ADDRESS { return text_pointer(app,tree,id,ed_address,tl_address,x,y,0,false); }
    if id==ED_REPLACE { return text_pointer(app,tree,id,ed_replace,tl_replace,x,y,0,false); }
    if id==ED_TERMINAL { return text_pointer(app,tree,id,ed_terminal,tl_terminal,x,y,0,false); }
    if id==ED_COMMIT { return text_pointer(app,tree,id,ed_commit,tl_commit,x,y,0,false); }
    if id==ED_GIT_BRANCH { return text_pointer(app,tree,id,ed_git_branch,tl_git_branch,x,y,0,false); }
    if id==ED_GREP { return text_pointer(app,tree,id,ed_grep,tl_grep,x,y,0,false); }
    if id==ED_NOTE { return text_pointer(app,tree,id,ed_note,tl_note,x,y,0,false); }
    if id==ED_API_KEY { return text_pointer(app,tree,id,ed_api_key,tl_api_key,x,y,0,false); }
    if id==ED_MODEL { return text_pointer(app,tree,id,ed_model,tl_model,x,y,0,false); }
    if id==ED_SETTINGS_MODEL { return text_pointer(app,tree,id,ed_settings_model,tl_settings_model,x,y,0,false); }
    if id==ED_BASE_URL { return text_pointer(app,tree,id,ed_base_url,tl_base_url,x,y,0,false); }
    if id==ED_CUSTOMIZE_RULES { return text_pointer(app,tree,id,ed_customize_rules,tl_customize_rules,x,y,0,false); }
    if id==ED_GITHUB_TOKEN { return text_pointer(app,tree,id,ed_github_token,tl_github_token,x,y,0,false); }
    false
}

fn scroll_selection(app: AppState&, tree: kgpui::Tree&, now: i64) -> bool {
    let drag=app.text_drag;
    if drag.id==ED_COMPOSER { return scroll_composer_selection(app,tree,now); }
    if drag.id!=ED_CODE || drag.next_scroll>now || app.code_scroll.scroll_node(tree)<0 { return false; }
    if app.active_editor_id!=ED_CODE || drag.revision!=ed_code.revision || app.review_doc>=0 {
        app.text_drag.id=ED_NONE;
        return false;
    }
    let bounds=app.code_scroll.bounds(tree);
    let delta=drag.y-clamp(drag.y,bounds.y,bounds.y+bounds.h);
    if delta==0 { return false; }
    app.text_drag.next_scroll=now+28;
    let before=app.code_scroll.offset(tree).y;
    let step=clamp(abs(delta)*0.6,tl_code.height,tl_code.height*4.0);
    let _=app.code_scroll.set_offset(tree,kgpui::Point { 0,before+(if delta<0 { step } else { -step }) });
    if before==app.code_scroll.offset(tree).y { return false; }
    let _=drag_text(app,tree,drag.x,drag.y);
    true
}

fn composer_height_target(app: AppState&) -> f32 {
    let lines=composer_lines();
    let sid=app.composer_session;
    let si=find_session_idx(app,sid);
    if si>=0 {
        if ed_composer.text.len==0 && !ed_composer.composing { app.sessions[si].composer_card=false; }
        else if lines>1 || composer_in_fence() { app.sessions[si].composer_card=true; }
    }
    var follow=false;
    for m in app.messages { if m.session_id==sid { follow=true; break; } }
    let eff=compute_effective_layout(app);
    let h=if group_visible(eff,app.focused_group) { app.plan.frames[app.focused_group].h } else { center_height(app) };
    let limit=if follow { 200.0 } else { min(app.viewport_h*0.75,420.0)-7.0 };
    let voice=if talk.call { if talk.transcript { 150.0+clamp(app.viewport_h*0.16,108.0,160.0) } else { 150.0 } } else { 0.0 };
    let pw=app.plan.frames[app.focused_group].w;
    let available=min(if follow { chat_column_limit(app) } else { 608.0 },pw-composer_inset(pw)*2);
    let files=attachment_height(app,sid,available,app.focused_group);
    clamp(lines*24.0+8.0,46.0,max(46.0,min(limit,h-TABBAR_H-112.0-voice-files)))
}
