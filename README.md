<div align="center">
  <img src="assets/icons/Kgame.svg" alt="kgame icon" width="96" height="96" />
  <h1>kgame</h1>
  <p><strong>A native macOS workspace for making and playtesting games with AI agents.</strong></p>
  <p>
    <a href="https://github.com/kense-labs/kgame/releases/tag/v0.4.3"><img src="https://img.shields.io/badge/release-v0.4.3-4f46e5" alt="kgame v0.4.3" /></a>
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

Start with a playable game, change a rule, then try another round. The five templates run in a standalone macOS window. [KX](https://github.com/kense-labs/kx) handles gameplay and [KRun](https://github.com/kense-labs/krun) runs the game locally. Play on your own or ask an agent to design a level, tune the controls or test a change.

![Tide Courier with a sailboat, a glowing delivery buoy and jellyfish between islands](docs/tide.png)

*Tide Courier gives you 75 seconds to deliver five letters. All game screenshots were captured in the native macOS player. The starter games use Chinese on-screen text.*

## Quick start

1. On **macOS 13 or later with Apple silicon**, download [Kgame-Installer-0.4.3-darwin-arm64.dmg](https://github.com/kense-labs/kgame/releases/download/v0.4.3/Kgame-Installer-0.4.3-darwin-arm64.dmg). Open the disk image and drag **kgame** into **Applications**.
2. Press **⌘O** to open a folder. Go to **Customize → Game development** and choose **Create** on a template. kgame opens a new subfolder and leaves existing projects intact.
3. Click **Play**. In the game window, press **Return** to start. Move with **WASD** or the arrow keys and use **Space** for the game action. Press **P** to pause or resume and **R** to restart. Switching windows pauses the game.
4. Try a longer round. Close the game window, change `seconds` in Tide Courier’s `game.json` from `75` to `90`, save and click **Play** again.

The release app includes the native player, KRun, knix and precompiled games. You can create and play a template offline without Python, a browser or a model account.

**Upgrading from 0.3.3?** Save drafts, finish your tasks and quit the old app before opening kgame. The application identifier changed, so the old updater cannot install this release. Drag kgame into Applications once. Settings and chats stay in place. Use **Settings → General** for subsequent updates.

## Choose a genre

Open **Customize → Game development → Create by genre**, choose 2D or 3D, then pick one of 60 genres. Search for strategy, farming, deck building, co-op, interactive fiction or a hybrid idea such as “Farm a floating island by day and defend the harvest with cards by night.”

Each choice identifies its playable base. kgame creates a `GAME_BRIEF.md` with mechanics and acceptance criteria and prepares an editable request for your agent. Review the draft before sending it to a configured model. The five games below are playable out of the box. Genre choices guide further development, including any multiplayer networking or VR hardware integration.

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

Edit `game.json` for the title, instructions and time limit (10–600 seconds). Change `game.k` for physics, collisions and scoring. KRun executes the Linux game binary through knix in 50 ms simulation steps. The native player draws four 2D games with Core Graphics and Windward Isles with SceneKit. Changes to `index.html` affect only the web export.

## Create with agents

Open **Task board** from the sidebar. In **Studio**, choose one, two or four panels. Click a panel heading to choose a whole project or a conversation and its delegated work. For example, keep the project overview in one panel and follow a level-design conversation in another.

![Four sample game projects on the Studio board with a failed camera test and its branch](docs/studio.png)

*Four projects side by side, using sample task histories.*

- **Delegate** up to eight tasks, one per line. Review the branch, model and permissions before launching. Git projects default to one worktree per task. If you share a folder, avoid concurrent edits to the same file.
- **Debug and playtest** on the selected branch. Select the camera agent, click **Debug**, describe the drift after a double jump and press ⌘↵. **Reproduce and fix** fills in an editable draft. After the fix, use **Play** on that card to launch that branch’s game.
- **Intervene** while a compatible Codex task runs. Review failed or stopped text requests before retrying. For pending tools, inspect the full request and choose **Allow once** or **Decline**. Requests that cannot be displayed in full stay in chat.
- **Check progress** by status or team. Select a task to open its inspector. Expand **Details** for the latest reply, elapsed time and available token counts.

### Tools for your team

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
kgame=/Applications/kgame.app/Contents/MacOS/Kgame
"$kgame" --cli game list
"$kgame" --cli game genres
"$kgame" --cli game new 3d-farming .
project=$("$kgame" --cli game new tide .)
"$kgame" --cli game check "$project"
"$kgame" --cli game regression "$project"
```

The CLI checks use `/usr/bin/python3`. To launch the native player directly on macOS, run `/Applications/kgame.app/Contents/Helpers/kgame-player "$project"`. From a 0.4.3 starter folder, `python3 run.py --open` also launches the installed player.

### Portable tests and optional web export

Extract [Kgame-0.4.3-starters.zip](https://github.com/kense-labs/kgame/releases/download/v0.4.3/Kgame-0.4.3-starters.zip). It includes ARM64 and x86-64 Linux game binaries. For headless tests on Apple silicon, Linux ARM64, Linux x86-64 or Windows x64, install Python 3 and [KRun with knix](https://github.com/kense-labs/krun/releases) for your host. Review third-party projects before running them. In a folder containing `game.json`, run the following checks.

```sh
python3 run.py --check
python3 run.py --regression
```

To test the legacy web export and touch controls, run `python3 run.py --port 0`, open the printed `127.0.0.1` URL and press **Control+C** in the terminal when finished. Use this command separately from `--open`.

## Development

Install Git, Xcode Command Line Tools and the [K compiler](https://github.com/kense-labs/klang) on an Apple silicon Mac. The repository includes [KGPUI](vendor/kgpui) and [UI](vendor/ui).

```sh
git clone https://github.com/kense-labs/kgame.git
cd kgame
make run
```

Run `make check`, `make test` and `make cli-test` to check the desktop code and CLI. For a local app with **Play**, follow [macOS packaging](scripts/release-macos.md) to set up KRun and Zig, then run `make app` with `KGAME_KRUN_DIST` pointing at the extracted runtime. The player and its runtime live inside the app bundle.

To rebuild a game after changing its K code or when a matching binary is missing, install [Zig](https://ziglang.org/download/) as well. The native player also accepts a private Zig installation. Extract the distribution so the executable is at `~/Library/Application Support/kgame/Toolchains/zig/zig` alongside its `lib` folder. With Python 3, K, Zig, KRun and knix on your command line, run `python3 tests/game_templates.py` to play through all five games.

[Project guide](assets/game/README.md) · [Architecture](ARCHITECTURE.md) · [macOS packaging](scripts/release-macos.md) · [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Issues](https://github.com/kense-labs/kgame/issues)

## Privacy

kgame retains the existing settings directory `~/.kwrok` and chat history directory `~/.kar-k/k-v1`. Speech recognition runs on your Mac. The selected model provider may receive transcripts, conversation history, attachments and tool output. See [Data and network access](KGAME_DATA.md) and [GitHub sign-in](KGAME_DATA.md#github-sign-in).

## License

kgame is available under the [MIT License](LICENSE). Third-party components retain their own licenses. See [NOTICE](NOTICE).
