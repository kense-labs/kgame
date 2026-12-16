namespace kgame;
import kgpui;
import kgpui.desktop;
import dictionary;
import math;
import std;

// Custom Pure-GPU painter registry populated during build_ui() and executed inside
// `elements.paint_elements_with(...)` with exact laid-out bounds and scissor masks.
// Every dynamic Codex micro-animation (spring switch, gliding segmented pill,
// streaming shimmer bar, sculpted hero emblem, luminous spinner) runs 100% on fast GPU primitives!

let PAINT_WEB:i64=13;
let PAINT_ICON: i64         = 1;
let PAINT_EDITOR: i64       = 2;
let PAINT_SPINNER: i64      = 3;
let PAINT_HALO: i64         = 4;
let PAINT_BAR: i64          = 5;
let PAINT_TERMINAL: i64 = 7;
let PAINT_AVATAR: i64       = 6;
let PAINT_DIVIDER_GRIP: i64 = 8;
let PAINT_SWITCH: i64       = 9;
let PAINT_SEGMENT_PILL: i64 = 10;
let PAINT_Hero_UNUSED: i64  = 11;
let PAINT_HERO_EMBLEM: i64  = 11;
let PAINT_SHIMMER_BAR: i64  = 12;
let PAINT_TEXT_SHIMMER: i64 = 19;
let PAINT_CHAT_EDGE: i64    = 20;

struct PaintSlot {
    node_id: i64,
    kind: i64,
    a: i64,      // icon_id, editor_id, segment count, or flag
    b: i64,      // secondary flag (e.g. focused, animate)
    val: f32,    // progress 0..1, font_size, segment pos
    val2: f32,   // line_h or corner radius
    color: kgpui::Rgba,
    color2: kgpui::Rgba,
    text_start: i64,
    text_len: i64,
}

var paint_slots: PaintSlot[>..<] = [];
var paint_index: dictionary<i64, i64> = dictionary<i64, i64> { .. };
var paint_strings: u8[>..<] = [];

fn paint_clear() {
    paint_slots.clear();
    paint_index.clear();
    paint_strings.clear();
}

fn paint_push_str(s: const u8[:]) -> i64, i64 {
    let start = paint_strings.len;
    paint_strings.append(s);
    return start, s.len;
}

fn paint_reg_icon(node_id: i64, icon_id: i64, ink: kgpui::Rgba) {
    let idx = paint_slots.len;
    paint_slots.push(PaintSlot {
        node_id: node_id, kind: PAINT_ICON, a: icon_id, b: 0, val: 0, val2: 0,
        color: ink, color2: rgba(0, 0, 0, 0), text_start: 0, text_len: 0,
    });
    let _ = paint_index.insert(node_id, idx);
}

fn paint_reg_editor(node_id: i64, ed_id: i64, font_size: f32, line_h: f32,
                    ink: kgpui::Rgba, placeholder_ink: kgpui::Rgba,
                    placeholder: const u8[:], focused: bool) {
    let ts, tl = paint_push_str(placeholder);
    let idx = paint_slots.len;
    paint_slots.push(PaintSlot {
        node_id: node_id, kind: PAINT_EDITOR, a: ed_id, b: if focused { 1 } else { 0 },
        val: font_size, val2: line_h, color: ink, color2: placeholder_ink,
        text_start: ts, text_len: tl,
    });
    let _ = paint_index.insert(node_id, idx);
}

let SPINNER_STANDARD: i64 = 0;
let SPINNER_CHAT: i64 = 1;
let SPINNER_UPDATE: i64 = 2;

fn paint_reg_spinner(node_id: i64, ink: kgpui::Rgba, mode: i64) {
    let idx = paint_slots.len;
    paint_slots.push(PaintSlot {
        node_id: node_id, kind: PAINT_SPINNER, a: mode, b: 0, val: 0, val2: 0,
        color: ink, color2: rgba(0, 0, 0, 0), text_start: 0, text_len: 0,
    });
    let _ = paint_index.insert(node_id, idx);
}

fn paint_reg_halo(node_id: i64, ink: kgpui::Rgba, pulsing: bool) {
    let idx = paint_slots.len;
    paint_slots.push(PaintSlot {
        node_id: node_id, kind: PAINT_HALO, a: if pulsing { 1 } else { 0 }, b: 0,
        val: 0, val2: 0, color: ink, color2: rgba(0, 0, 0, 0), text_start: 0, text_len: 0,
    });
    let _ = paint_index.insert(node_id, idx);
}

fn paint_reg_bar(node_id: i64, pct: f32, fill: kgpui::Rgba, track: kgpui::Rgba) {
    let idx = paint_slots.len;
    paint_slots.push(PaintSlot {
        node_id: node_id, kind: PAINT_BAR, a: 0, b: 0, val: clamp(pct, 0.0, 1.0), val2: 0,
        color: fill, color2: track, text_start: 0, text_len: 0,
    });
    let _ = paint_index.insert(node_id, idx);
}

fn paint_reg_avatar(node_id: i64, bg_col: kgpui::Rgba, ink: kgpui::Rgba, initials: const u8[:]) {
    let ts, tl = paint_push_str(initials);
    let idx = paint_slots.len;
    paint_slots.push(PaintSlot {
        node_id: node_id, kind: PAINT_AVATAR, a: 0, b: 0, val: 0, val2: 0,
        color: bg_col, color2: ink, text_start: ts, text_len: tl,
    });
    let _ = paint_index.insert(node_id, idx);
}

fn paint_reg_divider(node_id: i64, grip_col: kgpui::Rgba, active: bool) {
    let idx = paint_slots.len;
    paint_slots.push(PaintSlot {
        node_id: node_id, kind: PAINT_DIVIDER_GRIP, a: if active { 1 } else { 0 }, b: 0,
        val: 0, val2: 0, color: grip_col, color2: rgba(0, 0, 0, 0), text_start: 0, text_len: 0,
    });
    let _ = paint_index.insert(node_id, idx);
}

// The slider position and track color are independently timed.
fn paint_reg_switch(node_id: i64, t: f32, track:f32, on_col: kgpui::Rgba, off_col: kgpui::Rgba) {
    let idx = paint_slots.len;
    paint_slots.push(PaintSlot {
        node_id: node_id, kind: PAINT_SWITCH, a: 0, b: 0, val: clamp(t, 0.0, 1.0), val2: track,
        color: on_col, color2: off_col, text_start: 0, text_len: 0,
    });
    let _ = paint_index.insert(node_id, idx);
}

// Codex spring-gliding segmented indicator pill (a = slot count, val = animated index, val2 = radius)
fn paint_reg_segment_pill(node_id: i64, count: i64, pos: f32, radius: f32, fill: kgpui::Rgba, border: kgpui::Rgba) {
    let idx = paint_slots.len;
    paint_slots.push(PaintSlot {
        node_id: node_id, kind: PAINT_SEGMENT_PILL, a: max(1, count), b: 0,
        val: pos, val2: radius, color: fill, color2: border, text_start: 0, text_len: 0,
    });
    let _ = paint_index.insert(node_id, idx);
}

// Sculpted Codex empty-state centerpiece emblem (subtle ambient halo + obsidian/porcelain squircle)
fn paint_reg_hero_emblem(node_id: i64, accent: kgpui::Rgba, surface: kgpui::Rgba, icon_id: i64) {
    let idx = paint_slots.len;
    paint_slots.push(PaintSlot {
        node_id: node_id, kind: PAINT_HERO_EMBLEM, a: icon_id, b: 0,
        val: 0, val2: 0, color: accent, color2: surface, text_start: 0, text_len: 0,
    });
    let _ = paint_index.insert(node_id, idx);
}

// Grok 1000ms sweeping luminous TextShimmer for live "Thinking..." & active tool calls
fn paint_reg_chat_edge(node_id: i64, base: kgpui::Rgba, edge: kgpui::Rgba) {
    let idx = paint_slots.len;
    paint_slots.push(PaintSlot {
        node_id: node_id, kind: PAINT_CHAT_EDGE, a: 0, b: 0,
        val: 0, val2: 0, color: base, color2: edge, text_start: 0, text_len: 0,
    });
    let _ = paint_index.insert(node_id, idx);
}
fn paint_reg_text_shimmer(node_id: i64, label: const u8[:], font_size: f32, base_col: kgpui::Rgba, peak_col: kgpui::Rgba, min_radius:f32=14) {
    let ts, tl = paint_push_str(label);
    let idx = paint_slots.len;
    paint_slots.push(PaintSlot {
        node_id: node_id, kind: PAINT_TEXT_SHIMMER, a: 0, b: 0,
        val: font_size, val2: min_radius, color: base_col, color2: peak_col, text_start: ts, text_len: tl,
    });
    let _ = paint_index.insert(node_id, idx);
}
fn paint_reg_shimmer_bar(node_id: i64, accent: kgpui::Rgba, accent2: kgpui::Rgba) {
    let idx = paint_slots.len;
    paint_slots.push(PaintSlot {
        node_id: node_id, kind: PAINT_SHIMMER_BAR, a: 0, b: 0,
        val: 0, val2: 0, color: accent, color2: accent2, text_start: 0, text_len: 0,
    });
    let _ = paint_index.insert(node_id, idx);
}

fn paint_custom_node(app: AppState&, book: FontBook&, th: Theme, scene: kgpui::Scene&, node: kgpui::Node) -> bool {
    if node.id==FILE_PREVIEW || (node.id>=ATTACHMENT_CANVAS && node.id<ATTACHMENT_CANVAS+PANE_LIMIT*1000000) {
        paint_attachment(app,scene,node);
        return true;
    }
    if node.id==VOICE_WAVEFORM { paint_voice_meter(scene,node,th,app.motion.now_ms,app.reduced_motion); return true; }
    let found = paint_index.get(node.id);
    guard found else { return true; }
    let idx: i64 = found;
    if idx < 0 || idx >= paint_slots.len { return true; }
    let slot = paint_slots[idx];
    let box = node.bounds;
    let mask = kgpui::intersection(node.mask, box);
    if mask.w <= 0 || mask.h <= 0 { return true; }

    if slot.kind==PAINT_STUDIO_FLOW { paint_studio_flow(app,scene,mask,box,slot); return true; }
    if slot.kind==PAINT_CHAT_SCROLL {
        // Sample the actual scroll offset during paint so trackpad movement
        // does not require another layout pass to update the two fades.
        app.chat_above[slot.a]=max(0.0,node.offset);
        app.chat_below[slot.a]=max(0.0,node.limit-node.offset);
        return true;
    }
    if slot.kind==PAINT_CHAT_FADE {
        let top=slot.b==0;
        let distance=if top { app.chat_above[slot.a] } else { app.chat_below[slot.a] };
        if distance<1 { return true; }
        let i=scene.commands.len;
        scene.draw(mask,box,slot.color.ink,kgpui::Paint.Asset {key:CHAT_FADE_ASSET+slot.b,version:1});
        if scene.commands.len>i { scene.commands[i].opacity=clamp(distance/(if top { 16.0 } else { 84.0 }),0.0,1.0); }
        return true;
    }
    if slot.kind == PAINT_CHAT_EDGE {
        // Keep the subtle lift anchored to the right edge as panes resize.
        // The title and the conversation share this single GPU gradient.
        let w = min(box.w, 188.0);
        let edge = kgpui::Rect { box.x + box.w - w, box.y, w, box.h };
        scene.draw(mask, edge, slot.color.ink, kgpui::Paint.Gradient {slot.color2.ink, false});
        return true;
    }
    if slot.kind==PAINT_REACTION { paint_reaction(scene,mask,box,slot.a); return true; }
    if slot.kind==PAINT_CONTEXT { paint_context_plot(app,th,scene,mask,box,slot); return true; }
    if slot.kind==PAINT_PICTURE { paint_picture(app,th,scene,mask,box,slot); return true; }
    if slot.kind==PAINT_GUTTER {
        if app.review.hover_action==slot.a || app.review.hover_action==slot.b {
            scene.draw(mask,kgpui::Rect {box.x,box.y+1.5,18,18},slot.color2.ink,kgpui::Paint.Fill {5});
            scene.draw(mask,kgpui::Rect {box.x+4,box.y+9.75,10,1.5},th.editor_surface.ink,kgpui::Paint.Fill {0.75});
            scene.draw(mask,kgpui::Rect {box.x+8.25,box.y+5.5,1.5,10},th.editor_surface.ink,kgpui::Paint.Fill {0.75});
        } else if slot.val!=0 { scene.label(mask,box,slot.color.ink,if slot.val>0 { "+" } else { "−" },12); }
        return true;
    }
    if slot.kind==PAINT_REVIEW { paint_review_text(app,book,scene,mask,box,slot); return true; }
    if slot.kind==PAINT_CHAT_CODE { paint_chat_code(scene,th,mask,box,slot); return true; }
    if slot.kind==PAINT_WEB {
        scene.draw(mask,box,kgpui::gray(255),kgpui::Paint.Asset {key:node.id,version:slot.a});
        return true;
    }
    if slot.kind == PAINT_ICON {
        let side = min(box.w, box.h);
        let r = kgpui::Rect { box.x + (box.w - side) / 2.0, box.y + (box.h - side) / 2.0, side, side };
        paint_icon(scene, node.mask, r, slot.a, slot.color);
        return true;
    }

    if slot.kind == PAINT_TERMINAL {
        let i = terminal_index(app,slot.a);
        if i >= 0 {
            let focused=app.window_focused && terminal_keyboard_focus(app) && slot.a==active_terminal_key(app);
            paint_terminal(app.terminals[i],scene,mask,box,th,focused && caret_visible(app.motion.now_ms,app.reduced_motion),focused);
        }
        return true;
    }

    if slot.kind == PAINT_EDITOR {
        let placeholder = paint_strings[slot.text_start..slot.text_start + slot.text_len];
        let focused = if slot.a==ED_COMPOSER { composer_keyboard_focus(app) } else { slot.b==1 };
        let caret = if slot.a==ED_COMPOSER { composer_caret_on(app) }
            else { app.window_focused && caret_visible(app.motion.now_ms, app.reduced_motion) };
        let inner = editor_inset(slot.a, box, slot.val2);
        let is_code = slot.a == ED_CODE || (slot.a >= 30 && slot.a < 30+PANE_LIMIT);
        let clip = if is_code { box } else { inner };
        let first = scene.commands.len;
        let mono = is_code || slot.a == ED_TERMINAL;
        let faces = if mono { book.mono_faces[..] } else { book.ui_faces[..] };
        paint_editor_by_id(
            app, slot.a, faces, scene, kgpui::intersection(mask,clip), inner,
            slot.val, slot.val2, slot.color.ink, slot.color2.ink,
            th.codex_accent.ink, placeholder, focused, caret
        );
        if slot.a==ED_COMPOSER {
            if ed_composer.text.len==0 && !ed_composer.composing { reset_composer_scroll(); }
            paint_composer_scroll(scene,box,mask,th,app.motion.now_ms);
        }
        if mono { for i in first..scene.commands.len { scene.commands[i].monospace = true; } }
        return true;
    }

    if slot.kind == PAINT_SPINNER {
        // Grok signature 3x3 DotGridLoader (`braille_3x3`: viewBox 10.5, cx/cy = 1.25 + idx*4, r = 1.125)
        let side = min(box.w, box.h);
        let ox = box.x + (box.w - side) * 0.5;
        let oy = box.y + (box.h - side) * 0.5;
        let scale = side / 10.5;
        let dr = max(0.85, 1.125 * scale);
        // Clockwise order around the fixed centre. Crossfade along the
        // entire step so the small dots stay legible between keyframes.
        let ring: i64[9] = [1, 2, 3, 0, -1, 4, 7, 6, 5];
        let trail: f32[8] = [0.56, 0.74, 0.90, 1.0, 0.16, 0.16, 0.16, 0.16];
        let step_ms: i64 = 180;
        // Updates keep running when another window becomes key.
        let animate = app.window_focused || slot.a==SPINNER_UPDATE;
        let sweep = animate && !app.reduced_motion;
        let now = if sweep { max(0,app.motion.now_ms) } else { 0 };
        let cycle = (now / step_ms) % 8;
        let sub = ((now % step_ms) as f32) / step_ms;
        // With reduced motion the four active dots stay in place.
        let pulse: f32 = if slot.a!=SPINNER_STANDARD && app.reduced_motion && animate {
            pulse_wave(app.motion.now_ms,false)
        } else { 0.0 };
        for row in 0..3 {
            for col in 0..3 {
                let pos = ring[row * 3 + col];
                let k = (pos + 8 - cycle) % 8;
                let opacity: f32 = if pos < 0 { 0.16 }
                    else if sweep { trail[k] + (trail[(k + 7) % 8] - trail[k]) * sub }
                    else if pos < 4 { 0.96 - 0.36 * pulse } else { 0.16 };
                let cx = ox + (1.25 + col * 4.0) * scale;
                let cy = oy + (1.25 + row * 4.0) * scale;
                scene.draw(node.mask, kgpui::Rect { cx - dr, cy - dr, dr * 2.0, dr * 2.0 }, slot.color.ink, kgpui::Paint.Ellipse);
                scene.commands[scene.commands.len - 1].opacity = opacity;
            }
        }
        return true;
    }

    if slot.kind == PAINT_HALO {
        let cx = box.x + box.w / 2.0;
        let cy = box.y + box.h / 2.0;
        let base_r = min(box.w, box.h) * 0.28;
        if slot.a == 1 && !app.reduced_motion {
            let w = pulse_wave(app.motion.now_ms, app.reduced_motion);
            let hr = base_r + 1.4 + w * 2.6;
            scene.draw(node.mask, kgpui::Rect { cx - hr, cy - hr, hr * 2.0, hr * 2.0 }, slot.color.ink, kgpui::Paint.Ellipse);
            scene.commands[scene.commands.len - 1].opacity = 0.32 - w * 0.20;
        }
        scene.draw(node.mask, kgpui::Rect { cx - base_r, cy - base_r, base_r * 2.0, base_r * 2.0 }, slot.color.ink, kgpui::Paint.Ellipse);
        return true;
    }

    if slot.kind == PAINT_BAR {
        let r = box.h / 2.0;
        scene.draw(mask, box, slot.color2.ink, kgpui::Paint.Fill { r });
        scene.commands[scene.commands.len - 1].opacity = slot.color2.alpha;
        let fw = max(0.0, box.w * slot.val);
        if fw > 0.5 {
            scene.draw(mask, kgpui::Rect { box.x, box.y, fw, box.h }, slot.color.ink, kgpui::Paint.Fill { r });
            scene.commands[scene.commands.len - 1].opacity = slot.color.alpha;
        }
        return true;
    }

    if slot.kind == PAINT_SWITCH {
        let t = clamp(slot.val, 0.0, 1.0);
        let track_col = lerp_rgba(slot.color2, slot.color, slot.val2);
        let tr = box.h / 2.0;
        scene.draw(node.mask, box, track_col.ink, kgpui::Paint.Fill { tr });
        scene.commands[scene.commands.len - 1].opacity = track_col.alpha;
        // Smoothly sliding circular thumb with soft drop-shadow rim
        let inset: f32 = 2.0;
        let d = max(8.0, box.h - inset * 2.0);
        let travel = max(0.0, box.w - inset * 2.0 - d);
        let tx = box.x + inset + travel * t;
        let ty = box.y + inset;
        scene.draw(node.mask, kgpui::Rect { tx, ty + 0.8, d, d }, kgpui::rgb(0x000000).ink, kgpui::Paint.Ellipse);
        scene.commands[scene.commands.len - 1].opacity = if th.dark { 0.34 } else { 0.18 };
        scene.draw(node.mask, kgpui::Rect { tx, ty, d, d }, kgpui::rgb(0xffffff).ink, kgpui::Paint.Ellipse);
        return true;
    }

    if slot.kind == PAINT_SEGMENT_PILL {
        // Spring-gliding elevated pill inside segmented bar
        let inset: f32 = 2.0;
        let inner_w = max(4.0, box.w - inset * 2.0);
        let inner_h = max(4.0, box.h - inset * 2.0);
        let slot_w = inner_w / slot.a;
        let max_slot: f32 = slot.a - 1;
        let px = box.x + inset + clamp(slot.val, 0.0, max_slot) * slot_w;
        let py = box.y + inset;
        let pill_r = min(slot.val2, inner_h / 2.0);
        let pr = kgpui::Rect { px, py, slot_w, inner_h };
        // Soft elevation shadow underneath gliding pill
        scene.draw(mask, kgpui::Rect { px, py + 1.0, slot_w, inner_h }, kgpui::rgb(0x000000).ink, kgpui::Paint.Fill { pill_r });
        scene.commands[scene.commands.len - 1].opacity = if th.dark { 0.28 } else { 0.08 };
        // Pill fill
        scene.draw(mask, pr, slot.color.ink, kgpui::Paint.Fill { pill_r });
        scene.commands[scene.commands.len - 1].opacity = slot.color.alpha;
        // Crisp specular hairline border
        if slot.color2.alpha > 0.01 {
            scene.draw(mask, pr, slot.color2.ink, kgpui::Paint.Stroke { pill_r, 1.0 });
            scene.commands[scene.commands.len - 1].opacity = slot.color2.alpha;
        }
        return true;
    }

    if slot.kind == PAINT_HERO_EMBLEM {
        // Sculpted Codex centerpiece emblem (soft ambient halo + rounded-16 squircle + subtle top sheen + icon)
        let cx = box.x + box.w / 2.0;
        let cy = box.y + box.h / 2.0;
        let core = min(box.w, box.h) * 0.64;
        let cr = core * 0.29;
        // Soft ambient halo glow (subtle breathing when motion allowed)
        let pulse = pulse_wave(app.motion.now_ms, app.reduced_motion);
        let halo1 = core * (1.36 + pulse * 0.06);
        scene.draw(node.mask, kgpui::Rect { cx - halo1 / 2.0, cy - halo1 / 2.0, halo1, halo1 }, slot.color.ink, kgpui::Paint.Ellipse);
        scene.commands[scene.commands.len - 1].opacity = if th.dark { 0.09 + pulse * 0.03 } else { 0.06 + pulse * 0.02 };
        // Sculpted squircle shadow
        let sr = kgpui::Rect { cx - core / 2.0, cy - core / 2.0, core, core };
        scene.draw(node.mask, kgpui::Rect { sr.x, sr.y + 3.0, sr.w, sr.h }, kgpui::rgb(0x000000).ink, kgpui::Paint.Fill { cr });
        scene.commands[scene.commands.len - 1].opacity = if th.dark { 0.36 } else { 0.09 };
        // Squircle body
        scene.draw(node.mask, sr, slot.color2.ink, kgpui::Paint.Fill { cr });
        scene.commands[scene.commands.len - 1].opacity = slot.color2.alpha;
        // Crisp specular outline
        let rim = if th.dark { c_rgba(0xffffff, 0.14) } else { c_rgba(0x0f172a, 0.11) };
        scene.draw(node.mask, sr, rim.ink, kgpui::Paint.Stroke { cr, 1.0 });
        scene.commands[scene.commands.len - 1].opacity = rim.alpha;
        // Crisp center icon
        let isz = core * 0.44;
        let ir = kgpui::Rect { cx - isz / 2.0, cy - isz / 2.0, isz, isz };
        paint_icon(scene, node.mask, ir, slot.a, th.ink_primary);
        return true;
    }

    if slot.kind == PAINT_TEXT_SHIMMER {
        // Reuse the shaped line and its exact baseline. Disjoint clips keep the
        // glyph edges antialiased once, even during the brightest part of the sweep.
        if !app.window_focused || scene.commands.len==0 || box.w<=0 { return true; }
        let idx=scene.commands.len-1;
        let glyph=scene.commands[idx];
        match glyph.paint {
            Text t => {
                if t.length!=slot.text_len || t.size!=slot.val ||
                    !str_eq(scene.bytes[t.start..t.start+t.length],paint_strings[slot.text_start..slot.text_start+slot.text_len]) { return true; }
            },
            _ => { return true; },
        }
        if app.reduced_motion {
            // Keep a single stationary glyph run during a long wait. Match
            // the brightness cycle of the running chat in the sidebar.
            let intensity=0.55*(1.0-pulse_wave(app.motion.now_ms,false));
            scene.commands[idx].ink=lerp_rgba(slot.color,slot.color2,intensity).ink;
            return true;
        }
        let phase:f32=app.motion.now_ms%1280;
        // A wash wider than a short status just pulses the entire word.
        // Keep a bright leading edge and a visibly dim tail at either end.
        let radius=max(box.w*0.32,min(slot.val2,max(14.0,box.w*0.55)));
        let center=box.x-radius+(box.w+radius*2.0)*phase/1280.0;
        let clip=glyph.clip;
        let end=clip.x+clip.w;
        var x=clip.x;
        for i in 0..18 {
            let right=if i==17 { end } else { clamp(round(center-radius+2.0*radius*i/16.0),x,end) };
            if right<=x { continue; }
            let t=clamp(1.0-abs((x+right)*0.5-center)/radius,0.0,1.0);
            var part=glyph;
            part.clip=kgpui::Rect {x,clip.y,right-x,clip.h};
            let col=lerp_rgba(slot.color,slot.color2,t*t*(3.0-2.0*t));
            part.ink=col.ink;
            if x==clip.x { scene.commands[idx]=part; } else { scene.commands.push(part); }
            x=right;
        }
        return true;
    }

    if slot.kind == PAINT_SHIMMER_BAR {
        let base=lerp_rgba(th.bg_composer,slot.color,0.14);
        scene.draw(mask,box,base.ink,kgpui::Paint.Fill {1.0});
        if !app.reduced_motion && app.window_focused {
            let phase:f32=app.motion.now_ms%1350;
            let half=box.w*0.18;
            let center=box.x-half+(box.w+2*half)*phase/1350.0;
            let peak=lerp_rgba(slot.color,slot.color2,0.8);
            scene.draw(mask,kgpui::Rect {center-half,box.y,half,box.h},base.ink,kgpui::Paint.Gradient {peak.ink,false});
            scene.draw(mask,kgpui::Rect {center,box.y,half,box.h},peak.ink,kgpui::Paint.Gradient {base.ink,false});
        }
        return true;
    }

    if slot.kind == PAINT_AVATAR {
        let side = min(box.w, box.h);
        let r = kgpui::Rect { box.x + (box.w - side) / 2.0, box.y + (box.h - side) / 2.0, side, side };
        scene.draw(node.mask, r, slot.color.ink, kgpui::Paint.Ellipse);
        let label = paint_strings[slot.text_start..slot.text_start + slot.text_len];
        if label.len > 0 {
            let fsz: f32 = max(9.0, side * 0.42);
            scene.label(node.mask, r, slot.color2.ink, label, fsz, false, false, false, 600);
        }
        return true;
    }

    if slot.kind == PAINT_DIVIDER_GRIP {
        let cx = box.x + box.w / 2.0;
        let line_w: f32 = if slot.a == 1 { 2.0 } else { 1.0 };
        scene.draw(mask, kgpui::Rect { cx - line_w / 2.0, box.y, line_w, box.h }, slot.color.ink, kgpui::Paint.Fill { 0 });
        scene.commands[scene.commands.len - 1].opacity = if slot.a == 1 { 0.90 } else { slot.color.alpha };
        return true;
    }

    true
}
