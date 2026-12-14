import SwiftUI
import AppKit

/// 独立设置窗口：账号管理（支持拖拽排序 + 测试连接）与通用/状态栏/外观偏好设置
struct SettingsView: View {
    @Bindable var manager: BalanceManager

    private var preferredScheme: ColorScheme? {
        switch manager.settings.appearanceMode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var body: some View {
        TabView {
            AccountsSettingsTab(manager: manager)
                .tabItem {
                    Label("平台账号", systemImage: "key.fill")
                }

            GeneralSettingsTab(manager: manager)
                .tabItem {
                    Label("通用与外观", systemImage: "slider.horizontal.3")
                }
        }
        .frame(width: 660, height: 500)
        .preferredColorScheme(preferredScheme)
    }
}

// MARK: - Tab 1: 平台账号配置（支持拖拽排序）

private struct AccountsSettingsTab: View {
    @Bindable var manager: BalanceManager
    @State private var showingEditor = false
    @State private var editingAccount: ProviderAccount?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("已配置的 AI 平台（上下拖拽可调整卡片顺序）")
                        .font(.headline)
                    Text("所有 API Key 与访问令牌均通过 CryptoKit AES-256-GCM 绑定本机硬件加密存储（0600 权限），零明文落盘。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    editingAccount = nil
                    showingEditor = true
                } label: {
                    Label("添加平台", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }

            if manager.accounts.isEmpty || manager.isDemoMode {
                ContentUnavailableView(
                    "暂无真实平台账号",
                    systemImage: "key.horizontal",
                    description: Text("点击右上角「添加平台」配置 Antigravity、DeepSeek、硅基流动、Moonshot Kimi、OpenRouter、OneAPI/NewAPI、Cursor、Claude Pro 或 ChatGPT Plus。")
                )
            } else {
                List {
                    ForEach(manager.accounts) { account in
                        HStack(spacing: 10) {
                            Image(systemName: "line.3.horizontal")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .help("按住上下拖拽排序")

                            ZStack {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color(hex: account.provider.accentHex).opacity(0.15))
                                    .frame(width: 28, height: 28)
                                Image(systemName: account.provider.symbolName)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color(hex: account.provider.accentHex))
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(account.displayTitle)
                                        .font(.system(size: 13, weight: .semibold))
                                    if let snap = manager.states[account.id]?.snapshot {
                                        Text(snap.compactText())
                                            .font(.system(size: 11, weight: .medium, design: .rounded))
                                            .monospacedDigit()
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(Capsule().fill(Color.primary.opacity(0.07)))
                                    }
                                }

                                HStack(spacing: 6) {
                                    Text(account.provider.displayName)
                                    Text("·")
                                    Text(account.provider.category.rawValue)
                                    if let base = account.customBaseURL, !base.isEmpty {
                                        Text("·")
                                        Text(base)
                                            .lineLimit(1)
                                    }
                                    if let threshold = account.lowBalanceThreshold {
                                        Text("·")
                                        Text(
                                            account.provider.category == .apiBalance
                                                ? String(format: "预警 <%@%.0f", account.effectiveCurrency.symbol, threshold)
                                                : String(format: "预警 <%.0f%%", threshold)
                                        )
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Toggle("", isOn: Binding(
                                get: { account.isEnabled },
                                set: { enabled in
                                    var updated = account
                                    updated.isEnabled = enabled
                                    manager.updateAccount(updated, newSecret: nil)
                                }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)

                            Button("编辑") {
                                editingAccount = account
                                showingEditor = true
                            }
                            .controlSize(.small)

                            Button(role: .destructive) {
                                manager.deleteAccount(account)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 4)
                    }
                    .onMove { from, to in
                        manager.moveAccounts(fromOffsets: from, toOffset: to)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(18)
        .sheet(isPresented: $showingEditor) {
            AccountEditorSheet(
                existingAccount: editingAccount,
                existingSecret: editingAccount.map { manager.loadSecret(for: $0.id) } ?? "",
                onSave: { account, secret in
                    if editingAccount != nil {
                        manager.updateAccount(account, newSecret: secret)
                    } else {
                        manager.addAccount(account, secret: secret)
                    }
                    showingEditor = false
                },
                onCancel: {
                    showingEditor = false
                }
            )
        }
    }
}

// MARK: - 账号新增/编辑弹窗（含测试连接验证）

private struct AccountEditorSheet: View {
    let existingAccount: ProviderAccount?
    let onSave: (ProviderAccount, String) -> Void
    let onCancel: () -> Void

    @State private var provider: ProviderType
    @State private var alias: String
    @State private var secret: String
    @State private var showSecret: Bool
    @State private var thresholdText: String
    @State private var useLocalCursorAuth: Bool
    @State private var extraUserId: String
    @State private var customBaseURL: String
    @State private var preferredCurrency: CurrencyCode
    @State private var bridgeCopiedHint: String?

    @State private var isTesting = false
    @State private var testResultMessage: String?
    @State private var testSucceeded = false

    init(
        existingAccount: ProviderAccount?,
        existingSecret: String,
        onSave: @escaping (ProviderAccount, String) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.existingAccount = existingAccount
        self.onSave = onSave
        self.onCancel = onCancel
        let initProvider = existingAccount?.provider ?? .deepseek
        _provider = State(initialValue: initProvider)
        _alias = State(initialValue: existingAccount?.alias ?? "")
        _secret = State(initialValue: existingSecret)
        _showSecret = State(initialValue: initProvider == .antigravity)
        _thresholdText = State(initialValue: existingAccount?.lowBalanceThreshold.map { String(format: "%.0f", $0) } ?? "")
        _useLocalCursorAuth = State(initialValue: existingAccount?.useLocalCursorAuth ?? true)
        _extraUserId = State(initialValue: existingAccount?.extraUserId ?? "")
        _customBaseURL = State(initialValue: existingAccount?.customBaseURL ?? "")
        _preferredCurrency = State(initialValue: existingAccount?.preferredCurrency ?? initProvider.defaultCurrency)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(existingAccount == nil ? "添加 AI 平台账号" : "编辑平台账号")
                .font(.title3.bold())

            Form {
                Picker("平台类型", selection: $provider) {
                    Section("API 按量余额") {
                        ForEach(ProviderType.allCases.filter { $0.category == .apiBalance }) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                    Section("订阅制用量额度") {
                        ForEach(ProviderType.allCases.filter { $0.category == .subscription }) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                }
                .disabled(existingAccount != nil)
                .onChange(of: provider) { _, newValue in
                    showSecret = (newValue == .antigravity)
                    preferredCurrency = newValue.defaultCurrency
                    testResultMessage = nil
                }

                TextField("备注名称（可选）", text: $alias, prompt: Text(provider.displayName))

                if provider.supportsCustomBaseURL {
                    TextField(
                        provider == .newapi ? "中转站 Base URL（必填）" : "自定义 Base URL（可选）",
                        text: $customBaseURL,
                        prompt: Text(provider.baseURLPlaceholder)
                    )
                }

                if provider == .newapi {
                    Picker("计价显示币种", selection: $preferredCurrency) {
                        Text("美元 ($ USD)").tag(CurrencyCode.usd)
                        Text("人民币 (¥ CNY)").tag(CurrencyCode.cny)
                    }
                    TextField("User ID（可选，使用系统令牌查 /api/user/self 时填写）", text: $extraUserId, prompt: Text("例如 1234"))
                }

                if provider == .antigravity {
                    let agyInstalled = FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/agy")
                        || FileManager.default.isExecutableFile(atPath: "/usr/local/bin/agy")
                    let statusExists = FileManager.default.fileExists(atPath: ProviderFetcher.defaultAntigravityStatusPath)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill((agyInstalled || statusExists) ? Color.green : Color.orange)
                                .frame(width: 7, height: 7)
                            Text(
                                agyInstalled
                                    ? "已检测到本机 agy CLI（留空即可实时拉取最新配额）"
                                    : (statusExists ? "已检测到 Antigravity 快照文件" : "未检测到 agy CLI，请先安装登录或在下方填如 85%")
                            )
                            .font(.caption)
                            .foregroundStyle((agyInstalled || statusExists) ? .green : .orange)
                        }

                        Button {
                            let scriptPath = ProviderFetcher.installAntigravityBridgeScript()
                            let cmd = "/statusline \"\(scriptPath)\""
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(cmd, forType: .string)
                            bridgeCopiedHint = "已安装脚本并复制命令：\(cmd)"
                        } label: {
                            Label("一键安装桥接脚本并复制 /statusline 命令", systemImage: "doc.on.doc")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        if let hint = bridgeCopiedHint {
                            Text(hint)
                                .font(.caption2)
                                .foregroundStyle(.green)
                                .textSelection(.enabled)
                        }
                    }
                }

                if provider == .cursor {
                    Toggle("自动读取本机 Cursor 登录态（推荐）", isOn: $useLocalCursorAuth)
                    TextField("User ID（可选，自动解析失败时填写）", text: $extraUserId, prompt: Text("user_01XXXXXXXX"))
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(provider.credentialLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(showSecret ? "隐藏" : "显示") {
                            showSecret.toggle()
                        }
                        .font(.caption)
                        .buttonStyle(.plain)
                        .foregroundStyle(.blue)
                    }

                    if showSecret {
                        TextField("", text: $secret, prompt: Text(provider.credentialPlaceholder))
                            .textFieldStyle(.roundedBorder)
                    } else {
                        SecureField("", text: $secret, prompt: Text(provider.credentialPlaceholder))
                            .textFieldStyle(.roundedBorder)
                    }

                    Text(provider.credentialHelpText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                TextField(
                    provider.category == .apiBalance
                        ? "低余额预警阈值（\(preferredCurrency.symbol)，留空不提醒）"
                        : "低额度预警阈值（剩余百分比 %，如 20）",
                    text: $thresholdText,
                    prompt: Text("例如 20")
                )
            }
            .formStyle(.grouped)

            if let msg = testResultMessage {
                HStack(spacing: 6) {
                    Image(systemName: testSucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(testSucceeded ? .green : .orange)
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(testSucceeded ? .green : .orange)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
                .padding(.horizontal, 4)
            }

            HStack {
                Button {
                    runConnectionTest()
                } label: {
                    HStack(spacing: 5) {
                        if isTesting {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "bolt.horizontal.circle")
                        }
                        Text(isTesting ? "正在测试..." : "测试连接")
                    }
                }
                .disabled(isTesting)

                Spacer()

                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)

                Button("保存并刷新") {
                    onSave(buildDraftAccount(), secret)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 510)
    }

    private func buildDraftAccount() -> ProviderAccount {
        var account = existingAccount ?? ProviderAccount(provider: provider, alias: alias)
        account.alias = alias
        account.lowBalanceThreshold = Double(thresholdText.trimmingCharacters(in: .whitespaces))
        account.useLocalCursorAuth = useLocalCursorAuth
        account.extraUserId = extraUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBase = customBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        account.customBaseURL = trimmedBase.isEmpty ? nil : trimmedBase
        account.preferredCurrency = provider == .newapi ? preferredCurrency : nil
        return account
    }

    private func runConnectionTest() {
        isTesting = true
        testResultMessage = nil
        let draft = buildDraftAccount()
        let draftSecret = secret

        Task {
            do {
                let snap = try await ProviderFetcher.shared.fetch(account: draft, secret: draftSecret)
                await MainActor.run {
                    isTesting = false
                    testSucceeded = true
                    let detail = snap.subtitle.map { "（\($0)）" } ?? ""
                    testResultMessage = "连接成功：\(snap.compactText())\(detail)"
                }
            } catch {
                await MainActor.run {
                    isTesting = false
                    testSucceeded = false
                    testResultMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Tab 2: 通用、外观与状态栏设置

private struct GeneralSettingsTab: View {
    @Bindable var manager: BalanceManager

    var body: some View {
        Form {
            Section("界面外观皮肤") {
                Picker("面板主题风格", selection: Binding(
                    get: { manager.settings.appearanceMode },
                    set: {
                        manager.settings.appearanceMode = $0
                        manager.saveSettings()
                    }
                )) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Label(mode.rawValue, systemImage: mode.symbolName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("顶部状态栏显示") {
                Picker("显示模式", selection: Binding(
                    get: { manager.settings.displayMode },
                    set: {
                        manager.settings.displayMode = $0
                        manager.saveSettings()
                    }
                )) {
                    ForEach(StatusBarDisplayMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }

                if manager.settings.displayMode == .pinnedAccount {
                    Picker("固定显示平台", selection: Binding(
                        get: { manager.settings.pinnedAccountId },
                        set: {
                            manager.settings.pinnedAccountId = $0
                            manager.saveSettings()
                        }
                    )) {
                        Text("自动选择第一个平台").tag(UUID?.none)
                        ForEach(manager.accounts) { account in
                            Text(account.displayTitle).tag(Optional(account.id))
                        }
                    }
                }

                Picker("汇总折算币种", selection: Binding(
                    get: { manager.settings.summaryCurrency },
                    set: {
                        manager.settings.summaryCurrency = $0
                        manager.saveSettings()
                    }
                )) {
                    Text("人民币 (¥ CNY)").tag(CurrencyCode.cny)
                    Text("美元 ($ USD)").tag(CurrencyCode.usd)
                }

                HStack {
                    Text("美元兑人民币参考汇率")
                    Spacer()
                    TextField("", value: Binding(
                        get: { manager.settings.usdToCnyRate },
                        set: {
                            manager.settings.usdToCnyRate = max(0.1, $0)
                            manager.saveSettings()
                        }
                    ), format: .number.precision(.fractionLength(2)))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
                }
            }

            Section("刷新与通知") {
                Picker("自动刷新频率", selection: Binding(
                    get: { manager.settings.refreshIntervalMinutes },
                    set: {
                        manager.settings.refreshIntervalMinutes = $0
                        manager.saveSettings()
                    }
                )) {
                    Text("每 1 分钟").tag(1)
                    Text("每 5 分钟").tag(5)
                    Text("每 15 分钟").tag(15)
                    Text("每 30 分钟").tag(30)
                    Text("每 60 分钟").tag(60)
                }

                Toggle("开启低余额 / 低额度系统通知提醒", isOn: Binding(
                    get: { manager.settings.enableLowBalanceNotifications },
                    set: {
                        manager.settings.enableLowBalanceNotifications = $0
                        manager.saveSettings()
                    }
                ))
            }

            Section("系统集成") {
                Toggle("登录 macOS 时自动启动", isOn: Binding(
                    get: { manager.settings.launchAtLogin },
                    set: { manager.toggleLaunchAtLogin($0) }
                ))

                if let err = manager.launchAtLoginError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }
}
