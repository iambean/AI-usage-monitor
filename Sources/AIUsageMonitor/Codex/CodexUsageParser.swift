import Foundation

enum CodexUsageParser {
  static func parse(result: JSONValue, now: Date = Date()) throws -> ProviderUsageState {
    try parse(result: result, now: now, source: .full)
  }

  private static func parse(
    result: JSONValue,
    now: Date,
    source: CodexUsageSnapshotSource
  ) throws -> ProviderUsageState {
    guard let root = result.objectValue else {
      throw CodexClientError.rpc(
        L10n.text(
          "error.codexInvalidUsage",
          "Codex 返回了无法识别的用量数据"
        )
      )
    }

    let snapshots = rateLimitSnapshots(from: root)
    let hasMultipleLimits = snapshots.count > 1
    let metrics = snapshots.flatMap { limitID, snapshot in
      parseMetrics(
        snapshot: snapshot,
        limitID: limitID,
        includeLimitName: hasMultipleLimits
      )
    }

    let credits = creditBalance(from: root)
    guard !metrics.isEmpty || credits != nil else {
      throw CodexClientError.rpc(
        L10n.text(
          "error.codexNoUsageWindow",
          "Codex 暂未返回可用的用量窗口"
        )
      )
    }

    return ProviderUsageState(
      id: .codex,
      name: "Codex",
      symbolName: "c.circle.fill",
      status: .connected,
      summary: ProviderUsageState.preferredSummary(for: .codex, in: metrics),
      metrics: metrics,
      updatedAt: now,
      message: nil,
      codexCredits: credits,
      codexUsageSnapshotSource: source,
      codexOrdinaryUsageAllowed: root["ordinaryUsageAllowed"]?.boolValue,
      resetCredits: parseResetCredits(root["rateLimitResetCredits"], now: now)
    )
  }

  static func parseNotification(
    params: JSONValue,
    merging current: ProviderUsageState?,
    now: Date = Date()
  ) -> ProviderUsageState? {
    let update = try? parse(result: params, now: now, source: .rollingNotification)
    guard let update else {
      guard params["rateLimitResetCredits"] != nil, var current else { return nil }
      current.resetCredits = parseResetCredits(params["rateLimitResetCredits"], now: now)
      current.codexUsageSnapshotSource = .rollingNotification
      return current
    }
    guard var current else { return update }

    // Rolling updates can omit account-level credits or send null for them.
    if let credits = update.codexCredits {
      current.codexCredits = credits
    }
    if let ordinaryUsageAllowed = update.codexOrdinaryUsageAllowed {
      current.codexOrdinaryUsageAllowed = ordinaryUsageAllowed
    }
    current.codexUsageSnapshotSource = .rollingNotification
    if params["rateLimitResetCredits"] != nil {
      current.resetCredits = update.resetCredits
    }
    // A balance update alone does not refresh previously observed windows.
    if update.metrics.isEmpty && !current.metrics.isEmpty { return current }

    for metric in update.metrics {
      if let index = current.metrics.firstIndex(where: { $0.id == metric.id }) {
        current.metrics[index] = metric
      } else {
        current.metrics.append(metric)
      }
    }

    current.status = .connected
    current.summary = ProviderUsageState.preferredSummary(
      for: .codex,
      in: current.metrics
    )
    current.updatedAt = now
    current.message = nil
    return current
  }

  private static func creditBalance(from root: [String: JSONValue]) -> CodexCreditBalance? {
    if let credits = CodexCreditBalance(snapshot: root["rateLimitsByLimitId"]?["codex"]?["credits"]) {
      return credits
    }
    guard let snapshot = root["rateLimits"],
      (snapshot["limitId"]?.stringValue ?? "codex") == "codex"
    else { return nil }
    return CodexCreditBalance(snapshot: snapshot["credits"])
  }

  private static func parseResetCredits(
    _ value: JSONValue?,
    now: Date
  ) -> CodexResetCredits? {
    guard let object = value?.objectValue,
      let number = object["availableCount"]?.doubleValue,
      let count = Int(exactly: number), count >= 0
    else { return nil }

    let credits: [CodexResetCredit]?
    if case .array(let rows) = object["credits"] {
      credits = rows.compactMap { row in
        guard row["status"]?.stringValue == "available" else { return nil }
        let expiresAt = row["expiresAt"]?.doubleValue.flatMap { timestamp -> Date? in
          guard timestamp.isFinite else { return nil }
          return Date(timeIntervalSince1970: timestamp)
        }
        return CodexResetCredit(expiresAt: expiresAt)
      }
    } else {
      credits = nil
    }
    return CodexResetCredits(availableCount: count, credits: credits, updatedAt: now)
  }

  private static func rateLimitSnapshots(
    from root: [String: JSONValue]
  ) -> [(String, [String: JSONValue])] {
    if let byID = root["rateLimitsByLimitId"]?.objectValue, !byID.isEmpty {
      return
        byID
        .compactMap { key, value in
          value.objectValue.map { (key, $0) }
        }
        .sorted { $0.0 < $1.0 }
    }

    if let snapshot = root["rateLimits"]?.objectValue {
      let limitID = snapshot["limitId"]?.stringValue ?? "codex"
      return [(limitID, snapshot)]
    }

    return []
  }

  private static func parseMetrics(
    snapshot: [String: JSONValue],
    limitID: String,
    includeLimitName: Bool
  ) -> [UsageMetric] {
    let limitName = snapshot["limitName"]?.stringValue
    return ["primary", "secondary"].compactMap { windowKey in
      guard let window = snapshot[windowKey]?.objectValue,
        let usedPercent = window["usedPercent"]?.doubleValue
      else {
        return nil
      }

      let duration = window["windowDurationMins"]?.intValue
      let baseLabel = windowLabel(for: duration, fallbackKey: windowKey)
      let label: String
      if includeLimitName, let limitName, !limitName.isEmpty {
        label = "\(condensedLimitName(limitName)) · \(baseLabel)"
      } else {
        label = baseLabel
      }

      let available = (100 - usedPercent).clamped(to: 0...100)
      let resetsAt = window["resetsAt"]?.doubleValue.map {
        Date(timeIntervalSince1970: $0)
      }

      return UsageMetric(
        id: "\(limitID).\(windowKey)",
        label: label,
        value: .availablePercent(Double(available)),
        resetsAt: resetsAt,
        resetDescription: nil,
        period: periodKind(for: duration, fallbackKey: windowKey)
      )
    }
  }

  private static func windowLabel(for durationMinutes: Int?, fallbackKey: String) -> String {
    guard let durationMinutes else {
      return fallbackKey == "primary"
        ? L10n.text("usage.shortTerm", "短期")
        : L10n.text("usage.cycle", "周期")
    }

    switch durationMinutes {
    case 300:
      return L10n.text("usage.fiveHours", "5 小时")
    case 10_080:
      return L10n.text("usage.cycle", "周期")
    case 43_200:
      return L10n.text("usage.monthly", "月度")
    default:
      if durationMinutes.isMultiple(of: 1_440) {
        return L10n.format(
          "usage.days",
          "%d 天",
          durationMinutes / 1_440
        )
      }
      if durationMinutes.isMultiple(of: 60) {
        return L10n.format(
          "usage.hours",
          "%d 小时",
          durationMinutes / 60
        )
      }
      return L10n.format("usage.minutes", "%d 分钟", durationMinutes)
    }
  }

  private static func periodKind(
    for durationMinutes: Int?,
    fallbackKey: String
  ) -> UsagePeriodKind {
    switch durationMinutes {
    case 300:
      return .fiveHour
    case 10_080:
      return .weekly
    case 43_200:
      return .monthly
    default:
      return fallbackKey == "secondary" ? .weekly : .other
    }
  }

  private static func condensedLimitName(_ name: String) -> String {
    if name.localizedCaseInsensitiveContains("spark") {
      return "Spark"
    }
    return name
  }
}

extension Comparable {
  fileprivate func clamped(to range: ClosedRange<Self>) -> Self {
    min(max(self, range.lowerBound), range.upperBound)
  }
}
