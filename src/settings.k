namespace kwrok;
import kgpui;
import std;

// Settings destinations, search results, and reveal anchors.
// Following a link never toggles a preference, chooses a default, or sends a test.
let SET_GENERAL:i64    = 95000000;
let SET_APPEARANCE:i64 = 95000100;
let SET_CHAT:i64       = 95000200;
let SET_MODELS:i64     = 95000300;
let SET_VOICE:i64      = 95000400;
let SET_SOURCE:i64     = 95000500;
let SET_EDITOR:i64     = 95000600;
let SET_KEYS:i64       = 95000700;
let SET_CATEGORIES:i64 = 95000900;
let SET_DISCARD:i64    = 95000901;
let SET_CLOSE:i64      = 95000902;
let SET_GUIDE:i64      = 95000903;
let SET_LOCAL_LINKS:i64 = 95000910;
let SET_WEB_LINKS:i64 = 95000911;
let SET_PR_LINKS:i64 = 95000912;
let SET_RESTORE_LAYOUT:i64 = 95000913;
let SET_FULL_WIDTH_CHAT:i64 = 95000914;

struct BrowserLinks {
    local:bool=true,
    web:bool=false,
    pull_request:bool=true,
}
let SET_CONVERSATIONS:i64 = 95000800;
let SET_REMOTE:i64     = 95000920;
let SET_INTELLIGENCE:i64=95000921;
let SET_USAGE:i64      = 95000922;
let SET_BETA:i64       = 95000923;
let SET_REINDEX:i64    = 95000924;
let SET_UPDATE:i64     = 95000925;
let SET_CHECK_UPDATES:i64 = 95000926;
let SET_CLI_UPDATES:i64 = 95000927;
let SET_CHECK_NOW:i64 = 95000928;
let SET_PROJECT:i64    = 95001000; // + stable project ID
let SET_LIMIT:i64      = 96000000;

struct SettingsPage {
    id:i64, section:SettingsSection, group:i64, icon:i64,
    cn:const u8[:], en:const u8[:], ax:const u8[:], aliases:const u8[:],
}
let settings_pages = [
    SettingsPage { SET_GENERAL, SettingsSection.General, 0, ICON_SETTINGS, "常规", "General", "Settings: General", "account profile workspace 账号 账户 通用" },
    SettingsPage { SET_APPEARANCE, SettingsSection.Appearance, 0, ICON_APPEARANCE, "外观", "Appearance", "Settings: Appearance", "theme dark light language 主题 深色 浅色 语言 界面" },
    SettingsPage { SET_CHAT, SettingsSection.Chat, 1, ICON_SETTINGS_AGENT, "智能体", "Agents", "Settings: Agents", "chat conversation submit 对话 会话 聊天 发送" },
    SettingsPage { SET_CONVERSATIONS, SettingsSection.Chat, 1, ICON_CHAT_EDIT, "聊天", "Chat", "Settings: Chat", "chat conversation 对话 语音聊天" },
    SettingsPage { SET_MODELS, SettingsSection.Providers, 1, ICON_MODEL_CUBE, "模型", "Models", "Settings: AI Providers", "ai providers api key 模型服务 服务商 引擎 密钥" },
    SettingsPage { SET_REMOTE, SettingsSection.General, 1, ICON_REMOTE_CONTROL, "远程控制", "Remote Control", "Settings: Remote Control", "mobile companion 伴侣 配对" },
    SettingsPage { SET_SOURCE, SettingsSection.Source, 1, ICON_SOURCE_CONTROL, "源代码管理", "Source Control", "Settings: Source Control", "git diff review 版本控制 差异审查" },
    SettingsPage { SET_INTELLIGENCE, SettingsSection.General, 1, ICON_DATABASE, "代码智能", "Code Intelligence", "Settings: Code Intelligence", "index files refresh 代码索引 重建 索引文件" },
    SettingsPage { SET_USAGE, SettingsSection.General, 2, ICON_CREDIT_CARD, "套餐与用量", "Plans & Usage", "Settings: Plans & Usage", "usage tokens billing 用量 消耗 统计" },
    SettingsPage { SET_BETA, SettingsSection.General, 2, ICON_FLASK, "Beta", "Beta", "Settings: Beta", "experimental labs 实验 测试" },
    SettingsPage { SET_VOICE, SettingsSection.Voice, 1, ICON_MIC, "语音", "Voice", "Settings: Voice", "speech dictation tts 语音 听写 朗读 音色" },
    SettingsPage { SET_EDITOR, SettingsSection.Terminal, 4, ICON_TERMINAL, "编辑器与终端", "Editor & Terminal", "Settings: Editor & Terminal", "files file editing zsh pty shell 文件编辑 终端 命令行" },
    SettingsPage { SET_KEYS, SettingsSection.Shortcuts, 4, ICON_COMMAND, "快捷键", "Keyboard Shortcuts", "Settings: Keybindings", "keymap keybindings 键盘 快捷方式" },
];

// Subpages remain searchable. Show the parent selection while reading one.
fn settings_parent(id:i64) -> i64 {
    if id==SET_VOICE { return SET_CONVERSATIONS; }
    if id==SET_EDITOR || id==SET_KEYS { return SET_GENERAL; }
    if id>=SET_PROJECT && id<SET_LIMIT { return SET_INTELLIGENCE; }
    id
}
fn settings_group(zh:bool, group:i64) -> const u8[:] {
    if group==0 { return tr(zh,"应用","App"); }
    if group==1 { return tr(zh,"智能体与工具","Agents & Tools"); }
    if group==2 { return tr(zh,"更多","More"); }
    if group==4 { return tr(zh,"开发与快捷键","Developer"); }
    tr(zh,"项目","Projects")
}

struct SettingRow {
    id:i64, action:i64, ax:const u8[:],
    cn:const u8[:], en:const u8[:], cn_hint:const u8[:], en_hint:const u8[:], aliases:const u8[:],
}

// Switch rows match motion.k's `prefs` array in order, followed by Voice controls.
let settings_rows = [
    SettingRow { SET_APPEARANCE+1, ACT_TOGGLE_THEME, "Dark Theme", "深色模式", "Dark Mode",
        "在浅色和深色外观之间切换。", "Switch between light and dark appearance.", "theme dark mode light mode 主题 浅色 黑暗模式" },
    SettingRow { SET_APPEARANCE+2, ACT_TOGGLE_LANG, "Chinese UI", "简体中文界面", "Chinese Interface",
        "菜单与文案使用简体中文；关闭后切换为英文。", "Use Simplified Chinese for menus and copy instead of English.", "locale chinese interface 中文界面 语言 英文" },
    SettingRow { SET_APPEARANCE+3, ACT_TOGGLE_REDUCED_MOTION, "Reduced Motion", "减少动态效果", "Reduce Motion",
        "减少界面弹簧动画与过渡效果。", "Minimize interface springs and transitions.", "reduced motion animation accessibility 减少动效 无障碍" },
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
        "按 Enter 发送，按 Shift + Enter 换行。", "Enter submits chat. Shift + Enter inserts a newline.", "command cmd enter return send submit 回车 提交 发送 消息 换行" },
    SettingRow { SET_GENERAL+4, SET_LOCAL_LINKS, "Use in-app browser for localhost", "对 localhost 链接使用应用内浏览器", "Use in-app browser for localhost links",
        "", "", "localhost loopback 127.0.0.1 本地开发 浏览器" },
    SettingRow { SET_GENERAL+5, SET_WEB_LINKS, "Use in-app browser for web links", "对网页链接使用应用内浏览器", "Use in-app browser for web links",
        "", "", "website external browser 网页 系统浏览器" },
    SettingRow { SET_GENERAL+6, SET_PR_LINKS, "Use in-app browser for PR links", "对 PR 链接使用应用内浏览器", "Use in-app browser for PR links",
        "", "", "github pull requests GitHub PR 拉取请求 浏览器" },
    SettingRow { SET_GENERAL+7, SET_RESTORE_LAYOUT, "Restore worktree layout on startup", "启动时恢复工作区布局", "Restore worktree layout on startup",
        "", "", "restore tabs layout 工作树 启动 恢复 标签页 窗口" },
    SettingRow { SET_GENERAL+8, SET_CHECK_UPDATES, "Check for Kwork updates automatically", "自动检查更新", "Automatically Check for Updates",
        "", "", "GitHub release new version 更新 新版本" },
    SettingRow { SET_GENERAL+9, SET_CLI_UPDATES, "Automatically update managed CLIs", "自动更新 Kwork 管理的 CLI", "Automatically Update Kwork-managed CLIs",
        "", "", "Codex Claude Grok CLI update 自动更新" },
    SettingRow { SET_APPEARANCE+4, SET_FULL_WIDTH_CHAT, "Full Width Chat", "全宽聊天", "Full Width Chat",
        "", "", "wide chat layout 聊天宽度 宽屏" },
    SettingRow { SET_VOICE+1, ACT_VOICE_PICKER, "Choose installed voice", "智能体音色", "Agent Voice",
        "选择这台 Mac 上安装的音色。", "Choose a voice installed on this Mac.", "voice picker dictation speech 语音与听写 朗读 声音" },
    SettingRow { SET_VOICE+2, ACT_VOICE_SPEED, "Speech rate", "语速", "Voice Speed",
        "", "", "speech rate dictation 语音速度 朗读速度 听写" },
    SettingRow { SET_VOICE+3, ACT_VOICE_LANG, "Voice language", "语音语言", "Voice Language",
        "自动模式会跟随界面语言。", "Auto follows your interface language.", "speech language dictation 自动 中文 英语 听写" },
];

fn setting_enabled(app:AppState&, action:i64) -> bool {
    if action==SET_LOCAL_LINKS { return app.browser_links.local; }
    if action==SET_WEB_LINKS { return app.browser_links.web; }
    if action==SET_PR_LINKS { return app.browser_links.pull_request; }
    if action==SET_CHECK_UPDATES { return app.check_updates; }
    if action==SET_CLI_UPDATES { return app.auto_cli_updates; }
    if action==SET_RESTORE_LAYOUT { return app.restore_workspace; }
    if action==ACT_TOGGLE_THEME { return app.dark_mode; }
    if action==ACT_TOGGLE_LANG { return app.zh_locale; }
    if action==ACT_TOGGLE_REDUCED_MOTION { return app.reduced_motion; }
    if action==SET_FULL_WIDTH_CHAT { return app.full_width_chat; }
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
        return tr(zh,"按 ⌘ + Enter 发送，按 Enter 换行。","⌘ + Enter submits chat. Enter inserts a newline.");
    }
    tr(zh,row.cn_hint,row.en_hint)
}

struct SettingsKey { key:const u8[:], cn:const u8[:], en:const u8[:] }
let settings_keys = [
    SettingsKey { "⌘,", "打开设置", "Open Settings" },
    SettingsKey { "⌘K", "搜索聊天、文件与操作", "Search Chats, Files & Actions" },
    SettingsKey { "⌘N", "新建聊天", "New Chat" },
    SettingsKey { "⇧⌘N", "在 IDE 中编辑", "Edit in IDE" },
    SettingsKey { "⌥⌘N", "新建工作树", "New Worktree" },
    SettingsKey { "⌘O", "打开工作区文件夹", "Open Workspace Folder" },
    SettingsKey { "⌘P", "快速打开文件", "Quick Open File" },
    SettingsKey { "⌘J", "跳转到工作区或聊天", "Jump to Workspace or Chat" },
    SettingsKey { "⌘B", "显示 / 隐藏侧边栏", "Show / Hide Sidebar" },
    SettingsKey { "⌘⌥B", "显示 / 隐藏应用面板", "Show / Hide Apps Panel" },
    SettingsKey { "⌘1 / ⌘2 / ⌘3", "单栏 / 左右 / 上下分屏", "Single / Horizontal / Vertical Split" },
    SettingsKey { "⌘S", "保存文件或规则", "Save File or Rules" },
    SettingsKey { "⌘F / ⌥⌘F", "在文件内查找 / 替换", "Find / Replace in File" },
    SettingsKey { "⌘G / ⇧⌘G", "下一个 / 上一个匹配结果", "Next / Previous Match" },
    SettingsKey { "F7 / ⇧F7", "下一处 / 上一处变更", "Next / Previous Change" },
    SettingsKey { "⌘L", "选中浏览器地址栏", "Focus Browser Address Bar" },
    SettingsKey { "⌘R / ⇧⌘R", "刷新 / 强制刷新网页", "Reload / Hard Reload" },
    SettingsKey { "⌘D / ⇧⌘D", "向右 / 向下拆分当前面板", "Split Current Pane Right / Down" },
    SettingsKey { "⌥⌘A", "切换底部悬浮终端", "Toggle Floating Terminal" },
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

// Transient view coordinates only. Persistent preferences and the true active
// section remain on AppState, including entry from native menus.
struct SettingsLocation {
    target:i64=0, reveal:bool=false, menu:bool=false, displayed:i64=0,
    models:ModelSettingsView=ModelSettingsView {..},
    editing_backend:i64= -1, draft_backend:i64= -1, nav_height:f32=0,
}
var settings_location = SettingsLocation {..};

fn enter_settings(app:AppState&) {
    if app.top_view!=TopView.Settings {
        app.settings_origin=app.top_view;
        settings_location.draft_backend= -1;
        settings_location.models=ModelSettingsView {..};
        editor_set(ED_SETTINGS_MODEL,"");
    }
    app.top_view=TopView.Settings;
}

fn settings_target_page(target:i64) -> i64 {
    if target>=SET_REMOTE && target<=SET_BETA { return target; }
    if target>=SET_PROJECT && target<SET_LIMIT { return SET_GENERAL; }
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

// Browsing a provider's form never changes the routing of a chat, the
// configured model list, or the saved default. Keep this selection local
// to the open Settings window, including detours to its other sections.
fn settings_backend(app:AppState&) -> i64 {
    let draft=settings_location.draft_backend;
    if app.top_view==TopView.Settings && draft>=0 && draft<BACKEND_COUNT { return draft; }
    app.provider_cfg.active_backend
}

fn settings_browse_provider(app:AppState&,b:i64) -> bool {
    if app.top_view!=TopView.Settings || app.settings_section!=SettingsSection.Providers ||
       app.palette_open || app.create_modal_open || settings_location.menu ||
       b<0 || b>=BACKEND_COUNT || settings_dirty(app) { return false; }
    settings_location.draft_backend=b;
    sync_provider_editors(app);
    settings_location.target=SET_MODELS+2;
    settings_location.reveal=true;
    app.active_editor_id=ED_NONE;
    app.text_drag.id=ED_NONE;
    close_popovers(app);
    true
}

fn settings_dirty(app:AppState&) -> bool {
    let b=settings_backend(app);
    if trim_slice(ed_model.text)!=configured_model(app,b) { return true; }
    if b<=4 && trim_slice(ed_api_key.text)!=provider_key_for_backend(app,b) { return true; }
    if b<=4 { return trim_slice(ed_base_url.text)!=app.txt(app.provider_cfg.endpoints[b]); }
    b==5 && trim_slice(ed_base_url.text)!=app.txt(app.provider_cfg.ollama_url)
}

fn settings_visible_field(b:i64,id:i64) -> bool {
    if id==SET_MODELS+1 { return b<=4; }
    if id==SET_MODELS+2 { return true; }
    id==SET_MODELS+3 && b<=5
}
fn settings_valid_target(app:AppState&,id:i64) -> bool {
    if id<SET_GENERAL || id>=SET_LIMIT { return false; }
    if id>=SET_PROJECT { return find_project_idx(app,id-SET_PROJECT)>=0; }
    for page in settings_pages { if page.id==id { return true; } }
    for row in settings_rows { if row.id==id { return true; } }
    if id==SET_EDITOR+3 || (id>SET_GENERAL && id<=SET_GENERAL+3) { return true; }
    if id>SET_KEYS && id<=SET_KEYS+settings_keys.len { return true; }
    if id>=SET_MODELS+10 && id<SET_MODELS+10+BACKEND_COUNT {
        for rt in app.runtimes { if rt.backend_id==id-SET_MODELS-10 { return true; } }
    }
    settings_visible_field(settings_backend(app),id)
}

fn settings_action(app:AppState&, act:i64, now:i64) -> bool {
    if app.palette_open || app.create_modal_open { return false; }
    let here=app.top_view==TopView.Settings;
    if act==SET_CLOSE {
        if !here { return false; }
        app.chat.picker=false;
        app.text_drag.id=ED_NONE;
        settings_location=SettingsLocation {..};
        close_popovers(app);
        app.top_view=app.settings_origin;
        app.active_editor_id=ED_NONE;
        if app.top_view==TopView.Workspace {
            let _=select_tab(app,active_tab_id_for_group(app,app.focused_group),now);
        }
        return true;
    }
    if act>=SET_UPDATE && act<=SET_CLI_UPDATES {
        if !here || settings_location.menu || settings_current_page(app).id!=SET_GENERAL { return false; }
        if act==SET_UPDATE { update_action(app,now); return true; }
        let old_app=app.check_updates;
        let old_cli=app.auto_cli_updates;
        if act==SET_CHECK_UPDATES { app.check_updates=!old_app; }
        else { app.auto_cli_updates=!old_cli; }
        if !save_default_state(app) {
            app.check_updates=old_app;
            app.auto_cli_updates=old_cli;
            show_toast(app,tr(app.zh_locale,"设置保存失败","Could not save setting"),true,now);
        } else if act==SET_CLI_UPDATES {
            updates.next_cli=now;
            if !app.auto_cli_updates && updates.backend>=0 { update_stop(); }
        } else {
            updates.next_app=now;
            if !app.check_updates && updates.backend==UPDATE_CHECK && update_running() && !updates.manual {
                update_stop();
                updates.stage=if updates.available.len>0 { UpdateStage.Available } else { UpdateStage.Idle };
            }
        }
        return true;
    }
    if act==SET_FULL_WIDTH_CHAT {
        if !here || settings_location.menu || settings_current_page(app).id!=SET_APPEARANCE { return false; }
        let old=app.full_width_chat;
        app.full_width_chat=!old;
        if !save_default_state(app) {
            app.full_width_chat=old;
            show_toast(app,tr(app.zh_locale,"设置保存失败","Could not save setting"),true,now);
        }
        return true;
    }
    if act>=SET_LOCAL_LINKS && act<=SET_RESTORE_LAYOUT {
        if !here || settings_location.menu || settings_current_page(app).id!=SET_GENERAL { return false; }
        let old=app.browser_links;
        let restore=app.restore_workspace;
        if act==SET_LOCAL_LINKS { app.browser_links.local=!old.local; }
        if act==SET_WEB_LINKS { app.browser_links.web=!old.web; }
        if act==SET_PR_LINKS { app.browser_links.pull_request=!old.pull_request; }
        if act==SET_RESTORE_LAYOUT { app.restore_workspace=!restore; }
        if !save_default_state(app) {
            app.browser_links=old;
            app.restore_workspace=restore;
            show_toast(app,tr(app.zh_locale,"设置保存失败","Could not save setting"),true,now);
        }
        return true;
    }
    if act==SET_GUIDE && here { account_open_guide(app,now,true); return true; }
    if act==SET_REINDEX {
        if !here || settings_current_page(app).id!=SET_INTELLIGENCE || find_worktree_idx(app,app.active_worktree_id)<0 { return false; }
        index_reset(app);
        return true;
    }
    if act==SET_CATEGORIES {
        if !here || app.viewport_w>=636 { return false; }
        settings_location.menu=!settings_location.menu;
        settings_location.models.popup=0;
        app.active_editor_id=ED_NONE;
        app.text_drag.id=ED_NONE;
        app.chat.picker=false;
        return true;
    }
    var target=if act==SET_CHECK_NOW { SET_GENERAL } else { act };
    if act==SET_DISCARD {
        if !here || app.settings_section!=SettingsSection.Providers { return false; }
        settings_location.draft_backend= -1;
        sync_provider_editors(app);
        settings_location.editing_backend=settings_backend(app);
        target=SET_MODELS+2;
    }
    if !settings_valid_target(app,target) { return false; }
    let id=settings_target_page(target);
    close_popovers(app);
    if id==SET_MODELS {
        if app.cli_adapters.len==0 { load_cli_adapters(app); }
        if !here || (app.settings_section!=SettingsSection.Providers &&
            settings_location.editing_backend!=settings_backend(app)) {
            sync_provider_editors(app);
        }
        settings_location.editing_backend=settings_backend(app);
    } else if here && app.settings_section==SettingsSection.Providers {
        settings_location.editing_backend=settings_backend(app);
    }
    for page in settings_pages { if page.id==id { app.settings_section=page.section; break; } }
    settings_location.target=target;
    settings_location.models.popup=0;
    settings_location.menu=false;
    settings_location.reveal=true;
    enter_settings(app);
    app.pty_focused=false;
    app.floating_terminal_open=false;
    app.chat.picker=false;
    app.active_editor_id=ED_NONE;
    app.text_drag.id=ED_NONE;
    if act==SET_CHECK_NOW { update_action(app,now,true); }
    return true;
}

fn reveal_settings_row(app:AppState&, tree:kgpui::Tree&) {
    if app.top_view!=TopView.Settings {
        settings_location=SettingsLocation {..};
        return;
    }
    if app.viewport_w>=636 { settings_location.menu=false; }
    let page=settings_current_page(app).id;
    // A compact category list is mounted separately from its page. Reveal
    // the selection on opening or shrinking the list, never on wheel input.
    let nav=element_rect(tree,SETTINGS_SCROLL);
    if nav.h>0 && (settings_location.nav_height==0 || nav.h<settings_location.nav_height ||
       settings_location.displayed!=page || settings_location.reveal) {
        let link=settings_location.target;
        tree.reveal(settings_parent(if page==SET_GENERAL && link>=SET_PROJECT && link<SET_LIMIT { link } else { page }));
    }
    settings_location.nav_height=nav.h;
    if settings_location.menu { return; }
    if page==SET_MODELS {
        settings_location.models.primary=element_rect(tree,MODEL_SETTINGS_DEFAULT);
        settings_location.models.explore=element_rect(tree,MODEL_SETTINGS_EXPLORE);
        if settings_location.models.popup!=0 && settings_location.models.reveal {
            tree.reveal(MODEL_SETTINGS_PICK+1+settings_location.models.cursor);
            settings_location.models.reveal=false;
        }
        let b=settings_backend(app);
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
    let node=tree.ids.get(id);
    let scroll=app.settings_scroll;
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
