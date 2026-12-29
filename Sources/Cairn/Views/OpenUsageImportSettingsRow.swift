import SwiftUI

/// The General tab's Import section, which opens the import sheet. It shows only in a build that may
/// import and only when OpenUsage's saved data is on this Mac. Looking reads OpenUsage's defaults and
/// config files, never the Keychain.
struct OpenUsageImportSettingsRow: View {
    @Environment(AppContainer.self) private var container
    @State private var flow: OpenUsageImportFlow?
    private let isOffered: Bool

    /// Checked once per launch, not on every render of Settings.
    private static let isOfferedHere = OpenUsageImport.isAvailable() && OpenUsageImport.isPresent(in: .live())

    /// `isOffered` is for snapshot tests, which can't meet the live check; Settings passes nothing.
    init(isOffered: Bool? = nil) {
        self.isOffered = isOffered ?? Self.isOfferedHere
    }

    var body: some View {
        if isOffered {
            Section {
                HStack {
                    Spacer(minLength: 0)
                    Button("Import from OpenUsage…") {
                        // A fresh read each time, so the preview matches what both apps hold now.
                        flow = .live(container: container, source: .live())
                    }
                }
            } header: {
                Text("Import")
            } footer: {
                Text("Bring over accounts, Priority order, and settings from OpenUsage on this Mac.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .sheet(item: $flow) { flow in
                OpenUsageImportSheet(flow: flow) { self.flow = nil }
            }
        }
    }
}
