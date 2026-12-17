import Foundation

/// 本地 JSON 持久化服务（仅存账号元数据、偏好设置与历史余额趋势，绝不存密钥）
final class HistoryStore: Sendable {
    static let shared = HistoryStore()

    private let appSupportDir: URL
    private let accountsURL: URL
    private let settingsURL: URL
    private let historyURL: URL
    private let dailyUsageURL: URL
    private let lastSnapshotsURL: URL

    private init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        self.appSupportDir = base.appendingPathComponent("AIBalance", isDirectory: true)
        try? fm.createDirectory(at: appSupportDir, withIntermediateDirectories: true)

        self.accountsURL = appSupportDir.appendingPathComponent("accounts.json")
        self.settingsURL = appSupportDir.appendingPathComponent("settings.json")
        self.historyURL = appSupportDir.appendingPathComponent("history.json")
        self.dailyUsageURL = appSupportDir.appendingPathComponent("daily_usage.json")
        self.lastSnapshotsURL = appSupportDir.appendingPathComponent("last_snapshots.json")
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    // MARK: - Accounts

    func loadAccounts() -> [ProviderAccount] {
        guard let data = try? Data(contentsOf: accountsURL),
              let decoded = try? makeDecoder().decode([ProviderAccount].self, from: data) else {
            return []
        }
        return decoded
    }

    func saveAccounts(_ accounts: [ProviderAccount]) {
        guard let data = try? makeEncoder().encode(accounts) else { return }
        try? data.write(to: accountsURL, options: .atomic)
    }

    // MARK: - Settings

    func loadSettings() -> AppSettings {
        guard let data = try? Data(contentsOf: settingsURL),
              let decoded = try? makeDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return decoded
    }

    func saveSettings(_ settings: AppSettings) {
        guard let data = try? makeEncoder().encode(settings) else { return }
        try? data.write(to: settingsURL, options: .atomic)
    }

    // MARK: - History Points

    func loadHistory() -> [BalanceHistoryPoint] {
        guard let data = try? Data(contentsOf: historyURL),
              let decoded = try? makeDecoder().decode([BalanceHistoryPoint].self, from: data) else {
            return []
        }
        return decoded
    }

    func saveHistory(_ points: [BalanceHistoryPoint]) {
        // 清理超过 30 天的旧数据，控制文件体积
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date.distantPast
        let pruned = points.filter { $0.timestamp >= cutoff }
        guard let data = try? makeEncoder().encode(pruned) else { return }
        try? data.write(to: historyURL, options: .atomic)
    }

    // MARK: - Daily Token Usage

    func loadDailyUsage() -> DailyUsageStats {
        let today = DailyUsageStats.todayKey()
        guard let data = try? Data(contentsOf: dailyUsageURL),
              let decoded = try? makeDecoder().decode(DailyUsageStats.self, from: data),
              decoded.dayKey == today else {
            return DailyUsageStats(dayKey: today)
        }
        return decoded
    }

    func saveDailyUsage(_ stats: DailyUsageStats) {
        guard let data = try? makeEncoder().encode(stats) else { return }
        try? data.write(to: dailyUsageURL, options: .atomic)
    }

    // MARK: - Last Successful Snapshots（断网或重启时保留上次查询结果）

    func loadLastSnapshots() -> [UUID: BalanceSnapshot] {
        guard let data = try? Data(contentsOf: lastSnapshotsURL),
              let decoded = try? makeDecoder().decode([String: BalanceSnapshot].self, from: data) else {
            return [:]
        }
        var result: [UUID: BalanceSnapshot] = [:]
        for (k, v) in decoded {
            if let id = UUID(uuidString: k) {
                result[id] = v
            }
        }
        return result
    }

    func saveLastSnapshots(_ snapshots: [UUID: BalanceSnapshot]) {
        var stringKeyed: [String: BalanceSnapshot] = [:]
        for (id, snap) in snapshots where !snap.isDemo {
            stringKeyed[id.uuidString] = snap
        }
        guard let data = try? makeEncoder().encode(stringKeyed) else { return }
        try? data.write(to: lastSnapshotsURL, options: .atomic)
    }
}
