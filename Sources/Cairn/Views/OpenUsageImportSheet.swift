import SwiftUI

/// The OpenUsage import sheet: a preview of everything it will copy and everything it can't, the
/// import itself, and a summary of what came over, what was already here, and what stayed behind.
struct OpenUsageImportSheet: View {
    @Bindable var flow: OpenUsageImportFlow
    let close: () -> Void

    static let width: CGFloat = 300

    var body: some View {
        Group {
            switch flow.phase {
            case .preview:
                OpenUsageImportPreviewPane(flow: flow, close: close)
            case .importing:
                OpenUsageImportProgressPane()
            case .result(let result):
                OpenUsageImportResultPane(result: result, close: close)
            }
        }
        .frame(width: Self.width)
        .interactiveDismissDisabled(flow.isImporting)
        // The popover panel this sheet belongs to can stay out of the keyboard's way, and AppKit then
        // draws its controls inactive; the sheet always draws them active, as the sign-in sheet does.
        .environment(\.appearsActive, true)
    }
}

private struct OpenUsageImportPreviewPane: View {
    @Bindable var flow: OpenUsageImportFlow
    let close: () -> Void

    private var preview: OpenUsageImportPreview { flow.preview }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetHeader(
                provider: nil,
                title: "Import from OpenUsage",
                message: "Cairn copies what OpenUsage saved on this Mac. OpenUsage and its data stay as they are."
            )
            OpenUsageImportScroll {
                VStack(alignment: .leading, spacing: 14) {
                    if preview.isEmpty {
                        OpenUsageImportGroup(title: "Nothing to Import") {
                            Text("OpenUsage hasn’t saved any accounts or settings Cairn can import.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    accounts
                    hubs
                    priorityOrder
                    settings
                    proxy
                    notImported
                    if !preview.accounts.isEmpty || !preview.hubs.isEmpty {
                        Text("macOS may ask to let Cairn read each sign-in from OpenUsage’s Keychain. Choose Allow to bring it over. Cairn never shows or logs what it reads.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .importScrollStop()
                    }
                }
                .padding(.horizontal, 20)
            }
            SheetButtons(
                secondary: SheetAction(title: "Cancel", shortcut: .cancelAction, action: close),
                primary: SheetAction(title: "Import", isDisabled: preview.isEmpty) { Task { await flow.importNow() } }
            )
            .padding(.bottom, 20)
        }
    }

    @ViewBuilder
    private var accounts: some View {
        if !preview.accounts.isEmpty {
            let count = preview.accounts.count
            OpenUsageImportGroup(
                title: "Accounts",
                caption: "\(count) account\(count == 1 ? "" : "s") from \(preview.providerNames.formatted(.list(type: .and)))"
            ) {
                ForEach(preview.accounts) { account in
                    OpenUsageImportRow(icon: account.kind.rawValue, title: account.label, trailing: account.note, iconLabel: account.kind.displayName)
                }
            }
        }
    }

    @ViewBuilder
    private var hubs: some View {
        if !preview.hubs.isEmpty {
            OpenUsageImportGroup(title: "CLIProxyAPI Hubs", caption: "A hub’s accounts come with it, on its first refresh in Cairn.") {
                ForEach(preview.hubs) { hub in
                    OpenUsageImportRow(
                        icon: CLIProxyHub.markID,
                        title: hub.host,
                        trailing: hub.isDuplicate
                            ? OpenUsageImportPreview.alreadyInCairn
                            : "\(hub.accountCount) account\(hub.accountCount == 1 ? "" : "s")",
                        iconLabel: "CLIProxyAPI hub"
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var priorityOrder: some View {
        if let order = preview.priorityOrder {
            OpenUsageImportGroup(title: "Priority Order", caption: "The order, pins, and hidden metrics OpenUsage saved.") {
                ForEach(Array(order.enumerated()), id: \.element.id) { index, account in
                    OpenUsageImportRow(icon: account.kind.rawValue, title: "\(index + 1). \(account.label)", iconLabel: account.kind.displayName)
                }
            }
        }
    }

    @ViewBuilder
    private var settings: some View {
        if !preview.settings.isEmpty {
            OpenUsageImportGroup(title: "Settings", caption: "These replace the same settings in Cairn.") {
                ForEach(preview.settings) { setting in
                    OpenUsageImportRow(title: setting.label, trailing: setting.value)
                }
            }
        }
    }

    @ViewBuilder
    private var proxy: some View {
        if preview.offersProxyCopy {
            OpenUsageImportGroup(title: "Proxy") {
                Toggle(isOn: $flow.copiesProxyConfig) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Copy Proxy Settings")
                            .font(.subheadline)
                        Text("Copies OpenUsage’s proxy config for Cairn. It takes effect the next time Cairn opens.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .importScrollStop()
            }
        }
    }

    private var notImported: some View {
        OpenUsageImportGroup(title: "Not Imported") {
            // Indices, since two entries Cairn can't read may share a title.
            ForEach(preview.notImported.indices, id: \.self) { index in
                OpenUsageImportRow(title: preview.notImported[index].title, detail: preview.notImported[index].reason)
            }
        }
    }
}

private struct OpenUsageImportProgressPane: View {
    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
                .controlSize(.regular)
            Text("Importing")
                .font(.headline)
            Text("If macOS asks to let Cairn use OpenUsage’s Keychain items, choose Allow.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 36)
        .accessibilityElement(children: .combine)
    }
}

private struct OpenUsageImportResultPane: View {
    let result: OpenUsageImportResult
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetHeader(provider: nil, title: result.title, message: result.message)
            OpenUsageImportScroll {
                VStack(alignment: .leading, spacing: 14) {
                    group("Imported", symbol: "checkmark.circle.fill", tint: .green, items: result.imported)
                    group("Already in Cairn", symbol: "equal.circle.fill", tint: .secondary, items: result.alreadyInCairn)
                    group("Couldn’t Import", symbol: "exclamationmark.triangle.fill", tint: Theme.severityColor(.warning), items: result.failed)
                    group("Not Imported", symbol: "minus.circle.fill", tint: .secondary, items: result.notImported)
                }
                .padding(.horizontal, 20)
            }
            OpenUsageImportDoneButton(title: "Done", action: close)
        }
    }

    @ViewBuilder
    private func group(_ title: String, symbol: String, tint: Color, items: [OpenUsageImportResult.Item]) -> some View {
        if !items.isEmpty {
            OpenUsageImportGroup(title: title, symbol: symbol, tint: tint) {
                ForEach(items.indices, id: \.self) { index in
                    let item = items[index]
                    OpenUsageImportRow(icon: item.icon, title: item.title, detail: item.detail)
                }
            }
        }
    }
}
