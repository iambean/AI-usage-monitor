import AppKit
import SwiftUI

struct ProviderUsageRow: View {
  let state: ProviderUsageState
  var selectedMetricID: String?
  var compact = false
  var isRefreshing = false
  var onRefresh: (() -> Void)?
  var onReset: (() -> Void)?
  var resetInProgress = false
  var resetFeedback: CodexResetFeedback?
  var onDismissResetFeedback: () -> Void = {}
  var onOpenUsage: ((UsageTrendDestination) -> Void)?
  @State private var resetCreditsExpanded = false
  @State private var confirmReset = false

  var body: some View {
    TimelineView(.periodic(from: .now, by: 60)) { context in
      let summary = MenuBarSummary(for: state, selectedMetricID: selectedMetricID, now: context.date)
      VStack(alignment: .leading, spacing: compact ? 6 : 9) {
        header(summary)
        HStack(alignment: .top, spacing: 6) {
          Text(sourceLabel)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .help(sourceLabel)
          Spacer(minLength: 3)
          Text(
            isRefreshing
              ? L10n.text("status.updating", "正在更新")
              : UsagePresentation.updatedText(state.updatedAt, now: context.date)
          )
          .fixedSize()
          if let onRefresh {
            Button(action: onRefresh) {
              Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.plain)
            .disabled(isRefreshing)
            .accessibilityLabel(L10n.format("monitor.refreshProvider", "刷新 %@", state.name))
          }
        }
        .font(.system(size: 9))
        .foregroundStyle(.secondary)
        if hasStatusContent {
          statusContent
        }
        if canShowUsage {
          if hasMetricsContent {
            metricsContent(now: context.date)
          }
          if state.id == .codex {
            if let credits = state.codexCredits {
              CodexCreditBalanceView(
                credits: credits,
                grant: state.codexCreditGrant,
                now: context.date,
                isStale: state.status == .stale,
                isHighlighted: summary.creditText != nil,
                onOpenBalance: onOpenUsage.map { open in { open(.creditBalance) } }
              )
            }
            CodexResetCreditsView(
              credits: state.resetCredits, isStale: state.status == .stale,
              isExpanded: $resetCreditsExpanded)
          }
        }
        if state.id == .codex {
          CodexResetActionView(
            canReset: resetCreditsExpanded && onReset != nil
              && state.status == .connected && (state.resetCredits?.availableCount ?? 0) > 0,
            isInProgress: resetInProgress, feedback: resetFeedback,
            confirmationRequested: $confirmReset,
            onReset: { onReset?() }, onDismissFeedback: onDismissResetFeedback)
        }
      }
      .padding(.vertical, compact ? 3 : 5)
    }
    .onChange(of: state.accountScope) { _ in
      resetCreditsExpanded = false
      confirmReset = false
    }
  }

  private var sourceLabel: String {
    if let label = state.accountLabel { return label }
    guard canShowUsage else { return ProviderCatalog.metadata(for: state.id).detail }
    if [.codex, .kimi, .claude].contains(state.id) {
      return L10n.text("monitor.localSource", "本机用量数据")
    }
    return state.metrics.isEmpty
      ? ProviderCatalog.metadata(for: state.id).detail
      : L10n.text("monitor.apiSource", "API 用量数据")
  }

  private var canShowUsage: Bool { state.status == .connected || state.status == .stale }
  private var hasStatusContent: Bool {
    state.status != .connected || (state.metrics.isEmpty && state.codexCredits == nil)
  }
  private var hasMetricsContent: Bool {
    canShowUsage && !state.metrics.isEmpty
      && !(state.metrics.count == 1 && state.metrics.first?.value.kind == .balance)
  }
  private func header(_ summary: MenuBarSummary) -> some View {
    HStack(spacing: 7) {
      Link(destination: ProviderUsageDestination.url(for: state.id)) {
        HStack(spacing: 8) {
          ProviderIcon(providerID: state.id, fallbackSymbolName: state.symbolName, size: 24)
          Text(state.name).font(.system(size: 14, weight: .semibold))
        }
      }
      .buttonStyle(.plain)
      UsageAreaButton(action: usageAction(for: summary.metric)) {
        VStack(alignment: .trailing, spacing: 1) {
          Text(summary.metric?.value.displayText ?? "—")
            .font(.system(size: 18, weight: .semibold, design: .rounded))
            .monospacedDigit()
          Text(summary.caption)
            .font(.system(size: 9))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.trailing)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
      }
      .accessibilityIdentifier("usage-summary-\(state.id.rawValue)")
    }
  }

  private func usageAction(for metric: UsageMetric?) -> (() -> Void)? {
    guard let metric, let onOpenUsage else { return nil }
    return { onOpenUsage(.metric(providerID: state.id, metric: metric)) }
  }

  private var statusContent: some View {
    VStack(alignment: .leading, spacing: 4) {
      if state.status == .stale {
        Label(L10n.text("status.lastData", "上次数据"), systemImage: "clock.arrow.circlepath")
          .foregroundStyle(.orange)
      }
      Text(state.message ?? L10n.text("status.waitingForUsage", "等待用量数据"))
      if let recovery = state.recoverySuggestion { Text(recovery) }
      if let action = state.messageAction { Link(action.title, destination: action.url) }
      if state.id == .codex, state.status == .error {
        Button(L10n.text("monitor.copyLogin", "复制登录命令")) {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString("codex login", forType: .string)
        }.buttonStyle(.link)
      }
    }
    .font(.system(size: 10))
    .foregroundStyle(.secondary)
  }

  private func metricsContent(now: Date) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      ForEach(Array(state.metricGroups.enumerated()), id: \.offset) { _, group in
        VStack(alignment: .leading, spacing: 5) {
          if let name = group.name { Text(name).font(.system(size: 10, weight: .medium)) }
          LazyVGrid(
            columns: group.metrics.count == 1
              ? [GridItem(.flexible())] : [GridItem(.flexible()), GridItem(.flexible())], spacing: 8
          ) {
            ForEach(group.metrics) { metric in
              UsageAreaButton(action: usageAction(for: metric)) {
                VStack(alignment: .leading, spacing: 3) {
                  HStack(alignment: .firstTextBaseline) {
                    Text(metric.label.replacingOccurrences(of: "Spark · ", with: ""))
                      .font(.system(size: 10)).foregroundStyle(.secondary)
                    Spacer(minLength: 3)
                    Text(metric.value.displayText)
                      .font(.system(size: 13, weight: .semibold, design: .rounded))
                      .monospacedDigit()
                  }
                  if let fraction = metric.value.availableFraction {
                    AvailabilityBar(fraction: fraction)
                      .accessibilityLabel(
                        UsagePresentation.caption(metric, providerID: state.id) + " "
                          + metric.value.displayText)
                  }
                  if let text = UsagePresentation.resetText(metric, now: now) {
                    Text(text).font(.system(size: 10)).foregroundStyle(.secondary)
                      .help(metric.resetsAt.map(UsagePresentation.fullDate) ?? text)
                  }
                }
                .padding(compact ? 7 : 9)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.055)))
              }
              .accessibilityIdentifier("usage-detail-\(state.id.rawValue)-\(metric.id)")
            }
          }
        }
      }
    }
  }
}

struct UsageAreaButton<Label: View>: View {
  let action: (() -> Void)?
  var detail: String?
  @ViewBuilder let label: () -> Label
  @State private var isHovered = false

  var body: some View {
    if let action {
      let hint = L10n.text("usage.openDetails", "打开用量")
      Button(action: action) {
        label()
          .overlay {
            RoundedRectangle(cornerRadius: 7)
              .fill(Color.accentColor.opacity(isHovered ? 0.065 : 0))
              .allowsHitTesting(false)
          }
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help(detail.map { hint + " · " + $0 } ?? hint)
      .accessibilityHint(hint)
      .onHover { isHovered = $0 }
    } else {
      label()
    }
  }
}
