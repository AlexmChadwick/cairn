import AppKit
import SwiftUI

struct BrowserSignInStep: View {
    @Bindable var flow: AddAccountFlow
    let provider: ProviderKind
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetHeader(
                provider: provider,
                title: "Sign In to \(provider.displayName)",
                message: message,
                // Kiro's sign-in choice already showed it.
                notice: provider == .kiro ? nil : AddAccountFlow.vendorSignInNotice(for: provider)
            )
            .padding(.trailing, 28)
            if case .deviceCode(let userCode, _) = flow.prompt {
                DeviceCodeBox(code: userCode)
                    .padding(.horizontal, 20)
            }
            if flow.errorMessage == nil, let pasteField {
                pastedCodeForm(pasteField)
            }
            SheetButtons(secondary: secondaryAction, primary: primaryAction)
            status
                .padding(.top, 12)
                .padding([.horizontal, .bottom], 20)
        }
        .overlay(alignment: .topTrailing) {
            CloseButton(action: cancel)
        }
    }

    private var message: String {
        let enterpriseDomain = flow.gitHubDomain?.saved
        return switch flow.prompt {
        case .deviceCode:
            enterpriseDomain.map { "Open \($0)/login/device in your browser and enter this code." }
                ?? "Open the verification page in your browser and enter this code."
        case .browserToken: "Continue in your browser, then paste the token it shows here."
        case .browser: "Continue in your browser. This sheet closes when you’re signed in."
        case nil: enterpriseDomain.map { "Signing in at \($0)." } ?? "Continue in your browser. This sheet closes when you’re signed in."
        }
    }

    private var pasteField: (name: String, footer: String?)? {
        switch flow.prompt {
        case .browser(_, acceptsPastedCode: true): ("Code", "Paste the code here if your browser shows one.")
        case .browserToken: ("Token", nil)
        case .browser, .deviceCode, nil: nil
        }
    }

    private var status: some View {
        HStack(spacing: 8) {
            if let errorMessage = flow.errorMessage {
                ErrorText(errorMessage, alignment: .center)
            } else {
                if flow.isWorking {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(statusText)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity)
    }

    private var statusText: String {
        if flow.prompt == nil { return "Preparing sign-in…" }
        return flow.isCodeSubmitted ? "Signing in…" : "Waiting for your browser…"
    }

    private func pastedCodeForm(_ field: (name: String, footer: String?)) -> some View {
        Form {
            Section {
                Group {
                    if case .browserToken = flow.prompt {
                        SecureField(field.name, text: $flow.pastedCode, prompt: Text("Paste \(field.name.lowercased())"))
                    } else {
                        TextField(field.name, text: $flow.pastedCode, prompt: Text("Paste \(field.name.lowercased())"))
                    }
                }
                .onSubmit { flow.submitCode() }
                .disabled(flow.isCodeSubmitted)
            } footer: {
                if let footer = field.footer {
                    Text(footer)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .inlineGroupedForm()
    }

    private var secondaryAction: SheetAction {
        if flow.errorMessage != nil, flow.canChangeDomain {
            return SheetAction(title: "Change Domain") { flow.changeDomain() }
        }
        return switch flow.prompt {
        case .browser(let url, _), .browserToken(let url): SheetAction(title: "Copy Link") { copy(url.absoluteString) }
        case .deviceCode(let userCode, _): SheetAction(title: "Copy Code") { copy(userCode) }
        case nil: SheetAction(title: "Copy Link", isDisabled: true) {}
        }
    }

    private var primaryAction: SheetAction {
        if flow.errorMessage != nil {
            return SheetAction(title: "Try Again") { flow.signIn() }
        }
        if flow.hasPastedCode {
            return SheetAction(title: "Continue", isDisabled: !flow.canSubmitCode) { flow.submitCode() }
        }
        return SheetAction(title: "Open Browser", isDisabled: flow.prompt == nil) { flow.openBrowser() }
    }
}

struct APIKeyStep: View {
    @Bindable var flow: AddAccountFlow
    let provider: ProviderKind
    let keyPage: URL
    let cancel: () -> Void

    private var keyMessage: String {
        switch provider {
        case .mistral:
            if flow.mistralMode == .personal {
                "Enter an API key from your Mistral account. It’s stored in your Keychain."
            } else {
                "Enter an organization admin API key from your Mistral Enterprise organization. It’s stored in your Keychain."
            }
        case .kagi:
            "Paste your Kagi Session Link from Settings, Account, or the Control Center. Only the link’s "
                + "session token is stored, in your Keychain. A bare token works too. Your Kagi password "
                + "is never asked for or stored."
        default:
            "Enter an API key from your \(provider.displayName) account. It’s stored in your Keychain."
        }
    }

    private var keyFieldTitle: String {
        switch provider {
        case .mistral: flow.mistralMode == .personal ? "API Key" : "Admin Key"
        case .kagi: "Session Link"
        default: "API Key"
        }
    }

    private var keyLinkTitle: String {
        provider == .kagi ? "Get Your Session Link" : "Get Your API Key"
    }

    var body: some View {
        SheetHeader(
            provider: provider,
            title: "Add \(provider.displayName)",
            message: keyMessage,
            link: Link(keyLinkTitle, destination: keyPage)
        )
        Form {
            Section {
                if provider == .mistral {
                    Picker(selection: $flow.mistralMode) {
                        Text("Enterprise organization").tag(MistralMode.enterprise)
                        Text("Personal account (Beta)").tag(MistralMode.personal)
                    } label: {
                        Text("Mode")
                    }
                    .accessibilityLabel("Mistral account mode")
                }
                SecureField(keyFieldTitle, text: $flow.apiKey, prompt: Text("Required"))
                    .onSubmit { flow.addKey() }
                TextField("Name", text: $flow.accountName, prompt: Text(provider.displayName))
                    .onSubmit { flow.addKey() }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if provider == .mistral && flow.mistralMode == .personal {
                        Text("Uses the same billing data as Mistral’s Vibe CLI and may stop working if Mistral changes it.")
                            .foregroundStyle(.secondary)
                    }
                    if let errorMessage = flow.errorMessage {
                        ErrorText(errorMessage)
                    }
                }
                .font(.footnote)
            }
        }
        .inlineGroupedForm()
        SheetButtons(
            secondary: SheetAction(title: "Cancel", shortcut: .cancelAction, action: cancel),
            primary: SheetAction(title: "Add Account", isDisabled: !flow.canAddKey) { flow.addKey() }
        )
        .padding(.bottom, 20)
    }
}

/// Copilot's first sign-in step: blank signs in at github.com, or a company's GHE.com domain.
struct GitHubDomainStep: View {
    @Bindable var flow: AddAccountFlow
    let provider: ProviderKind
    let cancel: () -> Void

    var body: some View {
        SheetHeader(
            provider: provider,
            title: "Sign In to \(provider.displayName)",
            message: "Leave the domain blank for GitHub.com, or enter your company’s GitHub Enterprise address."
        )
        Form {
            Section {
                TextField("Domain", text: $flow.domain, prompt: Text("github.com"))
                    .onSubmit { flow.continueToSignIn() }
            } footer: {
                Group {
                    if let errorMessage = flow.errorMessage {
                        ErrorText(errorMessage)
                    } else {
                        Text("Only needed for GitHub Enterprise on GHE.com.")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.footnote)
            }
        }
        .inlineGroupedForm()
        SheetButtons(
            secondary: SheetAction(title: "Cancel", shortcut: .cancelAction, action: cancel),
            primary: SheetAction(title: "Continue") { flow.continueToSignIn() }
        )
        .padding(.bottom, 20)
    }
}

struct OrganizationTokenStep: View {
    @Bindable var flow: AddAccountFlow
    let provider: ProviderKind
    let cancel: () -> Void

    var body: some View {
        SheetHeader(
            provider: provider,
            title: "Add \(provider.displayName)",
            message: "Enter your organization and a token that can read its billing. It’s stored in your Keychain."
        )
        Form {
            Section {
                TextField("Organization", text: $flow.organization, prompt: Text("Required"))
                    .onSubmit { flow.addKey() }
                SecureField("Token", text: $flow.apiKey, prompt: Text("Required"))
                    .onSubmit { flow.addKey() }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Shows your organization’s Copilot credits and spend. Use a personal access token from an organization owner or billing manager: fine-grained, with Organization permissions → Administration → Read-only.")
                        .foregroundStyle(.secondary)
                    Link("Create a Token", destination: URL(string: "https://github.com/settings/personal-access-tokens/new")!)
                    if let errorMessage = flow.errorMessage {
                        ErrorText(errorMessage)
                    }
                }
                .font(.footnote)
            }
        }
        .inlineGroupedForm()
        SheetButtons(
            secondary: SheetAction(title: "Cancel", shortcut: .cancelAction, action: cancel),
            primary: SheetAction(title: "Add Account", isDisabled: !flow.canAddKey) { flow.addKey() }
        )
        .padding(.bottom, 20)
    }
}

/// The close button where a macOS panel keeps one, in the top-right corner: SF Symbols'
/// xmark.circle.fill drawn hierarchically, the glyph system search fields and banners clear and
/// close with, since SwiftUI's own `Button(role: .close)` needs macOS 26. Escape presses it.
private struct CloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 17))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .accessibilityLabel("Cancel")
        .padding(10)
    }
}

private struct DeviceCodeBox: View {
    let code: String

    var body: some View {
        Text(code)
            .font(.system(.title2, design: .monospaced).weight(.semibold))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Theme.cardFill, in: .rect(cornerRadius: Theme.cardCornerRadius))
    }
}

@MainActor
private func copy(_ string: String) {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(string, forType: .string)
}
