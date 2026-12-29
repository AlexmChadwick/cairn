# Kiro: how usage is read

Research notes for the [Kiro provider](../providers.md#kiro), gathered on November 11, 2026. Kiro is
Amazon’s AI IDE and command line tool ([kiro.dev](https://kiro.dev)).

## What Cairn does

- **Sign-in:** Cairn runs its own sign-in from the Accounts screen. It never reads kiro-cli’s
  database (`~/Library/Application Support/kiro-cli/data.sqlite3`), the IDE’s token cache
  (`~/.aws/sso/cache/kiro-auth-token.json`), or any other Kiro file. AGENTS.md forbids reading
  another tool’s credentials.
  - Google and GitHub use Kiro’s device sign-in at `https://prod.us-east-1.auth.desktop.kiro.dev`.
  - AWS Builder ID uses AWS SSO-OIDC device authorization at `https://oidc.us-east-1.amazonaws.com`.
- **Usage:** one `GetUsageLimits` call per refresh. It is the same call the Kiro IDE and kiro-cli
  make for `/usage`.
- **Sign-in page:** The page that takes the sign-in code opens only on `kiro.dev`, `awsapps.com`, or
  `device.sso.<region>.amazonaws.com` over https. Any other host is refused. Kiro requests never follow
  a redirect to another host, port, or to http.
- **Renewal:** Google and GitHub renew at the sign-in service. Builder ID renews at SSO-OIDC with
  the client Cairn registered at sign-in.

## Display

Credit counts under 1,000 show up to two decimals without trailing zeros (4.10 shows as 4.1); larger
values stay compact. Kiro’s own `/usage` calls the figure an estimate. A grant field Kiro sends that is
negative, not a number, or too large to add up, or a `bonuses` or `freeTrialInfo` of the wrong type, is treated as a changed answer, not as zero.

## Sources

### Documented by Amazon

- [Billing](https://kiro.dev/docs/billing/): the plans and their monthly credits (Free 50, Pro 1,000,
  Pro+ 2,000, Pro Max 5,000, Power 10,000), plus Student (1,000, seen on a live account as `KIRO STUDENT`), the reset each billing cycle, and the 500 trial credits
  that come with a first paid upgrade and expire after 12 months.
- [Add-on credits](https://kiro.dev/docs/billing/add-on-credits/): $0.04 a credit, used after plan
  credits, with a 12-month expiry. The old overages page now sends you here.
- [Enterprise billing](https://kiro.dev/docs/enterprise/billing/): overage is opt-in.
- [Slash commands](https://kiro.dev/docs/reference/slash-commands/): `/usage` shows credits, with no
  documented flags or JSON output.
- [CLI commands](https://kiro.dev/docs/reference/cli-commands/): `kiro-cli login` supports Google,
  GitHub, Builder ID, and IAM Identity Center, with a device flow for each.
- [AWS SSO-OIDC API](https://docs.aws.amazon.com/singlesignon/latest/OIDCAPIReference/Welcome.html):
  `RegisterClient`, `StartDeviceAuthorization`, and `CreateToken`.

### Reverse engineered by open-source projects

- [steipete/CodexBar](https://github.com/steipete/CodexBar/blob/main/Sources/CodexBarCore/Providers/Kiro/KiroUsageLimitsAPI.swift):
  the AWS JSON form of `GetUsageLimits`, with a recorded response in its tests. Cairn sends this
  form.
- [kirodotdev/KiroCrew](https://github.com/kirodotdev/KiroCrew/tree/HEAD/src/kiro_crew/auth) (Amazon’s
  own GitHub organization): the social device sign-in, Builder ID, and renewal. It says the social
  device flow was tested end to end with a real Google login.
- [hj01857655/kiro-account-manager](https://github.com/hj01857655/kiro-account-manager/tree/HEAD/docs/Kiro-1.4.5/re)
  and [hj01857655/Kiro-Go](https://github.com/hj01857655/Kiro-Go/blob/HEAD/proxy/kiro_api.go): the
  IDE’s own call, response fields, and error types.
- [opgginc/opencode-bar](https://github.com/opgginc/opencode-bar/blob/HEAD/CopilotMonitor/CopilotMonitor/Providers/KiroProvider.swift)
  and [lidge-jun/opencodex](https://github.com/lidge-jun/opencodex/blob/HEAD/src/providers/kiro-usage.ts):
  other forms of the same call.

## The usage call

```
POST https://codewhisperer.us-east-1.amazonaws.com/     (EU profiles: https://q.eu-central-1.amazonaws.com/)
Authorization: Bearer <access token>
Content-Type: application/x-amz-json-1.0
X-Amz-Target: AmazonCodeWhispererService.GetUsageLimits
X-Kiro-Idp: Google | Github | BuilderId

{"profileArn": "arn:aws:codewhisperer:us-east-1:<account>:profile/<id>"}   ({} with no profile)
```

- The region comes from the profile ARN. Cairn refuses any region it has no host for, so a token
  never goes to an unknown host.
- The current IDE sends the same operation to `https://management.<region>.kiro.dev`. The
  amazonaws.com host still worked for CodexBar in fall 2026. If it stops, that host is next.

### Response fields Cairn reads

| Field | Use |
|---|---|
| `usageBreakdownList[]` with `resourceType: "CREDIT"` | The one metered resource. |
| `usageLimitWithPrecision` (else `usageLimit`) | The plan’s monthly credits. |
| `currentUsageWithPrecision` (else `currentUsage`) | Credits used, including overage. |
| `currentOveragesWithPrecision` (else `currentOverages`) | Overage credits. Plan usage is usage less overage. |
| `overageCapWithPrecision` (else `overageCap`) | The overage cap, in credits. |
| `overageConfiguration.overageStatus` | `ENABLED` or `DISABLED`. |
| `freeTrialInfo` and `bonuses[]` | Trial and bonus grants, each with its own usage and limit. Only active ones count. |
| `nextDateReset` (per breakdown, else top level) | The reset date: epoch seconds, sometimes ISO 8601 text. |
| `subscriptionInfo.subscriptionTitle` | The plan, such as `KIRO PRO+`, shown as `Pro+`. |
| `userInfo.email`, `userInfo.userId` | Name the account when it is added. |

### Errors

- A stale or revoked token is a 401, or a 403 (sometimes a 400) with `AccessDeniedException` or
  "The bearer token included in the request is invalid". Cairn renews once, then asks you to sign
  in again.
- A 403 with `reason: FEATURE_NOT_SUPPORTED` means Kiro shows no usage for the account.
  `TEMPORARILY_SUSPENDED` is a suspended account. Neither renews the sign-in.
- 429 `ThrottlingException` is a rate limit.

## Not covered

- IAM Identity Center and external identity providers. They need an organization’s start URL and
  region, and their profile ARN comes from `ListAvailableProfiles`.
- `ksk_` API keys. Nobody has shown that `GetUsageLimits` accepts one.
- Spend in dollars. Kiro reports `overageCharges`, but Cairn shows overage in credits, the unit Kiro
  meters.

## Open questions

- Whether a Builder ID token with no profile ARN reads usage everywhere. CodexBar sends `{}` without
  trouble. One project reports `Invalid profileArn.` on the newer host.
- Whether bonus spend is counted inside `currentUsage`. Cairn stops the plan’s Credits at its limit
  when bonus grants exist, so the extra shows on Bonus Credits.
- Whether individual plans still have overage now that add-on credits exist.
