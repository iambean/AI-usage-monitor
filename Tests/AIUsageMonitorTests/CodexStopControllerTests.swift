import XCTest

@testable import AIUsageMonitor

final class CodexStopControllerTests: XCTestCase {
  private typealias Node = CodexStopNode<Int>
  private let id = UUID()
  private let otherID = UUID()
  private let button = Node(role: "AXButton", isComposerStop: true)

  private func find(_ nodes: [Int: Node]) -> CodexStopTarget<Int>? {
    CodexStopLookup.find(in: 0) { nodes[$0] }
  }

  private func webArea(_ address: String, children: [Int]) -> Node {
    Node(role: "AXWebArea", url: URL(string: address), children: children)
  }

  func testFindsOnlyIdentifiedFirstPartyConversations() throws {
    for address in ["app://-/local/\(id)", "app://-/index.html#/local/\(id)",
      "https://chatgpt.com/codex/local/\(id)"] {
      let result = try XCTUnwrap(find([0: webArea(address, children: [1]), 1: button]))
      XCTAssertEqual(result.conversationID, id)
      XCTAssertEqual(result.button, 1)
    }
    for address in ["https://example.com/local/\(id)", "https://chatgpt.com/c/\(id)",
      "https://chatgpt.com/codex/settings/usage", "app://-/index.html", "app://-/local/invalid"] {
      XCTAssertNil(find([0: webArea(address, children: [1]), 1: button]))
    }
  }

  func testRecognizesAppShellOnlyWithCurrentCodexNavigationLink() {
    var nodes = [
      0: webArea("app://-/index.html", children: [1, 2]), 1: button,
      2: Node(role: "AXGroup", subrole: "AXLandmarkNavigation", children: [3]),
      3: Node(role: "AXLink", url: URL(string: "app://-/local/\(id)"), currentPage: true)
    ]
    XCTAssertEqual(find(nodes)?.conversationID, id)
    nodes[2]?.subrole = nil
    XCTAssertNil(find(nodes))
    nodes[2]?.subrole = "AXLandmarkNavigation"
    nodes[3]?.currentPage = false
    XCTAssertNil(find(nodes))
  }

  func testAmbiguousIncompleteOrEmbeddedTargetIsRejected() {
    let page = webArea("app://-/local/\(id)", children: [1, 2])
    XCTAssertNil(find([0: page, 1: button, 2: button]))
    XCTAssertNil(find([0: page, 2: button]))
    let inner = webArea("https://example.com/preview", children: [3])
    XCTAssertNil(find([0: page, 1: inner, 2: Node(role: "AXGroup"), 3: button]))
  }

  func testRecheckRejectsAnotherThreadWindowOrReplacementButton() throws {
    let page = webArea("app://-/local/\(id)", children: [1])
    let original = try XCTUnwrap(find([0: page, 1: button]))
    XCTAssertTrue(original.matches(original, same: ==))
    for changed in [
      CodexStopTarget(window: 99, webArea: 0, conversationID: id, button: 1),
      CodexStopTarget(window: 0, webArea: 99, conversationID: id, button: 1),
      CodexStopTarget(window: 0, webArea: 0, conversationID: otherID, button: 1),
      CodexStopTarget(window: 0, webArea: 0, conversationID: id, button: 99)
    ] {
      XCTAssertFalse(original.matches(changed, same: ==))
    }
  }

  func testStopRequiresExactComposerClassAndEnabledLocalizedAction() {
    let classes = ["size-token-button-composer"]
    XCTAssertTrue(CodexStopLookup.isComposerStop(name: "Stop", description: nil, classes: classes, enabled: true))
    XCTAssertTrue(CodexStopLookup.isComposerStop(name: nil, description: "停止", classes: classes, enabled: true))
    XCTAssertFalse(CodexStopLookup.isComposerStop(name: "Stop", description: nil, classes: [], enabled: true))
    XCTAssertFalse(CodexStopLookup.isComposerStop(name: "Stop", description: nil, classes: classes, enabled: false))
    XCTAssertFalse(CodexStopLookup.isComposerStop(name: "Stop recording", description: nil, classes: classes, enabled: true))
  }
}
