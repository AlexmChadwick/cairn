# Mistral: how usage is read

Documentation for the [Mistral provider](../providers.md#mistral).

Mistral supports two account modes in Cairn:

1. **Enterprise organization (default)**: reads organization-level consumption and caps via Mistral’s documented Admin API.
2. **Personal account (Beta)**: reads personal subscription and Vibe Code allowance via Mistral’s billing endpoints, using your personal API key.

## What Cairn does

### Enterprise organization mode (default)

- **Sign-in:** Enter an organization admin API key from your Mistral Enterprise organization in Add Account. Cairn stores the key in your macOS Keychain.
- **Endpoints:**
  - `GET https://api.mistral.ai/v1/admin/usage?month=&year=`: reads total monthly cost and consumption by category.
  - `GET https://api.mistral.ai/v1/admin/spend-limit`: reads the organization spend cap once an hour.
  - `GET https://api.mistral.ai/v1/admin/rate-limit`: reads the requests-per-second ceiling once an hour.
- **Headers:** Authenticates with `x-api-key: <key>` and `Accept: application/json`. Read-only GET requests only; never POSTs to spend-limit endpoints.
- **Display:**
  - **Monthly Spend**: current month’s cost against the spend limit.
  - **Rate Limit**: requests-per-second cap badge. A negative rate is left off.
  - Category costs that add up to more than a finite number are treated as an unreadable response.

### Personal account mode (Beta)

- **Sign-in:** Choose "Personal account (Beta)" in the Add Mistral sheet (or edit the mode afterward on the account’s details page) and paste your Mistral API key from [console.mistral.ai/api-keys](https://console.mistral.ai/api-keys). The key is stored in your macOS Keychain.
- **Independence:** Cairn never reads Mistral’s Vibe CLI configuration, token cache, or credential files.
- **Endpoints:**
  - `GET https://api.mistral.ai/v1/billing/subscription`: reads `plan_name` and `vibe_payg_enabled`.
  - `GET https://api.mistral.ai/v1/billing/budget`: reads `vibe_budget` (`usage_percentage`, `initial_budget`, `reset_at`, `payg_enabled`).
- **Headers:** Authenticates with `Authorization: Bearer <key>` and `Accept: application/json`.
- **Display:**
  - **Plan badge**: displays the plan name (for example, "Pro").
  - **Vibe plan**: percent progress metric with countdown or clock time from `reset_at`.
  - If the budget is missing, or either call returns 403 or 404, the card displays the plan badge when it was read, with a friendly notice ("No Vibe budget reported for this account.", "Mistral reported no Vibe budget for this account.", or "This API key does not have permission to view Vibe usage.") instead of a metric.
  - If the API returns 401, Cairn reports that Mistral rejected the key.

## Notice

The personal account mode is a beta feature that uses the same billing data endpoints as Mistral’s Vibe CLI. These endpoints are undocumented and may stop working if Mistral changes them.
