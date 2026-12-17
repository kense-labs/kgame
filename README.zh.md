<div align="center">
  <img src="assets/icons/Kgame.svg" alt="kgame 图标" width="96" height="96" />
  <h1>kgame</h1>
  <p><strong>原生 macOS 游戏创作工作台，和 AI 智能体一起设计、制作与试玩游戏。</strong></p>
  <p>
    <a href="https://github.com/kense-labs/kgame/releases/tag/v0.4.4"><img src="https://img.shields.io/badge/release-v0.4.4-4f46e5" alt="kgame v0.4.4" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2da44e" alt="MIT 许可证" /></a>
    <img src="https://img.shields.io/badge/macOS-Apple%20Silicon-111827" alt="macOS Apple Silicon" />
    <img src="https://img.shields.io/badge/built%20with-K%20%2B%20KGPUI-ea580c" alt="基于 K 与 KGPUI 构建" />
  </p>
  <p>
    <a href="README.md">English</a> ·
    <strong>简体中文</strong> ·
    <a href="#快速开始">快速开始</a> ·
    <a href="#游戏模板">游戏模板</a> ·
    <a href="#命令行">命令行</a> ·
    <a href="#开发与验证">开发与验证</a> ·
    <a href="#隐私与数据">隐私与数据</a>
  </p>
</div>

---

先玩一局，改一条规则，再试试手感。60 种玩法各有 2D 和 3D 原型，都能在独立的 macOS 原生窗口中试玩。游戏规则由 [KX](https://github.com/kense-labs/kx) 模拟，[KRun](https://github.com/kense-labs/krun) 负责在本机运行游戏。你可以自己动手，也可以让智能体协助设计关卡、调整操作或验证改动。

![潮汐邮差中，帆船穿过岛屿之间的水母，驶向发光的浮标](docs/tide.png)

*《潮汐邮差》要求你在 75 秒内送达五封信。游戏截图来自 macOS 原生播放器。游戏窗口中的提示为中文。*

## 快速开始

1. 在运行 **macOS 13 或更高版本的 Apple 芯片 Mac** 上下载 [Kgame-Installer-0.4.4-darwin-arm64.dmg](https://github.com/kense-labs/kgame/releases/download/v0.4.4/Kgame-Installer-0.4.4-darwin-arm64.dmg)。打开磁盘映像，将 **kgame** 拖入「应用程序」。
2. 在侧栏点「新建游戏」，从「游戏模板」中选择《潮汐邮差》。确认保存位置，点「创建游戏」。kgame 会新建项目并在工作室打开。
3. 在侧栏点「试玩当前版本」，在游戏窗口按**回车**开始。用 **WASD** 或方向键掌舵，按**空格**加速。按 **P** 暂停或继续，按 **R** 重开。单人试玩时切换窗口会自动暂停。
4. 试着延长一局的时间。回到工作室，点「调整参数」，将「每局时长」从 75 秒改为 90 秒，再点「保存并试玩」。

发布版应用已包含原生播放器、KRun、knix 和预编译游戏。创建和试玩模板支持离线操作，无需 Python、浏览器或模型账号。

**从 0.3.3 升级**时，请先保存草稿、结束任务并退出旧版，再将安装包中的 kgame 拖入「应用程序」并打开。应用标识已变更，旧版更新器无法直接安装。原有配置和聊天记录保留在原位置。后续版本可在「设置 → 常规」中更新。

## 选择游戏类型

点「新建游戏」，选择「2D 游戏」或「3D 游戏」后挑选玩法。也可以搜索「卡牌」「平台跳跃」或「即时战略」。展开类型查看操作和目标，点「创建并试玩」后会在所选目录新建项目，打开原生游戏窗口。

每种类型有自己的规则、画面和胜负条件。以「卡牌」为例，《日月潮汐》每轮有三点能量。点击手牌或用左右键选牌、空格打出，按 ↓ 换手。按日、月、潮的顺序连携，六轮内取得十分即可获胜。

也可以输入自己的创意。kgame 会匹配一个可玩的原型，把后续制作目标写入 `GAME_BRIEF.md`。各类型的玩法代码位于 `genres/` 目录中。VR 和 AR 使用桌面操作模拟。

### 3D 与局域网联机

KRun 每秒运行 20 步 KX 模拟。随项目提供的 [KX 三维组件](assets/game/kx/src/domain/spatial3d.k) 保存实体位置、尺寸与朝向，[场景代码](assets/game/genres/world.k) 负责玩法和布景。macOS 播放器用 SceneKit 绘制网格，处理遮挡、光照和点选。按住右键拖动可转动镜头，滚轮缩放，双击右键复位。

- 选择 **3D 平台跳跃**，用 ↑ ↓ 对准前后的平台，再向右起跳。**3D 飞行模拟**要同时对准高度和横向位置。开放世界可跳跃，第一人称射击使用三维射线判定。卡牌、棋盘等沿用原有回合规则，可以直接操作立体桌面上的手牌。
- 大型多人在线（星港共建）、棋盘桌游、派对、体育、多人竞技场、大逃杀、多人合作和团体竞赛这八种玩法的 2D、3D 版本都支持两人联机。两台 Mac 在同一局域网打开相同构建、相同时限和模式的游戏。房主选择「联机 → 创建局域网房间」，私下分享五分钟内有效的一次性邀请。另一方在「联机 → 加入房间」粘贴邀请。按 Esc 离开。
- 每一端都运行 KRun，按相同顺序执行双方输入并核对状态。每个房间限两名玩家，无公网匹配或常驻服务器。暂停、回看和标记仅限单人试玩。

## 游戏模板

在「新建游戏 → 游戏模板」中选择以下五款游戏，也可以单独下载[模板包](https://github.com/kense-labs/kgame/releases/download/v0.4.4/Kgame-0.4.4-starters.zip)。

<p align="center">
  <img src="docs/duel.png" alt="Pulse Duel" width="49%" />
  <img src="docs/frontier.png" alt="Windward Isles" width="49%" />
</p>

| 游戏 | 目标 | 空格键 |
| --- | --- | --- |
| 潮汐邮差 · `tide` | 绕过岛礁和水母，送达五封信。 | 加速 |
| 星轨采集 · `orbit` | 借惯性避开卫星，收集五枚星核。 | 制动 |
| 芽芽跳台 · `sprout` | 跳上树冠，避开甲虫，摘下五朵花。 | 跳跃 |
| 流光对决 · `duel` | 2D 格斗。左右移动，上跳下挡，在对手之前命中五次。 | 出拳 |
| 风屿寻踪 · `frontier` | 3D 开放世界。上下前进后退，左右转向，自选路线点亮五座地标。 | 跳跃 |

在 `game.json` 里改标题、玩法说明和时限（10–600 秒），在 `game.k` 里改物理、碰撞和计分规则。KRun 通过 knix 执行 Linux 游戏程序，KX 每 50 毫秒推进一次模拟。原生播放器用 Core Graphics 绘制四款 2D 游戏，用 SceneKit 渲染《风屿寻踪》。修改 `index.html` 只会影响网页导出版本。

## 在工作室试玩和改进游戏

1. **打开游戏。** 按 **⌘O** 打开游戏主项目文件夹，进入工作室。按类型或创意创建的项目会同时显示可玩原型和 `GAME_BRIEF.md` 中的制作目标。点「按简报改进」起草修改任务，或用「验收玩法」要求智能体逐项核对目标，不修改文件。
2. **先玩一局。** 在侧栏点「试玩当前版本」。单人试玩时按 **P** 暂停，拖动时间轴回看最近 15 秒。用 **← →** 前后查看快照，用 **⇧← ⇧→** 跳到事件。从早先的位置继续会改写后面的试玩轨迹。
3. **把问题带回项目。** 按 **M** 标记当前场景。回到工作室的「试玩标记」，选择「同输入复测」检查相同模式和时长下的结果，或点「新建修复任务」。「附上回放」把输入记录加入可编辑草稿。确认派工前不会把标记发给模型。标记只在本次应用运行期间保留，最多 16 条。
4. **检查修改。** 在「调整参数」修改一局时长，保存并试玩。也可以在试玩窗口按 **⌘R** 载入磁盘上的修改。在准备画面按 **C**，用先前最多 3 秒的输入对照新旧版本。快照一致只说明采样到的状态相符。
5. **安排下一步。** 「制作任务」优先显示待处理和进行中的工作。点击任务直接检查负责的智能体、审批和调试。平时收起「讨论记录」，需要追问时再展开。「全部」可查其他项目和任务的原始对话。

![工作室中的游戏项目与任务状态，使用本地示例数据](docs/production.png)

[查看卡牌项目的制作目标和验收说明](docs/game-brief.png) · [查看四个游戏的分屏工作室](docs/studio-split.png)

![风屿寻踪用同一组输入对照 240 秒和 180 秒两版](docs/play-compare.png)

「自动试玩」用 KRun 检查开局、类型专属操作、松键、重开、回放和超时。修改游戏源码或设置后请重新检查。通过报告里的「复制 MCP 配置」可接入当前游戏的 `kgame_project`、`kgame_audit` 和 `kgame_replay`。

## 和智能体一起制作

从侧栏打开**工作室**，选择一个、两个或四个面板。点击面板标题，选择整个项目，或一段会话及其分派的任务。例如，左边看项目全貌，右边跟进关卡设计会话。

![工作室四分屏，左上角项目的镜头测试失败，可沿分支定位任务](docs/studio.png)

*四个项目并排查看，图中使用示例任务记录。*

- **分派任务**。每行写一项工作，最多八项。确认分支、模型和权限后再开始。Git 项目默认给每项任务创建独立工作树。选择共享目录时，请避免多人同时修改同一文件。
- **调试和试玩**。例如，点击负责镜头的智能体，选择「调试」，写下“连续跳跃时视角向右漂移”，再按 ⌘↵ 发送。「复现并修复」会先填入可编辑的指令。修复后，点击任务内的「试玩」，打开这个分支上的游戏。
- **跟进问题**。支持实时指挥的 Codex 任务运行时可以追加指令。失败或中止的纯文本任务可以先检查原文再重试。工具需要审批时，展开请求核对内容，选择允许一次或拒绝。不能完整显示的请求仍在原会话中处理。
- **查看进度**。切换「按状态」或「按小队」，点击任务就能回到对应的检视器。展开「详情」可查看最近回复、用时和令牌统计。

### 团队工具

- [八项游戏技能](assets/game/skills)涵盖玩法、关卡、动画、界面与操作、音效、游戏 AI、性能和跨平台测试。在「技能与工具 → 游戏制作」中点击「安装」，再选「加载到对话」。
- 任务执行中也能继续说话。Codex 可接收当轮指令，其他模型会依次处理排队的消息。说「停止当前任务」可中断执行。静音时，未发送的指令退回草稿。
- 按 **⇧⌘Space** 听写草稿，确认后手动发送。选择「语音聊天 → 开始通话」后，应用会在你停顿时把转写文本发给界面上显示的模型，并朗读回复。静音或结束通话即可停止。
- 在「设置 → 模型」中连接模型 API、Ollama、Claude Code、Codex 或 Grok。试试 `/plan 让第一次投递更容易，保留最后一个浮标的位置`。先看方案，实施后在「更改」里检查修改。
- 启用 Grok 后，可输入 `/orch --backend grok 检查船与岛礁的碰撞规则`，用 `/orch status` 跟进进度。在 Git 项目中，各智能体从父工作树的 HEAD 创建独立工作树，彼此看不到尚未提交的修改。
- 在 Git 项目中并行启动 Codex 和 Grok，各用一个独立分支。先配置并启用两个客户端。在项目目录中执行下方前两行，再将 `RUN_ID` 换成返回的 `run_id`。运行会消耗模型额度。

```sh
kgame=/Applications/kgame.app/Contents/MacOS/Kgame
"$kgame" --cli orch create "Balance the card timer"
"$kgame" --cli orch parallel RUN_ID designer "Review the hand timer" --backend codex \
  --and explore "Check the tutorial duration" --backend grok
"$kgame" --cli orch collect RUN_ID
```

## 自动化测试

打开游戏项目，在侧栏选择**自动化**。点击模板后先检查项目路径和触发时间。点「测试」试跑，查看执行记录，确认后再保存定时任务。

| 模板 | 检查内容 | 执行方式 |
| --- | --- | --- |
| 游戏启动测试 | 加载游戏，检查第一帧是否响应移动输入 | 本机 KRun |
| 玩法回归测试 | 检查移动、重开、相同输入回放和超时判负 | 本机 KRun |
| 复现游戏 Bug | 根据变更和失败日志定位触发条件，记录最短复现步骤 | 已配置的智能体 |
| 排查玩法边界 | 检查碰撞、组合按键、暂停恢复和最后一帧的胜负判定 | 已配置的智能体 |

前两项可离线运行，适用于内置原型。修改玩法规则后，请同步调整项目测试。智能体任务可在执行前修改提示词，实际覆盖范围取决于项目现有测试和模型能力。

## 命令行

安装应用后，可以从终端列出模板并创建项目。创建命令返回项目路径，可直接传给测试命令。

```sh
kgame=/Applications/kgame.app/Contents/MacOS/Kgame
"$kgame" --cli game list
"$kgame" --cli game genres
"$kgame" --cli game new 3d-farming .
project=$("$kgame" --cli game new tide .)
"$kgame" --cli game check "$project"
"$kgame" --cli game regression "$project"
```

命令行检查使用 `/usr/bin/python3`。在 macOS 上，执行 `/Applications/kgame.app/Contents/Helpers/kgame-player "$project"` 可直接打开原生游戏窗口。在模板目录中，执行 `python3 run.py --open` 也能启动已安装的原生播放器。

### 跨平台测试与可选网页导出

解压 [Kgame-0.4.4-starters.zip](https://github.com/kense-labs/kgame/releases/download/v0.4.4/Kgame-0.4.4-starters.zip)。模板包包含原有五款游戏，每款均提供 ARM64 和 x86-64 两种 Linux 游戏程序。其他类型的项目可在应用中或用 `--cli game new` 创建。若要在 Apple 芯片 Mac、Linux ARM64、Linux x86-64 或 Windows x64 上进行无界面测试，请安装 Python 3 和对应平台的 [KRun 和 knix](https://github.com/kense-labs/krun/releases)。运行第三方项目之前请先检查代码。进入包含 `game.json` 的目录，执行以下命令。

```sh
python3 run.py --check
python3 run.py --regression
```

网页导出仅支持原有五款游戏。如需测试网页和触控操作，请单独执行 `python3 run.py --port 0`，打开终端输出的 `127.0.0.1` 地址。结束时在终端按 **Control+C**。此命令与 `--open` 分开使用。

## 开发与验证

在 Apple 芯片 Mac 上安装 Git、Xcode 命令行工具和 [K 编译器](https://github.com/kense-labs/klang)。仓库已包含 [KGPUI](vendor/kgpui) 和 [UI](vendor/ui) 源码。

```sh
git clone https://github.com/kense-labs/kgame.git
cd kgame
make run
```

运行 `make check`、`make test` 和 `make cli-test` 检查桌面端代码和命令行工具。若要构建支持原生试玩的本地应用，请按 [macOS 打包说明](scripts/release-macos.md) 准备 KRun 和 Zig，将 `KGAME_KRUN_DIST` 指向解压后的运行时目录，再执行 `make app`。原生播放器与运行时都随应用打包。

修改游戏的 K 源码或缺少匹配的预编译程序时，重新编译需要 K 和 [Zig](https://ziglang.org/download/)。原生播放器也支持单独安装 Zig。将发行包解压至 `~/Library/Application Support/kgame/Toolchains/zig/`，让 `zig` 可执行文件与 `lib` 目录同级。在命令行备好 Python 3、K、Zig、KRun 和 knix 后，运行 `python3 tests/game_templates.py` 即可自动试玩并通关原有五款游戏。

在 Apple 芯片 Mac 上，构建完成后依次执行以下测试。渲染测试需要图形设备。联机测试默认使用本机回环。设置 `KGAME_TEST_LAN=1` 会再用本机局域网地址短暂开房并由本机第二个进程加入。

```sh
app=target/Kgame.app
bash tests/play_world.sh "$app"
bash tests/play_studio.sh "$app"
bash tests/play_network.sh "$app"
python3 -IB tests/game_catalog.py "$app"
contents="$PWD/$app/Contents"
KRUN="$contents/Helpers/krun" KRUN_KNIX_BIN="$contents/Helpers/knix" \
  python3 -IB tests/genre_playthrough.py "$contents/Resources/prebuilt/game-aarch64" --both
```

以下协作测试为可选项，会向两个已登录的客户端发送临时游戏项目任务并消耗模型额度。请将模型名换成账号已启用的型号。

```sh
python3 -IB tests/live_game_collaboration.py target/Kgame.app --live --dimension 3d \
  --codex-model CODEX_MODEL --grok-model GROK_MODEL
```

[项目指南](assets/game/README.md) · [架构说明](ARCHITECTURE.md) · [macOS 打包](scripts/release-macos.md) · [更新记录](CHANGELOG.md) · [参与贡献](CONTRIBUTING.md) · [问题反馈](https://github.com/kense-labs/kgame/issues)

## 隐私与数据

kgame 沿用配置目录 `~/.kwrok` 和聊天记录目录 `~/.kar-k/k-v1`。语音识别在本机完成。所选模型服务商可能收到转写文本、对话历史、附件和工具输出。详见[数据存储与网络访问](KGAME_DATA.md)和 [GitHub 登录指南](GITHUB_LOGIN.zh.md)。

## 许可证

kgame 采用 [MIT 许可证](LICENSE)。第三方组件保留各自的许可证，详见 [NOTICE](NOTICE)。
