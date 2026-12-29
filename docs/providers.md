# Providers

How each provider signs in and what its card shows. The credential each one needs, and the Keychain
item Cairn reads it from, are in [Provider setup](provider-setup.md).

- Every value comes from the provider’s API. The one estimate is ChatGPT’s credits, at 4¢ each.
- Cairn computes no spend from logs and applies no model pricing. A metric the provider does not
  report stays hidden.
- Time ranges (Today, Yesterday, This Week, and the like) always show, at 0 when the provider
  reports nothing.
- Balances show even at `$0 left`.
- Extra Usage shows while the provider has it on, even at `$0`, and hides while it is off.

| Provider | Sign-in | Card shows |
|---|---|---|
| Claude | Browser (claude.ai OAuth) | Session, Weekly, Sonnet, Fable, Extra Usage, Rate Limit Resets |
| ChatGPT | Browser (OpenAI OAuth), with a device-code fallback | Session, Weekly, Spark, Spark Weekly, Extra Usage, Credit Limit, Rate Limit Resets, Today, Yesterday, Last 30 Days |
| Cursor | Browser (cursor.com) | Total Usage, Cursor Models, Other Models, Extra Usage, Grok Bot, Requests, Credits, Today, Yesterday, Last 30 Days |
| Antigravity | Browser (Google OAuth) | Gemini 5h, Gemini, Argon, Claude 5h, Claude |
| Copilot | Device code (GitHub or GHE.com) | Credits, Extra Usage, Chat, Completions |
| Copilot organization | Organization and token | Org Credits, Org Spend |
| Devin | Browser (Windsurf), then a pasted token | Daily, Weekly, Extra Usage |
| Grok | Device code (xAI) | Weekly, Extra Usage |
| Kagi | Session Link, pasted once | Searches, Assistant, AI Usage, Account Balance, Plan |
| Kiro | Device code (Google, GitHub, or AWS Builder ID) | Credits, Bonus Credits, Extra Usage, Plan |
| Muse Code | Device code (Meta) | Session, Weekly |
| Ollama | API key | Session, Weekly, Monthly, Extra Usage, Today, Yesterday, Last 30 Days, Requests |
| OpenCode | API key | Session, Weekly, Monthly |
| OpenRouter | Management API key, or a standard API key | Balance, Today, Yesterday, This Week, This Month, Prior 30 Days, Key Limit, Budget, Free Requests |
| Z.ai | API key | Session, Weekly, Web Searches, Rate Limit Resets |
| Mistral | Admin API key (default) or personal API key (Beta) | Monthly Spend, Rate Limit (Enterprise); Vibe plan, Plan (Personal) |

## What you grant

Each OAuth sign-in asks for the least the card needs. A refresh never asks for more than the sign-in
did. The token is stored in the app’s Keychain.

| Provider | Scopes requested | Notes |
|---|---|---|
| Claude | `user:profile` | The token cannot run inference, create API keys, or reach Claude Code sessions, MCP servers, or uploads. |
| ChatGPT | `openid profile email offline_access` | Plain OpenID Connect. The email names the account. |
| Cursor | none | Cursor’s sign-in returns a dashboard session with no scopes. |
| Antigravity | `cloud-platform`, `userinfo.email` | Google’s quota API requires `cloud-platform`. |
| Copilot | `read:user` | The same scope Copilot’s own sign-in asks for. Cairn uses the token to read your login and your quota. Whether that quota read works with no scope at all is unverified. |
| Copilot organization | none; you create the token | A fine-grained personal access token with Organization permissions, Administration, Read-only, from an organization owner or billing manager. |
| Devin | `openid profile email` | Cairn trades the token for the account’s API key, the same key Windsurf’s editor plugins use. |
| Grok | `openid email offline_access grok-cli:access` | Cairn doesn’t ask for `api:access`, which would let the token run Grok models. |
| Kagi | none; you paste a Session Link | The pasted token is sent as the `kagi_session` cookie. That cookie is a full Kagi session, not a scoped key. It is stored in the app’s Keychain and sent only to kagi.com. Your Kagi password is never asked for. |
| Kiro | Google and GitHub: none. Builder ID: `codewhisperer:analysis` | kiro-cli also asks for `codewhisperer:completions` and `codewhisperer:conversations`, which Cairn doesn’t use. Cairn only reads usage with the token. |
| Muse Code | none | Meta’s device sign-in takes no scopes. The usage read also returns the account’s Model API key, which Cairn never reads or stores. |

A narrower grant applies the next time you add an account. To get it for an existing account, remove
the account and add it again. Claude is the exception: a refreshed Claude token carries only
`user:profile`.

Spending a Claude reset with a `user:profile`-only sign-in is untested. If Anthropic refuses it, the
resets popover says so, and you can spend the reset in Claude Code instead.

## Claude

- Sign in through claude.ai in your browser. If the browser shows a code instead of returning to the
  app, paste it into the sheet.
- The card reads the plan (Pro, Max, or Ultra) once an hour. Ultra has no 5-hour limit, so it has no
  Session row.
- Extra Usage shows spend against the monthly limit, or the amount spent when there is no limit, in
  the account’s billing currency. It hides while extra usage is off. On an Enterprise plan, where
  this is the whole monthly bill, the row reads Spend.
- **Limit Resets** counts the account’s rate-limit resets while **Claude Reset Grants** is on in
  [Settings](settings.md#claude). Click the count to see when each expires. Choose **Use**, then
  **Reset**, to spend one.
  HTTP diagnostics redact the organization ID in the reset request path.

## ChatGPT

- Sign in through OpenAI in your browser. If the app cannot listen on port 1455, it offers a device
  code instead.
- The command line calls this provider `codex`.
- Extra Usage shows your credits in dollars, at 4¢ a credit, even at `$0`. It hides while ChatGPT
  reports credits off.
- Rate-limit resets work like Claude’s.
- Credit Limit shows the credits a workspace lets you spend and when that resets. It shows only when
  the workspace sets one.
- Spark and Spark Weekly come from the spark rate limit that carries a session or weekly window.
  A spark entry with no window does not hide one that has them.

Today, Yesterday, and Last 30 Days show the text tokens ChatGPT counted per UTC day, from the
reports behind the Codex app’s Analytics view. ChatGPT reports no dollar amount for them.

The card reads these reports once an hour and at the start of a UTC day. If today’s or
yesterday’s counts can’t be read, that range reads 0, and Last 30 Days still includes the older
days.

## Cursor

- Sign in through cursor.com in your browser.
- Extra Usage is on-demand usage and resets with the billing cycle. It hides when on-demand usage is
  off (no spend limit, or a $0 one). When the limit is the team’s shared pool and not yours, the row
  reads Team Spend.
- Credits reads `$0 left` when Cursor reports none.

Today, Yesterday, and Last 30 Days show what Cursor charged and the tokens it reported, from the
usage history on Cursor’s Usage page. The charge counts only on-demand usage. Included usage and
errored or free requests count as $0. Tokens count every event.

How the history is read:

- One local day at a time, at most 4 days at once and for at most 20 seconds per refresh.
- Today and yesterday on every refresh. An older day until one read of it succeeds.
- Days are kept in memory, so the first refresh after a launch reads all 30 days again.
- A failed day adds nothing to a range.
- If Cursor rate-limits a read, the retry waits for its Retry-After, or an hour.

## Antigravity

- Sign in with Google in your browser. Add Account first asks you to confirm: Cairn signs in the way
  the Antigravity IDE does, and Google has limited accounts for this before.
- The card shows the Gemini and Claude pools (5-hour and weekly) and the Argon weekly window.
- Google may report one quota per model (such as `gemini-3.8-flash-high` or `claude-sonnet-4-6`)
  instead of one per pool. Then each pool’s row shows its most limited model in that window: Gemini
  models in the Gemini pool, and Claude, GPT-OSS, and other models in the Claude pool. A pool whose
  models name no window shows one row, titled Gemini or Claude, with no 5-hour or weekly period.
- The quota diagnostic logs the group count and fixed bucket and window categories. Argon skip warnings use fixed window categories.
- A remaining fraction below 0, down to -1, shows that pool as used up. A fraction below -1, or
  above 1 aside from a rounding hair, is left off that row instead of being shown as empty or full.
- If the project has no quota subscription, the card explains the access issue. If the project
  lookup failed, refresh again.

## Copilot

- Sign in with a GitHub device code. The sign-in first asks for a domain: leave it blank for
  github.com, or enter your company’s GitHub Enterprise address on GHE.com, such as
  `octocorp.ghe.com`. A pasted link works, and a bare name like `octocorp` means
  `octocorp.ghe.com`. Self-hosted GitHub Enterprise Server isn’t supported.
- A GHE.com sign-in checks your Copilot seat once and isn’t added without one. The account shows its
  domain on the dashboard and **Signed in at** its domain on its page. **Sign In Again…** keeps the
  domain.
- Extra Usage hides when the plan doesn’t allow it.
- On token-based billing, Credits shows the AI credits used as a share of the monthly allowance.
  When GitHub reports no allowance (a pooled or unlimited seat), the row shows **Credits Used** as a
  count instead.
- The usage diagnostic logs which known fields are present, billing flags, and the allowance category.

To see an organization’s billing, add it as its own account. Choose Copilot, then **Organization
Billing**, and enter the organization and a token from an owner or billing manager. The card shows
**Org Credits** (AI credits the organization used this month) and **Org Spend** (dollars billed
beyond the included pool).

## Devin

- Sign in on windsurf.com in your browser, then paste the token the page shows. The page mentions VS
  Code, but the token works here too.
- Extra Usage shows the balance whenever Windsurf reports one, even `$0 left`. Windsurf leaves out a
  zero balance, and then the row hides.
- A plan that hides its daily quota shows it in the Weekly row when the plan has no weekly quota.
- An account with no quota and no balance has nothing to show, and the card says so.

## Grok

- Sign in with an xAI device code.
- Weekly is the shared pool. Extra Usage shows the pay-as-you-go cap and hides when there is no cap
  or a $0 one.
- A team account has no personal quota. Its card shows the plan and says so.

## Kagi

- Kagi has no usage API. It declined a read-only consumption API in June 2025, and the public
  billing paths do not return JSON. Cairn reads [the billing page](https://kagi.com/settings/billing)
  with one GET. The token of the [Session Link](https://kagi.com/settings/user_details) you paste
  once is sent as Kagi’s `kagi_session` cookie. Only the token is stored, in the app’s Keychain.
  Your Kagi password is never asked for and never stored.
- Paste the Session Link copied from Settings → Account, or from the Control Center. It looks like
  `https://kagi.com/search` with a token query parameter, and may include extra parameters such as
  `&q=%s`. A bare token (with no `token=` prefix) works too. Paste the whole link, not your password.
- **Searches** shows this billing period’s searches. Trial is 100 and Starter is 300 a month, or
  3,600 for a yearly Starter term, when the page prints a count, no cap, and a price that names the
  term. Professional, Ultimate,
  Family, Duo, and Team include unlimited searches. Unlimited is the word Unlimited, with no bar
  and no invented cap. A count the page prints without a cap stays a count.
- **Assistant** shows this period’s Assistant interactions on Trial and Starter plans. A trial count
  with no cap stays a count: Kagi’s own pages disagree on that cap (50 AI-tool interactions in the
  FAQ, 100 on the plan page).
- **AI Usage** shows this period’s dollars against the pool the page prints, for Professional and
  above, including Family and Team.
- **Account Balance** shows prepaid credit whenever the page reports one. It is money you hold, not
  a usage cap.
- The plan’s name shows when the page prints it, and the meters reset at the next renewal, on the
  date the page reports. A date that is not a real calendar day is left off, so the meter does not
  reset on a rolled-forward day. Subscription months start on the signup date, not necessarily the 1st.
- When the daily table is the only searches figure, its total covers a calendar month, which may
  not be the billing period, so it shows as a plain count.
- A missing or rejected session is a redirect to Kagi sign-in (`/signin`, then the account host).
  Cairn stops at that redirect and asks you to paste a fresh Session Link. It does not follow the
  sign-in into OAuth. A rate limit asks Cairn to wait and does not ask for a new link. Kagi offers
  no renewal. The token and the billing page’s contents never appear in the app’s logs.

The signed-out redirect was checked without a session. Still unverified on a live signed-in page:
the exact labels and DOM of each plan, whether Professional prints a searches summary, the AI pool
versus a plan’s list price, and that the Session Link’s token equals the `kagi_session` cookie.

## Kiro

- Choose **Sign In with Google**, **Sign In with GitHub**, or **Sign In with AWS Builder ID**, then
  enter the device code on the page that opens. Pick the login your Kiro account uses. IAM Identity
  Center isn’t supported yet.
- Cairn keeps its own Kiro sign-in. It never reads kiro-cli’s or the Kiro IDE’s files, so Kiro
  doesn’t need to be installed, and signing out of Kiro doesn’t sign Cairn out.
- **Credits** shows this month’s plan credits against the plan’s limit, and when they reset.
- **Bonus Credits** shows active trial and bonus credits together. They have no monthly reset.
- **Extra Usage** shows overage credits while Kiro has overage on: against the cap when there is
  one, as a count when not. It hides while overage is off.
- The plan’s name shows as Kiro reports it, such as Pro+ or Power.
- Credit counts under 1,000 show up to two decimals without trailing zeros (4.10 shows as 4.1);
  larger values stay compact. Kiro’s own `/usage` calls the figure an estimate.
- The page that takes the sign-in code opens only on `kiro.dev`, `awsapps.com`, or
  `device.sso.<region>.amazonaws.com` over https. Any other host is refused, and Kiro requests never
  follow a redirect to another host, port, or to http.
- A grant field Kiro sends that is negative, not a number, or too large to add up, or a bonus list
  of the wrong type, is treated as a changed answer, not as zero.
- Kiro has no documented usage API. Cairn reads the same `GetUsageLimits` call the Kiro IDE makes.
  See [Kiro: how usage is read](providers/kiro.md).
- A refused token is renewed once. If Kiro refuses it again, the account asks you to sign in again.
  An account Kiro shows no usage for, or a suspended one, says so. The usage refusal warning logs the HTTP status.

## Muse Code

- Sign in with a Meta device code. The browser opens with the code filled in. The account takes the
  email Muse reports.
- The card shows the Muse Code plan, the 5-hour Session, and the Weekly limit.
- Muse reports no usage until the plan’s first prompt, so both limits read 0% until then.
- Muse leaves out usage while the 5-hour window is idle, so the card keeps the last values it read.
  A window whose reset has passed reads 0%.
- A Meta account without a Muse Code subscription has no quota, and the card says so.
- The sign-in has no renewal. When Meta stops accepting it, use **Sign In Again…**.

## Ollama

- Paste an API key from [ollama.com/settings/keys](https://ollama.com/settings/keys).
- The card shows the session, weekly, and monthly windows your plan has. A free plan has none of
  them, so its card shows Extra Usage and the usage rows below.
- Extra Usage shows purchased credits whenever Ollama reports them, even `$0 left`.
- The right-click menu adds an **API Keys** link.

Today, Yesterday, and Last 30 Days show Ollama’s usage per UTC day: its dollar value (what the
requests are worth, whether the plan or credits paid) and the input and output tokens. Requests
counts the last 30 days. A legacy plan reports only requests, so its card shows Requests alone.
When a day’s input and output counts do not add to a finite total, the whole read is left unused, so
one huge pair cannot turn the range into an infinite token count.

The card reads all 30 days after a launch, then today and yesterday once an hour and at the start of
a UTC day.

## OpenCode

- Paste an API key from the [OpenCode console](https://opencode.ai/console).
- The card shows the session, weekly, and monthly caps, and the plan (Go).

## OpenRouter

Paste a **Management** key from
[openrouter.ai/settings/management-keys](https://openrouter.ai/settings/management-keys) to see the
whole account.

- **Balance** is the credits you bought minus what you spent. It has no bar.
- Today, This Week, and This Month add up the spend of every standard key in your default workspace,
  disabled and expired keys included.
- Yesterday and Prior 30 Days come from OpenRouter’s activity, which covers the 30 UTC days before
  today. The card reads all 30 days after a launch, then yesterday once an hour. Cached tokens above
  the prompt, or reasoning tokens above the completion, leave that remainder at zero, so a day never
  carries a negative count.
- A Management key scoped to one workspace has no Balance, and its ranges add up that workspace’s
  keys.
- Spend through your own provider keys (BYOK) never counts toward the credit spend.

A standard API key shows its own spend: Today, This Week, This Month, **Key Limit** when the key has
a limit, **Budget** when a guardrail or workspace budget applies, and **Free Requests** for the UTC
day. It has no Balance, and its Yesterday and Prior 30 Days read $0. A daily, weekly, or monthly
limit resets at midnight UTC, and weeks start on Monday.

The right-click menu adds a **Credits** link.

## Z.ai

- Paste an API key from the [Z.ai key list](https://z.ai/manage-apikey/apikey-list).
- The card shows the GLM Coding Plan session and weekly windows and the web-search quota.
- A key without a GLM Coding Plan has no quota, and the card says so.
- **Limit Resets** counts the banked Session and Weekly resets. Click the count to see them by window.
  **Use** spends the earliest of a window.
- The right-click menu adds an **API Keys** link.

## Mistral

Mistral supports two account modes in Cairn: the default Enterprise organization admin mode, and an opt-in Personal account (Beta) mode. See [Mistral: how usage is read](providers/mistral.md).

### Enterprise organization mode (default)

- Mistral’s documented usage source is the Admin API, which is organization-admin scoped and
  Enterprise-only. It needs an organization admin API key from a Mistral Enterprise organization; a
  standard La Plateforme key has no documented usage endpoint, and no end-user Le Chat login exposes
  usage. Add Account does not save the account until one read with that key succeeds. A blank key
  on an account that already exists is not sent. The key is stored in your Keychain.
- The card reads three endpoints, `GET` only: no endpoint that changes the organization’s settings is
  ever called. The reads authenticate with the `x-api-key` header the Admin API’s usage-metrics page
  documents; the generated OpenAPI reference also shows `Authorization: Bearer` for the same calls, so
  the auth header is the first thing to check if the API refuses one of them.
  - `GET /v1/admin/usage?month=&year=`: the running month’s cost and its consumption by category
    (chat, completion, ocr, audio, connectors, libraries_api, fine_tuning, vibe_usage), in the
    organization’s billing currency. No `workspace_id` is sent, so the read is organization-wide.
  - `GET /v1/admin/spend-limit`: the organization’s spend cap, read once an hour.
  - `GET /v1/admin/rate-limit`: the organization’s requests-per-second ceiling, read once an hour.
- **Monthly Spend** shows this month’s cost against the spend limit, or the amount spent when there is
  no limit. It resets with the month. A month with no cost reads zero in the billing currency.
- **Rate Limit** is a badge with the organization’s requests-per-second cap. The Admin API reports caps
  without consumption figures, so there is no bar to draw; the per-model token caps it also reports
  are not mapped.
- Not supported unless a real source appears: Le Chat consumer usage, per-workspace breakdowns, and
  the Admin API’s Le Chat and Vibe Code analytics reports (also admin-scoped).

### Personal account mode (Beta)

- An opt-in mode selected when adding a Mistral account (or on the account’s details page).
- Paste your personal Mistral API key from [console.mistral.ai](https://console.mistral.ai). The key
  is stored in Cairn’s Keychain items. Cairn never accesses Vibe’s or any other tool’s local files or
  credentials.
- The card reads billing endpoints with `Authorization: Bearer`:
  - `GET /v1/billing/subscription`: reads the plan name.
  - `GET /v1/billing/budget`: reads the Vibe monthly allowance percentage and reset timestamp.
- **Plan badge** displays the plan name (for example, "Pro").
- **Vibe plan** displays usage percentage against your monthly allowance with the reset time. If budget
  data is unavailable or permission is denied, the plan displays with a friendly explanatory note.
- This mode uses the same billing endpoints as Mistral’s Vibe CLI. These endpoints are undocumented and
  may stop working if Mistral changes them.

### Non-admin keys and rate-limit headers

Research into whether a standard, non-admin key exposes usage.

- A standard API key has no documented usage endpoint in Mistral’s documentation.
- `GET /v1/models` lists models, but the official docs do not document rate-limit headers on that call.
- Third-party reports describe `x-ratelimit-limit-req-minute`, `x-ratelimit-remaining-req-minute`,
  `x-ratelimit-limit-tokens-minute`, and `x-ratelimit-remaining-tokens-minute` response headers on
  `POST /v1/chat/completions`, plus `Retry-After` on 429s. They are undocumented, observed only on the
  inference endpoint, and unreadable without spending quota, so this app will not call inference just
  to read them. A `GET /v1/models` probe is the cheap call that would settle whether such headers
  appear there; no public reference says they do. Sending that probe against a live account is left to
  whoever holds a key.
- `GET /v1/billing/subscription` and `GET /v1/billing/budget` are used by Mistral’s Vibe CLI and are
  now supported in Cairn under the opt-in Personal account (Beta) mode. See
  [Mistral: how usage is read](providers/mistral.md).

## Errors

A warning icon next to an account means the last refresh failed, or the provider has no usage to
report. The account’s right-click menu starts with the reason.

- **Sign-in expired.** Use **Sign In Again…** on the account’s page.
- **Rejected the API key.** Use **Replace API Key…** on the account’s page.
- **Rate limited** and HTTP errors clear on a later refresh. See [Refreshing](refreshing.md).
- Accounts from a CLIProxyAPI hub have their own messages. See
  [CLIProxyAPI hubs](cliproxyapi.md#when-something-goes-wrong).
