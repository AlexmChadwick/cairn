import XCTest
@testable import Cairn

@MainActor
final class MistralProviderTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func runtime(http: any HTTPClient, key: String? = "admin-key") throws -> AccountProviderRuntime {
        let account = Account(kind: .mistral, label: "Work")
        let vault = InMemoryCredentialVault()
        if let key { try vault.save(.apiKey(key), for: account.id) }
        let now = start
        return AccountProviderRuntime(account: account, vault: vault, http: http, now: { now })
    }

    /// The stored key is the gate: without one the account stays inactive and reads nothing.
    func testARefreshWithoutAStoredKeySendsNothing() async throws {
        let http = RoutingHTTPClient { _ in .json(#"{"total_cost": 0}"#) }
        let runtime = try runtime(http: http, key: nil)

        guard case .failure(let failure) = await runtime.refresh() else { return XCTFail("a missing key must fail the read") }
        XCTAssertEqual(failure.kind, .refused)
        XCTAssertTrue(failure.message.hasPrefix("Mistral rejected the API key."), failure.message)
        XCTAssertTrue(http.requests.isEmpty, "no endpoint may be called without a stored key")
    }

    func testARefreshWithAWhitespaceOnlyKeySendsNothing() async throws {
        let http = RoutingHTTPClient { _ in .json(#"{"total_cost": 0}"#) }
        let runtime = try runtime(http: http, key: " \n\t ")

        guard case .failure(let failure) = await runtime.refresh() else { return XCTFail("a blank key must fail the read") }
        XCTAssertEqual(failure.kind, .refused)
        XCTAssertTrue(failure.message.hasPrefix("Mistral rejected the API key."), failure.message)
        XCTAssertTrue(http.requests.isEmpty, "no endpoint may be called with a blank key")
    }

    func testARefreshReadsTheThreeAdminEndpointsReadOnlyWithTheDocumentedHeader() async throws {
        let usageBody = #"{"total_cost": 12.5, "currency": "EUR", "consumption": {"chat": {"cost": 12.5, "requests": 190}}}"#
        let spendLimitBody = #"{"spend_limit": {"amount": 200, "currency": "EUR"}}"#
        let rateLimitBody = #"{"requests_per_second": 6}"#
        let http = RoutingHTTPClient { request in
            switch request.url.path {
            case "/v1/admin/usage": return .json(usageBody)
            case "/v1/admin/spend-limit": return .json(spendLimitBody)
            case "/v1/admin/rate-limit": return .json(rateLimitBody)
            default: return .json("{}", status: 404)
            }
        }
        let runtime = try runtime(http: http)
        let snapshot = try await runtime.refresh().get()

        XCTAssertEqual(http.requests.count, 3)
        XCTAssertTrue(http.requests.allSatisfy { $0.method == "GET" }, "the Admin API is read-only")
        for request in http.requests {
            XCTAssertEqual(request.headers["x-api-key"], "admin-key", request.url.path)
        }
        let period = MistralUsageClient.billingPeriod(of: start)
        let usageRead = try XCTUnwrap(http.requests.first { $0.url.path == "/v1/admin/usage" })
        XCTAssertTrue(usageRead.url.query?.contains("month=\(period.month)") == true, usageRead.url.query ?? "")
        XCTAssertTrue(usageRead.url.query?.contains("year=\(period.year)") == true, usageRead.url.query ?? "")

        XCTAssertNil(snapshot.plan)
        XCTAssertEqual(snapshot.lines.map(\.label), ["Monthly Spend", "Rate Limit"])
        guard case .progress("Monthly Spend", let used, let limit, let format, _, let periodMs)? = snapshot.lines.first else {
            return XCTFail("the month should read against its limit")
        }
        XCTAssertEqual(used, 12.5, accuracy: 0.001)
        XCTAssertEqual(limit, 200, accuracy: 0.001)
        XCTAssertEqual(format, .currency(code: "EUR"))
        XCTAssertEqual(periodMs, MetricPeriod.monthMs as Int?)
        guard case .badge("Rate Limit", "6 req/s")? = snapshot.lines.last else {
            return XCTFail("the rate limit should read as a badge")
        }
    }

    /// A key the Admin API refuses is the expired sign-in, so the account asks for a new one.
    func testARefusedKeySurfacesAsTheExpiredSignIn() async throws {
        let http = RoutingHTTPClient { _ in .json(#"{"message": "admin access required"}"#, status: 403) }
        let runtime = try runtime(http: http)

        guard case .failure(let failure) = await runtime.refresh() else { return XCTFail("a refused key must fail the read") }
        XCTAssertEqual(failure.kind, .refused)
        XCTAssertTrue(failure.message.hasPrefix("Mistral rejected the API key."), failure.message)
    }

    func testUnauthorizedAndRateLimitedAnswersNeverReachTheMapper() async throws {
        for (status, headers, kind) in [
            (401, [:] as [String: String], RefreshFailure.Kind.refused),
            (429, ["retry-after": "30"], RefreshFailure.Kind.rateLimited(retryAfter: 30)),
            (503, [:] as [String: String], RefreshFailure.Kind.refused)
        ] {
            let http = RoutingHTTPClient { _ in
                HTTPResponse(statusCode: status, headers: headers, body: Data(#"{"total_cost": 0}"#.utf8))
            }
            let runtime = try runtime(http: http)
            let result = await runtime.refresh()
            guard case .failure(let failure) = result else { return XCTFail("HTTP \(status) must fail") }
            XCTAssertEqual(failure.kind, kind, "HTTP \(status)")
            if status == 401 {
                XCTAssertTrue(failure.message.hasPrefix("Mistral rejected the API key."), failure.message)
            }
            if status == 503 {
                XCTAssertEqual(failure.message, ProviderError.requestFailed(503).localizedDescription)
            }
        }
    }

    func testASuccessfulUsageReadSurvivesFailedSecondaryAdminReads() async throws {
        let usageBody = #"{"total_cost": 90, "currency": "USD", "consumption": {"chat": {"cost": 90, "requests": 1}}}"#
        let http = RoutingHTTPClient { request in
            switch request.url.path {
            case "/v1/admin/usage": return .json(usageBody)
            default: return .json("{}", status: 503)
            }
        }
        let runtime = try runtime(http: http)
        let snapshot = try await runtime.refresh().get()

        guard case .values(MistralUsageMapper.spendLabel, let values, _)? = snapshot.lines.first else {
            return XCTFail("expected spend without a bar when the limit read fails")
        }
        XCTAssertEqual(values.first?.number, 90)
        XCTAssertNil(snapshot.lines.first { $0.label == MistralUsageMapper.rateLimitLabel })
    }

    func testTheBillingMonthIsTheRunningUTCMonth() {
        let cases: [(String, Int, Int)] = [
            ("2026-08-15T12:00:00Z", 8, 2026),
            ("2026-12-31T23:59:59Z", 12, 2026),
            ("2027-01-01T00:00:01Z", 1, 2027)
        ]
        for (text, month, year) in cases {
            let date = CairnISO8601.date(from: text)!
            let period = MistralUsageClient.billingPeriod(of: date)
            XCTAssertEqual(period.month, month, text)
            XCTAssertEqual(period.year, year, text)
        }
    }

    // MARK: - Personal Account (Beta) Provider Tests

    private func personalRuntime(http: any HTTPClient, key: String? = "personal-key") throws -> AccountProviderRuntime {
        let account = Account(kind: .mistral, label: "Personal", mistralMode: .personal)
        let vault = InMemoryCredentialVault()
        if let key { try vault.save(.apiKey(key), for: account.id) }
        let now = start
        return AccountProviderRuntime(account: account, vault: vault, http: http, now: { now })
    }

    func testPersonalRefreshCallsSubscriptionAndBudgetWithBearerAuth() async throws {
        let subscriptionBody = #"{"plan_name": "Pro", "vibe_payg_enabled": false}"#
        let budgetBody = #"{"vibe_budget": {"usage_percentage": 35.0, "initial_budget": 100.0, "reset_at": "2026-12-01T00:00:00Z"}}"#
        let http = RoutingHTTPClient { request in
            switch request.url.path {
            case "/v1/billing/subscription": return .json(subscriptionBody)
            case "/v1/billing/budget": return .json(budgetBody)
            default: return .json("{}", status: 404)
            }
        }
        let runtime = try personalRuntime(http: http)
        let snapshot = try await runtime.refresh().get()

        XCTAssertEqual(http.requests.count, 2)
        XCTAssertTrue(http.requests.allSatisfy { $0.method == "GET" })
        for request in http.requests {
            XCTAssertEqual(request.headers["Authorization"], "Bearer personal-key")
            XCTAssertEqual(request.headers["Accept"], "application/json")
            XCTAssertNil(request.headers["x-api-key"], "personal calls do not send x-api-key")
            XCTAssertEqual(request.url.host, "api.mistral.ai")
        }

        XCTAssertEqual(snapshot.plan, "Pro")
        XCTAssertEqual(snapshot.lines.count, 1)
        XCTAssertNil(snapshot.notice)
        guard case .progress(let label, let used, let limit, let format, let resetsAt, _) = snapshot.lines.first else {
            return XCTFail("expected Vibe plan progress metric")
        }
        XCTAssertEqual(label, "Vibe plan")
        XCTAssertEqual(used, 35.0, accuracy: 0.001)
        XCTAssertEqual(limit, 100.0, accuracy: 0.001)
        XCTAssertEqual(format, .percent)
        XCTAssertEqual(resetsAt, CairnISO8601.date(from: "2026-12-01T00:00:00Z"))

        let descriptors = runtime.widgetDescriptors
        XCTAssertEqual(descriptors.count, 1)
        XCTAssertEqual(descriptors.first?.key, "vibePlan")
        XCTAssertEqual(descriptors.first?.title, "Vibe Plan")
        XCTAssertEqual(descriptors.first?.metricLabel, "Vibe plan")
    }

    func testPersonalRefresh401FailsWithRefusedKey() async throws {
        let http = RoutingHTTPClient { request in
            if request.url.path == "/v1/billing/subscription" {
                return .json(#"{"message": "Unauthorized"}"#, status: 401)
            }
            return .json("{}", status: 200)
        }
        let runtime = try personalRuntime(http: http)
        let result = await runtime.refresh()
        guard case .failure(let failure) = result else { return XCTFail("401 must fail") }
        XCTAssertEqual(failure.kind, .refused)
        XCTAssertTrue(failure.message.hasPrefix("Mistral rejected the API key."))
    }

    func testPersonalRefreshBudget403PreservesPlanAndSetsNotice() async throws {
        let subscriptionBody = #"{"plan_name": "Pro"}"#
        let http = RoutingHTTPClient { request in
            switch request.url.path {
            case "/v1/billing/subscription": return .json(subscriptionBody)
            case "/v1/billing/budget": return .json(#"{"message": "Forbidden"}"#, status: 403)
            default: return .json("{}", status: 404)
            }
        }
        let runtime = try personalRuntime(http: http)
        let snapshot = try await runtime.refresh().get()
        XCTAssertEqual(snapshot.plan, "Pro")
        XCTAssertTrue(snapshot.lines.isEmpty)
        XCTAssertEqual(snapshot.notice, "This API key does not have permission to view Vibe usage.")
    }

    func testPersonalRefreshBudget404PreservesPlanAndSetsNotice() async throws {
        let subscriptionBody = #"{"plan_name": "Pro"}"#
        let http = RoutingHTTPClient { request in
            switch request.url.path {
            case "/v1/billing/subscription": return .json(subscriptionBody)
            case "/v1/billing/budget": return .json(#"{"message": "Not Found"}"#, status: 404)
            default: return .json("{}", status: 404)
            }
        }
        let runtime = try personalRuntime(http: http)
        let snapshot = try await runtime.refresh().get()
        XCTAssertEqual(snapshot.plan, "Pro")
        XCTAssertTrue(snapshot.lines.isEmpty)
        XCTAssertEqual(snapshot.notice, "Mistral reported no Vibe budget for this account.")
    }

    func testMistralModePersistence() throws {
        let defaults = isolatedDefaults()
        let store = AccountStore(defaults: defaults, vault: InMemoryCredentialVault())

        let enterpriseAccount = store.add(kind: .mistral, label: "Work Enterprise", credential: .apiKey("key-1"))
        XCTAssertEqual(enterpriseAccount.effectiveMistralMode, .enterprise)
        XCTAssertNil(enterpriseAccount.mistralMode)

        let personalAccount = store.add(
            kind: .mistral, label: "Personal Account", mistralMode: .personal, credential: .apiKey("key-2")
        )
        XCTAssertEqual(personalAccount.effectiveMistralMode, .personal)
        XCTAssertEqual(personalAccount.mistralMode, .personal)

        let reloadedStore = AccountStore(defaults: defaults, vault: InMemoryCredentialVault())
        let reloadedEnterprise = try XCTUnwrap(reloadedStore.accounts.first { $0.id == enterpriseAccount.id })
        let reloadedPersonal = try XCTUnwrap(reloadedStore.accounts.first { $0.id == personalAccount.id })

        XCTAssertEqual(reloadedEnterprise.effectiveMistralMode, .enterprise)
        XCTAssertEqual(reloadedPersonal.effectiveMistralMode, .personal)
        XCTAssertEqual(reloadedPersonal.mistralMode, .personal)

        reloadedStore.setMistralMode(reloadedPersonal.id, to: .enterprise)
        let editedStore = AccountStore(defaults: defaults, vault: InMemoryCredentialVault())
        let editedAccount = try XCTUnwrap(editedStore.accounts.first { $0.id == personalAccount.id })
        XCTAssertEqual(editedAccount.effectiveMistralMode, .enterprise)
    }

    func testLegacyAccountWithoutModeDefaultsToEnterprise() throws {
        let legacyJSON = #"""
        {
          "id": "11111111-2222-3333-4444-555555555555",
          "kind": "mistral",
          "label": "Legacy Mistral",
          "addedAt": 1000
        }
        """#
        let account = try JSONDecoder().decode(Account.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(account.mistralMode)
        XCTAssertEqual(account.effectiveMistralMode, .enterprise)
    }
}
