namespace kwrok;
import kgpui;
import math;

// Shared split geometry and type scale. Keep tool panes compact.
let HEADER_H: f32 = 44.0;         // Unified macOS titlebar height
let TAB_ROW_H: f32 = 36.0;        // Tab strip height
let TABBAR_H: f32 = 36.0;
let TAB_PILL_H: f32 = 28.0;       // Floating pill tab height
let PANE_HEADER_H: f32 = 34.0;    // Pane sub-header height (airy Codex rhythm)
let STATUS_BAR_H: f32 = 24.0;     // Bottom status bar height
let STATUSBAR_H: f32 = 24.0;
let SHELL_INSET: f32 = 6.0;
let PANE_GAP: f32 = 6.0;

// Shared control and panel corner radii
let RADIUS_XS: f32 = 5.0;
let RADIUS_SM: f32 = 7.0;
let RADIUS_MD: f32 = 9.0;
let RADIUS_LG: f32 = 12.0;
let RADIUS_XL: f32 = 16.0;
let R_SM: f32 = 5.0;
let R_MD: f32 = 6.0;
let R_LG: f32 = 9.0;
let R_XL: f32 = 11.0;
let R_2XL: f32 = 12.0;
let R_MODAL: f32 = 13.0;

// Typography scale
let FS_HERO: f32 = 23.0;
let FS_TITLE: f32 = 16.0;
let FS_BODY: f32 = 14.0;
let FS_SM: f32 = 12.0;
let FS_SMALL: f32 = 13.0;
let FS_MONO: f32 = 12.0;
let FS_XS: f32 = 11.0;
let FS_MICRO: f32 = 11.0;

fn rgba(r: u8, g: u8, b: u8, a: f32) -> kgpui::Rgba {
    kgpui::Rgba { ink: kgpui::Color { r, g, b }, alpha: a }
}

fn c_rgb(hex: i64) -> kgpui::Rgba { kgpui::rgb(hex) }
fn c_rgba(hex: i64, alpha: f32) -> kgpui::Rgba { kgpui::rgb(hex).with_alpha(alpha) }

fn lerp_u8(a: u8, b: u8, t: f32) -> u8 {
    let u = clamp(t, 0.0, 1.0);
    let af: f32 = a;
    let bf: f32 = b;
    round(af + (bf - af) * u) as! u8
}

fn lerp_rgba(a: kgpui::Rgba, b: kgpui::Rgba, t: f32) -> kgpui::Rgba {
    let u = clamp(t, 0.0, 1.0);
    kgpui::Rgba {
        ink: kgpui::Color {
            r: lerp_u8(a.ink.r, b.ink.r, u),
            g: lerp_u8(a.ink.g, b.ink.g, u),
            b: lerp_u8(a.ink.b, b.ink.b, u),
        },
        alpha: a.alpha + (b.alpha - a.alpha) * u,
    }
}

struct Theme {
    dark: bool,
    // Core surface hierarchy
    bg_shell: kgpui::Rgba,        // Left sidebar & status bar frame
    bg_app_canvas: kgpui::Rgba,   // Subtle chrome header / floating drawer chrome
    bg_sidebar_right: kgpui::Rgba,// Right sidebar panel surface
    bg_canvas: kgpui::Rgba,       // Primary workspace / chat canvas
    bg_background: kgpui::Rgba,   // Tab bar base / deep recessed input
    bg_surface: kgpui::Rgba,      // Elevated cards & settings panels
    bg_composer: kgpui::Rgba,     // Sculpted Codex composer card
    bg_elevated: kgpui::Rgba,     // Secondary controls / segmented tracks
    bg_hover: kgpui::Rgba,        // Smooth hover fill
    bg_active: kgpui::Rgba,       // Selected sidebar / worktree card
    bg_tab_active: kgpui::Rgba,   // Floating active pill tab
    bg_tab_unfocused: kgpui::Rgba,// Unfocused split active tab
    bg_search_pill: kgpui::Rgba,  // Sidebar search input capsule
    bg_host_pill: kgpui::Rgba,    // Host chip surface
    editor_surface: kgpui::Rgba,  // Code editor / diff / PTY surface
    diff_note_bg: kgpui::Rgba,    // Floating diff AI note card
    popover: kgpui::Rgba,         // Floating menus
    dialog_surface: kgpui::Rgba,  // Modal sheet surface
    user_bubble: kgpui::Rgba,     // User chat prompt bubble
    code_bg: kgpui::Rgba,         // Inline code / command block

    // Codex pill & tactile button fills
    pill_bg: kgpui::Rgba,
    pill_hover: kgpui::Rgba,
    pill_pressed: kgpui::Rgba,
    pill_border: kgpui::Rgba,
    kbd_bg: kgpui::Rgba,

    // Specular borders & hairlines
    border_subtle: kgpui::Rgba,
    strip_border: kgpui::Rgba,
    border: kgpui::Rgba,
    border_strong: kgpui::Rgba,
    section_divider: kgpui::Rgba,
    tab_divider: kgpui::Rgba,

    // Foregrounds & primary monochrome CTA
    ink_primary: kgpui::Rgba,
    ink_secondary: kgpui::Rgba,
    ink_muted: kgpui::Rgba,
    ink_faint: kgpui::Rgba,
    accent_bg: kgpui::Rgba,
    accent_hover: kgpui::Rgba,
    accent_pressed: kgpui::Rgba,
    accent_fg: kgpui::Rgba,
    focus_ring: kgpui::Rgba,
    scrim: kgpui::Rgba,

    // Codex interactive cobalt accent (focus, active indicators, switches)
    codex_accent: kgpui::Rgba,
    codex_accent_soft: kgpui::Rgba,
    codex_accent_border: kgpui::Rgba,

    // Semantic & Agent status colors
    working: kgpui::Rgba,
    working_bg: kgpui::Rgba,
    needs_you: kgpui::Rgba,
    needs_you_bg: kgpui::Rgba,
    ready: kgpui::Rgba,
    ready_bg: kgpui::Rgba,
    ai_accent: kgpui::Rgba,
    ai_accent_soft: kgpui::Rgba,
    danger: kgpui::Rgba,
    amber: kgpui::Rgba,
    amber_bg: kgpui::Rgba,
    amber_border: kgpui::Rgba,

    // Git & Diff tokens
    git_added: kgpui::Rgba,
    git_modified: kgpui::Rgba,
    git_deleted: kgpui::Rgba,
    git_untracked: kgpui::Rgba,
    diff_add_bg: kgpui::Rgba,
    diff_del_bg: kgpui::Rgba,
    diff_add_ink: kgpui::Rgba,
    diff_del_ink: kgpui::Rgba,

    // Provider brand accents
    claude_accent: kgpui::Rgba,
    codex_accent_brand: kgpui::Rgba,
    grok_accent: kgpui::Rgba,
    gemini_accent: kgpui::Rgba,
    opencode_accent: kgpui::Rgba,
}

fn dark_theme() -> Theme {
    Theme {
        dark: true,
        bg_shell: c_rgb(0x1c1c1c),
        bg_app_canvas: c_rgb(0x181818),
        bg_sidebar_right: c_rgb(0x1c1c1c),
        bg_canvas: c_rgb(0x181818),
        bg_background: c_rgb(0x181818),
        bg_surface: c_rgb(0x222222),
        bg_composer: c_rgb(0x1f1f1f),
        bg_elevated: c_rgb(0x2b2b2b),
        bg_hover: c_rgba(0xffffff, 0.066),
        bg_active: c_rgb(0x2f2f2f),
        bg_tab_active: c_rgb(0x303030),
        bg_tab_unfocused: c_rgb(0x292929),
        bg_search_pill: c_rgb(0x242424),
        bg_host_pill: c_rgb(0x202020),
        editor_surface: c_rgb(0x1d1d1d),
        diff_note_bg: c_rgb(0x242424),
        popover: c_rgb(0x252525),
        dialog_surface: c_rgb(0x222222),
        user_bubble: c_rgb(0x303030),
        code_bg: c_rgb(0x262626),

        pill_bg: c_rgb(0x313131),
        pill_hover: c_rgb(0x3b3b3b),
        pill_pressed: c_rgb(0x464646),
        pill_border: c_rgba(0xffffff, 0.045),
        kbd_bg: c_rgb(0x303030),

        border_subtle: c_rgba(0xffffff, 0.074),
        strip_border: c_rgba(0xffffff, 0.058),
        border: c_rgba(0xffffff, 0.12),
        border_strong: c_rgba(0xffffff, 0.21),
        section_divider: c_rgba(0xffffff, 0.088),
        tab_divider: c_rgba(0xffffff, 0.09),

        ink_primary: c_rgb(0xe8e8e8),
        ink_secondary: c_rgb(0xbdbdbd),
        ink_muted: c_rgb(0xa3a3a3),
        ink_faint: c_rgb(0x909090),
        accent_bg: c_rgb(0xf5f5f5),
        accent_hover: c_rgb(0xe2e2e2),
        accent_pressed: c_rgb(0xcfcfcf),
        accent_fg: c_rgb(0x181818),
        focus_ring: c_rgb(0x80aaf4),
        scrim: c_rgba(0x000000, 0.62),

        codex_accent: c_rgb(0x84b7ff),
        codex_accent_soft: c_rgb(0x223348),
        codex_accent_border: c_rgba(0x84b7ff, 0.4),

        working: c_rgb(0xf59e0b),
        working_bg: c_rgb(0x2c2314),
        needs_you: c_rgb(0xf97316),
        needs_you_bg: c_rgb(0x2d1f15),
        ready: c_rgb(0x22c55e),
        ready_bg: c_rgb(0x16291e),
        ai_accent: c_rgb(0xa78bfa),
        ai_accent_soft: c_rgb(0x231e33),
        danger: c_rgb(0xf87171),
        amber: c_rgb(0xe8a473),
        amber_bg: c_rgb(0x292316),
        amber_border: c_rgba(0xfbbf24, 0.28),

        git_added: c_rgb(0x71c68a),
        git_modified: c_rgb(0xfbbf24),
        git_deleted: c_rgb(0xf28b86),
        git_untracked: c_rgb(0x34d399),
        diff_add_bg: c_rgb(0x15271d),
        diff_del_bg: c_rgb(0x2a181d),
        diff_add_ink: c_rgb(0x86efac),
        diff_del_ink: c_rgb(0xfda4af),

        claude_accent: c_rgb(0xd97757),
        codex_accent_brand: c_rgb(0x34d399),
        grok_accent: c_rgb(0xe5e5ea),
        gemini_accent: c_rgb(0x60a5fa),
        opencode_accent: c_rgb(0xa78bfa),
    }
}

fn light_theme() -> Theme {
    Theme {
        dark: false,
        bg_shell: c_rgb(0xf6f6f5),
        bg_app_canvas: c_rgb(0xf6f6f5),
        bg_sidebar_right: c_rgb(0xf8f8f7),
        bg_canvas: c_rgb(0xfcfcfb),
        bg_background: c_rgb(0xf6f6f5),
        bg_surface: c_rgb(0xfafaf9),
        bg_composer: c_rgb(0xffffff),
        bg_elevated: c_rgb(0xf0f0f0),
        bg_hover: c_rgba(0x000000, 0.046),
        bg_active: c_rgb(0xe8e8e6),
        bg_tab_active: c_rgb(0xe6e6e4),
        bg_tab_unfocused: c_rgb(0xf5f5f5),
        bg_search_pill: c_rgb(0xeeeeee),
        bg_host_pill: c_rgb(0xf6f6f6),
        editor_surface: c_rgb(0xffffff),
        diff_note_bg: c_rgb(0xffffff),
        popover: c_rgb(0xffffff),
        dialog_surface: c_rgb(0xffffff),
        user_bubble: c_rgb(0xf1f1ef),
        code_bg: c_rgb(0xf7f7f7),

        pill_bg: c_rgb(0xefefed),
        pill_hover: c_rgb(0xe7e7e5),
        pill_pressed: c_rgb(0xe1e1e1),
        pill_border: c_rgba(0x000000, 0.035),
        kbd_bg: c_rgb(0xf0f0f0),

        border_subtle: c_rgba(0x000000, 0.075),
        strip_border: c_rgba(0x000000, 0.066),
        border: c_rgba(0x000000, 0.115),
        border_strong: c_rgba(0x000000, 0.195),
        section_divider: c_rgba(0x000000, 0.10),
        tab_divider: c_rgba(0x000000, 0.1),

        ink_primary: c_rgb(0x242424),
        ink_secondary: c_rgb(0x464646),
        ink_muted: c_rgb(0x6d6d6b),
        ink_faint: c_rgb(0x797979),
        accent_bg: c_rgb(0x181818),
        accent_hover: c_rgb(0x333333),
        accent_pressed: c_rgb(0x454545),
        accent_fg: c_rgb(0xffffff),
        focus_ring: c_rgb(0x2675da),
        scrim: c_rgba(0x0f172a, 0.34),

        codex_accent: c_rgb(0x2675da),
        codex_accent_soft: c_rgb(0xeaf3ff),
        codex_accent_border: c_rgba(0x2675da, 0.38),

        working: c_rgb(0xd97706),
        working_bg: c_rgb(0xfef3dc),
        needs_you: c_rgb(0xea580c),
        needs_you_bg: c_rgb(0xffeedf),
        ready: c_rgb(0x16a34a),
        ready_bg: c_rgb(0xe6f7ec),
        ai_accent: c_rgb(0x7c3aed),
        ai_accent_soft: c_rgb(0xf2ecfe),
        danger: c_rgb(0xdc2626),
        amber: c_rgb(0xa75326),
        amber_bg: c_rgb(0xfef6e6),
        amber_border: c_rgba(0xd97706, 0.26),

        git_added: c_rgb(0x197846),
        git_modified: c_rgb(0xb45309),
        git_deleted: c_rgb(0xbc413d),
        git_untracked: c_rgb(0x047857),
        diff_add_bg: c_rgb(0xeaf8ee),
        diff_del_bg: c_rgb(0xfdecef),
        diff_add_ink: c_rgb(0x166534),
        diff_del_ink: c_rgb(0x9f1239),

        claude_accent: c_rgb(0xc85a3b),
        codex_accent_brand: c_rgb(0x059669),
        grok_accent: c_rgb(0x18181b),
        gemini_accent: c_rgb(0x2563eb),
        opencode_accent: c_rgb(0x7c3aed),
    }
}

fn active_theme(dark: bool) -> Theme {
    if dark { dark_theme() } else { light_theme() }
}
