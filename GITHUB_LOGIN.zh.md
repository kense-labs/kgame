# 在 Kwork 使用 GitHub 登录

从侧栏底部的账号菜单选择「使用 GitHub 登录」，也可以从「设置 → 通用」进入。

打开后默认聚焦令牌输入框。按 Tab 或 Shift+Tab 在弹窗内切换焦点。选中按钮后按回车或空格执行，切换焦点不会发起登录。按 Esc 可从浏览器设置返回，或关闭登录框并停止等待授权。

- 如果已配置 GitHub OAuth App，选择 **在浏览器中登录**，复制设备码并点击「打开 GitHub」。请核对应用名称，只在 [GitHub 设备授权页](https://github.com/login/device) 输入该码。授权后 Kwork 自动完成验证。按 Esc 或点击取消可停止等待。
- 点击 **使用本机凭据** 后，Kwork 依次查找 `GITHUB_TOKEN`、`GH_TOKEN`、GitHub CLI 和 macOS 的 Git 凭据。找到后会向 GitHub 验证。
- 使用 **个人访问令牌** 时，可粘贴已有令牌，或点击「创建令牌」前往 GitHub，返回后按回车登录。仅登录无需开放仓库权限。操作私有仓库或创建 PR 时，需使用对相应仓库有足够权限的令牌。

## 启用浏览器登录

未配置时，点击登录框底部的「设置浏览器登录」。在 GitHub 的开发者设置 → OAuth Apps 中打开你的应用，启用 [Device Flow](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps#device-flow)，复制公开的 **Client ID** 并粘贴到 Kwork。请勿输入 Client Secret 或个人访问令牌。按 Esc 或「返回」可放弃设置。没有 OAuth App 时可直接使用本机凭据或个人访问令牌。

「保存」只在本机检查格式并创建 `~/.kwrok/github_client_id`，不会发起授权。回到登录框后，选择「在浏览器中登录」。如需更换应用，修改该文件中的单行 ID，或在启动 Kwork 的进程中设置 `KWORK_GITHUB_CLIENT_ID`。环境变量优先，重新打开登录弹窗即生效。

本机文件为空或 ID 格式有误时，可通过「设置浏览器登录」重新填写并保存。如果设置期间另一个窗口已修改文件，重新打开弹窗再检查。环境变量中的 ID 格式有误时，请先修正或移除该变量并重启 Kwork。

浏览器授权申请 `read:user` 和 `user:email`。Kwork 通过 [GitHub 用户接口](https://docs.github.com/en/rest/users/users#get-the-authenticated-user) 验证身份。无权读取私有邮箱时仍可登录。

## 资料和退出

如果你已从钥匙串删除当前登录项，Kwork 会在下次启动时清理对应的失效引用，之后可重新登录。钥匙串锁定或访问被拒绝时，Kwork 会保留原记录。

新登录的令牌存入 macOS 钥匙串的 `Kwork GitHub` 项。`~/.kwrok/github_auth.json` 仅保存资料、有效期与钥匙串引用，权限为 `0600`。如果无法保存，当前会话仍可使用，退出应用后需重新登录。

启动时只从本机恢复会话。加载旧版文件时，Kwork 会尝试将令牌迁入钥匙串，成功后才替换文件。如果迁移失败，原有明文令牌仍保留在仅本人可读写的旧文件中。解锁钥匙串后，可选择「刷新 GitHub 资料」或重启 Kwork 重试。请勿分享此文件。

在账号菜单选择「刷新 GitHub 资料」可重新验证。网络暂时不可用时保留会话，GitHub 返回 401 时清除失效凭据。令牌过期后请重新登录。

「退出 GitHub 登录」只清除当前会话对应的本地记录和钥匙串项。旧进程或临时会话退出时，会保留其他会话的登录记录。退出不会改变 GitHub CLI、环境变量、Git 账号或浏览器的登录状态，也不会撤销 GitHub 网站上的授权。
