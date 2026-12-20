import Foundation
import XCTest

@testable import AIUsageMonitor

final class CodexExhaustionModeTests: XCTestCase {
  func testPositiveRemainderNeverDisplaysAsExhausted() {
    XCTAssertTrue(UsageValue.availablePercent(0.02).displayText.hasPrefix("<"))
    XCTAssertEqual(UsageValue.availablePercent(0).displayText, "0%")
  }

  @MainActor
  func testOnlyInterruptModeAutomaticallyRequestsStop() {
    var requests = 0
    func stop() -> CodexStopResult {
      requests += 1
      return .permissionRequired
    }
    XCTAssertEqual(CodexExhaustionMode.off.initialStopResult(using: stop), .notRequested)
    XCTAssertEqual(CodexExhaustionMode.remind.initialStopResult(using: stop), .notRequested)
    XCTAssertEqual(requests, 0)
    XCTAssertEqual(CodexExhaustionMode.interrupt.initialStopResult(using: stop), .permissionRequired)
    XCTAssertEqual(requests, 1)
  }

  func testExistingPreferencesSurviveAndEachModeRoundTrips() throws {
    var preferences = MonitorPreferences()
    preferences.compact = true
    let legacy = try JSONEncoder().encode(preferences)
    XCTAssertNil((try JSONSerialization.jsonObject(with: legacy) as? [String: Any])?["codexExhaustionBehavior"])
    preferences = try JSONDecoder().decode(MonitorPreferences.self, from: legacy)
    XCTAssertEqual(preferences.codexExhaustionMode, .off)
    for mode in CodexExhaustionMode.allCases {
      preferences.codexExhaustionMode = mode
      let roundTrip = try JSONDecoder().decode(
        MonitorPreferences.self, from: JSONEncoder().encode(preferences))
      XCTAssertEqual(roundTrip.codexExhaustionMode, mode)
      XCTAssertTrue(roundTrip.compact)
    }
  }
}
