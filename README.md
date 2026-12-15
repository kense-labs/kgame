# Kwork v0.3.0

Kwork is a macOS workbench written in [K](https://kense.ai) with [KGPUI](vendor/kgpui) and Metal. It combines Kar chat history, an interactive zsh terminal, Git worktrees, source control, a text editor and per-worktree browser tabs.

## GitHub sign-in

Use the account menu at the bottom of the sidebar to sign in with a local GitHub credential or a personal access token. For browser sign-in, enable Device Flow on your GitHub OAuth app. Select **Set up browser sign-in** in the login dialog and enter the public Client ID. You can also configure it through `KWORK_GITHUB_CLIENT_ID` or `~/.kwrok/github_client_id`. See [data storage and network access](KWORK_DATA.md) and the [Chinese setup guide](GITHUB_LOGIN.zh.md). Model providers use their own credentials.

## Navigation and editing

A new chat opens with the composer centered. Use **⋯** to split a pane, start a conversation or fork a chat. On wide windows, open Files, Changes, Terminal, Browser or Side chat directly from the conversation. Switch the sidebar with ⌘B and the Apps panel with ⌘⌥B. Scrolling up pauses automatic following while replies arrive.

**Fork chat here** copies the conversation through the selected reply. Removing turns from the chat UI keeps workspace files intact. An explicit `/rollback` command can also restore files from a checkpoint.

Return sends a message. Shift+Return adds a line. To use ⌘Return to send, click **+** and search for **Chat settings**. Follow-ups start in one row and expand as you type. Newlines inside a fenced code block stay in the draft.

Click **+** to choose Plan, Debug, Multitask or Ask, attach files or search the configured MCP servers. Click Manage to open MCP settings. Ask keeps the current request read-only even if you change modes while a reply is in progress. Debug focuses on the cause of a problem and respects the current permissions. Search the menu for **Mention file**, **Permission mode** or **Switch worktree**.

The microphone button starts on-device dictation. Use ⇧⌘Space to toggle or hold Control+M. Stop or Esc keeps the text. Cancel discards it. Send waits for the final transcript. The wave button opens voice chat. Check the displayed model and press **Start call** to start listening. Sending shares text with that model. Replies are read aloud using an installed system voice. Unmute to speak again. The voice panel and Chat settings share voice, speed and language choices.

The microphone requires a signed app bundle with usage descriptions, macOS 27 or later, microphone and speech recognition permissions, and local recognition support for the selected language. A recording ends after 55 seconds at most. Changing chats cancels capture. Audio is processed on this Mac.

In a new chat, click the project name to choose a workspace or the Git branch name to search local branches. Selecting a branch opens its existing worktree or creates an isolated worktree, keeping edits in the original directory. Press ⌘, to open settings and Esc to go back.

Click the model name, then hover over or select **Model** to search by provider or model ID. Auto uses the model configured for the default provider. A manual selection shows the actual ID. Use ↑/↓ and Return to select and Esc to go back. Edit the ID for this chat using the pencil in search results or ⌘↵ on a model. **More models** opens model settings. Availability reflects local configuration and CLI detection. The provider determines account access.

Use **+** on a tab strip to search the current worktree’s tabs, files, browsing history and agents. Type `src/navigation.k:120` to jump to a line. Open documents keep their drafts and original tabs. Enter a URL or prefix a query with `?` for a DuckDuckGo search. Multiword queries may also put web search first. Matching stays local until you press Return or click a result. Escape restores focus.

The gear lets you reorder or hide the five shortcuts. Hidden actions remain searchable. Click a key slot to cycle through available Control–1 to Control–5 bindings and unassigned. The terminal keeps its own input, and macOS desktop shortcuts may intercept these keys.

| Shortcut | Action |
|---|---|
| ⌘O | Open a local folder |
| ⌘P | Find a file by name or path. Append a location such as `src/navigation.k:120:3` |
| ⌘J | Jump to a worktree, session or tab |
| ⌘K | Search commands and workspace items, or settings while in Settings |
| ⌘T | Open a browser tab in the browser or a zsh tab elsewhere |
| ⌘⌥B / ⇧⌘B | Toggle the Apps panel |
| ⌘L / ⌘F | Select the address / find text in the page |
| ⌘[ / ⌘] | Back / forward |
| ⌘R / ⇧⌘R | Reload / reload from origin |
| ⇧⌘T | Reopen the last browser tab closed in this worktree |
| ⌘⌥T | Open a new AI chat tab |
| ⌘D / ⇧⌘D | Split the focused terminal to the right or below |
| ⌘W | Close an unpinned tab and its shells. Keep the last chat in each pane open |
| ⌘⇧[ / ⌘⇧] | Select the previous or next tab in this group |
| ⌘⌥[ / ⌘⌥] | Cycle through tabs of the same kind |
| Ctrl+Tab | Return to the most recently visited visible tab |
| ⌘⌥A or ⌘⌥J | Toggle the floating terminal |
| ⌘1 through ⌘4 | Choose single, horizontal, vertical or three-pane layout when space permits |
| ⌘5 | Restore the last custom split layout |
| / | Find an agent, session, terminal or file in an empty pane |
| ⌘⌥W | Close the current worktree’s file tabs, keeping unsaved edits open |
| ⌘F / ⌘⌥F | Find or replace in the current file. A short, single-line selection seeds the query |
| ⌘G / ⌘⇧G | Next or previous match. Escape closes the find bar |
| ⌘S | Save the current editor buffer |

Drag tabs to reorder them or move them between groups. Drop near the right or bottom edge of any pane to split again. Escape cancels a drag. The **+** menu also lets you split a pane or merge it with its neighbor while keeping both sets of tabs. Double-click a divider to reset its ratio. Each worktree supports up to 32 groups. Newer splits temporarily fold when the window becomes too small and reappear when it grows.

Right-click a tab to pin it, unpin it or copy its ID. Paste the ID into ⌘J to jump to a loaded tab. File tabs also offer full and relative paths. Pins prevent dragging or individually closing a tab. ⌘⌥W still closes saved file tabs.

Right-click a terminal tab or use the split controls in a terminal header to start up to 32 independent shells in one tab. New shells inherit the current directory when available. Drag a pane’s PID or directory to the tab bar to detach the shell without restarting it. Escape cancels the drag. Drag a divider to resize or double-click to reset it. Maximize one terminal temporarily or use the numbered button to cycle through folded panes. The × in a terminal header closes only that shell.

Choose **+ → Browser** to open a website, a numeric localhost port, or a worktree-relative HTML path. Pressing Return on plain text or a query prefixed with `?` searches DuckDuckGo. Suggestions come from local worktree history. The start page suggests development servers by process name and port. The Ports inspector shows up to 12 TCP listeners. Opening one attempts HTTP. HTML previews use the saved file and restrict WebKit read access to that file. For sites with sibling assets, use a local development server.

Browser tabs share an ephemeral WebKit data store within each worktree. Switching worktrees keeps live pages in memory. Normal shutdown records the URL without its query or fragment, or the relative HTML path. Paths can themselves contain private information. The layout file excludes cookies, drafts and browsing history.

Each worktree remembers its layout across normal restarts. Reopened terminals start fresh shells without replaying commands. Chats can stream concurrently and have independent stop controls. Each chat keeps its provider, model and local command permissions across restarts. With **Ask before running** selected, Kwork asks for confirmation before running `/sh`, `/git`, `/check`, `/test`, `/adapter`, `/mcp call`, `/mcp refresh` or starting a task with `/orch`. A one-time approval applies only to that request. Child tasks inherit the parent chat’s permission limits.

Press ⌘N to create a worktree. Choose an available local branch under **Branch** to check it out directly. For a new branch, use **Branch from** to search local branches, choose a cached remote-tracking ref or paste a commit SHA. The default is the selected project’s HEAD. Local PR resolves an existing `refs/pull/<number>/head`. Kwork does not fetch missing refs.

An initial message is sent only when the field is expanded and contains text. **Create more** keeps the project and agent selection. The worktree list groups checkouts by project. Removing a worktree requires confirmation, closes its terminals and keeps its Git branch and chat history.

Type `@` to filter workspace files, or choose **+ → Mention file**. Select a file to insert a clickable reference. The prompt contains its relative path. Mentioning a file does not automatically attach its contents.

Use **+ → Attach** to select one or more files in the macOS file picker. To search the repository, type **Attach project file** in the **+** menu. You can also drop files on the composer. Paste an image with ⌘V. Click a thumbnail to preview it, use the arrow keys to switch attachments and press Esc to close. A message accepts up to eight files totaling 12 MiB. Text files must be UTF-8 and at most 128 KiB each. Images use the first frame, scaled down if necessary and converted to PNG. If image support is unknown, choose a vision model. Attachments are unavailable for multitask, voice calls and slash commands.

Drafts, attachments and unsaved edits stay in memory between tabs. Kar does not restore attachments on restart. A provider or CLI may retain content you send.

`/read` previews up to 2,200 bytes of a regular text file inside the current worktree. Local commands and their results stay visible in chat and are excluded from subsequent HTTP chat requests.

The editor opens regular UTF-8 files up to 4 MiB inside the workspace. It highlights common source formats and supports literal in-file searches with optional ASCII case matching. Replace All can be undone in one step.

Autosave runs after 1.2 seconds of inactivity or when leaving the editor. Settings → Appearance lets you disable autosave or enable a final newline on save. The editor preserves LF or CRLF. External changes reload clean buffers. If local edits conflict with changes on disk, saving pauses so you can compare versions, keep editing, reload or overwrite. Resolve conflicts and save any remaining edits before quitting.

Files uses natural sorting and watches the active worktree root, expanded directories and open files for changes. Search performs a case-insensitive literal search using Git and includes untracked files that pass its ignore rules. Changes, files, search results and long diffs have page controls. The branch in the status bar opens the local changes page.


## Review changes

After a reply, the chat shows changes in your current worktree, including your own edits. Click a filename to open its diff, or **Review** to see all changes. The card previews up to four files and switches to a summary in small panes. Save or cancel a pending review note before changing files or worktrees. Git refresh waits while you type.

Each worktree keeps its own commit message and selection until Kwork closes. Commit or clear the message before removing its worktree.

Click the diff icon beside **Changes** or choose **View all** from a file diff. Staged and working-tree edits to the same path appear separately. Click a header to fold it, a filename to open the working copy, the expand icon for a single-file diff, or the globe to preview saved HTML in a right split.

- Use F7 and Shift+F7 to navigate changes. Drag the file-tree divider or click it and use the arrow keys. Shift increases the step. Double-click resets the width.
- The actions menu controls side-by-side layout, line numbers, whitespace, context folding and word wrap. Wrap shares a preference with Appearance. Narrow panes temporarily use one column. Lines above 16 KiB scroll horizontally.
- Click a line to select it. Press C or click the plus in its gutter to add a note. Command-click opens the working copy at that line. Return saves, Shift+Return inserts a newline and Escape cancels. **Send notes** opens a recipient picker. The combined view includes unresolved notes on all changed files in this worktree. Single-file review includes only the active file. Sent notes stay in the batch until resolved. Saved notes are stored locally per worktree and restored after restart.
- Combined view loads eight files at a time, with 36 patch lines per section page. Single-file mode shows 160 lines per page. Combined patches over 16 MiB or past the loading deadline show an error. Untracked text previews support UTF-8 up to 4 MiB.
- Compare images using Split, Swipe or Overlay. Double-click the divider or opacity slider to reset. Staged images compare HEAD with the index. Unstaged images compare the index with the working copy. Image tabs are read-only. Previews accept files up to 16 MiB and show the first frame.

## Multitask and planning

Choose **Multitask** on a new chat or type `/multitask`. Enter up to eight tasks, one per line. Blank lines are ignored. The send arrow opens a preview. **Start tasks** sends each line separately to the selected model. Editing or leaving the mode retains the draft. If a launch fails, unsent lines remain in the composer.

Tasks run in separate Kar chats and share a worktree by default. To avoid conflicting edits, choose a separate worktree for each task in the preview. Background CLI tasks that require interactive approval start in read-only mode when they cannot prompt. Open each chat or stop its first turn from the group card. Child chats persist across restarts. The group card and mode last for the current app session.

**Plan an idea** starts a planning draft. Click **Plan** to focus the editor or × to exit. Planning blocks local shell and build commands and requests read-only tools from supported CLI providers. Manage the saved session policy under **This Mac**. If you selected **Plan only**, it continues to block commands and batch launches after you close the draft tag.

## Automations

Open **Automations**, choose a template or **New automation**, and select a worktree. Schedules start paused. Run one manually or enable hourly, daily, weekday or weekly runs. Kwork checks local time while open and skips missed runs. Search by name, path or model and filter by status.

- **Git status** and **Diff summary** run read-only checks locally. The summary includes staged and unstaged changes. **Agent task** opens a new chat and sends its prompt to the selected model or CLI on every run. A remote provider can receive this data.
- `~/.kwrok/automations.json` stores up to 64 automations and 64 recent runs in plain text with owner-only permissions. It includes worktree paths, prompts, model IDs and Git previews up to 4,096 bytes. Deleting a schedule keeps its run history and separate Kar chats, stored by default in `~/.kar-k/k-v1/`. Keep secrets out of prompts.

## Architecture (100% Pure K)
- **`src/kar/store.k`** — Crash-safe `kar.k` persistence engine (`~/.kar-k/k-v1/chat-<id>/0,1,2...`), POSIX `flock`, exponential+binary `kar_last_turn`, atomic `pending -> completed / acknowledged`, turn checkpoint rollback, and `~/.kwrok/providers.json` + `~/.kwrok/projects.json`.
- **`src/kar/pty.k`, `src/kar/terminals.k` and `src/terminal_splits.k`** manage independent macOS `forkpty` sessions, nonblocking I/O, grid resizing, keyboard input and 2,048 lines of scrollback. Basic ANSI sequences work. Full-screen terminal applications have limited support.
- **`src/kar/providers.k`** — Real HTTPS/SSE & NDJSON streaming AI engine (Anthropic Messages, OpenAI, OpenRouter, DeepSeek with `reasoning_content`, Google Gemini, local Ollama auto-probe) + local Agent CLI discovery (`claude`, `codex`) + built-in offline pure-K workspace tools (`/sh`, `/read`, `/grep`, `/git`, `/diff`, `/check`, `/rollback`, `/help`) honoring `Full access` / `Ask before edits` / `Plan only`.
- **`src/kar/git_workspace.k`** — Real multi-repo Git engine (`git worktree list --porcelain`, `worktree add/remove`, `status`/`diff`/`stage`/`commit`, `git grep` search, live editable Code Editor with `⌘S` save-to-disk, `lsof` listening ports, local Companion TCP HTTP server).
- **`src/macos_native.k`** — True native macOS AppKit chrome via KGPUI v1.0.0 `macos` FFI: `NSWindowStyleMaskFullSizeContentView` unified 44pt titlebar with integrated traffic lights, synced Dark/Light `NSAppearance`, native Application Menu Bar (`MenuHost`), native `NSOpenPanel` folder picker (`⌘O`), and smooth window dragging.
- **`src/ui/*.k` + `src/motion.k`** — Responsive breakpoints (`820×540` to `4K 3840×2160`), combined diffs with inline notes, and KGPUI v1.0.0 critically-damped springs.

## Build, Test & Install
```bash
make test      # Runs all K suites, including Kar, GitHub sign-in, IME and Metal
make cli-test  # Checks Kar CLI history, forks, rollback, merge conflicts and recovery
make desktop-test  # Runs Agent Desktop against an isolated KworkReview bundle
make app       # Build and sign target/Kwork.app
make install   # Builds -O2 release binary, packages & signs /Applications/Kwork.app
open /Applications/Kwork.app
```

The [desktop suite](tests/desktop_suite.k) exercises workspaces, chat turns, the composer, attachments, parallel tasks, worktrees, automations and the workbench. See the [isolated test setup](ORCA_ALIGNMENT.zh.md#复测) before running it.
