namespace kwrok;
import kgpui;
import kgpui.desktop;
import math;

// Crisp pure-K vector icons rasterized once via `kgpui::SvgPath` + `StrokeMask::fill_svg`
// into Metal GPU textures (`desktop::Images` asset cache) so drawing any icon at any tint
// costs a single textured quad with zero per-frame rasterization overhead.

let ICON_KWROK: i64 = 1;
let ICON_SIDEBAR_LEFT: i64 = 2;
let ICON_SIDEBAR_RIGHT: i64 = 3;
let ICON_SEARCH: i64 = 4;
let ICON_TASKS: i64 = 5;
let ICON_AUTOMATIONS: i64 = 6;
let ICON_BOT: i64 = 7;
let ICON_FOLDER: i64 = 8;
let ICON_BRANCH: i64 = 9;
let ICON_TERMINAL: i64 = 10;
let ICON_BROWSER: i64 = 11;
let ICON_CROSSHAIR: i64 = 12;
let ICON_DIFF: i64 = 13;
let ICON_FILES: i64 = 14;
let ICON_CHECKS: i64 = 15;
let ICON_PORTS: i64 = 16;
let ICON_PLUS: i64 = 17;
let ICON_CLOSE: i64 = 18;
let ICON_SEND: i64 = 19;
let ICON_STOP: i64 = 20;
let ICON_SHIELD: i64 = 21;
let ICON_MIC: i64 = 22;
let ICON_SETTINGS: i64 = 23;
let ICON_SPARKLES: i64 = 24;
let ICON_CLAUDE: i64 = 25;
let ICON_CODEX: i64 = 26;
let ICON_GROK: i64 = 27;
let ICON_GEMINI: i64 = 28;
let ICON_SPLIT_H: i64 = 29;
let ICON_SPLIT_V: i64 = 30;
let ICON_SUN: i64 = 31;
let ICON_MOON: i64 = 32;
let ICON_CHEVRON_DOWN: i64 = 33;
let ICON_CHEVRON_RIGHT: i64 = 34;
let ICON_REFRESH: i64 = 35;
let ICON_BACK: i64 = 36;
let ICON_FORWARD: i64 = 37;
let ICON_HOST: i64 = 38;
let ICON_MOBILE: i64 = 39;
let ICON_PR: i64 = 40;
let ICON_TRASH: i64 = 41;
let ICON_EDIT: i64 = 42;
let ICON_HELP: i64 = 43;
let ICON_CHECK: i64 = 44;
let ICON_SLIDERS: i64 = 45;
let ICON_FOLDER_PLUS: i64 = 46;
let ICON_KANBAN: i64 = 47;
let ICON_FLOATING_PANEL: i64 = 48;
let ICON_MORE_H: i64 = 49;
let ICON_PAPER_PLANE: i64 = 50;
let ICON_CALENDAR_CLOCK: i64 = 51;
let ICON_ARROW_LEFT: i64 = 52;
let ICON_ARROW_RIGHT: i64 = 53;
let ICON_MSG_SQUARE: i64 = 54;
let ICON_PIN: i64 = 55;
let ICON_COPY: i64 = 56;
let ICON_EXPAND: i64 = 57;
let ICON_COLLAPSE: i64 = 58;
let ICON_COMMAND: i64 = 59;
let ICON_NEW_CHAT:i64=60;
let ICON_AGENT_TASK:i64=61;
let ICON_CUSTOMIZE:i64=62;
let ICON_LAPTOP:i64=63;
let ICON_WAVE:i64=65;
let ICON_MIC_OFF:i64=66;
let ICON_HANGUP:i64=67;
let ICON_PAPERCLIP:i64=68;
let ICON_ZOOM_IN:i64=69;
let ICON_ZOOM_OUT:i64=70;
let ICON_EXPAND_FILE:i64=71;
let ICON_PLAN:i64=72;
let ICON_COUNT: i64 = 73;

// Semantic icon aliases used across UI panels
let ICON_AUTOMATION: i64 = 6;
let ICON_FILE: i64 = 14;
let ICON_PORT: i64 = 16;
let ICON_SERVER: i64 = 38;
let ICON_GLOBE: i64 = 11;
let ICON_CHAT: i64 = 7;
let ICON_PLAY: i64 = 64;
let ICON_NOTE: i64 = 42;
let ICON_EXTERNAL: i64 = 37;
let ICON_BELL: i64 = 43;
let ICON_TRIPLE: i64 = 29;

// Asset keys start high to avoid colliding with element IDs or decoration keys.
let ICON_KEY_BASE: i64 = 800000;

fn icon_svg_path(id: i64) -> const u8[:] {
    // Normalized 24-point paths. Toolbar strokes use round joins and caps.
    match id {
        68 => "M20.5 10.5L11 20Q6.8 24 3 20Q-0.5 16.5 3.5 12.5L13.5 2.5C17 -1 23 4 19.5 8L9.5 18Q7.8 19.7 6 18Q4.5 16.5 6.3 14.7L15.5 5.5",
        69 => "M18 10.5A7.5 7.5 0 1 1 3 10.5A7.5 7.5 0 1 1 18 10.5M16 16L21 21M7.5 10.5H13.5M10.5 7.5V13.5",
        70 => "M18 10.5A7.5 7.5 0 1 1 3 10.5A7.5 7.5 0 1 1 18 10.5M16 16L21 21M7.5 10.5H13.5",
        72 => "M4 6L5.5 7.5L8.5 4.5M12 6H21M4 12L5.5 13.5L8.5 10.5M12 12H21M4 18L5.5 19.5L8.5 16.5M12 18H21",
        71 => "M4 9V4H9M15 4H20V9M20 15V20H15M9 20H4V15",
        65 => "M3.5 9V15M7.75 4.5V19.5M12 7V17M16.25 3V21M20.5 9V15",
        66 => "M3 3L21 21M9 5Q10 0.5 14 2.5Q15 3 15 5V10M9 9V11C9 14 12 15 14 13M5 10V11A7 7 0 0 0 17 16M19 10V11L18.8 13M12 18V22M9 22H15",
        67 => "M2.6 15.8Q1 14 2.4 11.6C6 6.2 18 6.2 21.6 11.6Q23 14 21.4 15.8L17.7 15Q16.5 14.7 16.5 13V11.9Q12 10.5 7.5 11.9V13Q7.5 14.7 6.3 15Z",
        64 => "M6 4Q6 2.8 7.2 3.5L20 11.3Q21 12 20 12.7L7.2 20.5Q6 21.2 6 20Z",
        60 => "M2 4H22L12 21V10Z",
        61 => "M12 3V8M6 8H18Q21 8 21 11V18Q21 21 18 21H6Q3 21 3 18V11Q3 8 6 8ZM9 13V16M15 13V16",
        62 => "M3 10Q3 8 5 8H8Q10 8 10 10V21H5Q3 21 3 19ZM3 14.5H15Q17 14.5 17 16.5V19Q17 21 15 21H10M15 4Q15 2 17 2H20Q22 2 22 4V7Q22 9 20 9H17Q15 9 15 7Z",
        63 => "M4 16V6Q4 4 6 4H18Q20 4 20 6V16M4 16H20L22 20H2Z",
        1 => "M4 3h4v7.5L15.2 3H20l-7.8 8.3L20.5 21h-4.8l-6.4-7.2L8 15.2V21H4V3z",
        2 => "M4 4H20Q21.5 4 21.5 5.5V18.5Q21.5 20 20 20H4Q2.5 20 2.5 18.5V5.5Q2.5 4 4 4ZM9 4V20",
        3 => "M6 3.5H18A3.5 3.5 0 0 1 21.5 7V17A3.5 3.5 0 0 1 18 20.5H6A3.5 3.5 0 0 1 2.5 17V7A3.5 3.5 0 0 1 6 3.5ZM15 4V20",
        4 => "M10.5 3.2a7.3 7.3 0 1 0 0 14.6 7.3 7.3 0 0 0 0-14.6ZM16 16L21 21",
        5 => "M5 3h14a3 3 0 0 1 3 3v12a3 3 0 0 1-3 3H5a3 3 0 0 1-3-3V6a3 3 0 0 1 3-3zM5 4.8A1.2 1.2 0 0 0 3.8 6v12A1.2 1.2 0 0 0 5 19.2h14a1.2 1.2 0 0 0 1.2-1.2V6A1.2 1.2 0 0 0 19 4.8zM6 8h2v2H6zM10 8h8v1.8h-8zM6 14h2v2H6zM10 14h6v1.8h-6z",
        6 => "M14 1L2 14H10L9 23L22 9H14ZM11.7 6.4L6.2 12.2H12L11.4 17.8L17.8 10.8H12Z",
        7 => "M9 3h6v2h3a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2h3V3zm-1 7a1.5 1.5 0 1 0 0 3 1.5 1.5 0 0 0 0-3zm8 0a1.5 1.5 0 1 0 0 3 1.5 1.5 0 0 0 0-3zm-7 5h6v1.5H9V15z",
        8 => "M2 6a3 3 0 0 1 3-3h4.8l2.5 2.5H19a3 3 0 0 1 3 3V18a3 3 0 0 1-3 3H5a3 3 0 0 1-3-3zM3.8 6v1.5h16a1.2 1.2 0 0 0-.8-.3h-7.5L9 4.8H5A1.2 1.2 0 0 0 3.8 6zM3.8 9.2V18A1.2 1.2 0 0 0 5 19.2H19A1.2 1.2 0 0 0 20.2 18V9.2z",
        9 => "M6.5 3a2.5 2.5 0 1 0 0 5 2.5 2.5 0 1 0 0-5ZM6.5 16a2.5 2.5 0 1 0 0 5 2.5 2.5 0 1 0 0-5ZM17.5 3a2.5 2.5 0 1 0 0 5 2.5 2.5 0 1 0 0-5ZM6.5 8V16M17.5 8C17.5 15 6.5 9 6.5 16",
        10 => "M6 3.5H18A3.5 3.5 0 0 1 21.5 7V17A3.5 3.5 0 0 1 18 20.5H6A3.5 3.5 0 0 1 2.5 17V7A3.5 3.5 0 0 1 6 3.5ZM7 9L10 12L7 15M13 15H17",
        11 => "M12 1.5a10.5 10.5 0 1 0 0 21 10.5 10.5 0 0 0 0-21zM3.4 11.1C3.7 8 5.6 5.5 8.4 4.1C7.4 6 7 8.4 6.9 11.1zM8.7 11.1C8.9 6.6 10.5 3.3 12 3.3S15.1 6.6 15.3 11.1zM17.1 11.1C17 8.4 16.6 6 15.6 4.1C18.4 5.5 20.3 8 20.6 11.1zM3.4 12.9H6.9C7 15.6 7.4 18 8.4 19.9C5.6 18.5 3.7 16 3.4 12.9zM8.7 12.9H15.3C15.1 17.4 13.5 20.7 12 20.7S8.9 17.4 8.7 12.9zM17.1 12.9H20.6C20.3 16 18.4 18.5 15.6 19.9C16.6 18 17 15.6 17.1 12.9z",
        12 => "M11 2h2v3.1A7 7 0 0 1 18.9 11H22v2h-3.1A7 7 0 0 1 13 18.9V22h-2v-3.1A7 7 0 0 1 5.1 13H2v-2h3.1A7 7 0 0 1 11 5.1V2zm1 5a5 5 0 1 0 0 10 5 5 0 0 0 0-10zm0 3a2 2 0 1 1 0 4 2 2 0 0 1 0-4z",
        13 => "M7 2.5H14L20 8.5V19A2.5 2.5 0 0 1 17.5 21.5H7A2.5 2.5 0 0 1 4.5 19V5A2.5 2.5 0 0 1 7 2.5ZM14 3V8.5H19M8.5 11.5H12.5M10.5 9.5V13.5M8.5 17H15.5",
        14 => "M7 2.5H14L20 8.5V19A2.5 2.5 0 0 1 17.5 21.5H7A2.5 2.5 0 0 1 4.5 19V5A2.5 2.5 0 0 1 7 2.5ZM14 3V8.5H19",
        15 => "M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20zm-1.4 13.8L6.8 12l1.4-1.4 2.4 2.4 5.2-5.2L17.2 9.2l-6.6 6.6z",
        16 => "M12 3a9 9 0 0 1 9 9h-2a7 7 0 1 0-14 0H3a9 9 0 0 1 9-9zm0 4a5 5 0 0 1 5 5h-2a3 3 0 1 0-6 0H7a5 5 0 0 1 5-5zm0 4a2 2 0 1 1 0 4 2 2 0 0 1 0-4z",
        17 => "M4 12H20M12 4V20",
        18 => "M6.5 6.5L17.5 17.5M6.5 17.5L17.5 6.5",
        19 => "M5.5 11L12 4.5L18.5 11M12 5V20",
        20 => "M6 6h12v12H6V6z",
        21 => "M12 2l8 3v6c0 5.2-3.4 9.7-8 11-4.6-1.3-8-5.8-8-11V5l8-3zm0 2.2L6 6.4V11c0 4.1 2.6 7.7 6 8.9 3.4-1.2 6-4.8 6-8.9V6.4l-6-2.2zM11 8h2v5h-2V8zm0 6h2v2h-2v-2z",
        22 => "M12 3a3 3 0 0 1 3 3v6a3 3 0 0 1-6 0V6a3 3 0 0 1 3-3zm-7 9h2a5 5 0 0 0 10 0h2a7 7 0 0 1-6 6.9V21h-2v-2.1A7 7 0 0 1 5 12z",
        23 => "M9.6 4L10.4 2H13.6L14.4 4L16 4.7L18.2 3.9L20.5 6.3L19.7 8.5L20.3 10L22 10.7V13.5L20 14.4L19.5 16L20.2 18.1L18 20.3L15.9 19.5L14.4 20.1L13.5 22H10.5L9.6 20.1L8.1 19.5L6 20.3L3.8 18.1L4.5 16L4 14.4L2 13.5V10.5L4 9.6L4.5 8L3.8 5.9L6 3.7L8.1 4.5ZM12 8.5a3.5 3.5 0 1 0 0 7 3.5 3.5 0 0 0 0-7Z",
        24 => "M12 2l2.2 6.8L21 11l-6.8 2.2L12 20l-2.2-6.8L3 11l6.8-2.2L12 2z",
        25 => "M11 2h2v7.2l5.1-5.1 1.4 1.4-5.1 5.1H22v2h-7.2l5.1 5.1-1.4 1.4-5.1-5.1V22h-2v-7.2l-5.1 5.1-1.4-1.4 5.1-5.1H2v-2h7.2L4.1 5.5l1.4-1.4 5.1 5.1V2z",
        26 => "M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20zm0 3a7 7 0 1 1 0 14 7 7 0 0 1 0-14zm0 3a4 4 0 1 0 0 8 4 4 0 0 0 0-8z",
        27 => "M4 18L16.5 5.5 18.5 7.5 6 20H4v-2zm6.5-12H20v2h-7.5l-2-2zM4 11h8.5l-2 2H4v-2z",
        28 => "M12 2c1.2 5.4 4.6 8.8 10 10-5.4 1.2-8.8 4.6-10 10-1.2-5.4-4.6-8.8-10-10 5.4-1.2 8.8-4.6 10-10z",
        29 => "M6 3.5H18A3.5 3.5 0 0 1 21.5 7V17A3.5 3.5 0 0 1 18 20.5H6A3.5 3.5 0 0 1 2.5 17V7A3.5 3.5 0 0 1 6 3.5ZM12 4V20",
        30 => "M6 3.5H18A3.5 3.5 0 0 1 21.5 7V17A3.5 3.5 0 0 1 18 20.5H6A3.5 3.5 0 0 1 2.5 17V7A3.5 3.5 0 0 1 6 3.5ZM3 12H21",
        31 => "M12 7a5 5 0 1 0 0 10 5 5 0 0 0 0-10zm-1-5h2v3h-2V2zm0 17h2v3h-2v-3zM2 11h3v2H2v-2zm17 0h3v2h-3v-2z",
        32 => "M14.5 3.2A8.8 8.8 0 1 0 20.8 15 7.2 7.2 0 0 1 14.5 3.2z",
        33 => "M6 9L12 15L18 9",
        34 => "M9 6L15 12L9 18",
        35 => "M12 4a8 8 0 0 1 6.9 4H15v2h7V3h-2v3.3A10 10 0 1 0 21.8 14h-2A8 8 0 1 1 12 4z",
        36 => "M15 5l-7 7 7 7 1.4-1.4L10.8 12l5.6-5.6L15 5z",
        37 => "M9 5l7 7-7 7-1.4-1.4L13.2 12 7.6 6.4 9 5z",
        38 => "M4 3h16a3 3 0 0 1 3 3v9a3 3 0 0 1-3 3h-7v2h4v1.7H7V20h4v-2H4a3 3 0 0 1-3-3V6a3 3 0 0 1 3-3zM4 4.8A1.2 1.2 0 0 0 2.8 6v9A1.2 1.2 0 0 0 4 16.2h16a1.2 1.2 0 0 0 1.2-1.2V6A1.2 1.2 0 0 0 20 4.8z",
        39 => "M7 2h10a2 2 0 0 1 2 2v16a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2zm0 2v14h10V4H7zm4 15.5h2v1h-2v-1z",
        40 => "M6 3a2.5 2.5 0 1 0 1 4.8v8.4a2.5 2.5 0 1 0 2 0V7.8A2.5 2.5 0 0 0 6 3zm12 13.2V9a3 3 0 0 0-3-3h-2V4l-3 3 3 3V8h2a1 1 0 0 1 1 1v7.2a2.5 2.5 0 1 0 2 0z",
        41 => "M6 7h12v13a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2V7zm3-4h6l1 2h4v2H4V5h4l1-2z",
        42 => "M4 17.2V20h2.8l9.9-9.9-2.8-2.8L4 17.2zm15.7-8.5a1 1 0 0 0 0-1.4l-2-2a1 1 0 0 0-1.4 0l-1.5 1.5 2.8 2.8 2.1-1.9z",
        43 => "M12 1.5a10.5 10.5 0 1 0 0 21 10.5 10.5 0 0 0 0-21zM12 3.3a8.7 8.7 0 1 0 0 17.4 8.7 8.7 0 0 0 0-17.4zM8.3 9.4C8.4 5 15.8 4.7 15.8 9.1C15.8 11.9 13 12 13 13.9V14.4H11V13.7C11 11.1 13.8 11.1 13.8 9.2C13.8 7 10.3 7.3 10.2 9.6zM12 15.7a1.2 1.2 0 1 0 0 2.4 1.2 1.2 0 0 0 0-2.4z",
        44 => "M4 12L9.4 17.4L20 6.8",
        45 => "M4 6h16v2H4V6zm3 5h10v2H7v-2zm3 5h4v2h-4v-2z",
        46 => "M12 19H5Q3 19 3 17V6Q3 4 5 4H10L12 7H19Q21 7 21 9V11M14 17H21M17.5 13.5V20.5",
        47 => "M5 4h2.5v14H5V4zm5.75 0h2.5v9.5h-2.5V4zm5.75 0H19v16h-2.5V4z",
        48 => "M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5zm2 2v3h14V7H5zm0 5v7h5v-7H5zm7 0v7h7v-7h-7z",
        49 => "M6 10.5a1.5 1.5 0 1 0 0 3 1.5 1.5 0 0 0 0-3zm6 0a1.5 1.5 0 1 0 0 3 1.5 1.5 0 0 0 0-3zm6 0a1.5 1.5 0 1 0 0 3 1.5 1.5 0 0 0 0-3z",
        50 => "M2.5 10.8L21 3l-6.4 18.5-3.4-6.9-8.7-3.8zm5 .2l4.8 2.1 2 4.1 3.7-10.7L7.5 11z",
        51 => "M7 2h2v2h6V2h2v2h2a2 2 0 0 1 2 2v4h-2V8H5v11h5v2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2V2zm9 10a5 5 0 1 0 0 10 5 5 0 0 0 0-10zm0 2a3 3 0 1 1 0 6 3 3 0 0 1 0-6zm-.7 1v2.3l1.7 1 .8-1.2-1-.6V15h-1.5z",
        52 => "M20 12H4M11 5L4 12L11 19",
        53 => "M4 12H20M13 5L20 12L13 19",
        55 => "M14 2l8 8-1.5 1.5-1.4-1.4-5.3 5.3.7 3-1.3 1.3-4.1-4.1-5.7 5.7-1.4-1.4 5.7-5.7-4.1-4.1 1.3-1.3 3 .7 5.3-5.3-1.4-1.4L14 2z",
        57 => "M3 3h7v2H5v5H3zM14 3h7v7h-2V5h-5zM3 14h2v5h5v2H3zM19 14h2v7h-7v-2h5z",
        59 => "M9.8 8h4.4V6a3.8 3.8 0 1 1 3.8 3.8h-2v4.4h2a3.8 3.8 0 1 1-3.8 3.8v-2H9.8v2A3.8 3.8 0 1 1 6 14.2h2V9.8H6A3.8 3.8 0 1 1 9.8 6zM8 8V6a2 2 0 1 0-2 2zM16 8h2a2 2 0 1 0-2-2zM8 16H6a2 2 0 1 0 2 2zM16 16v2a2 2 0 1 0 2-2zM9.8 9.8v4.4h4.4V9.8z",
        58 => "M8 3h2v7H3V8h5zM14 3h2v5h5v2h-7zM3 14h7v7H8v-5H3zM14 14h7v2h-5v5h-2z",
        56 => "M8 8h13v13H8V8zm2 2v9h9v-9h-9zM3 3h13v3h-2V5H5v9h1v2H3V3z",
        54 => "M6 3h12a4 4 0 0 1 4 4v8a4 4 0 0 1-4 4H9l-6 3v-4.3A4 4 0 0 1 2 15V7A4 4 0 0 1 6 3zM6 4.8A2.2 2.2 0 0 0 3.8 7v8a2.2 2.2 0 0 0 1 1.8v2.3l3.7-1.9H18A2.2 2.2 0 0 0 20.2 15V7A2.2 2.2 0 0 0 18 4.8z",
        _ => "M12 6a6 6 0 1 0 0 12 6 6 0 0 0 0-12z",
    }
}

fn icon_stroke(id:i64) -> f32 {
    if id>=ICON_NEW_CHAT && id<ICON_COUNT { return 1.75; }
    if id==ICON_SEND { return 2.3; }
    if id==ICON_CLOSE || id==ICON_CHECK || id==ICON_CHEVRON_DOWN || id==ICON_CHEVRON_RIGHT { return 2; }
    for n in [ICON_SIDEBAR_LEFT,ICON_SIDEBAR_RIGHT,ICON_SEARCH,ICON_BRANCH,ICON_TERMINAL,ICON_DIFF,ICON_FILE,
              ICON_FOLDER_PLUS,ICON_PLUS,ICON_SETTINGS,ICON_SPLIT_H,ICON_SPLIT_V,ICON_ARROW_LEFT,ICON_ARROW_RIGHT] {
        if n==id { return 1.8; }
    }
    0
}

fn upload_icon_atlas(images: desktop::Images&) -> bool {
    let side: i64 = 48;
    let scale: f32 = side / 24.0;
    var path = kgpui::SvgPath { .. };
    var mask = kgpui::StrokeMask { .. };
    for id in 1..ICON_COUNT {
        let d = icon_svg_path(id);
        if !path.svg_path(d, scale) { continue; }
        if !mask.reset(side, side) { continue; }
        let stroke=icon_stroke(id);
        if stroke>0 {
            if !mask.stroke_svg(path,stroke*scale) { continue; }
        } else if !mask.fill_svg(path, kgpui::FillRule.EvenOdd) { continue; }
        mask.tint(kgpui::gray(255));
        let asset = kgpui::Asset { key: ICON_KEY_BASE + id, version: 1, width: side, height: side };
        let _ = images.upload_asset(asset, mask.rgba);
    }
    true
}

fn paint_icon(scene: kgpui::Scene&, mask: kgpui::Rect, rect: kgpui::Rect, icon_id: i64, tint: kgpui::Rgba) {
    if icon_id <= 0 || icon_id >= ICON_COUNT { return; }
    let prev = scene.commands.len;
    scene.draw(mask, rect, tint.ink, kgpui::Paint.Asset { key: ICON_KEY_BASE + icon_id, version: 1 });
    if scene.commands.len > prev {
        scene.commands[prev].opacity = tint.alpha;
    }
}
