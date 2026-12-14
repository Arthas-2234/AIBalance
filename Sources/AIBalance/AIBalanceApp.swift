import SwiftUI

@main
struct AIBalanceApp: App {
    @State private var manager = BalanceManager()

    init() {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--export-screenshots"), idx + 1 < args.count {
            let outputDir = args[idx + 1]
            MainActor.assumeIsolated {
                ScreenshotExporter.exportAll(to: outputDir)
            }
            exit(0)
        }
        if let idx = args.firstIndex(of: "--export-master-icon"), idx + 1 < args.count {
            let pngPath = args[idx + 1]
            MainActor.assumeIsolated {
                ScreenshotExporter.exportMasterIcon(to: pngPath)
            }
            exit(0)
        }
    }

    var body: some Scene {
        MenuBarExtra {
            PopoverView(manager: manager)
        } label: {
            MenuBarLabelView(manager: manager)
        }
        .menuBarExtraStyle(.window)

        Window("AI 余额 · 设置", id: "settings") {
            SettingsView(manager: manager)
        }
        .windowResizability(.contentSize)
    }
}
