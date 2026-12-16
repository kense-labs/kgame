<div align="center">
  <img src="assets/icons/Kgame.svg" alt="Kgame 图标" width="96" height="96" />
  <h1>Kgame</h1>
  <p><strong>原生 macOS 游戏创作工作台，和 AI 智能体一起设计、制作与试玩游戏。</strong></p>
  <p>
    <a href="https://github.com/kense-labs/Kgame/releases/tag/v0.4.1"><img src="https://img.shields.io/badge/release-v0.4.1-4f46e5" alt="Kgame v0.4.1" /></a>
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

先玩一局，改一条规则，再试试手感。每款模板都带有 [KX](https://github.com/kense-labs/kx) 游戏模拟代码、浏览器界面和本地启动脚本。你可以自己动手，也可以让智能体协助设计关卡、调整操作或验证改动。

![在浏览器里试玩潮汐邮差，驾驶帆船穿过岛屿之间的水母，驶向发光的浮标](docs/tide.png)

*《潮汐邮差》在 WebKit 中的实机画面。你有 75 秒送达五封信。五款游戏的界面文字均为中文。*

## 快速开始

1. 在运行 **macOS 13 或更高版本的 Apple 芯片 Mac** 上下载 [Kgame-Installer-0.4.1-darwin-arm64.dmg](https://github.com/kense-labs/Kgame/releases/download/v0.4.1/Kgame-Installer-0.4.1-darwin-arm64.dmg)。打开磁盘映像，将 **Kgame** 拖入「应用程序」。
2. 按 **⌘O** 打开一个文件夹。在「自定义 → 游戏制作」中选一款模板，点击「创建」。Kgame 会新建并打开一个子文件夹，保留已有项目。
3. 点击「运行游戏」。在浏览器中按 **Enter** 开始，用 **WASD** 或方向键移动，按 **P** 暂停。也可以直接使用屏幕上的触控按钮。
4. 试着延长一局的时间。在游戏终端按 **Control+C** 停止服务，把《潮汐邮差》`game.json` 中的 `seconds` 从 `75` 改为 `90`，再点「运行游戏」。

发布版应用已包含 [KRun](https://github.com/kense-labs/krun)、knix 和预编译游戏。「运行游戏」会调用 `/usr/bin/python3`。如果 macOS 提示安装 Xcode 命令行工具，请按提示操作。创建和试玩模板无需模型账号。

**从 0.3.3 升级**时，请先保存草稿、结束任务并退出旧版，再将安装包中的 Kgame 拖入「应用程序」并打开。应用标识已变更，旧版更新器无法直接安装。原有配置和聊天记录保留在原位置。后续版本可在「设置 → 常规」中更新。

## 选择游戏类型

进入「自定义 → 游戏制作 → 按类型创建」，选择 2D 或 3D，再选玩法。内置 60 种类型，涵盖格斗、开放世界、卡牌、经营、策略、角色扮演、音乐、竞技和互动叙事等。搜索框也接受组合创意，例如「在浮岛上经营农场，夜晚用卡牌守护作物」。

每个类型标明所用的可玩原型。Kgame 会为所选玩法生成 `GAME_BRIEF.md` 和一条待确认的智能体指令。你可以修改目标、玩法与验收条件，再发送给已配置的模型。类型库提供制作方案，下面五款是开箱即玩的独立原型。选择多人或 VR 等类型后，仍需实现并验证相应的网络或设备支持。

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

在 `game.json` 里改标题和时限，在 `index.html` 里改画面和操作，在 `game.k` 里改物理、碰撞和计分规则。KX 每 50 毫秒推进一次模拟。KRun 通过 knix 执行 Linux 游戏程序。KRun 不可用时，模拟会停止。

## 和智能体一起制作

在左侧打开**任务看板**。按状态查看待审批、运行和完成的任务，或按小队检查每批任务的完成数。点击可用的卡片回到对应的工作树和对话。点击「分派任务」可按行填写多项工作，审核后再启动。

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
kgame=/Applications/Kgame.app/Contents/MacOS/Kgame
"$kgame" --cli game list
"$kgame" --cli game genres
"$kgame" --cli game new 3d-farming .
project=$("$kgame" --cli game new tide .)
"$kgame" --cli game check "$project"
"$kgame" --cli game regression "$project"
```

如需独立运行，请解压 [Kgame-0.4.1-starters.zip](https://github.com/kense-labs/Kgame/releases/download/v0.4.1/Kgame-0.4.1-starters.zip)，打开其中任一游戏文件夹。安装 Python 3 和[带 knix 的 KRun](https://github.com/kense-labs/krun/releases)，在包含 `game.json` 的目录里运行以下命令。

```sh
python3 run.py --check
python3 run.py --port 0 --open
```

### 平台限制

模板包提供 ARM64 和 x86-64 两种 Linux 游戏程序。五款游戏在 Apple 芯片 Mac、[Linux ARM64、Linux x86-64 和 Windows x64](https://github.com/kense-labs/Kgame/actions/runs/49811527202) 上均通过了 KRun 玩法和本地 HTTP 接口测试。图形和输入在 macOS WebKit 中验证。其他系统需要对应平台的 KRun 和 knix。预览服务只监听 `127.0.0.1`。运行第三方项目之前请先检查代码。若修改了 `run.py`，请核对内容后手动启动。

## 开发与验证

在 Apple 芯片 Mac 上安装 Git、Xcode 命令行工具和 [K 编译器](https://github.com/kense-labs/klang)。仓库已包含 [KGPUI](vendor/kgpui) 和 [UI](vendor/ui) 源码。

```sh
git clone https://github.com/kense-labs/Kgame.git
cd Kgame
make run
```

运行 `make check`、`make test` 和 `make cli-test` 检查桌面端代码和命令行工具。运行 `make app` 构建本地应用包。

修改游戏的 K 源码或缺少匹配的预编译程序时，重新编译还需要 [Zig](https://ziglang.org/download/)。备好 Python 3、K、Zig、KRun 和 knix 后，运行 `python3 tests/game_templates.py` 即可自动试玩并通关五款游戏。

[项目指南](assets/game/README.md) · [架构说明](ARCHITECTURE.md) · [macOS 打包](scripts/release-macos.md) · [更新记录](CHANGELOG.md) · [参与贡献](CONTRIBUTING.md) · [问题反馈](https://github.com/kense-labs/Kgame/issues)

## 隐私与数据

Kgame 沿用配置目录 `~/.kwrok` 和聊天记录目录 `~/.kar-k/k-v1`。语音识别在本机完成。所选模型服务商可能收到转写文本、对话历史、附件和工具输出。详见[数据存储与网络访问](KGAME_DATA.md)和 [GitHub 登录指南](GITHUB_LOGIN.zh.md)。

## 许可证

Kgame 采用 [MIT 许可证](LICENSE)。第三方组件保留各自的许可证，详见 [NOTICE](NOTICE)。
