import SwiftUI
import AppKit

/// 独立设置窗口：账号管理（Keychain 存储）与通用/状态栏偏好设置
struct SettingsView: View {
    @Bindable var manager: BalanceManager

    var body: some View {
        TabView {
            AccountsSettingsTab(manager: manager)
                .tabItem {
                    Label("平台账号", systemImage: "key.fill")
                }

            GeneralSettingsTab(manager: manager)
                .tabItem {
                    Label("通用与状态栏", systemImage: "menubar.rectangle")
                }
        }
        .frame(width: 640, height: 470)
    }
}

// MARK: - Tab 1: 平台账号配置

private struct AccountsSettingsTab: View {
    @Bindable var manager: BalanceManager
    @State private var showingEditor = false
    @State private var editingAccount: ProviderAccount?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已配置的 AI 平台")
                        .font(.headline)
                    Text("所有 API Key 与 Session Token 均通过 macOS 钥匙串（Keychain）加密保存，不会明文写入硬盘。")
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
                    description: Text("点击右上角「添加平台」配置 DeepSeek、硅基流动、OpenRouter、Cursor、Claude Pro 或 ChatGPT Plus。")
                )
            } else {
                List {
                    ForEach(manager.accounts) { account in
                        HStack(spacing: 12) {
                            Image(systemName: account.provider.symbolName)
                                .foregroundStyle(Color(hex: account.provider.accentHex))
                                .frame(width: 24)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(account.displayTitle)
                                    .font(.system(size: 13, weight: .semibold))
                                HStack(spacing: 6) {
                                    Text(account.provider.displayName)
                                    Text("·")
                                    Text(account.provider.category.rawValue)
                                    if let threshold = account.lowBalanceThreshold {
                                        Text("·")
                                        Text(
                                            account.provider.category == .apiBalance
                                                ? String(format: "预警 <%@%.0f", account.provider.defaultCurrency.symbol, threshold)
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

// MARK: - 账号新增/编辑弹窗

private struct AccountEditorSheet: View {
    let existingAccount: ProviderAccount?
    let onSave: (ProviderAccount, String) -> Void
    let onCancel: () -> Void

    @State private var provider: ProviderType
    @State private var alias: String
    @State private var secret: String
    @State private var showSecret: Bool = false
    @State private var thresholdText: String
    @State private var useLocalCursorAuth: Bool
    @State private var extraUserId: String
    @State private var bridgeCopiedHint: String?

    init(
        existingAccount: ProviderAccount?,
        existingSecret: String,
        onSave: @escaping (ProviderAccount, String) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.existingAccount = existingAccount
        self.onSave = onSave
        self.onCancel = onCancel
        _provider = State(initialValue: existingAccount?.provider ?? .deepseek)
        _alias = State(initialValue: existingAccount?.alias ?? "")
        _secret = State(initialValue: existingSecret)
        _showSecret = State(initialValue: (existingAccount?.provider ?? .deepseek) == .antigravity)
        _thresholdText = State(initialValue: existingAccount?.lowBalanceThreshold.map { String(format: "%.0f", $0) } ?? "")
        _useLocalCursorAuth = State(initialValue: existingAccount?.useLocalCursorAuth ?? true)
        _extraUserId = State(initialValue: existingAccount?.extraUserId ?? "")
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
                    if newValue == .antigravity {
                        showSecret = true
                    }
                }

                TextField("备注名称（可选）", text: $alias, prompt: Text(provider.displayName))

                if provider == .antigravity {
                    let statusExists = FileManager.default.fileExists(atPath: ProviderFetcher.defaultAntigravityStatusPath)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(statusExists ? Color.green : Color.orange)
                                .frame(width: 7, height: 7)
                            Text(statusExists ? "已检测到 Antigravity 快照文件" : "尚未检测到快照文件（需配置 agy CLI，或在下方直接填如 85%）")
                                .font(.caption)
                                .foregroundStyle(statusExists ? .green : .orange)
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
                        ? "低余额预警阈值（\(provider.defaultCurrency.symbol)，留空不提醒）"
                        : "低额度预警阈值（剩余百分比 %，如 20）",
                    text: $thresholdText,
                    prompt: Text(provider.category == .apiBalance ? "例如 20" : "例如 20")
                )
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("保存并刷新") {
                    var account = existingAccount ?? ProviderAccount(provider: provider, alias: alias)
                    account.alias = alias
                    account.lowBalanceThreshold = Double(thresholdText.trimmingCharacters(in: .whitespaces))
                    account.useLocalCursorAuth = useLocalCursorAuth
                    account.extraUserId = extraUserId.trimmingCharacters(in: .whitespacesAndNewlines)
                    onSave(account, secret)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}

// MARK: - Tab 2: 通用与状态栏设置

private struct GeneralSettingsTab: View {
    @Bindable var manager: BalanceManager

    var body: some View {
        Form {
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
