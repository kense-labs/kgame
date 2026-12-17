# kgame architecture

## Creating and playing a game

The desktop card and the CLI both use `src/game.k` to stage a new project in a sibling directory before moving it into place. Existing projects and personal skills take precedence over the bundled templates. Eight skill documents can be installed independently in Customize.

### Native player

In kgame 0.4.4, **Play current build** launches `Contents/Helpers/kgame-player` with the project directory. The workspace identifies a project by `game.json`, `game.k` and `run.py`. The native macOS player runs in its own process. Launching the same active game brings its window forward. Playing a game runs no project Python script and opens no terminal, browser or HTTP server.

- `src/macos/PlayWindow.swift` owns the AppKit window, input, frame clock and controls. Switching windows pauses solo play. Press Command-R to reload from disk. `PlayHistory.swift` records confirmed frames for rewind and input replay.
- `src/macos/PlayRuntime.swift` resolves a Linux guest by architecture, KX and game sources, compiler flags and binary digest. It checks the project, bundled resources and user cache. Rebuilding requires K and Zig. ARM64 builds reserve x18 for macOS. Packaging checks the compiled guest for use of that register.
- KRun executes the guest with knix. KX advances in 50 ms ticks. The native player sends at most four ticks per request and validates the returned state, goal, objects and outcome before advancing. Gameplay stops on a runtime error.
- `assets/game/genres/` defines rules for 60 genres, each playable in 2D and 3D. KX supplies spatial components and collision tests. `PlayWorld.swift` renders 3D scenes with SceneKit. Games with planar rules, such as card games, keep those rules in 3D. The five original projects still use `Play2D.swift` and `PlayFrontier.swift`.
- `PlayNetworkPeer.swift` supports two players on a LAN for eight genres. The host combines both players’ five-bit inputs and sends the tick count. Each peer runs its own guest and checks the resulting state digest. A mismatch ends the session. Online play continues when a player switches windows.

### Packaging and portable checks

`scripts/macos-kgame-app.sh` compiles the player for Apple silicon. `scripts/package-games.py` verifies and bundles the KRun distribution and both Linux guest architectures. `scripts/release-macos.sh` runs the native helper’s headless `--check` and the Python check for every starter. See the [project guide](assets/game/README.md) for requirements.

The game CLI checks and local smoke and regression automations run the bundled launcher with Python in isolated mode. In a generated project, `python3 run.py --open` locates the installed macOS player. For the five original games, the optional `python3 run.py --port 0` command serves the legacy `index.html` export on an ephemeral loopback port. It shares the KRun snapshot protocol with the native player.

## Task board

**Studio** supports one, two or four independently scoped panels. `src/crew.k` indexes Kar sessions, streams, approvals, worktree checkouts and orchestration runs. A project panel covers that project’s worktrees. A conversation panel follows recorded parent links to include the selected session and its delegated descendants. Restored workers bind by persisted chat identity. A later follow-up keeps the original batch outcome intact.

`src/ui/studio.k` tracks panel choices and resolves card actions against the displayed item’s identity when statuses reorder the list. `src/ui/studio_flow.k` groups delegated work by run or batch and independent chats by worktree. `src/paint.k` draws the KUI connectors from measured card layout. Running branches animate while the window is focused and Reduce Motion is off. `src/ui/studio_inspector.k` displays available metrics and a bounded activity trace. Detached workers retain their summaries without a chat link.

The **Status** and **Team** views open the corresponding Studio inspector. Studio follows subsequent turns while the original batch view retains the first task outcome. The Studio editor has its own input, IME and draft state. The chat composer, active worktree and selected chat stay in place. `src/studio_tasks.k` binds review to the project, worktree, model, endpoint, permission and revision. `src/studio_send.k` verifies the stored chat before reserving a turn. Running Codex sessions accept one in-flight steer until acknowledged. Project-owned batches can use isolated checkouts without creating an empty parent chat.

## Module layout

| Layer | Files | Responsibility |
|---|---|---|
| Core and tokens | `src/theme.k`, `src/motion.k`, `src/fonts.k`, `src/icons.k` | Orca-inspired geometry, Codex-inspired dark/light tokens, critically damped KGPUI springs, native font and icon atlas setup |
| State and editing | `src/model.k`, `src/models.k`, `src/tab_groups.k`, `src/pane_tree.k`, `src/terminal_splits.k`, `src/navigation.k`, `src/editors.k`, `src/persistence.k` | `AppState`, contiguous text arena, KGPUI editors with IME and undo/redo, atomic `~/.kwrok` state persistence |
| New tab | `src/new_tab.k`, `src/ui/new_tab_menu.k` | Pane-local search, open-document deduplication, worktree history snapshots, action ordering and shortcuts |
| Review | `src/review.k`, `src/ui/review.k`, `src/ui/diff_editor_view.k` | Git patch sections, inline comments, session choice, syntax painting and change navigation |
| Document editing | `src/disk.k`, `src/syntax.k`, `src/preview.k`, `src/find.k`, `src/ui/disk_review.k` | Darwin file events, autosave, conflict review, syntax colors and literal find/replace at KGPUI grapheme boundaries |
| Kar and workspace engine | `src/kar/store.k`, `src/kar/providers.k`, `src/kar/pty.k`, `src/kar/terminals.k`, `src/kar/git_workspace.k`, `src/kar/git_monitor.k` | Kar turn storage, provider/SSE and CLI streaming, real POSIX PTY, Git worktrees/diffs/commits, file search, ports, and Companion HTTP server |
| KGPUI shell | `src/paint.k`, `src/actions.k`, `src/ui/*.k` | Left worktree sidebar, tabbed chat/terminal/diff/editor/browser panes, right Files/Search/Source Control/Ports sidebar, Tasks, Automations, Worktrees, Mobile, Settings, overlays and status bar |
| Browser | `src/browser.k`, `src/webkit.k`, `src/ui/browser_view.k` | Per-worktree browsing, native WebKit lifecycle, KGPUI controls, history and URL restoration |
| Native host | `src/app.k`, `src/macos_native.k`, `src/png.k`, `kgame.k`, `main.k` | Native Metal host, macOS titlebar/menu/OpenPanel integration, keyboard shortcuts, live resize, PNG screenshots and CLI entry points |
| Verification | `tests/browser_test.k`, `tests/navigation_test.k`, `tests/editor_test.k`, `tests/kar_store_test.k`, `tests/pty_test.k`, `tests/providers_git_test.k`, `tests/motion_ui_gpu_test.k` | Persistence, PTY, provider/Git/Companion, spring, responsive layout and headless Metal rendering checks |

## Workspace state

- `FontBook` owns system font bytes and decoded family names for the lifetime of the faces. KGPUI selects available regular, medium and semibold faces within each fallback family. The editor and terminal keep a separate monospace stack.
- Single-line editors use shaped grapheme advances for horizontal scrolling, selection and pointer hits. Multiline composers keep wrapping.
- The new-tab menu snapshots the current worktree’s in-memory history on open. Incremental indexing can reorder results without changing a history action’s destination. Version 7 stores the order, visibility and five optional Control shortcuts, excluding search text and history.
- The picker indexes regular files incrementally. Its result rows carry domain actions, so ranking changes do not change the selected command. Directory listings, search hits and Git diff lines have separate reusable byte buffers.
- Each document is keyed by worktree directory and relative path. The active KGPUI editor owns input and IME state. Other visible editors render independent, scrollable snapshots. Switching restores the selection and any draft, and saving compares the last disk snapshot before replacing the file.
- A nonblocking Darwin `kqueue` watches the active root, expanded directories and loaded open files. The host drains events every 150 ms and uses a two-second fallback when subscriptions fail. It refreshes clean buffers, pauses writes on conflicts and compares the reviewed bytes again before overwrite. Autosave defaults to 1.2 seconds of inactivity or editor blur. Final newline insertion is opt-in.
- Watched changes and autosaves schedule asynchronous Git status and diff statistics. Results reuse known paths, keep the selected file by path and refresh the current patch when visible. Direct Git commands remain synchronous.
- Syntax styles cache one byte per source byte by revision and grammar. KGPUI lays out graphemes and draws visible rows. Find uses a literal linear-time scan with optional ASCII case folding. Replace All makes one undo entry.
- A new chat centers the composer when space permits. On the first prompt a session-scoped KGPUI spring moves it below the transcript. Existing conversations, short panes and reduced motion skip the transition.
- Each chat has a draft, selection and model choice. Live requests use separate process handles, temporary files, stream buffers and Kar reservations. Messages are addressed by ID so a rollback in a different chat cannot redirect output. A pending turn blocks new writes to its chat.
- Each terminal pane and worktree drawer owns a separate nonblocking zsh PTY. `src/terminal_splits.k` uses a second tree inside a terminal tab and maps each leaf to a stable shell key. The original shell starts with the tab ID. After it closes, the other shells keep their keys and processes. A header drag transfers the shell key to a fresh tab ID. The source tree and the detached tab each own their remaining shells exclusively. Each tab supports up to 32 shells. A constrained window shows the selected shell in the last available slot when needed. KGPUI measures the output viewport and passes row and column counts to Darwin through the system libffi adapter. Scrollback is bounded at 2,048 logical rows per shell. KGPUI draws only the visible rows and uses a dedicated monospace glyph cache range for terminal and code text.
- Layout is a binary tree encoded by a sequence of cuts. Cut *i* splits an existing leaf *g* and gives its new sibling index *i*. The first child retains *g*. A reverse pass computes minimum subtree sizes, then a forward pass assigns frames and divider positions. The planner folds a suffix of cuts to fit smaller windows, leaving the stored ratios intact. All four presets use the same planner. Each active worktree has at most 32 pane groups.
- The previous custom tree survives preset switches. A merge removes the last cut that created or subdivided the chosen leaf, then remaps the surviving group indices. Tabs retain their process, document and session IDs. Parked files use independent, recyclable KGPUI row, grapheme, glyph and syntax caches keyed by draft revision, language and wrap width.
- The host routes drag events to KGPUI drag sessions. Worktrees own selected tabs, focus, split mode and divider ratios. Version 7 of `~/.kwrok/state.json` records layouts using worktree paths, Kar chat IDs and relative document paths. It excludes drafts, terminal output, process IDs and commands. A terminal tab stores only its inner cuts and focused index in addition to normal tab metadata. A restored terminal starts a new shell on demand. Pin state and requested tab references survive normal restarts. The jump picker resolves a copied reference against loaded tabs. Version 4 presets and version 5–6 layouts remain readable. Invalid split histories are discarded before loading tabs.
- Settings stores defaults and per-provider models and endpoints in `~/.kwrok/providers.json`. An older single endpoint is assigned only to the selected compatible provider. Each Kar chat restores the last recorded provider and model. A pending selection in `model.json` applies only at the recorded turn number. Switching providers clears the previous CLI thread. The separate `preferences.json` preserves local command permissions and the empty chat title independently of the turn count.

- Each browser tab owns a WKWebView. KGPUI positions the native view from the clipped pane bounds in logical points and renders a cached snapshot while overlays take input. Only the visible tabs of the current worktree have native surfaces on screen. Browser views use a nonpersistent website data store per worktree. Closing a tab detaches the view, cancels outstanding navigation and retires the corresponding GPU asset.
- The native browser integration test uses a hidden SDL window and an ephemeral loopback HTTP listener. It exercises native navigation, page search, two independent website data stores and HTML file access. Set `KGAME_WEB_TEST_PNG` to an output path to save the Metal composition with a WebKit snapshot.

## Review state

The combined view reuses the worktree status index. Its bounded loader reads one nonblocking Git process at a time and cancels it on a worktree, batch or mode change. Index and worktree patches have separate spans. Cursor navigation uses layout bounds before clipping so an off-screen hunk can be revealed. The renderer paints visible grapheme runs with the monospace stack. Note keys include the worktree, path, patch source, side and line. The recipient picker snapshots note IDs, filters sessions by worktree and rechecks membership before starting a turn.

## Current scope

The pane kinds are Chat, Terminal, Diff, Editor and Browser. Browser rendering uses macOS WebKit through K bindings. Chromium extensions, persistent browser profiles and Design Mode remain outside the implemented set. Tests exercise protocol parsers and concurrent local fixture processes with split output, cancellation, failures and storage conflicts. A live remote stream still requires a configured provider key or an installed local CLI.

KGPUI and the custom Metal painter render the workspace and browser controls. Website content uses macOS WKWebView, loaded on demand. The app ships no Rust, Electron or bundled Chromium runtime.

The task board reads local Kar activity. Automations can run scheduled checks and agent tasks while the application is open. Companion exposes local HTTP status. Remote agent control is not implemented.
