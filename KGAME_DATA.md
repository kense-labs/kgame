# kgame data and network access

## Game projects and voice commands

Creating a game writes a new folder under the selected workspace. **Play** passes its path to the bundled `kgame-player` process. The player reads the configuration, game and KX sources and matching guest binary. It passes button input and game state to KRun on this Mac. Solo play opens no network listener. Close the game window to stop.

In the eight supported genres, choosing to host a two-player room starts a TCP listener on a local IPv4 address and a dynamically assigned port. The invitation includes that address, the port and a single-use key. Share it only with the intended guest. The listener closes on successful pairing, cancellation or timeout. An unused invitation expires after five minutes. Joining connects directly to the host. The two players exchange encrypted game fingerprints, inputs, timing and state digests. Each Mac runs its own game locally. Press Escape to leave.

Solo play can record short input histories and issue markers for local replay. Studio keeps up to 16 markers per app session. Adding a replay to a repair draft includes the recorded inputs when you submit the task to the chosen model. Configuring an MCP client for the project lets that client request game inspection, audits and replay.

The player uses a private temporary directory for the running guest. When the game needs rebuilding, K and Zig compile in temporary storage. Rebuilt binaries and their manifests can remain under `~/Library/Caches/ai.kense.kgame/guests/`. The project’s Python launcher can also store rebuilds under `build/` in the game directory. Review third-party code before running it.

The optional `python3 run.py --port 0` command serves the web export on `127.0.0.1`. The browser sends controls to that local server. Press **Control+C** in its terminal to stop. The separate `--open` option launches the installed macOS player.

Voice chat can forward recognized speech while a task is running. Codex supports steering the current turn. Other providers receive queued messages after the current turn. Mute or end the call to stop listening. Dictation places the result in the composer for review.

## Task board

Studio panels read local Kar records for each selected project or conversation. People viewing the screen can see multiple projects at once, including chat titles, task descriptions, roles, model names, branch names, activity labels and available timing and token counts. The activity trace uses filtered tool names or filenames and excludes raw tool arguments and output. Opening the board or selecting a card makes no model request.

Expanding Details can show the latest assistant reply on screen. Reviewing a pending agent tool request reveals its arguments and the target directory before you allow it once or decline. Opening Debug or Retry prepares a local draft. Sending uses that task’s model and worktree. Project delegation uses the model shown in the review. Choosing a shared folder allows the selected tasks to modify the same files. Studio drafts and split selections are held in memory.

## GitHub sign-in

Open the account menu and choose **Sign in with GitHub**. You can import a local credential or paste a personal access token. For an OAuth app with Device Flow enabled, choose **Set up browser sign-in** and enter only its public client ID. Saving creates `~/.kwrok/github_client_id` locally without starting authorization. An existing `KGAME_GITHUB_CLIENT_ID` takes precedence. Choose **Sign in via browser** and enter the device code on [GitHub's device sign-in page](https://github.com/login/device). Cancel stops polling.

kgame requests your profile from GitHub and may fetch your primary email address. New account tokens go in macOS Keychain. Profile data and a reference to the Keychain entry go in `~/.kwrok/github_auth.json` with owner-only permissions. If storage fails, the new session can be used until you quit.

Earlier versions stored a plaintext token in that file. kgame replaces the original file only after migration to Keychain succeeds. If migration fails, the original file still contains the token. Keep it private. Unlock Keychain and refresh your profile or restart kgame to retry.

Signing out removes the local record for the current session. An older or temporary session cannot remove a different session's saved profile. Manage other tokens and grants in the service that issued them.

When signed in, opening **New Project → Workspace** requests up to 200 recently updated repositories using the current GitHub authorization. Confirming **Create project** clones selected remote repositories over HTTPS into separate directories under `~/.kwrok/github`. Clones run sequentially. Cancelling a download can leave partial files there. Signing out leaves local checkouts and project metadata in place.

## Local storage

Named projects store their display names, Kar conversation IDs and folder paths in `~/.kwrok/project_sets.json`. Empty workspaces use private folders under `~/.kwrok/project-folders`. Selecting multiple repositories creates a group with a single primary conversation directory. Switching members changes the active working directory.

kgame stores preferences, workspace paths, automations, review notes and connection settings under `~/.kwrok`. Separately configured API keys and integration credentials may be present in `providers.json` or `integrations.json`. Treat these files as sensitive.

Kar keeps conversation history under `~/.kar-k/k-v1` by default. Setting `KAR_CHAT_DIR` moves the store to the named directory's `k-v1` subdirectory. Use a location outside repositories. Git checkpoints can include untracked files that Git does not ignore. Removing a chat turn in the UI leaves workspace files in place. An explicit checkpoint rollback can restore files.

Kar records the attachment count for new chat turns. The count lets kgame warn you about missing attachments on retry. The prompt itself can include a browser URL, screenshot name, selection coordinates and annotation text. Kar does not restore the original attachments after restart.

For supported CLI turns, Kar can save the activity type, completion status, reply offsets, elapsed time, and the names, relative paths and line ranges of files read in the workspace. These activity fields exclude raw commands and tool output. A canvas removed from the list leaves a local marker in the chat directory so the original turn remains readable. Ratings and emoji stay in memory.

## Connected features

- kgame ships no vendor CLI. Choosing **Install and sign in** downloads a verified native client from its vendor or npm under `~/.kwrok/bin` or `~/.kwrok/updates`. Choosing **Install** for a terminal tool downloads that package and its dependencies from npm and a private Node.js runtime from nodejs.org if needed. These tools run in your active workspace with their own credentials and permission settings. The provider handles sign-in. kgame never packages your login state.

- kgame records which CLIs you enable in state.json and checks configured Claude Code, Codex and Grok CLIs at startup. Opening model settings can also check installed CLIs. Each CLI handles browser authorization. kgame checks the exit status and, for Grok, matches the sign-in banner without keeping the account text. After verification kgame can read visible model names and IDs from the local Codex model cache. The CLI may save its own conversation history outside kgame.
- Marketplace searches use the bundled catalog and imported snapshots. Adding a local marketplace records its path and listing metadata in `~/.kwrok/marketplaces.json`. Opening an official listing visits the linked service. Previewing a skill reads a local `SKILL.md` or requests a pinned revision from GitHub. Confirming installation saves that document in `~/.kwrok/skills/`. Review instructions before using a skill with project files.
- Confirming an MCP installation writes the server definition to `~/.kwrok/mcp.json` with owner-only permissions. Imported request headers are stored in that file as plain text and masked in the preview. Review the destination or command before connecting. Choosing Connect contacts the server or runs the local process to list tools. Removing a managed server preserves unrelated entries and project files.
- Model requests can include prompts, history, attachments, selected files, review notes and tool output. The selected provider or local CLI processes that data. Scheduled jobs may run while kgame is open.
- **Edit in IDE** starts KStudio with the selected local worktree directory as a single argument. KStudio manages its own project trust, settings and recent items.
- Context usage is a local estimate computed when you open or refresh the report. The panel holds numeric counts. No separate model request is made.
- Selecting a supported document opens a local file URL in the macOS Quick Look preview. The preview does not attach the document to a chat.
- Adding browser annotations to a draft includes the selected image crops, their positions, page locations and notes. Inspect crops for sensitive information before sending. Adding page diagnostics is a separate action.
- The browser console keeps up to 64 recent entries for a page in memory. Review diagnostics for sensitive data before sending them in chat. Copy URL and screenshot actions use the system clipboard. Clear history forgets visits and recently closed tabs for the current worktree. Open tabs retain navigation state.
- The browser loads sites you open. Web searches send your query to the configured search destination. Remote Git operations and integrations use the selected repository or service.
- Dictation uses local recognition. Starting a voice call allows kgame to send final transcripts to the displayed model on pauses. Listening resumes after the spoken reply. Mute or end the call to stop. Ordinary dictation still requires an explicit send.
- The desktop app checks the public GitHub release feed at startup and daily while idle. Enabled managed CLI updates use vendor release endpoints on the npm registry, downloads.claude.ai and x.ai. No chat contents, provider keys or GitHub sign-in are sent by these checks. General settings control both checks independently. Verified CLI versions are stored under `~/.kwrok/updates/`.
- Choosing **Update** downloads the macOS release ZIP from GitHub into a private staging folder beside the app. kgame checks the SHA-256, Apple signature, team, bundle identifier, version and Gatekeeper assessment. **Restart to Update** replaces the app bundle after kgame exits. A failed launch request restores the previous bundle. Neither action moves or deletes chat history or settings.
- Terminals, external tools and configured servers have their own permissions and network behavior. Check their configuration before using them with private projects.
