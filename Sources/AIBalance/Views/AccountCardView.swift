import SwiftUI

/// 单个 AI 平台用量与额度卡片（支持白天 / 夜间双皮肤自动跟随系统，双列 5小时/每周进度条 + 模型用量明细）
struct AccountCardView: View {
    let account: ProviderAccount
    let state: FetchState
    let todayTokens: Int
    let modelUsages: [ModelTokenUsage]
    let isPinned: Bool
    let onRefresh: () -> Void
    let onPin: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }

    private var primaryText: Color {
        isDark ? .white : Color(hex: "#0F172A")
    }

    private var secondaryText: Color {
        isDark ? .white.opacity(0.65) : Color(hex: "#475569")
    }

    private var tertiaryText: Color {
        isDark ? .white.opacity(0.46) : Color(hex: "#64748B")
    }

    private var cardBackground: Color {
        isDark ? Color.white.opacity(0.055) : Color.white.opacity(0.85)
    }

    private var cardBorder: Color {
        isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.07)
    }

    private var trackBackground: Color {
        isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.09)
    }

    private var tickMarkColor: Color {
        isDark ? Color.white.opacity(0.88) : Color(hex: "#1E293B").opacity(0.72)
    }

    private var mintBarColor: Color {
        isDark ? Color(hex: "#4AD6B8") : Color(hex: "#10B981")
    }

    private var palette: [Color] {
        isDark
            ? [Color(hex: "#4AD6B8"), Color(hex: "#3AA395"), Color(hex: "#4D8BFF"), Color(hex: "#8B7CFF"), Color(hex: "#F59E0B")]
            : [Color(hex: "#10B981"), Color(hex: "#0D9488"), Color(hex: "#2563EB"), Color(hex: "#7C3AED"), Color(hex: "#D97706")]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 1. 顶部平台标题 + 套餐 + 用量/余额 + 快捷操作
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: account.provider.symbolName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(primaryText.opacity(0.92))

                Text(account.displayTitle)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(primaryText)
                    .lineLimit(1)

                if let plan = planBadgeText {
                    Text(plan)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(tertiaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                rightPrimaryMetric

                HStack(spacing: 6) {
                    Button(action: onPin) {
                        Image(systemName: isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 10.5))
                            .foregroundStyle(isPinned ? Color(hex: "#F59E0B") : tertiaryText)
                    }
                    .buttonStyle(.plain)
                    .help(isPinned ? "取消固定到顶部状态栏" : "固定此平台图标与数据到状态栏")

                    Button(action: onRefresh) {
                        if state.isLoading {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10.5))
                                .foregroundStyle(tertiaryText)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(state.isLoading)
                    .help("刷新此平台")
                }
            }

            // 2. 错误提示（若有）
            if let errorMsg = state.errorMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                    Text(errorMsg)
                        .font(.system(size: 11.5))
                        .foregroundStyle(isDark ? Color.orange.opacity(0.95) : Color(hex: "#C2410C"))
                        .lineLimit(2)
                }
            }

            // 3. 配额进度条区（双列并排 5 小时 | 每周，带周期时间刻度竖线与重置提示）
            if let snap = state.snapshot {
                if let buckets = snap.quotaBuckets, !buckets.isEmpty {
                    let primaryPair = extractPrimaryPair(from: buckets)
                    if let pair = primaryPair {
                        HStack(alignment: .top, spacing: 14) {
                            quotaColumnView(title: "5 小时", bucket: pair.fiveH, windowSeconds: 5 * 3600)
                            quotaColumnView(title: "每周", bucket: pair.weekly, windowSeconds: 7 * 86400)
                        }

                        let extraBuckets = buckets.filter { $0.id != pair.fiveH.id && $0.id != pair.weekly.id }
                        if !extraBuckets.isEmpty {
                            HStack(alignment: .top, spacing: 14) {
                                ForEach(extraBuckets.prefix(2)) { bucket in
                                    let winSec: TimeInterval = bucket.id.lowercased().contains("5h") ? 5 * 3600 : 7 * 86400
                                    quotaColumnView(title: bucket.name, bucket: bucket, windowSeconds: winSec)
                                }
                            }
                            .padding(.top, 2)
                        }
                    } else {
                        ForEach(buckets) { bucket in
                            let winSec: TimeInterval = bucket.id.lowercased().contains("5h") ? 5 * 3600 : 7 * 86400
                            quotaColumnView(title: bucket.name, bucket: bucket, windowSeconds: winSec)
                        }
                    }
                } else if let used = snap.quotaUsed, let limit = snap.quotaLimit, limit > 0 {
                    let remainingPct = Int((Double(max(0, limit - used)) / Double(limit) * 100).rounded())
                    singleQuotaBar(
                        title: "周期配额（剩余 \(max(0, limit - used))/\(limit)）",
                        percent: remainingPct,
                        fraction: Double(max(0, limit - used)) / Double(limit),
                        resetText: snap.resetDate.map { detailedResetText($0) } ?? (snap.subtitle ?? "")
                    )
                } else if let subtitle = snap.subtitle {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(secondaryText)
                }
            }

            // 4. 各个模型用量分段条与明细列表
            if !modelUsages.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    modelBreakdownBar(usages: modelUsages)

                    VStack(spacing: 5) {
                        ForEach(Array(modelUsages.enumerated()), id: \.element.id) { idx, item in
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(palette[idx % palette.count])
                                    .frame(width: 9, height: 9)
                                Text(item.modelName)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(primaryText.opacity(0.88))
                                    .lineLimit(1)
                                Spacer()
                                Text(Self.formatWanTokens(item.tokens))
                                    .font(.system(size: 12.5, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(secondaryText)
                            }
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(cardBackground)
                .shadow(color: isDark ? .clear : Color.black.opacity(0.05), radius: 6, x: 0, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(cardBorder, lineWidth: 0.8)
        )
    }

    // MARK: - 子组件

    private var planBadgeText: String? {
        if let plan = state.snapshot?.planName, !plan.isEmpty, plan.lowercased() != account.displayTitle.lowercased() {
            return plan
        }
        return nil
    }

    @ViewBuilder
    private var rightPrimaryMetric: some View {
        if let amount = state.snapshot?.balanceAmount, let currency = state.snapshot?.currency {
            Text(String(format: "%@%.2f", currency.symbol, amount))
                .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(primaryText.opacity(0.92))
        } else if todayTokens > 0 {
            Text(Self.formatWanTokens(todayTokens))
                .font(.system(size: 13.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(secondaryText)
        }
    }

    private func quotaColumnView(title: String, bucket: QuotaBucket, windowSeconds: TimeInterval) -> some View {
        let elapsedRatio = computeElapsedRatio(resetDate: bucket.resetDate, windowSeconds: windowSeconds)
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(secondaryText)
                    .lineLimit(1)
                Spacer()
                Text("\(bucket.remainingPercent)%")
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(primaryText.opacity(0.92))
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(trackBackground)
                    Capsule()
                        .fill(barColor(remainingFraction: bucket.remainingFraction))
                        .frame(width: max(4, geo.size.width * bucket.remainingFraction))

                    if let elapsed = elapsedRatio {
                        Rectangle()
                            .fill(tickMarkColor)
                            .frame(width: 1.5, height: 10)
                            .offset(x: max(1, min(geo.size.width - 2, geo.size.width * elapsed)))
                    }
                }
            }
            .frame(height: 6)

            Text(bucket.resetDate.map { detailedResetText($0) } ?? "满额 · 尚未消耗")
                .font(.system(size: 11))
                .foregroundStyle(tertiaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func singleQuotaBar(title: String, percent: Int, fraction: Double, resetText: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(secondaryText)
                Spacer()
                Text("\(percent)%")
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(primaryText.opacity(0.92))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(trackBackground)
                    Capsule()
                        .fill(barColor(remainingFraction: fraction))
                        .frame(width: max(4, geo.size.width * fraction))
                }
            }
            .frame(height: 6)

            if !resetText.isEmpty {
                Text(resetText)
                    .font(.system(size: 11))
                    .foregroundStyle(tertiaryText)
            }
        }
    }

    private func modelBreakdownBar(usages: [ModelTokenUsage]) -> some View {
        let total = max(1, usages.reduce(0) { $0 + $1.tokens })
        return GeometryReader { geo in
            HStack(spacing: 1.5) {
                ForEach(Array(usages.enumerated()), id: \.element.id) { idx, item in
                    let ratio = CGFloat(item.tokens) / CGFloat(total)
                    Rectangle()
                        .fill(palette[idx % palette.count])
                        .frame(width: max(4, geo.size.width * ratio))
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 6)
    }

    // MARK: - 辅助计算

    private func extractPrimaryPair(from buckets: [QuotaBucket]) -> (fiveH: QuotaBucket, weekly: QuotaBucket)? {
        let fiveH = buckets.first(where: { $0.id.lowercased() == "gemini-5h" })
            ?? buckets.first(where: { $0.id.lowercased().contains("5h") })
        let weekly = buckets.first(where: { $0.id.lowercased() == "gemini-weekly" })
            ?? buckets.first(where: { $0.id.lowercased().contains("weekly") })
        if let fiveH, let weekly {
            return (fiveH, weekly)
        }
        return nil
    }

    private func barColor(remainingFraction: Double) -> Color {
        if remainingFraction <= 0.15 { return Color(hex: isDark ? "#F87171" : "#EF4444") }
        if remainingFraction <= 0.35 { return Color(hex: isDark ? "#FBBF24" : "#F59E0B") }
        return mintBarColor
    }

    private func computeElapsedRatio(resetDate: Date?, windowSeconds: TimeInterval) -> Double? {
        guard let resetDate, windowSeconds > 0 else { return nil }
        let remaining = resetDate.timeIntervalSinceNow
        guard remaining > 0, remaining < windowSeconds else { return nil }
        return max(0.02, min(0.98, 1.0 - remaining / windowSeconds))
    }

    private func detailedResetText(_ date: Date) -> String {
        let diff = Int(date.timeIntervalSinceNow)
        if diff <= 0 { return "即将重置" }
        let days = diff / 86400
        let hours = (diff % 86400) / 3600
        let mins = (diff % 3600) / 60
        if days > 0 {
            return hours > 0 ? "\(days) 天 \(hours) 小时后重置" : "\(days) 天后重置"
        }
        if hours > 0 {
            return mins > 0 ? "\(hours) 小时 \(mins) 分后重置" : "\(hours) 小时后重置"
        }
        return "\(max(1, mins)) 分钟后重置"
    }

    static func formatWanTokens(_ tokens: Int) -> String {
        let wan = Double(tokens) / 10_000.0
        if wan >= 100 {
            let nf = NumberFormatter()
            nf.numberStyle = .decimal
            nf.maximumFractionDigits = 0
            return "\(nf.string(from: NSNumber(value: wan)) ?? String(format: "%.0f", wan)) 万"
        } else if wan >= 10 {
            return String(format: "%.1f 万", wan)
        } else {
            return String(format: "%.2f 万", wan)
        }
    }
}
