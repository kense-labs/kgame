<div align="center">
  <img src="assets/icons/Kgame.svg" alt="Kgame icon" width="96" height="96" />
  <h1>Kgame</h1>
  <p><strong>A native macOS workspace for making and playtesting games with AI agents.</strong></p>
  <p>
    <a href="https://github.com/kense-labs/Kgame/releases/tag/v0.4.2"><img src="https://img.shields.io/badge/release-v0.4.2-4f46e5" alt="Kgame v0.4.2" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2da44e" alt="MIT license" /></a>
    <img src="https://img.shields.io/badge/macOS-Apple%20Silicon-111827" alt="macOS Apple Silicon" />
    <img src="https://img.shields.io/badge/built%20with-K%20%2B%20KGPUI-ea580c" alt="Built with K and KGPUI" />
  </p>
  <p>
    <strong>English</strong> ·
    <a href="README.zh.md">简体中文</a> ·
    <a href="#quick-start">Quick start</a> ·
    <a href="#templates">Templates</a> ·
    <a href="#cli">CLI</a> ·
    <a href="#development">Development</a> ·
    <a href="#privacy">Privacy</a>
  </p>
</div>

---

Start with a playable game, change a rule, then try another round. Each template includes the [KX](https://github.com/kense-labs/kx) simulation, a browser interface and a local launcher. Play on your own or ask an agent to design a level, tune the controls or test a change.

![Tide Courier in the browser, with a sailboat, a glowing delivery buoy and jellyfish between islands](docs/tide.png)

*Tide Courier in WebKit. Deliver five letters in 75 seconds. The starter games use Chinese on-screen text.*

## Quick start

1. On **macOS 13 or later with Apple silicon**, download [Kgame-Installer-0.4.2-darwin-arm64.dmg](https://github.com/kense-labs/Kgame/releases/download/v0.4.2/Kgame-Installer-0.4.2-darwin-arm64.dmg). Open the disk image and drag **Kgame** into **Applications**.
2. Press **⌘O** to open a folder. Go to **Customize → Game development** and choose **Create** on a template. Kgame opens a new subfolder and leaves existing projects intact.
3. Click **Play**. In the browser, press **Enter** to start, move with **WASD** or the arrow keys and press **P** to pause. You can also use the on-screen controls.
4. Try a longer round. Stop the server with **Control+C** in the game terminal, change `seconds` in `game.json` from `75` to `90` in Tide Courier, then click **Play** again.

The release app includes [KRun](https://github.com/kense-labs/krun), knix and precompiled games. **Play** uses `/usr/bin/python3`. Install Xcode Command Line Tools if macOS prompts you. Creating and playing a template requires no model account.

**Upgrading from 0.3.3?** Save drafts, finish your tasks and quit the old app before opening Kgame. The application identifier changed, so the old updater cannot install this release. Drag Kgame into Applications once. Settings and chats stay in place. Use **Settings → General** for subsequent updates.

## Choose a genre

Open **Customize → Game development → Create by genre**, choose 2D or 3D, then pick one of 60 genres. Search for strategy, farming, deck building, co-op, interactive fiction or a hybrid idea such as “Farm a floating island by day and defend the harvest with cards by night.”

Each choice identifies its playable base. Kgame creates a `GAME_BRIEF.md` with mechanics and acceptance criteria and prepares an editable request for your agent. Review the draft before sending it to a configured model. The five games below are playable out of the box. Genre choices guide further development, including any multiplayer networking or VR hardware integration.

## Templates

<p align="center">
  <img src="docs/duel.png" alt="Pulse Duel" width="49%" />
  <img src="docs/frontier.png" alt="Windward Isles" width="49%" />
</p>

| Game | Objective | Space |
| --- | --- | --- |
| Tide Courier · `tide` | Steer around reefs and jellyfish to deliver five letters. | Boost |
| Orbit Collector · `orbit` | Use momentum to collect five star cores while dodging satellites. | Brake |
| Sprout Steps · `sprout` | Climb the canopy and collect five flowers without hitting the beetles. | Jump |
| Pulse Duel · `duel` | Move, jump and block in a 2D arena. Land five hits before your opponent. | Punch |
| Windward Isles · `frontier` | Explore a 3D landscape. Turn left and right and travel to five landmarks in any order. | Jump |

Edit `game.json` for the title and time limit, `index.html` for drawing and input, and `game.k` for physics, collisions and scoring. The KX simulation advances in 50 ms steps. KRun runs the Linux game binary through knix. If KRun fails, the simulation stops.

## Create with agents

Open the **Task board** in the sidebar. Group by status to find approvals and running tasks, or by team to see how many tasks each batch has completed. Open a card to return to its worktree and conversation. **Delegate tasks** opens a draft for review, with one task per line.

- Choose from [eight game skills](assets/game/skills) covering gameplay, level design, animation, controls, sound, game AI, performance and cross-platform testing. Under **Customize → Game development**, select **Install**, then **Use in chat**.
- Speak during a task to steer Codex, or queue follow-ups for other models. Say “stop the current task” to interrupt. Unsent instructions return to your draft if you mute the call.
- Press **⇧⌘Space** to dictate a draft and send it when ready. **Voice chat → Start call** sends transcribed speech to the displayed model when you pause and reads replies aloud. Mute or end the call to stop.
- Connect a model API, Ollama, Claude Code, Codex or Grok in **Settings → Models**. Try `/plan Make the first delivery easier without moving the last buoy`. Review the plan and inspect edits in **Changes**.
- With Grok enabled, use `/orch --backend grok Review the reef collision rules` and track the worker with `/orch status`. In a Git project, workers start in separate worktrees at the parent’s HEAD. They cannot see one another’s uncommitted edits.

## Automate playtests

Open your game folder and select **Automations**. A template opens a draft. Check the project and trigger, choose **Test** to inspect a run, then save the schedule when ready.

| Template | What it checks | Runs with |
| --- | --- | --- |
| Game smoke test | Start the game and confirm movement on the first tick | Local KRun |
| Gameplay regression | Check movement, restart, deterministic replay and timeout | Local KRun |
| Reproduce a bug | Use changes and logs to find the shortest sequence that triggers a failure | Configured agent |
| Gameplay edge cases | Check collisions, simultaneous input, pause and final-frame results | Configured agent |

The two local checks work offline and assume the rules of the bundled prototypes. Add project tests when those rules change. You can edit each agent prompt before running it. Coverage depends on the available tests and model.

## CLI

List templates and create a new game from Terminal. The creation command prints the project path for use in both checks.

```sh
kgame=/Applications/Kgame.app/Contents/MacOS/Kgame
"$kgame" --cli game list
"$kgame" --cli game genres
"$kgame" --cli game new 3d-farming .
project=$("$kgame" --cli game new tide .)
"$kgame" --cli game check "$project"
"$kgame" --cli game regression "$project"
```

To play without the desktop app, extract [Kgame-0.4.2-starters.zip](https://github.com/kense-labs/Kgame/releases/download/v0.4.2/Kgame-0.4.2-starters.zip) and open a game folder. Install Python 3 and [KRun with knix](https://github.com/kense-labs/krun/releases). Run these commands from the folder containing `game.json`.

```sh
python3 run.py --check
python3 run.py --port 0 --open
```

### Platform limits

The ZIP contains ARM64 and x86-64 Linux game binaries. All five games passed gameplay and HTTP tests through KRun on Apple silicon and [Linux ARM64, Linux x86-64 and Windows x64](https://github.com/kense-labs/Kgame/actions/runs/49811527202). Rendering and browser controls were tested in WebKit on macOS. Install KRun and knix for your host. The preview listens only on `127.0.0.1`. Review third-party code before running it. If you edit `run.py`, review and launch it manually.

## Development

Install Git, Xcode Command Line Tools and the [K compiler](https://github.com/kense-labs/klang) on an Apple silicon Mac. The repository includes [KGPUI](vendor/kgpui) and [UI](vendor/ui).

```sh
git clone https://github.com/kense-labs/Kgame.git
cd Kgame
make run
```

Run `make check`, `make test` and `make cli-test` to check the desktop code and CLI. Run `make app` for a local app bundle.

To rebuild a game after changing its K code or when a matching binary is missing, install [Zig](https://ziglang.org/download/) as well. With Python 3, K, Zig, KRun and knix available, run `python3 tests/game_templates.py` to play through all five games.

[Project guide](assets/game/README.md) · [Architecture](ARCHITECTURE.md) · [macOS packaging](scripts/release-macos.md) · [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Issues](https://github.com/kense-labs/Kgame/issues)

## Privacy

Kgame retains the existing settings directory `~/.kwrok` and chat history directory `~/.kar-k/k-v1`. Speech recognition runs on your Mac. The selected model provider may receive transcripts, conversation history, attachments and tool output. See [Data and network access](KGAME_DATA.md) and [GitHub sign-in](KGAME_DATA.md#github-sign-in).

## License

Kgame is available under the [MIT License](LICENSE). Third-party components retain their own licenses. See [NOTICE](NOTICE).
