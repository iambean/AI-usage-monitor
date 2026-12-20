import AppKit
import SwiftUI
import XCTest

@testable import AIUsageMonitor

@MainActor
final class CodexExhaustionDecisionWindowTests: XCTestCase {
  func testReminderStatesRenderWithSyntheticCallbacksOnly() throws {
    let credits = CodexCreditBalance(snapshot: .object([
      "balance": .string("4321.5"),
      "hasCredits": .bool(true),
      "unlimited": .bool(false),
    ]))

    for status in [CodexStopResult.notRequested, .permissionRequired, .requested, .failed] {
      let image = try render(
        CodexExhaustionDecisionView(
          credits: credits,
          stopStatus: status,
          onStop: {},
          onContinue: {},
          onDismiss: {}
        )
      )
      XCTAssertGreaterThan(image.width, 700)
      XCTAssertGreaterThan(image.height, 220)
      if status == .notRequested, let output = ProcessInfo.processInfo.environment["AI_USAGE_QA_OUTPUT"] {
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: output).appendingPathComponent("codex-exhaustion-dialog.png"))
      }
    }
  }

  func testContinueAndStopCallbacksAreUserActionsOnly() throws {
    var stopCalls = 0
    var continueCalls = 0
    let view = CodexExhaustionDecisionView(
      credits: nil,
      stopStatus: .notRequested,
      onStop: { stopCalls += 1 },
      onContinue: { continueCalls += 1 },
      onDismiss: {}
    )

    _ = try render(view)
    XCTAssertEqual(stopCalls, 0)
    XCTAssertEqual(continueCalls, 0)
  }

  private func render<V: View>(_ content: V) throws -> CGImage {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 430, height: 320),
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .aqua)

    let host = NSHostingView(
      rootView: content
        .frame(width: 430)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
        .environment(\.colorScheme, .light)
    )
    window.contentView = host
    host.frame = NSRect(x: 0, y: 0, width: 430, height: 320)
    host.layoutSubtreeIfNeeded()
    window.orderFront(nil)
    host.layoutSubtreeIfNeeded()

    let fittingSize = host.fittingSize
    XCTAssertGreaterThan(fittingSize.width, 0)
    XCTAssertGreaterThan(fittingSize.height, 0)
    host.frame = NSRect(x: 0, y: 0, width: 430, height: fittingSize.height)
    host.layoutSubtreeIfNeeded()

    let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    let image = try XCTUnwrap(bitmap.cgImage)
    window.close()
    return image
  }
}
