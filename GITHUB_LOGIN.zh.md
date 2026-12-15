# 在 Kwork 使用 GitHub 登录

从侧栏底部的账号菜单选择「使用 GitHub 登录」，也可以从「设置 → 通用」进入。

- 如果已配置 GitHub OAuth App，选择 **在浏览器中登录**，复制设备码并点击「打开 GitHub」。请核对应用名称，只在 [GitHub 设备授权页](https://github.com/login/device) 输入该码。授权后 Kwork 自动完成验证。按 Esc 或点击取消可停止等待。
- 点击 **使用本机凭据** 后，Kwork 依次查找 `GITHUB_TOKEN`、`GH_TOKEN`、GitHub CLI 和 macOS 的 Git 凭据。找到后会向 GitHub 验证。
- 使用 **个人访问令牌** 时，可粘贴已有令牌，或点击「创建令牌」前往 GitHub，返回后按回车登录。仅登录无需开放仓库权限。操作私有仓库或创建 PR 时，需使用对相应仓库有足够权限的令牌。

## 启用浏览器登录

在自己的 GitHub OAuth App 设置中启用 [Device Flow](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps#device-flow)。将公开的 **Client ID** 单独一行写入 `~/.kwrok/github_client_id`，或在启动 Kwork 的进程中设置 `KWORK_GITHUB_CLIENT_ID`。环境变量优先，重新打开登录弹窗即生效。不要在这里填写 Client Secret 或个人访问令牌。

浏览器授权申请 `read:user` 和 `user:email`。Kwork 通过 [GitHub 用户接口](https://docs.github.com/en/rest/users/users#get-the-authenticated-user) 验证身份。无权读取私有邮箱时仍可登录。

## 资料和退出

令牌存入 macOS 钥匙串的 `Kwork GitHub` 项，`~/.kwrok/github_auth.json` 仅保存资料、有效期与钥匙串引用，权限为 `0600`。旧版同权限文件在加载时迁移。如果钥匙串写入失败，Kwork 会尝试删除旧版明文凭据，本次登录仅在当前进程有效，下次启动需要重新登录。启动时只从本机恢复会话。令牌过期后请重新登录。

在账号菜单选择「刷新 GitHub 资料」可重新验证。网络暂时不可用时保留会话，GitHub 返回 401 时清除失效凭据。「退出 GitHub 登录」会清除 Kwork 的本地登录记录和对应的钥匙串项。它不改变 GitHub CLI、环境变量、Git 账号或浏览器的登录状态，也不会撤销 GitHub 网站上的授权。
