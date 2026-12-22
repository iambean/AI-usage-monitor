# AI Usage

[English](./README.md) | 简体中文

[![发布](https://github.com/iambean/AI-usage-monitor/actions/workflows/release.yml/badge.svg)](https://github.com/iambean/AI-usage-monitor/actions/workflows/release.yml)

一款轻量、原生的 macOS 菜单栏应用，用于查看 AI 编程服务的剩余额度、用量周期或账户余额。

[下载最新版](https://github.com/iambean/AI-usage-monitor/releases/latest) · [安装步骤](#安装) · [首次打开被拦截怎么办](#首次打开被拦截怎么办)

应用初始化时只启用 Codex，并将其设为默认数据源。你可以在设置中启用其他数据源；默认数据源有且仅有一个，由菜单栏常驻显示所选窗口的摘要。设置中支持调整数据源顺序。

> [!NOTE]
> **AI Usage 仅支持 macOS。** 支持 macOS 13 及以上版本，仅兼容 Apple Silicon
>（M 系）Mac；目前没有支持 Intel Mac 和 Windows 的计划。

> [!IMPORTANT]
> AI Usage 是独立、非官方的社区项目，与下列任何厂商均不存在隶属、授权、认可或赞助关系。

## 效果预览

<table>
  <tr>
    <td align="center" width="50%">
      <img src="./docs/images/usage-overview.png" alt="AI Usage 菜单栏主面板与厂商用量详情" />
      <br /><sub>厂商用量总览</sub>
    </td>
    <td align="center" width="50%">
      <img src="./docs/images/provider-settings.png" alt="AI Usage 数据源设置" />
      <br /><sub>数据源设置与本机工具自动发现</sub>
    </td>
  </tr>
</table>

<p align="center">
  <img src="./docs/images/usage-trends.png" alt="AI Usage 本地用量趋势图" width="820" />
  <br /><sub>本地 24 小时、7 天和 30 天用量趋势</sub>
</p>

> 效果图使用合成演示数据，不包含个人账户信息。

## 功能特点

- 基于 SwiftUI 的原生 macOS 菜单栏体验，支持 macOS 13 及以上版本
- 菜单栏仅显示图标和用量值，点击展开后查看详细数据
- Codex Default 的 5 小时或每周额度用完时，菜单栏自动显示完整的 Credit 余额（四舍五入到整数）。周期额度恢复后切回原来选择的百分比。没有可用的余额数字时保留周期显示。
- 默认数据源有且仅有一个；支持选择摘要窗口和调整数据源顺序
- 每个窗口独立显示额度、进度条和重置倒计时，悬停可查看精确时间与时区
- Codex 显示可用重置次数和有效期；手动重置需要确认，结果不明时复用同一次请求
- 主面板和设置窗口遵循 macOS 自然窗口层级，切换应用后不强制置顶
- 设置内可切换跟随系统、简体中文或 English，默认跟随系统并以简体中文作为回退语言
- 可获取账号资料的数据源显示完整账号，长名称自动换行
- 自动发现本机安装的 Codex、Claude Code 和 Kimi Code
- API 型数据源的凭证保存在 macOS 钥匙串
- 默认数据源保持正常刷新，次要数据源每小时后台刷新，展开面板时立即刷新全部
- 可配置低电量模式刷新与唤醒检查，支持逐服务刷新和独立更新时间
- 已知的短暂网络故障保留并标明上次数据；凭证失效或无法识别的数据清空旧额度
- 趋势沿用扁平曲线绘制与缓存查询，默认显示全部窗口及本机历史，兼容升级前未标记账户的旧记录
- 支持按窗口、记录来源和单位筛选；采样断档留白，记录重置和额度变化事件
- Codex 趋势可切换剩余或已用额度，按窗口估算耗尽时间。Credit 可切换查看剩余余额或累计消耗估算，两者共用余额记录与耗尽估算。
- 同一 Codex 账户的套餐档位变化会在趋势中显示，时间取自首次读到新档位的刷新。
- 点击菜单面板中的额度或余额数字，打开「用量」并查看对应曲线。点击 Codex 的 Credit 余额会直接进入 Credit 页。
- 从菜单面板的小喇叭或 Codex「用量」窗口的「重置公告」查看 Tibo 的预告、重置与赠券公告。支持搜索、分类、原帖链接和手动刷新，时间按本机时区显示。
- 新公告会在屏幕右上角弹出，覆盖预告、已重置、赠送重置券和来源分类不一致的消息。首次同步只建立存档，此后每条新原帖提醒一次，多条消息集中显示。弹窗保留至关闭，不抢输入焦点，也不依赖系统通知授权。
- 自动识别提前重置时，监控器比对同一账户和窗口 90 分钟内的完整采样。原周期尚未到期、剩余额度恢复到 95% 以上（含 95%）、下次重置时间向后推移超过 1 分钟、可用重置券数已知且不变，并匹配前后 90 分钟内的重置完成公告，才标为「OpenAI 官方提前重置」。该归因由本机推断。预告、赠券、分类冲突均不作为完成证据。公告晚到时可补记，同一重置 30 分钟内的重复读数保留首次时间，原始采样不改。
- 连续样本充足时提供明确标注的耗尽时间估算
- 支持 7 / 30 / 90 天历史保留期限（最多 10,000 条采样）、CSV 导出和确认后清除
- 通知默认关闭；开启后可按窗口设置低额度、低余额、恢复和重置到期提醒，支持静默时段与去重
- 在「设置 → 提醒」中，可单独选择 Codex 默认每周额度耗尽时弹窗，或同时请求停止前台 Codex 对话中的当前任务。停止操作需要 macOS 辅助功能权限，弹窗可打开官方充值页面。额度通过定期刷新确认，进行中的请求可能已使用积分。
- 支持紧凑布局及跟随系统、浅色、深色外观
- 支持导出本地脱敏诊断包，不接入第三方遥测
- 每天最多在后台检查一次 GitHub Releases 新版本
- 通过 Sparkle 在应用内完成更新下载、签名验证、安装和重新启动
- 支持登录时启动
- 仅提供 Apple Silicon（arm64）构建
- 不经过项目自建中转服务器，不包含项目自建的分析或遥测后端

## 数据源支持

| 数据源 | 状态 | 配置方式 | 展示内容 |
| --- | --- | --- | --- |
| Codex | 可用，默认启用 | 自动发现本机 Codex CLI | 各用量周期的剩余百分比和重置时间、Credit 余额、手动重置次数及有效期。可在余额下查看当前账户已登记的赠送额度、邮件注明的到期日期 |
| Claude Code | 可用 | 自动发现 Claude Code，并安装由本应用管理的状态栏采集器 | 可用用量周期和重置时间 |
| Cursor | Teams 可用；个人版仅网页入口 | Teams 管理员 Admin API Key；行内切换 Teams/个人 | Teams 本周期支出和成员数；个人版打开官方 Usage 页面 |
| Kimi Code | 可用，尽力兼容 | 自动发现 Kimi Code，并读取本机登录态 | 套餐用量周期 |
| MiniMax | 可用，尽力兼容 | Token Plan 订阅 Key / sk-api- 按量计费 Key | 订阅额度与重置周期 / API 可用余额（中国站人民币、国际站美元；接口返回币种时优先采用） |
| DeepSeek | 可用 | DeepSeek API Key | API 账户余额 |
| Qoder Teams | 可用 | Teams API Key、Organization ID 和 Member ID | 套餐、资源包、团队共享和总额度 |
| 火山方舟 Ark | 暂不可选 | 无 | 保留入口，等待官方稳定用量查询接口 |
| 阿里云百炼 | 暂不可选 | 无 | 保留入口，等待官方稳定用量查询接口 |
| 腾讯云 Coding Plan | 暂不可选 | 无 | 保留入口，等待官方稳定用量查询接口 |
| GLM Coding Plan | 暂不可选 | 无 | 保留入口，等待稳定的用量查询集成 |

厂商接口和本地 CLI 数据格式可能在不通知本项目的情况下变化。“可用”表示本项目已经实现相应集成，不代表能够永久兼容上游变化。

## 资源与可靠性

- 默认数据源保持正常刷新；次要数据源在后台降低刷新频率，展开面板时立即刷新全部数据源。
- 可配置低电量模式刷新与唤醒检查，支持逐服务刷新和独立更新时间，但始终保留手动刷新。
- 将应用空闲物理内存 35 MB、包含 Codex App Server 后总占用 50 MB
  作为资源红线；连续三次测量超标后才启动针对性优化。
- Codex 启用期间仅保留一个 App Server 进程，并负责退出清理、防止重复实例及异常退出退避。
- 刷新失败时不把旧缓存伪装成最新结果，而是显示明确的不可用状态和对应解决建议。
- 优先使用官方 API；依赖本机 CLI 登录态的集成会明确标注，未经验证的数据源保持不可用。
- 坚持零遥测；诊断信息仅保存在本机、完成脱敏，并只在用户主动操作时导出。
- 趋势曲线仅记录成功刷新结果，数据只保存在本机，并自动清理 30 天前的记录。
- 通过版本标签自动构建 Apple Silicon 安装包、签署 Sparkle 更新包、更新 appcast 并发布到 GitHub Releases，支持应用内安装。

## 安装

### 下载和安装

在苹果菜单 →「关于本机」确认这台 Mac 使用 **Apple Silicon（M 系列芯片）**，系统为 **macOS 13 或更高版本**。安装发布包无需 Xcode、开发者账号或自行安装证书。

1. 打开 [GitHub 最新发布页](https://github.com/iambean/AI-usage-monitor/releases/latest)，在 **Assets** 下下载 `.dmg` 或 `.zip`。
2. 打开 DMG，将 **AI Usage.app** 拖入「应用程序」文件夹，复制完成后推出磁盘映像。若下载的是 ZIP，先解压，再将应用移入「应用程序」。
3. 从「应用程序」打开 **AI Usage**。应用运行在屏幕顶部的菜单栏，点击图标即可查看用量或进入「设置」。

### 首次打开被拦截怎么办

社区版使用 ad-hoc 签名，未经 Apple 公证。如果 macOS 提示**无法验证开发者**或**无法确认应用是否包含恶意软件**，请先关闭提示，再按以下步骤操作。

1. 确认安装包来自本项目的 GitHub 发布页。在「终端」输入 `shasum -a 256`，按一次空格，把下载的 DMG 或 ZIP 拖入终端后按回车。将输出的校验值与**同一版本**的 `SHA256SUMS.txt` 中对应文件名那一行比对。
2. 仅在来源可信且校验值一致时，打开苹果菜单 →「系统设置」→「隐私与安全性」，向下滚动到「安全性」。
3. 找到 **AI Usage** 的拦截提示，点击「**仍要打开**」。按系统提示完成身份验证，在确认框中点击「打开」。

**找不到「仍要打开」？** 这个按钮通常只在尝试打开应用后显示约一小时。从「应用程序」再打开一次 AI Usage，然后回到「隐私与安全性」查看。受管理的 Mac 可能需要联系管理员。详见 [Apple 首次打开指引](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)。

> [!WARNING]
> 如果校验值不符，或系统提示应用已损坏、将损坏电脑或检测到恶意软件，请停止安装。不要关闭 Gatekeeper 或移除文件的隔离标记。参见 [Apple 安全说明](https://support.apple.com/zh-cn/102445)。

### 连接服务和更新

- **Codex** 默认启用。请先在这台 Mac 上[安装并登录 Codex CLI](https://developers.openai.com/codex/cli/)。如果应用找不到 CLI，在「设置」点击「重新检测本机工具」。
- **MiniMax 和 DeepSeek** 可在「设置 → 数据源」中启用并填写自己的 API Key。密钥保存在本机钥匙串中，升级后 macOS 可能再次请求授权。
- **检查连接** 时，打开菜单栏面板，确认服务显示最近的刷新时间和额度或余额。趋势图需要积累采样后才会显示变化。
- **后续更新** 可在「设置 → 软件更新」点击「检查更新」或「重新检查」。发现新版后点击「安装更新」，按提示安装并重启应用。

### 从源码构建

环境要求：

- macOS 13 或更高版本
- Xcode Command Line Tools 或完整 Xcode
- Swift 5.10 或更高版本

```bash
git clone https://github.com/iambean/AI-usage-monitor.git
cd AI-usage-monitor
swift test
./scripts/build-app.sh
open "dist/AI Usage.app"
```

生成 Apple Silicon（arm64）架构的 DMG 和 ZIP：

```bash
./scripts/package-release.sh
```

打包脚本默认使用 ad-hoc 签名。面向其他用户分发时，请配置 Developer ID 签名和公证信息：

```bash
AI_USAGE_SIGNING_IDENTITY="Developer ID Application: ..." \
  ./scripts/package-release.sh

AI_USAGE_NOTARY_PROFILE="notary-profile" \
  ./scripts/notarize-release.sh "dist/AI-Usage-<version>-arm64.dmg"
```

### 发布新版本

先修改 `Resources/Info.plist` 中的 `CFBundleShortVersionString` 和
`CFBundleVersion`，提交并推送代码，再创建并推送与版本号一致的语义化标签：

```bash
git tag v0.3.1
git push origin v0.3.1
```

Release 工作流会校验标签与应用版本、运行测试、构建并验证 Apple Silicon
DMG/ZIP、生成 SHA-256 校验文件，最后自动发布 GitHub Release。普通分支 push
不会触发发布。

## 配置方式与本地改动

- **Codex：**应用自动定位 `codex` 可执行文件，并与其本地 App Server 进程通信。账户或用量查询遇到登录过期、401 时，仅重启本应用的 App Server 以重新加载共享凭证，由 Codex 刷新令牌后重试一次账户与用量查询，恢复其他 Codex 客户端在套餐变更后更新的登录状态。正常轮询不强制刷新令牌；恢复失败时提示重新登录，网络故障和权限错误不触发此流程。本应用不直接读写 Codex 令牌。详见[认证恢复设计](docs/codex-authentication-recovery.md)。
- **Codex 赠送额度。** 可把发放邮件中的记录写入 `~/Library/Application Support/AI Usage Monitor/codex-credit-grants.json`。键取自同目录 `usage-cache.json` 中当前账户的 `codexPlan.accountKey`，值包含原始赠送数量 `amount`（整数）和到期日期 `expiresOn`（`YYYY-MM-DD`）。面板刷新时会读取该记录。
- **Claude Code：**启用后可能在 `~/.claude/settings.json` 中添加由 AI Usage 管理的 `statusLine` 命令；如果已有其他 `statusLine` 配置，应用不会覆盖。关闭该数据源时，只移除由 AI Usage 创建的配置。
- **Kimi Code：**应用自动定位 `kimi` 可执行文件，读取 Mac 上保存的 Kimi Code 登录态，并在短期 Access Token 即将到期时自动续期。
- **Cursor：**默认使用 Teams 模式，管理员 API Key 保存在 macOS 钥匙串并以保守频率读取官方团队用量；切换到个人模式后不抓取未公开接口，仅打开官方 Usage 页面。
- **MiniMax：**支持自动检测、海外、中国大陆三种服务区域；Token Plan Key 保存在 macOS 钥匙串。
- **DeepSeek 和 Qoder：**密钥保存在 macOS 钥匙串；非敏感的数据源配置保存在应用的本地偏好设置中。
- **登录时启动：**通过 macOS Service Management 框架管理。

## 隐私与安全

- AI Usage 不运营任何中转服务器。
- 数据源请求由 Mac 直接发送至对应厂商。
- 启用 Codex 时，应用约每 5 分钟向 [Codex Resets](https://codex-resets.com/api/docs) 和 [LimitReset](https://limitreset.net/api-docs) 查询公开公告。两个社区索引可能延迟或遗漏。请求不包含账号、凭证或用量。按原帖 ID 去重的公告存入本机 `codex-reset-announcements.json`，独立于个人用量历史，离线也可查看。
- API Key 保存在 macOS 钥匙串中，不会写入本仓库。
- Codex、Claude Code 和 Kimi Code 集成只读取采集用量所需的本地状态。
- 应用不包含自建的分析或遥测服务。

各厂商仍会按照其隐私政策和服务条款处理请求。启用集成前，请自行阅读对应厂商政策。

## 参与贡献

欢迎提交 Issue 和 Pull Request。请注意：

1. 说明涉及的数据源、期望行为和实际行为。
2. 不要在 Issue 中提交 API Key、Access Token、账户标识或原始私密响应。
3. 修改解析器或数据源集成时，请同步新增或更新测试。
4. 提交 Pull Request 前运行 `swift test`。
5. 保持保守的查询频率，并遵循厂商的上游要求。

提交贡献即表示你同意相关内容可以按照本项目的 MIT License 分发。

## 第三方资源与商标

本仓库没有使用第三方 Swift Package 依赖。项目使用 Apple 系统框架和系统提供的 SF Symbols，并仅为识别数据源而包含各厂商的品牌标识。

厂商名称、产品名称、商标及 Logo 均归各自权利人所有，**不属于** MIT License 的授权范围。完整归属说明与许可证边界请参阅
[THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md)。

## 开源协议

源代码与项目原创资源采用 [MIT License](./LICENSE) 开源。

MIT License 不授予任何第三方商标、服务标识、Logo 或其他品牌资源的使用权，具体请参阅
[THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md)。
