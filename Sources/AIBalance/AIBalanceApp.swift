import SwiftUI

@main
struct AIBalanceApp: App {
    @State private var manager = BalanceManager()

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
