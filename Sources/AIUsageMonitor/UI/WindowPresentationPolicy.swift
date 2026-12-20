import AppKit

enum WindowPresentationPolicy {
  case natural
  case menuPanel
  case exhaustion

  @MainActor
  func apply(to window: NSWindow) {
    if self == .exhaustion {
      window.level = .floating
      window.hidesOnDeactivate = false
      window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
      return
    }
    window.level = .normal
    // Explicit orderOut on focus/app/Space changes prevents automatic restoration.
    // AppKit's implicit hiding can suppress a panel opened from the status item.
    window.hidesOnDeactivate = false
    window.collectionBehavior.remove(.canJoinAllSpaces)
    window.collectionBehavior.remove(.fullScreenAuxiliary)
  }
}
