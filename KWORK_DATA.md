# Kwork data and network access

## GitHub sign-in

Open the account menu and choose **Sign in with GitHub**. You can import a local credential or paste a personal access token. For an OAuth app with Device Flow enabled, choose **Set up browser sign-in** and enter only its public client ID. Saving creates `~/.kwrok/github_client_id` locally without starting authorization. An existing `KWORK_GITHUB_CLIENT_ID` takes precedence. Choose **Sign in via browser** and enter the device code on [GitHub's device sign-in page](https://github.com/login/device). Cancel stops polling.

Kwork requests your profile from GitHub and may fetch your primary email address. New account tokens go in macOS Keychain. Profile data and a reference to the Keychain entry go in `~/.kwrok/github_auth.json` with owner-only permissions. If storage fails, the new session can be used until you quit.

Earlier versions stored a plaintext token in that file. Kwork replaces the original file only after migration to Keychain succeeds. If migration fails, the original file still contains the token. Keep it private. Unlock Keychain and refresh your profile or restart Kwork to retry.

Signing out removes the local record for the current session. An older or temporary session cannot remove a different session's saved profile. Manage other tokens and grants in the service that issued them.

## Local storage

Kwork stores preferences, workspace paths, automations, review notes and connection settings under `~/.kwrok`. Separately configured API keys and integration credentials may be present in `providers.json` or `integrations.json`. Treat these files as sensitive.

Kar keeps conversation history under `~/.kar-k/k-v1` by default. Setting `KAR_CHAT_DIR` moves the store to the named directory's `k-v1` subdirectory. Use a location outside repositories. Git checkpoints can include untracked files that Git does not ignore. Removing a chat turn in the UI leaves workspace files in place. An explicit checkpoint rollback can restore files.

## Connected features

- Model requests can include prompts, history, attachments, selected files, review notes and tool output. The selected provider or local CLI processes that data. Scheduled jobs may run while Kwork is open.
- The browser loads sites you open. Web searches send your query to the configured search destination. Remote Git operations and integrations use the selected repository or service.
- Dictation uses local recognition. Sending a voice turn shares the transcript with the selected model.
- Terminals, external tools and configured servers have their own permissions and network behavior. Check their configuration before using them with private projects.
