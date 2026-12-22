import Foundation

struct MenuBarSummary {
  let metric: UsageMetric?
  let caption: String
  let creditText: String?

  var text: String { creditText ?? metric?.value.compactDisplayText ?? "—" }

  var toolTip: String {
    guard let creditText else { return caption }
    return caption + " · " + L10n.text("codexCredits.title", "Credit 余额") + " " + creditText
  }

  init(for state: ProviderUsageState, selectedMetricID: String? = nil, now: Date = .now) {
    let selected = state.selectedMetric(selectedMetricID)
    // Either Default window can block ordinary usage, even when the other is pinned.
    // Keep Spark and unavailable selections independent of the Default balance.
    if state.id == .codex, state.status == .connected, state.codexOrdinaryUsageAllowed != true,
      let selected, Self.isDefaultWindow(selected),
      let balance = state.codexCredits?.formattedBalance,
      let exhausted = state.metrics.first(where: {
        Self.isDefaultWindow($0) && $0.value.value == 0 && ($0.resetsAt ?? .distantFuture) > now
      })
    {
      metric = exhausted
      creditText = balance
      caption = exhausted.period == .weekly
        ? L10n.text("codexCredits.weeklyExhausted", "周额度已用完")
        : L10n.text("codexCredits.fiveHourExhausted", "5 小时额度已用完")
    } else {
      metric = selected
      creditText = nil
      caption = selected.map { UsagePresentation.caption($0, providerID: state.id) }
        ?? L10n.text("monitor.windowUnavailable", "窗口暂不可用")
    }
  }

  private static func isDefaultWindow(_ metric: UsageMetric) -> Bool {
    metric.id.hasPrefix("codex.") && metric.value.kind == .availablePercent
      && (metric.period == .fiveHour || metric.period == .weekly)
  }

  static func displayText(for state: ProviderUsageState) -> String {
    if state.id == .codex { return Self(for: state).text }
    return state.defaultSummary?.compactDisplayText ?? "—"
  }

  static func displayText(for states: [ProviderUsageState]) -> String {
    states.first.map(displayText(for:)) ?? "—"
  }
}
