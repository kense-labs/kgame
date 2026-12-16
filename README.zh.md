<div align="center">
  <img src="assets/icons/Kgame.svg" alt="kgame 图标" width="96" height="96" />
  <h1>kgame</h1>
  <p><strong>原生 macOS 游戏创作工作台，和 AI 智能体一起设计、制作与试玩游戏。</strong></p>
  <p>
    <a href="https://github.com/kense-labs/kgame/releases/tag/v0.4.3"><img src="https://img.shields.io/badge/release-v0.4.3-4f46e5" alt="kgame v0.4.3" /></a>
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

先玩一局，改一条规则，再试试手感。五款模板都能在独立的 macOS 原生窗口中试玩。游戏规则由 [KX](https://github.com/kense-labs/kx) 模拟，[KRun](https://github.com/kense-labs/krun) 负责在本机运行游戏。你可以自己动手，也可以让智能体协助设计关卡、调整操作或验证改动。

![潮汐邮差中，帆船穿过岛屿之间的水母，驶向发光的浮标](docs/tide.png)

*《潮汐邮差》要求你在 75 秒内送达五封信。游戏截图来自 macOS 原生播放器。五款游戏的界面文字均为中文。*

## 快速开始

1. 在运行 **macOS 13 或更高版本的 Apple 芯片 Mac** 上下载 [Kgame-Installer-0.4.3-darwin-arm64.dmg](https://github.com/kense-labs/kgame/releases/download/v0.4.3/Kgame-Installer-0.4.3-darwin-arm64.dmg)。打开磁盘映像，将 **kgame** 拖入「应用程序」。
2. 按 **⌘O** 打开一个文件夹。在「自定义 → 游戏制作」中选一款模板，点击「创建」。kgame 会新建并打开一个子文件夹，保留已有项目。
3. 点击「运行游戏」，在游戏窗口按**回车**开始，用 **WASD** 或方向键移动，按**空格**执行游戏动作。按 **P** 暂停或继续，按 **R** 重开。切换到其他窗口时，游戏会自动暂停。
4. 试着延长一局的时间。关闭游戏窗口，把《潮汐邮差》`game.json` 中的 `seconds` 从 `75` 改为 `90`，保存后再点「运行游戏」。

发布版应用已包含原生播放器、KRun、knix 和预编译游戏。创建和试玩模板支持离线操作，无需 Python、浏览器或模型账号。

**从 0.3.3 升级**时，请先保存草稿、结束任务并退出旧版，再将安装包中的 kgame 拖入「应用程序」并打开。应用标识已变更，旧版更新器无法直接安装。原有配置和聊天记录保留在原位置。后续版本可在「设置 → 常规」中更新。

## 选择游戏类型

进入「自定义 → 游戏制作 → 按类型创建」，选择 2D 或 3D，再选玩法。内置 60 种类型，涵盖格斗、开放世界、卡牌、经营、策略、角色扮演、音乐、竞技和互动叙事等。搜索框也接受组合创意，例如「在浮岛上经营农场，夜晚用卡牌守护作物」。

每个类型标明所用的可玩原型。kgame 会为所选玩法生成 `GAME_BRIEF.md` 和一条待确认的智能体指令。你可以修改目标、玩法与验收条件，再发送给已配置的模型。类型库提供制作方案，下面五款是开箱即玩的独立原型。选择多人或 VR 等类型后，仍需实现并验证相应的网络或设备支持。

## 游戏模板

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

## 和智能体一起制作

从侧栏打开**任务看板**。在「工作室」中选择一个、两个或四个面板。点击面板标题，选择整个项目，或一段会话及其分派的任务。例如，左边看项目全貌，右边跟进关卡设计会话。

![工作室四分屏，左上角项目的镜头测试失败，可沿分支定位任务](docs/studio.png)

*四个项目并排查看，图中使用示例任务记录。*

- **分派任务**。每行写一项工作，最多八项。确认分支、模型和权限后再开始。Git 项目默认给每项任务创建独立工作树。选择共享目录时，请避免多人同时修改同一文件。
- **调试和试玩**。例如，点击负责镜头的智能体，选择「调试」，写下“连续跳跃时视角向右漂移”，再按 ⌘↵ 发送。「复现并修复」会先填入可编辑的指令。修复后，点击任务内的「试玩」，打开这个分支上的游戏。
- **跟进问题**。支持实时指挥的 Codex 任务运行时可以追加指令。失败或中止的纯文本任务可以先检查原文再重试。工具需要审批时，展开请求核对内容，选择允许一次或拒绝。不能完整显示的请求仍在原会话中处理。
- **查看进度**。切换「按状态」或「按小队」，点击任务就能回到对应的检视器。展开「详情」可查看最近回复、用时和令牌统计。

### 团队工具

- [八项游戏技能](assets/game/skills)涵盖玩法、关卡、动画、界面与操作、音效、游戏 AI、性能和跨平台测试。在「自定义 → 游戏制作」中点击「安装」，再选「加载到对话」。
- 任务执行中也能继续说话。Codex 可接收当轮指令，其他模型会依次处理排队的消息。说「停止当前任务」可中断执行。静音时，未发送的指令退回草稿。
- 按 **⇧⌘Space** 听写草稿，确认后手动发送。选择「语音聊天 → 开始通话」后，应用会在你停顿时把转写文本发给界面上显示的模型，并朗读回复。静音或结束通话即可停止。
- 在「设置 → 模型」中连接模型 API、Ollama、Claude Code、Codex 或 Grok。试试 `/plan 让第一次投递更容易，保留最后一个浮标的位置`。先看方案，实施后在「更改」里检查修改。
- 启用 Grok 后，可输入 `/orch --backend grok 检查船与岛礁的碰撞规则`，用 `/orch status` 跟进进度。在 Git 项目中，各智能体从父工作树的 HEAD 创建独立工作树，彼此看不到尚未提交的修改。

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

命令行检查使用 `/usr/bin/python3`。在 macOS 上，执行 `/Applications/kgame.app/Contents/Helpers/kgame-player "$project"` 可直接打开原生游戏窗口。在 0.4.3 模板目录中，执行 `python3 run.py --open` 也能启动已安装的原生播放器。

### 跨平台测试与可选网页导出

解压 [Kgame-0.4.3-starters.zip](https://github.com/kense-labs/kgame/releases/download/v0.4.3/Kgame-0.4.3-starters.zip)。模板包提供 ARM64 和 x86-64 两种 Linux 游戏程序。若要在 Apple 芯片 Mac、Linux ARM64、Linux x86-64 或 Windows x64 上进行无界面测试，请安装 Python 3 和对应平台的 [KRun 和 knix](https://github.com/kense-labs/krun/releases)。运行第三方项目之前请先检查代码。进入包含 `game.json` 的目录，执行以下命令。

```sh
python3 run.py --check
python3 run.py --regression
```

如需测试原有的网页导出和触控操作，请单独执行 `python3 run.py --port 0`，打开终端输出的 `127.0.0.1` 地址。结束时在终端按 **Control+C**。此命令与 `--open` 分开使用。

## 开发与验证

在 Apple 芯片 Mac 上安装 Git、Xcode 命令行工具和 [K 编译器](https://github.com/kense-labs/klang)。仓库已包含 [KGPUI](vendor/kgpui) 和 [UI](vendor/ui) 源码。

```sh
git clone https://github.com/kense-labs/kgame.git
cd kgame
make run
```

运行 `make check`、`make test` 和 `make cli-test` 检查桌面端代码和命令行工具。若要构建支持「运行游戏」的本地应用，请按 [macOS 打包说明](scripts/release-macos.md) 准备 KRun 和 Zig，将 `KGAME_KRUN_DIST` 指向解压后的运行时目录，再执行 `make app`。原生播放器与运行时都随应用打包。

修改游戏的 K 源码或缺少匹配的预编译程序时，重新编译还需要 [Zig](https://ziglang.org/download/)。原生播放器也支持单独安装 Zig。将发行包解压至 `~/Library/Application Support/kgame/Toolchains/zig/`，让 `zig` 可执行文件与 `lib` 目录同级。在命令行备好 Python 3、K、Zig、KRun 和 knix 后，运行 `python3 tests/game_templates.py` 即可自动试玩并通关五款游戏。

[项目指南](assets/game/README.md) · [架构说明](ARCHITECTURE.md) · [macOS 打包](scripts/release-macos.md) · [更新记录](CHANGELOG.md) · [参与贡献](CONTRIBUTING.md) · [问题反馈](https://github.com/kense-labs/kgame/issues)

## 隐私与数据

kgame 沿用配置目录 `~/.kwrok` 和聊天记录目录 `~/.kar-k/k-v1`。语音识别在本机完成。所选模型服务商可能收到转写文本、对话历史、附件和工具输出。详见[数据存储与网络访问](KGAME_DATA.md)和 [GitHub 登录指南](GITHUB_LOGIN.zh.md)。

## 许可证

kgame 采用 [MIT 许可证](LICENSE)。第三方组件保留各自的许可证，详见 [NOTICE](NOTICE)。
