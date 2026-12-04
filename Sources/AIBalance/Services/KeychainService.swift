import Foundation
import CryptoKit
import IOKit

/// 基于 CryptoKit (AES-256-GCM) 与本机硬件 UUID 绑定的凭证加密存储服务
/// 避免 Ad-Hoc 本地签名在重新编译后反复触发 macOS 传统钥匙串密码授权弹窗
final class KeychainService: @unchecked Sendable {
    static let shared = KeychainService()

    private let lock = NSLock()
    private let storeURL: URL
    private let symmetricKey: SymmetricKey
    private var cache: [String: String]

    private init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("AIBalance", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        self.storeURL = dir.appendingPathComponent("credentials.enc")
        self.symmetricKey = Self.deriveDeviceKey()
        self.cache = [:]
        self.cache = loadEncryptedMap()
    }

    /// 保存或更新某个账号的敏感凭证（API Key / Session Token）
    @discardableResult
    func save(secret: String, for accountId: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        let key = accountId.uuidString
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            cache.removeValue(forKey: key)
        } else {
            cache[key] = trimmed
        }
        return persistEncryptedMap(cache)
    }

    /// 读取某个账号的凭证
    func load(for accountId: UUID) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return cache[accountId.uuidString]
    }

    /// 删除某个账号的凭证
    @discardableResult
    func delete(for accountId: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        cache.removeValue(forKey: accountId.uuidString)
        return persistEncryptedMap(cache)
    }

    // MARK: - AES-256-GCM 加解密与本机密钥派生

    private func loadEncryptedMap() -> [String: String] {
        guard let combined = try? Data(contentsOf: storeURL),
              let sealedBox = try? AES.GCM.SealedBox(combined: combined),
              let decrypted = try? AES.GCM.open(sealedBox, using: symmetricKey),
              let map = try? JSONDecoder().decode([String: String].self, from: decrypted) else {
            return [:]
        }
        return map
    }

    private func persistEncryptedMap(_ map: [String: String]) -> Bool {
        guard let plaintext = try? JSONEncoder().encode(map),
              let sealedBox = try? AES.GCM.seal(plaintext, using: symmetricKey),
              let combined = sealedBox.combined else {
            return false
        }
        do {
            try combined.write(to: storeURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storeURL.path)
            return true
        } catch {
            return false
        }
    }

    /// 使用本机 IOPlatformUUID + 应用专属 Salt 派生 256-bit 对称密钥
    private static func deriveDeviceKey() -> SymmetricKey {
        let uuid = hardwareUUID() ?? NSUserName()
        let seed = "com.aibalance.macos.v2::\(uuid)::\(NSUserName())"
        let hash = SHA256.hash(data: Data(seed.utf8))
        return SymmetricKey(data: hash)
    }

    private static func hardwareUUID() -> String? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let prop = IORegistryEntryCreateCFProperty(
            service,
            "IOPlatformUUID" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() as? String else {
            return nil
        }
        return prop
    }
}
