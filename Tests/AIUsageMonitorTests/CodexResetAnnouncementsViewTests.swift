import AppKit
import SwiftUI
import XCTest

@testable import AIUsageMonitor

@MainActor
final class CodexResetAnnouncementsViewTests: XCTestCase {
  func testMenuAndTrendButtonsOpenTheSameArchive() async throws {
    _ = NSApplication.shared
    // Match the menu bar app so AppKit exposes the SwiftUI accessibility tree.
    let oldPolicy = NSApp.activationPolicy()
    NSApp.setActivationPolicy(.accessory)
    defer { NSApp.setActivationPolicy(oldPolicy) }
    NSApp.finishLaunching()
    let model = AppModel(previewStates: [.loading(.codex)])
    let controller = StatusBarController(
      model: model, notifications: NotificationCenter(),
      workspaceNotifications: NotificationCenter())
    let title = L10n.text("resets.heading", "Codex 重置公告")
    func button(in object: AnyObject) -> AnyObject? {
      if object.accessibilityLabel?() == L10n.text("resets.news", "重置公告") {
        return object
      }
      for child in object.accessibilityChildren?() ?? [] {
        if let result = button(in: child as AnyObject) { return result }
      }
      return nil
    }
    func visibleArchives() -> [NSWindow] {
      NSApp.windows.filter { $0.isVisible && $0.title == title }
    }
    defer {
      for window in visibleArchives() { window.close() }
      controller.panel.orderOut(nil)
      UsageTrendWindowController.shared.window?.close()
    }
    try await Task.sleep(nanoseconds: 120_000_000)
    controller.togglePanel()
    try await Task.sleep(nanoseconds: 200_000_000)
    XCTAssertTrue(controller.panel.isVisible)
    let menuButton = try XCTUnwrap(button(in: controller.panel))
    XCTAssertEqual(menuButton.accessibilityPerformPress?(), true)
    try await Task.sleep(nanoseconds: 120_000_000)
    let first = try XCTUnwrap(visibleArchives().first)
    UsageTrendWindowController.shared.show(model: model)
    try await Task.sleep(nanoseconds: 200_000_000)
    let trend = try XCTUnwrap(UsageTrendWindowController.shared.window)
    let trendButton = try XCTUnwrap(button(in: trend))
    XCTAssertEqual(trendButton.accessibilityPerformPress?(), true)
    try await Task.sleep(nanoseconds: 120_000_000)
    XCTAssertEqual(visibleArchives(), [first])
  }

  func testAnnouncementArchiveAtMinimumAndWideSizes() async throws {
    _ = NSApplication.shared
    let output = ProcessInfo.processInfo.environment["AI_USAGE_QA_OUTPUT"]
    let preview = CodexResetAnnouncement(
      id: "2134162240869916889", date: .now, kind: .upcoming,
      text: "Preview post. " + String(repeating: "Long post ", count: 14))
    let archive = output == nil ? CodexResetArchive(posts: [preview]) : CodexResetArchive.load()
    let model = AppModel(previewStates: [.loading(.codex)], previewArchive: archive)
    let panel = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 610, height: 450),
      styleMask: [.borderless], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    let host = NSHostingView(
      rootView: CodexResetAnnouncementsView(model: model)
        .background(Color(nsColor: .windowBackgroundColor)))
    panel.contentView = host
    panel.orderFront(nil)
    defer { panel.close() }
    for width in [610, 840] {
      panel.setContentSize(NSSize(width: width, height: 450))
      try await Task.sleep(nanoseconds: 120_000_000)
      host.layoutSubtreeIfNeeded()
      XCTAssertEqual(host.bounds.width, CGFloat(width), accuracy: 1)
      XCTAssertEqual(host.bounds.height, 450, accuracy: 1)
      let control = try XCTUnwrap(segmented(in: host))
      XCTAssertEqual(control.segmentCount, 4)
      let frame = control.convert(control.bounds, to: host)
      for i in [1, 2, 3, 0] {
        control.selectedSegment = i
        XCTAssertTrue(control.sendAction(control.action, to: control.target))
        try await Task.sleep(nanoseconds: 60_000_000)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(control.convert(control.bounds, to: host), frame)
      }
      if let output {
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
          .write(to: URL(fileURLWithPath: output).appendingPathComponent("archive-\(width).png"))
      }
    }
  }

  private func segmented(in view: NSView) -> NSSegmentedControl? {
    if let control = view as? NSSegmentedControl { return control }
    return view.subviews.compactMap { segmented(in: $0) }.first
  }
}
