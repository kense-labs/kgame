<div align="center">
  <img src="assets/icons/Kwork.svg" alt="Kwork 图标" width="96" height="96" />
  <h1>Kwork</h1>
  <p><strong>原生 macOS 智能体工作台，集成项目对话、Git 工作树与代码审查。</strong></p>
  <p>
    <a href="https://github.com/kense-labs/kwork/releases/latest"><img src="https://img.shields.io/github/v/release/kense-labs/kwork?label=release&color=4f46e5" alt="最新版本" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2da44e" alt="许可证" /></a>
    <img src="https://img.shields.io/badge/macOS-Apple%20Silicon-111827" alt="macOS Apple Silicon" />
    <img src="https://img.shields.io/badge/built%20with-K%20%2B%20KGPUI-ea580c" alt="K 与 KGPUI" />
  </p>
  <p>
    <a href="README.md">English</a> ·
    <strong>简体中文</strong> ·
    <a href="#下载与安装">下载安装</a> ·
    <a href="#打开第一个项目">打开项目</a> ·
    <a href="#构建与验证">构建验证</a> ·
    <a href="#隐私与数据">隐私说明</a> ·
    <a href="https://github.com/kense-labs/kwork/issues">反馈问题</a>
  </p>
</div>

---

在 Kwork 里，你可以让智能体追踪一个问题，在浏览器中框选出错的区域，随后对照聊天记录逐行审查修改。需要深入编辑时，按 **⇧⌘N** 即可在 [KStudio](https://github.com/kense-labs/kstudio) 中打开当前工作树。

## 核心特性

- **自选模型** — 连接模型 API、本机 Ollama 服务或已授权的 CLI，按需启用模型，并为新对话和 Explore 智能体选择默认模型。
- **规划与多任务** — 先审阅只读计划，再决定是否执行。多任务模式支持一次预览最多八项任务，可能改到相同文件的任务可使用独立 Git 工作树。
- **文件与审查** — 查看智能体读过的文件，点击链接预览 Markdown 文档，并排对照变更并逐行添加审查意见。
- **项目工具** — 在交互式 zsh 终端中执行命令，批注网页，用画布起草 Markdown 文档，或在应用运行时定期执行自动化任务。

### v0.3.2 新变化

- 根据模型能力显示 **Effort**、**Context** 和 **Fast**，每个模型分别记住上次选择。
- 跨轮次保留目标，运行中可向 Codex 补充指令。流式回复按实际顺序穿插显示工具调用。
- 在 Kwork 市场批量预览和安装插件的技能文档。通过预设或 JSON 添加 MCP 服务，确认后按需连接。
- 在终端提示符处直接输入命令。选中空白对话时保留侧栏条目，Markdown 表格支持中文与表情混排，等待回复时保留进度动效。

更多变化见[更新记录](CHANGELOG.md)。

## 下载与安装

### macOS（Apple Silicon）

1. 前往 [GitHub Releases](https://github.com/kense-labs/kwork/releases/latest)，下载 `Kwork-Installer-<版本>-darwin-arm64.dmg`。
2. 打开磁盘映像，将 **Kwork** 拖入「应用程序」文件夹。
3. 启动 Kwork，按 **⌘O** 打开本地文件夹。

在「设置 → 常规」中点击版本右侧的「更新」检查新版本。有新版本时，Kwork 会打开发行页面。应用更新检查和托管 CLI 自动更新可分别开关。

### 从源码启动

安装 Xcode Command Line Tools、Git 和 [K 编译器](https://github.com/kense-labs/klang)，确保终端可执行 `k`。

```sh
git clone https://github.com/kense-labs/kwork.git
cd kwork
make run
```

## 打开第一个项目

### 登录 GitHub

打开侧栏左下角的账户菜单，选择「使用 GitHub 登录」。可使用本机凭据或个人访问令牌。如需浏览器授权，在「设置浏览器登录」中填入已启用 Device Flow 的 GitHub OAuth App 公开 Client ID。详细步骤见 [GitHub 登录指南](GITHUB_LOGIN.zh.md)。

在「新建项目 → 工作区」选择本地文件夹或 GitHub 仓库。确认创建后，Kwork 才会克隆所选远程仓库。模型服务需要单独授权。

### 连接模型

打开「设置 → 模型」。Kwork 仅在你选择安装时下载相应 CLI。

| 连接方式 | 配置步骤 |
| --- | --- |
| 对话 CLI | 为 Claude Code、Codex 或 Grok Build 选择「安装并登录」。已在本机登录的 CLI 可直接启用。刷新列表后勾选需要的模型。 |
| 模型 API | 配置服务商、密钥与模型 ID。使用兼容服务时，填入对应的接口地址。 |
| 终端 CLI | 可分别安装 Gemini、OpenCode、GitHub Copilot、Qwen Code、Pi 或 Kilo。在相应工具的终端中登录并选择模型。 |

对话模型菜单只显示支持直接对话的服务。实际可用模型由服务商和账户权限决定。

### 试一次任务

1. 输入 `/plan 梳理登录流程，提出回归测试方案`，先审阅步骤。
2. 输入 `/goal 补充回归测试并运行`，让对话持续跟进该目标。用 `/goal status` 查看状态，或用 `/goal pause` 暂停。
3. 打开「更改」逐行检查修改，在「终端」运行自己的验证命令。

在「自定义」中可先预览插件的 `SKILL.md` 文档，再决定是否安装。进入「管理 → MCP」，核对命令或服务器网址，确认安装后点「连接」查看工具列表。本地命令可能需要额外安装依赖。

### 常用快捷键

| 操作 | macOS |
| --- | --- |
| 打开本地文件夹 | `⌘O` |
| 查找文件 | `⌘P` |
| 搜索命令 | `⌘K` |
| 切换左侧栏 / 右侧应用面板 | `⌘B` / `⌥⌘B` |
| 在 KStudio 中打开当前工作树 | `⇧⌘N` |
| 打开设置 | `⌘,` |

## 构建与验证

仓库已包含 [KGPUI](vendor/kgpui) 和 [UI](vendor/ui) 源码。运行 `make app` 可在本地生成 `target/Kwork.app`。需要内置 KStudio 时，将 `KSTUDIO_APP` 设为应用路径，再运行 `KSTUDIO_REQUIRED=1 make app` 以验证并打包。

| 命令 | 验证内容 |
| --- | --- |
| `make check` | K 源码与类型检查 |
| `make smoke` | 隔离配置下的桌面渲染 |
| `make test` | 对话、GitHub 登录、Git、输入与渲染等 K 测试 |
| `make cli-test` | Kar 历史、分支、回滚与冲突恢复 |
| `make desktop-test` | 通过 `agent-desktop` 在独立的 KworkReview 中运行桌面流程 |

详见[架构说明](ARCHITECTURE.md)、[桌面测试场景](tests/desktop_suite.k)和 [macOS 发布指南](scripts/release-macos.md)。

## 隐私与数据

Kwork 默认将设置保存在 `~/.kwrok`，Kar 历史记录保存在 `~/.kar-k/k-v1`。新的 GitHub 令牌由 macOS 钥匙串保存。模型服务的配置文件可能包含密钥，请妥善保管。

对话历史、附件、网页批注和工具输出可能发送给所选服务商，发送前请检查内容。详见[数据存储与网络访问说明](KWORK_DATA.md)。

## 许可证

Kwork 使用 [MIT 许可证](LICENSE)。第三方组件保留各自的许可证，详见 [NOTICE](NOTICE)。
