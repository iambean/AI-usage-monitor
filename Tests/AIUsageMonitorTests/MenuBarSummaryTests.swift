import XCTest

@testable import AIUsageMonitor

final class MenuBarSummaryTests: XCTestCase {
  func testWeeklyOnlyPrimaryShowsWholeCreditsAndPreservesTheExhaustedWindow() throws {
    let state = try CodexUsageParser.parse(result: .object([
      "ordinaryUsageAllowed": .bool(false),
      "rateLimits": .object([
        "primary": .object(["windowDurationMins": .number(10_080), "usedPercent": .number(100)]),
        "credits": .object(["balance": .string("31643.50")]),
      ]),
    ]))
    let summary = MenuBarSummary(for: state)
    XCTAssertEqual(summary.text, "31,644")
    XCTAssertEqual(summary.metric?.period, .weekly)
    XCTAssertEqual(summary.metric?.value, .availablePercent(0))
    XCTAssertTrue(summary.toolTip.contains("Credit"))
    XCTAssertTrue(summary.toolTip.contains("31,644"))
    XCTAssertEqual(state.defaultSummary, .availablePercent(0))
    XCTAssertEqual(MenuBarSummary.displayText(for: [state]), summary.text)
  }

  func testEitherDefaultLimitOverridesTheOtherUntilRecovery() throws {
    let pinned = "codex.secondary"
    var state = try codex(hour: 0, week: 64)
    let short = MenuBarSummary(for: state, selectedMetricID: pinned)
    XCTAssertEqual(short.text, "31,644")
    XCTAssertEqual(short.metric?.period, .fiveHour)

    state = try codex(hour: 42, week: 0)
    let weekly = MenuBarSummary(for: state)
    XCTAssertEqual(weekly.text, "31,644")
    XCTAssertEqual(weekly.metric?.period, .weekly)
    XCTAssertNotEqual(weekly.caption, short.caption)

    state = try codex(hour: 0, week: 0)
    XCTAssertEqual(MenuBarSummary(for: state).text, "31,644")
    state = try codex(hour: 100, week: 37)
    XCTAssertEqual(MenuBarSummary(for: state, selectedMetricID: pinned).text, "37%")
    XCTAssertEqual(MenuBarSummary(for: state).text, "100%")
  }

  func testBalanceUpdatesStayUnabridgedAndNeverInventZero() throws {
    var state = try codex(hour: 0, week: 52)
    for (raw, expected) in [
      ("31627.12", "31,627"), ("1234567.89", "1,234,568"), ("0", "0"),
    ] {
      state = try XCTUnwrap(CodexUsageParser.parseNotification(
        params: .object(["rateLimits": .object(["credits": .object(["balance": .string(raw)])])]),
        merging: state))
      XCTAssertEqual(MenuBarSummary(for: state).text, expected)
      XCTAssertEqual(CodexCreditBalanceView.amountText(try XCTUnwrap(state.codexCredits)), expected)
    }
    for snapshot: JSONValue in [
      .null, .object(["balance": .string("bad")]), .object(["hasCredits": .bool(true)]),
      .object(["hasCredits": .bool(false)]), .object(["unlimited": .bool(true)]),
    ] {
      state.codexCredits = CodexCreditBalance(snapshot: snapshot)
      XCTAssertEqual(MenuBarSummary(for: state).text, "0%")
      XCTAssertNil(MenuBarSummary(for: state).creditText)
    }
  }

  func testNoOverrideForPositiveExpiredStaleOrExplicitlyAllowedUsage() throws {
    let positive = try codex(hour: 0.01, week: 90)
    XCTAssertNil(MenuBarSummary(for: positive).creditText)
    var state = try codex(hour: 48, week: 0)
    state.codexOrdinaryUsageAllowed = true
    XCTAssertEqual(MenuBarSummary(for: state).text, "48%")
    state.codexOrdinaryUsageAllowed = false
    state.status = .stale
    XCTAssertEqual(MenuBarSummary(for: state).text, "48%")
    state.status = .connected
    state.metrics[1] = UsageMetric(
      id: "codex.secondary", label: "Week", value: .availablePercent(0),
      resetsAt: .distantPast, resetDescription: nil, period: .weekly)
    XCTAssertEqual(MenuBarSummary(for: state).text, "48%")
    state.status = .error
    XCTAssertEqual(MenuBarSummary(for: state).text, "—")
  }

  func testSparkOtherPeriodsAndMissingSelectionsStayIndependent() throws {
    var state = try codex(hour: 51, week: 64)
    let spark = UsageMetric(
      id: "codex_bengalfox.primary", label: "Spark", value: .availablePercent(0),
      resetsAt: nil, resetDescription: nil, period: .fiveHour)
    state.metrics.append(spark)
    state.metrics.append(UsageMetric(
      id: "codex.month", label: "Month", value: .availablePercent(0),
      resetsAt: nil, resetDescription: nil, period: .monthly))
    XCTAssertEqual(MenuBarSummary(for: state).text, "51%")
    state = try codex(hour: 51, week: 0)
    state.metrics.append(spark)
    XCTAssertEqual(MenuBarSummary(for: state, selectedMetricID: spark.id).text, "0%")
    XCTAssertEqual(MenuBarSummary(for: state, selectedMetricID: "missing").text, "—")
  }

  private func codex(hour: Double, week: Double) throws -> ProviderUsageState {
    try CodexUsageParser.parse(result: .object([
      "rateLimits": .object([
        "primary": .object(["windowDurationMins": .number(300), "usedPercent": .number(100 - hour)]),
        "secondary": .object(["windowDurationMins": .number(10_080), "usedPercent": .number(100 - week)]),
        "credits": .object(["balance": .string("31644.1")]),
      ]),
    ]))
  }

  func testCodexMenuBarUsesOnlyDefaultLimitAndNeverSpark() {
    let state = ProviderUsageState(
      id: .codex,
      name: "Codex",
      symbolName: "c.circle.fill",
      status: .connected,
      summary: .availablePercent(100),
      metrics: [
        UsageMetric(
          id: "codex_bengalfox.primary",
          label: "Spark · 5 hours",
          value: .availablePercent(100),
          resetsAt: nil,
          resetDescription: nil,
          period: .fiveHour
        ),
        UsageMetric(
          id: "codex.secondary",
          label: "Cycle",
          value: .availablePercent(5),
          resetsAt: nil,
          resetDescription: nil,
          period: .weekly
        ),
      ],
      updatedAt: nil,
      message: nil
    )

    XCTAssertEqual(MenuBarSummary.displayText(for: state), "5%")
  }

  func testOnlyUsesTheFirstEnabledProviderDefaultValue() {
    let codex = ProviderUsageState(
      id: .codex,
      name: "Codex",
      symbolName: "c.circle.fill",
      status: .connected,
      summary: .availablePercent(72),
      metrics: [
        UsageMetric(
          id: "codex.secondary",
          label: "Cycle",
          value: .availablePercent(72),
          resetsAt: nil,
          resetDescription: nil,
          period: .weekly
        )
      ],
      updatedAt: nil,
      message: nil
    )
    let deepSeek = ProviderUsageState(
      id: .deepseek,
      name: "DeepSeek",
      symbolName: "d.circle.fill",
      status: .connected,
      summary: .balance(110, currency: "CNY"),
      metrics: [],
      updatedAt: nil,
      message: nil
    )

    XCTAssertEqual(MenuBarSummary.displayText(for: [codex, deepSeek]), "72%")
    XCTAssertEqual(MenuBarSummary.displayText(for: [deepSeek, codex]), "¥110.00")
    XCTAssertEqual(MenuBarSummary.displayText(for: deepSeek), "¥110.00")
  }

  func testFormatsResetAsAnAbsoluteDateAndTime() {
    var components = DateComponents()
    components.calendar = Calendar(identifier: .gregorian)
    components.timeZone = TimeZone(identifier: "Asia/Shanghai")
    components.year = 2026
    components.month = 8
    components.day = 2
    components.hour = 15
    components.minute = 30
    let date = components.date!

    let text = UsageResetFormatter.dateTime(
      for: date,
      locale: Locale(identifier: "zh-Hans-CN"),
      timeZone: TimeZone(identifier: "Asia/Shanghai")!
    )

    XCTAssertTrue(text.contains("8月2日"))
    XCTAssertTrue(text.contains("15:30"))
  }

  func testLegacyCachedMetricsStillPreferFiveHourUsage() throws {
    let data = Data(
      """
      {
        "id": "kimi",
        "name": "Kimi Code",
        "symbolName": "moon.circle.fill",
        "status": "connected",
        "summary": {
          "kind": "availablePercent",
          "value": 37,
          "total": 100,
          "unit": "%",
          "currency": null
        },
        "metrics": [
          {
            "id": "kimi.period",
            "label": "周期",
            "value": {
              "kind": "availablePercent",
              "value": 37,
              "total": 100,
              "unit": "%",
              "currency": null
            },
            "resetsAt": null,
            "resetDescription": null
          },
          {
            "id": "kimi.300.TIME_UNIT_MINUTE",
            "label": "5 小时",
            "value": {
              "kind": "availablePercent",
              "value": 75,
              "total": 100,
              "unit": "%",
              "currency": null
            },
            "resetsAt": null,
            "resetDescription": null
          }
        ],
        "updatedAt": null,
        "message": null
      }
      """.utf8
    )

    let state = try JSONDecoder().decode(ProviderUsageState.self, from: data)

    XCTAssertEqual(state.defaultSummary, .availablePercent(75))
    XCTAssertEqual(
      state.displayMetrics.map(\.id),
      [
        "kimi.300.TIME_UNIT_MINUTE",
        "kimi.period",
      ]
    )
  }
}
