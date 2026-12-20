import AppKit
import ApplicationServices

enum CodexStopResult: Equatable {
  case notRequested, requested, permissionRequired, noTarget, failed
}

struct CodexStopNode<Element> {
  let role: String
  var subrole: String?
  var url: URL?
  var currentPage = false
  var isComposerStop = false
  var children: [Element] = []
}

struct CodexStopTarget<Element> {
  let window: Element
  let webArea: Element
  let conversationID: UUID
  let button: Element

  func matches(_ other: Self, same: (Element, Element) -> Bool) -> Bool {
    conversationID == other.conversationID && same(window, other.window)
      && same(webArea, other.webArea) && same(button, other.button)
  }
}

/// The desktop renderer uses /local/:conversationId and a localized Stop button in the composer.
/// Some versions expose their app shell URL with the active conversation in the navigation instead.
enum CodexStopLookup {
  static func conversationID(_ url: URL) -> UUID? {
    guard isTrustedOrigin(url) else { return nil }
    let path = url.fragment.flatMap { $0.hasPrefix("/") ? $0 : nil } ?? url.path
    var parts = path.split(separator: "/")
    if parts.first == "codex" { parts.removeFirst() }
    guard parts.count == 2, parts.first == "local", let id = parts.last else { return nil }
    return UUID(uuidString: String(id))
  }

  private static func isTrustedOrigin(_ url: URL) -> Bool {
    if url.scheme == "app" { return url.host == "-" }
    return url.scheme == "https" && ["chatgpt.com", "chat.openai.com"].contains(url.host)
  }

  static func isComposerStop(name: String?, description: String?, classes: [String], enabled: Bool) -> Bool {
    guard enabled, classes.contains("size-token-button-composer") else { return false }
    return [name, description].contains { label in
      ["Stop", "停止"].contains(label?.trimmingCharacters(in: .whitespacesAndNewlines))
    }
  }

  static func find<Element>(
    in window: Element, inspect: (Element) -> CodexStopNode<Element>?
  ) -> CodexStopTarget<Element>? {
    var candidate: (area: Element, button: Element)?
    var conversation: UUID?
    var sawWebArea = false
    var stack: [(element: Element, area: Element?, inNavigation: Bool)] = [(window, nil, false)]
    while let (element, parentArea, inNavigation) = stack.popLast() {
      // An incomplete scan cannot establish that a Stop button is unique.
      guard let node = inspect(element) else { return nil }
      var area = parentArea
      if node.role == "AXWebArea" {
        guard parentArea == nil else { continue } // Embedded browsers and previews.
        guard let url = node.url, isTrustedOrigin(url) else { continue }
        let directID = conversationID(url)
        let shell = url.scheme == "app" && ["", "/", "/index.html"].contains(url.path)
          && (url.fragment ?? "").isEmpty
        guard directID != nil || shell else { continue }
        guard !sawWebArea else { return nil }
        sawWebArea = true
        conversation = directID
        area = element
      }
      if area != nil, inNavigation, node.role == "AXLink", node.currentPage,
        let url = node.url, let id = conversationID(url) {
        if let conversation, conversation != id { return nil }
        conversation = id
      }
      if let area, node.role == "AXButton", node.isComposerStop {
        guard candidate == nil else { return nil }
        candidate = (area, element)
      }
      let navigation = inNavigation || node.subrole == "AXLandmarkNavigation"
      stack.append(contentsOf: node.children.map { ($0, area, navigation) })
    }
    guard let candidate, let conversation else { return nil }
    return CodexStopTarget(window: window, webArea: candidate.area, conversationID: conversation,
      button: candidate.button)
  }
}

@MainActor
enum CodexDesktopStop {
  static var hasAccessibilityAccess: Bool { AXIsProcessTrusted() }

  static func requestAccessibilityAccess() {
    let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
      NSWorkspace.shared.open(url)
    }
  }

  static func prepare() -> () -> CodexStopResult {
    guard hasAccessibilityAccess else { return { .permissionRequired } }
    guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == "com.openai.codex",
      let original = capture(app)
    else { return { .noTarget } }

    return {
      guard hasAccessibilityAccess else { return .permissionRequired }
      let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
      // The reminder itself takes focus between capture and a user's Stop click.
      guard front == app.processIdentifier || front == ProcessInfo.processInfo.processIdentifier,
        !app.isTerminated, let current = capture(app), original.matches(current, same: { CFEqual($0, $1) })
      else { return .noTarget }
      return AXUIElementPerformAction(original.button, kAXPressAction as CFString) == .success
        ? .requested : .failed
    }
  }

  private static func capture(_ app: NSRunningApplication) -> CodexStopTarget<AXUIElement>? {
    let application = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(application, 0.2)
    var window: CFTypeRef?
    guard AXUIElementCopyAttributeValue(application, kAXFocusedWindowAttribute as CFString, &window) == .success,
      let window, CFGetTypeID(window) == AXUIElementGetTypeID()
    else { return nil }
    let start = ProcessInfo.processInfo.systemUptime
    var budget = 6000
    return CodexStopLookup.find(in: unsafeDowncast(window, to: AXUIElement.self)) { element in
      guard budget > 0, ProcessInfo.processInfo.systemUptime - start < 1.25 else { return nil }
      budget -= 1
      AXUIElementSetMessagingTimeout(element, 0.2)
      guard let attrs = attributes([kAXRoleAttribute, kAXSubroleAttribute, kAXChildrenAttribute], of: element),
        let role = attrs[0] as? String else { return nil }
      var node = CodexStopNode<AXUIElement>(role: role, subrole: attrs[1] as? String,
        children: attrs[2] as? [AXUIElement] ?? [])
      if role == "AXWebArea" || role == "AXLink" {
        if let attrs = attributes([kAXURLAttribute, kAXDocumentAttribute, kAXARIACurrentAttribute], of: element) {
          node.url = url(attrs[0]) ?? url(attrs[1])
          node.currentPage = (attrs[2] as? String) == "page"
        }
      } else if role == "AXButton",
        let attrs = attributes([kAXTitleAttribute, kAXDescriptionAttribute, kAXDOMClassListAttribute,
          kAXEnabledAttribute], of: element) {
        node.isComposerStop = CodexStopLookup.isComposerStop(name: attrs[0] as? String,
          description: attrs[1] as? String, classes: attrs[2] as? [String] ?? [],
          enabled: (attrs[3] as? NSNumber)?.boolValue == true)
      }
      return node
    }
  }

  private static func attributes(_ names: [String], of element: AXUIElement) -> [Any]? {
    var result: CFArray?
    guard AXUIElementCopyMultipleAttributeValues(element, names as CFArray, [], &result) == .success,
      let values = result as? [Any], values.count == names.count else { return nil }
    return values
  }

  private static func url(_ value: Any) -> URL? {
    (value as? URL) ?? (value as? String).flatMap(URL.init(string:))
  }
}
