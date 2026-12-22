import AppKit
import SwiftUI

/// A single nonactivating panel keeps the current app and keyboard focus intact.
/// New arrivals append while the panel is open so the post under the pointer stays put.
@MainActor
final class CodexAnnouncementPopup: ObservableObject {
  @Published private(set) var posts: [CodexResetAnnouncement] = []
  private(set) var panel: NSPanel?
  private var openArchive: (() -> Void)?

  func present(_ incoming: [CodexResetAnnouncement], onOpen: @escaping () -> Void) {
    var seen = Set(posts.map(\.id))
    let additions = incoming.filter { seen.insert($0.id).inserted }
    guard !additions.isEmpty else { return }
    openArchive = onOpen
    posts.append(contentsOf: additions)
    if let panel {
      panel.orderFrontRegardless()
      return
    }
    let window = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 390, height: 232),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.title = L10n.text("resets.alert.title", "Codex 重置动态")
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = true
    window.hidesOnDeactivate = false
    window.level = .floating
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    window.contentView = NSHostingView(rootView: CodexAnnouncementPopupView(popup: self))
    if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
      ?? NSScreen.main
    {
      let frame = screen.visibleFrame
      window.setFrameTopLeftPoint(
        NSPoint(x: frame.maxX - window.frame.width - 16, y: frame.maxY - 16))
    }
    panel = window
    window.orderFrontRegardless()
  }

  func showArchive() {
    let action = openArchive
    dismiss()
    action?()
  }

  func dismiss() {
    panel?.orderOut(nil)
    panel?.contentView = nil
    panel = nil
    posts.removeAll()
    openArchive = nil
  }
}

struct CodexAnnouncementPopupView: View {
  @ObservedObject var popup: CodexAnnouncementPopup

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Image(systemName: "megaphone.fill").foregroundStyle(Color.accentColor)
        Text(L10n.text("resets.alert.title", "Codex 重置动态")).font(.headline)
        Text(L10n.format("resets.alert.count", "%d 条新消息", popup.posts.count))
          .font(.caption).foregroundStyle(.secondary).monospacedDigit()
        Spacer()
        Button {
          popup.dismiss()
        } label: {
          Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.text("resets.alert.close", "关闭动态弹窗"))
      }
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          ForEach(popup.posts) { post in
            if post.id != popup.posts.first?.id { Divider() }
            HStack {
              Text(post.kind.label).fontWeight(.semibold).foregroundStyle(post.kind.color)
              if post.url != nil { Text("Tibo").foregroundStyle(.secondary) }
              Text(UsageTrendFormatting.dateText(post.date)).foregroundStyle(.secondary)
                .monospacedDigit()
              Spacer()
              if let url = post.url { Link(L10n.text("resets.original", "原帖 ↗"), destination: url) }
            }
            .font(.callout)
            if post.kind == .upcoming, let scheduled = post.scheduledFor {
              Text(
                L10n.format(
                  "resets.estimate", "预告时间参考 · %@", UsageTrendFormatting.dateText(scheduled))
              )
              .font(.callout).foregroundStyle(.secondary)
            }
            Text(verbatim: post.displayText).lineSpacing(2).fixedSize(
              horizontal: false, vertical: true)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, 8)
      }
      Divider()
      HStack(spacing: 7) {
        Link("Codex Resets", destination: URL(string: "https://codex-resets.com")!)
        Link("LimitReset", destination: URL(string: "https://limitreset.net")!)
        Spacer()
        Button(L10n.text("resets.alert.open", "查看全部公告")) { popup.showArchive() }
          .controlSize(.small)
      }.font(.caption)
    }
    .padding(16)
    .frame(width: 390, height: 232)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.15)))
  }
}
