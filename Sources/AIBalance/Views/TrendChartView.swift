import SwiftUI
import Charts

/// 基于 Swift Charts 的平台余额 / 剩余额度趋势折线面积图
struct TrendChartView: View {
    let account: ProviderAccount
    let points: [BalanceHistoryPoint]

    private var accentColor: Color {
        Color(hex: account.provider.accentHex)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(account.displayTitle) · 消耗趋势")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if let first = points.first, let last = points.last, points.count >= 2 {
                    let delta = last.value - first.value
                    let symbol = last.currency?.symbol ?? ""
                    let sign = delta >= 0 ? "+" : ""
                    Text(String(format: "区间变化 %@%@%.2f", sign, symbol, delta))
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(delta < 0 ? .orange : .green)
                }
            }

            if points.count < 2 {
                HStack {
                    Spacer()
                    Text("至少需要 2 次刷新记录后即可绘制趋势曲线")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 22)
                    Spacer()
                }
            } else {
                Chart(points) { point in
                    AreaMark(
                        x: .value("时间", point.timestamp),
                        y: .value("数值", point.value)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [accentColor.opacity(0.28), accentColor.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("时间", point.timestamp),
                        y: .value("数值", point.value)
                    )
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .foregroundStyle(accentColor)

                    PointMark(
                        x: .value("时间", point.timestamp),
                        y: .value("数值", point.value)
                    )
                    .symbolSize(22)
                    .foregroundStyle(accentColor)
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.month(.twoDigits).day(.twoDigits))
                            .font(.system(size: 9.5))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine()
                        AxisValueLabel()
                            .font(.system(size: 9.5))
                    }
                }
                .frame(height: 112)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.75))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
        )
    }
}
