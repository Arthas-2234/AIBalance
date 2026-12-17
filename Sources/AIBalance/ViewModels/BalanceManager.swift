import Foundation
import Observation

/// 全局状态管理器：负责账号管理、定时轮询、汇率汇总、状态栏文案与趋势数据记录
@Observable
@MainActor
final class BalanceManager {
    var accounts: [ProviderAccount] = []
    var settings: AppSettings = AppSettings()
    var states: [UUID: FetchState] = [:]
    var history: [BalanceHistoryPoint] = []
    var dailyUsage: DailyUsageStats = DailyUsageStats(dayKey: DailyUsageStats.todayKey())
    var antigravityModelUsages: [ModelTokenUsage] = []
    var antigravityDailyBars: [DailyTokenBar] = []
    var liveActiveSessionCount: Int = 0
    var liveTodaySessionCount: Int = 0
    var lastRefreshDate: Date?
    var isRefreshingAll: Bool = false
    var isDemoMode: Bool = false
    var launchAtLoginError: String?

    private var timerTask: Task<Void, Never>?

    init() {
        self.accounts = HistoryStore.shared.loadAccounts()
        self.settings = HistoryStore.shared.loadSettings()
        self.history = HistoryStore.shared.loadHistory()
        self.dailyUsage = HistoryStore.shared.loadDailyUsage()
        self.settings.launchAtLogin = LaunchAtLoginService.shared.isEnabled

        // 启动时先恢复上次成功查询的快照，断网或刷新前也能直接展示上次结果
        let cachedSnapshots = HistoryStore.shared.loadLastSnapshots()
        for (id, snap) in cachedSnapshots {
            self.states[id] = .success(snap)
        }
        if let latestCached = cachedSnapshots.values.map(\.fetchedAt).max() {
            self.lastRefreshDate = latestCached
        }

        NotificationService.shared.requestAuthorizationIfNeeded()
        restartAutoRefreshTimer()

        if !accounts.isEmpty {
            Task { await refreshAll() }
        } else {
            Task { await refreshLocalTranscriptUsage() }
        }
    }

    /// 扫描本地 Antigravity 今日全部会话日志（含桌面端、IDE、CLI），更新精准的今日 Token 与会话数
    func refreshLocalTranscriptUsage() async {
        guard !isDemoMode else { return }
        let scan = await AntigravityTranscriptScanner.scanToday()

        let today = DailyUsageStats.todayKey()
        var updated = DailyUsageStats(dayKey: today)
        updated.sessions = scan.sessions
        updated.trendPoints = scan.trendPoints
        dailyUsage = updated
        antigravityModelUsages = scan.modelTotals
        antigravityDailyBars = scan.last7DaysBars
        liveActiveSessionCount = scan.activeSessionCount
        liveTodaySessionCount = scan.todaySessionCount
        HistoryStore.shared.saveDailyUsage(updated)
    }

    // MARK: - 账号增删改

    func addAccount(_ account: ProviderAccount, secret: String) {
        if isDemoMode {
            exitDemoMode()
        }
        accounts.append(account)
        KeychainService.shared.save(secret: secret, for: account.id)
        HistoryStore.shared.saveAccounts(accounts)
        Task { await refresh(account: account) }
    }

    func updateAccount(_ account: ProviderAccount, newSecret: String?) {
        guard let idx = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        accounts[idx] = account
        if let newSecret {
            KeychainService.shared.save(secret: newSecret, for: account.id)
        }
        HistoryStore.shared.saveAccounts(accounts)
        if account.isEnabled {
            Task { await refresh(account: account) }
        }
    }

    func deleteAccount(_ account: ProviderAccount) {
        accounts.removeAll { $0.id == account.id }
        states.removeValue(forKey: account.id)
        history.removeAll { $0.accountId == account.id }
        KeychainService.shared.delete(for: account.id)

        if settings.pinnedAccountId == account.id {
            settings.pinnedAccountId = nil
            saveSettings()
        }
        HistoryStore.shared.saveAccounts(accounts)
        HistoryStore.shared.saveHistory(history)
        persistLastSnapshots()
    }

    func loadSecret(for accountId: UUID) -> String {
        KeychainService.shared.load(for: accountId) ?? ""
    }

    /// 拖拽调整平台账号顺序
    func moveAccounts(fromOffsets source: IndexSet, toOffset destination: Int) {
        let count = accounts.count
        guard count > 1 else { return }
        var items = accounts
        let moving = source.sorted().map { items[$0] }
        for idx in source.sorted(by: >) {
            items.remove(at: idx)
        }
        let adjustedDest = destination - source.filter { $0 < destination }.count
        let insertIndex = max(0, min(items.count, adjustedDest))
        items.insert(contentsOf: moving, at: insertIndex)
        accounts = items
        HistoryStore.shared.saveAccounts(accounts)
    }

    /// 快捷上移 / 下移单个平台卡片顺序（offset = -1 上移，+1 下移）
    func moveAccount(_ account: ProviderAccount, offset: Int) {
        guard let idx = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        let newIdx = idx + offset
        guard newIdx >= 0 && newIdx < accounts.count else { return }
        accounts.swapAt(idx, newIdx)
        HistoryStore.shared.saveAccounts(accounts)
    }

    // MARK: - 设置持久化与开机自启

    func saveSettings() {
        HistoryStore.shared.saveSettings(settings)
        restartAutoRefreshTimer()
    }

    /// 循环切换皮肤外观：跟随系统 -> 始终白天 -> 始终夜间
    func cycleAppearanceMode() {
        settings.appearanceMode = settings.appearanceMode.next
        HistoryStore.shared.saveSettings(settings)
    }

    /// 一键切换 API 汇总折算币种（CNY <-> USD）
    func cycleSummaryCurrency() {
        settings.summaryCurrency = (settings.summaryCurrency == .cny) ? .usd : .cny
        HistoryStore.shared.saveSettings(settings)
    }

    func toggleLaunchAtLogin(_ enabled: Bool) {
        let err = LaunchAtLoginService.shared.setEnabled(enabled)
        launchAtLoginError = err
        if err == nil {
            settings.launchAtLogin = enabled
            saveSettings()
        } else {
            settings.launchAtLogin = LaunchAtLoginService.shared.isEnabled
        }
    }

    // MARK: - 刷新与定时轮询

    func restartAutoRefreshTimer() {
        timerTask?.cancel()
        let interval = max(1, settings.refreshIntervalMinutes)
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval) * 60 * 1_000_000_000)
                guard !Task.isCancelled else { break }
                await self?.refreshAll()
            }
        }
    }

    func refreshAll() async {
        guard !isDemoMode else { return }
        let enabledAccounts = accounts.filter(\.isEnabled)
        guard !enabledAccounts.isEmpty else { return }

        isRefreshingAll = true
        await refreshLocalTranscriptUsage()
        await withTaskGroup(of: Void.self) { group in
            for account in enabledAccounts {
                group.addTask { [weak self] in
                    await self?.refresh(account: account)
                }
            }
        }
        lastRefreshDate = Date()
        isRefreshingAll = false
    }

    func refresh(account: ProviderAccount) async {
        guard !isDemoMode else { return }
        let previous = states[account.id]?.snapshot
        states[account.id] = .loading(previous: previous)
        let secret = KeychainService.shared.load(for: account.id)

        do {
            let snapshot = try await ProviderFetcher.shared.fetch(account: account, secret: secret)
            states[account.id] = .success(snapshot)
            persistLastSnapshots()
            recordHistory(snapshot: snapshot)
            recordDailyTokenUsage(account: account, snapshot: snapshot)
            NotificationService.shared.evaluateAndNotify(
                account: account,
                snapshot: snapshot,
                enabled: settings.enableLowBalanceNotifications
            )
        } catch {
            states[account.id] = .failure(error.localizedDescription, previous: previous)
        }
    }

    private func persistLastSnapshots() {
        var map: [UUID: BalanceSnapshot] = [:]
        for (id, st) in states {
            if let snap = st.snapshot, !snap.isDemo {
                map[id] = snap
            }
        }
        HistoryStore.shared.saveLastSnapshots(map)
    }

    private func recordHistory(snapshot: BalanceSnapshot) {
        let value: Double
        let currency: CurrencyCode?
        if let balance = snapshot.balanceAmount {
            value = balance
            currency = snapshot.currency
        } else if let buckets = snapshot.quotaBuckets, !buckets.isEmpty,
                  let minPct = buckets.map(\.remainingPercent).min() {
            value = Double(minPct)
            currency = nil
        } else if let used = snapshot.quotaUsed, let limit = snapshot.quotaLimit, limit > 0 {
            value = Double(max(0, limit - used))
            currency = nil
        } else {
            return
        }

        // 避免短时间内（10 分钟内）记录完全相同的冗余点
        if let last = history.last(where: { $0.accountId == snapshot.accountId }),
           snapshot.fetchedAt.timeIntervalSince(last.timestamp) < 600,
           abs(last.value - value) < 0.001 {
            return
        }

        history.append(
            BalanceHistoryPoint(
                accountId: snapshot.accountId,
                timestamp: snapshot.fetchedAt,
                value: value,
                currency: currency
            )
        )
        HistoryStore.shared.saveHistory(history)
    }

    private func recordDailyTokenUsage(account: ProviderAccount, snapshot: BalanceSnapshot) {
        // Antigravity 的今日用量与会话由 AntigravityTranscriptScanner 全量精准统计，不再被单个 CLI 快照覆盖
        if account.provider == .antigravity {
            Task { await refreshLocalTranscriptUsage() }
            return
        }

        let today = DailyUsageStats.todayKey()
        if dailyUsage.dayKey != today {
            dailyUsage = DailyUsageStats(dayKey: today)
        }

        guard let tokens = snapshot.sessionTokens, tokens > 0 else { return }
        let sid = snapshot.sessionId ?? "default-\(account.id.uuidString)"
        let modelName = snapshot.activeModelName ?? account.displayTitle

        let prevTokens = dailyUsage.sessions[sid]?.tokens ?? 0
        dailyUsage.sessions[sid] = DailyUsageStats.SessionUsageRecord(
            conversationId: sid,
            provider: account.provider,
            modelName: modelName,
            tokens: max(prevTokens, tokens),
            isActive: snapshot.isSessionActive,
            updatedAt: snapshot.fetchedAt
        )

        let total = dailyUsage.totalTokens
        if let last = dailyUsage.trendPoints.last {
            // 仅在累计用量真实发生变化时记录新采样点，避免写入重复平点
            if total > last.totalTokens {
                dailyUsage.trendPoints.append(DailyTokenPoint(timestamp: snapshot.fetchedAt, totalTokens: total))
            }
        } else {
            dailyUsage.trendPoints.append(DailyTokenPoint(timestamp: snapshot.fetchedAt, totalTokens: total))
        }
        HistoryStore.shared.saveDailyUsage(dailyUsage)
    }

    /// 返回当前状态栏对应的 (5小时%, 每周%) 双行数据（若当前展示平台具备双配额桶）
    var menuBarDualQuota: (fiveHour: Int, weekly: Int)? {
        guard settings.displayMode != .iconOnly else { return nil }
        switch settings.displayMode {
        case .pinnedAccount:
            if let pinnedId = settings.pinnedAccountId,
               let snap = states[pinnedId]?.snapshot {
                return snap.dualQuotaPair()
            }
            if let first = accounts.first(where: \.isEnabled),
               let snap = states[first.id]?.snapshot {
                return snap.dualQuotaPair()
            }
            return nil
        case .totalSummary:
            if totalSummaryBalance != nil {
                return nil
            }
            if let firstSub = accounts.first(where: { $0.isEnabled && $0.provider.category == .subscription }),
               let snap = states[firstSub.id]?.snapshot {
                return snap.dualQuotaPair()
            }
            return nil
        case .iconOnly:
            return nil
        }
    }

    /// 获取某个平台的今日各模型用量明细
    func modelUsages(for account: ProviderAccount) -> [ModelTokenUsage] {
        if let explicit = states[account.id]?.snapshot?.modelUsages, !explicit.isEmpty {
            return explicit
        }
        if account.provider == .antigravity && !antigravityModelUsages.isEmpty {
            return antigravityModelUsages
        }
        return dailyUsage.modelUsages(for: account.provider)
    }

    /// 获取某个平台的今日总 Token 用量
    func todayTokens(for account: ProviderAccount) -> Int {
        if let explicit = states[account.id]?.snapshot?.modelUsages, !explicit.isEmpty {
            return explicit.reduce(0) { $0 + $1.tokens }
        }
        if account.provider == .antigravity && !antigravityModelUsages.isEmpty {
            return antigravityModelUsages.reduce(0) { $0 + $1.tokens }
        }
        return dailyUsage.totalTokens(for: account.provider)
    }

    var activeSessionCountDisplay: Int {
        isDemoMode ? dailyUsage.activeSessionCount : max(liveActiveSessionCount, dailyUsage.activeSessionCount)
    }

    var todaySessionCountDisplay: Int {
        isDemoMode ? dailyUsage.todaySessionCount : max(liveTodaySessionCount, dailyUsage.todaySessionCount)
    }

    // MARK: - 汇总金额与状态栏文本

    /// 将指定金额折算为汇总货币
    func convertToSummaryCurrency(amount: Double, from currency: CurrencyCode) -> Double {
        if currency == settings.summaryCurrency {
            return amount
        }
        let rate = max(0.1, settings.usdToCnyRate)
        switch (currency, settings.summaryCurrency) {
        case (.usd, .cny): return amount * rate
        case (.cny, .usd): return amount / rate
        default: return amount
        }
    }

    /// 所有启用 API 平台折算后的总余额
    var totalSummaryBalance: Double? {
        var total = 0.0
        var hasAny = false
        for account in accounts where account.isEnabled {
            if let snap = states[account.id]?.snapshot, let amount = snap.balanceAmount {
                total += convertToSummaryCurrency(amount: amount, from: snap.currency)
                hasAny = true
            }
        }
        return hasAny ? total : nil
    }

    /// 顶部状态栏显示的图标名称（固定某个平台时自动切换为该平台的图标，刷新时保持稳定不跳变）
    var menuBarSymbolName: String {
        switch settings.displayMode {
        case .pinnedAccount:
            if let pinnedId = settings.pinnedAccountId,
               let account = accounts.first(where: { $0.id == pinnedId }) {
                return account.provider.symbolName
            }
            if let first = accounts.first(where: \.isEnabled) {
                return first.provider.symbolName
            }
            return "sparkles"
        case .totalSummary:
            if totalSummaryBalance != nil {
                return "sparkles"
            }
            if let firstSub = accounts.first(where: { $0.isEnabled && $0.provider.category == .subscription && states[$0.id]?.snapshot != nil }) {
                return firstSub.provider.symbolName
            }
            return "sparkles"
        case .iconOnly:
            if let pinnedId = settings.pinnedAccountId,
               let account = accounts.first(where: { $0.id == pinnedId }) {
                return account.provider.symbolName
            }
            return "sparkles"
        }
    }

    /// 顶部状态栏显示的简短文案
    var menuBarDisplayText: String {
        switch settings.displayMode {
        case .iconOnly:
            return ""
        case .pinnedAccount:
            if let pinnedId = settings.pinnedAccountId,
               let snap = states[pinnedId]?.snapshot {
                return snap.compactText()
            }
            if let first = accounts.first(where: \.isEnabled),
               let snap = states[first.id]?.snapshot {
                return snap.compactText()
            }
            return "--"
        case .totalSummary:
            if let total = totalSummaryBalance {
                return String(format: "%@%.2f", settings.summaryCurrency.symbol, total)
            }
            // 若用户只配置了订阅制账号，则自动展示第一个订阅账号的配额
            if let firstSub = accounts.first(where: { $0.isEnabled && $0.provider.category == .subscription }),
               let snap = states[firstSub.id]?.snapshot {
                return snap.compactText()
            }
            return accounts.isEmpty ? "AI余额" : "--"
        }
    }

    /// 获取某个账号的近 7 日每日 Token 柱状数据（目前用于 Antigravity）
    func dailyTokenBars(for account: ProviderAccount) -> [DailyTokenBar] {
        account.provider == .antigravity ? antigravityDailyBars : []
    }

    /// 获取某个账号的历史趋势数据
    func historyPoints(for accountId: UUID) -> [BalanceHistoryPoint] {
        history
            .filter { $0.accountId == accountId }
            .sorted { $0.timestamp < $1.timestamp }
    }

    // MARK: - 演示预览模式（方便首次运行体验完整 UI 与趋势图）

    func loadDemoData() {
        isDemoMode = true
        let dsId = UUID()
        let sfId = UUID()
        let orId = UUID()
        let agyId = UUID()
        let cursorId = UUID()
        let claudeId = UUID()

        accounts = [
            ProviderAccount(id: agyId, provider: .antigravity, alias: "Antigravity", lowBalanceThreshold: 20),
            ProviderAccount(id: dsId, provider: .deepseek, alias: "DeepSeek 主号", lowBalanceThreshold: 20),
            ProviderAccount(id: sfId, provider: .siliconflow, alias: "硅基流动", lowBalanceThreshold: 10),
            ProviderAccount(id: orId, provider: .openrouter, alias: "OpenRouter", lowBalanceThreshold: 5),
            ProviderAccount(id: cursorId, provider: .cursor, alias: "Cursor Pro", lowBalanceThreshold: 20),
            ProviderAccount(id: claudeId, provider: .claudePro, alias: "Claude Pro", lowBalanceThreshold: 20)
        ]

        let now = Date()
        let nextReset = Calendar.current.date(byAdding: .day, value: 12, to: now)

        states = [
            agyId: .success(BalanceSnapshot(
                accountId: agyId, fetchedAt: now, balanceAmount: nil, currency: .usd,
                quotaUsed: 22, quotaLimit: 100,
                quotaBuckets: [
                    QuotaBucket(
                        id: "gemini-5h", name: "Gemini 5小时",
                        remainingFraction: 0.78, remainingAmount: nil,
                        resetDate: now.addingTimeInterval(2 * 3600 + 25 * 60)
                    ),
                    QuotaBucket(
                        id: "gemini-weekly", name: "Gemini 周配额",
                        remainingFraction: 0.86, remainingAmount: nil,
                        resetDate: now.addingTimeInterval(4 * 86400)
                    )
                ],
                planName: "Antigravity",
                subtitle: "模型：Gemini · 同步于刚刚", isDemo: true
            )),
            dsId: .success(BalanceSnapshot(
                accountId: dsId, fetchedAt: now, balanceAmount: 86.42, currency: .cny,
                grantedBalance: 10.0, toppedUpBalance: 76.42,
                subtitle: "充值 ¥76.42 · 赠金 ¥10.00", isDemo: true
            )),
            sfId: .success(BalanceSnapshot(
                accountId: sfId, fetchedAt: now, balanceAmount: 42.80, currency: .cny,
                grantedBalance: 14.0, toppedUpBalance: 28.80,
                subtitle: "充值 ¥28.80 · 赠金 ¥14.00", isDemo: true
            )),
            orId: .success(BalanceSnapshot(
                accountId: orId, fetchedAt: now, balanceAmount: 18.65, currency: .usd,
                totalUsedAmount: 6.35, toppedUpBalance: 25.00,
                subtitle: "累计充值 $25.00 · 已用 $6.35", isDemo: true
            )),
            cursorId: .success(BalanceSnapshot(
                accountId: cursorId, fetchedAt: now, balanceAmount: nil, currency: .usd,
                quotaUsed: 185, quotaLimit: 500, planName: "Cursor Pro", resetDate: nextReset,
                subtitle: "高速请求已用 185 / 500 次 · 12 天后重置", isDemo: true
            )),
            claudeId: .success(BalanceSnapshot(
                accountId: claudeId, fetchedAt: now, balanceAmount: nil, currency: .usd,
                quotaUsed: 32, quotaLimit: 100, planName: "Claude Pro",
                subtitle: "5 小时窗口已用 32%", isDemo: true
            ))
        ]

        // 构造近 7 天消耗趋势点
        var demoHistory: [BalanceHistoryPoint] = []
        let agyValues: [Double] = [96, 92, 88, 94, 85, 81, 78]
        let dsValues: [Double] = [120.0, 114.2, 108.5, 101.8, 96.3, 91.0, 86.42]
        let sfValues: [Double] = [60.0, 56.5, 53.0, 49.8, 47.2, 45.0, 42.80]
        let orValues: [Double] = [25.0, 24.1, 22.8, 21.5, 20.4, 19.3, 18.65]
        for dayOffset in 0..<7 {
            let ts = Calendar.current.date(byAdding: .day, value: -(6 - dayOffset), to: now) ?? now
            demoHistory.append(BalanceHistoryPoint(accountId: agyId, timestamp: ts, value: agyValues[dayOffset], currency: nil))
            demoHistory.append(BalanceHistoryPoint(accountId: dsId, timestamp: ts, value: dsValues[dayOffset], currency: .cny))
            demoHistory.append(BalanceHistoryPoint(accountId: sfId, timestamp: ts, value: sfValues[dayOffset], currency: .cny))
            demoHistory.append(BalanceHistoryPoint(accountId: orId, timestamp: ts, value: orValues[dayOffset], currency: .usd))
        }
        history = demoHistory

        // 构造示例今日 Token 用量与曲线
        var demoDaily = DailyUsageStats(dayKey: DailyUsageStats.todayKey())
        demoDaily.sessions = [
            "demo-1": .init(conversationId: "demo-1", provider: .antigravity, modelName: "Gemini 4 Neon (High)", tokens: 14_160_000, isActive: true, updatedAt: now),
            "demo-2": .init(conversationId: "demo-2", provider: .antigravity, modelName: "Gemini 4 Flash", tokens: 1_540_000, isActive: false, updatedAt: now),
            "demo-3": .init(conversationId: "demo-3", provider: .cursor, modelName: "claude-sonnet-4", tokens: 8_200_000, isActive: false, updatedAt: now)
        ]
        let curveTotals = [0, 3_200_000, 9_500_000, 14_800_000, 19_600_000, 23_900_000]
        demoDaily.trendPoints = curveTotals.enumerated().map { idx, val in
            DailyTokenPoint(timestamp: now.addingTimeInterval(Double(idx - 5) * 3600), totalTokens: val)
        }
        dailyUsage = demoDaily
        let barTotals = [6_800_000, 11_200_000, 9_400_000, 14_500_000, 8_900_000, 12_600_000, 15_700_000]
        let barDf = DateFormatter()
        barDf.dateFormat = "yyyy-MM-dd"
        antigravityDailyBars = barTotals.enumerated().map { idx, tok in
            let d = Calendar.current.date(byAdding: .day, value: idx - 6, to: Calendar.current.startOfDay(for: now)) ?? now
            return DailyTokenBar(dayKey: barDf.string(from: d), date: d, tokens: tok)
        }
        lastRefreshDate = now
    }

    func exitDemoMode() {
        isDemoMode = false
        accounts = HistoryStore.shared.loadAccounts()
        history = HistoryStore.shared.loadHistory()
        dailyUsage = HistoryStore.shared.loadDailyUsage()
        states = [:]
        lastRefreshDate = nil
    }
}
