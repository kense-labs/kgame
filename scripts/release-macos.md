# Kwork 的 macOS arm64 发布

在 macOS 上使用 Xcode 自带的命令行工具。先从待发布的提交构建主程序，确认 `k.kcl` 和应用版本一致。打包脚本从 `target/Kwork.app` 复制一份临时副本，保留原应用。预览和正式包都只接受公开分发的内容。

```bash
make build
KWORK_PRIVATE_CLI=0 KSTUDIO_REQUIRED=1 KSTUDIO_VERSION=2.0.0 \
  bash scripts/macos-kwrok-app.sh
```

需要指定 IDE 位置时，设置 `KSTUDIO_APP` 为已经签名的 KStudio.app 路径。可以通过 `KSTUDIO_SHA256` 再固定其主程序摘要。脚本检查 KStudio 2.0.0 的版本、开发团队、签名和构建回执，也检查 Codex CLI 及其辅助程序的厂商签名和固定摘要。公开包内保留 Claude 和 Grok 的按需安装脚本。若发现私用二进制、构建回执或未知辅助程序，打包会终止。

## 本地预览

运行 `bash scripts/release-macos.sh --prepare`。脚本保留输入应用的 ad-hoc 签名，不读取签名配置，也不会向 Apple 提交文件。预览位于 `target/preview-v<版本>/`，其中 ZIP、DMG、软件物料清单和校验文件带有 `local-preview` 标识。预览不含更新订阅文件，仅供本机检查。

## 正式打包

在发布环境配置 `APPLE_SIGNING_IDENTITY`，使用 Developer ID Application 证书名称或指纹。CI 使用临时钥匙串时，可以把钥匙串路径传给 `APPLE_SIGNING_KEYCHAIN`。公证支持任选一种配置。

- 使用钥匙串时，设置 `APPLE_NOTARY_PROFILE` 为已保存的 notarytool 配置名。
- 使用 App Store Connect 团队 API 密钥时，设置 `APPLE_API_KEY_PATH`、`APPLE_API_KEY_ID` 和 `APPLE_API_ISSUER_ID`。密钥文件应放在仓库和打包目录之外。

```bash
TAG=v0.3.1 bash scripts/release-macos.sh
```

如指定 `TAG`，其值必须与当前版本一致。外层 Kwork 启用加固运行时和[音频输入权限](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.device.audio-input)。内置 KStudio 和 Codex 保留各自签名。应用及 DMG 分别签名并提交 [Apple 公证](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)，均需通过票据和 Gatekeeper 检查。ZIP 包含已装订票据的应用。DMG 由解压验证后的同一应用和“应用程序”目录链接制作。

成功后，`target/release-v<版本>/Kwork.app` 可用于安装验证，GitHub Release 的发布步骤只上传同级 `assets/` 目录中的六个文件。

- ZIP 和安装 DMG。
- ZIP 对应的 CycloneDX 1.5 清单，列出随包分发的文件及其 SHA-256，不推断编译进可执行文件的传递依赖。
- `darwin-arm64.json` 和 `darwin-arm64-prerelease.json`，稳定版本的两个订阅入口均指向同一 ZIP。
- `SHA256SUMS-darwin-arm64.txt`，包含上述五件产物的校验值。在产物目录运行 `shasum -a 256 -c SHA256SUMS-darwin-arm64.txt` 即可复核。

脚本不会上传 GitHub 或覆盖已有输出。若重新打包同一版本，先保留上一次结果并将它移出目标路径。

## GitHub Actions

如果工作流还未启用，将 `scripts/ci/` 中两个同名文件分别放到 `.github/workflows/desktop.yml` 和 `.github/workflows/release.yml`。推送工作流需要 GitHub 的工作流写权限。为 Kwork 本仓库配置 `APPLE_CERTIFICATE_P12` 和 `APPLE_API_PRIVATE_KEY`（均为 Base64 编码）、`APPLE_CERTIFICATE_PASSWORD`、`APPLE_SIGNING_IDENTITY`、`APPLE_API_KEY_ID` 和 `APPLE_API_ISSUER_ID`。不要把证书或密钥文件放入工作区、构建产物或草稿。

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
gh release view "$tag" >/dev/null 2>&1 || gh release create "$tag" --draft --target "$sha" --title "Kwork $tag" --notes 'Pending signature and notarization'
test "$(gh release view "$tag" --json isDraft,targetCommitish --jq 'select(.isDraft)|.targetCommitish')" = "$sha"
gh release upload "$tag" "$seed" --clobber
gh workflow run release.yml --ref main
```

工作流从草稿下载 IDE 并验证版本、摘要、签名和公证票据。上传完成后逐一核对六个文件的摘要，删除临时 IDE 包，再公开发布。若发布中断，先确认版本仍为同一提交的草稿，按上述命令补回 IDE 并重试。草稿中的其他未知文件会阻止发布。
