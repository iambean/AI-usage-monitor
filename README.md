# AI Usage

English | [简体中文](./README.zh-CN.md)

[![Release](https://github.com/iambean/AI-usage-monitor/actions/workflows/release.yml/badge.svg)](https://github.com/iambean/AI-usage-monitor/actions/workflows/release.yml)

A lightweight, native macOS menu bar app for viewing the remaining quota,
usage windows, or account balance of AI coding services.

[Download the latest release](https://github.com/iambean/AI-usage-monitor/releases/latest) · [Install](#installation) · [If macOS blocks the first launch](#if-macos-blocks-the-first-launch)

Codex is enabled and selected as the default provider initially. Additional
providers can be enabled from Settings, where exactly one default provider is
used for the menu-bar summary. Provider order and the displayed window can be customized.

> [!NOTE]
> **AI Usage is macOS only.** It supports macOS 13 and later on Apple Silicon
> Macs. Intel Mac and Windows support is not currently planned.

> [!IMPORTANT]
> AI Usage is an independent, unofficial community project. It is not affiliated
> with, endorsed by, or sponsored by any provider listed below.

## Preview

<table>
  <tr>
    <td align="center" width="50%">
      <img src="./docs/images/usage-overview-en.png" alt="AI Usage menu-bar panel with provider usage details" />
      <br /><sub>Provider usage overview</sub>
    </td>
    <td align="center" width="50%">
      <img src="./docs/images/provider-settings-en.png" alt="AI Usage provider settings" />
      <br /><sub>Provider settings and local tool discovery</sub>
    </td>
  </tr>
</table>

<p align="center">
  <img src="./docs/images/usage-trends-en.png" alt="AI Usage local usage trend chart" width="820" />
  <br /><sub>Local 24-hour, 7-day, and 30-day usage trends</sub>
</p>

> Screenshots use synthetic demonstration data and do not contain personal
> account information.

## Features

- Native SwiftUI menu bar experience for macOS 13 and later
- Menu bar shows only the icon and usage value; click to see details
- When either Codex Default limit (5-hour or weekly) is reached, the menu bar shows the full credit balance rounded to the nearest whole credit. It returns to the selected percentage when regular usage resumes and keeps the percentage if no numeric balance is available.
- Exactly one default provider for the menu bar, with selectable windows and provider ordering
- Independent quota bars and reset countdowns per window, with exact dates and time zones on hover
- Codex reset counts and expiry details, with confirmation before redemption and idempotent retries
- The main panel and Settings follow the normal macOS window stacking behavior
- In-app language switcher for System Default, Simplified Chinese, and English, with Chinese as the fallback
- Full account names where account metadata is available, with wrapping for long names
- Automatic discovery of locally installed Codex, Claude Code, and Kimi Code
- Credentials for API-based providers stored in the macOS Keychain
- Primary-provider polling with hourly secondary refreshes and immediate refresh when the panel opens
- Configurable Low Power Mode polling and wake checks, per-provider refreshes and timestamps
- Last known data is labeled during transient network failures; authentication or malformed-data failures clear old usage
- Trends retain flat chart rendering and cached queries, showing all windows and local history by default, including older records without account tags
- Optional window/source/unit filters, sampling gaps, and quota-change events
- Codex trends can show remaining or used allowance for each window and estimate when it may run out. Credit trends switch between the observed balance and estimated cumulative use, with the same exhaustion forecast.
- Click a quota or balance in the menu panel to open its chart in Usage. Clicking the Codex Credit balance opens the Credit tab.
- Open the megaphone on the menu panel or Reset news in Codex’s Usage window to search Tibo’s announcements, completed resets and reset credits. Times are local. Each post links to the original on X.
- New posts appear in a floating panel in the upper-right corner. This includes previews, completed resets, banked credits and posts with conflicting classifications. The first sync establishes a baseline. Each new post appears once, grouped with any other arrivals. The panel stays until dismissed without taking keyboard focus or requiring notification permissions.
- Early resets are inferred from full reads up to 90 minutes apart for the same account and window. The remaining quota must recover to at least 95% before expiry, the deadline must advance by more than a minute, the known reset credit count must stay unchanged, and a completion post must match within 90 minutes. Previews, reset credits and conflicting reports never qualify. Late posts can update a prior observation. Repeated readings for the same reset within 30 minutes keep the first event time and preserve the underlying samples.
- Codex trends record plan changes when a refresh first observes a different tier for the same account.
- Explicit exhaustion estimates only when enough recent continuous samples are available
- Configurable 7/30/90-day retention (up to 10,000 samples), CSV export, and confirmed history clearing
- Opt-in per-window low-quota, balance, recovery, and reset-expiry notifications, with quiet hours and deduplication
- In Settings → Alerts, choose whether exhaustion of the default Codex weekly allowance shows a dialog or also requests a stop in the foreground Codex chat. Stopping requires macOS Accessibility access. The dialog links to official billing. Usage is sampled, so an in-flight request can already have used credits.
- Compact layout and system, light, or dark appearance
- Local, redacted diagnostics export with no third-party telemetry
- Lightweight GitHub Releases update check, limited to once per day in the background
- In-app update download, signature verification, installation, and relaunch through Sparkle
- Optional launch at login
- Apple Silicon-only arm64 build
- No project-operated proxy, analytics service, or telemetry backend

## Provider support

| Provider | Status | Configuration | Information shown |
| --- | --- | --- | --- |
| Codex | Available, default | Automatically discovers the local Codex CLI | Remaining percentage and reset time per window, credit balance, and available manual resets with their expiry. A locally recorded grant for the current account shows the original award amount and the expiration date from the grant email. |
| Claude Code | Available | Automatically discovers Claude Code and installs an owned status-line collector | Available usage windows and reset times |
| Cursor | Teams available; Personal is web-only | Teams admin API key with an inline Teams/Personal switch | Team spend and member count for the current cycle; official Usage page for Personal |
| Kimi Code | Available, best effort | Automatically discovers Kimi Code and reads its local login session | Subscription quota windows |
| MiniMax | Available, best effort | Token Plan subscription key / sk-api- API key | Plan quota and reset windows / account balance (CNY in China, USD globally; explicit API currency takes precedence) |
| DeepSeek | Available | DeepSeek API key | API account balance |
| Qoder Teams | Available | Teams API key, organization ID, and member ID | Plan, resource package, shared, and total quota |
| Volcengine Ark | Not yet selectable | None | Reserved until a stable official usage-query API is available |
| Alibaba Cloud Model Studio | Not yet selectable | None | Reserved until a stable official usage-query API is available |
| Tencent Cloud Coding Plan | Not yet selectable | None | Reserved until a stable official usage-query API is available |
| GLM Coding Plan | Not yet selectable | None | Reserved until a stable usage-query integration is available |

Provider APIs and local CLI formats can change without notice. “Available”
means the integration is implemented in this project; it is not a guarantee of
permanent upstream compatibility.

## Resource and reliability

- Keep the primary menu bar provider current; refresh secondary providers less
  often in the background and refresh all providers when the panel opens.
- Reduce background polling automatically when macOS Low Power Mode is active,
  while preserving manual refresh.
- Treat 35 MB for the idle app and 50 MB including the Codex App Server as
  resource budgets. Investigate only after three consecutive measurements
  exceed a budget.
- Keep one Codex App Server process while Codex is enabled, with cleanup,
  duplicate-process prevention, and backoff after unexpected exits.
- Never present stale cached values as a successful refresh. Show a clear
  unavailable state and a provider-specific recovery suggestion instead.
- Prefer official APIs; integrations that depend on local CLI sessions are
  labeled accordingly, while unverified integrations remain unavailable.
- Remain telemetry-free. Diagnostics are local, redacted, and exported only
  when the user explicitly requests them.
- Record only successful refreshes for trend charts, keep the data on the Mac,
  and automatically discard samples older than 30 days.
- Publish Apple Silicon builds through tag-triggered GitHub Releases, sign the
  Sparkle update archive, update the appcast, and support in-app installation.

## Installation

### Download and install

Choose Apple menu → **About This Mac** to check for **Apple silicon (M-series)**
and **macOS 13 or later**. Installing a release requires no Xcode, developer
account, or additional certificates.

1. Open the [latest GitHub release](https://github.com/iambean/AI-usage-monitor/releases/latest)
   and download the `.dmg` or `.zip` under **Assets**.
2. Open the DMG, drag **AI Usage.app** into **Applications**, then eject the
   disk image once copying finishes. For the ZIP, unzip it and move the app
   into **Applications**.
3. Open **AI Usage** from **Applications**. Click its icon in the menu bar at
   the top of your screen to see usage or open **Settings**.

### If macOS blocks the first launch

This community build uses an ad-hoc signature and has no Apple notarization.
If macOS says it **cannot verify the developer** or **cannot check the app for
malware**, dismiss the alert and follow these steps.

1. Confirm you downloaded the file from this project's GitHub release. In
   Terminal, type `shasum -a 256`, press Space, drag the downloaded DMG or ZIP
   into Terminal, and press Return. Compare the result with the entry for that
   filename in `SHA256SUMS.txt` from **the same release**.
2. Only if you trust the source and the checksum matches, choose Apple menu →
   **System Settings → Privacy & Security** and scroll down to **Security**.
3. Find the message about **AI Usage**, click **Open Anyway**, authenticate if
   prompted, then click **Open** in the confirmation dialog.

**Don't see Open Anyway?** The button is usually available for about an hour
after a blocked launch. Try opening AI Usage from **Applications** again, then
return to **Privacy & Security**. On a managed Mac, you may need to contact your
administrator. See [Apple's first-launch guide](https://support.apple.com/guide/mac-help/mh40616/mac).

> [!WARNING]
> Stop if the checksum differs or macOS reports that the app is damaged, will
> damage your computer, or contains malware. Keep Gatekeeper enabled and leave
> the quarantine attribute intact. See [Apple's safety guidance](https://support.apple.com/en-us/102445).

### Connect providers and update

- **Codex** is enabled by default. [Install the Codex CLI and sign in](https://developers.openai.com/codex/cli/)
  on this Mac. If AI Usage can't find it, click **Detect local tools again** in **Settings**.
- **MiniMax and DeepSeek** can be enabled in **Settings → Providers**. Enter
  your own API key for each service. Keys are stored in the local Keychain.
  macOS may ask for Keychain access again after an update.
- **Check the connection** in the menu bar panel. Look for a recent refresh
  time and a quota or balance. Trends appear as samples accumulate.
- **For future updates**, go to **Settings → Software Update** and click
  **Check for Updates** or **Check Again**. When a new release is available,
  click **Install Update** and follow the prompts to install and relaunch.

### Build from source

Requirements:

- macOS 13 or later
- Xcode Command Line Tools or Xcode
- Swift 5.10 or later

```bash
git clone https://github.com/iambean/AI-usage-monitor.git
cd AI-usage-monitor
swift test
./scripts/build-app.sh
open "dist/AI Usage.app"
```

Create Apple Silicon arm64 DMG and ZIP packages:

```bash
./scripts/package-release.sh
```

The packaging script uses ad-hoc signing by default. For distribution, provide
a Developer ID identity and notarization profile:

```bash
AI_USAGE_SIGNING_IDENTITY="Developer ID Application: ..." \
  ./scripts/package-release.sh

AI_USAGE_NOTARY_PROFILE="notary-profile" \
  ./scripts/notarize-release.sh "dist/AI-Usage-<version>-arm64.dmg"
```

### Publish a release

Update `CFBundleShortVersionString` and `CFBundleVersion` in
`Resources/Info.plist`, commit and push the change, then create and push the
matching semantic version tag:

```bash
git tag v0.3.1
git push origin v0.3.1
```

The Release workflow validates the tag, runs the test suite, builds and verifies
the Apple Silicon DMG and ZIP, generates SHA-256 checksums, and publishes the
GitHub Release. Ordinary branch pushes do not publish a release.

## Configuration and local changes

- **Codex:** the app locates the `codex` executable and communicates with its
  local App Server process. If an account or usage read reports an expired or
  unauthorized session, AI Usage restarts only its own App Server to reload shared
  credentials, asks Codex to refresh the token, and retries the account and usage
  reads once. This lets the monitor recover when another Codex client has updated
  the login after a plan change. Healthy polls do not force token rotation.
  Failed recovery shows sign-in guidance; network and permission errors do not
  trigger authentication recovery. AI Usage never reads or writes Codex tokens
  directly. See the [authentication recovery design](docs/codex-authentication-recovery.md).
- **Codex grant emails.** To record an award, use the current account’s `codexPlan.accountKey` from `usage-cache.json` as the key in `~/Library/Application Support/AI Usage Monitor/codex-credit-grants.json`. Its value has an integer `amount` for the original award and an `expiresOn` date in `YYYY-MM-DD` format. The panel reads the record on refresh.
- **Claude Code:** enabling the provider may add an AI Usage-owned
  `statusLine` command to `~/.claude/settings.json`. Existing unrelated
  `statusLine` configurations are not overwritten. Disabling the provider
  removes only the configuration owned by AI Usage.
- **Kimi Code:** the app locates the `kimi` executable, reads the Kimi Code
  login session stored on the Mac, and refreshes its short-lived access token
  when necessary.
- **Cursor:** Teams is the default mode. Its admin API key is stored in the
  macOS Keychain and the official team usage API is polled conservatively.
  Personal mode does not use undocumented APIs and only opens the official
  Usage page.
- **MiniMax:** choose automatic, Global, or Mainland China service-region
  detection. The Token Plan key is stored in the macOS Keychain.
- **DeepSeek and Qoder:** secret keys are stored in the macOS Keychain.
  Non-secret provider settings are stored in the app's local preferences.
- **Launch at login:** managed through the macOS Service Management framework.

## Privacy and security

- AI Usage does not operate an intermediary server.
- Provider requests are sent directly from the Mac to the corresponding
  provider.
- With Codex enabled, the app checks the public [Codex Resets](https://codex-resets.com/api/docs) and [LimitReset](https://limitreset.net/api-docs) feeds about every five minutes. These community indexes may be incomplete or delayed. Requests contain no account details, credentials or usage. Posts are deduplicated by ID and cached separately in `codex-reset-announcements.json` for offline access.
- API keys are stored in the macOS Keychain and are not written to this
  repository.
- Codex, Claude Code, and Kimi Code integrations read only the local state
  required for usage collection.
- The app does not include its own analytics or telemetry service.

Each provider still processes requests under its own privacy policy and terms.
Review the provider's policies before enabling an integration.

## Contributing

Issues and pull requests are welcome. Please:

1. Describe the provider, expected behavior, and observed behavior.
2. Never include API keys, access tokens, account identifiers, or raw private
   responses in an issue.
3. Add or update tests when changing parsers or provider integrations.
4. Run `swift test` before submitting a pull request.
5. Keep provider polling conservative and compatible with upstream guidance.

By submitting a contribution, you agree that it may be distributed under the
project's MIT License.

## Third-party resources and trademarks

This repository does not use third-party Swift Package dependencies. It does
use Apple system frameworks and system-provided SF Symbols, and it includes
provider brand marks solely to identify integrations.

Provider names, product names, trademarks, and logos belong to their respective
owners and are **not** granted under the MIT License. See
[THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md) for the complete attribution
and licensing boundary.

## License

The source code and original project assets are available under the
[MIT License](./LICENSE).

The MIT License does not grant rights to third-party trademarks, service marks,
logos, or other brand assets. See
[THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md).
