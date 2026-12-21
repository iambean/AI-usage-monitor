### 安装与更新 · Installation

[下载 DMG / Download DMG]({{DMG_URL}}) · [ZIP]({{ZIP_URL}}) · [SHA256SUMS.txt]({{CHECKSUMS_URL}})

**Apple Silicon（M 系列芯片）· macOS 13 或更高版本**。打开 DMG 或解压 ZIP，将 **AI Usage.app** 拖入「应用程序」。使用 DMG 时，复制完成后推出磁盘映像。从「应用程序」启动，点击屏幕顶部的菜单栏图标查看用量。

#### 首次打开被 macOS 拦截

社区版使用 ad-hoc 签名，未经 Apple 公证。若 macOS 提示无法验证开发者或无法检查应用是否包含恶意软件，请关闭提示并按以下步骤操作。

1. 确认安装包来自本发布页。在「终端」输入 `shasum -a 256`，按一次空格，把下载的 DMG 或 ZIP 拖入终端后按回车。对照上方 `SHA256SUMS.txt` 中对应文件名的校验值。
2. 仅在来源可信且校验值一致时，打开「系统设置 → 隐私与安全性」，向下滚动到「安全性」，找到 **AI Usage**，点击「**仍要打开**」。按提示验证身份并点击「打开」。
3. 按钮通常只显示约一小时。若找不到，请从「应用程序」再尝试打开一次，然后返回设置查看。受管理的 Mac 可能需要联系管理员。

**校验值不符，或系统提示已损坏、将损坏电脑或检测到恶意软件时，请停止安装。** 不要关闭 Gatekeeper 或移除隔离标记。[Apple 安全说明](https://support.apple.com/zh-cn/102445)

已有用户可在「设置 → 软件更新」点击「检查更新」或「重新检查」，按提示安装并重启。macOS 可能再次请求钥匙串授权。[连接 Codex、MiniMax 和 DeepSeek]({{REPO_URL}}/blob/main/README.zh-CN.md#连接服务和更新)

#### If macOS blocks the first launch

**Requires Apple silicon and macOS 13 or later.** Open the DMG or unzip the ZIP, drag **AI Usage.app** into **Applications**, and eject the DMG after copying. Launch AI Usage from **Applications** and look for its icon in the menu bar.

This community build is ad-hoc signed and has no Apple notarization. If macOS cannot verify the developer or check the app for malware, dismiss the alert.

1. Confirm you downloaded the file from this release. In Terminal, type `shasum -a 256`, press Space, drag the downloaded DMG or ZIP into Terminal, and press Return. Compare the result with the matching filename in `SHA256SUMS.txt` above.
2. Only if you trust the source and the checksum matches, open **System Settings → Privacy & Security**. Scroll down to **Security**, find **AI Usage**, and click **Open Anyway**. Authenticate if prompted, then click **Open**.
3. The button usually appears for about an hour. If it's missing, try opening the app from **Applications** again, then return to Settings. On a managed Mac, contact your administrator if the option is unavailable.

**Stop if the checksum differs or macOS reports damage or malware.** Keep Gatekeeper enabled and leave the quarantine attribute intact. [Apple's safety guidance](https://support.apple.com/en-us/102445)

To update an existing installation, go to **Settings → Software Update**, click **Check for Updates** or **Check Again**, and follow the prompts to install and relaunch. macOS may ask again for Keychain access. [Connect Codex, MiniMax and DeepSeek]({{REPO_URL}}/blob/main/README.md#connect-providers-and-update)
