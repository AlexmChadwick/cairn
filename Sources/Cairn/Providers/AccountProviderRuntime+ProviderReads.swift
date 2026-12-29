import Foundation

extension AccountProviderRuntime {
    func refreshCodex(_ credential: AccountCredential) async throws -> ProviderUsage {
        let (tokens, response) = try await authorizedRead(credential, grant: CodexLogin.refresh) { tokens in
            try await CodexUsageClient(http: http).fetchUsage(accessToken: tokens.accessToken, accountID: tokens.extras["chatgpt_account_id"])
        }
        let accountID = tokens.extras["chatgpt_account_id"]
        let resetCredits = await codexResetCredits(after: response, accessToken: tokens.accessToken, accountID: accountID)
        var usage = try CodexUsageMapper.mapUsageResponse(response, resetCredits: resetCredits, now: now())
        let countsSource = CodexHistorySource(
            client: CodexUsageClient(http: http), accessToken: tokens.accessToken, chatGPTAccountID: accountID,
            cardID: account.cardID, report: .counts
        )
        let planType = ProviderParse.jsonObject(response.body)?["plan_type"] as? String
        if let report = CodexHistorySource.Report.workspaceCredits(for: planType) {
            var creditsSource = countsSource
            creditsSource.report = report
            async let counted = refreshHistory(using: countsSource)
            let credits = await refreshHistory(using: creditsSource, ledger: codexCreditsLedger)
            usage.history = await counted.map { CodexUsageReports.combining($0, with: credits) }
        } else {
            usage.history = await refreshHistory(using: countsSource)
        }
        return usage
    }

    func refreshCopilot(_ credential: AccountCredential) async throws -> ProviderUsage {
        if let organization = account.organization {
            guard case .apiKey(let token) = credential else { throw ProviderError.invalidResponse }
            return ProviderUsage(plan: nil, lines: try await CopilotUsageClient(http: http).organizationUsage(organization, token: token))
        }
        guard case .oauth(let tokens) = credential else { throw ProviderError.invalidResponse }
        let response = try await CopilotUsageClient(http: http).fetchUsage(token: tokens.accessToken, domain: GitHubDomain(saved: account.domain))
        try ProviderError.requireSuccess(response, kind: .copilot)
        return try CopilotUsageMapper.map(response)
    }

    func refreshDevin(_ credential: AccountCredential) async throws -> ProviderUsage {
        guard case .oauth(let tokens) = credential else { throw ProviderError.invalidResponse }
        let response = try await DevinUsageClient(http: http).fetchUserStatus(tokens)
        try ProviderError.requireSuccess(response, kind: .devin)
        return try DevinUsageMapper.map(response.body)
    }

    /// Kagi's session token is not a renewable credential: Kagi serves no token endpoint, so an
    /// expired Session Link is reported to the user, never renewed in the background.
    func refreshKagi(_ credential: AccountCredential) async throws -> ProviderUsage {
        guard case .apiKey(let token) = credential else { throw ProviderError.invalidResponse }
        guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw refusedCredential }
        let response = try await KagiUsageClient(http: http).fetchBilling(token: token)
        // A 302 to /signin is the expired session. A 429, including a 403 that carries Retry-After,
        // stays a rate limit and does not ask for a new link.
        if KagiSignIn.isSignedOut(response) || ProviderError.isAuthFailure(response) {
            throw ProviderError.keyRejected(KagiUsageMapper.signedOutMessage)
        }
        guard (200..<300).contains(response.statusCode) else { throw ProviderError.failed(response) }
        guard let html = String(data: response.body, encoding: .utf8) else { throw ProviderError.invalidResponse }
        return try KagiUsageMapper.mapBilling(html)
    }

    func refreshGrok(_ credential: AccountCredential) async throws -> ProviderUsage {
        let client = GrokUsageClient(httpClient: http)
        let (tokens, usage) = try await authorizedRead(credential, grant: GrokLogin.refresh) { tokens in
            try await client.fetchCreditsConfig(accessToken: tokens.accessToken)
        }
        let mapped = try GrokUsageMapper.mapCreditsConfig(usage)
        if planRead.isDue(at: now()) {
            let settings = try? await client.fetchSettings(accessToken: tokens.accessToken)
            planRead.record(settings.flatMap(GrokUsageMapper.planName(from:)), at: now())
        }
        return ProviderUsage(plan: planRead.value, lines: mapped.lines, notice: mapped.notice)
    }

    func refreshMuse(_ credential: AccountCredential) async throws -> ProviderUsage {
        guard case .oauth(let tokens) = credential else { throw ProviderError.invalidResponse }
        let account = try await MuseUsageClient(http: http).account(token: tokens.accessToken)
        let usage = try MuseUsageMapper.map(account, lastKnown: museLastKnown, now: now())
        museLastKnown = usage.lines
        return usage
    }

    func refreshCursor(_ credential: AccountCredential) async throws -> ProviderUsage {
        var tokens = try await cursorTokens(credential)
        let client = CursorUsageClient(http: http)
        var usageResponse = try await client.fetchUsage(accessToken: tokens.accessToken)
        if ProviderError.isAuthFailure(usageResponse) {
            tokens = try await refreshCursorTokens(tokens)
            usageResponse = try await client.fetchUsage(accessToken: tokens.accessToken)
        }
        let usage = try ProviderError.requireSuccessJSON(usageResponse, kind: .cursor)
        return try await cursorUsage(usage, client: client, accessToken: tokens.accessToken)
    }

    /// Antigravity's usage read with the sign-in renewed once on a 401, the way `authorizedRead` does it
    /// for one response: a second 401 is the expired sign-in.
    func refreshAntigravity(_ credential: AccountCredential) async throws -> ProviderUsage {
        let tokens = try await freshTokens(credential, grant: AntigravityLogin.refresh)
        do {
            return try await antigravityUsage(token: tokens.accessToken)
        } catch is AntigravityUsageClient.TokenRefused {
            AppLog.debug(.auth, "\(account.cardID) usage read unauthorized; renewing the sign-in once")
            let renewed = try await renewedTokens(tokens, grant: AntigravityLogin.refresh)
            do {
                return try await antigravityUsage(token: renewed.accessToken)
            } catch is AntigravityUsageClient.TokenRefused {
                throw ProviderError.signInExpired(.antigravity)
            }
        }
    }

    private func antigravityUsage(token: String) async throws -> ProviderUsage {
        let client = AntigravityUsageClient(http: http)
        if planBodyRead.isDue(at: now()), let codeAssist = try? await client.loadCodeAssist(token: token) {
            planBodyRead.record(codeAssist, at: now())
        }
        let codeAssist = planBodyRead.value
        let bodies = try await client.quotaSummary(
            token: token,
            project: codeAssist.flatMap(AntigravityUsageMapper.parseProject)
        )
        guard let lines = AntigravityUsageMapper.parseQuotaSummaries(bodies) else { throw ProviderError.invalidResponse }
        return ProviderUsage(plan: codeAssist.flatMap(AntigravityUsageMapper.parseLoadCodeAssistPlan), lines: lines)
    }

    func refreshOllama(_ credential: AccountCredential) async throws -> ProviderUsage {
        guard case .apiKey(let key) = credential else { throw ProviderError.invalidResponse }
        let client = OllamaUsageClient(http: http)
        let balance = try await client.fetchBalance(apiKey: key)
        try ProviderError.requireSuccess(balance, kind: .ollama)
        if planBodyRead.isDue(at: now()) {
            planBodyRead.record(successBody(try? await client.fetchAccount(apiKey: key)), at: now())
        }
        var usage = try OllamaUsageMapper.map(balanceBody: balance.body, accountBody: planBodyRead.value)
        usage.history = await refreshHistory(using: OllamaHistorySource(client: client, apiKey: key, accountID: account.cardID))
        return usage
    }

    func refreshOpenCode(_ credential: AccountCredential) async throws -> ProviderUsage {
        guard case .apiKey(let key) = credential else { throw ProviderError.invalidResponse }
        let response = try await OpenCodeUsageClient(http: http).fetchUsage(apiKey: key)
        if response.statusCode == 403, OpenCodeUsageMapper.errorType(in: response) == "EntitlementError" {
            throw ProviderError.unavailable("No OpenCode Go subscription on this account.")
        }
        try ProviderError.requireSuccess(response, kind: .opencodeGo)
        return ProviderUsage(plan: OpenCodeUsageMapper.plan, lines: try OpenCodeUsageMapper.meterLines(response))
    }

    func refreshZAI(_ credential: AccountCredential) async throws -> ProviderUsage {
        guard case .apiKey(let key) = credential else { throw ProviderError.invalidResponse }
        let client = ZAIUsageClient(http: http)
        let quota = try await client.fetchQuota(apiKey: key)
        try ProviderError.requireSuccess(quota, kind: .zai)
        if planBodyRead.isDue(at: now()) {
            planBodyRead.record(successBody(try? await client.fetchSubscription(apiKey: key)), at: now())
        }
        var usage = try ZAIUsageMapper.map(quotaBody: quota.body, subscriptionBody: planBodyRead.value)
        if let resets = await zaiResets(apiKey: key) {
            usage.lines.append(ZAIResetsMapper.line(resets))
        }
        return usage
    }

    /// The month's usage and its cap, plus the rate-limit ceiling, from the Admin API (read-only):
    /// none of the endpoints that change the organization's settings is called. The organization may
    /// only be read with the organization admin key a Mistral Enterprise admin stores in the
    /// Keychain; without a key of its own the account stays inactive, and a blank one reads nothing.
    /// The organization's spend limit and rate limit change rarely, so each is read once an hour; a
    /// failed one of those reads leaves the spend without its bar until the next one succeeds.
    func refreshMistral(_ credential: AccountCredential) async throws -> ProviderUsage {
        guard case .apiKey(let key) = credential else { throw ProviderError.invalidResponse }
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw refusedCredential }
        if account.effectiveMistralMode == .personal {
            return try await refreshMistralPersonal(apiKey: key)
        }
        let client = MistralUsageClient(http: http)
        let usage = try await client.fetchUsage(apiKey: key, now: now())
        try ProviderError.requireSuccess(usage, kind: .mistral)
        if mistralSpendLimitRead.isDue(at: now()) {
            mistralSpendLimitRead.record(successBody(try? await client.fetchSpendLimit(apiKey: key)), at: now())
        }
        if mistralRateLimitRead.isDue(at: now()) {
            mistralRateLimitRead.record(successBody(try? await client.fetchRateLimit(apiKey: key)), at: now())
        }
        return try MistralUsageMapper.map(
            usageBody: usage.body,
            spendLimitBody: mistralSpendLimitRead.value,
            rateLimitBody: mistralRateLimitRead.value
        )
    }

    private func refreshMistralPersonal(apiKey: String) async throws -> ProviderUsage {
        let client = MistralUsageClient(http: http)
        async let subscriptionCall = client.fetchSubscription(apiKey: apiKey)
        async let budgetCall = client.fetchBudget(apiKey: apiKey)
        let (subscriptionResponse, budgetResponse) = try await (subscriptionCall, budgetCall)
        return try MistralUsageMapper.mapPersonal(
            subscriptionResponse: subscriptionResponse,
            budgetResponse: budgetResponse
        )
    }

    private func successBody(_ response: HTTPResponse?) -> Data? {
        guard let response, (200..<300).contains(response.statusCode) else { return nil }
        return response.body
    }
}
