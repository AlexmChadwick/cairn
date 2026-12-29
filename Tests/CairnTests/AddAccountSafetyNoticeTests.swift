import XCTest
@testable import Cairn

@MainActor
final class AddAccountSafetyNoticeTests: XCTestCase {
    func testVendorSignInNoticesMatchExpectedCopy() {
        let expected: [(ProviderKind, String)] = [
            (.claude, "Cairn signs in the same way Claude Code does. Anthropic may not allow other apps to use this sign-in."),
            (.codex, "Cairn signs in the same way the Codex CLI does. OpenAI may not allow other apps to use this sign-in."),
            (.cursor, "Cairn signs in the same way Cursor does. Cursor may not allow other apps to use this sign-in."),
            (.copilot, "Cairn signs in the same way VS Code Copilot does. GitHub may not allow other apps to use this sign-in."),
            (.grok, "Cairn signs in the same way the Grok CLI does. xAI may not allow other apps to use this sign-in."),
            (.kiro, "Cairn signs in the same way the Kiro CLI does. AWS may not allow other apps to use this sign-in."),
            (.muse, "Cairn signs in the same way the Muse CLI does. Meta may not allow other apps to use this sign-in."),
            (.devin, "Cairn signs in the same way Windsurf does. Codeium may not allow other apps to use this sign-in.")
        ]

        for (kind, copy) in expected {
            XCTAssertEqual(AddAccountFlow.vendorSignInNotice(for: kind), copy, "\(kind.rawValue) notice should match")
        }

        // Antigravity has the confirm step instead of a passive notice
        XCTAssertNil(AddAccountFlow.vendorSignInNotice(for: .antigravity))

        // API-key providers have no vendor app notice
        let apiKeyProviders: [ProviderKind] = [.kagi, .ollama, .opencodeGo, .openrouter, .zai, .mistral]
        for kind in apiKeyProviders {
            XCTAssertNil(AddAccountFlow.vendorSignInNotice(for: kind), "\(kind.rawValue) should have no vendor notice")
        }
    }
}
