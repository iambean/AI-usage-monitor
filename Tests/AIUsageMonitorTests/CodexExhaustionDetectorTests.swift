import Foundation
import XCTest

@testable import AIUsageMonitor

final class CodexExhaustionDetectorTests: XCTestCase {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  func testOnlyExactDefaultWeeklyZeroCreatesAnEvent() {
    let defaults = makeDefaults()
    let detector = CodexExhaustionDetector(defaults: defaults)

    XCTAssertFalse(detector.observe(state(available: 0.4), now: now))
    XCTAssertTrue(detector.observe(state(available: 0), now: now))
  }

  func testSparkAndFiveHourZeroDoNotCreateAnEvent() {
    let detector = CodexExhaustionDetector(defaults: makeDefaults())

    XCTAssertFalse(detector.observe(state(available: 0, id: "codex.primary", period: .fiveHour), now: now))
    XCTAssertFalse(detector.observe(state(available: 0, id: "codex_bengalfox.secondary", period: .weekly), now: now))
  }

  func testOnlyFreshFullConnectedSnapshotsCanCreateAnEvent() {
    let detector = CodexExhaustionDetector(defaults: makeDefaults())

    var rolling = state(available: 0)
    rolling.codexUsageSnapshotSource = .rollingNotification
    XCTAssertFalse(detector.observe(rolling, now: now))

    var stale = state(available: 0)
    stale.status = .stale
    XCTAssertFalse(detector.observe(stale, now: now))

    var noScope = state(available: 0)
    noScope.accountScope = nil
    XCTAssertFalse(detector.observe(noScope, now: now))

    XCTAssertTrue(detector.observe(state(available: 0), now: now))
  }

  func testOrdinaryUsagePermissionSuppressesContradictoryZero() {
    let detector = CodexExhaustionDetector(defaults: makeDefaults())
    var state = state(available: 0)
    state.codexOrdinaryUsageAllowed = true

    XCTAssertFalse(detector.observe(state, now: now))
  }

  func testOrdinaryUsagePermissionRearmsAfterPriorExhaustion() {
    let detector = CodexExhaustionDetector(defaults: makeDefaults())
    let exhausted = state(available: 0)
    XCTAssertTrue(detector.observe(exhausted, now: now))

    var allowed = exhausted
    allowed.codexOrdinaryUsageAllowed = true
    XCTAssertFalse(detector.observe(allowed, now: now.addingTimeInterval(10)))

    var exhaustedAgain = exhausted
    exhaustedAgain.codexOrdinaryUsageAllowed = false
    XCTAssertTrue(detector.observe(exhaustedAgain, now: now.addingTimeInterval(20)))
  }

  func testStaleFullSnapshotDoesNotCreateAnEvent() {
    let detector = CodexExhaustionDetector(defaults: makeDefaults())
    var state = state(available: 0)
    state.updatedAt = now.addingTimeInterval(-301)

    XCTAssertFalse(detector.observe(state, now: now))
  }

  func testDedupPersistsAcrossInstancesAndRecoveryAllowsNextEvent() {
    let defaults = makeDefaults()
    let first = CodexExhaustionDetector(defaults: defaults)
    let exhausted = state(available: 0)
    XCTAssertTrue(first.observe(exhausted, now: now))

    let second = CodexExhaustionDetector(defaults: defaults)
    XCTAssertFalse(second.observe(exhausted, now: now.addingTimeInterval(20)))

    XCTAssertFalse(second.observe(state(available: 25), now: now.addingTimeInterval(30)))
    XCTAssertTrue(second.observe(exhausted, now: now.addingTimeInterval(40)))
  }

  func testAccountAndResetCycleAreSeparateEvents() {
    let detector = CodexExhaustionDetector(defaults: makeDefaults())
    XCTAssertTrue(detector.observe(state(available: 0, account: "a", resetOffset: 3_600), now: now))
    XCTAssertTrue(detector.observe(state(available: 0, account: "b", resetOffset: 3_600), now: now))
    XCTAssertFalse(detector.observe(state(available: 0, account: "a", resetOffset: 7_200), now: now))
    XCTAssertFalse(detector.observe(state(available: 25, account: "a", resetOffset: 7_200), now: now))
    XCTAssertTrue(detector.observe(state(available: 0, account: "a", resetOffset: 7_200), now: now))
  }

  func testPastResetDoesNotCreateAnEvent() {
    let detector = CodexExhaustionDetector(defaults: makeDefaults())
    XCTAssertFalse(detector.observe(state(available: 0, resetOffset: -1), now: now))
  }

  func testAlreadyDepletedNewCycleAfterDowntimeCanAlertWithoutPositiveSample() {
    let detector = CodexExhaustionDetector(defaults: makeDefaults())
    XCTAssertTrue(
      detector.observe(state(available: 0, resetOffset: 3_600), now: now)
    )

    let afterPreviousDeadline = now.addingTimeInterval(7_200)
    var nextCycle = state(available: 0, resetOffset: 10_800)
    nextCycle.updatedAt = afterPreviousDeadline
    XCTAssertTrue(
      detector.observe(nextCycle, now: afterPreviousDeadline)
    )
    var churned = state(available: 0, resetOffset: 14_400)
    churned.updatedAt = afterPreviousDeadline
    XCTAssertFalse(
      detector.observe(churned, now: afterPreviousDeadline)
    )
  }

  func testWeeklyPeriodIsRequiredEvenWhenWindowIDLooksLikeSecondary() {
    let detector = CodexExhaustionDetector(defaults: makeDefaults())
    XCTAssertFalse(
      detector.observe(state(available: 0, period: .monthly), now: now)
    )
  }

  private func state(
    available: Double,
    id: String = "codex.secondary",
    period: UsagePeriodKind = .weekly,
    account: String = "account-a",
    resetOffset: TimeInterval = 3_600
  ) -> ProviderUsageState {
    ProviderUsageState(
      id: .codex,
      name: "Codex",
      symbolName: "c.circle",
      status: .connected,
      summary: .availablePercent(available),
      metrics: [
        UsageMetric(
          id: id,
          label: "周期",
          value: .availablePercent(available),
          resetsAt: now.addingTimeInterval(resetOffset),
          resetDescription: nil,
          period: period
        )
      ],
      updatedAt: now,
      message: nil,
      codexUsageSnapshotSource: .full,
      codexOrdinaryUsageAllowed: false,
      accountScope: account
    )
  }

  private func makeDefaults() -> UserDefaults {
    let name = "CodexExhaustionDetectorTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    addTeardownBlock { defaults.removePersistentDomain(forName: name) }
    return defaults
  }
}
