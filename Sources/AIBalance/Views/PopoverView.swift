import SwiftUI
import Charts
import AppKit

/// 点击顶部状态栏后弹出的主详情面板
/// 支持紧凑按需展开、趋势图鼠标悬停查数、API 总余额胶囊快切、以及「跟随系统 / 白天 / 夜间」三档皮肤
struct PopoverView: View {
    @Bindable var manager: BalanceManager
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var systemColorScheme

    @State private var expandedChartAccountIds: Set<UUID> = []
    @State private var hoveredSparkPoint: SparkPoint?
    @State private var bodyHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 38

    /// 允许弹窗占用的最大高度（留出菜单栏与屏幕底部安全边距）
    private var maxAllowedPopoverHeight: CGFloat {
        let screenHeight = NSScreen.main?.visibleFrame.height ?? 820
        return max(420, floor(screenHeight * 0.82))
    }

    private var isDark: Bool {
        switch manager.settings.appearanceMode {
        case .system: return systemColorScheme == .dark
        case .light: return false
        case .dark: return true
        }
    }

    private var preferredScheme: ColorScheme? {
        switch manager.settings.appearanceMode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    private var primaryText: Color {
        isDark ? .white : Color(hex: "#0F172A")
    }

    private var secondaryText: Color {
        isDark ? .white.opacity(0.64) : Color(hex: "#475569")
    }

    private var tertiaryText: Color {
        isDark ? .white.opacity(0.46) : Color(hex: "#64748B")
    }

    private var lineColor: Color {
        isDark ? Color(hex: "#4A9EFF") : Color(hex: "#2563EB")
    }

    private var enabledAccounts: [ProviderAccount] {
        manager.accounts.filter(\.isEnabled)
    }

    var body: some View {
        let maxBodyHeight = max(240, maxAllowedPopoverHeight - footerHeight)
        let needsScroll = bodyHeight > maxBodyHeight
        let targetWindowHeight = min(
            maxAllowedPopoverHeight,
            max(180, (bodyHeight > 0 ? bodyHeight : 360) + footerHeight)
        )

        VStack(spacing: 0) {
            if needsScroll {
                ScrollView(.vertical, showsIndicators: false) {
                    mainBodyContent
                }
                .frame(height: maxBodyHeight)
            } else {
                mainBodyContent
            }

            Divider().overlay(isDark ? Color.white.opacity(0.1) : Color.black.opacity(0.08))
            footerSection
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear {
                                let h = ceil(geo.size.height) + 1
                                if abs(footerHeight - h) > 0.5 { footerHeight = h }
                            }
                            .onChange(of: geo.size.height) { _, newVal in
                                let h = ceil(newVal) + 1
                                if abs(footerHeight - h) > 0.5 { footerHeight = h }
                            }
                    }
                )
        }
        .frame(width: 396)
        .background(
            WindowHeightSyncView(targetSize: NSSize(width: 396, height: targetWindowHeight))
        )
        .background {
            ZStack {
                if isDark {
                    LinearGradient(
                        colors: [
                            Color(hex: "#0F1E34"),
                            Color(hex: "#162030"),
                            Color(hex: "#1C1E26")
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    RadialGradient(
                        colors: [Color(hex: "#9A5B2C").opacity(0.28), .clear],
                        center: .trailing,
                        startRadius: 20,
                        endRadius: 230
                    )
                } else {
                    LinearGradient(
                        colors: [
                            Color(hex: "#F2F6FC"),
                            Color(hex: "#F6F8FB"),
                            Color(hex: "#FAF7F2")
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    RadialGradient(
                        colors: [Color(hex: "#F59E0B").opacity(0.11), .clear],
                        center: .trailing,
                        startRadius: 20,
                        endRadius: 230
                    )
                }
            }
            .ignoresSafeArea()
        }
        .preferredColorScheme(preferredScheme)
    }

    /// 主体内容（测量真实高度，确保窗口精准伸缩、不裁切顶部与底部）
    private var mainBodyContent: some View {
        VStack(spacing: 0) {
            if manager.isDemoMode {
                demoBanner
            }

            if manager.accounts.isEmpty {
                emptyStateView
            } else {
                VStack(spacing: 11) {
                    dailyUsageHeaderCard

                    ForEach(Array(enabledAccounts.enumerated()), id: \.element.id) { idx, account in
                        AccountCardView(
                            account: account,
                            state: manager.states[account.id] ?? .idle,
                            todayTokens: manager.todayTokens(for: account),
                            modelUsages: manager.modelUsages(for: account),
                            historyPoints: manager.historyPoints(for: account.id),
                            dailyBars: manager.dailyTokenBars(for: account),
                            isDark: isDark,
                            isPinned: manager.settings.displayMode == .pinnedAccount && manager.settings.pinnedAccountId == account.id,
                            isChartExpanded: expandedChartAccountIds.contains(account.id),
                            canMoveUp: idx > 0,
                            canMoveDown: idx < enabledAccounts.count - 1,
                            onRefresh: {
                                Task { await manager.refresh(account: account) }
                            },
                            onPin: {
                                togglePin(account)
                            },
                            onToggleChart: {
                                withAnimation(.spring(duration: 0.25)) {
                                    if expandedChartAccountIds.contains(account.id) {
                                        expandedChartAccountIds.remove(account.id)
                                    } else {
                                        expandedChartAccountIds.insert(account.id)
                                    }
                                }
                            },
                            onMoveUp: {
                                withAnimation(.spring(duration: 0.25)) {
                                    manager.moveAccount(account, offset: -1)
                                }
                            },
                            onMoveDown: {
                                withAnimation(.spring(duration: 0.25)) {
                                    manager.moveAccount(account, offset: 1)
                                }
                            }
                        )
                    }
                }
                .padding(14)
            }
        }
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        let h = ceil(geo.size.height)
                        if abs(bodyHeight - h) > 0.5 { bodyHeight = h }
                    }
                    .onChange(of: geo.size.height) { _, newVal in
                        let h = ceil(newVal)
                        if abs(bodyHeight - h) > 0.5 { bodyHeight = h }
                    }
            }
        )
    }

    // MARK: - 顶部「AI 用量」看板 + API 总余额胶囊 + 今日悬停趋势图

    private var dailyUsageHeaderCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text("AI 用量")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(primaryText)

                // API 总余额胶囊徽章（点击可快速在 ¥ CNY / $ USD 之间切换）
                if let totalBalance = manager.totalSummaryBalance {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            manager.cycleSummaryCurrency()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "creditcard.fill")
                                .font(.system(size: 9.5))
                            Text(String(format: "总余额 %@%.2f", manager.settings.summaryCurrency.symbol, totalBalance))
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }
                        .foregroundStyle(isDark ? Color(hex: "#6EE7B7") : Color(hex: "#047857"))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(isDark ? Color(hex: "#10B981").opacity(0.16) : Color(hex: "#10B981").opacity(0.12))
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(isDark ? Color(hex: "#34D399").opacity(0.28) : Color(hex: "#10B981").opacity(0.25), lineWidth: 0.7)
                        )
                    }
                    .buttonStyle(.plain)
                    .help("API 平台折算总余额（点击切换 ¥ CNY / $ USD）")
                }

                Spacer()

                HStack(spacing: 8) {
                    if let hovered = hoveredSparkPoint {
                        Text(hovered.time.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 11.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(lineColor)
                    } else {
                        Text("今日")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(secondaryText)
                    }

                    Button {
                        Task { await manager.refreshAll() }
                    } label: {
                        if manager.isRefreshingAll {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(secondaryText)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(manager.isRefreshingAll || manager.isDemoMode)
                    .help("立即刷新全部平台")
                }
            }

            HStack(alignment: .bottom, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(displayBigWanNumber)
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(primaryText)
                        .contentTransition(.numericText())
                    Text("万 tokens")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(secondaryText)
                }

                Spacer(minLength: 8)

                miniTrendSparkline
                    .frame(width: 118, height: 44)
            }

            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(manager.activeSessionCountDisplay > 0 ? lineColor : tertiaryText.opacity(0.5))
                        .frame(width: 7, height: 7)
                    Text("\(manager.activeSessionCountDisplay) 个会话进行中")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(secondaryText)
                }

                Spacer()

                if hoveredSparkPoint != nil {
                    Text("滑动查看分时累计")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(lineColor.opacity(0.85))
                } else {
                    Text("今日共 \(manager.todaySessionCountDisplay) 个")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(tertiaryText)
                }
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
    }

    /// 顶部右侧迷你今日趋势曲线（以当日首次使用 AI 时刻为起点 + 支持鼠标悬停查数）
    private var miniTrendSparkline: some View {
        let points = buildTodayCumulativeSeries()
        let maxVal = max(1.0, (points.map(\.value).max() ?? 1.0) * 1.15)
        let domainStart = points.first?.time ?? Date().addingTimeInterval(-3600)
        let domainEnd = max(points.last?.time ?? Date(), domainStart.addingTimeInterval(60))

        return Chart {
            ForEach(points) { pt in
                AreaMark(
                    x: .value("时间", pt.time),
                    y: .value("用量", pt.value)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    LinearGradient(
                        colors: [lineColor.opacity(isDark ? 0.34 : 0.22), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("时间", pt.time),
                    y: .value("用量", pt.value)
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .foregroundStyle(lineColor)
            }

            if let hovered = hoveredSparkPoint {
                RuleMark(x: .value("时间", hovered.time))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    .foregroundStyle(lineColor.opacity(0.65))

                PointMark(
                    x: .value("时间", hovered.time),
                    y: .value("用量", hovered.value)
                )
                .symbolSize(40)
                .foregroundStyle(lineColor)
            } else if let last = points.last {
                PointMark(
                    x: .value("时间", last.time),
                    y: .value("用量", last.value)
                )
                .symbolSize(34)
                .foregroundStyle(lineColor)
            }
        }
        .chartXScale(domain: domainStart...domainEnd)
        .chartYScale(domain: 0...maxVal)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let loc):
                            guard manager.dailyUsage.totalTokens > 0, !points.isEmpty else { return }
                            let plotRect = proxy.plotFrame.map { geo[$0] } ?? CGRect(origin: .zero, size: geo.size)
                            guard plotRect.width > 0 else { return }
                            let ratio = max(0, min(1, (loc.x - plotRect.origin.x) / plotRect.width))
                            let idx = Int((ratio * Double(points.count - 1)).rounded())
                            hoveredSparkPoint = points[max(0, min(points.count - 1, idx))]
                        case .ended:
                            hoveredSparkPoint = nil
                        }
                    }
            }
        }
    }

    private struct SparkPoint: Identifiable {
        let id: Int
        let time: Date
        let value: Double
    }

    /// 将「当日首次使用 AI -> 当前时刻」均匀重采样为 40 个时间点，
    /// 既真实反映各时段累计曲线，又让鼠标划过任意位置都能丝滑连续显示对应时刻与累计用量
    private func buildTodayCumulativeSeries() -> [SparkPoint] {
        let now = Date()
        let startOfDay = Calendar.current.startOfDay(for: now)
        let currentTotal = Double(manager.dailyUsage.totalTokens)

        var events: [(time: Date, total: Double)] = []
        for pt in manager.dailyUsage.trendPoints.sorted(by: { $0.timestamp < $1.timestamp }) {
            let clamped = min(now, max(startOfDay, pt.timestamp))
            let val = Double(pt.totalTokens)
            if let last = events.last, abs(last.total - val) < 0.5 {
                continue
            }
            events.append((clamped, val))
        }

        if currentTotal <= 0 || events.isEmpty {
            return [
                SparkPoint(id: 0, time: now.addingTimeInterval(-3600), value: 0),
                SparkPoint(id: 1, time: now, value: max(0, currentTotal))
            ]
        }

        let firstTime = events[0].time
        let span = max(60, now.timeIntervalSince(firstTime))
        let originTime = max(startOfDay, firstTime.addingTimeInterval(-min(180, span * 0.04)))
        let totalSpan = max(60, now.timeIntervalSince(originTime))

        let sampleCount = 40
        var result: [SparkPoint] = []
        result.reserveCapacity(sampleCount)

        var eventIdx = 0
        var runningTotal: Double = 0

        for i in 0..<sampleCount {
            let progress = Double(i) / Double(sampleCount - 1)
            let sampleTime = (i == sampleCount - 1)
                ? now
                : originTime.addingTimeInterval(totalSpan * progress)

            while eventIdx < events.count && events[eventIdx].time <= sampleTime {
                runningTotal = max(runningTotal, events[eventIdx].total)
                eventIdx += 1
            }

            let finalValue = (i == sampleCount - 1) ? max(runningTotal, currentTotal) : runningTotal
            result.append(SparkPoint(id: i, time: sampleTime, value: finalValue))
        }
        return result
    }

    private var displayBigWanNumber: String {
        let rawTokens = hoveredSparkPoint?.value ?? Double(manager.dailyUsage.totalTokens)
        let wan = rawTokens / 10_000.0
        if wan >= 100 {
            let nf = NumberFormatter()
            nf.numberStyle = .decimal
            nf.maximumFractionDigits = 0
            return nf.string(from: NSNumber(value: wan)) ?? String(format: "%.0f", wan)
        } else if wan >= 10 {
            return String(format: "%.1f", wan)
        } else {
            return String(format: "%.2f", wan)
        }
    }

    // MARK: - 演示模式提示条

    private var demoBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye.fill")
                .font(.system(size: 11))
                .foregroundStyle(lineColor)
            Text("当前为示例预览数据")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(primaryText.opacity(0.9))
            Spacer()
            Button("退出示例") {
                manager.exitDemoMode()
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(lineColor.opacity(isDark ? 0.18 : 0.1))
    }

    // MARK: - 空状态引导

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 32))
                .foregroundStyle(lineColor)

            Text("尚未添加 AI 平台账号")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(primaryText)

            Text("支持 Antigravity、Cursor、Claude Pro、ChatGPT Plus 订阅配额，以及 DeepSeek、硅基流动、Moonshot Kimi、OpenRouter、OneAPI/NewAPI 中转站余额监控。")
                .font(.system(size: 11.5))
                .foregroundStyle(secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)

            HStack(spacing: 10) {
                Button("添加平台账号") {
                    openSettingsWindow()
                }
                .buttonStyle(.borderedProminent)

                Button("加载示例预览") {
                    manager.loadDemoData()
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 4)
        }
        .padding(.vertical, 36)
        .padding(.horizontal, 16)
    }

    // MARK: - 底部工具栏（含快捷外观切换）

    private var footerSection: some View {
        HStack(spacing: 10) {
            if let last = manager.lastRefreshDate {
                Text("更新于 \(last.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 11))
                    .foregroundStyle(tertiaryText)
            } else {
                Text("定时刷新：每 \(manager.settings.refreshIntervalMinutes) 分钟")
                    .font(.system(size: 11))
                    .foregroundStyle(tertiaryText)
            }

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    manager.cycleAppearanceMode()
                }
            } label: {
                Image(systemName: manager.settings.appearanceMode.symbolName)
                    .font(.system(size: 11.5))
                    .foregroundStyle(secondaryText)
            }
            .buttonStyle(.plain)
            .help("外观模式：\(manager.settings.appearanceMode.rawValue)（点击切换）")

            Button {
                openSettingsWindow()
            } label: {
                Label("设置", systemImage: "gearshape")
                    .font(.system(size: 11.5))
                    .foregroundStyle(secondaryText)
            }
            .buttonStyle(.plain)

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("退出", systemImage: "power")
                    .font(.system(size: 11.5))
                    .foregroundStyle(tertiaryText)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: - 辅助方法

    private func togglePin(_ account: ProviderAccount) {
        if manager.settings.displayMode == .pinnedAccount && manager.settings.pinnedAccountId == account.id {
            manager.settings.displayMode = .totalSummary
            manager.settings.pinnedAccountId = nil
        } else {
            manager.settings.displayMode = .pinnedAccount
            manager.settings.pinnedAccountId = account.id
        }
        manager.saveSettings()
    }

    private func openSettingsWindow() {
        openWindow(id: "settings")
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// 将 MenuBarExtra 底层 NSWindow 的高度精准同步为 SwiftUI 内容真实高度，
/// 并保持窗口顶边紧贴系统菜单栏不漂移，彻底解决展开图表或异步加载后的上下裁切问题。
private struct WindowHeightSyncView: NSViewRepresentable {
    let targetSize: NSSize

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.targetSize = targetSize
        return view
    }

    func updateNSView(_ nsView: AnchorView, context: Context) {
        nsView.targetSize = targetSize
        DispatchQueue.main.async { [weak nsView] in
            nsView?.syncWindow()
        }
    }

    final class AnchorView: NSView {
        var targetSize: NSSize = .zero
        private var keyObserver: NSObjectProtocol?

        deinit {
            if let keyObserver {
                NotificationCenter.default.removeObserver(keyObserver)
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let keyObserver {
                NotificationCenter.default.removeObserver(keyObserver)
                self.keyObserver = nil
            }
            if let win = self.window {
                keyObserver = NotificationCenter.default.addObserver(
                    forName: NSWindow.didBecomeKeyNotification,
                    object: win,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.syncWindow()
                    }
                }
            }
            DispatchQueue.main.async { [weak self] in
                self?.syncWindow()
            }
        }

        @MainActor
        func syncWindow() {
            guard let window = self.window, targetSize.height > 0 else { return }
            let currentFrame = window.frame
            let targetFrameSize = window.frameRect(forContentRect: NSRect(origin: .zero, size: targetSize)).size
            guard abs(currentFrame.width - targetFrameSize.width) > 0.5
                    || abs(currentFrame.height - targetFrameSize.height) > 0.5 else {
                return
            }
            // 锚定顶边（maxY）不变，向下平滑伸缩高度
            let newOriginY = currentFrame.maxY - targetFrameSize.height
            let newFrame = NSRect(
                x: currentFrame.origin.x,
                y: newOriginY,
                width: targetFrameSize.width,
                height: targetFrameSize.height
            )
            window.setFrame(newFrame, display: true, animate: false)
        }
    }
}
