import SwiftUI
import AppKit

/// 使用 SwiftUI ImageRenderer 导出 2x Retina 演示截图（供 README 展示，使用演示数据，不含任何真实密钥）
@MainActor
enum ScreenshotExporter {
    static func exportAll(to directoryPath: String) {
        let dirURL = URL(fileURLWithPath: directoryPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        let manager = BalanceManager()
        manager.loadDemoData()
        // 隐藏顶部的“当前为示例预览数据”提示条，让 README 预览图干净无遮挡
        manager.isDemoMode = false
        // 仅保留最核心的 3 个演示卡片让截图高度精致紧凑
        manager.accounts = Array(manager.accounts.prefix(3))
        if let first = manager.accounts.first {
            manager.settings.displayMode = .pinnedAccount
            manager.settings.pinnedAccountId = first.id
        }

        // 1. 白天皮肤预览图
        let lightView = PopoverView(manager: manager)
            .environment(\.colorScheme, .light)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.08), lineWidth: 1)
            )
            .padding(16)
            .background(Color(hex: "#E6ECF5"))
        renderPNG(view: lightView, to: dirURL.appendingPathComponent("preview-light.png"))

        // 2. 夜间皮肤预览图
        let darkView = PopoverView(manager: manager)
            .environment(\.colorScheme, .dark)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
            .padding(16)
            .background(Color(hex: "#0A101D"))
        renderPNG(view: darkView, to: dirURL.appendingPathComponent("preview-dark.png"))

        // 3. 顶部状态栏双行展示图（模拟浅色/深色 macOS 菜单栏）
        let menuBarShowcase = HStack(spacing: 24) {
            menuBarPill(manager: manager, isDark: false)
            menuBarPill(manager: manager, isDark: true)
        }
        .padding(18)
        .background(Color(hex: "#EEF2F7"))
        renderPNG(view: menuBarShowcase, to: dirURL.appendingPathComponent("menubar-preview.png"))
    }

    private static func menuBarPill(manager: BalanceManager, isDark: Bool) -> some View {
        HStack(spacing: 12) {
            MenuBarLabelView(manager: manager)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.08))
                )
            Image(systemName: "wifi")
                .font(.system(size: 13))
            Image(systemName: "battery.100percent")
                .font(.system(size: 14))
        }
        .foregroundStyle(isDark ? .white : .black)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isDark ? Color(hex: "#1B2434") : Color.white.opacity(0.92))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.08), lineWidth: 1)
        )
        .environment(\.colorScheme, isDark ? .dark : .light)
    }

    private static func renderPNG<V: View>(view: V, to url: URL) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2.0
        guard let nsImage = renderer.nsImage,
              let tiff = nsImage.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            return
        }
        try? png.write(to: url, options: .atomic)
    }
}
