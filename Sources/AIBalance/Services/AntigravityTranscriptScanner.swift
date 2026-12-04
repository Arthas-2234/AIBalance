import Foundation

/// 扫描 ~/.gemini/antigravity/brain/ 下的本地会话日志（transcript.jsonl），
/// 精确统计今日全部会话（含桌面端、IDE 与 CLI）的真实 Token 用量、各模型分布、分时趋势与进行中会话数。
enum AntigravityTranscriptScanner {

    struct ScanResult: Sendable {
        var sessions: [String: DailyUsageStats.SessionUsageRecord]
        var modelTotals: [ModelTokenUsage]
        var trendPoints: [DailyTokenPoint]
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
        let startOfDay = Calendar.current.startOfDay(for: now)
        let activeCutoff = now.addingTimeInterval(-90) // 最近 90 秒内仍有写入视为活跃会话

        guard let convDirs = try? fm.contentsOfDirectory(
            at: brainDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return ScanResult(sessions: [:], modelTotals: [], trendPoints: [], totalTokens: 0, activeSessionCount: 0, todaySessionCount: 0)
        }

        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()

        var sessions: [String: DailyUsageStats.SessionUsageRecord] = [:]
        var modelMap: [String: Int] = [:]
        var tokenEvents: [(Date, Int)] = []
        var activeCount = 0

        for dir in convDirs {
            let convId = dir.lastPathComponent
            let logURL = dir.appendingPathComponent(".system_generated/logs/transcript.jsonl")
            guard fm.fileExists(atPath: logURL.path) else { continue }

            // 快速过滤：今天没修改过的历史会话直接跳过
            guard let attrs = try? fm.attributesOfItem(atPath: logURL.path),
                  let modDate = attrs[.modificationDate] as? Date,
                  modDate >= startOfDay else {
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
                    if stepDate >= startOfDay {
                        convHasTodayActivity = true
                    } else {
                        return // 跳过昨天及更早的对话轮次
                    }
                } else {
                    convHasTodayActivity = true
                }

                let inTok = (obj["input_tokens"] as? Int) ?? 0
                let cacheTok = (obj["cache_read_tokens"] as? Int) ?? 0
                let outTok = (obj["output_tokens"] as? Int) ?? 0
                let stepTokens = inTok + cacheTok + outTok

                if let rawModel = obj["model"] as? String, !rawModel.isEmpty {
                    convLastModel = formatModelName(rawModel)
                }

                if stepTokens > 0 {
                    convTodayTokens += stepTokens
                    modelMap[convLastModel, default: 0] += stepTokens
                    tokenEvents.append((stepDate ?? modDate, stepTokens))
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

        // 按真实时间戳累计生成今日分时增长趋势点
        tokenEvents.sort { $0.0 < $1.0 }
        var cumulative = 0
        var trendPoints: [DailyTokenPoint] = []
        for (ts, delta) in tokenEvents {
            cumulative += delta
            if let last = trendPoints.last, ts.timeIntervalSince(last.timestamp) < 120 {
                // 2 分钟内的连续步骤合并到同一个点，避免曲线锯齿过密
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
            totalTokens: cumulative,
            activeSessionCount: activeCount,
            todaySessionCount: sessions.count
        )
    }

    private static func formatModelName(_ raw: String) -> String {
        let lower = raw.lowercased()
        let parts = lower.split(separator: "-").map(String.init)
        guard !parts.isEmpty else { return raw }

        // 例如 gemini-4-neon-medium -> Gemini 4 Neon (Medium)
        let effortSet: Set<String> = ["low", "medium", "high", "xhigh", "max"]
        if let last = parts.last, effortSet.contains(last), parts.count >= 2 {
            let base = parts.dropLast().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
            let effort = last.prefix(1).uppercased() + last.dropFirst()
            return "\(base) (\(effort))"
        }
        return parts.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }
}
