import Foundation

/// 扫描 ~/.gemini/antigravity/brain/ 下的本地会话日志（transcript.jsonl），
/// 精确统计今日全部会话（含桌面端、IDE 与 CLI）的真实 Token 用量、各模型分布、分时趋势与进行中会话数。
enum AntigravityTranscriptScanner {

    struct ScanResult: Sendable {
        var sessions: [String: DailyUsageStats.SessionUsageRecord]
        var modelTotals: [ModelTokenUsage]
        var trendPoints: [DailyTokenPoint]
        var last7DaysBars: [DailyTokenBar]
        var totalTokens: Int
        var activeSessionCount: Int
        var todaySessionCount: Int
    }

    static func scanToday() async -> ScanResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let res = performScanSync()
                continuation.resume(returning: res)
            }
        }
    }

    private static func performScanSync() -> ScanResult {
        let fm = FileManager.default
        let brainDir = fm.homeDirectoryForCurrentUser
            .appendingPathComponent(".gemini/antigravity/brain", isDirectory: true)

        let now = Date()
        let cal = Calendar.current
        let startOfDay = cal.startOfDay(for: now)
        let sevenDaysStart = cal.date(byAdding: .day, value: -6, to: startOfDay) ?? startOfDay
        let activeCutoff = now.addingTimeInterval(-90) // 最近 90 秒内仍有写入视为活跃会话

        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "yyyy-MM-dd"

        guard let convDirs = try? fm.contentsOfDirectory(
            at: brainDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return ScanResult(sessions: [:], modelTotals: [], trendPoints: [], last7DaysBars: [], totalTokens: 0, activeSessionCount: 0, todaySessionCount: 0)
        }

        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()

        var sessions: [String: DailyUsageStats.SessionUsageRecord] = [:]
        var modelMap: [String: Int] = [:]
        var tokenEvents: [(Date, Int)] = []
        var dailyTokenMap: [String: Int] = [:]
        var activeCount = 0

        for dir in convDirs {
            let convId = dir.lastPathComponent
            let logURL = dir.appendingPathComponent(".system_generated/logs/transcript.jsonl")
            guard fm.fileExists(atPath: logURL.path) else { continue }

            // 快速过滤：近 7 天内未修改过的历史会话直接跳过
            guard let attrs = try? fm.attributesOfItem(atPath: logURL.path),
                  let modDate = attrs[.modificationDate] as? Date,
                  modDate >= sevenDaysStart else {
                continue
            }

            guard let content = try? String(contentsOf: logURL, encoding: .utf8) else { continue }

            var convTodayTokens = 0
            var convLastModel = "Antigravity"
            var convHasTodayActivity = false
            var lastStepStatus: String?
            var lastStepTime: Date = modDate

            content.enumerateLines { line, _ in
                guard !line.isEmpty,
                      let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    return
                }

                let stepStatus = (obj["status"] as? String)?.uppercased()
                let createdStr = obj["created_at"] as? String
                let stepDate = createdStr.flatMap { isoFrac.date(from: $0) ?? isoPlain.date(from: $0) }

                if let stepStatus {
                    lastStepStatus = stepStatus
                }
                if let stepDate {
                    lastStepTime = stepDate
                    if stepDate < sevenDaysStart {
                        return
                    }
                }

                let inTok = (obj["input_tokens"] as? Int) ?? 0
                let cacheTok = (obj["cache_read_tokens"] as? Int) ?? 0
                let outTok = (obj["output_tokens"] as? Int) ?? 0
                let stepTokens = inTok + cacheTok + outTok

                let effectiveDate = stepDate ?? modDate
                if stepTokens > 0 && effectiveDate >= sevenDaysStart {
                    let key = dayFormatter.string(from: effectiveDate)
                    dailyTokenMap[key, default: 0] += stepTokens
                }

                if effectiveDate >= startOfDay {
                    convHasTodayActivity = true
                    if let rawModel = obj["model"] as? String, !rawModel.isEmpty {
                        convLastModel = formatModelName(rawModel)
                    }
                    if stepTokens > 0 {
                        convTodayTokens += stepTokens
                        modelMap[convLastModel, default: 0] += stepTokens
                        tokenEvents.append((effectiveDate, stepTokens))
                    }
                }
            }

            guard convHasTodayActivity else { continue }

            let isRunningStatus = lastStepStatus == "RUNNING" || lastStepStatus == "IN_PROGRESS" || lastStepStatus == "PENDING"
            let isRecentlyUpdated = max(modDate, lastStepTime) >= activeCutoff
            let isActive = isRunningStatus || isRecentlyUpdated
            if isActive {
                activeCount += 1
            }

            sessions[convId] = DailyUsageStats.SessionUsageRecord(
                conversationId: convId,
                provider: .antigravity,
                modelName: convLastModel,
                tokens: convTodayTokens,
                isActive: isActive,
                updatedAt: max(modDate, lastStepTime)
            )
        }

        // 构造连续 7 天的每日 Token 消耗柱状数据
        var last7DaysBars: [DailyTokenBar] = []
        for offset in 0..<7 {
            if let dayDate = cal.date(byAdding: .day, value: offset, to: sevenDaysStart) {
                let key = dayFormatter.string(from: dayDate)
                last7DaysBars.append(
                    DailyTokenBar(dayKey: key, date: dayDate, tokens: dailyTokenMap[key] ?? 0)
                )
            }
        }

        // 按真实时间戳累计生成今日分时增长趋势点
        tokenEvents.sort { $0.0 < $1.0 }
        var cumulative = 0
        var trendPoints: [DailyTokenPoint] = []
        for (ts, delta) in tokenEvents {
            cumulative += delta
            if let last = trendPoints.last, ts.timeIntervalSince(last.timestamp) < 120 {
                trendPoints[trendPoints.count - 1] = DailyTokenPoint(timestamp: ts, totalTokens: cumulative)
            } else {
                trendPoints.append(DailyTokenPoint(timestamp: ts, totalTokens: cumulative))
            }
        }

        let modelTotals = modelMap
            .map { ModelTokenUsage(modelName: $0.key, tokens: $0.value) }
            .sorted { $0.tokens > $1.tokens }

        return ScanResult(
            sessions: sessions,
            modelTotals: modelTotals,
            trendPoints: trendPoints,
            last7DaysBars: last7DaysBars,
            totalTokens: cumulative,
            activeSessionCount: activeCount,
            todaySessionCount: sessions.count
        )
    }

    private static func formatModelName(_ raw: String) -> String {
        let lower = raw.lowercased()
        let parts = lower.split(separator: "-").map(String.init)
        guard !parts.isEmpty else { return raw }

        // 将连续数字段合并为点分版本号（例如 ["claude", "opus", "5", "5"] -> ["Claude", "Opus", "5.5"]）
        func joinReadable(_ tokens: [String]) -> String {
            var out: [String] = []
            for tok in tokens {
                let isDigits = !tok.isEmpty && tok.allSatisfy(\.isNumber)
                if isDigits, let prev = out.last, prev.allSatisfy({ $0.isNumber || $0 == "." }) {
                    out[out.count - 1] = "\(prev).\(tok)"
                } else {
                    out.append(tok.prefix(1).uppercased() + tok.dropFirst())
                }
            }
            return out.joined(separator: " ")
        }

        // 例如 gemini-4-neon-medium -> Gemini 4 Neon (Medium)
        let effortSet: Set<String> = ["low", "medium", "high", "xhigh", "max"]
        if let last = parts.last, effortSet.contains(last), parts.count >= 2 {
            let base = joinReadable(Array(parts.dropLast()))
            let effort = last.prefix(1).uppercased() + last.dropFirst()
            return "\(base) (\(effort))"
        }
        return joinReadable(parts)
    }
}
