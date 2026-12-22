import AppKit
import SwiftUI
import XCTest

@testable import AIUsageMonitor

@MainActor
final class CodexAnnouncementPopupTests: XCTestCase {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  private func post(_ index: Int, _ kind: CodexResetAnnouncement.Kind = .reset)
    -> CodexResetAnnouncement
  {
    CodexResetAnnouncement(
      id: String(1_000_000_000_000_000_000 + index), date: now.addingTimeInterval(Double(index)),
      kind: kind, text: "模拟公告 · 此消息仅用于界面测试。",
      scheduledFor: kind == .upcoming ? now.addingTimeInterval(3600) : nil)
  }

  func testEveryKindIsEligibleOnceAcrossSyncAndRestart() throws {
    let empty = CodexResetArchive()
    let prior = CodexResetArchive(posts: [post(0)], lastSync: now)
    XCTAssertTrue(prior.freshPosts(since: empty).isEmpty)
    var current = prior
    let batch = [post(1, .reset), post(2, .upcoming), post(3, .banked), post(4, .disputed)]
    current.merge(batch + batch)
    XCTAssertEqual(current.freshPosts(since: prior), Array(batch.reversed()))
    let reloaded = try JSONDecoder().decode(
      CodexResetArchive.self, from: JSONEncoder().encode(current))
    current.merge(batch)
    XCTAssertTrue(current.freshPosts(since: reloaded).isEmpty)
    XCTAssertEqual(CodexResetArchive.pollInterval, 300)
  }

  func testPartialBaselineAndLateDelivery() {
    let seed = CodexResetArchive(
      posts: [post(-10)], lastSync: now, partial: true,
      initialBackfillCutoff: now)
    var next = seed
    next.merge([post(-300), post(120)])
    next.lastSync = now.addingTimeInterval(180)
    XCTAssertEqual(next.freshPosts(since: seed), [post(120)])
    var late = next
    late.merge([post(30, .banked)])
    XCTAssertEqual(late.freshPosts(since: next), [post(30, .banked)])
  }

  func testNonactivatingPanelGroupsAllKindsAndPreservesItsPosition() async throws {
    _ = NSApplication.shared
    let popup = CodexAnnouncementPopup()
    defer { popup.dismiss() }
    var opens = 0
    popup.present([]) { opens += 1 }
    XCTAssertNil(popup.panel)
    let original = NSApp.keyWindow
    popup.present([post(1, .upcoming)]) { opens += 1 }
    let panel = try XCTUnwrap(popup.panel)
    let anchor = panel.frame
    XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
    XCTAssertFalse(panel.hidesOnDeactivate)
    XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
    XCTAssertEqual(panel.level, .floating)
    XCTAssertTrue(panel.isVisible)
    XCTAssertFalse(panel.isKeyWindow)
    XCTAssertTrue(NSApp.keyWindow === original)
    try await capture(panel, "single")
    popup.present([post(1, .upcoming), post(2, .reset), post(3, .banked), post(4, .disputed)]) {
      opens += 1
    }
    try await capture(panel, "group")
    XCTAssertEqual(popup.posts.map(\.kind), [.upcoming, .reset, .banked, .disputed])
    XCTAssertTrue(popup.panel === panel)
    XCTAssertEqual(panel.frame, anchor)
    XCTAssertEqual(opens, 0)
    popup.showArchive()
    XCTAssertEqual(opens, 1)
    XCTAssertNil(popup.panel)
    XCTAssertTrue(popup.posts.isEmpty)
    XCTAssertFalse(panel.isVisible)
    popup.present([post(5, .disputed)]) { opens += 1 }
    XCTAssertTrue(popup.panel?.isVisible == true)
    popup.dismiss()
    XCTAssertEqual(opens, 1)
  }

  private func capture(_ panel: NSPanel, _ name: String) async throws {
    try await Task.sleep(nanoseconds: 120_000_000)
    let view = try XCTUnwrap(panel.contentView)
    view.layoutSubtreeIfNeeded()
    XCTAssertEqual(view.bounds.width, 390, accuracy: 1)
    XCTAssertEqual(view.bounds.height, 232, accuracy: 1)
    guard let output = ProcessInfo.processInfo.environment["AI_USAGE_QA_OUTPUT"] else { return }
    let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: image)
    try XCTUnwrap(image.representation(using: .png, properties: [:]))
      .write(to: URL(fileURLWithPath: output).appendingPathComponent("news-\(name).png"))
  }
}
