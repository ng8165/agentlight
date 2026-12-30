import AppKit
import SwiftUI

/// The app's preferences. Add a `Section` here for each new group of settings.
struct SettingsView: View {
    let loginItem: LoginItemModel

    var body: some View {
        Form {
            Section("General") {
                LoginItemRow(model: loginItem)
            }
            Section("Menu bar") {
                LightsLayoutPicker()
                LightSpacingPicker()
            }
            Section {
                UnreadAnimationPicker()
            } header: {
                HStack {
                    Text("Unread sessions")
                    Spacer()
                    Text("CPU use").font(.caption).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Typical CPU use of AgentLight while a session is unread. It varies from Mac to Mac.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        // The login item can be changed in System Settings, so reread it whenever the user comes back.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            loginItem.refresh()
        }
    }
}

@MainActor
enum SettingsWindow {
    /// The popover is outside the SwiftUI scenes and `SettingsLink` needs macOS 14,
    /// so this opens the window through the Settings item SwiftUI adds to the app menu.
    static func open() {
        NSApp.activate(ignoringOtherApps: true)
        guard let menu = NSApp.mainMenu?.items.first?.submenu,
              let index = menu.items.firstIndex(where: { $0.keyEquivalent == "," }) else { return }
        menu.performActionForItem(at: index)
    }
}

extension Scene {
    /// Settings is the only scene, so macOS would otherwise open its window every time the app starts.
    func hiddenAtLaunch() -> some Scene {
        if #available(macOS 15.0, *) {
            return defaultLaunchBehavior(.suppressed)
        }
        return self
    }
}
