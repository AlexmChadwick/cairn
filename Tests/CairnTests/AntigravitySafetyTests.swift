import XCTest
@testable import Cairn

@MainActor
final class AntigravitySafetyTests: XCTestCase {
    func testEachReadIsOneRequestToTheProductionHost() async throws {
        let http = RoutingHTTPClient { request in
            switch request.url.path {
            case AntigravityUsageClient.quotaSummaryPath: .json(#"{"groups":[]}"#)
            case AntigravityUsageClient.loadCodeAssistPath: .json(#"{"currentTier":{"id":"paid"}}"#)
            default: HTTPResponse(statusCode: 404, headers: [:], body: Data())
            }
        }
        let client = AntigravityUsageClient(http: http)

        let summaries = try await client.quotaSummary(token: "token", project: "proj-1")
        _ = try await client.loadCodeAssist(token: "token")

        XCTAssertEqual(summaries.count, 1)
        XCTAssertEqual(http.requests.map(\.url.path), [AntigravityUsageClient.quotaSummaryPath, AntigravityUsageClient.loadCodeAssistPath])
        XCTAssertEqual(Set(http.requests.compactMap { $0.url.host() }), ["cloudcode-pa.googleapis.com"])
    }

    func testAFailedReadIsNotRetriedOnTheDailyHost() async throws {
        let http = RoutingHTTPClient { _ in HTTPResponse(statusCode: 503, headers: [:], body: Data()) }
        let client = AntigravityUsageClient(http: http)

        do {
            _ = try await client.quotaSummary(token: "token", project: "proj-1")
            XCTFail("a 503 read as usage")
        } catch {
            XCTAssertEqual(error as? ProviderError, .unavailable(AntigravityUsageClient.unavailableMessage))
        }
        do {
            _ = try await client.loadCodeAssist(token: "token")
            XCTFail("a 503 read as the plan")
        } catch {}

        XCTAssertEqual(http.requests.count, 2, "each read went out once")
        XCTAssertFalse(http.requests.contains { $0.url.host()?.hasPrefix("daily-") == true })
    }

    func testAddingAntigravityAsksToConfirmBeforeTheBrowserOpens() throws {
        var opened: [URL] = []
        let flow = AddAccountFlow(
            store: AccountStore(defaults: isolatedDefaults(), vault: InMemoryCredentialVault(), hubKeys: InMemoryHubKeyVault()),
            openURL: { opened.append($0) },
            login: { _, _, _, _ in HeldLogin() }
        )
        addTeardownBlock { flow.cancel() }

        flow.choose(.antigravity)
        XCTAssertTrue(flow.isConfirmingAntigravity)
        XCTAssertEqual(flow.method, .oauth)
        XCTAssertFalse(flow.isWorking, "the sign-in started before the user confirmed")
        XCTAssertTrue(opened.isEmpty)

        flow.back()
        XCTAssertFalse(flow.isConfirmingAntigravity, "Cancel left the confirm step up")
        XCTAssertNil(flow.provider)

        flow.choose(.antigravity)
        flow.confirmAntigravity()
        XCTAssertFalse(flow.isConfirmingAntigravity)
        XCTAssertTrue(flow.isWorking, "Continue didn't start the sign-in")
    }

    func testOnlyAntigravityAsksToConfirm() {
        let flow = AddAccountFlow(
            store: AccountStore(defaults: isolatedDefaults(), vault: InMemoryCredentialVault(), hubKeys: InMemoryHubKeyVault()),
            openURL: { _ in },
            login: { _, _, _, _ in HeldLogin() }
        )
        addTeardownBlock { flow.cancel() }
        for kind in ProviderKind.allCases where kind != .antigravity {
            flow.choose(kind)
            XCTAssertFalse(flow.isConfirmingAntigravity, kind.rawValue)
            flow.back()
        }
    }

    func testSigningInAgainToAntigravityDoesNotAskToConfirm() {
        let flow = AddAccountFlow(
            store: AccountStore(defaults: isolatedDefaults(), vault: InMemoryCredentialVault(), hubKeys: InMemoryHubKeyVault()),
            openURL: { _ in },
            login: { _, _, _, _ in HeldLogin() },
            signingInAgainTo: Account(kind: .antigravity, label: "Work")
        )
        addTeardownBlock { flow.cancel() }

        flow.startSigningInAgain()

        XCTAssertFalse(flow.isConfirmingAntigravity)
        XCTAssertTrue(flow.isWorking)
    }
}

/// A sign-in that never finishes, so a test can see the flow start one without a browser or a network.
private struct HeldLogin: ProviderLogin {
    func login(prompt: @Sendable (LoginPrompt) async -> Void, pastedCode: AsyncStream<String>) async throws -> (label: String, credential: AccountCredential) {
        try await Task.sleep(for: .seconds(30))
        throw CancellationError()
    }
}
