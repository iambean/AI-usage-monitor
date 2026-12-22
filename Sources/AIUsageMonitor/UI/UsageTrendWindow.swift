import AppKit
import Charts
import SwiftUI

private enum UsageTrendRange: String, CaseIterable, Identifiable {
  case day
  case week
  case month

  var id: String { rawValue }

  var title: String {
    switch self {
    case .day:
      return L10n.text("trends.range.24h", "24 小时")
    case .week:
      return L10n.text("trends.range.7d", "7 天")
    case .month:
      return L10n.text("trends.range.30d", "30 天")
    }
  }

  var duration: TimeInterval {
    switch self {
    case .day:
      return 24 * 60 * 60
    case .week:
      return 7 * 24 * 60 * 60
    case .month:
      return 30 * 24 * 60 * 60
    }
  }
}

private enum CodexTrendCategory: CaseIterable {
  case remaining, used, credit

  var title: String {
    switch self {
    case .remaining: return L10n.text("trends.codex.remaining", "剩余额度")
    case .used: return L10n.text("trends.codex.used", "已用额度")
    case .credit: return "Credit"
    }
  }
}

enum UsageTrendDestination {
  case metric(providerID: ProviderID, metric: UsageMetric)
  case creditBalance
}

@MainActor
final class UsageTrendNavigation: ObservableObject {
  @Published var destination: UsageTrendDestination?
}

struct UsageTrendView: View {
  @EnvironmentObject private var model: AppModel
  @ObservedObject var navigation = UsageTrendNavigation()
  var onProjectionChange: ((UsageTrendProjection) -> Void)?
  var onViewportBoundsChange: ((CGRect, CGRect) -> Void)?
  @State private var selectedProviderID = ProviderID.codex
  @State private var selectedRange = UsageTrendRange.week
  @State private var selectedWindowID = ""
  @State private var requestedWindow: UsageTrendWindowOption?
  @State private var selectedAccountID = UsageTrendAccountOption.all
  @State private var selectedCreditAccountID = UsageTrendAccountOption.all
  @State private var codexTrendCategory = CodexTrendCategory.remaining
  @State private var showsCreditBalance = false
  @State private var projection = UsageTrendProjection.empty
  @State private var hoverState = UsageTrendHoverState()
  @State private var showEarlierEvents = false
  @State private var contentHeight: CGFloat = 0

  var body: some View {
    GeometryReader { viewport in
      let needsScrolling = contentHeight > viewport.size.height + 0.5
      ScrollView(.vertical, showsIndicators: needsScrolling) {
        content
          .frame(minHeight: viewport.size.height, alignment: .topLeading)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .topLeading)
          .background {
            GeometryReader { geometry in
              Color.clear.preference(
                key: UsageTrendContentHeightKey.self, value: geometry.size.height)
            }
          }
      }
      .scrollDisabled(!needsScrolling)
      .onPreferenceChange(UsageTrendContentHeightKey.self) { contentHeight = $0 }
      .onChange(of: viewport.size) { _ in hoverState.clear() }
    }
    .frame(minWidth: 680, minHeight: 600)
    .environment(\.locale, model.appLanguage.locale)
    .onPreferenceChange(UsageTrendViewportBoundsKey.self) { bounds in
      if let title = bounds["title"], let footer = bounds["footer"] {
        onViewportBoundsChange?(title, footer)
      }
    }
    .onAppear(perform: synchronizeSelection)
    .onAppear(perform: rebuildChartData)
    .onChange(of: providerIDs) { _ in
      synchronizeSelection()
    }
    .onReceive(navigation.$destination) { destination in
      if let destination { navigate(to: destination) }
    }
    .onChange(of: selectedRange) { _ in
      hoverState.clear()
      rebuildChartData()
    }
    .onChange(of: codexTrendMode) { _ in rebuildChartData() }
    .onChange(of: model.usageHistory) { _ in
      rebuildChartData()
    }
    .onChange(of: model.state(for: selectedProviderID)?.accountScope) { _ in
      rebuildChartData()
    }
    .onChange(of: model.appLanguage) { _ in
      hoverState.clear()
      rebuildChartData()
    }
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 12) {
        Text(L10n.text("trends.title", "用量"))
          .accessibilityIdentifier("usage-trend-title")
          .font(.system(size: 20, weight: .semibold))
          .background(viewportBounds("title"))

        Spacer()

        if !providerIDs.isEmpty {
          Picker(
            L10n.text("trends.provider", "数据源"),
            selection: Binding(get: { selectedProviderID }, set: selectProvider)
          ) {
            ForEach(providerIDs, id: \.self) { providerID in
              Text(ProviderCatalog.metadata(for: providerID).name)
                .tag(providerID)
            }
          }
          .labelsHidden()
          .frame(width: 190)

          Picker("", selection: $selectedRange) {
            ForEach(UsageTrendRange.allCases) { range in
              Text(range.title).tag(range)
            }
          }
          .labelsHidden()
          .pickerStyle(.segmented)
          .frame(width: 220)
        }
      }

      if selectedProviderID == .codex, providerIDs.contains(.codex) {
        HStack {
          Picker(L10n.text("trends.codex.view", "显示"), selection: $codexTrendCategory) {
            ForEach(CodexTrendCategory.allCases, id: \.self) { category in
              Text(category.title).tag(category)
            }
          }
          .pickerStyle(.segmented)
          .frame(maxWidth: 360)
          Spacer()
          CodexResetNewsButton(model: model, iconOnly: false)
            .fixedSize()
        }
      }

      if !isCreditTrend, !projection.windows.isEmpty {
        Picker(
          L10n.text("monitor.trendWindow", "额度窗口"),
          selection: Binding(
            get: { projection.selectedWindowID },
            set: {
              selectedWindowID = $0
              rebuildChartData()
            }
          )
        ) {
          ForEach(projection.windows) { option in
            Text([option.title, option.unit].compactMap { $0 }.joined(separator: " · ")).tag(
              option.id)
          }
        }
      }
      if projection.accounts.count > 1 {
        Picker(
          L10n.text("trends.accountScope", "记录来源"),
          selection: Binding(
            get: { projection.selectedAccountID },
            set: {
              if isCreditTrend { selectedCreditAccountID = $0 } else { selectedAccountID = $0 }
              rebuildChartData()
            }
          )
        ) {
          if !isCreditTrend {
            Text(L10n.text("trends.allLocalHistory", "全部本机记录")).tag(UsageTrendAccountOption.all)
          }
          ForEach(projection.accounts) { account in
            Text(accountTitle(account)).tag(account.id)
          }
        }
      }

      if !providerIDs.isEmpty, isCreditTrend || !chartData.points.isEmpty {
        chartHeader
      }

      if providerIDs.isEmpty {
        emptyState(
          symbol: "chart.line.uptrend.xyaxis",
          text: L10n.text(
            "trends.noProviders",
            "启用并成功刷新一个数据源后即可查看趋势"
          )
        )
      } else if chartData.points.isEmpty {
        emptyState(
          symbol: "clock.arrow.circlepath",
          text: isCreditConsumptionTrend
            ? L10n.text("trends.codex.creditsEmpty", "同一账户有两次连续的余额采样后，即可查看 Credit 消耗估算。")
            : L10n.text("trends.empty", "成功刷新后，这里会显示用量变化")
        )
      } else {
        trendChart
          .frame(minHeight: 250)
        if model.preferences.showForecast {
          TimelineView(.periodic(from: .now, by: 60)) { context in
            forecastContent(at: context.date)
          }
        }
        if isCreditConsumptionTrend {
          Text(L10n.text(
            "trends.codex.creditMethod",
            "累计连续采样之间的余额减少量。到期、充值或余额调整可能影响估算。"))
            .font(.system(size: 10)).foregroundStyle(.secondary)
        }
        let events = visibleEvents
        if !events.isEmpty {
          VStack(alignment: .leading, spacing: 4) {
            if events.count > 4 {
              Button(showEarlierEvents
                ? L10n.text("trends.showRecentEvents", "仅看最近 4 条")
                : L10n.format("trends.showAllEvents", "查看全部 %d 条事件", events.count)
              ) { showEarlierEvents.toggle() }
              .font(.caption)
            }
            ForEach(showEarlierEvents ? events : Array(events.suffix(4))) { event in
              HStack(spacing: 6) {
                Text(UsageTrendFormatting.dateText(event.date) + " · " + event.title)
                  .foregroundStyle(.secondary)
                if let id = event.codexAnnouncementID, let url = CodexResetAnnouncement.postURL(id) {
                  Link(L10n.text("resets.original", "原帖 ↗"), destination: url)
                    .help(L10n.text("resets.reason", "根据本机额度和重置时间变化，匹配 Tibo 的完成公告。"))
                }
              }
              .font(.system(size: 10))
            }
          }
        }
        if chartData.segments.count > 1 {
          Text(L10n.text("monitor.chartGaps", "曲线空档表示采样中断或记录来源变化。"))
            .font(.system(size: 10)).foregroundStyle(.secondary)
        }
      }

      HStack {
        Text(L10n.format("trends.sampleCount", "当前视图 %d 条记录", chartData.points.count))
          .accessibilityIdentifier("usage-trend-sample-count")
        if projection.includesLegacy {
          Text(L10n.text("trends.legacyIncluded", "含未标记账户的旧记录"))
        }
      }
      .font(.system(size: 10))
      .foregroundStyle(.secondary)

      Text(
        L10n.format(
          "monitor.recordingNote", "仅保存在本机，最多保留 %d 天成功刷新记录", model.preferences.retentionDays)
      )
      .font(.system(size: 10))
      .foregroundStyle(.tertiary)
      .accessibilityIdentifier("usage-trend-footer")
      .background(viewportBounds("footer"))
    }
    .padding(24)
  }

  private var chartHeader: some View {
    HStack(spacing: 8) {
      ProviderIcon(
        providerID: selectedProviderID,
        fallbackSymbolName: selectedMetadata.symbolName,
        size: 24
      )
      Text(selectedMetadata.name)
        .font(.system(size: 14, weight: .semibold))
      Spacer()

      if isCreditTrend {
        let label = showsCreditBalance
          ? L10n.text("trends.codex.creditBalanceMode", "剩余")
          : L10n.text("trends.codex.creditConsumptionMode", "消耗")
        Toggle(label, isOn: $showsCreditBalance)
          .toggleStyle(.switch)
          .controlSize(.small)
          .accessibilityLabel(L10n.text("trends.codex.showCreditBalance", "显示余额"))
          .padding(.trailing, latestPoints.isEmpty ? 0 : 4)
      }

      ForEach(latestPoints) { point in
        VStack(alignment: .trailing, spacing: 1) {
          Text(point.metricLabel)
            .font(.system(size: 9))
            .foregroundStyle(.secondary)
          Text(displayText(for: point))
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .monospacedDigit()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.05)))
      }
    }
  }

  private func viewportBounds(_ region: String) -> some View {
    GeometryReader { geometry in
      Color.clear.preference(
        key: UsageTrendViewportBoundsKey.self, value: [region: geometry.frame(in: .global)])
    }
  }

  @ViewBuilder
  private var trendChart: some View {
    ZStack {
      if chartData.points.first?.scale == .percent {
        chart
          .chartYScale(domain: 0...100)
      } else {
        chart
      }
      UsageTrendHoverOverlay(state: hoverState)
    }
  }

  private var chart: some View {
    let valueLabel = L10n.text("trends.value", "用量")
    return Chart {
      ForEach(chartData.linePoints) { point in
        LineMark(
          x: .value("Time", point.recordedAt),
          y: .value(valueLabel, point.value),
          series: .value("Segment", chartData.lineSeries(for: point))
        )
        .foregroundStyle(by: .value("Metric", point.metricLabel))
        .interpolationMethod(.linear)

        if chartData.isIsolated(point) {
          PointMark(
            x: .value("Time", point.recordedAt),
            y: .value(valueLabel, point.value)
          )
          .foregroundStyle(by: .value("Metric", point.metricLabel))
        }
      }
      ForEach(visibleEvents) { event in
        RuleMark(x: .value("Event", event.date))
          .foregroundStyle(Color.secondary.opacity(0.3))
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
      }
    }
    .chartLegend(position: .top, alignment: .leading, spacing: 12)
    .chartOverlay { proxy in
      GeometryReader { geometry in
        Rectangle()
          .fill(Color.clear)
          .contentShape(Rectangle())
          .onContinuousHover { phase in
            updateHoverSelection(
              phase: phase,
              proxy: proxy,
              geometry: geometry
            )
          }
      }
    }
  }

  private var providerIDs: [ProviderID] {
    model.trendProviderIDs
  }

  private var selectedMetadata: ProviderMetadata {
    ProviderCatalog.metadata(for: selectedProviderID)
  }

  private var chartData: UsageTrendChartData { projection.chartData }
  private var codexTrendMode: CodexTrendMode {
    switch codexTrendCategory {
    case .remaining: return .remaining
    case .used: return .used
    case .credit: return showsCreditBalance ? .creditRemaining : .creditConsumption
    }
  }
  private var isCreditTrend: Bool { selectedProviderID == .codex && codexTrendMode.isCredit }
  private var isCreditConsumptionTrend: Bool {
    selectedProviderID == .codex && codexTrendMode == .creditConsumption
  }

  private func accountTitle(_ account: UsageTrendAccountOption) -> String {
    if account.id == UsageTrendAccountOption.legacy {
      return L10n.text("trends.legacyHistory", "旧记录（未标记账户）")
    }
    if account.id == projection.currentAccountID {
      return L10n.text("trends.currentAccount", "当前账户")
    }
    return L10n.text("monitor.historicalAccount", "历史账户记录") + " · "
      + UsageTrendFormatting.dateText(account.lastRecordedAt)
  }

  private var visibleEvents: [UsageHistoryEvent] {
    guard !chartData.points.isEmpty else { return [] }
    let now = Date()
    let cutoff = now.addingTimeInterval(-selectedRange.duration)
    let metricIDs = Set(chartData.points.map(\.metricID))
    let scopes = Set(chartData.points.map(\.accountScope))
    return model.usageEvents.filter {
      $0.providerID == selectedProviderID
        && (!isCreditTrend || $0.kind == .planChange)
        && (scopes.contains($0.accountScope) || $0.previousScope.map { scopes.contains($0) } == true)
        && $0.matches(metricIDs)
        && $0.date >= cutoff && $0.date <= now
    }
  }

  private func forecastContent(at now: Date) -> some View {
    let state = model.state(for: selectedProviderID)
    let forecasts = projection.forecasts.filter { forecast in
      let window = state?.metrics.first { $0.id == forecast.point.metricID }
      let reset = state?.accountScope == forecast.point.accountScope ? window?.resetsAt : nil
      return now.timeIntervalSince(forecast.point.recordedAt) <= UsageHistoryInsights.maximumContinuousGap
        && (forecast.estimatedAt.map { $0 > now } ?? true)
        && (reset.map { $0 > now } ?? true)
    }
    return VStack(alignment: .leading, spacing: 4) {
      if forecasts.isEmpty {
        let needsSource = !isCreditTrend && chartData.latestPoints.count > 1
          && (selectedProviderID != .codex
            || (projection.selectedAccountID == UsageTrendAccountOption.all && projection.accounts.count > 1
              && !projection.accounts.contains { $0.id == projection.currentAccountID }))
        Text(needsSource
          ? L10n.text("trends.chooseForecastSource", "选择单个用量窗口与记录来源后可查看估算。")
          : L10n.text("monitor.insufficientForecast", "连续样本不足、数据过旧或近期没有消耗，暂不预测耗尽时间。"))
      } else {
        ForEach(forecasts) { forecast in
          if !isCreditTrend, chartData.windowLatestPoints.count > 1 {
            Text(forecast.point.metricLabel + " · " + forecastText(forecast, now: now))
          } else {
            Text(forecastText(forecast, now: now))
          }
        }
      }
    }
    .font(.system(size: 11))
    .foregroundStyle(.secondary)
  }

  private func forecastText(_ forecast: UsageTrendForecast, now: Date) -> String {
    guard let estimate = forecast.estimatedAt else {
      return isCreditTrend
        ? L10n.text("trends.codex.creditsExhausted", "最近一次刷新时 Credit 余额已耗尽。")
        : L10n.text("trends.codex.quotaExhausted", "最近一次刷新时额度已用完。")
    }
    if let state = model.state(for: selectedProviderID), state.accountScope == forecast.point.accountScope,
      let reset = state.metrics.first(where: { $0.id == forecast.point.metricID })?.resetsAt,
      reset > now, estimate >= reset
    {
      return L10n.text("monitor.forecastCoversReset", "按近期速度，预计可用至本轮重置（估算）。")
    }
    if isCreditTrend {
      return L10n.format(
        "trends.codex.creditForecast", "按近期余额变化，预计在 %@耗尽。",
        UsagePresentation.fullDate(estimate))
    }
    return L10n.format(
      "monitor.forecastExhaustion", "按近期速度，可能在 %@耗尽（估算，未考虑后续重置或充值）。",
      UsagePresentation.fullDate(estimate))
  }

  private var latestPoints: [UsageHistoryPoint] {
    chartData.windowLatestPoints
  }

  private func displayText(for point: UsageHistoryPoint) -> String {
    UsageTrendFormatting.displayText(for: point)
  }

  private func synchronizeSelection() {
    guard let firstProviderID = providerIDs.first else { return }
    if !providerIDs.contains(selectedProviderID) {
      selectProvider(firstProviderID)
    }
  }

  private func selectProvider(_ providerID: ProviderID) {
    selectedProviderID = providerID
    selectedWindowID = ""
    requestedWindow = nil
    selectedAccountID = UsageTrendAccountOption.all
    rebuildChartData()
  }

  private func navigate(to destination: UsageTrendDestination) {
    selectedAccountID = UsageTrendAccountOption.all
    selectedWindowID = ""
    requestedWindow = nil
    switch destination {
    case .metric(let providerID, let metric):
      selectedProviderID = providerID
      codexTrendCategory = .remaining
      if let point = UsageHistoryStore.historyPoint(
        providerID: providerID, metric: metric, recordedAt: .distantPast)
      {
        let window = UsageTrendWindowOption(point: point)
        requestedWindow = window
        selectedWindowID = window.id
      }
    case .creditBalance:
      selectedProviderID = .codex
      codexTrendCategory = .credit
      showsCreditBalance = true
      selectedCreditAccountID = UsageTrendAccountOption.all
    }
    rebuildChartData()
  }

  private func rebuildChartData() {
    hoverState.clear()
    let state = model.state(for: selectedProviderID)
    let query = UsageTrendQuery(
      history: model.usageHistory, providerID: selectedProviderID,
      duration: selectedRange.duration,
      currentAccountScope: state?.accountScope,
      now: Date(), preferredMetricID: state?.summaryMetric?.id,
      language: model.appLanguage, codexMode: codexTrendMode,
      currentCodexAccountKey: state?.codexPlan?.accountKey, requestedWindow: requestedWindow)
    projection = query.projection(
      selectedWindowID: isCreditTrend ? "" : selectedWindowID,
      selectedAccountID: isCreditTrend ? selectedCreditAccountID : selectedAccountID)
    if !isCreditTrend {
      selectedWindowID = projection.selectedWindowID
      selectedAccountID = projection.selectedAccountID
    }
    onProjectionChange?(projection)
  }

  private func updateHoverSelection(
    phase: HoverPhase,
    proxy: ChartProxy,
    geometry: GeometryProxy
  ) {
    switch phase {
    case .active(let location):
      let plotFrame = geometry[proxy.plotAreaFrame]
      guard plotFrame.contains(location) else {
        hoverState.clear()
        return
      }
      let xPosition = location.x - plotFrame.origin.x
      guard let date: Date = proxy.value(atX: xPosition) else {
        hoverState.clear()
        return
      }
      guard !chartData.isGap(at: date) else {
        hoverState.clear()
        return
      }
      guard
        let timestamp = chartData.nearestTimestamp(to: date),
        let snappedX = proxy.position(forX: timestamp)
      else { return }
      hoverState.update(
        UsageTrendHoverSelection(
          timestamp: timestamp,
          points: chartData.values(at: timestamp),
          x: plotFrame.minX + snappedX,
          plotFrame: plotFrame
        )
      )
    case .ended:
      hoverState.clear()
    }
  }

  private func emptyState(symbol: String, text: String) -> some View {
    VStack(spacing: 10) {
      Image(systemName: symbol)
        .font(.system(size: 28))
        .foregroundStyle(.tertiary)
      Text(text)
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .frame(minHeight: 300)
  }
}

private struct UsageTrendHoverSelection: Equatable {
  let timestamp: Date
  let points: [UsageHistoryPoint]
  let x: CGFloat
  let plotFrame: CGRect
}

@MainActor
private final class UsageTrendHoverState: ObservableObject {
  @Published private(set) var selection: UsageTrendHoverSelection?

  func update(_ selection: UsageTrendHoverSelection) {
    guard self.selection != selection else { return }
    self.selection = selection
  }

  func clear() {
    guard selection != nil else { return }
    selection = nil
  }
}

private struct UsageTrendHoverOverlay: View {
  @ObservedObject var state: UsageTrendHoverState

  var body: some View {
    GeometryReader { geometry in
      if let selection = state.selection {
        Path { path in
          path.move(to: CGPoint(x: selection.x, y: selection.plotFrame.minY))
          path.addLine(to: CGPoint(x: selection.x, y: selection.plotFrame.maxY))
        }
        .stroke(
          Color.secondary.opacity(0.8),
          style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [4, 4])
        )

        tooltip(for: selection)
          .frame(width: 160)
          .position(
            x: tooltipCenterX(selection: selection, width: geometry.size.width),
            y: selection.plotFrame.minY + 58
          )
      }
    }
    .allowsHitTesting(false)
  }

  private func tooltip(for selection: UsageTrendHoverSelection) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(UsageTrendFormatting.dateText(selection.timestamp))
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.primary)
        .monospacedDigit()

      ForEach(selection.points) { point in
        HStack(spacing: 12) {
          Text(point.metricLabel)
            .foregroundStyle(.secondary)
          Spacer(minLength: 8)
          Text(UsageTrendFormatting.displayText(for: point))
            .fontWeight(.semibold)
            .monospacedDigit()
        }
        .font(.system(size: 10))
      }
    }
    .padding(.horizontal, 9)
    .padding(.vertical, 7)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    .overlay(
      RoundedRectangle(cornerRadius: 8)
        .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
    )
    .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
  }

  private func tooltipCenterX(
    selection: UsageTrendHoverSelection,
    width: CGFloat
  ) -> CGFloat {
    let halfWidth: CGFloat = 80
    let preferred =
      selection.x < selection.plotFrame.midX
      ? selection.x + halfWidth + 8
      : selection.x - halfWidth - 8
    return min(max(preferred, halfWidth), width - halfWidth)
  }
}

@MainActor
enum UsageTrendFormatting {
  private static var numberFormatters: [String: NumberFormatter] = [:]
  private static var dateFormatters: [String: DateFormatter] = [:]

  static func displayText(for point: UsageHistoryPoint) -> String {
    let maximumFractionDigits = point.scale == .currency ? 2 : 1
    let minimumFractionDigits = point.scale == .currency ? 2 : 0
    let locale = L10n.locale
    let key = "\(locale.identifier):\(minimumFractionDigits):\(maximumFractionDigits)"
    let formatter: NumberFormatter
    if let cachedFormatter = numberFormatters[key] {
      formatter = cachedFormatter
    } else {
      let newFormatter = NumberFormatter()
      newFormatter.locale = locale
      newFormatter.numberStyle = .decimal
      newFormatter.maximumFractionDigits = maximumFractionDigits
      newFormatter.minimumFractionDigits = minimumFractionDigits
      numberFormatters[key] = newFormatter
      formatter = newFormatter
    }
    let number = formatter.string(from: NSNumber(value: point.value)) ?? "\(point.value)"
    switch point.scale {
    case .percent:
      return "\(number)%"
    case .currency:
      switch point.unit?.uppercased() {
      case "CNY":
        return "¥\(number)"
      case "USD":
        return "$\(number)"
      default:
        return [point.unit, number].compactMap { $0 }.joined(separator: " ")
      }
    case .quantity:
      return [number, point.unit].compactMap { $0 }.joined(separator: " ")
    }
  }

  static func dateText(_ date: Date) -> String {
    let locale = L10n.locale
    let timeZone = TimeZone.current
    let key = "\(locale.identifier):\(timeZone.identifier)"
    let formatter: DateFormatter
    if let cachedFormatter = dateFormatters[key] {
      formatter = cachedFormatter
    } else {
      let newFormatter = DateFormatter()
      newFormatter.locale = locale
      newFormatter.timeZone = timeZone
      newFormatter.dateStyle = .medium
      newFormatter.timeStyle = .short
      dateFormatters[key] = newFormatter
      formatter = newFormatter
    }
    return formatter.string(from: date)
  }
}

struct UsageTrendChartData: Equatable {
  static let empty = UsageTrendChartData(points: [])

  let points: [UsageHistoryPoint]
  let linePoints: [UsageHistoryPoint]
  let segments: [[UsageHistoryPoint]]
  let seriesCounts: [String: Int]
  let latestPoints: [UsageHistoryPoint]
  let windowLatestPoints: [UsageHistoryPoint]
  private let lineSeriesByPointID: [String: String]
  private let isolatedPointIDs: Set<String>
  private let timestamps: [Date]
  private let hoverSeries: [[UsageHistoryPoint]]

  init(points: [UsageHistoryPoint], splitOnSourceChange: Bool = false) {
    let orderedPoints = points.sorted { $0.recordedAt < $1.recordedAt }
    self.points = orderedPoints
    segments = UsageHistoryInsights.segments(orderedPoints, splitOnSourceChange: splitOnSourceChange)
    var lineSeriesByPointID: [String: String] = [:]
    var isolatedPointIDs = Set<String>()
    var interior = Set<String>()
    for segment in segments {
      guard let first = segment.first else { continue }
      let segmentID = first.id
      for (index, point) in segment.enumerated() {
        let id = point.id
        lineSeriesByPointID[id] = segmentID
        guard index > 0, index + 1 < segment.count else { continue }
        let left = segment[index - 1], right = segment[index + 1]
        let dt1 = point.recordedAt.timeIntervalSince(left.recordedAt)
        let dt2 = right.recordedAt.timeIntervalSince(point.recordedAt)
        // Linear marks need only the ends of each straight run. Keep the original
        // sample index for hover, forecasts, counts, and export.
        if dt1 > 0, dt2 > 0, left.metricLabel == point.metricLabel,
          point.metricLabel == right.metricLabel,
          (point.value - left.value) * dt2 == (right.value - point.value) * dt1 {
          interior.insert(id)
        }
      }
      if segment.count == 1 { isolatedPointIDs.insert(first.id) }
    }
    linePoints = interior.isEmpty ? orderedPoints : orderedPoints.filter { !interior.contains($0.id) }
    self.lineSeriesByPointID = lineSeriesByPointID
    self.isolatedPointIDs = isolatedPointIDs
    // Hover and headline values share one chronological index per visible window.
    // Account metadata still partitions plotted lines, but must not duplicate a window's value.
    let windowSeries = Dictionary(grouping: orderedPoints, by: UsageTrendQuery.windowID).values.map
    { points in
      points.sorted {
        if $0.recordedAt != $1.recordedAt { return $0.recordedAt < $1.recordedAt }
        return ($0.accountScope ?? "") < ($1.accountScope ?? "")
      }
    }
    hoverSeries = windowSeries
    windowLatestPoints = windowSeries.compactMap(\.last).sorted { $0.metricLabel < $1.metricLabel }
    let groupedPoints = Dictionary(grouping: orderedPoints, by: \.seriesID)
    seriesCounts = groupedPoints.mapValues(\.count)
    let groupedSeries = Array(groupedPoints.values)
    latestPoints =
      groupedSeries
      .compactMap(\.last)
      .sorted { $0.metricLabel < $1.metricLabel }
    timestamps = Array(Set(orderedPoints.map(\.recordedAt))).sorted()
  }

  func lineSeries(for point: UsageHistoryPoint) -> String {
    lineSeriesByPointID[point.id] ?? point.seriesID
  }

  func isIsolated(_ point: UsageHistoryPoint) -> Bool { isolatedPointIDs.contains(point.id) }

  func isGap(at date: Date) -> Bool {
    guard let first = points.first, let last = points.last,
      date >= first.recordedAt, date <= last.recordedAt
    else { return true }
    return !segments.contains { segment in
      guard let start = segment.first, let end = segment.last else { return false }
      return date >= start.recordedAt && date <= end.recordedAt
    }
  }

  func nearestTimestamp(to target: Date) -> Date? {
    UsageTrendSelection.nearestTimestamp(to: target, in: timestamps)
  }

  func values(at timestamp: Date?) -> [UsageHistoryPoint] {
    guard let timestamp else { return [] }
    return UsageTrendSelection.values(at: timestamp, in: hoverSeries)
  }
}

enum UsageTrendSelection {
  static func nearestTimestamp(
    to target: Date,
    in timestamps: [Date]
  ) -> Date? {
    guard !timestamps.isEmpty else { return nil }

    var lowerBound = 0
    var upperBound = timestamps.count
    while lowerBound < upperBound {
      let middle = (lowerBound + upperBound) / 2
      if timestamps[middle] < target {
        lowerBound = middle + 1
      } else {
        upperBound = middle
      }
    }

    if lowerBound == 0 { return timestamps[0] }
    if lowerBound == timestamps.count { return timestamps[timestamps.count - 1] }
    let previous = timestamps[lowerBound - 1]
    let next = timestamps[lowerBound]
    return target.timeIntervalSince(previous) <= next.timeIntervalSince(target)
      ? previous
      : next
  }

  static func values(
    at timestamp: Date,
    in series: [[UsageHistoryPoint]]
  ) -> [UsageHistoryPoint] {
    series
      .compactMap { ordered in
        guard !ordered.isEmpty else { return nil }
        var lowerBound = 0
        var upperBound = ordered.count
        while lowerBound < upperBound {
          let middle = (lowerBound + upperBound) / 2
          if ordered[middle].recordedAt <= timestamp {
            lowerBound = middle + 1
          } else {
            upperBound = middle
          }
        }
        guard lowerBound > 0 else { return nil }
        let point = ordered[lowerBound - 1]
        return timestamp.timeIntervalSince(point.recordedAt)
          <= UsageHistoryInsights.maximumContinuousGap ? point : nil
      }
      .sorted { $0.metricLabel < $1.metricLabel }
  }
}

@MainActor
final class UsageTrendWindowController: NSWindowController, NSWindowDelegate {
  static let shared = UsageTrendWindowController()
  private let navigation = UsageTrendNavigation()

  func show(model: AppModel, destination: UsageTrendDestination? = nil) {
    if let destination {
      navigation.destination = destination
    } else if window == nil {
      navigation.destination = nil
    }
    let preferredScreen = NSApp.keyWindow?.screen ?? screenContainingMouse
    let trendWindow = window ?? makeWindow(model: model, screen: preferredScreen)
    updateLocalization()
    WindowPresentationPolicy.natural.apply(to: trendWindow)
    showWindow(nil)
    trendWindow.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  func updateLocalization() {
    window?.title = L10n.text("trends.title", "用量")
  }

  private func makeWindow(model: AppModel, screen: NSScreen?) -> NSWindow {
    let rootView = AnyView(
      UsageTrendView(navigation: navigation)
        .environmentObject(model)
    )
    let trendWindow = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 700, height: 650),
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false
    )
    trendWindow.title = L10n.text("trends.title", "用量")
    trendWindow.contentViewController = NSHostingController(rootView: rootView)
    trendWindow.delegate = self
    trendWindow.isReleasedWhenClosed = false
    trendWindow.contentMinSize = NSSize(width: 680, height: 600)
    center(trendWindow, on: screen)

    window = trendWindow
    return trendWindow
  }

  private var screenContainingMouse: NSScreen? {
    let mouseLocation = NSEvent.mouseLocation
    return NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
      ?? NSScreen.main
  }

  private func center(_ window: NSWindow, on screen: NSScreen?) {
    guard let screen else {
      window.center()
      return
    }
    let visibleFrame = screen.visibleFrame
    window.setFrameOrigin(
      NSPoint(
        x: visibleFrame.midX - window.frame.width / 2,
        y: visibleFrame.midY - window.frame.height / 2
      )
    )
  }

  func windowWillClose(_ notification: Notification) {
    guard notification.object as? NSWindow === window else { return }
    window = nil
  }
}

private struct UsageTrendViewportBoundsKey: PreferenceKey {
  static let defaultValue: [String: CGRect] = [:]
  static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
    value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
  }
}

private struct UsageTrendContentHeightKey: PreferenceKey {
  static let defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
    value = max(value, nextValue())
  }
}
