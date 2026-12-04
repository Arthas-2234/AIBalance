import Foundation
import UserNotifications

/// macOS 系统低余额通知服务（包含防重复提醒冷却机制）
@MainActor
final class NotificationService {
    static let shared = NotificationService()

    /// 记录每个账号上次触发预警的时间，避免短时间内重复弹窗（默认冷却 6 小时）
    private var lastNotifiedAt: [UUID: Date] = [:]
    private let cooldownSeconds: TimeInterval = 6 * 3600

    private init() {}

    /// 仅当作为标准 .app Bundle 运行时才访问 UNUserNotificationCenter，避免 CLI 调试时崩溃
    private var isAppBundleAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    func requestAuthorizationIfNeeded() {
        guard isAppBundleAvailable else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// 检查快照是否低于账号设定阈值，若是则发送系统通知
    func evaluateAndNotify(account: ProviderAccount, snapshot: BalanceSnapshot, enabled: Bool) {
        guard enabled, !snapshot.isDemo, let threshold = account.lowBalanceThreshold, threshold > 0 else {
            return
        }

        // 检查冷却期
        if let last = lastNotifiedAt[account.id], Date().timeIntervalSince(last) < cooldownSeconds {
            return
        }

        var alertBody: String?

        if let balance = snapshot.balanceAmount, balance <= threshold {
            alertBody = String(
                format: "%@ 当前余额仅剩 %@%.2f，已低于预警阈值 %@%.2f。",
                account.displayTitle,
                snapshot.currency.symbol,
                balance,
                snapshot.currency.symbol,
                threshold
            )
        } else if let ratio = snapshot.remainingRatio {
            let remainingPercent = ratio * 100.0
            if remainingPercent <= threshold {
                alertBody = String(
                    format: "%@ 订阅剩余额度仅剩 %.0f%%（%@），已低于预警阈值 %.0f%%。",
                    account.displayTitle,
                    remainingPercent,
                    snapshot.compactText(),
                    threshold
                )
            }
        }

        guard let body = alertBody else { return }
        lastNotifiedAt[account.id] = Date()
        sendNotification(title: "AI 余额预警", body: body, identifier: "low-balance-\(account.id.uuidString)")
    }

    func sendNotification(title: String, body: String, identifier: String) {
        guard isAppBundleAvailable else { return }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
