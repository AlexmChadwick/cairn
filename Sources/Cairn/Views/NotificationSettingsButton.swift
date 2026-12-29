import AppKit
import SwiftUI

/// The footer link shown when notifications are denied. It reads the contrast setting itself,
/// so the value comes from an installed view rather than from `SettingsScreen` being read directly.
struct NotificationSettingsButton: View {
    @Environment(\.increasesContrast) private var increasesContrast
    var openURL: (URL) -> Void

    var body: some View {
        Button {
            openURL(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier!)")!)
            (NSApp.keyWindow as? MenuBarPanel)?.onDismiss?()
        } label: {
            Text("Notifications are off for Cairn in \(Text("System Settings").foregroundStyle(.tint)).")
                .font(.system(size: 11))
                .foregroundStyle(Theme.severityTextColor(.warning, increasesContrast: increasesContrast))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
