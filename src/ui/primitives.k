namespace kwrok;
import kgpui;
import std;

// Codex-aesthetic KGPUI v1.0.0 tactile button, capsule pill, spring switch, keycap & editor primitives.
// Preserves all reserved explicit element IDs:
//   9001..9008 = scroll containers
//   9101..9105 = resizable dividers & unified titlebar drag region
//   9201..9221 = live editor containers

let ID_DIV_LEFT: i64        = 9101;
let ID_DIV_RIGHT: i64       = 9102;
let ID_TITLE_DRAG: i64      = 9104;

var frame_uid: i64 = 10000;

fn reset_frame_uids() {
    frame_uid = 10000;
}

fn uid() -> i64 {
    frame_uid++;
    frame_uid
}

// Keep drop-shadow raster bounds safely below KGPUI's 4,194,304-pixel per-layer budget
// across @2x/@3x Retina displays so large modals never abort paint_elements_with.
fn el_safe_shadow(el: kgpui::Element, est_w: f32, est_h: f32, y: f32, blur: f32, spread: f32, opacity: f32) -> kgpui::Element {
    let s = max(2.0, max(render_pixel_scale, max(live_dpr, live_host.pixel_scale)));
    let w0 = max(0.0, est_w);
    let h0 = max(0.0, est_h);
    let pw = (w0 + 2.0 * spread + 6.0 * blur) * s + 8.0;
    let ph = (h0 + 2.0 * spread + 6.0 * blur) * s + 8.0;
    if pw <= 7800.0 && ph <= 7800.0 && pw * ph <= 3800000.0 {
        return el.shadow(kgpui::elevation(y, blur, spread, opacity));
    }
    let tight_blur = min(blur, 6.0);
    let tight_spread = min(spread, -4.0);
    let tw = (w0 + 2.0 * tight_spread + 6.0 * tight_blur) * s + 8.0;
    let th2 = (h0 + 2.0 * tight_spread + 6.0 * tight_blur) * s + 8.0;
    if tw <= 7800.0 && th2 <= 7800.0 && tw * th2 <= 3800000.0 {
        return el.shadow(kgpui::elevation(min(y, 6.0), tight_blur, tight_spread, opacity));
    }
    el
}

fn el_icon(ui: kgpui::Elements&, parent: i64, icon_id: i64, size: f32, ink: kgpui::Rgba) -> i64 {
    let id = uid();
    let idx = ui.child(parent, kgpui::div(id).w(size).h(size).flex_shrink_0());
    paint_reg_icon(id, icon_id, ink);
    idx
}

fn el_spinner(ui: kgpui::Elements&, parent: i64, size: f32, ink: kgpui::Rgba, running_chat: bool = false) -> i64 {
    let id = uid();
    let idx = ui.child(parent, kgpui::div(id).w(size).h(size).flex_shrink_0());
    paint_reg_spinner(id, ink, running_chat);
    idx
}

fn el_status_dot(ui: kgpui::Elements&, parent: i64, st: AgentStatus, th: Theme) -> i64 {
    let id = uid();
    let col = status_color(st, th);
    let pulsing = st == AgentStatus.Working || st == AgentStatus.NeedsYou;
    let idx = ui.child(parent, kgpui::div(id).w(10).h(10).flex_shrink_0());
    paint_reg_halo(id, col, pulsing);
    idx
}

fn el_mini_bar(ui: kgpui::Elements&, parent: i64, pct: f32, fill: kgpui::Rgba, track: kgpui::Rgba) -> i64 {
    let id = uid();
    let idx = ui.child(parent, kgpui::div(id).w(48).h(5).flex_shrink_0());
    paint_reg_bar(id, pct, fill, track);
    idx
}

fn el_hero_emblem(ui: kgpui::Elements&, parent: i64, size: f32, accent: kgpui::Rgba, surface: kgpui::Rgba, icon_id: i64) -> i64 {
    let id = uid();
    let idx = ui.child(parent, kgpui::div(id).w(size).h(size).flex_shrink_0());
    paint_reg_hero_emblem(id, accent, surface, icon_id);
    idx
}

fn el_shimmer_bar(ui: kgpui::Elements&, parent: i64, th: Theme) -> i64 {
    let id = uid();
    let idx = ui.child(parent, kgpui::div(id).w_full().h(2).flex_shrink_0());
    paint_reg_shimmer_bar(id, th.codex_accent, th.ai_accent);
    idx
}

// Codex capsule metadata badge (`rounded_full`)
fn el_badge(ui: kgpui::Elements&, parent: i64, text: const u8[:], bg_col: kgpui::Rgba, ink_col: kgpui::Rgba, border_col: kgpui::Rgba = rgba(0, 0, 0, 0)) -> i64 {
    var el = kgpui::div(uid())
        .flex_row().items_center().justify_center()
        .h(18).px(7).rounded_full().flex_shrink_0()
        .bg(bg_col);
    if border_col.alpha > 0.01 { el = el.border_1().border_color(border_col); }
    ui.container(parent, el) { u, b =>
        let _ = u.child(b, kgpui::div(uid()).flex_shrink_0().text_color(ink_col).text_size(FS_MICRO).font_weight(500).whitespace_nowrap(), text);
    }
}

// Sleek macOS / Codex keycap shortcut badge (`⌘K`, `⌘J`, `ESC`)
fn el_kbd(ui: kgpui::Elements&, parent: i64, text: const u8[:], th: Theme) -> i64 {
    ui.container(parent, kgpui::div(uid())
        .flex_row().items_center().justify_center()
        .h(18).px(6).rounded(5).flex_shrink_0()
        .bg(th.kbd_bg).border_1().border_color(th.border_subtle)) { u, b =>
        let _ = u.child(b, kgpui::div(uid()).flex_shrink_0().text_color(th.ink_faint).text_size(FS_MICRO).font_weight(500).whitespace_nowrap(), text);
    }
}

fn el_shimmer_text(ui: kgpui::Elements&, parent: i64, label: const u8[:], size: f32, base_col: kgpui::Rgba, peak_col: kgpui::Rgba, weight: i64 = 500) -> i64 {
    let id = uid();
    let idx = ui.child(parent, kgpui::div(id).flex_shrink_0().text_color(base_col).text_size(size).font_weight(weight).text_left().whitespace_nowrap(), label);
    paint_reg_text_shimmer(id, label, size, base_col, peak_col);
    idx
}

fn el_maybe_click(e: kgpui::Element, action: i64) -> kgpui::Element {
    if action > 0 { return e.on_click(action); }
    var inert = e.accessible(kgpui::Role.Button).opacity(0.42);
    inert.cursor = kgpui::CursorStyle.Arrow;
    inert.disabled = true;
    inert
}

// Grok Build soft-squircle icon button with tactile hover/pressed, active highlight & keyboard focus ring
fn el_icon_btn(ui: kgpui::Elements&, parent: i64, icon_id: i64, th: Theme, action: i64, active: bool = false, size: f32 = 26, icon_sz: f32 = 14, ax_name: const u8[:] = "", node_id: i64 = 0) -> i64 {
    let bg_col = if active { th.bg_tab_active } else { rgba(0, 0, 0, 0) };
    let hov_col = if active { th.bg_active_hover } else { th.bg_hover };
    let prs_col = if active { th.pill_pressed } else { th.bg_active };
    let ink_col = if active { th.ink_primary } else { th.ink_muted };
    let rad = if size >= 28.0 { 7.0 } else { 6.0 };
    var el = kgpui::div(if node_id > 0 { node_id } else { uid() })
        .flex_row().items_center().justify_center()
        .w(size).h(size).rounded(rad).flex_shrink_0()
        .bg(bg_col).hover(hov_col).pressed(prs_col).focus_visible(th.focus_ring);

    el = el_maybe_click(el, action);
    ui.container(parent, el, ax_name) { u, b =>
        let _ = el_icon(u, b, icon_id, min(size - 2.0, icon_sz + 0.5), ink_col);
    }
}

// Grok Build circular composer/terminal primary action button
fn el_circle_btn(ui: kgpui::Elements&, parent: i64, icon_id: i64, size: f32,
                 bg_col: kgpui::Rgba, hov_col: kgpui::Rgba, ink_col: kgpui::Rgba, action: i64, ax_name: const u8[:] = "", alpha: f32 = 1.0) -> i64 {
    let prs_col = lerp_rgba(hov_col, c_rgb(0x000000), 0.16);
    var el = kgpui::div(uid())
        .flex_row().items_center().justify_center()
        .w(size).h(size).rounded_full().flex_shrink_0()
        .bg(bg_col).hover(hov_col).pressed(prs_col).focus_visible(c_rgb(0x71aeff));
    if action > 0 {
        el = el.opacity(alpha).on_click(action);
    } else {
        el = el.accessible(kgpui::Role.Button).opacity(if icon_id == ICON_SEND { 0.72 * alpha } else { 0.42 * alpha });
        el.cursor = kgpui::CursorStyle.Arrow;
        el.disabled = true;
    }
    ui.container(parent, el, ax_name) { u, b =>
        let _ = el_icon(u, b, icon_id, size * 0.54, ink_col);
    }
}

// Compact primary, secondary, active and destructive actions aligned to Grok Build button.stylex.ts
fn el_pill_btn(ui: kgpui::Elements&, parent: i64, label: const u8[:], icon_id: i64, th: Theme, action: i64, primary: bool = false, active: bool = false, height: f32 = 28, ax_name: const u8[:] = "", node_id:i64=0, destructive:bool=false) -> i64 {
    let bg_col = if destructive { th.danger_bg } else if primary { th.accent_bg } else if active { th.codex_accent_soft } else { th.pill_bg };
    let hov_col = if destructive { th.danger_hover } else if primary { th.accent_hover } else if active { lerp_rgba(th.codex_accent_soft, th.codex_accent, 0.18) } else { th.pill_hover };
    let prs_col = if destructive { lerp_rgba(th.danger_bg, c_rgb(0x000000), 0.18) } else if primary { th.accent_pressed } else if active { lerp_rgba(th.codex_accent_soft, th.codex_accent, 0.28) } else { th.pill_pressed };
    let ink_col = if destructive { c_rgb(0xffffff) } else if primary { th.accent_fg } else if active { th.codex_accent } else { th.ink_primary };
    let bdr_col = if destructive || primary { rgba(0, 0, 0, 0) } else if active { th.codex_accent_border } else { th.pill_border };
    var el = kgpui::div(if node_id>0 { node_id } else { uid() })
        .flex_row().items_center().justify_center().gap(6)
        .h(height).px(if height<=24 { 8 } else if height>=32 { 12 } else { 10 }).rounded(if height>=28 { 8 } else { 6 }).flex_shrink_0()
        .bg(bg_col).hover(hov_col).pressed(prs_col).focus_visible(th.focus_ring);
    el = el_maybe_click(el, action);
    if bdr_col.alpha > 0.01 { el = el.border_1().border_color(bdr_col); }
    let nm = if ax_name.len > 0 { ax_name } else { label };
    let fsz = if height >= 32 { FS_BODY } else { FS_SMALL };
    ui.container(parent, el, nm) { u, b =>
        if icon_id > 0 { let _ = el_icon(u, b, icon_id, 13, ink_col); }
        let _ = u.child(b, kgpui::div(uid()).flex_shrink_0().text_color(ink_col).text_size(fsz).font_weight(500).line_height(if height>=32 { 20 } else { 18 }).whitespace_nowrap(), label);
    }
}

fn el_switch(ui:kgpui::Elements&,parent:i64,on:bool,th:Theme,action:i64,ax_name:const u8[:],motion:ToggleMotion,node_id:i64=0) -> i64 {
    let id=if node_id>0 { node_id } else { uid() };
    let target:f32=if on { 1 } else { 0 };
    var el=kgpui::div(id).w(32).h(20).rounded_full().flex_shrink_0()
        .focus_visible(th.focus_ring)
        .accessible(kgpui::Role.Switch,if on { 1 } else { 0 });
    el=el_maybe_click(el,action);
    let idx=ui.child(parent,el,"",ax_name);
    paint_reg_switch(id,if motion.ready { motion.thumb } else { target },if motion.ready { motion.track } else { target },
        th.cta_blue,
        if th.dark { c_rgba(0xf5f5f5,0.14) } else { c_rgba(0x1c1c1c,0.14) });
    idx
}

fn picker_shadow(ui:kgpui::Elements&,box:i64,th:Theme) {
    let alpha:f32=if th.dark { 0.14 } else { 0.09 };
    let _=ui.set_shadows(box,[kgpui::elevation(2,5,0,alpha),kgpui::elevation(1,3,0,alpha),kgpui::elevation(0.5,1,0,alpha)]);
}

fn search_hint_ink(th:Theme) -> kgpui::Rgba {
    if th.dark { c_rgb(0x6e6e6e) } else { th.ink_faint }
}

fn el_editor_box(ui: kgpui::Elements&, parent: i64, ed_id: i64, app: AppState&, th: Theme,
                 placeholder: const u8[:], height: f32, font_size: f32 = FS_BODY,
                 bg_col: kgpui::Rgba = rgba(0, 0, 0, 0), bordered: bool = true) -> i64 {
    let focused = app.active_editor_id == ed_id;
    let id = 9200 + ed_id;
    let bdr = if !bordered { rgba(0, 0, 0, 0) } else if focused { lerp_rgba(th.border_strong, th.focus_ring, 0.55) } else { th.border };
    let role = if editor_is_single_line(ed_id) { kgpui::Role.TextField } else { kgpui::Role.TextArea };
    var el = kgpui::div(id)
        .flex_row().items_start().w_full().min_w(0).min_h(height).px(10).py(6).rounded(R_MD).overflow_hidden()
        .bg(bg_col).accessible(role).track_focus();
    el.cursor = kgpui::CursorStyle.IBeam;
    el = el.on_click(if ed_id==ED_CUSTOMIZE_RULES { ACT_FOCUS_CUSTOMIZE_RULES } else if ed_id>=ED_FLOW_NAME && ed_id<=ED_FLOW_FILTER { FLOW_FOCUS+ed_id-ED_FLOW_NAME } else { ACT_FOCUS_ED_BASE + ed_id });
    if bdr.alpha > 0.01 { el = el.border_1().border_color(bdr); }
    let idx = ui.child(parent, el, "", if ed_id == ED_GITHUB_TOKEN && app.github_job.client_setup { "GitHub OAuth Client ID" } else if ed_id==ED_SEARCH && project_dialog_open(app) { "Search repositories" } else { editor_ax_name(ed_id) });
    var cur_val: u8[>..] = [];
    if ed_id != ED_API_KEY && ed_id != ED_GITHUB_TOKEN { editor_text_copy(ed_id, cur_val); }
    if idx >= 0 {
        let _ = ui.aria_value(idx, cur_val);
        if placeholder.len > 0 { let _ = ui.aria_description(idx, placeholder); }
    }
    let line_h=if ed_id==ED_COMPOSER { 24.0 } else if ed_id==ED_FLOW_PROMPT || ed_id==ED_CUSTOMIZE_RULES { 20.0 } else { font_size+5.0 };
    let hint=if ed_id==ED_COMPOSER { th.ink_muted }
        else if !bordered && (ed_id==ED_SEARCH || ed_id==ED_MODEL_FILTER || ed_id==ED_SETTINGS_MODEL || ed_id==ED_FLOW_FILTER || ed_id==ED_CANVAS) { search_hint_ink(th) }
        else { th.ink_faint };
    paint_reg_editor(id, ed_id, font_size, line_h, th.ink_primary, hint, placeholder, focused);
    idx
}

fn el_divider_v(ui: kgpui::Elements&, parent: i64, div_id: i64, th: Theme, active: bool) -> i64 {
    var el = kgpui::div(div_id).w(5).h_full().flex_shrink_0().track_pointer().hover(th.border_subtle);
    el.cursor = kgpui::CursorStyle.ResizeColumn;
    let idx = ui.child(parent, el);
    paint_reg_divider(div_id, if active { th.codex_accent } else { rgba(0, 0, 0, 0) }, active);
    idx
}

fn el_text(ui: kgpui::Elements&, parent: i64, text: const u8[:], size: f32, col: kgpui::Rgba, weight: i64 = 400, trunc: bool = true) -> i64 {
    var el = kgpui::div(uid()).text_color(col).text_size(size).font_weight(weight).text_left().min_w(0);
    if trunc { el = el.truncate(); } else { el = el.whitespace_normal().line_height(size + 5.5); }
    ui.child(parent, el, text)
}

fn el_nowrap(ui: kgpui::Elements&, parent: i64, text: const u8[:], size: f32, col: kgpui::Rgba, weight: i64 = 400, spacing: f32 = 0) -> i64 {
    ui.child(parent, kgpui::div(uid()).flex_shrink_0().text_color(col).text_size(size).font_weight(weight).letter_spacing(spacing).text_left().whitespace_nowrap(), text)
}

fn el_label_grow(ui: kgpui::Elements&, parent: i64, text: const u8[:], size: f32, col: kgpui::Rgba, weight: i64 = 400, spacing: f32 = 0) -> i64 {
    ui.child(parent, kgpui::div(uid()).flex_1().min_w(0).text_color(col).text_size(size).font_weight(weight).letter_spacing(spacing).text_left().truncate(), text)
}

fn element_rect(tree: kgpui::Tree&, id: i64) -> kgpui::Rect {
    let found = tree.ids.get(id);
    guard found else { return kgpui::Rect { .. }; }
    let node = tree.nodes[found];
    if !node.active || node.hidden { return kgpui::Rect { .. }; }
    kgpui::intersection(node.mask, node.bounds)
}

fn tab_menu_row(ui: kgpui::Elements&, parent: i64, th: Theme, label: const u8[:], icon: i64, act: i64, shortcut: const u8[:] = "") {
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().gap(9).w_full().h(30).px(9).rounded(7)
        .hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.MenuItem).on_click(act), label) { u, row =>
        let _ = el_icon(u, row, icon, 14, th.ink_secondary);
        let _ = el_label_grow(u, row, label, FS_SMALL, th.ink_primary, 420);
        if shortcut.len > 0 { let _ = el_nowrap(u, row, shortcut, FS_XS, th.ink_muted); }
    };
}
