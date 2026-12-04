import Foundation
import ServiceManagement

/// 基于 SMAppService 的 macOS 开机自启动服务
@MainActor
final class LaunchAtLoginService {
    static let shared = LaunchAtLoginService()
    private init() {}

    var isEnabled: Bool {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    /// 切换开机自启动状态，返回失败时的友好提示信息
    func setEnabled(_ enabled: Bool) -> String? {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            return "请通过编译后的 AIBalance.app 运行以启用开机自启动。"
        }
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
            return nil
        } catch {
            return "开机自启动设置失败：\(error.localizedDescription)"
        }
    }
}
