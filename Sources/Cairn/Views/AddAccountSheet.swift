import AppKit
import SwiftUI

struct AddAccountSheet: View {
    @State private var flow: AddAccountFlow
    @Environment(\.dismiss) private var dismiss

    init(flow: AddAccountFlow) {
        _flow = State(initialValue: flow)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if flow.isConnectingHub {
                HubConnectStep(flow: flow, cancel: { flow.back() })
            } else if let provider = flow.provider {
                switch flow.method {
                case nil: MethodChoiceStep(flow: flow, provider: provider, cancel: { flow.back() })
                case .oauth where flow.isEnteringDomain: GitHubDomainStep(flow: flow, provider: provider, cancel: { flow.back() })
                case .oauth where flow.isChoosingKiroSignIn:
                    KiroSignInStep(flow: flow, provider: provider, cancel: { flow.isSigningInAgain ? dismiss() : flow.back() })
                case .oauth where flow.isConfirmingAntigravity:
                    AntigravityConfirmStep(flow: flow, cancel: { flow.back() })
                case .oauth: BrowserSignInStep(flow: flow, provider: provider, cancel: { flow.isSigningInAgain ? dismiss() : flow.back() })
                case .apiKey(let keyPage): APIKeyStep(flow: flow, provider: provider, keyPage: keyPage, cancel: { flow.back() })
                case .organizationToken: OrganizationTokenStep(flow: flow, provider: provider, cancel: { flow.back() })
                }
            } else {
                ProviderChoiceStep(flow: flow, cancel: { dismiss() })
            }
        }
        .frame(width: 300)
        // The browser the sign-in opens takes the keyboard, and AppKit then draws the sheet's controls
        // inactive: a grey default button. The sheet belongs to a menu-bar panel, where that state
        // means nothing, so its controls always draw active and the primary button keeps its accent.
        .environment(\.appearsActive, true)
        // The popover panel takes keys without activating the app, but this sheet is an ordinary
        // window: without activation its fields never receive typing. A process that may not be
        // activated (the test suite) has nothing to gain and would take the keyboard from its owner.
        .onAppear {
            if NSApp.activationPolicy() != .prohibited { NSApp.activate(ignoringOtherApps: true) }
            flow.startSigningInAgain()
        }
        .onDisappear { flow.cancel() }
        .onChange(of: flow.isFinished) { _, isFinished in
            if isFinished { dismiss() }
        }
    }
}

private struct ProviderChoiceStep: View {
    @Bindable var flow: AddAccountFlow
    let cancel: () -> Void

    var body: some View {
        SheetHeader(provider: nil, title: "Add Account", message: "Choose a provider to sign in to.")
        ChoiceList(
            items: AddAccountChoice.all,
            selection: $flow.selection,
            choose: { choice in
                switch choice {
                case .provider(let kind): flow.choose(kind)
                case .cliproxyHub: flow.chooseHub()
                }
            }
        ) { choice in
            switch choice {
            case .provider(let provider):
                ProviderIcon(id: provider.rawValue, side: 20, inset: 0.06)
                    .accessibilityHidden(true)
                Text(provider.displayName)
            case .cliproxyHub:
                ProviderIcon(id: CLIProxyHub.markID, side: 20, inset: 0.06)
                    .accessibilityHidden(true)
                Text("CLIProxyAPI")
            }
        }
        CancelRow(cancel: cancel)
    }
}

private struct MethodChoiceStep: View {
    let flow: AddAccountFlow
    let provider: ProviderKind
    let cancel: () -> Void
    @State private var selection: ProviderAuthMethod?

    var body: some View {
        SheetHeader(
            provider: provider,
            title: "Add \(provider.displayName)",
            message: "Sign in to your own seat, or add your organization’s billing with a token."
        )
        ChoiceList(items: provider.authMethods, selection: $selection, choose: { flow.choose($0) }) { method in
            Text(method == .organizationToken ? "Organization Billing" : "Sign In with GitHub")
        }
        CancelRow(cancel: cancel)
    }
}

/// Kiro's sign-ins: the account's Google, GitHub, or AWS Builder ID login.
private struct KiroSignInStep: View {
    let flow: AddAccountFlow
    let provider: ProviderKind
    let cancel: () -> Void
    @State private var selection: KiroSignIn?

    var body: some View {
        SheetHeader(
            provider: provider,
            title: "Sign In to \(provider.displayName)",
            message: "Choose how you sign in to Kiro. Cairn keeps its own sign-in, in your Keychain.",
            notice: AddAccountFlow.vendorSignInNotice(for: provider)
        )
        ChoiceList(items: KiroSignIn.allCases, selection: $selection, choose: { flow.choose($0) }) { signIn in
            Text(signIn.title)
        }
        CancelRow(cancel: cancel)
    }
}

/// Antigravity signs in with the Antigravity IDE's own Google client, so Add Account asks before the
/// browser opens.
private struct AntigravityConfirmStep: View {
    let flow: AddAccountFlow
    let cancel: () -> Void

    var body: some View {
        SheetHeader(
            provider: .antigravity,
            title: "Sign In to \(ProviderKind.antigravity.displayName)",
            message: AddAccountFlow.antigravityNotice,
            notice: AddAccountFlow.antigravityWarning
        )
        SheetButtons(
            secondary: SheetAction(title: "Cancel", shortcut: .cancelAction, action: cancel),
            primary: SheetAction(title: "Continue") { flow.confirmAntigravity() }
        )
        .padding(.bottom, 20)
    }
}

/// A provider's or a sign-in method's list: an arrow key moves the selection, and a click or Return
/// chooses.
private struct ChoiceList<Item: Hashable, Label: View>: View {
    let items: [Item]
    @Binding var selection: Item?
    let choose: (Item) -> Void
    @ViewBuilder let label: (Item) -> Label
    @FocusState private var isFocused: Bool

    var body: some View {
        // A List does not report an intrinsic height under fixedSize, so a hidden column of the
        // same rows holds the space at the current text size and the List fills it. Keyboard and
        // click behaviour stay on the List.
        VStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                choiceRow(item)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
            }
        }
        .hidden()
        .accessibilityHidden(true)
        .overlay {
            List(items, id: \.self, selection: $selection) { item in
                choiceRow(item)
                    .contentShape(.rect)
                    .onTapGesture { choose(item) }
                    .listItemTint(.monochrome)
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
        }
        .background(Theme.cardFill, in: .rect(cornerRadius: Theme.cardCornerRadius))
        .padding(.horizontal, 20)
        .focused($isFocused)
        .contextMenu(forSelectionType: Item.self, menu: { _ in }, primaryAction: { items in
            if let item = items.first { choose(item) }
        })
        .onAppear { isFocused = true }
    }

    private func choiceRow(_ item: Item) -> some View {
        HStack(spacing: 10) {
            label(item)
            Spacer()
            Image(systemName: "chevron.forward")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
    }
}

private struct CancelRow: View {
    let cancel: () -> Void

    var body: some View {
        HStack {
            Spacer()
            Button("Cancel", action: cancel)
                .keyboardShortcut(.cancelAction)
        }
        .padding(20)
    }
}
