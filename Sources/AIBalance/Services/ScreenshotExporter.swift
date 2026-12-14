import SwiftUI
import AppKit

/// 使用 SwiftUI ImageRenderer 导出 2x Retina 演示截图与 macOS 标准 AppIcon.iconset
@MainActor
enum ScreenshotExporter {
    static func exportAll(to directoryPath: String) {
        let dirURL = URL(fileURLWithPath: directoryPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        let manager = BalanceManager()
        manager.loadDemoData()
        // 隐藏顶部的“当前为示例预览数据”提示条，让 README 预览图干净无遮挡
        manager.isDemoMode = false
        manager.accounts = Array(manager.accounts.prefix(3))
        if let first = manager.accounts.first {
            manager.settings.displayMode = .pinnedAccount
            manager.settings.pinnedAccountId = first.id
        }

        // 1. 白天皮肤预览图
        manager.settings.appearanceMode = .light
        let lightView = PopoverView(manager: manager)
            .environment(\.colorScheme, .light)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.08), lineWidth: 1)
            )
            .padding(16)
            .background(Color(hex: "#E6ECF5"))
        renderPNG(view: lightView, scale: 2.0, to: dirURL.appendingPathComponent("preview-light.png"))

        // 2. 夜间皮肤预览图
        manager.settings.appearanceMode = .dark
        let darkView = PopoverView(manager: manager)
            .environment(\.colorScheme, .dark)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
            .padding(16)
            .background(Color(hex: "#0A101D"))
        renderPNG(view: darkView, scale: 2.0, to: dirURL.appendingPathComponent("preview-dark.png"))

        // 3. 顶部状态栏双行展示图（模拟浅色/深色 macOS 菜单栏）
        let menuBarShowcase = HStack(spacing: 24) {
            menuBarPill(manager: manager, isDark: false)
            menuBarPill(manager: manager, isDark: true)
        }
        .padding(18)
        .background(Color(hex: "#EEF2F7"))
        renderPNG(view: menuBarShowcase, scale: 2.0, to: dirURL.appendingPathComponent("menubar-preview.png"))
    }

    /// 导出 1024x1024 像素的母版应用图标 PNG（供 sips + iconutil 生成标准 .icns）
    static func exportMasterIcon(to pngPath: String) {
        let url = URL(fileURLWithPath: pngPath)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let view = AppIconCanvasView().frame(width: 1024, height: 1024)
        renderPNG(view: view, scale: 1.0, to: url)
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

    private static func renderPNG<V: View>(view: V, scale: CGFloat, to url: URL) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let nsImage = renderer.nsImage,
              let tiff = nsImage.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            return
        }
        try? png.write(to: url, options: .atomic)
    }
}

/// 1024x1024 标准 Apple HIG macOS 应用图标画布（824x824 连续曲率圆角矩形 + 星芒脉冲趋势曲线）
private struct AppIconCanvasView: View {
    var body: some View {
        ZStack {
            // 主体 Squircle（遵循 Apple 1024 画布内 824x824 网格）
            ZStack {
                LinearGradient(
                    colors: [
                        Color(hex: "#0D1E3A"),
                        Color(hex: "#13233F"),
                        Color(hex: "#1A1C2E")
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                RadialGradient(
                    colors: [Color(hex: "#3B82F6").opacity(0.40), .clear],
                    center: .topTrailing,
                    startRadius: 30,
                    endRadius: 520
                )

                RadialGradient(
                    colors: [Color(hex: "#10B981").opacity(0.28), .clear],
                    center: .bottomLeading,
                    startRadius: 40,
                    endRadius: 480
                )

                // 发光趋势曲线与渐变面积
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    let p0 = CGPoint(x: w * 0.14, y: h * 0.72)
                    let p1 = CGPoint(x: w * 0.36, y: h * 0.66)
                    let p2 = CGPoint(x: w * 0.56, y: h * 0.48)
                    let p3 = CGPoint(x: w * 0.83, y: h * 0.30)

                    // 下方光幕面积
                    Path { path in
                        path.move(to: CGPoint(x: p0.x, y: h * 0.84))
                        path.addLine(to: p0)
                        path.addCurve(
                            to: p2,
                            control1: CGPoint(x: w * 0.26, y: h * 0.72),
                            control2: CGPoint(x: w * 0.44, y: h * 0.54)
                        )
                        path.addCurve(
                            to: p3,
                            control1: CGPoint(x: w * 0.68, y: h * 0.42),
                            control2: CGPoint(x: w * 0.74, y: h * 0.33)
                        )
                        path.addLine(to: CGPoint(x: p3.x, y: h * 0.84))
                        path.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#34D399").opacity(0.36), Color(hex: "#3B82F6").opacity(0.03)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    // 主趋势发光曲线
                    Path { path in
                        path.move(to: p0)
                        path.addCurve(
                            to: p2,
                            control1: CGPoint(x: w * 0.26, y: h * 0.72),
                            control2: CGPoint(x: w * 0.44, y: h * 0.54)
                        )
                        path.addCurve(
                            to: p3,
                            control1: CGPoint(x: w * 0.68, y: h * 0.42),
                            control2: CGPoint(x: w * 0.74, y: h * 0.33)
                        )
                    }
                    .stroke(
                        LinearGradient(
                            colors: [Color(hex: "#34D399"), Color(hex: "#60A5FA")],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 34, lineCap: .round, lineJoin: .round)
                    )
                    .shadow(color: Color(hex: "#38BDF8").opacity(0.45), radius: 22, x: 0, y: 10)

                    // 右上端点发光圆点
                    Circle()
                        .fill(.white)
                        .frame(width: 58, height: 58)
                        .overlay(
                            Circle()
                                .strokeBorder(Color(hex: "#60A5FA"), lineWidth: 14)
                        )
                        .shadow(color: Color(hex: "#60A5FA").opacity(0.8), radius: 20)
                        .position(p3)
                        .accessibilityHidden(true)

                    let _ = p1
                }

                // 左上方 AI 星芒徽章
                VStack {
                    HStack {
                        Image(systemName: "sparkles")
                            .font(.system(size: 210, weight: .bold))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.white, Color(hex: "#BAE6FD")],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .shadow(color: Color(hex: "#38BDF8").opacity(0.5), radius: 24, x: 0, y: 8)
                            .padding(.top, 115)
                            .padding(.leading, 120)
                        Spacer()
                    }
                    Spacer()
                }
            }
            .frame(width: 824, height: 824)
            .clipShape(RoundedRectangle(cornerRadius: 185, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 185, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.32), Color.white.opacity(0.06)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 6
                    )
            )
            .shadow(color: Color.black.opacity(0.38), radius: 28, x: 0, y: 16)
        }
        .frame(width: 1024, height: 1024)
    }
}
