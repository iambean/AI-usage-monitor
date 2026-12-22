import SwiftUI

extension CodexResetAnnouncement {
  var displayText: String {
    let content = text.replacingOccurrences(
      of: #"(?:\s*https://t\.co/[A-Za-z0-9]+)+\s*$"#, with: "", options: .regularExpression)
    return content.isEmpty ? text : content
  }
}

extension CodexResetAnnouncement.Kind {
  var label: String {
    switch self {
    case .upcoming: return L10n.text("resets.upcoming", "预告")
    case .reset: return L10n.text("resets.completed", "已重置")
    case .banked: return L10n.text("resets.banked", "赠送重置券")
    case .disputed: return L10n.text("resets.disputed", "来源分类不一致")
    }
  }

  var color: Color {
    switch self {
    case .upcoming: return .blue
    case .reset: return .primary
    case .banked: return .purple
    case .disputed: return .secondary
    }
  }
}

/// Both entry points expose the same native action, including in a non-key menu panel.
struct CodexResetNewsButton: NSViewRepresentable {
  let model: AppModel
  let iconOnly: Bool

  @MainActor
  final class Coordinator: NSObject {
    let model: AppModel
    init(_ model: AppModel) { self.model = model }
    @objc func openArchive() { CodexResetWindow.shared.show(model: model) }
  }

  func makeCoordinator() -> Coordinator { Coordinator(model) }

  func makeNSView(context: Context) -> NSButton {
    let button = NSButton(title: "", target: context.coordinator,
      action: #selector(Coordinator.openArchive))
    button.identifier = NSUserInterfaceItemIdentifier("codex-reset-announcements")
    button.bezelStyle = .rounded
    button.isBordered = !iconOnly
    button.imagePosition = iconOnly ? .imageOnly : .imageLeading
    button.image = NSImage(systemSymbolName: "megaphone", accessibilityDescription: nil)
    if iconOnly {
      button.contentTintColor = .secondaryLabelColor
      button.symbolConfiguration = .init(pointSize: 11, weight: .regular)
    }
    return button
  }

  func updateNSView(_ button: NSButton, context: Context) {
    let title = L10n.text("resets.news", "重置公告")
    button.title = iconOnly ? "" : title
    button.setAccessibilityLabel(title)
    button.toolTip = title
  }
}

struct CodexResetAnnouncementsView: View {
  @ObservedObject var model: AppModel
  var dismiss: () -> Void = {}
  @State private var search = ""
  @State private var filter: CodexResetAnnouncement.Kind?
  @State private var displayed: [CodexResetAnnouncement] = []
  @State private var requestedRefresh = false

  private var filtered: [CodexResetAnnouncement] {
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
    return displayed.filter { post in
      (filter == nil || post.kind == filter)
        && (query.isEmpty || post.text.localizedCaseInsensitiveContains(query)
          || post.kind.label.localizedCaseInsensitiveContains(query)
          || UsageTrendFormatting.dateText(post.date).contains(query))
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(L10n.text("resets.heading", "Codex 重置公告")).font(.title2.bold())
        Text("Tibo · @thsottiaux").font(.callout).foregroundStyle(.secondary)
        Spacer()
        Button(L10n.text("resets.alert.previewButton", "预览浮窗")) {
          model.previewResetAnnouncement()
        }
        Button {
          requestedRefresh = true
          model.refreshResetAnnouncements(manual: true)
        } label: {
          Image(systemName: "arrow.clockwise")
        }
        .help(L10n.text("common.refresh", "刷新"))
        .disabled(model.refreshingAnnouncements)
        Button(L10n.text("resets.done", "完成")) { dismiss() }
          .keyboardShortcut(.cancelAction)
      }
      HStack {
        Picker("", selection: $filter) {
          Text(L10n.text("resets.all", "全部")).tag(CodexResetAnnouncement.Kind?.none)
          ForEach([CodexResetAnnouncement.Kind.reset, .upcoming, .banked], id: \.self) { kind in
            Text(kind.label).tag(Optional(kind))
          }
        }
        .labelsHidden().pickerStyle(.segmented).frame(width: 362)
        TextField(L10n.text("resets.search", "搜索原文或日期"), text: $search)
          .textFieldStyle(.roundedBorder)
      }
      let results = filtered
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          ForEach(results) { post in
            Divider()
            row(post)
          }
        }
      }
      .id((filter?.rawValue ?? "") + search)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .overlay {
        if results.isEmpty {
          Text(
            model.refreshingAnnouncements
              ? L10n.text("resets.loading", "正在同步公告…")
              : L10n.text("resets.empty", "暂无匹配的公告")
          ).foregroundStyle(.secondary)
        }
      }
      Divider()
      HStack(spacing: 6) {
        Text(L10n.format("resets.count", "%d 条 · 当地时间", results.count))
        Spacer()
        if displayed != model.resetArchive.posts {
          Button(L10n.text("resets.new", "显示更新")) { displayed = model.resetArchive.posts }
            .buttonStyle(.link)
        }
        Text(syncStatus).foregroundStyle(model.announcementSyncFailed ? Color.orange : .secondary)
      }
      HStack(spacing: 6) {
        Text(L10n.text("resets.sources", "公告索引"))
        Link("Codex Resets", destination: URL(string: "https://codex-resets.com")!)
        Link("LimitReset", destination: URL(string: "https://limitreset.net")!)
        Spacer()
        Text(L10n.text("resets.hint", "公告时间与账号实际重置时间可能不同。"))
          .foregroundStyle(.secondary)
      }
    }
    .font(.callout)
    .padding(20)
    .frame(minWidth: 610, minHeight: 450)
    .environment(\.locale, model.appLanguage.locale)
    .onAppear {
      displayed = model.resetArchive.posts
      model.refreshResetAnnouncements()
    }
    .onChange(of: model.refreshingAnnouncements) { refreshing in
      // Leave the visible rows under the pointer during a background refresh.
      if !refreshing && (requestedRefresh || displayed.isEmpty) {
        displayed = model.resetArchive.posts
        requestedRefresh = false
      }
    }
  }

  private var syncStatus: String {
    if model.refreshingAnnouncements { return L10n.text("resets.loading", "正在同步公告…") }
    if model.announcementSyncFailed {
      return L10n.text("resets.offline", "同步失败，显示本机存档")
    }
    guard let date = model.resetArchive.lastSync else { return "" }
    let time = UsageTrendFormatting.dateText(date)
    return model.resetArchive.partial
      ? L10n.format("resets.partial", "部分来源已同步 · %@", time)
      : L10n.format("resets.updated", "上次同步 · %@", time)
  }

  private func row(_ post: CodexResetAnnouncement) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(post.kind.label).font(.callout.weight(.medium)).foregroundStyle(post.kind.color)
        Text(UsageTrendFormatting.dateText(post.date)).monospacedDigit().foregroundStyle(.secondary)
        Spacer()
        if let url = post.url { Link(L10n.text("resets.original", "原帖 ↗"), destination: url) }
      }
      if post.kind == .upcoming, let estimate = post.scheduledFor {
        Text(L10n.format("resets.estimate", "预告时间参考 · %@", UsageTrendFormatting.dateText(estimate)))
          .foregroundStyle(.secondary)
      }
      Text(verbatim: post.displayText)
        .font(.body).lineSpacing(2).fixedSize(horizontal: false, vertical: true).textSelection(
          .enabled)
    }
    .padding(.vertical, 12).padding(.trailing, 10)
  }
}

@MainActor
final class CodexResetWindow: NSObject, NSWindowDelegate {
  static let shared = CodexResetWindow()
  private var window: NSWindow?

  func show(model: AppModel, revealLatest: Bool = false) {
    let needsContent = revealLatest || window == nil
    let panel: NSWindow
    if let window {
      panel = window
    } else {
      panel = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 650, height: 530),
        styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered,
        defer: false)
      panel.contentMinSize = NSSize(width: 610, height: 450)
      panel.delegate = self
      panel.isReleasedWhenClosed = false
      panel.center()
      window = panel
    }
    if needsContent {
      panel.contentView = NSHostingView(
        rootView: CodexResetAnnouncementsView(model: model) {
          [weak panel] in panel?.close()
        })
    }
    panel.title = L10n.text("resets.heading", "Codex 重置公告")
    WindowPresentationPolicy.natural.apply(to: panel)
    panel.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  func updateLocalization() {
    window?.title = L10n.text("resets.heading", "Codex 重置公告")
  }

  func windowWillClose(_ notification: Notification) {
    window = nil
  }
}
