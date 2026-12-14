import SwiftUI
import Charts

/// 嵌入在平台卡片下方的近期变化趋势图
/// - Antigravity：展示近 7 日每日 Token 用量柱状图（万 tokens，悬停查看单日用量）
/// - API 余额类平台：展示历史余额变化折线图（统一使用标准月/日 MM/dd 格式）
struct TrendChartView: View {
    let account: ProviderAccount
    let points: [BalanceHistoryPoint]
    let dailyBars: [DailyTokenBar]
    let isDark: Bool

    @State private var hoveredPoint: BalanceHistoryPoint?
    @State private var hoveredBar: DailyTokenBar?

    private var accentColor: Color {
        Color(hex: account.provider.accentHex)
    }

    private var primaryText: Color {
        isDark ? .white : Color(hex: "#0F172A")
    }

    private var secondaryText: Color {
        isDark ? .white.opacity(0.62) : Color(hex: "#475569")
    }

    private var tertiaryText: Color {
        isDark ? .white.opacity(0.42) : Color(hex: "#64748B")
    }

    private var useDailyTokenBarMode: Bool {
        account.provider == .antigravity && !dailyBars.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if useDailyTokenBarMode {
                dailyTokenBarContent
            } else {
                balanceLineContent
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isDark ? Color.black.opacity(0.22) : Color.black.opacity(0.035))
        )
    }

    // MARK: - 模式 A：Antigravity 近 7 日每日 Token 用量柱状图

    private var dailyTokenBarContent: some View {
        let total7d = dailyBars.reduce(0) { $0 + $1.tokens }
        let maxWan = max(1.0, (dailyBars.map { Double($0.tokens) / 10_000.0 }.max() ?? 1.0) * 1.18)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                HStack(spacing: 5) {
                    Image(systemName: "chart.bar.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(accentColor)
                    Text("近 7 日 Token 用量")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(primaryText.opacity(0.9))
                }

                Spacer()

                if let bar = hoveredBar {
                    Text("\(Self.formatMonthDay(bar.date)) · \(AccountCardView.formatWanTokens(bar.tokens)) tokens")
                        .font(.system(size: 10.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(accentColor)
                } else {
                    Text("7 日合计 \(AccountCardView.formatWanTokens(total7d))")
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(secondaryText)
                }
            }

            Chart(dailyBars) { bar in
                let wan = Double(bar.tokens) / 10_000.0
                let isSelected = hoveredBar?.id == bar.id
                BarMark(
                    x: .value("日期", Self.formatMonthDay(bar.date)),
                    y: .value("万 tokens", wan)
                )
                .cornerRadius(4)
                .foregroundStyle(
                    isSelected
                        ? AnyShapeStyle(accentColor)
                        : AnyShapeStyle(
                            LinearGradient(
                                colors: [accentColor.opacity(0.9), accentColor.opacity(0.45)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                )
            }
            .chartYScale(domain: 0...maxWan)
            .chartXAxis {
                AxisMarks { value in
                    AxisValueLabel()
                        .font(.system(size: 9.5))
                        .foregroundStyle(tertiaryText)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text(v >= 10 ? String(format: "%.0f万", v) : String(format: "%.1f万", v))
                                .font(.system(size: 9))
                                .foregroundStyle(tertiaryText)
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let loc):
                                guard !dailyBars.isEmpty else { return }
                                let plotRect = proxy.plotFrame.map { geo[$0] } ?? CGRect(origin: .zero, size: geo.size)
                                guard plotRect.width > 0 else { return }
                                let ratio = max(0, min(0.999, (loc.x - plotRect.origin.x) / plotRect.width))
                                let idx = Int(floor(ratio * Double(dailyBars.count)))
                                hoveredBar = dailyBars[max(0, min(dailyBars.count - 1, idx))]
                            case .ended:
                                hoveredBar = nil
                            }
                        }
                }
            }
            .frame(height: 108)
        }
    }

    // MARK: - 模式 B：API 余额类平台历史余额折线图

    private var balanceLineContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                HStack(spacing: 5) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(accentColor)
                    Text("近期余额趋势")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(primaryText.opacity(0.9))
                }

                Spacer()

                if let hovered = hoveredPoint {
                    Text("\(Self.formatMonthDayTime(hovered.timestamp)) · \(formatValue(hovered.value, currency: hovered.currency))")
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(accentColor)
                } else if let first = points.first, let last = points.last, points.count >= 2 {
                    let delta = last.value - first.value
                    let symbol = last.currency?.symbol ?? ""
                    let sign = delta >= 0 ? "+" : ""
                    Text(String(format: "区间 %@%@%.2f", sign, symbol, delta))
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(delta < 0 ? Color(hex: isDark ? "#FBBF24" : "#D97706") : Color(hex: isDark ? "#34D399" : "#059669"))
                }
            }

            if points.count < 2 {
                HStack(spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 11))
                        .foregroundStyle(tertiaryText)
                    Text(points.isEmpty ? "暂无历史采样点，刷新后将自动记录趋势" : "已记录初始基准点，下次余额变化后即可生成趋势曲线")
                        .font(.system(size: 11))
                        .foregroundStyle(secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 14)
            } else {
                let vals = points.map(\.value)
                let minV = vals.min() ?? 0
                let maxV = vals.max() ?? 1
                let span = max(0.5, maxV - minV)
                let yLower = max(0, minV - span * 0.25)
                let yUpper = maxV + span * 0.2

                Chart {
                    ForEach(points) { point in
                        AreaMark(
                            x: .value("时间", point.timestamp),
                            yStart: .value("底", yLower),
                            yEnd: .value("数值", point.value)
                        )
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [accentColor.opacity(isDark ? 0.30 : 0.22), accentColor.opacity(0.01)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        LineMark(
                            x: .value("时间", point.timestamp),
                            y: .value("数值", point.value)
                        )
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                        .foregroundStyle(accentColor)
                    }

                    if let hovered = hoveredPoint {
                        RuleMark(x: .value("时间", hovered.timestamp))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .foregroundStyle(accentColor.opacity(0.6))

                        PointMark(
                            x: .value("时间", hovered.timestamp),
                            y: .value("数值", hovered.value)
                        )
                        .symbolSize(42)
                        .foregroundStyle(accentColor)
                    }
                }
                .chartYScale(domain: yLower...yUpper)
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            .foregroundStyle(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                        AxisValueLabel {
                            if let d = value.as(Date.self) {
                                Text(Self.formatMonthDay(d))
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(tertiaryText)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            .foregroundStyle(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                        AxisValueLabel()
                            .font(.system(size: 9.5))
                            .foregroundStyle(tertiaryText)
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle()
                            .fill(.clear)
                            .contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let loc):
                                    guard let plotFrame = proxy.plotFrame else { return }
                                    let xPos = loc.x - geo[plotFrame].origin.x
                                    guard xPos >= 0, xPos <= geo[plotFrame].width,
                                          let date: Date = proxy.value(atX: xPos) else {
                                        hoveredPoint = nil
                                        return
                                    }
                                    hoveredPoint = points.min(by: {
                                        abs($0.timestamp.timeIntervalSince(date)) < abs($1.timestamp.timeIntervalSince(date))
                                    })
                                case .ended:
                                    hoveredPoint = nil
                                }
                            }
                    }
                }
                .frame(height: 102)
            }
        }
    }

    // MARK: - 格式化工具（统一 月/日 MM/dd）

    private static let monthDayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MM/dd"
        return df
    }()

    private static let monthDayTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MM/dd HH:mm"
        return df
    }()

    private static func formatMonthDay(_ date: Date) -> String {
        monthDayFormatter.string(from: date)
    }

    private static func formatMonthDayTime(_ date: Date) -> String {
        monthDayTimeFormatter.string(from: date)
    }

    private func formatValue(_ val: Double, currency: CurrencyCode?) -> String {
        if let currency {
            return String(format: "%@%.2f", currency.symbol, val)
        }
        return String(format: "%.0f", val)
    }
}
