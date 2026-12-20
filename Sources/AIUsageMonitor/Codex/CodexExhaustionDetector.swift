import Foundation

/// Latches a real exhaustion of the default weekly Codex allowance.
///
/// Only fresh, full snapshots may create an event. Rolling notifications,
/// stale cache data, and an explicit backend permission to continue ordinary
/// usage are intentionally ignored.
final class CodexExhaustionDetector {
  private struct LedgerEntry: Codable {
    let detectedAt: Date
    let resetDeadline: Date?
  }

  private static let storageKey = "codex-exhaustion-ledger-v1"
  private let defaults: UserDefaults
  private var delivered: [String: LedgerEntry]

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    let data = defaults.data(forKey: Self.storageKey) ?? Data()
    self.delivered = (try? JSONDecoder().decode([String: LedgerEntry].self, from: data)) ?? [:]
  }

  @discardableResult
  func observe(_ state: ProviderUsageState, now: Date = .now) -> Bool {
    prune(now: now)

    guard state.id == .codex,
      state.status == .connected,
      state.codexUsageSnapshotSource == .full,
      let accountScope = state.accountScope,
      let updatedAt = state.updatedAt,
      now.timeIntervalSince(updatedAt) >= 0,
      now.timeIntervalSince(updatedAt) <= 5 * 60
    else {
      return false
    }

    var recovered = false
    for metric in state.metrics where Self.isDefaultWeekly(metric) {
      let key = Self.deliveryKey(accountScope: accountScope, windowID: metric.id)

      if metric.value.value > 0 || state.codexOrdinaryUsageAllowed == true {
        if delivered.removeValue(forKey: key) != nil { recovered = true }
        continue
      }

      guard metric.value.kind == .availablePercent,
        metric.value.value == 0,
        metric.resetsAt.map({ $0 > now }) ?? true,
        isNewCycle(
          since: delivered[key], now: now
        )
      else { continue }

      delivered[key] = LedgerEntry(detectedAt: now, resetDeadline: metric.resetsAt)
      persist()
      return true
    }

    if recovered { persist() }
    return false
  }

  private func prune(now: Date) {
    delivered = delivered.filter { now.timeIntervalSince($0.value.detectedAt) < 90 * 86_400 }
  }

  private func isNewCycle(
    since entry: LedgerEntry?,
    now: Date
  ) -> Bool {
    guard let entry else { return true }
    guard let previousDeadline = entry.resetDeadline else { return false }
    return now >= previousDeadline
  }

  private func persist() {
    guard let data = try? JSONEncoder().encode(delivered) else { return }
    defaults.set(data, forKey: Self.storageKey)
  }

  static func isDefaultWeekly(_ metric: UsageMetric) -> Bool {
    let id = metric.id.lowercased()
    return id.hasPrefix("codex.") && metric.period == .weekly && metric.value.kind == .availablePercent
  }

  private static func deliveryKey(accountScope: String, windowID: String) -> String {
    "codex|\(accountScope)|exhausted|\(windowID)"
  }
}
