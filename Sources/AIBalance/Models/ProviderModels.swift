import Foundation

/// 支持的 AI 平台类型
enum ProviderType: String, Codable, CaseIterable, Identifiable, Sendable {
    case deepseek
    case siliconflow
    case openrouter
    case antigravity
    case cursor
    case claudePro
    case chatgptPlus

    var id: String { rawValue }

    /// 平台显示名称
    var displayName: String {
        switch self {
        case .deepseek: return "DeepSeek"
        case .siliconflow: return "硅基流动"
        case .openrouter: return "OpenRouter"
        case .antigravity: return "Antigravity"
        case .cursor: return "Cursor"
        case .claudePro: return "Claude Pro"
        case .chatgptPlus: return "ChatGPT Plus"
        }
    }

    /// 平台分类：API 按量余额 vs 订阅制额度
    var category: ProviderCategory {
        switch self {
        case .deepseek, .siliconflow, .openrouter:
            return .apiBalance
        case .antigravity, .cursor, .claudePro, .chatgptPlus:
            return .subscription
        }
    }

    /// SF Symbol 图标名
    var symbolName: String {
        switch self {
        case .deepseek: return "sparkles"
        case .siliconflow: return "cpu"
        case .openrouter: return "arrow.triangle.branch"
        case .antigravity: return "atom"
        case .cursor: return "cursorarrow.rays"
        case .claudePro: return "brain.head.profile"
        case .chatgptPlus: return "bubble.left.and.text.bubble.right"
        }
    }

    /// 品牌主题色（Hex）
    var accentHex: String {
        switch self {
        case .deepseek: return "#4D6BFE"
        case .siliconflow: return "#7C3AED"
        case .openrouter: return "#10B981"
        case .antigravity: return "#4285F4"
        case .cursor: return "#0EA5E9"
        case .claudePro: return "#D97757"
        case .chatgptPlus: return "#10A37F"
        }
    }

    /// 默认货币单位
    var defaultCurrency: CurrencyCode {
        switch self {
        case .deepseek, .siliconflow: return .cny
        case .openrouter, .antigravity, .cursor, .claudePro, .chatgptPlus: return .usd
        }
    }

    /// 凭证输入框提示文案
    var credentialLabel: String {
        switch self {
        case .deepseek, .siliconflow, .openrouter:
            return "API Key"
        case .antigravity:
            return "状态 JSON 文件路径（留空使用默认桥接路径）或直接粘贴 JSON"
        case .cursor:
            return "Session Token（留空可自动读取本地 Cursor 登录态）"
        case .claudePro:
            return "Session Key Cookie (sessionKey=sk-ant-sid01-...)"
        case .chatgptPlus:
            return "Access Token（来自 chatgpt.com/api/auth/session）"
        }
    }

    /// 凭证输入框占位符
    var credentialPlaceholder: String {
        switch self {
        case .deepseek: return "sk-xxxxxxxxxxxxxxxx"
        case .siliconflow: return "sk-xxxxxxxxxxxxxxxx"
        case .openrouter: return "sk-or-v1-xxxxxxxxxxxxxxxx"
        case .antigravity: return "留空自动读取 ~/Library/Application Support/AIBalance/antigravity_status.json"
        case .cursor: return "WorkosCursorSessionToken 或留空自动探测"
        case .claudePro: return "sk-ant-sid01-xxxxxxxxxxxxxxxx"
        case .chatgptPlus: return "eyJhbGciOiJSUzI1NiIs..."
        }
    }

    /// 凭证获取帮助说明
    var credentialHelpText: String {
        switch self {
        case .deepseek:
            return "在 platform.deepseek.com 创建 API Key，将调用官方 /user/balance 接口。"
        case .siliconflow:
            return "在 cloud.siliconflow.cn 获取 API Key，将调用官方 /v1/user/info 接口。"
        case .openrouter:
            return "在 openrouter.ai/keys 创建 API Key，将调用官方 /api/v1/credits 接口。"
        case .antigravity:
            return "通过 Antigravity CLI 官方 /statusline 桥接脚本自动同步实时配额（支持 5 小时窗口与周配额）。也可直接在此粘贴状态 JSON 或输入百分比（如 85%）。"
        case .cursor:
            return "推荐勾选「自动读取本地 Cursor」直接解析本机已登录的 Cursor 状态，或手动粘贴网页端 WorkosCursorSessionToken。"
        case .claudePro:
            return "登录 claude.ai 后，在浏览器开发者工具 Application -> Cookies 中复制 sessionKey 的值。"
        case .chatgptPlus:
            return "登录 chatgpt.com 后访问 chatgpt.com/api/auth/session，复制其中的 accessToken 字段。"
        }
    }
}

enum ProviderCategory: String, Codable, Sendable {
    case apiBalance = "API 余额"
    case subscription = "订阅额度"
}

enum CurrencyCode: String, Codable, CaseIterable, Identifiable, Sendable {
    case cny = "CNY"
    case usd = "USD"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .cny: return "¥"
        case .usd: return "$"
        }
    }
}

/// 单个平台账号配置（敏感凭证不落盘到此结构，仅保存在 Keychain）
struct ProviderAccount: Codable, Identifiable, Hashable, Sendable {
    var id: UUID = UUID()
    var provider: ProviderType
    var alias: String
    var isEnabled: Bool = true
    /// 低余额提醒阈值（按该账号货币单位，或订阅剩余百分比 0-100）
    var lowBalanceThreshold: Double?
    /// 仅 Cursor 使用：是否自动读取本地 state.vscdb 登录态
    var useLocalCursorAuth: Bool = true
    /// 仅 Cursor 使用：可选手动填写的 User ID（格式如 user_01XXX）
    var extraUserId: String = ""

    var displayTitle: String {
        let trimmed = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? provider.displayName : trimmed
    }
}

/// 单个模型的 Token 用量明细
struct ModelTokenUsage: Codable, Identifiable, Sendable, Equatable {
    var id: String { modelName }
    var modelName: String
    var tokens: Int
}

/// 今日单次 Token 趋势采样点
struct DailyTokenPoint: Codable, Identifiable, Sendable, Equatable {
    var id: UUID = UUID()
    var timestamp: Date
    var totalTokens: Int
}

/// 今日全局用量统计（按日自动重置，持久化在本地）
struct DailyUsageStats: Codable, Sendable {
    /// 格式 yyyy-MM-dd
    var dayKey: String
    /// 各会话最新已知 Token 数：conversationId -> (modelName, tokens, isActive)
    var sessions: [String: SessionUsageRecord] = [:]
    /// 今日累计 Token 趋势点
    var trendPoints: [DailyTokenPoint] = []

    struct SessionUsageRecord: Codable, Sendable {
        var conversationId: String
        var provider: ProviderType
        var modelName: String
        var tokens: Int
        var isActive: Bool
        var updatedAt: Date
    }

    var totalTokens: Int {
        sessions.values.reduce(0) { $0 + $1.tokens }
    }

    var activeSessionCount: Int {
        let cutoff = Date().addingTimeInterval(-300) // 5 分钟内活跃且非 idle
        return sessions.values.filter { $0.isActive && $0.updatedAt >= cutoff }.count
    }

    var todaySessionCount: Int {
        sessions.count
    }

    func modelUsages(for provider: ProviderType) -> [ModelTokenUsage] {
        var map: [String: Int] = [:]
        for rec in sessions.values where rec.provider == provider {
            map[rec.modelName, default: 0] += rec.tokens
        }
        return map
            .map { ModelTokenUsage(modelName: $0.key, tokens: $0.value) }
            .sorted { $0.tokens > $1.tokens }
    }

    func totalTokens(for provider: ProviderType) -> Int {
        sessions.values.filter { $0.provider == provider }.reduce(0) { $0 + $1.tokens }
    }

    static func todayKey() -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: Date())
    }
}

/// 多配额桶模型（例如 Antigravity 的 5 小时窗口与周配额桶）
struct QuotaBucket: Codable, Identifiable, Sendable, Equatable {
    var id: String
    var name: String
    /// 剩余比例 0.0 ~ 1.0
    var remainingFraction: Double
    var remainingAmount: Double?
    var resetDate: Date?

    var remainingPercent: Int {
        Int((max(0, min(1, remainingFraction)) * 100).rounded())
    }

    var usedFraction: Double {
        max(0, min(1, 1.0 - remainingFraction))
    }
}

/// 抓取到的单次余额 / 额度快照
struct BalanceSnapshot: Codable, Sendable, Equatable {
    var accountId: UUID
    var fetchedAt: Date

    /// 金额类字段（API 平台或按美元计费的平台）
    var balanceAmount: Double?
    var currency: CurrencyCode
    var totalUsedAmount: Double?
    var grantedBalance: Double?
    var toppedUpBalance: Double?

    /// 订阅配额类字段（例如 Cursor 500 次高级请求、订阅套餐状态）
    var quotaUsed: Int?
    var quotaLimit: Int?
    var quotaBuckets: [QuotaBucket]?
    var planName: String?
    var resetDate: Date?
    var subtitle: String?

    /// 会话与模型 Token 遥测字段（供今日 AI 用量看板统计）
    var sessionId: String?
    var activeModelName: String?
    var sessionTokens: Int?
    var isSessionActive: Bool = false
    var modelUsages: [ModelTokenUsage]?

    /// 是否为演示数据
    var isDemo: Bool = false

    /// 剩余额度比例（0.0 ~ 1.0），仅适用于订阅配额
    var remainingRatio: Double? {
        if let buckets = quotaBuckets, !buckets.isEmpty {
            return buckets.map(\.remainingFraction).min()
        }
        guard let used = quotaUsed, let limit = quotaLimit, limit > 0 else { return nil }
        return max(0, min(1, Double(limit - used) / Double(limit)))
    }

    /// 已使用比例（0.0 ~ 1.0）
    var usedRatio: Double? {
        if let ratio = remainingRatio {
            return max(0, min(1, 1.0 - ratio))
        }
        guard let used = quotaUsed, let limit = quotaLimit, limit > 0 else { return nil }
        return max(0, min(1, Double(used) / Double(limit)))
    }

    /// 返回 (5小时剩余%, 每周剩余%) 双指标元组，供顶部状态栏上下双行显示
    func dualQuotaPair() -> (fiveHour: Int, weekly: Int)? {
        guard let buckets = quotaBuckets, !buckets.isEmpty else { return nil }
        let fiveH = buckets.first(where: { $0.id.lowercased() == "gemini-5h" })
            ?? buckets.filter { $0.id.lowercased().contains("5h") }.min(by: { $0.remainingFraction < $1.remainingFraction })
        let weekly = buckets.first(where: { $0.id.lowercased() == "gemini-weekly" })
            ?? buckets.filter { $0.id.lowercased().contains("weekly") }.min(by: { $0.remainingFraction < $1.remainingFraction })
        if let fiveH, let weekly {
            return (fiveH.remainingPercent, weekly.remainingPercent)
        }
        return nil
    }

    /// 简短状态栏显示文本
    func compactText() -> String {
        if let amount = balanceAmount {
            return String(format: "%@%.2f", currency.symbol, amount)
        }
        if let buckets = quotaBuckets, !buckets.isEmpty {
            let fiveH = buckets.first(where: { $0.id.lowercased() == "gemini-5h" })
                ?? buckets.filter { $0.id.lowercased().contains("5h") }.min(by: { $0.remainingFraction < $1.remainingFraction })
            let weekly = buckets.first(where: { $0.id.lowercased() == "gemini-weekly" })
                ?? buckets.filter { $0.id.lowercased().contains("weekly") }.min(by: { $0.remainingFraction < $1.remainingFraction })

            if let fiveH, let weekly {
                return "5h \(fiveH.remainingPercent)% · 周 \(weekly.remainingPercent)%"
            }
            if let minRemaining = buckets.map(\.remainingPercent).min() {
                return "\(minRemaining)%"
            }
        }
        if let used = quotaUsed, let limit = quotaLimit, limit > 0 {
            let remaining = max(0, limit - used)
            return "\(remaining)/\(limit)"
        }
        if let plan = planName, !plan.isEmpty {
            return plan
        }
        return "--"
    }
}

/// 用于趋势图表的历史记录点
struct BalanceHistoryPoint: Codable, Identifiable, Sendable {
    var id: UUID = UUID()
    var accountId: UUID
    var timestamp: Date
    /// 统一记录的数值（金额平台为余额，配额平台为剩余次数）
    var value: Double
    var currency: CurrencyCode?
}

/// 状态栏主显示模式
enum StatusBarDisplayMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case totalSummary = "汇总总余额"
    case pinnedAccount = "指定单个平台"
    case iconOnly = "仅显示图标"

    var id: String { rawValue }
}

/// 全局应用设置
struct AppSettings: Codable, Sendable {
    var refreshIntervalMinutes: Int = 15
    var displayMode: StatusBarDisplayMode = .totalSummary
    var pinnedAccountId: UUID?
    var summaryCurrency: CurrencyCode = .cny
    var usdToCnyRate: Double = 7.25
    var enableLowBalanceNotifications: Bool = true
    var launchAtLogin: Bool = false
}

/// 账号实时加载状态（刷新期间保留旧快照，避免界面闪烁与高度跳变）
enum FetchState: Equatable, Sendable {
    case idle
    case loading(previous: BalanceSnapshot?)
    case success(BalanceSnapshot)
    case failure(String, previous: BalanceSnapshot?)

    var snapshot: BalanceSnapshot? {
        switch self {
        case .success(let snap): return snap
        case .loading(let prev): return prev
        case .failure(_, let prev): return prev
        case .idle: return nil
        }
    }

    var errorMessage: String? {
        if case .failure(let msg, _) = self { return msg }
        return nil
    }

    var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }
}
