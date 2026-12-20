import Foundation

enum CodexTrendMode {
  case remaining
  case used
  case creditConsumption
  case creditRemaining

  var isCredit: Bool { self == .creditConsumption || self == .creditRemaining }
}

struct UsageTrendWindowOption: Identifiable, Equatable {
  static let all = "all-windows"
  let id: String
  let metricID: String
  let title: String
  let scale: UsageHistoryScale
  let unit: String?
}

struct UsageTrendAccountOption: Identifiable, Equatable {
  static let all = "all"
  static let legacy = "legacy"
  let id: String
  let lastRecordedAt: Date
}

struct UsageTrendProjection: Equatable {
  static let empty = UsageTrendProjection(
    windows: [], accounts: [], selectedWindowID: "", selectedAccountID: UsageTrendAccountOption.all,
    chartData: .empty, includesLegacy: false, forecasts: [])

  let windows: [UsageTrendWindowOption]
  let accounts: [UsageTrendAccountOption]
  let selectedWindowID: String
  let selectedAccountID: String
  let chartData: UsageTrendChartData
  let includesLegacy: Bool
  let forecasts: [UsageTrendForecast]
}

struct UsageTrendForecast: Identifiable, Equatable {
  let point: UsageHistoryPoint
  let estimatedAt: Date?

  var id: String { point.seriesID }
}

// Build a stable snapshot once per selection/data change. Never rebuild the option list
// inside a per-sample filter or a SwiftUI Picker binding getter.
struct UsageTrendQuery {
  private let providerPoints: [UsageHistoryPoint]
  private let duration: TimeInterval
  private let currentAccountScope: String?
  private let preferredScale: UsageHistoryScale
  private let preferredUnit: String?
  private let codexMode: CodexTrendMode
  private let now: Date
  let windows: [UsageTrendWindowOption]

  init(
    history: [UsageHistoryPoint], providerID: ProviderID, duration: TimeInterval,
    currentAccountScope: String?, now: Date, preferredMetricID: String? = nil,
    language: AppLanguage = AppLanguageStore.load(), codexMode: CodexTrendMode = .remaining
  ) {
    let mode = providerID == .codex ? codexMode : .remaining
    self.codexMode = mode
    let localization = UsageHistoryLocalization(language: language)
    var translatedLabels: [String: String] = [:]
    providerPoints = history.filter {
      $0.providerID == providerID && $0.recordedAt <= now
        && Self.matchesMode($0, mode: mode)
    }.map { point in
      let label = translatedLabels[point.metricLabel] ?? localization.label(point.metricLabel)
      translatedLabels[point.metricLabel] = label
      return point.plotted(value: point.value, label: label)
    }.sorted { $0.recordedAt < $1.recordedAt }
    self.duration = duration
    self.currentAccountScope = currentAccountScope
    preferredScale =
      providerPoints.contains { $0.scale == .percent }
      ? .percent
      : providerPoints.contains { $0.scale == .currency } ? .currency : .quantity
    let scale = preferredScale
    preferredUnit = providerPoints.first { $0.scale == scale }?.unit
    self.now = now
    // Options depend on retained history, not the visible range, so selecting 24h
    // never silently switches to a different window or invalidates a Picker tag.
    let individualWindows: [UsageTrendWindowOption] = Dictionary(
      grouping: providerPoints, by: Self.windowID
    ).compactMap { id, points -> UsageTrendWindowOption? in
      guard let latest = points.last else { return nil }
      return UsageTrendWindowOption(
        id: id, metricID: latest.metricID, title: latest.metricLabel,
        scale: latest.scale, unit: latest.unit)
    }.sorted {
      if ($0.metricID == preferredMetricID) != ($1.metricID == preferredMetricID) {
        return $0.metricID == preferredMetricID
      }
      return $0.title == $1.title ? $0.id < $1.id : $0.title < $1.title
    }
    windows =
      individualWindows.isEmpty
      ? []
      : [
        UsageTrendWindowOption(
          id: UsageTrendWindowOption.all, metricID: "",
          title: L10n.text("trends.allWindows", "全部用量窗口"), scale: preferredScale,
          unit: preferredUnit)
      ] + individualWindows
  }

  private static func matchesMode(_ point: UsageHistoryPoint, mode: CodexTrendMode) -> Bool {
    let isCreditBalance = point.metricID == UsageHistoryStore.codexCreditBalanceMetricID
    guard mode.isCredit == isCreditBalance else { return false }
    return mode != .used || point.scale == .percent
  }

  static func windowID(_ point: UsageHistoryPoint) -> String {
    [point.providerID.rawValue, point.metricID, point.scale.rawValue, point.unit ?? ""].joined(
      separator: "|")
  }

  func projection(
    selectedWindowID: String = "", selectedAccountID: String = UsageTrendAccountOption.all
  )
    -> UsageTrendProjection
  {
    let windowID =
      windows.contains { $0.id == selectedWindowID }
      ? selectedWindowID : windows.first?.id ?? ""
    let windowPoints = providerPoints.filter {
      windowID == UsageTrendWindowOption.all
        ? $0.scale == preferredScale && $0.unit == preferredUnit : Self.windowID($0) == windowID
    }
    var accounts = Dictionary(
      grouping: windowPoints, by: { $0.accountScope ?? UsageTrendAccountOption.legacy }
    )
    .compactMap { id, points -> UsageTrendAccountOption? in
      points.last.map { UsageTrendAccountOption(id: id, lastRecordedAt: $0.recordedAt) }
    }.sorted {
      if ($0.id == currentAccountScope) != ($1.id == currentAccountScope) {
        return $0.id == currentAccountScope
      }
      return $0.id < $1.id
    }
    if codexMode.isCredit, let currentAccountScope,
      !accounts.contains(where: { $0.id == currentAccountScope })
    {
      accounts.insert(
        UsageTrendAccountOption(id: currentAccountScope, lastRecordedAt: .distantPast), at: 0)
    }
    let accountID: String
    if accounts.contains(where: { $0.id == selectedAccountID }) {
      accountID = selectedAccountID
    } else if codexMode.isCredit {
      accountID = currentAccountScope
        ?? accounts.max { $0.lastRecordedAt < $1.lastRecordedAt }?.id
        ?? UsageTrendAccountOption.all
    } else {
      accountID = UsageTrendAccountOption.all
    }
    let cutoff = now.addingTimeInterval(-duration)
    // Missing account metadata is retained and explicitly labeled, not rewritten
    // as belonging to the currently logged-in account.
    let visible = windowPoints.filter {
      $0.recordedAt >= cutoff
        && (accountID == UsageTrendAccountOption.all
          || ($0.accountScope ?? UsageTrendAccountOption.legacy) == accountID)
    }
    let chartPoints: [UsageHistoryPoint]
    switch codexMode {
    case .remaining, .creditRemaining:
      chartPoints = visible
    case .used:
      chartPoints = visible.map { $0.plotted(value: 100 - $0.value) }
    case .creditConsumption:
      chartPoints = Self.creditConsumption(visible)
    }
    return UsageTrendProjection(
      windows: windows, accounts: accounts,
      selectedWindowID: windowID, selectedAccountID: accountID,
      chartData: UsageTrendChartData(points: chartPoints),
      includesLegacy: visible.contains { $0.accountScope == nil },
      forecasts: forecasts(for: visible, accountID: accountID))
  }

  private func forecasts(for points: [UsageHistoryPoint], accountID: String) -> [UsageTrendForecast] {
    guard !points.isEmpty else { return [] }
    // For Codex's overview, estimate each window for the current or selected account.
    // Preserve the existing single-series behavior for other providers.
    let accountPoints: [UsageHistoryPoint]
    if points.first?.providerID == .codex, accountID == UsageTrendAccountOption.all {
      let scope = currentAccountScope ?? points.last?.accountScope
      accountPoints = points.filter { $0.accountScope == scope }
    } else {
      accountPoints = points
    }
    let windows = Dictionary(grouping: accountPoints, by: Self.windowID)
    if points.first?.providerID != .codex, windows.count > 1 { return [] }
    return windows.values.compactMap { samples in
      guard let latest = samples.last,
        samples.allSatisfy({ $0.accountScope == latest.accountScope }),
        now.timeIntervalSince(latest.recordedAt) <= UsageHistoryInsights.maximumContinuousGap
      else { return nil }
      let date = UsageHistoryInsights.estimatedExhaustion(samples, now: now)
      guard date != nil || (latest.providerID == .codex && latest.value <= 0) else { return nil }
      return UsageTrendForecast(point: latest, estimatedAt: date)
    }.sorted { $0.point.metricLabel < $1.point.metricLabel }
  }

  private static func creditConsumption(_ points: [UsageHistoryPoint]) -> [UsageHistoryPoint] {
    let segments = UsageHistoryInsights.segments(points).filter { $0.count >= 2 }
      .sorted { $0[0].recordedAt < $1[0].recordedAt }
    let label = L10n.text("trends.codex.creditsEstimated", "Credit 累计消耗估算")
    var consumed = 0.0
    var chart: [UsageHistoryPoint] = []
    for segment in segments {
      chart.append(segment[0].plotted(value: consumed, label: label))
      for (earlier, later) in zip(segment, segment.dropFirst()) {
        consumed += max(0, earlier.value - later.value)
        chart.append(later.plotted(value: consumed, label: label))
      }
    }
    return chart
  }

  func chartData(selectedID: String = "") -> UsageTrendChartData {
    projection(selectedWindowID: selectedID).chartData
  }
}

private extension UsageHistoryPoint {
  func plotted(value: Double, label: String? = nil) -> Self {
    Self(
      providerID: providerID, metricID: metricID, metricLabel: label ?? metricLabel,
      recordedAt: recordedAt, value: value, scale: scale, unit: unit,
      accountScope: accountScope, codexPlan: codexPlan)
  }
}
