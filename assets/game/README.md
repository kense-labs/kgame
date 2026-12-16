# Kgame · KX + KRun

在 Kgame 打开此目录，点击右上角「运行游戏」。终端显示本地地址，用 Control+C 停止。通过键盘或屏幕上的触控键操作。请在本地预览前检查来自他人的项目代码。

Open this folder in Kgame and choose **Play**. The terminal shows the local address. Press Control+C to stop. Use keyboard or touch controls. Review third-party projects before running them.

| File | 用途 | Purpose |
| --- | --- | --- |
| game.json | 模式、标题与时限 | Game mode, title and time limit |
| game.k | 固定步长模拟 | Fixed-step simulation |
| kx/ | KX 引擎与许可证 | Engine and license |
| index.html | 渲染和输入 | Rendering and input |
| run.py | 编译、校验与本地预览 | Build, verification and local preview |

## 命令行 · CLI

Use Python 3 and [KRun](https://github.com/kense-labs/krun) with knix on your PATH. Install [K](https://github.com/kense-labs/klang) and Zig when changing the simulation or building without a matching precompiled guest. Override paths with K, ZIG, KRUN and KRUN_KNIX_BIN when needed.

```sh
python3 run.py --check
python3 run.py --port 0 --open
```

The guest is a Linux musl ELF for the host architecture, executed via KRun. macOS ARM64, Linux ARM64, Linux x86_64 and Windows x64 require their corresponding KRun distribution. The touch interface runs in a browser. The local server binds to loopback.

修改 K 源码后需要 K 与 Zig 重新编译。命令行运行时请安装对应平台的 KRun 和 knix。触控界面运行在浏览器中，预览服务仅监听本机。游戏项目保留了 KX 的 MIT 许可证。
