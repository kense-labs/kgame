namespace kgame;
import kgpui;
import std;
import src.chat_reveal;

// Contiguous UTF-8 arena so every domain record stays fixed-size, cache-friendly,
// randomly indexable, and completely free of string length caps.
struct Span { start: i64, len: i64 }

fn arena_empty() -> Span { Span { 0, 0 } }

enum TopView { Workspace, Automations, Settings, Customize, Crew }
enum AppsTab { Empty, Changes, Files, Terminal, Browser, Context, Canvas }
enum PaneKind { Chat, Terminal, Diff, Editor, Browser }
enum SplitLayout { Single, SplitHorizontal, SplitVertical, Nested }
let BACKEND_COUNT:i64=9;
let GROK_BACKEND:i64=8;
// Keep the existing Shell discriminant. Provider indices are mapped below.
enum ProviderKind { Anthropic, OpenAI, OpenRouter, DeepSeek, Gemini, Ollama, ClaudeCli, CodexCli, Shell, GrokCli }
enum PermissionMode { FullAccess, AskBeforeEdits, PlanOnly }
enum DraftMode { Normal, Ask, Debug, Goal }
enum AgentStatus { Idle, Working, NeedsYou, Ready, Error }
enum CreateFromTab { Smart, GitHub, Branch, Name }
enum DiffLineKind { Context, Added, Removed, Image, HunkHeader }
enum SettingsSection { General, Appearance, Chat, Providers, Voice, Source, Terminal, Shortcuts }
enum MsgKind { UserPrompt, ReasoningFold, AssistantText, ToolRow, ToolApproval, SetupHint, SystemNote }
enum DragTarget { None, LeftSidebar, RightSidebar, PaneCut, TerminalCut, Picture, ReviewTree, WebConsole, CanvasList }

struct BranchSelection {
    project_id: i64 = -1,
    name: Span,
    session_id: i64 = -1,
}

struct ProjectInfo {
    id: i64,
    name: Span,
    path: Span,
    is_git: bool,
    collapsed: bool,
    member_only:bool=false,
}

struct WorktreeInfo {
    panes: PaneMemory = PaneMemory { .. },
    // In-memory only. The active tree edits its live copy in ed_commit.
    commit_draft: Span = Span { 0, 0 },
    commit_cursor: kgpui::Selection = kgpui::Selection { 0, 0 },
    rules_draft:RulesDraft=RulesDraft {..},
    integration_path: Span = Span { 0, 0 },
    mcp_stamp: u64 = 0,
    id: i64,
    project_id: i64,
    name: Span,
    branch: Span,
    path: Span,
    is_primary: bool,
    status: AgentStatus = AgentStatus.Ready,
    changed_files: i64,
    collapsed: bool,
}

struct SessionInfo {
    id: i64,
    worktree_id: i64,
    kar_chat_id: Span,
    kar_thread_id: Span,
    kar_turns: i64,
    context_window: ContextWindow = ContextWindow { .. },
    draft: Span = Span { 0, 0 },
    cursor: kgpui::Selection = kgpui::Selection { 0, 0 },
    provider: ProviderKind = ProviderKind.Anthropic,
    model: Span,
    model_mode:i64=0, // 0 initial model, 2 explicit model (1 retired)
    title: Span,
    age: Span,
    last_activity_s: i64 = 0,
    status: AgentStatus = AgentStatus.Ready,
    permission: PermissionMode = PermissionMode.FullAccess,
    worked_secs: i64,
    unread: bool,
    new_output: bool = false,
    reading_offset:f32=1.0, // Scroll offsets are nonpositive. A positive value follows the latest message.
    planning:bool=false,
    draft_mode:DraftMode=DraftMode.Normal,
    multitask: bool = false,
    composer_card: bool = false,
    production_task:bool=false,
    task_group: i64 = -1,
    task_status: AgentStatus = AgentStatus.Ready,
    task_finished: bool = false,
    custom_title: bool = false,
    pinned: bool = false,
    archived: bool = false,
    listing_revision:i64=0,
    tokens_in: i64 = 0,
    tokens_out: i64 = 0,
    cost_micro_usd: i64 = 0,
    goal: ChatGoal = ChatGoal { .. },
    compacted_through_turn: i64 = 0,
    compact_summary: Span = Span { 0, 0 },
    canvas_pending:bool=false,
}

// The draft mode and the saved local command policy are independent.
// Entering or leaving a draft mode must never write a permission preference.
fn active_plan(s:SessionInfo) -> bool { s.planning && !s.multitask }
fn local_permission(s:SessionInfo) -> PermissionMode {
    if active_plan(s) || s.draft_mode==DraftMode.Ask { PermissionMode.PlanOnly } else { s.permission }
}

struct ChatMsg {
    id: i64,
    session_id: i64,
    kar_turn: i64 = 0, // >0 if tied to a persisted ~/.kar-k/k-v1 turn (enables Checkpoint Rollback!)
    kind: MsgKind = MsgKind.AssistantText,
    sent_at_s:i64=0,
    reasoning_ms:i64= -1,
    provider: ProviderKind = ProviderKind.Anthropic,
    title: Span,
    body: Span,
    meta: Span,
    delta_add: i64,
    delta_del: i64,
    timestamp: Span,
    expanded: bool,
    tool_item:Span=Span {0,0}, // CLI event identity within the turn, never rendered.
    tool_subject:Span=Span {0,0}, // Public filename only, independent of the expandable result.
    tool_path:Span=Span {0,0}, // Completed worktree-relative file target. Revalidate on open.
    tool_candidate:Span=Span {0,0}, // Pending CLI path, never linked, persisted or copied.
    tool_part:i64=0, // One structured patch event may cover several files.
    tool_line:i64=0, tool_last:i64=0, // Inclusive one-based lines, zero when unknown.
    tool_offset:i64= -1, // UTF-8 byte boundary within this CLI turn's combined answer.
    worked_ms:i64= -1, // Wall time for the completed turn, including tool continuations.
    goal_prompt:bool=false, // The leading Goal token is presentation, never provider input.
    plan_prompt:bool=false, // Preserve the read-only request even if the answer isn't a plan.
    plan_result:bool=false, // A completed, reviewable plan. Partial replies remain ordinary text.
    approval_cmd: Span,
    approval_state: i64, // 0=pending, 1=approved, 2=rejected
    slash_approval_dir: Span = Span { 0, 0 }, // bound worktree; body holds the exact approved slash command
    task_group: i64 = -1,
    canvas:bool=false,
    attachment_total:i64=0, // User prompt only. -1 means a legacy turn without attachment metadata.
    attachment_caption:Span=Span {0,0}, // Derived in memory for browser notes when the crop is no longer available.
    // Private to this message in the current window. Never sent to providers.
    feedback:i64=0,
    reaction:i64=0,
}

struct TabItem {
    visited: i64 = 0,
    id: i64,
    group: i64,
    worktree_id: i64,
    kind: PaneKind = PaneKind.Chat,
    provider: ProviderKind = ProviderKind.Anthropic,
    status: AgentStatus = AgentStatus.Ready,
    title: Span,
    session_id: i64 = -1,
    file_idx: i64 = -1,
    pinned: bool,
    reference: Span = Span { 0,0 },
}

struct DiffFile {
    worktree_id: i64,
    path: Span,
    status_code: u8, // 'M', 'A', 'D', '?'
    additions: i64,
    deletions: i64,
    staged: bool,
    working: bool,
    index_code: u8,
}

struct DiffLine {
    file_idx: i64,
    old_line: i64,
    new_line: i64,
    staged: bool = false,
    kind: DiffLineKind = DiffLineKind.Context,
    text: Span,
}

struct DiffNote {
    resolved:bool=false,
    staged: bool = false,
    removed: bool = false,
    owner: i64 = -1,
    path: Span = Span { 0, 0 },
    // Only the thread root owns the inclusive, side-specific range. Replies
    // link to its stable ID, never to a position in the current patch.
    parent_id: i64 = -1,
    end_line: i64 = 0,
    version: i64 = 0,
    first_hash: u64 = 0,
    range_hash: u64 = 0,
    source_hash: u64 = 0,
    unique_anchor: bool = false,
    stale: bool = false,
    id: i64,
    file_idx: i64,
    line_num: i64,
    body: Span,
    sent: bool,
}

struct FileEntry {
    worktree_id: i64,
    path: Span,
    name: Span,
    depth: i64,
    is_dir: bool,
    git_code: u8,
}

struct SearchHit {
    path: Span,
    line_num: i64,
    preview: Span,
}

struct PortEntry {
    port: i64,
    process: Span,
    url: Span,
    pid: i64,
}

struct DetectedRuntime {
    backend_id: i64, // Matches ProviderConfig.active_backend
    name: Span,
    detail: Span,
    available: bool,
    bin_path: Span,
    cli_status: CliStatus = CliStatus.None,
}

root struct AppState {
    arena_bytes: u8[>..],
    hover_tracks: ButtonMotion[>..<],
    hover_active: bool = false,
    motion: MotionState = MotionState { .. },
    provider_cfg: ProviderConfig = ProviderConfig { .. },
    tuning:TuningStore=TuningStore {..},
    model_prefs:ModelPreferences=ModelPreferences {..},
    enabled_clis:i64=0,
    codex_models: CodexCatalog = CodexCatalog { .. },
    claude_models: CodexCatalog = CodexCatalog { .. },
    grok_models: GrokCatalog = GrokCatalog { .. },

    // Core visual & shell preferences (pure Grok)
    dark_mode: bool = true,
    zh_locale: bool = true,
    reduced_motion: bool = false,
    full_width_chat: bool = false,
    window_focused: bool = true,
    submit_with_mod: bool = false,
    browser_links: BrowserLinks = BrowserLinks {..},
    restore_workspace: bool = true,
    check_updates: bool = true,
    auto_cli_updates: bool = true,
    chat: ChatPrefs = ChatPrefs {..},
    sidebar_open: bool = true,
    sidebar_width: f32 = 248.0,
    sidebar_chat_filter: i64 = 0, // 0 all, 1 current tree (legacy), 2 active or unread, 3 archived, 4..7 individual statuses
    sidebar_show_projects: bool = true,
    sidebar_show_time: bool = true,
    sidebar_history:bool=false,
    sidebar_jobs:StudioTarget[4]=[StudioTarget {..};4],
    sidebar_all_games:bool=false,
    sidebar_reveal:i64= -1,
    sidebar_peek:i64= -1,
    sidebar_group: i64 = 0, // Stable preference IDs, independent of menu order.
    sidebar_oldest_first: bool = false, // Honour older ascending lists until the user picks a sort.
    sidebar_sort_status: bool = false,
    sidebar_details: i64 = 3, // Environment, PR, workspace, branch, machine, source.
    sidebar_statuses: i64 = 63, // All six chat statuses visible.
    sidebar_pull_filter: i64 = 0, // all, local PR branch, other branches
    sidebar_environment: i64 = 0, // all, current, primary, linked worktree
    sidebar_source: i64 = 0, // all, recorded automation, multitask, other
    sidebar_hover_session: i64 = -1,
    apps_panel_open: bool = false,
    apps_panel_width: f32 = 540.0,
    apps_fullscreen: bool = false,
    apps_tab: AppsTab = AppsTab.Empty,
    context_panel:ContextPanel=ContextPanel {..},
    canvas:CanvasState=CanvasState {..},
    apps_open_mask: i64 = 0, // Changes, Files, Terminal, Browser, Context, Canvas (bits 1–6)
    apps_tab_order: i64[6] = [0; 6], // Open order, independent of the currently selected app.
    apps_files_tree_open: bool = true,
    apps_changes_list_open: bool = true,
    apps_terminal_list_open: bool = false,
    chat_git:ChatGitForm=ChatGitForm {..},
    apps_compact_list: bool = false, // Temporary list-only view in a narrow Apps panel.
    palette_tab: i64 = 0, // 0=All, 1=Chats, 2=Files
    split_ratio: f32 = 0.54,
    right_split_ratio: f32 = 0.50,
    native_titlebar_active: bool = false,
    sidebar_material: SidebarMaterial = SidebarMaterial {..},

    // Active navigation & workspace context
    top_view: TopView = TopView.Workspace,
    crew_grouped: bool = false,
    crew_limit: i64 = 18,
    crew_split:i64=1,
    crew_studio:bool=true,
    studio_tick:i64= -1,
    studio_reset:i64= -1,
    studio_scenes:StudioScene[4]=[StudioScene {..};4],
    play_reports:PlayReport[5]=[PlayReport {..};5],
    scene_refresh:i64=0,
    play_links:PlayLink[>..<],
    play_marks:PlayMark[>..<],
    play_poll_at:i64=0,
    play_serial:i64=0,
    play_selected:i64= -1,
    play_inbox:bool=false,
    studio_targets:StudioTarget[>..<],
    studio_detail:i64[4]=[-1;4],
    studio_edit:StudioEdit=StudioEdit {..},
    studio_menu:i64= -1,
    studio_page:i64=0,
    studio_selected:i64[4]=[-1;4],
    studio_project:i64[4]=[-1;4],
    studio_limits:i64[4]=[6;4],
    crew_projects:i64[4]=[-1;4],
    crew_sessions:i64[4]=[-1;4],
    settings_origin: TopView = TopView.Workspace,
    settings_section: SettingsSection = SettingsSection.General,
    split_layout: SplitLayout = SplitLayout.Single,
    active_project_id: i64 = -1,
    active_worktree_id: i64 = -1,
    game_project:bool=false,
    focused_group: i64 = 0,
    active_tab_g0: i64 = -1,
    active_tab_g1: i64 = -1,
    active_tab_g2: i64 = -1,
    extra_tabs: i64[PANE_LIMIT] = [-1;PANE_LIMIT],
    nested_focus: i64 = 0,
    pane_tree: PaneTree = PaneTree { .. },
    plan: PanePlan = PanePlan { .. },
    drag_terminal_tab: i64 = -1,
    drag_cut: i64 = -1,
    changes_page: i64 = 0,
    changes_folded: bool = false,
    reset_changes_scroll: bool = false,
    review: Review = Review { .. },
    attachments:Attachment[>..<],
    file_view:FileView=FileView {..},
    file_job:FileJob=FileJob {..},
    file_issues:FileIssue[>..<],
    file_serial:i64=0,
    file_retired:i64[>..<],
    file_picker:bool=false,
    file_pick_owner:i64= -1,
    file_reveal:i64= -1,
    file_hover:i64= -1,
    picture_job: PictureJob = PictureJob { .. },
    picture_serial: i64 = 0,
    picture_retired: i64[>..<],
    picture_bytes: i64 = 0,
    parts: ReviewPart[>..<],
    review_patch: u8[>..<],
    review_batch:i64[>..<],
    diff_page: i64 = 0,
    reset_diff_scroll: bool = false,
    diff_bytes: u8[>..<],
    active_diff_file: i64 = 0,
    diff_side_by_side: bool = false,
    diff_annotating_line: i64 = -1,
    editor_file_path: Span = Span { 0, 0 },
    editor_file_dirty: bool = false,
    editor_file_lines: i64 = 0,

    // Live terminal focus (when true & Terminal pane is active, keys go straight into POSIX PTY!)
    pty_focused: bool = false,
    streams: LiveAiStream[>..<],
    terminal_layouts: TerminalLayout[>..<],
    terminals: LivePty[>..<],
    terminal_editor_key: i64 = 0,
    run_shells: bool = false,
    terminal_relayout: bool = false,
    preview_relayout: bool = false,
    terminal_sequence: i64 = 2,

    // Overlays, modals, popovers & drag state
    github_account: GitHubAccount = GitHubAccount { .. },
    github_login_open: bool = false,
    github_client_id: Span,
    github_job: GitHubJob = GitHubJob { .. },
    github_pending_token: u8[>..],
    github_device_code: u8[>..],
    github_reply: u8[>..],
    project_sets:ProjectSet[>..<]=[],
    project_members:Span[>..<]=[],
    project_options:ProjectOption[>..<],
    project_chosen:i64[>..<],
    project_rows_visible:i64[>..<],
    project_draft:ProjectDraft=ProjectDraft {..},
    create_modal_open: bool = false,
    create_selection: BranchSelection = BranchSelection { .. },
    tree_choice: TreeChoice = TreeChoice.Closed,
    tree_agent_revision: u64 = 0,
    tree_agent_base: i64 = ACT_CREATE_BACKEND_BASE,
    tree_agent_count: i64 = 0,
    tree_pointer: kgpui::Point = kgpui::Point { -1, -1 },
    tree_in_settings: bool = false,
    create_return_field: i64 = ED_NONE,
    create_base: u8[>..],
    create_pr_draft:u8[>..],
    create_branch_draft:u8[>..],
    create_refs: u8[>..],
    create_ref_list: Span[>..<],
    remove_target: i64 = -1,
    create_from_tab: CreateFromTab = CreateFromTab.Smart,
    create_project_idx: i64 = 0,
    create_backend_id: i64 = 0,
    create_advanced_open: bool = false,
    create_more: bool = false,
    wt_back: i64[>..<],
    wt_forward: i64[>..<],
    wt_history_prev: i64 = -1,
    wt_history_next: i64 = -1,
    palette_open: bool = false,
    palette_selected: i64 = 0,
    picker: Picker = Picker.All,
    composer_session: i64 = -1,
    chat_reveal:ChatReveal=ChatReveal {..},
    task_preview:TaskPreview=TaskPreview {..},
    task_motion:TaskMotion=TaskMotion {..},
    checkouts:Checkout[>..<],
    pick_moved: bool = false,
    pick_scroll: f32 = 0,
    pick_editor: i64 = 0,
    pick_replace_at: bool = false,
    pick_pty: bool = false,
    pick_revision: i64 = -1,
    pick_line: i64 = 0,
    pick_column: i64 = 1,
    pick_rows: PickRow[>..<],
    pick_bytes: u8[>..],
    index_owner: i64 = -1,
    index_next: i64 = 0,
    index_dirs: Span[>..<],
    index_files: Span[>..<],
    index_bytes: u8[>..],
    editor_dir: Span = Span { 0, 0 },
    editor_doc: i64 = -1,
    markdown: MarkdownPanel = MarkdownPanel {..},
    watch_fds: i32[>..<],
    watch_queue: i32 = -1,
    watch_next: i64 = 0,
    watch_retry: i64 = 0,
    watch_check: bool = false,
    watch_fallback: bool = false,
    watch_reset: bool = true,
    refresh_git_at: i64 = 0,
    monitor: GitMonitor = GitMonitor { .. },
    monitor_status: u8[>..<],
    monitor_work: u8[>..<],
    monitor_index: u8[>..<],
    monitor_patch: u8[>..<],
    find_doc: i64 = -1,
    find_revision: i64 = -1,
    find_content: i64 = -1,
    find_index: i64 = -1,
    matches: Span[>..<],
    show_replace: bool = false,
    find_exact: bool = false,
    review_doc: i64 = -1,
    review_action: i64 = 0,
    review_page: i64 = 0,
    review_revision: i64 = -1,
    review_rows: ReviewPair[>..<],
    review_local: i64[>..<],
    review_disk: i64[>..<],
    auto_save: bool = true,
    final_newline: bool = false,
    documents: Document[>..<],
    editor_original: u8[>..],
    editor_reveal: bool = false,
    editor_visual_lines: i64 = 0,
    floating_terminal_open: bool = false,
    model_menu: ModelMenu = ModelMenu { .. },
    permission_index: i64 = 0,
    permission_owner:i64= -1,
    permission_menu_open: bool = false,
    model_menu_open: bool = false,
    last_pop_kind: i64 = 0,
    last_removing: bool = false,
    chat_off_bottom_mask: i64 = 0,
    chat_above:f32[PANE_LIMIT]=[0.0;PANE_LIMIT],
    chat_below:f32[PANE_LIMIT]=[0.0;PANE_LIMIT],
    chat_scroll_owner:i64[PANE_LIMIT]=[-1;PANE_LIMIT],
    chat_scroll_to_end_mask: i64 = 0,
    tab_drag: kgpui::DragSession = kgpui::DragSession { .. },
    tab_drop: TabDrop = TabDrop { .. },
    visit_order: i64 = 0,
    permission_anchor: kgpui::Rect = kgpui::Rect { .. },
    model_anchor: kgpui::Rect = kgpui::Rect { .. },
    text_drag: TextDrag = TextDrag { .. },
    drag_target: DragTarget = DragTarget.None,
    drag_start_x: f32 = 0.0,
    drag_start_y: f32 = 0.0,
    drag_start_val: f32 = 0.0,
    sidebar_restore_width:f32=SIDEBAR_DEFAULT_W,
    apps_restore_ratio:f32=0,
    viewport_w: f32 = 1440.0,
    viewport_h: f32 = 900.0,

    // Real Kar store status
    kar_store_dir: Span = Span { 0, 0 },
    kar_total_chats: i64 = 0,

    // Toast notification
    toast_text: Span = Span { 0, 0 },
    toast_is_warning: bool = false,
    toast_until_ms: i64 = 0,

    // Companion / Local server state (CLI headless only, zero UI chrome)
    companion_running: bool = false,
    companion_port: i64 = 18420,
    customize_tab: i64 = 0, // 0=Plugins, 1=MCPs, 2=Skills, 3=Subagents, 4=Rules, 5=Commands, 6=Hooks
    customize_plugins: i64 = 0x1f,
    customize_mcps: i64 = 0x07,
    customize_hooks: i64 = 0x03,
    customize_rules_always: bool = true,
    customize_rules_worktree: i64 = -1,
    customize_rules_dirty: bool = false,
    customize_rules_dir:Span=Span {0,0},
    customize_rules_saved:i64= -1,
    customize_rules_discard:i64= -1,
    rules_bytes:u8[>..<]=[],
    flow:FlowState=FlowState {..},
    flow_filter:i64=0,
    flow_reveal:i64=0,
    flows:Automation[>..<],
    flow_runs:FlowRun[>..<],
    flow_jobs:FlowJob[>..<],
    companion_url: Span = Span { 0, 0 },
    companion_web_url: Span = Span { 0, 0 },
    companion_token: Span = Span { 0, 0 },
    companion_lan_mode: bool = false,
    agent_tools_enabled: bool = true,
    notifications_enabled: bool = true,
    last_event_poll_ms: i64 = 0,
    disabled_integrations: Span[>..<],
    skills: SkillEntry[>..<],
    mcp_servers: McpServerCfg[>..<],
    mcp_tools: McpToolInfo[>..<],
    integration_tree:i64= -1,
    parked_skills:ParkedIntegration<SkillEntry>[>..<],
    parked_servers:ParkedIntegration<McpServerCfg>[>..<],
    parked_tools:ParkedIntegration<McpToolInfo>[>..<],
    agent_loops: LiveAgentLoop[>..<],
    agent_loop_calls: AgentToolCall[>..<],
    agent_loop_steps: AgentStepExchange[>..<],
    orch_runs: OrchRun[>..<],
    orch_workers: OrchWorker[>..<],
    forge_cfg: ForgeConfig = ForgeConfig { .. },
    forge_items: ForgeItem[>..<],
    cli_adapters: CliAdapter[>..<],
    event_rules: EventRule[>..<],

    // Next unique IDs
    next_id: i64 = 100,

    // Active KGPUI Editor ID (actual kgpui::Editor roots live in src/editors.k)
    active_editor_id: i64 = 0,

    // Scroll handles for smooth independent scrolling per pane
    sidebar_scroll: kgpui::ScrollHandle = kgpui::scroll_handle(9001),
    sidebar_scroll_reset:bool=false,
    chat0_scroll: kgpui::ScrollHandle = kgpui::scroll_handle(9002),
    chat1_scroll: kgpui::ScrollHandle = kgpui::scroll_handle(9003),
    chat2_scroll: kgpui::ScrollHandle = kgpui::scroll_handle(9004),
    right_scroll: kgpui::ScrollHandle = kgpui::scroll_handle(9005),
    settings_scroll: kgpui::ScrollHandle = kgpui::scroll_handle(SETTINGS_BODY),
    page_scroll: kgpui::ScrollHandle = kgpui::scroll_handle(9006),
    diff_scroll: kgpui::ScrollHandle = kgpui::scroll_handle(9007),
    code_scroll: kgpui::ScrollHandle = kgpui::scroll_handle(9008),

    // Domain collections (100% REAL data from disk, Git, Kar store, POSIX PTY, and OS)
    projects: ProjectInfo[>..<],
    worktrees: WorktreeInfo[>..<],
    last_tree: Span,
    saved_layouts: SavedLayout[>..<],
    saved_shells: TerminalLayout[>..<],
    saved_tabs: SavedTab[>..<],
    sessions: SessionInfo[>..<],
    messages: ChatMsg[>..<],
    tabs: TabItem[>..<],
    diff_files: DiffFile[>..<],
    diff_lines: DiffLine[>..<],
    diff_notes: DiffNote[>..<],
    files: FileEntry[>..<],
    tree_bytes: u8[>..<],
    tree_owner: i64 = -1,
    tree_open: Span[>..<],
    tree_page: i64 = 0,
    search_bytes: u8[>..<],
    search_page: i64 = 0,
    searched: bool = false,
    grep_failed: bool = false,
    search_hits: SearchHit[>..<],
    web_retired: i64[>..<],
    web_find: i64 = -1,
    web_tabs: WebTab[>..<],
    web_profiles: WebProfile[>..<],
    web_history: WebLink[>..<],
    web_closed: WebLink[>..<],
    web_edit_target: bool = false,
    web_menu_generation: i64 = 0,
    web_enabled: bool = false,
    web_split_width:f32=0,
    web_split_ratio:f32=0,
    web_dirty: bool = false,
    web_editing: i64 = -1,
    web_check: i64 = 0,
    ports: PortEntry[>..<],
    runtimes: DetectedRuntime[>..<],
}

fn alloc_id(app: AppState&) -> i64 {
    app.next_id++;
    app.next_id
}

fn txt(app: AppState&, sp: Span) -> const u8[:] {
    if sp.len <= 0 || sp.start < 0 || sp.start + sp.len > app.arena_bytes.len { return ""; }
    app.arena_bytes[sp.start..sp.start + sp.len]
}

fn put_txt(app: AppState&, s: const u8[:]) -> Span {
    if s.len == 0 { return Span { 0, 0 }; }
    let start = app.arena_bytes.len;
    app.arena_bytes.append(s);
    Span { start, s.len }
}

fn backend_to_provider(backend_id: i64) -> ProviderKind {
    if backend_id == 0 { return ProviderKind.Anthropic; }
    if backend_id == 1 { return ProviderKind.OpenAI; }
    if backend_id == 2 { return ProviderKind.OpenRouter; }
    if backend_id == 3 { return ProviderKind.DeepSeek; }
    if backend_id == 4 { return ProviderKind.Gemini; }
    if backend_id == 5 { return ProviderKind.Ollama; }
    if backend_id == 6 { return ProviderKind.ClaudeCli; }
    if backend_id == 7 { return ProviderKind.CodexCli; }
    if backend_id == GROK_BACKEND { return ProviderKind.GrokCli; }
    ProviderKind.Anthropic
}

fn provider_to_backend(p: ProviderKind) -> i64 {
    match p {
        Anthropic => 0,
        OpenAI => 1,
        OpenRouter => 2,
        DeepSeek => 3,
        Gemini => 4,
        Ollama => 5,
        ClaudeCli => 6,
        CodexCli => 7,
        GrokCli => GROK_BACKEND,
        Shell => 0,
    }
}

fn backend_name(backend_id: i64) -> const u8[:] {
    if backend_id == 0 { return "Anthropic"; }
    if backend_id == 1 { return "OpenAI"; }
    if backend_id == 2 { return "OpenRouter"; }
    if backend_id == 3 { return "DeepSeek"; }
    if backend_id == 4 { return "Gemini"; }
    if backend_id == 5 { return "Ollama (Local)"; }
    if backend_id == 6 { return "Claude CLI"; }
    if backend_id == 7 { return "Codex CLI"; }
    if backend_id == GROK_BACKEND { return "Grok CLI"; }
    "Anthropic"
}

fn backend_default_model(backend_id: i64) -> const u8[:] {
    if backend_id == 0 { return "claude-sonnet-4-5"; }
    if backend_id == 1 { return "gpt-4.1"; }
    if backend_id == 2 { return "anthropic/claude-sonnet-4"; }
    if backend_id == 3 { return "deepseek-chat"; }
    if backend_id == 4 { return "gemini-2.5-flash"; }
    if backend_id == 5 { return "qwen2.5-coder:7b"; }
    if backend_id == 6 { return "claude-sonnet-4-5"; }
    if backend_id == 7 { return "gpt-5.2-codex"; }
    if backend_id == GROK_BACKEND { return "grok-4.6"; }
    "claude-sonnet-4-5"
}

fn provider_name(p: ProviderKind) -> const u8[:] {
    match p {
        Anthropic => "Anthropic",
        OpenAI => "OpenAI",
        OpenRouter => "OpenRouter",
        DeepSeek => "DeepSeek",
        Gemini => "Gemini",
        Ollama => "Ollama",
        ClaudeCli => "Claude CLI",
        CodexCli => "Codex CLI",
        GrokCli => backend_name(GROK_BACKEND),
        Shell => "Terminal",
    }
}

fn provider_icon(p: ProviderKind) -> i64 {
    match p {
        Anthropic => ICON_ANTHROPIC,
        ClaudeCli => ICON_CLAUDE,
        OpenAI => ICON_OPENAI,
        CodexCli => ICON_CODEX,
        GrokCli => ICON_GROK,
        OpenRouter => ICON_OPENROUTER,
        DeepSeek => ICON_DEEPSEEK,
        Gemini => ICON_GEMINI,
        Ollama => ICON_OLLAMA,
        Shell => ICON_TERMINAL,
    }
}

fn provider_color(p: ProviderKind, th: Theme) -> kgpui::Rgba {
    match p {
        Anthropic => th.ink_primary,
        ClaudeCli => th.claude_accent,
        OpenAI => th.ink_primary,
        CodexCli => if th.dark { c_rgb(0x81b9ff) } else { c_rgb(0x1769e8) },
        OpenRouter => th.ink_primary,
        DeepSeek => if th.dark { c_rgb(0x79a0ff) } else { c_rgb(0x4d6bfe) },
        Gemini => th.gemini_accent,
        Ollama => th.ink_primary,
        GrokCli => th.ink_primary,
        Shell => th.ink_muted,
    }
}

fn status_color(st: AgentStatus, th: Theme) -> kgpui::Rgba {
    match st {
        Working => th.working,
        NeedsYou => th.needs_you,
        Ready => th.ready,
        Error => th.danger,
        Idle => th.ink_faint,
    }
}

fn permission_label(p: PermissionMode, zh: bool) -> const u8[:] {
    match p {
        FullAccess => if zh { "完全权限" } else { "Full access" },
        AskBeforeEdits => if zh { "修改前询问" } else { "Ask before edits" },
        PlanOnly => if zh { "仅规划" } else { "Plan only" },
    }
}

fn tr(zh: bool, cn: const u8[:], en: const u8[:]) -> const u8[:] {
    if zh { cn } else { en }
}

fn show_toast(app: AppState&, msg: const u8[:], warning: bool, now_ms: i64) {
    app.toast_text = app.put_txt(msg);
    app.toast_is_warning = warning;
    app.toast_until_ms = now_ms + (if warning { 4500 } else { 2800 });
}

fn find_session_idx(app: AppState&, session_id: i64) -> i64 {
    for i in app.sessions.len {
        if app.sessions[i].id == session_id { return i; }
    }
    -1
}

fn find_worktree_idx(app: AppState&, wt_id: i64) -> i64 {
    for i in app.worktrees.len {
        if app.worktrees[i].id == wt_id { return i; }
    }
    -1
}

fn find_project_idx(app: AppState&, proj_id: i64) -> i64 {
    for i in app.projects.len {
        if app.projects[i].id == proj_id { return i; }
    }
    -1
}

fn find_tab_idx(app: AppState&, tab_id: i64) -> i64 {
    for i in app.tabs.len {
        if app.tabs[i].id == tab_id { return i; }
    }
    -1
}

fn active_tab_id_for_group(app: AppState&, group: i64) -> i64 {
    if group == 0 { return app.active_tab_g0; }
    if group == 1 { return app.active_tab_g1; }
    if group==2 { return app.active_tab_g2; }
    if group>=3 && group<PANE_LIMIT { return app.extra_tabs[group]; }
    -1
}

fn set_active_tab_for_group(app: AppState&, group: i64, tab_id: i64) {
    if group == 0 { app.active_tab_g0 = tab_id; }
    else if group == 1 { app.active_tab_g1 = tab_id; }
    else if group==2 { app.active_tab_g2 = tab_id; }
    else if group>=3 && group<PANE_LIMIT { app.extra_tabs[group]=tab_id; }
}

fn active_session_id(app: AppState&) -> i64 {
    let tid = active_tab_id_for_group(app, app.focused_group);
    let idx = find_tab_idx(app, tid);
    if idx >= 0 && app.tabs[idx].session_id > 0 {
        return app.tabs[idx].session_id;
    }
    for s in app.sessions {
        if s.worktree_id == app.active_worktree_id { return s.id; }
    }
    if app.sessions.len > 0 { return app.sessions[0].id; }
    -1
}

fn active_pane_is_terminal(app: AppState&) -> bool {
    if app.top_view != TopView.Workspace { return false; }
    if app.floating_terminal_open { return true; }
    let tid = active_tab_id_for_group(app, app.focused_group);
    let idx = find_tab_idx(app, tid);
    if idx >= 0 && app.tabs[idx].kind == PaneKind.Terminal { return true; }
    app.apps_panel_open && app.apps_tab == AppsTab.Terminal
}

fn any_agent_working(app: AppState&) -> bool {
    if app.streams.len > 0 { return true; }
    for s in app.sessions {
        if s.status == AgentStatus.Working { return true; }
    }
    false
}
