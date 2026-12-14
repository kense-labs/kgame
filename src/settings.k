namespace kwrok;
import kgpui;
import std;

// Sidebar destinations, search results and reveal anchors share the same IDs.
// Following a link must never toggle a preference, choose a default or send a test.
let SET_APPEARANCE:i64 = 95000000;
let SET_EDITOR:i64     = 95000100;
let SET_KEYS:i64       = 95000200;
let SET_CHAT:i64       = 95000300;
let SET_MODELS:i64     = 95000400;
let SET_SOURCE:i64     = 95000500;
let SET_TERMINAL:i64   = 95000600;
let SET_STORE:i64      = 95000700;
let SET_COMPANION:i64  = 95000800;
let SET_CATEGORIES:i64 = 95000900;
let SET_DISCARD:i64    = 95000901;
let TASK_RUNS:i64      = 95000902;
let TASK_REFRESH:i64   = 95000903;
let SET_PROJECT:i64    = 95001000; // + stable project ID
let SET_LIMIT:i64      = 96000000;

struct SettingsPage {
    id:i64, section:SettingsSection, group:i64, icon:i64,
    cn:const u8[:], en:const u8[:], ax:const u8[:], aliases:const u8[:],
}
let settings_pages = [
    SettingsPage { SET_APPEARANCE, SettingsSection.Appearance, 0, ICON_SUN, "外观", "Appearance", "Settings: Appearance", "general 通用 界面" },
    SettingsPage { SET_EDITOR, SettingsSection.Appearance, 0, ICON_EDIT, "编辑器", "Editor", "Settings: Editor", "files file editing 文件编辑" },
    SettingsPage { SET_KEYS, SettingsSection.Shortcuts, 0, ICON_COMMAND, "快捷键", "Keyboard Shortcuts", "Settings: Keybindings", "keymap keybindings 键盘 快捷方式" },
    SettingsPage { SET_CHAT, SettingsSection.Chat, 1, ICON_MSG_SQUARE, "聊天", "Chat", "Settings: Chat", "conversation 对话 会话" },
    SettingsPage { SET_MODELS, SettingsSection.Providers, 1, ICON_SPARKLES, "模型", "Models", "Settings: AI Providers", "ai providers 模型服务 服务商 引擎" },
    SettingsPage { SET_SOURCE, SettingsSection.Appearance, 1, ICON_BRANCH, "源代码管理", "Source Control", "Settings: Source Control", "git diff review 版本控制 差异审查" },
    SettingsPage { SET_TERMINAL, SettingsSection.Terminal, 1, ICON_TERMINAL, "终端", "Terminal", "Settings: Terminal", "zsh pty shell 命令行" },
    SettingsPage { SET_STORE, SettingsSection.Worktrees, 2, ICON_HOST, "Kar 存储", "Kar Store", "Settings: Kar Store", "history 对话存储 持久化 会话 历史记录" },
    SettingsPage { SET_COMPANION, SettingsSection.Mobile, 2, ICON_MOBILE, "本机状态服务", "Companion Status", "Settings: Mobile", "mobile local server 移动伴侣 本地服务" },
];

fn settings_group(zh:bool, group:i64) -> const u8[:] {
    if group==0 { return tr(zh,"应用","App"); }
    if group==1 { return tr(zh,"智能体与工具","Agents and tools"); }
    if group==2 { return tr(zh,"更多","More"); }
    tr(zh,"项目","Projects")
}

struct SettingRow {
    id:i64, action:i64, ax:const u8[:],
    cn:const u8[:], en:const u8[:], cn_hint:const u8[:], en_hint:const u8[:], aliases:const u8[:],
}

// Only controls with real Kwork state and a corresponding action belong here.
let settings_rows = [
    SettingRow { SET_APPEARANCE+1, ACT_TOGGLE_THEME, "Dark Theme", "深色模式", "Dark Mode",
        "在浅色和深色主题之间切换。", "Switch between light and dark themes.", "theme dark mode light mode 主题 浅色 黑暗模式" },
    SettingRow { SET_APPEARANCE+2, ACT_TOGGLE_LANG, "Chinese UI", "语言", "Language",
        "菜单和消息使用简体中文。关闭后使用英文。", "Use Simplified Chinese for menus and messages instead of English.", "locale chinese interface 中文界面 语言 英文" },
    SettingRow { SET_APPEARANCE+3, ACT_TOGGLE_REDUCED_MOTION, "Reduced Motion", "减少动态效果", "Reduce Motion",
        "减少界面动画和过渡效果。", "Minimize interface animations.", "reduced motion animation accessibility 减少动效 无障碍" },
    SettingRow { SET_APPEARANCE+4, ACT_TOGGLE_STATUS_BAR, "Show Bottom Status Bar", "显示状态栏", "Show Status Bar",
        "在窗口底部显示模型、终端和 Git 状态。", "Show model, terminal and Git status at the bottom of the window.", "statusbar footer 底栏" },
    SettingRow { SET_EDITOR+1, ACT_AUTO_SAVE, "Autosave", "自动保存", "Auto Save",
        "停止输入后自动保存已修改的文件。", "Save edited files after a pause in typing.", "autosave automatic save 自动存盘" },
    SettingRow { SET_EDITOR+2, ACT_FINAL_NEWLINE, "Insert final newline", "插入末尾换行符", "Insert Final Newline",
        "保存时在文件末尾补上换行符。", "End saved files with a newline.", "trailing newline eol line break 补齐末尾换行 行尾" },
    SettingRow { SET_SOURCE+1, REVIEW_WRAP, "Diff word wrap", "差异视图自动换行", "Word Wrap",
        "在差异视图中折行显示长代码行。", "Wrap long lines in diffs.", "diff soft wrap 自动折行" },
    SettingRow { SET_SOURCE+2, ACT_DIFF_TOGGLE_MODE, "Side by side", "并排比较", "Side by Side",
        "在可用宽度内并排查看修改前后的代码。", "Compare old and new code side by side when space allows.", "split diff unified 左右 对比" },
    SettingRow { SET_SOURCE+3, REVIEW_LINES_OPTION, "Line numbers", "显示行号", "Line Numbers",
        "在差异视图中显示源文件行号。", "Show source line numbers in diffs.", "gutter" },
    SettingRow { SET_SOURCE+4, REVIEW_SPACES, "Show whitespace", "显示空白字符", "Show Whitespace",
        "在差异视图中标记空格和制表符。", "Reveal spaces and tabs in diffs.", "invisibles 空白符" },
    SettingRow { SET_SOURCE+5, REVIEW_COLLAPSE, "Collapse context", "折叠未更改的行", "Collapse Context",
        "收起变更周围未修改的代码。", "Collapse unchanged lines around edits.", "fold unchanged 上下文" },
    SettingRow { SET_SOURCE+6, REVIEW_TREE, "Show diff file tree", "显示变更文件树", "Show File Tree",
        "查看全部变更时显示文件导航。", "Show file navigation when reviewing all changes.", "changes tree 文件列表" },
    SettingRow { SET_CHAT+1, ACT_MOD_SUBMIT, "Use Command Enter to submit", "使用 ⌘ + Enter 发送", "Submit with ⌘ + Enter",
        "按 Enter 发送，按 Shift Enter 换行。", "Enter submits chat. Shift Enter inserts a newline.", "command cmd enter return send submit 回车 提交 发送 消息 换行" },
    SettingRow { SET_CHAT+2, ACT_VOICE_PICKER, "Choose installed voice", "智能体音色", "Agent Voice",
        "选择这台 Mac 上安装的音色。", "Choose a voice installed on this Mac.", "voice picker dictation speech 语音与听写 朗读 声音" },
    SettingRow { SET_CHAT+3, ACT_VOICE_SPEED, "Speech rate", "语速", "Voice Speed",
        "", "", "speech rate dictation 语音速度 朗读速度 听写" },
    SettingRow { SET_CHAT+4, ACT_VOICE_LANG, "Voice language", "语音语言", "Voice Language",
        "自动模式会跟随界面语言。", "Auto follows your interface language.", "speech language dictation 自动 中文 英语 听写" },
];

fn setting_enabled(app:AppState&, action:i64) -> bool {
    if action==ACT_TOGGLE_THEME { return app.dark_mode; }
    if action==ACT_TOGGLE_LANG { return app.zh_locale; }
    if action==ACT_TOGGLE_REDUCED_MOTION { return app.reduced_motion; }
    if action==ACT_TOGGLE_STATUS_BAR { return app.show_status_bar; }
    if action==ACT_AUTO_SAVE { return app.auto_save; }
    if action==ACT_FINAL_NEWLINE { return app.final_newline; }
    if action==REVIEW_WRAP { return app.review.wrap; }
    if action==ACT_DIFF_TOGGLE_MODE { return app.diff_side_by_side; }
    if action==REVIEW_LINES_OPTION { return app.review.numbers; }
    if action==REVIEW_SPACES { return app.review.spaces; }
    if action==REVIEW_COLLAPSE { return app.review.collapse; }
    if action==REVIEW_TREE { return app.review.tree; }
    action==ACT_MOD_SUBMIT && app.submit_with_mod
}

fn setting_description(row:SettingRow, zh:bool, mod_submit:bool) -> const u8[:] {
    if row.action==ACT_MOD_SUBMIT && mod_submit {
        return tr(zh,"按 ⌘ Enter 发送，按 Enter 换行。","⌘ Enter submits chat. Enter inserts a newline.");
    }
    tr(zh,row.cn_hint,row.en_hint)
}

struct SettingsKey { key:const u8[:], cn:const u8[:], en:const u8[:] }
let settings_keys = [
    SettingsKey { "⌘,", "打开设置", "Open Settings" },
    SettingsKey { "⌘K", "命令面板 / 搜索设置", "Command Palette / Search Settings" },
    SettingsKey { "⌘O", "打开文件夹", "Open Folder" },
    SettingsKey { "⌘N", "新建工作树", "New Worktree" },
    SettingsKey { "⌘J", "跳转到工作区或标签页", "Jump to Workspace or Tab" },
    SettingsKey { "⌘P", "快速打开文件", "Quick Open File" },
    SettingsKey { "⌘B", "切换左侧栏", "Toggle Left Sidebar" },
    SettingsKey { "⇧⌘B", "切换右侧栏", "Toggle Right Sidebar" },
    SettingsKey { "⌘T", "新建终端或网页标签", "New Terminal or Browser Tab" },
    SettingsKey { "⌥⌘T", "新建对话", "New Chat" },
    SettingsKey { "⌘W", "关闭当前标签", "Close Tab" },
    SettingsKey { "⇧⌘[ / ⇧⌘]", "上一个 / 下一个标签", "Previous / Next Tab" },
    SettingsKey { "⌥⌘[ / ⌥⌘]", "上一个 / 下一个同类标签", "Previous / Next Tab of Same Kind" },
    SettingsKey { "Ctrl+Tab", "最近使用的标签", "Recently Used Tab" },
    SettingsKey { "⌘1 / ⌘2 / ⌘3 / ⌘4", "单栏 / 左右 / 上下 / 三栏分屏", "Single / Horizontal / Vertical / Triple Split" },
    SettingsKey { "⌘5", "恢复自定义分屏", "Restore Custom Layout" },
    SettingsKey { "⌥⌘W", "关闭工作树内的文件标签", "Close All File Tabs in Worktree" },
    SettingsKey { "/", "在空面板搜索智能体或文件", "Find an Agent or File in an Empty Pane" },
    SettingsKey { "⌘S", "保存文件", "Save File" },
    SettingsKey { "⌘F / ⌥⌘F", "在文件内查找 / 替换", "Find / Replace in File" },
    SettingsKey { "⌘G / ⇧⌘G", "下一个 / 上一个匹配结果", "Next / Previous Match" },
    SettingsKey { "F7 / ⇧F7", "下一处 / 上一处变更", "Next / Previous Change" },
    SettingsKey { "⌥⌘B", "在右侧打开浏览器", "Open Browser on Right" },
    SettingsKey { "⌘L", "选中网页地址", "Focus Address Bar" },
    SettingsKey { "⌘R / ⇧⌘R", "刷新 / 强制刷新网页", "Reload / Hard Reload" },
    SettingsKey { "⇧⌘T", "重新打开关闭的网页", "Reopen Closed Browser Tab" },
    SettingsKey { "⌘D / ⇧⌘D", "终端向右 / 向下分屏", "Split Terminal Right / Down" },
    SettingsKey { "⌥⌘A / ⌥⌘J", "切换悬浮终端", "Toggle Floating Terminal" },
    SettingsKey { "⇧Tab", "切换规划模式", "Toggle Plan Mode" },
    SettingsKey { "⇧⌘Space", "开始或停止听写", "Toggle Dictation" },
    SettingsKey { "Control+M", "按住讲话", "Hold to Dictate" },
    SettingsKey { "⇧↵", "插入换行", "Insert a Line Break" },
    SettingsKey { "⌘↵", "发送聊天消息", "Send Chat Message" },
    SettingsKey { "⌘/", "打开或收起模型菜单", "Toggle Model Menu" },
];

fn settings_key(k:SettingsKey, mod_submit:bool) -> const u8[:] {
    if k.key=="⌘↵" && !mod_submit { return "↵"; }
    k.key
}

// These are transient view coordinates only. Persistent preferences and the
// true active section remain on AppState, including entry from native menus.
struct SettingsLocation {
    target:i64=0, reveal:bool=false, menu:bool=false, displayed:i64=0,
    editing_backend:i64= -1,
}
var settings_location = SettingsLocation {..};

fn settings_target_page(target:i64) -> i64 {
    if target>=SET_PROJECT && target<SET_LIMIT { return SET_STORE; }
    target-target%100
}
fn settings_current_page(app:AppState&) -> SettingsPage {
    let target=settings_target_page(settings_location.target);
    for page in settings_pages {
        if page.section==app.settings_section && page.id==target { return page; }
    }
    for page in settings_pages { if page.section==app.settings_section { return page; } }
    settings_pages[0]
}

fn settings_dirty(app:AppState&) -> bool {
    let b=app.provider_cfg.active_backend;
    let model=app.txt(app.provider_cfg.active_model);
    if trim_slice(ed_model.text)!=(if model.len>0 { model } else { backend_default_model(b) }) { return true; }
    if b<=4 && trim_slice(ed_api_key.text)!=provider_key_for_backend(app,b) { return true; }
    if b<4 { return trim_slice(ed_base_url.text)!=app.txt(app.provider_cfg.endpoints[b]); }
    b==5 && trim_slice(ed_base_url.text)!=app.txt(app.provider_cfg.ollama_url)
}

fn settings_visible_field(b:i64,id:i64) -> bool {
    if id==SET_MODELS+1 { return b<=4; }
    if id==SET_MODELS+2 { return true; }
    id==SET_MODELS+3 && (b<4 || b==5)
}
fn settings_valid_target(app:AppState&,id:i64) -> bool {
    if id<SET_APPEARANCE || id>=SET_LIMIT { return false; }
    if id>=SET_PROJECT { return find_project_idx(app,id-SET_PROJECT)>=0; }
    for page in settings_pages { if page.id==id { return true; } }
    for row in settings_rows { if row.id==id { return true; } }
    if id==SET_TERMINAL+1 || id==SET_COMPANION+1 || (id>SET_STORE && id<=SET_STORE+4) { return true; }
    if id>SET_KEYS && id<=SET_KEYS+settings_keys.len { return true; }
    if id>=SET_MODELS+10 && id<SET_MODELS+18 {
        for rt in app.runtimes { if rt.backend_id==id-SET_MODELS-10 { return true; } }
    }
    settings_visible_field(app.provider_cfg.active_backend,id)
}

fn settings_action(app:AppState&, act:i64, now:i64) -> bool {
    if app.palette_open || app.create_modal_open { return false; }
    if act==TASK_RUNS || act==TASK_REFRESH || act==TASK_NEW_RUN { return task_page_action(app,act,now); }
    let here=app.top_view==TopView.Settings;
    if act==SET_CATEGORIES {
        if !here || app.viewport_w>=636 { return false; }
        settings_location.menu=!settings_location.menu;
        app.active_editor_id=ED_NONE;
        app.text_drag.id=ED_NONE;
        app.chat.picker=false;
        return true;
    }
    var target=act;
    if act==SET_DISCARD {
        if !here || app.settings_section!=SettingsSection.Providers { return false; }
        sync_provider_editors(app);
        settings_location.editing_backend=app.provider_cfg.active_backend;
        target=SET_MODELS+2;
    }
    if !settings_valid_target(app,target) { return false; }
    let id=settings_target_page(target);
    close_popovers(app);
    if id==SET_MODELS {
        // Switching tabs or searching from the form must not erase unsaved input.
        if !here || (app.settings_section!=SettingsSection.Providers &&
            settings_location.editing_backend!=app.provider_cfg.active_backend) {
            sync_provider_editors(app);
        }
        settings_location.editing_backend=app.provider_cfg.active_backend;
    } else if here && app.settings_section==SettingsSection.Providers {
        settings_location.editing_backend=app.provider_cfg.active_backend;
    }
    for page in settings_pages { if page.id==id { app.settings_section=page.section; break; } }
    settings_location.target=target;
    settings_location.menu=false;
    settings_location.reveal=true;
    app.top_view=TopView.Settings;
    app.pty_focused=false;
    app.floating_terminal_open=false;
    app.chat.picker=false;
    app.active_editor_id=ED_NONE;
    app.text_drag.id=ED_NONE;
    return true;
}

// One post-layout reveal, based on the actual measured row (including wrapping).
// Leave subsequent scrolling entirely to the user.
fn reveal_settings_row(app:AppState&, tree:kgpui::Tree&) {
    if app.top_view!=TopView.Settings {
        settings_location=SettingsLocation {..};
        return;
    }
    if app.viewport_w>=636 { settings_location.menu=false; }
    if settings_location.menu { return; }
    let page=settings_current_page(app).id;
    if page==SET_MODELS {
        let b=app.provider_cfg.active_backend;
        if settings_location.displayed==page && settings_location.editing_backend!=b {
            settings_location.target=SET_MODELS+2;
            settings_location.reveal=true;
            app.active_editor_id=ED_NONE;
            app.text_drag.id=ED_NONE;
        }
        settings_location.editing_backend=b;
    }
    if settings_location.displayed==page && !settings_location.reveal { return; }
    settings_location.displayed=page;
    settings_location.reveal=false;
    let id=settings_location.target;
    if settings_target_page(id)!=page { settings_location.target=0; }
    tree.reveal(if id>=SET_PROJECT && page==SET_STORE { id } else { page });
    let node=tree.ids.get(id);
    let scroll=app.page_scroll;
    let box=scroll.bounds(tree);
    var y:f32=0;
    if node && id!=page && id<SET_PROJECT && settings_location.target==id {
        let r=tree.nodes[node].bounds;
        if r.y+r.h>box.y+box.h-18 || r.y<box.y {
            y=scroll.offset(tree).y+box.y-r.y+max(12.0,(box.h-r.h)*0.4);
        } else { y=scroll.offset(tree).y; }
    }
    let _=scroll.set_offset(tree,kgpui::Point {0,y});
}
