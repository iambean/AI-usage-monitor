import Foundation

struct UsageHistoryEvent: Identifiable, Codable, Equatable {
  enum Kind: String, Codable {
    case automaticReset, manualReset, increase, balanceIncrease, planChange
    var title: String {
      switch self {
      case .planChange: return L10n.text("monitor.eventPlanChange", "套餐变更")
      case .automaticReset: return L10n.text("monitor.eventAutomatic", "自动重置")
      case .manualReset: return L10n.text("monitor.eventManual", "手动重置")
      case .increase: return L10n.text("monitor.eventIncrease", "额度增加（原因未确认）")
      case .balanceIncrease: return L10n.text("monitor.eventBalance", "余额增加（充值或调整）")
      }
    }
  }
  var id = UUID().uuidString
  let providerID: ProviderID
  let metricID: String?
  let accountScope: String?
  let date: Date
  var kind: Kind
  var previousScope: String?
  var previousPlan: String?
  var newPlan: String?
  var fiveHourPercentBefore: Int?
  var fiveHourPercentAfter: Int?
  var codexResetChanges: [CodexResetChange]?
  var codexAnnouncementID: String?

  func matches(_ metricIDs: Set<String>) -> Bool {
    guard let metricID else { return true }
    return metricIDs.contains(metricID)
      || codexResetChanges?.contains(where: { metricIDs.contains($0.metricID) }) == true
  }

  var title: String {
    if let changes = codexResetChanges, !changes.isEmpty {
      let label = codexAnnouncementID == nil
        ? L10n.text("monitor.resetRecovery", "额度恢复")
        : L10n.text("monitor.openAIEarlyReset", "OpenAI 官方提前重置")
      return ([label] + changes.map(\.title)).joined(separator: " · ")
    }
    if kind == .planChange, let previousPlan, let newPlan {
      func name(_ tier: String) -> String {
        switch tier {
        case "prolite": return "Pro Lite"
        case "promax": return "Pro Max"
        default: return tier.replacingOccurrences(of: "_", with: " ").capitalized
        }
      }
      let before = name(previousPlan), after = name(newPlan)
      if previousPlan == "prolite", newPlan == "pro" {
        return L10n.format("monitor.eventPlanUpgrade", "套餐升级：%@ → %@", before, after)
      }
      return L10n.format("monitor.eventPlanTransition", "套餐变更：%@ → %@", before, after)
    }
    if kind == .manualReset, let fiveHourPercentBefore, let fiveHourPercentAfter {
      return L10n.format("monitor.eventManualFiveHours", "手动重置 · 5 小时额度 %d%% → %d%%",
        fiveHourPercentBefore, fiveHourPercentAfter)
    }
    return kind.title
  }
}

enum UsageHistoryInsights {
  static let maximumContinuousGap: TimeInterval = 90 * 60

  static func planChange(in history: [UsageHistoryPoint], current: ProviderUsageState)
    -> UsageHistoryEvent?
  {
    guard current.id == .codex, current.status == .connected, let plan = current.codexPlan,
      let scope = current.accountScope, let date = current.updatedAt,
      let previous = history.last(where: {
        $0.providerID == .codex && $0.codexPlan?.accountKey == plan.accountKey
      }), date >= previous.recordedAt, let old = previous.codexPlan, old.tier != plan.tier
    else { return nil }
    return UsageHistoryEvent(providerID: .codex, metricID: nil, accountScope: scope,
      date: date, kind: .planChange, previousScope: previous.accountScope,
      previousPlan: old.tier, newPlan: plan.tier)
  }

  static func events(previous: ProviderUsageState?, current: ProviderUsageState)
    -> [UsageHistoryEvent]
  {
    guard let previous, previous.id == current.id, previous.status == .connected, current.status == .connected,
      previous.accountScope == current.accountScope
    else { return [] }
    return current.metrics.compactMap { metric in
      guard let old = previous.metrics.first(where: { $0.id == metric.id }),
        old.value.kind == metric.value.kind,
        old.value.currency == metric.value.currency
      else { return nil }
      let value = metric.value.availableFraction ?? metric.value.value
      let oldValue = old.value.availableFraction ?? old.value.value
      let advancedWindow: Bool
      if metric.value.availableFraction != nil, let reset = old.resetsAt,
        let next = metric.resetsAt, reset <= (current.updatedAt ?? .now), next > reset
      {
        advancedWindow = true
      } else {
        advancedWindow = false
      }
      guard advancedWindow || value > oldValue + 0.0001 else { return nil }
      let kind: UsageHistoryEvent.Kind
      if advancedWindow {
        kind = .automaticReset
      } else if metric.value.kind == .balance {
        kind = .balanceIncrease
      } else if metric.value.availableFraction != nil {
        kind = .increase
      } else {
        return nil
      }
      var event = UsageHistoryEvent(
        providerID: current.id, metricID: metric.id,
        accountScope: current.accountScope, date: current.updatedAt ?? .now, kind: kind)
      if kind == .increase, let change = CodexResetChange(
        previous: previous, current: current, old: old, metric: metric)
      {
        event.codexResetChanges = [change]
      }
      return event
    }
  }

  static func segments(
    _ points: [UsageHistoryPoint], splitOnSourceChange: Bool = false
  ) -> [[UsageHistoryPoint]] {
    // Credit can show several chronological plan periods within one account.
    // Keep changes across plan boundaries out of the consumption estimate.
    let groups = splitOnSourceChange ? [points]
      : Array(Dictionary(grouping: points, by: \.seriesID).values)
    var result: [[UsageHistoryPoint]] = []
    for group in groups {
      var segment: [UsageHistoryPoint] = []
      for point in group.sorted(by: { $0.recordedAt < $1.recordedAt }) {
        if let last = segment.last,
          last.seriesID != point.seriesID
            || point.recordedAt.timeIntervalSince(last.recordedAt) > maximumContinuousGap
        {
          result.append(segment)
          segment = []
        }
        segment.append(point)
      }
      if !segment.isEmpty { result.append(segment) }
    }
    return result
  }

  static func estimatedExhaustion(_ points: [UsageHistoryPoint], now: Date = Date()) -> Date? {
    let ordered = points.sorted { $0.recordedAt < $1.recordedAt }
    guard Set(ordered.map(\.seriesID)).count == 1, let last = ordered.last,
      (last.scale != .quantity || last.metricID == UsageHistoryStore.codexCreditBalanceMetricID),
      last.value > 0,
      now.timeIntervalSince(last.recordedAt) >= 0,
      now.timeIntervalSince(last.recordedAt) <= maximumContinuousGap
    else { return nil }
    var tail: [UsageHistoryPoint] = [last]
    for point in ordered.dropLast().reversed() {
      guard let next = tail.first,
        next.metricLabel == point.metricLabel,
        next.recordedAt.timeIntervalSince(point.recordedAt) <= maximumContinuousGap,
        next.value <= point.value,
        last.recordedAt.timeIntervalSince(point.recordedAt) <= 24 * 3_600
      else { break }
      tail.insert(point, at: 0)
    }
    guard tail.count >= 4, let first = tail.first,
      last.recordedAt.timeIntervalSince(first.recordedAt) >= 3_600,
      first.value > last.value
    else { return nil }
    let seconds =
      last.value * last.recordedAt.timeIntervalSince(first.recordedAt) / (first.value - last.value)
    guard seconds.isFinite, seconds <= 90 * 86_400 else { return nil }
    let estimated = last.recordedAt.addingTimeInterval(seconds)
    return estimated > now ? estimated : nil
  }

  static func csv(points: [UsageHistoryPoint], events: [UsageHistoryEvent]) -> String {
    let formatter = ISO8601DateFormatter()
    func cell(_ text: String) -> String {
      // Formula-looking labels are neutralized for spreadsheet applications.
      let value = ["=", "+", "-", "@"].contains(String(text.prefix(1))) ? "'" + text : text
      return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
    var rows = ["type,provider,metric,account_scope,time_utc,value,unit,event"]
    rows += points.map { point in
      [
        "sample", point.providerID.rawValue, point.metricLabel, point.accountScope ?? "legacy",
        formatter.string(from: point.recordedAt),
        String(point.value), point.unit ?? "", "",
      ].map(cell).joined(separator: ",")
    }
    rows += events.map { event in
      [
        "event", event.providerID.rawValue, event.metricID ?? "", event.accountScope ?? "legacy",
        formatter.string(from: event.date),
        "", "", event.title,
      ].map(cell).joined(separator: ",")
    }
    return rows.joined(separator: "\n") + "\n"
  }
}

enum UsageEventStore {
  private static var url: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("AI Usage Monitor/usage-events.json")
  }
  static func load() -> [UsageHistoryEvent] {
    guard let data = try? Data(contentsOf: url) else { return [] }
    return (try? JSONDecoder().decode([UsageHistoryEvent].self, from: data)) ?? []
  }
  static func save(_ events: [UsageHistoryEvent]) {
    guard let data = try? JSONEncoder().encode(events) else { return }
    try? FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? data.write(to: url, options: .atomic)
  }
}
