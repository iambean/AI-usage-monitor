import Foundation

/// Store the evidence on the event, including while waiting for a public post.
/// A separate announcement may arrive after a restart or before the account refreshes.
struct CodexResetChange: Codable, Equatable, Sendable {
  let metricID: String
  let period: UsagePeriodKind
  let before: Int
  let after: Int
  let previousReset: Date
  var nextReset: Date?
  let availableCredits: Int?

  init?(
    previous: ProviderUsageState, current: ProviderUsageState,
    old: UsageMetric, metric: UsageMetric
  ) {
    guard current.id == .codex, current.accountScope != nil,
      current.codexUsageSnapshotSource == .full, previous.codexUsageSnapshotSource == .full,
      metric.id == "codex.primary" || metric.id == "codex.secondary",
      let period = metric.period, period == .weekly || period == .fiveHour, old.period == period,
      metric.value.kind == .availablePercent, old.value.value < metric.value.value,
      let date = current.updatedAt, let start = previous.updatedAt, date > start,
      date.timeIntervalSince(start) <= UsageHistoryInsights.maximumContinuousGap,
      let deadline = old.resetsAt, deadline > date,
      metric.value.value == 100
        || (metric.value.value >= 95 && (metric.resetsAt ?? deadline) > deadline),
      previous.resetCredits?.availableCount == current.resetCredits?.availableCount
    else { return nil }
    metricID = metric.id
    self.period = period
    before = Int(old.value.value.rounded())
    after = Int(metric.value.value.rounded())
    previousReset = deadline
    nextReset = metric.resetsAt
    availableCredits = current.resetCredits?.availableCount
  }

  var title: String {
    period == .weekly
      ? L10n.format("monitor.weeklyChange", "周额度 %d%% → %d%%", before, after)
      : L10n.format("monitor.fiveHourChange", "5 小时额度 %d%% → %d%%", before, after)
  }

  var advancedEarly: Bool {
    guard let nextReset else { return false }
    return nextReset.timeIntervalSince(previousReset) > 60
  }
}

enum CodexResetRecognition {
  static let announcementWindow: TimeInterval = 90 * 60
  static let reboundWindow: TimeInterval = 30 * 60

  /// Only compare complete account reads. A rolling notification can repeat a stale
  /// window or carry a credit count inherited from the previous snapshot.
  static func record(
    previous: ProviderUsageState?, current: ProviderUsageState,
    events: inout [UsageHistoryEvent], posts: [CodexResetAnnouncement]
  ) {
    guard current.id == .codex, current.status == .connected,
      current.codexUsageSnapshotSource == .full, let date = current.updatedAt,
      let scope = current.accountScope
    else { return }

    var baseline = previous
    if let prior = previous?.updatedAt {
      guard date > prior else { return }
      if previous?.status == .stale,
        date.timeIntervalSince(prior) <= UsageHistoryInsights.maximumContinuousGap
      {
        baseline?.status = .connected
      }
      // A completed manual request can reach the main actor before its refreshed snapshot.
      if events.contains(where: {
        $0.providerID == .codex && $0.accountScope == scope && $0.kind == .manualReset
          && $0.date >= prior
      }) {
        return
      }
    }
    // The service may supply the new deadline only when usage resumes.
    for index in events.indices.reversed() {
      let event = events[index]
      guard event.providerID == .codex, event.accountScope == scope else { continue }
      if event.kind == .manualReset || event.kind == .planChange { break }
      guard let change = event.codexResetChanges?.first, event.codexAnnouncementID == nil,
        !change.advancedEarly, date >= event.date,
        date.timeIntervalSince(event.date) <= announcementWindow,
        date < change.previousReset,
        current.resetCredits?.availableCount == change.availableCredits,
        let metric = current.metrics.first(where: {
          $0.id == change.metricID && $0.period == change.period
        }),
        let next = metric.resetsAt, next.timeIntervalSince(change.previousReset) > 60,
        metric.value.value > Double(change.before)
      else { continue }
      events[index].codexResetChanges?[0].nextReset = next
    }

    for event in UsageHistoryInsights.events(previous: baseline, current: current) {
      if let change = event.codexResetChanges?.first {
        let last = events.last { existing in
          existing.providerID == .codex && existing.accountScope == scope
            && (existing.kind == .manualReset || existing.kind == .planChange
              || existing.matches([change.metricID]))
        }
        if let last, date >= last.date, date.timeIntervalSince(last.date) <= reboundWindow,
          let earlier = last.codexResetChanges?.first(where: { $0.metricID == change.metricID }),
          earlier.period == change.period, earlier.before == change.before,
          earlier.after == change.after,
          earlier.availableCredits == change.availableCredits,
          abs(earlier.previousReset.timeIntervalSince(change.previousReset)) <= 60
            || (!change.advancedEarly && earlier.nextReset == change.previousReset)
        {
          continue
        }
      }
      events.append(event)
    }
    reconcile(events: &events, posts: posts)
  }

  static func reconcile(events: inout [UsageHistoryEvent], posts: [CodexResetAnnouncement]) {
    guard !posts.isEmpty else { return }
    let completions = posts.filter { $0.kind == .reset }
    var duplicates = IndexSet()
    var firstByScope: [String: Int] = [:]
    for index in events.indices {
      let event = events[index]
      guard event.providerID == .codex, let scope = event.accountScope else { continue }
      if event.kind == .manualReset || event.kind == .planChange {
        firstByScope[scope] = nil
        continue
      }
      guard let changes = event.codexResetChanges, !changes.isEmpty else { continue }
      if let id = event.codexAnnouncementID,
        posts.contains(where: { $0.id == id && $0.kind == .disputed })
      {
        events[index].kind = .increase
        events[index].codexAnnouncementID = nil
        continue
      }
      if event.codexAnnouncementID == nil {
        guard changes.allSatisfy({ $0.advancedEarly && $0.availableCredits != nil }),
          let nearest = completions.min(by: {
            abs($0.date.timeIntervalSince(event.date)) < abs($1.date.timeIntervalSince(event.date))
          }), abs(nearest.date.timeIntervalSince(event.date)) <= announcementWindow
        else { continue }
        events[index].kind = .automaticReset
        events[index].codexAnnouncementID = nearest.id
      }
      // A single announcement can refresh the weekly and five-hour limits together.
      if let first = firstByScope[scope],
        events[first].codexAnnouncementID == events[index].codexAnnouncementID,
        abs(event.date.timeIntervalSince(events[first].date)) <= reboundWindow
      {
        for change in changes
        where events[first].codexResetChanges?.contains(
          where: { $0.metricID == change.metricID }) == false
        {
          events[first].codexResetChanges?.append(change)
        }
        duplicates.insert(index)
      } else {
        firstByScope[scope] = index
      }
    }
    for i in duplicates.reversed() { events.remove(at: i) }
  }
}
