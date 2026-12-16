# Kwork v0.3.3

Kwork is a macOS workbench written in [K](https://kense.ai) with [KGPUI](vendor/kgpui) and Metal. It combines Kar chat history, an interactive zsh terminal, Git worktrees, source control, a text editor and per-worktree browser tabs.

After the first message, use the ring below the composer to inspect the local context estimate. Select a category to view its description in the report. The chart shows the composition of known text, using roughly one token per four UTF-8 bytes. Images and private CLI history are excluded. Percentages require a known context capacity.

Open supported documents such as PDFs or Office files from Files to view them in a separate macOS Quick Look window. Preview support depends on the system and file format.

## GitHub sign-in

Use the account menu at the bottom of the sidebar to sign in with a local GitHub credential or a personal access token. For browser sign-in, enable Device Flow on your GitHub OAuth app. Select **Set up browser sign-in** in the login dialog and enter the public Client ID. You can also configure it through `KWORK_GITHUB_CLIENT_ID` or `~/.kwrok/github_client_id`. See [data storage and network access](KWORK_DATA.md) and the [Chinese setup guide](GITHUB_LOGIN.zh.md). Model providers use their own credentials.

Packaging accepts an explicit `KSTUDIO_APP` or looks for a matching release under the sibling Kstudio checkout, then its `target/KStudio.app`. Pin the version and executable digest with `KSTUDIO_VERSION` and `KSTUDIO_SHA256`. The nested app is in `Contents/Helpers`, with a receipt at `Contents/Resources/KStudio-build.txt`.

## Navigation and editing

A new chat opens with the composer centered. Use **⋯** to split a pane down or right. Choose **Edit in IDE** or press ⇧⌘N to open the active worktree in the bundled KStudio window. After switching projects or branches, the command opens the newly selected directory. On wide windows, open Files, Changes, Terminal, Browser, Canvas or Side chat directly from the conversation. Switch the sidebar with ⌘B and the Apps panel with ⌘⌥B. Scrolling up pauses automatic following while replies arrive.

Type `/` in an empty chat draft to search commands and enabled skills for this workspace. Selecting a skill fills in `/skill name` for review. Sending it displays the skill document locally. Choose `/canvas` to prepare a document or `/create-rule` to open the current worktree’s rule editor. Opening the editor preserves unsaved changes.

**New canvas** adds a Canvas label to your current draft. Click the label to cancel it. When you send a topic, Kwork asks the selected model for a Markdown document. You can search completed canvases from chats in this worktree, preview them in read-only mode and return to the original chat. Toggle the canvas list in the upper right and drag its divider to resize it. Removing a canvas from the list keeps the conversation intact.

Expand **Explored** to see which files were read. Click a linked Markdown filename to preview the document in Files or switch to its source. Collapse **Worked for** to keep the final answer visible. Copying the answer skips the earlier progress text.

Use the controls below a reply to rate it, react, copy, fork or quote it. Ratings and emoji last for the current window. Right-click a prompt to copy its text. When a Kar record is available, you can also copy its local request ID (chat ID and turn number) and agent ID (chat ID).

In Settings, open **General** for editor, terminal and keyboard preferences, or **Chat** for voice controls. **Code Intelligence** lets you refresh the local file index and open project settings. **Plans & Usage** totals the tokens for loaded chats in this worktree, including estimates. Check your provider for billing and quota information.

**Fork chat here** copies the conversation through the selected reply. Removing turns from the chat UI keeps workspace files intact. An explicit `/rollback` command can also restore files from a checkpoint.

Return sends a message. Shift+Return adds a line. To use ⌘Return to send, click **+** and search for **Chat settings**. Follow-ups start in one row and expand as you type. Newlines inside a fenced code block stay in the draft.

Click **+** to choose Plan, Debug, Multitask or Ask, attach files or search the configured MCP servers. Click Manage to open MCP settings. Ask keeps the current request read-only even if you change modes while a reply is in progress. Debug focuses on the cause of a problem and respects the current permissions. Search the menu for **Mention file**, **Permission mode** or **Switch worktree**.

The microphone button starts on-device dictation. Use ⇧⌘Space to toggle or hold Control+M. Stop or Esc keeps the text. Cancel discards it. Send waits for the final transcript. The wave button opens voice chat. Check the displayed model and press **Start call** to start listening. A pause in the call sends the final transcript to the displayed model. Listening resumes after the spoken reply. Muting, changing chats or leaving the window stops continuous listening. The voice panel and Chat settings share voice, speed and language choices.

The microphone requires a signed app bundle with usage descriptions, macOS 27 or later, microphone and speech recognition permissions, and local recognition support for the selected language. A recording ends after 55 seconds at most. Changing chats cancels capture. Audio is processed on this Mac.

Use **New Project** in the sidebar to create a named Kar chat. Under **Workspace**, search local folders or, while signed in, up to 200 recently updated repositories available to your GitHub account. **Add repository** opens the local folder picker. Turn on **Select multiple** to choose several folders, then press Esc to return. The first folder owns the conversation. Expand the project to switch folders. **Empty workspace** creates a dedicated local folder. Remote repositories download only when you confirm creation. These workspaces run locally.

In a new chat, click the project name to choose a workspace or the Git branch name to search local branches. Selecting a branch opens its existing worktree or creates an isolated worktree, keeping edits in the original directory. Press ⌘, to open settings and Esc to go back.

Click the model name, then hover over or select **Model** to search configured models by provider, display name or ID. New chats show the model they use. If none is available, click **Select model** to set one up. If you have no saved default and the current provider is unavailable, an empty chat can use the only CLI you enabled once it passes the sign-in check. Changing the default preserves existing conversations and drafts. Requests use the original ID behind the display name. Use ↑/↓ and Return to select, Esc to go back and ⌘↵ to edit the ID for this chat.

Use **Settings → Models** to search, enable and hide configured models. Choose the default for new chats and the Explore agent. Refresh queries authorized CLIs. Enter the exact model ID and service endpoint for a custom API.

Click the model name to adjust Effort, Context or Fast where supported by the CLI and model. Kwork remembers the choices separately for each provider and model and applies them to the next request. Fast may incur additional usage charges. Hovering a model never opens its ID editor.

Use `/goal objective --budget 10000` to retain an objective across turns. The optional token budget is checked after each model request. Use `/goal status`, `/goal pause`, `/goal resume` or `/goal complete` to manage the goal.

Use `/plan request` or Shift+Tab for a read-only plan. Review the proposal before starting a local build with your workspace's current permissions. When an active Codex turn accepts steering, type a plain-text adjustment and press Enter. Kwork keeps your draft until Codex acknowledges the change.

**More models** opens model settings. Choose **Install and sign in** for Claude Code, Codex or Grok Build. No vendor CLI is bundled or downloaded on first launch. The selected native CLI is verified and installed under `~/.kwrok` without modifying your PATH. **Terminal CLIs** offers separate installs for Gemini, OpenCode, GitHub Copilot, Qwen Code, Pi and Kilo with a private Node.js runtime shared on first use. Aider and Cursor Agent have installation guides. Open these tools in their own terminal to sign in and select a model, or use `/adapter <id> <prompt>` after setup. Only native chat providers appear in the model picker. Leaving model settings during the download skips automatic sign-in. You can also sign in with an existing installation. If you signed in from Terminal, click **Enable** to choose a model. Kwork rechecks sign-in on launch. To change the default, select the provider and save. CLI authorization is separate from GitHub sign-in. The provider determines model access.

Choose **Update** beside the version in General to check stable GitHub releases. When an update is available the button opens its release page. You can switch off automatic checks and automatic CLI upgrades independently. Kwork only upgrades enabled CLIs it manages. Downloaded binaries must pass integrity and vendor signature checks before activation on restart. Manage external installations using their original installer.

In **Customize → Kwork Marketplace**, open a plugin to review its pinned `SKILL.md` documents. Confirm installation to save the reviewed skills under `~/.kwrok/skills/`. **Load into chat** fills an empty draft with the selected skill command. You decide when to send it. External listings are a separate directory. Scripts and other dependencies require separate setup.

In **Customize → Manage → MCP**, choose a preset or paste a single server definition in a `mcpServers` JSON object. Confirm installation, then click **Connect** to start the command or contact the HTTP server and list its tools. Imports support `command` with `args`, or `url` with `headers`. They do not support `env` or OAuth. Enable the local MCP server in Figma before connecting to Figma Desktop.

In **Customize → Manage**, filter by global or project scope and select a row to jump to its skill or MCP server. Choose **Edit** to enable or disable individual integrations. Kwork stores these choices locally and leaves source files intact. Disabling a global integration affects every worktree. If a server is disabled in its source file, enable it there first. After enabling a server, use **Connect** on its row in the MCP tab to load its tools.

Choose **Add marketplace → Choose folder** and select a root containing `.grok-plugin/marketplace.json` and `.grok-plugin/plugin-index.json`. Kwork supports version 1 indexes with local plugins or GitHub plugins pinned to a commit. Filter the saved catalog by its name. Keep the original folder available to preview local documents. Removing a marketplace leaves its sources and installed skills in place.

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
| ⌘D / ⇧⌘D | Split the focused pane or terminal to the right or below |
| ⇧⌘N | Edit the current worktree in KStudio |
| ⌥⌘N | Create a worktree |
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

In **Settings → General**, choose where to open localhost, web and GitHub pull request links. Local links and pull requests open in Kwork by default. Other sites open in your system browser. Chat previews show the destination before you confirm. In a terminal, ⌘-click follows your preferences and ⇧⌘-click opens the system browser.

Choose **+ → Browser** to open a website, a numeric localhost port, or a worktree-relative HTML path. Pressing Return on plain text or a query prefixed with `?` searches DuckDuckGo. Suggestions come from local worktree history. The start page suggests development servers by process name and port. The Ports inspector shows up to 12 TCP listeners. Opening one attempts HTTP. HTML previews use the saved file and restrict WebKit read access to that file. For sites with sibling assets, use a local development server.

Click the address or press ⌘L to edit the full URL. Use ⌘F to search the page and ⌘+, ⌘− or ⌘0 for page zoom. Use **Annotate** to click an element or drag over a region. Press ↑ or ↓ to change the selected element’s depth. Hold Space to interact with the page and release it to resume annotating. The phone button opens responsive preview with device presets, rotation, dimensions and rulers. Drag the divider to resize the read-only console. In narrow panes the console moves below the page, and the preview and console controls move into **More**. **More** also copies the URL or visible viewport to the clipboard, reloads from origin, and offers separate options to clear history, cookies and cache for this worktree. Existing tabs keep their back and forward lists.

Browser tabs share an ephemeral WebKit data store within each worktree. Switching worktrees keeps live pages in memory. Normal shutdown records the URL without its query or fragment, or the relative HTML path. Paths can themselves contain private information. The layout file excludes cookies, drafts and browsing history.

Each worktree remembers its layout across normal restarts. To start without reopening tabs, turn off **Restore worktree layout on startup** under **Settings → General**. Reopened terminals start fresh shells without replaying commands. Chats can stream concurrently and have independent stop controls. Each chat keeps its provider, model and local command permissions across restarts. With **Ask before running** selected, Kwork asks for confirmation before running `/sh`, `/git`, `/check`, `/test`, `/adapter`, `/mcp call`, `/mcp refresh` or starting a task with `/orch`. A one-time approval applies only to that request. Child tasks inherit the parent chat’s permission limits.

Press ⌥⌘N to create a worktree. Choose an available local branch under **Branch** to check it out directly. For a new branch, use **Branch from** to search local branches, choose a cached remote-tracking ref or paste a commit SHA. The default is the selected project’s HEAD. Local PR resolves an existing `refs/pull/<number>/head`. Kwork does not fetch missing refs.

An initial message is sent only when the field is expanded and contains text. **Create more** keeps the project and agent selection. The worktree list groups checkouts by project. Removing a worktree requires confirmation, closes its terminals and keeps its Git branch and chat history.

Type `@` to filter workspace files, or choose **+ → Mention file**. Select a file to insert a clickable reference. The prompt contains its relative path. Mentioning a file does not automatically attach its contents.

Use **+ → Attach** to select one or more files in the macOS file picker. To search the repository, type **Attach project file** in the **+** menu. You can also drop files on the composer. Paste an image with ⌘V. Click a thumbnail to preview it, use the arrow keys to switch attachments and press Esc to close. A message accepts up to eight files totaling 12 MiB. Text files must be UTF-8 and at most 128 KiB each. Images use the first frame, scaled down if necessary and converted to PNG. If image support is unknown, choose a vision model. Attachments are unavailable for multitask, voice calls and slash commands.

Drafts, attachments and unsaved edits stay in memory between tabs. Kar does not restore attachments on restart. If an attachment is missing when you retry a response, the composer restores your instructions and asks you to attach the file again. If a browser screenshot fails to load, add an image or remove that annotation before sending. A provider or CLI may retain content you send.

`/read` previews up to 2,200 bytes of a regular text file inside the current worktree. Local commands and their results stay visible in chat and are excluded from subsequent HTTP chat requests.

The editor opens regular UTF-8 files up to 4 MiB inside the workspace. It highlights common source formats and supports literal in-file searches with optional ASCII case matching. Replace All can be undone in one step.

Autosave runs after 1.2 seconds of inactivity or when leaving the editor. Settings → General → Editor & Terminal lets you disable autosave or enable a final newline on save. The editor preserves LF or CRLF. External changes reload clean buffers. If local edits conflict with changes on disk, saving pauses so you can compare versions, keep editing, reload or overwrite. Resolve conflicts and save any remaining edits before quitting.

Files uses natural sorting and watches the active worktree root, expanded directories and open files for changes. Search performs a case-insensitive literal search using Git and includes untracked files that pass its ignore rules. Changes, files, search results and long diffs have page controls. The branch in the status bar opens the local changes page.


## Review changes

After a reply, the chat shows changes in your current worktree, including your own edits. Click a filename to open its diff, or **Review** to see all changes. The card previews up to four files and switches to a summary in small panes. Save or cancel a pending review note before changing files or worktrees. Git refresh waits while you type.

Each worktree keeps its own commit message and selection until Kwork closes. Commit or clear the message before removing its worktree.

Click the diff icon beside **Changes** or choose **View all** from a file diff. Staged and working-tree edits to the same path appear separately. Click a header to fold it, a filename to open the working copy, the expand icon for a single-file diff, or the globe to preview saved HTML in a right split.

- Use F7 and Shift+F7 to navigate changes. Drag the file-tree divider or click it and use the arrow keys. Shift increases the step. Double-click resets the width.
- The actions menu controls side-by-side layout, line numbers, whitespace, context folding and word wrap. Wrap shares a preference with Source Control. Narrow panes temporarily use one column. Lines above 16 KiB scroll horizontally.
- Click a line to select it. Press C or click the plus in its gutter to add a note. Command-click opens the working copy at that line. Return saves, Shift+Return inserts a newline and Escape cancels. **Send notes** opens a recipient picker. The combined view includes unresolved notes on all changed files in this worktree. Single-file review includes only the active file. Sent notes stay in the batch until resolved. Saved notes are stored locally per worktree and restored after restart.
- Combined view loads eight files at a time, with 36 patch lines per section page. Single-file mode shows 160 lines per page. Combined patches over 16 MiB or past the loading deadline show an error. Untracked text previews support UTF-8 up to 4 MiB.
- Compare images using Split, Swipe or Overlay. Double-click the divider or opacity slider to reset. Staged images compare HEAD with the index. Unstaged images compare the index with the working copy. Image tabs are read-only. Previews accept files up to 16 MiB and show the first frame.

## Multitask and planning

Choose **Multitask** on a new chat or type `/multitask`. Enter up to eight tasks, one per line. Blank lines are ignored. The send arrow opens a preview. **Start tasks** sends each line separately to the selected model. Editing or leaving the mode retains the draft. If a launch fails, unsent lines remain in the composer.

Tasks run in separate Kar chats and share a worktree by default. To avoid conflicting edits, choose a separate worktree for each task in the preview. Background CLI tasks that require interactive approval start in read-only mode when they cannot prompt. Open each chat or stop its first turn from the group card. Child chats persist across restarts. The group card and mode last for the current app session.

**Plan an idea** starts a planning draft. Click **Plan** to focus the editor or × to exit. Planning blocks local shell and build commands and requests read-only tools from supported CLI providers. Manage the saved session policy under **This Mac**. If you selected **Plan only**, it continues to block commands and batch launches after you close the draft tag.

## Workspace rules

Open **Customize → Rules** to edit the current worktree’s rules. Switching worktrees preserves each draft and selection. **Save** writes to `.kwrok/rules.md` under the active worktree. Choose **Discard changes** and confirm to reload the file. Unsaved drafts clear when you quit.

## Automations

Open **Automations**, choose a template or **New automation**, and select a worktree. Schedules start paused. Run one manually or enable hourly, daily, weekday or weekly runs. Kwork checks local time while open and skips missed runs. Search by name, path or model and filter by status.

- A scheduler can call `Kwrok --cli automation tick` to check the current minute and event rules. The command waits up to 10 minutes for its jobs to finish. If a job needs approval, the command stops it and records why.
- **Git status** and **Diff summary** run read-only checks locally. The summary includes staged and unstaged changes. **Agent task** opens a new chat and sends its prompt to the selected model or CLI on every run. A remote provider can receive this data.
- `~/.kwrok/automations.json` stores up to 64 automations and 64 recent runs in plain text with owner-only permissions. It includes worktree paths, prompts, model IDs and Git previews up to 4,096 bytes. Deleting a schedule keeps its run history and separate Kar chats, stored by default in `~/.kar-k/k-v1/`. Keep secrets out of prompts.

## Architecture (100% Pure K)
- **`src/kar/store.k`** — Crash-safe `kar.k` persistence engine (`~/.kar-k/k-v1/chat-<id>/0,1,2...`), POSIX `flock`, exponential+binary `kar_last_turn`, atomic `pending -> completed / acknowledged`, turn checkpoint rollback, and `~/.kwrok/providers.json` + `~/.kwrok/projects.json`.
- **`src/kar/pty.k`, `src/kar/terminals.k` and `src/terminal_splits.k`** manage independent macOS `forkpty` sessions, nonblocking I/O, grid resizing, keyboard input and 2,048 lines of scrollback. Basic ANSI sequences work. Full-screen terminal applications have limited support.
- **`src/kar/providers.k`** — Real HTTPS/SSE & NDJSON streaming AI engine (Anthropic Messages, OpenAI, OpenRouter, DeepSeek with `reasoning_content`, Google Gemini, local Ollama auto-probe) + local Agent CLI discovery (`claude`, `codex`, `grok`) + built-in offline pure-K workspace tools (`/sh`, `/read`, `/grep`, `/git`, `/diff`, `/check`, `/rollback`, `/help`) honoring `Full access` / `Ask before edits` / `Plan only`.
- **`src/kar/git_workspace.k`** — Real multi-repo Git engine (`git worktree list --porcelain`, `worktree add/remove`, `status`/`diff`/`stage`/`commit`, `git grep` search, live editable Code Editor with `⌘S` save-to-disk, `lsof` listening ports, local Companion TCP HTTP server).
- **`src/macos_native.k`** — True native macOS AppKit chrome via KGPUI v1.0.0 `macos` FFI: `NSWindowStyleMaskFullSizeContentView` unified 44pt titlebar with integrated traffic lights, synced Dark/Light `NSAppearance`, native Application Menu Bar (`MenuHost`), native `NSOpenPanel` folder picker (`⌘O`), and smooth window dragging.
- **`src/ui/*.k` + `src/motion.k`** — Responsive breakpoints (`820×540` to `4K 3840×2160`), combined diffs with inline notes, and KGPUI v1.0.0 critically-damped springs.

## Build, Test & Install
```bash
make test      # Runs all K suites, including Kar, GitHub sign-in, IME and Metal
make cli-test  # Checks Kar CLI history, forks, rollback, merge conflicts and recovery
make desktop-test  # Runs Agent Desktop against an isolated KworkReview bundle
make app       # Build and sign target/Kwork.app
KSTUDIO_REQUIRED=1 make app  # Require a verified KStudio bundle
make install   # Builds -O2 release binary, packages & signs /Applications/Kwork.app
open /Applications/Kwork.app
```

The [desktop suite](tests/desktop_suite.k) exercises workspaces, chat turns, the composer, attachments, parallel tasks, worktrees, automations and the workbench. See the [isolated test setup](ORCA_ALIGNMENT.zh.md#复测) before running it.
