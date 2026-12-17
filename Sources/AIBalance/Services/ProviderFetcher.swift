import Foundation
import SQLite3

/// 平台抓取错误类型
enum FetchError: LocalizedError {
    case missingCredential(String)
    case invalidURL
    case httpError(Int, String)
    case invalidResponse(String)
    case localCursorAuthNotFound(String)

    var errorDescription: String? {
        switch self {
        case .missingCredential(let msg): return msg
        case .invalidURL: return "无效的接口地址"
        case .httpError(let code, let detail):
            if code == 401 || code == 403 {
                return "认证失败 (HTTP \(code))：\(detail)"
            }
            return "请求失败 (HTTP \(code))：\(detail)"
        case .invalidResponse(let detail): return "数据解析失败：\(detail)"
        case .localCursorAuthNotFound(let detail): return detail
        }
    }
}

/// 六大 AI 平台余额与订阅额度抓取引擎
final class ProviderFetcher: Sendable {
    static let shared = ProviderFetcher()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        self.session = URLSession(configuration: config)
    }

    func fetch(account: ProviderAccount, secret: String?) async throws -> BalanceSnapshot {
        switch account.provider {
        case .deepseek:
            return try await fetchDeepSeek(account: account, apiKey: secret)
        case .siliconflow:
            return try await fetchSiliconFlow(account: account, apiKey: secret)
        case .moonshot:
            return try await fetchMoonshot(account: account, apiKey: secret)
        case .openrouter:
            return try await fetchOpenRouter(account: account, apiKey: secret)
        case .newapi:
            return try await fetchNewAPI(account: account, rawToken: secret)
        case .antigravity:
            return try await fetchAntigravity(account: account, rawInput: secret)
        case .cursor:
            return try await fetchCursor(account: account, manualToken: secret)
        case .claudePro:
            return try await fetchClaudePro(account: account, sessionKey: secret)
        case .chatgptPlus:
            return try await fetchChatGPTPlus(account: account, rawToken: secret)
        }
    }

    // MARK: - 1. DeepSeek

    private func fetchDeepSeek(account: ProviderAccount, apiKey: String?) async throws -> BalanceSnapshot {
        let key = try requireSecret(apiKey, message: "请先在设置中填写 DeepSeek API Key")
        guard let url = URL(string: "https://api.deepseek.com/user/balance") else {
            throw FetchError.invalidURL
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data = try await perform(request)

        struct DeepSeekResponse: Decodable {
            struct BalanceInfo: Decodable {
                let currency: String
                let total_balance: String
                let granted_balance: String?
                let topped_up_balance: String?
            }
            let is_available: Bool?
            let balance_infos: [BalanceInfo]?
        }

        let decoded = try JSONDecoder().decode(DeepSeekResponse.self, from: data)
        guard let infos = decoded.balance_infos, !infos.isEmpty else {
            throw FetchError.invalidResponse("未返回 balance_infos 字段")
        }

        let chosen = infos.first(where: { $0.currency.uppercased() == "CNY" }) ?? infos[0]
        let total = Double(chosen.total_balance) ?? 0
        let granted = chosen.granted_balance.flatMap(Double.init)
        let toppedUp = chosen.topped_up_balance.flatMap(Double.init)
        let currency: CurrencyCode = chosen.currency.uppercased() == "USD" ? .usd : .cny

        var parts: [String] = []
        if let toppedUp { parts.append(String(format: "充值 %@%.2f", currency.symbol, toppedUp)) }
        if let granted, granted > 0 { parts.append(String(format: "赠金 %@%.2f", currency.symbol, granted)) }

        return BalanceSnapshot(
            accountId: account.id,
            fetchedAt: Date(),
            balanceAmount: total,
            currency: currency,
            grantedBalance: granted,
            toppedUpBalance: toppedUp,
            subtitle: parts.isEmpty ? nil : parts.joined(separator: " · ")
        )
    }

    // MARK: - 2. 硅基流动 SiliconFlow

    private func fetchSiliconFlow(account: ProviderAccount, apiKey: String?) async throws -> BalanceSnapshot {
        let key = try requireSecret(apiKey, message: "请先在设置中填写硅基流动 API Key")
        guard let url = URL(string: "https://api.siliconflow.cn/v1/user/info") else {
            throw FetchError.invalidURL
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data = try await perform(request)

        struct SFResponse: Decodable {
            struct UserData: Decodable {
                let balance: String?
                let chargeBalance: String?
                let totalBalance: String?
            }
            let data: UserData?
        }

        let decoded = try JSONDecoder().decode(SFResponse.self, from: data)
        guard let userData = decoded.data else {
            throw FetchError.invalidResponse("未返回用户信息")
        }

        let granted = userData.balance.flatMap(Double.init) ?? 0
        let charged = userData.chargeBalance.flatMap(Double.init) ?? 0
        let total = userData.totalBalance.flatMap(Double.init) ?? (granted + charged)

        let subtitle = String(format: "充值 ¥%.2f · 赠金 ¥%.2f", charged, granted)

        return BalanceSnapshot(
            accountId: account.id,
            fetchedAt: Date(),
            balanceAmount: total,
            currency: .cny,
            grantedBalance: granted,
            toppedUpBalance: charged,
            subtitle: subtitle
        )
    }

    // MARK: - 2.5 Moonshot Kimi

    private func fetchMoonshot(account: ProviderAccount, apiKey: String?) async throws -> BalanceSnapshot {
        let key = try requireSecret(apiKey, message: "请先在设置中填写 Moonshot Kimi API Key")
        let base = normalizeBaseURL(account.customBaseURL, fallback: "https://api.moonshot.cn")
        guard let url = URL(string: "\(base)/v1/users/me/balance") else {
            throw FetchError.invalidURL
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data = try await perform(request)

        struct MoonshotResp: Decodable {
            struct BalanceData: Decodable {
                let available_balance: Double?
                let voucher_balance: Double?
                let cash_balance: Double?
            }
            let data: BalanceData?
        }

        let decoded = try JSONDecoder().decode(MoonshotResp.self, from: data)
        guard let b = decoded.data, let total = b.available_balance else {
            throw FetchError.invalidResponse("未返回 available_balance 字段")
        }

        let currency = account.effectiveCurrency
        var parts: [String] = []
        if let cash = b.cash_balance {
            parts.append(String(format: "现金 %@%.2f", currency.symbol, cash))
        }
        if let voucher = b.voucher_balance, voucher > 0 {
            parts.append(String(format: "代金券 %@%.2f", currency.symbol, voucher))
        }

        return BalanceSnapshot(
            accountId: account.id,
            fetchedAt: Date(),
            balanceAmount: total,
            currency: currency,
            grantedBalance: b.voucher_balance,
            toppedUpBalance: b.cash_balance,
            subtitle: parts.isEmpty ? nil : parts.joined(separator: " · ")
        )
    }

    // MARK: - 3. OpenRouter

    private func fetchOpenRouter(account: ProviderAccount, apiKey: String?) async throws -> BalanceSnapshot {
        let key = try requireSecret(apiKey, message: "请先在设置中填写 OpenRouter API Key")

        // 优先调用 /api/v1/credits 获取账户总余额
        if let creditsURL = URL(string: "https://openrouter.ai/api/v1/credits") {
            var req = URLRequest(url: creditsURL)
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            if let data = try? await perform(req) {
                struct CreditsResp: Decodable {
                    struct CreditsData: Decodable {
                        let total_credits: Double
                        let total_usage: Double
                    }
                    let data: CreditsData
                }
                if let decoded = try? JSONDecoder().decode(CreditsResp.self, from: data) {
                    let remaining = max(0, decoded.data.total_credits - decoded.data.total_usage)
                    return BalanceSnapshot(
                        accountId: account.id,
                        fetchedAt: Date(),
                        balanceAmount: remaining,
                        currency: .usd,
                        totalUsedAmount: decoded.data.total_usage,
                        toppedUpBalance: decoded.data.total_credits,
                        subtitle: String(
                            format: "累计充值 $%.2f · 已用 $%.2f",
                            decoded.data.total_credits,
                            decoded.data.total_usage
                        )
                    )
                }
            }
        }

        // 回退调用 /api/v1/auth/key 获取单 Key 限额信息
        guard let keyURL = URL(string: "https://openrouter.ai/api/v1/auth/key") else {
            throw FetchError.invalidURL
        }
        var request = URLRequest(url: keyURL)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let data = try await perform(request)

        struct KeyResp: Decodable {
            struct KeyData: Decodable {
                let usage: Double?
                let limit: Double?
                let limit_remaining: Double?
            }
            let data: KeyData
        }

        let decoded = try JSONDecoder().decode(KeyResp.self, from: data)
        let used = decoded.data.usage ?? 0
        let remaining = decoded.data.limit_remaining ?? (decoded.data.limit.map { max(0, $0 - used) })

        return BalanceSnapshot(
            accountId: account.id,
            fetchedAt: Date(),
            balanceAmount: remaining ?? 0,
            currency: .usd,
            totalUsedAmount: used,
            subtitle: String(format: "Key 已消耗 $%.2f", used)
        )
    }

    // MARK: - 3.2 OneAPI / NewAPI 自定义中转站（双通道自动回退）

    private func fetchNewAPI(account: ProviderAccount, rawToken: String?) async throws -> BalanceSnapshot {
        let token = try requireSecret(rawToken, message: "请填写中转站 API Key (sk-...) 或系统访问令牌")
        let rawBase = (account.customBaseURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawBase.isEmpty else {
            throw FetchError.missingCredential("请在设置中填写中转站 Base URL（如 https://api.example.com）")
        }
        let base = normalizeBaseURL(rawBase, fallback: rawBase)
        let currency = account.effectiveCurrency

        // 通道 A：标准 OpenAI Billing 兼容接口（适用于绝大多数 OneAPI / NewAPI 的 sk-... 令牌）
        if let subURL = URL(string: "\(base)/v1/dashboard/billing/subscription") {
            var subReq = URLRequest(url: subURL)
            subReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            subReq.setValue("application/json", forHTTPHeaderField: "Accept")

            if let subData = try? await perform(subReq),
               let subObj = try? JSONSerialization.jsonObject(with: subData) as? [String: Any],
               let limitVal = (subObj["hard_limit_usd"] as? Double) ?? (subObj["system_hard_limit_usd"] as? Double) {

                var usedAmount = 0.0
                let df = DateFormatter()
                df.dateFormat = "yyyy-MM-dd"
                let now = Date()
                let startStr = df.string(from: Calendar.current.date(byAdding: .day, value: -99, to: now) ?? now)
                let endStr = df.string(from: Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now)

                if let usageURL = URL(string: "\(base)/v1/dashboard/billing/usage?start_date=\(startStr)&end_date=\(endStr)") {
                    var usageReq = URLRequest(url: usageURL)
                    usageReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                    usageReq.setValue("application/json", forHTTPHeaderField: "Accept")
                    if let usageData = try? await perform(usageReq),
                       let usageObj = try? JSONSerialization.jsonObject(with: usageData) as? [String: Any],
                       let cents = usageObj["total_usage"] as? Double {
                        usedAmount = max(0, cents / 100.0)
                    }
                }

                // 部分中转站对“无限额度”令牌返回极大值（例如 >= 100,000,000）
                if limitVal >= 100_000_000 {
                    return BalanceSnapshot(
                        accountId: account.id,
                        fetchedAt: Date(),
                        balanceAmount: nil,
                        currency: currency,
                        totalUsedAmount: usedAmount,
                        planName: "无限额度",
                        subtitle: String(format: "无限配额令牌 · 近 100 天已用 %@%.2f", currency.symbol, usedAmount)
                    )
                }

                let remaining = max(0, limitVal - usedAmount)
                return BalanceSnapshot(
                    accountId: account.id,
                    fetchedAt: Date(),
                    balanceAmount: remaining,
                    currency: currency,
                    totalUsedAmount: usedAmount,
                    toppedUpBalance: limitVal,
                    subtitle: String(format: "总额度 %@%.2f · 已用 %@%.2f", currency.symbol, limitVal, currency.symbol, usedAmount)
                )
            }
        }

        // 通道 B：OneAPI / NewAPI 用户信息接口 /api/user/self（适用于系统个人中心 Access Token + User ID）
        guard let selfURL = URL(string: "\(base)/api/user/self") else {
            throw FetchError.invalidURL
        }
        var selfReq = URLRequest(url: selfURL)
        selfReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        selfReq.setValue("application/json", forHTTPHeaderField: "Accept")
        let uid = account.extraUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !uid.isEmpty {
            selfReq.setValue(uid, forHTTPHeaderField: "New-Api-User")
            selfReq.setValue(uid, forHTTPHeaderField: "voapi-user")
        }

        let selfData = try await perform(selfReq)
        guard let root = try JSONSerialization.jsonObject(with: selfData) as? [String: Any] else {
            throw FetchError.invalidResponse("中转站返回非 JSON 数据")
        }

        if let success = root["success"] as? Bool, !success {
            let msg = (root["message"] as? String) ?? "认证失败，请检查令牌或填写 User ID"
            throw FetchError.invalidResponse(msg)
        }

        guard let dataObj = root["data"] as? [String: Any] else {
            throw FetchError.invalidResponse("未找到 data 字段，请确认 Base URL 与令牌类型")
        }

        // OneAPI / NewAPI 默认内部额度换算比例：500,000 quota = $1.00（或 ¥1.00）
        let quotaRaw = (dataObj["quota"] as? Double) ?? (dataObj["quota"] as? Int).map(Double.init) ?? 0
        let usedRaw = (dataObj["used_quota"] as? Double) ?? (dataObj["used_quota"] as? Int).map(Double.init) ?? 0
        let unit: Double = 500_000.0
        let remaining = max(0, quotaRaw / unit)
        let used = max(0, usedRaw / unit)

        return BalanceSnapshot(
            accountId: account.id,
            fetchedAt: Date(),
            balanceAmount: remaining,
            currency: currency,
            totalUsedAmount: used,
            toppedUpBalance: remaining + used,
            subtitle: String(format: "剩余 %@%.2f · 累计已用 %@%.2f", currency.symbol, remaining, currency.symbol, used)
        )
    }

    private func normalizeBaseURL(_ raw: String?, fallback: String) -> String {
        var s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { s = fallback }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "https://\(s)"
        }
        while s.hasSuffix("/") {
            s.removeLast()
        }
        if s.lowercased().hasSuffix("/v1") {
            s.removeLast(3)
        }
        return s
    }

    // MARK: - 3.5 Antigravity（通过官方 CLI statusline 桥接 JSON 或手动快照）

    static var defaultAntigravityStatusPath: String {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("AIBalance/antigravity_status.json").path
    }

    static var defaultAntigravityBridgeScriptPath: String {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("AIBalance/antigravity_statusline_bridge.sh").path
    }

    /// 一键安装官方 statusline 桥接脚本到 Application Support 目录
    @discardableResult
    static func installAntigravityBridgeScript() -> String {
        let scriptPath = defaultAntigravityBridgeScriptPath
        let statusPath = defaultAntigravityStatusPath
        let dir = URL(fileURLWithPath: scriptPath).deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let script = """
        #!/usr/bin/env bash
        # Antigravity CLI 官方 statusline 桥接脚本（供 AIBalance 状态栏读取实时额度）
        set -euo pipefail
        STATUS_FILE="\(statusPath)"
        mkdir -p "$(dirname "$STATUS_FILE")"
        PAYLOAD="$(cat)"
        printf '%s' "$PAYLOAD" > "${STATUS_FILE}.tmp" && mv "${STATUS_FILE}.tmp" "$STATUS_FILE"
        # 在 CLI 底部状态栏回显精简额度信息
        python3 - "$PAYLOAD" <<'PY' 2>/dev/null || true
        import json, sys
        try:
            d = json.loads(sys.argv[1])
            q = d.get("quotas") or d.get("quota") or {}
            parts = []
            if isinstance(q, dict):
                for k, v in q.items():
                    if isinstance(v, dict) and "remaining_fraction" in v:
                        name = v.get("display_name") or k
                        pct = round(float(v["remaining_fraction"]) * 100)
                        parts.append(f"{name}:{pct}%")
            if parts:
                print(" | ".join(parts[:3]))
        except Exception:
            pass
        PY
        """
        try? script.write(toFile: scriptPath, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptPath)
        return scriptPath
    }

    private func fetchAntigravity(account: ProviderAccount, rawInput: String?) async throws -> BalanceSnapshot {
        let trimmed = rawInput?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        // 1. 支持直接输入百分比数字（例如 "85%" 或 "85"）
        let strippedPercent = trimmed.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
        if !strippedPercent.isEmpty, let pct = Double(strippedPercent), pct >= 0, pct <= 100, !trimmed.contains("/") {
            let clamped = max(0, min(100, pct))
            let bucket = QuotaBucket(
                id: "manual",
                name: "Antigravity 额度",
                remainingFraction: clamped / 100.0,
                remainingAmount: nil,
                resetDate: nil
            )
            return BalanceSnapshot(
                accountId: account.id,
                fetchedAt: Date(),
                balanceAmount: nil,
                currency: .usd,
                quotaUsed: Int((100 - clamped).rounded()),
                quotaLimit: 100,
                quotaBuckets: [bucket],
                planName: "Antigravity",
                subtitle: "手动记录剩余 \(Int(clamped.rounded()))%"
            )
        }

        // 2. 优先调用官方 `agy usage --json` 实时拉取最新配额（非手动 JSON/自定义路径时）
        if !trimmed.hasPrefix("{") && (trimmed.isEmpty || !FileManager.default.fileExists(atPath: (trimmed as NSString).expandingTildeInPath)) {
            if findAgyBinaryPath() != nil {
                // 本机已安装 agy CLI：直接实时拉取，若断网失败则抛错让上层保留上次成功快照，绝不回退读过期的本地旧文件
                return try await fetchAntigravityViaCLI(account: account)
            }
        }

        // 3. 回退：获取 JSON 数据（直接粘贴 JSON 或读取 statusline 桥接文件）
        let jsonData: Data
        var fileModDate: Date?
        if trimmed.hasPrefix("{") {
            guard let d = trimmed.data(using: .utf8) else {
                throw FetchError.invalidResponse("无法编码粘贴的 Antigravity JSON")
            }
            jsonData = d
        } else {
            let candidatePath = trimmed.isEmpty
                ? Self.defaultAntigravityStatusPath
                : (trimmed as NSString).expandingTildeInPath
            let path: String
            if FileManager.default.fileExists(atPath: candidatePath) {
                path = candidatePath
            } else if FileManager.default.fileExists(atPath: Self.defaultAntigravityStatusPath) {
                // 若用户误填了命令或账号而非路径，自动回退读取默认桥接快照
                path = Self.defaultAntigravityStatusPath
            } else {
                throw FetchError.missingCredential(
                    "未检测到 Antigravity 状态快照。请在设置中点击「安装并复制 /statusline 配置命令」，在 Antigravity CLI 中执行一次即可自动同步。"
                )
            }
            fileModDate = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate]) as? Date
            jsonData = try Data(contentsOf: URL(fileURLWithPath: path))
        }

        guard let root = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            throw FetchError.invalidResponse("Antigravity 状态文件不是合法 JSON 对象")
        }

        // 兼容 quotas / quota 字典结构
        var buckets: [QuotaBucket] = []
        let rawQuotas = (root["quotas"] as? [String: Any]) ?? (root["quota"] as? [String: Any])
        if let rawQuotas {
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let isoPlain = ISO8601DateFormatter()

            for (key, val) in rawQuotas {
                guard let dict = val as? [String: Any] else { continue }
                let fraction: Double
                if let f = dict["remaining_fraction"] as? Double {
                    fraction = f
                } else if let usedPct = dict["used_percentage"] as? Double {
                    fraction = max(0, min(1, 1.0 - usedPct / 100.0))
                } else {
                    continue
                }

                let name = (dict["display_name"] as? String) ?? formatAntigravityBucketName(key)
                let amount = dict["remaining_amount"] as? Double
                let resetSecs = (dict["reset_in_seconds"] as? Double)
                    ?? (dict["reset_in_seconds"] as? Int).map(Double.init)
                var resetDate: Date?
                if let resetSecs, resetSecs > 0 {
                    if let resetTimeStr = dict["reset_time"] as? String,
                       let parsed = isoFrac.date(from: resetTimeStr) ?? isoPlain.date(from: resetTimeStr),
                       parsed.timeIntervalSince1970 > 946_684_800 { // > 2000-01-01
                        resetDate = parsed
                    } else {
                        resetDate = (fileModDate ?? Date()).addingTimeInterval(resetSecs)
                    }
                } else if resetSecs == nil,
                          let resetTimeStr = dict["reset_time"] as? String,
                          let parsed = isoFrac.date(from: resetTimeStr) ?? isoPlain.date(from: resetTimeStr),
                          parsed.timeIntervalSince1970 > 946_684_800 {
                    resetDate = parsed
                }

                buckets.append(
                    QuotaBucket(
                        id: key,
                        name: name,
                        remainingFraction: max(0, min(1, fraction)),
                        remainingAmount: amount,
                        resetDate: resetDate
                    )
                )
            }
        }

        // 按名称排序，优先展示 5h/短周期，再展示 weekly
        buckets.sort { lhs, rhs in
            let lIsShort = lhs.id.lowercased().contains("5h") || lhs.name.lowercased().contains("5")
            let rIsShort = rhs.id.lowercased().contains("5h") || rhs.name.lowercased().contains("5")
            if lIsShort != rIsShort { return lIsShort }
            return lhs.name < rhs.name
        }

        // 解析可能存在的 AI Credits 余额或会话模型信息
        var creditsBalance: Double?
        if let credits = root["credits"] as? [String: Any],
           let remaining = credits["remaining"] as? Double {
            creditsBalance = remaining
        }

        let planTier = (root["plan_tier"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let modelObj = root["model"] as? [String: Any]
        let modelName = (modelObj?["display_name"] as? String) ?? (modelObj?["id"] as? String)
        let sessionId = (root["conversation_id"] as? String) ?? (root["session_id"] as? String)
        let agentState = (root["agent_state"] as? String)?.lowercased() ?? "idle"
        let isSessionActive = agentState != "idle"

        var sessionTokens: Int?
        if let ctx = root["context_window"] as? [String: Any] {
            let inputT = (ctx["total_input_tokens"] as? Int) ?? 0
            let outputT = (ctx["total_output_tokens"] as? Int) ?? 0
            if inputT + outputT > 0 {
                sessionTokens = inputT + outputT
            }
        }

        var subtitleParts: [String] = []
        if let planTier, !planTier.isEmpty {
            subtitleParts.append(planTier)
        }
        if let modelName {
            subtitleParts.append(modelName)
        }
        if let fileModDate {
            subtitleParts.append("同步于 \(fileModDate.formatted(date: .omitted, time: .shortened))")
        }

        guard !buckets.isEmpty || creditsBalance != nil else {
            throw FetchError.invalidResponse("快照中未包含 quotas 或 credits 字段")
        }

        let minRemainingPct = buckets.map(\.remainingPercent).min()

        return BalanceSnapshot(
            accountId: account.id,
            fetchedAt: fileModDate ?? Date(),
            balanceAmount: creditsBalance,
            currency: .usd,
            quotaUsed: minRemainingPct.map { 100 - $0 },
            quotaLimit: minRemainingPct != nil ? 100 : nil,
            quotaBuckets: buckets.isEmpty ? nil : buckets,
            planName: (planTier?.isEmpty == false ? planTier : nil) ?? "Antigravity",
            resetDate: buckets.compactMap(\.resetDate).min(),
            subtitle: subtitleParts.isEmpty ? "已连接 Antigravity Statusline" : subtitleParts.joined(separator: " · "),
            sessionId: sessionId,
            activeModelName: modelName,
            sessionTokens: sessionTokens,
            isSessionActive: isSessionActive
        )
    }

    private func findAgyBinaryPath() -> String? {
        let candidates = [
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy",
            (NSHomeDirectory() as NSString).appendingPathComponent(".local/bin/agy")
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    /// 调用官方 `agy usage --json` 实时获取最新配额，并融合本地 statusline 快照中的套餐/Token 信息
    private func fetchAntigravityViaCLI(account: ProviderAccount) async throws -> BalanceSnapshot {
        guard let agyPath = findAgyBinaryPath() else {
            throw FetchError.missingCredential("未找到 agy CLI")
        }

        let outputData: Data = try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: agyPath)
                proc.arguments = ["usage", "--json"]

                // 补充常见 PATH，确保子进程正常启动
                var env = ProcessInfo.processInfo.environment
                let extraPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
                env["PATH"] = env["PATH"].map { "\($0):\(extraPath)" } ?? extraPath
                proc.environment = env

                let stdout = Pipe()
                let stderr = Pipe()
                proc.standardOutput = stdout
                proc.standardError = stderr

                do {
                    try proc.run()
                    let data = stdout.fileHandleForReading.readDataToEndOfFile()
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0, !data.isEmpty {
                        continuation.resume(returning: data)
                    } else {
                        let errStr = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                        continuation.resume(throwing: FetchError.invalidResponse("agy usage 执行失败：\(errStr)"))
                    }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }

        guard let root = try JSONSerialization.jsonObject(with: outputData) as? [String: Any],
              let command = root["command"] as? [String: Any],
              let dataObj = command["data"] as? [String: Any],
              let groups = dataObj["groups"] as? [[String: Any]] else {
            throw FetchError.invalidResponse("agy usage --json 返回格式异常")
        }

        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()

        var buckets: [QuotaBucket] = []
        for group in groups {
            guard let groupBuckets = group["buckets"] as? [[String: Any]] else { continue }
            for b in groupBuckets {
                guard let id = b["id"] as? String,
                      let fraction = b["remaining_fraction"] as? Double else { continue }

                var resetDate: Date?
                if let resetTimeStr = b["reset_time"] as? String,
                   let parsed = isoFrac.date(from: resetTimeStr) ?? isoPlain.date(from: resetTimeStr),
                   parsed.timeIntervalSince1970 > 946_684_800 {
                    resetDate = parsed
                }

                buckets.append(
                    QuotaBucket(
                        id: id,
                        name: formatAntigravityBucketName(id),
                        remainingFraction: max(0, min(1, fraction)),
                        remainingAmount: nil,
                        resetDate: resetDate
                    )
                )
            }
        }

        guard !buckets.isEmpty else {
            throw FetchError.invalidResponse("agy usage --json 未返回配额桶")
        }

        // 优先排列 Gemini 5h / weekly，再排列第三方模型
        buckets.sort { lhs, rhs in
            let order: [String: Int] = ["gemini-5h": 0, "gemini-weekly": 1, "3p-5h": 2, "3p-weekly": 3]
            let lo = order[lhs.id.lowercased()] ?? 99
            let ro = order[rhs.id.lowercased()] ?? 99
            if lo != ro { return lo < ro }
            return lhs.name < rhs.name
        }

        // 尝试从本地 statusline 快照补充套餐名、模型名与会话 Token 遥测
        var planTier: String?
        var modelName: String?
        var sessionId: String?
        var sessionTokens: Int?
        var isSessionActive = false
        if let statusData = try? Data(contentsOf: URL(fileURLWithPath: Self.defaultAntigravityStatusPath)),
           let statusRoot = try? JSONSerialization.jsonObject(with: statusData) as? [String: Any] {
            planTier = (statusRoot["plan_tier"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let mObj = statusRoot["model"] as? [String: Any] {
                modelName = (mObj["display_name"] as? String) ?? (mObj["id"] as? String)
            }
            sessionId = (statusRoot["conversation_id"] as? String) ?? (statusRoot["session_id"] as? String)
            isSessionActive = ((statusRoot["agent_state"] as? String)?.lowercased() ?? "idle") != "idle"
            if let ctx = statusRoot["context_window"] as? [String: Any] {
                let total = ((ctx["total_input_tokens"] as? Int) ?? 0) + ((ctx["total_output_tokens"] as? Int) ?? 0)
                if total > 0 { sessionTokens = total }
            }
        }

        let minRemainingPct = buckets.map(\.remainingPercent).min()
        return BalanceSnapshot(
            accountId: account.id,
            fetchedAt: Date(),
            balanceAmount: nil,
            currency: .usd,
            quotaUsed: minRemainingPct.map { 100 - $0 },
            quotaLimit: minRemainingPct != nil ? 100 : nil,
            quotaBuckets: buckets,
            planName: (planTier?.isEmpty == false ? planTier : nil) ?? "Antigravity",
            resetDate: buckets.compactMap(\.resetDate).min(),
            subtitle: "实时同步于 \(Date().formatted(date: .omitted, time: .shortened))",
            sessionId: sessionId,
            activeModelName: modelName,
            sessionTokens: sessionTokens,
            isSessionActive: isSessionActive
        )
    }

    private func formatAntigravityBucketName(_ key: String) -> String {
        switch key.lowercased() {
        case "gemini-5h": return "Gemini 5小时"
        case "gemini-weekly": return "Gemini 周配额"
        case "3p-5h": return "第三方模型 5小时"
        case "3p-weekly": return "第三方模型 周配额"
        case "claude-weekly": return "Claude 周配额"
        default:
            return key
                .replacingOccurrences(of: "-", with: " ")
                .replacingOccurrences(of: "_", with: " ")
                .capitalized
        }
    }

    private func formatCountdown(to date: Date) -> String {
        let diff = Int(date.timeIntervalSinceNow)
        if diff <= 0 { return "即将重置" }
        let days = diff / 86400
        let hours = (diff % 86400) / 3600
        let mins = (diff % 3600) / 60
        if days > 0 { return "\(days)天\(hours)小时后" }
        if hours > 0 { return "\(hours)小时\(mins)分后" }
        return "\(max(1, mins))分钟后"
    }

    // MARK: - 4. Cursor（支持自动读取本地 SQLite 登录态或手动 Session Token）

    private func fetchCursor(account: ProviderAccount, manualToken: String?) async throws -> BalanceSnapshot {
        let cookieValue: String
        let userId: String

        let cleanedManual = manualToken?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !cleanedManual.isEmpty {
            let normalized = cleanedManual
                .replacingOccurrences(of: "WorkosCursorSessionToken=", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let extracted = extractCursorUserId(fromSessionToken: normalized) {
                userId = account.extraUserId.isEmpty ? extracted : account.extraUserId
                cookieValue = normalized
            } else if !account.extraUserId.isEmpty {
                userId = account.extraUserId
                cookieValue = "\(userId)%3A%3A\(normalized)"
            } else {
                throw FetchError.missingCredential("请粘贴完整的 WorkosCursorSessionToken，或填写 User ID")
            }
        } else if account.useLocalCursorAuth {
            let local = try readLocalCursorCredentials()
            userId = account.extraUserId.isEmpty ? local.userId : account.extraUserId
            cookieValue = "\(userId)%3A%3A\(local.accessToken)"
        } else {
            throw FetchError.missingCredential("请开启「自动读取本地 Cursor」或手动填写 Session Token")
        }

        var components = URLComponents(string: "https://www.cursor.com/api/usage")
        components?.queryItems = [URLQueryItem(name: "user", value: userId)]
        guard let url = components?.url else { throw FetchError.invalidURL }

        var request = URLRequest(url: url)
        request.setValue("WorkosCursorSessionToken=\(cookieValue)", forHTTPHeaderField: "Cookie")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data = try await perform(request)

        struct CursorUsageResp: Decodable {
            struct ModelUsage: Decodable {
                let numRequests: Int?
                let maxRequestUsage: Int?
            }
            let gpt4: ModelUsage?
            let startOfMonth: String?

            enum CodingKeys: String, CodingKey {
                case gpt4 = "gpt-4"
                case startOfMonth
            }
        }

        let decoded = try JSONDecoder().decode(CursorUsageResp.self, from: data)
        let used = decoded.gpt4?.numRequests ?? 0
        let limit = decoded.gpt4?.maxRequestUsage ?? 500

        var resetDate: Date?
        if let startStr = decoded.startOfMonth {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let parsed = iso.date(from: startStr) ?? ISO8601DateFormatter().date(from: startStr)
            if let start = parsed {
                resetDate = Calendar.current.date(byAdding: .month, value: 1, to: start)
            }
        }

        var subtitle = "高速请求已用 \(used) / \(limit) 次"
        if let resetDate {
            let df = DateFormatter()
            df.dateFormat = "MM-dd"
            subtitle += " · \(df.string(from: resetDate)) 重置"
        }

        return BalanceSnapshot(
            accountId: account.id,
            fetchedAt: Date(),
            balanceAmount: nil,
            currency: .usd,
            quotaUsed: used,
            quotaLimit: limit,
            planName: "Cursor Pro",
            resetDate: resetDate,
            subtitle: subtitle
        )
    }

    private func extractCursorUserId(fromSessionToken token: String) -> String? {
        if let range = token.range(of: "%3A%3A") {
            return String(token[..<range.lowerBound])
        }
        if let range = token.range(of: "::") {
            return String(token[..<range.lowerBound])
        }
        return nil
    }

    /// 读取本机 Cursor 客户端的 state.vscdb 获取 accessToken 并解析 JWT sub 中的 userId
    private func readLocalCursorCredentials() throws -> (userId: String, accessToken: String) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let dbURL = home.appendingPathComponent("Library/Application Support/Cursor/User/globalStorage/state.vscdb")

        guard FileManager.default.fileExists(atPath: dbURL.path) else {
            throw FetchError.localCursorAuthNotFound("未在本机找到 Cursor 登录数据，请确认已安装并登录 Cursor，或改为手动填写 Session Token。")
        }

        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            throw FetchError.localCursorAuthNotFound("无法打开 Cursor 本地状态库，请检查文件访问权限。")
        }
        defer { sqlite3_close(db) }

        let sql = "SELECT value FROM ItemTable WHERE key = 'cursorAuth/accessToken' LIMIT 1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw FetchError.localCursorAuthNotFound("读取 Cursor 本地认证表失败。")
        }
        defer { sqlite3_finalize(stmt) }

        guard sqlite3_step(stmt) == SQLITE_ROW, let cStr = sqlite3_column_text(stmt, 0) else {
            throw FetchError.localCursorAuthNotFound("本地 Cursor 尚未登录，请先登录 Cursor 客户端。")
        }

        let accessToken = String(cString: cStr).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let userId = parseCursorUserIdFromJWT(accessToken) else {
            throw FetchError.localCursorAuthNotFound("无法从本地 Cursor Token 解析 User ID，请在设置中手动填写。")
        }
        return (userId, accessToken)
    }

    private func parseCursorUserIdFromJWT(_ jwt: String) -> String? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var base64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: base64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sub = json["sub"] as? String else {
            return nil
        }
        if let pipeIdx = sub.lastIndex(of: "|") {
            return String(sub[sub.index(after: pipeIdx)...])
        }
        return sub
    }

    // MARK: - 5. Claude Pro

    private func fetchClaudePro(account: ProviderAccount, sessionKey: String?) async throws -> BalanceSnapshot {
        let raw = try requireSecret(sessionKey, message: "请先填写 claude.ai 的 sessionKey Cookie")
        let cleanKey = raw.replacingOccurrences(of: "sessionKey=", with: "").trimmingCharacters(in: .whitespacesAndNewlines)

        guard let url = URL(string: "https://claude.ai/api/organizations") else {
            throw FetchError.invalidURL
        }

        var request = URLRequest(url: url)
        request.setValue("sessionKey=\(cleanKey)", forHTTPHeaderField: "Cookie")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        do {
            data = try await perform(request)
        } catch FetchError.httpError(403, _) {
            throw FetchError.httpError(403, "请求被 Cloudflare 拦截或 sessionKey 已过期，请在浏览器刷新后重新复制")
        }

        struct ClaudeOrg: Decodable {
            let uuid: String
            let name: String?
            let capabilities: [String]?
            let rate_limit_tier: String?
        }

        let orgs = try JSONDecoder().decode([ClaudeOrg].self, from: data)
        guard let org = orgs.first(where: { ($0.capabilities ?? []).contains("chat") }) ?? orgs.first else {
            throw FetchError.invalidResponse("未找到 Claude 组织信息")
        }

        let caps = Set(org.capabilities ?? [])
        let planName: String
        if caps.contains("claude_max") || (org.rate_limit_tier ?? "").contains("max") {
            planName = "Claude Max"
        } else if caps.contains("claude_pro") || (org.rate_limit_tier ?? "").contains("pro") {
            planName = "Claude Pro"
        } else if caps.contains("team") {
            planName = "Claude Team"
        } else {
            planName = "Claude Free"
        }

        // 尝试读取组织用量接口（若可用则显示百分比）
        var quotaUsed: Int?
        var quotaLimit: Int?
        var subtitle = "订阅状态正常"
        if let tier = org.rate_limit_tier, !tier.isEmpty {
            subtitle = "套餐等级：\(tier)"
        }

        if let usageURL = URL(string: "https://claude.ai/api/organizations/\(org.uuid)/usage") {
            var usageReq = URLRequest(url: usageURL)
            usageReq.setValue("sessionKey=\(cleanKey)", forHTTPHeaderField: "Cookie")
            usageReq.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
            usageReq.setValue("application/json", forHTTPHeaderField: "Accept")
            if let usageData = try? await perform(usageReq),
               let obj = try? JSONSerialization.jsonObject(with: usageData) as? [String: Any],
               let fiveHour = obj["five_hour"] as? [String: Any],
               let utilization = fiveHour["utilization"] as? Double {
                let usedPct = Int(utilization.rounded())
                quotaUsed = min(100, max(0, usedPct))
                quotaLimit = 100
                subtitle = "5 小时窗口已用 \(usedPct)%"
            }
        }

        return BalanceSnapshot(
            accountId: account.id,
            fetchedAt: Date(),
            balanceAmount: nil,
            currency: .usd,
            quotaUsed: quotaUsed,
            quotaLimit: quotaLimit,
            planName: planName,
            subtitle: subtitle
        )
    }

    // MARK: - 6. ChatGPT Plus

    private func fetchChatGPTPlus(account: ProviderAccount, rawToken: String?) async throws -> BalanceSnapshot {
        let raw = try requireSecret(rawToken, message: "请先填写 ChatGPT Access Token")
        let accessToken = extractChatGPTAccessToken(from: raw)

        guard let url = URL(string: "https://chatgpt.com/backend-api/accounts/check/v4-2023-04-27") else {
            throw FetchError.invalidURL
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data = try await perform(request)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accountsMap = json["accounts"] as? [String: Any] else {
            throw FetchError.invalidResponse("未返回 ChatGPT 账户数据结构")
        }

        let targetObj = (accountsMap["default"] as? [String: Any])
            ?? (accountsMap.values.first as? [String: Any])

        let entitlement = targetObj?["entitlement"] as? [String: Any]
        let rawPlan = (entitlement?["subscription_plan"] as? String) ?? "free"
        let hasActive = (entitlement?["has_active_subscription"] as? Bool) ?? false
        let expiresAtStr = entitlement?["expires_at"] as? String

        let planName: String
        switch rawPlan.lowercased() {
        case let p where p.contains("pro"): planName = "ChatGPT Pro"
        case let p where p.contains("plus"): planName = "ChatGPT Plus"
        case let p where p.contains("team"): planName = "ChatGPT Team"
        default: planName = hasActive ? rawPlan : "ChatGPT Free"
        }

        var resetDate: Date?
        var subtitle = hasActive ? "订阅有效" : "当前未开通付费订阅"
        if let expiresAtStr {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            resetDate = iso.date(from: expiresAtStr) ?? ISO8601DateFormatter().date(from: expiresAtStr)
            if let resetDate {
                let df = DateFormatter()
                df.dateFormat = "yyyy-MM-dd"
                subtitle = hasActive ? "续费 / 到期日：\(df.string(from: resetDate))" : "已于 \(df.string(from: resetDate)) 到期"
            }
        }

        return BalanceSnapshot(
            accountId: account.id,
            fetchedAt: Date(),
            balanceAmount: nil,
            currency: .usd,
            planName: planName,
            resetDate: resetDate,
            subtitle: subtitle
        )
    }

    /// 如果用户直接粘贴了 /api/auth/session 的完整 JSON，自动提取 accessToken
    private func extractChatGPTAccessToken(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{"),
           let data = trimmed.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let token = json["accessToken"] as? String {
            return token
        }
        return trimmed.replacingOccurrences(of: "Bearer ", with: "")
    }

    // MARK: - HTTP Helper

    private func requireSecret(_ secret: String?, message: String) throws -> String {
        guard let secret, !secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw FetchError.missingCredential(message)
        }
        return secret.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw FetchError.invalidResponse("非 HTTP 响应")
        }
        guard (200...299).contains(http.statusCode) else {
            let snippet = String(data: data.prefix(160), encoding: .utf8)?
                .replacingOccurrences(of: "\n", with: " ") ?? ""
            throw FetchError.httpError(http.statusCode, snippet.isEmpty ? "请检查密钥或网络" : snippet)
        }
        return data
    }
}
