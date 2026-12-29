# Refreshing

Cairn checks its accounts every 5 minutes. Each account is read again once its values reach its
provider’s interval. There is no setting for the intervals.

| Provider | Interval |
| --- | --- |
| Kagi | 1 hour |
| Antigravity | 20 minutes |
| Cursor, Copilot, Muse Code | 15 minutes |
| Claude | 10 minutes |
| Every other provider | 5 minutes |

In a scheduled pass, each account starts after a random delay of up to 8 seconds, so accounts at one
provider don’t ask at the same moment.

## When data updates

| Trigger | What refreshes |
| --- | --- |
| Launch | Accounts whose saved values are older than their interval |
| Every 5 minutes | Accounts whose interval is up. A pass missed during sleep runs on wake |
| Adding an account | That account |
| **⌘R**, or clicking **Next update in …** | Every account’s usage, skipping the cache |
| An account’s **Refresh** menu item | Its accounts, like ⌘R |
| Claiming a rate-limit reset | That account |
| Launch, opening Accounts, and hourly | Each [CLIProxyAPI hub](cliproxyapi.md#staying-in-sync)’s login list |
| Replacing a hub’s management key | Every account from that hub |

A manual refresh (⌘R or **Refresh**) sends at most one request a minute per account, counting the
last scheduled one. Pressing it again while an account is being read waits for that read instead of
sending another. A wait a provider asked for (HTTP 429) holds even for ⌘R. Accounts fetch in
parallel.

## Caching

Usage is read on every refresh. These reads happen at most once an hour, and ⌘R doesn’t repeat them:

- The plan name, and Cursor’s membership.
- Cursor’s prepaid balance, credit grants, and Grok Bot usage.
- ChatGPT’s reset credits. The count still updates every refresh.
- Claude’s reset grants, while **Claude Reset Grants** is on in Settings.
- [Mistral](providers.md#mistral)’s spend limit and rate limit.

Usage history:

- [Cursor](providers.md#cursor) reads today and yesterday every 20 minutes, and each older day until
  one read of it succeeds.
- [Ollama](providers.md#ollama), [OpenRouter](providers.md#openrouter), and
  [ChatGPT](providers.md#chatgpt) read it hourly and at the start of a UTC day.

The last values are saved on disk and shown at launch. They stay fresh for the account’s interval,
across a relaunch too.

## When a fetch fails

A failed refresh keeps the last good values. The account shows under **Needs Attention** in
Priority, and **Fix** opens its page with the reason. The next successful refresh clears the error.

An account that failed waits before the next try:

- 5 minutes, doubling with each failure in a row, up to an hour.
- One request an hour if its key or sign-in keeps being refused.
- No extra wait if it never reached the provider, such as with no internet.
- A manual refresh skips the wait, unless the provider refused the sign-in or key (HTTP 401 or 403).

When a provider rate-limits Cairn (HTTP 429, or GitHub’s HTTP 403), the account waits as long as
`Retry-After` asks, up to an hour, or on the doubling schedule. Claude’s wait covers every card
signed in to the same Anthropic login, and survives a relaunch.

An account that doesn’t answer within two minutes shows "Refresh timed out after 120s" and is tried
again on a later pass.

A failed refresh says what happened in words, never a bare status code: a refused or expired sign-in,
a missing account (404), a rate limit, a provider outage (5xx), or a request that took too long.

Values more than two of the account's intervals old get a clock next to the account’s name, and the
[`cairn` command](cli.md) marks them `"stale": true`.

## Expired sign-ins

OAuth accounts renew their sign-in 5 minutes before it expires. Cursor renews in the last 7 days of
its 60-day token. If Claude, ChatGPT, Grok, or Antigravity refuses the token anyway (HTTP 401),
Cairn renews once and retries.

If the provider still refuses the token or refuses the renewal, the warning says the sign-in
expired. Use **Sign In Again…** on the account’s page.

Other renewal failures, such as an outage, a rate limit, or no connection, don’t mean the sign-in
expired. The account keeps its current token while it works and retries the renewal on the next
pass. Once the token expires, the refresh fails like any [failed fetch](#when-a-fetch-fails).
