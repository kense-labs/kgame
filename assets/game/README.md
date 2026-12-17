# kgame · KX + KRun

在 macOS 上用 kgame 0.4.4 或更新版本打开此目录，点击「运行游戏」。独立游戏窗口使用原生图形。按回车开始，方向键或 WASD 移动，空格操作，P 暂停，R 重开。关闭窗口即可结束。请先检查第三方项目的代码。

On macOS, open this folder in kgame 0.4.4 or later and click **Play**. Press Return to start, the arrows or WASD to move, Space for the action, P to pause and R to restart. Close the native window to stop. Review third-party projects before running them.

| File | 用途 | Purpose |
| --- | --- | --- |
| game.json | 模式、标题与时限 | Game mode, title and time limit |
| genres/*.k | 类型对应的规则、输入和胜负判定 | Per-genre actions and win conditions |
| game.k | 固定步长模拟 | Fixed-step simulation |
| kx/ | KX 引擎与许可证 | Engine and license |
| run.py | 编译、校验和命令行启动 | Build, verification and CLI launch |
| index.html | 仅旧版五款支持网页导出 | Web export for the five original games only |

## 命令行 · CLI

For headless tests, install Python 3 and the [KRun](https://github.com/kense-labs/krun) distribution with knix for your platform. Install [K](https://github.com/kense-labs/klang) and Zig when changing the simulation or building without a matching precompiled guest.

```sh
python3 run.py --check
python3 run.py --regression
```

KRun executes the game on macOS ARM64, Linux ARM64, Linux x86-64 and Windows x64. The native player ships with the Apple silicon desktop app. Use `python3 run.py --open` to start that player from the command line. For the original five games, only the separate `--port 0` export option starts a loopback server.

在命令行运行测试需要 Python 3 及对应平台的 KRun 和 knix。修改 K 源码后需要 K 与 Zig 重新编译。原生播放器随 Apple 芯片 Mac 应用提供，启动时不使用浏览器和本地服务器。只有旧版五款游戏单独导出网页时才使用 `--port 0`。

## 3D 与联机 · 3D and multiplayer

3D 项目中可按住鼠标右键拖动镜头，用滚轮缩放，双击右键复位。场景和碰撞在 `genres/world.k` 与随项目附带的 KX 扩展 `kx/src/domain/spatial3d.k` 中定义。卡牌和棋盘使用实体桌面和棋子。

在支持双人的游戏中，两台 Mac 使用相同版本的项目，连到同一局域网。一人点击「联机 → 创建局域网房间」，私下分享邀请。另一人点击「联机 → 加入房间」，粘贴邀请后从头开始。按 Esc 离开。单人试玩不需要网络。

In a 3D project, drag with the right mouse button to orbit, scroll to zoom and double right-click to reset. Edit the scene in `genres/world.k`. Both players need the same project build on the same LAN. Create a room from the multiplayer button, share its one-use invitation privately and paste it in Join on the second Mac. Esc leaves. No public matchmaking or server is involved.
