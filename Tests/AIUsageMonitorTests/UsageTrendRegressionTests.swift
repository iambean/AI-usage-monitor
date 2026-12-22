import AppKit
import SwiftUI
import XCTest

@testable import AIUsageMonitor

final class UsageTrendRegressionTests: XCTestCase {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  func testOnlyStraightInteriorsAreOmittedFromMarksAndHoverStillUsesEverySample() {
    func sample(_ offset: Double, _ value: Double) -> UsageHistoryPoint {
      UsageHistoryPoint(providerID: .codex, metricID: "codex.primary", metricLabel: "Quota",
        recordedAt: now.addingTimeInterval(offset), value: value, scale: .percent, unit: "%")
    }
    let samples = [sample(0, 100), sample(10, 90), sample(30, 70), sample(50, 70),
      sample(70, 70), sample(80, 100), sample(8000, 100)]
    let chart = UsageTrendChartData(points: samples)
    XCTAssertEqual(chart.points, samples)
    XCTAssertEqual(chart.linePoints, [0, 2, 4, 5, 6].map { samples[$0] })
    XCTAssertEqual(chart.values(at: samples[1].recordedAt), [samples[1]])
    XCTAssertEqual(chart.segments.count, 2)
    XCTAssertTrue(chart.isIsolated(samples[6]))
  }

  func testAddingAccountMetadataDoesNotHideLegacyQuotaHistory() {
    let history = (0..<100).map { point($0) } + [point(100, scope: "current")]
    let query = UsageTrendQuery(
      history: history, providerID: .codex, duration: 30 * 86_400,
      currentAccountScope: "current", now: now)
    let chart = query.chartData()
    XCTAssertEqual(
      chart.points.count, 101,
      "Default chart must still include untagged historical samples after upgrading")
    XCTAssertEqual(chart.points.filter { $0.accountScope == nil }.count, 100)
  }

  func testRangeRebuildHasBoundedCostWithHistory() {
    let history = (0..<1_000).map { point($0) } + [point(1_000, scope: "current")]
    let started = Date()
    let query = UsageTrendQuery(
      history: history, providerID: .codex, duration: 30 * 86_400,
      currentAccountScope: "current", now: now)
    _ = query.chartData()
    let elapsed = Date().timeIntervalSince(started)
    print("Trend query: \(history.count) samples, \(elapsed) seconds")
    XCTAssertLessThan(
      elapsed, 0.5, "Switching a time range must not regroup the entire history for every sample")
  }

  func testAllWindowsOverviewRetainsLegacyAndKnownSourcesWithoutRewritingThem() {
    let first = point(999)
    let other = UsageHistoryPoint(
      providerID: .codex, metricID: "codex.primary", metricLabel: "Default",
      recordedAt: first.recordedAt, value: 98, scale: .percent, unit: "%")
    let history = [first, other, point(1_000, scope: "current")]
    let query = UsageTrendQuery(
      history: history, providerID: .codex, duration: 86_400,
      currentAccountScope: "current", now: now)
    let snapshot = query.projection()
    XCTAssertEqual(snapshot.selectedWindowID, UsageTrendWindowOption.all)
    XCTAssertEqual(snapshot.chartData.points.count, 3)
    XCTAssertEqual(snapshot.chartData.windowLatestPoints.count, 2)
    XCTAssertTrue(snapshot.includesLegacy)
    XCTAssertEqual(snapshot.chartData.points.filter { $0.accountScope == nil }.count, 2)
    XCTAssertEqual(query.projection(selectedAccountID: "current").chartData.points.count, 1)
    XCTAssertEqual(
      query.projection(selectedAccountID: UsageTrendAccountOption.legacy).chartData.points.count, 2)
  }

  func testWindowChoicesStayStableAcrossRangesWithAnEmptySelectedWindow() {
    let old = UsageHistoryPoint(
      providerID: .codex, metricID: "old", metricLabel: "Old",
      recordedAt: now.addingTimeInterval(-3 * 86_400), value: 50, scale: .percent, unit: "%")
    let history = [old, point(1_000, scope: "current")]
    let day = UsageTrendQuery(
      history: history, providerID: .codex, duration: 86_400,
      currentAccountScope: "current", now: now)
    let month = UsageTrendQuery(
      history: history, providerID: .codex, duration: 30 * 86_400,
      currentAccountScope: "current", now: now)
    let selected = UsageTrendQuery.windowID(old)
    XCTAssertEqual(day.windows, month.windows)
    XCTAssertEqual(day.projection(selectedWindowID: selected).selectedWindowID, selected)
    XCTAssertTrue(day.projection(selectedWindowID: selected).chartData.points.isEmpty)
    XCTAssertEqual(month.projection(selectedWindowID: selected).chartData.points.count, 1)
  }

  @MainActor
  func testUsageDestinationsSelectExactMetricAndCreditBalanceInTheSameView() async throws {
    _ = NSApplication.shared
    let reference = Date().addingTimeInterval(-30)
    let weekly = UsageMetric(id: "codex.secondary", label: "周期", value: .availablePercent(80),
      resetsAt: nil, resetDescription: nil, period: .weekly)
    let kimi = UsageMetric(id: "kimi.5h", label: "5 小时", value: .availablePercent(60),
      resetsAt: nil, resetDescription: nil, period: .fiveHour)
    let unsampled = UsageMetric(id: "kimi.weekly", label: "周期", value: .availablePercent(90),
      resetsAt: nil, resetDescription: nil, period: .weekly)
    let history = [
      UsageHistoryPoint(providerID: .codex, metricID: weekly.id, metricLabel: weekly.label,
        recordedAt: reference, value: 80, scale: .percent, unit: "%"),
      UsageHistoryPoint(providerID: .kimi, metricID: kimi.id, metricLabel: kimi.label,
        recordedAt: reference, value: 60, scale: .percent, unit: "%"),
      credit(300, at: reference),
    ]
    let model = AppModel(previewStates: [.loading(.codex), .loading(.kimi)], previewHistory: history)
    let navigation = UsageTrendNavigation()
    navigation.destination = .metric(providerID: .codex, metric: weekly)
    var projection = UsageTrendProjection.empty
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 740, height: 650),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(
      rootView: UsageTrendView(navigation: navigation, onProjectionChange: { projection = $0 })
        .environmentObject(model))
    window.orderFront(nil)
    defer { window.close() }
    try await Task.sleep(nanoseconds: 120_000_000)
    XCTAssertEqual(projection.selectedWindowID, "codex|codex.secondary|percent|%")
    XCTAssertEqual(projection.chartData.points.map(\.value), [80])

    navigation.destination = .creditBalance
    try await Task.sleep(nanoseconds: 80_000_000)
    XCTAssertEqual(projection.chartData.points.map(\.metricID), [UsageHistoryStore.codexCreditBalanceMetricID])
    XCTAssertEqual(projection.chartData.points.map(\.value), [300])

    navigation.destination = .metric(providerID: .kimi, metric: kimi)
    try await Task.sleep(nanoseconds: 80_000_000)
    XCTAssertEqual(projection.selectedWindowID, "kimi|kimi.5h|percent|%")
    XCTAssertEqual(projection.chartData.points.map(\.value), [60])

    navigation.destination = .metric(providerID: .kimi, metric: unsampled)
    try await Task.sleep(nanoseconds: 80_000_000)
    XCTAssertEqual(projection.selectedWindowID, "kimi|kimi.weekly|percent|%")
    XCTAssertTrue(projection.chartData.points.isEmpty)
  }

  @MainActor
  func testNativeTimeRangeSwitchingWithFullHistory() async throws {
    let history = try fullHistory()
    let codexPoints = history.filter { $0.providerID == .codex }
    let scope = codexPoints.last { $0.accountScope != nil }?.accountScope
    let latest = Dictionary(grouping: codexPoints, by: \.metricID).values.compactMap { points in
      points.max { $0.recordedAt < $1.recordedAt }
    }
    let state = ProviderUsageState(
      id: .codex, name: "Codex", symbolName: "c.circle.fill",
      status: .connected, summary: .availablePercent(98),
      metrics: latest.map {
        UsageMetric(
          id: $0.metricID, label: $0.metricLabel, value: .availablePercent($0.value),
          resetsAt: nil, resetDescription: nil)
      }, updatedAt: .now, message: nil, accountScope: scope)
    let lastBalanceSample = Date().addingTimeInterval(-10)
    let creditHistory = (0..<4).map {
      credit(Double(180 - $0 * 20), at: lastBalanceSample.addingTimeInterval(Double($0 - 3) * 1200),
        scope: scope ?? "preview")
    }
    let model = AppModel(previewStates: [state], previewHistory: history + creditHistory)
    var projection = UsageTrendProjection.empty
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 740, height: 650),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .aqua)
    let host = NSHostingView(
      rootView: UsageTrendView(onProjectionChange: { projection = $0 })
        .environmentObject(model).background(Color(nsColor: .windowBackgroundColor)))
    window.contentView = host
    window.orderFront(nil)
    defer { window.close() }
    try await Task.sleep(nanoseconds: 150_000_000)
    host.layoutSubtreeIfNeeded()
    let controls = segmentControls(in: host)
    let dayLabel = L10n.text("trends.range.24h", "24 小时")
    let control = try XCTUnwrap(controls.first {
      $0.segmentCount == 3 && $0.label(forSegment: 0) == dayLabel
    })
    let durations: [TimeInterval] = [86_400, 7 * 86_400, 30 * 86_400]
    #if arch(x86_64)
    // Intel is a fallback build host, while the shipped app runs on Apple Silicon.
    let rangeSwitchBudget: TimeInterval = 2
    #else
    let rangeSwitchBudget: TimeInterval = 1
    #endif
    var worst: TimeInterval = 0
    for index in [0, 1, 2, 0, 1, 2] {
      let started = Date()
      control.selectedSegment = index
      XCTAssertTrue(control.sendAction(control.action, to: control.target))
      try await Task.sleep(nanoseconds: 50_000_000)
      host.layoutSubtreeIfNeeded()
      window.displayIfNeeded()
      let completed = Date()
      let elapsed = completed.timeIntervalSince(started)
      worst = max(worst, elapsed)
      let beforeCount = codexPoints.filter {
        $0.recordedAt >= started.addingTimeInterval(-durations[index])
      }.count
      let afterCount = codexPoints.filter {
        $0.recordedAt >= completed.addingTimeInterval(-durations[index])
      }.count
      XCTAssertGreaterThanOrEqual(projection.chartData.points.count, afterCount)
      XCTAssertLessThanOrEqual(projection.chartData.points.count, beforeCount)
      XCTAssertGreaterThan(
        projection.chartData.points.count, 3, "A range change must not hide legacy history")
      XCTAssertLessThan(
        elapsed, rangeSwitchBudget, "Native range switching must remain responsive with full history")
      print(
        "Native range \(index): \(projection.chartData.points.count) samples, \(elapsed) seconds")
    }
    print("Native worst: \(worst) seconds; source history: \(history.count) records")
    if let path = ProcessInfo.processInfo.environment["AI_USAGE_QA_OUTPUT"] {
      let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
      try png.write(to: URL(fileURLWithPath: path).appendingPathComponent("repaired-trend-30d.png"))
    }
    let remaining = projection.chartData.windowLatestPoints
    let remainingLabel = L10n.text("trends.codex.remaining", "剩余额度")
    let mode = try XCTUnwrap(controls.first {
      $0.segmentCount == 3 && $0.label(forSegment: 0) == remainingLabel
    })
    XCTAssertEqual(mode.label(forSegment: 2), "Credit")
    mode.selectedSegment = 1
    XCTAssertTrue(mode.sendAction(mode.action, to: mode.target))
    try await Task.sleep(nanoseconds: 80_000_000)
    XCTAssertEqual(
      projection.chartData.windowLatestPoints.map(\.value), remaining.map { 100 - $0.value })

    mode.selectedSegment = 2
    XCTAssertTrue(mode.sendAction(mode.action, to: mode.target))
    try await Task.sleep(nanoseconds: 80_000_000)
    XCTAssertEqual(projection.chartData.points.map(\.value), [0, 20, 40, 60])
    XCTAssertEqual(projection.forecasts.first?.estimatedAt, lastBalanceSample.addingTimeInterval(7200))

    XCTAssertEqual(control.selectedSegment, 2)
    XCTAssertEqual(projection.chartData.segments.count, 1)
  }

  func testUsedChartConvertsHistoryAndEstimatesEachWindowFromTheOriginalRemainingQuota() {
    let times = [now.addingTimeInterval(-3600), now.addingTimeInterval(-2400),
      now.addingTimeInterval(-1200), now]
    let history = times.enumerated().flatMap { index, time in
      [
        hoverPoint("5 hours", 70 - Double(index) * 10, at: time, scope: "current"),
        hoverPoint("Weekly", 90 - Double(index) * 5, at: time, scope: "current"),
      ]
    } + [hoverPoint("5 hours", 0, at: now, scope: "other"), credit(100, at: now)]
    let query = UsageTrendQuery(
      history: history, providerID: .codex, duration: 86_400, currentAccountScope: "current",
      now: now, codexMode: .used)
    let result = query.projection(selectedAccountID: "current")
    XCTAssertEqual(result.chartData.points.filter { $0.metricID == "5 hours" }.map(\.value),
      [30, 40, 50, 60])
    let forecasts = query.projection().forecasts
    XCTAssertEqual(forecasts.map(\.point.accountScope), ["current", "current"])
    XCTAssertEqual(forecasts.map(\.estimatedAt),
      [now.addingTimeInterval(4800), now.addingTimeInterval(18_000)])
    XCTAssertEqual(result.windows.map(\.scale), [.percent, .percent, .percent])
  }

  func testCreditTrendStartsAtFirstSampleAndDoesNotCountTopUpsOrGapsAsSpend() {
    let history = [
      credit(150, at: now.addingTimeInterval(-8_400)),
      credit(140, at: now.addingTimeInterval(-7_800)),
      credit(100, at: now.addingTimeInterval(-1_800)),
      credit(130, at: now.addingTimeInterval(-1_200)),
      credit(123, at: now),
      credit(22_000, at: now.addingTimeInterval(-1800), scope: "other"),
      credit(5, at: now, scope: "other"),
    ]
    let query = UsageTrendQuery(
      history: history, providerID: .codex, duration: 86_400, currentAccountScope: "current",
      now: now, codexMode: .creditConsumption)
    let projection = query.projection()
    XCTAssertEqual(projection.selectedAccountID, "current")
    XCTAssertEqual(projection.chartData.points.map(\.value), [0, 10, 10, 10, 17])
    XCTAssertEqual(projection.chartData.segments.count, 2)
    XCTAssertTrue(projection.forecasts.isEmpty)
    XCTAssertEqual(query.projection(selectedAccountID: "other").chartData.points.map(\.value), [0, 21_995])
    let daily = UsageTrendQuery(
      history: history, providerID: .codex, duration: 1900, currentAccountScope: "current",
      now: now, codexMode: .creditConsumption)
    XCTAssertEqual(daily.chartData().points.map(\.value), [0, 0, 7])
  }

  func testCreditExhaustionUsesTheRecentBalanceAndNeedsMultipleSamples() {
    let balances = (0..<4).map {
      credit(Double(180 - $0 * 20), at: now.addingTimeInterval(Double($0 - 3) * 1200))
    }
    func query(
      _ points: [UsageHistoryPoint], mode: CodexTrendMode = .creditConsumption
    ) -> UsageTrendProjection {
      UsageTrendQuery(
        history: points, providerID: .codex, duration: 86_400, currentAccountScope: "current",
        now: now, codexMode: mode).projection()
    }
    XCTAssertTrue(query([balances[0]]).chartData.points.isEmpty)
    XCTAssertEqual(query([balances[0]], mode: .creditRemaining).chartData.points.map(\.value), [180])
    XCTAssertTrue(query(Array(balances.suffix(3))).forecasts.isEmpty)
    XCTAssertEqual(query(balances).forecasts.first?.estimatedAt, now.addingTimeInterval(7200))
    let remaining = query(balances + [hoverPoint("Weekly", 85, at: now), credit(999, at: now, scope: "other")],
      mode: .creditRemaining)
    XCTAssertEqual(remaining.chartData.points.map(\.value), balances.map(\.value))
    XCTAssertEqual(remaining.forecasts, query(balances).forecasts)
  }

  func testCreditAccountCombinesPlansWithoutTreatingTransitionsAsSpend() {
    let plus = CodexPlanObservation(accountKey: "same-account", tier: "plus")
    let pro = CodexPlanObservation(accountKey: "same-account", tier: "prolite")
    func sample(_ balance: Double, _ offset: Double, _ scope: String, _ plan: CodexPlanObservation?)
      -> UsageHistoryPoint
    {
      credit(balance, at: now.addingTimeInterval(offset), scope: scope, plan: plan)
    }
    let history = [
      sample(500, -6000, "plus-scope", nil), sample(490, -5400, "plus-scope", plus),
      sample(340, -4800, "pro-scope", pro),
      sample(160, -3600, "plus-scope", plus), sample(140, -2400, "plus-scope", plus),
      sample(120, -1200, "plus-scope", plus), sample(100, 0, "plus-scope", plus),
      sample(700, -2400, "other-scope", CodexPlanObservation(accountKey: "other-account", tier: "plus")),
    ]
    func query(_ mode: CodexTrendMode) -> UsageTrendProjection {
      UsageTrendQuery(history: history, providerID: .codex, duration: 86_400,
        currentAccountScope: "plus-scope", now: now, codexMode: mode).projection()
    }
    let remaining = query(.creditRemaining)
    XCTAssertEqual(remaining.accounts.map(\.id), ["same-account", "other-account"])
    XCTAssertEqual(remaining.currentAccountID, "same-account")
    XCTAssertEqual(remaining.selectedAccountID, "same-account")
    XCTAssertEqual(remaining.chartData.points.map(\.value), [500, 490, 340, 160, 140, 120, 100])
    XCTAssertEqual(remaining.chartData.segments.map(\.count), [2, 1, 4])
    let consumed = query(.creditConsumption)
    XCTAssertEqual(consumed.chartData.points.map(\.value), [0, 10, 10, 10, 30, 50, 70])
    XCTAssertEqual(consumed.chartData.segments.map(\.count), [2, 1, 4])
    XCTAssertEqual(consumed.forecasts.first?.estimatedAt, now.addingTimeInterval(6000))
    XCTAssertEqual(consumed.forecasts, remaining.forecasts)
  }

  func testCurrentCreditAccountUsesPriorPlanHistoryBeforeTheFirstNewPlanSample() {
    let previous = credit(480, at: now, scope: "old-scope",
      plan: CodexPlanObservation(accountKey: "same-account", tier: "plus"))
    let projection = UsageTrendQuery(
      history: [previous], providerID: .codex, duration: 86_400, currentAccountScope: "new-scope",
      now: now, codexMode: .creditRemaining, currentCodexAccountKey: "same-account").projection()
    XCTAssertEqual(projection.accounts.map(\.id), ["same-account"])
    XCTAssertEqual(projection.selectedAccountID, projection.currentAccountID)
    XCTAssertEqual(projection.chartData.points.map(\.value), [480])
  }

  private func credit(
    _ balance: Double, at time: Date, scope: String = "current", plan: CodexPlanObservation? = nil
  ) -> UsageHistoryPoint {
    UsageHistoryPoint(
      providerID: .codex, metricID: UsageHistoryStore.codexCreditBalanceMetricID,
      metricLabel: "Credit 余额", recordedAt: time, value: balance, scale: .quantity, unit: "credits",
      accountScope: scope, codexPlan: plan)
  }

  @MainActor
  private func segmentControls(in view: NSView) -> [NSSegmentedControl] {
    (view as? NSSegmentedControl).map { [$0] } ?? view.subviews.flatMap { segmentControls(in: $0) }
  }

  private func fullHistory() throws -> [UsageHistoryPoint] {
    if let path = ProcessInfo.processInfo.environment["AI_USAGE_HISTORY_FIXTURE"] {
      return try JSONDecoder().decode(
        [UsageHistoryPoint].self, from: Data(contentsOf: URL(fileURLWithPath: path)))
    }
    let reference = Date().addingTimeInterval(-10)
    return (0..<9_000).map { index in
      let metricIDs = ["codex.primary", "codex_bengalfox.primary", "codex_bengalfox.secondary"]
      return UsageHistoryPoint(
        providerID: .codex, metricID: metricIDs[index % 3],
        metricLabel: ["Default", "Spark · 5小时", "Spark · 周"][index % 3],
        recordedAt: reference.addingTimeInterval(Double(index - 8_999) * 240),
        value: Double(100 - index % 90), scale: .percent, unit: "%",
        accountScope: index >= 8_997 ? "current" : nil)
    }
  }

  func testHoverShowsOneLatestValuePerWindowAcrossUpgrade() {
    let oldTime = now.addingTimeInterval(-1_800)
    let old = [
      hoverPoint("default", 98, at: oldTime), hoverPoint("spark5h", 91, at: oldTime),
      hoverPoint("sparkWeek", 56, at: oldTime),
    ]
    let new = [
      hoverPoint("default", 97, at: now, scope: "current"),
      hoverPoint("spark5h", 91, at: now, scope: "current"),
      hoverPoint("sparkWeek", 56, at: now, scope: "current"),
    ]
    let chart = UsageTrendChartData(points: old + new)
    let values = chart.values(at: now)
    XCTAssertEqual(
      values.count, 3, "Tooltip must not show both legacy and tagged values for the same window")
    XCTAssertEqual(values.first { $0.metricID == "default" }?.value, 97)
    XCTAssertEqual(Set(values.map(UsageTrendQuery.windowID)).count, values.count)
    XCTAssertEqual(
      chart.points.count, 6, "Deduplicating the tooltip must not delete historical samples")
  }

  func testHoverBeforeUpgradeKeepsTheHistoricalValue() {
    let old = hoverPoint("default", 98, at: now.addingTimeInterval(-1_800))
    let new = hoverPoint("default", 97, at: now, scope: "current")
    XCTAssertEqual(
      UsageTrendChartData(points: [old, new]).values(at: now.addingTimeInterval(-60)), [old])
  }

  func testHoverEqualTimestampsPreferTaggedSample() {
    let old = hoverPoint("default", 98, at: now)
    let new = hoverPoint("default", 97, at: now, scope: "current")
    for points in [[old, new], [new, old]] {
      XCTAssertEqual(UsageTrendChartData(points: points).values(at: now), [new])
    }
  }

  private func hoverPoint(_ metricID: String, _ value: Double, at date: Date, scope: String? = nil)
    -> UsageHistoryPoint
  {
    UsageHistoryPoint(
      providerID: .codex, metricID: metricID, metricLabel: metricID,
      recordedAt: date, value: value, scale: .percent, unit: "%", accountScope: scope)
  }

  private func point(_ index: Int, scope: String? = nil) -> UsageHistoryPoint {
    UsageHistoryPoint(
      providerID: .codex, metricID: "codex_bengalfox.primary", metricLabel: "Spark · 5小时",
      recordedAt: now.addingTimeInterval(Double(index - 1_000) * 60),
      value: Double(100 - index % 100),
      scale: .percent, unit: "%", accountScope: scope)
  }
}
