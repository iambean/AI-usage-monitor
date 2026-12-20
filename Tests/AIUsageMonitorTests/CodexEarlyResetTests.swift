import Foundation
import XCTest

@testable import AIUsageMonitor

final class CodexEarlyResetTests: XCTestCase {
  private let start = Date(timeIntervalSince1970: 1_780_000_000)
  private let original = Date(timeIntervalSince1970: 1_780_432_000)
  private let replacement = Date(timeIntervalSince1970: 1_780_604_800)

  private func sample(
    _ percent: Double, _ offset: Double, credits: Int = 1,
    scope: String = "same", deadline: Date? = nil
  ) -> ProviderUsageState {
    let date = start.addingTimeInterval(offset)
    return ProviderUsageState(
      id: .codex, name: "Codex", symbolName: "c.circle", status: .connected,
      summary: .availablePercent(percent),
      metrics: [
        UsageMetric(
          id: "codex.primary", label: "周期",
          value: .availablePercent(percent),
          resetsAt: deadline ?? (percent == 100 ? replacement : original),
          resetDescription: nil, period: .weekly)
      ],
      updatedAt: date, message: nil, codexUsageSnapshotSource: .full,
      resetCredits: CodexResetCredits(availableCount: credits, credits: nil, updatedAt: date),
      accountScope: scope)
  }

  func testQuotaBounceRetainsFirstObservation() throws {
    let points = [sample(72, -300), sample(100, 0), sample(72, 330), sample(100, 660)]
    var events: [UsageHistoryEvent] = []
    let notice = CodexResetAnnouncement(
      id: "2134413765903069224",
      date: start.addingTimeInterval(1800), kind: .reset, text: "Completed")
    for (previous, current) in zip(points, points.dropFirst()) {
      CodexResetRecognition.record(previous: previous, current: current, events: &events, posts: [])
      events = try JSONDecoder().decode(
        [UsageHistoryEvent].self, from: JSONEncoder().encode(events))
    }
    XCTAssertEqual(events.map(\.date), [start])
    XCTAssertNil(events.first?.codexAnnouncementID)
    let id = events.first?.id
    CodexResetRecognition.reconcile(events: &events, posts: [notice])
    CodexResetRecognition.reconcile(events: &events, posts: [notice])
    XCTAssertEqual(events.count, 1)
    XCTAssertEqual(events.first?.id, id)
    XCTAssertEqual(events.first?.codexAnnouncementID, notice.id)
    XCTAssertEqual(events.first?.kind, .automaticReset)
    XCTAssertEqual(events.first?.title, "OpenAI 官方提前重置 · 周额度 72% → 100%")
    XCTAssertTrue(UsageHistoryInsights.csv(points: [], events: events).contains("周额度 72% → 100%"))
  }

  private func post(_ kind: CodexResetAnnouncement.Kind, after: Double = 0)
    -> CodexResetAnnouncement
  {
    CodexResetAnnouncement(
      id: "2134413765903069224", date: start.addingTimeInterval(after),
      kind: kind, text: "Example announcement")
  }

  func testNoAttributionFromTimeAloneOrFromAnUnsupportedPost() {
    let prior = sample(72, -300)
    for notice in [post(.upcoming), post(.banked), post(.disputed), post(.reset, after: 6000)] {
      var events: [UsageHistoryEvent] = []
      CodexResetRecognition.record(
        previous: prior, current: sample(100, 0), events: &events, posts: [notice])
      XCTAssertEqual(events.count, 1)
      XCTAssertNil(events.first?.codexAnnouncementID)
    }
    for current in [
      sample(100, 0, credits: 0), sample(100, 0, deadline: original),
      sample(100, 0, deadline: original.addingTimeInterval(20)), sample(80, 0),
      sample(100, 0, scope: "new"), sample(100, 5600),
    ] {
      var events: [UsageHistoryEvent] = []
      CodexResetRecognition.record(
        previous: prior, current: current, events: &events, posts: [post(.reset, after: 3000)])
      XCTAssertNil(events.first?.codexAnnouncementID)
    }
    var rolling = sample(100, 0)
    rolling.codexUsageSnapshotSource = .rollingNotification
    var events: [UsageHistoryEvent] = []
    CodexResetRecognition.record(
      previous: prior, current: rolling, events: &events, posts: [post(.reset)])
    XCTAssertTrue(events.isEmpty)
  }

  func testReboundDoesNotRequireTheOldDeadlineToReappear() {
    var events: [UsageHistoryEvent] = []
    let samples = [
      sample(72, -300), sample(100, 0), sample(72, 300, deadline: replacement),
      sample(100, 600),
    ]
    for (from, to) in zip(samples, samples.dropFirst()) {
      CodexResetRecognition.record(
        previous: from, current: to, events: &events, posts: [post(.reset)])
    }
    XCTAssertEqual(events.map(\.date), [start])
    XCTAssertEqual(events.first?.codexAnnouncementID, post(.reset).id)
    CodexResetRecognition.reconcile(events: &events, posts: [post(.disputed)])
    XCTAssertNil(events.first?.codexAnnouncementID)
  }

  func testLateDeadlineAndNaturalRefresh() {
    var events: [UsageHistoryEvent] = []
    let intermediate = sample(100, 0, deadline: original)
    let notices = [post(.reset, after: -300)]
    CodexResetRecognition.record(
      previous: sample(72, -300), current: intermediate, events: &events, posts: notices)
    XCTAssertNil(events.first?.codexAnnouncementID)
    CodexResetRecognition.record(
      previous: intermediate, current: sample(99, 2700, deadline: replacement),
      events: &events, posts: notices)
    XCTAssertEqual(events.count, 1)
    XCTAssertEqual(events.first?.codexAnnouncementID, notices.first?.id)
    XCTAssertEqual(events.first?.date, start)
    let expired = sample(72, -300, deadline: start.addingTimeInterval(-1))
    CodexResetRecognition.record(
      previous: expired, current: sample(100, 300), events: &events, posts: notices)
    XCTAssertEqual(events.count, 2)
    XCTAssertEqual(events.last?.kind, .automaticReset)
    XCTAssertNil(events.last?.codexAnnouncementID)
  }

  func testManualResetAndScopeSeparation() {
    let manual = UsageHistoryEvent(
      providerID: .codex, metricID: nil, accountScope: "same",
      date: start.addingTimeInterval(-1), kind: .manualReset)
    var events = [manual]
    CodexResetRecognition.record(
      previous: sample(72, -300), current: sample(100, 0),
      events: &events, posts: [post(.reset)])
    XCTAssertEqual(events, [manual])
    for scope in ["a", "b"] {
      var baseline = sample(72, -318, scope: scope)
      baseline.status = .stale
      CodexResetRecognition.record(
        previous: baseline, current: sample(100, 0, scope: scope),
        events: &events, posts: [post(.reset)])
    }
    XCTAssertEqual(events.map(\.accountScope), ["same", "a", "b"])
    XCTAssertEqual(events.compactMap(\.codexAnnouncementID).count, 2)
  }

  func testOneAnnouncementAcrossBothWindowsRemainsVisibleInBothFilters() throws {
    var prior = sample(72, -300)
    var current = sample(100, 0)
    prior.metrics.append(
      UsageMetric(
        id: "codex.secondary", label: "5h", value: .availablePercent(12),
        resetsAt: start.addingTimeInterval(200), resetDescription: nil, period: .fiveHour))
    current.metrics.append(
      UsageMetric(
        id: "codex.secondary", label: "5h", value: .availablePercent(100),
        resetsAt: start.addingTimeInterval(18000), resetDescription: nil, period: .fiveHour))
    var events: [UsageHistoryEvent] = []
    CodexResetRecognition.record(
      previous: prior, current: current, events: &events, posts: [post(.reset)])
    XCTAssertEqual(events.count, 1)
    let result = try XCTUnwrap(events.first)
    XCTAssertTrue(result.matches(["codex.primary"]))
    XCTAssertTrue(result.matches(["codex.secondary"]))
    XCTAssertFalse(result.matches(["codex.creditBalance"]))
    XCTAssertTrue(result.title.contains("12% → 100%"))
  }

  func testArchiveSeparatesPredictionsAndRejectsUnattributedOrInvalidLinks() throws {
    let link = "https://x.com/thsottiaux/status/2134413765903069224"
    let reset = """
      {"data":[{"id":"2134413765903069224","reset_type":"regular",
      "announced_at":"2026-12-19T22:21:11.000Z","text":"Completed",
      "source":{"type":"x_post","author":"thsottiaux","url":"\(link)"}}]}
      """
    let planned = """
      {"productId":"codex","events":[{"productId":"codex","kind":"upcoming",
      "announcedAt":"2026-12-19T05:41:43Z","sourceId":"2134162240869916889",
      "sourceUrl":"https://x.com/thsottiaux/status/2134162240869916889",
      "text":"Upcoming","metadata":{"scheduledFor":"2026-12-20T00:00:00Z"}}]}
      """
    let primary = CodexResetFeed.codexResets
    let notice = try primary.parse(Data(reset.utf8), now: .distantFuture)
    let forecast = try CodexResetFeed.limitReset.parse(Data(planned.utf8), now: .distantFuture)
    var archive = CodexResetArchive()
    archive.merge(forecast + notice + notice)
    XCTAssertEqual(archive.posts.map(\.kind), [.reset, .upcoming])
    XCTAssertNotNil(archive.posts.last?.scheduledFor)
    XCTAssertEqual(archive.posts.first?.url?.absoluteString, link)
    XCTAssertEqual(
      try JSONDecoder().decode(CodexResetArchive.self, from: JSONEncoder().encode(archive)), archive
    )
    var disputed = try XCTUnwrap(notice.first)
    disputed.kind = .banked
    archive.merge([disputed])
    XCTAssertEqual(archive.posts.first?.kind, .disputed)
    for bad in [
      reset.replacingOccurrences(of: "x_post", with: "observed"),
      reset.replacingOccurrences(of: "x.com", with: "example.invalid"),
      reset.replacingOccurrences(of: "regular", with: "unknown"),
    ] {
      XCTAssertThrowsError(try primary.parse(Data(bad.utf8), now: .distantFuture))
    }
    XCTAssertThrowsError(try primary.parse(Data(reset.utf8), now: start))
  }
}
