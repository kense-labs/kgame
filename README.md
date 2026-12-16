<div align="center">
  <img src="assets/icons/Kwork.svg" alt="Kwork icon" width="96" height="96" />
  <h1>Kwork</h1>
  <p><strong>A native macOS workbench for coding agents, Git worktrees and code review.</strong></p>
  <p>
    <a href="https://github.com/kense-labs/kwork/releases/latest"><img src="https://img.shields.io/github/v/release/kense-labs/kwork?label=release&color=4f46e5" alt="Latest release" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2da44e" alt="License" /></a>
    <img src="https://img.shields.io/badge/macOS-Apple%20Silicon-111827" alt="macOS Apple Silicon" />
    <img src="https://img.shields.io/badge/built%20with-K%20%2B%20KGPUI-ea580c" alt="Built with K and KGPUI" />
  </p>
  <p>
    <strong>English</strong> ·
    <a href="README.zh.md">简体中文</a> ·
    <a href="#download--install">Download</a> ·
    <a href="#your-first-project">First project</a> ·
    <a href="#build">Build</a> ·
    <a href="#privacy">Privacy</a> ·
    <a href="https://github.com/kense-labs/kwork/issues">Issues</a>
  </p>
</div>

---

Kwork brings your conversation, files, terminal and browser into one workspace. Ask an agent to trace a bug, mark the affected part of a page and review the patch alongside the conversation. Open the same worktree in [KStudio](https://github.com/kense-labs/kstudio) with **⇧⌘N**.

## Highlights

- **Choose your model.** Connect a model API, a local Ollama server or a supported CLI. Enable the models you use and choose defaults for new chats and the Explore agent.
- **Plan and delegate.** Review a read-only plan before coding. Use Multitask to preview up to eight requests and give each task its own Git worktree when edits might overlap.
- **Inspect the result.** Follow file reads, open linked Markdown documents, compare changes side by side and add review notes to individual lines.
- **Work in context.** Run commands in an interactive zsh terminal, annotate a web page, draft a Markdown canvas or schedule a recurring task while Kwork is open.

### New in v0.3.2

- Adjust **Effort**, **Context** and **Fast** where the selected model supports them. Kwork remembers your choices per model.
- Keep a goal across turns, steer a running Codex request and follow streamed replies around tool calls.
- Preview and install skill documents together from Kwork Marketplace. Add MCP servers from presets or JSON and connect when ready.
- Type directly at the terminal prompt. Empty conversations stay visible when selected, Markdown tables display emoji alongside Chinese text and active replies remain visible during quiet periods.

See the [changelog](CHANGELOG.md) for details.

## Download & Install

### macOS (Apple Silicon)

1. Open [GitHub Releases](https://github.com/kense-labs/kwork/releases/latest) and download `Kwork-Installer-<version>-darwin-arm64.dmg`.
2. Open the disk image and drag **Kwork** into **Applications**.
3. Launch Kwork and press **⌘O** to open a local folder.

In **Settings → General**, choose **Update** beside the version to check for a new release. When an update is available, Kwork opens its release page. App update checks and automatic updates for managed CLIs have separate switches.

### Development Quick Start

Install Xcode Command Line Tools, Git and the [K compiler](https://github.com/kense-labs/klang). Make sure `k` is on your PATH.

```sh
git clone https://github.com/kense-labs/kwork.git
cd kwork
make run
```

## Your First Project

### Sign in with GitHub

Open the account menu at the bottom of the sidebar and select **Sign in with GitHub**. Use a local credential or a personal access token. For browser authorization, select **Set up browser sign-in** and enter the public client ID of a GitHub OAuth app with Device Flow enabled. See the [sign-in guide](KWORK_DATA.md#github-sign-in).

In **New Project → Workspace**, select a local folder or a GitHub repository. Kwork clones remote repositories when you confirm creation. Model providers require separate authorization.

### Connect a model

Open **Settings → Models**. Kwork downloads vendor CLIs only when you choose to install them.

| Connection | Setup |
| --- | --- |
| Native chat CLI | Choose **Install and sign in** for Claude Code, Codex or Grok Build. Enable an existing installation if you already signed in. Refresh the models and enable the ones you want. |
| Model API | Configure the provider, key and model ID. For a compatible service, enter its endpoint. |
| Terminal CLI | Install Gemini, OpenCode, GitHub Copilot, Qwen Code, Pi or Kilo separately. Sign in and select models in the tool's terminal. |

Only native chat providers appear in the chat model picker. Model availability depends on the provider and your account.

### Try a task

1. Type `/plan Trace the login flow and propose a regression test`. Review the steps before allowing edits.
2. Use `/goal Add the regression test and run it` to keep the objective across turns. Check it with `/goal status` or pause it with `/goal pause`.
3. Open **Changes** to inspect the patch and **Terminal** to run your own checks.

Under **Customize**, preview a plugin's `SKILL.md` files before installing them. Under **Manage → MCP**, review the command or server URL, confirm installation and choose **Connect** to list tools. Local commands may require additional software.

### Keyboard Shortcuts

| Action | macOS |
| --- | --- |
| Open a local folder | `⌘O` |
| Find a file | `⌘P` |
| Search commands | `⌘K` |
| Toggle the sidebar / Apps panel | `⌘B` / `⌥⌘B` |
| Open the active worktree in KStudio | `⇧⌘N` |
| Open Settings | `⌘,` |

## Build

The [KGPUI](vendor/kgpui) and [UI](vendor/ui) sources are included. Run `make app` for a local build in `target/Kwork.app`. To require a verified KStudio bundle, set `KSTUDIO_APP` to its path and run `KSTUDIO_REQUIRED=1 make app`.

### Verification

| Command | What it checks |
| --- | --- |
| `make check` | K source and types |
| `make smoke` | Desktop rendering with an isolated profile |
| `make test` | K suites covering chat, GitHub, Git, input and rendering |
| `make cli-test` | Kar history, forks, rollback and conflict recovery |
| `make desktop-test` | Desktop workflows in KworkReview using `agent-desktop` |

See [Architecture](ARCHITECTURE.md), [desktop scenarios](tests/desktop_suite.k) and [macOS packaging](scripts/release-macos.md).

## Privacy

Kwork stores settings in `~/.kwrok` and Kar history in `~/.kar-k/k-v1` by default. New GitHub tokens use macOS Keychain. Provider configuration files can contain secrets.

The selected provider may receive chat history, attachments, browser annotations and tool output. Review these before sending. Read [Data and network access](KWORK_DATA.md) for storage locations and connected features.

## License

Kwork is released under the [MIT License](LICENSE). Third-party components retain their own licenses. See [NOTICE](NOTICE).
