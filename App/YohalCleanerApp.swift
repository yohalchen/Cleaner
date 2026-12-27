import SwiftUI
import AppKit
import UserNotifications

@main
struct YohalCleanerApp: App {
    @StateObject private var state = AppState()
    @AppStorage("appearance") private var appearance = "system"

    var body: some Scene {
        WindowGroup("Cleaner", id: "main") {
            ContentView()
                .environmentObject(state).environment(\.locale, AppLanguage.shared.locale)
                .frame(minWidth: 980, minHeight: 640)
                .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
                .onOpenURL { state.handle(url: $0) }
        }
        .defaultSize(width: 1100, height: 700)
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(tr("关于Cleaner", "About Cleaner")) { state.showAbout = true }
            }
        }

        MenuBarExtra {
            MenuBarView().environmentObject(state).environment(\.locale, AppLanguage.shared.locale)
        } label: {
            Label("Cleaner", systemImage: "sparkles")
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView().environmentObject(state).environment(\.locale, AppLanguage.shared.locale)
        }
    }
}

enum Notify {
    static func requestIfNeeded() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }
    static func send(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}
