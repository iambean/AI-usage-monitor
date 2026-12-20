import AppKit
import SwiftUI

private extension CodexStopResult {
  var message: String {
    switch self {
    case .notRequested:
      return L10n.text(
        "exhaustion.dialog.stopNotRequested",
        "任务仍可在后台继续运行，你可以请求停止当前任务"
      )
    case .requested:
      return L10n.text(
        "exhaustion.dialog.stopRequested",
        "已发送停止请求。请回到 Codex 确认，如要继续，可在原对话发送「继续」。"
      )
    case .permissionRequired:
      return L10n.text(
        "exhaustion.dialog.stopPermissionRequired",
        "需要 macOS 辅助功能权限，才能请求停止任务"
      )
    case .noTarget:
      return L10n.text(
        "exhaustion.dialog.stopNoTarget",
        "未找到前台 Codex 对话的停止按钮。任务可能仍在运行，可回到原对话手动停止。"
      )
    case .failed:
      return L10n.text(
        "exhaustion.dialog.stopFailed",
        "任务可能仍在运行，请在 Codex 原对话手动停止"
      )
    }
  }

  var canRequest: Bool {
    self == .notRequested
  }
}

struct CodexExhaustionDecisionView: View {
  let credits: CodexCreditBalance?
  let stopStatus: CodexStopResult
  let onStop: () -> Void
  let onContinue: () -> Void
  let onDismiss: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(alignment: .top, spacing: 10) {
        Image(systemName: "exclamationmark.triangle.fill")
          .font(.system(size: 22))
          .foregroundStyle(.orange)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
          Text(L10n.text("exhaustion.dialog.title", "Codex 额度已用完"))
            .font(.system(size: 17, weight: .semibold))
          Text(L10n.text("exhaustion.dialog.scope", "Default · 周期额度"))
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
        }
        Spacer(minLength: 8)
      }

      VStack(alignment: .leading, spacing: 10) {
        Text(
          L10n.text(
            "exhaustion.dialog.body",
            "当前额度已经降到 0%。如果继续任务，可能消耗 Credit。"
          )
        )
        .fixedSize(horizontal: false, vertical: true)

        if let credits {
          HStack(alignment: .firstTextBaseline) {
            Text(L10n.text("exhaustion.dialog.creditBalance", "当前 Credit 余额"))
              .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(CodexCreditBalanceView.amountText(credits))
              .font(.system(size: 14, weight: .semibold, design: .rounded))
              .monospacedDigit()
          }
        }
      }
      .font(.system(size: 12))

      VStack(alignment: .leading, spacing: 7) {
        Text(stopStatus.message)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        if stopStatus == .permissionRequired {
          Button(L10n.text("exhaustion.dialog.requestAccessibility", "请求辅助功能权限")) {
            CodexDesktopStop.requestAccessibilityAccess()
          }
          .buttonStyle(.link)
        }
      }
      .font(.system(size: 11))

      HStack(spacing: 8) {
        Button(action: onContinue) {
          Text(returnTitle)
        }
        .buttonStyle(.borderedProminent)

        if stopStatus.canRequest {
          Button(
            L10n.text("exhaustion.dialog.requestStop", "请求停止当前任务"),
            action: onStop
          )
          .buttonStyle(.bordered)
        }

        Spacer(minLength: 4)

        Button(L10n.text("exhaustion.dialog.dismiss", "关闭"), action: onDismiss)
          .buttonStyle(.link)
      }

      Link(
        L10n.text("exhaustion.dialog.openUsage", "查看额度或充值"),
        destination: ProviderUsageDestination.url(for: .codex)
      )
      .font(.system(size: 11))
    }
    .padding(22)
    .frame(width: 430)
    .background(.regularMaterial)
  }

  private var returnTitle: String {
    let hasCredits: Bool
    switch credits?.amount {
    case .available: hasCredits = true
    case .balance(let value): hasCredits = value > 0
    default: hasCredits = false
    }
    return hasCredits
      ? L10n.text("exhaustion.dialog.useCredits", "返回 Codex 使用积分")
      : L10n.text("exhaustion.dialog.continue", "返回 Codex")
  }
}

@MainActor
final class CodexExhaustionPresenter {
  typealias StopAction = @MainActor () -> CodexStopResult

  private var window: NSPanel?
  private var hostingController: NSHostingController<AnyView>?
  private var token = UUID()
  private var credits: CodexCreditBalance?
  private var stopStatus = CodexStopResult.notRequested
  private var stopAction: StopAction?
  private var continueAction: (() -> Void)?
  private var windowDelegate: ExhaustionWindowDelegate?

  func show(
    credits: CodexCreditBalance?,
    initialStatus: CodexStopResult,
    onStop: @escaping StopAction,
    onContinue: @escaping () -> Void = {}
  ) {
    token = UUID()
    self.credits = credits
    stopStatus = initialStatus
    stopAction = onStop
    continueAction = onContinue
    render()

    guard let window else { return }
    WindowPresentationPolicy.exhaustion.apply(to: window)
    center(window, on: NSApp.keyWindow?.screen ?? NSScreen.main)
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    window.orderFrontRegardless()
  }

  func dismiss() {
    token = UUID()
    stopAction = nil
    continueAction = nil
    window?.orderOut(nil)
  }

  private func requestStop(for token: UUID) {
    guard token == self.token, stopStatus == .notRequested else { return }
    stopStatus = stopAction?() ?? .failed
    render()
  }

  private func render() {
    let token = self.token
    let root = CodexExhaustionDecisionView(
      credits: credits,
      stopStatus: stopStatus,
      onStop: { [weak self] in self?.requestStop(for: token) },
      onContinue: { [weak self] in
        guard let self, token == self.token else { return }
        self.continueAction?()
        self.dismiss()
      },
      onDismiss: { [weak self] in
        guard let self, token == self.token else { return }
        self.dismiss()
      }
    )

    if let hostingController {
      hostingController.rootView = AnyView(root)
    } else {
      let hostingController = NSHostingController(rootView: AnyView(root))
      self.hostingController = hostingController
      let panel = NSPanel(
        contentRect: NSRect(x: 0, y: 0, width: 430, height: 1),
        styleMask: [.titled, .closable, .utilityWindow],
        backing: .buffered,
        defer: false
      )
      panel.title = L10n.text("exhaustion.dialog.windowTitle", "Codex 额度提醒")
      panel.contentViewController = hostingController
      let windowDelegate = ExhaustionWindowDelegate(owner: self)
      self.windowDelegate = windowDelegate
      panel.delegate = windowDelegate
      panel.isReleasedWhenClosed = false
      window = panel
    }

    hostingController?.view.layoutSubtreeIfNeeded()
    if let fittingSize = hostingController?.view.fittingSize,
      fittingSize.width > 0, fittingSize.height > 0
    {
      window?.setContentSize(fittingSize)
    }
  }

  private func center(_ window: NSWindow, on screen: NSScreen?) {
    guard let screen else {
      window.center()
      return
    }
    let frame = screen.visibleFrame
    window.setFrameOrigin(
      NSPoint(x: frame.midX - window.frame.width / 2, y: frame.midY - window.frame.height / 2)
    )
  }
}

@MainActor
private final class ExhaustionWindowDelegate: NSObject, NSWindowDelegate {
  weak var owner: CodexExhaustionPresenter?

  init(owner: CodexExhaustionPresenter) {
    self.owner = owner
  }

  func windowWillClose(_ notification: Notification) {
    owner?.dismiss()
  }
}
