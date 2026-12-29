# Provider setup

How to add each account, what you give Cairn, and where Cairn reads that credential back from.

Open **Accounts** and choose **Add Account**. Cairn does not look for credentials in other apps' files, Keychain items, databases, or environment variables. The one exception is [Import from OpenUsage](import-from-openusage.md), and only after you click **Import** on its preview.

When a sign-in succeeds, Cairn stores the credential as a generic password in its own Keychain service, `com.alexmchadwick.cairn.accounts`. The item's account name is the account id. Every refresh reads that item and then calls the provider. **Remove Account…** deletes the item. **Sign In Again…**, **Replace API Key…**, **Replace Session Link…**, or **Replace Token…** replaces it after one successful read, and keeps the old credential if the new one is refused.

A [CLIProxyAPI hub](cliproxyapi.md)'s management key is a separate item in `com.alexmchadwick.cairn.cliproxy-hubs`, deleted with the hub. Accounts mirrored from a hub have no token of their own. Cairn reads their usage through the hub.

What each card shows, and the rules for hiding a row, are in [Providers](providers.md).

## Claude

Sign in through claude.ai in the browser. If the browser shows a code instead of returning to the app, paste it into the sheet.

Cairn asks for the `user:profile` scope. The token is stored in Cairn's Keychain. Usage is read from `api.anthropic.com`.

## ChatGPT

Sign in through OpenAI in the browser. The callback listens on port 1455. If that port is unavailable, the sheet offers a device code instead.

Cairn asks for `openid`, `profile`, `email`, and `offline_access`. The token is stored in Cairn's Keychain. Usage, credits, and the daily token reports are read from `chatgpt.com`. The command line calls this provider `codex`.

## Cursor

Sign in through cursor.com in the browser. Cursor's sign-in returns a dashboard session and does not ask for OAuth scopes.

The access token and refresh token are stored in Cairn's Keychain. Usage is read from `api2.cursor.sh` and `cursor.com`.

## Antigravity

Sign in with Google in the browser. The callback listens on port 51121.

Cairn asks for Google's `cloud-platform` and `userinfo.email` scopes. The token is stored in Cairn's Keychain. Quotas are read from Google's Cloud Code endpoints (`cloudcode-pa.googleapis.com` and `daily-cloudcode-pa.googleapis.com`).

## Copilot

A personal seat uses a GitHub device code. The sheet first asks for a domain. Leave it blank for github.com, or enter a GitHub Enterprise Cloud address on GHE.com, such as `octocorp.ghe.com`. A pasted link works, and a bare name such as `octocorp` means `octocorp.ghe.com`. GitHub Enterprise Server is not supported. A GHE.com sign-in checks the Copilot seat once and is not added without one. **Sign In Again…** keeps the domain.

The device sign-in requests `read:user`, stores the token in Cairn's Keychain, and uses it to read your GitHub login and your Copilot quota, from `api.github.com` or from `api.<name>.ghe.com`.

Organization billing is a second account. Choose **Organization Billing**, enter the organization, and paste a fine-grained personal access token from an organization owner or billing manager, with Organization permissions, Administration, Read-only. You create that token yourself. Cairn stores it in its Keychain and reads `api.github.com` for that organization's AI credit usage. That read is github.com only.

## Devin

Sign in on windsurf.com. The page shows a token. Paste that token, or a Windsurf API key, into the sheet. The page token is valid for about 5 minutes.

Cairn asks the page for `openid`, `profile`, and `email`. A page token is exchanged for the account's API key, the same kind of key Windsurf's editor plugins use. A paste that the exchange refuses is stored as an API key. Either way the credential is in Cairn's Keychain. Usage is read from `server.codeium.com`, or from the HTTPS API server the exchange returns.

## Grok

Sign in with an xAI device code.

Cairn asks for `openid`, `email`, `offline_access`, and `grok-cli:access`. It does not ask for `api:access`. The token is stored in Cairn's Keychain. Usage is read from `cli-chat-proxy.grok.com`.

## Kagi

Kagi has no usage API. Paste a Session Link from Kagi Settings, Account, or the Control Center. The link must be `https` on exactly `kagi.com` and carry a `token` query parameter. Extra parameters are fine. A bare token, with no `token=` prefix, also works. An `http` link, a lookalike host, or a paste that is only `token=` is refused. Do not paste your Kagi password.

Cairn stores only the token, in its Keychain. Each refresh sends it as the `kagi_session` cookie on one GET of `https://kagi.com/settings/billing`. The cookie is a full Kagi session, not a scoped key. Redirects that leave `kagi.com`, including the sign-in host, are not followed. There is no renewal. When Kagi rejects the session, paste a new Session Link with **Replace Session Link…**.

## Kiro

Choose **Sign In with Google**, **Sign In with GitHub**, or **Sign In with AWS Builder ID**, then enter the device code on the page that opens. Use the login your Kiro account uses. IAM Identity Center is not offered.

Cairn runs its own sign-in and never reads kiro-cli's or the Kiro IDE's files, so Kiro does not need to be installed. Google and GitHub go through Kiro's device sign-in at `prod.us-east-1.auth.desktop.kiro.dev`. Builder ID uses AWS SSO OIDC and asks for `codewhisperer:completions`, `codewhisperer:analysis`, and `codewhisperer:conversations`. The tokens, and what renewal needs, are stored in Cairn's Keychain. Usage is the same `GetUsageLimits` call the Kiro IDE makes, on `codewhisperer.us-east-1.amazonaws.com` or `q.eu-central-1.amazonaws.com`. The code page is opened only for `kiro.dev`, `awsapps.com`, or `device.sso.<region>.amazonaws.com` over https.

## Muse Code

Sign in with a Meta device code. The browser opens with the code filled in. The request sends no scopes. Meta's sign-in does not issue a refresh token.

Cairn stores the access token in its Keychain and names the account with the email Muse reports. Usage is read from `api.meta.ai`. That response also carries a Model API key, which Cairn does not read or store. There is no renewal. When Meta stops accepting the sign-in, use **Sign In Again…**.

## Ollama

Paste an API key from [ollama.com/settings/keys](https://ollama.com/settings/keys).

Cairn checks the key with one usage read, stores it in its Keychain, and names the account with the email that read reports when one is present. Later refreshes read `ollama.com`.

## OpenCode

Paste an API key from the [OpenCode console](https://opencode.ai/console).

Cairn checks the key with one usage read and stores it in its Keychain. Usage is read from `opencode.ai`.

## OpenRouter

Paste a Management key from [openrouter.ai/settings/management-keys](https://openrouter.ai/settings/management-keys) to see the whole account. A standard API key also works, and then the card shows that key's own spend.

Cairn checks the key with one usage read and stores it in its Keychain. Balance, keys, and activity are read from `openrouter.ai`.

## Z.ai

Paste an API key from the [Z.ai key list](https://z.ai/manage-apikey/apikey-list).

Cairn checks the key with one usage read and stores it in its Keychain. The plan, quotas, and limit resets are read from `api.z.ai`. Spending a reset is a POST that uses one banked reset. Every other Z.ai call is a GET.

## Mistral

The sheet has two modes. **Enterprise organization** is the default. **Personal account (Beta)** is opt-in, and the sheet marks it Beta. You can change the mode later on the account's page. Both modes store the key in Cairn's Keychain. Cairn does not read Vibe's files or any other local Mistral credential. Add Account does not save the account until one usage read with that key succeeds. A blank key on an account that already exists is not sent.

### Enterprise organization

Paste an organization admin API key from a Mistral Enterprise organization. The key page linked from the sheet is [console.mistral.ai/api-keys](https://console.mistral.ai/api-keys). A standard La Plateforme key has no documented Admin API usage endpoint.

Cairn sends the key as `x-api-key` and only calls GET:

- `https://api.mistral.ai/v1/admin/usage`
- `https://api.mistral.ai/v1/admin/spend-limit` (once an hour)
- `https://api.mistral.ai/v1/admin/rate-limit` (once an hour)

No `workspace_id` is sent, so the read is the whole organization. Cairn does not call the endpoints that change the spend limit.

### Personal account (Beta)

Paste a personal API key from [console.mistral.ai/api-keys](https://console.mistral.ai/api-keys).

Cairn sends the key as `Authorization: Bearer` and calls GET:

- `https://api.mistral.ai/v1/billing/subscription`
- `https://api.mistral.ai/v1/billing/budget`

These are the billing endpoints Mistral's Vibe CLI uses. They are undocumented and can stop working if Mistral changes them. The sheet says so. If the budget is missing or the key cannot see it, the card shows the plan name and a short explanation instead of a failed refresh. See [Mistral: how usage is read](providers/mistral.md).
