# kgame 的 macOS arm64 发布

## 构建可分发的应用

在 Apple 芯片的 Mac 上使用 macOS 26 或更高版本的 SDK，确保能编译 `KgameSpeech.dylib`。将 K 0.4.1 的 `k` 加入 `PATH`，把 `KSTUDIO_APP` 设为已签名公证的 KStudio 2.0.0 应用路径。在待发布提交的仓库根目录运行以下命令。

```bash
set -euo pipefail
export KSTUDIO_APP="${KSTUDIO_APP:?请设置 KStudio.app 的绝对路径}"
export KSTUDIO_REQUIRED=1 KSTUDIO_VERSION=2.0.0
export KSTUDIO_SHA256=87343abbe8ba19290cf8ac16e1915ca8852fb28027ce428d0e4e2582d8ad57b0
K="$(command -v k)"
export K
mkdir -p target
tools="$(mktemp -d "$PWD/target/kgame-tools.XXXXXXXX")"
bash scripts/ci/bootstrap-game.sh "$tools"
export KGAME_KRUN_DIST="$tools/krun-v2.2.0-darwin-arm64"
export ZIG="$tools/zig-aarch64-macos-0.16.0/zig"
unset KGAME_PREBUILT
make -j1 check app smoke
contents="$PWD/target/Kgame.app/Contents"
KRUN="$contents/Helpers/krun" KRUN_KNIX_BIN="$contents/Helpers/knix" \
  /usr/bin/python3 -IB tests/game_templates.py --prebuilt "$contents/Resources/prebuilt"
```

`bootstrap-game.sh` 下载 KRun 2.2.0 和 Zig 0.16.0 的 macOS arm64 归档，先校验两个文件的 SHA-256，再解压并检查可执行文件。离线构建时，可在运行脚本前把原始的 `krun-v2.2.0-darwin-arm64.tar.gz` 和 `zig-aarch64-macos-0.16.0.tar.xz` 放进新建的 `$tools` 目录。

`KGAME_KRUN_DIST` 指向包含 `bin/` 和 `LICENSE` 的发行目录，`ZIG` 指向可执行文件。`scripts/package-games.py` 再次检查 `krun`、`krun-vm`、`knix` 各自的摘要，并将它们和 KRun、KX 许可文件放入应用。发布构建清除 `KGAME_PREBUILT`，用 K 和 Zig 从当前源码生成 aarch64、x86_64 两种 Linux ELF，验证源码及二进制摘要。测试通过应用内的 KRun 运行本机架构的五个模板。

打包脚本检查 `k.kcl` 与应用版本，在临时副本上操作，保留 `target/Kgame.app`。预览和正式包均检查 KStudio 的版本、签名及构建回执，并拒绝私用的模型服务商程序和未知辅助程序。

## 本地预览

运行 `bash scripts/release-macos.sh --prepare`。脚本保留输入应用的 ad-hoc 签名，不读取签名配置，也不会向 Apple 提交文件。`target/preview-v0.4.3/assets/` 下共五个文件。应用 ZIP、DMG、软件物料清单和校验文件带有 `local-preview` 标识，模板包名为 `Kgame-0.4.3-starters.zip`。预览不含更新订阅文件，仅供本机检查。

## 正式打包

在发布环境配置 `APPLE_SIGNING_IDENTITY`，使用 Developer ID Application 证书名称或指纹。CI 使用临时钥匙串时，可以把钥匙串路径传给 `APPLE_SIGNING_KEYCHAIN`。公证支持任选一种配置。

- 使用钥匙串时，设置 `APPLE_NOTARY_PROFILE` 为已保存的 notarytool 配置名。
- 使用 App Store Connect 团队 API 密钥时，设置 `APPLE_API_KEY_PATH`、`APPLE_API_KEY_ID` 和 `APPLE_API_ISSUER_ID`。密钥文件应放在仓库和打包目录之外。

```bash
TAG=v0.4.3 bash scripts/release-macos.sh
```

仅 `knix` 使用 Apple 的[可执行内存权限](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.cs.allow-unsigned-executable-memory)加载 Linux 游戏的 ELF 代码段。主应用和其他辅助进程不继承此权限。仅运行来源可信的游戏代码。签名后脚本会用包内的运行时逐个启动五款游戏，全部成功后才提交公证。

如指定 `TAG`，其值必须与当前版本一致。外层 kgame 启用加固运行时和[音频输入权限](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.device.audio-input)。内置 KStudio 保留原签名。应用及 DMG 分别签名并提交 [Apple 公证](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)，均需通过票据和 Gatekeeper 检查。ZIP 包含已装订票据的应用。DMG 由解压验证后的同一应用和“应用程序”目录链接制作。

成功后，`target/release-v0.4.3/Kgame.app` 可用于安装验证。GitHub Release 只上传同级 `assets/` 目录中的七个文件。

| 文件 | 内容 |
| --- | --- |
| `Kgame-0.4.3-darwin-arm64.zip` | 已签名公证的应用 |
| `Kgame-0.4.3-darwin-arm64.zip.cdx.json` | CycloneDX 1.5 清单，列出应用随包文件及 SHA-256，不推断编译进程序的传递依赖 |
| `Kgame-Installer-0.4.3-darwin-arm64.dmg` | 安装磁盘映像 |
| `Kgame-0.4.3-starters.zip` | 由应用 CLI 创建并逐个通过 `kgame-player --check` 和 `run.py --check` 的 `tide`、`orbit`、`sprout`、`duel`、`frontier` 五个项目 |
| `darwin-arm64.json` | 稳定版更新订阅 |
| `darwin-arm64-prerelease.json` | 预发布订阅，本次指向同一应用 ZIP |
| `SHA256SUMS-darwin-arm64.txt` | 上述六个文件的 SHA-256 |

在产物目录运行 `shasum -a 256 -c SHA256SUMS-darwin-arm64.txt` 即可复核。脚本不会上传 GitHub 或覆盖已有输出。若重新打包同一版本，先保留上一次结果并将它移出目标路径。

## GitHub Actions

如果工作流还未启用，将 `scripts/ci/` 中两个同名文件分别放到 `.github/workflows/desktop.yml` 和 `.github/workflows/release.yml`。推送工作流需要 GitHub 的工作流写权限。为 kgame 本仓库配置 `APPLE_CERTIFICATE_P12` 和 `APPLE_API_PRIVATE_KEY`（均为 Base64 编码）、`APPLE_CERTIFICATE_PASSWORD`、`APPLE_SIGNING_IDENTITY`、`APPLE_API_KEY_ID` 和 `APPLE_API_ISSUER_ID`。不要把证书或密钥文件放入工作区、构建产物或草稿。

在 `main` 上确认本地提交与远端一致，设置 `KSTUDIO_APP` 指向已签名公证的 2.0.0 版应用。向同版本草稿提供经验证的 IDE，触发手动发布。

```bash
set -euo pipefail
tag="v$(awk -F'"' '/^[[:space:]]*version[[:space:]]*=/ {print $2; exit}' k.kcl)"
sha="$(git rev-parse HEAD)"
test "$sha" = "$(git ls-remote origin refs/heads/main | cut -f1)"
bash scripts/verify-kstudio.sh "$KSTUDIO_APP"
xcrun stapler validate "$KSTUDIO_APP"
seed="target/KStudio-2.0.0-darwin-arm64.zip"
ditto -c -k --keepParent "$KSTUDIO_APP" "$seed"
gh release view "$tag" >/dev/null 2>&1 || gh release create "$tag" --draft --target "$sha" --title "kgame $tag" --notes 'Pending signature and notarization'
test "$(gh release view "$tag" --json isDraft,targetCommitish --jq 'select(.isDraft)|.targetCommitish')" = "$sha"
gh release upload "$tag" "$seed" --clobber
gh workflow run release.yml --ref main
```

工作流从草稿下载 IDE，验证版本、摘要、签名和公证票据，并使用仓库中的 `scripts/ci/bootstrap-game.sh` 准备游戏构建工具。上传后草稿应有八个附件。工作流逐一核对七个发布文件的远端摘要，再删除临时 IDE 包，确认只剩七个附件后公开发布。若发布中断，先确认版本仍为同一提交的草稿，按上述命令补回 IDE 并重试。草稿中的其他未知文件会阻止发布。
