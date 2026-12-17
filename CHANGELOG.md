# kgame changelog

## [0.4.4] - 2026-12-17

- Start a playable 2D or 3D prototype in any of 60 genres from New game or the CLI. Custom concepts pair a prototype with goals in `GAME_BRIEF.md`. The standalone starters ZIP and web export cover the five original games.
- Explore 3D scenes with KX spatial components and SceneKit camera controls. Eight genres support two players on the same LAN with matching game builds, modes and round times.
- Open a game in Studio to tune round time, review the brief and track production tasks. During solo play, rewind up to 15 seconds, mark a problem and replay up to three seconds of inputs across changes.
- Fix an intermittent ARM64 guest exit under KRun by reserving the macOS x18 register and rebuilding the game binaries.
- Run local playtests and copy the project’s MCP configuration to inspect the game, audit gameplay or replay a marker.
- Run two agents in parallel on separate Git branches with `--cli orch parallel` and collect their results together.

## [0.4.3] - 2026-12-16

- Launch all five KX games in a standalone macOS window with the bundled KRun and knix runtime. Switch windows to pause, press R to restart and close the window to stop.
- Keep portable Python checks and the optional web export. In new starter projects, `--open` launches the installed native player and `--port 0` serves the export locally.
- Compare projects or conversations in one, two or four Studio panels on the task board. Follow active branches, inspect roles, assignments and recent activity, then debug, retry, stop or playtest on the selected branch. Review batches and supported tool requests directly on the board.
- Use the lowercase kgame display name while preserving the existing app bundle, executable and release filenames for update compatibility.

## [0.4.2] - 2026-12-16

- Keep the nine-dot indicator moving while checking, downloading and verifying updates, including when the window loses focus. With Reduce Motion enabled, the dots pulse in place.
- Retry transient download failures and distinguish timeouts, unavailable releases and verification failures. Retry checks for a new version if the previous download was removed.
- Upgrading from 0.3.3 requires one manual installation because the application identifier changed. Existing chats and settings stay in place.

## [0.4.1] - 2026-12-16

- Keep the automation editor and schedule controls. Add local smoke and replay checks, plus agent templates for bug reproduction and gameplay edge cases.
- Focus the tools catalog and command search on game development. Keep existing schedules, user libraries and install records.
- Fit KX games inside the KRun guest mapping budget on Linux and Windows.
- Rebuild stale games when the guest compiler options change.
- Use this installer or extract the new standalone starter projects. Existing game folders are left untouched.

## [0.4.0] - 2026-12-16 (preview)

- Create an original game from Tide Courier, Orbit Collector, Sprout Steps, Pulse Duel or Windward Isles in Customize. Each project includes KX source, keyboard and touch controls, and two precompiled Linux guests for KRun.
- Play a project directly from the title bar. The local preview stops if KRun is unavailable.
- Choose 2D or 3D, select a genre or combine ideas to generate a game brief and an editable task for an agent.
- Track live work by state or team, open an agent’s chat and review a batch before delegating.
- Install eight game development skills individually and load them into a conversation.
- Give further spoken instructions while an agent is working. Codex can accept live steering. Other models process instructions in order. Stop a task by voice and recover unsent text as a draft.
- Expand the marketplace catalog and add automation tool choices, trial runs and run history.
- Install this release manually once when upgrading from 0.3.3. Existing chats and preferences are read from their original locations.

## [0.3.3] - 2026-12-16

- Download updates inside kgame, verify the signed app and restart on request. Keep the previous app if installation or the launch request fails.
- Align the terminal tab, zsh heading, session list and cursor with the desktop shell. Fix malformed prompts and cursor movement in Chinese directories.
- Anchor macOS input method candidates to the active field, including the browser address bar during horizontal scrolling and resizing.

## [0.3.2] - 2026-12-16

- Use the MIT license for kgame and remove discontinued office resources from the app and repository.
- Keep the composer caret blinking after send. Highlight active thinking, planning and tool labels and animate the running chat indicator during silent turns. Use stationary brightness changes with reduced motion.
- Confirm copying on the message control itself. Remove the extra read-aloud action from text replies and retain voice chat.
- Keep Annotate available while a page loads. Capture the settled document in the same web view and discard superseded snapshots.
- Preview and install a plugin’s skill documents together. Add MCP servers from presets or JSON, connect explicitly, and remove installations from Customize.
- Keep text fields and terminal content stationary when clicked. Type directly at the shell prompt in tabs and splits. Open Edit command from the context menu when needed.
- Keep selected empty conversations visible in the sidebar and render emoji alongside Chinese text in Markdown tables.
- Distinguish kgame from KStudio in the Dock with a white tile and dark K at matching sizes.
- Show supported Effort, Context and Fast controls for the active model. Keep selections per model and remove the hover editor.
- Keep Goal instructions across turns, review a read-only plan before building, and steer an active Codex turn without losing a pending draft.
- Group file reads and searches, link real file paths, and keep streaming text in order around tool events.

## [0.3.1] - 2026-12-16

- Start a real agent turn from Goal or Plan. Repeated slash prefixes are removed. Plan keeps tool execution read-only.
- Discover models from configured CLIs and APIs. Choose defaults, filter the model picker and configure compatible endpoints in Settings.
- Check GitHub Releases for kgame updates and verify vendor updates for managed CLIs.
- Improve speech recognition, hands-free turn taking and mute behavior. Recheck the target chat and window before sending.
- Keep browser annotation drafts while switching tabs. Refine automation templates, archive filters, resize handles and hover labels.
- Install verified skill documents from kgame Marketplace and manage installed entries.
