import AppKit
import SwiftUI

struct EmptyDashboardView: View {
    var defaults: UserDefaults = .standard
    let addAccount: () -> Void

    /// The upstream 0.7.x line found accounts on its own and stamped `cairn.settings.schemaVersion` (under
    /// its own name) at launch. This build never writes the key, so Cairn installs show the first-run copy.
    var copy: (title: String, message: String) {
        defaults.object(forKey: "cairn.settings.schemaVersion") != nil
            ? ("Welcome Back", "Cairn no longer reads your local accounts automatically. Add back any accounts you’d like it to track, including more than one for the same provider.")
            : ("Add an Account", "Cairn tracks as many accounts as you add, including more than one for the same provider. Add an account to see its usage here.")
    }

    var body: some View {
        let copy = copy
        VStack(spacing: 0) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 56, height: 56)
                .padding(.bottom, 14)
                .accessibilityHidden(true)

            Text(copy.title)
                .font(.system(size: 19, weight: .semibold))
                .padding(.bottom, 7)
            Text(copy.message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 230)
                .padding(.bottom, 20)

            Button(action: addAccount) {
                Label("Add Account", systemImage: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 3)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 22)
        .padding(.bottom, 26)
        .fixedSize(horizontal: false, vertical: true)
    }
}
