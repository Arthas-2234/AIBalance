import SwiftUI
import Charts
import AppKit

/// 点击顶部状态栏后弹出的主详情面板
/// 无滚动条完整展示，自动跟随 macOS 系统切换白天 / 夜间双皮肤
struct PopoverView: View {
    @Bindable var manager: BalanceManager
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }

    private var primaryText: Color {
        isDark ? .white : Color(hex: "#0F172A")
    }

    private var secondaryText: Color {
        isDark ? .white.opacity(0.62) : Color(hex: "#475569")
    }

    private var tertiaryText: Color {
        isDark ? .white.opacity(0.46) : Color(hex: "#64748B")
    }

    private var lineColor: Color {
        isDark ? Color(hex: "#4A9EFF") : Color(hex: "#2563EB")
    }

    var body: some View {
        VStack(spacing: 0) {
            if manager.isDemoMode {
                demoBanner
            }

            if manager.accounts.isEmpty {
                emptyStateView
            } else {
                // 去掉滚动条，直接完整展示全部内容
                VStack(spacing: 12) {
                    dailyUsageHeaderCard

                    ForEach(manager.accounts.filter(\.isEnabled)) { account in
                        AccountCardView(
                            account: account,
                            state: manager.states[account.id] ?? .idle,
                            todayTokens: manager.todayTokens(for: account),
                            modelUsages: manager.modelUsages(for: account),
                            isPinned: manager.settings.displayMode == .pinnedAccount && manager.settings.pinnedAccountId == account.id,
                            onRefresh: {
                                Task { await manager.refresh(account: account) }
                            },
                            onPin: {
                                togglePin(account)
                            }
                        )
                    }
                }
                .padding(14)
            }

            Divider().overlay(isDark ? Color.white.opacity(0.1) : Color.black.opacity(0.08))
            footerSection
        }
        .frame(width: 390)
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
    }

    // MARK: - 顶部「AI 用量」看板 + 今日用量趋势折线图

    private var dailyUsageHeaderCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("AI 用量")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(primaryText)
                Spacer()
                HStack(spacing: 8) {
                    Text("今日")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(secondaryText)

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
                    Text(formattedBigWanNumber)
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(primaryText)
                    Text("万 tokens")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(secondaryText)
                }

                Spacer(minLength: 8)

                miniTrendSparkline
                    .frame(width: 112, height: 42)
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

                Text("今日共 \(manager.todaySessionCountDisplay) 个")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(tertiaryText)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
    }

    /// 顶部右侧迷你今日趋势曲线（以当日首次使用 AI 模型时刻为起点 -> 当前时刻）
    private var miniTrendSparkline: some View {
        let points = buildTodayCumulativeSeries()
        let maxVal = max(1.0, (points.map(\.value).max() ?? 1.0) * 1.15)
        let domainStart = points.first?.time ?? Date().addingTimeInterval(-3600)
        let domainEnd = max(points.last?.time ?? Date(), domainStart.addingTimeInterval(60))

        return Chart(points) { pt in
            AreaMark(
                x: .value("时间", pt.time),
                y: .value("用量", pt.value)
            )
            .interpolationMethod(.monotone)
            .foregroundStyle(
                LinearGradient(
                    colors: [lineColor.opacity(isDark ? 0.32 : 0.22), .clear],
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

            if pt.id == points.last?.id {
                PointMark(
                    x: .value("时间", pt.time),
                    y: .value("用量", pt.value)
                )
                .symbolSize(34)
                .foregroundStyle(lineColor)
            }
        }
        .chartXScale(domain: domainStart...domainEnd)
        .chartYScale(domain: 0...maxVal)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
    }

    private struct SparkPoint: Identifiable {
        let id: Int
        let time: Date
        let value: Double
    }

    /// 构造从当日第一次使用 AI 开始到当前时刻的累计趋势曲线
    private func buildTodayCumulativeSeries() -> [SparkPoint] {
        let now = Date()
        let startOfDay = Calendar.current.startOfDay(for: now)
        let currentTotal = Double(manager.dailyUsage.totalTokens)

        var deduped: [DailyTokenPoint] = []
        for pt in manager.dailyUsage.trendPoints.sorted(by: { $0.timestamp < $1.timestamp }) {
            if let last = deduped.last, last.totalTokens == pt.totalTokens {
                continue
            }
            deduped.append(pt)
        }

        if currentTotal <= 0 || deduped.isEmpty {
            return [
                SparkPoint(id: 0, time: now.addingTimeInterval(-3600), value: 0),
                SparkPoint(id: 1, time: now, value: max(0, currentTotal))
            ]
        }

        let firstTime = max(startOfDay, deduped[0].timestamp)
        let span = max(60, now.timeIntervalSince(firstTime))
        // 在首次使用时刻前留约 5% 的极短起步点（值为 0），让曲线自然起笔并铺满宽度
        let originTime = max(startOfDay, firstTime.addingTimeInterval(-min(180, span * 0.05)))

        var result: [SparkPoint] = [
            SparkPoint(id: 0, time: originTime, value: 0)
        ]
        var nextId = 1

        for pt in deduped {
            let clampedTime = min(now, max(firstTime, pt.timestamp))
            result.append(SparkPoint(id: nextId, time: clampedTime, value: Double(pt.totalTokens)))
            nextId += 1
        }

        if let last = result.last {
            if now.timeIntervalSince(last.time) > 10 || last.value != currentTotal {
                result.append(SparkPoint(id: nextId, time: now, value: currentTotal))
            }
        }
        return result
    }

    private var formattedBigWanNumber: String {
        let wan = Double(manager.dailyUsage.totalTokens) / 10_000.0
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

            Text("支持 Antigravity、Cursor、Claude Pro、ChatGPT Plus 订阅额度，以及 DeepSeek、硅基流动、OpenRouter 余额监控。")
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

    // MARK: - 底部工具栏

    private var footerSection: some View {
        HStack {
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
                openSettingsWindow()
            } label: {
                Label("设置", systemImage: "gearshape")
                    .font(.system(size: 11.5))
                    .foregroundStyle(secondaryText)
            }
            .buttonStyle(.plain)
            .padding(.trailing, 12)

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
